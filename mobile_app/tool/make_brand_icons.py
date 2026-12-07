"""Generate the Boom Bala launcher icons and Play graphics from assets/brand.

The project shipped with the default Flutter icon. Run from mobile_app/:
    python3 tool/make_brand_icons.py        (needs Pillow)
Writes iOS AppIcon files, Android legacy + adaptive icons, the 512 px Play icon
and the 1024x500 feature graphic. Outputs are committed; re-run only to restyle.
"""
import json
import os
from PIL import Image, ImageDraw, ImageFilter

GRAPE_DARK = (77, 27, 163)    # grape700 #4D1BA3
GRAPE = (100, 40, 201)        # grape600 #6428C9
GRAPE_LIGHT = (122, 63, 224)  # grape500 #7A3FE0
SUN = (255, 196, 0)

wave = Image.open('assets/brand/wave.webp').convert('RGBA')
# Head + a little neck, clear of the raised hand (x < 420), with the bottom edge
# faded out so the crop never shows a hard horizontal cut.
HEAD = wave.crop((418, 0, 815, 520))
_fade = Image.new('L', HEAD.size, 255)
_px = _fade.load()
for _y in range(450, HEAD.height):
    _v = int(255 * (HEAD.height - 1 - _y) / (HEAD.height - 451))
    for _x in range(HEAD.width):
        _px[_x, _y] = _v
HEAD.putalpha(Image.composite(HEAD.split()[3], Image.new('L', HEAD.size, 0), _fade))
logo = Image.open('assets/brand/logo.webp').convert('RGBA')
celebrate = Image.open('assets/brand/boom_celebrate.webp').convert('RGBA')


def gradient(size, inner, outer):
    w, h = size
    base = Image.new('RGB', size, outer)
    glow = Image.new('L', size, 0)
    ImageDraw.Draw(glow).ellipse((-w * 0.2, -h * 0.35, w * 1.2, h * 0.95), fill=255)
    glow = glow.filter(ImageFilter.GaussianBlur(w * 0.12))
    base.paste(Image.new('RGB', size, inner), (0, 0), glow)
    return base


def head_on(canvas_size, fraction, bg=None, offset_y=0.0):
    """Mascot head centered in a square; `fraction` = head height / canvas."""
    c = canvas_size
    img = bg.copy().convert('RGBA') if bg else Image.new('RGBA', (c, c), (0, 0, 0, 0))
    h = int(c * fraction)
    w = int(HEAD.width * h / HEAD.height)
    head = HEAD.resize((w, h), Image.LANCZOS)
    img.alpha_composite(head, ((c - w) // 2, int((c - h) / 2 + c * offset_y)))
    return img


def launcher(size):  # full-bleed square for iOS / legacy Android
    return head_on(size, 0.74, gradient((size, size), GRAPE_LIGHT, GRAPE_DARK), 0.02)


def save(img, path, rgb=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    (img.convert('RGB') if rgb else img).save(path, optimize=True)


# iOS (opaque, no alpha)
ios_dir = 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
contents = json.load(open(f'{ios_dir}/Contents.json'))
for item in contents['images']:
    px = round(float(item['size'].split('x')[0]) * int(item['scale'][0]))
    save(launcher(px if px >= 64 else 64).resize((px, px), Image.LANCZOS), f"{ios_dir}/{item['filename']}", rgb=True)

# Android legacy icons
res = 'android/app/src/main/res'
for dpi, px in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
    big = launcher(512).resize((px, px), Image.LANCZOS)
    mask = Image.new('L', (px, px), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, px - 1, px - 1), radius=int(px * 0.22), fill=255)
    out = Image.new('RGBA', (px, px), (0, 0, 0, 0))
    out.paste(big, (0, 0), mask)
    save(out, f'{res}/mipmap-{dpi}/ic_launcher.png')

# Android adaptive icon: 108dp canvas, content inside the central 66 %
for dpi, px in {'mdpi': 108, 'hdpi': 162, 'xhdpi': 216, 'xxhdpi': 324, 'xxxhdpi': 432}.items():
    save(head_on(px, 0.50, None, 0.03), f'{res}/mipmap-{dpi}/ic_launcher_foreground.png')
os.makedirs(f'{res}/mipmap-anydpi-v26', exist_ok=True)
open(f'{res}/mipmap-anydpi-v26/ic_launcher.xml', 'w').write(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <background android:drawable="@color/ic_launcher_background"/>\n'
    '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
    '</adaptive-icon>\n')
open(f'{res}/values/ic_launcher_background.xml', 'w').write(
    '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
    '    <color name="ic_launcher_background">#5A2BB8</color>\n</resources>\n')

# Play Store assets
store = '../docs/release/store/graphics'
save(launcher(512), f'{store}/play_icon_512.png')
fg = gradient((1024, 500), GRAPE_LIGHT, GRAPE_DARK).convert('RGBA')
lg_w = 520
lg = logo.resize((lg_w, int(logo.height * lg_w / logo.width)), Image.LANCZOS)
fg.alpha_composite(lg, (60, (500 - lg.height) // 2))
ch = 440
cm = celebrate.resize((int(celebrate.width * ch / celebrate.height), ch), Image.LANCZOS)
fg.alpha_composite(cm, (1024 - cm.width - 60, 500 - ch + 20 - 30))
save(fg, f'{store}/play_feature_graphic_1024x500.png', rgb=True)
print('ok')
