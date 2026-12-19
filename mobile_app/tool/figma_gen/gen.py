#!/usr/bin/env python3
"""Generate a Flutter page from a compact Figma dump.

Usage: gen.py <slug> <ClassName> [--nav home|ticket|gift|user] [--scroll]
Reads dumps/<slug>.json (Figma frame, RU light), optional dumps/<slug>.kk.json
(list of Kazakh strings in TEXT order) and dumps/<slug>.dark.json (per node
index -> [fills, strokes]) and writes lib/features/figma_gen/screens/<slug>.dart.
Images are expected at assets/images/gen/<hash12>.<ext>; SVG layers are
written to assets/images/gen/<slug>_<n>.svg.
"""
import json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SKIP = {'Status time', 'Home indicator', 'Navigation', 'QR button', 'QR cell'}
SLOT_PREFIX = ('Input / ', 'Slot / ')


def argb(p):
    r, g, b, a = p[1], p[2], p[3], p[4]
    return (round(a * 255) << 24) | (r << 16) | (g << 8) | b


def hexc(v):
    return '0x%08X' % v


def color_expr(light, dark):
    if dark is None or dark == light:
        return 'Color(%s)' % hexc(light)
    return 'gc(context, %s, %s)' % (hexc(light), hexc(dark))


def dq(s):
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$').replace('\n', '\\n') + "'"


def inv_align(m):
    a, b, tx = m[0]
    c, d, ty = m[1]
    det = a * d - b * c
    if abs(det) < 1e-9:
        return (-1, 0), (1, 0)

    def solve(px, py):
        x = (d * (px - tx) - b * (py - ty)) / det
        y = (-c * (px - tx) + a * (py - ty)) / det
        return (round(x * 2 - 1, 4), round(y * 2 - 1, 4))

    return solve(0, 0.5), solve(1, 0.5)


def find_image(h):
    for ext in ('png', 'jpg', 'jpeg', 'webp', 'gif'):
        p = 'assets/images/gen/%s.%s' % (h[:12], ext)
        if os.path.exists(os.path.join(ROOT, p)):
            return p
    MISSING.add(h)
    return 'assets/images/gen/%s.png' % h[:12]


MISSING = set()


def first_paint(paints):
    return paints[0] if paints else None


def fill_parts(paints, dparints):
    """Return (color_expr|None, gradient_expr|None, image_expr|None)."""
    color = grad = image = None
    for i, p in enumerate(paints):
        dk = dparints[i] if dparints and i < len(dparints) else None
        if p[0] == 'S' and color is None and grad is None:
            light = argb(p)
            dark = argb(dk) if dk and dk[0] == 'S' else None
            color = color_expr(light, dark)
        elif p[0] in ('L', 'R') and grad is None and color is None:
            stops = p[1]
            dstops = dk[1] if dk and dk[0] == p[0] else None
            cols = []
            for j, s in enumerate(stops):
                light = argb(['S'] + s[1:])
                dark = argb(['S'] + dstops[j][1:]) if dstops and j < len(dstops) else None
                cols.append(color_expr(light, dark))
            pos = [s[0] for s in stops]
            if p[0] == 'L':
                (bx, by), (ex, ey) = inv_align(p[2])
                grad = 'LinearGradient(begin: Alignment(%s, %s), end: Alignment(%s, %s), colors: [%s], stops: %s)' % (
                    bx, by, ex, ey, ', '.join(cols), pos)
            else:
                grad = 'RadialGradient(radius: 0.5, colors: [%s], stops: %s)' % (', '.join(cols), pos)
        elif p[0] == 'I' and image is None:
            fit = 'BoxFit.contain' if p[2] == 'FIT' else 'BoxFit.cover'
            image = 'DecorationImage(image: AssetImage(%s), fit: %s)' % (dq(find_image(p[1])), fit)
    return color, grad, image


def radius_expr(o, w, h, ellipse=False):
    if ellipse:
        return None
    r = o.get('r')
    if r is None:
        return None
    if isinstance(r, list):
        tl, tr, br, bl = r
        if tl == tr == br == bl:
            r = tl
        else:
            return 'BorderRadius.only(topLeft: Radius.circular(%s), topRight: Radius.circular(%s), bottomRight: Radius.circular(%s), bottomLeft: Radius.circular(%s))' % (tl, tr, br, bl)
    if not r:
        return None
    return 'BorderRadius.circular(%s)' % r


class Gen:
    def __init__(self, slug, dump, kk, dark, nav, scroll):
        self.slug = slug
        self.root = dump['root']
        self.nodes = dump['nodes']
        self.kk = kk or {}
        self.dark = dark or {}
        self.tidx = {}
        n = 0
        for i, row in enumerate(dump['nodes']):
            if row[1] == 'T':
                self.tidx[i] = n
                n += 1
        self.nav = nav
        self.scroll = scroll
        self.svgn = 0
        self.names = {}
        self.textn = 0
        self.slots = []

    def deco(self, idx, o, w, h, ellipse):
        paints = o.get('f', [])
        dk = self.dark.get(str(idx), {})
        color, grad, image = fill_parts(paints, dk.get('f'))
        parts = []
        if color:
            parts.append('color: %s' % color)
        if grad:
            parts.append('gradient: %s' % grad)
        if image:
            parts.append('image: %s' % image)
        strokes = o.get('s')
        if strokes:
            sp = strokes[0]
            sd = (dk.get('s') or [None])[0]
            if sp[0] == 'S':
                parts.append('border: Border.all(color: %s, width: %s)' % (color_expr(argb(sp), argb(sd) if sd and sd[0] == 'S' else None), o.get('sw', 1)))
        rad = radius_expr(o, w, h, ellipse)
        if ellipse:
            if abs(w - h) < 0.6:
                parts.append('shape: BoxShape.circle')
            else:
                parts.append('borderRadius: BorderRadius.all(Radius.elliptical(%s, %s))' % (w / 2, h / 2))
        elif rad:
            parts.append('borderRadius: %s' % rad)
        shadows = []
        for e in o.get('e', []):
            if e[0] == 'D':
                shadows.append('BoxShadow(color: Color(%s), offset: Offset(%s, %s), blurRadius: %s, spreadRadius: %s)' % (
                    hexc(argb(['S', e[1], e[2], e[3], e[4]])), e[5], e[6], e[7], e[8]))
        if shadows:
            parts.append('boxShadow: [%s]' % ', '.join(shadows))
        if not parts:
            return None
        return 'BoxDecoration(%s)' % ', '.join(parts)

    def build_tree(self):
        tree = []
        stack = []
        for idx, n in enumerate(self.nodes):
            d = n[0]
            node = {'idx': idx, 'd': d, 'type': n[1], 'name': n[2], 'x': n[3] if len(n) > 3 else 0, 'y': n[4] if len(n) > 4 else 0,
                    'w': n[5] if len(n) > 5 else 0, 'h': n[6] if len(n) > 6 else 0,
                    'o': n[7] if len(n) > 7 else {}, 'kids': []}
            while stack and stack[-1]['d'] >= d:
                stack.pop()
            if stack:
                stack[-1]['kids'].append(node)
            else:
                tree.append(node)
            stack.append(node)
        return tree

    def emit(self, node, ind):
        pad = '  ' * ind
        o = node['o']
        name = node['name']
        if name in SKIP:
            return None
        x, y, w, h = node['x'], node['y'], node['w'], node['h']
        self.names[name] = self.names.get(name, 0) + 1
        nth = self.names[name]
        tap = "gTap(taps, %s, %d)" % (dq(name), nth)
        opacity = o.get('o', 1)
        op = ', opacity: %s' % opacity if opacity != 1 else ''
        idx = node['idx']
        dk = self.dark.get(str(idx), {})
        t = node['type']
        if 'svg' in o:
            self.svgn += 1
            fn = '%s_%d.svg' % (self.slug, self.svgn)
            with open(os.path.join(ROOT, 'assets/images/gen', fn), 'w') as f:
                f.write(o['svg'])
            return "%sgSvg(context, l: %s, t: %s, w: %s, h: %s, asset: %s, tap: %s%s)" % (
                pad, x, y, w, h, dq('assets/images/gen/' + fn), tap, op)
        if t == 'T' and o.get('t') and o['t'][0] == '\u2039':
            size = o['t'][3]
            asset = 'assets/images/figma_back_bold.svg' if size >= 32 else 'assets/images/figma_back_28.svg'
            dx, dy = (-6, 10) if size >= 32 else (-7, 5.5)
            self.textn += 1
            return "%sgSvg(context, l: %s, t: %s, w: 24, h: 24, asset: %s, tap: %s)" % (pad, x + dx, y + dy, dq(asset), tap)
        if t == 'T' and o.get('t') and o['t'][0] == '\u2713':
            self.textn += 1
            return "%sgSvg(context, l: %s, t: %s, w: 16, h: 16, asset: 'assets/images/figma_check.svg', tap: %s)" % (pad, x + w / 2 - 8, y + h / 2 - 8, tap)
        if t == 'T':
            txt = o['t']
            chars, fam, style, size, lh, ls, al, auto = txt
            weight = {'Regular': 400, 'Medium': 500, 'SemiBold': 600, 'Bold': 700, 'ExtraBold': 800}.get(style, 600)
            fam = 'Rubik' if fam.startswith('Rubik') else 'Nunito'
            kk = self.kk.get(str(self.tidx.get(idx)))
            self.textn += 1
            fills = o.get('f') or [['S', 255, 255, 255, 1]]
            dfill = (dk.get('f') or [None])[0]
            light = argb(fills[0])
            dark = argb(dfill) if dfill and dfill[0] == 'S' else None
            align = {'L': 'TextAlign.left', 'C': 'TextAlign.center', 'R': 'TextAlign.right', 'J': 'TextAlign.left'}[al]
            nowrap = auto == 'W'
            par = node.get('parent')
            if nowrap and al == 'L' and par and abs((x + w / 2) - par['w'] / 2) < 4 and par['w'] > w + 40:
                # Auto-width label centred in its button: keep it centred for any language.
                align = 'TextAlign.center'
            accents = ''
            runs = o.get('runs')
            if runs and len(runs) > 1:
                druns = dk.get('runs')
                base = runs[0][1]
                pairs = []
                for ri, (rt, rp) in enumerate(runs):
                    if rp != base and rp and rp[0] == 'S' and rt.strip():
                        dpaint = druns[ri][1] if druns and ri < len(druns) and druns[ri][1] and druns[ri][1][0] == 'S' else None
                        pairs.append('%s: %s' % (dq(rt.strip()), color_expr(argb(rp), argb(dpaint) if dpaint else None)))
                if pairs:
                    accents = ', accents: {%s}' % ', '.join(pairs)
            return ("%sgText(context, l: %s, t: %s, w: %s, h: %s, ru: %s, kk: %s, family: %s, weight: %s, size: %s, lh: %s, ls: %s, color: %s, align: %s%s%s, tap: %s)" % (
                pad, x, y, w, h, dq(chars), dq(kk) if kk is not None and kk != chars else 'null', dq(fam), weight, size, lh, ls,
                color_expr(light, dark), align, (', nowrap: true' if nowrap else '') + accents + (', single: true' if (not nowrap and not accents and h <= (lh or size * 1.4) * 1.5 and '\n' not in chars) else ''), op, tap))
        if name == 'Photo mosaic':
            tiles = []
            for k in node['kids']:
                paint = (k['o'].get('f') or [None])[0]
                if paint and paint[0] == 'I':
                    tiles.append('GenTile(%s, %s, %s, %s, %s)' % (k['x'], k['y'], k['w'], k['h'], dq(find_image(paint[1]))))
            radius = node['kids'][0]['o'].get('r', 12) if node['kids'] else 12
            return "%sgMosaic(context, l: %s, t: %s, w: %s, h: %s, radius: %s, tiles: [%s])" % (pad, x, y, w, h, radius, ', '.join(tiles))
        ellipse = t == 'EL'
        deco = self.deco(idx, o, w, h, ellipse)
        clip = o.get('k') == 1 or (ellipse and False)
        kids = []
        kid_nodes = []
        for k in node['kids']:
            k['parent'] = node
            e = self.emit(k, ind + 2)
            if e:
                kids.append(e)
                kid_nodes.append(k)
        parts = ['l: %s' % x, 't: %s' % y, 'w: %s' % w, 'h: %s' % h]
        if deco:
            parts.append('deco: %s' % deco)
        if clip:
            parts.append('clip: true')
        if op:
            parts.append('opacity: %s' % opacity)
        parts.append('tap: %s' % tap)
        if kids:
            parts.append('children: [\n%s,\n%s]' % (',\n'.join(kids), pad))
        code = '%sgBox(context, %s)' % (pad, ', '.join(parts))
        if name.startswith(('Radio / ', 'Theme / ')):
            # Choice controls: a runtime widget (GenRadioChoice / GenThemeChip)
            # replaces the static Figma state so the selection can follow the user.
            self.slots.append(name)
            code = "%s(slots[%s] != null ? Positioned(left: %s, top: %s, width: %s, height: %s, child: slots[%s]!) : \n%s)" % (
                pad, dq(name), x, y, w, h, dq(name), code)
        elif name.startswith(SLOT_PREFIX):
            self.slots.append(name)
            texts = [i for i, k in enumerate(kid_nodes) if k['type'] == 'T']
            if texts:
                vi = texts[-1]; vk = kid_nodes[vi]
                bare = [c for i, c in enumerate(kids) if i != vi]
                bare.append("%sPositioned(left: %s, top: %s, width: %s, height: %s, child: slots[%s]!)" % (pad + '    ', vk['x'], vk['y'], vk['w'], vk['h'], dq(name)))
                bparts = [p for p in parts if not p.startswith('children:')]
                bparts.append('children: [\n%s,\n%s]' % (',\n'.join(bare), pad))
                code = "%s(slots[%s] != null ? gBox(context, %s) :\n%s)" % (pad, dq(name), ', '.join(bparts), code)
            else:
                code = "%s(slots[%s] != null ? Positioned(left: %s, top: %s, width: %s, height: %s, child: slots[%s]!) : \n%s)" % (
                    pad, dq(name), x, y, w, h, dq(name), code)
        return code

    def run(self):
        tree = self.build_tree()
        body = []
        for n in tree:
            e = self.emit(n, 4)
            if e:
                body.append(e)
        digits = [n for n in tree if n['name'].startswith('Digit ') and n['name'][6:].isdigit()]
        if len(digits) >= 6:
            x0 = digits[0]['x']; x1 = digits[-1]['x'] + digits[-1]['w']
            body.append("        if (slots['Code'] != null)\n          Positioned(left: %s, top: %s, width: %s, height: %s, child: slots['Code']!)" % (x0, digits[0]['y'], x1 - x0, digits[0]['h']))
        r = self.root
        rf, rg, ri = fill_parts(r.get('f', []), (self.dark.get('root') or {}).get('f'))
        bg = []
        if rf:
            bg.append('color: %s' % rf)
        if rg:
            bg.append('gradient: %s' % rg)
        if ri:
            bg.append('image: %s' % ri)
        cls = self.cls
        bottom = ''
        if self.nav:
            qr = any(n[2] == 'QR button' for n in self.nodes)
            bottom = ", bottom: FigmaRootNavigation(current: %s%s)" % (dq(self.nav), ", onQr: taps['QR'] ?? () {}" if qr else '')
        out = """// GENERATED by tool/figma_gen/gen.py from Figma node %s (%s). Edit the
// generator input, not this file.
// ignore_for_file: prefer_const_constructors, prefer_const_literals_to_create_immutables
import 'package:flutter/material.dart';

%simport '../../../core/figma/figma_gen.dart';

class %s extends StatelessWidget {
  const %s({super.key, this.taps = const {}, this.slots = const {}});

  final Map<String, VoidCallback> taps;
  final Map<String, Widget> slots;

  @override
  Widget build(BuildContext context) {
    return GenScreen(
      background: BoxDecoration(%s),
      height: %s,
      scroll: %s%s,
      children: [
%s,
      ],
    );
  }
}
""" % (r['id'], r['name'].replace('\n', ' '), "import '../../../app/widgets/figma_root_navigation.dart';\n" if self.nav else '', cls, cls, ', '.join(bg), r['h'], 'true' if self.scroll else 'false', bottom, ',\n'.join(body))
        return out


def main():
    args = sys.argv[1:]
    slug, cls = args[0], args[1]
    nav = None
    scroll = '--scroll' in args
    if '--nav' in args:
        nav = args[args.index('--nav') + 1]
    base = os.path.join(ROOT, 'tool/figma_gen/dumps', slug)
    dump = json.load(open(base + '.json'))
    kk = dump.get('kk')
    dark = dump.get('dark')
    g = Gen(slug, dump, kk, dark, nav, scroll)
    g.cls = cls
    code = g.run()
    path = os.path.join(ROOT, 'lib/features/figma_gen/screens', slug + '.dart')
    open(path, 'w').write(code)
    print('wrote', path, 'svgs', g.svgn, 'texts', g.textn, 'slots', g.slots)
    if MISSING:
        print('MISSING_IMAGES', ' '.join(sorted(MISSING)))


if __name__ == '__main__':
    main()
