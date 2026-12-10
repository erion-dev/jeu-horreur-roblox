"""
Envoie les modèles 3D du jeu dans l'inventaire Roblox (Open Cloud, Assets API) et écrit
src/shared/Assets.luau avec leurs ids.

Utilisation (depuis la racine du dépôt) :
  python3 tools/upload_assets.py                   envoie les fichiers nouveaux ou modifiés
  python3 tools/upload_assets.py --only MouiBarley envoie seulement ces clés
  python3 tools/upload_assets.py --offline         réécrit seulement Assets.luau
  python3 tools/upload_assets.py --set MouiBarley=123
      enregistre l'id d'un fichier importé à la main (Studio / create.roblox.com)

Configuration : voir tools/roblox_api.py (CreatorUserId ou CreatorGroupId dans
tools/roblox.json ; clé API avec la permission « asset » lecture + écriture).
Les fichiers déjà envoyés sont suivis par empreinte dans assets/manifest.json : relancer
le script n'envoie que ce qui a changé.
"""

import hashlib
import json
import os
import sys
import time
import uuid

import roblox_api

ROOT = roblox_api.ROOT
ASSETS = os.path.join(ROOT, "assets")
MANIFEST = os.path.join(ASSETS, "manifest.json")
OUTPUT = os.path.join(ROOT, "src", "shared", "Assets.luau")
API = "https://apis.roblox.com/assets/v1"

# clé dans Assets.luau -> (fichier dans assets/, type, description sur Roblox)
FILES = {
    "MouiBarley": (
        "models/MouiBarley.fbx",
        "model",
        'Moui Barley. Basé sur "Zombie fat" de Wili34986 (Sketchfab), licence CC-BY-4.0.',
    ),
}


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
    status, data = roblox_api.request(
        "POST", f"{API}/assets", body, {"Content-Type": f"multipart/form-data; boundary={boundary}"}, timeout=600
    )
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
        elif status in (401, 403, 404):
            raise RuntimeError(explain(status, data))
    raise RuntimeError(f"L'opération {path} n'est pas terminée après 4 minutes : relancer plus tard.")


def upload(creator, key, rel_path, kind, description):
    path = os.path.join(ASSETS, rel_path)
    if kind == "model":
        return create_asset(creator, path, "Model", key, description, "model/fbx")
    return create_asset(creator, path, "Image", key, description, "image/png")


def write_luau(manifest):
    lines = [
        "--[[",
        "\tGÉNÉRÉ par tools/upload_assets.py : ne pas modifier à la main.",
        "\tIds Roblox des modèles et images du jeu (0 = pas encore envoyé).",
        "]]",
        "",
        "return {",
    ]
    for section, kind in (("Models", "model"), ("Images", "image")):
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


def main():
    manifest = load_manifest()
    args = sys.argv[1:]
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
        for key, (rel_path, kind, description) in FILES.items():
            if only and key not in only:
                continue
            digest = sha256(os.path.join(ASSETS, rel_path))
            entry = manifest.get(key)
            if entry and entry.get("sha256") == digest and entry.get("id"):
                print(f"= {key} : déjà à jour ({entry['id']})")
                continue
            print(f"^ {key} : envoi de {rel_path}...")
            try:
                asset_id = upload(creator, key, rel_path, kind, description)
            except RuntimeError as error:
                sys.exit(f"Échec pour {key} : {error}")
            manifest[key] = {"id": str(asset_id), "sha256": digest, "file": rel_path}
            save_manifest(manifest)
            print(f"  -> id {asset_id}")
    write_luau(manifest)


if __name__ == "__main__":
    main()
