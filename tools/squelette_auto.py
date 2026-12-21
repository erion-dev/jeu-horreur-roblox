"""
Squelette automatique d'un modèle 3D avec UniRig (https://github.com/VAST-AI-Research/UniRig,
VAST-AI et université Tsinghua, licence MIT), sans carte graphique.

UniRig devine les os d'un modèle (personnage, animal, créature) et le poids de chaque os sur
chaque sommet. Ses auteurs demandent une carte NVIDIA d'au moins 8 Go ; ici tout est calculé par
le processeur, plus lentement : leurs morceaux réservés aux cartes NVIDIA (flash_attn) sont
remplacés par l'attention de PyTorch, qui fait le même calcul (dossier « cales »).

Tout est installé à la première utilisation dans ~/.cache/moui-unirig (rien dans le dépôt) :
code d'UniRig figé sur COMMIT, Python 3.11 à part, poids du modèle (6 Go, licence MIT) vérifiés
par SHA256 et lus sans exécuter de code. Accès réseau : github.com, pypi.org,
download.pytorch.org, huggingface.co et us.aws.cdn.hf.co (ses fichiers).

Durée : 4 à 5 minutes par modèle sur 4 cœurs, 6 Go de mémoire. Le squelette est en général juste ;
les poids le sont moins quand des vêtements amples touchent les bras (robe de Fillette).

Le squelette de Moui, fait à la main (tools/rig_moui.py), reste celui du jeu : le code anime ses
os par leur nom. Celui d'UniRig a des os nommés bone_0, bone_1... : à renommer et à vérifier en
image avant de servir.

Utilisation (depuis la racine du dépôt) :
  python3 tools/squelette_auto.py --installer
  python3 tools/squelette_auto.py creature.glb creature_os.fbx [--graine 12345]
Entrée : .glb, .gltf, .fbx, .obj, .dae ; sortie : .fbx ou .glb. Une autre graine donne un autre
squelette.
"""

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request

COMMIT = "6793c6640ff01c8fb389f3993434124bb43d2933"
WEIGHTS = "https://huggingface.co/VAST-AI/UniRig/resolve/36842e2b5947e9e60f89275b83208c8e74071c63/"
SHA256 = {
    "skeleton/articulation-xl_quantization_256/model.ckpt": "d8cf9b42d56e7bc316d293597ecf8c4c39a8631cdd44a261ecf388242fabd0f4",
    "skin/articulation-xl/model.ckpt": "9d40cf42fb9d4c10d8b373d9f4f557c6fbbc5ebacae7ae6b3dce5a0d8a18bc33",
}
REPO = "https://github.com/VAST-AI-Research/UniRig"
CACHE = os.path.join(os.path.expanduser("~"), ".cache", "moui-unirig")
DEPOT = os.path.join(CACHE, "depot")
CALES = os.path.join(CACHE, "cales")
PYTHON = os.path.join(CACHE, "venv", "bin", "python")
POIDS = os.path.join(CACHE, "poids")
READY = os.path.join(CACHE, "pret")

TORCH = [  # versions pour processeur (celles de PyPI embarquent 3 Go de bibliothèques NVIDIA)
    "torch @ https://download.pytorch.org/whl/cpu/torch-2.6.0%2Bcpu-cp311-cp311-linux_x86_64.whl",
    "torchvision @ https://download.pytorch.org/whl/cpu/torchvision-0.21.0%2Bcpu-cp311-cp311-linux_x86_64.whl",
]
PACKAGES = [
    "numpy==1.26.4",
    "transformers==4.51.3",
    "python-box==7.3.2",
    "einops==0.8.1",
    "lightning==2.5.1",
    "addict==2.4.0",
    "timm==1.0.15",
    "fast-simplification==0.1.7",
    "bpy==4.2.0",
    "trimesh==4.6.8",
    "pyrender==0.1.45",
    "spconv==2.3.8",
    "scipy",
    "setuptools<80",
    "wheel",
    "ninja",
]
COMPILED = ["torch_scatter==2.1.2", "torch_cluster==1.6.3"]

# --------------------------------------------------------------------------- cales

FLASH_ATTN = '''"""Remplace flash_attn (NVIDIA seulement) par l'attention de PyTorch : même calcul."""
import torch
import torch.nn.functional as F


def flash_attn_varlen_qkvpacked_func(qkv, cu_seqlens, max_seqlen, dropout_p=0.0, softmax_scale=None):
    qkv = qkv.float()
    bounds = cu_seqlens.tolist()
    out = torch.empty_like(qkv[:, 0])
    for start, end in zip(bounds[:-1], bounds[1:]):
        q, k, v = qkv[start:end].permute(1, 2, 0, 3).unsqueeze(1).unbind(0)
        x = F.scaled_dot_product_attention(q, k, v, dropout_p=dropout_p, scale=softmax_scale)
        out[start:end] = x[0].transpose(0, 1)
    return out
'''

MHA = '''"""Attention croisée de flash_attn, avec les mêmes noms de poids."""
import torch.nn.functional as F
from torch import nn


class MHA(nn.Module):
    def __init__(self, embed_dim, num_heads, cross_attn=False):
        super().__init__()
        assert cross_attn
        self.num_heads = num_heads
        self.Wq = nn.Linear(embed_dim, embed_dim)
        self.Wkv = nn.Linear(embed_dim, 2 * embed_dim)
        self.out_proj = nn.Linear(embed_dim, embed_dim)

    def forward(self, x, x_kv):
        b, n, c = x.shape
        q = self.Wq(x).view(b, n, self.num_heads, -1).transpose(1, 2)
        k, v = self.Wkv(x_kv).view(b, x_kv.shape[1], 2, self.num_heads, -1).permute(2, 0, 3, 1, 4)
        out = F.scaled_dot_product_attention(q, k, v)
        return self.out_proj(out.transpose(1, 2).reshape(b, n, c))
'''

# Dimensions du modèle de langage (celles de facebook/opt-350m), pour ne rien demander à Hugging Face.
OPT = {
    "model_type": "opt",
    "activation_function": "relu",
    "do_layer_norm_before": False,
    "dropout": 0.1,
    "ffn_dim": 4096,
    "hidden_size": 1024,
    "max_position_embeddings": 2048,
    "num_attention_heads": 16,
    "num_hidden_layers": 24,
    "pad_token_id": 1,
    "vocab_size": 50272,
    "word_embed_proj_dim": 512,
}

OPEN3D = '"""UniRig importe open3d sans s\'en servir dans les étapes utilisées ici."""\n'

# Lance run.py d'UniRig avec les poids déjà vérifiés, lus sans exécuter de code (weights_only).
LANCER = """import os
import runpy
import sys

import torch
from box import Box
from spconv.pytorch.conv import SparseConvolution

import src.inference.download

torch.serialization.add_safe_globals([Box])  # simple dictionnaire de réglages, dans le second fichier
lire = torch.load


def lire_sans_code(fichier, **kwargs):
    kwargs["weights_only"] = True
    contenu = lire(fichier, **kwargs)
    contenu.pop("optimizer_states", None)  # sert seulement à l'entraînement (3 Go)
    return contenu


torch.load = lire_sans_code

# Sur processeur, spconv ajoute le biais après la convolution (son mode « entraînement ») au lieu
# de pendant : même résultat.
convolution = SparseConvolution._conv_forward
SparseConvolution._conv_forward = lambda self, _, *args, **kwargs: convolution(self, True, *args, **kwargs)

poids = sys.argv[1]
src.inference.download.download = lambda nom: os.path.join(poids, nom.removeprefix("experiments/"))
sys.argv = ["run.py", *sys.argv[2:]]
runpy.run_path("run.py", run_name="__main__")
"""

# Lance l'assemblage : bpy 4.2 plante en se fermant après un export .glb pourtant réussi, alors on
# quitte sans le laisser se fermer.
ASSEMBLER = """import os
import runpy
import sys

try:
    runpy.run_module("src.inference.merge", run_name="__main__", alter_sys=True)
except SystemExit as fin:
    if fin.code:
        raise
sys.stdout.flush()
os._exit(0)
"""


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def adapt(source, target, changes):
    """Copie un réglage d'UniRig en changeant ce qui demande une carte graphique."""
    with open(os.path.join(DEPOT, "configs", source), encoding="utf-8") as f:
        text = f.read()
    for old, new in changes:
        if old not in text:
            sys.exit(f"Réglage inattendu dans {source} : « {old} » absent.")
        text = text.replace(old, new)
    write(os.path.join(DEPOT, "configs", target), text)


# --------------------------------------------------------------------- installation


def install():
    stamp = "\n".join([COMMIT, WEIGHTS, *SHA256.values(), *TORCH, *PACKAGES, *COMPILED])
    if os.path.exists(READY):
        with open(READY, encoding="utf-8") as f:
            if f.read() == stamp:
                write_shims()
                return
    os.makedirs(CACHE, exist_ok=True)
    if not os.path.isdir(os.path.join(DEPOT, ".git")):
        run(["git", "init", "-q", DEPOT])
        run(["git", "-C", DEPOT, "remote", "add", "origin", REPO])
    run(["git", "-C", DEPOT, "fetch", "-q", "--depth", "1", "origin", COMMIT])
    run(["git", "-C", DEPOT, "checkout", "-q", "FETCH_HEAD"])
    if not os.path.exists(PYTHON):
        run(["uv", "venv", "-q", "--python", "3.11", os.path.dirname(os.path.dirname(PYTHON))])
    pip = ["uv", "pip", "install", "-q", "--python", PYTHON]
    print("Installation des paquets (plusieurs Go la première fois)...", flush=True)
    # TORCH à chaque fois : sinon uv le remplace par la version NVIDIA de PyPI.
    run([*pip, *TORCH, *PACKAGES])
    # Compilés ici (quelques minutes) ; -g0 : sans informations de débogage, plus rapide.
    run([*pip, "--no-build-isolation", *TORCH, *COMPILED], env={**os.environ, "CFLAGS": "-g0"})
    for name, digest in SHA256.items():
        weights(name, digest)
    write_shims()
    write(READY, stamp)


def weights(name, digest):
    path = os.path.join(POIDS, name)
    if os.path.exists(path):
        return
    print("Téléchargement du modèle :", name, flush=True)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    sha = hashlib.sha256()
    with urllib.request.urlopen(WEIGHTS + name, timeout=60) as response, open(path + ".tmp", "wb") as f:
        while block := response.read(1 << 22):
            sha.update(block)
            f.write(block)
    if sha.hexdigest() != digest:
        os.remove(path + ".tmp")
        sys.exit("Le modèle téléchargé n'est pas la version attendue : rien n'est lancé.")
    os.rename(path + ".tmp", path)


def write_shims():
    write(os.path.join(CALES, "flash_attn", "__init__.py"), FLASH_ATTN)
    write(os.path.join(CALES, "flash_attn", "modules", "__init__.py"), "")
    write(os.path.join(CALES, "flash_attn", "modules", "mha.py"), MHA)
    write(os.path.join(CALES, "open3d.py"), OPEN3D)
    write(os.path.join(CALES, "lancer.py"), LANCER)
    write(os.path.join(CALES, "assembler.py"), ASSEMBLER)
    write(os.path.join(CALES, "opt", "config.json"), json.dumps(OPT))
    cpu = [("precision: bf16-mixed", "precision: 32-true"), ("accelerator: gpu", "accelerator: cpu")]
    adapt(
        "task/quick_inference_skeleton_articulationxl_ar_256.yaml",
        "task/cpu_squelette.yaml",
        [*cpu, ("unirig_ar_350m_1024_81920_float32", "unirig_ar_cpu")],
    )
    adapt("task/quick_inference_unirig_skin.yaml", "task/cpu_peau.yaml", cpu)
    adapt(
        "model/unirig_ar_350m_1024_81920_float32.yaml",
        "model/unirig_ar_cpu.yaml",
        [("flash_attention_2", "sdpa"), ("facebook/opt-350m", os.path.join(CALES, "opt"))],
    )


# -------------------------------------------------------------------------- étapes


def run(command, **options):
    subprocess.run(command, check=True, **options)


def step(label, args, log, expected):
    start = time.time()
    log, expected = os.path.join(DEPOT, log), os.path.join(DEPOT, expected)
    env = {
        **os.environ,
        "PYTHONPATH": CALES + os.pathsep + DEPOT,
        "PYTHONNOUSERSITE": "1",
        "HF_HUB_DISABLE_TELEMETRY": "1",
        "WANDB_MODE": "disabled",
        "CUDA_VISIBLE_DEVICES": "",
    }
    with open(log, "w", encoding="utf-8") as f:
        code = subprocess.call([PYTHON, *args], cwd=DEPOT, env=env, stdout=f, stderr=subprocess.STDOUT)
    # UniRig avale certaines erreurs : seul le fichier attendu prouve que l'étape a marché.
    if code != 0 or not os.path.exists(expected):
        with open(log, encoding="utf-8", errors="replace") as f:
            sys.exit(f"{label} : échec.\n" + "".join(f.readlines()[-25:]))
    print(f"{label} : {time.time() - start:.0f} s", flush=True)


def rig(source, output, seed, faces):
    # Dans DEPOT, en chemins relatifs : UniRig range ses fichiers d'après le chemin d'entrée.
    work = os.path.relpath(tempfile.mkdtemp(prefix="travail-", dir=DEPOT), DEPOT)
    model = os.path.join(work, "modele" + os.path.splitext(source)[1].lower())
    shutil.copy(source, os.path.join(DEPOT, model))
    npz = os.path.join(work, "npz")
    skeleton = os.path.join(work, "squelette.fbx")
    skin = os.path.join(work, "peau.fbx")
    merged = os.path.join(work, "fini" + os.path.splitext(output)[1].lower())

    def extract(path):
        folder = os.path.join(npz, os.path.splitext(path)[0])
        return folder, [
            "-m", "src.data.extract", "--config=configs/data/quick_inference.yaml",
            "--require_suffix=obj,fbx,FBX,dae,glb,gltf,vrm", "--force_override=true", "--num_runs=1",
            "--id=0", "--time=essai", f"--faces_target_count={faces}", f"--input={path}", f"--output_dir={npz}",
        ]  # fmt: skip

    def predict(task, path, out, *more):
        lancer = os.path.join(CALES, "lancer.py")
        return [lancer, POIDS, f"--task=configs/task/{task}.yaml", f"--seed={seed}", f"--input={path}",
                f"--output={out}", f"--npz_dir={npz}", *more]  # fmt: skip

    def log(name):
        return os.path.join(work, name + ".log")

    folder, args = extract(model)
    step("1/5 Lecture du modèle", args, log("1"), os.path.join(folder, "raw_data.npz"))
    step("2/5 Squelette", predict("cpu_squelette", model, skeleton), log("2"), skeleton)
    folder, args = extract(skeleton)
    step("3/5 Lecture du squelette", args, log("3"), os.path.join(folder, "raw_data.npz"))
    step("4/5 Poids des os", predict("cpu_peau", skeleton, skin, "--data_name=raw_data.npz"), log("4"), skin)
    step("5/5 Assemblage", [
        os.path.join(CALES, "assembler.py"), "--require_suffix=obj,fbx,FBX,dae,glb,gltf,vrm", "--num_runs=1", "--id=0",
        f"--source={skin}", f"--target={model}", f"--output={merged}",
    ], log("5"), merged)  # fmt: skip
    os.makedirs(os.path.dirname(os.path.abspath(output)), exist_ok=True)
    shutil.copy(os.path.join(DEPOT, merged), output)
    shutil.rmtree(os.path.join(DEPOT, work))
    print("Écrit :", output)


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("entree", nargs="?")
    parser.add_argument("sortie", nargs="?")
    parser.add_argument("--installer", action="store_true")
    parser.add_argument("--graine", type=int, default=12345)
    parser.add_argument("--faces", type=int, default=50000, help="triangles gardés pour le calcul")
    args = parser.parse_args()
    if not args.installer and not (args.entree and args.sortie):
        parser.error("donner le modèle d'entrée et le fichier de sortie (ou --installer)")
    install()
    if args.entree:
        rig(os.path.abspath(args.entree), args.sortie, args.graine, args.faces)


if __name__ == "__main__":
    main()
