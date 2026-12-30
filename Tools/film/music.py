#!/usr/bin/env python3
"""Makes the sound of Baro's launch film from nothing but numbers:  music.py sounds.json sound.wav

sounds.json lists what happens in the pictures, so every key and every cut lies on the beat:
100 beats a minute, a new bar at every change of scene. The chords move from F to C, the home key,
which is only reached when the name appears.
"""
import json
import sys
import wave

import numpy as np

RATE = 48000
BEAT = .6
BAR = 4 * BEAT
STEP = BEAT / 4

film = json.load(open(sys.argv[1]))
END = film["end"]
LENGTH = int(END * RATE)
random = np.random.default_rng(7)


# ---------- Tools

def track():
    return np.zeros((2, LENGTH + 4 * RATE))


def add(to, t, sound, gain=1., pan=0.):
    start = int(round(t * RATE))
    sound = np.atleast_2d(sound)
    if len(sound) == 1:
        angle = (pan + 1) * np.pi / 4
        sound = np.vstack([sound * np.cos(angle), sound * np.sin(angle)]) * 1.414
    n = min(sound.shape[1], to.shape[1] - start)
    if n > 0 and start >= 0:
        to[:, start:start + n] += gain * sound[:, :n]


def time(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def filtered(sound, gain):
    n = sound.shape[-1]
    return np.fft.irfft(np.fft.rfft(sound) * gain(np.fft.rfftfreq(n, 1 / RATE)), n)


def low(cut, order=2):
    return lambda f: 1 / np.sqrt(1 + (f / cut) ** (2 * order))


def high(cut, order=2):
    return lambda f: 1 / np.sqrt(1 + (cut / np.maximum(f, 1e-3)) ** (2 * order))


def band(a, b, order=2):
    return lambda f: high(a, order)(f) * low(b, order)(f)


def noise(seconds, gain):
    return filtered(random.standard_normal(int(seconds * RATE)), gain)


def faded(sound, start=.002, end=.004):
    n, m = int(start * RATE), int(end * RATE)
    sound = sound.copy()
    sound[..., :n] *= np.linspace(0, 1, n)
    sound[..., -m:] *= np.linspace(1, 0, m)
    return sound


def pitch(note):
    return 440 * 2 ** ((note - 69) / 12)


def tone(frequency):
    return np.sin(2 * np.pi * np.cumsum(frequency) / RATE)


def room(sound, seconds, bright=5000, seed=3):
    """What a room of that size makes of a sound."""
    walls, t = np.random.default_rng(seed), time(seconds * 1.4)
    echo = np.vstack([filtered(walls.standard_normal(len(t)) * np.exp(-6.9 * t / seconds), band(220, bright, 1)) for _ in range(2)])
    echo /= np.sqrt((echo ** 2).sum(1, keepdims=True))
    n, late = sound.shape[1] + echo.shape[1] - 1, int(.012 * RATE)
    wet = np.fft.irfft(np.fft.rfft(sound, n) * np.fft.rfft(echo, n), n)[:, :sound.shape[1] - late]
    return np.hstack([np.zeros((2, late)), wet])


# ---------- Instruments

def kick():
    t = time(.34)
    return faded(np.tanh(1.7 * (tone(47 + 110 * np.exp(-t * 42)) * np.exp(-t * 10.5) + .25 * np.exp(-t * 500) * random.standard_normal(len(t)))), .0005, .02)


def clap():
    t = time(.26)
    hands = sum(np.where(t >= d, np.exp(-(t - d) * 190), 0) for d in (0, .010, .019)) * .7
    hands += np.where(t >= .026, np.exp(-(t - .026) * 24), 0)
    return faded(np.vstack([noise(.26, band(900, 5200)) * hands for _ in range(2)]) * .5, .0005)


def snap():
    t = time(.12)
    return faded(noise(.12, band(1700, 4200, 3)) * np.exp(-t * 60) + .3 * np.sin(2 * np.pi * 1900 * t) * np.exp(-t * 120), .0004)


def hat(length=.035):
    return faded(noise(length * 5, high(7500, 3)) * np.exp(-time(length * 5) / length), .0004)


def pluck(note, seconds=.9, bright=1., detune=0.):
    """A string: its high partials die first."""
    t, f = time(seconds), pitch(note) * (1 + detune)
    partials = [k for k in range(1, 24) if f * k <= 15000]
    return faded(sum(np.sin(2 * np.pi * f * k * t + .3 * k) / k ** 1.15 * np.exp(-t * (3.2 + 2.6 / bright * k)) for k in partials), .002, .03)


def wide_pluck(to, t, note, seconds, bright, gain, width=.75, detune=.0016):
    for side in (-1, 1):
        add(to, t, pluck(note, seconds, bright, side * detune), gain, side * width)


def bell(note, seconds=1.2):
    t, partials = time(seconds), ((1, 1, 6), (2.0, .35, 9), (3.01, .16, 14), (5.4, .06, 30))
    return faded(sum(a * np.sin(2 * np.pi * pitch(note) * r * t) * np.exp(-t * q) for r, a, q in partials), .0015, .03)


def bass(note, seconds, slide=0):
    t = time(seconds)
    phase = 2 * np.pi * np.cumsum(pitch(note) * 2 ** (slide / 12 * np.exp(-t * 30))) / RATE
    shape = np.minimum(1, t / .006) * np.exp(-t * 1.6) * np.minimum(1, (seconds - t) / .035)
    return np.tanh(1.5 * (np.sin(phase) + .28 * np.sin(2 * phase) + .10 * np.sin(3 * phase))) * shape


def saw(frequency, t, cut):
    start, partials = random.uniform(0, 6.28), [k for k in range(1, 14) if frequency * k <= 9000]
    return sum(np.sin(2 * np.pi * frequency * k * t + start * k) / k ** 1.1 / np.sqrt(1 + (frequency * k / cut) ** 4) for k in partials)


def pad(notes, seconds, cut=1400, attack=.5, release=.7):
    t = time(seconds + release)
    sides = [sum(saw(pitch(n + (c + side) / 100), t, cut) for n in notes for c in (-6, 5)) / len(notes) for side in (-2, 2)]
    return np.vstack(sides) * np.minimum(1, t / attack) ** 1.5 * np.clip((seconds + release - t) / release, 0, 1) ** 2


def whoosh(seconds, start, end, pan=(0, 0)):
    """Air: noise through a band that moves."""
    n, steps = int(seconds * RATE), 24
    way, air, source = np.linspace(0, 1, n), np.zeros(n), random.standard_normal(n)
    for i in range(steps):
        f = start * (end / start) ** (i / (steps - 1))
        air += filtered(source, band(f * .6, f * 1.7)) * np.clip(1 - np.abs(way * (steps - 1) - i), 0, 1)
    air *= np.sin(np.pi * way ** .8) ** 2 * 1.3
    angle = (np.linspace(*pan, n) + 1) * np.pi / 4
    return np.vstack([air * np.cos(angle), air * np.sin(angle)])


def key(number=0, body=235, length=.05):
    """A soft laptop key: the tap, a little body, and its way back up."""
    hand, t = np.random.default_rng(100 + number), time(.13)
    f = body * hand.uniform(.92, 1.08)
    sound = filtered(hand.standard_normal(len(t)) * np.exp(-t * 420), band(1500, 6500, 1)) * 1.5
    sound += .55 * np.sin(2 * np.pi * f * t) * np.exp(-t / (length * .35)) + .22 * np.sin(2 * np.pi * 2.7 * f * t) * np.exp(-t * 150)
    back = np.where(t > .062, np.exp(-(t - .062) * 500), 0)
    return faded(sound + .3 * filtered(hand.standard_normal(len(t)) * back, band(2200, 7500, 1)), .0004, .01)


# ---------- What happens in the pictures

def typed(s, sound):
    is_quiet = s["t"] < 4.8 or 14.4 <= s["t"] < 19.2 or s["t"] >= 24
    return [(0, sound, .34 if is_quiet else .2, .05, s["pan"] + .12 * np.sin(s["n"] * 2.1))]


# For every kind of event: how much later, which sound, how loud, how loud in the room, and from where
EFFECTS = {
    "key": lambda s: typed(s, key(s["n"] + int(s["t"] * 100))),
    "space": lambda s: typed(s, key(s["n"] + int(s["t"] * 100), 165, .08)),
    # G and D fit every chord here
    "return": lambda s: [(0, key(900, 118, .16) * 1.3, .5, .12, 0), (0, bell(79), .085, .10, .25), (.055, bell(86), .085, .10, .25)],
    "ready": lambda s: [(0, bell(91, .8), .05, .09, .2)],
    "open": lambda s: [(-.03, whoosh(.16, 900, 3200), .12, 0, 0)],
    "gloss": lambda s: [(0, key(40, 160, .09), .28, 0, 0), (-.02, whoosh(.2, 700, 1800), .12, 0, 0)],
    "strike": lambda s: [(-.02, whoosh(.24, 1600, 5200, (-.6, .6)), .3, 0, 0)],
    "zoom": lambda s: [(-.02, whoosh(s["dur"] + .1, 2600, 260), .5, .12, 0)],
    "whip": lambda s: [(-.1, whoosh(.44, 500, 3000, (.8, -.8)), .62, .15, 0)],
    "send": lambda s: [(0, whoosh(.22, 700, 4200, (.1, .5)), .26, 0, 0)],
    "down": lambda s: [(0, key(70, 330, .025), .26, 0, 0)],
    "up": lambda s: [(0, key(71, 420, .018), .14, 0, 0)],
    "term": lambda s: [(0, bell(83 + 3 * s["n"], .7), .12, .20, -.2 + .4 * s["n"])],
    "hover": lambda s: [(0, key(80, 520, .02), .20, 0, 0)],
    "close": lambda s: [(0, whoosh(.18, 3000, 700), .20, 0, 0)],
    "tick": lambda s: [(0, key(60 + s["n"], 300, .035), .43, .09, 0)],
    "off": lambda s: [(0, faded(tone(90 + 520 * np.exp(-time(.42) * 13)) * np.exp(-time(.42) * 9)), .34, 0, 0), (0, key(500, 105, .2), .5, 0, 0)],
}
effects, echoes = track(), track()
for s in film["sounds"]:
    s = {"pan": 0, "n": 0, **s}
    for late, sound, gain, echo, pan in EFFECTS.get(s["kind"], lambda s: [])(s):
        add(effects, s["t"] + late, sound, gain * s["gain"], pan)
        add(echoes, s["t"] + late, sound, echo * s["gain"], -pan)

# ---------- Music

CHORDS = {  # bass, chord, and three notes for the line on top
    "F": (41, (57, 60, 64, 67), (76, 79, 84)), "G": (43, (59, 62, 64, 69), (74, 79, 83)),
    "Em": (40, (59, 62, 64, 67), (74, 76, 83)), "Am": (45, (60, 64, 67, 71), (76, 79, 84)),
}
BARS = [(4.8, "F"), (7.2, "G"), (9.6, "Em"), (12.0, "Am"), (14.4, "F"), (16.8, "G"), (19.2, "Em"), (21.6, "F")]
drums, deep, music, send = track(), track(), track(), track()
kicks = []


def soft_bar(t, number, root, notes, top):
    for step, v in ((0, .8), (6, .6), (11, .45)):
        for i, note in enumerate(notes):
            wide_pluck(music, t + step * STEP + i * .003, note, 1., .62, .062 * v)
            wide_pluck(send, t + step * STEP + i * .003, note, 1., .62, .024 * v)
    for step, i, v in ((4, 0, .7), (8, 1, .8), (12, 2, .7)):
        add(music, t + step * STEP, pluck(top[i], .5, .8), .040 * v, .3)
        add(send, t + step * STEP, pluck(top[i], .5, .8), .05 * v, -.4)
    add(music, t, pad((*notes, notes[0] + 12), BAR - .1, 700, .05, .25), .15)
    for step in (0, 8):
        add(deep, t + step * STEP, bass(root, 1.05), .22)
    for step in (4, 12):
        add(drums, t + step * STEP, snap(), .16, .1)
    for i in range(8 if number % 2 else 0):
        add(drums, t + (8 + i) * STEP, hat(.02), .05 + .012 * i, -.2)


def full_bar(t, number, root, notes, top):
    for step, v in ((0, 1.), (3, .75), (6, .9), (10, .8), (13, .55)):
        for i, note in enumerate(notes):
            wide_pluck(music, t + step * STEP + i * .003, note, .55, 1.05, .062 * v)
            wide_pluck(send, t + step * STEP + i * .003, note, .55, 1.05, .024 * v)
    for step, i, v in ((2, 0, .7), (5, 1, .8), (7, 2, 1.), (12, 1, .7), (14, 2, .8)):
        add(music, t + step * STEP, pluck(top[i], .5, .8), .040 * v, .3)
        add(send, t + step * STEP, pluck(top[i], .5, .8), .05 * v, -.4)
    add(music, t, pad((*notes, notes[0] + 12), BAR - .1, 1100, .05, .25), .10)
    for step, seconds, up, slide in ((0, .40, 0, 0), (3, .26, 0, 0), (6, .14, 12, 0), (8, .26, 0, 0), (10, .40, 0, 5), (14, .24, 7, 0)):
        add(deep, t + step * STEP, bass(root + up, seconds, slide), .36)
    for step, v in ((0, 1.), (3, .7), (8, 1.), (10, .85)):
        add(drums, t + step * STEP, kick(), .62 * v)
        kicks.append((t + step * STEP, v))
    for step in (4, 12):
        add(drums, t + step * STEP, clap(), .42)
        add(send, t + step * STEP, clap(), .08)
    for step in range(16):
        swing, is_open = .014 * (step % 2), step % 4 == 2
        add(drums, t + step * STEP + swing, hat(.06 if is_open else .018), .10 if is_open else .038 if step % 2 else .055, .25 if step % 2 else -.2)
    if number in (1, 3):
        add(drums, t + 15 * STEP, clap(), .16)


# The beginning: a chord that opens slowly, and a breath before the drop
intro = pad((53, 57, 60, 64, 67), 4.55, 900, 1.6, .12)
add(music, 0, intro * (.35 + .65 * np.linspace(0, 1, intro.shape[1]) ** 1.5), .30)
add(music, 3.0, pad((72, 76), 1.6, 2600, .9, .1), .10)
rise = whoosh(1.36, 500, 7000)
add(effects, 3.4, rise * np.linspace(.1, 1, rise.shape[1]) ** 2, .34)
for number, (t, name) in enumerate(BARS):
    (soft_bar if 14.4 <= t < 19.2 else full_bar)(t, number, *CHORDS[name])
for t, v in ((4.8, 1.), (19.2, .7)):
    d = time(1.3)
    add(deep, t, faded(np.tanh(1.4 * tone(36 + 40 * np.exp(-d * 9)) * np.exp(-d * 3.2))), .42 * v)
    d = time(1.6)
    add(drums, t, np.vstack([noise(1.6, high(4000, 1)) * np.exp(-d * 4.5) for _ in range(2)]), .085 * v)

# Everything makes room for the drum
room_for_drum, d = np.ones(LENGTH + 4 * RATE), time(.26)
for t, v in kicks:
    part = room_for_drum[int(t * RATE):][:len(d)]
    np.minimum(part, 1 - .62 * v * np.exp(-d * 13), out=part)
band_ = music * room_for_drum + deep * (.35 + .65 * room_for_drum) + drums + .9 * room(send, 1.5)

# No connection: the music goes behind a wall, until the model on this Mac has written its sentence
t = np.arange(band_.shape[1]) / RATE
behind = np.clip((t - 21.6) / .035, 0, 1) * (1 - np.clip((t - 22.8) / .035, 0, 1))
band_ = band_ * (1 - behind) + np.vstack([filtered(side, low(260)) for side in band_]) * 1.25 * behind
band_ *= np.clip((24.0 - t) / .012, 0, 1)
band_ = np.vstack([filtered(side, lambda f: 1 + .4 * high(450, 1)(f)) for side in band_])  # clearer on small speakers

# Home
home, home_send = track(), track()
for i, note in enumerate((36, 48, 55, 60, 64, 67, 71, 74, 79)):
    wide_pluck(home, 25.8 + i * .014, note, 3., 1.1 if note > 50 else .7, .11 if note > 40 else .2, .6, .0011)
    wide_pluck(home_send, 25.8 + i * .014, note, 3., 1.1 if note > 50 else .7, .05, .6, .0011)
add(home, 25.8, pad((48, 55, 60, 64, 67, 71), 2.2, 1100, .04, .75), .20)
add(home, 25.8, faded(bass(36, 2.6)), .26)
add(home, 25.8, kick(), .42)
for late, note in ((.6, 83), (.9, 86), (1.2, 91)):
    add(home, 25.8 + late, bell(note, 1.4), .035, .3)
    add(home_send, 25.8 + late, bell(note, 1.4), .06, -.3)
for note, pan in ((65, -.5), (69, .5), (72, 0)):
    add(home, 23.94, pluck(note, .4), .05, pan)

mix = (band_ + home + .9 * room(home_send, 2.2, 6000, 5) + 1.05 * effects + .8 * room(echoes, 1.1, 7000, 9))[:, :LENGTH]
mix *= np.clip((END - .02 - t[:LENGTH]) / .7, 0, 1) ** .7
mix = np.tanh(1.125 * np.vstack([filtered(side, high(24)) for side in mix]))
mix *= .79 / np.abs(mix).max()
with wave.open(sys.argv[2], "wb") as file:
    file.setnchannels(2)
    file.setsampwidth(2)
    file.setframerate(RATE)
    file.writeframes((mix.T * 32767 + random.uniform(-.5, .5, (LENGTH, 2))).round().astype("<i2").tobytes())
