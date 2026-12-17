"""Helpers to write Figma dump rows by hand for screens that repeat a pattern."""
import json, os
DUMPS = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'dumps')
S = lambda r, g, b, a=1: ["S", r, g, b, a]
GOLD = ["L", [[0, 255, 224, 102, 1], [1, 255, 179, 0, 1]], [[0, 1, 0], [-1, 0, 1]]]
PURP = ["L", [[0, 138, 60, 255, 1], [1, 90, 31, 200, 1]], [[0, 1, 0], [-1, 0, 1]]]
SCENE = ["L", [[0, 143, 66, 255, 1], [0.5, 90, 31, 200, 1], [1, 43, 13, 102, 1]], [[0, 1, 0], [-1, 0, 1]]]
BTN_GOLD = [["D", 184, 106, 0, 1, 0, 6, 0, 0], ["D", 255, 179, 0, 0.35, 0, 16, 24, -4], ["I", 255, 255, 255, 0.6, 0, 2, 0, 0]]
BTN_PURP = [["D", 38, 8, 92, 1, 0, 6, 0, 0], ["D", 72, 27, 148, 0.4, 0, 16, 24, -4], ["I", 255, 255, 255, 0.35, 0, 2, 0, 0]]
PURP_BTN = ["L", [[0, 106, 53, 200, 1], [1, 72, 27, 148, 1]], [[0, 1, 0], [-1, 0, 1]]]
INK = S(35, 16, 72); MUTED = S(107, 98, 133); HEAD = S(58, 19, 128); WHITE = S(255, 255, 255); ON_GOLD = S(42, 12, 99)
CARD_SH = [["D", 72, 27, 148, 0.09, 0, 6, 16, -2]]


def T(d, name, x, y, w, h, text, fam, style, size, lh, al, auto, fill, ls=0):
    return [d, "T", name, x, y, w, h, {"f": [fill], "t": [text, fam, style, size, lh, ls, al, auto]}]


def img(d, name, x, y, w, h, hh, sm="FILL"):
    return [d, "FR", name, x, y, w, h, {"f": [["I", hh, sm]], "k": 1}]


def box(d, typ, name, x, y, w, h, **o):
    return [d, typ, name, x, y, w, h, o]


def status():
    return [[0, "T", "Status time"], [0, "FR", "Home indicator"]]


def back_header(title, h=118, grad=PURP, radius=None):
    return [box(0, "RE", "Header band", 0, 0, 390, h, f=[grad], r=radius or [0, 0, 32, 32] if h <= 118 else [0, 0, 40, 40],
                **({'e': [["D", 58, 19, 128, 0.25, 0, 6, 16, -4]]} if h <= 118 else {})),
            T(0, "‹", 22, 44, 24, 43, "‹", "Rubik", "SemiBold", 36, 0, "L", "H", WHITE) if h > 118 else
            box(0, "FR", "Icon / back", 20, 59, 24, 24, svg='<svg width="24" height="24" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">\n<path d="M15 6L9 12L15 18" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" stroke="white"/>\n</svg>\n'),
            T(0, "Title", 55 if h <= 118 else 56, 57 if h <= 118 else 56, 311 if h <= 118 else 260, 29 if h <= 118 else 28, title, "Rubik", "SemiBold", 23 if h <= 118 else 22, 29 if h <= 118 else 28, "L", "H", WHITE)]


def cta(label, lx, lw, d0=0):
    return [box(d0, "IN", "Sticky CTA", 0, 732, 390, 112, f=[S(255, 255, 255)], r=[28, 28, 0, 0], e=[["D", 72, 27, 148, 0.14, 0, -6, 22, 0]]),
            box(d0 + 1, "IN", "Action / " + label, 24, 18, 342, 58, f=[GOLD], r=20, e=BTN_GOLD),
            T(d0 + 2, "Label", lx, 17, lw, 24, label, "Rubik", "SemiBold", 18, 24, "L", "W", ON_GOLD)]


def action(label, y, lx, lw, purple=False, d0=0):
    return [box(d0, "IN", "Action / " + label, 24, y, 342, 58, f=[PURP_BTN if purple else GOLD], r=20, e=BTN_PURP if purple else BTN_GOLD),
            T(d0 + 1, "Label", lx, 17, lw, 24, label, "Rubik", "SemiBold", 18, 24, "L", "W", WHITE if purple else ON_GOLD)]


def screen(fid, name, nodes, kk=None, dark=None, scene=False, h=844):
    return {"root": {"id": fid, "name": name, "w": 390, "h": h, "f": [SCENE if scene else S(244, 242, 248)], "r": 28},
            "nodes": nodes, "kk": kk or {}, "dark": dark or {}}


def save(slug, d):
    json.dump(d, open(os.path.join(DUMPS, slug + '.json'), 'w'), ensure_ascii=False, separators=(',', ':'))
    print('wrote', slug, len(d['nodes']), 'nodes')


def dk_root():
    return {"root": {"f": [S(18, 14, 36)]}}
