"""
Moui Barley : modèle 3D complet (Blender en module Python).

  python3 tools/gen_moui.py                          -> assets/models/MouiBarley.fbx (+ .json, textures)
  python3 tools/gen_moui.py --apercu dossier [--haut] -> images d'aperçu

Corps : tools/moui_corps.py (MakeHuman, CC0) ; peau sculptée et peinte : tools/moui_peau.py ;
dents : « Human Base Meshes » de Blender (CC0), tordues et cassées ici.
"""

import argparse
import json
import os
import sys
import tempfile
import time

import bpy  # isort: skip (avant bmesh et mathutils)
import apercu_moui
import atelier
import bmesh
import moui_corps
import moui_peau
import moui_tenue
import numpy as np
import polyhaven
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SORTIE = os.path.join(ROOT, "assets", "models", "MouiBarley.fbx")
FICHE = os.path.join(ROOT, "assets", "models", "MouiBarley.json")
TEXTURES = os.path.join(ROOT, "assets", "textures", "moui")
AJOUTES = ["Cles", "OeilG", "OeilD"]  # os absents de moui_corps : trousseau de clés, globes des yeux
FINESSE = 3  # la peau sculptée a 64 fois plus de faces que le modèle du jeu


def objet(nom, verts, faces, uvs=None):
    """faces : [(sommet, texture)…] ou [sommet…]."""
    couples = isinstance(faces[0][0], (tuple, list))
    sommets = [[v for v, _ in f] for f in faces] if couples else faces
    utiles = sorted({v for f in sommets for v in f})
    rang = {v: i for i, v in enumerate(utiles)}
    mesh = bpy.data.meshes.new(nom)
    mesh.from_pydata(np.asarray(verts)[utiles].tolist(), [], [[rang[v] for v in f] for f in sommets])
    if couples and uvs is not None:
        plan = mesh.uv_layers.new(name="UVMap")
        plan.data.foreach_set("uv", np.array([uvs[t] for f in faces for _, t in f], dtype=np.float32).ravel())
    mesh.shade_smooth()
    obj = bpy.data.objects.new(nom, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj, utiles


def lire(mesh, champ, n=3, quoi="vertices"):
    donnees = getattr(mesh, quoi)
    a = np.empty(len(donnees) * n, dtype=np.float32)
    donnees.foreach_get(champ, a)
    return a.reshape(-1, n).astype(float) if n > 1 else a.astype(float)


def ecrire(mesh, p):
    mesh.vertices.foreach_set("co", np.asarray(p, dtype=np.float32).ravel())
    mesh.update()


def appliquer(obj):
    bpy.context.view_layer.objects.active = obj
    for mod in list(obj.modifiers):
        with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj]):
            bpy.ops.object.modifier_apply(modifier=mod.name)


def subdiviser(obj, niveaux):
    mod = obj.modifiers.new("Fin", "SUBSURF")
    mod.levels = mod.render_levels = niveaux
    mod.uv_smooth = "NONE"
    appliquer(obj)
    obj.data.shade_smooth()


def voisins(mesh):
    aretes = np.empty(len(mesh.edges) * 2, dtype=np.int32)
    mesh.edges.foreach_get("vertices", aretes)
    a, b = aretes.reshape(-1, 2).T
    de, vers = np.concatenate([a, b]), np.concatenate([b, a])
    return de, vers, np.maximum(np.bincount(de, minlength=len(mesh.vertices)), 1)


def lisser(valeur, liens, tours):
    de, vers, compte = liens
    for _ in range(tours):
        valeur = 0.5 * valeur + 0.5 * np.bincount(de, valeur[vers], len(compte)) / compte
    return valeur


def creux_de(mesh, liens):
    """0 (à plat ou en bosse) → 1 (au fond d'un pli), à deux échelles."""
    p, n = lire(mesh, "co"), lire(mesh, "vector", quoi="vertex_normals")
    de, vers, compte = liens
    total = 0
    for tours, force in ((1, 14), (14, 3.2)):
        q = np.stack([lisser(p[:, k], liens, tours) for k in range(3)], 1)
        longueur = np.bincount(de, np.linalg.norm(p[de] - p[vers], axis=1), len(compte)) / compte
        total = total + np.clip(((q - p) * n).sum(1) / longueur * force / tours**0.5, 0, 1)
    return np.clip(lisser(total, liens, 2), 0, 1)


def deplier(obj, parties=1):
    """Range les morceaux de texture de MakeHuman dans l'image (une image par matière)."""
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    for k in range(parties):
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.reveal()
        bpy.ops.mesh.select_all(action="DESELECT")
        bpy.ops.object.mode_set(mode="OBJECT")
        for p in obj.data.polygons:
            p.select = parties == 1 or p.material_index == k
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.context.scene.tool_settings.use_uv_select_sync = True
        bpy.ops.uv.average_islands_scale()
        bpy.ops.uv.pack_islands(rotate=True, margin=0.004)
        bpy.ops.object.mode_set(mode="OBJECT")


def peau(corps):
    """Peau visible en haute définition (sculptée, peinte) : (objet, le même sans les
    subdivisions, sommets d'origine, os de chaque sommet). Les premiers
    sommets de l'objet sont ceux d'origine. Le calcul (40 s) est gardé dans le cache."""
    taille = corps.os["Bassin"][2] - 0.35
    faces = []
    for f in corps.groupes["body"]:
        ix = [v for v, _ in f]
        noms = corps.principal[ix]
        if any(n.startswith(("Jambe", "Pied")) for n in noms):
            continue
        if all(n.startswith(("Cuisse", "Bassin")) for n in noms) and corps.verts[ix][:, 2].max() < taille:
            continue
        faces.append(f)
    obj, utiles = objet("Peau", corps.verts, faces, corps.uvs)
    mesh = obj.data
    part = corps.poids[utiles][:, [moui_corps.NOMS.index("Tete"), moui_corps.NOMS.index("Machoire")]].sum(1)
    mesh.attributes.new("PartTete", "FLOAT", "POINT").data.foreach_set("value", part.astype(np.float32))
    # Deux morceaux, chacun avec sa texture : le visage (tête) et le corps.
    tete = [float(np.mean([part[v] for v in p.vertices])) > 0.5 for p in mesh.polygons]
    mesh.materials.append(None)
    mesh.materials.append(None)
    mesh.polygons.foreach_set("material_index", [0 if t else 1 for t in tete])
    deplier(obj, 2)
    simple = obj.copy()
    simple.data = mesh.copy()
    simple.name = "PeauJeu"
    subdiviser(obj, FINESSE)
    mesh = obj.data
    cle = moui_corps.empreinte(moui_corps.__file__, moui_peau.__file__)
    cache = os.path.join(moui_corps.CACHE, f"peau-{FINESSE}-{cle}.npz")
    if os.path.exists(cache):
        with np.load(cache) as fait:
            p, couleur, rugosite, zone = (fait[k] for k in ("p", "couleur", "rugosite", "zone"))
        ecrire(mesh, p)
    else:
        p, n = lire(mesh, "co"), lire(mesh, "vector", quoi="vertex_normals")
        part = lire(mesh.attributes["PartTete"], "value", 1, "data")
        # Os dominant de chaque sommet fin : celui du sommet d'origine le plus proche.
        arbre = KDTree(len(utiles))
        for i, v in enumerate(utiles):
            arbre.insert(Vector(corps.verts[v]), i)
        arbre.balance()
        proche = np.array([arbre.find(q)[1] for q in p.tolist()])
        zone = corps.principal[np.array(utiles)][proche]
        bvh = BVHTree.FromObject(obj, bpy.context.evaluated_depsgraph_get())

        def toucher(q):
            r = bvh.find_nearest(Vector(q))
            return np.array(r[0]) if r[0] else np.asarray(q)

        def lancer(o, d):
            r = bvh.ray_cast(Vector(o), Vector(d))
            return np.array(r[0]) if r[0] else None

        cuir = moui_peau.Peau(p, n, zone, part, corps, toucher, lancer)
        cuir.tete()
        cuir.corps_entier()
        p = p + n * cuir.relief[:, None]
        ecrire(mesh, p)
        couleur, rugosite = cuir.couleurs(creux_de(mesh, voisins(mesh)))
        np.savez(
            cache,
            zone=zone.astype(str),
            p=p.astype(np.float32),
            couleur=couleur.astype(np.float32),
            rugosite=rugosite.astype(np.float32),
        )
    attribut = mesh.attributes.new("Couleur", "FLOAT_COLOR", "POINT")
    attribut.data.foreach_set(
        "color", np.concatenate([couleur, rugosite[:, None]], 1).astype(np.float32).ravel()
    )
    return obj, simple, utiles, zone


def matiere_peau():
    """Matière de la peau fine : couleurs des sommets, pores et ridules en relief."""
    mat = bpy.data.materials.new("PeauFine")
    mat.use_nodes = True
    arbre = mat.node_tree
    nodes, links = arbre.nodes, arbre.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    attribut = nodes.new("ShaderNodeAttribute")
    attribut.attribute_name = "Couleur"
    lieu = nodes.new("ShaderNodeNewGeometry")

    def texture(genre, echelle, detail=3.0):
        t = nodes.new(genre)
        links.new(lieu.outputs["Position"], t.inputs["Vector"])
        t.inputs["Scale"].default_value = echelle
        if "Detail" in t.inputs:
            t.inputs["Detail"].default_value = detail
        return t

    def calcul(op, a, b):
        m = nodes.new("ShaderNodeMath")
        m.operation = op
        for entree, valeur in zip(m.inputs, (a, b)):
            if isinstance(valeur, (int, float)):
                entree.default_value = valeur
            else:
                links.new(valeur, entree)
        return m.outputs[0]

    pores = texture("ShaderNodeTexVoronoi", 85.0)
    pores.feature = "DISTANCE_TO_EDGE"
    ridules = texture("ShaderNodeTexVoronoi", 30.0)
    ridules.feature = "DISTANCE_TO_EDGE"
    grain = texture("ShaderNodeTexNoise", 45.0, 6.0)
    relief = calcul(
        "ADD",
        calcul("MULTIPLY", calcul("MINIMUM", pores.outputs["Distance"], 0.12), 2.2),
        calcul("MULTIPLY", calcul("MINIMUM", ridules.outputs["Distance"], 0.07), 3.0),
    )
    relief = calcul("ADD", relief, calcul("MULTIPLY", grain.outputs[0], 0.7))
    bosse = nodes.new("ShaderNodeBump")
    bosse.inputs["Strength"].default_value = 0.55
    bosse.inputs["Distance"].default_value = 0.012
    links.new(relief, bosse.inputs["Height"])
    # La couleur varie avec le grain ; les pores retiennent un peu de crasse.
    ton = calcul(
        "ADD",
        calcul("MULTIPLY", grain.outputs[0], 0.5),
        calcul("MULTIPLY", calcul("MINIMUM", pores.outputs["Distance"], 0.1), 1.6),
    )
    ton = calcul("ADD", ton, 0.62)
    produit = nodes.new("ShaderNodeVectorMath")
    produit.operation = "SCALE"
    links.new(attribut.outputs["Color"], produit.inputs[0])
    links.new(ton, produit.inputs["Scale"])
    links.new(produit.outputs[0], bsdf.inputs["Base Color"])
    links.new(attribut.outputs["Alpha"], bsdf.inputs["Roughness"])
    links.new(bosse.outputs[0], bsdf.inputs["Normal"])
    return mat


def matiere_sommets(nom, brillant=0.0):
    """Matière simple : couleur et rugosité des sommets."""
    mat = bpy.data.materials.new(nom)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    attribut = nodes.new("ShaderNodeAttribute")
    attribut.attribute_name = "Couleur"
    links.new(attribut.outputs["Color"], bsdf.inputs["Base Color"])
    links.new(attribut.outputs["Alpha"], bsdf.inputs["Roughness"])
    bsdf.inputs["Coat Weight"].default_value = brillant
    return mat


def matiere_yeux(chemin):
    mat = bpy.data.materials.new("Moui_Yeux")
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(chemin)
    tex.image.pack()
    links.new(tex.outputs[0], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.12
    return mat


def matiere_toile():
    """Toile de travail sombre, délavée aux genoux, crasseuse et tachée vers le haut."""
    mat = bpy.data.materials.new("Toile")
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    lieu = nodes.new("ShaderNodeNewGeometry")

    def noeud(genre, entrees=(), **champs):
        n = nodes.new(genre)
        for k, v in champs.items():
            setattr(n, k, v)
        for k, v in entrees:
            if isinstance(v, bpy.types.NodeSocket):
                links.new(v, n.inputs[k])
            else:
                n.inputs[k].default_value = v
        return n

    def calcul(op, a, b):
        return noeud("ShaderNodeMath", ((0, a), (1, b)), operation=op).outputs[0]

    def rampe(v, a, b):
        return noeud(
            "ShaderNodeMapRange",
            (("Value", v), ("From Min", a), ("From Max", b)),
            interpolation_type="SMOOTHSTEP",
        ).outputs[0]

    def nuage(echelle, detail=6, tordu=0.0):
        return noeud(
            "ShaderNodeTexNoise",
            (
                ("Vector", lieu.outputs["Position"]),
                ("Scale", echelle),
                ("Detail", detail),
                ("Distortion", tordu),
            ),
        ).outputs[0]

    def melange(f, a, b):
        n = noeud("ShaderNodeMix", data_type="RGBA")
        for k, v in ((0, f), (6, a), (7, b)):
            if isinstance(v, bpy.types.NodeSocket):
                links.new(v, n.inputs[k])
            else:
                n.inputs[k].default_value = v if k == 0 else (*v, 1)
        return n.outputs[2]

    echelle = noeud(
        "ShaderNodeMapping", (("Vector", lieu.outputs["Position"]), ("Scale", (0.55, 0.55, 0.55)))
    )

    def image(genre, donnees=False):
        n = noeud(
            "ShaderNodeTexImage", (("Vector", echelle.outputs[0]),), projection="BOX", projection_blend=0.2
        )
        n.image = bpy.data.images.load(polyhaven.texture("rough_linen", genre), check_existing=True)
        if donnees:
            n.image.colorspace_settings.name = "Non-Color"
        return n.outputs[0]

    s = moui_peau.srgb
    trame = noeud("ShaderNodeRGBToBW", ((0, image("Diffuse")),)).outputs[0]
    couleur = melange(rampe(nuage(1.4), 0.35, 0.7), s(46, 44, 40), s(74, 68, 58))
    hauteur = noeud("ShaderNodeSeparateXYZ", ((0, lieu.outputs["Position"]),)).outputs[2]
    genou = calcul(
        "MULTIPLY",
        calcul("MULTIPLY", rampe(hauteur, 1.9, 2.5), rampe(hauteur, 3.3, 2.7)),
        rampe(nuage(3.0), 0.4, 0.65),
    )
    couleur = melange(calcul("MULTIPLY", genou, 0.6), couleur, s(104, 94, 78))
    boue = calcul(
        "MULTIPLY", rampe(calcul("ADD", hauteur, calcul("MULTIPLY", nuage(2.2, 8), 1.6)), 2.7, 1.5), 0.85
    )
    couleur = melange(boue, couleur, s(44, 34, 25))
    taches = rampe(
        calcul("ADD", nuage(1.9, 7, 0.6), calcul("MULTIPLY", rampe(hauteur, 2.6, 4.6), 0.16)), 0.64, 0.7
    )
    couleur = melange(calcul("MULTIPLY", taches, 0.85), couleur, s(46, 18, 13))
    couleur = noeud(
        "ShaderNodeVectorMath",
        ((0, couleur), ("Scale", calcul("ADD", calcul("MULTIPLY", trame, 1.5), 0.45))),
        operation="SCALE",
    ).outputs[0]
    links.new(couleur, bsdf.inputs["Base Color"])
    rug = calcul("SUBTRACT", 0.92, calcul("MULTIPLY", taches, 0.2))
    links.new(rug, bsdf.inputs["Roughness"])
    relief = calcul(
        "ADD",
        noeud("ShaderNodeRGBToBW", ((0, image("Displacement", True)),)).outputs[0],
        calcul("MULTIPLY", nuage(9.0), 0.8),
    )
    bosse = noeud("ShaderNodeBump", (("Height", relief), ("Strength", 0.6), ("Distance", 0.02)))
    links.new(bosse.outputs[0], bsdf.inputs["Normal"])
    return mat


def habiller(corps, fine, zone, dossier, a):
    """Tenue et accessoires : (pantalon fin, sommets du jeu), objets de l'atelier par usage."""
    toile, n_jeu = moui_tenue.pantalon(corps, objet)
    deplier(toile)
    toile.data.materials.append(matiere_toile())
    tronc = moui_tenue.bvh(
        fine, np.isin(zone, ("Bassin", "Ventre", "Poitrine", "EpauleG", "EpauleD", "BrasG", "BrasD", "Cou"))
    )
    membres = moui_tenue.bvh(
        fine,
        np.char.startswith(zone, "AvantBras")
        | np.char.startswith(zone, "Main")
        | np.char.startswith(zone, "Bras"),
    )
    buste = moui_tenue.bvh(fine, np.isin(zone, ("Bassin", "Ventre", "Poitrine")))
    pieces = {"bottes": moui_tenue.bottes(a, corps)}
    pieces["ceinture"], tour = moui_tenue.ceinture(
        a, corps, moui_tenue.Ensemble(buste, moui_tenue.bvh(toile))
    )
    pieces["baudrier"] = moui_tenue.baudrier(a, corps, tronc, tour)
    pieces["chiffons"] = moui_tenue.chiffons(a, corps, membres)
    pieces["sifflet"] = moui_tenue.sifflet(a, corps, tronc)
    pieces["cles"] = moui_tenue.cles(a, tour)
    pieces["insigne"] = moui_tenue.insigne(a, corps, tronc, dossier)
    return toile, n_jeu, pieces


# --- Cuisson ---


def cuire_une(obj, mats, sorties, taille, flottant=False):
    """Cuit une valeur (prise d'un nœud par matière) dans une image par matière."""
    images = []
    for k, (mat, sortie) in enumerate(zip(mats, sorties)):
        t = mat.node_tree
        img = bpy.data.images.new(f"cuisson{k}", taille, taille, alpha=False, float_buffer=True)
        img.colorspace_settings.name = "Non-Color"
        cible = t.nodes.get("Cible") or t.nodes.new("ShaderNodeTexImage")
        cible.name = "Cible"
        cible.image = img
        t.nodes.active = cible
        emission = t.nodes.get("Emettre") or t.nodes.new("ShaderNodeEmission")
        emission.name = "Emettre"
        t.links.new(sortie, emission.inputs[0])
        fin = next(n for n in t.nodes if n.type == "OUTPUT_MATERIAL")
        t.links.new(emission.outputs[0], fin.inputs[0])
        images.append(img)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.bake(type="EMIT")
    tableaux = []
    for img in images:
        px = np.empty(taille * taille * 4, dtype=np.float32)
        img.pixels.foreach_get(px)
        tableaux.append(px.reshape(taille, taille, 4)[:, :, :3].copy())
        bpy.data.images.remove(img)
    return tableaux


def reglages_cuisson(samples, taille):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False
    scene.cycles.use_adaptive_sampling = False
    scene.render.threads_mode = "FIXED"
    scene.render.threads = int(os.environ.get("MOUI_FILS", "4"))
    scene.render.bake.margin = taille // 128
    scene.render.bake.margin_type = "EXTEND"


def cuire(fin, simple, noms, taille):
    """Textures des matières de `fin` (très détaillé) pour `simple` (mêmes coordonnées de texture) :
    [{"couleur", "rugosite", "relief"}] par matière. Le relief est calculé sans lancer de rayon :
    normale fine et repère du modèle simple, cuits dans la même image."""
    mats = [m for m in fin.data.materials]
    couleurs, rugosites, normales = [], [], []
    for m in mats:
        t = m.node_tree
        nodes, links = t.nodes, t.links
        bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
        ombre = nodes.new("ShaderNodeAmbientOcclusion")
        ombre.samples = 6
        ombre.inputs["Distance"].default_value = 0.6
        doux = nodes.new("ShaderNodeMapRange")
        doux.inputs["To Min"].default_value = 0.35
        links.new(ombre.outputs["AO"], doux.inputs["Value"])
        produit = nodes.new("ShaderNodeVectorMath")
        produit.operation = "SCALE"
        links.new(bsdf.inputs["Base Color"].links[0].from_socket, produit.inputs[0])
        links.new(doux.outputs[0], produit.inputs["Scale"])
        couleurs.append(produit.outputs[0])
        rugosites.append(bsdf.inputs["Roughness"].links[0].from_socket)
        normales.append(centrer(t, bsdf.inputs["Normal"].links[0].from_socket))
    reglages_cuisson(6, taille)
    couleur = cuire_une(fin, mats, couleurs, taille)
    reglages_cuisson(1, taille)
    rugosite = cuire_une(fin, mats, rugosites, taille)
    normale = cuire_une(fin, mats, normales, taille)
    fin.hide_render = True
    simple.hide_render = False
    # Repère du modèle simple (normale et tangente de chaque point).
    provisoires, n_sorties, t_sorties = [], [], []
    for k in range(len(mats)):
        m = bpy.data.materials.new(f"Repere{k}")
        m.use_nodes = True
        geo = m.node_tree.nodes.new("ShaderNodeNewGeometry")
        tangente = m.node_tree.nodes.new("ShaderNodeTangent")
        tangente.direction_type = "UV_MAP"
        n_sorties.append(centrer(m.node_tree, geo.outputs["Normal"]))
        t_sorties.append(centrer(m.node_tree, tangente.outputs[0]))
        provisoires.append(m)
        simple.data.materials[k] = m
    n_bas = cuire_une(simple, provisoires, n_sorties, taille)
    t_bas = cuire_une(simple, provisoires, t_sorties, taille)
    signe = orientation(simple, len(mats))
    resultats = []
    for k in range(len(mats)):
        n, t, h = (norme(x[k] * 2 - 1) for x in (n_bas, t_bas, normale))
        t = norme(t - n * (t * n).sum(-1, keepdims=True))
        b = np.cross(n, t) * signe[k]
        relief = np.stack([(h * t).sum(-1), (h * b).sum(-1), np.maximum((h * n).sum(-1), 0.05)], -1)
        vide = np.abs(n_bas[k]).sum(-1) < 1e-4
        relief = norme(relief)
        relief[vide] = (0, 0, 1)
        c = np.clip(couleur[k], 0, 1)
        c = np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)
        resultats.append({"couleur": c, "relief": relief * 0.5 + 0.5, "rugosite": rugosite[k]})
        print(
            f"{noms[k]} : relief moyen {float(relief[~vide][:, 2].mean()):.3f}, rempli {1 - vide.mean():.0%}",
            flush=True,
        )
    return resultats


def centrer(arbre, sortie):
    """Vecteur (-1 à 1) rangé dans une couleur (0 à 1)."""
    n = arbre.nodes.new("ShaderNodeVectorMath")
    n.operation = "MULTIPLY_ADD"
    arbre.links.new(sortie, n.inputs[0])
    n.inputs[1].default_value = n.inputs[2].default_value = (0.5, 0.5, 0.5)
    return n.outputs[0]


def norme(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-6)


def orientation(obj, parties):
    """1 si les morceaux de texture sont à l'endroit, -1 s'ils sont en miroir (par matière)."""
    uv = lire(obj.data.uv_layers.active, "uv", 2, "data")
    aires = [[0.0, 0.0] for _ in range(parties)]
    for p in obj.data.polygons:
        q = uv[list(p.loop_indices)]
        aire = float(np.sum(q[:, 0] * np.roll(q[:, 1], -1) - np.roll(q[:, 0], -1) * q[:, 1])) / 2
        aires[p.material_index][aire < 0] += abs(aire)
    for k, (endroit, envers) in enumerate(aires):
        if min(endroit, envers) > 0.02 * max(endroit, envers):
            print(f"attention : texture {k} en partie en miroir ({endroit:.3f} / {envers:.3f})", flush=True)
    return [1 if endroit >= envers else -1 for endroit, envers in aires]


def enregistrer(nom, cartes):
    """Images des textures d'un morceau, chemins relatifs à assets/."""
    from PIL import Image, ImageFile

    ImageFile.MAXBLOCK = 1 << 24
    chemins = {}
    os.makedirs(TEXTURES, exist_ok=True)
    for genre, px in cartes.items():
        im = Image.fromarray((np.clip(px[::-1], 0, 1) * 255 + 0.5).astype(np.uint8))
        if genre == "rugosite":
            im = im.convert("L").resize((im.width // 2,) * 2, Image.LANCZOS)
        chemin = os.path.join(TEXTURES, f"{nom}_{atelier.SUFFIX[genre]}.jpg")
        im.save(chemin, quality=92 if genre == "relief" else 90, subsampling=0, optimize=True)
        chemins[genre] = os.path.relpath(chemin, os.path.join(ROOT, "assets"))
    return chemins


# --- Squelette et export ---


def reperes(corps, cles):
    """Os (nom -> (parent, position)), trousseau de clés et globes des yeux compris."""
    os_ = {n: (parent, corps.os[n]) for n, (parent, _) in moui_corps.OS.items()}
    yeux = [corps.centre(f"helper-{c}-eye") for c in "lr"]
    places = [np.array(cles)] + [(p.max(0) + p.min(0)) / 2 for p in yeux]
    os_.update({n: (parent, q) for n, parent, q in zip(AJOUTES, ("Bassin", "Tete", "Tete"), places)})
    return os_


def completer(poids):
    """Poids des os de moui_corps, avec les colonnes (vides) des os ajoutés."""
    return np.concatenate([poids, np.zeros((len(poids), len(AJOUTES)))], 1)


def armature(os_):
    donnees = bpy.data.armatures.new("SqueletteMoui")
    arm = bpy.data.objects.new("SqueletteMoui", donnees)
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    racine = donnees.edit_bones.new("Racine")
    racine.head, racine.tail = (0, 0, 0), (0, 0, 0.6)
    racine.use_deform = False
    for nom, (parent, q) in os_.items():
        b = donnees.edit_bones.new(nom)
        b.head = q
        suite = [
            p
            for n, (pere, p) in os_.items()
            if pere == nom and not n.startswith(("Epaule", "Cuisse", "Cles", "Pouce", "Machoire", "Oeil"))
        ]
        b.tail = (
            suite[0]
            if suite and np.linalg.norm(suite[0] - q) > 0.05
            else Vector(q)
            + Vector({"Tete": (0, 0, 0.6), "Oeil": (0, -0.2, 0)}.get(nom[:4], (0, -0.1, -0.25)))
        )
        b.parent = donnees.edit_bones[parent or "Racine"]
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def peser(obj, poids, noms):
    """Au plus quatre os par sommet."""
    poids = poids.copy()
    ordre = np.argsort(-poids, axis=1)
    np.put_along_axis(poids, ordre[:, 4:], 0, axis=1)
    poids[poids < 0.02] = 0
    poids /= poids.sum(1, keepdims=True)
    for k, nom in enumerate(noms):
        groupe = obj.vertex_groups.new(name=nom)
        for i in np.nonzero(poids[:, k])[0]:
            groupe.add([int(i)], float(poids[i, k]), "REPLACE")


class Porteur:
    """Poids du sommet du corps le plus proche, parmi certains os."""

    def __init__(self, corps, choix):
        self.corps = corps
        visibles = np.array(sorted({v for f in corps.groupes["body"] for v, _ in f}))
        garde = np.array([n.startswith(choix) for n in corps.principal[visibles]])
        self.ix = visibles[garde]
        self.permis = np.array([n.startswith(choix) for n in moui_corps.NOMS])
        self.arbre = KDTree(len(self.ix))
        for k, v in enumerate(self.ix):
            self.arbre.insert(Vector(corps.verts[v]), k)
        self.arbre.balance()

    def poids(self, points, combien=6):
        out = np.zeros((len(points), len(moui_corps.NOMS)))
        for i, q in enumerate(points):
            for _, k, d in self.arbre.find_n(Vector(q), combien):
                out[i] += self.corps.poids[self.ix[k]] * self.permis / (d + 0.02) ** 2
        return out / np.maximum(out.sum(1, keepdims=True), 1e-9)


def poids_accessoire(usage, obj, corps, porteurs):
    points = lire(obj.data, "co")
    if usage == "cles":
        tout = np.zeros((len(points), len(moui_corps.NOMS) + len(AJOUTES)))
        tout[:, len(moui_corps.NOMS)] = 1
        return tout
    porteur = porteurs[{"bottes": "jambes", "chiffons": "bras", "baudrier": "buste"}.get(usage, "tronc")]
    # Lanières, bottes et cordon suivent la peau ; boucles, insigne et sifflet restent d'un bloc.
    souple = obj.name.startswith(("Bande", "Botte")) or (usage == "sifflet" and np.ptp(points, 0).max() > 0.5)
    if souple:
        return completer(porteur.poids(points))
    return completer(np.repeat(porteur.poids(points.mean(0)[None]), len(points), 0))


def main():
    options = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    options.add_argument("--apercu", help="dossier où ranger les images d'aperçu")
    options.add_argument("--vues", default="tete,face,tq,dos")
    options.add_argument(
        "--haut", action="store_true", help="montre les formes fines, sans cuire les textures"
    )
    options.add_argument("--brouillon", action="store_true", help="petites textures, pour vérifier vite")
    options.add_argument("--nuit", action="store_true", help="aperçu à la lampe torche")
    o = options.parse_args()
    a = atelier.Atelier(
        "MouiBarley", seed=13, tex=512 if o.brouillon else 2048, credit="corps d'après MakeHuman (CC0)"
    )
    corps = moui_corps.Corps()
    fine, simple, utiles, zone = peau(corps)
    fine.data.materials[0], fine.data.materials[1] = matiere_peau(), matiere_peau()
    dossier = o.apercu or tempfile.mkdtemp()
    os.makedirs(dossier, exist_ok=True)
    toile, n_jeu, pieces = habiller(corps, fine, zone, dossier, a)
    dents = moui_tenue.denture(corps, objet)
    yeux, image = moui_tenue.yeux(corps, dossier)
    yeux.data.materials.append(matiere_yeux(image))
    if o.haut:
        for obj, _ in dents:
            obj.data.materials.append(matiere_sommets("Dents", 0.6))
        for m in a.materials.values():  # montre les matières de l'atelier sans les cuire
            t = m.node_tree
            t.links.new(t.nodes["couleur"].outputs[0], t.nodes["Bsdf"].inputs["Base Color"])
            t.links.new(t.nodes["rugosite"].outputs[0], t.nodes["Bsdf"].inputs["Roughness"])
            t.links.new(t.nodes["metal"].outputs[0], t.nodes["Bsdf"].inputs["Metallic"])
            t.links.new(t.nodes["Bsdf"].outputs[0], t.nodes["Sortie"].inputs[0])
        apercu(o)
        return
    fabriquer(a, corps, fine, simple, utiles, toile, n_jeu, pieces, dents, yeux)
    if o.apercu:
        apercu(o)


def apercu(o):
    apercu_moui.studio(o.nuit, 16)
    sortie = os.path.abspath(os.path.join(o.apercu, "planche.png"))
    vues = [apercu_moui.VUES[nom] for nom in o.vues.split(",")]
    apercu_moui.planche([apercu_moui.photo(sortie + ".tmp.png", *vue, (720, 960)) for vue in vues], sortie, 4)


def fabriquer(a, corps, fine, simple, utiles, toile, n_jeu, pieces, dents, yeux):
    """Textures, squelette, poids, FBX et fiche."""
    chrono = time.time()
    os_ = reperes(corps, np.mean([lire(p.data, "co").mean(0) for p in pieces["cles"][:1]], 0) + [0, 0, 0.17])
    noms = list(os_)
    porteurs = {
        "tronc": Porteur(corps, ("Bassin", "Ventre", "Poitrine", "Cou", "Epaule")),
        "buste": Porteur(corps, ("Bassin", "Ventre", "Poitrine", "Cou", "Epaule", "Bras")),
        "jambes": Porteur(corps, ("Bassin", "Ventre", "Cuisse", "Jambe", "Pied")),
        "bras": Porteur(corps, ("Bras", "AvantBras", "Main")),
    }
    # Peau du jeu : les sommets d'origine, à leur place sur la peau sculptée, avec ses normales.
    bpy.context.scene.collection.objects.link(simple)
    liens = voisins(fine.data)
    n_fin = lire(fine.data, "vector", quoi="vertex_normals")
    n_doux = norme(np.stack([lisser(n_fin[:, k], liens, 12) for k in range(3)], 1))[: len(utiles)]
    ecrire(simple.data, lire(fine.data, "co")[: len(utiles)])
    simple.data.shade_smooth()
    simple.data.normals_split_custom_set_from_vertices(n_doux.tolist())
    # Pantalon du jeu : une subdivision de moins que le tissu simulé.
    toile.name = "Toile"
    pantalon = alleger(toile, n_jeu)
    surfaces = {}
    simple.hide_render = pantalon.hide_render = True  # sinon ils font de l'ombre aux formes fines
    for nom, cartes in zip(("Visage", "Corps"), cuire(fine, simple, ("Visage", "Corps"), a.tex)):
        surfaces[nom] = enregistrer("Moui_" + nom, cartes)
    deja = toile.data.materials[0]
    pantalon.data.materials.clear()
    pantalon.data.materials.append(deja)
    surfaces["Pantalon"] = enregistrer("Moui_Pantalon", cuire(toile, pantalon, ("Pantalon",), a.tex)[0])
    print(f"peau et pantalon cuits ({time.time() - chrono:.0f} s)", flush=True)

    # Accessoires et dents : un seul atlas, cuit par l'atelier.
    simple.hide_render = pantalon.hide_render = True
    ivoire = a.mat("cire", (200, 180, 140), wear=0.0, dirt=0.0)
    t = ivoire.node_tree
    attribut = t.nodes.new("ShaderNodeAttribute")
    attribut.attribute_name = "Couleur"
    t.links.new(attribut.outputs["Color"], t.nodes["couleur"].inputs[0])
    t.links.new(attribut.outputs["Alpha"], t.nodes["rugosite"].inputs[0])
    for obj, _ in dents:
        obj.data.materials.append(ivoire)
        moui_tenue.ranger(a, obj)
    poids = []
    for usage, objs in list(pieces.items()) + [("dents", [d for d, _ in dents])]:
        for obj in objs:
            if usage == "dents":
                w = np.zeros((len(obj.data.vertices), len(noms)))
                w[:, noms.index(next(p for d, p in dents if d == obj))] = 1
            else:
                w = poids_accessoire(usage, obj, corps, porteurs)
            poids.append((obj, w, usage))
    for obj, w, usage in poids:
        for k, nom in enumerate(noms):
            valeurs = obj.data.attributes.new("P_" + nom, "FLOAT", "POINT")
            valeurs.data.foreach_set("value", w[:, k].astype(np.float32))
        marque = obj.data.attributes.new("Dent", "INT", "FACE")
        marque.data.foreach_set("value", [int(usage == "dents")] * len(obj.data.polygons))
        obj.data.transform(obj.matrix_world)
        obj.matrix_world.identity()
    tout = a.join()
    a.unwrap(tout, margin=0.002)
    images = a.bake(tout, 6)
    surfaces["Attirail"] = atelier.save_maps("Moui_Attirail", images, TEXTURES)
    w = np.stack([lire(tout.data.attributes["P_" + n], "value", 1, "data") for n in noms], 1)
    for n in noms:
        tout.data.attributes.remove(tout.data.attributes["P_" + n])
    print(f"accessoires cuits ({time.time() - chrono:.0f} s)", flush=True)

    # Poids de la peau et du pantalon, morceaux séparés, textures du FBX.
    peser(simple, completer(corps.poids[utiles]), noms)
    p_toile = porteurs["jambes"].poids(lire(pantalon.data, "co"))
    lt = voisins(pantalon.data)
    p_toile = np.stack([lisser(p_toile[:, k], lt, 3) for k in range(p_toile.shape[1])], 1)
    peser(pantalon, completer(p_toile), noms)
    peser(tout, w, noms)
    p_yeux = np.zeros((len(yeux.data.vertices), len(noms)))
    gauche = lire(yeux.data, "co")[:, 0] > 0
    p_yeux[gauche, noms.index("OeilG")] = p_yeux[~gauche, noms.index("OeilD")] = 1
    peser(yeux, p_yeux, noms)
    pantalon.name, tout.name = "Pantalon", "Attirail"
    normales = simple.data.attributes.new("Lisse", "FLOAT_VECTOR", "POINT")
    normales.data.foreach_set("vector", n_doux.astype(np.float32).ravel())
    corps_jeu = separer(simple, [p.material_index == 1 for p in simple.data.polygons], "Corps")
    simple.name = "Visage"
    for obj in (simple, corps_jeu):
        n = lire(obj.data.attributes["Lisse"], "vector", 3, "data")
        obj.data.normals_split_custom_set_from_vertices(n.tolist())
    bouche = separer(tout, lire(tout.data.attributes["Dent"], "value", 1, "data") > 0.5, "Attirail_Dents")
    objets = [simple, corps_jeu, pantalon, tout, bouche, yeux]
    for obj in objets[:-1]:
        nom = obj.name.split("_")[0]
        img = bpy.data.images.load(os.path.join(ROOT, "assets", surfaces[nom]["couleur"]))
        atelier.flat_material(obj, "Moui_" + obj.name, img)
        for p in obj.data.polygons:
            p.material_index = 0
    arm = armature(os_)
    tris = {}
    for obj in list(bpy.context.scene.objects):
        if obj not in objets and obj != arm:
            bpy.data.objects.remove(obj, do_unlink=True)
    for obj in objets:
        obj.hide_render = False
        obj.data.name = obj.name
        for champ in [
            x.name
            for x in obj.data.attributes
            if x.name in ("Lisse", "Dent", "Decalage", "Couleur", "PartTete", "Carte")
        ]:
            obj.data.attributes.remove(obj.data.attributes[champ])
        obj.parent = arm
        mod = obj.modifiers.new("Squelette", "ARMATURE")
        mod.object = arm
        tris[obj.name] = atelier.triangles([obj])
    print("triangles :", tris, "total", sum(tris.values()), flush=True)
    trop = [n for n, k in tris.items() if k > 20000]
    if trop:
        sys.exit(f"plus de 20 000 triangles (limite de Roblox) : {trop}")
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.fbx(
        filepath=SORTIE,
        use_selection=True,
        object_types={"ARMATURE", "MESH"},
        apply_scale_options="FBX_SCALE_UNITS",
        axis_forward="-Z",
        axis_up="Y",
        mesh_smooth_type="FACE",
        use_tspace=False,
        path_mode="COPY",
        embed_textures=True,
        add_leaf_bones=False,
        use_armature_deform_only=False,
        bake_anim=False,
    )

    def jeu(p):
        """Repère de MouiPose : X vers sa droite, Y en haut, Z vers l'arrière."""
        return [round(-float(p[0]), 3), round(float(p[2]), 3), round(float(p[1]), 3)]

    def bout(c):
        doigt = corps.articulations["finger3-3." + c]
        return jeu(doigt + (doigt - corps.articulations["finger3-2." + c]))

    T = corps.tete
    regard = {c: corps.centre(f"helper-{c}-eye").mean(0) + T[:, 2] * 0.07 for c in "lr"}
    fiche = {
        "surfaces": surfaces,
        "os": {n: jeu(p) for n, (_, p) in os_.items()},
        "parents": {n: p for n, (p, _) in os_.items() if p},
        "doigts": {"G": bout("L"), "D": bout("R")},
        "yeux": {"G": jeu(regard["l"]), "D": jeu(regard["r"])},
        "triangles": sum(tris.values()),
        "credit": "Moui Barley, design original. Corps d'après MakeHuman (CC0), dents d'après Human Base Meshes de Blender (CC0), matières Poly Haven (CC0)",
    }
    with open(FICHE, "w", encoding="utf-8") as file:
        json.dump(fiche, file, indent=1, ensure_ascii=False)
        file.write("\n")
    # Aperçu avec les textures du jeu.
    for obj in objets[:-1]:
        obj.data.materials[0] = atelier.pbr_material("Jeu_" + obj.name, surfaces[obj.name.split("_")[0]])
    print(f"{SORTIE} ({os.path.getsize(SORTIE) / 1e6:.1f} Mo, {time.time() - chrono:.0f} s)", flush=True)


def alleger(toile, n_jeu):
    """Pantalon du jeu, reconstruit depuis les faces d'avant la dernière subdivision : chaque face
    fine contient un coin d'origine et le centre de sa face."""
    mesh = toile.data
    coins = np.empty(len(mesh.loops), dtype=np.int32)
    mesh.loops.foreach_get("vertex_index", coins)
    coins = coins.reshape(-1, 4)
    uv = lire(mesh.uv_layers.active, "uv", 2, "data").reshape(-1, 4, 2)
    # Quatre faces fines par face d'origine, rangées à la suite.
    faces, plan = [], []
    for k in range(0, len(coins), 4):
        face, texture = [], []
        for q in range(k, k + 4):
            j = next(i for i in range(4) if coins[q][i] < n_jeu)
            face.append(int(coins[q][j]))
            texture.append(uv[q][j])
        faces.append(face)
        plan += texture
    p = lire(mesh, "co")
    neuf = bpy.data.meshes.new("Pantalon")
    neuf.from_pydata(p[:n_jeu].tolist(), [], faces)
    neuf.uv_layers.new(name="UVMap").data.foreach_set("uv", np.array(plan, dtype=np.float32).ravel())
    neuf.shade_smooth()
    obj = bpy.data.objects.new("PantalonJeu", neuf)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def separer(obj, garde, nom):
    """Sort les faces choisies dans un nouvel objet (poids et textures compris)."""
    autre = obj.copy()
    autre.data = obj.data.copy()
    bpy.context.scene.collection.objects.link(autre)
    for cible, enlever in ((obj, True), (autre, False)):
        bm = bmesh.new()
        bm.from_mesh(cible.data)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if bool(garde[f.index]) == enlever], context="FACES")
        bm.to_mesh(cible.data)
        bm.free()
    autre.name = nom
    return autre


if __name__ == "__main__":
    main()
