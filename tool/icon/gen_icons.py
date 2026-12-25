"""Generates original Tick and Task app icons for Android and Windows.

Uses crisp 4x supersampled geometry matching AppTheme colors:
- Primary cobalt gradient backdrop (#1E7ADC -> #0D47A1)
- Minimalist white calendar card with binder tabs, bold cobalt checkmark,
  and a warm orange (#F25C19) Today accent badge at the top-right corner.

Outputs:
- tool/icon/app_icon.png (512x512 preview / README logo)
- android/app/src/main/res/mipmap-{mdpi..xxxhdpi}/ic_launcher{,_round,_foreground}.png
- android/app/src/main/res/mipmap-anydpi-v26/ic_launcher{,_round}.xml
- android/app/src/main/res/values/ic_launcher_background.xml
- windows/runner/resources/app_icon.ico

Run from anywhere:
    python3 tool/icon/gen_icons.py   (requires Pillow)
"""

from __future__ import annotations

import math
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
RES = ROOT / 'android/app/src/main/res'
DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}

# Brand palette (matches lib/app/theme.dart)
BG_TOP = (0x1E, 0x7A, 0xDC)
BG_BOTTOM = (0x0D, 0x47, 0xA1)
BG_HEX = '#1565C0'
WHITE = (255, 255, 255, 255)
CARD_WHITE = (252, 253, 255, 255)
HEADER_TINT = (0xDF, 0xEC, 0xFC, 255)
CHECK_BLUE = (0x15, 0x65, 0xC0, 255)
ACCENT_ORANGE = (0xF2, 0x5C, 0x19, 255)
SHADOW_RGBA = (0x06, 0x24, 0x56, 70)


def make_gradient(size: int) -> Image.Image:
    """Create a smooth vertical brand-blue gradient canvas."""
    img = Image.new('RGBA', (size, size))
    px = img.load()
    for y in range(size):
        t = y / max(1, size - 1)
        r_base = BG_TOP[0] + (BG_BOTTOM[0] - BG_TOP[0]) * t
        g_base = BG_TOP[1] + (BG_BOTTOM[1] - BG_TOP[1]) * t
        b_base = BG_TOP[2] + (BG_BOTTOM[2] - BG_TOP[2]) * t
        for x in range(size):
            d = (x / max(1, size - 1) - 0.5) * 0.12
            r = max(0, min(255, round(r_base - d * 28)))
            g = max(0, min(255, round(g_base - d * 24)))
            b = max(0, min(255, round(b_base - d * 16)))
            px[x, y] = (r, g, b, 255)
    return img


def draw_thick_round_segment(
    draw: ImageDraw.ImageDraw,
    p1: tuple[float, float],
    p2: tuple[float, float],
    width: float,
    color: tuple[int, int, int, int],
) -> None:
    """Draw a line segment with circular end caps."""
    r = width / 2.0
    x1, y1 = p1
    x2, y2 = p2
    dx, dy = x2 - x1, y2 - y1
    length = math.hypot(dx, dy)
    if length > 0:
        nx, ny = -dy / length * r, dx / length * r
        poly = [
            (x1 + nx, y1 + ny),
            (x2 + nx, y2 + ny),
            (x2 - nx, y2 - ny),
            (x1 - nx, y1 - ny),
        ]
        draw.polygon(poly, fill=color)
    draw.ellipse((x1 - r, y1 - r, x1 + r, y1 + r), fill=color)
    draw.ellipse((x2 - r, y2 - r, x2 + r, y2 + r), fill=color)


def draw_mark(canvas: Image.Image, center: float, span: float) -> Image.Image:
    """Composite the calendar-card + checkmark + orange Today badge emblem."""
    overlay = Image.new('RGBA', canvas.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)

    # Card proportions (slight shift left-down to balance the top-right badge)
    card_w = span * 0.76
    card_h = span * 0.72
    cx_card = center - span * 0.015
    left = cx_card - card_w / 2
    right = cx_card + card_w / 2
    top = center - card_h / 2 + span * 0.055
    bottom = top + card_h
    radius = span * 0.145

    # Soft drop shadow behind card (alpha-composited cleanly)
    sh_off = span * 0.042
    draw.rounded_rectangle(
        (left, top + sh_off, right, bottom + sh_off),
        radius=radius,
        fill=SHADOW_RGBA,
    )
    canvas = Image.alpha_composite(canvas, overlay)

    # Main opaque shapes layer
    shapes = Image.new('RGBA', canvas.size, (0, 0, 0, 0))
    sdraw = ImageDraw.Draw(shapes)

    # Two minimal top binder tabs
    pin_w = span * 0.092
    pin_h = span * 0.165
    pin_r = pin_w / 2
    pin_y0 = top - pin_h * 0.46
    pin_y1 = top + pin_h * 0.54
    for px_offset in (-card_w * 0.24, card_w * 0.24):
        cx = cx_card + px_offset
        sdraw.rounded_rectangle(
            (cx - pin_w / 2, pin_y0, cx + pin_w / 2, pin_y1),
            radius=pin_r,
            fill=WHITE,
        )

    # White calendar card body
    sdraw.rounded_rectangle(
        (left, top, right, bottom),
        radius=radius,
        fill=CARD_WHITE,
    )

    # Crisp tinted top header strip clipped to card
    header_h = card_h * 0.23
    header_mask = Image.new('L', canvas.size, 0)
    hm_draw = ImageDraw.Draw(header_mask)
    hm_draw.rounded_rectangle((left, top, right, bottom), radius=radius, fill=255)
    hm_draw.rectangle((0, top + header_h, canvas.width, canvas.height), fill=0)
    header_layer = Image.new('RGBA', canvas.size, HEADER_TINT)
    shapes.paste(header_layer, (0, 0), header_mask)

    # Re-create draw after paste
    sdraw = ImageDraw.Draw(shapes)

    # Bold cobalt checkmark centered in the card body below the header
    body_top = top + header_h
    body_mid_y = (body_top + bottom) / 2
    stroke = span * 0.118

    p_start = (cx_card - card_w * 0.24, body_mid_y + card_h * 0.015)
    p_knee = (cx_card - card_w * 0.055, body_mid_y + card_h * 0.18)
    p_end = (cx_card + card_w * 0.255, body_mid_y - card_h * 0.16)

    draw_thick_round_segment(sdraw, p_start, p_knee, stroke, CHECK_BLUE)
    draw_thick_round_segment(sdraw, p_knee, p_end, stroke, CHECK_BLUE)

    # Floating warm-orange Today badge at the top-right corner of the card,
    # with a clean white halo separating it from the card edge.
    badge_cx = right - card_w * 0.02
    badge_cy = top + card_h * 0.04
    halo_r = span * 0.125
    dot_r = span * 0.088
    sdraw.ellipse(
        (badge_cx - halo_r, badge_cy - halo_r, badge_cx + halo_r, badge_cy + halo_r),
        fill=WHITE,
    )
    sdraw.ellipse(
        (badge_cx - dot_r, badge_cy - dot_r, badge_cx + dot_r, badge_cy + dot_r),
        fill=ACCENT_ORANGE,
    )

    return Image.alpha_composite(canvas, shapes)


def render_full_icon(size: int, padding_ratio: float = 0.78) -> Image.Image:
    """Render full square icon with supersampling."""
    ss = max(512, size * 4)
    img = make_gradient(ss)
    img = draw_mark(img, center=ss / 2, span=ss * padding_ratio)
    return img.resize((size, size), Image.LANCZOS)


def render_adaptive_foreground(size: int) -> Image.Image:
    """Render Android adaptive foreground (emblem inside the safe 66/108 zone)."""
    ss = max(512, size * 4)
    img = make_gradient(ss)
    img = draw_mark(img, center=ss / 2, span=ss * 0.53)
    return img.resize((size, size), Image.LANCZOS)


def masked(img: Image.Image, radius: float) -> Image.Image:
    """Clip image corners to `radius` (half the side produces a circle)."""
    big = 4
    mask = Image.new('L', (img.width * big, img.height * big), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, mask.width - 1, mask.height - 1),
        radius * big,
        fill=255,
    )
    out = img.convert('RGBA')
    out.putalpha(mask.resize(img.size, Image.LANCZOS))
    return out


def main() -> None:
    # 1. Canonical 512x512 preview logo (for README / docs)
    preview = masked(render_full_icon(512), 512 * 0.22)
    preview.save(ROOT / 'tool/icon/app_icon.png', optimize=True)

    # 2. Android mipmaps (square, round, adaptive foreground)
    for name, scale in DENSITIES.items():
        d = RES / f'mipmap-{name}'
        d.mkdir(parents=True, exist_ok=True)
        side = round(48 * scale)
        base = render_full_icon(side)
        masked(base, side * 0.20).save(d / 'ic_launcher.png', optimize=True)
        masked(base, side / 2).save(d / 'ic_launcher_round.png', optimize=True)
        fg = round(108 * scale)
        render_adaptive_foreground(fg).save(
            d / 'ic_launcher_foreground.png',
            optimize=True,
        )

    # 3. Android adaptive XML & background color
    anydpi = RES / 'mipmap-anydpi-v26'
    anydpi.mkdir(exist_ok=True)
    adaptive = (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<!-- Generated by tool/icon/gen_icons.py. -->\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background" />\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
        '</adaptive-icon>\n'
    )
    for n in ('ic_launcher', 'ic_launcher_round'):
        (anydpi / f'{n}.xml').write_text(adaptive, encoding='utf-8')

    bg_xml = (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<resources>\n'
        '    <!-- Brand primary blue behind the adaptive icon foreground. -->\n'
        f'    <color name="ic_launcher_background">{BG_HEX}</color>\n'
        '</resources>\n'
    )
    (RES / 'values' / 'ic_launcher_background.xml').write_text(
        bg_xml,
        encoding='utf-8',
    )

    # 4. Windows multi-resolution ICO
    ico_base = masked(render_full_icon(256), 256 * 0.20)
    ico_base.save(
        ROOT / 'windows/runner/resources/app_icon.ico',
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)],
    )
    print('Original Tick and Task icons generated successfully.')


if __name__ == '__main__':
    main()
