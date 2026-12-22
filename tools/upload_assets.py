"""
Envoie les modèles 3D, les images et les textures du jeu dans l'inventaire Roblox (Open
Cloud, Assets API), puis écrit leurs ids :
  - src/shared/Assets.luau : modèles, images et sons utilisés par les scripts ;
  - default.project.json, nœud MaterialService : les matériaux en relief (MaterialVariant).
    Leurs textures ne se règlent pas par script (propriétés réservées aux plugins) : elles
    doivent être dans le fichier du jeu, que Rojo construit à partir de ce nœud ;
  - src/server/Map/Modeles.luau et assets/Surfaces.model.json : taille et textures (relief,
    rugosité, métal) de chaque modèle du décor, d'après les fiches de assets/models/decor.

Utilisation (depuis la racine du dépôt) :
  python3 tools/upload_assets.py                   envoie les fichiers nouveaux ou modifiés
  python3 tools/upload_assets.py --only MouiBarley envoie seulement ces clés
  python3 tools/upload_assets.py --offline         réécrit seulement Assets.luau et les matériaux
  python3 tools/upload_assets.py --set MouiBarley=123
      enregistre l'id d'un fichier importé à la main (Studio / create.roblox.com)

Configuration : voir tools/roblox_api.py (CreatorUserId ou CreatorGroupId dans
tools/roblox.json ; clé API avec la permission « asset » lecture + écriture).
Les fichiers déjà envoyés sont suivis par empreinte dans assets/manifest.json : relancer
le script n'envoie que ce qui a changé.
"""

import glob
import hashlib
import json
import os
import sys
import threading
import time
import uuid
from concurrent.futures import ThreadPoolExecutor

import roblox_api

ROOT = roblox_api.ROOT
ASSETS = os.path.join(ROOT, "assets")
MANIFEST = os.path.join(ASSETS, "manifest.json")
OUTPUT = os.path.join(ROOT, "src", "shared", "Assets.luau")
PROJECT = os.path.join(ROOT, "default.project.json")
MODELES = os.path.join(ROOT, "src", "server", "Map", "Modeles.luau")
SURFACES_FILE = os.path.join(ASSETS, "Surfaces.model.json")
API = "https://apis.roblox.com/assets/v1"
WORKERS = 4  # envois en même temps

# clé -> (fichier dans assets/, type, description sur Roblox). Types : « model », « image » et
# « sound » vont dans Assets.luau, « texture » (image d'un matériau) seulement dans
# MaterialService.
FILES = {
    "MouiBarley": (
        "models/MouiBarley.fbx",
        "model",
        "Moui Barley : le surveillant de nuit, design original. Corps d'après MakeHuman (CC0).",
    ),
    # Le fantôme de la petite fille (tools/gen_fantome.py, FrissonController).
    "Fillette": (
        "models/Fillette.fbx",
        "model",
        "Moui Barley : le fantôme de la petite fille. Corps d'après MakeHuman (CC0).",
    ),
    "Grain": ("textures/Grain.png", "image", "Moui Barley : grain de pellicule (rendu)."),
    "Trame": ("textures/Trame.png", "image", "Moui Barley : trame de vieil écran (rendu)."),
    "Bande": ("textures/Bande.png", "image", "Moui Barley : bande de parasites (rendu)."),
    "Halo": ("textures/Halo.png", "image", "Moui Barley : halo de lumière dans la brume (rendu)."),
    "Vignette": ("textures/Vignette.png", "image", "Moui Barley : vignettage (rendu)."),
    "Goutte": ("textures/Goutte.png", "image", "Moui Barley : goutte de pluie (particule de l'orage)."),
    # Décor des murs, sols et plafonds généré par tools/gen_decals.py (Map/Habillage).
    "Tache1": ("decals/Tache1.png", "image", "Moui Barley : tache d'humidité (décor)."),
    "Tache2": ("decals/Tache2.png", "image", "Moui Barley : tache d'humidité (décor)."),
    "Moisissure": ("decals/Moisissure.png", "image", "Moui Barley : moisissure (décor)."),
    "Fissure1": ("decals/Fissure1.png", "image", "Moui Barley : fissure du plâtre (décor)."),
    "Fissure2": ("decals/Fissure2.png", "image", "Moui Barley : fissure du plâtre (décor)."),
    "Ecaille": ("decals/Ecaille.png", "image", "Moui Barley : peinture écaillée (décor)."),
    "Suie": ("decals/Suie.png", "image", "Moui Barley : traînée de suie (décor)."),
    "Griffures": ("decals/Griffures.png", "image", "Moui Barley : griffures (décor)."),
    "Crasse": ("decals/Crasse.png", "image", "Moui Barley : crasse du sol (décor)."),
    "Toile": ("decals/Toile.png", "image", "Moui Barley : toile d'araignée (décor)."),
    "Papier": ("decals/Papier.png", "image", "Moui Barley : page manuscrite (décor)."),
    "Dessin1": ("decals/Dessin1.png", "image", "Moui Barley : dessin d'enfant (décor)."),
    "Dessin2": ("decals/Dessin2.png", "image", "Moui Barley : dessin d'enfant (décor)."),
    "Dessin3": ("decals/Dessin3.png", "image", "Moui Barley : dessin d'enfant (décor)."),
    "Inscription1": ("decals/Inscription1.png", "image", "Moui Barley : inscription au mur (décor)."),
    "Inscription2": ("decals/Inscription2.png", "image", "Moui Barley : inscription au mur (décor)."),
    "Inscription3": ("decals/Inscription3.png", "image", "Moui Barley : traits comptés au mur (décor)."),
    "Reglement": ("decals/Reglement.png", "image", "Moui Barley : règlement de l'internat (décor)."),
    "Calendrier": ("decals/Calendrier.png", "image", "Moui Barley : calendrier de 1963 (décor)."),
    "Silence": ("decals/Silence.png", "image", "Moui Barley : panneau « Silence » (décor)."),
    "Alphabet": ("decals/Alphabet.png", "image", "Moui Barley : frise de l'alphabet (décor)."),
    # Tableaux peints par tools/gen_tableaux.py.
    "Portrait1": ("decals/Portrait1.png", "image", "Moui Barley : portrait peint du fondateur (décor)."),
    "Portrait2": ("decals/Portrait2.png", "image", "Moui Barley : portrait peint de l'aumônier (décor)."),
    "Portrait3": ("decals/Portrait3.png", "image", "Moui Barley : portrait peint du directeur (décor)."),
    "Portrait4": ("decals/Portrait4.png", "image", "Moui Barley : portrait gratté du fondateur (décor)."),
    "Internat": ("decals/Internat.png", "image", "Moui Barley : tableau de l'internat la nuit (décor)."),
    "Mer": ("decals/Mer.png", "image", "Moui Barley : tableau de la mer en tempête (décor)."),
    "Poussiere": ("decals/Poussiere.png", "image", "Moui Barley : grain de poussière (particule) (décor)."),
    "Cadran": ("decals/Cadran.png", "image", "Moui Barley : cadran d'horloge (décor)."),
    # Sons générés par tools/gen_sons.py (type Audio).
    "CinematiqueReveil": (
        "sounds/CinematiqueReveil.ogg",
        "sound",
        "Moui Barley : bande-son de la cinématique du réveil (synthétisée).",
    ),
    "AlarmeInfirmerie": ("sounds/AlarmeInfirmerie.ogg", "sound", "Moui Barley : alarme de l'infirmerie (boucle)."),
    "ReveilSonnerie": ("sounds/ReveilSonnerie.ogg", "sound", "Moui Barley : sonnerie d'un réveil mécanique (boucle)."),
    "ReveilLance": ("sounds/ReveilLance.ogg", "sound", "Moui Barley : on remonte un réveil et on le lance."),
    "ReveilChoc": ("sounds/ReveilChoc.ogg", "sound", "Moui Barley : un réveil qui tombe par terre."),
    "ReveilEcrase": ("sounds/ReveilEcrase.ogg", "sound", "Moui Barley : Moui écrase un réveil."),
    "MouiPas": ("sounds/MouiPas.ogg", "sound", "Moui Barley : un pas lourd de Moui."),
    "MouiSouffle": ("sounds/MouiSouffle.ogg", "sound", "Moui Barley : respiration rauque de Moui (boucle)."),
    "MouiGrogne": ("sounds/MouiGrogne.ogg", "sound", "Moui Barley : Moui renifle et grogne."),
    "MouiCri": ("sounds/MouiCri.ogg", "sound", "Moui Barley : le cri de Moui."),
    "Coeur": ("sounds/Coeur.ogg", "sound", "Moui Barley : un battement de cœur."),
    "AmbianceInternat": ("sounds/AmbianceInternat.ogg", "sound", "Moui Barley : fond sonore de l'internat (boucle)."),
    "PlancheGrince": ("sounds/PlancheGrince.ogg", "sound", "Moui Barley : une planche qui grince."),
    "VerreCrisse": ("sounds/VerreCrisse.ogg", "sound", "Moui Barley : des éclats de verre écrasés."),
    "CageOuvre": ("sounds/CageOuvre.ogg", "sound", "Moui Barley : la porte d'une cage qui s'ouvre."),
    "CageFerme": ("sounds/CageFerme.ogg", "sound", "Moui Barley : la porte d'une cage qui claque."),
    "Grelots": ("sounds/Grelots.ogg", "sound", "Moui Barley : un piège à grelots qu'on accroche."),
    "PorteClaque": ("sounds/PorteClaque.ogg", "sound", "Moui Barley : une porte en bois qu'on claque."),
    "PorteCogne": ("sounds/PorteCogne.ogg", "sound", "Moui Barley : un coup d'épaule dans une porte."),
    "PorteCasse": ("sounds/PorteCasse.ogg", "sound", "Moui Barley : une porte qui cède."),
    "Disjoncteur": ("sounds/Disjoncteur.ogg", "sound", "Moui Barley : on réarme le disjoncteur."),
    "Coupure": ("sounds/Coupure.ogg", "sound", "Moui Barley : le courant saute."),
    "PageFeuillette": ("sounds/PageFeuillette.ogg", "sound", "Moui Barley : une page qu'on ramasse ou qu'on tourne."),
    "Tonnerre": ("sounds/Tonnerre.ogg", "sound", "Moui Barley : coup de tonnerre proche."),
    "TonnerreLoin": ("sounds/TonnerreLoin.ogg", "sound", "Moui Barley : tonnerre au loin."),
    "Pluie": ("sounds/Pluie.ogg", "sound", "Moui Barley : pluie sur les vitres (boucle)."),
    "Frisson": ("sounds/Frisson.ogg", "sound", "Moui Barley : note aiguë qui glace."),
    "Telephone": ("sounds/Telephone.ogg", "sound", "Moui Barley : sonnerie du vieux téléphone (boucle)."),
    "Decroche": ("sounds/Decroche.ogg", "sound", "Moui Barley : on décroche le combiné."),
    "TelephoneVoix": ("sounds/TelephoneVoix.ogg", "sound", "Moui Barley : respiration au bout du fil."),
    "Rafale": ("sounds/Rafale.ogg", "sound", "Moui Barley : courant d'air et gonds qui grincent."),
    "Murmure": ("sounds/Murmure.ogg", "sound", "Moui Barley : chuchotement d'enfant."),
    "Coups": ("sounds/Coups.ogg", "sound", "Moui Barley : coups frappés dans une armoire."),
    "Claque": ("sounds/Claque.ogg", "sound", "Moui Barley : une ampoule qui grille."),
    "Balle": ("sounds/Balle.ogg", "sound", "Moui Barley : une balle qui rebondit et roule."),
    "HorlogeCoups": ("sounds/HorlogeCoups.ogg", "sound", "Moui Barley : une horloge qui sonne treize coups."),
    "SouffleNuque": ("sounds/SouffleNuque.ogg", "sound", "Moui Barley : un souffle dans le cou."),
    "ExtincteurJet": ("sounds/ExtincteurJet.ogg", "sound", "Moui Barley : un jet d'extincteur."),
    "ExtincteurPrend": ("sounds/ExtincteurPrend.ogg", "sound", "Moui Barley : un extincteur qu'on décroche."),
    "Barreaux": ("sounds/Barreaux.ogg", "sound", "Moui Barley : des coups sur les barreaux d'une cage."),
    "CrochetClic": ("sounds/CrochetClic.ogg", "sound", "Moui Barley : une goupille de serrure en place."),
    "CrochetRate": ("sounds/CrochetRate.ogg", "sound", "Moui Barley : une épingle qui dérape dans une serrure."),
    "CrochetCasse": ("sounds/CrochetCasse.ogg", "sound", "Moui Barley : une épingle qui casse."),
    "CageDebloque": ("sounds/CageDebloque.ogg", "sound", "Moui Barley : la serrure d'une cage qui cède."),
    "Cloche": ("sounds/Cloche.ogg", "sound", "Moui Barley : la cloche du couvre-feu."),
    "CoffreCran": ("sounds/CoffreCran.ogg", "sound", "Moui Barley : un cran de la molette d'un coffre."),
    "CoffreRate": ("sounds/CoffreRate.ogg", "sound", "Moui Barley : un coffre qui reste fermé."),
    "CoffreOuvre": ("sounds/CoffreOuvre.ogg", "sound", "Moui Barley : un coffre qui s'ouvre."),
    "Craie": ("sounds/Craie.ogg", "sound", "Moui Barley : un trait de craie."),
    "Signal": ("sounds/Signal.ogg", "sound", "Moui Barley : le signal d'un coéquipier."),
    "BulletinTampon": ("sounds/BulletinTampon.ogg", "sound", "Moui Barley : un cachet sur du papier."),
    "GenerateurTirage": ("sounds/GenerateurTirage.ogg", "sound", "Moui Barley : on tire le lanceur du groupe."),
    "GenerateurRate": ("sounds/GenerateurRate.ogg", "sound", "Moui Barley : le groupe électrogène pétarade."),
    "GenerateurDemarre": ("sounds/GenerateurDemarre.ogg", "sound", "Moui Barley : le groupe électrogène démarre."),
    "GenerateurMoteur": ("sounds/GenerateurMoteur.ogg", "sound", "Moui Barley : moteur du groupe électrogène (boucle)."),
}

# Modèles du décor (tools/gen_meubles.py, tools/gen_decor_models.py) : une fiche <Clé>.json à côté
# de chaque FBX donne sa taille, sa place, son origine et ses textures (type « surface » : elles ne
# servent que dans la SurfaceAppearance du modèle).
SHEETS = {}
SURFACES = {"couleur": "ColorMap", "relief": "NormalMap", "rugosite": "RoughnessMap", "metal": "MetalnessMap"}
for _path in sorted(glob.glob(os.path.join(ASSETS, "models", "decor", "*.json"))):
    _key = os.path.splitext(os.path.basename(_path))[0]
    with open(_path, encoding="utf-8") as _file:
        SHEETS[_key] = json.load(_file)
    if _key in FILES:
        sys.exit(f"{_key} : ce nom est déjà pris par {FILES[_key][0]}, renommer le modèle.")
    FILES[_key] = (f"models/decor/{_key}.fbx", "model", f"Moui Barley : {_key} (décor). {SHEETS[_key]['credit']}.")
    _maps = next(iter(SHEETS[_key]["surfaces"].values()))
    for _kind, _rel in _maps.items():
        FILES[f"{_key}/{_kind}"] = (_rel, "surface", f"Moui Barley : texture de {_key} ({_kind}).")

# Personnages à os (tools/gen_fantome.py, tools/gen_moui.py) : hors de Modeles.luau, mais habillés eux
# aussi d'une SurfaceAppearance (une par morceau pour Moui : MouiBarley_Visage, MouiBarley_Corps…).
PEOPLE = {}
for _key in ("Fillette", "MouiBarley"):
    with open(os.path.join(ASSETS, "models", f"{_key}.json"), encoding="utf-8") as _file:
        PEOPLE[_key] = json.load(_file)


def dressings(key, sheet):
    """Habillages d'un modèle : [(nom de la SurfaceAppearance, clé d'envoi, textures)]."""
    if key not in PEOPLE or list(sheet["surfaces"]) == [key]:
        return [(key, key, next(iter(sheet["surfaces"].values())))]
    return [(f"{key}_{piece}", f"{key}/{piece}", maps) for piece, maps in sheet["surfaces"].items()]


for _key, _sheet in PEOPLE.items():
    for _name, _path, _maps in dressings(_key, _sheet):
        for _kind, _rel in _maps.items():
            FILES[f"{_path}/{_kind}"] = (_rel, "surface", f"Moui Barley : texture de {_name} ({_kind}).")

# Matériaux des murs, des sols et du dehors (tools/gen_materiaux.py) : MaterialVariant décrits par
# assets/textures/materiaux/materiaux.json. « defaut » : remplace le matériau de base partout ;
# sinon seules les pièces qui le nomment (BasePart.MaterialVariant) le portent.
with open(os.path.join(ASSETS, "textures", "materiaux", "materiaux.json"), encoding="utf-8") as _file:
    MATERIALS = json.load(_file)
for _name, _material in MATERIALS.items():
    for _kind, _rel in _material["maps"].items():
        _source = f"Basé sur « {_material['source']} » (Poly Haven), CC0."
        FILES[f"{_name}/{_kind}"] = (_rel, "material", f"Moui Barley : matériau {_name} ({_kind}). {_source}")


def sha256(path):
    with open(path, "rb") as file:
        return hashlib.sha256(file.read()).hexdigest()


def load_manifest():
    if os.path.exists(MANIFEST):
        with open(MANIFEST, encoding="utf-8") as file:
            return json.load(file)
    return {}


def save_manifest(manifest):
    with open(MANIFEST, "w", encoding="utf-8", newline="\n") as file:
        json.dump(manifest, file, indent=2, ensure_ascii=False)
        file.write("\n")


def explain(status, data):
    text = f"HTTP {status} : {data.decode(errors='replace')[:400]}"
    if status in (401, 403):
        text += f"\n  -> {roblox_api.AUTH_HINT}"
    return text


def create_asset(creator, path, asset_type, name, description, content_type):
    payload = {
        "assetType": asset_type,
        "displayName": name,
        "description": description,
        "creationContext": {"creator": creator},
    }
    boundary = uuid.uuid4().hex
    with open(path, "rb") as file:
        content = file.read()
    body = (
        (
            f'--{boundary}\r\nContent-Disposition: form-data; name="request"\r\n'
            f"Content-Type: application/json\r\n\r\n{json.dumps(payload)}\r\n"
            f'--{boundary}\r\nContent-Disposition: form-data; name="fileContent"; '
            f'filename="{os.path.basename(path)}"\r\nContent-Type: {content_type}\r\n\r\n'
        ).encode()
        + content
        + f"\r\n--{boundary}--\r\n".encode()
    )
    for attempt in range(8):
        status, data = roblox_api.request(
            "POST", f"{API}/assets", body, {"Content-Type": f"multipart/form-data; boundary={boundary}"}, timeout=600
        )
        if status != 429 and status < 500:
            break
        time.sleep(5 * (attempt + 1))  # trop d'envois à la minute : on attend
    if status >= 300:
        raise RuntimeError(explain(status, data))
    return wait_operation(json.loads(data))


def wait_operation(operation):
    """Roblox traite l'import en arrière-plan : on attend la fin de l'opération."""
    path = operation.get("path") or f"operations/{operation.get('operationId')}"
    for _ in range(90):
        if operation.get("done"):
            if operation.get("error"):
                raise RuntimeError(f"Roblox a refusé le fichier : {operation['error']}")
            return operation.get("response", {}).get("assetId")
        time.sleep(3)
        status, data = roblox_api.request("GET", f"{API}/{path}")
        if status < 300:
            operation = json.loads(data)
        elif status == 429:
            time.sleep(6)
        elif status in (401, 403, 404):
            raise RuntimeError(explain(status, data))
    raise RuntimeError(f"L'opération {path} n'est pas terminée après 4 minutes : relancer plus tard.")


def upload(creator, key, rel_path, kind, description):
    path = os.path.join(ASSETS, rel_path)
    if kind == "model":
        return create_asset(creator, path, "Model", key, description, "model/fbx")
    if kind == "sound":
        return create_asset(creator, path, "Audio", key, description, "audio/ogg")
    mime = "image/jpeg" if path.endswith(".jpg") else "image/png"
    return create_asset(creator, path, "Image", key.replace("/", " "), description, mime)


def write_luau(manifest):
    lines = [
        "--[[",
        "\tGÉNÉRÉ par tools/upload_assets.py : ne pas modifier à la main.",
        "\tIds Roblox des modèles, images et sons du jeu (0 = pas encore envoyé).",
        "]]",
        "",
        "return {",
    ]
    for section, kind in (("Models", "model"), ("Images", "image"), ("Sons", "sound")):
        keys = [key for key, (_, file_kind, _) in FILES.items() if file_kind == kind]
        if not keys:
            lines.append(f"\t{section} = {{}},")
            continue
        lines.append(f"\t{section} = {{")
        for key in keys:
            asset_id = (manifest.get(key) or {}).get("id") or "0"
            lines.append(f"\t\t{key} = {asset_id},")
        lines.append("\t},")
    lines += ["}", ""]
    with open(OUTPUT, "w", encoding="utf-8", newline="\n") as file:
        file.write("\n".join(lines))
    print("écrit", os.path.relpath(OUTPUT, ROOT))


def write_models(manifest):
    """Écrit src/server/Map/Modeles.luau (taille et place de chaque modèle du décor) et
    assets/Surfaces.model.json (une SurfaceAppearance par modèle, rangée dans ServerStorage)."""
    lines = [
        "--[[",
        "\tGÉNÉRÉ par tools/upload_assets.py d'après les fiches de assets/models/decor : ne pas",
        "\tmodifier à la main. Pour chaque modèle 3D du décor : Taille en studs, Centre = milieu de son",
        "\tdessous dans le repère du meuble (sol à Y = 0, devant vers -Z).",
        "]]",
        "",
        "local v = Vector3.new",
        "",
        "return {",
    ]
    for key, sheet in SHEETS.items():
        size, center = (", ".join(f"{v:g}" for v in sheet[name]) for name in ("taille", "centre"))
        lines.append(f"\t{key} = {{ Taille = v({size}), Centre = v({center}) }},")
    children = []
    for key, sheet in {**PEOPLE, **SHEETS}.items():
        for name, path, maps in dressings(key, sheet):
            ids = {SURFACES[kind]: (manifest.get(f"{path}/{kind}") or {}).get("id") for kind in maps}
            if all(ids.values()):
                properties = {prop: f"rbxassetid://{asset_id}" for prop, asset_id in ids.items()}
                if sheet.get("alpha"):
                    properties["AlphaMode"] = sheet["alpha"]
                children.append({"Name": name, "ClassName": "SurfaceAppearance", "Properties": properties})
    lines += ["}", ""]
    with open(MODELES, "w", encoding="utf-8", newline="\n") as file:
        file.write("\n".join(lines))
    with open(SURFACES_FILE, "w", encoding="utf-8", newline="\n") as file:
        json.dump({"ClassName": "Folder", "Children": children}, file, indent=1, ensure_ascii=False)
        file.write("\n")
    print(f"écrit Modeles.luau ({len(SHEETS)} modèles) et Surfaces.model.json ({len(children)} habillages)")


def dump_json(value, indent=0):
    """JSON lisible comme default.project.json : listes courtes de nombres sur une ligne."""
    pad = "  " * indent
    if isinstance(value, dict):
        if not value:
            return "{}"
        items = [f'{pad}  {json.dumps(key, ensure_ascii=False)}: {dump_json(item, indent + 1)}' for key, item in value.items()]
        return "{\n" + ",\n".join(items) + f"\n{pad}}}"
    if isinstance(value, list):
        if all(not isinstance(item, (dict, list)) for item in value):
            return "[" + ", ".join(json.dumps(item, ensure_ascii=False) for item in value) + "]"
        items = [f"{pad}  {dump_json(item, indent + 1)}" for item in value]
        return "[\n" + ",\n".join(items) + f"\n{pad}]"
    return json.dumps(value, ensure_ascii=False)


def write_materials(manifest):
    """Écrit le nœud MaterialService de default.project.json : un MaterialVariant par matériau
    dont toutes les textures sont envoyées, et le remplacement du matériau de base."""
    with open(PROJECT, encoding="utf-8") as file:
        project = json.load(file)
    properties = {"Use2022Materials": True}
    node = {"$properties": properties}
    for name, material in MATERIALS.items():
        ids = {SURFACES[k]: (manifest.get(f"{name}/{k}") or {}).get("id") for k in material["maps"]}
        if not all(ids.values()):
            continue
        variant = {"BaseMaterial": material["base"], "StudsPerTile": material["studs"]}
        variant.update({prop: f"rbxassetid://{asset_id}" for prop, asset_id in ids.items()})
        # Rojo ne connaît pas MaterialPattern : MapService le règle d'après cet attribut.
        node[name] = {
            "$className": "MaterialVariant",
            "$properties": variant,
            "$attributes": {"Motif": material["motif"]},
        }
        if material["defaut"]:
            properties[f"{material['base']}Name"] = name
    if project["tree"].get("MaterialService") == node:
        return
    project["tree"]["MaterialService"] = node
    with open(PROJECT, "w", encoding="utf-8", newline="\n") as file:
        file.write(dump_json(project) + "\n")
    print("écrit", os.path.relpath(PROJECT, ROOT), f"({len(node) - 1} matériaux)")


def main():
    args = sys.argv[1:]
    unknown = [a for a in args if a.startswith("-") and a not in ("--set", "--offline", "--only")]
    if unknown:  # (« --help » ne doit rien envoyer)
        sys.exit(__doc__)
    manifest = load_manifest()
    if "--set" in args:
        for pair in args[args.index("--set") + 1 :]:
            key, _, value = pair.partition("=")
            if key not in FILES or not value.isdigit():
                sys.exit(f"--set attend CLÉ=ID avec CLÉ parmi : {', '.join(FILES)}")
            rel_path = FILES[key][0]
            manifest[key] = {"id": value, "sha256": sha256(os.path.join(ASSETS, rel_path)), "file": rel_path}
        save_manifest(manifest)
    elif "--offline" not in args:
        creator = roblox_api.creator()
        if not creator:
            sys.exit("Il manque CreatorUserId (ou CreatorGroupId) dans tools/roblox.json.")
        only = args[args.index("--only") + 1 :] if "--only" in args else None
        unknown = [key for key in only or [] if key not in FILES]
        if unknown:
            sys.exit(f"--only attend des clés parmi : {', '.join(FILES)} (inconnues : {', '.join(unknown)})")
        todo = []
        for key, (rel_path, kind, description) in FILES.items():
            if only and key.split("/")[0] not in only:
                continue
            digest = sha256(os.path.join(ASSETS, rel_path))
            entry = manifest.get(key)
            if entry and entry.get("sha256") == digest and entry.get("id"):
                continue
            todo.append((key, rel_path, kind, description, digest))
        print(f"{len(todo)} fichier(s) à envoyer")
        failures = []
        lock = threading.Lock()

        def send(item):
            key, rel_path, kind, description, digest = item
            try:
                asset_id = upload(creator, key, rel_path, kind, description)
            except (RuntimeError, OSError) as error:
                with lock:
                    failures.append(key)
                    print(f"X {key} : {error}", flush=True)
                return
            with lock:
                manifest[key] = {"id": str(asset_id), "sha256": digest, "file": rel_path}
                save_manifest(manifest)
                print(f"^ {key} -> {asset_id}", flush=True)

        with ThreadPoolExecutor(WORKERS) as pool:
            list(pool.map(send, todo))
        if failures:
            write_luau(manifest)
            write_models(manifest)
            write_materials(manifest)
            sys.exit(f"Échec pour {len(failures)} fichier(s) (relancer la commande) : {', '.join(failures)}")
    gone = [key for key in manifest if key not in FILES]
    if gone:
        for key in gone:
            del manifest[key]
        save_manifest(manifest)
        print(f"retirés du manifeste (fichiers disparus) : {', '.join(gone)}")
    write_luau(manifest)
    write_models(manifest)
    write_materials(manifest)


if __name__ == "__main__":
    main()
