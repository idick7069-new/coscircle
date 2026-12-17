"""Draw CosCircle's bundled 32×32 work badges using Pillow.

Run python3 tools/works/generate_work_icons.py after editing the catalog.
"""
import csv
import hashlib
from pathlib import Path

from PIL import Image, ImageColor, ImageDraw, ImageFont

from approved_work_icons import APPROVED_ICONS

ROOT = Path(__file__).resolve().parents[2]
SOURCE = Path(__file__).resolve().parent
FONT = ROOT / 'assets/fonts/fusion-pixel-12px-proportional-zh_hant.ttf'
OUTPUT = ROOT / 'assets/work_icons'
DART_CATALOG = ROOT / 'lib/features/works/presentation/work_icon_catalog.g.dart'

# Background, primary object color and highlight.
PALETTES = {
    'amber': ('#e9aa5c', '#b4563d', '#ffdf86'),
    'blue': ('#8ca9df', '#315caa', '#f3c976'),
    'clay': ('#d5a582', '#965944', '#ffcf93'),
    'cyan': ('#86cbd2', '#356d91', '#b8f1e2'),
    'ember': ('#ef9962', '#af4141', '#ffda6c'),
    'forest': ('#9db89a', '#406a58', '#dddf9a'),
    'gold': ('#e8c172', '#a7584c', '#fff0a2'),
    'grass': ('#bed09c', '#547b5b', '#e9e9a1'),
    'indigo': ('#999bd5', '#514a89', '#d4c1ff'),
    'jade': ('#94c4ac', '#3b7668', '#d6ecd3'),
    'lime': ('#bfcb77', '#4f6d51', '#f8ec81'),
    'orchid': ('#c29bd7', '#804a91', '#f5b7da'),
    'peach': ('#edb093', '#ac596a', '#ffd3aa'),
    'red': ('#d89094', '#994456', '#ffb780'),
    'rose': ('#eea6bf', '#a4477a', '#ffd1df'),
    'sky': ('#92c2da', '#4d78a0', '#d9f5ed'),
    'slate': ('#9daabd', '#4d5a77', '#c9e3de'),
    'violet': ('#b3a0dc', '#674782', '#e7d2ff'),
}

# Variants known to refer to an entry in the catalog.
ALIASES = {
    're:zero': 're0',
    're:從零開始的異世界生活': 're0',
    're：從零開始的異世界生活': 're0',
    '排球少年！！': '排球少年',
    '孤獨搖滾': '孤獨搖滾！',
}

def load_symbols():
    symbols = {}
    for line in (SOURCE / 'work-icon-symbols.txt').read_text().splitlines():
        if line and not line.startswith('#'):
            name, commands = line.split(':', 1)
            symbols[name] = [command.split() for command in commands.split(';')]
    return symbols


def draw_symbol(symbols, name, palette):
    image = Image.new('RGBA', (24, 24))
    draw = ImageDraw.Draw(image)
    if name == 'eight':
        font = ImageFont.truetype(str(FONT), 24)
        draw.text((12, 12), '8', font=font, anchor='mm', fill=palette['O'])
        return hard_edges(image)
    for kind, color, *coordinates in symbols[name]:
        values = [int(value) for value in coordinates]
        points = list(zip(values[::2], values[1::2]))
        fill = palette[color]
        outline = palette['O']
        if kind == 'p':
            draw.polygon(points, fill=fill, outline=outline)
        elif kind == 'l':
            draw.line(points, fill=fill, width=2)
        elif kind == 'r':
            draw.rectangle(points, fill=fill, outline=outline)
        elif kind == 'e':
            draw.ellipse(points, fill=fill, outline=outline)
        else:
            raise ValueError(f'Unknown drawing command: {kind}')
    return image


def hard_edges(image):
    alpha = image.getchannel('A').point(lambda value: 255 if value >= 128 else 0)
    image.putalpha(alpha)
    return image


def draw_icon(row, symbols):
    main = row['main']
    if main in APPROVED_ICONS:
        return APPROVED_ICONS[main]()
    background, accent, highlight = PALETTES[row['palette']]
    palette = {'F': '#fff0da', 'A': accent, 'H': highlight, 'O': '#25203a'}
    image = Image.new('RGBA', (32, 32), background)
    if main == 'initial':
        glyph = Image.new('RGBA', image.size)
        ImageDraw.Draw(glyph).text(
            (16, 16), row['name'][0].upper(), fill=palette['O'],
            font=ImageFont.truetype(str(FONT), 24), anchor='mm',
        )
        return Image.alpha_composite(image, hard_edges(glyph)).convert('RGB')

    accent_shape = row['accent']
    primary = draw_symbol(symbols, main, palette)
    image.alpha_composite(primary, (3, 5) if accent_shape else (4, 4))
    if accent_shape:
        detail = draw_symbol(symbols, accent_shape, palette).resize(
            (12, 12), Image.Resampling.NEAREST,
        )
        # Clear a solid outline behind the companion shape for small-size legibility.
        mask = detail.getchannel('A')
        solid = Image.new('RGBA', detail.size, background)
        solid.putalpha(mask)
        for offset_x, offset_y in ((-1, 0), (1, 0), (0, 1), (0, -1)):
            image.alpha_composite(solid, (19 + offset_x, 2 + offset_y))
        image.alpha_composite(detail, (19, 2))
    return image.convert('RGB')


def dart_string(value):
    return "'" + value.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$') + "'"


def main():
    symbols = load_symbols()
    with (SOURCE / 'work-icon-catalog.tsv').open() as catalog:
        rows = list(csv.DictReader(catalog, delimiter='\t', restval=''))
    OUTPUT.mkdir(exist_ok=True)
    lookup = {}
    art_keys = {}
    for row in rows:
        name = row['name'].strip().lower()
        assert name not in lookup, name
        image = draw_icon(row, symbols)
        assert image.size == (32, 32), name
        # Identical images such as FF7 and Final Fantasy VII can share one asset.
        key = hashlib.sha256(image.tobytes()).hexdigest()[:16]
        lookup[name] = key
        if key not in art_keys:
            art_keys[key] = name
            image.save(OUTPUT / f'{key}.png', optimize=True)
    for alias, canonical in ALIASES.items():
        lookup.setdefault(alias, lookup[canonical])
    entries = ''.join(
        f'  {dart_string(name)}: {dart_string(key)},\n'
        for name, key in sorted(lookup.items())
    )
    DART_CATALOG.write_text(
        '// Generated by tools/works/generate_work_icons.py.\n'
        'const workIconAssetKeys = <String, String>{\n' + entries + '};\n'
    )
    print(f'{len(rows)} works, {len(art_keys)} unique PNGs, {len(lookup)} lookup names')


if __name__ == '__main__':
    main()
