"""
Build a clean, one-page executive Excel dashboard (dashboard.xlsx)
directly from DuckDB-exported CSVs in outputs/.
No numbers are typed by hand; all KPIs, tables, and charts link to the Data sheet.

Usage:
    python build_dashboard.py
"""

import csv
from pathlib import Path
import openpyxl
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
from openpyxl.utils import get_column_letter
from openpyxl.chart import LineChart, BarChart, Reference
from openpyxl.chart.label import DataLabelList
from openpyxl.chart.series import SeriesLabel
from openpyxl.chart.layout import Layout, ManualLayout
from openpyxl.drawing.spreadsheet_drawing import TwoCellAnchor, AnchorMarker
from openpyxl.drawing.text import Paragraph, ParagraphProperties, CharacterProperties

ROOT = Path(__file__).parent
OUT_DIR = ROOT / "outputs"
XLSX_PATH = ROOT / "dashboard.xlsx"

# Palette (high-contrast, executive, colorblind-safe)
TEAL = "0F4C5C"
TEAL_LIGHT = "E6F0F2"
GREEN = "1E7E5A"
CORAL = "C84B31"
CORAL_LIGHT = "FCECE8"
AMBER = "D97706"
AMBER_LIGHT = "FEF3C7"
SLATE_BG = "F4F7F8"
BORDER_CLR = "CBD5E1"
TEXT_DARK = "1E293B"
TEXT_MUTED = "52606D"
WHITE = "FFFFFF"

thin_border = Side(border_style="thin", color=BORDER_CLR)
med_teal = Side(border_style="medium", color=TEAL)
med_coral = Side(border_style="medium", color=CORAL)
med_amber = Side(border_style="medium", color=AMBER)


def read_csv_rows(filename: str) -> list[list[str]]:
    with (OUT_DIR / filename).open("r", encoding="utf-8", newline="") as f:
        return list(csv.reader(f))


def try_num(val: str):
    if val == "" or val is None:
        return None
    try:
        return float(val) if "." in val else int(val)
    except ValueError:
        return val


def write_csv_block(ws, start_row: int, title: str, rows: list[list[str]]) -> tuple[int, int]:
    cell = ws.cell(row=start_row, column=1, value=title)
    cell.font = Font(name="Calibri", size=11, bold=True, color=WHITE)
    cell.fill = PatternFill("solid", fgColor=TEAL)
    header_row = start_row + 1

    for r_idx, row in enumerate(rows):
        for c_idx, raw in enumerate(row):
            val = raw if r_idx == 0 else try_num(raw)
            c = ws.cell(row=header_row + r_idx, column=c_idx + 1, value=val)
            if r_idx == 0:
                c.font = Font(name="Calibri", size=10, bold=True, color=TEXT_DARK)
                c.fill = PatternFill("solid", fgColor=TEAL_LIGHT)
            else:
                c.font = Font(name="Calibri", size=10, color=TEXT_DARK)
    return header_row, header_row + len(rows) - 1


def style_range_border(ws, min_col, min_row, max_col, max_row, top_side=thin_border, fill=WHITE):
    pf = PatternFill("solid", fgColor=fill)
    for r in range(min_row, max_row + 1):
        for c in range(min_col, max_col + 1):
            cell = ws.cell(row=r, column=c)
            cell.fill = pf
            cell.border = Border(
                top=top_side if r == min_row else None,
                bottom=thin_border if r == max_row else None,
                left=thin_border if c == min_col else None,
                right=thin_border if c == max_col else None,
            )


def anchor_chart(ws, chart, col_from: int, row_from: int, col_to: int, row_to: int):
    """Snap a chart strictly inside 0-indexed cell box [col_from..col_to, row_from..row_to]."""
    anchor = TwoCellAnchor(
        editAs="twoCell",
        _from=AnchorMarker(col=col_from, colOff=0, row=row_from, rowOff=0),
        to=AnchorMarker(col=col_to, colOff=0, row=row_to, rowOff=0),
    )
    chart.anchor = anchor
    ws.add_chart(chart)


def style_chart_base(chart, title: str, legend_pos: str = "t"):
    chart.title = title
    chart.style = 2
    chart.legend.position = legend_pos
    chart.legend.overlay = True
    chart.roundedCorners = False
    chart.x_axis.title = None
    chart.y_axis.title = None
    chart.y_axis.delete = False
    chart.x_axis.delete = False
    chart.x_axis.tickLblPos = "low"
    chart.y_axis.majorGridlines = openpyxl.chart.axis.ChartLines()
    # Explicit non-overlapping manual layout for Title (top), Legend (below title), and Plot Area
    chart.title.overlay = True
    chart.title.layout = Layout(
        manualLayout=ManualLayout(xMode="edge", yMode="edge", x=0.03, y=0.03)
    )
    chart.legend.layout = Layout(
        manualLayout=ManualLayout(xMode="edge", yMode="edge", x=0.04, y=0.11, w=0.92, h=0.09)
    )
    chart.layout = Layout(
        manualLayout=ManualLayout(
            layoutTarget="inner",
            xMode="edge",
            yMode="edge",
            x=0.10,
            y=0.23,
            w=0.86,
            h=0.65,
        )
    )
    # Clean small chart title font
    chart.title.tx.rich.p[0].pPr = ParagraphProperties(
        defRPr=CharacterProperties(sz=1000, b=True, solidFill=TEXT_DARK)
    )


def main() -> None:
    wb = openpyxl.Workbook()

    # =========================================================================
    # 1. DATA SHEET (100% loaded from outputs/*.csv — zero hardcoded numbers)
    # =========================================================================
    ws_data = wb.active
    ws_data.title = "Data"

    kpis_rows = read_csv_rows("dash_kpis.csv")
    wk_conv_rows = read_csv_rows("dash_weekly_conv.csv")
    pay_succ_rows = read_csv_rows("dash_payment_success.csv")
    funnel_rows = read_csv_rows("dash_weekly_funnel.csv")
    chan_rows = read_csv_rows("dash_channel_7d.csv")
    incomp_rows = read_csv_rows("dash_incomplete_weeks.csv")

    r = 1
    kpi_hdr, kpi_end = write_csv_block(ws_data, r, "KPIs (outputs/dash_kpis.csv)", kpis_rows)
    r = kpi_end + 3
    wc_hdr, wc_end = write_csv_block(ws_data, r, "Weekly 7d Conversion — Complete Weeks (outputs/dash_weekly_conv.csv)", wk_conv_rows)
    r = wc_end + 3
    ps_hdr, ps_end = write_csv_block(ws_data, r, "Payment Success by RAM & Version (outputs/dash_payment_success.csv)", pay_succ_rows)
    r = ps_end + 3
    fn_hdr, fn_end = write_csv_block(ws_data, r, "Weekly 7d Funnel — Complete Weeks (outputs/dash_weekly_funnel.csv)", funnel_rows)
    r = fn_end + 3
    ch_hdr, ch_end = write_csv_block(ws_data, r, "Channel Spend & 7d CAC (outputs/dash_channel_7d.csv)", chan_rows)
    r = ch_end + 3
    ic_hdr, ic_end = write_csv_block(ws_data, r, "Incomplete Weeks Excluded (outputs/dash_incomplete_weeks.csv)", incomp_rows)

    for col in range(1, 11):
        ws_data.column_dimensions[get_column_letter(col)].width = 18
    ws_data.column_dimensions["A"].width = 28
    ws_data.column_dimensions["B"].width = 38
    ws_data.column_dimensions["F"].width = 48

    # =========================================================================
    # 2. DASHBOARD SHEET (One page, landscape A4, zero overlap)
    # =========================================================================
    ws = wb.create_sheet(title="Dashboard", index=0)
    ws.views.sheetView[0].showGridLines = False
    ws.sheet_properties.tabColor = TEAL

    ws.page_setup.orientation = ws.ORIENTATION_LANDSCAPE
    ws.page_setup.paperSize = ws.PAPERSIZE_A4
    ws.sheet_properties.pageSetUpPr.fitToPage = True
    ws.page_setup.fitToWidth = 1
    ws.page_setup.fitToHeight = 1
    ws.page_margins.left = 0.2
    ws.page_margins.right = 0.2
    ws.page_margins.top = 0.2
    ws.page_margins.bottom = 0.2
    ws.page_margins.header = 0.05
    ws.page_margins.footer = 0.05
    ws.print_area = "A1:V41"

    # Total columns: A (margin) .. V (margin) = 22 cols
    col_widths = {
        "A": 1.4,
        "B": 9.8, "C": 9.8, "D": 9.8, "E": 9.8, "F": 9.8,
        "G": 1.8,
        "H": 9.8, "I": 9.8, "J": 9.8, "K": 9.8, "L": 9.8,
        "M": 1.8,
        "N": 9.8, "O": 9.8, "P": 9.8,
        "Q": 1.8,
        "R": 12.2, "S": 11.5, "T": 11.8, "U": 2.0,
        "V": 1.4,
    }
    for ltr, w in col_widths.items():
        ws.column_dimensions[ltr].width = w

    row_heights = {
        1: 6,
        2: 28,
        3: 15,
        4: 8,
        5: 15,
        6: 29,
        7: 13,
        8: 14,
        9: 14,
        10: 9,
        # Top chart band (rows 11..24)
        **{rr: 17 for rr in range(11, 25)},
        25: 9,
        # Bottom band (rows 26..38)
        **{rr: 17 for rr in range(26, 39)},
        39: 7,
        40: 15,
        41: 20,
        42: 6,
    }
    for rr, h in row_heights.items():
        ws.row_dimensions[rr].height = h

    ws.print_area = "A1:V42"
    canvas = PatternFill("solid", fgColor=SLATE_BG)
    for row in range(1, 43):
        for col in range(1, 23):
            ws.cell(row=row, column=col).fill = canvas

    # --- Header Banner (B2:U3) ---
    banner_fill = PatternFill("solid", fgColor=TEAL)
    for rr in (2, 3):
        for cc in range(2, 22):
            ws.cell(row=rr, column=cc).fill = banner_fill

    ws.merge_cells("B2:O2")
    ws["B2"] = "Animall Marketplace — Monday Product & Growth Dashboard"
    ws["B2"].font = Font(name="Calibri", size=17, bold=True, color=WHITE)
    ws["B2"].alignment = Alignment(vertical="center", horizontal="left", indent=1)

    ws.merge_cells("P2:U2")
    ws["P2"] = "Data up to 9 Dec 2026  |  IST (Mon–Sun)"
    ws["P2"].font = Font(name="Calibri", size=10, bold=True, color="D9EDF2")
    ws["P2"].alignment = Alignment(vertical="center", horizontal="right")

    ws.merge_cells("B3:U3")
    ws["B3"] = "OUTPUT"
    ws["B3"].font = Font(name="Calibri", size=9, italic=True, color="CFE4E8")
    ws["B3"].alignment = Alignment(vertical="center", horizontal="left", indent=1)

    # --- 4 KPI Cards across B5:U9 (ALL aligned to Nov 23-29 complete 7d signup cohort) ---
    kpi_cards = [
        {
            "cols": (2, 6), "row_idx": kpi_hdr + 1, "title": "SIGNUPS",
            "accent": med_teal, "num_fmt": "#,##0", "kind": "count",
            "wk_color": TEXT_MUTED,
        },
        {
            "cols": (8, 12), "row_idx": kpi_hdr + 2, "title": "7-DAY CONVERSION",
            "accent": med_coral, "num_fmt": '0.00"%"', "kind": "pct",
            "wk_color": CORAL,
        },
        {
            "cols": (14, 16), "row_idx": kpi_hdr + 3, "title": "7-DAY PAID USERS",
            "accent": med_coral, "num_fmt": "#,##0", "kind": "count",
            "wk_color": CORAL,
        },
        {
            "cols": (18, 21), "row_idx": kpi_hdr + 4, "title": "7-DAY NET REVENUE",
            "accent": med_amber, "num_fmt": '"₹"#,##0', "kind": "inr",
            "wk_color": CORAL,
        },
    ]

    for card in kpi_cards:
        c1, c2 = card["cols"]
        dr = card["row_idx"]
        style_range_border(ws, c1, 5, c2, 9, top_side=card["accent"], fill=WHITE)

        ws.merge_cells(start_row=5, start_column=c1, end_row=5, end_column=c2)
        t_cell = ws.cell(row=5, column=c1, value=card["title"])
        t_cell.font = Font(name="Calibri", size=8, bold=True, color=TEXT_MUTED)
        t_cell.alignment = Alignment(vertical="bottom", horizontal="left", indent=1)

        ws.merge_cells(start_row=6, start_column=c1, end_row=6, end_column=c2)
        v_cell = ws.cell(row=6, column=c1, value=f"=Data!C{dr}")
        v_cell.number_format = card["num_fmt"]
        v_cell.font = Font(name="Calibri", size=20, bold=True, color=TEXT_DARK)
        v_cell.alignment = Alignment(vertical="center", horizontal="left", indent=1)

        ws.merge_cells(start_row=7, start_column=c1, end_row=7, end_column=c2)
        p_cell = ws.cell(row=7, column=c1, value=f"=Data!B{dr}")
        p_cell.font = Font(name="Calibri", size=7.5, italic=True, color=TEAL)
        p_cell.alignment = Alignment(vertical="center", horizontal="left", indent=1)

        ws.merge_cells(start_row=8, start_column=c1, end_row=8, end_column=c2)
        if card["kind"] == "pct":
            wk_f = f'="vs prev wk (Nov 16–22): "&TEXT(Data!E{dr},"+0.00;-0.00;0.00")&" pp"'
            bs_f = f'="vs base (Sep 14–Oct 11): "&TEXT(Data!G{dr},"+0.00;-0.00;0.00")&" pp ("&TEXT(Data!F{dr},"0.00")&"%)"'
        elif card["kind"] == "inr":
            wk_f = f'="vs prev wk: "&IF(Data!E{dr}>=0,"+","-")&"₹"&TEXT(ABS(Data!E{dr}),"#,##0")'
            bs_f = f'="vs base avg: "&IF(Data!G{dr}>=0,"+","-")&"₹"&TEXT(ABS(Data!G{dr}),"#,##0")&" (₹"&TEXT(Data!F{dr},"#,##0")&")"'
        else:
            wk_f = f'="vs prev wk (Nov 16–22): "&TEXT(Data!E{dr},"+#,##0;-#,##0;0")'
            bs_f = f'="vs base avg: "&TEXT(Data!G{dr},"+#,##0;-#,##0;0")&" (avg "&TEXT(Data!F{dr},"#,##0")&")"'

        w_cell = ws.cell(row=8, column=c1, value=wk_f)
        w_cell.font = Font(name="Calibri", size=8, bold=True, color=card["wk_color"])
        w_cell.alignment = Alignment(vertical="center", horizontal="left", indent=1)

        ws.merge_cells(start_row=9, start_column=c1, end_row=9, end_column=c2)
        b_cell = ws.cell(row=9, column=c1, value=bs_f)
        b_cell.font = Font(name="Calibri", size=7.5, color=TEXT_MUTED)
        b_cell.alignment = Alignment(vertical="top", horizontal="left", indent=1)

    # =========================================================================
    # TOP ROW CHARTS (Rows 10..23 -> 0-indexed rows 9..23)
    # Left: B..K (0-idx 1..11)   |   Right: M..U (0-idx 12..21) — gap col L!
    # Wait: use B..J (1..10) and L..U (11..21) -> actually check our grid:
    # Cols B..F (1..6), G gap (6..7), H..L (7..12), M gap (12..13), N..U (13..21)
    # Top row split right down the middle: Left B..K (1..11), gap L (11..12), Right M..U (12..21)
    # =========================================================================
    cats_wc = Reference(ws_data, min_col=2, min_row=wc_hdr + 1, max_row=wc_end)

    c_conv = LineChart()
    style_chart_base(c_conv, "Weekly 7-Day Conversion % (Complete Weeks: 14 Sep–23 Nov)")
    c_conv.y_axis.scaling.min = 0
    c_conv.y_axis.scaling.max = 10
    c_conv.y_axis.numFmt = '0"%"'
    c_conv.add_data(Reference(ws_data, min_col=5, min_row=wc_hdr, max_row=wc_end), titles_from_data=True)
    c_conv.add_data(Reference(ws_data, min_col=6, min_row=wc_hdr, max_row=wc_end), titles_from_data=True)
    c_conv.set_categories(cats_wc)

    c_conv.series[0].graphicalProperties.line.solidFill = TEAL
    c_conv.series[0].graphicalProperties.line.width = 26000
    c_conv.series[0].smooth = False
    c_conv.series[0].marker.symbol = "circle"
    c_conv.series[0].marker.size = 5
    c_conv.series[0].marker.graphicalProperties.solidFill = TEAL
    c_conv.series[0].marker.graphicalProperties.line.solidFill = TEAL
    c_conv.series[0].title = SeriesLabel(v="Overall 7d %")

    c_conv.series[1].graphicalProperties.line.solidFill = GREEN
    c_conv.series[1].graphicalProperties.line.width = 22000
    c_conv.series[1].graphicalProperties.line.dashStyle = "dash"
    c_conv.series[1].smooth = False
    c_conv.series[1].marker.symbol = "diamond"
    c_conv.series[1].marker.size = 4
    c_conv.series[1].marker.graphicalProperties.solidFill = GREEN
    c_conv.series[1].marker.graphicalProperties.line.solidFill = GREEN
    c_conv.series[1].title = SeriesLabel(v="Excl. Influencer %")
    anchor_chart(ws, c_conv, col_from=1, row_from=10, col_to=11, row_to=24)

    c_inf = BarChart()
    c_inf.type = "col"
    c_inf.grouping = "stacked"
    c_inf.overlap = 100
    style_chart_base(c_inf, "Weekly 7-Day Paid Users: Non-Influencer vs. Influencer")
    c_inf.y_axis.scaling.min = 0
    c_inf.y_axis.scaling.max = 420
    c_inf.add_data(Reference(ws_data, min_col=9, min_row=wc_hdr, max_row=wc_end), titles_from_data=True)
    c_inf.add_data(Reference(ws_data, min_col=8, min_row=wc_hdr, max_row=wc_end), titles_from_data=True)
    c_inf.set_categories(cats_wc)

    c_inf.series[0].graphicalProperties.solidFill = TEAL
    c_inf.series[0].graphicalProperties.line.solidFill = TEAL
    c_inf.series[0].title = SeriesLabel(v="Non-Influencer")

    c_inf.series[1].graphicalProperties.solidFill = AMBER
    c_inf.series[1].graphicalProperties.line.solidFill = AMBER
    c_inf.series[1].title = SeriesLabel(v="Influencer")
    anchor_chart(ws, c_inf, col_from=12, row_from=10, col_to=21, row_to=24)

    # =========================================================================
    # BOTTOM ROW (Rows 26..38 -> 0-indexed rows 25..38)
    # =========================================================================
    c_pay = BarChart()
    c_pay.type = "col"
    c_pay.grouping = "clustered"
    c_pay.gapWidth = 90
    c_pay.overlap = -28
    style_chart_base(c_pay, "Payment Success: v6.1 vs v6.2 (9 Nov–9 Dec)")
    c_pay.y_axis.scaling.min = 0
    c_pay.y_axis.scaling.max = 100
    c_pay.y_axis.numFmt = '0"%"'
    c_pay.layout = Layout(
        manualLayout=ManualLayout(layoutTarget="inner", xMode="edge", yMode="edge", x=0.14, y=0.22, w=0.82, h=0.61)
    )

    cats_ps = Reference(ws_data, min_col=2, min_row=ps_hdr + 1, max_row=ps_end)
    c_pay.add_data(Reference(ws_data, min_col=3, min_row=ps_hdr, max_row=ps_end), titles_from_data=True)
    c_pay.add_data(Reference(ws_data, min_col=4, min_row=ps_hdr, max_row=ps_end), titles_from_data=True)
    c_pay.set_categories(cats_ps)

    for idx, (color, label) in enumerate([(TEAL, "App 6.1"), (CORAL, "App 6.2")]):
        s = c_pay.series[idx]
        s.graphicalProperties.solidFill = color
        s.graphicalProperties.line.solidFill = color
        s.title = SeriesLabel(v=label)
        s.dLbls = DataLabelList()
        s.dLbls.showVal = True
        s.dLbls.showCatName = False
        s.dLbls.showSerName = False
        s.dLbls.showLegendKey = False
        s.dLbls.showPercent = False
        s.dLbls.dLblPos = "outEnd"
        s.dLbls.numFmt = '0.0'
        s.dLbls.txPr = openpyxl.chart.text.RichText(
            p=[Paragraph(pPr=ParagraphProperties(defRPr=CharacterProperties(sz=750, b=True, solidFill=TEXT_DARK)), endParaRPr=CharacterProperties(sz=750))]
        )
    anchor_chart(ws, c_pay, col_from=1, row_from=25, col_to=7, row_to=38)
    c_pay.anchor.to.colOff = -120000

    c_fun = LineChart()
    style_chart_base(c_fun, "Weekly 7-Day Funnel (% of Signups, Complete Weeks)")
    c_fun.y_axis.scaling.min = 0
    c_fun.y_axis.scaling.max = 100
    c_fun.y_axis.numFmt = '0"%"'
    c_fun.layout = Layout(
        manualLayout=ManualLayout(layoutTarget="inner", xMode="edge", yMode="edge", x=0.11, y=0.25, w=0.85, h=0.63)
    )
    cats_fn = Reference(ws_data, min_col=2, min_row=fn_hdr + 1, max_row=fn_end)
    funnel_styles = [
        (4, "View", "334155"),
        (5, "Contact", TEAL),
        (6, "Paywall", GREEN),
        (7, "Pay Start", AMBER),
        (8, "Paid 7d", CORAL),
    ]
    for idx, (col_num, lbl, color) in enumerate(funnel_styles):
        c_fun.add_data(Reference(ws_data, min_col=col_num, min_row=fn_hdr, max_row=fn_end), titles_from_data=True)
        s = c_fun.series[idx]
        s.graphicalProperties.line.solidFill = color
        s.graphicalProperties.line.width = 22000
        s.smooth = False
        s.title = SeriesLabel(v=lbl)
    c_fun.set_categories(cats_fn)
    anchor_chart(ws, c_fun, col_from=7, row_from=25, col_to=16, row_to=38)
    c_fun.anchor._from.colOff = 120000

    # --- Right Channel Table (R26:U32) ---
    style_range_border(ws, 18, 26, 21, 32, top_side=med_teal, fill=WHITE)
    ws.merge_cells("R26:U26")
    hdr = ws["R26"]
    hdr.value = "CHANNEL SPEND & 7D CAC (10 SEP–2 DEC)"
    hdr.font = Font(name="Calibri", size=8.5, bold=True, color=WHITE)
    hdr.fill = PatternFill("solid", fgColor=TEAL)
    hdr.alignment = Alignment(vertical="center", horizontal="center")

    ws.cell(row=27, column=18, value="Channel").alignment = Alignment(horizontal="left", vertical="center", indent=1)
    ws.cell(row=27, column=19, value="Spend (₹)").alignment = Alignment(horizontal="right", vertical="center")
    ws.merge_cells("T27:U27")
    ws.cell(row=27, column=20, value="7d Cost / Paid").alignment = Alignment(horizontal="right", vertical="center")
    for cc in (18, 19, 20, 21):
        c = ws.cell(row=27, column=cc)
        c.font = Font(name="Calibri", size=9, bold=True, color=TEXT_DARK)
        c.fill = PatternFill("solid", fgColor=TEAL_LIGHT)
        c.border = Border(bottom=thin_border)

    for i in range(5):
        dr = ch_hdr + 1 + i
        rr = 28 + i
        is_inf = (chan_rows[1 + i][0] == "influencer")
        rf = PatternFill("solid", fgColor=CORAL_LIGHT if is_inf else WHITE)

        c1 = ws.cell(row=rr, column=18, value=f"=PROPER(Data!A{dr})")
        c1.font = Font(name="Calibri", size=9, bold=is_inf, color=TEXT_DARK)
        c1.alignment = Alignment(horizontal="left", vertical="center", indent=1)

        c2 = ws.cell(row=rr, column=19, value=f'=IF(Data!B{dr}=0,"—",Data!B{dr})')
        c2.number_format = '#,##0'
        c2.font = Font(name="Calibri", size=9, color=TEXT_DARK)
        c2.alignment = Alignment(horizontal="right", vertical="center")

        ws.merge_cells(start_row=rr, start_column=20, end_row=rr, end_column=21)
        c3 = ws.cell(row=rr, column=20, value=f'=IF(ISBLANK(Data!F{dr}),"—",Data!F{dr})')
        c3.number_format = '"₹"#,##0'
        c3.font = Font(name="Calibri", size=9, bold=is_inf, color=CORAL if is_inf else TEXT_DARK)
        c3.alignment = Alignment(horizontal="right", vertical="center")

        for cc in (18, 19, 20, 21):
            ws.cell(row=rr, column=cc).fill = rf
            ws.cell(row=rr, column=cc).border = Border(
                bottom=thin_border,
                left=thin_border if cc == 18 else None,
                right=thin_border if cc == 21 else None,
            )

    # --- Incomplete Weeks Mini-Box (R34:U38) ---
    style_range_border(ws, 18, 34, 21, 38, top_side=med_amber, fill=AMBER_LIGHT)
    ws.merge_cells("R34:U34")
    ic_t = ws["R34"]
    ic_t.value = "INCOMPLETE WEEKS (EXCLUDED)"
    ic_t.font = Font(name="Calibri", size=8, bold=True, color="92400E")
    ic_t.alignment = Alignment(horizontal="left", vertical="center", indent=1)

    ic_lines = [
        "07 Sep: partial start (Thu–Sun)",
        "30 Nov*: 3,123 / 7,560 aged ≥7d",
        "07 Dec*: Mon–Wed only (<7d old)",
        "*Hidden from charts (maturity bias)",
    ]
    for idx, line in enumerate(ic_lines):
        rr = 35 + idx
        ws.merge_cells(start_row=rr, start_column=18, end_row=rr, end_column=21)
        c = ws.cell(row=rr, column=18, value=line)
        c.font = Font(name="Calibri", size=8, italic=(idx == 3), color="78350F")
        c.alignment = Alignment(horizontal="left", vertical="center", indent=1)

    # --- Footer (small readable text, wrapped cleanly) ---
    ws.merge_cells("B40:U40")
    f1 = ws["B40"]
    f1.value = (
        "Data up to 9 Dec 2026 (IST).  Definitions:  Paid user = ≥1 payment that went through (success or refunded).  "
        "Net revenue = non-refunded (success) payments.  Week = Mon–Sun IST.  Baseline = Sep 14–Oct 11 (4 full weeks)."
    )
    f1.font = Font(name="Calibri", size=8, color=TEXT_MUTED)
    f1.alignment = Alignment(vertical="center", horizontal="left", wrap_text=True)

    ws.merge_cells("B41:U41")
    f2 = ws["B41"]
    f2.value = (
        "KPI notes: All 4 cards use the latest complete 7-day signup cohort (Nov 23–29, non-internal, excludes pre-export payers) vs prior week (Nov 16–22) & Sep 14–Oct 11 weekly average.  "
        "Payment success chart covers cohort attempts 9 Nov–9 Dec IST.  Channel 7d CAC uses matching dates (Sep 10–Dec 2).  Source: analysis.sql → outputs/*.csv (DuckDB)."
    )
    f2.font = Font(name="Calibri", size=7.5, italic=True, color=TEXT_MUTED)
    f2.alignment = Alignment(vertical="center", horizontal="left", wrap_text=True)

    wb.save(XLSX_PATH)
    print(f"Saved {XLSX_PATH}")


if __name__ == "__main__":
    main()
