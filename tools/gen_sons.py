"""
Sons de la cinématique du réveil, entièrement synthétisés : aucun enregistrement, donc libres
de droits et reproductibles.
  - assets/sounds/CinematiqueReveil.ogg : la bande-son de la cinématique (stéréo, 18,5 s).
    Elle est calée sur la chronologie (Shared/Cinematique). Chaque bruit est placé dans
    l'espace d'après la caméra de chaque plan.
  - assets/sounds/AlarmeInfirmerie.ogg : l'alarme de l'infirmerie, une boucle mono de 4 s.
    Après la cinématique, elle est jouée en 3D sur la lampe d'alarme, calée sur son
    clignotement (un bip par demi-seconde).
  - assets/sounds/CinematiqueReveil.json : les instants utilisés. Le test de la cinématique
    vérifie que la bande-son est toujours calée.
  - Les réveils mécaniques (sons mono, joués en 3D par ReveilService) :
      ReveilSonnerie.ogg : la sonnerie, une boucle de 2 s (marteau à 18 coups par seconde sur
        deux cloches de laiton, le boîtier qui vibre) ;
      ReveilLance.ogg : on remonte la clé (cliquetis) et on le lance (souffle) ;
      ReveilChoc.ogg : il tombe et rebondit (choc métallique, les cloches qui tintent) ;
      ReveilEcrase.ogg : Moui l'écrase (pied, tôle froissée, ressort, verre, dernière sonnerie).
  - Les sons du jeu :
      MouiPas.ogg, MouiSouffle.ogg (boucle de 6 s), MouiGrogne.ogg, MouiCri.ogg : Moui en 3D
        (MouiSonController) ;
      Coeur.ogg : un battement « boum-boum » (DangerController, 2D) ;
      AmbianceInternat.ogg : boucle stéréo de 32 s (vent, bâtiment qui craque, tuyaux) ;
      PlancheGrince.ogg, VerreCrisse.ogg : les sols bruyants (SolService) ;
      CageOuvre.ogg, CageFerme.ogg : la porte d'une cage (CageService).
      Grelots.ogg : ancien piège à grelots (plus joué depuis les bouts de verre) ;
      PorteClaque.ogg, PorteCogne.ogg, PorteCasse.ogg : les portes battantes (DoorService, 3D) ;
      Disjoncteur.ogg (ancien disjoncteur) et Coupure.ogg (AmbianceController, 2D) : le courant ;
      GenerateurTirage.ogg, GenerateurRate.ogg, GenerateurDemarre.ogg (PowerService, 3D) et
        GenerateurMoteur.ogg (boucle de 2 s, GeneratorController) : le groupe électrogène.
      Coups.ogg (coups dans une armoire), Claque.ogg (ampoule qui grille), Balle.ogg (balle qui
        roule), HorlogeCoups.ogg (l'horloge qui sonne treize coups), SouffleNuque.ogg (souffle
        dans le cou) : les frissons (FrissonController, FrissonService).
      ExtincteurJet, ExtincteurPrend ; Barreaux, CrochetClic, CrochetRate, CrochetCasse,
        CageDebloque (prisonnier) ; Cloche (couvre-feu) ; CoffreCran, CoffreRate, CoffreOuvre,
        Craie (coffre du directeur) ; Signal (équipe) ; BulletinTampon (fin de partie).

Instants et positions : `lune run dev/tests/cinematique.test.luau --sons fichier.json`
(lancé par ce script).

Utilisation (depuis la racine du dépôt ; numpy, scipy, ffmpeg, lune) :
  python3 tools/gen_sons.py
  python3 tools/gen_sons.py --apercu dossier     écrit aussi des WAV, les pistes et un spectrogramme
  python3 tools/gen_sons.py --donnees sons.json  utilise un export déjà fait (sans Lune)
  python3 tools/gen_sons.py --jeu                seulement les sons du jeu et des réveils (sans Lune)
"""

import json
import os
import subprocess
import sys
import tempfile
import zlib

import numpy as np
from scipy import signal
from scipy.ndimage import minimum_filter1d, uniform_filter1d
from scipy.io import wavfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "sounds")
SR = 48000
LENGTH = 18.5  # secondes : la cinématique (15,4 s) plus la traîne du dernier coup
WIDTH = 0.8  # largeur de la stéréo (1 = un son tout à droite ne sort qu'à droite)
PEAK = 10 ** (-1 / 20)  # crête finale : -1 dBFS
LOOP = 4.0  # durée de la boucle d'alarme (8 bips)
LOUDNESS = -17.5  # dBFS : niveau moyen de l'action (7,3 s → noir), avant le limiteur


# ------------------------------------------------------------------ outils de signal


def sec(x):
    return int(round(x * SR))


def axis(n):
    return np.arange(n) / SR


def rng_for(name):
    """Hasard reproductible, propre à chaque son (en changer un ne change pas les autres)."""
    return np.random.default_rng(zlib.crc32(name.encode()))


def butter(kind, f, order=2):
    return signal.butter(order, f, btype=kind, fs=SR, output="sos")


def lowpass(x, f, order=2):
    return signal.sosfilt(butter("lowpass", f, order), x, axis=0)


def highpass(x, f, order=2):
    return signal.sosfilt(butter("highpass", f, order), x, axis=0)


def bandpass(x, lo, hi, order=2):
    return signal.sosfilt(butter("bandpass", [lo, hi], order), x, axis=0)


def rms(x):
    return float(np.sqrt(np.mean(np.square(x))) + 1e-12)


def unit(x):
    return x / (np.max(np.abs(x)) + 1e-12)


def curve(n, points):
    """Courbe par points (secondes, valeur), interpolée à chaque échantillon."""
    times, values = zip(*points)
    return np.interp(axis(n), times, values)


def decay(n, tau, attack=0.002):
    t = axis(n)
    return np.minimum(t / attack, 1) * np.exp(-t / tau)


def ramp(n, fade_in, fade_out):
    """Enveloppe 0 → 1 → 0 avec des fondus linéaires (secondes)."""
    t = axis(n)
    d = n / SR
    a = np.clip(t / fade_in, 0, 1) if fade_in > 0 else np.ones(n)
    b = np.clip((d - t) / fade_out, 0, 1) if fade_out > 0 else np.ones(n)
    return a * b


def noise(n, rng):
    return rng.standard_normal(n)


def pink(n, rng):
    spectrum = np.fft.rfft(rng.standard_normal(n))
    f = np.fft.rfftfreq(n, 1 / SR)
    spectrum[1:] /= np.sqrt(f[1:])
    spectrum[0] = 0
    return unit(np.fft.irfft(spectrum, n))


def brown(n, rng):
    return unit(highpass(np.cumsum(rng.standard_normal(n)), 15))


def smooth_noise(n, rng, rate):
    """Bruit lent (variations d'environ `rate` Hz), écart type 1."""
    x = lowpass(rng.standard_normal(n), rate)
    return x / (np.std(x) + 1e-12)


def tone(n, freq, phase=0.0):
    """Sinus de fréquence instantanée `freq` (nombre ou tableau)."""
    f = np.full(n, float(freq)) if np.isscalar(freq) else freq
    return np.sin(2 * np.pi * np.cumsum(f) / SR + phase)


def saw(n, freq, partials=24, phase=0.0):
    """Dent de scie sans repliement (somme d'harmoniques sous 18 kHz)."""
    f = np.full(n, float(freq)) if np.isscalar(freq) else freq
    p = 2 * np.pi * np.cumsum(f) / SR + phase
    out = np.zeros(n)
    for k in range(1, partials + 1):
        out += np.where(k * f < 18000, np.sin(k * p) / k, 0)
    return out


def square(n, freq, partials=9):
    f = np.full(n, float(freq)) if np.isscalar(freq) else freq
    p = 2 * np.pi * np.cumsum(f) / SR
    out = np.zeros(n)
    for k in range(1, partials + 1, 2):
        out += np.where(k * f < 18000, np.sin(k * p) / k, 0)
    return out


def modal(n, modes, rng, attack=0.0005):
    """Corps qui résonne après un choc : modes = [(fréquence, décroissance tau, amplitude)]."""
    t = axis(n)
    out = np.zeros(n)
    for f, tau, a in modes:
        out += a * np.exp(-t / tau) * np.sin(2 * np.pi * f * t + rng.uniform(0, 2 * np.pi))
    return out * np.minimum(t / attack, 1)


def bp_coef(f, q):
    """Passe-bande du 2e ordre (gain 1 au centre), coefficients normalisés."""
    f = min(max(f, 20.0), SR * 0.45)
    w = 2 * np.pi * f / SR
    alpha = np.sin(w) / (2 * q)
    a0 = 1 + alpha
    return np.array([alpha, 0, -alpha]) / a0, np.array([1, -2 * np.cos(w) / a0, (1 - alpha) / a0])


def lp_coef(f, q=0.707):
    f = min(max(f, 20.0), SR * 0.45)
    w = 2 * np.pi * f / SR
    alpha = np.sin(w) / (2 * q)
    c = np.cos(w)
    a0 = 1 + alpha
    b = np.array([(1 - c) / 2, 1 - c, (1 - c) / 2]) / a0
    return b, np.array([1, -2 * c / a0, (1 - alpha) / a0])


def moving_filter(x, coef, block=64):
    """Filtre du 2e ordre dont les réglages changent avec le temps : coef(i) donne (b, a) pour
    le bloc qui commence à l'échantillon i."""
    y = np.empty_like(x)
    zi = np.zeros(2)
    for i in range(0, len(x), block):
        b, a = coef(i)
        y[i : i + block], zi = signal.lfilter(b, a, x[i : i + block], zi=zi)
    return y


def as_array(value, n):
    return np.full(n, float(value)) if np.isscalar(value) else value


def sweep_bandpass(x, freq, q):
    f, qs = as_array(freq, len(x)), as_array(q, len(x))
    return moving_filter(x, lambda i: bp_coef(f[i], qs[i]))


def sweep_lowpass(x, freq, q=0.707):
    f = as_array(freq, len(x))
    return moving_filter(x, lambda i: lp_coef(f[i], q))


def drive(x, amount):
    """Saturation douce (crête ramenée à 1 avant)."""
    return np.tanh(amount * unit(x)) / np.tanh(amount)


def crackle(n, rng, density, lo, hi):
    """Craquements : petites impulsions au hasard (ruban adhésif, électrodes, gravier)."""
    clicks = (rng.random(n) < density / SR) * rng.uniform(0.2, 1, n) * rng.choice([-1, 1], n)
    return bandpass(clicks, lo, min(hi, SR * 0.45), 2)


def friction(n, rng, rate_from, rate_to, bodies, q=18, rough=0.15):
    """Frottement saccadé (grincement) : une suite d'impulsions dont le rythme glisse fait
    sonner les résonances `bodies` (ressorts, cadre, caoutchouc)."""
    rate = np.linspace(rate_from, rate_to, n) * (1 + rough * smooth_noise(n, rng, 30))
    phase = np.cumsum(np.maximum(rate, 1)) / SR
    pulses = np.diff(np.floor(phase), prepend=0) * rng.uniform(0.4, 1, n)
    out = np.zeros(n)
    for f in bodies:
        b, a = bp_coef(f, q)
        out += signal.lfilter(b, a, pulses)
    return out


# ------------------------------------------------------------------ voix de Moui

# Formants d'une très grande gorge (environ 0,75 fois ceux d'un homme) : (fréquence, largeur).
VOWELS = {
    "a": [(560, 110), (830, 130), (1850, 200), (2600, 260), (3300, 350)],
    "o": [(430, 100), (700, 120), (1850, 200), (2550, 260), (3250, 350)],
    "u": [(310, 90), (580, 110), (1750, 200), (2500, 260), (3200, 350)],
    "e": [(420, 100), (1350, 150), (1950, 200), (2650, 260), (3300, 350)],
    "h": [(620, 320), (1150, 380), (2000, 420), (2800, 480), (3700, 520)],  # souffle, gorge ouverte
    "i": [(290, 80), (2200, 180), (2950, 250), (3500, 320), (4100, 400)],
    "s": [(4200, 900), (5600, 1100), (7000, 1300), (8200, 1500), (9500, 1700)],  # chuintement
}
FORMANT_GAINS = [1.0, 0.75, 0.4, 0.3, 0.2]


def formants(exc, vowel_a, vowel_b=None, shape=None, scale=1.0, widen=1.0):
    """Conduit vocal : banc de résonances qui glisse de la voyelle a vers b (shape 0 → 1)."""
    n = len(exc)
    vowel_b = vowel_b or vowel_a
    s = np.zeros(n) if shape is None else shape
    out = np.zeros(n)
    for (fa, ba), (fb, bb), g in zip(VOWELS[vowel_a], VOWELS[vowel_b], FORMANT_GAINS):
        f = (fa + (fb - fa) * s) * scale
        width = (ba + (bb - ba) * s) * scale * widen
        out += g * sweep_bandpass(exc, f, f / width)
    return out


def glottal(f0, rng, jitter=0.03, shimmer=0.15, double=0.0):
    """Cordes vocales : impulsions de Rosenberg (flux et dérivée), avec des irrégularités de
    hauteur (jitter) et de force (shimmer) ; double > 0 alterne fort / faible (voix éraillée)."""
    n = len(f0)
    f = f0 * (1 + jitter * smooth_noise(n, rng, 40))
    phase = np.cumsum(np.maximum(f, 5)) / SR
    k = np.floor(phase).astype(int)
    th = phase - k
    tp, tn = 0.42, 0.16
    flow = np.where(th < tp, 0.5 * (1 - np.cos(np.pi * th / tp)), np.where(th < tp + tn, np.cos(np.pi * (th - tp) / (2 * tn)), 0.0))
    count = k.max() + 2
    amp = 1 + shimmer * rng.standard_normal(count)
    amp *= 1 + double * (-1.0) ** np.arange(count)
    flow = flow * np.clip(amp, 0.05, None)[k]
    return np.diff(flow, prepend=0), flow


def voice(dur, f0, vowel_a, vowel_b=None, shape=None, rng=None, breath=0.3, jitter=0.03, shimmer=0.15, double=0.0, sub=0.0, saturate=0.0, scale=1.0):
    """Une voix (grognement, cri) : cordes vocales + souffle, conduit vocal, saturation."""
    n = sec(dur)
    f0 = as_array(f0, n)
    src, flow = glottal(f0, rng, jitter, shimmer, double)
    src = src / rms(src)
    if sub > 0:  # deuxième source à l'octave du dessous (fausses cordes vocales : grognement)
        low, _ = glottal(f0 * 0.5, rng, jitter * 1.5, shimmer * 1.5)
        src = src + sub * low / rms(low)
    asp = highpass(noise(n, rng) * (0.35 + 0.65 * flow / (flow.max() + 1e-9)), 300)
    exc = src + breath * asp / rms(asp)
    out = formants(exc, vowel_a, vowel_b, shape, scale)
    if saturate > 0:
        out = drive(out, saturate)
    return unit(out)


def breath_sound(dur, kind, rng, muffled=False, level=1.0):
    """Respiration : in (inspire), out (expire, avec un grognement grave), gasp (inspiration
    raclée, énorme)."""
    n = sec(dur)
    t = axis(n)
    s = t / dur
    if kind == "out":
        air = formants(noise(n, rng), "h", "a", s, widen=1.2)
        growl = voice(dur, curve(n, [(0, 78), (dur, 64)]), "o", "a", s, rng, breath=1.2, jitter=0.08, shimmer=0.35, double=0.4, saturate=1.5)
        x = unit(air) + 0.45 * growl
        env = curve(n, [(0, 0), (dur * 0.12, 1), (dur * 0.5, 0.75), (dur, 0)])
    else:
        air = formants(noise(n, rng), "o", "h", s, scale=1.1, widen=0.9)
        x = unit(air) + 0.25 * unit(highpass(noise(n, rng), 2500))
        if kind == "gasp":  # raclement : impulsions irrégulières très graves (voix craquée)
            fry = voice(dur, curve(n, [(0, 34), (dur, 52)]), "h", "a", s, rng, breath=0.6, jitter=0.3, shimmer=0.6, double=0.5)
            x = unit(x) + 0.7 * fry
            env = curve(n, [(0, 0), (0.04, 1), (dur * 0.6, 0.85), (dur * 0.92, 0.5), (dur, 0)])
        else:
            env = curve(n, [(0, 0), (dur * 0.4, 1), (dur * 0.85, 0.85), (dur, 0)])
    x = unit(x) * env
    if muffled:  # derrière le masque : sourd, avec la résonance de la coque
        x = lowpass(x, 750) + 0.6 * signal.lfilter(*bp_coef(430, 4), x)
    return unit(x) * level


def muffle(x):
    return unit(lowpass(x, 700) + 0.7 * signal.lfilter(*bp_coef(430, 4), x))


# ------------------------------------------------------------------ mixage spatial


class Mix:
    """Pistes de la bande-son. Les bruits de la pièce (add) sont placés d'après la caméra de
    chaque image et passent dans l'écho de la pièce ; la musique (music) est au centre, avec
    une grande réverbération."""

    def __init__(self, data):
        self.n = sec(LENGTH)
        self.dry = np.zeros((self.n, 2))
        self.room = np.zeros((self.n, 2))
        self.music = np.zeros((self.n, 2))
        self.hall = np.zeros((self.n, 2))
        frames = data["images"]
        self.times = np.array([f["t"] for f in frames])
        self.vectors = {k: np.array([f[k] for f in frames], float) for k, v in frames[0].items() if isinstance(v, list)}
        self.values = {k: np.array([f[k] for f in frames], float) for k in ("lumiere", "alarmeNiveau")}
        spo2, last = [], 96.0
        for f in frames:  # plus de chiffre une fois débranché : on garde le dernier
            last = f.get("spo2", last)
            spo2.append(last)
        self.values["spo2"] = np.array(spo2, float)
        self.log = []  # (début, durée, crête, moyenne, ligne du script) : pour --apercu

    def at(self, key, times):
        a = self.vectors[key]
        return np.stack([np.interp(times, self.times, a[:, i]) for i in range(3)], 1)

    def value(self, key, times):
        return np.interp(times, self.times, self.values[key])

    def gains(self, source, times):
        """Gains gauche / droite d'une source vue de la caméra (panoramique à puissance
        constante, un peu moins fort de loin et derrière)."""
        cam = self.at("camera", times)
        pos = self.at(source, times)
        d = pos - cam
        dist = np.linalg.norm(d, axis=1) + 1e-6
        u = d / dist[:, None]
        pan = np.clip(np.sum(u * self.at("droite", times), 1), -1, 1) * WIDTH
        front = np.sum(u * self.at("regard", times), 1)
        g = 1 / (1 + np.maximum(dist - 4, 0) / 18) * (0.82 + 0.18 * np.clip(front + 1, 0, 1))
        th = (pan + 1) * np.pi / 4
        return g * np.cos(th), g * np.sin(th)

    def _span(self, x, t0):
        i0 = sec(t0)
        if i0 < 0:
            x, i0 = x[-i0:], 0
        return x[: max(0, self.n - i0)], i0

    def note(self, x, i0):
        loud = x[np.abs(x) > np.max(np.abs(x)) * 0.05] if np.any(x) else x
        self.log.append((i0 / SR, len(x) / SR, np.max(np.abs(x)) + 1e-12, rms(loud), sys._getframe(2).f_lineno))

    def add(self, mono, t0, source, gain=1.0, room=0.25):
        x, i0 = self._span(mono * gain, t0)
        if len(x) == 0:
            return
        gl, gr = self.gains(source, (i0 + np.arange(len(x))) / SR)
        stereo = np.stack([x * gl, x * gr], 1)
        self.note(np.max(np.abs(stereo), axis=1), i0)
        self.dry[i0 : i0 + len(x)] += stereo
        self.room[i0 : i0 + len(x)] += stereo * room

    def add_music(self, sound, t0, gain=1.0, hall=0.3):
        stereo = sound if sound.ndim == 2 else np.stack([sound, sound], 1) * 0.707
        x, i0 = self._span(stereo * gain, t0)
        self.note(np.max(np.abs(x), axis=1), i0)
        self.music[i0 : i0 + len(x)] += x
        self.hall[i0 : i0 + len(x)] += x * hall


def impulse_response(rng, rt60, length, predelay, early, damping=0.6):
    """Réponse d'une pièce, stéréo : premières réflexions puis queue diffuse qui s'éteint
    (les aigus plus vite que les graves)."""
    n = sec(length)
    t = axis(n)
    ir = np.zeros((n, 2))
    for ch in range(2):
        z = rng.standard_normal(n)
        tail = (
            lowpass(z, 500) * np.exp(-6.91 * t / (rt60 * 1.15))
            + bandpass(z, 500, 3500) * np.exp(-6.91 * t / rt60)
            + highpass(z, 3500) * np.exp(-6.91 * t / (rt60 * damping))
        )
        tail *= np.clip(t / 0.03, 0, 1)
        shift = sec(predelay)
        ir[shift:, ch] = tail[: n - shift] * 0.6
        for delay, g in early:
            ir[sec(delay + rng.uniform(-0.002, 0.002)), ch] += g * rng.choice([-1, 1])
    return ir / np.sqrt(np.sum(ir**2) / 2)


def reverb(x, ir):
    return np.stack([signal.fftconvolve(x[:, ch], ir[:, ch])[: len(x)] for ch in range(2)], 1)


# ------------------------------------------------------------------ sons


def alarm_beep(k):
    """Bip de l'alarme rouge : deux notes qui alternent (ré, fa), son carré un peu filtré."""
    n = sec(0.23)
    f = 587.33 if k % 2 == 0 else 698.46
    x = lowpass(square(n, f), 4200) * ramp(n, 0.004, 0.02)
    return unit(x)


def monitor_beep(freq):
    n = sec(0.1)
    x = tone(n, freq) + 0.3 * tone(n, 2 * freq) + 0.12 * tone(n, 3 * freq)
    x = bandpass(x * ramp(n, 0.002, 0.018), 450, 5000) + 0.3 * signal.lfilter(*bp_coef(2600, 3), x)
    return unit(x)


def footstep(rng, weight=1.0):
    n = sec(0.45)
    t = axis(n)
    thud = drive(tone(n, 68 + 80 * np.exp(-t / 0.018)) * decay(n, 0.07, 0.002), 1.8)
    knock = modal(n, [(230, 0.035, 1), (410, 0.025, 0.6), (690, 0.02, 0.4), (1150, 0.012, 0.25)], rng)
    slap = bandpass(noise(n, rng), 300, 3000) * np.exp(-t / 0.03)
    flesh = highpass(noise(n, rng), 2000) * np.exp(-t / 0.008)
    grit = crackle(n, rng, 600, 2000, 9000) * np.exp(-t / 0.05)
    return unit(0.7 * thud * weight + 1.2 * unit(knock) + 1.6 * unit(slap) + 0.5 * unit(flesh) + 0.25 * unit(grit))


def thud(rng, f_hi=110, f_lo=45, tau=0.12, length=0.8):
    n = sec(length)
    t = axis(n)
    body = tone(n, f_lo + (f_hi - f_lo) * np.exp(-t / 0.03)) * decay(n, tau, 0.002)
    knock = lowpass(noise(n, rng), 1200) * np.exp(-t / 0.015)
    return unit(unit(body) + 0.5 * unit(knock))


def boom(rng, length=2.5):
    """Coup sourd de musique (le cœur du plan qui bascule)."""
    n = sec(length)
    t = axis(n)
    sub = tone(n, 36 + 70 * np.exp(-t / 0.05)) * decay(n, 0.7, 0.003)
    burst = lowpass(noise(n, rng), 1500) * np.exp(-t / 0.07)
    metal = modal(n, [(108, 0.6, 1), (163, 0.5, 0.7), (247, 0.4, 0.5), (391, 0.3, 0.3)], rng, 0.004)
    return drive(unit(sub) + 0.8 * unit(burst) + 0.9 * unit(metal), 2.5)


def glass_shatter(rng, length=1.2):
    """Cloche en verre qui éclate : craquement, gerbe, puis éclats qui retombent au sol."""
    n = sec(length)
    t = axis(n)
    out = highpass(noise(n, rng), 2000) * np.exp(-t / 0.004) * 1.2
    out += unit(modal(n, [(1150, 0.06, 1), (1730, 0.05, 0.7), (2480, 0.04, 0.5)], rng)) * 0.35
    out += highpass(noise(n, rng), 3000) * np.exp(-t / 0.05) * 0.5
    shard_n = sec(0.12)
    for i in range(70):
        start = rng.exponential(0.05) if i < 35 else rng.uniform(0.1, 0.75)
        amp = (1.0 if i < 35 else 0.55) * rng.uniform(0.3, 1) * np.exp(-start / 0.5)
        f = rng.uniform(2600, 9500)
        modes = [(f, rng.uniform(0.012, 0.05), 1), (f * 2.32, rng.uniform(0.008, 0.03), 0.5), (f * 4.25, 0.01, 0.25)]
        s = modal(shard_n, [(fr, tau, a) for fr, tau, a in modes if fr < 20000], rng)
        i0 = sec(start)
        end = min(n, i0 + shard_n)
        out[i0:end] += amp * s[: end - i0]
    return unit(out)


def metal_crash(rng, size=1.0, length=1.6):
    """Chariot métallique qui heurte le carrelage."""
    n = sec(length)
    t = axis(n)
    freqs = [143, 287, 466, 731, 1052, 1490, 2210, 3100, 4520]
    taus = [0.9, 0.7, 0.55, 0.45, 0.35, 0.3, 0.22, 0.15, 0.1]
    modes = [(f * rng.uniform(0.97, 1.03) / size**0.3, tau * size, rng.uniform(0.5, 1) * (0.5 + 0.12 * i)) for i, (f, tau) in enumerate(zip(freqs, taus))]
    ring = modal(n, modes, rng, 0.0008)
    hit = bandpass(noise(n, rng), 500, 8000) * np.exp(-t / 0.03)
    floor = thud(rng, 120, 50, 0.1, length)
    rattle = crackle(n, rng, 260, 1500, 7000) * np.exp(-t / 0.25)
    return unit(1.0 * unit(ring) + 1.1 * unit(hit) + 0.5 * floor + 0.5 * unit(rattle))


def pole_clang(rng):
    """Pied de perfusion (tube creux) qui tombe contre le lit."""
    n = sec(1.6)
    t = axis(n)
    ratios = [1, 2.76, 5.40, 8.93, 13.34]
    taus = [1.1, 0.7, 0.45, 0.3, 0.2]
    ring = modal(n, [(523 * r, tau, 1 / (1 + i * 0.6)) for i, (r, tau) in enumerate(zip(ratios, taus))], rng)
    hit = highpass(noise(n, rng), 1500) * np.exp(-t / 0.008)
    return unit(unit(ring) + 0.6 * unit(hit) + 0.4 * thud(rng, 150, 70, 0.06, 1.6))


def whoosh(rng, dur, f_from, f_to, q=1.2, env=None):
    n = sec(dur)
    x = sweep_bandpass(noise(n, rng), np.geomspace(f_from, f_to, n), q)
    return unit(x) * (curve(n, env) if env else np.hanning(n))


def squeak(rng, dur, f_from, f_to):
    """Roulette ou caoutchouc qui couine."""
    n = sec(dur)
    f = np.linspace(f_from, f_to, n) * (1 + 0.02 * np.sin(2 * np.pi * 23 * axis(n)))
    x = tone(n, f) + 0.4 * tone(n, 2 * f) + 0.3 * bandpass(noise(n, rng), f_from, f_to * 1.5)
    return unit(x * np.hanning(n) ** 0.5)


# ------------------------------------------------------------------ la bande-son


def build(data):
    m = data["moments"]
    mix = Mix(data)
    black = m["Noir"]

    # --- l'ambiance de la pièce : souffle grave, bourdonnement électrique ------------------
    rng = rng_for("piece")
    n = mix.n
    t = axis(n)
    tone_room = np.stack([lowpass(brown(n, rng), 320), lowpass(brown(n, rng), 320)], 1) * 0.08
    tone_room += highpass(rng.standard_normal((n, 2)), 4000) * 0.0025
    hum = sum(a * np.sin(2 * np.pi * f * t) for f, a in ((100, 1), (200, 0.5), (300, 0.3), (400, 0.15), (500, 0.08)))
    tone_room += (hum * 0.0035)[:, None]
    tone_room *= curve(n, [(0, 0), (1.6, 1), (LENGTH, 1)])[:, None]
    mix.dry += tone_room

    # La lampe de cinéma grésille quand elle faiblit (son niveau vient de la chronologie).
    rng = rng_for("lampe")
    n = sec(black)
    level = 1 - mix.value("lumiere", axis(n))
    buzz = lowpass(square(n, 100, 15), 3500) + 0.6 * bandpass(noise(n, rng), 2000, 7000)
    arcs = np.zeros(n)
    key = mix.values["lumiere"]
    for i in np.nonzero(np.abs(np.diff(key)) > 0.3)[0]:
        burst = highpass(noise(sec(0.03), rng), 1500) * decay(sec(0.03), 0.006)
        i0 = sec(mix.times[i + 1])
        arcs[i0 : i0 + len(burst)] += burst[: max(0, n - i0)]
    mix.add(unit(buzz) * lowpass(level, 200) * 0.05 + unit(arcs) * 0.08, 0, "lampe", room=0.2)

    # --- le respirateur ---------------------------------------------------------------------
    rng = rng_for("respirateur")
    stop = m["ChariotChoc"]
    n = sec(stop + 1.8)
    t = axis(n)
    tt = np.minimum(t, stop)
    c = 0.5 - 0.5 * np.cos(2 * np.pi * tt / 3.2)
    v = np.where(t < stop, np.sin(2 * np.pi * tt / 3.2), 0)
    push, pull = np.clip(v, 0, None), np.clip(-v, 0, None)
    air = unit(sweep_bandpass(noise(n, rng), 450 + 1100 * c, 1.2)) * push**1.3
    air += unit(sweep_bandpass(noise(n, rng), 300 + 500 * (1 - c), 1.0)) * pull**1.5 * 0.5
    motor_f = np.where(t < stop, 118, 22 + 96 * np.exp(-(t - stop) / 0.45))
    motor = lowpass(saw(n, motor_f, 10), 700) * np.where(t < stop, 1 + 0.35 * np.abs(v), np.exp(-(t - stop) / 0.5))
    vent = 0.55 * air + 0.12 * unit(motor)
    for k in range(int(stop / 1.6) + 1):
        tk = k * 1.6
        click_n = sec(0.08)
        bright = 1.15 if k % 2 else 0.9  # soupape du haut, puis du bas
        click = modal(click_n, [(1800 * bright, 0.006, 1), (2950 * bright, 0.004, 0.7), (4400 * bright, 0.003, 0.5), (240, 0.02, 0.6)], rng)
        i0 = sec(tk)
        vent[i0 : i0 + click_n] += 0.25 * unit(click)[: max(0, n - i0)]
    # Masque arraché : le circuit fuit (sifflement), puis le chariot tombe et tout s'arrête.
    rip = m["MasqueArrache"]
    leak = highpass(noise(n, rng), 1800) * (1 + 0.35 * smooth_noise(n, rng, 12))
    leak_env = np.clip((t - rip) / 0.03, 0, 1) * np.where(t < stop, 1, np.exp(-(t - stop) / 0.25) * (smooth_noise(n, rng, 25) > -0.3))
    vent += 0.3 * unit(leak) * leak_env
    # Son alarme à lui : bips aigus au rythme de son voyant rouge (4 par seconde).
    k0 = int(np.ceil(rip * 4))
    for k in range(k0, int(stop * 4) + 1):
        if k / 4 < stop:
            chirp = unit(tone(sec(0.11), 2600) + 0.3 * tone(sec(0.11), 5200)) * ramp(sec(0.11), 0.003, 0.02)
            i0 = sec(k / 4)
            vent[i0 : i0 + len(chirp)] += 0.12 * chirp
    pop = bandpass(noise(sec(0.06), rng), 200, 3000) * decay(sec(0.06), 0.012)
    vent[sec(stop + 0.02) : sec(stop + 0.02) + len(pop)] += 0.3 * unit(pop)
    mix.add(vent, 0, "chariot", gain=0.26, room=0.2)

    # --- le moniteur : un bip par battement (plus grave quand l'oxygène baisse), puis la ligne plate
    for tb in data["bips"]:
        spo2 = float(mix.value("spo2", np.array([tb]))[0])
        mix.add(monitor_beep(950 * 2 ** ((spo2 - 96) * 0.55 / 12)), tb, "moniteur", gain=0.08, room=0.22)
    cut = m["Debranche"]
    n = sec(black - cut + 0.05)
    flat = tone(n, 960) + 0.2 * tone(n, 1920) + 0.08 * tone(n, 2880)
    mix.add(unit(flat) * ramp(n, 0.012, 0.01), cut, "moniteur", gain=0.065, room=0.2)

    # --- l'alarme rouge de la pièce (même son que la boucle jouée après) --------------------
    k = 0
    while rip + k * 0.5 + 0.02 < black:
        mix.add(alarm_beep(k), rip + k * 0.5 + 0.02, "alarme", gain=0.12, room=0.3)
        k += 1

    # --- son cœur (musique) : de plus en plus fort, puis il s'efface quand il se lève -------
    rng = rng_for("coeur")
    beats = [b for b in data["bips"] if b > 4.5]
    nxt = data["bips"][-1] + 60 / 142
    while nxt < 12.3:
        beats.append(nxt)
        nxt += 60 / 142
    strength = lambda x: float(np.interp(x, [4.5, 5.3, 7.45, 7.5, 10.6, 12.3], [0, 0.35, 1.0, 0.7, 0.7, 0]))
    for tb in beats:
        n = sec(0.45)
        tl = axis(n)
        lub = tone(n, 48 + 30 * np.exp(-tl / 0.03)) * decay(n, 0.07, 0.004)
        dub = np.roll(tone(n, 58 + 30 * np.exp(-tl / 0.025)) * decay(n, 0.06, 0.004), sec(0.14)) * 0.7
        dub[: sec(0.14)] = 0
        beat = lowpass(drive(lub + dub, 2.5), 260)
        mix.add_music(unit(beat), tb + 0.03, gain=0.22 * strength(tb), hall=0.12)

    # --- musique : nappe grave, souffle, piqûre quand l'œil s'allume, montée, coups ---------
    rng = rng_for("musique")
    n = sec(black)
    t = axis(n)
    drone = np.zeros((n, 2))
    for f, a in ((55.0, 1), (58.27, 0.8), (82.41, 0.6), (110.0, 0.3)):
        for ch, detune in enumerate((0.998, 1.002)):
            drone[:, ch] += a * saw(n, f * detune * (1 + 0.002 * np.sin(2 * np.pi * 0.1 * t + rng.uniform(0, 6))), 30, rng.uniform(0, 6))
    cutoff = curve(n, [(0, 250), (7, 420), (12.25, 600), (black, 1500)])
    drone = np.stack([sweep_lowpass(drone[:, ch], cutoff) for ch in range(2)], 1)
    env = curve(n, [(0, 0), (3, 0.5), (4.2, 0.55), (7.45, 0.8), (7.5, 0.6), (12.25, 0.6), (black - 0.02, 1.5), (black, 0)])
    mix.add_music(drone / np.max(np.abs(drone)) * env[:, None], 0, gain=0.05, hall=0.3)

    air = np.stack([bandpass(pink(n, rng), 1500, 5000), bandpass(pink(n, rng), 1500, 5000)], 1)
    air *= (1 + 0.5 * smooth_noise(n, rng, 0.4))[:, None] * curve(n, [(0, 0), (2, 1), (7.4, 1), (7.5, 0)])[:, None]
    mix.add_music(unit(air), 0, gain=0.015, hall=0.5)

    eye = m["Oeil"]
    n = sec(0.7)
    swell = (highpass(noise(n, rng), 800) * np.exp(-axis(n) / 0.22))[::-1]
    mix.add_music(unit(swell), eye + 0.02 - 0.7, gain=0.06, hall=0.4)
    n = sec(3.5)
    tl = axis(n)
    ting = sum(tone(n, f * (1 + 0.003 * np.sin(2 * np.pi * 5 * tl))) * a for f, a in ((1318.5, 1), (1396.9, 0.8), (1864.7, 0.5), (2637.0, 0.3)))
    ting *= np.minimum(tl / 0.04, 1) * np.exp(-tl / 1.2)
    mix.add_music(unit(ting), eye, gain=0.04, hall=0.6)
    mix.add_music(thud(rng, 70, 35, 0.25, 1.2), eye, gain=0.12, hall=0.3)

    start, end = eye + 0.1, m["Sangles"] - 0.03
    n = sec(end - start)
    tl = axis(n)
    s = tl / (end - start)
    riser = np.zeros((n, 2))
    for i, f in enumerate((659.26, 698.46, 987.77, 329.63, 349.23)):
        glide = f * 2 ** (3 * s**2 / 12) * (1 + 0.003 * np.sin(2 * np.pi * 5.5 * tl + i))
        voice_ = lowpass(saw(n, glide, 20, rng.uniform(0, 6)), 3500)
        riser[:, i % 2] += voice_
        riser[:, (i + 1) % 2] += 0.5 * voice_
    riser *= (1 + 0.35 * np.sin(2 * np.pi * np.cumsum(7 + 6 * s) / SR))[:, None]
    riser += 0.1 * bandpass(rng.standard_normal((n, 2)), 2000, 6000)
    riser *= (10 ** ((-36 + 33 * s**1.6) / 20) * ramp(n, 0.01, 0.015))[:, None]
    mix.add_music(riser / np.max(np.abs(riser)), start, gain=0.16, hall=0.35)

    mix.add_music(boom(rng), m["Sangles"], gain=0.4, hall=0.35)
    mix.add_music(boom(rng, 1.8), m["ChariotChoc"], gain=0.22, hall=0.3)

    # Montée finale : cuivres graves qui s'ouvrent, écrasés pendant le cri, cymbale à l'envers.
    start = 12.25
    n = sec(black - start)
    tl = axis(n)
    brass = np.zeros((n, 2))
    for f in (36.71, 55.0, 73.42, 87.31, 110.0):
        for j, d in enumerate((0.994, 1.0, 1.006)):
            brass[:, (j + int(f)) % 2] += saw(n, f * d, 40, rng.uniform(0, 6))
    open_ = curve(n, [(0, 150), (black - start, 1100)])
    brass = np.stack([sweep_lowpass(brass[:, ch], open_, 1.1) for ch in range(2)], 1)
    duck = curve(n, [(0, 1), (m["Cri"] - start, 1), (m["Cri"] - start + 0.08, 0.45), (m["CriFin"] - start, 0.45), (m["CriFin"] - start + 0.15, 1), (black - start, 1)])
    swell_env = np.exp(np.linspace(np.log(0.03), 0, n)) * duck * ramp(n, 0.5, 0.01)
    mix.add_music(brass / np.max(np.abs(brass)) * swell_env[:, None], start, gain=0.22, hall=0.35)
    n = sec(1.05)
    cym = highpass(noise(n, rng), 3000) + 0.3 * bandpass(noise(n, rng), 6000, 12000)
    cym = (cym * np.exp(-axis(n) / 0.35))[::-1]
    mix.add_music(unit(cym), black - 0.02 - 1.05, gain=0.12, hall=0.3)

    # Le noir : un énorme coup de cuivres et une chute de basses, puis la traîne.
    n = sec(3.5)
    tl = axis(n)
    braam = np.zeros((n, 2))
    for f in (36.71, 55.0, 73.42, 87.31):
        for j, d in enumerate((0.994, 1.0, 1.006)):
            braam[:, j % 2] += saw(n, f * d, 40, rng.uniform(0, 6))
    braam = np.stack([sweep_lowpass(braam[:, ch], 250 + 2200 * np.exp(-tl / 0.5), 1.2) for ch in range(2)], 1)
    braam = np.tanh(2.2 * braam / np.max(np.abs(braam))) * (np.minimum(tl / 0.012, 1) * np.exp(-tl / 0.8))[:, None]
    sub = tone(n, 30 + 60 * np.exp(-tl / 0.25)) * decay(n, 1.2, 0.005)
    hit = bandpass(noise(n, rng), 150, 4000) * np.exp(-tl / 0.06)
    final = braam / np.max(np.abs(braam)) + (0.9 * sub + 0.45 * unit(hit))[:, None] * 0.707
    mix.add_music(final / np.max(np.abs(final)), black, gain=0.65, hall=0.3)
    n = sec(LENGTH - black)
    tl = axis(n)
    rumble = lowpass(brown(n, rng), 90) * np.exp(-tl / 1.2) * np.minimum(tl / 0.05, 1)
    mix.add_music(unit(rumble), black, gain=0.12, hall=0.2)
    ring = tone(n, 5200) * np.minimum(tl / 0.3, 1) * np.exp(-tl / 0.9)
    mix.add_music(ring, black + 0.08, gain=0.016, hall=0.0)

    # --- Moui : souffle derrière le masque, grognements, cri, charge -------------------------
    rng = rng_for("voix")
    for t0, dur, kind, lvl in ((5.45, 0.55, "in", 0.35), (6.05, 0.5, "out", 0.35), (6.62, 0.33, "in", 0.45), (6.98, 0.3, "out", 0.5), (7.3, 0.18, "in", 0.6)):
        mix.add(breath_sound(dur, kind, rng, muffled=True, level=lvl), t0, "tete", gain=0.32, room=0.15)
    n = sec(0.9)
    strain = voice(0.9, curve(n, [(0, 70), (0.3, 96), (0.9, 80)]), "o", "u", None, rng, breath=0.6, jitter=0.06, shimmer=0.3, double=0.35, sub=0.5, saturate=2.5)
    mix.add(muffle(strain) * curve(n, [(0, 0), (0.05, 1), (0.7, 0.8), (0.9, 0)]), 7.52, "tete", gain=0.2, room=0.2)
    mix.add(breath_sound(0.55, "gasp", rng, level=1), m["MasqueLache"] + 0.02, "tete", gain=0.5, room=0.35)
    for t0, dur, kind, lvl in ((9.4, 0.5, "out", 0.7), (9.95, 0.38, "in", 0.6), (10.36, 0.18, "out", 0.5), (11.05, 0.55, "out", 0.7), (11.68, 0.4, "in", 0.6), (12.5, 0.18, "out", 0.5)):
        mix.add(breath_sound(dur, kind, rng, level=lvl), t0, "tete", gain=0.36, room=0.3)
    n = sec(0.32)
    effort = voice(0.32, curve(n, [(0, 95), (0.32, 112)]), "u", "e", np.linspace(0, 1, n), rng, breath=0.5, jitter=0.05, shimmer=0.25, double=0.3, saturate=2.5)
    mix.add(effort * curve(n, [(0, 0), (0.04, 1), (0.25, 0.8), (0.32, 0)]), 10.55, "tete", gain=0.24, room=0.3)
    n = sec(0.4)
    stand = voice(0.4, curve(n, [(0, 80), (0.4, 70)]), "o", "a", np.linspace(0, 1, n), rng, breath=0.7, jitter=0.06, shimmer=0.3, double=0.4, sub=0.4, saturate=2.5)
    mix.add(stand * curve(n, [(0, 0), (0.05, 1), (0.4, 0)]), 12.15, "tete", gain=0.24, room=0.3)
    # Grande inspiration avant le cri (coupée net : il bloque son souffle), puis le cri.
    roar_at = m["Cri"]
    mix.add(breath_sound(roar_at - 0.05 - 12.85, "gasp", rng, level=1), 12.85, "tete", gain=0.45, room=0.35)
    mix.add(roar(rng, m["CriFin"] - roar_at), roar_at, "tete", gain=1.0, room=0.5)
    n = sec(black - m["Elan"] + 0.05)
    charge = voice(n / SR, curve(n, [(0, 62), (0.6, 96)]), "a", "a", None, rng, breath=1.0, jitter=0.07, shimmer=0.3, double=0.5, sub=0.9, saturate=4)
    mix.add(charge * curve(n, [(0, 0), (0.1, 0.45), (n / SR, 1)]), m["Elan"] + 0.03, "tete", gain=0.4, room=0.4)

    # --- les sangles cèdent, le lit cogne et grince -----------------------------------------
    rng = rng_for("lit")
    straps = m["Sangles"]
    for dt, lvl in ((0.0, 1.0), (0.045, 0.8)):
        n = sec(0.5)
        tl = axis(n)
        crack = highpass(noise(n, rng), 900) * np.exp(-tl / 0.0025)
        thwack = bandpass(noise(n, rng), 500, 2600) * np.exp(-tl / 0.03)
        buckle = modal(n, [(3150, 0.09, 0.5), (4720, 0.07, 0.4), (6230, 0.05, 0.3), (2210, 0.12, 0.25)], rng, 0.004)
        whip = whoosh(rng, 0.5, 3000, 700, 1.5, [(0, 0), (0.01, 0.6), (0.15, 0), (0.5, 0)])
        snap = unit(unit(crack) + 0.8 * unit(thwack) + 0.15 * unit(buckle) + 0.3 * whip)
        mix.add(snap, straps + dt, "poitrine", gain=0.65 * lvl, room=0.3)
    n = sec(1.2)
    bed_modes = [(182, 0.35, 1), (413, 0.3, 0.7), (688, 0.25, 0.5), (1131, 0.2, 0.4), (1717, 0.15, 0.3), (2480, 0.1, 0.2)]
    clank = unit(modal(n, [(f * rng.uniform(0.97, 1.03), tau, a) for f, tau, a in bed_modes], rng, 0.002) + thud(rng, 100, 50, 0.08, 1.2))
    mix.add(clank, straps + 0.02, "poitrine", gain=0.3, room=0.35)
    mix.add(whoosh(rng, 0.4, 300, 1500, 0.8), straps - 0.05, "poitrine", gain=0.12, room=0.2)
    for t0, dur, r0, r1, bodies, lvl in (
        (7.6, 0.25, 420, 300, (2100, 3150, 4300), 0.5),  # ressorts du matelas
        (7.82, 0.3, 380, 260, (1900, 2900, 4100), 0.4),
        (11.15, 0.35, 300, 420, (2050, 3050, 4250), 0.35),
        (11.55, 0.45, 60, 110, (520, 980, 1650), 0.45),  # cadre qui grince sous son poids
        (11.85, 0.3, 380, 300, (2000, 3000, 4200), 0.35),
        (12.2, 0.55, 45, 90, (430, 820, 1400), 0.55),
        (12.55, 0.3, 450, 250, (2150, 3200, 4400), 0.45),  # le matelas se relâche
    ):
        n = sec(dur)
        mix.add(unit(friction(n, rng, r0, r1, bodies)) * np.hanning(n) ** 0.6, t0, "poitrine", gain=0.3 * lvl, room=0.3)
    n = sec(1.4)
    rustle = bandpass(noise(n, rng), 1500, 6000) * np.clip(1 + smooth_noise(n, rng, 5), 0, None) * ramp(n, 0.15, 0.3)
    mix.add(unit(rustle), 11.0, "poitrine", gain=0.035, room=0.2)

    # --- le masque : caoutchouc qui s'étire, arraché d'un coup, tuyau qui fouette, chute ----
    rng = rng_for("masque")
    n = sec(0.22)
    stretch = unit(friction(n, rng, 260, 820, (900, 1700, 2600), q=8, rough=0.3)) * np.hanning(n) ** 0.5
    mix.add(squeak(rng, 0.12, 700, 900) * 0.5, m["MasqueTenu"], "masque", gain=0.08, room=0.2)
    mix.add(stretch, rip, "masque", gain=0.16, room=0.25)
    n = sec(0.2)
    tl = axis(n)
    pop = tone(n, 110 + 310 * np.exp(-tl / 0.012)) * decay(n, 0.04, 0.001) + 0.5 * lowpass(noise(n, rng), 2500) * np.exp(-tl / 0.015)
    mix.add(unit(pop), m["MasqueLache"], "masque", gain=0.3, room=0.3)
    mix.add(whoosh(rng, 0.25, 1500, 500, 1.5), m["MasqueLache"], "masque", gain=0.12, room=0.2)
    n = sec(0.2)
    plastic = [(950, 0.03, 1), (1630, 0.025, 0.7), (2740, 0.02, 0.5), (3900, 0.015, 0.3)]
    for t0, lvl in ((9.25, 1.0), (9.35, 0.5), (9.41, 0.25)):
        mix.add(unit(modal(n, plastic, rng)), t0, "masque", gain=0.1 * lvl, room=0.3)

    # --- le chariot bascule, s'écrase, la cloche éclate --------------------------------------
    rng = rng_for("chariot")
    tip = m["ChariotBascule"]
    mix.add(squeak(rng, 0.22, 1700, 2300), tip + 0.01, "chariot", gain=0.08, room=0.25)
    span = stop - tip
    n = sec(span)
    clicks = np.zeros(n)  # ce qui est posé dessus s'entrechoque, de plus en plus
    for _ in range(26):
        when = span * np.sqrt(rng.random())  # de plus en plus serrés
        f = rng.uniform(900, 5000)
        click = modal(sec(0.05), [(f, rng.uniform(0.004, 0.02), 1), (f * 1.7, 0.006, 0.4)], rng)
        i0 = sec(when)
        end = min(n, i0 + len(click))
        clicks[i0:end] += click[: end - i0] * (0.3 + 0.7 * when / span)
    mix.add(unit(clicks), tip, "chariot", gain=0.07, room=0.25)
    n = sec(0.5)
    glass_modes = [(2210, 0.3, 1), (5120, 0.15, 0.5), (8310, 0.08, 0.3)]
    for t0, lvl in ((8.95, 0.6), (9.2, 1.0)):
        mix.add(unit(modal(n, glass_modes, rng)), t0, "chariot", gain=0.05 * lvl, room=0.35)
    mix.add(metal_crash(rng), stop, "chariot", gain=0.55, room=0.38)
    mix.add(glass_shatter(rng), stop + 0.01, "chariot", gain=0.36, room=0.35)
    mix.add(metal_crash(rng, 0.7, 1.0), stop + 0.21, "chariot", gain=0.2, room=0.35)
    n = sec(0.8)
    tail = crackle(n, rng, 120, 1500, 7000) * np.exp(-axis(n) / 0.25)
    mix.add(unit(tail), stop + 0.3, "chariot", gain=0.08, room=0.3)

    # --- électrodes décollées, perfusion arrachée, pied de perfusion qui tombe ---------------
    rng = rng_for("fils")
    n = sec(0.5)
    rub = bandpass(noise(n, rng), 800, 3000) * np.hanning(n)
    mix.add(unit(rub), 10.0, "poitrine", gain=0.04, room=0.15)
    grab = m["ElectrodesTenues"]
    for dt in (-0.03, 0.03, 0.08):
        n = sec(0.07)
        peel = crackle(n, rng, 1500, 1500, 7000) * np.hanning(n)
        mix.add(unit(peel), grab + dt, "poitrine", gain=0.14, room=0.2)
    n = sec(0.15)
    twang = modal(n, [(420, 0.08, 1), (1260, 0.04, 0.4)], rng) + highpass(noise(n, rng), 2000) * np.exp(-axis(n) / 0.003)
    mix.add(unit(twang), m["Debranche"], "moniteur", gain=0.1, room=0.2)
    n = sec(0.06)
    for t0 in (11.18, 11.23, 11.27):
        tick = modal(n, [(2100 * rng.uniform(0.9, 1.1), 0.01, 1), (3300, 0.008, 0.5)], rng)
        mix.add(unit(tick), t0, "pieds", gain=0.05, room=0.25)
    tear = m["PerfusionArrachee"]
    n = sec(0.14)
    tape = crackle(n, rng, 900, 700, 5000) * ramp(n, 0.01, 0.05)
    mix.add(unit(tape), tear - 0.03, "poitrine", gain=0.14, room=0.2)
    n = sec(0.03)
    mix.add(unit(highpass(noise(n, rng), 2000) * decay(n, 0.004)), tear + 0.01, "poitrine", gain=0.08, room=0.2)
    pole_tip, pole_hit = m["PiedBascule"], m["PiedChoc"]
    n = sec(pole_hit - pole_tip)
    roll = bandpass(brown(n, rng), 150, 600) * (1 + 0.6 * smooth_noise(n, rng, 18)) * ramp(n, 0.05, 0.02)
    mix.add(unit(roll), pole_tip, "perfusion", gain=0.06, room=0.25)
    mix.add(pole_clang(rng), pole_hit, "perfusion", gain=0.3, room=0.38)
    mix.add(pole_clang(rng), pole_hit + 0.13, "perfusion", gain=0.08, room=0.35)
    n = sec(0.35)
    slosh = lowpass(noise(n, rng), 600) * (1 + np.sin(2 * np.pi * 14 * axis(n))) * ramp(n, 0.02, 0.2)
    mix.add(unit(slosh), pole_hit + 0.02, "perfusion", gain=0.05, room=0.2)

    # --- ses pas : il descend du lit, pivote, plante son pied ; l'élan et le choc ------------
    rng = rng_for("pas")
    for step in data["pas"]:
        if step["t"] < 14:
            weight = min(1.4, 0.7 + step["chute"])
            mix.add(footstep(rng, weight), step["t"], "pieds", gain=0.28 * weight, room=0.3)
    n = sec(0.22)
    scuff = bandpass(noise(n, rng), 400, 3500) * curve(n, [(0, 0), (0.03, 1), (0.22, 0)])
    mix.add(unit(scuff), 13.0, "pieds", gain=0.07, room=0.25)
    for t0, w in ((14.47, 1.2), (14.7, 1.3)):
        mix.add(footstep(rng, w), t0, "pieds", gain=0.4, room=0.3)
    mix.add(footstep(rng, 1.6), 14.85, "pieds", gain=0.55, room=0.3)
    mix.add(thud(rng, 90, 38, 0.2, 1.0), 14.86, "poitrine", gain=0.35, room=0.3)
    mix.add(whoosh(rng, 0.45, 200, 4000, 0.7, [(0, 0), (0.4, 1), (0.45, 1)]), 14.52, "poitrine", gain=0.22, room=0.15)

    return mix


def roar(rng, hold):
    """Le cri : grosse voix grave éraillée (deux sources, l'une à l'octave du dessous),
    une couche aiguë qui hurle, la poitrine, et le tremblement de sa tête (9 Hz)."""
    dur = hold + 0.3
    n = sec(dur)
    t = axis(n)
    shiver = 1 + 0.05 * np.sin(2 * np.pi * 9.07 * t)
    f0 = curve(n, [(0, 70), (0.08, 98), (0.3, 112), (0.6, 108), (hold, 88), (dur, 62)]) * shiver
    shape = curve(n, [(0, 0), (0.25, 1), (hold, 1), (dur, 0.4)])
    body = voice(dur, f0, "o", "a", shape, rng, breath=0.8, jitter=0.07, shimmer=0.3, double=0.4, sub=0.7, saturate=3.0, scale=0.92)
    scream = voice(dur, f0 * 2.7, "e", "a", shape, rng, breath=1.2, jitter=0.05, shimmer=0.3, double=0.2, saturate=2.0, scale=1.25)
    chest = lowpass(body, 220)
    x = body + 0.6 * scream * curve(n, [(0, 0), (0.15, 1), (hold, 1), (dur, 0.2)]) + 0.7 * unit(chest)
    x += 0.5 * unit(bandpass(x, 1800, 4500))  # présence : la gorge qui racle
    x *= 1 + 0.25 * np.sin(2 * np.pi * 31 * t + 2 * smooth_noise(n, rng, 8))
    env = curve(n, [(0, 0), (0.035, 1.0), (0.1, 0.8), (0.3, 1.0), (hold, 0.9), (dur, 0)]) * (1 + 0.15 * np.sin(2 * np.pi * 9.07 * t))
    return drive(x * env, 1.8) * np.clip(env * 4, 0, 1)


def alarm_loop():
    """Boucle de 4 s : 8 bips (un par demi-seconde), un peu d'écho de la pièce replié dans la
    boucle (convolution circulaire : pas de couture au raccord)."""
    n = sec(LOOP)
    x = np.zeros(n)
    for k in range(8):
        b = alarm_beep(k)
        i0 = sec(k * 0.5 + 0.02)
        x[i0 : i0 + len(b)] += b
    ir = impulse_response(rng_for("echo-alarme"), 0.7, 1.0, 0.006, [(0.009, 0.4), (0.017, 0.3)])[:, 0]
    wet = np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(ir, n), n)
    out = x + 0.35 * wet * rms(x) / rms(wet)
    return out / np.max(np.abs(out)) * PEAK


# ------------------------------------------------------------------ les réveils mécaniques

CLOCK_RATE = 18  # coups de marteau par seconde (le boîtier tremble au même rythme, Shared/Reveil)
CLOCK_LOOP = 2.0  # durée de la boucle de sonnerie (36 coups : la boucle tombe juste)
BELL_RATIOS = [1, 2.32, 3.86, 5.45]  # partiels d'une petite cloche en dôme
BELLS = (1870, 2215)  # les deux cloches de laiton, pas tout à fait accordées


def bell(rng, n, f, tau=0.5, bent=1.0):
    """Une cloche du réveil frappée par le marteau. `bent` < 1 : cloche cabossée (plus grave,
    éteinte plus vite)."""
    modes = [(f * r * bent * rng.uniform(0.997, 1.003), tau * bent**6 / (1 + 0.9 * i), a) for i, (r, a) in enumerate(zip(BELL_RATIOS, (1, 0.6, 0.35, 0.2)))]
    return modal(n, modes, rng, 0.0003)


def tick(rng, n, f=3400, level=1.0):
    """Petit clic métallique (cliquet de la clé, marteau)."""
    t = axis(n)
    click = modal(n, [(f, 0.006, 1), (f * 1.53, 0.004, 0.6), (f * 2.31, 0.003, 0.3)], rng)
    return level * (unit(click) + 0.6 * highpass(noise(n, rng), 3000) * np.exp(-t / 0.001))


def place(out, x, t0, gain=1.0):
    i0 = sec(t0)
    end = min(len(out), i0 + len(x))
    out[i0:end] += gain * x[: end - i0]


def clock_ring():
    """Sonnerie : le marteau frappe tour à tour les deux cloches, 18 fois par seconde, et le
    boîtier vibre sur le meuble. Rendue avec sa traîne puis repliée sur la boucle : pas de
    couture au raccord."""
    rng = rng_for("reveil-sonnerie")
    n = sec(CLOCK_LOOP)
    strike_n = sec(1.2)
    t = axis(strike_n)
    buf = np.zeros(n + strike_n)
    count = int(round(CLOCK_LOOP * CLOCK_RATE))
    for k in range(count):
        t0 = k / CLOCK_RATE + rng.uniform(0, 0.003)
        f = BELLS[k % 2]
        hit = unit(bell(rng, strike_n, f)) * rng.uniform(0.75, 1.0)
        hit += unit(bell(rng, strike_n, BELLS[1 - k % 2], 0.3)) * rng.uniform(0.05, 0.15)  # l'autre cloche vibre aussi
        hit += 0.35 * tick(rng, strike_n, 5200)
        hit += 0.5 * unit(bandpass(noise(strike_n, rng), 250, 1400)) * np.exp(-t / 0.02)  # le boîtier
        place(buf, hit, t0)
    loop = buf[:n].copy()
    loop[:strike_n] += buf[n:]
    wobble = 1 + 0.08 * np.sin(2 * np.pi * axis(n) / CLOCK_LOOP)  # il danse sur le meuble
    loop = drive(loop * wobble, 1.6)
    return loop / np.max(np.abs(loop)) * PEAK


def clock_throw():
    """On remonte la clé (six crans) puis on le lance : souffle, les cloches qui frémissent."""
    rng = rng_for("reveil-lance")
    n = sec(0.75)
    out = np.zeros(n)
    for k in range(6):
        place(out, tick(rng, sec(0.05), rng.uniform(3100, 3700), 1 - 0.06 * k), 0.005 + k * 0.034)
    place(out, whoosh(rng, 0.45, 280, 1700, 1.0, [(0, 0), (0.12, 1), (0.45, 0)]), 0.2, 1.1)
    place(out, unit(bell(rng, sec(0.5), BELLS[0], 0.25)), 0.23, 0.12)
    return out / np.max(np.abs(out)) * PEAK


def clock_hit():
    """Il touche le sol : choc métallique, deux rebonds, le marteau qui tinte sur les cloches."""
    rng = rng_for("reveil-choc")
    n = sec(1.0)
    out = np.zeros(n)
    place(out, metal_crash(rng, 0.3, 1.0), 0)
    place(out, metal_crash(rng, 0.25, 0.8), 0.11, 0.4)
    place(out, metal_crash(rng, 0.22, 0.6), 0.19, 0.15)
    place(out, unit(bell(rng, sec(0.9), BELLS[0], 0.35)), 0.002, 0.35)
    place(out, unit(bell(rng, sec(0.7), BELLS[1], 0.25)), 0.035, 0.22)
    place(out, unit(bell(rng, sec(0.6), BELLS[0], 0.2)), 0.065, 0.15)
    return out / np.max(np.abs(out)) * PEAK


def clock_crush():
    """Moui l'écrase : le pied, la tôle qui se froisse, le verre du cadran, le ressort qui saute,
    les derniers coups de marteau sur des cloches cabossées, puis les pièces qui retombent."""
    rng = rng_for("reveil-ecrase")
    n = sec(2.2)
    t = axis(n)
    out = np.zeros(n)
    place(out, thud(rng, 90, 38, 0.18, 2.2), 0, 1.0)
    place(out, footstep(rng, 1.4), 0, 0.5)
    crunch = drive(metal_crash(rng, 0.45, 1.6), 3.0) + 0.6 * unit(crackle(sec(1.6), rng, 900, 1500, 9000)) * np.exp(-axis(sec(1.6)) / 0.12)
    place(out, unit(crunch), 0.01, 0.9)
    place(out, highpass(glass_shatter(rng, 0.9), 1500), 0.02, 0.4)
    sn = sec(1.2)
    ts = axis(sn)
    f = 210 * (1 + 0.6 * np.exp(-ts / 0.05)) * (1 + 0.04 * np.sin(2 * np.pi * 11 * ts))
    spring = (tone(sn, f) + 0.5 * tone(sn, 2.1 * f) + 0.3 * tone(sn, 3.3 * f)) * decay(sn, 0.35, 0.003)
    place(out, unit(bandpass(spring, 150, 3000)), 0.04, 0.45)
    for k, (t0, gain) in enumerate(((0.12, 0.6), (0.2, 0.45), (0.31, 0.34), (0.46, 0.24), (0.66, 0.16), (0.95, 0.1))):
        place(out, unit(bell(rng, sec(0.6), BELLS[k % 2], 0.25, 0.93)), t0, gain)
        place(out, tick(rng, sec(0.05), 4800), t0, 0.15 * gain)
    for _ in range(14):
        t0 = rng.uniform(0.25, 1.3)
        fp = rng.uniform(2500, 7000)
        ping = modal(sec(0.2), [(fp, rng.uniform(0.04, 0.12), 1), (fp * 2.7, 0.03, 0.4)], rng)
        place(out, unit(ping), t0, rng.uniform(0.05, 0.18) * np.exp(-(t0 - 0.25) / 0.6))
    out *= np.clip((2.2 - t) / 0.1, 0, 1)
    return out / np.max(np.abs(out)) * PEAK


CLOCK_SOUNDS = {
    "ReveilSonnerie": clock_ring,
    "ReveilLance": clock_throw,
    "ReveilChoc": clock_hit,
    "ReveilEcrase": clock_crush,
}


# ------------------------------------------------------------------ les sons du jeu


def fold(buf, n):
    """Replie la traîne d'un rendu plus long que la boucle sur son début : pas de couture."""
    out = buf[:n].copy()
    rest = buf[n:]
    while len(rest):
        k = min(n, len(rest))
        out[:k] += rest[:k]
        rest = rest[k:]
    return out


def loop_bed(n, make):
    """Fond continu qui boucle : make(m) rend m échantillons ; la fin est fondue dans le début
    (fondu à puissance constante d'une seconde)."""
    over = sec(1.0)
    x = make(n + over)
    out = x[:n].copy()
    a = np.linspace(0, np.pi / 2, over)
    out[:over] = x[:over] * np.sin(a) + x[n : n + over] * np.cos(a)
    return out


def normalized(x, peak=PEAK):
    return x / (np.max(np.abs(x)) + 1e-12) * peak


def moui_step():
    """Un pas de Moui (2,5 m, très lourd) : le sol qui encaisse, le pied, la poussière."""
    rng = rng_for("moui-pas")
    n = sec(0.75)
    t = axis(n)
    out = np.zeros(n)
    place(out, thud(rng, 100, 38, 0.17, 0.75), 0, 0.4)
    place(out, footstep(rng, 1.8), 0.005, 0.8)
    # Le plancher qui encaisse (médiums : on l'entend aussi sur un téléphone).
    knock = modal(n, [(190, 0.09, 1), (330, 0.07, 0.8), (520, 0.05, 0.6), (870, 0.03, 0.4), (1400, 0.02, 0.25)], rng)
    out += 0.9 * unit(knock)
    out += 0.5 * unit(bandpass(noise(n, rng), 250, 2500)) * np.exp(-t / 0.025)
    m = sec(0.3)
    place(out, unit(friction(m, rng, 140, 90, (380, 760, 1250), q=12, rough=0.3)) * np.hanning(m), 0.04, 0.15)
    out += 0.1 * unit(crackle(n, rng, 500, 1500, 7000)) * np.exp(-t / 0.06)
    return normalized(out)


def moui_breath():
    """Sa respiration rauque, en boucle de 6 s : deux inspirations raclées, deux expirations
    grognées, la gorge qui gargouille."""
    rng = rng_for("moui-souffle")
    n = sec(6.0)
    buf = np.zeros(n + sec(2))
    for t0, din, dout in ((0.0, 1.05, 1.5), (3.05, 1.0, 1.6)):
        place(buf, breath_sound(din, "in", rng, level=0.7), t0)
        out = breath_sound(dout, "out", rng)
        rattle = unit(bandpass(crackle(len(out), rng, 90, 200, 1800), 150, 1500)) * np.hanning(len(out))
        place(buf, unit(out + 0.25 * rattle), t0 + din + 0.12)
    return normalized(fold(lowpass(buf, 5500), n))


def moui_growl():
    """Il a entendu quelque chose : il renifle deux fois, puis grogne en montant (« hmm ? »)."""
    rng = rng_for("moui-grogne")
    n = sec(1.75)
    out = np.zeros(n)
    for t0 in (0.0, 0.17):
        m = sec(0.13)
        sniff = formants(noise(m, rng), "h", "u", np.linspace(0, 1, m), scale=1.2) * curve(m, [(0, 0), (0.03, 1), (0.13, 0)])
        place(out, unit(sniff), t0, 0.45)
    dur = 1.3
    m = sec(dur)
    f0 = curve(m, [(0, 60), (0.25, 82), (0.8, 92), (dur, 70)])
    shape = curve(m, [(0, 0), (0.5, 0.6), (dur, 1)])
    growl = voice(dur, f0, "u", "o", shape, rng, breath=0.9, jitter=0.08, shimmer=0.35, double=0.45, sub=0.8, saturate=3.0, scale=0.9)
    place(out, growl * curve(m, [(0, 0), (0.12, 0.8), (0.6, 1), (1.05, 0.8), (dur, 0)]), 0.4)
    return normalized(out)


def moui_scream():
    """Il t'a vu : son cri (même voix que dans la cinématique, plus court)."""
    return normalized(roar(rng_for("moui-cri"), 1.4))


def heartbeat():
    """Un battement de cœur, « boum-boum », sourd (on le sent plus qu'on ne l'entend)."""
    rng = rng_for("coeur")
    n = sec(0.7)
    out = np.zeros(n)
    for t0, f, gain in ((0.0, 52, 1.0), (0.2, 64, 0.7)):
        m = sec(0.35)
        t = axis(m)
        thump = drive(tone(m, f + 40 * np.exp(-t / 0.02)) * decay(m, 0.07, 0.004), 3.0)
        knock = bandpass(noise(m, rng), 100, 700) * np.exp(-t / 0.025)
        place(out, unit(unit(thump) + 0.9 * unit(knock)), t0, gain)
    return normalized(lowpass(out, 900))


def plank_creak():
    """Une vieille planche qui grince sous le pied, et tape contre la solive."""
    rng = rng_for("planche")
    n = sec(0.9)
    creak = unit(friction(n, rng, 190, 85, (430, 880, 1390, 2150), q=14, rough=0.35))
    out = creak * curve(n, [(0, 0), (0.05, 0.9), (0.3, 1), (0.65, 0.5), (0.9, 0)])
    out = out + 0.4 * thud(rng, 140, 70, 0.05, 0.9)
    return normalized(highpass(out, 80))


def glass_crunch():
    """Des éclats de verre écrasés sous la chaussure."""
    rng = rng_for("verre")
    n = sec(0.6)
    env = curve(n, [(0, 0), (0.01, 1), (0.12, 0.7), (0.35, 0.25), (0.6, 0)])
    out = unit(crackle(n, rng, 3500, 1800, 11000)) * env
    for _ in range(10):
        f = rng.uniform(3500, 9000)
        ping = modal(sec(0.15), [(f, rng.uniform(0.02, 0.06), 1), (f * 2.3, 0.02, 0.4)], rng)
        place(out, unit(ping), rng.uniform(0, 0.25), rng.uniform(0.1, 0.35))
    place(out, footstep(rng, 0.8), 0, 0.25)
    return normalized(out)


def cage_open():
    """La porte de la cage qu'on ouvre : le loquet, les gonds rouillés qui hurlent, les
    barreaux qui vibrent."""
    rng = rng_for("cage-ouvre")
    n = sec(1.6)
    t = axis(n)
    out = np.zeros(n)
    place(out, metal_crash(rng, 0.5, 0.6), 0, 0.35)
    m = sec(1.3)
    squeal = unit(friction(m, rng, 520, 360, (1150, 1730, 2600, 3900), q=30, rough=0.12))
    place(out, squeal * curve(m, [(0, 0), (0.08, 0.8), (0.5, 1), (1.0, 0.6), (1.3, 0)]), 0.12, 0.8)
    out += 0.25 * unit(crackle(n, rng, 200, 1200, 6000)) * np.exp(-t / 0.5)
    return normalized(out)


def cage_close():
    """La porte de la cage qui se referme : elle claque, les barreaux sonnent, le loquet."""
    rng = rng_for("cage-ferme")
    n = sec(1.4)
    out = np.zeros(n)
    m = sec(0.3)
    place(out, unit(friction(m, rng, 600, 700, (1300, 2400), q=25)) * np.hanning(m), 0, 0.3)
    place(out, metal_crash(rng, 1.1, 1.1), 0.25, 1.0)
    bars = modal(sec(1.1), [(410, 0.6, 1), (1130, 0.4, 0.6), (2210, 0.25, 0.4), (3650, 0.15, 0.25)], rng)
    place(out, unit(bars), 0.25, 0.5)
    place(out, tick(rng, sec(0.05), 2600), 0.33, 0.4)
    return normalized(out)


def tail(x, seconds=0.3):
    """Fondu de sortie (pas de clic à la fin du son)."""
    k = min(len(x), sec(seconds))
    x = x.copy()
    x[-k:] *= np.cos(np.linspace(0, np.pi / 2, k)) ** 2
    return x


def jingle_bells():
    """Le fil à grelots qu'on accroche : une gerbe de grelots qui s'agitent, le fil qui
    vibre, puis les grelots qui retombent et roulent par terre."""
    rng = rng_for("grelots")
    n = sec(2.6)
    out = np.zeros(n)
    m = sec(0.5)
    for i in range(90):
        if i < 60:
            t0 = rng.exponential(0.25)
        else:
            t0 = 1.0 + rng.uniform(0, 1.2)
        if t0 > 2.2:
            continue
        f = rng.uniform(2300, 4200)
        modes = [(f, 0.12, 1), (f * 1.52, 0.08, 0.6), (f * 2.41, 0.05, 0.35)]
        hit = modal(m, [(fr, tau, a) for fr, tau, a in modes if fr < 18000], rng, 0.0003)
        hit = unit(hit) + 0.3 * highpass(noise(m, rng), 4000) * np.exp(-axis(m) / 0.003)
        gain = rng.uniform(0.35, 1) * (np.exp(-t0 / 0.9) if i < 60 else 0.35 * np.exp(-(t0 - 1) / 0.6))
        place(out, hit, t0, gain)
    k = sec(0.9)
    wire = modal(k, [(180, 0.4, 1), (362, 0.3, 0.6), (545, 0.2, 0.4), (1210, 0.1, 0.3)], rng)
    place(out, unit(wire), 0, 0.35)
    return normalized(tail(out))


def door_slam():
    """Une porte en bois qu'on claque : le battant contre le chambranle, le pêne, la vitre
    du couloir qui tremble à peine."""
    rng = rng_for("porte-claque")
    n = sec(1.3)
    t = axis(n)
    out = np.zeros(n)
    place(out, thud(rng, 160, 70, 0.16, 1.2), 0, 1.0)
    wood = modal(n, [(196, 0.25, 1), (311, 0.18, 0.7), (467, 0.12, 0.5), (820, 0.06, 0.3)], rng)
    out += 0.6 * unit(wood)
    out += 0.5 * bandpass(noise(n, rng), 400, 4000) * np.exp(-t / 0.02)
    place(out, tick(rng, sec(0.06), 2900), 0.012, 0.45)
    out += 0.12 * unit(crackle(n, rng, 120, 1500, 6000)) * np.exp(-t / 0.3)
    return normalized(tail(out))


def door_bang():
    """Moui donne un coup d'épaule dans une porte fermée : choc sourd, le battant qui
    tremble dans ses gonds."""
    rng = rng_for("porte-cogne")
    n = sec(1.1)
    t = axis(n)
    out = np.zeros(n)
    place(out, thud(rng, 120, 48, 0.22, 1.1), 0, 1.2)
    wood = modal(n, [(150, 0.3, 1), (240, 0.2, 0.7), (390, 0.14, 0.5), (640, 0.08, 0.3)], rng)
    out += 0.7 * unit(wood)
    out += 0.35 * unit(crackle(n, rng, 400, 800, 5000)) * np.exp(-t / 0.12)
    out += 0.4 * lowpass(noise(n, rng), 900) * np.exp(-t / 0.04)
    return normalized(tail(drive(out, 1.6)))


def door_break():
    """La porte cède : le bois éclate, les gonds sautent, le battant tombe à plat."""
    rng = rng_for("porte-casse")
    n = sec(2.4)
    t = axis(n)
    out = np.zeros(n)
    place(out, thud(rng, 130, 45, 0.25, 1.2), 0, 1.2)
    splinter = unit(crackle(n, rng, 1800, 700, 9000)) * np.exp(-t / 0.18)
    out += 0.9 * splinter
    out += 0.6 * highpass(noise(n, rng), 1200) * np.exp(-t / 0.05)
    place(out, metal_crash(rng, 0.4, 0.8), 0.05, 0.35)  # les gonds
    place(out, thud(rng, 90, 40, 0.3, 1.2), 0.75, 1.1)  # le battant à plat
    place(out, 0.4 * unit(crackle(sec(0.8), rng, 300, 500, 4000)) * np.exp(-axis(sec(0.8)) / 0.2), 0.78, 1.0)
    return normalized(tail(drive(out, 1.4)))


def breaker_on():
    """On réarme le disjoncteur : la grosse manette claque, puis le courant revient
    (bourdonnement à 50 Hz qui monte, néons qui grésillent)."""
    rng = rng_for("disjoncteur")
    n = sec(2.2)
    t = axis(n)
    out = np.zeros(n)
    place(out, metal_crash(rng, 0.35, 0.7), 0, 0.8)
    place(out, tick(rng, sec(0.05), 1800), 0, 0.8)
    hum = sum(tone(n, 50 * k) / k for k in (1, 2, 3, 4, 6))
    swell = np.clip((t - 0.15) / 0.5, 0, 1) * np.exp(-np.maximum(t - 1.2, 0) / 0.5)
    out += 0.35 * unit(hum) * swell
    buzz = bandpass(noise(n, rng), 3000, 7000) * (0.5 + 0.5 * np.sign(np.sin(2 * np.pi * 100 * t)))
    out += 0.12 * unit(buzz) * swell
    return normalized(tail(out))


def power_cut():
    """Le courant saute : un claquement lointain, le bourdonnement qui s'effondre, puis le
    silence."""
    rng = rng_for("coupure")
    n = sec(2.4)
    t = axis(n)
    out = np.zeros(n)
    place(out, lowpass(metal_crash(rng, 0.6, 0.9), 2500), 0, 0.6)
    f = 50 * np.exp(-t / 0.6) + 8
    phase = 2 * np.pi * np.cumsum(f) / SR
    hum = sum(np.sin(k * phase) / k for k in (1, 2, 3, 5))
    out += 0.5 * unit(hum) * np.exp(-t / 0.7)
    out += 0.15 * unit(bandpass(noise(n, rng), 2000, 6000)) * np.exp(-t / 0.15)
    return normalized(tail(out))


AMBIENCE_LOOP = 32.0


def ambience():
    """Le fond sonore de l'internat, boucle stéréo de 32 s : le vent dehors (qui siffle par
    moments), un grondement sourd, le bâtiment qui craque, des tuyaux qui cognent au loin,
    une porte qui claque très loin."""
    rng = rng_for("ambiance-internat")
    n = sec(AMBIENCE_LOOP)

    def wind(m):
        base = bandpass(pink(m, rng), 120, 900)
        swell = 0.55 + 0.45 * np.clip(smooth_noise(m, rng, 0.15), -1.5, 1.5) / 1.5
        whistle = sweep_bandpass(noise(m, rng), 640 + 160 * smooth_noise(m, rng, 0.08), 25)
        return unit(base) * swell + 0.25 * unit(whistle) * np.clip(swell - 0.4, 0, 1)

    bed = np.stack([loop_bed(n, wind), loop_bed(n, wind)], 1) * 0.5
    bed += 0.35 * loop_bed(n, lambda m: lowpass(brown(m, rng), 80))[:, None]

    buf = np.zeros((n + sec(4), 2))

    def put(x, t0, pan, gain):
        i0 = sec(t0)
        a = (pan + 1) * np.pi / 4
        buf[i0 : i0 + len(x), 0] += x * gain * np.cos(a)
        buf[i0 : i0 + len(x), 1] += x * gain * np.sin(a)

    for t0 in sorted(rng.uniform(0, AMBIENCE_LOOP, 7)):
        m = sec(rng.uniform(0.6, 1.4))
        bodies = (rng.uniform(250, 400), rng.uniform(600, 900), rng.uniform(1100, 1600))
        creak = friction(m, rng, rng.uniform(120, 220), rng.uniform(50, 110), bodies, q=10, rough=0.4)
        put(lowpass(unit(creak) * np.hanning(m), 2500), t0, rng.uniform(-0.9, 0.9), rng.uniform(0.15, 0.35))
    for t0 in (5.3, 5.75, 6.1, 19.4, 19.7):
        knock = modal(sec(1.5), [(180, 0.4, 1), (430, 0.25, 0.6), (950, 0.12, 0.3)], rng)
        put(lowpass(unit(knock), 1500), t0, -0.5 if t0 < 10 else 0.6, 0.18)
    put(lowpass(thud(rng, 90, 40, 0.3, 2.0), 600), 26.0, 0.3, 0.25)
    events = fold(buf, n)
    ir = impulse_response(rng_for("echo-ambiance"), 2.2, 3.0, 0.02, [(0.02, 0.3), (0.035, 0.25)])
    wet = np.stack([np.fft.irfft(np.fft.rfft(events[:, ch]) * np.fft.rfft(ir[:, ch], n), n) for ch in range(2)], 1)
    out = bed + events + 0.5 * wet * rms(events) / rms(wet)
    return normalized(out)


# ------------------------------------------------------------ frissons, orage, pages


def page_rustle():
    """Une feuille qu'on ramasse ou qu'on tourne : le papier qui froisse, l'air qu'elle
    déplace."""
    rng = rng_for("page")
    n = sec(0.7)
    t = axis(n)
    out = np.zeros(n)
    env = curve(n, [(0, 0), (0.04, 1), (0.22, 0.7), (0.45, 0.25), (0.7, 0)])
    out += unit(bandpass(crackle(n, rng, 900, 1800, 9000), 1500, 9000)) * env
    out += 0.45 * unit(bandpass(noise(n, rng), 700, 4000)) * curve(n, [(0, 0), (0.15, 1), (0.5, 0.3), (0.7, 0)])
    out += 0.25 * unit(highpass(noise(n, rng), 5000)) * np.exp(-t / 0.03)
    return normalized(tail(out, 0.1))


def rumble(n, rng, cutoff, rate):
    """Grondement roulant (stéréo), audible aussi sur un petit haut-parleur : un fond très
    grave, un corps dans les bas-médiums et des craquements qui roulent, en bouffées lentes."""
    chans = []
    for _ in range(2):
        sub = unit(lowpass(brown(n, rng), 110, 4))
        body = unit(bandpass(pink(n, rng), 90, cutoff, 2))
        roll = unit(bandpass(crackle(n, rng, 160, 150, cutoff * 2.5), 120, cutoff * 2.5))
        rolls = 0.5 + 0.5 * np.clip(smooth_noise(n, rng, rate), -2, 2) / 2
        chans.append((0.35 * sub + body + 0.45 * roll) * rolls)
    return np.stack(chans, 1)


def thunder_near():
    """Coup de tonnerre juste au-dessus : le claquement sec, les déchirures, puis le
    grondement qui roule longtemps (stéréo)."""
    rng = rng_for("tonnerre")
    n = sec(7.0)
    t = axis(n)
    crack = highpass(noise(n, rng), 300) * np.exp(-t / 0.012)
    rips = bandpass(crackle(n, rng, 2500, 300, 5000), 250, 5000) * np.exp(-t / 0.35)
    head = unit(crack) + 0.7 * unit(rips) + 0.8 * unit(lowpass(noise(n, rng), 400)) * np.exp(-t / 0.15)
    roll = rumble(n, rng, 420, 1.6) * curve(n, [(0, 0), (0.08, 1), (1.5, 0.85), (4.5, 0.35), (7, 0)])[:, None]
    out = 0.55 * head[:, None] + unit(roll)
    return normalized(drive(out, 1.3))


def thunder_far():
    """Tonnerre au loin : seulement le grondement, étouffé, qui monte doucement."""
    rng = rng_for("tonnerre-loin")
    n = sec(6.0)
    roll = rumble(n, rng, 300, 1.1) * curve(n, [(0, 0), (0.6, 0.8), (1.6, 1), (3.5, 0.45), (6, 0)])[:, None]
    return normalized(lowpass(roll, 700))


RAIN_LOOP = 16.0


def rain():
    """La pluie battante sur les vitres et le toit, boucle stéréo de 16 s : le rideau de
    pluie, les gouttes sur les carreaux, une gouttière qui déborde."""
    rng = rng_for("pluie")
    n = sec(RAIN_LOOP)

    def sheet(m):
        hiss = bandpass(pink(m, rng), 500, 9000)
        swell = 0.8 + 0.2 * np.clip(smooth_noise(m, rng, 0.1), -2, 2) / 2
        drops = bandpass(crackle(m, rng, 700, 1500, 9000), 1200, 9000)
        return unit(hiss) * swell + 0.35 * unit(drops)

    bed = np.stack([loop_bed(n, sheet), loop_bed(n, sheet)], 1) * 0.5
    buf = np.zeros((n + sec(1), 2))
    for _ in range(70):
        t0 = rng.uniform(0, RAIN_LOOP)
        m = sec(0.08)
        f = rng.uniform(1800, 4200)
        tick_ = modal(m, [(f, 0.012, 1), (f * 1.7, 0.008, 0.4)], rng)
        i0 = sec(t0)
        side = rng.integers(0, 2)
        buf[i0 : i0 + m, side] += 0.12 * unit(tick_) * rng.uniform(0.3, 1)
    gutter = loop_bed(n, lambda m: bandpass(crackle(m, rng, 250, 300, 2500), 250, 2500))
    out = bed + fold(buf, n) + 0.18 * unit(gutter)[:, None] * np.array([0.3, 1.0])
    return normalized(lowpass(out, 9000))


def sting():
    """Le frisson : des cordes très aiguës qui frottent, une seconde mineure qui grince,
    et un souffle qui monte (Moui révélé par l'éclair, la silhouette qui disparaît)."""
    rng = rng_for("frisson")
    n = sec(2.6)
    t = axis(n)
    out = np.zeros(n)
    for f, gain in ((1760, 1.0), (1864.7, 0.8), (2637, 0.45), (880, 0.3)):
        vib = f * (1 + 0.006 * np.sin(2 * np.pi * 5.5 * t + rng.uniform(0, 6)))
        bow = saw(n, vib, partials=8) + 0.3 * bandpass(noise(n, rng), f * 0.9, min(f * 3, 18000))
        out += gain * unit(bandpass(bow, f * 0.8, min(f * 4, 18000)))
    env = curve(n, [(0, 0), (0.12, 1), (0.9, 0.55), (2.6, 0)])
    air = unit(bandpass(noise(n, rng), 3000, 7000)) * curve(n, [(0, 0), (0.5, 0.4), (2.6, 0)])
    return normalized(tail(out * env + 0.3 * air, 0.2))


PHONE_LOOP = 4.0


def phone_ring():
    """La sonnerie d'un vieux téléphone (boucle de 4 s) : le marteau qui frappe deux timbres
    25 fois par seconde pendant 1,6 s, puis le silence."""
    rng = rng_for("telephone")
    n = sec(PHONE_LOOP)
    buf = np.zeros(n + sec(1))
    m = sec(0.5)
    for k in range(int(1.6 * 25)):
        f = 1040 if k % 2 == 0 else 1310
        modes = [(f, 0.35, 1), (f * 2.02, 0.2, 0.5), (f * 2.76, 0.12, 0.35), (f * 5.4, 0.05, 0.15)]
        hit = modal(m, modes, rng, 0.0002) + 0.2 * highpass(noise(m, rng), 3000) * np.exp(-axis(m) / 0.002)
        place(buf, unit(hit), k / 25, 0.55 + 0.45 * rng.uniform())
    out = fold(buf, n)
    rattle = bandpass(noise(n, rng), 2000, 6000) * (axis(n) < 1.6) * 0.04
    return normalized(out + rattle)


def phone_pickup():
    """On décroche : le combiné claque en quittant sa fourche, le ressort tinte."""
    rng = rng_for("decroche")
    n = sec(0.6)
    out = np.zeros(n)
    place(out, tick(rng, sec(0.06), 2200), 0, 1.0)
    place(out, thud(rng, 260, 120, 0.04, 0.4), 0, 0.6)
    spring = modal(sec(0.4), [(2900, 0.08, 1), (4700, 0.05, 0.4)], rng)
    place(out, unit(spring), 0.03, 0.3)
    place(out, tick(rng, sec(0.04), 1500, 0.6), 0.18, 0.5)
    return normalized(tail(out, 0.1))


def phone_voice():
    """Au bout du fil : une ligne qui grésille, deux respirations lourdes collées au
    combiné, puis tout bas « Mmmoui... », et on raccroche."""
    rng = rng_for("telephone-voix")
    n = sec(6.0)
    out = np.zeros(n)
    hiss = 0.08 * unit(bandpass(noise(n, rng), 300, 3400))
    hum = 0.05 * unit(sum(tone(n, 50 * k) / k for k in (1, 3, 5)))
    out += (hiss + hum) * curve(n, [(0, 1), (5.2, 1), (5.25, 0), (6, 0)])
    for t0, din, dout in ((0.3, 0.9, 1.1), (2.4, 0.8, 0.9)):
        place(out, breath_sound(din, "in", rng, level=0.9), t0, 0.8)
        place(out, breath_sound(dout, "out", rng), t0 + din + 0.1, 0.9)
    dur = 1.3
    m = sec(dur)
    f0 = curve(m, [(0, 92), (0.4, 88), (dur, 70)])
    shape = curve(m, [(0, 0), (0.45, 0.1), (0.75, 1), (dur, 1)])
    word = voice(dur, f0, "u", "i", shape, rng, breath=0.7, jitter=0.06, shimmer=0.3, double=0.3, sub=0.4, saturate=1.5)
    hum_m = voice(0.35, 95, "u", None, None, rng, breath=0.2) * curve(sec(0.35), [(0, 0), (0.1, 0.6), (0.35, 0.9)])
    place(out, unit(hum_m), 4.05, 0.5)
    place(out, unit(word) * curve(m, [(0, 0), (0.08, 0.8), (0.9, 1), (dur, 0)]), 4.35, 0.9)
    place(out, tick(rng, sec(0.05), 1200), 5.22, 0.8)  # on raccroche
    line = drive(bandpass(out, 320, 3300, 3), 2.2)
    return normalized(tail(line, 0.2))


def gust():
    """Un courant d'air glacé dans le couloir, et les gonds d'une porte qui grincent quand
    il la pousse."""
    rng = rng_for("rafale")
    n = sec(1.6)
    out = np.zeros(n)
    env = curve(n, [(0, 0), (0.5, 1), (1.0, 0.6), (1.6, 0)])
    out += unit(whoosh(rng, 1.6, 250, 900)) * env
    out += 0.3 * unit(bandpass(pink(n, rng), 150, 700)) * env
    m = sec(0.4)
    hinge = unit(squeak(rng, 0.4, 900, 1500)) * np.hanning(m)
    place(out, hinge, 0.45, 0.35)
    return normalized(tail(out, 0.1))


def whisper():
    """Un chuchotement d'enfant, tout près, qu'on ne comprend pas (trois souffles qui
    articulent), puis un petit rire étouffé."""
    rng = rng_for("murmure")
    n = sec(2.2)
    out = np.zeros(n)
    for t0, a, b, dur in ((0.0, "s", "i", 0.32), (0.36, "h", "u", 0.28), (0.7, "s", "e", 0.45)):
        m = sec(dur)
        shape = curve(m, [(0, 0), (dur * 0.35, 0.2), (dur * 0.6, 1), (dur, 1)])
        syl = formants(noise(m, rng), a, b, shape, scale=1.35, widen=1.4)
        syl = unit(syl) * curve(m, [(0, 0), (0.03, 1), (dur * 0.7, 0.8), (dur, 0)])
        place(out, syl, t0, 1.0)
    for k in range(4):
        m = sec(0.09)
        puff = formants(noise(m, rng), "h", "i", None, scale=1.35) * np.hanning(m)
        place(out, unit(puff), 1.45 + k * 0.13, 0.55 * (1 - k * 0.15))
    out = lowpass(highpass(out, 400), 6500)
    ir = impulse_response(rng_for("echo-murmure"), 0.9, 1.0, 0.01, [(0.015, 0.3)])
    wet = np.convolve(out, ir[:, 0])[: len(out)]
    return normalized(tail(out + 0.35 * wet * rms(out) / rms(wet), 0.2))


def engine_pulse(rng, f=52, tau=0.05, length=0.16):
    """Un coup de piston du diesel : une bouffée grave, l'échappement qui crache, un claquement."""
    n = sec(length)
    t = axis(n)
    body = tone(n, f) * np.exp(-t / tau) + 0.6 * tone(n, f * 2.13) * np.exp(-t / (tau * 0.6))
    click = highpass(noise(n, rng), 900) * np.exp(-t / 0.006)
    puff = bandpass(noise(n, rng), 120, 900) * np.exp(-t / 0.035)
    return unit(body) + 0.22 * unit(click) + 0.55 * unit(puff)


def cord_pull(rng, dur=0.34):
    """Le cordon du lanceur qu'on tire d'un coup : la corde qui file, le cliquet qui crépite."""
    n = sec(dur + 0.1)
    t = axis(n)
    u = np.clip(t / dur, 0, 1)
    rope = sweep_bandpass(noise(n, rng), 700 + 2800 * u**0.6, 5) * np.sin(np.pi * u) ** 0.6
    out = unit(rope)
    k, gap = 0.0, 0.05
    while k < dur:
        place(out, tick(rng, sec(0.03), 2200 + 900 * k / dur, 0.35), k)
        k += gap
        gap = max(0.014, gap * 0.8)
    return out


def generator_pull():
    """On tire le cordon du groupe électrogène : il tousse deux ou trois fois sans partir."""
    rng = rng_for("generateur-tirage")
    n = sec(1.5)
    out = np.zeros(n)
    place(out, cord_pull(rng), 0, 0.55)
    for t0, g, f in ((0.3, 1.0, 50), (0.44, 0.8, 47), (0.63, 0.55, 44), (0.9, 0.3, 42)):
        place(out, engine_pulse(rng, f, 0.06), t0, g)
    place(out, 0.25 * metal_crash(rng, 0.25, 0.5), 0.32, 1)
    return normalized(tail(drive(out, 1.6)))


def generator_backfire():
    """Raté : le cordon, un coup de piston, puis le moteur pétarade (détonation dans le
    silencieux, ferraille qui tremble) et s'étouffe en crachotant."""
    rng = rng_for("generateur-rate")
    n = sec(2.2)
    t = axis(n)
    out = np.zeros(n)
    place(out, cord_pull(rng), 0, 0.5)
    place(out, engine_pulse(rng, 50, 0.06), 0.3, 0.8)
    bang_n = sec(1.6)
    bt = axis(bang_n)
    crack = highpass(noise(bang_n, rng), 600) * np.exp(-bt / 0.018)
    bang = unit(boom(rng, 1.6)) + 1.2 * unit(crack) + 0.5 * metal_crash(rng, 0.6, 1.6)
    place(out, unit(bang), 0.42, 1.4)
    for t0, g in ((0.95, 0.35), (1.12, 0.25), (1.4, 0.15)):
        place(out, engine_pulse(rng, 40, 0.05), t0, g)
    out *= np.clip((2.2 - t) / 0.2, 0, 1)
    return normalized(tail(drive(out, 2.2)))


def generator_start():
    """Il démarre : le cordon, des coups de piston de plus en plus rapprochés, il prend son
    régime (la boucle GenerateurMoteur prend la suite)."""
    rng = rng_for("generateur-demarre")
    n = sec(2.6)
    t = axis(n)
    out = np.zeros(n)
    place(out, cord_pull(rng), 0, 0.5)
    k, gap = 0.3, 0.2
    while k < 2.4:
        f = 46 + 10 * min(1, (k - 0.3) / 1.2)
        place(out, engine_pulse(rng, f, 0.05), k, 0.9 * (0.75 + 0.25 * rng.random()))
        k += gap
        gap = max(1 / 22, gap * 0.82)
    whine = sum(tone(n, 100 * h) / h for h in (1, 2, 3))
    out += 0.12 * unit(whine) * np.clip((t - 0.9) / 0.8, 0, 1)
    out *= np.clip((2.6 - t) / 0.9, 0, 1)
    return normalized(tail(drive(out, 1.5)))


GENERATOR_LOOP = 2.0


def generator_loop():
    """Le groupe électrogène qui tourne au ralenti, boucle de 2 s sans couture : 44 coups de
    piston (22 par seconde), le sifflement de l'alternateur, la tôle qui vibre."""
    rng = rng_for("generateur-moteur")
    n = sec(GENERATOR_LOOP)
    beats = 44
    buf = np.zeros(n + sec(0.3))
    for k in range(beats):
        t0 = k * GENERATOR_LOOP / beats + rng.uniform(-0.002, 0.002)
        place(buf, engine_pulse(rng, 52 + rng.uniform(-2, 2), 0.04, 0.12), max(0.0, t0), 0.8 + 0.2 * rng.random())
    out = fold(buf, n)
    t = axis(n)
    whine = sum(tone(n, 100 * h) / h for h in (1, 2, 3, 5))
    rattle = loop_bed(n, lambda m: bandpass(noise(m, rng), 1500, 5000))
    rattle *= 0.5 + 0.5 * np.sin(2 * np.pi * 22 * t) ** 2
    out = unit(out) + 0.1 * unit(whine) + 0.12 * unit(rattle)
    return normalized(highpass(out, 30), 0.8)


def knock(rng, gain=1.0):
    """Un coup de poing d'enfant frappé de l'intérieur d'une armoire : bois creux, étouffé."""
    n = sec(0.5)
    t = axis(n)
    wood = modal(n, [(142, 0.09, 1), (233, 0.07, 0.8), (371, 0.05, 0.5), (590, 0.03, 0.3)], rng)
    body = tone(n, 70 + 60 * np.exp(-t / 0.01)) * decay(n, 0.05, 0.001)
    hit = unit(wood) + 0.6 * unit(body) + 0.3 * lowpass(noise(n, rng), 900) * np.exp(-t / 0.008)
    return gain * unit(lowpass(hit, 1500))


def wardrobe_knocks():
    """Des coups frappés de l'intérieur d'une armoire : trois vite, un silence, puis deux,
    lents, et la porte qui vibre contre son pêne."""
    rng = rng_for("coups-armoire")
    n = sec(4.2)
    out = np.zeros(n)
    for t0, g in ((0.0, 1.0), (0.26, 0.9), (0.5, 1.0), (2.1, 0.8), (2.95, 1.0)):
        place(out, knock(rng, g * rng.uniform(0.9, 1.0)), t0 + rng.uniform(0, 0.02))
    for t0 in (0.52, 2.97):  # la porte qui tremble dans son cadre
        m = sec(0.25)
        rattle = crackle(m, rng, 260, 900, 4000) * np.exp(-axis(m) / 0.06)
        place(out, unit(rattle), t0, 0.25)
    return normalized(tail(out, 0.2))


def lamp_pop():
    """Une ampoule qui grille : un claquement sec, le filament qui grésille et tinte."""
    rng = rng_for("ampoule-claque")
    n = sec(0.9)
    t = axis(n)
    out = 0.9 * unit(highpass(noise(n, rng), 1500)) * np.exp(-t / 0.004)
    out += 0.5 * unit(modal(n, [(2400, 0.05, 1), (3900, 0.03, 0.6), (6100, 0.02, 0.4)], rng))
    buzz = square(n, 100) * curve(n, [(0, 0.6), (0.08, 0.3), (0.12, 0)])
    out += 0.35 * unit(bandpass(buzz, 200, 3000))
    out += 0.2 * unit(crackle(n, rng, 300, 3000, 9000)) * np.exp(-t / 0.15)
    return normalized(tail(out, 0.1))


def ball_roll():
    """Une petite balle de caoutchouc qui rebondit trois fois sur le parquet, puis roule et
    s'arrête."""
    rng = rng_for("balle")
    n = sec(4.0)
    out = np.zeros(n)
    t0 = 0.0
    for k, gain in enumerate((1.0, 0.6, 0.38, 0.22)):
        m = sec(0.25)
        tt = axis(m)
        bounce = modal(m, [(180, 0.03, 1), (420, 0.02, 0.5)], rng) + 0.5 * tone(m, 90) * np.exp(-tt / 0.02)
        place(out, unit(bounce) * gain, t0)
        t0 += 0.42 * (0.62**k)
    m = n - sec(t0)
    roll = brown(m, rng) * (1 + 0.5 * np.sin(2 * np.pi * 7 * axis(m)))
    roll = bandpass(roll, 120, 900) * curve(m, [(0, 0.35), (1.2, 0.25), (m / SR, 0)])
    place(out, unit(roll) * 0.3, t0)
    return normalized(tail(out, 0.1))


def clock_strikes():
    """L'horloge arrêtée de la galerie qui sonne treize coups : le mécanisme qui se dégage
    (cliquet, rouages), puis treize coups de gong grave, un peu faux."""
    rng = rng_for("horloge-coups")
    gap = 1.55
    n = sec(1.0 + 12 * gap + 4.5)
    out = np.zeros(n)
    for k in range(9):  # les rouages qui se remettent à tourner
        place(out, tick(rng, sec(0.05), 1800, 0.5), 0.1 + k * 0.08, 0.3)
    m = sec(4.5)
    for k in range(13):
        f = 196 * rng.uniform(0.995, 1.005)
        modes = [(f, 2.2, 1), (f * 2.76, 1.1, 0.5), (f * 5.4, 0.5, 0.25), (f * 8.93, 0.25, 0.12), (f * 0.5, 1.6, 0.3)]
        gong = unit(modal(m, modes, rng, 0.001))
        hammer = lowpass(noise(m, rng), 2500) * np.exp(-axis(m) / 0.006)
        place(out, unit(gong + 0.3 * hammer), 1.0 + k * gap, 1.0 - 0.02 * k)
    ir = impulse_response(rng_for("echo-galerie"), 1.6, 2.0, 0.02, [(0.03, 0.3), (0.05, 0.2)])
    wet = np.convolve(out, ir[:, 0])[: len(out)]
    return normalized(tail(out + 0.4 * wet * rms(out) / rms(wet), 0.3))


def neck_breath():
    """Un souffle froid tout près de la nuque : une inspiration lente, puis une expiration
    longue, sans voix."""
    rng = rng_for("souffle-nuque")
    n = sec(4.0)
    out = np.zeros(n)
    m = sec(1.3)
    s = axis(m) / 1.3
    inhale = formants(noise(m, rng), "h", "o", s, scale=1.2, widen=1.1) * curve(m, [(0, 0), (0.7, 1), (1.3, 0)])
    place(out, unit(inhale), 0.1, 0.55)
    m = sec(2.0)
    s = axis(m) / 2.0
    exhale = formants(noise(m, rng), "h", "a", s, scale=1.25, widen=1.3) * curve(m, [(0, 0), (0.2, 1), (1.2, 0.6), (2.0, 0)])
    place(out, unit(exhale), 1.75, 1.0)
    out = lowpass(highpass(out, 250), 5000)
    return normalized(tail(out, 0.2))


# ------------------------------------------------------------------ mécaniques de jeu


def extinguisher_spray():
    """Le jet d'extincteur : la goupille, la poudre qui part d'un coup puis s'essouffle."""
    rng = rng_for("extincteur-jet")
    n = sec(1.9)
    out = np.zeros(n)
    place(out, tick(rng, sec(0.06), 2600), 0, 0.5)
    air = bandpass(noise(n, rng), 700, 9000) + 0.6 * bandpass(pink(n, rng), 180, 900)
    flutter = 1 + 0.18 * smooth_noise(n, rng, 38)
    env = curve(n, [(0, 0), (0.05, 0), (0.08, 1), (0.8, 0.85), (1.15, 0.35), (1.9, 0)])
    out += unit(air) * flutter * env
    place(out, thud(rng, 190, 90, 0.05, 0.3), 0.05, 0.5)
    out += 0.25 * unit(crackle(n, rng, 160, 1200, 5000)) * curve(n, [(0, 0), (0.9, 0.2), (1.2, 1), (1.9, 0)])
    return normalized(tail(out, 0.5))


def extinguisher_take():
    """On décroche l'extincteur : le crochet qui cède, la bouteille d'acier qui sonne plein."""
    rng = rng_for("extincteur-prend")
    n = sec(0.9)
    out = np.zeros(n)
    place(out, tick(rng, sec(0.06), 1900), 0, 0.8)
    body = modal(sec(0.8), [(318, 0.22, 1), (742, 0.16, 0.6), (1290, 0.1, 0.4), (2070, 0.06, 0.25)], rng)
    place(out, unit(body), 0.07, 0.7)
    place(out, thud(rng, 150, 80, 0.06, 0.4), 0.07, 0.5)
    place(out, tick(rng, sec(0.06), 2700), 0.24, 0.3)
    return normalized(tail(out))


def bars_bang():
    """Le prisonnier secoue les barreaux de sa cage : quatre coups, la tôle et la chaîne."""
    rng = rng_for("barreaux")
    n = sec(2.2)
    out = np.zeros(n)
    for i, (t0, gain) in enumerate([(0, 0.9), (0.27, 0.75), (0.5, 1), (0.82, 0.8)]):
        place(out, metal_crash(rng, 0.75 + 0.1 * (i % 2), 1.3), t0, gain)
        place(out, thud(rng, 130, 62, 0.09, 0.5), t0, 0.5 * gain)
        for _ in range(3):
            place(out, tick(rng, sec(0.05), rng.uniform(1500, 3200)), t0 + rng.uniform(0.02, 0.2), 0.2)
    return normalized(tail(out, 0.6))


def lock_click():
    """Une goupille se met en place dans la serrure."""
    rng = rng_for("crochet-clic")
    n = sec(0.28)
    out = np.zeros(n)
    place(out, unit(friction(sec(0.09), rng, 90, 190, [2300, 3900], q=9)), 0, 0.22)
    place(out, tick(rng, sec(0.08), 2500), 0.09, 1)
    place(out, tick(rng, sec(0.06), 1500), 0.1, 0.5)
    return normalized(tail(out, 0.08), 0.7)


def lock_miss():
    """L'épingle dérape : raclement aigu, la serrure qui grince."""
    rng = rng_for("crochet-rate")
    n = sec(0.6)
    out = np.zeros(n)
    place(out, unit(friction(sec(0.32), rng, 320, 120, [1700, 2900, 4300], q=12, rough=0.4)), 0, 0.7)
    place(out, squeak(rng, 0.22, 1500, 2100), 0.04, 0.3)
    place(out, tick(rng, sec(0.06), 1300), 0.3, 0.8)
    return normalized(tail(out, 0.15), 0.8)


def lock_break():
    """L'épingle casse net, le bout tombe."""
    rng = rng_for("crochet-casse")
    n = sec(0.8)
    out = np.zeros(n)
    place(out, tick(rng, sec(0.08), 4100), 0, 1)
    ping = modal(sec(0.35), [(5230, 0.06, 1), (7900, 0.04, 0.5)], rng)
    place(out, unit(ping), 0.004, 0.45)
    for t0, gain in [(0.34, 0.4), (0.43, 0.24), (0.49, 0.14)]:
        place(out, tick(rng, sec(0.05), 5600), t0, gain)
    return normalized(tail(out, 0.15), 0.75)


def cage_unlock():
    """La serrure de la cage cède : le pêne qui tourne, un gros déclic."""
    rng = rng_for("cage-debloque")
    n = sec(0.9)
    out = np.zeros(n)
    place(out, unit(friction(sec(0.22), rng, 60, 140, [900, 1700, 2600], q=8)), 0, 0.35)
    place(out, tick(rng, sec(0.08), 1700), 0.2, 0.9)
    clank = modal(sec(0.6), [(410, 0.12, 1), (980, 0.09, 0.7), (1730, 0.06, 0.4)], rng)
    place(out, unit(clank), 0.22, 0.8)
    place(out, thud(rng, 170, 85, 0.05, 0.3), 0.22, 0.6)
    return normalized(tail(out))


def curfew_bell():
    """La cloche de l'internat : trois coups de bronze, graves, qui traînent."""
    rng = rng_for("cloche")
    n = sec(6.5)
    out = np.zeros(n)
    partials = [(0.5, 3.2, 0.7), (1, 2.6, 1), (1.19, 1.9, 0.55), (1.5, 1.5, 0.35), (2, 1.3, 0.6), (2.74, 0.8, 0.3), (3.76, 0.5, 0.2), (5.1, 0.3, 0.12)]
    for i, t0 in enumerate([0, 1.35, 2.7]):
        m = n - sec(t0)
        ring = modal(m, [(233 * r * (1 + 0.0008 * i), tau, a) for r, tau, a in partials], rng, 0.002)
        ring += 0.5 * modal(m, [(233 * r * 1.0035, tau * 0.9, a * 0.6) for r, tau, a in partials[:5]], rng, 0.002)
        strike = bandpass(noise(m, rng), 600, 5000) * np.exp(-axis(m) / 0.02)
        place(out, unit(unit(ring) + 0.3 * unit(strike)), t0, 1 - 0.08 * i)
    return normalized(tail(out, 2.0))


def safe_notch():
    """Un cran de la molette du coffre."""
    rng = rng_for("coffre-cran")
    n = sec(0.12)
    out = np.zeros(n)
    place(out, tick(rng, sec(0.07), 1900), 0, 0.8)
    place(out, thud(rng, 320, 180, 0.012, 0.1), 0.002, 0.4)
    return normalized(tail(out, 0.05), 0.6)


def safe_wrong():
    """Mauvais code : la poignée force, l'acier grince et retombe."""
    rng = rng_for("coffre-rate")
    n = sec(1.2)
    out = np.zeros(n)
    place(out, thud(rng, 140, 70, 0.07, 0.4), 0, 0.8)
    place(out, unit(friction(sec(0.5), rng, 70, 34, [420, 870, 1490], q=14, rough=0.3)), 0.05, 0.6)
    clank = modal(sec(0.7), [(262, 0.22, 1), (590, 0.16, 0.7), (1130, 0.1, 0.45)], rng)
    place(out, unit(clank), 0.5, 0.8)
    place(out, thud(rng, 120, 60, 0.08, 0.4), 0.5, 0.7)
    return normalized(tail(out))


def safe_open():
    """Le coffre s'ouvre : les pênes qui se retirent, puis la lourde porte sur ses gonds."""
    rng = rng_for("coffre-ouvre")
    n = sec(2.6)
    out = np.zeros(n)
    for i in range(3):
        place(out, tick(rng, sec(0.08), 1500 + 200 * i), 0.09 * i, 0.6)
    bolts = modal(sec(0.8), [(196, 0.25, 1), (438, 0.18, 0.8), (905, 0.12, 0.5)], rng)
    place(out, unit(bolts), 0.3, 0.9)
    place(out, thud(rng, 130, 55, 0.12, 0.6), 0.3, 1)
    groan = friction(sec(1.5), rng, 26, 52, [330, 610, 1150], q=22, rough=0.25)
    place(out, unit(groan) * np.hanning(sec(1.5)) ** 0.6, 0.55, 0.55)
    place(out, thud(rng, 95, 48, 0.16, 0.6), 1.95, 0.5)
    return normalized(tail(out, 0.5))


def chalk():
    """Un trait de craie : deux frottements secs."""
    rng = rng_for("craie")
    n = sec(0.75)
    out = np.zeros(n)
    for t0, dur, gain in [(0, 0.2, 1), (0.3, 0.32, 0.85)]:
        k = sec(dur)
        grain = bandpass(noise(k, rng), 2200, 8500) * (0.55 + 0.45 * smooth_noise(k, rng, 90))
        place(out, unit(grain) * np.hanning(k) ** 0.4, t0, 0.8 * gain)
        place(out, tick(rng, sec(0.04), 2800), t0, 0.5 * gain)
    return normalized(tail(out, 0.12), 0.7)


def team_signal():
    """Signal d'un coéquipier : deux notes feutrées de carillon (pas un bruit du jeu)."""
    rng = rng_for("signal")
    n = sec(0.9)
    out = np.zeros(n)
    for t0, f, gain in [(0, 587.3, 0.8), (0.11, 880, 1)]:
        m = n - sec(t0)
        note = modal(m, [(f, 0.2, 1), (2 * f, 0.1, 0.25), (3.01 * f, 0.05, 0.12)], rng, 0.004)
        place(out, unit(note), t0, gain)
    return normalized(tail(lowpass(out, 5200)), 0.6)


def stamp():
    """Le cachet du directeur : le tampon frappe le papier et le bureau, puis se décolle."""
    rng = rng_for("bulletin-tampon")
    n = sec(0.7)
    out = np.zeros(n)
    place(out, thud(rng, 210, 90, 0.05, 0.5), 0, 1)
    desk = modal(sec(0.4), [(240, 0.07, 1), (415, 0.05, 0.6), (690, 0.03, 0.3)], rng)
    place(out, unit(desk), 0, 0.6)
    paper = bandpass(noise(sec(0.09), rng), 1500, 7000) * np.hanning(sec(0.09))
    place(out, unit(paper), 0.002, 0.35)
    place(out, unit(paper), 0.26, 0.18)
    place(out, tick(rng, sec(0.05), 1200), 0.33, 0.2)
    return normalized(tail(out, 0.2))


GAME_SOUNDS = {
    "MouiPas": moui_step,
    "MouiSouffle": moui_breath,
    "MouiGrogne": moui_growl,
    "MouiCri": moui_scream,
    "Coeur": heartbeat,
    "AmbianceInternat": ambience,
    "PlancheGrince": plank_creak,
    "VerreCrisse": glass_crunch,
    "CageOuvre": cage_open,
    "CageFerme": cage_close,
    "Grelots": jingle_bells,
    "PorteClaque": door_slam,
    "PorteCogne": door_bang,
    "PorteCasse": door_break,
    "Disjoncteur": breaker_on,
    "Coupure": power_cut,
    "GenerateurTirage": generator_pull,
    "GenerateurRate": generator_backfire,
    "GenerateurDemarre": generator_start,
    "GenerateurMoteur": generator_loop,
    "PageFeuillette": page_rustle,
    "Tonnerre": thunder_near,
    "TonnerreLoin": thunder_far,
    "Pluie": rain,
    "Frisson": sting,
    "Telephone": phone_ring,
    "Decroche": phone_pickup,
    "TelephoneVoix": phone_voice,
    "Rafale": gust,
    "Murmure": whisper,
    "Coups": wardrobe_knocks,
    "Claque": lamp_pop,
    "Balle": ball_roll,
    "HorlogeCoups": clock_strikes,
    "SouffleNuque": neck_breath,
    "ExtincteurJet": extinguisher_spray,
    "ExtincteurPrend": extinguisher_take,
    "Barreaux": bars_bang,
    "CrochetClic": lock_click,
    "CrochetRate": lock_miss,
    "CrochetCasse": lock_break,
    "CageDebloque": cage_unlock,
    "Cloche": curfew_bell,
    "CoffreCran": safe_notch,
    "CoffreRate": safe_wrong,
    "CoffreOuvre": safe_open,
    "Craie": chalk,
    "Signal": team_signal,
    "BulletinTampon": stamp,
}


def write_game_sounds(folder=None):
    for name, make in {**CLOCK_SOUNDS, **GAME_SOUNDS}.items():
        audio = make()
        write_ogg(os.path.join(OUT, name + ".ogg"), audio)
        if folder:
            wavfile.write(os.path.join(folder, name + ".wav"), SR, (np.clip(audio, -1, 1) * 32767).astype(np.int16))


def render(mix, black):
    rng = rng_for("echo")
    room_ir = impulse_response(rng, 1.0, 1.6, 0.008, [(0.007, 0.5), (0.013, 0.42), (0.019, 0.35), (0.027, 0.3), (0.034, 0.25), (0.045, 0.2)])
    hall_ir = impulse_response(rng, 3.0, 4.5, 0.025, [(0.021, 0.3), (0.037, 0.25), (0.052, 0.2)], damping=0.5)
    n = mix.n
    t = axis(n)
    gate = np.clip((black + 0.008 - t) / 0.008, 0, 1)[:, None]  # coupe franche au noir
    gate_room = np.clip((black + 0.06 - t) / 0.06, 0, 1)[:, None]
    diegetic = mix.dry * gate + reverb(mix.room * gate, room_ir) * 0.6 * gate_room
    music = mix.music + reverb(mix.hall, hall_ir) * 0.3
    out = highpass(diegetic + music, 25)
    return out, diegetic, music


def limiter(x, ceiling, lookahead=0.003, release=0.12):
    """Limiteur : baisse le volume juste avant les crêtes qui dépasseraient `ceiling`, puis
    le remonte en douceur. Renvoie le son et la plus forte réduction (dB)."""
    la = sec(lookahead)
    need = np.minimum(1, ceiling / (np.max(np.abs(x), axis=1) + 1e-12))
    g = uniform_filter1d(minimum_filter1d(need, 2 * la + 1), la + 1)
    coef = np.exp(-1 / (release * SR))
    out = np.empty_like(g)
    level = 1.0
    for i, v in enumerate(g):
        level = v if v < level else v + (level - v) * coef
        out[i] = level
    return x * out[:, None], -20 * np.log10(out.min())


def write_ogg(path, audio):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        wav = os.path.join(tmp, "son.wav")
        wavfile.write(wav, SR, (np.clip(audio, -1, 1) * 32767).astype(np.int16))
        # bitexact : même fichier à chaque fois (sinon le numéro de flux Ogg est tiré au hasard et
        # upload_assets.py croirait le son modifié).
        command = ["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-map_metadata", "-1", "-fflags", "+bitexact"]
        subprocess.run(command + ["-flags:a", "+bitexact", "-c:a", "libvorbis", "-q:a", "6", path], check=True)
    print("écrit", os.path.relpath(path, ROOT), f"({os.path.getsize(path) // 1024} Ko)")


def spectrogram_png(path, audio, data):
    """Spectrogramme (fréquences en échelle log) avec les instants clés, pour vérifier."""
    from PIL import Image, ImageDraw

    mono = audio.mean(axis=1)
    f, times, spec = signal.spectrogram(mono, SR, nperseg=2048, noverlap=1536)
    db = 10 * np.log10(spec + 1e-12)
    db = np.clip((db - (db.max() - 90)) / 90, 0, 1)
    width, height = 1800, 600
    rows = np.geomspace(30, 20000, height)[::-1]
    cols = np.linspace(0, times[-1], width)
    img = db[np.searchsorted(f, rows).clip(0, len(f) - 1)][:, np.searchsorted(times, cols).clip(0, len(times) - 1)]
    rgb = np.stack([img**0.8, img**1.6, (1 - img) * img * 2], 2)
    canvas = Image.new("RGB", (width, height + 160), (12, 12, 14))
    canvas.paste(Image.fromarray((rgb * 255).astype(np.uint8)), (0, 0))
    draw = ImageDraw.Draw(canvas)
    env = np.sqrt(np.convolve(mono**2, np.ones(480) / 480, "same"))
    for x in range(width):
        i = int(x / width * len(env))
        v = 20 * np.log10(env[i] + 1e-9)
        h = int(np.clip((v + 60) / 60, 0, 1) * 120)
        draw.line([(x, height + 150 - h), (x, height + 150)], fill=(200, 120, 60))
    for name, value in sorted(data["moments"].items(), key=lambda kv: kv[1]):
        x = int(value / LENGTH * width)
        draw.line([(x, 0), (x, height + 160)], fill=(90, 200, 255))
        draw.text((x + 2, height + 4 + (hash(name) % 3) * 11), name, fill=(220, 220, 220))
    canvas.save(path)
    print("écrit", path)


def load_data(args):
    if "--donnees" in args:
        with open(args[args.index("--donnees") + 1], encoding="utf-8") as file:
            return json.load(file)
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "sons.json")
        try:
            subprocess.run(["lune", "run", "dev/tests/cinematique.test.luau", "--sons", path], cwd=ROOT, capture_output=True, text=True)
        except FileNotFoundError:
            sys.exit("Lune est introuvable (voir rokit.toml) : impossible d'exporter la chronologie.")
        if not os.path.exists(path):
            sys.exit("L'export de la chronologie a échoué : lune run dev/tests/cinematique.test.luau --sons sons.json")
        with open(path, encoding="utf-8") as file:
            return json.load(file)


def main():
    args = sys.argv[1:]
    if any(a.startswith("-") and a not in ("--apercu", "--donnees", "--jeu", "--reveils") for a in args):
        sys.exit(__doc__)
    folder = args[args.index("--apercu") + 1] if "--apercu" in args else None
    if folder:
        os.makedirs(folder, exist_ok=True)
    if "--jeu" in args or "--reveils" in args:
        write_game_sounds(folder)
        return
    data = load_data(args)
    black = data["moments"]["Noir"]
    mix = build(data)
    out, diegetic, music = render(mix, black)
    scale = 10 ** (LOUDNESS / 20) / rms(out[sec(7.3) : sec(black)])
    out, reduction = limiter(out * scale, PEAK)
    print(f"limiteur : jusqu'à {abs(reduction):.1f} dB de réduction")
    write_ogg(os.path.join(OUT, "CinematiqueReveil.ogg"), out)
    loop = alarm_loop()
    write_ogg(os.path.join(OUT, "AlarmeInfirmerie.ogg"), loop)
    cues = {key: data[key] for key in ("duree", "moments", "bips", "pas")}
    with open(os.path.join(OUT, "CinematiqueReveil.json"), "w", encoding="utf-8", newline="\n") as file:
        json.dump(cues, file, indent=1, ensure_ascii=False, sort_keys=True)
        file.write("\n")
    print("écrit", os.path.relpath(os.path.join(OUT, "CinematiqueReveil.json"), ROOT))
    write_game_sounds(folder)
    if folder:
        for name, audio in (("CinematiqueReveil", out), ("bruits", diegetic * scale), ("musique", music * scale), ("AlarmeInfirmerie", loop)):
            wavfile.write(os.path.join(folder, name + ".wav"), SR, (np.clip(audio, -1, 1) * 32767).astype(np.int16))
        spectrogram_png(os.path.join(folder, "spectre.png"), out, data)
        print("  sons (début, durée, crête, moyenne en dB avant mixage, ligne) :")
        for t0, dur, peak, mean, line in sorted(mix.log):
            print(f"    {t0:6.2f} s {dur:5.2f} s  crête {20 * np.log10(peak * scale):6.1f}  moyenne {20 * np.log10(mean * scale):6.1f}  l.{line}")
        for a, b in ((0, 4.2), (4.2, 7.3), (7.3, 10.3), (10.3, 12.25), (12.25, 15), (15, LENGTH)):
            part = out[sec(a) : sec(b)]
            print(f"  {a:5.2f}–{b:5.2f} s : moyenne {20 * np.log10(rms(part)):6.1f} dBFS, crête {20 * np.log10(np.max(np.abs(part))):6.1f} dBFS")


if __name__ == "__main__":
    main()
