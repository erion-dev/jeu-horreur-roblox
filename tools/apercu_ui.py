#!/usr/bin/env python3
"""Aperçu de l'interface du jeu sans Roblox Studio.

`lune run dev/tests/ui.test.luau dossier` construit les vues de src/client/Ui avec Lune et
exporte des scènes (scenes.json) ; ce script refait la mise en page comme Roblox (UDim2,
AnchorPoint, AutomaticSize, UIListLayout, UIPadding, UICorner, UIStroke, UIGradient,
UIScale, RichText <s>) et dessine chaque scène en PNG, par-dessus une image de fond. Le
contenu 3D des ViewportFrame (champ World : pièces, caméra, lumière) est dessiné par un
petit rendu à facettes (blocs, cylindres, boules, coins), assez pour juger le cadrage.

    python3 tools/apercu_ui.py dossier/scenes.json dossier [--fond image.png] [--echelle 2]

Les polices (Merriweather, Special Elite, Roboto Condensed) sont téléchargées une fois
depuis Google Fonts dans ~/.cache/moui_apercu_ui. Dépendances : Pillow et numpy.
"""

import argparse
import json
import math
import os
import re
import sys
import urllib.request

import numpy as np
from PIL import Image, ImageDraw, ImageFont

CACHE = os.path.expanduser("~/.cache/moui_apercu_ui")
GOOGLE = {
    # (famille Roblox, graisse) -> (famille Google, graisse CSS)
    ("Merriweather", 900): ("Merriweather", 900),
    ("Merriweather", 700): ("Merriweather", 700),
    ("Merriweather", 400): ("Merriweather", 400),
    ("SpecialElite", 400): ("Special Elite", 400),
    ("RobotoCondensed", 700): ("Roboto Condensed", 700),
    ("RobotoCondensed", 500): ("Roboto Condensed", 500),
    ("RobotoCondensed", 400): ("Roboto Condensed", 400),
}
WEIGHTS = {"Thin": 100, "ExtraLight": 200, "Light": 300, "Regular": 400, "Medium": 500,
           "SemiBold": 600, "Bold": 700, "ExtraBold": 800, "Heavy": 900}


def font_file(family, weight):
    """Chemin du TTF (téléchargé au besoin) pour une famille Roblox et une graisse."""
    best = min((w for (f, w) in GOOGLE if f == family), key=lambda w: abs(w - weight))
    gfam, gw = GOOGLE[(family, best)]
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, f"{family}-{gw}.ttf")
    if not os.path.exists(path):
        url = f"https://fonts.googleapis.com/css2?family={gfam.replace(' ', '+')}:wght@{gw}"
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/4.0"})
        css = urllib.request.urlopen(req, timeout=30).read().decode()
        ttf = re.search(r"url\((https://[^)]+\.ttf)\)", css).group(1)
        urllib.request.urlretrieve(ttf, path)
    return path


_fonts = {}


def get_font(face, size):
    family = re.search(r"families/(\w+)\.json", face[0]).group(1) if face else "RobotoCondensed"
    weight = WEIGHTS.get(face[1], 400) if face else 400
    key = (family, weight, round(size * 4))
    if key not in _fonts:
        _fonts[key] = ImageFont.truetype(font_file(family, weight), max(1, round(size)))
    return _fonts[key]


# Texte ----------------------------------------------------------------------------------
ENTITIES = {"&lt;": "<", "&gt;": ">", "&amp;": "&", "&quot;": '"', "&apos;": "'"}


def rich_runs(text, rich):
    """Découpe un texte RichText en morceaux (texte, barré)."""
    if not rich:
        return [(text, False)]
    runs, strike = [], False
    for part in re.split(r"(<[^>]+>)", text):
        if part.startswith("<"):
            tag = part.strip("<>/ ").lower()
            if tag == "s":
                strike = not part.startswith("</")
            continue
        for k, v in ENTITIES.items():
            part = part.replace(k, v)
        if part:
            runs.append((part, strike))
    return runs


def plain(text, rich):
    return "".join(t for t, _ in rich_runs(text, rich))


def wrap(text, font, width):
    """Coupe en lignes (retours à la ligne gardés, puis mot à mot à la largeur)."""
    lines = []
    for paragraph in text.split("\n"):
        cur = ""
        for w in paragraph.split(" "):
            test = w if not cur else cur + " " + w
            if not cur or font.getlength(test) <= width:
                cur = test
            else:
                lines.append(cur)
                cur = w
        lines.append(cur)
    return lines


# Mise en page ---------------------------------------------------------------------------
def kids(node, cls=None):
    return [c for c in node.get("Children", []) if cls is None or c["Class"] == cls]


def first(node, cls):
    k = kids(node, cls)
    return k[0] if k else None


GUI = {"Frame", "TextLabel", "TextButton", "ImageLabel", "ImageButton", "ScrollingFrame", "CanvasGroup", "ViewportFrame"}


def is_gui(n):
    return n["Class"] in GUI


def visible(n):
    return n.get("Visible", True)


class Layout:
    """Calcule les rectangles (en unités de l'écran virtuel, avant UIScale)."""

    def __init__(self, ui_scale):
        self.ui = ui_scale  # pour mesurer le texte à la bonne taille

    def text_size(self, n, max_width=None):
        size = n.get("TextSize", 14)
        font = get_font(n.get("FontFace"), size * 8)  # mesure précise, ramenée à l'échelle 1
        text = plain(n.get("Text", ""), n.get("RichText", False))
        if not text:
            return 0.0, 0.0
        asc, desc = font.getmetrics()
        line_h = (asc + desc) / 8
        if n.get("TextWrapped") and max_width:
            lines = wrap(text, font, max_width * 8)
        else:
            lines = text.split("\n")
        w = max(font.getlength(l) for l in lines) / 8
        return w, line_h * len(lines)

    def padding(self, n, w, h):
        p = first(n, "UIPadding")
        if not p:
            return 0, 0, 0, 0
        def ud(k, ref):
            v = p.get(k, [0, 0])
            return v[0] * ref + v[1]
        return ud("PaddingLeft", w), ud("PaddingTop", h), ud("PaddingRight", w), ud("PaddingBottom", h)

    def measure(self, n, pw, ph):
        """Taille de n (w, h) dans un parent de taille (pw, ph)."""
        s = n.get("Size", [0, 0, 0, 0])
        w, h = s[0] * pw + s[1], s[2] * ph + s[3]
        auto = n.get("AutomaticSize", "None")
        if auto != "None":
            cw, ch = self.content(n, w, h)
            pl, pt, pr, pb = self.padding(n, w, h)
            if auto in ("X", "XY"):
                w = max(w, cw + pl + pr)
            if auto in ("Y", "XY"):
                h = max(h, ch + pt + pb)
        c = first(n, "UISizeConstraint")
        if c:
            mn = [v if v is not None else 0 for v in c.get("MinSize") or [0, 0]]
            mx = [v if v is not None else 1e9 for v in c.get("MaxSize") or [1e9, 1e9]]  # inf -> null en JSON
            w, h = min(max(w, mn[0]), mx[0]), min(max(h, mn[1]), mx[1])
        return w, h

    def content(self, n, w, h):
        """Taille du contenu (texte, enfants ou liste) pour AutomaticSize."""
        cw = ch = 0.0
        if n["Class"] in ("TextLabel", "TextButton"):
            auto = n.get("AutomaticSize", "None")
            tw, th = self.text_size(n, w if auto == "Y" else None)
            cw, ch = max(cw, tw), max(ch, th)
        pl, pt, pr, pb = self.padding(n, w, h)
        iw, ih = max(0, w - pl - pr), max(0, h - pt - pb)
        children = [c for c in kids(n) if is_gui(c) and visible(c)]
        layout = first(n, "UIListLayout")
        if layout:
            horiz = layout.get("FillDirection") == "Horizontal"
            gap = layout.get("Padding", [0, 0])
            gap = gap[0] * (iw if horiz else ih) + gap[1]
            sizes = [self.measure(c, iw, ih) for c in children]
            if sizes:
                if horiz:
                    cw = max(cw, sum(s[0] for s in sizes) + gap * (len(sizes) - 1))
                    ch = max(ch, max(s[1] for s in sizes))
                else:
                    ch = max(ch, sum(s[1] for s in sizes) + gap * (len(sizes) - 1))
                    cw = max(cw, max(s[0] for s in sizes))
        else:
            for c in children:
                s = c.get("Size", [0, 0, 0, 0])
                # les enfants en échelle suivent le parent : ils ne l'agrandissent pas
                if s[0] != 0 and s[2] != 0:
                    continue
                cwid, chei = self.measure(c, iw, ih)
                p = c.get("Position", [0, 0, 0, 0])
                a = c.get("AnchorPoint", [0, 0])
                x0 = p[0] * iw + p[1] - a[0] * cwid
                y0 = p[2] * ih + p[3] - a[1] * chei
                if s[0] == 0:
                    cw = max(cw, x0 + cwid)
                if s[2] == 0:
                    ch = max(ch, y0 + chei)
        return cw, ch

    def place(self, n, x, y, pw, ph, rect=None):
        """Range n dans le parent (x, y, pw, ph) ; rect impose la position (liste)."""
        if rect:
            n["_rect"] = rect
        else:
            w, h = self.measure(n, pw, ph)
            p = n.get("Position", [0, 0, 0, 0])
            a = n.get("AnchorPoint", [0, 0])
            n["_rect"] = (x + p[0] * pw + p[1] - a[0] * w, y + p[2] * ph + p[3] - a[1] * h, w, h)
        self.place_children(n)

    def place_children(self, n):
        x, y, w, h = n["_rect"]
        pl, pt, pr, pb = self.padding(n, w, h)
        ix, iy, iw, ih = x + pl, y + pt, max(0, w - pl - pr), max(0, h - pt - pb)
        children = [c for c in kids(n) if is_gui(c)]
        layout = first(n, "UIListLayout")
        if not layout:
            for c in children:
                self.place(c, ix, iy, iw, ih)
            return
        horiz = layout.get("FillDirection") == "Horizontal"
        gap = layout.get("Padding", [0, 0])
        gap = gap[0] * (iw if horiz else ih) + gap[1]
        shown = [c for c in children if visible(c)]
        order = sorted(range(len(shown)), key=lambda i: (shown[i].get("LayoutOrder", 0), i))
        shown = [shown[i] for i in order]
        sizes = [self.measure(c, iw, ih) for c in shown]
        total = sum(s[0] if horiz else s[1] for s in sizes) + gap * max(0, len(sizes) - 1)
        ha = layout.get("HorizontalAlignment", "Left")
        va = layout.get("VerticalAlignment", "Top")
        if horiz:
            cur = ix + {"Left": 0, "Center": (iw - total) / 2, "Right": iw - total}.get(ha, 0)
        else:
            cur = iy + {"Top": 0, "Center": (ih - total) / 2, "Bottom": ih - total}.get(va, 0)
        for c, (cw, ch) in zip(shown, sizes):
            if horiz:
                cy = iy + {"Top": 0, "Center": (ih - ch) / 2, "Bottom": ih - ch}.get(va, 0)
                self.place(c, 0, 0, iw, ih, (cur, cy, cw, ch))
                cur += cw + gap
            else:
                cx = ix + {"Left": 0, "Center": (iw - cw) / 2, "Right": iw - cw}.get(ha, 0)
                self.place(c, 0, 0, iw, ih, (cx, cur, cw, ch))
                cur += ch + gap
        for c in children:
            if not visible(c):
                c["_rect"] = (ix, iy, 0, 0)


# Dessin ---------------------------------------------------------------------------------
def rgba(color, transparency):
    r, g, b = (round(v * 255) for v in color)
    return (r, g, b, round(255 * max(0.0, min(1.0, 1 - transparency))))


def round_mask(w, h, radius):
    """Masque (L) d'un rectangle arrondi, lissé par suréchantillonnage."""
    W, H = max(1, round(w * 4)), max(1, round(h * 4))
    m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, W - 1, H - 1], radius=max(0, radius * 4), fill=255)
    return m.resize((max(1, round(w)), max(1, round(h))), Image.LANCZOS)


def gradient_alpha(w, h, grad):
    """Facteur d'opacité (numpy, h × w) d'un UIGradient (Transparency + Rotation)."""
    keys = grad.get("Transparency") or [[0, 0], [1, 0]]
    rot = math.radians(grad.get("Rotation", 0))
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    cx, cy = (w - 1) / 2, (h - 1) / 2
    c, s = math.cos(rot), math.sin(rot)
    span = abs(w * c) + abs(h * s) or 1
    t = 0.5 + ((xs - cx) * c + (ys - cy) * s) / span
    t = np.clip(t, 0, 1)
    times = [k[0] for k in keys]
    vals = [k[1] for k in keys]
    return 1 - np.interp(t, times, vals)


def scaled_size(n, w, h):
    """TextScaled : la plus grande taille qui tient dans le cadre (UITextSizeConstraint)."""
    c = first(n, "UITextSizeConstraint") or {}
    lo, hi = c.get("MinTextSize", 1), c.get("MaxTextSize", 100)
    text = plain(n.get("Text", ""), n.get("RichText", False))
    size = hi
    while size > lo:
        font = get_font(n.get("FontFace"), size * 4)
        asc, desc = font.getmetrics()
        if font.getlength(text) / 4 <= w and (asc + desc) / 4 <= h:
            break
        size -= 1
    return size


def corner_radius(n, w, h):
    c = first(n, "UICorner")
    if not c:
        return 0
    r = c.get("CornerRadius", [0, 8])
    return min(w, h) / 2 if r[0] >= 0.5 else min(r[0] * min(w, h) + r[1], min(w, h) / 2)


# Rendu 3D des ViewportFrame -------------------------------------------------------------
def _cframe(c):
    """Composantes de CFrame:GetComponents() -> (position, matrice 3x3)."""
    return np.array(c[:3], dtype=float), np.array(c[3:], dtype=float).reshape(3, 3)


def _mesh(part):
    """Faces (listes de points locaux) d'une pièce, dans son repère."""
    sx, sy, sz = (v / 2 for v in part["Size"])
    shape = part.get("Shape") or "Block"
    if part["Class"] == "WedgePart":
        a, b, c, d = (-sx, -sy, -sz), (sx, -sy, -sz), (sx, -sy, sz), (-sx, -sy, sz)
        e, f = (-sx, sy, sz), (sx, sy, sz)
        return [[a, b, c, d], [d, c, f, e], [a, e, f, b], [a, d, e], [b, f, c]]
    if shape == "Cylinder":  # axe sur X
        r, n = min(sy, sz), 20
        ring = [(math.cos(2 * math.pi * i / n) * r, math.sin(2 * math.pi * i / n) * r) for i in range(n)]
        faces = [[(sx, y, z) for y, z in ring], [(-sx, y, z) for y, z in reversed(ring)]]
        for i in range(n):
            (y0, z0), (y1, z1) = ring[i], ring[(i + 1) % n]
            faces.append([(-sx, y0, z0), (-sx, y1, z1), (sx, y1, z1), (sx, y0, z0)])
        return faces
    if shape == "Ball":
        r, nu, nv = min(sx, sy, sz), 16, 10
        def pt(i, j):
            th, ph = 2 * math.pi * i / nu, math.pi * j / nv
            return (r * math.sin(ph) * math.cos(th), r * math.cos(ph), r * math.sin(ph) * math.sin(th))
        return [[pt(i, j), pt(i + 1, j), pt(i + 1, j + 1), pt(i, j + 1)] for i in range(nu) for j in range(nv)]
    v = [(x, y, z) for x in (-sx, sx) for y in (-sy, sy) for z in (-sz, sz)]
    idx = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    return [[v[i] for i in f] for f in idx]


def render_world(world, W, H):
    """Image RGBA (W x H) du contenu d'un ViewportFrame, vu par sa caméra."""
    img = Image.new("RGBA", (max(1, round(W)), max(1, round(H))), (0, 0, 0, 0))
    cam = world.get("Camera")
    if not cam:
        return img
    cpos, crot = _cframe(cam["CFrame"])
    tan = math.tan(math.radians(cam.get("FieldOfView", 70)) / 2)
    ambient = np.array(world.get("Ambient", [0.78, 0.78, 0.78]))
    light_c = np.array(world.get("LightColor", [0.55, 0.55, 0.55]))
    ld = np.array(world.get("LightDirection", [-1, -1, -1]), dtype=float)
    ld = ld / (np.linalg.norm(ld) or 1)
    polys = []
    for part in world.get("Parts", []):
        pos, rot = _cframe(part["CFrame"])
        color = np.array(part["Color"])
        neon = part.get("Material") == "Neon"
        alpha = 1 - part.get("Transparency", 0)
        for face in _mesh(part):
            pts = np.array([pos + rot @ np.array(p) for p in face])
            n = np.cross(pts[1] - pts[0], pts[2] - pts[0])
            if np.linalg.norm(n) < 1e-9:
                n = np.cross(pts[2] - pts[0], pts[-1] - pts[0])
            n = n / (np.linalg.norm(n) or 1)
            center = pts.mean(axis=0)
            if np.dot(n, center - pos) < 0:
                n = -n  # pièces convexes : la normale part du centre
            if np.dot(n, center - cpos) >= 0:
                continue  # face de dos
            local = (pts - cpos) @ crot  # coordonnées dans le repère de la caméra
            depth = -local[:, 2]
            if (depth <= 0.01).any():
                continue
            xs = W / 2 + local[:, 0] / (depth * tan) * H / 2
            ys = H / 2 - local[:, 1] / (depth * tan) * H / 2
            shade = color if neon else color * (ambient + light_c * max(0.0, float(np.dot(n, -ld))) * 1.2)
            rgb = tuple(int(np.clip(v, 0, 1) * 255) for v in shade)
            polys.append((float(depth.mean()), list(zip(xs, ys)), rgb + (round(alpha * 255),)))
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for _, pts, fill in sorted(polys, key=lambda p: -p[0]):
        if fill[3] >= 250:
            d.polygon(pts, fill=fill)
        else:
            tmp = Image.new("RGBA", img.size, (0, 0, 0, 0))
            ImageDraw.Draw(tmp).polygon(pts, fill=fill)
            layer.alpha_composite(tmp)
    img.alpha_composite(layer)
    return img


class Painter:
    def __init__(self, canvas, k):
        self.canvas = canvas  # RGBA à la taille finale
        self.k = k  # pixels par unité virtuelle

    @staticmethod
    def paste(target, patch, x, y):
        """Pose patch sur target en (x, y), même s'il dépasse des bords."""
        x, y = round(x), round(y)
        left, top = max(0, -x), max(0, -y)
        right = min(patch.width, target.width - x)
        bottom = min(patch.height, target.height - y)
        if right <= left or bottom <= top:
            return
        target.alpha_composite(patch.crop((left, top, right, bottom)), (x + left, y + top))

    def shape(self, target, ox, oy, n, rect):
        k = self.k
        x, y, w, h = rect
        X, Y, W, H = (x - ox) * k, (y - oy) * k, w * k, h * k
        if W < 0.5 or H < 0.5:
            return
        radius = corner_radius(n, w, h) * k
        grad = first(n, "UIGradient")
        bt = n.get("BackgroundTransparency", 0)
        if n["Class"] in ("Frame", "TextButton", "ImageButton", "ScrollingFrame", "CanvasGroup") or bt < 1:
            if bt < 1:
                m = round_mask(W, H, radius)
                patch = Image.new("RGBA", m.size, rgba(n.get("BackgroundColor3", [1, 1, 1]), bt))
                a = np.asarray(m, dtype=np.float32) / 255 * (1 - bt) * 255
                if grad:
                    a = a * gradient_alpha(m.size[0], m.size[1], grad)
                patch.putalpha(Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)))
                self.paste(target, patch, X, Y)
        st = first(n, "UIStroke")
        if st and st.get("Enabled", True) and st.get("Transparency", 0) < 1:
            t = st.get("Thickness", 1) * k
            outer = round_mask(W + 2 * t, H + 2 * t, radius + t if radius > 0 else 0)
            inner = round_mask(W, H, radius)
            a = np.asarray(outer, dtype=np.float32)
            ia = np.zeros_like(a)
            inner_a = np.asarray(inner, dtype=np.float32)
            o = round(t)
            ih, iw = min(inner_a.shape[0], a.shape[0] - o), min(inner_a.shape[1], a.shape[1] - o)
            ia[o:o + ih, o:o + iw] = inner_a[:ih, :iw]
            a = np.clip(a - ia, 0, 255) * (1 - st.get("Transparency", 0))
            sg = first(st, "UIGradient")
            if sg:
                a = a * gradient_alpha(a.shape[1], a.shape[0], sg)
            patch = Image.new("RGBA", outer.size, rgba(st.get("Color", [1, 1, 1]), 0))
            patch.putalpha(Image.fromarray(a.astype(np.uint8)))
            self.paste(target, patch, X - t, Y - t)

    def text(self, target, ox, oy, n, rect):
        txt = n.get("Text", "")
        tt = n.get("TextTransparency", 0)
        if not txt or tt >= 1:
            return
        k = self.k
        x, y, w, h = rect
        size = n.get("TextSize", 14) * k
        if n.get("TextScaled"):
            size = scaled_size(n, w, h) * k
        font = get_font(n.get("FontFace"), size)
        rich = n.get("RichText", False)
        runs = rich_runs(txt, rich)
        full = "".join(t for t, _ in runs)
        asc, desc = font.getmetrics()
        line_h = asc + desc
        W = w * k
        lines = wrap(full, font, W) if n.get("TextWrapped") else full.split("\n")
        total_h = line_h * len(lines)
        ya = n.get("TextYAlignment", "Center")
        top = (y - oy) * k + {"Top": 0, "Center": (h * k - total_h) / 2, "Bottom": h * k - total_h}.get(ya, 0)
        color = rgba(n.get("TextColor3", [0, 0, 0]), tt)
        st = n.get("TextStrokeTransparency", 1)
        pad = round(4 * k)
        for i, line in enumerate(lines):
            lw = font.getlength(line)
            xa = n.get("TextXAlignment", "Center")
            left = (x - ox) * k + {"Left": 0, "Center": (W - lw) / 2, "Right": W - lw}.get(xa, 0)
            base = top + i * line_h
            patch = Image.new("RGBA", (round(lw) + 2 * pad, round(line_h) + 2 * pad), (0, 0, 0, 0))
            d = ImageDraw.Draw(patch)
            if st < 1:
                sc = rgba(n.get("TextStrokeColor3", [0, 0, 0]), 1 - (1 - st) * (1 - tt))
                d.text((pad, pad), line, font=font, fill=sc, stroke_width=max(1, round(k)), stroke_fill=sc)
            d.text((pad, pad), line, font=font, fill=color)
            # barré : un trait à mi-hauteur des minuscules sur les morceaux <s>
            if any(s for _, s in runs) and len(lines) == 1:
                cur = 0.0
                for t, s in runs:
                    tw = font.getlength(t)
                    if s:
                        yy = pad + asc * 0.62
                        d.line([(pad + cur, yy), (pad + cur + tw, yy)], fill=color, width=max(1, round(size / 14)))
                    cur += tw
            self.paste(target, patch, left - pad, base - pad)

    def draw(self, target, ox, oy, n):
        if not is_gui(n) or not visible(n):
            return
        rect = n["_rect"]
        self.shape(target, ox, oy, n, rect)
        if n["Class"] in ("TextLabel", "TextButton"):
            self.text(target, ox, oy, n, rect)
        if n["Class"] == "ViewportFrame" and n.get("World"):
            x, y, w, h = rect
            k, ss = self.k, 3  # sur-échantillonné puis réduit : bords lisses
            patch = render_world(n["World"], w * k * ss, h * k * ss)
            patch = patch.resize((max(1, round(w * k)), max(1, round(h * k))), Image.LANCZOS)
            self.paste(target, patch, (x - ox) * k, (y - oy) * k)
        children = [c for c in kids(n) if is_gui(c)]
        children = sorted(enumerate(children), key=lambda ic: (ic[1].get("ZIndex", 1), ic[0]))
        if n.get("ClipsDescendants"):
            x, y, w, h = rect
            k = self.k
            layer = Image.new("RGBA", (max(1, round(w * k)), max(1, round(h * k))), (0, 0, 0, 0))
            for _, c in children:
                self.draw(layer, x, y, c)
            self.paste(target, layer, (x - ox) * k, (y - oy) * k)
        else:
            for _, c in children:
                self.draw(target, ox, oy, c)


def ui_scale(gui):
    s = first(gui, "UIScale")
    return s.get("Scale", 1) if s else 1


def render_scene(scene, background, out_path, ss):
    W, H = scene["Width"], scene["Height"]
    canvas = Image.new("RGBA", (W * ss, H * ss), (8, 8, 8, 255))
    if background:
        bg = Image.open(background).convert("RGBA")
        r = max(W * ss / bg.width, H * ss / bg.height)
        bg = bg.resize((math.ceil(bg.width * r), math.ceil(bg.height * r)), Image.LANCZOS)
        left, top = (bg.width - W * ss) // 2, (bg.height - H * ss) // 2
        canvas.alpha_composite(bg.crop((left, top, left + W * ss, top + H * ss)))

    # Panneaux posés dans le décor (BillboardGui) : sous les écrans.
    for b in scene.get("Billboards", []):
        gui = b["Gui"]
        size = gui.get("Size", [0, 100, 0, 50])
        bw, bh = size[1], size[3]
        so = gui.get("SizeOffset", [0, 0])
        s = ui_scale(gui)
        x0 = b["At"][0] - bw / 2 + so[0] * bw
        y0 = b["At"][1] - bh / 2 - so[1] * bh
        lay = Layout(s)
        vw, vh = bw / s, bh / s
        for c in kids(gui):
            if is_gui(c):
                lay.place(c, 0, 0, vw, vh)
        layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
        p = Painter(layer, ss * s)
        for c in kids(gui):
            p.draw(layer, -x0 / s, -y0 / s, c)
        canvas.alpha_composite(layer)

    guis = sorted(enumerate(scene["Guis"]), key=lambda ig: (ig[1].get("DisplayOrder", 0), ig[0]))
    for _, gui in guis:
        if gui["Class"] != "ScreenGui" or not gui.get("Enabled", True):
            continue
        s = ui_scale(gui)
        inset = 0 if gui.get("IgnoreGuiInset", False) else scene.get("Inset", 58)
        vw, vh = W / s, (H - inset) / s
        lay = Layout(s)
        for c in kids(gui):
            if is_gui(c):
                lay.place(c, 0, 0, vw, vh)
        layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
        p = Painter(layer, ss * s)
        for c in sorted(kids(gui), key=lambda c: c.get("ZIndex", 1)):
            p.draw(layer, 0, -inset / s, c)
        canvas.alpha_composite(layer)
    canvas.convert("RGB").save(out_path)


def main():
    ap = argparse.ArgumentParser(description="Aperçu PNG des scènes d'interface exportées par ui.test.luau")
    ap.add_argument("scenes")
    ap.add_argument("sortie")
    ap.add_argument("--fond", help="image de fond (capture ou rendu du couloir)")
    ap.add_argument("--echelle", type=int, default=2, help="pixels par pixel d'écran (2 = net)")
    ap.add_argument("--seulement", help="nom d'une scène")
    args = ap.parse_args()
    scenes = json.load(open(args.scenes, encoding="utf-8"))
    os.makedirs(args.sortie, exist_ok=True)
    for scene in scenes:
        if args.seulement and scene["Name"] != args.seulement:
            continue
        path = os.path.join(args.sortie, scene["Name"] + ".png")
        render_scene(scene, args.fond, path, args.echelle)
        print(path)


if __name__ == "__main__":
    sys.exit(main())
