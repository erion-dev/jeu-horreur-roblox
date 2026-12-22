"""
Atelier de meubles (Blender en module Python) : fabrique un vrai modèle 3D à partir de formes
arrondies, de moulures tournées, de tubes et de tissus simulés, habillées de matières scannées
(Poly Haven, CC0), puis cuit le tout dans une seule image par meuble.

Repère : celui des meubles de Map/Builder (en studs) : X à droite, Y vers le haut depuis le sol,
Z vers le fond (dos du meuble), devant vers -Z.

    a = Atelier("Tabouret")
    a.box((1.6, 0.2, 1.6), (0, 1.8, 0), a.mat("bois", (82, 60, 42)))
    a.lathe([(0.1, 0), (0.14, 0.4), (0.08, 1.7)], (0.6, 0, 0.6), a.mat("bois", (60, 42, 30)))
    a.finish()          -> assets/models/decor/Tabouret.fbx + textures + fiche

Cuisson (Cycles) : couleur avec crasse dans les creux et usure sur les arêtes, relief (normal map
OpenGL, arêtes adoucies), rugosité et métal.
"""

import json
import math
import os
import random

import bmesh
import bpy
import numpy as np
import polyhaven
from mathutils import Euler, Matrix, Vector, noise

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODELS = os.path.join(ROOT, "assets", "models", "decor")
MAPS = os.path.join(ROOT, "assets", "textures", "decor")

# Roblox (x, y, z) -> Blender (x, -z, y) : l'export FBX (avant -Z, haut Y) fait le retour.
AXES = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))

# nom -> (texture Poly Haven ou None, studs par motif, relief, rugosité moyenne, métal,
#         usure des arêtes, couleur de l'usure (fois la couleur) ou RVB, crasse)
KINDS = {
    "bois": ("wood_table_worn", 5.0, 0.25, 0.62, 0, 0.55, 1.75, 0.75),
    "boisfin": ("fine_grained_wood", 4.0, 0.3, 0.55, 0, 0.5, 1.8, 0.7),
    "planche": ("wood_planks_grey", 5.0, 0.9, 0.85, 0, 0.5, 1.5, 0.8),
    "brut": ("rough_wood", 4.0, 0.9, 0.9, 0, 0.4, 1.4, 0.8),
    "ecaille": ("wood_peeling_paint_weathered", 5.0, 0.6, 0.75, 0, 0.5, 1.6, 0.8),
    "tole": ("green_metal_rust", 5.0, 0.35, 0.5, 0, 0.8, (74, 44, 28), 0.8),
    "acier": ("metal_plate_02", 5.0, 0.35, 0.45, 1, 0.6, 1.7, 0.8),
    "fonte": ("metal_plate_02", 3.0, 0.6, 0.62, 0.6, 0.6, 2.2, 0.8),
    "rouille": ("rusty_metal_04", 5.0, 0.6, 0.85, 0.2, 0.4, 1.5, 0.7),
    "oxyde": ("rust_coarse_01", 4.0, 0.4, 0.8, 0.3, 0.4, 1.6, 0.6),
    "inox": ("metal_plate_02", 6.0, 0.12, 0.34, 1, 0.3, 1.3, 0.75),
    "laiton": (None, 1.0, 0.1, 0.36, 1, 0.6, 1.5, 0.85),
    "email": (None, 1.0, 0.05, 0.22, 0, 0.9, (52, 34, 26), 0.8),
    "faience": (None, 1.0, 0.03, 0.12, 0, 0.0, 1.0, 0.7),
    "lin": ("rough_linen", 1.6, 0.4, 0.95, 0, 0.0, 1.0, 0.55),
    "laine": ("poly_wool_herringbone", 1.6, 0.6, 0.98, 0, 0.25, 1.3, 0.6),
    "jute": ("hessian_230", 1.6, 0.8, 0.98, 0, 0.2, 1.2, 0.6),
    "cuir": ("brown_leather", 2.0, 0.4, 0.5, 0, 0.6, 1.9, 0.7),
    "marbre": ("marble_01", 9.0, 0.1, 0.35, 0, 0.3, 1.2, 0.6),
    "pierre": ("concrete_wall_007", 7.0, 0.5, 0.9, 0, 0.4, 1.3, 0.8),
    "beton": ("concrete_floor_02", 7.0, 0.6, 0.92, 0, 0.4, 1.3, 0.7),
    "carton": ("hessian_380", 3.0, 0.15, 0.95, 0, 0.4, 1.25, 0.6),
    "papier": (None, 1.0, 0.03, 0.9, 0, 0.3, 0.7, 0.5),
    "cire": (None, 1.0, 0.05, 0.4, 0, 0.0, 1.0, 0.35),
    "caoutchouc": (None, 1.0, 0.1, 0.75, 0, 0.3, 1.6, 0.6),
    "terre": ("mud_forest", 3.0, 1.0, 1.0, 0, 0.0, 1.0, 0.5),
    "terrecuite": ("concrete_wall_007", 4.0, 0.4, 0.9, 0, 0.4, 1.3, 0.8),
    "relie": ("book_pattern", 2.0, 0.4, 0.75, 0, 0.7, 1.8, 0.6),
    "chair": ("brown_mud_leaves_01", 6.0, 0.25, 0.35, 0, 0.0, 1.0, 0.7),
}


def linear(rgb):
    out = []
    for v in rgb[:3]:
        c = v / 255
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return out


_means = {}


def image_mean(path):
    """Couleur moyenne (linéaire) d'une texture : sert à lui donner la teinte voulue."""
    if path not in _means:
        from PIL import Image

        px = np.asarray(Image.open(path).convert("RGB").resize((64, 64)), dtype=np.float32) / 255
        px = np.where(px <= 0.04045, px / 12.92, ((px + 0.055) / 1.055) ** 2.4)
        _means[path] = [max(float(v), 1e-3) for v in px.reshape(-1, 3).mean(0)]
    return _means[path]


class Atelier:
    def __init__(self, key, seed=1, tex=1024, wear=1.0, dirt=1.0, credit="", smooth=38):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        self.key, self.tex, self.wear, self.dirt, self.credit = key, tex, wear, dirt, credit
        self.smooth = smooth
        self.rng = random.Random(seed)
        self.objects = []
        self.materials = {}
        noise.seed_set(seed)

    def rand(self, a, b):
        return self.rng.uniform(a, b)

    # ------------------------------------------------------------------ matières

    def mat(self, kind, color=None, scale=1.0, rough=None, wear=None, dirt=None, bump=None, along=None):
        """Matière `kind` à la couleur moyenne `color` (RVB 0-255). `along` = "x", "y" ou "z" :
        sens des fibres du bois (repère du meuble)."""
        ident = (kind, color, scale, rough, wear, dirt, bump, along)
        if ident in self.materials:
            return self.materials[ident]
        texture, studs, relief, r0, metal, w0, w_color, d0 = KINDS[kind]
        rough = r0 if rough is None else rough
        wear = (w0 if wear is None else wear) * self.wear
        dirt = (d0 if dirt is None else dirt) * self.dirt
        bump = relief if bump is None else bump
        m = bpy.data.materials.new(f"M{len(self.materials)}_{kind}")
        m.use_nodes = True
        tree = m.node_tree
        tree.nodes.clear()
        new, link = tree.nodes.new, tree.links.new

        def value(v):
            n = new("ShaderNodeValue")
            n.outputs[0].default_value = v
            return n.outputs[0]

        def math_(op, a, b, clamp=False):
            n = new("ShaderNodeMath")
            n.operation, n.use_clamp = op, clamp
            for slot, v in zip(n.inputs, (a, b)):
                if hasattr(v, "links"):
                    link(v, slot)
                else:
                    slot.default_value = v
            return n.outputs[0]

        def mix(fac, a, b, blend="MIX"):
            n = new("ShaderNodeMix")
            n.data_type, n.blend_type = "RGBA", blend
            for slot, v in ((n.inputs[0], fac), (n.inputs[6], a), (n.inputs[7], b)):
                if hasattr(v, "links"):
                    link(v, slot)
                elif isinstance(v, (int, float)):
                    slot.default_value = v
                else:
                    slot.default_value = (*v[:3], 1)
            return n.outputs[2]

        def ramp(v, lo, hi):
            n = new("ShaderNodeMapRange")
            n.interpolation_type = "SMOOTHSTEP"
            link(v, n.inputs[0])
            n.inputs[1].default_value, n.inputs[2].default_value = lo, hi
            return n.outputs[0]

        def perlin(size, detail=6, distortion=0.0, offset=0.0):
            n = new("ShaderNodeTexNoise")
            n.inputs["Scale"].default_value = size
            n.inputs["Detail"].default_value = detail
            n.inputs["Distortion"].default_value = distortion
            shift = new("ShaderNodeVectorMath")
            shift.inputs[1].default_value = (offset, offset * 1.7, offset * 0.6)
            link(coords.outputs["Object"], shift.inputs[0])
            link(shift.outputs[0], n.inputs["Vector"])
            return n.outputs[0]

        coords = new("ShaderNodeTexCoord")
        mapping = new("ShaderNodeMapping")
        # Point « Origine » : chaque pièce a son propre décalage de texture (attribut).
        shift = new("ShaderNodeAttribute")
        shift.attribute_name = "Decalage"
        add = new("ShaderNodeVectorMath")
        link(coords.outputs["Object"], add.inputs[0])
        link(shift.outputs["Vector"], add.inputs[1])
        link(add.outputs[0], mapping.inputs["Vector"])
        k = 1 / (studs * scale)
        mapping.inputs["Scale"].default_value = (k, k, k)

        def image(path, data):
            n = new("ShaderNodeTexImage")
            n.image = bpy.data.images.load(path, check_existing=True)
            if data:
                n.image.colorspace_settings.name = "Non-Color"
            n.projection = "BOX"
            n.projection_blend = 0.15
            link(mapping.outputs[0], n.inputs[0])
            return n.outputs[0]

        color = color or (128, 128, 128)
        base = linear(color)
        height = None
        if texture:
            path = polyhaven.texture(texture, "Diffuse")
            mean = image_mean(path)
            raw = image(path, False)
            # Le motif en luminance à la teinte voulue, avec un peu de ses vraies couleurs.
            bw = new("ShaderNodeRGBToBW")
            link(raw, bw.inputs[0])
            lum = 0.2126 * mean[0] + 0.7152 * mean[1] + 0.0722 * mean[2]
            grey = math_("MULTIPLY", bw.outputs[0], 1 / lum)
            tinted = new("ShaderNodeVectorMath")
            tinted.operation = "SCALE"
            tinted.inputs[0].default_value = base
            link(grey, tinted.inputs["Scale"])
            own = new("ShaderNodeVectorMath")
            own.operation = "MULTIPLY"
            link(raw, own.inputs[0])
            own.inputs[1].default_value = [b / m_ for b, m_ in zip(base, mean)]
            col = mix(0.45, tinted.outputs[0], own.outputs[0])
            disp = polyhaven.texture(texture, "Displacement")
            height = image(disp, True) if disp else grey
            rough_path = polyhaven.texture(texture, "Rough")
            rgh = image(rough_path, True) if rough_path else value(0.5)
            rgh_bw = new("ShaderNodeRGBToBW")
            link(rgh, rgh_bw.inputs[0])
            rough_out = math_("ADD", math_("MULTIPLY", math_("SUBTRACT", rgh_bw.outputs[0], 0.5), 0.5), rough, True)
        else:
            tone = perlin(1.3, 8, 0.4)
            col = mix(ramp(tone, 0.3, 0.75), [v * 0.82 for v in base], [v * 1.1 for v in base])
            rough_out = math_("ADD", math_("MULTIPLY", math_("SUBTRACT", tone, 0.5), 0.35), rough, True)
            height = perlin(9, 4)
        # Taches : grandes nuances sombres et claires.
        stain = perlin(0.45, 8, 1.2, 3.1)
        col = mix(math_("MULTIPLY", ramp(stain, 0.5, 0.72), 0.45), col, [v * 0.42 for v in base])
        metal_out = value(metal)

        if wear > 0:
            # Usure des arêtes : écart entre la normale arrondie et la vraie, mangé par du bruit.
            bevel = new("ShaderNodeBevel")
            bevel.samples = 6
            bevel.inputs[0].default_value = 0.07
            geo = new("ShaderNodeNewGeometry")
            dot = new("ShaderNodeVectorMath")
            dot.operation = "DOT_PRODUCT"
            link(bevel.outputs[0], dot.inputs[0])
            link(geo.outputs["Normal"], dot.inputs[1])
            edge = ramp(math_("SUBTRACT", 1.0, dot.outputs["Value"]), 0.004, 0.09)
            chips = ramp(perlin(3.2, 10, 0.6, 7.7), 0.42, 0.58)
            mask = math_("MULTIPLY", math_("MULTIPLY", edge, chips), wear, True)
            # Écailles au hasard, loin des arêtes aussi.
            spots = ramp(perlin(1.7, 12, 0.3, 12.3), 0.66, 0.7)
            mask = math_("MAXIMUM", mask, math_("MULTIPLY", spots, wear * 0.7))
            worn = linear(w_color) if isinstance(w_color, tuple) else [min(v * w_color, 0.9) for v in base]
            col = mix(mask, col, worn)
            if isinstance(w_color, tuple):
                rough_out = math_("ADD", rough_out, math_("MULTIPLY", mask, 0.5), True)
                height = math_("SUBTRACT", height, math_("MULTIPLY", mask, 0.6))
        if dirt > 0:
            ao = new("ShaderNodeAmbientOcclusion")
            ao.samples = 8
            ao.inputs["Distance"].default_value = 0.7
            grime = math_("SUBTRACT", 1.0, ao.outputs["AO"])
            grime = math_("MULTIPLY", grime, math_("ADD", ramp(perlin(1.1, 8, 0.8, 5.5), 0.25, 0.7), 0.5))
            grime = math_("MULTIPLY", grime, dirt, True)
            col = mix(grime, col, linear((26, 20, 15)))
            rough_out = math_("ADD", rough_out, math_("MULTIPLY", grime, 0.35), True)
            metal_out = math_("MULTIPLY", metal_out, math_("SUBTRACT", 1.0, grime), True)

        bump_node = new("ShaderNodeBump")
        bump_node.inputs["Strength"].default_value = min(1.0, bump)
        bump_node.inputs["Distance"].default_value = 0.05 * studs / 4
        link(height, bump_node.inputs["Height"])
        soft = new("ShaderNodeBevel")
        soft.samples = 6
        soft.inputs[0].default_value = 0.05
        link(soft.outputs[0], bump_node.inputs["Normal"])

        bsdf = new("ShaderNodeBsdfPrincipled")
        emit = new("ShaderNodeEmission")
        out = new("ShaderNodeOutputMaterial")
        link(bump_node.outputs[0], bsdf.inputs["Normal"])
        target = new("ShaderNodeTexImage")
        target.name = "Cible"
        m["sorties"] = {}
        self.materials[ident] = m
        # Prises gardées pour la cuisson.
        for name, socket in (("couleur", col), ("rugosite", rough_out), ("metal", metal_out)):
            reroute = new("NodeReroute")
            reroute.name = name
            link(socket, reroute.inputs[0])
        emit.name, bsdf.name, out.name = "Emission", "Bsdf", "Sortie"
        if along:
            turn = {"x": (0, 0, 0), "z": (0, 0, math.pi / 2), "y": (0, math.pi / 2, 0)}[along]
            mapping.inputs["Rotation"].default_value = turn
        return m

    # ------------------------------------------------------------------ formes

    def add(self, bm, mat, matrix=None, smooth=True, uv=False):
        """Range une forme (bmesh dans le repère du meuble) avec sa matière."""
        me = bpy.data.meshes.new("forme")
        bm.normal_update()
        bm.to_mesh(me)
        bm.free()
        me.transform(AXES @ (matrix or Matrix()))
        me.materials.append(mat)
        obj = bpy.data.objects.new("forme", me)
        bpy.context.scene.collection.objects.link(obj)
        attribute = me.attributes.new("Decalage", "FLOAT_VECTOR", "POINT")
        shift = [self.rng.uniform(0, 40) for _ in range(3)]
        attribute.data.foreach_set("vector", shift * len(me.vertices))
        if smooth:
            me.shade_smooth()
            me.set_sharp_from_angle(angle=math.radians(self.smooth))
        self.objects.append(obj)
        return obj

    @staticmethod
    def place(pos, rot=(0, 0, 0)):
        """Position et rotation (degrés, ordre X Y Z) dans le repère du meuble."""
        return Matrix.Translation(pos) @ Euler([math.radians(r) for r in rot]).to_matrix().to_4x4()

    def box(self, size, pos, mat, rot=(0, 0, 0), bevel=0.05, seg=2, taper=None, base=None):
        """Pavé aux arêtes arrondies ; `taper` = (kx, kz) : dessus plus étroit ou plus large ;
        `base` : repère (Matrix) dans lequel la position est donnée."""
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1)
        for v in bm.verts:
            if taper and v.co.y > 0:
                v.co.x *= taper[0]
                v.co.z *= taper[1]
            v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
        bevel = min(bevel, min(size) * 0.45)
        if bevel > 0.004 and seg > 0:
            bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=seg, profile=0.5, affect="EDGES")
        return self.add(bm, mat, (base or Matrix()) @ self.place(pos, rot))

    def lathe(self, profile, pos, mat, rot=(0, 0, 0), seg=20, base=None, caps=True):
        """Forme tournée autour de Y : profil [(rayon, hauteur), ...] du bas vers le haut."""
        bm = bmesh.new()
        rings = []
        for r, y in profile:
            if r <= 1e-4:
                rings.append([bm.verts.new((0, y, 0))])
            else:
                rings.append(
                    [
                        bm.verts.new((r * math.cos(2 * math.pi * k / seg), y, r * math.sin(2 * math.pi * k / seg)))
                        for k in range(seg)
                    ]
                )
        for a, b in zip(rings, rings[1:]):
            for k in range(seg):
                j = (k + 1) % seg
                corners = [a[k % len(a)], b[k % len(b)], b[j % len(b)], a[j % len(a)]]
                unique = list(dict.fromkeys(corners))
                if len(unique) >= 3:
                    bm.faces.new(unique)
        if caps:
            for ring, flip in ((rings[0], False), (rings[-1], True)):
                if len(ring) > 1:
                    bm.faces.new(ring[::-1] if flip else ring)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        return self.add(bm, mat, (base or Matrix()) @ self.place(pos, rot))

    def cyl(self, height, dia, pos, mat, axis="y", rot=None, seg=20, dia2=None, bevel=0.04, base=None):
        """Cylindre centré en pos (dia2 : diamètre du haut)."""
        r0, r1 = dia / 2, (dia2 if dia2 is not None else dia) / 2
        b = min(bevel, height * 0.3, max(r0, r1) * 0.5)
        h = height / 2
        if b > 0.004:
            profile = [(max(r0 - b, 0.001), -h), (r0, -h + b), (r1, h - b), (max(r1 - b, 0.001), h)]
        else:
            profile = [(r0, -h), (r1, h)]
        turn = rot or {"y": (0, 0, 0), "x": (0, 0, 90), "z": (90, 0, 0)}[axis]
        return self.lathe(profile, pos, mat, turn, seg, base)

    def ball(self, size, pos, mat, rot=(0, 0, 0), seg=16, base=None):
        size = (size,) * 3 if isinstance(size, (int, float)) else size
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=max(6, seg * 2 // 3), radius=0.5)
        for v in bm.verts:
            v.co = Vector((v.co.x * size[0], v.co.z * size[1], v.co.y * size[2]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        return self.add(bm, mat, (base or Matrix()) @ self.place(pos, rot))

    def tube(self, points, dia, mat, seg=10, curve=0, closed=False, base=None, dia2=None):
        """Tube le long de points ; `curve` : points ajoutés entre deux pour l'arrondir."""
        pts = [Vector(p) for p in points]
        if curve:
            smooth = []
            n = len(pts)
            for i in range(n if closed else n - 1):
                p0 = pts[(i - 1) % n] if closed or i > 0 else pts[i]
                p1, p2 = pts[i], pts[(i + 1) % n]
                p3 = pts[(i + 2) % n] if closed or i + 2 < n else p2
                for s in range(curve + 1):
                    t = s / (curve + 1)
                    smooth.append(
                        0.5
                        * (
                            2 * p1
                            + (p2 - p0) * t
                            + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t**2
                            + (3 * p1 - p0 - 3 * p2 + p3) * t**3
                        )
                    )
            if not closed:
                smooth.append(pts[-1])
            pts = smooth
        bm = bmesh.new()
        rings = []
        n = len(pts)
        side = None
        for i, p in enumerate(pts):
            a = pts[i - 1] if i > 0 else (pts[-1] if closed else p)
            b = pts[i + 1] if i + 1 < n else (pts[0] if closed else p)
            d = (b - a).normalized()
            if side is None:
                side = d.cross(Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))).normalized()
            else:
                side = (side - d * side.dot(d)).normalized()
            up = d.cross(side)
            r = (dia + ((dia2 if dia2 is not None else dia) - dia) * i / max(1, n - 1)) / 2
            rings.append(
                [
                    bm.verts.new(p + (side * math.cos(2 * math.pi * k / seg) + up * math.sin(2 * math.pi * k / seg)) * r)
                    for k in range(seg)
                ]
            )
        pairs = list(zip(rings, rings[1:])) + ([(rings[-1], rings[0])] if closed else [])
        for a, b in pairs:
            for k in range(seg):
                j = (k + 1) % seg
                bm.faces.new((a[k], a[j], b[j], b[k]))
        if not closed:
            bm.faces.new(rings[0][::-1])
            bm.faces.new(rings[-1])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        return self.add(bm, mat, base)

    def prism(self, outline, depth, pos, mat, rot=(0, 0, 0), bevel=0.03, base=None, holes=()):
        """Silhouette plate [(x, y), ...] épaisse de `depth` selon Z (joue de fonte, fronton...)."""
        bm = bmesh.new()
        front = [bm.verts.new((x, y, -depth / 2)) for x, y in outline]
        face = bm.faces.new(front)
        out = bmesh.ops.extrude_face_region(bm, geom=[face])
        for v in out["geom"]:
            if isinstance(v, bmesh.types.BMVert):
                v.co.z += depth
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        if bevel > 0.004:
            rim = [e for e in bm.edges if abs(e.verts[0].co.z - e.verts[1].co.z) < 1e-6]
            bmesh.ops.bevel(bm, geom=rim, offset=min(bevel, depth * 0.4), segments=1, affect="EDGES")
        return self.add(bm, mat, (base or Matrix()) @ self.place(pos, rot))

    def surface(self, func, nu, nv, mat, thick=0.0, close=False):
        """Surface point = func(u, v) (u, v de 0 à 1) dans le repère du meuble ; épaisseur."""
        bm = bmesh.new()
        grid = [[bm.verts.new(func(i / nu, j / nv)) for j in range(nv + 1)] for i in range(nu + 1)]
        for i in range(nu):
            for j in range(nv):
                bm.faces.new((grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1]))
        if thick > 0:
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
            bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=thick)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        return self.add(bm, mat)

    # ------------------------------------------------------------------ tissus

    def drape(self, size, pos, mat, over, res=60, frames=70, thick=0.03, rot=0, pins=None, ground=True, stiff=8.0, gap=0.03, quality=6):
        """Tissu (largeur X, longueur Z) lâché depuis `pos` sur les objets `over` (simulation).
        `pins(x, z)` vrai : point accroché. Renvoie l'objet figé."""
        nx = max(2, int(res * size[0] / max(size)))
        nz = max(2, int(res * size[1] / max(size)))
        bm = bmesh.new()
        turn = Matrix.Rotation(math.radians(rot), 4, "Y")
        grid, pinned = [], []
        for i in range(nx + 1):
            row = []
            for j in range(nz + 1):
                x, z = (i / nx - 0.5) * size[0], (j / nz - 0.5) * size[1]
                lift = 0.02 * noise.noise(Vector((x * 1.3, z * 1.3, 2.0)))
                v = bm.verts.new(Vector(pos) + (turn @ Vector((x, lift, z))))
                if pins and pins(x, z):
                    pinned.append(len(grid) * (nz + 1) + j)
                row.append(v)
            grid.append(row)
        for i in range(nx):
            for j in range(nz):
                bm.faces.new((grid[i][j], grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j]))
        obj = self.add(bm, mat)
        if pins:
            group = obj.vertex_groups.new(name="Epingles")
            group.add(pinned, 1.0, "REPLACE")
        floor = None
        if ground:
            fm = bpy.data.meshes.new("sol")
            fm.from_pydata([(-40, -40, 0), (40, -40, 0), (40, 40, 0), (-40, 40, 0)], [], [(0, 1, 2, 3)])
            floor = bpy.data.objects.new("sol", fm)
            bpy.context.scene.collection.objects.link(floor)
        solids = list(over) + ([floor] if floor else [])
        for o in solids:
            mod = o.modifiers.new("Choc", "COLLISION")
            o.collision.thickness_outer = gap
            o.collision.cloth_friction = 12
            _ = mod
        cloth = obj.modifiers.new("Tissu", "CLOTH")
        s = cloth.settings
        s.quality = quality
        s.mass = 0.25
        s.tension_stiffness = s.compression_stiffness = 20
        s.shear_stiffness = 10
        s.bending_stiffness = stiff * 0.1
        s.air_damping = 1.5
        if pins:
            s.vertex_group_mass = "Epingles"
        cloth.collision_settings.distance_min = gap
        cloth.collision_settings.collision_quality = max(3, quality // 2)
        cloth.collision_settings.use_self_collision = True
        cloth.collision_settings.self_distance_min = 0.03
        cloth.point_cache.frame_end = frames
        scene = bpy.context.scene
        scene.gravity = (0, 0, -9.81 * 2.2)
        for f in range(1, frames + 1):
            scene.frame_set(f)
        graph = bpy.context.evaluated_depsgraph_get()
        frozen = bpy.data.meshes.new_from_object(obj.evaluated_get(graph), preserve_all_data_layers=True, depsgraph=graph)
        obj.modifiers.clear()
        obj.data = frozen
        for o in solids:
            o.modifiers.clear()
        if floor:
            bpy.data.objects.remove(floor, do_unlink=True)
        scene.frame_set(1)
        if thick > 0:
            bm = bmesh.new()
            bm.from_mesh(frozen)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
            up = sum(f.normal.z * f.calc_area() for f in bm.faces)
            if up < 0:
                bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
            bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=thick)
            bm.to_mesh(frozen)
            bm.free()
        frozen.shade_smooth()
        return obj

    def remove(self, *objs):
        for o in objs:
            self.objects.remove(o)
            bpy.data.objects.remove(o, do_unlink=True)

    def subdivide(self, obj, levels=1):
        mod = obj.modifiers.new("Lisse", "SUBSURF")
        mod.levels = levels
        self._apply(obj)

    @staticmethod
    def _apply(obj):
        graph = bpy.context.evaluated_depsgraph_get()
        data = bpy.data.meshes.new_from_object(obj.evaluated_get(graph), preserve_all_data_layers=True, depsgraph=graph)
        obj.modifiers.clear()
        obj.data = data

    def wobble(self, obj, amount=0.03, size=1.0, seed=0.0):
        """Déforme un peu une forme (bosses, coups) avec un bruit doux."""
        for v in obj.data.vertices:
            p = v.co * size + Vector((seed, seed, seed))
            v.co += noise.noise_vector(p) * amount

    def cushion(self, size, pos, mat, rot=(0, 0, 0), puff=0.35, res=14, seed=0.0, sag=None):
        """Coussin ou matelas : pavé bombé, coins mous, plis légers ; `sag(x, z)` = creux."""
        sx, sy, sz = size
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1)
        bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=res, use_grid_fill=True)
        for v in bm.verts:
            x, y, z = v.co * 2
            edge = max(abs(x), abs(z))
            corner = (abs(x) ** 6 + abs(z) ** 6) / 2
            thin = 1 - puff * (edge**5) - puff * 0.5 * corner
            shrink = 1 - 0.04 * corner - 0.03 * (1 - abs(y)) * 0
            v.co = Vector((x * shrink * sx / 2, y * thin * sy / 2, z * shrink * sz / 2))
            p = Vector((v.co.x * 1.2, v.co.y, v.co.z * 1.2 + seed * 7))
            v.co += noise.noise_vector(p) * 0.05
            v.co.y += 0.03 * noise.noise(Vector((v.co.x * 3.5, seed, v.co.z * 3.5)))
            if sag and y > 0:
                v.co.y -= sag(v.co.x, v.co.z)
        obj = self.add(bm, mat, self.place(pos, rot))
        obj.data.shade_smooth()
        return obj

    # ------------------------------------------------------------------ cuisson

    def join(self):
        bpy.ops.object.select_all(action="DESELECT")
        for o in self.objects:
            o.select_set(True)
        bpy.context.view_layer.objects.active = self.objects[0]
        if len(self.objects) > 1:
            bpy.ops.object.join()
        obj = bpy.context.view_layer.objects.active
        self.objects = [obj]
        return obj

    def unwrap(self, obj, margin=0.004):
        bpy.context.view_layer.objects.active = obj
        while obj.data.uv_layers:
            obj.data.uv_layers.remove(obj.data.uv_layers[0])
        obj.data.uv_layers.new(name="Atlas")
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(
            angle_limit=math.radians(60), island_margin=margin, area_weight=0.6, correct_aspect=True, scale_to_bounds=False
        )
        bpy.ops.object.mode_set(mode="OBJECT")

    def bake(self, obj, samples=8):
        scene = bpy.context.scene
        scene.render.engine = "CYCLES"
        scene.cycles.device = "CPU"
        scene.cycles.samples = samples
        scene.cycles.use_denoising = False
        scene.cycles.use_adaptive_sampling = False
        scene.render.threads_mode = "FIXED"
        scene.render.threads = int(os.environ.get("MOUI_FILS", "2"))
        scene.render.bake.margin = max(4, self.tex // 128)
        scene.render.bake.margin_type = "EXTEND"
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        out = {}
        mats = [m for m in obj.data.materials if m]
        for name in ("couleur", "rugosite", "metal", "relief"):
            size = self.tex if name in ("couleur", "relief") else self.tex // 2
            img = bpy.data.images.new(name, size, size, alpha=False, float_buffer=False)
            img.colorspace_settings.name = "sRGB" if name == "couleur" else "Non-Color"
            for m in mats:
                tree = m.node_tree
                node = tree.nodes["Cible"]
                node.image = img
                tree.nodes.active = node
                output = tree.nodes["Sortie"].inputs[0]
                if name == "relief":
                    tree.links.new(tree.nodes["Bsdf"].outputs[0], output)
                else:
                    emission = tree.nodes["Emission"]
                    tree.links.new(tree.nodes[name].outputs[0], emission.inputs[0])
                    tree.links.new(emission.outputs[0], output)
            if name == "metal" and not any(
                m.node_tree.nodes["metal"].inputs[0].links and self._metal(m) for m in mats
            ):
                continue
            bpy.ops.object.bake(type="NORMAL" if name == "relief" else "EMIT")
            out[name] = img
        return out

    def _metal(self, mat):
        return next(KINDS[k[0]][4] for k, m in self.materials.items() if m == mat) > 0

    def finish(self, samples=8, tris=None, size=None, split=None):
        """Assemble, déplie, cuit, exporte le FBX, les textures et la fiche du modèle."""
        obj = self.join()
        obj.data.calc_loop_triangles()
        count = len(obj.data.loop_triangles)
        if tris and count > tris:
            mod = obj.modifiers.new("Moins", "DECIMATE")
            mod.ratio = tris / count
            self._apply(obj)
            obj.data.calc_loop_triangles()
            count = len(obj.data.loop_triangles)
        self.unwrap(obj)
        images = self.bake(obj, samples)
        name = f"{self.key}_1"
        obj.name = obj.data.name = name
        paths = save_maps(name, images)
        flat_material(obj, name, images["couleur"])
        lo, hi = bounds([obj])
        count = export(self.key, [obj], lo, hi)
        write_sheet(self.key, lo, hi, {name: paths}, count, self.credit)
        print(f"{self.key} : {count} triangles, {[round(v, 2) for v in (hi - lo)]}", flush=True)
        return obj


# ---------------------------------------------------------------------- sortie commune


def bounds(objs):
    """Boîte dans le repère du meuble (Roblox) des objets (repère Blender)."""
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in objs:
        co = np.empty(len(o.data.vertices) * 3, dtype=np.float32)
        o.data.vertices.foreach_get("co", co)
        co = co.reshape(-1, 3)
        a, b = co.min(0), co.max(0)
        lo = Vector(map(min, lo, (a[0], a[2], -b[1])))
        hi = Vector(map(max, hi, (b[0], b[2], -a[1])))
    return lo, hi


def save_image(img, path, size=None, quality=90, grey=False):
    from PIL import Image, ImageFile

    w, h = img.size
    px = np.empty(w * h * img.channels, dtype=np.float32)
    img.pixels.foreach_get(px)
    px = px.reshape(h, w, img.channels)[::-1, :, :3]
    out = Image.fromarray((np.clip(px, 0, 1) * 255 + 0.5).astype(np.uint8))
    if size and max(out.size) > size:
        out = out.resize((size, size), Image.LANCZOS)
    if grey:
        out = out.convert("L")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    ImageFile.MAXBLOCK = 1 << 24  # (sinon Pillow échoue sur les images très détaillées)
    out.save(path, quality=quality, subsampling=0, optimize=True)
    return path


SUFFIX = {"couleur": "Couleur", "relief": "Relief", "rugosite": "Rugosite", "metal": "Metal"}


def save_maps(name, images, folder=MAPS):
    paths = {}
    for kind, img in images.items():
        path = os.path.join(folder, f"{name}_{SUFFIX[kind]}.jpg")
        save_image(img, path, quality=92 if kind == "relief" else 88, grey=kind in ("rugosite", "metal"))
        paths[kind] = os.path.relpath(path, os.path.join(ROOT, "assets"))
    stale = os.path.join(folder, f"{name}_Metal.jpg")
    if "metal" not in images and os.path.exists(stale):
        os.remove(stale)
    return paths


def flat_material(obj, name, image):
    """Matière simple du FBX : la couleur seule (512 px), secours si les textures manquent."""
    small = image.copy()
    small.name = name + "_petite"
    if max(small.size) > 512:
        small.scale(512, 512)
    small.pack()
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = small
    mat.node_tree.links.new(tex.outputs[0], bsdf.inputs["Base Color"])
    obj.data.materials.clear()
    obj.data.materials.append(mat)


def pbr_material(name, maps, alpha=None):
    """Matière Blender avec toutes les textures d'un objet, comme la SurfaceAppearance en jeu."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")

    def load(kind):
        node = nodes.new("ShaderNodeTexImage")
        node.image = bpy.data.images.load(os.path.join(ROOT, "assets", maps[kind]), check_existing=True)
        if kind != "couleur":
            node.image.colorspace_settings.name = "Non-Color"
        return node

    color = load("couleur")
    links.new(color.outputs[0], bsdf.inputs["Base Color"])
    if alpha:
        links.new(color.outputs[1], bsdf.inputs["Alpha"])
    if "rugosite" in maps:
        links.new(load("rugosite").outputs[0], bsdf.inputs["Roughness"])
    if "metal" in maps:
        links.new(load("metal").outputs[0], bsdf.inputs["Metallic"])
    if "relief" in maps:
        normal = nodes.new("ShaderNodeNormalMap")
        links.new(load("relief").outputs[0], normal.inputs["Color"])
        links.new(normal.outputs[0], bsdf.inputs["Normal"])
    return mat


# Triangles au plus de chaque modèle posé (le jeu tourne aussi sur téléphone) : serrés pour ceux
# qu'on voit en dizaines d'exemplaires, car leurs détails sont dans la texture de relief.
BUDGET = 9000
BUDGETS = {
    "ArbreMort": 4500, "ArbreMortB": 4500, "ArbreMortC": 4500, "Balai": 1500, "Bouilloire": 3500, "Bouteilles": 2400,
    "CadrePortrait": 1800, "Cage": 6500, "CaisseBois": 2800, "Calices": 4000, "Carton": 1500, "Casier": 1900,
    "Casserole": 2000, "Chandeliers": 5000, "Chaussures": 2200, "CloisonDouche": 3000, "DrapPendu": 3000,
    "FauteuilDamas": 5000, "Fenetre": 3600, "FenetreVolet": 3600, "LitFer": 4500, "LiterieGrise": 3500,
    "LiterieRouge": 3500, "Microscope": 4500, "Peluche": 3600, "Placard": 5000, "PorteBois": 2700, "Radiateur": 4200,
    "Rambarde": 1100, "Rat": 2500, "RayonBocaux": 4600, "RayonCaisses": 4000, "RayonClasseurs": 3400,
    "RayonLivres": 3000, "Reverbere": 6000, "Tabouret": 2400, "TabouretBas": 2400, "Tonneau": 2600, "Valises": 3500,
}  # fmt: skip


def lighten(objs, budget):
    """Réduit les triangles de ces objets jusqu'au budget (les coutures de la texture restent)."""
    count = triangles(objs)
    if count <= budget * 1.05:
        return count
    for o in objs:
        mod = o.modifiers.new("Moins", "DECIMATE")
        mod.ratio = budget / count
        mod.use_collapse_triangulate = True
        Atelier._apply(o)
        o.data.shade_smooth()
        o.data.set_sharp_from_angle(angle=math.radians(40))
    return triangles(objs)


def triangles(objs):
    total = 0
    for o in objs:
        o.data.calc_loop_triangles()
        total += len(o.data.loop_triangles)
    return total


def export(key, objs, lo, hi):
    """FBX centré : milieu du dessous à l'origine, triangles et tangentes pour le relief ; allégé
    d'après BUDGETS. Renvoie le nombre de triangles."""
    center = Vector(((lo.x + hi.x) / 2, lo.y, (lo.z + hi.z) / 2))
    move = Matrix.Translation(-(AXES.to_3x3() @ center))
    for o in list(bpy.context.scene.objects):
        if o not in objs:
            bpy.data.objects.remove(o, do_unlink=True)
    count = lighten(objs, BUDGETS.get(key, BUDGET))
    for o in objs:
        o.data.transform(move)
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bmesh.ops.triangulate(bm, faces=bm.faces[:])
        bm.to_mesh(o.data)
        bm.free()
        for attribute in [a.name for a in o.data.attributes if a.name == "Decalage"]:
            o.data.attributes.remove(o.data.attributes[attribute])
    os.makedirs(MODELS, exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.fbx(
        filepath=os.path.join(MODELS, key + ".fbx"),
        use_selection=True,
        apply_scale_options="FBX_SCALE_UNITS",
        axis_forward="-Z",
        axis_up="Y",
        mesh_smooth_type="FACE",
        use_tspace=True,
        path_mode="COPY",
        embed_textures=True,
    )
    return count


def write_sheet(key, lo, hi, surfaces, tris, credit, alpha=None):
    """Fiche <clé>.json à côté du FBX : taille et décalage en studs, textures de chaque objet.
    tools/upload_assets.py en tire src/shared/Modeles.luau et les SurfaceAppearance."""
    size = hi - lo
    sheet = {
        "taille": [round(v, 3) for v in size],
        "centre": [round((lo.x + hi.x) / 2, 3), round(lo.y, 3), round((lo.z + hi.z) / 2, 3)],
        "surfaces": surfaces,
        "triangles": tris,
        "credit": credit or "fabriqué par tools/gen_meubles.py, matières Poly Haven (CC0)",
    }
    if alpha:
        sheet["alpha"] = alpha
    with open(os.path.join(MODELS, key + ".json"), "w", encoding="utf-8") as file:
        json.dump(sheet, file, indent=1, ensure_ascii=False)
        file.write("\n")
