"""
Téléchargement des modèles et des textures de Poly Haven (domaine public, CC0), gardés dans
~/.cache/moui-polyhaven. Chaque fichier est vérifié avec l'empreinte MD5 donnée par leur API.
Accès réseau : api.polyhaven.com et dl.polyhaven.org.

    import polyhaven
    polyhaven.model("GothicCabinet_01")                    -> chemin du .gltf (textures 1k)
    polyhaven.texture("dark_wood", "Diffuse", res="2k")    -> chemin de l'image .jpg
"""

import hashlib
import json
import os
import urllib.request

CACHE = os.path.join(os.path.expanduser("~"), ".cache", "moui-polyhaven")
API = "https://api.polyhaven.com/files/"
HOSTS = ("https://dl.polyhaven.org/", "https://api.polyhaven.com/")


def _get(url):
    if not url.startswith(HOSTS):
        raise ValueError(f"adresse inattendue : {url}")
    error = None
    for _ in range(4):
        try:
            request = urllib.request.Request(url, headers={"User-Agent": "moui-decor/1.0"})
            with urllib.request.urlopen(request, timeout=90) as reply:
                return reply.read()
        except OSError as failure:
            error = failure
    raise error


def _save(entry, path):
    if os.path.exists(path):
        return path
    data = _get(entry["url"])
    if entry.get("md5") and hashlib.md5(data).hexdigest() != entry["md5"]:
        raise RuntimeError(f"{entry['url']} : empreinte différente de celle de Poly Haven")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    partial = f"{path}.{os.getpid()}"
    with open(partial, "wb") as file:
        file.write(data)
    os.replace(partial, path)
    return path


def files(name):
    """Liste des fichiers d'un modèle ou d'une texture (réponse de l'API, gardée)."""
    path = os.path.join(CACHE, "api", name + ".json")
    if not os.path.exists(path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        data = _get(API + name)
        with open(f"{path}.{os.getpid()}", "wb") as file:
            file.write(data)
        os.replace(f"{path}.{os.getpid()}", path)
    with open(path, encoding="utf-8") as file:
        return json.load(file)


def model(name, res="1k"):
    folder = os.path.join(CACHE, "modeles", f"{name}_{res}")
    entry = files(name)["gltf"][res]["gltf"]
    for relative, item in entry["include"].items():
        path = os.path.normpath(os.path.join(folder, relative))
        if not path.startswith(folder + os.sep):
            raise ValueError(f"chemin inattendu : {relative}")
        _save(item, path)
    return _save(entry, os.path.join(folder, "modele.gltf"))


def texture(name, kind="Diffuse", res="1k"):
    """kind : Diffuse, Rough, Displacement, nor_gl, AO, Metal. None si elle n'existe pas."""
    listing = files(name)
    if kind == "Diffuse" and kind not in listing:
        # Quelques tissus existent en plusieurs couleurs (« col_1 », « col_2 »...).
        kind = next((k for k in listing if k.lower().startswith(("col", "diff"))), kind)
    if kind not in listing:
        return None
    entry = listing[kind][res]
    entry = entry.get("jpg") or entry["png"]
    ext = os.path.splitext(entry["url"])[1]
    return _save(entry, os.path.join(CACHE, "textures", f"{name}_{kind}_{res}{ext}"))
