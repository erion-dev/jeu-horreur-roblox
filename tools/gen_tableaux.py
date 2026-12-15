"""
Tableaux de l'internat : portraits et paysages peints à l'huile, pour les cadres du décor
(Builder:portrait, habillage). Écrit assets/decals/<Clé>.png (envoyées par upload_assets.py,
type Image).

Deux étapes :
  1. une scène 3D rendue par Blender (Cycles) : un vrai visage scanné (tête « Infinite » de
     Lee Perry-Smith, CC-BY 3.0, voir CREDITS.md), coiffé, rasé ou barbu, habillé et éclairé
     comme un portrait de peintre (lumière de côté, fond sombre) ;
  2. une peinture numérique de ce rendu (numpy + OpenCV) : aplats de peintre, coups de
     pinceau qui suivent les formes, glacis brun et vernis jauni, toile, craquelures,
     poussière et assombrissement des bords.

Personnages (aucun n'est copié d'une œuvre existante) :
  Portrait1  le fondateur : patriarche à barbe grise, redingote ; les yeux dans l'ombre
  Portrait2  l'aumônier : soutane, tête baissée, yeux clos, éclairé par une bougie
  Portrait3  le directeur : lunettes rondes où brille un reflet, moustache, cheveux plaqués
  Portrait4  le fondateur gratté : yeux crevés au couteau, toile entaillée

Utilisation (depuis la racine du dépôt) :
  python3 tools/gen_tableaux.py                       tous les tableaux
  python3 tools/gen_tableaux.py --seulement Portrait1 ces clés seulement
  python3 tools/gen_tableaux.py --brouillon           rendu rapide et petit (essais)
  python3 tools/gen_tableaux.py --brut dossier        garde aussi les rendus 3D bruts
  python3 tools/gen_tableaux.py --planche fichier.png planche de tous les tableaux

Les rendus 3D sont gardés dans ~/.cache/moui-tableaux (refaits si le script change) :
--peinture seule repeint sans refaire la 3D.
"""

import argparse
import hashlib
import math
import os
import urllib.request

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "decals")
CACHE = os.path.join(os.path.expanduser("~"), ".cache", "moui-tableaux")

# Tête scannée : exemple « webgl_materials_skin » de three.js (mrdoob/three.js), version figée.
COMMIT = "82a885967868d20437d172418c46445eff58ee7c"
URL = "https://raw.githubusercontent.com/mrdoob/three.js/" + COMMIT + "/examples/models/gltf/LeePerrySmith/"
SOURCES = {
    "LeePerrySmith.glb": "402b8a8ac9f03232e6d64b5962929703a069daf99d3c49ac8eb0e48bedc9c576",
    "Map-COL.jpg": "e976d73b31407f8d0967412bf468019ed26a5d5a32cf5811aabff7e816458a65",
    "Infinite-Level_02_Tangent_SmoothUV.jpg": "36925e51ad9b324b94e8faf4692da1b4132809f2762bb8d5bd549ffd215d4ca6",
    "Map-SPEC.jpg": "cbb96b60e355b804d9b6c7338372d13ec8cc7adf664f50a00a3d32c66afd293a",
    "LeePerrySmith_License.txt": "7cf4da43a6ae6d32f7f7d063fe129a19468af6f4fe7c53b937f83959709fcb50",
}

# Tailles finales (proportions des toiles du jeu : portrait 2,1 × 2,75 studs, paysage 3,2 × 2,3).
PORTRAIT_SIZE = (600, 780)
PAYSAGE_SIZE = (896, 640)


def source(name):
    """Fichier d'origine téléchargé une fois, vérifié par son empreinte."""
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, name)
    if not os.path.exists(path):
        print("téléchargement de", name)
        urllib.request.urlretrieve(URL + name, path + ".part")
        os.replace(path + ".part", path)
    with open(path, "rb") as f:
        digest = hashlib.sha256(f.read()).hexdigest()
    if digest != SOURCES[name]:
        os.remove(path)
        raise SystemExit(name + " : fichier inattendu (empreinte différente), retéléchargez")
    return path


def flipped(name):
    """Les UV du glTF lisent ces images à l'envers (three.js les retourne au chargement)."""
    from PIL import Image, ImageOps

    path = os.path.join(CACHE, "flip_" + name)
    if not os.path.exists(path):
        ImageOps.flip(Image.open(source(name))).save(path, quality=95)
    return path


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def interp(table, x):
    xs, ys = zip(*table)
    return np.interp(x, xs, ys)


# ---------------------------------------------------------------------------------------
# Scène 3D (Blender)
# ---------------------------------------------------------------------------------------
# Repère de la tête scannée (unités ≈ 5,2 cm) : visage vers -Y, haut +Z, menton z ≈ -0,45,
# sommet z ≈ 3,97, yeux (±0,75 ; -1,95 ; 1,75), bouche z ≈ 0,55, oreilles x ≈ ±1,75.
EYE = (0.75, -1.95, 1.75)


class Bust:
    """Tête scannée, posée (cou plié ou tourné), avec ses zones (cuir chevelu, barbe...)."""

    def __init__(self, bpy, pose):
        self.bpy = bpy
        bpy.ops.import_scene.gltf(filepath=source("LeePerrySmith.glb"))
        head = bpy.data.objects["LeePerrySmith"]
        for o in list(bpy.data.objects):
            if o is not head:
                bpy.data.objects.remove(o)
        head.name = "Tete"
        head.data.materials.clear()
        self.obj = head
        me = head.data
        co = np.empty(len(me.vertices) * 3)
        me.vertices.foreach_get("co", co)
        self.rest = co.reshape(-1, 3).copy()
        self.pose(pose)
        me.calc_loop_triangles()
        tris = np.empty(len(me.loop_triangles) * 3, dtype=np.int64)
        me.loop_triangles.foreach_get("vertices", tris)
        self.tris = tris.reshape(-1, 3)

    def pose(self, pose):
        """Plie le cou (bow > 0 : tête baissée) et le tourne (turn), en douceur sous le menton.

        Le haut du corps reste en place : la tête tourne autour d'un pivot dans le cou."""
        co = self.rest.copy()
        bow, turn, tilt = (math.radians(pose.get(k, 0)) for k in ("bow", "turn", "tilt"))
        w = smoothstep(-1.7, -0.5, co[:, 2])
        pivot = np.array([0.0, 0.3, -1.0])
        p = co - pivot
        # Roulis (tilt, autour de Y), puis tête baissée (autour de X), puis tournée (autour de Z).
        a = tilt * w
        x, z = p[:, 0] * np.cos(a) - p[:, 2] * np.sin(a), p[:, 0] * np.sin(a) + p[:, 2] * np.cos(a)
        p[:, 0], p[:, 2] = x, z
        a = bow * w
        y, z = p[:, 1] * np.cos(a) - p[:, 2] * np.sin(a), p[:, 1] * np.sin(a) + p[:, 2] * np.cos(a)
        p[:, 1], p[:, 2] = y, z
        a = turn * w
        x, y = p[:, 0] * np.cos(a) - p[:, 1] * np.sin(a), p[:, 0] * np.sin(a) + p[:, 1] * np.cos(a)
        p[:, 0], p[:, 1] = x, y
        self.co = p + pivot
        self.posed = (bow, turn, tilt, w)
        me = self.obj.data
        me.vertices.foreach_set("co", self.co.ravel())
        me.update()
        nrm = np.empty(len(me.vertices) * 3)
        me.vertices.foreach_get("normal", nrm)
        self.nrm = nrm.reshape(-1, 3)

    def to_posed(self, pts):
        """Place des points du repère de repos (yeux, lunettes) sur la tête posée."""
        bow, turn, tilt, _ = self.posed
        pivot = np.array([0.0, 0.3, -1.0])
        p = np.array(pts, dtype=float).reshape(-1, 3) - pivot
        x, z = p[:, 0] * math.cos(tilt) - p[:, 2] * math.sin(tilt), p[:, 0] * math.sin(tilt) + p[:, 2] * math.cos(tilt)
        p[:, 0], p[:, 2] = x, z
        y, z = p[:, 1] * math.cos(bow) - p[:, 2] * math.sin(bow), p[:, 1] * math.sin(bow) + p[:, 2] * math.cos(bow)
        p[:, 1], p[:, 2] = y, z
        x, y = p[:, 0] * math.cos(turn) - p[:, 1] * math.sin(turn), p[:, 0] * math.sin(turn) + p[:, 1] * math.cos(turn)
        p[:, 0], p[:, 1] = x, y
        return p + pivot

    def zone(self, kind):
        """Poids 0..1 de chaque sommet (calculés sur la tête au repos)."""
        x, y, z = self.rest[:, 0], self.rest[:, 1], self.rest[:, 2]
        theta = np.degrees(np.abs(np.arctan2(x, -y)))  # 0 devant, 90 de côté, 180 derrière
        ear = (np.abs(x) > 1.58) & (z > 0.6) & (z < 2.4) & (y > -0.75) & (y < 0.7)
        if kind in ("cheveux", "couronne"):
            line = interp([(0, 2.9), (30, 2.82), (55, 2.55), (75, 2.4), (100, 2.25), (118, 1.5), (145, 0.85), (180, 0.6)], theta)
            m = smoothstep(line - 0.05, line + 0.12, z)
            if kind == "couronne":  # crâne dégarni : une couronne autour de la tête
                top = interp([(0, -5), (55, -5), (75, 2.75), (110, 3.05), (180, 2.95)], theta)
                m = m * (1 - smoothstep(top - 0.1, top + 0.15, z))
            m[ear] = 0
            return m
        if kind == "favoris":
            line = interp([(0, 2.9), (60, 2.5), (75, 2.4), (100, 2.25)], theta)
            return ((theta > 64) & (theta < 84) & (z > 1.25) & (z < line + 0.1) & ~ear).astype(float)
        if kind == "barbe":
            top = interp([(0, 0.38), (16, 0.42), (24, 0.72), (40, 1.0), (55, 1.2), (70, 1.45), (86, 1.6)], theta)
            m = (theta < 90) & (z < top) & (z > -1.25)
            lips = (np.abs(x) < 0.52) & (z > 0.3) & (z < 0.78) & (y < -1.85)
            return (m & ~lips & ~ear).astype(float)
        if kind == "moustache":
            return ((np.abs(x) < 0.78) & (z > 0.66) & (z < 0.98) & (y < -1.7)).astype(float)
        if kind == "sourcils":
            return ((np.abs(x) > 0.28) & (np.abs(x) < 1.25) & (z > 1.98) & (z < 2.22) & (y < -1.45)).astype(float)
        raise KeyError(kind)

    def sample(self, mask, count, rng):
        """Racines au hasard sur la surface, en proportion de l'aire et du poids de la zone."""
        t = self.tris
        a, b, c = self.co[t[:, 0]], self.co[t[:, 1]], self.co[t[:, 2]]
        area = np.linalg.norm(np.cross(b - a, c - a), axis=1) / 2
        w = area * mask[t].mean(axis=1)
        if w.sum() <= 0:
            return np.zeros((0, 3)), np.zeros((0, 3))
        pick = rng.choice(len(t), size=count, p=w / w.sum())
        u, v = rng.random(count), rng.random(count)
        flip = u + v > 1
        u[flip], v[flip] = 1 - u[flip], 1 - v[flip]
        bary = np.stack([1 - u - v, u, v], axis=1)
        tri = t[pick]
        pos = (self.co[tri] * bary[:, :, None]).sum(axis=1)
        nrm = (self.nrm[tri] * bary[:, :, None]).sum(axis=1)
        nrm /= np.linalg.norm(nrm, axis=1, keepdims=True)
        # Les zones sont définies au repos : on garde les racines où le poids est franc.
        keep = mask[tri].min(axis=1) > 0.2
        return pos[keep], nrm[keep]


def principled(bpy, name, color, rough=0.5, **inputs):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Roughness"].default_value = rough
    for k, v in inputs.items():
        bsdf.inputs[k].default_value = v
    return mat


def skin_material(bpy, tint, rough=0.42):
    """Peau : texture couleur du scan (teintée), relief fin, un peu de diffusion sous la peau."""
    mat = bpy.data.materials.new("Peau")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    col = nt.nodes.new("ShaderNodeTexImage")
    col.image = bpy.data.images.load(flipped("Map-COL.jpg"))
    mul = nt.nodes.new("ShaderNodeMix")
    mul.data_type = "RGBA"
    mul.blend_type = "MULTIPLY"
    mul.inputs["Factor"].default_value = 1.0
    nt.links.new(col.outputs["Color"], mul.inputs["A"])
    mul.inputs["B"].default_value = (*tint, 1)
    nt.links.new(mul.outputs["Result"], bsdf.inputs["Base Color"])
    nm = nt.nodes.new("ShaderNodeTexImage")
    nm.image = bpy.data.images.load(flipped("Infinite-Level_02_Tangent_SmoothUV.jpg"))
    nm.image.colorspace_settings.name = "Non-Color"
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(nm.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    spec = nt.nodes.new("ShaderNodeTexImage")
    spec.image = bpy.data.images.load(flipped("Map-SPEC.jpg"))
    spec.image.colorspace_settings.name = "Non-Color"
    ramp = nt.nodes.new("ShaderNodeMapRange")
    ramp.inputs["To Min"].default_value = rough + 0.15
    ramp.inputs["To Max"].default_value = rough - 0.12
    nt.links.new(spec.outputs["Color"], ramp.inputs["Value"])
    nt.links.new(ramp.outputs["Result"], bsdf.inputs["Roughness"])
    bsdf.inputs["Subsurface Weight"].default_value = 0.25
    bsdf.inputs["Subsurface Radius"].default_value = (1.0, 0.4, 0.25)
    bsdf.inputs["Subsurface Scale"].default_value = 0.06
    return mat


def hair_material(bpy, name, melanin, gray=0.0, redness=0.3, rough=0.32):
    """Poils (Principled Hair, mélanine) ; gray = part de poils blancs (cheveux poivre et sel)."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")

    def hair(mel):
        h = nt.nodes.new("ShaderNodeBsdfHairPrincipled")
        h.parametrization = "MELANIN"
        h.inputs["Melanin"].default_value = mel
        h.inputs["Melanin Redness"].default_value = redness
        h.inputs["Roughness"].default_value = rough
        h.inputs["Radial Roughness"].default_value = 0.4
        h.inputs["Random Color"].default_value = 0.15
        return h

    dark = hair(melanin)
    if gray <= 0:
        nt.links.new(dark.outputs[0], out.inputs["Surface"])
        return mat
    white = hair(0.0)
    white.inputs["Melanin Redness"].default_value = 0.0
    white.inputs["Tint"].default_value = (0.92, 0.92, 0.95, 1)
    info = nt.nodes.new("ShaderNodeHairInfo")
    cmp = nt.nodes.new("ShaderNodeMath")
    cmp.operation = "LESS_THAN"
    cmp.inputs[1].default_value = gray
    nt.links.new(info.outputs["Random"], cmp.inputs[0])
    mix = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(cmp.outputs[0], mix.inputs["Fac"])
    nt.links.new(dark.outputs[0], mix.inputs[1])
    nt.links.new(white.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs["Surface"])
    return mat


class Groom:
    """Mèches poussées pas à pas sur la tête : peignées (direction donnée), collées à la peau
    (ou aux vêtements) tant qu'elles en sont proches, puis libres (barbe qui tombe)."""

    def __init__(self, bpy, bust, surfaces, rng):
        from mathutils.bvhtree import BVHTree

        self.bpy = bpy
        self.bust = bust
        self.rng = rng
        verts, polys = [], []
        for obj in surfaces:
            dg = bpy.context.evaluated_depsgraph_get()
            ev = obj.evaluated_get(dg)
            me = ev.to_mesh()
            mw = obj.matrix_world
            base = len(verts)
            verts.extend([(mw @ v.co)[:] for v in me.vertices])
            polys.extend([tuple(base + i for i in p.vertices) for p in me.polygons])
            ev.to_mesh_clear()
        self.bvh = BVHTree.FromPolygons(verts, polys)
        self.curves = []

    def strands(self, kind, count, length, comb, mat, steps=8, lift=0.15, stick=0.03, free=0.0,
                gravity=0.0, jitter=0.25, curl=0.0, radius=0.0045, spread=0.12):
        from mathutils import Vector

        roots, normals = self.bust.sample(self.bust.zone(kind), count, self.rng)
        rng = self.rng
        n = len(roots)
        if n == 0:
            return

        def unit(v):
            return v / np.linalg.norm(v, axis=1, keepdims=True)

        seg = length * (1 - spread + 2 * spread * rng.random(n)) / steps
        d = np.array([comb(p, q) for p, q in zip(roots, normals)], dtype=float)
        d = d - normals * (d * normals).sum(axis=1, keepdims=True) + normals * lift
        d = unit(d + rng.normal(0, jitter, (n, 3)))
        p = roots - normals * 0.01
        pos = np.zeros((n, steps + 1, 3))
        pos[:, 0] = p
        phase = rng.random(n) * 6.283
        find = self.bvh.find_nearest
        for k in range(1, steps + 1):
            t = k / steps
            swirl = np.stack([np.cos(phase + 3 * t), np.sin(phase + 3 * t), np.zeros(n)], axis=1)
            d = unit(d + np.array([0, 0, -gravity * t]) + curl * swirl)
            q = p + d * seg[:, None]
            if t <= 1 - free:
                h = stick * (1 + 2 * t)
                for i in range(n):
                    loc, nrm, _, _ = find(Vector(q[i]))
                    if loc is None:
                        continue
                    loc, nrm = np.array(loc), np.array(nrm)
                    off = np.dot(q[i] - loc, nrm)
                    if off < h:
                        q[i] += nrm * (h - off)
                d = unit(q - p)
            pos[:, k] = q
            p = q
        self.add(kind, pos, mat, radius)

    def add(self, name, pos, mat, radius):
        bpy = self.bpy
        n, m = pos.shape[0], pos.shape[1]
        if n == 0:
            return
        cv = bpy.data.hair_curves.new(name)
        cv.add_curves([m] * n)
        cv.position_data.foreach_set("vector", pos.reshape(-1).astype(np.float32))
        rad = cv.attributes.new("radius", "FLOAT", "POINT")
        r = np.tile(np.linspace(radius, radius * 0.25, m), n).astype(np.float32)
        rad.data.foreach_set("value", r)
        cv.materials.append(mat)
        obj = bpy.data.objects.new(name, cv)
        bpy.context.scene.collection.objects.link(obj)
        obj.parent = self.bust.obj
        self.curves.append(obj)


def garment(bpy, bust, name, keep, inflate, mats, thickness=0.06, cuts=(), subdiv=2, wrinkle=0.04, assign=None):
    """Vêtement taillé dans le buste : faces gardées par keep(centre), coupes franches le long
    des plans cuts [(point, normale)], gonflé le long des normales, épaissi et froissé."""
    import bmesh

    me = bust.obj.data.copy()
    me.name = name
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = bust.obj
    bm = bmesh.new()
    bm.from_mesh(me)
    for co, no in cuts:
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        bmesh.ops.bisect_plane(bm, geom=geom, plane_co=co, plane_no=no, dist=1e-4)
    gone = [f for f in bm.faces if not keep(np.array(f.calc_center_median()))]
    bmesh.ops.delete(bm, geom=gone, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.normal_update()
    for v in bm.verts:
        v.co += v.normal * inflate
    bm.to_mesh(me)
    bm.free()
    me.materials.clear()
    for m in mats:
        me.materials.append(m)
    if assign:
        idx = [assign(np.array(p.center)) for p in me.polygons]
        me.polygons.foreach_set("material_index", idx)
    for p in me.polygons:
        p.use_smooth = True
    mod = obj.modifiers.new("Epaisseur", "SOLIDIFY")
    mod.thickness = thickness
    mod.offset = -1
    mod.use_rim = True
    sub = obj.modifiers.new("Lisse", "SUBSURF")
    sub.levels = sub.render_levels = subdiv
    if wrinkle > 0:
        tex = bpy.data.textures.new(name + "Plis", "CLOUDS")
        tex.noise_scale = 0.55
        tex.noise_depth = 2
        dis = obj.modifiers.new("Plis", "DISPLACE")
        dis.texture = tex
        dis.strength = wrinkle
        dis.mid_level = 0.5
    return obj


def sphere(bpy, name, loc, scale, mat, parent=None, segments=24):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=segments // 2, location=loc)
    o = bpy.context.active_object
    o.name = name
    o.scale = scale
    o.data.materials.append(mat)
    for p in o.data.polygons:
        p.use_smooth = True
    if parent:
        o.parent = parent
    return o


def tube(bpy, name, pts, radius, mat, parent=None):
    """Fil (monture de lunettes, chaîne de montre) le long d'une suite de points."""
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = radius
    cu.bevel_resolution = 3
    sp = cu.splines.new("POLY")
    sp.points.add(len(pts) - 1)
    for i, p in enumerate(pts):
        sp.points[i].co = (*p, 1)
    o = bpy.data.objects.new(name, cu)
    bpy.context.scene.collection.objects.link(o)
    o.data.materials.append(mat)
    if parent:
        o.parent = parent
    return o


def surface_point(bvh, origin, direction):
    from mathutils import Vector

    hit = bvh.ray_cast(Vector(origin), Vector(direction))
    return None if hit[0] is None else np.array(hit[0])


def bvh_of(bpy, objs):
    from mathutils.bvhtree import BVHTree

    verts, polys = [], []
    dg = bpy.context.evaluated_depsgraph_get()
    for obj in objs:
        ev = obj.evaluated_get(dg)
        me = ev.to_mesh()
        mw = obj.matrix_world
        base = len(verts)
        verts.extend([(mw @ v.co)[:] for v in me.vertices])
        polys.extend([tuple(base + i for i in p.vertices) for p in me.polygons])
        ev.to_mesh_clear()
    return BVHTree.FromPolygons(verts, polys)


# --- Costumes -------------------------------------------------------------------------


def costume_redingote(bpy, bust, cravate=True, chaine=False, col=-0.42):
    """Redingote noire à revers de soie, gilet, chemise à col cassé, cravate de soie."""
    noir = principled(bpy, "Drap", (0.018, 0.016, 0.016), 0.75, **{"Sheen Weight": 0.12, "Sheen Tint": (0.3, 0.28, 0.26, 1)})
    soie = principled(bpy, "Revers", (0.012, 0.011, 0.012), 0.32)
    gilet = principled(bpy, "Gilet", (0.045, 0.03, 0.025), 0.6, **{"Sheen Weight": 0.1})
    lin = principled(bpy, "Chemise", (0.72, 0.68, 0.6), 0.55)

    def vee(p):  # demi-largeur de l'ouverture devant, selon la hauteur
        return 0.22 + 0.36 * max(0.0, -1.75 - p[2])

    def coat_top(p):
        return -1.12 + 0.35 * p[1]

    coat = garment(
        bpy,
        bust,
        "Redingote",
        lambda p: p[2] < coat_top(p) and not (p[1] < -0.2 and abs(p[0]) < vee(p)),
        0.17,
        [noir, soie],
        cuts=[((0, 0, -1.12), (0, -0.35, 1)), ((0.22, 0, -1.75), (1, 0, 0.36)), ((-0.22, 0, -1.75), (-1, 0, 0.36))],
        assign=lambda p: 1 if (p[1] < -0.2 and abs(p[0]) < vee(p) + 0.42 and p[2] > -3.0) else 0,
        thickness=0.08,
    )
    vest = garment(
        bpy,
        bust,
        "Gilet",
        lambda p: p[2] < -2.25 and p[1] < 0.3,
        0.1,
        [gilet],
        cuts=[((0, 0, -2.25), (0, 0, 1))],
        wrinkle=0.025,
    )
    shirt = garment(
        bpy,
        bust,
        "Chemise",
        lambda p: p[2] < col + 0.2 * p[1] and p[2] > -2.6,
        0.07,
        [lin],
        cuts=[((0, 0, col), (0, -0.2, 1))],
        wrinkle=0.015,
        thickness=0.04,
    )
    parts = [coat, vest, shirt]
    bvh = bvh_of(bpy, parts)
    if cravate:
        # Nœud papillon : deux ailes en cône aplati, pointe vers un petit nœud.
        front = surface_point(bvh, (0, -8, col - 0.62), (0, 1, 0))
        if front is not None:
            c = front + (0, -0.04, 0)
            sphere(bpy, "Noeud", tuple(c + (0, -0.04, 0)), (0.11, 0.08, 0.1), soie, bust.obj, 16)
            for s_ in (-1, 1):
                bpy.ops.mesh.primitive_cone_add(vertices=24, radius1=0.17, radius2=0.03, depth=0.42)
                wing = bpy.context.active_object
                wing.name = "Papillon"
                wing.rotation_euler = (0, s_ * math.pi / 2, 0)
                wing.location = tuple(c + (s_ * 0.24, 0.02, 0))
                wing.scale = (1, 0.45, 1)
                wing.data.materials.append(soie)
                for f in wing.data.polygons:
                    f.use_smooth = True
                wing.parent = bust.obj
    laiton = principled(bpy, "Laiton", (0.75, 0.55, 0.25), 0.3, Metallic=1.0)
    for i in range(4):
        z = -2.45 - i * 0.42
        hit = surface_point(bvh, (0, -8, z), (0, 1, 0))
        if hit is not None:
            sphere(bpy, "Bouton", tuple(hit), (0.075, 0.04, 0.075), laiton, bust.obj, 12)
    if chaine:
        a = surface_point(bvh, (0, -8, -2.87), (0, 1, 0))
        b = surface_point(bvh, (-0.85, -8, -3.2), (0, 1, 0))
        if a is not None and b is not None:
            pts = []
            for k in range(13):
                t = k / 12
                p = a + (b - a) * t
                p[2] -= 0.35 * math.sin(math.pi * t)
                p[1] -= 0.03
                pts.append(tuple(p))
            tube(bpy, "Chaine", pts, 0.022, laiton, bust.obj)
    return parts


def costume_soutane(bpy, bust):
    """Soutane noire boutonnée, col romain : col montant noir et languette blanche."""
    noir = principled(bpy, "Soutane", (0.014, 0.013, 0.014), 0.7, **{"Sheen Weight": 0.15})
    blanc = principled(bpy, "Rabat", (0.8, 0.78, 0.72), 0.35)

    def top(p):
        return -0.95 + 0.25 * p[1]

    cassock = garment(bpy, bust, "Soutane", lambda p: p[2] < top(p) - 0.42, 0.18, [noir], cuts=[((0, 0, -1.37), (0, -0.25, 1))], thickness=0.08)
    collar = garment(
        bpy,
        bust,
        "ColRomain",
        lambda p: top(p) - 0.5 < p[2] < top(p),
        0.12,
        [noir, blanc],
        cuts=[((0, 0, -0.95), (0, -0.25, 1)), ((0, 0, -1.45), (0, -0.25, 1))],
        assign=lambda p: 1 if (abs(p[0]) < 0.2 and p[1] < -0.5) else 0,
        wrinkle=0.0,
        thickness=0.05,
    )
    bvh = bvh_of(bpy, [cassock])
    for i in range(6):
        z = -1.75 - i * 0.38
        hit = surface_point(bvh, (0, -8, z), (0, 1, 0))
        if hit is not None:
            sphere(bpy, "Bouton", tuple(hit), (0.06, 0.035, 0.06), noir, bust.obj, 12)
    return [cassock, collar]


def lunettes(bpy, bust, surfaces):
    """Lunettes rondes cerclées de métal ; les verres bombés renvoient une fenêtre claire."""
    from mathutils import Vector

    metal = principled(bpy, "Monture", (0.55, 0.45, 0.3), 0.25, Metallic=1.0)
    verre = bpy.data.materials.new("Verre")
    verre.use_nodes = True
    nt = verre.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    # Reflet d'une fenêtre : un voile clair en biais sur chaque verre, qui cache le regard.
    coord = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(coord.outputs["Object"], sep.inputs[0])
    diag = nt.nodes.new("ShaderNodeMath")
    diag.operation = "ADD"
    nt.links.new(sep.outputs["X"], diag.inputs[0])
    nt.links.new(sep.outputs["Z"], diag.inputs[1])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    els = ramp.color_ramp.elements
    els[0].position, els[0].color = 0.15, (0.3, 0.3, 0.3, 1)
    els[1].position, els[1].color = 0.95, (0.97, 0.97, 0.97, 1)
    band = els.new(0.55)
    band.color = (0.62, 0.62, 0.62, 1)
    map_ = nt.nodes.new("ShaderNodeMapRange")
    map_.inputs["From Min"].default_value = -1.4
    map_.inputs["From Max"].default_value = 1.4
    nt.links.new(diag.outputs[0], map_.inputs["Value"])
    nt.links.new(map_.outputs["Result"], ramp.inputs["Fac"])
    emit = nt.nodes.new("ShaderNodeEmission")
    emit.inputs["Color"].default_value = (0.86, 0.9, 0.95, 1)
    emit.inputs["Strength"].default_value = 1.7
    clear = nt.nodes.new("ShaderNodeBsdfTransparent")
    mix = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(ramp.outputs["Color"], mix.inputs["Fac"])
    nt.links.new(clear.outputs[0], mix.inputs[1])
    nt.links.new(emit.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs["Surface"])
    r, gap = 0.42, 0.3
    eye_x, eye_z, lens_y = EYE[0], EYE[2] + 0.02, -2.28
    bvh = bvh_of(bpy, surfaces)
    for s in (-1, 1):
        c = np.array([s * eye_x, lens_y, eye_z])
        ring = [tuple(c + (r * math.cos(a), 0, r * math.sin(a))) for a in np.linspace(0, 2 * math.pi, 33)]
        tube(bpy, "Monture", [tuple(p) for p in bust.to_posed(ring)], 0.022, metal, bust.obj)
        lens = sphere(bpy, "Verre", (0, 0, 0), (r, 0.06, r), verre, bust.obj, 32)
        lens.location = tuple(bust.to_posed([c])[0])
        bow, turn, tilt, _ = bust.posed
        lens.rotation_euler = (bow, -tilt, turn)
        # Branche : du bord extérieur du verre à l'oreille, écartée de la tempe.
        pts = []
        for t in np.linspace(0, 1, 12):
            p = np.array([s * (eye_x + r), lens_y + 0.05, eye_z]) * (1 - t) + np.array([s * 1.72, -0.15, eye_z + 0.15]) * t
            q = bust.to_posed([p])[0]
            hit = bvh.find_nearest(Vector(q))
            if hit[0] is not None and t > 0.05:
                loc, nrm = np.array(hit[0]), np.array(hit[1])
                off = np.dot(q - loc, nrm)
                if off < 0.06:
                    q = q + nrm * (0.06 - off)
            pts.append(tuple(q))
        tube(bpy, "Branche", pts, 0.02, metal, bust.obj)
    bridge = [(gap * math.cos(a) * 1.0, lens_y - 0.03, eye_z + 0.05 + 0.1 * math.sin(a)) for a in np.linspace(0, math.pi, 9)]
    tube(bpy, "Pont", [tuple(p) for p in bust.to_posed(bridge)], 0.02, metal, bust.obj)


# --- Éclairage, fond, caméra ----------------------------------------------------------


def look(obj, target):
    from mathutils import Vector

    d = Vector(target) - obj.location
    obj.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


def area_light(bpy, name, loc, target, power, size, color, spot=None):
    data = bpy.data.lights.new(name, "AREA")
    data.energy = power
    data.size = size
    data.color = color
    if spot:
        data.spread = math.radians(spot)
    o = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(o)
    o.location = loc
    look(o, target)
    return o


def studio(bpy, cfg, size, samples):
    """Fond de toile brun sombre, lumière principale de côté (portrait de peintre), un soupçon
    de lumière opposée, un liseré derrière, et un halo sur le fond du côté de l'ombre."""
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 6
    sc.render.resolution_x, sc.render.resolution_y = size
    sc.render.film_transparent = False
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "AgX - Medium High Contrast"
    sc.cycles_curves.shape = "THICK"
    w = bpy.data.worlds.new("Monde")
    sc.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.01, 0.008, 0.006, 1)
    w.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.3
    target = np.array(cfg.get("target", (0, -0.6, 1.2)))
    bpy.ops.mesh.primitive_plane_add(size=60, location=(0, 9, 0), rotation=(math.pi / 2, 0, 0))
    bg = bpy.context.active_object
    bg.data.materials.append(principled(bpy, "Fond", cfg.get("fond", (0.09, 0.07, 0.05)), 0.9))

    def at(az, el, dist):
        a, e = math.radians(az), math.radians(el)
        return tuple(target + dist * np.array([math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)]))

    az, el = cfg.get("key", (-40, 40))
    key_col = cfg.get("key_color", (1.0, 0.82, 0.62))
    area_light(bpy, "Principale", at(az, el, 12), tuple(target), cfg.get("key_power", 2600), cfg.get("key_size", 5), key_col, cfg.get("key_spread"))
    area_light(bpy, "Appoint", at(-az * 0.8, 5, 14), tuple(target), cfg.get("fill_power", 120), 8, (0.75, 0.8, 1.0))
    area_light(bpy, "Lisere", at(-az * 1.9 + 180, 25, 10), tuple(target + (0, 0, 1)), cfg.get("rim_power", 500), 3, (0.9, 0.85, 0.8))
    # Halo sur le fond, derrière le côté du visage qui est dans l'ombre.
    side = -math.copysign(1, az)
    area_light(bpy, "Halo", (side * 1.0, 5, 0.5), (side * 3.5, 9, 2.5), cfg.get("halo_power", 900), 4, (1.0, 0.75, 0.5), 70)
    cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.lens = cfg.get("lens", 90)
    cam.data.sensor_fit = "VERTICAL"
    cam.data.sensor_height = 24
    cam.location = cfg.get("camera", (0.0, -32.0, 1.0))
    look(cam, cfg.get("aim", (0, 0, 0.75)))


PORTRAITS = {
    # Le fondateur : patriarche à la barbe grise, redingote ; lumière haute, yeux dans l'ombre.
    "Portrait1": {
        "seed": 11,
        "pose": {"turn": 12, "bow": 4},
        "shoulders": -20,
        "tint": (0.92, 0.82, 0.78),
        "hair": [
            ("couronne", 9000, 0.55, "gris", {"lift": 0.25, "gravity": 0.25, "stick": 0.05, "jitter": 0.35, "spread": 0.3}),
            ("barbe", 16000, 1.05, "gris", {"lift": 0.1, "gravity": 0.7, "free": 0.5, "stick": 0.05, "jitter": 0.25, "curl": 0.1, "steps": 10, "spread": 0.3}),
            ("moustache", 3500, 0.75, "gris", {"lift": 0.15, "gravity": 0.5, "stick": 0.04, "jitter": 0.2, "steps": 8}),
            ("sourcils", 600, 0.2, "gris", {"lift": 0.25, "stick": 0.03, "jitter": 0.35, "steps": 5, "radius": 0.005}),
        ],
        "melanin": 0.7,
        "gray": 0.6,
        "gaze": True,
        "costume": ("redingote", {"chaine": True}),
        "key": (-38, 58),
        "key_power": 2400,
    },
    # L'aumônier : soutane, tête baissée en prière, une bougie en bas à gauche.
    "Portrait2": {
        "seed": 23,
        "pose": {"turn": -8, "bow": 24, "tilt": 6},
        "shoulders": 18,
        "tint": (0.95, 0.85, 0.8),
        "hair": [
            ("couronne", 7000, 0.3, "gris", {"lift": 0.2, "gravity": 0.3, "stick": 0.03, "jitter": 0.3}),
        ],
        "melanin": 0.4,
        "gray": 0.8,
        "costume": ("soutane", {}),
        "key": (40, 18),
        "key_power": 2200,
        "key_color": (1.0, 0.62, 0.32),
        "key_size": 2.0,
        "fill_power": 40,
        "halo_power": 500,
    },
    # Le directeur : lunettes rondes, cheveux plaqués avec une raie, moustache fine.
    "Portrait3": {
        "seed": 37,
        "pose": {"turn": -14, "bow": -3},
        "shoulders": 24,
        "tint": (0.96, 0.88, 0.84),
        "scale": (0.95, 1.0, 1.03),
        "hair": [
            ("cheveux", 26000, 0.9, "brun", {"lift": 0.02, "gravity": 0.15, "stick": 0.025, "jitter": 0.08, "steps": 10, "spread": 0.25, "comb": "raie"}),
            ("moustache", 2200, 0.38, "brun", {"lift": 0.08, "gravity": 0.3, "stick": 0.025, "jitter": 0.12, "steps": 6}),
        ],
        "melanin": 0.85,
        "gray": 0.08,
        "costume": ("redingote", {"chaine": True, "col": -0.78}),
        "glasses": True,
        "key": (42, 40),
        "key_power": 2300,
    },
}


def comb_fn(kind, style):
    """Direction de peignage d'une mèche, d'après sa racine p et la normale n."""
    if kind == "barbe":
        return lambda p, n: np.array([0.04 * np.sign(p[0]), -0.3, -1.0])
    if kind == "moustache":
        return lambda p, n: np.array([0.9 * np.sign(p[0]) + 0.05, -0.2, -0.75])
    if kind == "sourcils":
        return lambda p, n: np.array([np.sign(p[0]), 0, 0.35])
    if kind == "favoris":
        return lambda p, n: np.array([0, 0.2, -1.0])
    if style == "raie":  # raie à gauche du personnage (x > 0 sur le scan), cheveux tirés en arrière
        part = 0.55

        def raie(p, n):
            if p[2] > 2.3 and p[1] < 1.2:
                return np.array([0.9, 0.5, -0.15]) if p[0] > part else np.array([-0.45, 0.9, -0.1])
            return np.array([0.0, 0.55, -1.0])

        return raie
    return lambda p, n: np.array([0.0, 0.6, -0.8])


def build_portrait(bpy, key, cfg, size, samples):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    rng = np.random.default_rng(cfg["seed"])
    bust = Bust(bpy, cfg["pose"])
    bust.obj.data.materials.append(skin_material(bpy, cfg["tint"]))
    for p in bust.obj.data.polygons:
        p.use_smooth = True
    kind, opts = cfg["costume"]
    if kind == "redingote":
        clothes = costume_redingote(bpy, bust, **opts)
    else:
        clothes = costume_soutane(bpy, bust)
    groom = Groom(bpy, bust, [bust.obj] + clothes, rng)
    mats = {
        "gris": hair_material(bpy, "PoilsGris", cfg["melanin"], cfg["gray"]),
        "brun": hair_material(bpy, "PoilsBruns", cfg["melanin"], cfg["gray"]),
    }
    for kind, count, length, mat, opts in cfg["hair"]:
        opts = dict(opts)
        style = opts.pop("comb", None)
        groom.strands(kind, count, length, comb_fn(kind, style), mats[mat], **opts)
    if cfg.get("glasses"):
        lunettes(bpy, bust, [bust.obj])
    # Tout le buste tourne de trois quarts ; la tête a déjà sa pose sur les épaules.
    bust.obj.rotation_euler = (0, 0, math.radians(cfg.get("shoulders", 0)))
    bust.obj.scale = cfg.get("scale", (1, 1, 1))
    studio(bpy, cfg, size, samples)
    return bust


# --- La mer en tempête ------------------------------------------------------------------
MER_MOON = (-18, 16)  # direction de la lune (azimut, hauteur en degrés), vue de la caméra


def build_mer(bpy, size, samples):
    """Mer démontée (modificateur Ocean, écume), trois-mâts couché par la houle, phare sur
    son rocher ; la lune éclaire un chemin sur l'eau. Le ciel est peint ensuite."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    sc.render.resolution_x, sc.render.resolution_y = size
    sc.render.film_transparent = True
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "AgX - Medium High Contrast"
    w = bpy.data.worlds.new("Ciel")
    sc.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.03, 0.035, 0.045, 1)
    w.node_tree.nodes["Background"].inputs["Strength"].default_value = 1.0

    az, el = (math.radians(v) for v in MER_MOON)
    moon_dir = np.array([math.sin(az) * math.cos(el), math.cos(az) * math.cos(el), math.sin(el)])
    # Lune : disque lumineux très loin, que seuls les reflets voient, et sa lumière.
    bpy.ops.mesh.primitive_circle_add(vertices=48, radius=90, fill_type="NGON", location=tuple(moon_dir * 3000))
    disc = bpy.context.active_object
    look(disc, (0, 0, 0))
    disc.rotation_euler.rotate_axis("X", math.pi)
    emit = bpy.data.materials.new("Lune")
    emit.use_nodes = True
    nodes = emit.node_tree.nodes
    nodes.remove(nodes["Principled BSDF"])
    em = nodes.new("ShaderNodeEmission")
    em.inputs["Strength"].default_value = 60
    em.inputs["Color"].default_value = (0.9, 0.92, 0.85, 1)
    emit.node_tree.links.new(em.outputs[0], nodes["Material Output"].inputs["Surface"])
    disc.data.materials.append(emit)
    disc.visible_camera = False
    sun = bpy.data.objects.new("Clair", bpy.data.lights.new("Clair", "SUN"))
    sun.data.energy = 1.2
    sun.data.color = (0.75, 0.8, 0.9)
    sun.data.angle = math.radians(3)
    sc.collection.objects.link(sun)
    sun.location = tuple(moon_dir * 50)
    look(sun, (0, 0, 0))

    # Eau : la houle de près (Ocean), une grande nappe jusqu'à l'horizon.
    water = bpy.data.materials.new("Eau")
    water.use_nodes = True
    nt = water.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (0.006, 0.018, 0.02, 1)
    bsdf.inputs["Roughness"].default_value = 0.12
    bsdf.inputs["Subsurface Weight"].default_value = 0.0
    foam = nt.nodes.new("ShaderNodeAttribute")
    foam.attribute_name = "ecume"
    ramp = nt.nodes.new("ShaderNodeMapRange")
    ramp.inputs["From Min"].default_value = 0.15
    ramp.inputs["From Max"].default_value = 0.8
    nt.links.new(foam.outputs["Fac"], ramp.inputs["Value"])
    mixc = nt.nodes.new("ShaderNodeMix")
    mixc.data_type = "RGBA"
    nt.links.new(ramp.outputs["Result"], mixc.inputs["Factor"])
    mixc.inputs["A"].default_value = (0.006, 0.018, 0.02, 1)
    mixc.inputs["B"].default_value = (0.55, 0.6, 0.6, 1)
    nt.links.new(mixc.outputs["Result"], bsdf.inputs["Base Color"])
    mixr = nt.nodes.new("ShaderNodeMapRange")
    mixr.inputs["To Min"].default_value = 0.1
    mixr.inputs["To Max"].default_value = 0.8
    nt.links.new(ramp.outputs["Result"], mixr.inputs["Value"])
    nt.links.new(mixr.outputs["Result"], bsdf.inputs["Roughness"])

    bpy.ops.mesh.primitive_plane_add(size=2)
    sea = bpy.context.active_object
    sea.name = "Houle"
    oc = sea.modifiers.new("Ocean", "OCEAN")
    oc.geometry_mode = "GENERATE"
    oc.size = 1.0
    oc.spatial_size = 70
    oc.repeat_x = oc.repeat_y = 3
    oc.resolution = 18
    oc.wave_scale = 2.6
    oc.choppiness = 1.4
    oc.wind_velocity = 26
    oc.wave_alignment = 0.5
    oc.wave_direction = math.radians(70)
    oc.use_normals = True
    oc.use_foam = True
    oc.foam_layer_name = "ecume"
    oc.foam_coverage = 0.45
    oc.random_seed = 7
    oc.time = 3.0
    sea.location = (-105, -12, 0)
    sea.data.materials.append(water)
    bpy.ops.mesh.primitive_plane_add(size=20000, location=(0, 0, -0.6))
    far = bpy.context.active_object
    far.name = "Large"
    far_mat = water.copy()
    far.data.materials.append(far_mat)
    tex = bpy.data.textures.new("Vagues", "CLOUDS")
    tex.noise_scale = 6
    bump = far_mat.node_tree.nodes.new("ShaderNodeTexNoise")
    bump.inputs["Scale"].default_value = 0.08
    bm = far_mat.node_tree.nodes.new("ShaderNodeBump")
    bm.inputs["Strength"].default_value = 0.35
    far_mat.node_tree.links.new(bump.outputs["Fac"], bm.inputs["Height"])
    far_mat.node_tree.links.new(bm.outputs["Normal"], far_mat.node_tree.nodes["Principled BSDF"].inputs["Normal"])

    dark = principled(bpy, "Rocher", (0.03, 0.03, 0.03), 0.8)
    wall = principled(bpy, "Phare", (0.5, 0.48, 0.44), 0.7)
    wood = principled(bpy, "Coque", (0.035, 0.022, 0.015), 0.7)
    canvas = principled(bpy, "Voiles", (0.32, 0.3, 0.26), 0.9)
    canvas.node_tree.nodes["Principled BSDF"].inputs["Transmission Weight"].default_value = 0.2

    # Rocher et phare, à droite.
    for i, (x, y, s) in enumerate([(52, 150, 14), (60, 162, 18), (42, 158, 9), (70, 150, 10)]):
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=5, radius=1, location=(x, y, -2))
        r = bpy.context.active_object
        r.scale = (s, s * 0.8, s * 0.75)
        r.data.materials.append(dark)
        t = bpy.data.textures.new("Roc%d" % i, "VORONOI")
        t.noise_scale = 0.6
        dsp = r.modifiers.new("Relief", "DISPLACE")
        dsp.texture = t
        dsp.strength = 0.35
    bpy.ops.mesh.primitive_cone_add(vertices=40, radius1=2.6, radius2=1.8, depth=17, location=(58, 160, 19))
    tower = bpy.context.active_object
    tower.data.materials.append(wall)
    for p in tower.data.polygons:
        p.use_smooth = True
    bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=1.7, depth=2.6, location=(58, 160, 29))
    lantern = bpy.context.active_object
    glow = bpy.data.materials.new("Lanterne")
    glow.use_nodes = True
    gn = glow.node_tree.nodes
    gn.remove(gn["Principled BSDF"])
    ge = gn.new("ShaderNodeEmission")
    ge.inputs["Strength"].default_value = 40
    ge.inputs["Color"].default_value = (1.0, 0.8, 0.45, 1)
    glow.node_tree.links.new(ge.outputs[0], gn["Material Output"].inputs["Surface"])
    lantern.data.materials.append(glow)
    bpy.ops.mesh.primitive_cone_add(vertices=24, radius1=2.3, radius2=0.2, depth=2.2, location=(58, 160, 31.4))
    bpy.context.active_object.data.materials.append(dark)
    # Faisceau du phare : un cône de brume éclairée qui balaie vers la gauche.
    bpy.ops.mesh.primitive_cone_add(vertices=32, radius1=0.4, radius2=9, depth=90, location=(58, 160, 29))
    beam = bpy.context.active_object
    beam.rotation_euler = (math.radians(90), 0, math.radians(-118))
    beam.location = (58 - 45 * math.cos(math.radians(28)), 160 - 45 * math.sin(math.radians(28)), 28.4)
    haze = bpy.data.materials.new("Faisceau")
    haze.use_nodes = True
    hn = haze.node_tree.nodes
    hn.remove(hn["Principled BSDF"])
    vol = hn.new("ShaderNodeEmission")
    vol.inputs["Strength"].default_value = 0.0
    sct = hn.new("ShaderNodeVolumePrincipled")
    sct.inputs["Density"].default_value = 0.0
    sct.inputs["Emission Strength"].default_value = 0.05
    sct.inputs["Emission Color"].default_value = (1.0, 0.85, 0.55, 1)
    haze.node_tree.links.new(sct.outputs[0], hn["Material Output"].inputs["Volume"])
    beam.data.materials.append(haze)

    # Trois-mâts couché par une lame, à gauche.
    ship = bpy.data.objects.new("Navire", None)
    sc.collection.objects.link(ship)
    bpy.ops.mesh.primitive_cube_add(size=1)
    hull = bpy.context.active_object
    hull.scale = (16, 4.2, 3.2)
    hull.data.materials.append(wood)
    bev = hull.modifiers.new("Arrondi", "BEVEL")
    bev.width = 1.4
    bev.segments = 4
    taper = hull.modifiers.new("Effile", "SIMPLE_DEFORM")
    taper.deform_method = "TAPER"
    taper.deform_axis = "Z"
    taper.factor = 0.35
    hull.parent = ship
    for i, (x, hgt) in enumerate([(-6, 17), (0.5, 21), (6.5, 15)]):
        bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.22, depth=hgt, location=(x, 0, 1.6 + hgt / 2))
        mast = bpy.context.active_object
        mast.data.materials.append(wood)
        mast.parent = ship
        for k in range(3):
            z = 1.6 + hgt * (0.38 + 0.22 * k)
            wsail = 8.5 - 2.2 * k
            bpy.ops.mesh.primitive_plane_add(size=1, location=(x, -0.3, z - 1.6))
            sail = bpy.context.active_object
            sail.rotation_euler = (math.radians(90), 0, math.radians(8))
            sail.scale = (wsail, 3.1 - 0.5 * k, 1)
            sub = sail.modifiers.new("Toile", "SUBSURF")
            sub.levels = sub.render_levels = 3
            sub.subdivision_type = "SIMPLE"
            billow = bpy.data.textures.new("Gonfle%d%d" % (i, k), "CLOUDS")
            billow.noise_scale = 0.8
            dsp = sail.modifiers.new("Gonfle", "DISPLACE")
            dsp.texture = billow
            dsp.strength = 0.9
            sail.data.materials.append(canvas)
            sail.parent = ship
    ship.location = (-42, 120, 0.8)
    ship.rotation_euler = (math.radians(-7), math.radians(-17), math.radians(-24))
    ship.scale = (0.9, 0.9, 0.9)

    cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.lens = 30
    cam.location = (0, 0, 7.5)
    look(cam, (0, 100, 9.5))


def render_scene(bpy, path):
    sc = bpy.context.scene
    sc.render.filepath = path
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_depth = "16"
    bpy.ops.render.render(write_still=True)


# ---------------------------------------------------------------------------------------
# Peinture numérique (numpy + OpenCV)
# ---------------------------------------------------------------------------------------


def read_render(path):
    """Rendu PNG 16 bits → RGB flottant 0..1 (valeurs d'affichage)."""
    import cv2

    a = cv2.imread(path, cv2.IMREAD_UNCHANGED)
    a = a[:, :, :3][:, :, ::-1].astype(np.float32)
    return a / (65535.0 if a.max() > 255 else 255.0)


def luma(img):
    return img @ np.array([0.299, 0.587, 0.114], dtype=np.float32)


def kuwahara(img, radius, sectors=8, q=8.0):
    """Filtre de Kuwahara généralisé (secteurs lissés) : aplats de peintre, bords nets."""
    import cv2

    size = 2 * radius + 1
    yy, xx = np.mgrid[-radius : radius + 1, -radius : radius + 1].astype(np.float32)
    r = np.hypot(xx, yy)
    ang = np.arctan2(yy, xx)
    gauss = np.exp(-(r**2) / (2 * (radius / 2.2) ** 2)) * (r <= radius)
    means, scores = [], []
    for i in range(sectors):
        c = 2 * math.pi * i / sectors
        d = np.angle(np.exp(1j * (ang - c)))
        w = np.clip(np.cos(d * sectors / 4), 0, None) ** 2
        w = w * gauss
        w[radius, radius] = gauss[radius, radius] / sectors
        k = (w / w.sum()).astype(np.float32)
        m = cv2.filter2D(img, -1, k, borderType=cv2.BORDER_REFLECT)
        s = cv2.filter2D(img * img, -1, k, borderType=cv2.BORDER_REFLECT) - m * m
        means.append(m)
        scores.append(np.clip(s, 0, None).sum(axis=2))
    scores = np.stack(scores)
    logw = -q / 2 * np.log(scores + 1e-5)
    logw -= logw.max(axis=0)
    w = np.exp(logw)
    out = sum(w[i][:, :, None] * means[i] for i in range(sectors)) / w.sum(axis=0)[:, :, None]
    assert out.shape[:2] == img.shape[:2] and size > 0
    return out.astype(np.float32)


def flow(img, sigma):
    """Direction des formes (tangente aux contours), lissée : les coups de pinceau la suivent."""
    import cv2

    g = cv2.GaussianBlur(luma(img), (0, 0), 1.5)
    gx = cv2.Sobel(g, cv2.CV_32F, 1, 0, ksize=3)
    gy = cv2.Sobel(g, cv2.CV_32F, 0, 1, ksize=3)
    jxx = cv2.GaussianBlur(gx * gx, (0, 0), sigma)
    jyy = cv2.GaussianBlur(gy * gy, (0, 0), sigma)
    jxy = cv2.GaussianBlur(gx * gy, (0, 0), sigma)
    phi = 0.5 * np.arctan2(2 * jxy, jxx - jyy) + math.pi / 2
    strength = np.sqrt((jxx - jyy) ** 2 + 4 * jxy**2)
    # Là où rien ne guide le pinceau (peau, fond), hachures régulières en biais, comme un
    # peintre : sans ça le bruit s'enroule en tourbillons.
    k = np.clip(strength / (np.percentile(strength, 85) + 1e-6), 0, 1)[..., None] ** 0.7
    tan = np.stack([np.cos(phi), np.sin(phi)], axis=-1)
    tan *= np.sign(tan[..., :1] + 1e-6)  # même sens pour mélanger
    hatch = np.array([math.cos(math.radians(-55)), math.sin(math.radians(-55))])
    hatch = hatch * np.sign(hatch[0])
    mix = tan * k + hatch * (1 - k)
    mix /= np.linalg.norm(mix, axis=-1, keepdims=True) + 1e-6
    return mix[..., 0].astype(np.float32), mix[..., 1].astype(np.float32), strength


def lic(noise, tx, ty, length):
    """Convolution le long des lignes de courant : le bruit s'étire en traits de pinceau."""
    import cv2

    h, w = noise.shape
    gy, gx = np.mgrid[0:h, 0:w].astype(np.float32)
    acc = noise.copy()
    total = np.ones_like(noise)
    for sign in (1, -1):
        px, py = gx.copy(), gy.copy()
        dx, dy = tx * sign, ty * sign
        for k in range(1, length + 1):
            ndx = cv2.remap(tx, px, py, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)
            ndy = cv2.remap(ty, px, py, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)
            flip = (ndx * dx + ndy * dy) < 0  # une direction n'a pas de sens : on garde le cap
            ndx[flip], ndy[flip] = -ndx[flip], -ndy[flip]
            dx, dy = ndx, ndy
            px += dx
            py += dy
            wgt = 1 - k / (length + 1)
            acc += wgt * cv2.remap(noise, px, py, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)
            total += wgt
    return acc / total


def strokes(img, rng, length, grain):
    """Texture de coups de pinceau (0..1, moyenne 0,5) qui suivent les formes."""
    import cv2

    h, w = img.shape[:2]
    tx, ty, _ = flow(cv2.GaussianBlur(img, (0, 0), 3), 9)
    dots = (rng.random((h, w)) < 0.12).astype(np.float32)
    dots = cv2.GaussianBlur(dots, (0, 0), grain)
    t = lic(dots, tx, ty, length)
    t = (t - t.mean()) / (t.std() + 1e-6)
    return np.clip(0.5 + 0.18 * t, 0, 1).astype(np.float32)


def canvas_weave(h, w, rng, period=4.2):
    """Grain de toile : fils de trame et de chaîne légèrement irréguliers."""
    import cv2

    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    wob = cv2.GaussianBlur(rng.standard_normal((h, w)).astype(np.float32), (0, 0), 9) * 6
    a = np.sin(2 * math.pi * (xx + wob) / period)
    b = np.sin(2 * math.pi * (yy - wob) / period)
    over = np.sin(math.pi * (xx + wob) / period) * np.sin(math.pi * (yy - wob) / period) > 0
    weave = np.where(over, a, b) * 0.5 + 0.5
    return weave.astype(np.float32)


def craquelure(h, w, rng, cell, strength):
    """Réseau de craquelures du vernis : cellules de Voronoï déformées, traits fins brisés."""
    import cv2

    seeds = np.ones((h, w), np.uint8)
    n = int(h * w / (cell * cell))
    seeds[rng.integers(0, h, n), rng.integers(0, w, n)] = 0
    _, labels = cv2.distanceTransformWithLabels(seeds, cv2.DIST_L2, 5, labelType=cv2.DIST_LABEL_CCOMP)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    wx = cv2.GaussianBlur(rng.standard_normal((h, w)).astype(np.float32), (0, 0), cell * 0.3) * cell * 0.9
    wy = cv2.GaussianBlur(rng.standard_normal((h, w)).astype(np.float32), (0, 0), cell * 0.3) * cell * 0.9
    lab = cv2.remap(labels.astype(np.float32), xx + wx, yy + wy, cv2.INTER_NEAREST, borderMode=cv2.BORDER_REFLECT)
    edge = np.zeros((h, w), np.float32)
    edge[:, 1:] += lab[:, 1:] != lab[:, :-1]
    edge[1:, :] += lab[1:, :] != lab[:-1, :]
    edge = np.clip(edge, 0, 1)
    keep = cv2.GaussianBlur(rng.random((h, w)).astype(np.float32), (0, 0), cell * 0.6)
    keep = (keep - keep.mean()) / (keep.std() + 1e-6)
    patch = low_noise(h, w, rng, cell * 6)
    edge *= np.clip(keep * 1.2 + 0.2, 0, 1) * np.clip(patch * 0.9 + 0.3, 0, 1)
    return cv2.GaussianBlur(edge, (0, 0), 0.6) * strength


def low_noise(h, w, rng, sigma):
    import cv2

    n = cv2.GaussianBlur(rng.standard_normal((h, w)).astype(np.float32), (0, 0), sigma)
    return (n - n.mean()) / (n.std() + 1e-6)


def paint(img, rng, opts=None):
    """Rendu 3D → tableau ancien : aplats, coups de pinceau en relief, glacis bruns, vernis
    jauni, toile, craquelures, crasse et bords assombris."""
    import cv2

    o = {"radius": 5, "stroke": 12, "grain": 1.4, "crack": 1.0, "dirt": 1.0, "varnish": 1.0}
    o.update(opts or {})
    h, w = img.shape[:2]
    base = kuwahara(img, o["radius"])
    # Coups de pinceau : deux échelles, lumière rasante sur la matière (empâtements).
    fine = strokes(base, rng, o["stroke"], o["grain"])
    big = strokes(cv2.GaussianBlur(base, (0, 0), 2), rng, o["stroke"] * 2, o["grain"] * 2.2)
    height = 0.6 * fine + 0.4 * big
    lum = luma(base)
    hgt = cv2.GaussianBlur(height, (0, 0), 0.8) * (0.4 + lum)  # plus de matière dans les clairs
    sx = cv2.Sobel(hgt, cv2.CV_32F, 1, 0, ksize=3)
    sy = cv2.Sobel(hgt, cv2.CV_32F, 0, 1, ksize=3)
    relief = np.clip(-(sx * -0.7 + sy * -0.7) * 1.6, -1, 1)  # lumière en haut à gauche
    col = base * (1 + 0.11 * (height - 0.5))[:, :, None]
    col += (relief * 0.035 * (0.3 + lum))[:, :, None]
    # Glacis et vernis : noirs bruns, saturation retenue, jaunissement des clairs.
    lum = luma(col)[:, :, None]
    col = lum + (col - lum) * 0.82
    shadow = np.array([0.055, 0.038, 0.022], np.float32)
    col = shadow + (1 - shadow) * np.clip(col, 0, 1) ** 1.06
    varnish = np.array([1.0, 0.92, 0.74], np.float32)
    col = col * (1 - 0.55 * o["varnish"] + 0.55 * o["varnish"] * varnish)
    # Toile et craquelures.
    weave = canvas_weave(h, w, rng)
    col *= (0.965 + 0.05 * weave)[:, :, None]
    cracks = craquelure(h, w, rng, 24, 0.3 * o["crack"]) + craquelure(h, w, rng, 10, 0.12 * o["crack"])
    lit = np.roll(np.roll(cracks, 1, 0), 1, 1)
    col = col * (1 - cracks * (0.35 + 0.65 * luma(col)))[:, :, None] + (lit * 0.05)[:, :, None]
    # Crasse : nuages sombres, bords et coins noircis par la fumée, poussière.
    grime = low_noise(h, w, rng, 40) * 0.5 + low_noise(h, w, rng, 12) * 0.25
    col *= (1 - 0.09 * o["dirt"] * np.clip(grime + 0.4, 0, 2))[:, :, None]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    dx, dy = (xx / w - 0.5) * 2, (yy / h - 0.5) * 2
    vign = np.clip(1 - 0.55 * (dx**2 + dy**2) ** 1.4, 0.25, 1)
    col *= vign[:, :, None]
    specks = rng.random((h, w))
    col[specks < 0.0007] *= 0.45
    light = specks > 0.9996
    col[light] = col[light] * 0.4 + np.array([0.75, 0.68, 0.55]) * 0.6
    return np.clip(col, 0, 1)


def finish(img, size):
    """Réduction à la taille finale, un peu de netteté."""
    import cv2

    out = cv2.resize(img, size, interpolation=cv2.INTER_AREA)
    blur = cv2.GaussianBlur(out, (0, 0), 1.0)
    return np.clip(out + 0.35 * (out - blur), 0, 1)


def fbm(h, w, rng, scale, octaves=6, stretch=1.0, gain=0.55):
    """Bruit fractal 0..1 (nuages), étiré à l'horizontale par stretch."""
    import cv2

    acc = np.zeros((h, w), np.float32)
    amp, total = 1.0, 0.0
    for o in range(octaves):
        gh = max(2, int(h / scale * 2**o))
        gw = max(2, int(w / scale * 2**o / stretch))
        grid = rng.random((gh, gw)).astype(np.float32)
        acc += amp * cv2.resize(grid, (w, h), interpolation=cv2.INTER_CUBIC)
        total += amp
        amp *= gain
    acc /= total
    return (acc - acc.min()) / (acc.max() - acc.min() + 1e-6)


def bolt(mask, rng, start, end, width, branches=3, depth=0):
    """Éclair : zigzag qui avance de start vers end (écarts cumulés), branches plus fines."""
    import cv2

    start, end = np.array(start, float), np.array(end, float)
    span = np.linalg.norm(end - start)
    n = 34
    side = np.array([-(end - start)[1], (end - start)[0]]) / (span + 1e-6)
    off, pts = 0.0, [start]
    for k in range(1, n + 1):
        t = k / n
        off += rng.normal(0, span * 0.035)
        off *= 0.85
        pts.append(start + (end - start) * t + side * off * (1 - t * 0.3))
    for k, (a, b) in enumerate(zip(pts[:-1], pts[1:])):
        wk = max(1, int(round(width * (1 - 0.5 * k / n))))
        cv2.line(mask, tuple(int(v) for v in a), tuple(int(v) for v in b), 1.0, wk, cv2.LINE_AA)
    if depth < 2:
        for _ in range(branches):
            i = int(rng.integers(4, n - 8))
            a = pts[i]
            ang = math.atan2(*(end - start)[::-1]) + rng.choice([-1, 1]) * rng.uniform(0.4, 0.9)
            e = a + np.array([math.cos(ang), math.sin(ang)]) * span * rng.uniform(0.15, 0.3)
            bolt(mask, rng, a, e, max(1, width * 0.55), 2, depth + 1)


def storm_sky(h, w, rng, moon, horizon, lightning=None, clouds=0.55):
    """Ciel d'orage nocturne : nuages lourds, lune voilée au liseré argenté, éclair lointain."""
    import cv2

    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    t = np.clip(yy / (horizon * h), 0, 1)[:, :, None]
    top, low = np.array([0.012, 0.016, 0.026]), np.array([0.085, 0.09, 0.095])
    sky = top * (1 - t) + low * t
    mx, my = moon[0] * w, moon[1] * h
    d = np.hypot(xx - mx, yy - my) / w
    glow = np.exp(-d / 0.2)[:, :, None]
    core = np.exp(-d / 0.03)[:, :, None]
    moon_col = np.array([0.8, 0.82, 0.76])
    n = fbm(h, w, rng, 300, stretch=2.8)
    n2 = fbm(h, w, rng, 70, stretch=1.6, octaves=5)
    dens = np.clip((0.8 * n + 0.4 * n2 - (1.02 - clouds)) * 2.6, 0, 1)
    dens = np.clip(dens + 0.45 * (1 - t[:, :, 0]) ** 2.5 - 0.35 * np.exp(-d / 0.07), 0, 1)  # trouée autour de la lune
    dens = dens * dens * (3 - 2 * dens)
    c = dens[:, :, None]
    # Bords des nuages tournés vers la lune : liseré argenté.
    blur = cv2.GaussianBlur(dens, (0, 0), 2.5)
    gy, gx = np.gradient(blur)
    vx, vy = mx - xx, my - yy
    vn = np.hypot(vx, vy) + 1e-6
    facing = np.clip(-(gx * vx + gy * vy) / vn * 40, 0, 1)[:, :, None]
    cloud = np.array([0.03, 0.034, 0.045]) * (0.6 + 0.8 * n2[:, :, None])
    out = (sky + moon_col * (0.28 * glow + 0.5 * core)) * (1 - c) + cloud * c
    out += moon_col * glow * (2.2 * c * (1 - c) * (0.4 + n2[:, :, None]) + 0.9 * facing)
    disc = np.clip((0.016 - d) / 0.002, 0, 1)[:, :, None]
    veil = np.clip(c * 1.3, 0, 0.85)
    out = out * (1 - disc) + (np.array([0.95, 0.94, 0.86]) * (1 - veil) + out * veil) * disc
    if lightning:
        m = np.zeros((h, w), np.float32)
        (x0, y0), (x1, y1) = lightning
        bolt(m, rng, (x0 * w, y0 * h), (x1 * w, y1 * h), max(2, w // 450))
        halo = cv2.GaussianBlur(m, (0, 0), w * 0.006) * 3 + cv2.GaussianBlur(m, (0, 0), w * 0.05) * 9
        flash = np.clip(halo, 0, 1.2)[:, :, None] * (0.35 + 0.65 * c)
        out = out + flash * np.array([0.32, 0.36, 0.48]) + m[:, :, None] * np.array([0.9, 0.93, 1.0])
    return np.clip(out, 0, 1).astype(np.float32)


def gaze(img, eyes, light=(-1.0, -1.0)):
    """Regard de peintre : orbites noyées d'ombre, iris sombre et un petit éclat de lumière
    (le modèle a l'air de fixer celui qui regarde le tableau)."""
    import cv2

    h, w = img.shape[:2]
    out = img.copy()
    lx, ly = np.array(light) / np.hypot(*light)
    for ex, ey in eyes:
        cx, cy = ex * w, ey * h
        socket = np.zeros((h, w), np.float32)
        cv2.ellipse(socket, (int(cx), int(cy - 0.004 * w)), (int(0.048 * w), int(0.03 * w)), 0, 0, 360, 1.0, -1)
        socket = cv2.GaussianBlur(socket, (0, 0), 0.014 * w)
        out *= (1 - 0.55 * socket)[:, :, None]
        iris = np.zeros((h, w), np.float32)
        cv2.circle(iris, (int(cx), int(cy + 0.002 * w)), int(0.012 * w), 1.0, -1, cv2.LINE_AA)
        iris = cv2.GaussianBlur(iris, (0, 0), 0.003 * w)
        out *= (1 - 0.55 * iris)[:, :, None]
        glint = np.zeros((h, w), np.float32)
        gx, gy = cx + lx * 0.005 * w, cy + ly * 0.004 * w
        cv2.circle(glint, (int(gx), int(gy)), max(1, int(0.0035 * w)), 1.0, -1, cv2.LINE_AA)
        glint = cv2.GaussianBlur(glint, (0, 0), 0.0012 * w)
        out += (glint * 0.75)[:, :, None] * np.array([0.95, 0.9, 0.8])
    return np.clip(out, 0, 1)


def deface(img, eyes, rng):
    """Yeux crevés au couteau (la peinture arrachée montre l'apprêt clair de la toile) et une
    longue entaille de la toile."""
    import cv2

    h, w = img.shape[:2]
    ground = np.array([0.8, 0.74, 0.6], np.float32)
    scrape = np.zeros((h, w), np.float32)
    for ex, ey in eyes:
        cx, cy = ex * w, ey * h
        for _ in range(16):
            ang = rng.normal(0, 0.45) + (math.pi / 2 if rng.random() < 0.25 else 0)
            length = rng.uniform(0.035, 0.08) * w
            ox, oy = rng.normal(0, 0.012 * w, 2)
            pts = []
            for t in np.linspace(-0.5, 0.5, 7):
                pts.append((cx + ox + math.cos(ang) * length * t + rng.normal(0, 1.2), cy + oy + math.sin(ang) * length * t + rng.normal(0, 1.2)))
            pts = np.array(pts, np.int32).reshape(-1, 1, 2)
            cv2.polylines(scrape, [pts], False, 1.0, int(rng.integers(1, 4)), cv2.LINE_AA)
        gouge = np.zeros((h, w), np.float32)
        cv2.ellipse(gouge, (int(cx), int(cy)), (int(0.028 * w), int(0.017 * w)), rng.uniform(-15, 15), 0, 360, 1.0, -1)
        rough = fbm(h, w, rng, 12, octaves=3)
        scrape = np.maximum(scrape, gouge * (rough > 0.38))
    scrape = cv2.GaussianBlur(scrape, (0, 0), 0.7)
    rim = np.clip(cv2.dilate(scrape, np.ones((3, 3), np.uint8)) - scrape, 0, 1)
    tex = (0.85 + 0.15 * fbm(h, w, rng, 6, octaves=2))[:, :, None]
    out = img * (1 - scrape[:, :, None]) + ground * tex * scrape[:, :, None]
    out *= (1 - 0.6 * rim)[:, :, None]
    # Entaille : fente sombre, lèvres claires (fils de la toile), en travers du bas du tableau.
    cut = np.zeros((h, w), np.float32)
    lips = np.zeros((h, w), np.float32)
    a, b = np.array([0.66 * w, 0.58 * h]), np.array([0.2 * w, 0.97 * h])
    prev = a
    for t in np.linspace(0, 1, 40)[1:]:
        p = a + (b - a) * t + rng.normal(0, 1.5, 2)
        width = 1 + 5 * math.sin(math.pi * t) ** 0.7
        cv2.line(cut, tuple(prev.astype(int)), tuple(p.astype(int)), 1.0, max(1, int(width)), cv2.LINE_AA)
        cv2.line(lips, tuple((prev + (2, -3)).astype(int)), tuple((p + (2, -3)).astype(int)), 1.0, 1, cv2.LINE_AA)
        prev = p
    out = out * (1 - cut[:, :, None]) + np.array([0.015, 0.012, 0.01]) * cut[:, :, None]
    lips = lips * (1 - cut)
    out = out * (1 - lips[:, :, None]) + (ground * 0.85) * lips[:, :, None]
    return np.clip(out, 0, 1)


def save_png(img, path):
    from PIL import Image

    Image.fromarray((np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB").save(path, optimize=True)


def eye_points(bpy, bust):
    """Place des deux yeux dans l'image (0..1, origine en haut à gauche)."""
    from bpy_extras.object_utils import world_to_camera_view
    from mathutils import Vector

    sc = bpy.context.scene
    bpy.context.view_layer.update()
    mw = bust.obj.matrix_world
    pts = []
    for e in bust.to_posed([(-EYE[0], EYE[1], EYE[2]), (EYE[0], EYE[1], EYE[2])]):
        v = world_to_camera_view(sc, sc.camera, mw @ Vector(tuple(e)))
        pts.append((v.x, 1 - v.y))
    return pts


def screen_point(bpy, world):
    from bpy_extras.object_utils import world_to_camera_view
    from mathutils import Vector

    sc = bpy.context.scene
    bpy.context.view_layer.update()
    v = world_to_camera_view(sc, sc.camera, Vector(tuple(world)))
    return (v.x, 1 - v.y)


def render_internat(raw, size):
    """La vraie façade du jeu (aperçu Blender de la carte), vue de derrière le portail."""
    import subprocess

    data = os.path.join(raw, "tableau.json")
    subprocess.run(["lune", "run", "dev/apercu/scene.luau", data, "tableau"], cwd=ROOT, check=True)
    subprocess.run(
        ["python3", "tools/apercu_scene.py", "--json", data, "--out", raw, "--res", "%dx%d" % size, "--transparent"],
        cwd=ROOT,
        check=True,
    )
    return os.path.join(raw, "tableau_internat.png")


def read_rgba(path):
    from PIL import Image

    a = np.asarray(Image.open(path).convert("RGBA")).astype(np.float32) / 255
    return a[:, :, :3], a[:, :, 3:]


def main():
    import json

    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--seulement", default="")
    ap.add_argument("--brouillon", action="store_true")
    ap.add_argument("--peinture", action="store_true")
    ap.add_argument("--brut", default="")
    ap.add_argument("--planche", default="")
    args = ap.parse_args()
    keys = ["Portrait1", "Portrait2", "Portrait3", "Portrait4", "Internat", "Mer"]
    if args.seulement:
        keys = [k for k in keys if k in args.seulement.split(",")]
    scale = 0.5 if args.brouillon else 1.5
    psize = tuple(int(v * scale) for v in PORTRAIT_SIZE)
    lsize = tuple(int(v * scale) for v in PAYSAGE_SIZE)
    samples = 24 if args.brouillon else 96
    raw = os.path.abspath(args.brut or os.path.join(CACHE, "rendus"))
    os.makedirs(raw, exist_ok=True)

    def raw_path(key, ext=".png"):
        return os.path.join(raw, key + ext)

    # 1. Rendus 3D.
    if not args.peinture:
        import bpy

        for key in keys:
            if key in PORTRAITS:
                bust = build_portrait(bpy, key, PORTRAITS[key], psize, samples)
                info = {"yeux": eye_points(bpy, bust)}
                render_scene(bpy, raw_path(key))
            elif key == "Mer":
                build_mer(bpy, lsize, samples)
                az, el = (math.radians(v) for v in MER_MOON)
                moon = np.array([math.sin(az) * math.cos(el), math.cos(az) * math.cos(el), math.sin(el)]) * 3000
                info = {"lune": screen_point(bpy, moon)}
                render_scene(bpy, raw_path(key))
            elif key == "Internat":
                os.replace(render_internat(raw, lsize), raw_path(key))
                info = {}
            else:
                continue
            with open(raw_path(key, ".json"), "w") as f:
                json.dump(info, f)
            print("rendu 3D :", key, flush=True)

    # 2. Peinture.
    os.makedirs(OUT, exist_ok=True)
    for key in keys:
        rng = np.random.default_rng(sum(map(ord, key)) * 7919)
        if key.startswith("Portrait"):
            src = "Portrait1" if key == "Portrait4" else key
            img = read_render(raw_path(src))
            with open(raw_path(src, ".json")) as f:
                info = json.load(f)
            img = paint(img, rng, {"crack": 1.6, "dirt": 1.5} if key == "Portrait4" else None)
            if PORTRAITS.get(key, {}).get("gaze"):
                img = gaze(img, info["yeux"])
            if key == "Portrait4":
                img = deface(img, info["yeux"], rng)
            img = finish(img, PORTRAIT_SIZE)
        elif key == "Mer":
            col, alpha = read_rgba(raw_path(key))
            with open(raw_path(key, ".json")) as f:
                info = json.load(f)
            h, w = col.shape[:2]
            sky = storm_sky(h, w, rng, info["lune"], 0.55, lightning=((0.78, 0.12), (0.86, 0.5)), clouds=0.6)
            img = col * alpha + sky * (1 - alpha)
            img = finish(paint(img, rng, {"radius": 6, "stroke": 12}), PAYSAGE_SIZE)
        elif key == "Internat":
            col, alpha = read_rgba(raw_path(key))
            h, w = col.shape[:2]
            sky = storm_sky(h, w, rng, (0.8, 0.16), 0.75, lightning=((0.12, 0.05), (0.2, 0.55)), clouds=0.6)
            img = col * alpha + sky * (1 - alpha)
            img = finish(paint(img, rng, {"radius": 5, "stroke": 11}), PAYSAGE_SIZE)
        save_png(img, os.path.join(OUT, key + ".png"))
        print("tableau :", key, flush=True)

    if args.planche:
        from PIL import Image

        tiles = [Image.open(os.path.join(OUT, k + ".png")).convert("RGB") for k in keys]
        hgt = 400
        tiles = [t.resize((int(t.width * hgt / t.height), hgt)) for t in tiles]
        sheet = Image.new("RGB", (sum(t.width for t in tiles) + 10 * (len(tiles) + 1), hgt + 20), (24, 22, 20))
        x = 10
        for t in tiles:
            sheet.paste(t, (x, 10))
            x += t.width + 10
        sheet.save(args.planche)


if __name__ == "__main__":
    main()
