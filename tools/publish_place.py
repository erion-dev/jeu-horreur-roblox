"""
Construit le jeu avec Rojo et l'envoie sur Roblox (Open Cloud), sans passer par Studio.

Utilisation (depuis la racine du dépôt) :
  python3 tools/publish_place.py --dry-run     construit seulement, montre ce qui serait envoyé
  python3 tools/publish_place.py               envoie une version ENREGISTRÉE (pas en ligne)
  python3 tools/publish_place.py --publish     envoie et PUBLIE (en ligne pour les joueurs)
  python3 tools/publish_place.py --file x.rbxl envoie un fichier de jeu existant

Univers et lieu : UniverseId et PlaceId dans tools/roblox.json (sans PlaceId : le lieu
principal de l'univers). Clé API : voir tools/roblox_api.py, permission
« universe-places » écriture.

Point d'accès Open Cloud :
  POST https://apis.roblox.com/universes/v1/{universeId}/places/{placeId}/versions
       ?versionType=Saved|Published   contenu : le fichier du jeu -> { "versionNumber": n }

Attention : une version publiée remplace le jeu en ligne. Tout est reconstruit depuis src/
par Rojo : ce qui a été modifié à la main dans Studio (et pas dans le code) est écrasé.
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import time

import roblox_api

ROOT = roblox_api.ROOT
BUILD = os.path.join(ROOT, "build", "MouiBarley.rbxl")  # build/ n'est pas versionné
API = "https://apis.roblox.com/universes/v1/{universe}/places/{place}/versions?versionType={mode}"
UNIVERSE_API = "https://apis.roblox.com/cloud/v2/universes/{universe}"

HINTS = {
    401: roblox_api.AUTH_HINT,
    403: roblox_api.AUTH_HINT,
    404: "mauvais UniverseId ou PlaceId dans tools/roblox.json",
    409: "le jeu est en cours de publication ailleurs, réessayer dans un moment",
}


def root_place(universe):
    status, data = roblox_api.request("GET", UNIVERSE_API.format(universe=universe), timeout=30)
    if status < 300:
        root = json.loads(data).get("rootPlace") or ""
        if root.rsplit("/", 1)[-1].isdigit():
            return int(root.rsplit("/", 1)[-1])
    sys.exit(f"Lieu principal introuvable (HTTP {status}) : mettre PlaceId dans tools/roblox.json.")


def build():
    rojo = shutil.which("rojo")
    if not rojo:
        sys.exit("Rojo n'est pas installé (rokit install), ou passer --file avec un jeu déjà construit.")
    os.makedirs(os.path.dirname(BUILD), exist_ok=True)
    subprocess.run([rojo, "build", "-o", BUILD], cwd=ROOT, check=True)
    return BUILD


def upload(universe, place, mode, path):
    """Renvoie (numéro de version, None) ou (None, erreur lisible)."""
    with open(path, "rb") as file:
        body = file.read()
    content_type = "application/xml" if path.endswith(".rbxlx") else "application/octet-stream"
    url = API.format(universe=universe, place=place, mode=mode)
    for attempt in range(4):
        status, data = roblox_api.request("POST", url, body, {"Content-Type": content_type}, timeout=300)
        if status < 300:
            return json.loads(data).get("versionNumber"), None
        if status in (429, 409) and attempt < 3:
            time.sleep(3 * (attempt + 1))
            continue
        hint = HINTS.get(status, "")
        return None, f"HTTP {status} : {data.decode(errors='replace')[:300]}" + (f"\n  -> {hint}" if hint else "")
    return None, "trop d'essais"


def main():
    parser = argparse.ArgumentParser(description="Construit le jeu et l'envoie sur Roblox (Open Cloud).")
    parser.add_argument("--publish", action="store_true", help="publier en ligne (par défaut : version enregistrée)")
    parser.add_argument("--file", help="envoyer ce fichier de jeu au lieu d'en construire un")
    parser.add_argument("--dry-run", action="store_true", help="construire et montrer le plan, sans rien envoyer")
    args = parser.parse_args()

    path = os.path.abspath(args.file) if args.file else build()
    universe = roblox_api.setting("UniverseId")
    if not universe:
        sys.exit("Il manque UniverseId dans tools/roblox.json.")
    mode = "Published" if args.publish else "Saved"
    size = os.path.getsize(path) / 1024
    if args.dry_run:
        place = roblox_api.setting("PlaceId") or "<lieu principal>"
        print(f"Enverrait {path} ({size:.0f} Ko) vers l'univers {universe}, lieu {place}, en {mode}.")
        return

    place = roblox_api.setting("PlaceId") or root_place(universe)
    print(f"Envoi de {os.path.basename(path)} ({size:.0f} Ko) vers l'univers {universe}, lieu {place}, en {mode}...")
    version, error = upload(universe, place, mode, path)
    if error:
        sys.exit(f"Échec : {error}")
    state = "EN LIGNE pour les joueurs" if args.publish else "enregistrée, pas en ligne"
    print(f"Terminé : version {version} ({state}).")


if __name__ == "__main__":
    main()
