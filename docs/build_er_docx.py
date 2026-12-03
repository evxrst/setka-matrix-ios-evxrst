#!/usr/bin/env python3
"""ER-диаграмма и диаграмма экземпляров: поставщики — детали — проекты."""

from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont
from docx import Document
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml.ns import qn
from docx.shared import Cm, Pt, RGBColor

OUT = Path("/Users/evxrst/setka-matrix-ios-develop/docs")
FONT = "/System/Library/Fonts/Supplemental/Arial.ttf"
FONT_B = "/System/Library/Fonts/Supplemental/Arial Bold.ttf"

INK = "#1F2933"
MUTED = "#4B5563"
LINE = "#334155"
ENTITY_FILL = "#E8F1F8"
ENTITY_STROKE = "#1E4E79"
REL_FILL = "#EDE9FE"
REL_STROKE = "#5B21B6"
ATTR_FILL = "#FFFBEB"
ATTR_STROKE = "#92400E"
KEY_FILL = "#FEF3C7"
KEY_STROKE = "#B45309"
SUP_FILL = "#DBEAFE"
SUP_STROKE = "#1D4ED8"
PART_FILL = "#FFEDD5"
PART_STROKE = "#C2410C"
PRJ_FILL = "#D1FAE5"
PRJ_STROKE = "#047857"


def font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(FONT_B if bold else FONT, size)


def text_wh(draw: ImageDraw.ImageDraw, text: str, f: ImageFont.FreeTypeFont) -> tuple[float, float]:
    x0, y0, x1, y1 = draw.textbbox((0, 0), text, font=f)
    return x1 - x0, y1 - y0


def draw_centered(draw: ImageDraw.ImageDraw, xy, text, f, fill=INK, underline=False):
    x, y = xy
    w, h = text_wh(draw, text, f)
    draw.text((x - w / 2, y - h / 2 - 1), text, font=f, fill=fill)
    if underline:
        yy = y + h / 2 - 2
        draw.line((x - w / 2, yy, x + w / 2, yy), fill=fill, width=3)


def rect_edge(cx, cy, hw, hh, tx, ty):
    dx, dy = tx - cx, ty - cy
    if dx == 0 and dy == 0:
        return cx, cy
    sx = hw / abs(dx) if dx else 1e9
    sy = hh / abs(dy) if dy else 1e9
    t = min(sx, sy)
    return cx + dx * t, cy + dy * t


def ellipse_edge(cx, cy, rx, ry, tx, ty):
    dx, dy = tx - cx, ty - cy
    if dx == 0 and dy == 0:
        return cx, cy
    t = math.sqrt((dx * dx) / (rx * rx) + (dy * dy) / (ry * ry))
    if t == 0:
        return cx, cy
    return cx + dx / t, cy + dy / t


def diamond_edge(cx, cy, hw, hh, tx, ty):
    dx, dy = tx - cx, ty - cy
    t = (abs(dx) / hw if hw else 0) + (abs(dy) / hh if hh else 0)
    if t == 0:
        return cx, cy
    return cx + dx / t, cy + dy / t


def connect(draw, a, b, width=3, fill=LINE):
    shape_a, cx, cy, *rest = a
    shape_b, tx, ty, *restb = b
    if shape_a == "rect":
        x1, y1 = rect_edge(cx, cy, rest[0], rest[1], tx, ty)
    elif shape_a == "ellipse":
        x1, y1 = ellipse_edge(cx, cy, rest[0], rest[1], tx, ty)
    else:
        x1, y1 = diamond_edge(cx, cy, rest[0], rest[1], tx, ty)
    if shape_b == "rect":
        x2, y2 = rect_edge(tx, ty, restb[0], restb[1], cx, cy)
    elif shape_b == "ellipse":
        x2, y2 = ellipse_edge(tx, ty, restb[0], restb[1], cx, cy)
    else:
        x2, y2 = diamond_edge(tx, ty, restb[0], restb[1], cx, cy)
    draw.line((x1, y1, x2, y2), fill=fill, width=width)


def draw_entity(draw, cx, cy, title, w=280, h=88):
    hw, hh = w / 2, h / 2
    draw.rounded_rectangle((cx - hw, cy - hh, cx + hw, cy + hh), radius=8, fill=ENTITY_FILL, outline=ENTITY_STROKE, width=4)
    draw_centered(draw, (cx, cy), title, font(28, True), ENTITY_STROKE)
    return ("rect", cx, cy, hw, hh)


def draw_diamond(draw, cx, cy, title, w=300, h=170):
    hw, hh = w / 2, h / 2
    pts = [(cx, cy - hh), (cx + hw, cy), (cx, cy + hh), (cx - hw, cy)]
    draw.polygon(pts, fill=REL_FILL, outline=REL_STROKE, width=4)
    draw_centered(draw, (cx, cy), title, font(26, True), REL_STROKE)
    return ("diamond", cx, cy, hw, hh)


def draw_attr(draw, cx, cy, text, key=False):
    f = font(20, True if key else False)
    tw, th = text_wh(draw, text, f)
    rx = max(tw / 2 + 26, 78)
    ry = max(th / 2 + (28 if key else 16), 42 if key else 30)
    fill = KEY_FILL if key else ATTR_FILL
    stroke = KEY_STROKE if key else ATTR_STROKE
    draw.ellipse((cx - rx, cy - ry, cx + rx, cy + ry), fill=fill, outline=stroke, width=3)
    if key:
        draw_centered(draw, (cx, cy - 8), text, f, INK, underline=True)
        draw_centered(draw, (cx, cy + 16), "PK", font(13, True), KEY_STROKE)
    else:
        draw_centered(draw, (cx, cy), text, f, INK)
    return ("ellipse", cx, cy, rx, ry)


def draw_legend_er(draw, x, y):
    draw.rounded_rectangle((x, y, x + 520, y + 210), radius=10, fill="#F8FAFC", outline="#CBD5E1", width=2)
    draw.text((x + 18, y + 12), "Условные обозначения (нотация Чена)", font=font(18, True), fill=INK)
    items = [
        ((x + 40, y + 62, x + 150, y + 98), ENTITY_FILL, ENTITY_STROKE, "сущность"),
        None,
        ((x + 40, y + 118, x + 150, y + 154), ATTR_FILL, ATTR_STROKE, "атрибут"),
        None,
    ]
    draw.rounded_rectangle(items[0][0], radius=4, fill=ENTITY_FILL, outline=ENTITY_STROKE, width=3)
    draw.text((x + 168, y + 66), "сущность", font=font(18), fill=MUTED)
    pts = [(x + 95, y + 168), (x + 150, y + 190), (x + 95, y + 212), (x + 40, y + 190)]
    # diamond a bit lower — keep inside box by shrinking legend items
    draw.ellipse((x + 40, y + 112, x + 150, y + 148), fill=ATTR_FILL, outline=ATTR_STROKE, width=3)
    draw.text((x + 168, y + 116), "атрибут", font=font(18), fill=MUTED)
    draw.ellipse((x + 280, y + 58, x + 390, y + 94), fill=KEY_FILL, outline=KEY_STROKE, width=3)
    f = font(16, True)
    draw_centered(draw, (335, 74 + y - 58 + 58), "ключ", f, INK, underline=True)
    draw.text((x + 402, y + 62), "ключевой атрибут", font=font(18), fill=MUTED)
    dpts = [(x + 335, y + 118), (x + 390, y + 140), (x + 335, y + 162), (x + 280, y + 140)]
    draw.polygon(dpts, fill=REL_FILL, outline=REL_STROKE, width=3)
    draw.text((x + 402, y + 128), "связь", font=font(18), fill=MUTED)


def build_er() -> Path:
    W, H = 2600, 1680
    img = Image.new("RGB", (W, H), "#FFFFFF")
    draw = ImageDraw.Draw(img)

    draw.text((70, 36), "ER-диаграмма  ·  Поставщики поставляют детали для проектов", font=font(34, True), fill="#0F172A")
    draw.text((70, 86), "Тернарная связь «Поставляет» с атрибутом Количество. У каждой сущности принудительно задан ключ.", font=font(20), fill=MUTED)

    supplier = draw_entity(draw, 430, 430, "Поставщик")
    part = draw_entity(draw, 430, 1180, "Деталь")
    project = draw_entity(draw, 2140, 820, "Проект")
    rel = draw_diamond(draw, 1240, 820, "Поставляет")

    s_attrs = [
        draw_attr(draw, 430, 230, "Код поставщика", key=True),
        draw_attr(draw, 160, 360, "Наименование"),
        draw_attr(draw, 150, 500, "Город"),
        draw_attr(draw, 430, 620, "Телефон"),
    ]
    p_attrs = [
        draw_attr(draw, 430, 980, "Код детали", key=True),
        draw_attr(draw, 160, 1110, "Наименование"),
        draw_attr(draw, 150, 1250, "Цвет"),
        draw_attr(draw, 430, 1380, "Вес"),
    ]
    j_attrs = [
        draw_attr(draw, 2140, 620, "Код проекта", key=True),
        draw_attr(draw, 2390, 740, "Наименование"),
        draw_attr(draw, 2390, 900, "Город"),
        draw_attr(draw, 2140, 1020, "Дата начала"),
    ]
    qty = draw_attr(draw, 1240, 580, "Количество")

    for a in s_attrs:
        connect(draw, a, supplier, width=2, fill=ATTR_STROKE)
    for a in p_attrs:
        connect(draw, a, part, width=2, fill=ATTR_STROKE)
    for a in j_attrs:
        connect(draw, a, project, width=2, fill=ATTR_STROKE)
    connect(draw, qty, rel, width=2, fill=ATTR_STROKE)

    connect(draw, supplier, rel, width=4, fill=ENTITY_STROKE)
    connect(draw, part, rel, width=4, fill=ENTITY_STROKE)
    connect(draw, project, rel, width=4, fill=ENTITY_STROKE)

    def card_label(text, xy):
        draw_centered(draw, xy, text, font(22, True), ENTITY_STROKE)

    card_label("N", (780, 560))
    card_label("M", (780, 1060))
    card_label("P", (1680, 780))

    draw.rounded_rectangle((980, 1480, 1500, 1620), radius=8, fill="#F8FAFC", outline="#CBD5E1", width=2)
    draw_centered(draw, (1240, 1510), "Кардинальность связи", font(16, True), MUTED)
    draw_centered(draw, (1240, 1555), "N : M : P   (многие-ко-многим-ко-многим)", font(20, True), INK)
    draw_centered(draw, (1240, 1592), "один поставщик — много поставок; одна деталь — в многих проектах", font(15), MUTED)

    # legend
    x, y = 1680, 40
    draw.rounded_rectangle((x, y, x + 860, y + 150), radius=10, fill="#F8FAFC", outline="#CBD5E1", width=2)
    draw.text((x + 20, y + 12), "Обозначения", font=font(18, True), fill=INK)
    draw.rounded_rectangle((x + 24, y + 56, x + 150, y + 96), radius=4, fill=ENTITY_FILL, outline=ENTITY_STROKE, width=3)
    draw.text((x + 162, y + 64), "сущность", font=font(17), fill=MUTED)
    draw.ellipse((x + 300, y + 56, x + 430, y + 96), fill=ATTR_FILL, outline=ATTR_STROKE, width=3)
    draw.text((x + 442, y + 64), "атрибут", font=font(17), fill=MUTED)
    draw.ellipse((x + 560, y + 56, x + 700, y + 96), fill=KEY_FILL, outline=KEY_STROKE, width=3)
    draw_centered(draw, (x + 630, y + 73), "ключ", font(16, True), INK, underline=True)
    dpts = [(x + 90, y + 118), (x + 140, y + 138), (x + 90, y + 158), (x + 40, y + 138)]
    draw.polygon(dpts, fill=REL_FILL, outline=REL_STROKE, width=3)
    draw.text((x + 158, y + 124), "связь   ·   подчёркивание = первичный ключ", font=font(17), fill=MUTED)

    path = OUT / "er_diagram.png"
    img.save(path, "PNG")
    return path


def rounded_box(draw, cx, cy, w, h, title, subtitle, fill, stroke):
    hw, hh = w / 2, h / 2
    draw.rounded_rectangle((cx - hw, cy - hh, cx + hw, cy + hh), radius=10, fill=fill, outline=stroke, width=3)
    draw_centered(draw, (cx, cy - 14), title, font(20, True), stroke)
    if subtitle:
        draw_centered(draw, (cx, cy + 16), subtitle, font(15), MUTED)
    return ("rect", cx, cy, hw, hh)


def small_diamond(draw, cx, cy, title, sub, w=168, h=92):
    hw, hh = w / 2, h / 2
    pts = [(cx, cy - hh), (cx + hw, cy), (cx, cy + hh), (cx - hw, cy)]
    draw.polygon(pts, fill=REL_FILL, outline=REL_STROKE, width=3)
    draw_centered(draw, (cx, cy - 12), title, font(16, True), REL_STROKE)
    draw_centered(draw, (cx, cy + 14), sub, font(14), MUTED)
    return ("diamond", cx, cy, hw, hh)


def build_instances() -> Path:
    W, H = 2600, 1760
    img = Image.new("RGB", (W, H), "#FFFFFF")
    draw = ImageDraw.Draw(img)

    draw.text((70, 36), "Диаграмма экземпляров  ·  конкретные поставки", font=font(34, True), fill="#0F172A")
    draw.text(
        (70, 86),
        "Каждый ромб — один факт поставки: какой поставщик какую деталь отгрузил на какой проект и сколько штук.",
        font=font(20),
        fill=MUTED,
    )

    draw_centered(draw, (1530, 175), "Деталь", font(22, True), MUTED)
    draw_centered(draw, (220, 430), "Поставщик", font(22, True), MUTED)
    draw_centered(draw, (780, 430), "Поставка", font(22, True), MUTED)
    draw_centered(draw, (1600, 1410), "Проект", font(22, True), MUTED)

    suppliers = {
        "П1": rounded_box(draw, 220, 560, 340, 92, "П1  СтальПром", "Москва", SUP_FILL, SUP_STROKE),
        "П2": rounded_box(draw, 220, 880, 340, 92, "П2  ДетальСервис", "Казань", SUP_FILL, SUP_STROKE),
        "П3": rounded_box(draw, 220, 1200, 340, 92, "П3  МеталлТорг", "Екатеринбург", SUP_FILL, SUP_STROKE),
    }
    parts = {
        "Д1": rounded_box(draw, 900, 280, 280, 84, "Д1  Болт М10", "сталь, 0.05 кг", PART_FILL, PART_STROKE),
        "Д2": rounded_box(draw, 1320, 280, 280, 84, "Д2  Гайка М10", "сталь, 0.02 кг", PART_FILL, PART_STROKE),
        "Д3": rounded_box(draw, 1740, 280, 280, 84, "Д3  Шайба 10", "сталь, 0.01 кг", PART_FILL, PART_STROKE),
        "Д4": rounded_box(draw, 2160, 280, 280, 84, "Д4  Вал", "сталь, 12.5 кг", PART_FILL, PART_STROKE),
    }
    projects = {
        "Пр1": rounded_box(draw, 1100, 1520, 320, 88, "Пр1  ЖК «Север»", "Москва", PRJ_FILL, PRJ_STROKE),
        "Пр2": rounded_box(draw, 1600, 1520, 320, 88, "Пр2  Мост", "Казань", PRJ_FILL, PRJ_STROKE),
        "Пр3": rounded_box(draw, 2100, 1520, 320, 88, "Пр3  Цех №4", "Екатеринбург", PRJ_FILL, PRJ_STROKE),
    }

    supplies = [
        ("Пст1", "500 шт.", "П1", "Д1", "Пр1", 500),
        ("Пст2", "500 шт.", "П1", "Д2", "Пр1", 640),
        ("Пст3", "300 шт.", "П1", "Д1", "Пр3", 780),
        ("Пст4", "1 200 шт.", "П2", "Д1", "Пр2", 920),
        ("Пст5", "15 шт.", "П2", "Д4", "Пр3", 1060),
        ("Пст6", "2 000 шт.", "П3", "Д3", "Пр1", 1200),
        ("Пст7", "800 шт.", "П3", "Д2", "Пр3", 1340),
    ]

    palettes = {
        "П1": SUP_STROKE,
        "П2": "#0369A1",
        "П3": "#6D28D9",
    }

    for name, qty, s, p, j, y in supplies:
        node = small_diamond(draw, 780, y, name, qty)
        color = palettes[s]
        connect(draw, suppliers[s], node, width=3, fill=color)
        connect(draw, node, parts[p], width=3, fill=color)
        connect(draw, node, projects[j], width=3, fill=color)

    # caption box
    draw.rounded_rectangle((70, 1630, 2530, 1725), radius=8, fill="#F8FAFC", outline="#CBD5E1", width=2)
    draw.text(
        (90, 1648),
        "Как читать: ромб Пст1 соединяет П1, Д1 и Пр1 — значит СтальПром поставил 500 болтов М10 на ЖК «Север».",
        font=font(20),
        fill=INK,
    )
    draw.text(
        (90, 1686),
        "Составной естественный ключ поставки: (Код поставщика, Код детали, Код проекта). Для сущности Поставка дополнительно введён суррогат Код поставки.",
        font=font(18),
        fill=MUTED,
    )

    path = OUT / "instance_diagram.png"
    img.save(path, "PNG")
    return path


def set_run_font(run, size=12, bold=False, color=None):
    run.font.name = "Arial"
    run._element.rPr.rFonts.set(qn("w:eastAsia"), "Arial")
    run.font.size = Pt(size)
    run.bold = bold
    if color:
        run.font.color.rgb = RGBColor(*color)


def add_heading(doc, text, level=1):
    p = doc.add_paragraph()
    p.paragraph_format.space_before = Pt(14 if level == 1 else 10)
    p.paragraph_format.space_after = Pt(6)
    run = p.add_run(text)
    set_run_font(run, 18 if level == 1 else 14, True, (15, 23, 42))
    return p


def add_body(doc, text):
    p = doc.add_paragraph()
    p.paragraph_format.space_after = Pt(8)
    p.paragraph_format.line_spacing = 1.15
    run = p.add_run(text)
    set_run_font(run, 12, False, (31, 41, 51))
    return p


def shade_header(cell, hex_color):
    tc = cell._tePr if hasattr(cell, "_tePr") else cell._tc.get_or_add_tcPr()
    from docx.oxml import OxmlElement

    shd = OxmlElement("w:shd")
    shd.set(qn("w:fill"), hex_color)
    shd.set(qn("w:val"), "clear")
    tc.append(shd)


def add_table(doc, headers, rows, col_widths=None):
    table = doc.add_table(rows=1 + len(rows), cols=len(headers))
    table.style = "Table Grid"
    table.autofit = True
    for i, h in enumerate(headers):
        cell = table.rows[0].cells[i]
        cell.text = ""
        p = cell.paragraphs[0]
        run = p.add_run(h)
        set_run_font(run, 11, True, (255, 255, 255))
        shade_header(cell, "1E4E79")
    for r_i, row in enumerate(rows):
        for c_i, val in enumerate(row):
            cell = table.rows[r_i + 1].cells[c_i]
            cell.text = ""
            p = cell.paragraphs[0]
            run = p.add_run(str(val))
            set_run_font(run, 11, False, (31, 41, 51))
            if r_i % 2 == 1:
                shade_header(cell, "F1F5F9")
    if col_widths:
        for row in table.rows:
            for i, w in enumerate(col_widths):
                row.cells[i].width = Cm(w)
    doc.add_paragraph()
    return table


def build_docx(er_path: Path, inst_path: Path) -> Path:
    doc = Document()
    section = doc.sections[0]
    section.page_width = Cm(21.0)
    section.page_height = Cm(29.7)
    section.left_margin = Cm(1.8)
    section.right_margin = Cm(1.8)
    section.top_margin = Cm(1.6)
    section.bottom_margin = Cm(1.6)

    title = doc.add_paragraph()
    title.alignment = WD_ALIGN_PARAGRAPH.CENTER
    run = title.add_run("Поставщики поставляют детали для проектов")
    set_run_font(run, 22, True, (15, 23, 42))

    sub = doc.add_paragraph()
    sub.alignment = WD_ALIGN_PARAGRAPH.CENTER
    run = sub.add_run("ER-диаграмма (нотация Чена) и диаграмма экземпляров")
    set_run_font(run, 13, False, (75, 85, 99))

    add_heading(doc, "1. Постановка задачи", 1)
    add_body(
        doc,
        "Предметная область: поставщики поставляют детали для проектов в некотором количестве. "
        "Факт поставки нельзя свести к паре сущностей: нужно одновременно знать, кто поставил, что именно и на какой проект. "
        "Поэтому связь тернарная. Количество — атрибут этой связи, а не отдельной сущности.",
    )

    add_heading(doc, "2. ER-диаграмма", 1)
    add_body(
        doc,
        "Нотация Чена: прямоугольник — сущность, ромб — связь, овал — атрибут. "
        "Ключевой атрибут подчёркнут и выделен. Кардинальность N : M : P означает «многие-ко-многим-ко-многим».",
    )
    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.add_run().add_picture(str(er_path), width=Cm(17.4))
    cap = doc.add_paragraph()
    cap.alignment = WD_ALIGN_PARAGRAPH.CENTER
    run = cap.add_run("Рисунок 1. Концептуальная ER-диаграмма")
    set_run_font(run, 10, False, (75, 85, 99))

    add_heading(doc, "3. Сущности, ключи и атрибуты", 1)
    add_body(
        doc,
        "У каждой сущности принудительно задан собственный ключевой атрибут (первичный ключ). "
        "Это суррогат/код предметной области, однозначно идентифицирующий экземпляр.",
    )
    add_table(
        doc,
        ["Сущность", "Ключ (PK)", "Атрибуты", "Смысл"],
        [
            ["Поставщик", "Код поставщика", "Наименование, Город, Телефон", "Организация, отгружающая детали"],
            ["Деталь", "Код детали", "Наименование, Цвет, Вес", "Типовая номенклатурная позиция"],
            ["Проект", "Код проекта", "Наименование, Город, Дата начала", "Объект, для которого идут поставки"],
            ["Поставка *", "Код поставки", "Количество; внешние ключи на три сущности", "Факт отгрузки (ассоциативная сущность)"],
        ],
    )
    add_body(
        doc,
        "* На концептуальной диаграмме «Поставляет» — это связь. При переходе к таблицам связь материализуется "
        "как сущность Поставка. Ей тоже насильно назначается ключ Код поставки. "
        "Дополнительно действует уникальность тройки (Код поставщика, Код детали, Код проекта): "
        "одна и та же комбинация не повторяется, количество хранится одним числом.",
    )

    add_heading(doc, "4. Связь и кардинальность", 1)
    add_body(
        doc,
        "Связь Поставляет соединяет сразу три сущности. Один поставщик участвует во многих поставках (N). "
        "Одна деталь может поставляться многими поставщиками на разные проекты (M). "
        "На один проект идёт много поставок разных деталей от разных поставщиков (P).",
    )
    add_body(
        doc,
        "Бинарными связями «поставщик—деталь» и «деталь—проект» эту предметную область описать нельзя: "
        "потеряется, для какого проекта данный поставщик отгрузил данную деталь и в каком количестве.",
    )

    add_heading(doc, "5. Реляционная схема", 1)
    add_body(doc, "После отображения ER в таблицы:")
    add_body(doc, "Поставщик (Код_поставщика PK, Наименование, Город, Телефон)")
    add_body(doc, "Деталь (Код_детали PK, Наименование, Цвет, Вес)")
    add_body(doc, "Проект (Код_проекта PK, Наименование, Город, Дата_начала)")
    add_body(
        doc,
        "Поставка (Код_поставки PK, Код_поставщика FK, Код_детали FK, Код_проекта FK, Количество, UNIQUE (Код_поставщика, Код_детали, Код_проекта))",
    )

    add_heading(doc, "6. Диаграмма экземпляров", 1)
    add_body(
        doc,
        "Ниже — конкретное состояние базы: три поставщика, четыре детали, три проекта и семь фактов поставки. "
        "Каждый ромб — один экземпляр связи «Поставляет». Линии показывают, какие именно экземпляры сущностей в нём участвуют.",
    )
    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.add_run().add_picture(str(inst_path), width=Cm(17.4))
    cap = doc.add_paragraph()
    cap.alignment = WD_ALIGN_PARAGRAPH.CENTER
    run = cap.add_run("Рисунок 2. Диаграмма экземпляров (occurrence diagram)")
    set_run_font(run, 10, False, (75, 85, 99))

    add_heading(doc, "7. Таблицы экземпляров", 1)
    add_heading(doc, "Поставщик", 2)
    add_table(
        doc,
        ["Код поставщика", "Наименование", "Город", "Телефон"],
        [
            ["П1", "ООО «СтальПром»", "Москва", "+7 495 111-11-11"],
            ["П2", "ООО «ДетальСервис»", "Казань", "+7 843 222-22-22"],
            ["П3", "АО «МеталлТорг»", "Екатеринбург", "+7 343 333-33-33"],
        ],
    )
    add_heading(doc, "Деталь", 2)
    add_table(
        doc,
        ["Код детали", "Наименование", "Цвет", "Вес, кг"],
        [
            ["Д1", "Болт М10", "серебристый", "0.05"],
            ["Д2", "Гайка М10", "серебристый", "0.02"],
            ["Д3", "Шайба 10", "серый", "0.01"],
            ["Д4", "Вал", "чёрный", "12.50"],
        ],
    )
    add_heading(doc, "Проект", 2)
    add_table(
        doc,
        ["Код проекта", "Наименование", "Город", "Дата начала"],
        [
            ["Пр1", "ЖК «Север»", "Москва", "2026-01-15"],
            ["Пр2", "Мост", "Казань", "2026-03-01"],
            ["Пр3", "Цех №4", "Екатеринбург", "2025-11-20"],
        ],
    )
    add_heading(doc, "Поставка", 2)
    add_table(
        doc,
        ["Код поставки", "Код поставщика", "Код детали", "Код проекта", "Количество"],
        [
            ["Пст1", "П1", "Д1", "Пр1", "500"],
            ["Пст2", "П1", "Д2", "Пр1", "500"],
            ["Пст3", "П1", "Д1", "Пр3", "300"],
            ["Пст4", "П2", "Д1", "Пр2", "1 200"],
            ["Пст5", "П2", "Д4", "Пр3", "15"],
            ["Пст6", "П3", "Д3", "Пр1", "2 000"],
            ["Пст7", "П3", "Д2", "Пр3", "800"],
        ],
    )

    add_heading(doc, "8. Как читать экземпляры", 1)
    add_body(doc, "Примеры фактов, которые видны на рисунке 2:")
    add_body(doc, "• Пст1: СтальПром поставил 500 болтов М10 на ЖК «Север».")
    add_body(doc, "• Пст3: тот же поставщик отправил те же болты, но уже на Цех №4 (300 шт.) — без тернарной связи эти две поставки смешались бы.")
    add_body(doc, "• Пст4: ДетальСервис поставил 1 200 болтов М10 на Мост в Казани.")
    add_body(doc, "• Пст5: тот же ДетальСервис поставил 15 валов на Цех №4.")
    add_body(doc, "• Поставщик П1 не работает с проектом Пр2; деталь Д4 встречается только в одной поставке.")

    path = OUT / "Поставка_деталей_ER_и_экземпляры.docx"
    doc.save(path)
    return path


def main():
    er = build_er()
    inst = build_instances()
    docx_path = build_docx(er, inst)
    print(er)
    print(inst)
    print(docx_path)


if __name__ == "__main__":
    main()
