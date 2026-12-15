#!/usr/bin/env python3
"""Icônes des badges Roblox (Config.Badges) dans assets/badges/<Clé>.png, 512 × 512.

De vraies médailles de métal ciselé, rendues en 3D par Blender (Cycles) :
  - bronze vieilli, bord perlé, bandeau où le nom est frappé en capitales romaines (police
    Cinzel, OFL) le long du cercle ;
  - au centre, un champ d'émail translucide sur un fond guilloché (rayons gravés qui
    brillent sous l'émail), entouré d'un filet d'or ;
  - un sujet en relief, or ou argent :
      PremiereEvasion  grille de fer forgé entrouverte sous un croissant de lune (émail nuit)
      SansEgratignure  écu intact que trois griffures n'ont pas touché (émail vert)
      Liberateur       cadenas ouvert, chaîne brisée (émail ambre)
      NuitCauchemar    crâne d'argent devant la pleine lune (émail sang) ; crâne
                       « ScatteringSkull » des modèles Khronos (CC0), comme celui du décor
      Archiviste       livre ouvert et plume (émail prune)
Fond transparent ; Roblox rogne l'icône en cercle : tout tient dans le disque.

    python3 tools/gen_badges.py [--out dossier] [--seulement Cle1,Cle2] [--brouillon]

Dépendances : bpy (Blender en module), numpy, Pillow ; police Cinzel téléchargée une fois
depuis Google Fonts (cache ~/.cache/moui-ui).
"""

import argparse
import math
import os
import re
import sys
import urllib.request

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZE = 512
FONT_CACHE = os.path.join(os.path.expanduser("~"), ".cache", "moui-ui")
SKULL_COMMIT = "6927e3f720516e33929f0361d564a2c075f4b3d2"
SKULL_URL = (
    "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/"
    + SKULL_COMMIT
    + "/Models/ScatteringSkull/glTF-Binary/ScatteringSkull.glb"
)

# clé -> (titre frappé sur le bandeau, couleur de l'émail)
BADGES = {
    "PremiereEvasion": ("PREMIÈRE ÉVASION", (0.012, 0.03, 0.11)),
    "SansEgratignure": ("SANS UNE ÉGRATIGNURE", (0.01, 0.075, 0.035)),
    "Liberateur": ("LIBÉRATEUR", (0.2, 0.06, 0.01)),
    "NuitCauchemar": ("NUIT DE CAUCHEMAR", (0.2, 0.004, 0.006)),
    "Archiviste": ("ARCHIVISTE", (0.07, 0.015, 0.05)),
}

R_FIELD = 0.64  # rayon du champ d'émail (le disque fait 1)


def google_font(family, weight):
    os.makedirs(FONT_CACHE, exist_ok=True)
    path = os.path.join(FONT_CACHE, f"{family}-{weight}.ttf")
    if not os.path.exists(path):
        url = f"https://fonts.googleapis.com/css2?family={family.replace(' ', '+')}:wght@{weight}"
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/4.0"})
        css = urllib.request.urlopen(req, timeout=30).read().decode()
        ttf = re.search(r"url\((https://[^)]+\.ttf)\)", css).group(1)
        urllib.request.urlretrieve(ttf, path)
    return path


def skull_file():
    path = os.path.join(os.path.expanduser("~"), ".cache", "moui-decor", "ScatteringSkull.glb")
    if not os.path.exists(path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        urllib.request.urlretrieve(SKULL_URL, path)
    return path


# --- Matériaux --------------------------------------------------------------------------


def node_mat(bpy, name):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    return mat, mat.node_tree.nodes, mat.node_tree.links, mat.node_tree.nodes["Principled BSDF"]


def metal(bpy, name, color, rough=0.3, patina=0.5, wear=0.12, metallic=1.0, reach=0.06):
    """Métal vieilli : rugosité qui varie, crasse sombre dans les creux (occlusion)."""
    mat, n, ln, bsdf = node_mat(bpy, name)
    bsdf.inputs["Metallic"].default_value = metallic
    noise = n.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 9.0
    noise.inputs["Detail"].default_value = 8.0
    rmap = n.new("ShaderNodeMapRange")
    rmap.inputs["To Min"].default_value = max(0.05, rough - wear)
    rmap.inputs["To Max"].default_value = rough + wear
    ln.new(noise.outputs["Fac"], rmap.inputs["Value"])
    ln.new(rmap.outputs["Result"], bsdf.inputs["Roughness"])
    ao = n.new("ShaderNodeAmbientOcclusion")
    ao.inputs["Distance"].default_value = reach
    ao.samples = 8
    dirt = n.new("ShaderNodeMix")
    dirt.data_type = "RGBA"
    dirt.inputs["A"].default_value = tuple(c * 0.22 for c in color) + (1,)
    dirt.inputs["B"].default_value = (*color, 1)
    curve = n.new("ShaderNodeMapRange")
    curve.inputs["From Min"].default_value = 0.35 * patina
    curve.inputs["From Max"].default_value = 1.0
    ln.new(ao.outputs["AO"], curve.inputs["Value"])
    ln.new(curve.outputs["Result"], dirt.inputs["Factor"])
    ln.new(dirt.outputs["Result"], bsdf.inputs["Base Color"])
    return mat


def enamel(bpy, color):
    """Émail translucide sur fond guilloché : le relief est sous le vernis (normale du fond
    gravée, normale du vernis lisse)."""
    mat, n, ln, bsdf = node_mat(bpy, "Email")
    coord = n.new("ShaderNodeTexCoord")
    sep = n.new("ShaderNodeSeparateXYZ")
    ln.new(coord.outputs["Object"], sep.inputs[0])
    ang = n.new("ShaderNodeMath")
    ang.operation = "ARCTAN2"
    ln.new(sep.outputs["Y"], ang.inputs[0])
    ln.new(sep.outputs["X"], ang.inputs[1])
    rays = n.new("ShaderNodeMath")
    rays.operation = "SINE"
    mul = n.new("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    mul.inputs[1].default_value = 72.0
    ln.new(ang.outputs[0], mul.inputs[0])
    ln.new(mul.outputs[0], rays.inputs[0])
    rad = n.new("ShaderNodeVectorMath")
    rad.operation = "LENGTH"
    ln.new(coord.outputs["Object"], rad.inputs[0])
    ripple = n.new("ShaderNodeMath")
    ripple.operation = "SINE"
    rm = n.new("ShaderNodeMath")
    rm.operation = "MULTIPLY"
    rm.inputs[1].default_value = 90.0
    ln.new(rad.outputs["Value"], rm.inputs[0])
    ln.new(rm.outputs[0], ripple.inputs[0])
    mix = n.new("ShaderNodeMath")
    mix.operation = "MULTIPLY"
    ln.new(rays.outputs[0], mix.inputs[0])
    ln.new(ripple.outputs[0], mix.inputs[1])
    pat = n.new("ShaderNodeMath")
    pat.operation = "ADD"
    ln.new(rays.outputs[0], pat.inputs[0])
    ln.new(mix.outputs[0], pat.inputs[1])
    pat.inputs[1].default_value = 0.0
    bump = n.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.14
    bump.inputs["Distance"].default_value = 0.004
    ln.new(pat.outputs[0], bump.inputs["Height"])
    ln.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    # Le fond guilloché est un métal clair ; l'émail coloré est un vernis épais par-dessus.
    bsdf.inputs["Metallic"].default_value = 0.85
    bsdf.inputs["Base Color"].default_value = tuple(min(1, c * 1.6 + 0.03) for c in color) + (1,)
    bsdf.inputs["Roughness"].default_value = 0.25
    bsdf.inputs["Coat Weight"].default_value = 1.0
    bsdf.inputs["Coat Roughness"].default_value = 0.03
    bsdf.inputs["Coat IOR"].default_value = 1.55
    bsdf.inputs["Coat Tint"].default_value = tuple(min(1, c * 1.8) for c in color) + (1,)
    return mat


def plain(bpy, name, color, rough=0.5, metallic=0.0):
    mat, _, _, bsdf = node_mat(bpy, name)
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metallic
    return mat


# --- Formes -----------------------------------------------------------------------------


def finish_obj(bpy, obj, mat, bevel=0.0, smooth=True, parent=None):
    if mat is not None:
        obj.data.materials.clear()
        obj.data.materials.append(mat)
    if obj.type == "MESH" and smooth:
        for p in obj.data.polygons:
            p.use_smooth = True
    if bevel > 0 and obj.type == "MESH":
        b = obj.modifiers.new("Arrondi", "BEVEL")
        b.width = bevel
        b.segments = 3
        b.limit_method = "ANGLE"
        b.harden_normals = False
    if parent is not None:
        obj.parent = parent
    return obj


def box(bpy, size, loc, mat, rot=(0, 0, 0), bevel=0.01, parent=None):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.active_object
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    return finish_obj(bpy, o, mat, bevel, smooth=False, parent=parent)


def cyl(bpy, r, depth, loc, mat, rot=(0, 0, 0), verts=32, bevel=0.0, parent=None):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth, location=loc, rotation=rot)
    return finish_obj(bpy, bpy.context.active_object, mat, bevel, smooth=bevel > 0, parent=parent)


def cone(bpy, r1, r2, depth, loc, mat, rot=(0, 0, 0), verts=16, parent=None):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2, depth=depth, location=loc, rotation=rot)
    return finish_obj(bpy, bpy.context.active_object, mat, 0, smooth=True, parent=parent)


def torus(bpy, R, r, loc, mat, rot=(0, 0, 0), scale=(1, 1, 1), parent=None):
    bpy.ops.mesh.primitive_torus_add(major_radius=R, minor_radius=r, major_segments=64, minor_segments=16, location=loc, rotation=rot)
    o = bpy.context.active_object
    o.scale = scale
    return finish_obj(bpy, o, mat, 0, smooth=True, parent=parent)


def ball(bpy, r, loc, mat, scale=(1, 1, 1), parent=None):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, radius=r, location=loc)
    o = bpy.context.active_object
    o.scale = scale
    return finish_obj(bpy, o, mat, 0, smooth=True, parent=parent)


def slab(bpy, outline, depth, z, mat, bevel=0.012, name="Forme", holes=()):
    """Plaque découpée d'après un contour 2D (x, y), épaisseur depth, posée à la hauteur z."""
    import bmesh

    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    verts = [bm.verts.new((x, y, z)) for x, y in outline]
    face = bm.faces.new(verts)
    for hole in holes:
        hv = [bm.verts.new((x, y, z)) for x, y in hole]
        for a, b in zip(hv, hv[1:] + hv[:1]):
            bm.edges.new((a, b))
    if holes:
        bmesh.ops.triangle_fill(bm, use_beauty=True, use_dissolve=False, edges=bm.edges[:])
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if _inside_any(f.calc_center_median(), holes)], context="FACES")
    else:
        bmesh.ops.triangulate(bm, faces=[face])
    ext = bmesh.ops.extrude_face_region(bm, geom=bm.faces[:])
    bmesh.ops.translate(bm, verts=[v for v in ext["geom"] if isinstance(v, bmesh.types.BMVert)], vec=(0, 0, depth))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return finish_obj(bpy, o, mat, bevel, smooth=False)


def _inside_any(p, polys):
    for poly in polys:
        x, y = p[0], p[1]
        inside = False
        for (x1, y1), (x2, y2) in zip(poly, poly[1:] + poly[:1]):
            if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1 + 1e-12) + x1:
                inside = not inside
        if inside:
            return True
    return False


def letters(bpy, text, font, radius, z, size, mat, center_deg=90, top=True):
    """Lettres frappées le long du cercle (en haut : lues de gauche à droite)."""
    from PIL import ImageFont

    pil = ImageFont.truetype(font.filepath, 200)
    widths = [pil.getlength(ch) / 200 * size * 1.02 + size * 0.06 for ch in text]
    total = sum(widths)
    span = total / radius
    a = math.radians(center_deg) + (span / 2 if top else -span / 2)
    objs = []
    for ch, w in zip(text, widths):
        step = w / radius
        mid = a - step / 2 if top else a + step / 2
        a = a - step if top else a + step
        if ch == " ":
            continue
        cu = bpy.data.curves.new("Lettre", "FONT")
        cu.body = ch
        cu.font = font
        cu.size = size
        cu.align_x = "CENTER"
        cu.align_y = "CENTER"
        cu.extrude = 0.012
        cu.bevel_depth = 0.004
        cu.bevel_resolution = 2
        o = bpy.data.objects.new("Lettre", cu)
        bpy.context.scene.collection.objects.link(o)
        o.location = (radius * math.cos(mid), radius * math.sin(mid), z)
        o.rotation_euler = (0, 0, mid - math.pi / 2 if top else mid + math.pi / 2)
        o.data.materials.append(mat)
        objs.append(o)
    return objs


def star(bpy, r, loc, mat, points=4, depth=0.02):
    pts = []
    for i in range(points * 2):
        a = math.pi / 2 + i * math.pi / points
        rr = r if i % 2 == 0 else r * 0.38
        pts.append((loc[0] + rr * math.cos(a), loc[1] + rr * math.sin(a)))
    return slab(bpy, pts, depth, loc[2], mat, bevel=0.004, name="Etoile")


# --- Médaille ---------------------------------------------------------------------------


def medal(bpy, title, color, font):
    """Le disque : bord perlé, bandeau du titre, filet d'or, champ d'émail."""
    import bmesh

    bronze = metal(bpy, "Bronze", (0.62, 0.42, 0.2), rough=0.34, patina=0.8)
    gold = metal(bpy, "Or", (1.0, 0.74, 0.32), rough=0.2, patina=0.5, wear=0.08)
    # Profil tourné (rayon, hauteur) : champ creux, bandeau, bord bombé.
    prof = [
        (0.0, 0.0),
        (R_FIELD + 0.02, 0.0),
        (R_FIELD + 0.03, 0.05),
        (0.86, 0.05),
        (0.875, 0.075),
        (0.9, 0.11),
        (0.94, 0.125),
        (0.975, 0.11),
        (0.995, 0.07),
        (1.0, 0.02),
        (0.99, -0.02),
    ]
    me = bpy.data.meshes.new("Medaille")
    bm = bmesh.new()
    vs = [bm.verts.new((r, 0, z)) for r, z in prof]
    es = [bm.edges.new((a, b)) for a, b in zip(vs[:-1], vs[1:])]
    bmesh.ops.spin(bm, geom=vs + es, cent=(0, 0, 0), axis=(0, 0, 1), angle=2 * math.pi, steps=160, use_duplicate=False)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(me)
    bm.free()
    disc = bpy.data.objects.new("Medaille", me)
    bpy.context.scene.collection.objects.link(disc)
    finish_obj(bpy, disc, bronze)
    # Perles du bord.
    for i in range(64):
        a = 2 * math.pi * i / 64
        ball(bpy, 0.021, (0.94 * math.cos(a), 0.94 * math.sin(a), 0.13), bronze)
    # Filet d'or autour du champ, et un second filet au bord intérieur du bandeau.
    torus(bpy, R_FIELD + 0.025, 0.018, (0, 0, 0.045), gold)
    torus(bpy, 0.87, 0.01, (0, 0, 0.07), gold)
    # Champ d'émail.
    bpy.ops.mesh.primitive_circle_add(vertices=128, radius=R_FIELD + 0.02, fill_type="NGON", location=(0, 0, 0.012))
    field = finish_obj(bpy, bpy.context.active_object, enamel(bpy, color), smooth=False)
    field.name = "Email"
    # Bandeau d'émail noir sous le titre (lettres d'or bien lisibles).
    me = bpy.data.meshes.new("Bandeau")
    bm = bmesh.new()
    inner = [bm.verts.new(((R_FIELD + 0.045) * math.cos(a), (R_FIELD + 0.045) * math.sin(a), 0.051)) for a in np.linspace(0, 2 * math.pi, 160, endpoint=False)]
    outer = [bm.verts.new((0.858 * math.cos(a), 0.858 * math.sin(a), 0.051)) for a in np.linspace(0, 2 * math.pi, 160, endpoint=False)]
    for i in range(160):
        j = (i + 1) % 160
        bm.faces.new((inner[i], inner[j], outer[j], outer[i]))
    bm.to_mesh(me)
    bm.free()
    band = bpy.data.objects.new("Bandeau", me)
    bpy.context.scene.collection.objects.link(band)
    black = plain(bpy, "EmailNoir", (0.006, 0.005, 0.005), 0.55)
    black.node_tree.nodes["Principled BSDF"].inputs["Specular IOR Level"].default_value = 0.25
    finish_obj(bpy, band, black, smooth=False)
    # Titre en haut, trois étoiles en bas.
    size = 0.13 if len(title) <= 12 else (0.118 if len(title) <= 17 else 0.104)
    letters(bpy, title, font, 0.758, 0.052, size, gold)
    for k, deg in enumerate((252, 270, 288)):
        a = math.radians(deg)
        star(bpy, 0.035 if k != 1 else 0.05, (0.758 * math.cos(a), 0.758 * math.sin(a), 0.052), gold)
    return {"bronze": bronze, "gold": gold}


# --- Sujets -----------------------------------------------------------------------------
Z0 = 0.015  # dessus du champ


def subject_gate(bpy, mats):
    """Grille de fer forgé : un battant fermé, l'autre entrouvert ; croissant de lune."""
    gold = mats["gold"]
    iron = metal(bpy, "Fer", (0.28, 0.27, 0.27), rough=0.35, patina=0.6)
    h, w = 0.62, 0.25
    base_y = -0.4
    for s in (-1, 1):
        box(bpy, (0.09, 0.72, 0.06), (s * 0.43, base_y + 0.36, Z0 + 0.03), iron, bevel=0.012)
        box(bpy, (0.12, 0.05, 0.08), (s * 0.43, base_y + 0.72, Z0 + 0.04), gold, bevel=0.01)
        box(bpy, (0.12, 0.05, 0.08), (s * 0.43, base_y + 0.0, Z0 + 0.04), gold, bevel=0.01)
        ball(bpy, 0.05, (s * 0.43, base_y + 0.76, Z0 + 0.07), gold)
    # Battant gauche (fermé) : barreaux à pointes.
    def leaf(x0, x1, z_tilt):
        objs = []
        for i in range(5):
            x = x0 + (x1 - x0) * (i + 0.5) / 5
            top = base_y + h + 0.06 * math.sin(math.pi * (i + 0.5) / 5)
            objs.append(cyl(bpy, 0.012, top - base_y, (x, (top + base_y) / 2, Z0 + 0.03), iron, rot=(math.pi / 2, 0, 0), verts=12))
            objs.append(cone(bpy, 0.028, 0.0, 0.07, (x, top + 0.03, Z0 + 0.03), gold, rot=(-math.pi / 2, 0, 0), verts=4))
        for y in (base_y + 0.06, base_y + 0.42):
            objs.append(box(bpy, (abs(x1 - x0), 0.025, 0.025), ((x0 + x1) / 2, y, Z0 + 0.03), iron, bevel=0.005))
        objs.append(torus(bpy, 0.06, 0.008, ((x0 + x1) / 2, base_y + 0.24, Z0 + 0.03), gold, rot=(0, 0, 0)))
        return objs

    leaf(-0.37, -0.03, 0)
    right = leaf(0.03, 0.37, 0)
    pivot = bpy.data.objects.new("Charniere", None)
    bpy.context.scene.collection.objects.link(pivot)
    pivot.location = (0.37, 0, Z0 + 0.03)
    for o in right:
        o.parent = pivot
        o.location = o.location - pivot.location
    pivot.rotation_euler = (0, math.radians(50), 0)
    # Croissant de lune : disque moins un disque décalé (booléen).
    moon = cyl(bpy, 0.15, 0.03, (-0.06, 0.45, Z0 + 0.015), gold, verts=64)
    cut = cyl(bpy, 0.125, 0.1, (0.01, 0.45, Z0 + 0.015), None, verts=64)
    boo = moon.modifiers.new("Croissant", "BOOLEAN")
    boo.operation = "DIFFERENCE"
    boo.object = cut
    bpy.context.view_layer.objects.active = moon
    bpy.ops.object.modifier_apply(modifier=boo.name)
    bpy.data.objects.remove(cut)
    bev = moon.modifiers.new("Arrondi", "BEVEL")
    bev.width = 0.008
    bev.segments = 3
    for x, y, r in ((0.22, 0.44, 0.03), (0.34, 0.32, 0.022), (0.12, 0.52, 0.018), (-0.3, 0.4, 0.02)):
        star(bpy, r, (x, y, Z0), gold, points=4)


def shield_outline(scale=1.0, cx=0.0, cy=0.0):
    pts = []
    w, top, bottom = 0.3 * scale, 0.36 * scale, -0.42 * scale
    pts.append((cx - w, cy + top))
    pts.append((cx + w, cy + top))
    for i in range(1, 21):
        t = i / 20
        x = w * (1 - t**1.6)
        y = top - 0.12 * scale - (top - 0.12 * scale - bottom) * t
        y = y - 0.02 * scale * math.sin(math.pi * t)
        pts.append((cx + x, cy + y))
    for i in range(19, 0, -1):
        t = i / 20
        x = w * (1 - t**1.6)
        y = top - 0.12 * scale - (top - 0.12 * scale - bottom) * t
        y = y - 0.02 * scale * math.sin(math.pi * t)
        pts.append((cx - x, cy + y))
    pts.append((cx - w, cy + top - 0.12 * scale))
    pts.insert(1, pts[0])
    return pts[1:]


def subject_shield(bpy, mats):
    """Écu d'argent intact, liseré d'or ; trois griffures creusent l'émail autour de lui."""
    gold = mats["gold"]
    silver = metal(bpy, "Argent", (0.9, 0.9, 0.92), rough=0.14, patina=0.4, wear=0.05)
    scar = plain(bpy, "Griffure", (0.004, 0.003, 0.003), 0.9)
    # Griffures : trois coups de griffe passés juste à côté de l'écu (en haut à droite).
    for k in range(3):
        off = (k - 1) * 0.075
        pts_a, pts_b = [], []
        for i in range(25):
            t = i / 24
            x = 0.16 + 0.4 * t + off * 0.83 + 0.03 * math.sin(math.pi * t)
            y = 0.56 - 0.58 * t + off * 0.56
            wdt = 0.016 * math.sin(math.pi * t) ** 1.1 + 0.001
            pts_a.append((x + wdt, y + wdt))
            pts_b.append((x - wdt, y - wdt))
        slab(bpy, pts_a + pts_b[::-1], 0.004, Z0 + 0.001, scar, bevel=0.0, name="Griffure")
    outer = shield_outline(1.0)
    slab(bpy, outer, 0.05, Z0, gold, bevel=0.015, name="Ecu")
    inner = shield_outline(0.86, 0, -0.01)
    body = slab(bpy, inner, 0.05, Z0 + 0.012, silver, bevel=0.02, name="EcuArgent")
    body.scale = (1, 1, 1)
    # Croix en relief sur l'écu, et un clou d'or au centre.
    box(bpy, (0.05, 0.5, 0.02), (0, -0.02, Z0 + 0.07), gold, bevel=0.008)
    box(bpy, (0.36, 0.05, 0.02), (0, 0.09, Z0 + 0.07), gold, bevel=0.008)
    ball(bpy, 0.035, (0, 0.09, Z0 + 0.085), gold, scale=(1, 1, 0.6))


def subject_lock(bpy, mats):
    """Cadenas ouvert, anse relevée ; une chaîne brisée de part et d'autre."""
    gold = mats["gold"]
    steel = metal(bpy, "Acier", (0.62, 0.62, 0.64), rough=0.22, patina=0.6)
    dark = plain(bpy, "Serrure", (0.01, 0.008, 0.006), 0.5)
    body = slab(
        bpy,
        [(-0.2, -0.32), (0.2, -0.32), (0.22, -0.28), (0.22, 0.05), (0.2, 0.08), (-0.2, 0.08), (-0.22, 0.05), (-0.22, -0.28)],
        0.09,
        Z0 + 0.02,
        gold,
        bevel=0.03,
        name="Cadenas",
    )
    body.name = "Cadenas"
    # Trou de serrure.
    cyl(bpy, 0.035, 0.02, (0, -0.07, Z0 + 0.115), dark, verts=24)
    box(bpy, (0.03, 0.09, 0.02), (0, -0.13, Z0 + 0.115), dark, bevel=0.0)
    # Anse : demi-tore et deux jambes ; ouverte (relevée et tournée).
    pivot = bpy.data.objects.new("Anse", None)
    bpy.context.scene.collection.objects.link(pivot)
    pivot.location = (0.13, 0.06, Z0 + 0.065)
    bpy.ops.mesh.primitive_torus_add(major_radius=0.13, minor_radius=0.03, major_segments=48, minor_segments=16, location=(0, 0, 0))
    t = bpy.context.active_object
    import bmesh

    bm = bmesh.new()
    bm.from_mesh(t.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.y < -0.001], context="VERTS")
    bm.to_mesh(t.data)
    bm.free()
    finish_obj(bpy, t, steel, smooth=True)
    t.location = (-0.13, 0.24, 0)
    t.parent = pivot
    for x, hgt in ((-0.26, 0.24), (0.0, 0.12)):
        c = cyl(bpy, 0.03, hgt, (x, 0.24 - hgt / 2, 0), steel, rot=(math.pi / 2, 0, 0), verts=16)
        c.parent = pivot
    pivot.location = (0.13, 0.12, Z0 + 0.065)
    pivot.rotation_euler = (0, 0, math.radians(-28))
    # Chaîne brisée.
    for side in (-1, 1):
        for i in range(4):
            x = side * (0.3 + i * 0.105)
            y = -0.12 + i * 0.07 * side * 0.2
            rot = (0, 0, 0) if i % 2 == 0 else (math.pi / 2, 0, 0)
            link = torus(bpy, 0.055, 0.016, (x, y, Z0 + 0.04), steel, rot=rot, scale=(1.35, 0.8, 1))
            if i == 3:
                link.scale = (1.35, 0.8, 1)
                link.rotation_euler = (math.radians(30), 0, math.radians(side * 25))
        # Maillon cassé : un tore ouvert.
    for x, y in ((0.27, 0.4), (-0.3, 0.38), (0.05, 0.47)):
        star(bpy, 0.025, (x, y, Z0), gold)


def subject_skull(bpy, mats):
    """Crâne d'argent (modèle ScatteringSkull, CC0) devant la pleine lune."""
    gold = mats["gold"]
    bone = metal(bpy, "Os", (0.7, 0.63, 0.5), rough=0.45, patina=1.5, wear=0.1, metallic=0.1, reach=0.22)
    moonm = metal(bpy, "LuneOr", (0.62, 0.44, 0.2), rough=0.5, patina=0.6, metallic=0.6)
    cyl(bpy, 0.46, 0.02, (0, 0.04, Z0 + 0.01), moonm, verts=96, bevel=0.008)
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=skull_file())
    new = [o for o in bpy.data.objects if o not in before]
    meshes = [o for o in new if o.type == "MESH"]
    # Chaque maillage reçoit sa transformation complète (parents compris), puis on retire
    # les parents : le crâne est alors tel qu'à l'import (visage vers -Y, haut vers +Z).
    from mathutils import Matrix

    for o in meshes:
        o.data.transform(o.matrix_world)
        o.parent = None
        o.matrix_world = Matrix.Identity(4)
    for o in new:
        if o.type != "MESH":
            bpy.data.objects.remove(o)
    skull = meshes[0]
    co = np.array([v.co[:] for v in skull.data.vertices])
    lo, hi = co.min(axis=0), co.max(axis=0)
    # Tourné face à la caméra (qui regarde vers -Z) : visage vers +Z, haut vers +Y.
    height = hi[2] - lo[2]
    s = 0.74 / height
    skull.data.transform(Matrix.Translation((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -(lo[2] + hi[2]) / 2)))
    skull.scale = (s, s, s)
    skull.rotation_mode = "XYZ"  # l'import glTF tourne en quaternions
    skull.rotation_euler = (math.radians(-98), 0, 0)
    skull.location = (0, 0.0, Z0 + 0.04 + (hi[1] - lo[1]) * s / 2)
    finish_obj(bpy, skull, bone, smooth=True)
    for x, y in ((0.36, 0.4), (-0.42, 0.34), (0.5, 0.1)):
        star(bpy, 0.025, (x, y, Z0), gold)


def subject_book(bpy, mats):
    """Livre ouvert aux pages bombées, plume d'oie posée en travers."""
    gold = mats["gold"]
    page = plain(bpy, "Page", (0.52, 0.45, 0.32), 0.6)
    leather = metal(bpy, "Reliure", (0.7, 0.48, 0.22), rough=0.3, patina=0.7)
    ink = plain(bpy, "Encre", (0.08, 0.05, 0.03), 0.5)
    import bmesh

    # Couverture.
    box(bpy, (0.86, 0.56, 0.03), (0, -0.06, Z0 + 0.015), leather, bevel=0.012)
    # Pages : deux feuilles bombées (grille déformée).
    for side in (-1, 1):
        me = bpy.data.meshes.new("Pages")
        bm = bmesh.new()
        nx, ny = 24, 12
        grid = {}
        for i in range(nx + 1):
            for j in range(ny + 1):
                u, v = i / nx, j / ny
                x = side * (0.01 + 0.39 * u)
                y = -0.31 + 0.5 * v
                z = Z0 + 0.03 + 0.07 * math.sin(math.pi * u) ** 0.7 * (1 - 0.25 * u) + 0.01
                grid[i, j] = bm.verts.new((x, y, z))
        for i in range(nx):
            for j in range(ny):
                f = [grid[i, j], grid[i + 1, j], grid[i + 1, j + 1], grid[i, j + 1]]
                bm.faces.new(f if side > 0 else f[::-1])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        bm.to_mesh(me)
        bm.free()
        o = bpy.data.objects.new("Pages", me)
        bpy.context.scene.collection.objects.link(o)
        sol = o.modifiers.new("Epaisseur", "SOLIDIFY")
        sol.thickness = 0.035
        finish_obj(bpy, o, page, smooth=True)
        # Lignes d'écriture.
        for k in range(7):
            y = -0.25 + k * 0.055
            for seg in range(2):
                u0, u1 = 0.12 + seg * 0.4, 0.45 + seg * 0.43
                x0, x1 = side * (0.01 + 0.39 * u0), side * (0.01 + 0.39 * u1)
                um = (u0 + u1) / 2
                z = Z0 + 0.03 + 0.07 * math.sin(math.pi * um) ** 0.7 * (1 - 0.25 * um) + 0.012
                box(bpy, (abs(x1 - x0), 0.008, 0.004), ((x0 + x1) / 2, y, z), ink, bevel=0.0)
    # Plume : tuyau et barbes.
    quill = bpy.data.objects.new("Plume", None)
    bpy.context.scene.collection.objects.link(quill)
    feather = metal(bpy, "Barbes", (0.55, 0.4, 0.2), rough=0.45, patina=0.9)
    cyl(bpy, 0.008, 0.78, (0, 0, 0), gold, rot=(0, math.pi / 2, 0), verts=10).parent = quill
    for i in range(36):
        t = i / 35
        x = -0.12 + 0.5 * t
        length = 0.15 * math.sin(math.pi * min(1, t * 1.1)) ** 0.6 + 0.01
        for s in (-1, 1):
            b = box(bpy, (0.016, length, 0.006), (x + length * 0.3, s * (length / 2 + 0.006), 0.004), feather, bevel=0.0)
            b.rotation_euler = (0, 0, s * math.radians(-28))
            b.parent = quill
    cone(bpy, 0.008, 0.0, 0.06, (-0.42, 0, 0), gold, rot=(0, -math.pi / 2, 0), verts=8).parent = quill
    quill.location = (0.06, 0.06, Z0 + 0.16)
    quill.rotation_euler = (math.radians(8), math.radians(-6), math.radians(38))
    for x, y in ((-0.3, 0.38), (0.33, -0.36), (-0.36, -0.34)):
        star(bpy, 0.022, (x, y, Z0), gold)


SUBJECTS = {
    "PremiereEvasion": subject_gate,
    "SansEgratignure": subject_shield,
    "Liberateur": subject_lock,
    "NuitCauchemar": subject_skull,
    "Archiviste": subject_book,
}


def studio_light():
    """Éclairage de studio fourni avec Blender (Poly Haven, CC0)."""
    import glob

    for base in sys.path:
        found = glob.glob(os.path.join(base, "bpy", "*", "datafiles", "studiolights", "world", "studio.exr"))
        if found:
            return found[0]
    raise SystemExit("studio.exr introuvable (datafiles de bpy)")


def scene(bpy, res, samples):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    sc.render.resolution_x = sc.render.resolution_y = res
    sc.render.film_transparent = True
    sc.render.image_settings.color_mode = "RGBA"
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "AgX - Medium High Contrast"
    world = bpy.data.worlds.new("Atelier")
    sc.world = world
    world.use_nodes = True
    nt = world.node_tree
    env = nt.nodes.new("ShaderNodeTexEnvironment")
    env.image = bpy.data.images.load(studio_light())
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.inputs["Rotation"].default_value = (math.radians(70), 0, math.radians(30))
    coord = nt.nodes.new("ShaderNodeTexCoord")
    nt.links.new(coord.outputs["Generated"], mapping.inputs["Vector"])
    nt.links.new(mapping.outputs["Vector"], env.inputs["Vector"])
    nt.links.new(env.outputs["Color"], nt.nodes["Background"].inputs["Color"])
    nt.nodes["Background"].inputs["Strength"].default_value = 0.9
    key = bpy.data.objects.new("Principale", bpy.data.lights.new("Principale", "AREA"))
    key.data.energy = 260
    key.data.size = 1.6
    key.data.color = (1.0, 0.93, 0.82)
    sc.collection.objects.link(key)
    key.location = (-2.2, 2.4, 3.2)
    from mathutils import Vector

    key.rotation_euler = (Vector((0, 0, 0)) - key.location).to_track_quat("-Z", "Y").to_euler()
    rim = bpy.data.objects.new("Contre", bpy.data.lights.new("Contre", "AREA"))
    rim.data.energy = 90
    rim.data.size = 2.5
    rim.data.color = (0.8, 0.85, 1.0)
    sc.collection.objects.link(rim)
    rim.location = (2.5, -2.0, 1.6)
    rim.rotation_euler = (Vector((0, 0, 0)) - rim.location).to_track_quat("-Z", "Y").to_euler()
    cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 2.06
    cam.location = (0, 0, 6)


def render_badge(bpy, key, out, res, samples, font_path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    font = bpy.data.fonts.load(font_path)
    title, color = BADGES[key]
    mats = medal(bpy, title, color, font)
    SUBJECTS[key](bpy, mats)
    scene(bpy, res, samples)
    tmp = os.path.join(os.path.dirname(out), "." + key + ".rendu.png")
    bpy.context.scene.render.filepath = tmp
    bpy.ops.render.render(write_still=True)
    from PIL import Image, ImageDraw

    img = Image.open(tmp).convert("RGBA").resize((SIZE, SIZE), Image.LANCZOS)
    # Bord net : disque antialiasé (Roblox rogne en cercle de toute façon).
    k = 4
    mask = Image.new("L", (SIZE * k, SIZE * k), 0)
    ImageDraw.Draw(mask).ellipse((2 * k, 2 * k, SIZE * k - 2 * k, SIZE * k - 2 * k), fill=255)
    mask = mask.resize((SIZE, SIZE), Image.LANCZOS)
    alpha = Image.fromarray(np.minimum(np.asarray(img.getchannel("A")), np.asarray(mask)).astype(np.uint8))
    img.putalpha(alpha)
    img.save(out, optimize=True)
    os.remove(tmp)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", default=os.path.join(ROOT, "assets", "badges"))
    parser.add_argument("--seulement", default="")
    parser.add_argument("--brouillon", action="store_true")
    args = parser.parse_args()
    import bpy

    os.makedirs(args.out, exist_ok=True)
    font_path = google_font("Cinzel", 700)
    keys = [k for k in BADGES if not args.seulement or k in args.seulement.split(",")]
    res, samples = (512, 24) if args.brouillon else (1024, 128)
    for key in keys:
        path = os.path.abspath(os.path.join(args.out, key + ".png"))
        render_badge(bpy, key, path, res, samples, font_path)
        print(path, flush=True)


if __name__ == "__main__":
    sys.exit(main())
