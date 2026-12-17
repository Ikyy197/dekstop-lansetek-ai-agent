"""Render preview PNG dari file .pptx (perkiraan, untuk QA layout).

Bukan pengganti PowerPoint: tujuannya hanya memeriksa teks meluber, gambar
keluar slide, atau tumpang tindih yang jelas. Kalau ada kotak teks yang
diperkirakan luber, skrip mencetak peringatan.

Jalankan:
    python docs/presentation/preview_deck.py
"""

import io
import re
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont
from pptx import Presentation
from pptx.enum.shapes import MSO_SHAPE, MSO_SHAPE_TYPE
from pptx.enum.text import PP_ALIGN

HERE = Path(__file__).resolve().parent
SRC = HERE / "Lensetek-Edge-AI-Desktop.pptx"
OUT = HERE / "preview"

DPI = 120
EMU_PER_INCH = 914400
FONT_REG = "C:/Windows/Fonts/segoeui.ttf"
FONT_BOLD = "C:/Windows/Fonts/segoeuib.ttf"
FONT_MONO = "C:/Windows/Fonts/consola.ttf"

WHITE = (242, 245, 247)
WARNINGS = []


def px(emu):
    return int(round(emu / EMU_PER_INCH * DPI))


def rgb_of(color_format, fallback=None):
    try:
        rgb = color_format.rgb
        return (rgb[0], rgb[1], rgb[2])
    except Exception:
        return fallback


def fill_of(shape):
    try:
        if shape.fill.type is None:
            return None
        return rgb_of(shape.fill.fore_color)
    except Exception:
        return None


def line_of(shape):
    try:
        if shape.line.fill.type is None:
            return None
        return rgb_of(shape.line.color)
    except Exception:
        return None


_FONT_CACHE = {}


def load_font(size_pt, bold=False, mono=False):
    key = (round(size_pt, 1), bold, mono)
    if key in _FONT_CACHE:
        return _FONT_CACHE[key]
    px_size = max(6, int(round(size_pt * DPI / 72)))
    path = FONT_MONO if mono else (FONT_BOLD if bold else FONT_REG)
    try:
        font = ImageFont.truetype(path, px_size)
    except Exception:
        font = ImageFont.load_default()
    _FONT_CACHE[key] = font
    return font


def style_of(run):
    size = run.font.size.pt if run.font.size else 18
    bold = bool(run.font.bold)
    mono = (run.font.name or "").lower().startswith("consolas")
    color = rgb_of(run.font.color, WHITE)
    return load_font(size, bold, mono), color, size


def layout_paragraph(draw, para, max_width):
    """Pecah satu paragraf (banyak run) menjadi baris-baris token bergaya."""
    tokens = []
    for run in para.runs:
        if not run.text:
            continue
        font, color, size = style_of(run)
        for tok in re.findall(r"\S+|\s+", run.text):
            tokens.append((tok, font, color, size))

    lines, current, current_w = [], [], 0.0
    for tok, font, color, size in tokens:
        width = draw.textlength(tok, font=font)
        if tok.isspace():
            if current:
                current.append((tok, font, color, size))
                current_w += width
            continue
        if current_w + width > max_width and current:
            while current and current[-1][0].isspace():
                current_w -= draw.textlength(current[-1][0], font=current[-1][1])
                current.pop()
            lines.append(current)
            current, current_w = [], 0.0
        current.append((tok, font, color, size))
        current_w += width
    while current and current[-1][0].isspace():
        current.pop()
    if current or not lines:
        lines.append(current)
    return lines


def line_width(draw, line):
    return sum(draw.textlength(tok, font=font) for tok, font, _, _ in line)


def draw_text_frame(draw, frame, left, top, width, height, label="", clip=True):
    y = top
    for para in frame.paragraphs:
        if not para.runs:
            continue
        lines = layout_paragraph(draw, para, max(10, width))
        for line in lines:
            if not line:
                y += int(round(10 * DPI / 72))
                continue
            line_h = max(int(round(size * DPI / 72 * 1.32)) for _, _, _, size in line)
            total_w = line_width(draw, line)
            align = para.alignment
            if align == PP_ALIGN.CENTER:
                x = left + (width - total_w) / 2
            elif align == PP_ALIGN.RIGHT:
                x = left + width - total_w
            else:
                x = left
            for tok, font, color, _ in line:
                draw.text((x, y), tok, font=font, fill=color)
                x += draw.textlength(tok, font=font)
            y += line_h
        if para.space_after:
            y += int(round(para.space_after.pt * DPI / 72))

    if clip and height and y - top > height + int(0.32 * DPI):
        WARNINGS.append(
            f"{label}: teks butuh {round((y - top) / DPI, 2)} in, kotak {round(height / DPI, 2)} in"
        )
    return y


def draw_table(draw, shape):
    table = shape.table
    left, top = px(shape.left), px(shape.top)
    y = top
    for row in table.rows:
        row_h = px(row.height)
        x = left
        for c, cell in enumerate(row.cells):
            cell_w = px(table.columns[c].width)
            fill = rgb_of(cell.fill, (23, 29, 34))
            draw.rectangle([x, y, x + cell_w, y + row_h], fill=fill,
                           outline=(44, 54, 61))
            para = cell.text_frame.paragraphs[0] if cell.text_frame.paragraphs else None
            if para and para.runs:
                run = para.runs[0]
                font, color, size = style_of(run)
                text = cell.text
                tw = draw.textlength(text, font=font)
                tx = x + int(0.14 * DPI) if c == 0 else x + (cell_w - tw) / 2
                draw.text((tx, y + row_h / 2 - size * DPI / 72 * 0.62), text,
                          font=font, fill=color)
            x += cell_w
        y += row_h


def draw_autoshape(draw, shape, left, top, width, height):
    fill = fill_of(shape)
    outline = line_of(shape)
    try:
        kind = shape.auto_shape_type
    except Exception:
        kind = None
    lw = 2 if outline else 0

    if kind == MSO_SHAPE.OVAL:
        draw.ellipse([left, top, left + width, top + height], fill=fill,
                     outline=outline, width=lw)
    elif kind == MSO_SHAPE.LIGHTNING_BOLT:
        # Perkiraan bentuk kilat agar posisi bisa diperiksa.
        pts = [(0.58, 0.02), (0.12, 0.58), (0.44, 0.58), (0.34, 0.98),
               (0.88, 0.38), (0.54, 0.38)]
        poly = [(left + x * width, top + y * height) for x, y in pts]
        draw.polygon(poly, fill=fill)
    elif kind == MSO_SHAPE.RIGHT_ARROW:
        shaft = 0.34
        head = 0.62
        poly = [
            (left, top + height * (0.5 - shaft / 2)),
            (left + width * head, top + height * (0.5 - shaft / 2)),
            (left + width * head, top),
            (left + width, top + height / 2),
            (left + width * head, top + height),
            (left + width * head, top + height * (0.5 + shaft / 2)),
            (left, top + height * (0.5 + shaft / 2)),
        ]
        draw.polygon(poly, fill=fill)
    elif fill or outline:
        draw.rounded_rectangle([left, top, left + width, top + height],
                               radius=int(min(width, height) * 0.12),
                               fill=fill, outline=outline, width=lw)


def render(prs, index):
    slide = prs.slides[index]
    w, h = px(prs.slide_width), px(prs.slide_height)
    image = Image.new("RGB", (w, h), (15, 19, 22))
    draw = ImageDraw.Draw(image)

    bg = rgb_of(slide.background.fill.fore_color)
    if bg:
        draw.rectangle([0, 0, w, h], fill=bg)

    for order, shape in enumerate(slide.shapes):
        left, top = px(shape.left), px(shape.top)
        width, height = px(shape.width), px(shape.height)
        label = f"slide {index + 1} shape#{order}"

        if shape.shape_type == MSO_SHAPE_TYPE.PICTURE:
            picture = Image.open(io.BytesIO(shape.image.blob)).convert("RGB")
            picture = picture.resize((max(1, width), max(1, height)))
            image.paste(picture, (left, top))
            continue

        if getattr(shape, "has_table", False):
            draw_table(draw, shape)
            continue

        if shape.shape_type == MSO_SHAPE_TYPE.AUTO_SHAPE:
            draw_autoshape(draw, shape, left, top, width, height)

        if shape.has_text_frame:
            # Teks di dalam autoshape dianggap berlabel tombol/kotak: tanpa cek luber.
            is_box = shape.shape_type == MSO_SHAPE_TYPE.TEXT_BOX
            draw_text_frame(draw, shape.text_frame, left, top, width, height,
                            label=label, clip=is_box)

    image.save(OUT / f"slide-{index + 1:02d}.png")


def main():
    OUT.mkdir(exist_ok=True)
    WARNINGS.clear()
    prs = Presentation(str(SRC))
    for i in range(len(prs.slides)):
        render(prs, i)
    print(f"OK: {len(prs.slides)} preview -> {OUT}")
    if WARNINGS:
        print(f"PERINGATAN ({len(WARNINGS)}):")
        for warning in WARNINGS:
            print("  -", warning)
    else:
        print("Tidak ada teks yang diperkirakan meluber.")


if __name__ == "__main__":
    main()
