"""Membangun deck presentasi singkat proyek Lensetek Edge AI Agent Desktop.

Jalankan:
    python docs/presentation/build_deck.py

Menghasilkan: docs/presentation/Lensetek-Edge-AI-Desktop.pptx
"""

from pathlib import Path

from pptx import Presentation
from pptx.dml.color import RGBColor
from pptx.enum.shapes import MSO_SHAPE
from pptx.enum.text import MSO_ANCHOR, PP_ALIGN
from pptx.util import Emu, Inches, Pt

HERE = Path(__file__).resolve().parent
ASSETS = HERE / "assets"
OUT = HERE / "Lensetek-Edge-AI-Desktop.pptx"

# ---------------------------------------------------------------- palet warna
BG = RGBColor(0x0F, 0x13, 0x16)
PANEL = RGBColor(0x17, 0x1D, 0x22)
PANEL_2 = RGBColor(0x21, 0x29, 0x2F)
ACCENT = RGBColor(0x19, 0xC3, 0x7D)
BLUE = RGBColor(0x2F, 0x80, 0xED)
WHITE = RGBColor(0xF2, 0xF5, 0xF7)
MUTED = RGBColor(0x9A, 0xA5, 0xAE)
AMBER = RGBColor(0xF2, 0xC9, 0x4C)
RED = RGBColor(0xEB, 0x57, 0x57)

FONT = "Segoe UI"
MONO = "Consolas"

W = Inches(13.333)
H = Inches(7.5)


def new_slide(prs):
    slide = prs.slides.add_slide(prs.slide_layouts[6])
    bg = slide.background.fill
    bg.solid()
    bg.fore_color.rgb = BG
    return slide


def text(slide, value, left, top, width, height, size=18, bold=False,
         color=WHITE, align=PP_ALIGN.LEFT, font=FONT, spacing=1.15,
         anchor=MSO_ANCHOR.TOP):
    box = slide.shapes.add_textbox(left, top, width, height)
    frame = box.text_frame
    frame.word_wrap = True
    frame.vertical_anchor = anchor
    frame.margin_left = 0
    frame.margin_right = 0
    frame.margin_top = 0
    frame.margin_bottom = 0
    for index, line in enumerate(value.split("\n")):
        para = frame.paragraphs[0] if index == 0 else frame.add_paragraph()
        para.alignment = align
        para.line_spacing = spacing
        run = para.add_run()
        run.text = line
        run.font.size = Pt(size)
        run.font.bold = bold
        run.font.color.rgb = color
        run.font.name = font
    return box


def bullets(slide, items, left, top, width, size=16, gap=12, bullet="▪"):
    box = slide.shapes.add_textbox(left, top, width, Inches(4.6))
    frame = box.text_frame
    frame.word_wrap = True
    frame.margin_left = 0
    frame.margin_right = 0
    frame.margin_top = 0
    frame.margin_bottom = 0
    for index, item in enumerate(items):
        para = frame.paragraphs[0] if index == 0 else frame.add_paragraph()
        para.line_spacing = 1.2
        para.space_after = Pt(gap)
        if bullet:
            mark = para.add_run()
            mark.text = bullet + "   "
            mark.font.size = Pt(size)
            mark.font.color.rgb = ACCENT
            mark.font.name = FONT
        head, _, rest = item.partition("|")
        if rest:
            run = para.add_run()
            run.text = head
            run.font.size = Pt(size)
            run.font.bold = True
            run.font.color.rgb = WHITE
            run.font.name = FONT
            tail = para.add_run()
            tail.text = " " + rest.lstrip()
            tail.font.size = Pt(size)
            tail.font.color.rgb = MUTED
            tail.font.name = FONT
        else:
            run = para.add_run()
            run.text = head
            run.font.size = Pt(size)
            run.font.color.rgb = WHITE
            run.font.name = FONT
    return box


def panel(slide, left, top, width, height, color=PANEL, radius=True):
    shape = slide.shapes.add_shape(
        MSO_SHAPE.ROUNDED_RECTANGLE if radius else MSO_SHAPE.RECTANGLE,
        left, top, width, height,
    )
    shape.fill.solid()
    shape.fill.fore_color.rgb = color
    shape.line.color.rgb = RGBColor(0x2C, 0x36, 0x3D)
    shape.line.width = Pt(1)
    shape.shadow.inherit = False
    if radius:
        shape.adjustments[0] = 0.06
    return shape


def box_label(slide, label, sub, left, top, width, height,
              fill=PANEL_2, border=RGBColor(0x2C, 0x36, 0x3D), accent=ACCENT):
    shape = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE,
                                   left, top, width, height)
    shape.fill.solid()
    shape.fill.fore_color.rgb = fill
    shape.line.color.rgb = border
    shape.line.width = Pt(1.25)
    shape.shadow.inherit = False
    shape.adjustments[0] = 0.1

    frame = shape.text_frame
    frame.word_wrap = True
    frame.vertical_anchor = MSO_ANCHOR.MIDDLE
    frame.margin_left = Emu(91440 // 2)
    frame.margin_right = Emu(91440 // 2)

    para = frame.paragraphs[0]
    para.alignment = PP_ALIGN.CENTER
    run = para.add_run()
    run.text = label
    run.font.size = Pt(14)
    run.font.bold = True
    run.font.color.rgb = accent
    run.font.name = FONT

    if sub:
        para2 = frame.add_paragraph()
        para2.alignment = PP_ALIGN.CENTER
        run2 = para2.add_run()
        run2.text = sub
        run2.font.size = Pt(11)
        run2.font.color.rgb = MUTED
        run2.font.name = FONT
    return shape


def arrow(slide, left, top, width=Inches(0.34), height=Inches(0.22),
          color=MUTED):
    shape = slide.shapes.add_shape(MSO_SHAPE.RIGHT_ARROW,
                                   left, top, width, height)
    shape.fill.solid()
    shape.fill.fore_color.rgb = color
    shape.line.fill.background()
    shape.shadow.inherit = False
    return shape


def header(slide, kicker, title, number=None):
    text(slide, kicker.upper(), Inches(0.85), Inches(0.62), Inches(9),
         Inches(0.3), size=12, bold=True, color=ACCENT)
    text(slide, title, Inches(0.85), Inches(0.95), Inches(10.8),
         Inches(0.75), size=32, bold=True)
    line = slide.shapes.add_shape(MSO_SHAPE.RECTANGLE, Inches(0.85),
                                  Inches(1.72), Inches(0.75), Pt(3))
    line.fill.solid()
    line.fill.fore_color.rgb = ACCENT
    line.line.fill.background()
    line.shadow.inherit = False
    if number is not None:
        text(slide, f"{number:02d}", Inches(11.85), Inches(0.62), Inches(0.7),
             Inches(0.4), size=14, bold=True, color=RGBColor(0x3E, 0x4A, 0x53),
             align=PP_ALIGN.RIGHT, font=MONO)


def table(slide, rows, left, top, width, col_widths, row_height=Inches(0.52)):
    shape = slide.shapes.add_table(len(rows), len(rows[0]), left, top, width,
                                   row_height * len(rows))
    tbl = shape.table
    tbl.first_row = True
    tbl.horz_banding = False
    for index, value in enumerate(col_widths):
        tbl.columns[index].width = value
    for r, row in enumerate(rows):
        tbl.rows[r].height = row_height
        for c, value in enumerate(row):
            cell = tbl.cell(r, c)
            cell.text = str(value)
            cell.fill.solid()
            cell.fill.fore_color.rgb = PANEL if r else PANEL_2
            cell.margin_left = Inches(0.14)
            cell.margin_right = Inches(0.1)
            cell.margin_top = Inches(0.04)
            cell.margin_bottom = Inches(0.04)
            cell.vertical_anchor = MSO_ANCHOR.MIDDLE
            for para in cell.text_frame.paragraphs:
                para.alignment = PP_ALIGN.LEFT if c == 0 else PP_ALIGN.CENTER
                for run in para.runs:
                    run.font.size = Pt(13 if r else 12)
                    run.font.bold = r == 0 or c == 0
                    run.font.name = FONT
                    run.font.color.rgb = ACCENT if r == 0 else WHITE
    return tbl


# --------------------------------------------------------------------- slides
def slide_title(prs):
    slide = new_slide(prs)

    glow = slide.shapes.add_shape(MSO_SHAPE.OVAL, Inches(9.4), Inches(-1.6),
                                  Inches(6.2), Inches(6.2))
    glow.fill.solid()
    glow.fill.fore_color.rgb = RGBColor(0x10, 0x3A, 0x2C)
    glow.line.fill.background()
    glow.shadow.inherit = False

    logo = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE, Inches(0.85),
                                  Inches(1.55), Inches(0.78), Inches(0.78))
    logo.fill.gradient()
    logo.fill.gradient_angle = 45
    stops = logo.fill.gradient_stops
    stops[0].color.rgb = ACCENT
    stops[1].color.rgb = BLUE
    logo.line.fill.background()
    logo.shadow.inherit = False
    logo.adjustments[0] = 0.22

    # Bentuk kilat digambar sebagai autoshape (bukan emoji) agar pasti ter-render.
    bolt = slide.shapes.add_shape(MSO_SHAPE.LIGHTNING_BOLT, Inches(1.0),
                                  Inches(1.7), Inches(0.5), Inches(0.5))
    bolt.fill.solid()
    bolt.fill.fore_color.rgb = RGBColor(0x0B, 0x0F, 0x12)
    bolt.line.fill.background()
    bolt.shadow.inherit = False

    text(slide, "LENSETEK EDGE AI AGENT", Inches(1.85), Inches(1.72),
         Inches(7.5), Inches(0.4), size=15, bold=True, color=ACCENT)
    text(slide, "Aplikasi Desktop", Inches(1.85), Inches(2.0), Inches(7.5),
         Inches(0.4), size=13, color=MUTED)

    text(slide, "Asisten AI Otonom\n100% Lokal", Inches(0.85), Inches(2.75),
         Inches(8.6), Inches(1.9), size=52, bold=True, spacing=1.02)

    text(slide,
         "Dari harness Python berbasis browser menjadi aplikasi desktop native\n"
         "Flutter + Dart dengan engine llama.cpp sebagai sidecar.",
         Inches(0.85), Inches(4.72), Inches(8.3), Inches(0.9), size=16,
         color=MUTED, spacing=1.35)

    chips = [("Flutter 3.41", ACCENT), ("llama.cpp", BLUE),
             ("Model 3B Q4_K_M", ACCENT), ("Offline", AMBER)]
    x = Inches(0.85)
    for label, color in chips:
        chip = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE, x,
                                      Inches(5.95), Inches(1.95), Inches(0.42))
        chip.fill.solid()
        chip.fill.fore_color.rgb = PANEL
        chip.line.color.rgb = RGBColor(0x2C, 0x36, 0x3D)
        chip.shadow.inherit = False
        chip.adjustments[0] = 0.35
        frame = chip.text_frame
        frame.vertical_anchor = MSO_ANCHOR.MIDDLE
        frame.paragraphs[0].alignment = PP_ALIGN.CENTER
        run = frame.paragraphs[0].add_run()
        run.text = label
        run.font.size = Pt(11)
        run.font.bold = True
        run.font.color.rgb = color
        run.font.name = FONT
        x += Inches(2.12)

    text(slide, "Ikyy197   ·   Desember 2026", Inches(0.85), Inches(6.72),
         Inches(6), Inches(0.35), size=12, color=MUTED)
    return slide


def slide_background(prs):
    slide = new_slide(prs)
    header(slide, "Latar belakang", "Masalah yang ingin diselesaikan", 1)

    panel(slide, Inches(0.85), Inches(2.05), Inches(5.7), Inches(4.4))
    text(slide, "SEBELUM", Inches(1.2), Inches(2.32), Inches(3), Inches(0.3),
         size=11, bold=True, color=RED)
    bullets(slide, [
        "UI berbasis browser|— harness asli berjalan di port 3000 dan dibuka lewat web",
        "Dua bahasa|Python untuk agent, HTML/JS untuk tampilan",
        "Distribusi rumit|butuh Python, venv, dan browser di mesin pengguna",
        "Tanpa integrasi OS|tidak ada window native, tray, atau drag-and-drop file",
    ], Inches(1.2), Inches(2.75), Inches(5.05), size=14, gap=14)

    panel(slide, Inches(6.85), Inches(2.05), Inches(5.65), Inches(4.4),
          color=RGBColor(0x12, 0x2A, 0x22))
    text(slide, "TARGET", Inches(7.2), Inches(2.32), Inches(3), Inches(0.3),
         size=11, bold=True, color=ACCENT)
    bullets(slide, [
        "Satu aplikasi desktop|satu file .exe, tanpa browser",
        "100% offline|tidak ada data yang keluar dari mesin",
        "Agent yang benar-benar bekerja|bisa membaca, menulis, dan menjalankan perintah",
        "Cepat|token pertama di bawah 3 detik pada model 3B",
    ], Inches(7.2), Inches(2.75), Inches(5.0), size=14, gap=14)
    return slide


def slide_architecture(prs):
    slide = new_slide(prs)
    header(slide, "Arsitektur", "Flutter UI + Dart core + sidecar engine", 2)

    y = Inches(2.35)
    box_label(slide, "Flutter UI", "chat · models · settings", Inches(0.85), y,
              Inches(2.5), Inches(1.15))
    arrow(slide, Inches(3.48), y + Inches(0.46))
    box_label(slide, "Dart Core", "engine · agent · tools", Inches(3.95), y,
              Inches(2.5), Inches(1.15), accent=BLUE)
    arrow(slide, Inches(6.58), y + Inches(0.46))
    box_label(slide, "HTTP + SSE", "localhost, OpenAI API", Inches(7.05), y,
              Inches(2.2), Inches(1.15), accent=AMBER)
    arrow(slide, Inches(9.38), y + Inches(0.46))
    box_label(slide, "llama-server", "proses terpisah", Inches(9.85), y,
              Inches(2.6), Inches(1.15), accent=ACCENT)

    text(slide, "MODEL GGUF 3B", Inches(9.85), Inches(3.62), Inches(2.6),
         Inches(0.3), size=10, bold=True, color=MUTED, align=PP_ALIGN.CENTER,
         font=MONO)

    panel(slide, Inches(0.85), Inches(4.15), Inches(11.6), Inches(2.3))
    bullets(slide, [
        "Engine terpisah|llama-server di-spawn sebagai child process; aplikasi mengelola start, health-check, restart, dan kill",
        "Streaming SSE|token mengalir ke UI saat dihasilkan, bukan menunggu jawaban lengkap",
        "Core bebas Flutter|lapisan engine dan agent bisa diuji headless lewat dart run tool/probe.dart",
    ], Inches(1.2), Inches(4.45), Inches(10.9), size=14, gap=13)
    return slide


def slide_agent_loop(prs):
    slide = new_slide(prs)
    header(slide, "Cara kerja", "Loop agent dengan native tool calling", 3)

    steps = [
        ("1", "Permintaan\npengguna"),
        ("2", "LLM memilih\ntool"),
        ("3", "Tool\ndieksekusi"),
        ("4", "Hasil dikirim\nbalik ke LLM"),
        ("5", "Jawaban\nfinal"),
    ]
    x = Inches(0.85)
    width = Inches(2.05)
    gap = Inches(0.42)
    for number, label in steps:
        shape = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE, x,
                                       Inches(2.2), width, Inches(1.5))
        shape.fill.solid()
        shape.fill.fore_color.rgb = PANEL_2
        shape.line.color.rgb = ACCENT if number == "5" else RGBColor(0x2C, 0x36, 0x3D)
        shape.line.width = Pt(1.25)
        shape.shadow.inherit = False
        shape.adjustments[0] = 0.1
        frame = shape.text_frame
        frame.word_wrap = True
        frame.vertical_anchor = MSO_ANCHOR.MIDDLE
        para = frame.paragraphs[0]
        para.alignment = PP_ALIGN.CENTER
        run = para.add_run()
        run.text = number
        run.font.size = Pt(11)
        run.font.bold = True
        run.font.color.rgb = ACCENT
        run.font.name = MONO
        for line in label.split("\n"):
            p2 = frame.add_paragraph()
            p2.alignment = PP_ALIGN.CENTER
            r2 = p2.add_run()
            r2.text = line
            r2.font.size = Pt(13)
            r2.font.color.rgb = WHITE
            r2.font.name = FONT
        x += width
        if number != "5":
            arrow(slide, x + Inches(0.04), Inches(2.84), Inches(0.34),
                  Inches(0.2))
            x += gap

    panel(slide, Inches(0.85), Inches(4.05), Inches(11.6), Inches(2.4))
    bullets(slide, [
        "Array tools OpenAI|dikirim ke llama-server, lalu chat template model mengubahnya jadi tool call native",
        "Batas langkah|maksimal 8 giliran, dengan circuit breaker untuk tool identik yang berulang",
        "Parser teks cadangan|kalau model tidak mendukung tool calling native, blok JSON di teks tetap dikenali",
    ], Inches(1.2), Inches(4.35), Inches(10.9), size=14, gap=13)
    return slide


def slide_features(prs):
    slide = new_slide(prs)
    header(slide, "Fitur", "Yang sudah berjalan di versi ini", 4)

    items = [
        ("6 tool workspace", "list_dir, search_files, read_file, write_or_edit_file, delete_file, run_command"),
        ("Sandbox workspace", "Semua path di-resolve; akses di luar folder workspace ditolak"),
        ("Human-in-the-loop", "Tulis, hapus, dan command memunculkan dialog persetujuan"),
        ("Safety guard", "Pola berbahaya seperti format, diskpart, rm -rf / diblokir"),
        ("Manajemen model", "Auto-discovery GGUF, pilih port, context, thread, suhu"),
        ("Metrik langsung", "TTFT dan durasi total tampil di header setelah tiap respons"),
    ]
    x, y = Inches(0.85), Inches(2.15)
    for index, (title, body) in enumerate(items):
        col = index % 3
        row = index // 3
        left = x + col * Inches(3.95)
        top = y + row * Inches(2.05)
        panel(slide, left, top, Inches(3.7), Inches(1.8))
        accent = slide.shapes.add_shape(MSO_SHAPE.RECTANGLE, left,
                                        top + Inches(0.28), Pt(3),
                                        Inches(0.5))
        accent.fill.solid()
        accent.fill.fore_color.rgb = ACCENT
        accent.line.fill.background()
        accent.shadow.inherit = False
        text(slide, title, left + Inches(0.3), top + Inches(0.26),
             Inches(3.2), Inches(0.3), size=15, bold=True)
        text(slide, body, left + Inches(0.3), top + Inches(0.68),
             Inches(3.15), Inches(0.95), size=11.5, color=MUTED, spacing=1.3)
    return slide


def slide_results(prs):
    slide = new_slide(prs)
    header(slide, "Hasil", "Pengukuran pada model 3B di Windows", 5)

    stats = [
        ("0,93 s", "TTFT rata-rata", "target < 3 detik"),
        ("12 tok/s", "Kecepatan output", "8 thread CPU"),
        ("8,8 s", "Boot engine", "memuat model 1,8 GB"),
        ("29,4 MB", "Ukuran aplikasi", "build release"),
    ]
    x = Inches(0.85)
    for value, label, note in stats:
        panel(slide, x, Inches(2.05), Inches(2.72), Inches(1.75))
        text(slide, value, x + Inches(0.24), Inches(2.25), Inches(2.3),
             Inches(0.55), size=28, bold=True, color=ACCENT, font=MONO)
        text(slide, label, x + Inches(0.24), Inches(2.88), Inches(2.3),
             Inches(0.28), size=12.5, bold=True)
        text(slide, note, x + Inches(0.24), Inches(3.16), Inches(2.3),
             Inches(0.28), size=10.5, color=MUTED)
        x += Inches(2.94)

    table(slide, [
        ["Pengujian", "Hasil"],
        ["TTFT (potongan pertama)", "849 – 1.044 ms"],
        ["Agent menulis file dari instruksi", "Berhasil, isi tepat"],
        ["flutter analyze", "0 issue"],
        ["flutter test", "10 / 10 lulus"],
    ], Inches(0.85), Inches(4.05), Inches(7.4),
        [Inches(4.6), Inches(2.8)], row_height=Inches(0.46))

    panel(slide, Inches(8.65), Inches(4.05), Inches(3.85), Inches(2.3),
          color=RGBColor(0x12, 0x2A, 0x22))
    text(slide, "GATE SPIKE", Inches(8.95), Inches(4.3), Inches(3), Inches(0.3),
         size=11, bold=True, color=ACCENT)
    text(slide, "TERPENUHI", Inches(8.95), Inches(4.62), Inches(3.3),
         Inches(0.55), size=30, bold=True, color=ACCENT)
    text(slide, "Model 3B berjalan di Windows\ndengan token pertama < 3 detik.",
         Inches(8.95), Inches(5.28), Inches(3.3), Inches(0.9), size=12,
         color=MUTED, spacing=1.3)
    return slide


def slide_demo(prs, image, kicker, title, caption, number):
    slide = new_slide(prs)
    header(slide, kicker, title, number)

    # Tinggi dibatasi agar gambar + caption tetap di dalam slide (7,5 inci).
    picture = slide.shapes.add_picture(str(image), Inches(0.85), Inches(1.95),
                                       height=Inches(4.55))
    left = int((W - picture.width) / 2)
    picture.left = left

    border = slide.shapes.add_shape(MSO_SHAPE.RECTANGLE, picture.left,
                                    picture.top, picture.width,
                                    picture.height)
    border.fill.background()
    border.line.color.rgb = RGBColor(0x2C, 0x36, 0x3D)
    border.line.width = Pt(1)
    border.shadow.inherit = False

    text(slide, caption, Inches(0.85),
         picture.top + picture.height + Inches(0.2), Inches(11.6),
         Inches(0.4), size=12, color=MUTED, align=PP_ALIGN.CENTER)
    return slide


def slide_tool_call(prs):
    slide = new_slide(prs)
    header(slide, "Demo", "Anatomi satu tool call", 7)

    steps = [
        ("1", "Pengguna meminta",
         "Buat file halo.md berisi Halo dari Lensetek"),
        ("2", "Model memilih tool",
         "write_or_edit_file, argumen disusun model sendiri"),
        ("3", "Hasil kembali ke model",
         "Dikirim sebagai role tool, lalu jawaban final"),
    ]
    y = Inches(2.05)
    for number, title, body in steps:
        badge = slide.shapes.add_shape(MSO_SHAPE.OVAL, Inches(0.85), y,
                                       Inches(0.44), Inches(0.44))
        badge.fill.solid()
        badge.fill.fore_color.rgb = PANEL_2
        badge.line.color.rgb = ACCENT
        badge.line.width = Pt(1)
        badge.shadow.inherit = False
        frame = badge.text_frame
        frame.vertical_anchor = MSO_ANCHOR.MIDDLE
        frame.paragraphs[0].alignment = PP_ALIGN.CENTER
        run = frame.paragraphs[0].add_run()
        run.text = number
        run.font.size = Pt(11)
        run.font.bold = True
        run.font.color.rgb = ACCENT
        run.font.name = MONO

        text(slide, title, Inches(1.48), y + Inches(0.02), Inches(3.9),
             Inches(0.3), size=14, bold=True)
        text(slide, body, Inches(1.48), y + Inches(0.36), Inches(3.9),
             Inches(0.7), size=11.5, color=MUTED, spacing=1.25)
        y += Inches(1.25)

    # Kartu tool: rekonstruksi tampilan UI dengan nilai dari eksekusi nyata.
    card_left, card_top = Inches(5.85), Inches(2.0)
    card_w, card_h = Inches(6.6), Inches(3.15)
    panel(slide, card_left, card_top, card_w, card_h, color=PANEL_2)

    mark = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE,
                                  card_left + Inches(0.24),
                                  card_top + Inches(0.2),
                                  Inches(0.28), Inches(0.28))
    mark.fill.solid()
    mark.fill.fore_color.rgb = ACCENT
    mark.line.fill.background()
    mark.shadow.inherit = False
    mark.adjustments[0] = 0.2

    text(slide, "write_or_edit_file", card_left + Inches(0.64),
         card_top + Inches(0.2), Inches(3.8), Inches(0.3),
         size=13, bold=True, font=MONO)
    text(slide, "OK", card_left + card_w - Inches(0.9),
         card_top + Inches(0.22), Inches(0.66), Inches(0.3),
         size=10, bold=True, color=ACCENT, align=PP_ALIGN.RIGHT, font=MONO)

    rule = slide.shapes.add_shape(MSO_SHAPE.RECTANGLE,
                                  card_left + Inches(0.24),
                                  card_top + Inches(0.62),
                                  card_w - Inches(0.48), Pt(1))
    rule.fill.solid()
    rule.fill.fore_color.rgb = RGBColor(0x2C, 0x36, 0x3D)
    rule.line.fill.background()
    rule.shadow.inherit = False

    rows = [("path", "halo.md"),
            ("mode", "write"),
            ("content", "Halo dari Lensetek")]
    ry = card_top + Inches(0.78)
    for key, value in rows:
        text(slide, key, card_left + Inches(0.28), ry, Inches(1.1),
             Inches(0.28), size=10.5, color=MUTED, font=MONO)
        text(slide, value, card_left + Inches(1.35), ry, Inches(5.0),
             Inches(0.28), size=11.5, font=MONO)
        ry += Inches(0.36)

    strip_top = card_top + Inches(2.12)
    strip = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE,
                                   card_left + Inches(0.24), strip_top,
                                   card_w - Inches(0.48), Inches(0.56))
    strip.fill.solid()
    strip.fill.fore_color.rgb = PANEL
    strip.line.fill.background()
    strip.shadow.inherit = False
    strip.adjustments[0] = 0.2
    sf = strip.text_frame
    sf.vertical_anchor = MSO_ANCHOR.MIDDLE
    sf.margin_left = Inches(0.2)
    sf.margin_top = 0
    sf.margin_bottom = 0
    sf.paragraphs[0].alignment = PP_ALIGN.LEFT
    sr = sf.paragraphs[0].add_run()
    sr.text = "OK: 18 karakter ditulis ke halo.md"
    sr.font.size = Pt(11)
    sr.font.color.rgb = ACCENT
    sr.font.name = MONO

    text(slide,
         "Kartu di atas adalah tampilan UI; path, argumen, dan hasilnya berasal "
         "dari satu eksekusi nyata pada model 3B.",
         Inches(0.85), Inches(5.85), Inches(11.6), Inches(0.6), size=12,
         color=MUTED, align=PP_ALIGN.CENTER, spacing=1.3)
    return slide


def slide_challenges(prs):
    slide = new_slide(prs)
    header(slide, "Tantangan", "Temuan yang mengubah rancangan", 8)

    rows = [
        ("Model 3B tidak mau memanggil tool",
         "Instruksi format di system prompt diabaikan",
         "Kirim array tools skema OpenAI; llama-server mengubahnya jadi tool call native"),
        ("Metrik TTFT tampak 50 detik",
         "Model memanggil tool tanpa mengeluarkan teks",
         "TTFT diukur dari potongan pertama apa pun, termasuk fragmen tool_calls"),
        ("Window lebih besar dari layar",
         "Ukuran dikalikan skala DPI 150%",
         "Ukuran dipaskan ke area kerja via SetWindowPos dalam piksel fisik"),
    ]
    y = Inches(2.05)
    for index, (problem, cause, fix) in enumerate(rows, start=1):
        panel(slide, Inches(0.85), y, Inches(11.6), Inches(1.42))
        badge = slide.shapes.add_shape(MSO_SHAPE.OVAL, Inches(1.12),
                                       y + Inches(0.44), Inches(0.42),
                                       Inches(0.42))
        badge.fill.solid()
        badge.fill.fore_color.rgb = PANEL_2
        badge.line.color.rgb = AMBER
        badge.shadow.inherit = False
        frame = badge.text_frame
        frame.vertical_anchor = MSO_ANCHOR.MIDDLE
        frame.paragraphs[0].alignment = PP_ALIGN.CENTER
        run = frame.paragraphs[0].add_run()
        run.text = str(index)
        run.font.size = Pt(12)
        run.font.bold = True
        run.font.color.rgb = AMBER
        run.font.name = MONO

        text(slide, problem, Inches(1.75), y + Inches(0.2), Inches(4.2),
             Inches(0.35), size=13.5, bold=True)
        text(slide, cause, Inches(1.75), y + Inches(0.6), Inches(4.2),
             Inches(0.6), size=10.5, color=MUTED, spacing=1.25)

        arrow(slide, Inches(6.15), y + Inches(0.58), Inches(0.3), Inches(0.2))

        text(slide, "SOLUSI", Inches(6.62), y + Inches(0.2), Inches(2),
             Inches(0.25), size=9.5, bold=True, color=ACCENT)
        text(slide, fix, Inches(6.62), y + Inches(0.46), Inches(5.55),
             Inches(0.8), size=11.5, color=WHITE, spacing=1.3)
        y += Inches(1.62)
    return slide


def slide_roadmap(prs):
    slide = new_slide(prs)
    header(slide, "Status", "Sudah selesai dan langkah berikutnya", 9)

    panel(slide, Inches(0.85), Inches(2.05), Inches(5.7), Inches(4.35),
          color=RGBColor(0x12, 0x2A, 0x22))
    text(slide, "SUDAH ADA", Inches(1.2), Inches(2.32), Inches(3), Inches(0.3),
         size=11, bold=True, color=ACCENT)
    bullets(slide, [
        "Engine sidecar + health check + restart",
        "Chat streaming dengan markdown",
        "Native tool calling + fallback parser",
        "6 tool workspace + sandbox + HITL",
        "UI kelola model, parameter, dan settings",
        "10 unit test + smoke test headless",
    ], Inches(1.2), Inches(2.72), Inches(5.05), size=13, gap=11)

    panel(slide, Inches(6.85), Inches(2.05), Inches(5.65), Inches(4.35))
    text(slide, "RENCANA BERIKUTNYA", Inches(7.2), Inches(2.32), Inches(4),
         Inches(0.3), size=11, bold=True, color=AMBER)
    bullets(slide, [
        "RAG lokal|SQLite + embedding hash untuk tanya-jawab dokumen",
        "MCP client|koneksi ke server tool eksternal",
        "Plugin host|WebView atau Python bridge",
        "Voice|ASR dan TTS offline",
        "Installer|paket .msi dan auto-update",
    ], Inches(7.2), Inches(2.72), Inches(5.0), size=13, gap=11)
    return slide


def slide_closing(prs):
    slide = new_slide(prs)

    glow = slide.shapes.add_shape(MSO_SHAPE.OVAL, Inches(-1.8), Inches(5.1),
                                  Inches(3.6), Inches(3.6))
    glow.fill.solid()
    glow.fill.fore_color.rgb = RGBColor(0x10, 0x3A, 0x2C)
    glow.line.fill.background()
    glow.shadow.inherit = False

    text(slide, "KESIMPULAN", Inches(0.85), Inches(1.5), Inches(8),
         Inches(0.35), size=13, bold=True, color=ACCENT)
    text(slide, "Konversi ke Flutter desktop\nlayak dan sudah terbukti.",
         Inches(0.85), Inches(1.95), Inches(10.5), Inches(1.7), size=40,
         bold=True, spacing=1.08)

    text(slide,
         "Engine tetap binary llama.cpp yang sama, sehingga tidak perlu memindahkan\n"
         "inference ke dalam Flutter. Yang diganti hanya lapisan UI dan orkestrasi —\n"
         "dan hasilnya lebih cepat, lebih ringan, serta berjalan sepenuhnya offline.",
         Inches(0.85), Inches(3.95), Inches(10.4), Inches(1.3), size=15,
         color=MUTED, spacing=1.45)

    panel(slide, Inches(0.85), Inches(5.55), Inches(11.6), Inches(1.05),
          color=PANEL_2)
    text(slide, "github.com/Ikyy197/dekstop-lansetek-ai-agent",
         Inches(1.2), Inches(5.78), Inches(7.6), Inches(0.4), size=15,
         bold=True, font=MONO)
    text(slide, "Terima kasih", Inches(8.9), Inches(5.78), Inches(3.3),
         Inches(0.4), size=16, bold=True, color=ACCENT, align=PP_ALIGN.RIGHT)
    return slide


def main():
    prs = Presentation()
    prs.slide_width = W
    prs.slide_height = H

    slide_title(prs)
    slide_background(prs)
    slide_architecture(prs)
    slide_agent_loop(prs)
    slide_features(prs)
    slide_results(prs)
    slide_demo(prs, ASSETS / "ui-ready.png", "Demo", "Tampilan aplikasi",
               "Status READY, engine berjalan di port 8081, workspace aktif terdeteksi", 6)
    slide_tool_call(prs)
    slide_challenges(prs)
    slide_roadmap(prs)
    slide_closing(prs)

    prs.save(str(OUT))
    print(f"OK: {OUT}")
    print(f"    {len(prs.slides)} slide")


if __name__ == "__main__":
    main()
