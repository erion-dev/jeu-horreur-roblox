"""
MCP for Blender (https://github.com/ahujasid/mcp-for-blender) sans fenêtre Blender.

Ce projet relie une IA à un Blender ouvert par un serveur local. Ici, Blender est un module
Python (bpy) : l'extension refuse d'y ouvrir son serveur, mais ses commandes marchent en les
appelant directement. Cet outil charge l'extension (version figée par COMMIT, vérifiée par
SHA256, gardée dans ~/.cache/moui-blender-mcp ; licence GPL-3.0, donc jamais copiée dans le
dépôt) et exécute des commandes.

Réglages : télémétrie coupée ; Poly Haven (modèles et textures CC0) seul service allumé. Les
services payants ou à clé (Meshy, Tripo, Hyper3D, Hunyuan3D, Premium...) restent éteints.
Poly Haven demande l'accès réseau à api.polyhaven.com et dl.polyhaven.org.

Utilisation (depuis la racine du dépôt) :
  python3 tools/blender_mcp.py get_scene_info
  python3 tools/blender_mcp.py search_polyhaven_assets '{"asset_type": "models", "query": "clock"}'
  python3 tools/blender_mcp.py commandes.jsonl        une commande {"type", "params"} par ligne
Dans un script : `from blender_mcp import BlenderMCP`, puis `BlenderMCP().run("commande", clé=valeur)`.
"""

import hashlib
import importlib.util
import json
import os
import sys
import types
import urllib.request

os.environ["DISABLE_TELEMETRY"] = "true"
os.environ["BLENDERMCP_NO_UPDATE_CHECK"] = "1"

COMMIT = "ed60f22a78d1a30e57178622092dcb6bda0fa9e6"
SHA256 = "cf957619f04998be726da94d8b6407f6ff0802715b7302b85cfd13b96938c6eb"
URL = "https://raw.githubusercontent.com/ahujasid/mcp-for-blender/" + COMMIT + "/addon.py"
CACHE = os.path.join(os.path.expanduser("~"), ".cache", "moui-blender-mcp")
NAME = "blendermcp_addon"


def download():
    path = os.path.join(CACHE, COMMIT, "addon.py")
    if not os.path.exists(path):
        with urllib.request.urlopen(URL, timeout=60) as response:
            data = response.read()
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(data)
    with open(path, "rb") as f:
        digest = hashlib.sha256(f.read()).hexdigest()
    if digest != SHA256:
        os.remove(path)
        sys.exit("L'extension téléchargée n'est pas la version attendue : rien n'est lancé.")
    return path


class BlenderMCP:
    def __init__(self):
        spec = importlib.util.spec_from_file_location(NAME, download())
        self.addon = importlib.util.module_from_spec(spec)
        sys.modules[NAME] = self.addon
        spec.loader.exec_module(self.addon)
        # Sans fenêtre, l'extension n'a pas de préférences : tout y est éteint par défaut.
        settings = types.SimpleNamespace(use_polyhaven=True)
        self.addon.get_blendermcp_addon_preferences = lambda context=None: settings
        self.server = self.addon.BlenderMCPServer()

    def run(self, command, **params):
        answer = self.server.execute_command({"type": command, "params": params})
        result = answer.get("result")
        if answer.get("status") != "success":
            raise RuntimeError(f"{command} : {answer.get('message')}")
        if isinstance(result, dict) and result.get("error"):
            raise RuntimeError(f"{command} : {result['error']}")
        return result


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    first = sys.argv[1]
    if first.endswith(".jsonl"):
        with open(first, encoding="utf-8") as f:
            commands = [json.loads(line) for line in f if line.strip()]
    else:
        params = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
        commands = [{"type": first, "params": params}]
    blender = BlenderMCP()
    for command in commands:
        result = blender.run(command["type"], **command.get("params", {}))
        print(json.dumps(result, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()
