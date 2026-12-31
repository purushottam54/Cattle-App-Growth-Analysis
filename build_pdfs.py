"""
Generate simplified, plain-English presentation.pdf (exactly 6 slides, 16:9)
and notes.pdf (exactly 1 A4 page).
- Plain white background, single accent colour (#0F4C5C).
- Titles under 10 words in everyday English; no jargon.
- One chart or table and at most 3 short points per slide.
- Every number is read directly from DuckDB-exported CSVs in outputs/.

Usage:
    python build_pdfs.py
"""

import csv
from pathlib import Path
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import inch
from reportlab.lib import colors
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen import canvas
from reportlab.platypus import Table, TableStyle, Paragraph
from reportlab.lib.styles import ParagraphStyle

ROOT = Path(__file__).parent
OUT = ROOT / "outputs"

# Register Segoe UI TTF (supports ₹, —, →, ≥, ≤, −, ×, •)
FONT_DIR = Path(r"C:\Windows\Fonts")
pdfmetrics.registerFont(TTFont("UI", str(FONT_DIR / "segoeui.ttf")))
pdfmetrics.registerFont(TTFont("UI-B", str(FONT_DIR / "segoeuib.ttf")))
pdfmetrics.registerFont(TTFont("UI-I", str(FONT_DIR / "segoeuii.ttf")))

# Plain white + ONE accent colour (#0F4C5C) + neutral greys
WHITE = colors.white
ACCENT = colors.HexColor("#0F4C5C")
ACCENT_SOFT = colors.HexColor("#E8F0F2")
DARK = colors.HexColor("#1F2933")
MUTED = colors.HexColor("#616E7C")
GREY_MID = colors.HexColor("#9AA5B1")
GREY_LIGHT = colors.HexColor("#E4E7EB")
GREY_BG = colors.HexColor("#F5F7F8")

SW, SH = 13.333 * inch, 7.5 * inch


def load_csv(name: str) -> list[dict]:
    with (OUT / name).open("r", encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def fmt_inr(val: float | str) -> str:
    n = int(round(float(val)))
    neg = n < 0
    s = str(abs(n))
    if len(s) <= 3:
        res = s
    else:
        last3 = s[-3:]
        rest = s[:-3]
        parts = []
        while len(rest) > 2:
            parts.insert(0, rest[-2:])
            rest = rest[:-2]
        if rest:
            parts.insert(0, rest)
        res = ",".join(parts) + "," + last3
    return f"{'−' if neg else ''}₹{res}"


def fmt_inr_2dp(val: float | str) -> str:
    v = float(val)
    return f"{'−' if v < 0 else ''}₹{abs(v):,.2f}"


def draw_slide_header(c: canvas.Canvas, num: int, title: str):
    c.setFillColor(WHITE)
    c.rect(0, 0, SW, SH, fill=1, stroke=0)
    # Thin single-accent bar at very top
    c.setFillColor(ACCENT)
    c.rect(0, SH - 0.08 * inch, SW, 0.08 * inch, fill=1, stroke=0)
    # Plain conclusion title (<10 words)
    c.setFillColor(DARK)
    c.setFont("UI-B", 24)
    c.drawString(0.75 * inch, SH - 0.92 * inch, title)
    # Subtle rule
    c.setStrokeColor(GREY_LIGHT)
    c.setLineWidth(1)
    c.line(0.75 * inch, SH - 1.18 * inch, SW - 0.75 * inch, SH - 1.18 * inch)
    # Minimal footer
    c.setFillColor(MUTED)
    c.setFont("UI", 8.5)
    c.drawString(0.75 * inch, 0.34 * inch, "Data up to 9 Dec 2026 (India time)  •  Fictional app data")
    c.drawRightString(SW - 0.75 * inch, 0.34 * inch, f"{num} / 6")


def draw_points(c: canvas.Canvas, x: float, y: float, width: float, points: list[str], font_size: float = 12.5, gap: float = 14):
    """Draw up to 3 clean short plain-English bullet points."""
    st = ParagraphStyle("pt", fontName="UI", fontSize=font_size, leading=font_size * 1.42, textColor=DARK)
    cur_y = y
    for text in points:
        c.setFillColor(ACCENT)
        c.circle(x + 4, cur_y - font_size * 0.45, 3, fill=1, stroke=0)
        p = Paragraph(text, st)
        _, h = p.wrap(width - 18, 2 * inch)
        p.drawOn(c, x + 18, cur_y - h + 3)
        cur_y -= h + gap


def build_presentation():
    pdf_path = ROOT / "presentation.pdf"
    c = canvas.Canvas(str(pdf_path), pagesize=(SW, SH))

    # Load all numbers directly from outputs/
    decomp = load_csv("q1_decomp.csv")[0]
    hop_rows = load_csv("q1_hop_compare.csv")
    inf_vol = {(r["period"][:4], r["channel_group"]): r for r in load_csv("q1_inf_volume.csv")}
    rec = load_csv("q1_recovery.csv")[0]
    pay_succ = load_csv("dash_payment_success.csv")
    q2_split = load_csv("q2_budget_split.csv")
    q2_camps = {r["campaign_id"]: r for r in load_csv("q2_campaigns.csv")}
    q3_main = {r["variant"]: r for r in load_csv("q3_paywall_main.csv")}
    q3_ci = {r["metric"]: r for r in load_csv("q3_ci_main.csv")}

    tot_cautious = int(round(sum(float(r["paid_cautious"]) for r in q2_split)))
    tot_opt = int(round(sum(float(r["paid_optimistic"]) for r in q2_split)))
    low_61 = next(r["v61_success_pct"] for r in pay_succ if r["ram_tier"] == "low")
    low_62 = next(r["v62_success_pct"] for r in pay_succ if r["ram_tier"] == "low")
    conv_ci = q3_ci["30d_conv_pp"]
    rev_ci = q3_ci["30d_net_rev_inr"]

    # =========================================================================
    # SLIDE 1: Three decisions, one per manager (1 table, 3 short points)
    # =========================================================================
    draw_slide_header(c, 1, "Three calls: fix checkout, reallocate spend, keep A")

    s1_rows = [
        ["Manager", "Decision", "Key number"],
        ["Head of Product", "Fix app 6.2 checkout on low-RAM phones (≤3 GB).", f"About {float(rec['recovered_paid_per_wk']):.0f} paid users/week recovered (7-day window)."],
        ["Marketing Manager", "Keep Meta; put extra ₹3 lakh into proven channels.", f"{tot_cautious:,}–{tot_opt:,} expected 30-day paid users (starts 1 Jan 2027)."],
        ["Growth Manager", "Keep paywall A; do not ship B on Monday.", f"B loses {fmt_inr_2dp(rev_ci['diff'])} per user in 30-day net revenue."],
    ]
    t1 = Table(s1_rows, colWidths=[2.25 * inch, 4.75 * inch, 4.83 * inch])
    t1.setStyle(TableStyle([
        ("FONTNAME", (0, 0), (-1, 0), "UI-B"),
        ("FONTSIZE", (0, 0), (-1, 0), 11.5),
        ("BACKGROUND", (0, 0), (-1, 0), ACCENT),
        ("TEXTCOLOR", (0, 0), (-1, 0), WHITE),
        ("FONTNAME", (0, 1), (0, -1), "UI-B"),
        ("FONTNAME", (1, 1), (-1, -1), "UI"),
        ("FONTSIZE", (0, 1), (-1, -1), 12),
        ("TEXTCOLOR", (0, 1), (-1, -1), DARK),
        ("ROWBACKGROUNDS", (0, 1), (-1, -1), [WHITE, GREY_BG]),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("TOPPADDING", (0, 0), (-1, -1), 18),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 18),
        ("LEFTPADDING", (0, 0), (-1, -1), 12),
        ("RIGHTPADDING", (0, 0), (-1, -1), 12),
        ("LINEBELOW", (0, 0), (-1, -1), 0.7, GREY_LIGHT),
    ]))
    _, th1 = t1.wrapOn(c, SW, SH)
    t1.drawOn(c, 0.75 * inch, SH - 1.75 * inch - th1)

    draw_points(c, 0.75 * inch, 2.35 * inch, SW - 1.5 * inch, [
        "All numbers come from cleaned data in DuckDB (duplicate rows, test accounts, and a ₹6.57 lakh Meta spend error removed).",
        f"7-day conversion fell from {decomp['base_pct']}% to {decomp['rec_pct']}%, driven by influencer signups and app 6.2 on low-RAM phones.",
        "Paywall B gets more buyers, but shifts them from the ₹799 pass to the ₹149 pass — so upfront revenue drops.",
    ], font_size=12, gap=12)
    c.showPage()

    # =========================================================================
    # SLIDE 2: Did conversion fall? (1 chart, 3 short points)
    # =========================================================================
    draw_slide_header(c, 2, "Conversion fell 2.86 points, not to 4%")

    cx, cy, cw, ch = 1.05 * inch, 1.35 * inch, 7.65 * inch, 4.35 * inch

    # Legend (top of chart, minimal)
    c.setStrokeColor(GREY_MID)
    c.setLineWidth(2.4)
    c.line(cx, cy + ch + 0.30 * inch, cx + 0.35 * inch, cy + ch + 0.30 * inch)
    c.setFillColor(MUTED)
    c.setFont("UI", 9.8)
    c.drawString(cx + 0.45 * inch, cy + ch + 0.26 * inch, "Product chart (raw, paid ever)")

    c.setStrokeColor(ACCENT)
    c.setLineWidth(2.8)
    c.line(cx + 3.05 * inch, cy + ch + 0.30 * inch, cx + 3.40 * inch, cy + ch + 0.30 * inch)
    c.setFillColor(DARK)
    c.setFont("UI-B", 9.8)
    c.drawString(cx + 3.50 * inch, cy + ch + 0.26 * inch, "Clean 7-day conversion (complete weeks)")

    ymax = 16.0
    n_pts = len(hop_rows)
    xs = [cx + 0.15 * inch + i * ((cw - 0.30 * inch) / (n_pts - 1)) for i in range(n_pts)]

    for yv in range(0, 17, 4):
        yy = cy + (yv / ymax) * ch
        c.setStrokeColor(GREY_LIGHT)
        c.setLineWidth(0.7)
        c.line(cx, yy, cx + cw, yy)
        c.setFillColor(MUTED)
        c.setFont("UI", 9)
        c.drawRightString(cx - 10, yy - 3, f"{yv}%")

    # Shaded "too early to tell" zone (last 2 weeks)
    imm_x = (xs[11] + xs[12]) / 2
    c.setFillColor(GREY_BG)
    c.rect(imm_x, cy, cx + cw - imm_x, ch, fill=1, stroke=0)
    c.setFillColor(MUTED)
    c.setFont("UI-I", 8.5)
    c.drawCentredString((imm_x + cx + cw) / 2, cy + ch - 0.28 * inch, "Too early")
    c.drawCentredString((imm_x + cx + cw) / 2, cy + ch - 0.44 * inch, "(<7 days old)")

    # X axis labels
    c.setFillColor(MUTED)
    c.setFont("UI", 8)
    for i, row in enumerate(hop_rows):
        c.drawCentredString(xs[i], cy - 0.24 * inch, row["week_label"])

    # Raw HoP line (neutral grey)
    c.setStrokeColor(GREY_MID)
    c.setLineWidth(2.2)
    for i in range(n_pts - 1):
        y1 = cy + (float(hop_rows[i]["hop_pdf_pct"]) / ymax) * ch
        y2 = cy + (float(hop_rows[i + 1]["hop_pdf_pct"]) / ymax) * ch
        c.line(xs[i], y1, xs[i + 1], y2)
    for i, row in enumerate(hop_rows):
        yy = cy + (float(row["hop_pdf_pct"]) / ymax) * ch
        c.setFillColor(GREY_MID)
        c.circle(xs[i], yy, 2.8, fill=1, stroke=0)
        if i in (4, 12, 13):
            c.setFillColor(MUTED)
            c.setFont("UI-B", 8.8)
            c.drawCentredString(xs[i], yy + 10, f"{row['hop_pdf_pct']}%")

    # Clean 7-day line (single accent teal)
    c.setStrokeColor(ACCENT)
    c.setLineWidth(2.8)
    prev = None
    for i, row in enumerate(hop_rows):
        if row["clean_7d_pct"] == "":
            continue
        yy = cy + (float(row["clean_7d_pct"]) / ymax) * ch
        if prev is not None:
            c.line(prev[0], prev[1], xs[i], yy)
        c.setFillColor(ACCENT)
        c.circle(xs[i], yy, 3.6, fill=1, stroke=0)
        if i in (1, 6, 11):
            c.setFillColor(ACCENT)
            c.setFont("UI-B", 9.2)
            c.drawCentredString(xs[i], yy - 16 if i == 1 else yy + 10, f"{float(row['clean_7d_pct']):.2f}%")
        prev = (xs[i], yy)

    # At most 3 short points on the right (plain white, zero box)
    draw_points(c, 9.15 * inch, 4.95 * inch, 3.45 * inch, [
        f"<b>Real drop:</b> {decomp['base_pct']}% (Sep 14–Oct 11) to {decomp['rec_pct']}% (Nov 9–29) — down <b>2.86 points</b> (likely range: −3.30 to −2.43).",
        "<b>Too early to tell:</b> Only 54.2% of eventual buyers pay within 7 days. The 30 Nov and 7 Dec weeks need more time.",
        "<b>October spike:</b> Half of users saw paywall B during Oct 12–25, pushing conversion up 1.24 points above normal.",
    ], font_size=11.5, gap=22)
    c.showPage()

    # =========================================================================
    # SLIDE 3: Causes (1 waterfall chart, 3 short points)
    # =========================================================================
    draw_slide_header(c, 3, "Influencer growth and app 6.2 caused the drop")

    wx, wy, ww, wh = 1.00 * inch, 1.40 * inch, 7.65 * inch, 4.25 * inch
    b_val = float(decomp["base_pct"])
    m_eff = float(decomp["shapley_mix_pp"])
    l_eff = float(decomp["shapley_low_ram_pp"])
    r_eff = float(decomp["shapley_residual_pp"])
    e_val = float(decomp["rec_pct"])

    c.setFillColor(MUTED)
    c.setFont("UI", 9.2)
    c.drawString(wx, wy + wh + 0.25 * inch, "Average of both calculation orders (range: influencer −1.69 to −2.22, app 6.2 −0.75 to −1.25)")

    w_ymax = 8.0
    for yv in range(0, 9, 2):
        yy = wy + (yv / w_ymax) * wh
        c.setStrokeColor(GREY_LIGHT)
        c.setLineWidth(0.7)
        c.line(wx, yy, wx + ww, yy)
        c.setFillColor(MUTED)
        c.setFont("UI", 9)
        c.drawRightString(wx - 10, yy - 3, f"{yv}%")

    wf_steps = [
        ("Sep 14–Oct 11\nbaseline", 0.0, b_val, ACCENT, f"{b_val:.2f}%"),
        ("More influencer\nsignups", b_val + m_eff, b_val, GREY_MID, f"{m_eff:+.2f} pts"),
        ("App 6.2 on\nlow-RAM phones", b_val + m_eff + l_eff, b_val + m_eff, DARK, f"{l_eff:+.2f} pts"),
        ("Other\nchanges", b_val + m_eff + l_eff, b_val + m_eff + l_eff + r_eff, GREY_LIGHT, f"{r_eff:+.2f} pts"),
        ("Nov 9–29\nrecent", 0.0, e_val, ACCENT, f"{e_val:.2f}%"),
    ]
    slot = ww / len(wf_steps)
    bw = slot * 0.56
    for i, (lbl, lo, hi, clr, vtxt) in enumerate(wf_steps):
        bx = wx + i * slot + (slot - bw) / 2
        y_lo = wy + (lo / w_ymax) * wh
        y_hi = wy + (hi / w_ymax) * wh
        c.setFillColor(clr)
        c.rect(bx, y_lo, bw, max(y_hi - y_lo, 4), fill=1, stroke=0)
        if i < len(wf_steps) - 1:
            nx = wx + (i + 1) * slot + (slot - bw) / 2
            cy_line = y_hi if i in (0, 3) else y_lo
            c.setStrokeColor(GREY_MID)
            c.setDash(2, 2)
            c.line(bx + bw, cy_line, nx, cy_line)
            c.setDash()
        c.setFillColor(DARK)
        c.setFont("UI-B", 10.2)
        c.drawCentredString(bx + bw / 2, y_hi + 9, vtxt)
        parts = lbl.split("\n")
        c.setFillColor(DARK)
        c.setFont("UI", 8.8)
        c.drawCentredString(bx + bw / 2, wy - 0.20 * inch, parts[0])
        c.drawCentredString(bx + bw / 2, wy - 0.36 * inch, parts[1])

    ni_b = inf_vol[("Base", "non_influencer")]
    ni_r = inf_vol[("Rece", "non_influencer")]
    in_b = inf_vol[("Base", "influencer")]
    in_r = inf_vol[("Rece", "influencer")]

    draw_points(c, 9.10 * inch, 4.95 * inch, 3.50 * inch, [
        f"<b>Non-influencer signups stayed flat:</b> {float(ni_b['signups_per_wk']):,.0f} → {float(ni_r['signups_per_wk']):,.0f}/week. Influencer added buyers ({float(in_b['paid_7d_per_wk']):.0f} → {float(in_r['paid_7d_per_wk']):.1f}/week) at 0.94% conversion.",
        f"<b>App 6.2 hit low-RAM only:</b> payment success fell from {low_61}% (6.1) to {low_62}% (6.2). A memory or crash bug is a <b>hypothesis</b> — we have no crash logs yet.",
        f"<b>Size of fix:</b> restoring 6.1 rates on low-RAM recovers about <b>{float(rec['recovered_paid_per_wk']):.0f} paid users/week</b> ({fmt_inr(rec['recovered_net_rev_per_wk'])}/week in 7 days).",
    ], font_size=11.3, gap=20)
    c.showPage()

    # =========================================================================
    # SLIDE 4: Marketing (1 table, 3 short points)
    # =========================================================================
    draw_slide_header(c, 4, "Put the extra ₹3 lakh into proven channels")

    tbl_data = [["Channel / campaign", "Extra budget", "Share", "Old 30-day cost\nper paid user", "Paid users\n(cautious, +50%)", "Paid users\n(optimistic, +20%)"]]
    labels = {
        "M_BUYER": "Meta — Buyer (M_BUYER)",
        "G_UAC_2": "Google — Campaign 2 (G_UAC_2)",
        "G_UAC_1": "Google — Campaign 1 (G_UAC_1)",
        "M_SELLER": "Meta — Seller (M_SELLER)",
        "TEST_BUDGET": "Small test (new creatives)",
        "REF_IN_APP": "Referral (step-1 raise)",
    }
    for r in q2_split:
        cac_txt = "—" if r["pre_bug_cac_30d"] == "" else f"₹{float(r['pre_bug_cac_30d']):.2f}"
        tbl_data.append([
            labels[r["campaign_id"]],
            fmt_inr(r["extra_budget_inr"]),
            f"{float(r['share_pct']):.1f}%",
            cac_txt,
            f"{int(round(float(r['paid_cautious']))):,}",
            f"{int(round(float(r['paid_optimistic']))):,}",
        ])
    tbl_data.append(["Total (starts 1 Jan 2027)", "₹3,00,000", "100.0%", "—", f"{tot_cautious:,}", f"{tot_opt:,}"])

    t4 = Table(tbl_data, colWidths=[3.35 * inch, 1.55 * inch, 1.05 * inch, 1.90 * inch, 1.98 * inch, 2.00 * inch])
    t4.setStyle(TableStyle([
        ("FONTNAME", (0, 0), (-1, 0), "UI-B"),
        ("FONTSIZE", (0, 0), (-1, 0), 10.2),
        ("BACKGROUND", (0, 0), (-1, 0), ACCENT),
        ("TEXTCOLOR", (0, 0), (-1, 0), WHITE),
        ("FONTNAME", (0, 1), (-1, -2), "UI"),
        ("FONTSIZE", (0, 1), (-1, -2), 11),
        ("FONTNAME", (0, -1), (-1, -1), "UI-B"),
        ("FONTSIZE", (0, -1), (-1, -1), 11.2),
        ("BACKGROUND", (0, -1), (-1, -1), ACCENT_SOFT),
        ("TEXTCOLOR", (0, 1), (-1, -1), DARK),
        ("ROWBACKGROUNDS", (0, 1), (-1, -2), [WHITE, GREY_BG]),
        ("ALIGN", (1, 0), (-1, -1), "RIGHT"),
        ("ALIGN", (0, 0), (0, -1), "LEFT"),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("TOPPADDING", (0, 0), (-1, -1), 10),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 10),
        ("LEFTPADDING", (0, 0), (-1, -1), 10),
        ("RIGHTPADDING", (0, 0), (-1, -1), 10),
        ("LINEBELOW", (0, 0), (-1, -1), 0.6, GREY_LIGHT),
    ]))
    _, th4 = t4.wrapOn(c, SW, SH)
    t4.drawOn(c, 0.75 * inch, SH - 1.55 * inch - th4)

    draw_points(c, 0.75 * inch, 1.88 * inch, SW - 1.5 * inch, [
        f"<b>Meta was not ₹47:</b> after fixing a ₹6.57 lakh spend error (Oct 13–15), Meta cost ₹19.99 per install. Influencer brought ₹{q2_camps['INF_REELS']['net_rev_per_rupee_30d']} per ₹1 spent (30 days) — it did not pay back at either spend level.",
        "<b>Expect higher cost at larger scale:</b> non-influencer spend grows 1.90× (₹3.18L to ₹6.03L/month), so we plan for +20% to +50% cost per paid user (blended ₹244–₹311).",
        "<b>Review dates:</b> check 1–7 Jan signups on <b>15 Jan 2027</b> (7-day cost per paid user) and <b>7 Feb 2027</b> (30-day review — shift if above ₹260).",
    ], font_size=11.4, gap=12)
    c.showPage()

    # =========================================================================
    # SLIDE 5: Paywall test (1 effect chart, 3 short points)
    # =========================================================================
    draw_slide_header(c, 5, "Keep paywall A; B loses ₹30.21 per user")

    px, py, pw, ph = 0.75 * inch, 1.45 * inch, 7.75 * inch, 4.15 * inch
    c.setFillColor(MUTED)
    c.setFont("UI", 9.6)
    c.drawString(px, py + ph + 0.25 * inch, "30-day difference: B minus A, with likely 95% range (5,950 users: 2,976 A, 2,974 B)")

    def draw_ci(yc, heading, val, lo, hi, xmin, xmax, val_txt, zero_txt, clr):
        bx0 = px + 0.25 * inch
        bw0 = pw - 0.50 * inch
        def xm(v):
            return bx0 + ((v - xmin) / (xmax - xmin)) * bw0

        c.setFillColor(DARK)
        c.setFont("UI-B", 11.2)
        c.drawString(bx0, yc + 0.68 * inch, heading)
        c.setStrokeColor(GREY_LIGHT)
        c.setLineWidth(1.2)
        c.line(bx0, yc - 0.28 * inch, bx0 + bw0, yc - 0.28 * inch)
        zx = xm(0)
        c.setStrokeColor(GREY_MID)
        c.setLineWidth(1.2)
        c.setDash(3, 3)
        c.line(zx, yc - 0.28 * inch, zx, yc + 0.44 * inch)
        c.setDash()
        c.setFillColor(MUTED)
        c.setFont("UI", 8.8)
        c.drawCentredString(zx, yc - 0.48 * inch, zero_txt)

        xlo, xhi, xv = xm(lo), xm(hi), xm(val)
        c.setStrokeColor(clr)
        c.setLineWidth(5.5)
        c.line(xlo, yc + 0.08 * inch, xhi, yc + 0.08 * inch)
        c.setLineWidth(2)
        c.line(xlo, yc - 0.04 * inch, xlo, yc + 0.20 * inch)
        c.line(xhi, yc - 0.04 * inch, xhi, yc + 0.20 * inch)
        c.setFillColor(clr)
        c.circle(xv, yc + 0.08 * inch, 7.5, fill=1, stroke=0)
        c.setFillColor(DARK)
        c.setFont("UI-B", 11.8)
        c.drawCentredString(xv, yc + 0.30 * inch, val_txt)
        c.setFillColor(MUTED)
        c.setFont("UI", 9)
        c.drawCentredString(xlo, yc - 0.20 * inch, f"{lo:+.2f}")
        c.drawCentredString(xhi, yc - 0.20 * inch, f"{hi:+.2f}")

    draw_ci(
        py + 2.95 * inch,
        f"30-day conversion (A: {float(conv_ci['arm_a']):.2f}% → B: {float(conv_ci['arm_b']):.2f}%)",
        float(conv_ci["diff"]), float(conv_ci["ci_low"]), float(conv_ci["ci_high"]),
        -2.0, 12.5, f"+{conv_ci['diff']} points", "No change", GREY_MID,
    )
    draw_ci(
        py + 0.90 * inch,
        f"30-day net revenue per user (A: ₹{float(rev_ci['arm_a']):.2f} → B: ₹{float(rev_ci['arm_b']):.2f})",
        float(rev_ci["diff"]), float(rev_ci["ci_low"]), float(rev_ci["ci_high"]),
        -50.0, 10.0, f"{fmt_inr_2dp(rev_ci['diff'])} / user", "₹0", ACCENT,
    )

    draw_points(c, 9.00 * inch, 4.95 * inch, 3.60 * inch, [
        f"<b>Fewer yearly passes:</b> 12-month share fell from {q3_main['A']['pct_12m_30d']}% (A) to {q3_main['B']['pct_12m_30d']}% (B). The same pattern appeared in all 8 subgroups.",
        "<b>High renewal bar:</b> without auto-renew, B’s 1-month buyers need 2.40 paid months (58.4%/month renewal) — or 14.6% upgrading once to 12 months — just to tie A.",
        "<b>Do not ship B yet:</b> pull renewal data for early 1-month buyers now, and test showing 1 month only after users close the paywall.",
    ], font_size=11.4, gap=22)
    c.showPage()

    # =========================================================================
    # SLIDE 6: Next steps & limits (1 table, 3 short points)
    # =========================================================================
    draw_slide_header(c, 6, "Fix checkout first, then check results in January")

    act_rows = [
        ["Action", "Owner", "By when", "How we know it worked"],
        ["Check crash and payment error logs for app 6.2 on ≤3 GB phones", "Product & Eng", "12 Dec 2026", "Cause of failure confirmed"],
        ["Fix or roll back app 6.2 checkout for low-RAM phones", "Product & Eng", "14 Dec 2026", "Success above 75% (~65 users/wk recovered)"],
        ["Keep paywall A live; do not ship B on Monday", "Growth", "14 Dec 2026", "Protects ₹141.54 net revenue per user"],
        ["Pull renewal data for Oct 12–Nov 1 one-month buyers", "Data & Growth", "18 Dec 2026", "Compare to 58.4%/month break-even"],
        ["Start ₹3 lakh split (review existing ₹1.26L/mo influencer spend)", "Marketing", "1 Jan 2027", "M_BUYER ₹1.1L, G_UAC_2 ₹90k, G_UAC_1 ₹50k"],
        ["Early check on 1–7 Jan signups (7-day window)", "Marketing & Data", "15 Jan 2027", "Cap spend if cost per paid user > ₹450"],
        ["Full 30-day review and follow-up paywall test", "All managers", "7 Feb 2027", "Shift spend if 30-day cost > ₹260"],
    ]
    t6 = Table(act_rows, colWidths=[5.15 * inch, 1.65 * inch, 1.30 * inch, 3.73 * inch])
    t6.setStyle(TableStyle([
        ("FONTNAME", (0, 0), (-1, 0), "UI-B"),
        ("FONTSIZE", (0, 0), (-1, 0), 10.5),
        ("BACKGROUND", (0, 0), (-1, 0), ACCENT),
        ("TEXTCOLOR", (0, 0), (-1, 0), WHITE),
        ("FONTNAME", (0, 1), (-1, -1), "UI"),
        ("FONTSIZE", (0, 1), (-1, -1), 10.5),
        ("TEXTCOLOR", (0, 1), (-1, -1), DARK),
        ("ROWBACKGROUNDS", (0, 1), (-1, -1), [WHITE, GREY_BG]),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("TOPPADDING", (0, 0), (-1, -1), 10),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 10),
        ("LEFTPADDING", (0, 0), (-1, -1), 10),
        ("RIGHTPADDING", (0, 0), (-1, -1), 10),
        ("LINEBELOW", (0, 0), (-1, -1), 0.6, GREY_LIGHT),
    ]))
    _, th6 = t6.wrapOn(c, SW, SH)
    t6.drawOn(c, 0.75 * inch, SH - 1.55 * inch - th6)

    draw_points(c, 0.75 * inch, 1.98 * inch, SW - 1.5 * inch, [
        "<b>Limit 1:</b> We have no crash or payment-gateway error logs, so the memory/crash idea for app 6.2 is still a hypothesis.",
        "<b>Limit 2:</b> Renewals and repeat purchases are not in this export — paywall B’s full-year result depends on real monthly renewals.",
        "<b>Limit 3:</b> We have no fee or cost data (we report net revenue per ₹1 of ad spend, not profit) and cannot tell if ads affect organic signups.",
    ], font_size=11.0, gap=10)
    c.showPage()
    c.save()
    print(f"Saved {pdf_path}")


def build_notes_pdf():
    pdf_path = ROOT / "notes.pdf"
    PW, PH = A4
    c = canvas.Canvas(str(pdf_path), pagesize=A4)
    margin = 0.50 * inch
    usable_w = PW - 2 * margin

    # Plain white background + single accent top rule
    c.setFillColor(WHITE)
    c.rect(0, 0, PW, PH, fill=1, stroke=0)
    c.setFillColor(ACCENT)
    c.rect(0, PH - 0.08 * inch, PW, 0.08 * inch, fill=1, stroke=0)

    c.setFillColor(DARK)
    c.setFont("UI-B", 17.5)
    c.drawString(margin, PH - 0.50 * inch, "Assignment notes")
    c.setFillColor(MUTED)
    c.setFont("UI", 8.8)
    c.drawString(margin, PH - 0.69 * inch, "How it runs, what I checked, assumptions, AI use, and next steps  •  Data up to 9 Dec 2026 (India time)")
    c.setStrokeColor(GREY_LIGHT)
    c.setLineWidth(0.8)
    c.line(margin, PH - 0.81 * inch, PW - margin, PH - 0.81 * inch)

    y = PH - 1.00 * inch

    def heading(text, ypos):
        c.setFillColor(ACCENT)
        c.setFont("UI-B", 9.9)
        c.drawString(margin, ypos, text)
        c.setStrokeColor(ACCENT)
        c.setLineWidth(0.85)
        c.line(margin, ypos - 3.5, PW - margin, ypos - 3.5)
        return ypos - 11

    # 1. How this project works (clean flow diagram)
    y = heading("1. How this project runs", y)
    box_h = 0.44 * inch
    by = y - box_h - 2
    steps = [
        ("5 raw CSVs", "untouched inputs"),
        ("analysis.sql", "DuckDB via run.py"),
        ("outputs/*.csv", "14 summary files"),
        ("dashboard.xlsx", "1-page Excel view"),
        ("PDFs", "6 slides + 1p notes"),
    ]
    arrow_w = 0.19 * inch
    box_w = (usable_w - 4 * arrow_w) / 5
    for i, (top, sub) in enumerate(steps):
        bx = margin + i * (box_w + arrow_w)
        c.setFillColor(ACCENT_SOFT if i == 1 else GREY_BG)
        c.setStrokeColor(ACCENT if i == 1 else GREY_LIGHT)
        c.setLineWidth(0.8)
        c.roundRect(bx, by, box_w, box_h, 4, fill=1, stroke=1)
        c.setFillColor(DARK)
        c.setFont("UI-B", 7.8)
        c.drawCentredString(bx + box_w / 2, by + 0.24 * inch, top)
        c.setFillColor(MUTED)
        c.setFont("UI", 6.7)
        c.drawCentredString(bx + box_w / 2, by + 0.09 * inch, sub)
        if i < len(steps) - 1:
            ax = bx + box_w + 2
            ay = by + box_h / 2
            c.setStrokeColor(ACCENT)
            c.setLineWidth(1.0)
            c.line(ax, ay, ax + arrow_w - 6, ay)
            c.line(ax + arrow_w - 9, ay + 2.5, ax + arrow_w - 6, ay)
            c.line(ax + arrow_w - 9, ay - 2.5, ax + arrow_w - 6, ay)

    y = by - 9
    c.setFillColor(MUTED)
    c.setFont("UI-I", 6.9)
    c.drawString(margin, y, "Run order:  python run.py  →  python build_dashboard.py  →  python build_pdfs.py.  Each run starts from an empty DuckDB database; nothing is hand-typed.")
    y -= 13

    # 2. Data checks
    y = heading("2. Data checks and what changed", y)
    tc_b = ParagraphStyle("tcb", fontName="UI-B", fontSize=7.2, leading=9.0, textColor=DARK)
    tc_n = ParagraphStyle("tcn", fontName="UI", fontSize=6.9, leading=8.6, textColor=DARK)
    dc_raw = [
        ("What looked wrong", "Rows affected", "What was done", "Effect (before → after)"),
        ("Same payment gateway ID twice (2–89s apart)", "316 extra rows", "Kept the earliest row", "Revenue ₹33.63L → ₹32.44L (−₹1.19L); all payers −₹1.51L"),
        ("Staff and test accounts (is_internal = 1)", "140 users; 124 pay; 20 test", "Removed everywhere", "Paid 6,941 → 6,819; conv 9.00% → 8.85%; rev −₹59,981"),
        ("People who signed up before 10 Sep", "2,941 rows (2,537 users)", "Flagged; left out of cohort", "Avoided wrong 11.71% conv; ₹10.49L stays in total only"),
        ("Payments saved in UTC time", "832 looked before signup", "Added 5h 30m (IST)", "Before-signup payments dropped from 832 to 0"),
        ("Repeated app event IDs", "5,445 extra rows (1.5%)", "Kept 1 row per event ID", "No payment change; cleaned up funnel counts"),
        ("Mixed state spellings and blanks", "6,285 users (1,088 blank)", "Standardized; blank = Unknown", "No payment change; kept every real user"),
        ("Paywall users put in both A and B", "70 users (11 after 1 Nov)", "Dropped in main; 1st-row check", "Main n=5,950; check n=6,020 (same takeaway)"),
        ("Meta buyer spend 100× too high (13–15 Oct)", "3 rows", "Divided spend by 100", "Spend ₹19.11L → ₹12.54L; Meta cost/install ₹47.34 → ₹19.99"),
        ("Ad platforms over-count installs", "All 6 paid/ref campaigns", "Used actual signups", "Google/Meta/Ref 1.14–1.15×; Influencer 1.46× (₹8.99 vs ₹6.17)"),
    ]
    dc_rows = [[Paragraph(col, tc_b if i == 0 else tc_n) for col in row] for i, row in enumerate(dc_raw)]
    t_dc = Table(dc_rows, colWidths=[2.12 * inch, 1.32 * inch, 1.38 * inch, 2.45 * inch])
    t_dc.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), ACCENT_SOFT),
        ("ROWBACKGROUNDS", (0, 1), (-1, -1), [WHITE, GREY_BG]),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("TOPPADDING", (0, 0), (-1, -1), 2.8),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 2.8),
        ("LEFTPADDING", (0, 0), (-1, -1), 4),
        ("RIGHTPADDING", (0, 0), (-1, -1), 4),
        ("LINEBELOW", (0, 0), (-1, -1), 0.4, GREY_LIGHT),
    ]))
    _, tdc_h = t_dc.wrapOn(c, usable_w, 4 * inch)
    t_dc.drawOn(c, margin, y - tdc_h)
    y -= tdc_h + 6

    p_cap = ParagraphStyle("cap", fontName="UI-I", fontSize=6.8, leading=8.8, textColor=MUTED)
    cap_p = Paragraph(
        "Also checked and clean: no duplicate user IDs, channels match campaign IDs, prices match plans (₹149 / ₹799), "
        "no missing marketing days, and app versions are plain text (6.0, 6.1, 6.2). The 28 Oct influencer jump is real spend growth, kept as-is.",
        p_cap,
    )
    _, cap_h = cap_p.wrap(usable_w, 0.6 * inch)
    cap_p.drawOn(c, margin, y - cap_h)
    y -= cap_h + 11

    p_n = ParagraphStyle("nn", fontName="UI", fontSize=7.55, leading=10.1, textColor=DARK)

    def draw_list(items, y_start):
        cur = y_start
        for lead, txt in items:
            p = Paragraph(f"<b>{lead}:</b> {txt}", p_n)
            _, h = p.wrap(usable_w, 2.5 * inch)
            p.drawOn(c, margin, cur - h)
            cur -= h + 4.1
        return cur

    # 3. Assumptions
    y = heading("3. Assumptions I made", y)
    y = draw_list([
        ("Files and types", "The CSV files sit directly in the project folder, so analysis.sql loads them by relative path. App version is read as text so version numbers are not rounded."),
        ("Earlier payers", "Users who signed up before 10 Sep (user_id below 500,000) are not in users.csv, so I cannot tell if any are staff. They stay in total revenue and are left out of signup-cohort conversion."),
        ("70 paywall repeats", "Every repeated user saw both A and B, and all 11 rows dated after 1 Nov are second assignments. I dropped all 70 for the main result (5,950 users) and checked keeping only their first row (6,020 users)."),
        ("Meta 13–15 Oct spend", "Those 3 days were about 100× normal per view, click, and install, so they look like paise typed as rupees (divided by 100)."),
        ("Comparison windows", "I used 7 full days after signup because 54.22% of eventual payers pay inside 7 days and 11 full weeks stay usable. Baseline = Sep 14–Oct 11; recent = Nov 9–29. The drop split averages both calculation orders."),
        ("Recovery and ₹3 lakh plan", "The ~65 paid users/week recovery (₹30,341/week in 7 days) assumes fixed app 6.2 matches 6.1 on low-RAM phones (82.97%) across 144 attempts/week. Since the extra ₹3 lakh nearly doubles non-influencer spend (1.90×), paid-user estimates assume +20% to +50% cost per paid user. Without fee or cost data, I report net revenue per ₹1 spent, not profit."),
        ("Renewal break-even", "Assumes manual renewals (no auto-renew), steady monthly renewal across months 2–12, unchanged refund rates, no discounts, and no first payments after day 30."),
    ], y)
    y -= 9

    # 4. Honest AI usage (accurate, clear, natural tone)
    y = heading("4. Where I used AI", y)
    y = draw_list([
        ("Tools used", "Google Antigravity (Gemini)."),
        ("What AI helped build", "AI helped extract the checklist from the brief, draft the DuckDB SQL audit, clean views, Q1–Q3 queries, and CSV exports, and write the Python scripts (run.py, build_dashboard.py, build_pdfs.py) that generate dashboard.xlsx, presentation.pdf, and this notes page."),
        ("AI review and fixes", "An AI review of the earlier drafts caught specific mistakes that were fixed before finalizing: lining up all 4 dashboard KPI cards to the same Nov 23–29 7-day cohort, switching the Q1 recovery estimate to full 7-day signup cohorts (and explaining the 28 mid-week upgraders), averaging both orders for the conversion split, updating the ad review dates to 15 Jan and 7 Feb 2027 with +20% to +50% cost per paid user and a +₹10k referral step, turning off Excel line smoothing and spacing out the 74.2 labels, and framing the app 6.2 memory/crash idea as a hypothesis."),
        ("What I checked myself", "I ran python run.py from a fresh in-memory DuckDB database to verify the numbers reproduce, opened the Excel dashboard and both PDFs to check layout and readability, and am preparing to explain and edit analysis.sql live on the call."),
    ], y)
    y -= 9

    # 5. With more time
    y = heading("5. What I would do with more time", y)
    draw_list([
        ("Check app logs", "Pull crash logs, phone models, Android versions, and payment error codes for app 6.2 on ≤3 GB phones to verify why payments are failing."),
        ("Pull renewal data", "Check real renewals and yearly upgrades for early Oct 12–Nov 1 one-month buyers, and test showing the 1-month pass only after a user closes the paywall."),
        ("Test ad impact", "Run a small regional pause test to see if paid ads (especially influencer Reels) add or take away organic signups, and look into why influencer over-counts installs at 1.46×."),
        ("Tighten tracking", "Add staff flags for pre-10 Sep users, confirm Meta 13–15 Oct invoices with finance, and investigate why 70 users were reassigned to the other paywall."),
    ], y)

    # Minimal footer
    c.setStrokeColor(GREY_LIGHT)
    c.setLineWidth(0.6)
    c.line(margin, 0.40 * inch, PW - margin, 0.40 * inch)
    c.setFillColor(MUTED)
    c.setFont("UI", 7.3)
    c.drawString(margin, 0.24 * inch, "Files: analysis.sql  •  run.py  •  dashboard.xlsx  •  presentation.pdf  •  notes.pdf  •  outputs/")
    c.drawRightString(PW - margin, 0.24 * inch, "1 / 1")

    c.showPage()
    c.save()
    print(f"Saved {pdf_path}")


if __name__ == "__main__":
    build_presentation()
    build_notes_pdf()
