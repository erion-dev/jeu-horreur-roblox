"""Crée (ou met à jour) les produits de développeur de la boutique du jeu (« l'économat »).

    python3 tools/create_products.py            # crée ceux qui manquent (rien ne coûte de Robux)
    python3 tools/create_products.py --maj      # remet aussi description, prix et icône des autres
    python3 tools/create_products.py --liste    # montre seulement ce qui existe

Les articles viennent de Config.Boutique (exportés par `lune run dev/tests/boutique.test.luau
fichier.json`) ; l'icône de chaque produit est `assets/boutique/<Clé>.png` si elle existe
(python3 tools/gen_boutique.py). En jeu, ShopService reconnaît chaque produit par son nom :
aucun id à recopier.

API Open Cloud « developer-products » v2 (BÊTA) : la clé (variable ROBLOX_API_KEY) doit avoir
les permissions developer-product:read et developer-product:write sur le jeu. Sans elles,
l'outil explique quoi faire (ajouter la permission à la clé, ou créer les produits à la main).
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unicodedata
import uuid

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import roblox_api

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
API = "https://apis.roblox.com/developer-products/v2/universes/{universe}/developer-products"
ICONS = os.path.join(ROOT, "assets", "boutique")

SCOPE_HELP = """La clé API n'a pas la permission des produits de développeur.
Deux façons de faire (aucune ne coûte de Robux) :
  1. Sur create.roblox.com > Open Cloud > Clés API > ta clé > Ajouter un système d'API :
     « developer-product » (lecture + écriture) pour le jeu Moui Barley, puis Enregistrer.
     Ensuite : python3 tools/create_products.py
  2. Ou à la main : create.roblox.com > Moui Barley > Monétisation > Produits de
     développeur > Créer, avec exactement ces noms (le jeu les reconnaît par leur nom) :"""


def normalize(name):
    """Comme Boutique.normalize : sans accents, espaces ni ponctuation, en minuscules."""
    text = unicodedata.normalize("NFKD", name.replace("œ", "oe").replace("Œ", "oe"))
    return "".join(c.lower() for c in text if c.isascii() and c.isalnum())


def articles():
    lune = shutil.which("lune")
    if not lune:
        sys.exit("lune introuvable : il exporte les articles de Config.Boutique.")
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "articles.json")
        subprocess.run([lune, "run", "dev/tests/boutique.test.luau", path], cwd=ROOT, check=True)
        with open(path, encoding="utf-8") as f:
            return json.load(f)


def multipart(fields, image=None):
    boundary = uuid.uuid4().hex
    parts = []
    for name, value in fields.items():
        parts.append(
            f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n'.encode()
        )
    if image:
        with open(image, "rb") as f:
            data = f.read()
        parts.append(
            f'--{boundary}\r\nContent-Disposition: form-data; name="imageFile"; '
            f'filename="{os.path.basename(image)}"\r\nContent-Type: image/png\r\n\r\n'.encode()
            + data
            + b"\r\n"
        )
    parts.append(f"--{boundary}--\r\n".encode())
    return b"".join(parts), {"Content-Type": f"multipart/form-data; boundary={boundary}"}


def show_manual(items):
    print(SCOPE_HELP)
    for a in items:
        icon = os.path.join(ICONS, f"{a['Cle']}.png")
        extra = f"   icône : assets/boutique/{a['Cle']}.png" if os.path.exists(icon) else ""
        print(f"     - « {a['Nom']} », {a['Prix']} Robux : {a['Description']}{extra}")


def existing(base):
    found, token = [], None
    while True:
        url = f"{base}/creator?pageSize=50" + (f"&pageToken={token}" if token else "")
        code, body = roblox_api.request("GET", url)
        if code != 200:
            return code, body
        data = json.loads(body)
        found += data.get("developerProducts") or []
        token = data.get("nextPageToken")
        if not token:
            return 200, found


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--maj", action="store_true", help="met aussi à jour les produits existants")
    ap.add_argument("--liste", action="store_true", help="montre seulement les produits du jeu")
    args = ap.parse_args()

    universe = roblox_api.setting("UniverseId")
    if not universe:
        sys.exit("UniverseId manquant (tools/roblox.json).")
    items = articles()
    base = API.format(universe=universe)
    code, products = existing(base)
    if code in (401, 403):
        if b"Scope" in products or b"scope" in products:
            show_manual(items)
            sys.exit(2)
        sys.exit(f"Erreur {code} : {roblox_api.AUTH_HINT}")
    if code != 200:
        sys.exit(f"Liste des produits : erreur {code} : {products[:300]!r}")

    by_name = {normalize(p.get("name", "")): p for p in products}
    for a in items:
        product = by_name.get(normalize(a["Nom"])) or by_name.get(normalize(a["Cle"]))
        icon = os.path.join(ICONS, f"{a['Cle']}.png")
        icon = icon if os.path.exists(icon) else None
        if args.liste:
            state = f"id {product['productId']}" if product else "à créer"
            print(f"{a['Nom']} : {state}")
            continue
        fields = {
            "name": a["Nom"],
            "description": a["Description"],
            "price": str(a["Prix"]),
            "isForSale": "true",
        }
        if product and not args.maj:
            print(f"{a['Nom']} : existe déjà (id {product['productId']}).")
            continue
        body, headers = multipart(fields, icon)
        if product:
            url, method = f"{base}/{product['productId']}", "PATCH"
        else:
            url, method = base, "POST"
        code, answer = roblox_api.request(method, url, body, headers)
        if code in (200, 201, 204):
            made = json.loads(answer) if answer else {}
            pid = made.get("productId") or (product or {}).get("productId")
            verb = "mis à jour" if product else "créé"
            print(f"{a['Nom']} : {verb} (id {pid}){' avec son icône' if icon else ''}.")
        elif code in (401, 403):
            show_manual(items)
            sys.exit(2)
        else:
            print(f"{a['Nom']} : erreur {code} : {answer[:300]!r}")
        time.sleep(0.5)  # 3 requêtes par seconde au plus


if __name__ == "__main__":
    main()
