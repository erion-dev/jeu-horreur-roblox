"""
Tenue de Moui Barley (Blender) : pantalon de travail (tissu simulé), bottes, ceinture, baudrier,
chiffons des avant-bras, sifflet, clés des cages, insigne épinglé dans la peau ; denture et yeux.
Utilisé par tools/gen_moui.py. Repère : celui de moui_corps (X vers sa gauche, -Y devant, Z haut).
"""

import inspect
import math
import os
import random
from itertools import pairwise

import bpy  # isort: skip (avant bmesh et mathutils)
import bmesh
import moui_corps
import numpy as np
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MACHOIRE = os.path.join(ROOT, "assets", "source", "moui", "machoire.obj")


def R(p):
    """Repère de moui_corps → repère de l'atelier (Roblox : Y en haut, Z = arrière de l'image)."""
    return Vector((p[0], p[2], -p[1]))


def activer(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def modifier(obj, genre, **reglages):
    mod = obj.modifiers.new(genre, genre)
    for k, v in reglages.items():
        setattr(mod, k, v)
    activer(obj)
    bpy.ops.object.modifier_apply(modifier=mod.name)


def bvh(obj, garde=None):
    """Arbre des faces d'un objet dont tous les sommets sont gardés (masque)."""
    mesh = obj.data
    points = np.empty(len(mesh.vertices) * 3, dtype=np.float32)
    mesh.vertices.foreach_get("co", points)
    coins = np.empty(len(mesh.loops), dtype=np.int32)
    mesh.loops.foreach_get("vertex_index", coins)
    faces = coins.reshape(-1, 4)
    if garde is not None:
        faces = faces[garde[faces].all(1)]
    return BVHTree.FromPolygons(points.reshape(-1, 3).tolist(), faces.tolist())


class Ensemble:
    """Plusieurs arbres : le premier point touché par un rayon."""

    def __init__(self, *arbres):
        self.arbres = arbres

    def ray_cast(self, o, d, loin=100.0):
        touches = [t for t in (x.ray_cast(o, d, loin) for x in self.arbres) if t[0]]
        return min(touches, key=lambda t: t[3]) if touches else (None, None, None, None)

    def find_nearest(self, q):
        return min((x.find_nearest(q) for x in self.arbres), key=lambda t: t[3] if t[0] else 1e9)


# --- Pantalon ---

BAS_PANTALON = 1.12  # rentré dans les bottes


def taille(corps, y):
    """Hauteur de la ceinture : sous le ventre devant, plus haut derrière."""
    return corps.os["Bassin"][2] - 0.02 + 0.13 * np.clip(y + 0.35, -0.9, 0.9)


def pantalon(corps, objet):
    """Toile raide trop large, tombée sur les bottes : simulation de tissu sur ses jambes."""
    faces = []
    for f in corps.groupes["body"]:
        ix = [v for v, _ in f]
        q = corps.verts[ix].mean(0)
        nom = corps.principal[ix[0]]
        if not nom.startswith(("Bassin", "Ventre", "Cuisse", "Jambe", "Pied")):
            continue
        if q[2] > taille(corps, q[1]) + 0.05 or q[2] < BAS_PANTALON:
            continue
        faces.append(f)
    obj, _ = objet("Pantalon", corps.verts, faces, corps.uvs)
    mesh = obj.data
    # Un peu plus large que les jambes, serré à la taille et dans les bottes.
    for v, n in zip(mesh.vertices, [n.vector.copy() for n in mesh.vertex_normals]):
        ample = min(1.0, max(0.0, (v.co.z - BAS_PANTALON) / 0.5)) * min(1.0, max(0.0, (4.4 - v.co.z) / 0.8))
        v.co += n * (0.035 + 0.05 * ample)
    n_bas = len(mesh.vertices)
    modifier(obj, "SUBSURF", levels=1, render_levels=1, uv_smooth="NONE")
    n_jeu = len(obj.data.vertices)
    modifier(obj, "SUBSURF", levels=1, render_levels=1, uv_smooth="NONE")
    mesh = obj.data
    cache = os.path.join(
        moui_corps.CACHE,
        f"pantalon-{moui_corps.empreinte(moui_corps.__file__, texte=inspect.getsource(pantalon) + inspect.getsource(defroisser))}.npy",
    )
    if os.path.exists(cache):
        mesh.vertices.foreach_set("co", np.load(cache).ravel())
        mesh.update()
        mesh.shade_smooth()
        return obj, n_jeu
    bords = bord(mesh)
    groupe = obj.vertex_groups.new(name="Tenu")
    groupe.add([i for i in bords if mesh.vertices[i].co.z > 2], 1.0, "REPLACE")
    groupe.add([i for i in bords if mesh.vertices[i].co.z < 2], 1.0, "REPLACE")
    jambes, _ = objet("Jambes", corps.verts, corps.groupes["body"])
    jambes.modifiers.new("C", "COLLISION")
    jambes.collision.thickness_outer = 0.03
    tissu = obj.modifiers.new("Tissu", "CLOTH")
    r = tissu.settings
    r.quality, r.mass, r.air_damping = 6, 0.4, 2.0
    r.tension_stiffness = r.compression_stiffness = 25
    r.shear_stiffness, r.bending_stiffness = 8, 0.25
    r.vertex_group_mass = "Tenu"
    r.shrink_min = r.shrink_max = -0.13  # toile trop grande : elle plisse
    tissu.collision_settings.distance_min = 0.02
    tissu.collision_settings.collision_quality = 3
    tissu.point_cache.frame_end = 45
    scene = bpy.context.scene
    for k in range(1, 46):
        scene.frame_set(k)
    graph = bpy.context.evaluated_depsgraph_get()
    simule = bpy.data.meshes.new_from_object(
        obj.evaluated_get(graph), preserve_all_data_layers=True, depsgraph=graph
    )
    obj.modifiers.clear()
    obj.data = simule
    scene.frame_set(1)
    bpy.data.objects.remove(jambes, do_unlink=True)
    defroisser(obj.data)
    # Rien ne doit rentrer dans la jambe.
    corps_plein = BVHTree.FromPolygons(
        [Vector(v) for v in corps.verts], [[v for v, _ in f] for f in corps.groupes["body"]]
    )
    for v in obj.data.vertices:
        q, n, _, _ = corps_plein.find_nearest(v.co)
        if q is None:
            continue
        # La taille serre la peau ; rien ne rentre dans la jambe.
        serre = min(1.0, max(0.0, (v.co.z - taille(corps, v.co.y) + 0.3) / 0.22))
        if v.co.z > 2.5 and serre > 0:
            v.co = v.co.lerp(q + n * 0.02, serre)
        elif (v.co - q).dot(n) < 0.03:
            v.co = q + n * 0.03
    points = np.empty(len(obj.data.vertices) * 3, dtype=np.float32)
    obj.data.vertices.foreach_get("co", points)
    np.save(cache, points)
    obj.data.shade_smooth()
    print("pantalon :", n_bas, "->", len(obj.data.vertices), "sommets", flush=True)
    return obj, n_jeu


def defroisser(mesh):
    """Lisse les endroits où le tissu s'est mis en boule (entrejambe, taille), pas les vrais plis."""
    p = np.empty(len(mesh.vertices) * 3, dtype=np.float32)
    mesh.vertices.foreach_get("co", p)
    p = p.reshape(-1, 3)
    e = np.empty(len(mesh.edges) * 2, dtype=np.int32)
    mesh.edges.foreach_get("vertices", e)
    a, b = e.reshape(-1, 2).T
    combien = np.maximum(np.bincount(np.concatenate([a, b]), minlength=len(p)), 1)[:, None]

    def moyenne(x):
        s = np.zeros_like(x)
        np.add.at(s, a, x[b])
        np.add.at(s, b, x[a])
        return s / combien

    boule = np.linalg.norm(moyenne(p) - p, axis=1)[:, None]
    for _ in range(4):
        boule = np.maximum(boule * 0.98, moyenne(boule))
    force = np.clip((boule - 0.007) / 0.008, 0.12, 1)
    # Entrejambe : toujours lissé.
    force = np.maximum(force, np.clip(1 - np.abs(p[:, :1]) / 0.3, 0, 1) * (p[:, 2:] > 2.5))
    for _ in range(14):
        p += (moyenne(p) - p) * 0.6 * force
    mesh.vertices.foreach_set("co", p.ravel())
    mesh.update()


def bord(mesh):
    compte = {}
    for p in mesh.polygons:
        for e in p.edge_keys:
            compte[e] = compte.get(e, 0) + 1
    return sorted({v for e, k in compte.items() if k == 1 for v in e})


# --- Bottes ---


def bottes(a, corps):
    """Gros brodequins de cuir : pied gonflé et lissé, semelle épaisse, lacets, tige froissée."""
    cuir = a.mat("cuir", (36, 28, 23), 1.6, rough=0.58, dirt=1.0, bump=0.9)
    semelle = a.mat("caoutchouc", (26, 23, 21), dirt=1.0, bump=0.4)
    lacet = a.mat("jute", (58, 48, 38), 2.0)
    metal = a.mat("acier", (90, 84, 76), 1.0, rough=0.6)
    faits = []
    for c, s in (("G", 1), ("D", -1)):
        faces = [
            [v for v, _ in f]
            for f in corps.groupes["body"]
            if corps.principal[f[0][0]] in ("Pied" + c, "Jambe" + c)
            and corps.verts[[v for v, _ in f]][:, 2].max() < 1.6
        ]
        utiles = sorted({v for f in faces for v in f})
        rang = {v: i for i, v in enumerate(utiles)}
        mesh = bpy.data.meshes.new("Botte")
        mesh.from_pydata(corps.verts[utiles].tolist(), [], [[rang[v] for v in f] for f in faces])
        obj = bpy.data.objects.new("Botte" + c, mesh)
        bpy.context.scene.collection.objects.link(obj)
        for v, n in zip(mesh.vertices, [n.vector.copy() for n in mesh.vertex_normals]):
            v.co += n * (0.085 if v.co.z < 0.45 else 0.13 + 0.05 * max(0.0, v.co.z - 0.9))
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
        bm.to_mesh(mesh)
        bm.free()
        modifier(obj, "REMESH", mode="VOXEL", voxel_size=0.04)
        modifier(obj, "SMOOTH", factor=0.6, iterations=14)
        p = np.array([v.co for v in obj.data.vertices])
        pointe, talon = p[:, 1].min(), p[p[:, 2] < 0.4][:, 1].max()
        axe_x = float(np.median(p[p[:, 2] < 0.35][:, 0]))
        cheville = Vector(
            (
                float(np.median(p[(p[:, 2] > 0.8) & (p[:, 2] < 1.1)][:, 0])),
                float(np.median(p[(p[:, 2] > 0.8) & (p[:, 2] < 1.1)][:, 1])),
                0,
            )
        )
        for v in obj.data.vertices:
            z, y = v.co.z, v.co.y
            avant = max(0.0, (talon - y) / (talon - pointe) - 0.6) / 0.4
            v.co.z += 0.1 * avant * max(0.0, 1 - z / 0.5) + 0.1 * avant * (z > 0.2)  # bout renflé
            v.co.x = axe_x + (v.co.x - axe_x) * (1 + 0.1 * avant)
            v.co.z = max(v.co.z, 0.1)
            if z > 0.45:  # plis du cou-de-pied et de la tige
                pli = math.exp(-(((z - 0.66) / 0.2) ** 2)) + 0.25
                onde = pli * math.sin(z * 23 + 3 * noise.noise(Vector((v.co.x * 2, y * 2, z))) + 2 * s)
                n = Vector((v.co.x - cheville.x, y - cheville.y, 0)).normalized()
                v.co += n * 0.02 * onde * min(1, (z - 0.45) / 0.12)
        obj.data.shade_smooth()
        dessus = BVHTree.FromObject(obj, bpy.context.evaluated_depsgraph_get())
        modifier(obj, "DECIMATE", ratio=2000 / max(2000, 2 * len(obj.data.polygons)))
        obj.data.shade_smooth()
        obj.data.materials.append(cuir)
        ranger(a, obj)
        faits.append(obj)
        # Semelle : contour du pied au sol, agrandi ; talon séparé.
        contour = []
        bas = p[p[:, 2] < 0.3]
        centre = np.array([axe_x, (pointe + talon) / 2])
        for k in range(28):
            t = 2 * math.pi * k / 28
            d = np.array([math.sin(t), math.cos(t)])
            large = ((bas[:, :2] - centre) @ d).max()
            contour.append(centre + d * (large + 0.02))
        contour = np.array([(contour[k - 1] + 2 * contour[k] + contour[(k + 1) % 28]) / 4 for k in range(28)])
        faits.append(plaque(a, contour, 0.03, 0.17, semelle, cambre=(pointe, talon)))
        arriere = contour[contour[:, 1] > talon - 0.42]
        arriere = arriere[
            np.argsort(np.arctan2(arriere[:, 1] - arriere[:, 1].mean(), arriere[:, 0] - arriere[:, 0].mean()))
        ]
        faits.append(plaque(a, arriere, 0.0, 0.06, semelle))
        # Lacets croisés sur le devant, œillets, bord de la tige.
        haut = []
        for z in np.linspace(0.6, 1.36, 6):
            for cote in (-1, 1):
                o = Vector((cheville.x + cote * 0.13, -4, z))
                r = dessus.ray_cast(o, Vector((0, 1, 0)))
                haut.append(r[0] + Vector((0, -0.015, 0)) if r[0] else Vector((o.x, cheville.y - 0.35, z)))
        for k in range(5):
            for i, j in ((2 * k, 2 * k + 3), (2 * k + 1, 2 * k + 2)):
                m = (haut[i] + haut[j]) / 2 + Vector((0, -0.045, 0))
                faits.append(a.tube([R(haut[i]), R(m), R(haut[j])], 0.035, lacet, seg=5, curve=2))
        for q in haut:
            faits.append(a.ball(0.06, R(q), metal, seg=6))
    return faits


def ranger(a, obj):
    """Ajoute à l'atelier un objet déjà dans le repère de Blender."""
    attribut = obj.data.attributes.new("Decalage", "FLOAT_VECTOR", "POINT")
    attribut.data.foreach_set("vector", [a.rng.uniform(0, 40) for _ in range(3)] * len(obj.data.vertices))
    a.objects.append(obj)


def plaque(a, contour, bas, haut, mat, cambre=None):
    bm = bmesh.new()
    n = len(contour)
    niveaux = []
    for z, k in ((bas, 0.97), (bas + 0.02, 1.0), (haut - 0.02, 1.0), (haut, 0.96)):
        c = contour.mean(0)
        anneau = []
        for q in contour:
            x, y = c + (q - c) * k
            leve = 0.0
            if cambre:
                t = (cambre[1] - y) / (cambre[1] - cambre[0])
                leve = 0.08 * max(0, t - 0.7) / 0.3
            anneau.append(bm.verts.new((x, y, z + leve)))
        niveaux.append(anneau)
    for u, v in pairwise(niveaux):
        for k in range(n):
            bm.faces.new((u[k], u[(k + 1) % n], v[(k + 1) % n], v[k]))
    bm.faces.new(niveaux[0][::-1])
    bm.faces.new(niveaux[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new("Semelle")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    mesh.shade_smooth()
    mesh.set_sharp_from_angle(angle=math.radians(40))
    obj = bpy.data.objects.new("Semelle", mesh)
    bpy.context.scene.collection.objects.link(obj)
    ranger(a, obj)
    return obj


# --- Cuir et tissu posés sur la peau ---


# Coupe d'une lanière : (place dans la largeur, 1 = dessus, 0 = contre la surface).
PROFIL = ((-0.5, 0), (-0.46, 1), (-0.42, 1), (-0.2, 1), (0, 1), (0.2, 1), (0.42, 1), (0.46, 1), (0.5, 0))


def bande(a, points, largeur, epaisseur, mat, ferme=False, creux=0.0, sur=None):
    """Lanière qui suit des points (position, vers le dehors, sens de la largeur) ; `sur` : arbre de la
    surface dans laquelle elle ne doit pas rentrer."""
    bm = bmesh.new()
    rangs = []
    for q, dehors, travers in points:
        t = travers.normalized()
        rang = []
        for k, h in PROFIL if largeur > 0.25 else PROFIL[::2]:
            v = q + t * largeur * k + dehors * epaisseur * (h - creux * (h > 0 and abs(k) < 0.3))
            if sur and h == 0:  # les bords se collent à la surface
                r = sur.find_nearest(v)
                v = r[0] + r[1] * 0.003 if r[0] and r[3] < 0.18 else v
            elif sur:
                v = sortir(v, sur, 0.004 + 0.85 * epaisseur)
            rang.append(bm.verts.new(v))
        rangs.append(rang)
    paires = list(pairwise(rangs)) + ([(rangs[-1], rangs[0])] if ferme else [])
    for u, v in paires:
        for k in range(len(u) - 1):
            bm.faces.new((u[k], u[k + 1], v[k + 1], v[k]))
    if not ferme:
        bm.faces.new(rangs[0])
        bm.faces.new(rangs[-1][::-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    # Le dehors doit rester dehors.
    bm.faces.ensure_lookup_table()
    f = bm.faces[1]
    if f.normal.dot(points[0][1]) < 0:
        for f in bm.faces:
            f.normal_flip()
    mesh = bpy.data.meshes.new("Bande")
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    mesh.shade_smooth()
    mesh.set_sharp_from_angle(angle=math.radians(50))
    obj = bpy.data.objects.new("Bande", mesh)
    bpy.context.scene.collection.objects.link(obj)
    ranger(a, obj)
    return obj


def sortir(v, arbre, marge):
    """Point repoussé au moins à `marge` au-dessus de la surface."""
    q, n, _, _ = arbre.find_nearest(v)
    if q is None:
        return v
    h = (v - q).dot(n)
    return v + n * (marge - h) if h < marge else v


def adoucir(points, tours=2, ferme=True):
    n = len(points)
    for _ in range(tours):
        neuf = []
        for k in range(n):
            if ferme or 0 < k < n - 1:
                neuf.append((points[k - 1] + points[k] * 2 + points[(k + 1) % n]) / 4)
            else:
                neuf.append(points[k])
        points = neuf
    return points


def ceinture(a, corps, arbre):
    cuir = a.mat("cuir", (52, 36, 25), 1.4, rough=0.55, bump=0.7)
    metal = a.mat("laiton", (112, 92, 56), rough=0.5)
    angles = [2 * math.pi * k / 52 for k in range(52)]
    c0 = corps.os["Bassin"]
    points = []
    for t in angles:
        d = Vector((math.sin(t), -math.cos(t), 0))
        z = 0
        for _ in range(3):  # la ceinture monte vers l'arrière
            o = Vector((c0[0], c0[1] + 0.15, taille(corps, c0[1] + z) - 0.08))
            r = arbre.ray_cast(o + d * 4, -d, 4)
            q = r[0] if r[0] else o + d * 1.2
            z = (q.y - c0[1]) * 0.9
        points.append(q)
    points = adoucir(points, 2)
    tour = []
    for k, q in enumerate(points):
        d = Vector((math.sin(angles[k]), -math.cos(angles[k]), 0))
        tour.append((q + d * 0.02, d, Vector((0, 0, 1))))
    objs = [bande(a, tour, 0.3, 0.055, cuir, True, 0.25, arbre)]
    # Boucle massive, de travers ; bout de ceinture qui pend.
    q, d = tour[2][0], tour[2][1]
    base = Matrix.Translation(R(q + d * 0.075)) @ Matrix.Rotation(0.13, 4, "Z")
    for taille_, pos in (
        ((0.4, 0.05, 0.05), (0, 0.17, 0)),
        ((0.4, 0.05, 0.05), (0, -0.17, 0)),
        ((0.05, 0.38, 0.05), (0.19, 0, 0)),
        ((0.05, 0.38, 0.05), (-0.19, 0, 0)),
        ((0.2, 0.035, 0.035), (0.08, 0, 0.02)),
    ):
        objs.append(a.box(taille_, pos, metal, bevel=0.015, seg=1, base=base))
    pend = [(tour[k][0] + tour[k][1] * 0.06, tour[k][1], Vector((0.2, 0, 1))) for k in (4, 5)]
    q, d = pend[-1][0], pend[-1][1]
    for k in range(1, 5):
        pend.append(
            (q + Vector((0.09 * math.sqrt(k), -0.01, -0.13 * k)) + d * 0.03, d, Vector((1, 0.2, 0.35 / k)))
        )
    objs.append(bande(a, pend, 0.17, 0.035, cuir))
    return objs, tour


def baudrier(a, corps, tronc, tour):
    """Large lanière de cuir en travers du buste, qui s'enfonce dans la graisse : de l'épaule
    droite à la hanche gauche, devant et derrière, avec une boucle sur la poitrine."""
    cuir = a.mat("cuir", (46, 31, 22), 1.4, rough=0.56, bump=0.8)
    metal = a.mat("laiton", (112, 92, 56), rough=0.5)
    epaule = Vector(corps.os["BrasD"])
    hanche = min(tour, key=lambda t: abs(t[0].x - 1.0) + abs(t[0].y - corps.os["Bassin"][1]))[0]
    haut = Vector((-0.72, epaule.y + 0.1, epaule.z + 0.32))
    centre = (haut + hanche) / 2 + Vector((0, -0.15, 0))
    long = (haut - hanche).normalized()  # grand axe de la boucle, dans son plan
    avant = Vector((0, -1, 0))
    points = []
    n = 92
    for k in range(n):
        t = 2 * math.pi * k / n
        d = (long * math.cos(t) + avant * math.sin(t)).normalized()
        r = tronc.ray_cast(centre + d * 5, -d, 5)
        if r[0]:
            points.append(r[0])
    points = adoucir(points, 6)
    liste = []
    m = len(points)
    for k, q in enumerate(points):
        r = tronc.find_nearest(q)
        dehors = (q - centre).normalized()
        n_peau = r[1].normalized() if r[1].dot(dehors) > 0 else dehors
        dehors = (n_peau + dehors * 0.6).normalized()
        suite = points[(k + 1) % m] - points[k - 1]
        depasse = max(0.0, (r[0] - q).dot(dehors))
        liste.append((q + dehors * (0.006 + depasse), dehors, suite.cross(dehors)))
    objs = [bande(a, liste, 0.3, 0.04, cuir, True, 0.2, tronc)]
    q, d, travers = min(
        liste,
        key=lambda t: (
            (t[0] - Vector((0.05, -9, corps.os["Poitrine"][2] - 0.1))).length
            + (t[0].y > 0) * 9
            + abs(t[0].x - 0.1)
        ),
    )
    droit = travers.normalized()
    le_long = droit.cross(d).normalized()
    base = (
        Matrix.Translation(R(q + d * 0.06))
        @ Matrix((R(le_long), R(droit), R(le_long.cross(droit)))).transposed().to_4x4()
    )
    for taille_, pos in (
        ((0.3, 0.05, 0.05), (0, 0.19, 0)),
        ((0.3, 0.05, 0.05), (0, -0.19, 0)),
        ((0.05, 0.42, 0.05), (0.14, 0, 0)),
        ((0.05, 0.42, 0.05), (-0.14, 0, 0)),
        ((0.24, 0.035, 0.035), (0.02, 0, 0.015)),
    ):
        objs.append(a.box(taille_, pos, metal, bevel=0.015, seg=1, base=base))
    # Rivets le long de la lanière.
    for k in range(3, m, 8):
        q, d, _ = liste[k]
        objs.append(a.ball((0.06, 0.06, 0.03), R(q + d * 0.036), metal, seg=6, rot=(0, 0, 0)))
    return objs


def chiffons(a, corps, arbre):
    """Bandages crasseux enroulés autour des avant-bras, bout défait."""
    objs = []
    for c, couleur, debut, fin, tours, graine in (
        ("G", (104, 90, 72), 0.42, 0.97, 5.2, 1),
        ("D", (92, 76, 60), 0.66, 1.0, 3.4, 2),
    ):
        toile = a.mat("jute", couleur, 1.6, bump=1.0, dirt=1.0)
        coude, main = Vector(corps.os["AvantBras" + c]), Vector(corps.os["Main" + c])
        axe = (main - coude).normalized()
        u = Vector((0, -1, 0))
        u = (u - axe * u.dot(axe)).normalized()
        v = axe.cross(u)
        n = int(tours * 18)
        points = []
        for k in range(n + 1):
            t = k / n
            an = 2 * math.pi * tours * t
            le_long = debut + (fin - debut) * t + 0.02 * noise.noise(Vector((k * 0.21, graine, 0)))
            d = u * math.cos(an) + v * math.sin(an)
            centre = coude + (main - coude) * le_long
            r = arbre.ray_cast(centre + d * 1.0, -d, 1.0)
            q = r[0] if r[0] else centre + d * 0.3
            bosse = 0.012 + 0.012 * noise.noise(Vector((k * 0.35, graine * 5, 1)))
            penche = axe + d * 0.12 + d.cross(axe) * 0.25 * noise.noise(Vector((k * 0.15, 0, graine)))
            points.append((q + d * (bosse + 0.006 * (k % 2)), d, penche))
        lisse = adoucir([q for q, _, _ in points], 1, False)
        points = [(q, d, t) for q, (_, d, t) in zip(lisse, points)]
        # Bout défait qui pend sous le poignet.
        q, d, t = points[0] if c == "G" else points[-1]
        bout = [
            (
                q + d * 0.02 + Vector((0.02 * k, 0.015 * k, -0.11 * k)),
                d,
                axe * (1 - 0.2 * k) + d.cross(axe) * 0.35 * k,
            )
            for k in range(5)
        ]
        objs.append(bande(a, points, 0.19, 0.018, toile, sur=arbre))
        objs.append(bande(a, bout, 0.13, 0.014, toile))
    return objs


def sifflet(a, corps, arbre):
    """Sifflet de surveillant au bout d'un cordon rouge."""
    cordon = a.mat("jute", (88, 26, 22), 2.2, bump=0.8, dirt=0.9)
    metal = a.mat("inox", (128, 122, 112), rough=0.42, dirt=1.0)
    cou, poitrine = Vector(corps.os["Cou"]), Vector(corps.os["Poitrine"])
    points = []
    n = 60
    for k in range(n):
        t = 2 * math.pi * k / n
        d = Vector((math.sin(t), math.cos(t), 0.75)).normalized()  # derrière d'abord
        devant = max(0.0, -math.cos(t))
        centre = Vector((0, cou.y + 0.18 - 0.25 * devant, cou.z - 0.5))
        r = arbre.ray_cast(centre + d * 3, -d, 3)
        if r[0]:
            points.append(r[0] + r[1] * 0.02)
    points = [sortir(q, arbre, 0.028) for q in adoucir(points, 3)]
    bas = min(range(len(points)), key=lambda k: points[k].y + points[k].z * 0.4)
    # Le bas du collier descend en V jusqu'au sifflet.
    r = arbre.ray_cast(Vector((0.04, -6, poitrine.z + 0.42)), Vector((0, 1, 0)))
    pend = r[0] + Vector((0, -0.05, 0))
    ordre = points[bas + 1 :] + points[:bas]
    objs = [a.tube([R(q) for q in ordre[::2] + [ordre[-1]]], 0.05, cordon, seg=6)]
    for bout in (ordre[0], ordre[-1]):
        milieu = []
        for t in np.linspace(0, 1, 9):
            q = bout.lerp(pend, t)
            s = arbre.ray_cast(Vector((q.x, -6, q.z)), Vector((0, 1, 0)))
            milieu.append(sortir((s[0] if s[0] else q), arbre, 0.03) if t < 1 else pend)
        objs.append(a.tube([R(q) for q in milieu], 0.05, cordon, seg=6))
    base = (
        Matrix.Translation(R(pend + Vector((0.01, -0.07, -0.16))))
        @ Matrix.Rotation(0.35, 4, "Z")
        @ Matrix.Rotation(0.2, 4, "Y")
    )
    objs.append(a.cyl(0.13, 0.2, (0, 0, 0), metal, axis="z", seg=16, bevel=0.015, base=base))
    objs.append(a.box((0.24, 0.08, 0.12), (0.12, 0.058, 0), metal, bevel=0.015, seg=1, base=base))
    objs.append(
        a.box((0.05, 0.014, 0.09), (0.05, 0.103, 0), a.mat("fonte", (12, 11, 10)), bevel=0, seg=0, base=base)
    )
    anneau = [
        (0.05 * math.cos(t), 0.13 + 0.045 * math.sin(t), 0)
        for t in np.linspace(0, 2 * math.pi, 10, endpoint=False)
    ]
    objs.append(a.tube([base @ Vector(q) for q in anneau], 0.018, metal, seg=5, closed=True))
    return objs


def cles(a, tour):
    """Gros anneau de clés (celles des cages) à la ceinture, côté droit."""
    fer = a.mat("rouille", (96, 74, 54), 1.5, rough=0.6)
    laiton = a.mat("laiton", (120, 98, 58), rough=0.5)
    q, d, _ = min(tour, key=lambda t: abs(t[0].x + 0.95) + abs(t[0].y + 0.75) * 0.6)
    centre = q + d * 0.13 + Vector((0, 0, -0.34))
    plan = Matrix((R(d.cross(Vector((0, 0, 1)))), (0, 1, 0), R(d))).transposed().to_4x4()
    base = Matrix.Translation(R(centre)) @ plan
    objs = [
        a.tube(
            [
                base @ Vector((0.17 * math.cos(t), 0.17 * math.sin(t), 0))
                for t in np.linspace(0, 2 * math.pi, 16, endpoint=False)
            ],
            0.028,
            fer,
            seg=6,
            closed=True,
        )
    ]
    objs.append(a.box((0.07, 0.2, 0.05), (0, 0.2, -0.02), fer, bevel=0.012, seg=1, base=base))
    rng = random.Random(3)
    for k, an in enumerate((-125, -105, -88, -72, -52)):
        t = math.radians(an)
        long = rng.uniform(0.3, 0.42)
        m = laiton if k % 2 else fer
        cle = (
            base
            @ Matrix.Translation((0.17 * math.cos(t), 0.17 * math.sin(t), 0.03 * (k % 3) - 0.03))
            @ Matrix.Rotation(math.radians(an + 90) * 0.6 + rng.uniform(-0.1, 0.1), 4, "Z")
        )
        objs.append(
            a.tube(
                [
                    cle @ Vector((0.055 * math.cos(x), -0.05 + 0.055 * math.sin(x), 0))
                    for x in np.linspace(0, 2 * math.pi, 8, endpoint=False)
                ],
                0.024,
                m,
                seg=5,
                closed=True,
            )
        )
        objs.append(a.cyl(long, 0.032, (0, -0.1 - long / 2, 0), m, seg=6, bevel=0, base=cle))
        objs.append(a.box((0.09, 0.03, 0.022), (0.045, -0.1 - long + 0.03, 0), m, bevel=0, seg=0, base=cle))
        objs.append(a.box((0.07, 0.025, 0.022), (0.035, -0.1 - long + 0.085, 0), m, bevel=0, seg=0, base=cle))
    return objs


def image_insigne(path):
    """Carte jaunie : « SURVEILLANT », photo effacée, lignes, bande rouge."""
    from PIL import Image, ImageDraw, ImageFilter, ImageFont

    w, h = 480, 320
    im = Image.new("RGB", (w, h), (176, 158, 116))
    d = ImageDraw.Draw(im)
    d.rectangle((0, 0, w, 74), fill=(112, 26, 22))
    police = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
    gros = ImageFont.truetype(police, 46) if os.path.exists(police) else ImageFont.load_default(46)
    petit = ImageFont.truetype(police, 32) if os.path.exists(police) else ImageFont.load_default(32)
    d.text((w / 2, 37), "SURVEILLANT", font=gros, fill=(206, 190, 150), anchor="mm")
    d.rectangle((26, 98, 176, 292), fill=(66, 58, 46))
    d.ellipse((66, 118, 136, 206), fill=(112, 100, 80))
    d.pieslice((40, 200, 162, 330), 180, 360, fill=(30, 27, 24))
    d.text((200, 122), "M. BARLEY", font=petit, fill=(46, 36, 28))
    for y, x in ((190, 440), (222, 410), (254, 430)):
        d.rectangle((200, y, x, y + 7), fill=(96, 82, 60))
    bruit = np.random.default_rng(4).normal(0, 1, (h // 8, w // 8))
    tache = np.asarray(
        Image.fromarray(np.uint8(np.clip(bruit * 60 + 128, 0, 255)))
        .resize((w, h), Image.BICUBIC)
        .filter(ImageFilter.GaussianBlur(9)),
        float,
    )
    k = np.clip((tache - 128) / 22, 0, 1)[..., None] * 0.55
    px = np.asarray(im, float) * (1 - k) + np.array([58, 34, 24]) * k
    Image.fromarray(np.uint8(px)).save(path)
    return path


def insigne(a, corps, arbre, dossier):
    """Insigne de surveillant, épinglé à même la peau de la poitrine."""
    papier = a.mat("papier", (170, 150, 110), wear=0.0, dirt=0.4)
    metal = a.mat("acier", (120, 110, 96), rough=0.45)
    r = arbre.ray_cast(Vector((0.62, -6, corps.os["Poitrine"][2] + 0.28)), Vector((0, 1, 0)))
    n = (r[1] + Vector((0, -0.4, 0.05))).normalized()
    cote = Vector((0, 0, 1)).cross(n).normalized()
    haut = n.cross(cote)
    penche = Matrix.Rotation(-0.16, 3, n)
    cote, haut = penche @ cote, penche @ haut
    c = r[0] + n * 0.035
    # Repère de l'atelier : lignes = côté, haut, dehors.
    base = Matrix.Translation(R(c)) @ Matrix((R(cote), R(haut), R(n))).transposed().to_4x4()
    objs = [a.box((0.46, 0.31, 0.022), (0, 0, 0), metal, bevel=0.008, seg=1, base=base)]
    carte = a.box((0.43, 0.285, 0.006), (0, 0, 0.0145), papier, bevel=0, seg=0, base=base)
    image = bpy.data.images.load(image_insigne(os.path.join(dossier, "insigne.png")))
    tree = papier.node_tree
    lieu = tree.nodes.new("ShaderNodeAttribute")
    lieu.attribute_name = "Carte"
    tex = tree.nodes.new("ShaderNodeTexImage")
    tex.image = image
    tree.links.new(lieu.outputs["Vector"], tex.inputs[0])
    tree.links.new(tex.outputs[0], tree.nodes["couleur"].inputs[0])
    plan = carte.data.attributes.new("Carte", "FLOAT_VECTOR", "POINT")
    inverse = base.inverted()
    for v, coin in zip(carte.data.vertices, plan.data):
        q = inverse @ R(v.co)
        coin.vector = (q.x / 0.43 + 0.5, q.y / 0.285 + 0.5, 0)
    objs.append(carte)
    for x in (-0.17, 0.17):  # épingles enfoncées dans la peau
        objs.append(
            a.tube(
                [
                    base @ Vector((x, 0.1, 0.03)),
                    base @ Vector((x, 0.16, 0.035)),
                    base @ Vector((x * 1.02, 0.2, -0.05)),
                ],
                0.018,
                metal,
                seg=5,
            )
        )
    return objs


# --- Denture et yeux ---


def denture(corps, objet):
    """Dents une à une, de travers, allongées, cassées ou absentes ; gencives ; langue. Renvoie
    [(objet, os)] avec la couleur de chaque sommet dans « Couleur »."""
    verts, faces = [], []
    with open(MACHOIRE) as f:
        for ligne in f:
            mots = ligne.split()
            if mots and mots[0] == "v":
                verts.append([float(t) for t in mots[1:]])
            elif mots and mots[0] == "f":
                faces.append([int(t) - 1 for t in mots[1:]])
    verts = np.array(verts)
    # Morceaux séparés (28 dents, une gencive).
    lien = np.arange(len(verts))

    def racine(i):
        while lien[i] != i:
            lien[i] = lien[lien[i]]
            i = lien[i]
        return i

    for f in faces:
        for v in f[1:]:
            lien[racine(f[0])] = racine(v)
    morceaux = {}
    for v in range(len(verts)):
        morceaux.setdefault(racine(v), []).append(v)
    T = corps.tete
    yeux = (corps.centre("helper-l-eye").mean(0) + corps.centre("helper-r-eye").mean(0)) / 2
    hautes = (corps.centre("helper-upper-teeth") - yeux) @ T
    basses = (corps.centre("helper-lower-teeth") - yeux) @ T
    k = 5.6
    rng = random.Random(11)
    manque = {("H", 4), ("B", -3)}
    casse = {("H", -2): 0.72, ("B", 2): 0.66}
    from moui_peau import bruit, srgb

    ivoire, brun, noir = srgb(164, 146, 108), srgb(84, 60, 38), srgb(28, 19, 14)
    gencive, sombre = srgb(98, 40, 38), srgb(40, 14, 14)
    sorties = {"H": ([], [], []), "B": ([], [], [])}

    def place(q, etage):
        """Mâchoire du fichier → visage (gauche, haut, avant) → monde : dents presque serrées, au
        milieu de l'ouverture des lèvres (-0,33 à -0,46 sous les yeux)."""
        u = q[:, 0] * k
        if etage == "H":
            v = -0.386 + (q[:, 2] - (-0.0005)) * k * 1.12
            w = hautes[:, 2].max() + (-q[:, 1] - 0.0345) * k - 0.012
        else:
            v = -0.418 + (q[:, 2] - (-0.0005)) * k * 1.12
            w = basses[:, 2].max() + (-q[:, 1] - 0.0325) * k - 0.004
        return yeux + np.stack([u, v, w], 1) @ T.T

    dents = sorted((m for m in morceaux.values() if len(m) < 500), key=lambda m: verts[m][:, 0].mean())
    for etage in "HB":
        rang = [m for m in dents if (verts[m][:, 2].mean() > 0.002) == (etage == "H")]
        gauche = [m for m in rang if verts[m][:, 0].mean() > 0]
        droite = [m for m in rang if verts[m][:, 0].mean() < 0][::-1]
        for signe, cote in ((1, gauche), (-1, droite)):
            for i, m in enumerate(sorted(cote, key=lambda m: verts[m][:, 1].mean())):
                numero = signe * (i + 1)
                if i > 4 or (etage, numero) in manque:
                    continue
                q = verts[m].copy()
                c = q.mean(0)
                sens = 1 if etage == "B" else -1  # vers le tranchant
                long = q[:, 2].max() - q[:, 2].min()
                h = (q[:, 2] - c[2]) * sens / long + 0.5  # 0 racine, 1 tranchant
                pointu = 0.3 if i == 2 else 0.1
                etire = rng.uniform(1.05, 1.3) + (0.25 if i == 2 else 0)
                q[:, 0] = c[0] + (q[:, 0] - c[0]) * (1 - pointu * h) * rng.uniform(1.0, 1.1)
                q[:, 1] = c[1] + (q[:, 1] - c[1]) * (1 - pointu * h)
                q[:, 2] = c[2] + sens * long * ((h - 0.0) * etire - 0.5)
                if (etage, numero) in casse:
                    limite = casse[(etage, numero)]
                    dent = limite + 0.12 * np.sin(q[:, 0] * 2600) + 60 * (q[:, 0] - c[0]) * signe * 0.5
                    trop = h * etire > dent
                    q[trop, 2] = c[2] + sens * long * (dent[trop] - 0.5)
                tour = (
                    Matrix.Rotation(math.radians(rng.uniform(-13, 13)), 3, "Y")
                    @ Matrix.Rotation(math.radians(rng.uniform(-14, 14)), 3, "Z")
                    @ Matrix.Rotation(math.radians(rng.uniform(-9, 9)), 3, "X")
                )
                q = (
                    (q - c) @ np.array(tour).T
                    + c
                    + np.array([0, rng.uniform(-0.0012, 0.0008), sens * rng.uniform(-0.0008, 0.0014)])
                )
                teinte = rng.uniform(0.6, 1.05)
                sale = np.clip(1.15 - 1.5 * h + 0.35 * bruit(q, 0.0022, i), 0, 1)
                col = ivoire * teinte * (1 - sale[:, None]) + brun * sale[:, None]
                carie = np.clip(bruit(q, 0.0035, 50 + i + (etage == "B") * 9) * 3 - 1.6, 0, 1)[:, None]
                col = col * (1 - carie) + noir * carie
                ajouter(sorties[etage], place(q, etage), m, faces, col)
    # Gencives : la partie avant seulement, coupée en deux entre les rangées.
    gros = max(morceaux.values(), key=len)
    dedans = set(gros)
    for etage in "HB":
        garde = [
            f
            for f in faces
            if f[0] in dedans
            and (verts[f][:, 2].mean() > 0.0005) == (etage == "H")
            and verts[f][:, 1].max() < 0.028
            and abs(verts[f][:, 2].mean()) < 0.021
        ]
        ix = sorted({v for f in garde for v in f})
        q = verts[ix].copy()
        q[:, 2] += (0.0012 if etage == "H" else -0.0012) + 0.0006 * bruit(q, 0.004, 3)
        ombre = np.clip((q[:, 1] + 0.02) / 0.03, 0, 1)[:, None]
        col = gencive * (0.75 + 0.35 * bruit(q, 0.004, 5))[:, None]
        ajouter(sorties[etage], place(q, etage), ix, garde, col * (1 - ombre) + sombre * ombre)
    objets = []
    for etage, porteur in (("H", "Tete"), ("B", "Machoire")):
        p, f, col = sorties[etage]
        obj, _ = objet("Dents" + etage, np.concatenate(p), f)
        colorer(obj, np.concatenate(col), 0.32)
        objets.append((obj, porteur))
    # Langue sombre et chargée.
    langue = corps.groupes["helper-tongue"]
    obj, utiles = objet("Langue", corps.verts - T[:, 1] * 0.02, [[v for v, _ in f] for f in langue])
    q = corps.verts[utiles]
    colorer(obj, srgb(86, 38, 38) * (0.8 + 0.4 * bruit(q, 0.03, 8))[:, None], 0.3)
    objets.append((obj, "Machoire"))
    return objets


def ajouter(sortie, p, ix, faces, col):
    base = sum(len(q) for q in sortie[0])
    rang = {v: base + i for i, v in enumerate(ix)}
    sortie[0].append(p)
    sortie[1].extend([rang[v] for v in f] for f in faces if f[0] in rang and all(v in rang for v in f))
    sortie[2].append(np.clip(col, 0.002, 1))


def colorer(obj, couleur, rugosite):
    attribut = obj.data.attributes.new("Couleur", "FLOAT_COLOR", "POINT")
    plein = np.concatenate([couleur, np.full((len(couleur), 1), rugosite)], 1)
    attribut.data.foreach_set("color", plein.astype(np.float32).ravel())


def yeux(corps, dossier):
    """Deux globes peints, enfoncés sous l'arcade : l'œil gauche (ambre) fixe droit devant, le droit
    (mort) part de travers. Renvoie (objet, chemin de l'image)."""
    import moui_yeux
    from PIL import Image

    rng = np.random.default_rng(5)
    feuille = Image.new("RGB", (1024, 512))
    for k, genre in enumerate(("amber", "milky")):
        feuille.paste(moui_yeux.paint_eye(genre, rng), (512 * k, 0))
    chemin = os.path.join(dossier, "Moui_Yeux.png")
    feuille.save(chemin)
    T = corps.tete
    boules = []
    for k, (groupe, regard) in enumerate(
        (("helper-l-eye", (-0.03, -0.1, 1)), ("helper-r-eye", (-0.2, 0.12, 1)))
    ):
        p = corps.centre(groupe)
        centre = (p.max(0) + p.min(0)) / 2
        rayon = np.linalg.norm(p - centre, axis=1).max() * 0.97
        bpy.ops.mesh.primitive_uv_sphere_add(segments=28, ring_count=16, radius=rayon, location=centre)
        boule = bpy.context.object
        for coin in boule.data.uv_layers.active.data:
            coin.uv.x = coin.uv.x * 0.5 + 0.5 * k
        d = Vector(T @ np.array(regard, float)).normalized()
        boule.rotation_mode = "QUATERNION"
        boule.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(d)
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        boules.append(boule)
    bpy.ops.object.select_all(action="DESELECT")
    for b in boules:
        b.select_set(True)
    bpy.context.view_layer.objects.active = boules[0]
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = obj.data.name = "Yeux"
    obj.data.shade_smooth()
    obj.data.uv_layers[0].name = "UVMap"
    return obj, chemin
