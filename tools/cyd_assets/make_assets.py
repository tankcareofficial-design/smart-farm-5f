#!/usr/bin/env python3
"""สร้างไอคอนและฟอนต์ไทยของจอ CYD (LVGL 8, RGB565 ไบต์สูงก่อน + alpha / ฟอนต์ 4 bpp)
pip install cairosvg pillow freetype-py fonttools uharfbuzz ; แล้ว: python3 make_assets.py
ฟอนต์: IBM Plex Sans Thai (SIL OFL 1.1, ดู fonts/OFL.txt)
"""
import io, os, freetype, cairosvg
from PIL import Image
from fontTools.ttLib import TTFont

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '../../esp32/SmartFarm_CYD/src/assets')

# ---------- ไอคอน: ขนาดเท่าที่หน้าจอใช้จริง ไม่ย่อขยายตอนรัน ----------
DEV = ['pump', 'drip', 'fan_base', 'fan_blade', 'lamp', 'mist', 'device']
SIZES = {
    45: ['plant', 'thirsty', 'device', 'chart', 'bell', 'bell_quiet', 'weather', 'gear'],
    31: ['plant', 'thirsty', 'device', 'chart', 'bell', 'bell_quiet', 'weather', 'gear', 'phone'],
    33: ['plant', 'thirsty'],
    23: ['wifi', 'soil', 'temp', 'hum', 'tank'],
    22: ['ok', 'tank', 'soil', 'temp'],
    34: ['soil', 'temp', 'hum', 'tank', 'sun', 'power'],
    44: DEV + ['ok', 'tank', 'temp', 'soil', 'bright', 'night', 'show', 'phone', 'wifi', 'box', 'offline'],
    80: DEV, 104: DEV,
    92: ['weather', 'sun', 'moon'], 38: ['sun', 'weather', 'moon'],
    78: ['box', 'phone'], 132: ['plant', 'thirsty'], 26: ['ok', 'tank', 'soil', 'temp'],
    29: ['temp', 'hum', 'soil', 'tank'], 24: ['lock'], 84: ['offline', 'stop'],
}
ALPHA_ONLY = [('back', 22)]


def png(name, size):
    data = cairosvg.svg2png(url=f'{HERE}/icons/{name}.svg', output_width=size, output_height=size)
    return Image.open(io.BytesIO(data)).convert('RGBA')


def icons():
    names, table, total = [], [], 0
    c = ['// สร้างโดย tools/cyd_assets/make_assets.py ห้ามแก้มือ', '#include "assets.h"', '']
    for size, items in sorted(SIZES.items()):
        for n in items:
            im = png(n, size)
            d = []
            for r, g, b, a in im.get_flattened_data():
                v = ((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3)
                d += [v >> 8, v & 255, a] if a else [0, 0, 0]
            total += len(d)
            c.append(f'static const uint8_t d_{n}_{size}[] = {{{",".join(map(str, d))}}};')
            table.append(f'  {{IC_{n.upper()}, {size}, {{{{LV_IMG_CF_TRUE_COLOR_ALPHA, 0, 0, {size}, {size}}}, {len(d)}, d_{n}_{size}}}}},')
            if n not in names:
                names.append(n)
    for n, size in ALPHA_ONLY:
        a = [p[3] for p in png(n, size).get_flattened_data()]
        total += len(a)
        c.append(f'static const uint8_t d_{n}[] = {{{",".join(map(str, a))}}};')
        c.append(f'const lv_img_dsc_t img_{n} = {{{{LV_IMG_CF_ALPHA_8BIT, 0, 0, {size}, {size}}}, {len(a)}, d_{n}}};')
    c += ['', 'const icon_entry_t icon_table[] = {'] + table + ['};', f'const int icon_count = {len(table)};', '']
    open(f'{OUT}/icons.c', 'w').write('\n'.join(c))
    print('icons', len(table), total // 1024, 'KB')
    return names


# ---------- ฟอนต์ ----------
# รูปอักษรไทยที่ต้องสลับตามตัวข้างเคียง (LVGL ไม่จัดวรรณยุกต์ให้) วางไว้ที่ U+F700.. ; ตัวเลือกใช้ใน thai_shape.h
UP = [0xE31, 0xE34, 0xE35, 0xE36, 0xE37, 0xE47, 0xE4D]          # สระบน
TONE = [0xE48, 0xE49, 0xE4A, 0xE4B, 0xE4C]                       # วรรณยุกต์/การันต์
DX = {'n': -61, 'narrow': -211, 'after': -276}
PUA = ([(f'uni{u:04X}.narrow', DX['narrow'], 0) for u in UP]        # F700 สระบนหลัง ป ฝ ฟ
       + [(f'uni{u:04X}.narrow', DX['narrow'], 0) for u in TONE]    # F707 วรรณยุกต์หลัง ป ฝ ฟ
       + [(f'uni{u:04X}.small', DX['n'], 0) for u in TONE]          # F70C วรรณยุกต์เหนือสระบน
       + [(f'uni{u:04X}.small', DX['after'], 0) for u in TONE]      # F711 วรรณยุกต์เหนือสระบน หลัง ป ฝ ฟ
       + [(f'uni{u:04X}.small', DX['n'], 40) for u in TONE]         # F716 วรรณยุกต์เหนือนิคหิต (น้ำ)
       + [('uni0E0D.less', 0, 0), ('uni0E10.less', 0, 0), ('uni0E2C.short', 0, 0)])  # F71B ญ ฐ ฬ
MARK = set(UP + TONE + [0xE38, 0xE39, 0xE3A, 0xE4E])
LATIN = list(range(0x20, 0x7F)) + [0xB0]
THAI = list(range(0xE01, 0xE3B)) + list(range(0xE3F, 0xE5C))
FULL = LATIN + THAI + [0xF700 + i for i in range(len(PUA))] + [0x2026]
NUM = [ord(x) for x in ' -.:%°0123456789']
FONTS = [('Bold', 700, s, FULL) for s in (13, 14, 15, 16, 17, 18, 19, 21)] \
    + [('SemiBold', 600, s, FULL) for s in (13, 14, 15, 16)] \
    + [('Bold', 700, s, FULL) for s in (23, 27, 34)] \
    + [('Bold', 700, s, NUM) for s in (24, 25, 40, 48, 56)]


def font(face_name, weight, size, cps):
    path = f'{HERE}/fonts/{face_name}.ttf'
    tt = TTFont(path)
    cmap, order = tt.getBestCmap(), tt.getReverseGlyphMap()
    asc, desc = tt['hhea'].ascent * size / 1000, -tt['hhea'].descent * size / 1000
    face = freetype.Face(path)
    face.set_char_size(size * 64)
    glyphs, bits, runs = [], bytearray(), []
    for cp in sorted(cps):
        dx = dy = 0
        if cp >= 0xF700:
            name, dx, dy = PUA[cp - 0xF700]
            if name not in order:
                name = name.split('.')[0]
        elif cp in cmap:
            name = cmap[cp]
            if cp in MARK:
                dx = DX['n']
        else:
            continue
        # เลื่อนก่อนวาด เพื่อให้ตำแหน่งวรรณยุกต์ละเอียดกว่า 1 พิกเซล
        face.set_transform(freetype.Matrix(0x10000, 0, 0, 0x10000),
                           freetype.Vector(round(dx * size * 64 / 1000), round(dy * size * 64 / 1000)))
        face.load_glyph(order[name], freetype.FT_LOAD_NO_HINTING | freetype.FT_LOAD_RENDER)
        adv = 0 if (cp in MARK or 0xF700 <= cp < 0xF71B) else face.glyph.linearHoriAdvance / 65536
        g = face.glyph
        b, w, h = g.bitmap, g.bitmap.width, g.bitmap.rows
        raw = b.buffer
        px = [raw[y * b.pitch + x] for y in range(h) for x in range(w)]
        q = [min(15, (v * 15 + 127) // 255) for v in px]
        at = len(bits)
        if len(q) & 1:
            q.append(0)
        bits += bytes((q[i] << 4) | q[i + 1] for i in range(0, len(q), 2))
        glyphs.append((at, round(adv * 16), w, h, g.bitmap_left, g.bitmap_top - h))
        if runs and runs[-1][0] + runs[-1][1] == cp:
            runs[-1][1] += 1
        else:
            runs.append([cp, 1, len(glyphs)])
    n = f'th{weight}_{size}'
    out = [f'static const uint8_t b_{n}[] = {{{",".join(map(str, bits))}}};',
           f'static const lv_font_fmt_txt_glyph_dsc_t g_{n}[] = {{{{0,0,0,0,0,0}},'
           + ','.join('{%d,%d,%d,%d,%d,%d}' % g for g in glyphs) + '};',
           f'static const lv_font_fmt_txt_cmap_t c_{n}[] = {{'
           + ','.join('{%d,%d,%d,NULL,NULL,0,LV_FONT_FMT_TXT_CMAP_FORMAT0_TINY}' % tuple(r) for r in runs) + '};',
           f'static lv_font_fmt_txt_glyph_cache_t k_{n};',
           f'static const lv_font_fmt_txt_dsc_t f_{n} = {{b_{n}, g_{n}, c_{n}, NULL, 0, {len(runs)}, 4, 0, 0, &k_{n}}};',
           f'const lv_font_t {n} = {{lv_font_get_glyph_dsc_fmt_txt, lv_font_get_bitmap_fmt_txt, {round(asc) + round(desc)}, {round(desc)}, LV_FONT_SUBPX_NONE, -1, 1, &f_{n}, NULL}};']
    return n, out, len(bits) + len(glyphs) * 8


def fonts():
    c = ['// สร้างโดย tools/cyd_assets/make_assets.py ห้ามแก้มือ',
         '// Glyphs from IBM Plex Sans Thai, Copyright 2017 IBM Corp., SIL Open Font License 1.1', '#include "assets.h"', '']
    names, total = [], 0
    for f in FONTS:
        n, out, size = font(*f)
        names.append(n)
        c += out
        total += size
    open(f'{OUT}/fonts.c', 'w').write('\n'.join(c) + '\n')
    print('fonts', len(names), total // 1024, 'KB')
    return names


if __name__ == '__main__':
    ic, fo = icons(), fonts()
    h = ['// สร้างโดย tools/cyd_assets/make_assets.py ห้ามแก้มือ', '#pragma once', '#include <lvgl.h>', '#ifdef __cplusplus',
         'extern "C" {', '#endif', 'typedef enum {'] + [f'  IC_{n.upper()},' for n in ic] + ['} icon_id_t;',
         'typedef struct { icon_id_t id; uint8_t size; lv_img_dsc_t img; } icon_entry_t;',
         'extern const icon_entry_t icon_table[];', 'extern const int icon_count;', 'extern const lv_img_dsc_t img_back;']
    h += [f'extern const lv_font_t {n};' for n in fo] + ['#ifdef __cplusplus', '}', '#endif', '']
    open(f'{OUT}/assets.h', 'w').write('\n'.join(h))
