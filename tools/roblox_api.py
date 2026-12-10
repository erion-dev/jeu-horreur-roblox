"""
Petits outils partagés par upload_assets.py et publish_place.py (Roblox Open Cloud).

Identifiants (pas secrets) : tools/roblox.json, ou variables d'environnement
ROBLOX_CREATOR_USER_ID, ROBLOX_CREATOR_GROUP_ID, ROBLOX_UNIVERSE_ID, ROBLOX_PLACE_ID.
Clé API : ROBLOX_API_KEY (variable d'environnement, sinon .env à la racine, non versionné).
Dans une session cloud, la clé est un secret réseau ajouté par le proxy : sans clé locale,
on envoie un texte de remplacement que le proxy remplace par la vraie clé.
La clé n'est jamais affichée, journalisée ni écrite par ces scripts.
"""

import json
import os
import urllib.error
import urllib.request

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
IDS_FILE = os.path.join(ROOT, "tools", "roblox.json")
PLACEHOLDER = "proxy-injected"

ENV_NAMES = {
    "CreatorUserId": "ROBLOX_CREATOR_USER_ID",
    "CreatorGroupId": "ROBLOX_CREATOR_GROUP_ID",
    "UniverseId": "ROBLOX_UNIVERSE_ID",
    "PlaceId": "ROBLOX_PLACE_ID",
}


def read_dotenv():
    values = {}
    path = os.path.join(ROOT, ".env")
    if os.path.exists(path):
        with open(path, encoding="utf-8") as file:
            for line in file:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    name, value = line.split("=", 1)
                    values[name.strip()] = value.strip().strip('"')
    return values


def setting(name):
    """Identifiant non secret : variable d'environnement, puis .env, puis tools/roblox.json."""
    env_name = ENV_NAMES[name]
    value = os.environ.get(env_name) or read_dotenv().get(env_name)
    if not value and os.path.exists(IDS_FILE):
        with open(IDS_FILE, encoding="utf-8") as file:
            value = str(json.load(file).get(name) or "")
    return value.strip() if value else ""


def api_key():
    key = os.environ.get("ROBLOX_API_KEY") or read_dotenv().get("ROBLOX_API_KEY")
    return key.strip() if key else PLACEHOLDER


def creator():
    group = setting("CreatorGroupId")
    if group:
        return {"groupId": group}
    user = setting("CreatorUserId")
    if user:
        return {"userId": user}
    return None


def request(method, url, body=None, headers=None, timeout=120):
    """Renvoie (code HTTP, contenu). Ne lève pas d'exception sur une erreur HTTP."""
    req = urllib.request.Request(url, data=body, method=method)
    req.add_header("x-api-key", api_key())
    for name, value in (headers or {}).items():
        req.add_header(name, value)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.read()


AUTH_HINT = (
    "clé API refusée : vérifier qu'elle existe encore, qu'elle a la bonne permission "
    "(asset lecture + écriture, universe-places écriture) et qu'aucune restriction d'IP ne bloque. "
    "Dans une session cloud, la clé enregistrée n'est prise en compte que dans une nouvelle session."
)
