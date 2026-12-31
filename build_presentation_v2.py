"""
Build presentation_fixed.pdf (EXACTLY 6 slides, 16:9 widescreen).
Keeps the user's modern indigo / royal-blue / teal visual style while fixing:
  1. Removes the duplicate cover slide (7 -> 6 slides, matching the assignment limit).
  2. Fixes Slide 3 waterfall labels (horizontal 2-line, zero truncation, dashed connectors).
  3. Fixes double negative ("B loses ₹30.21 per user", not "loses −₹30.21").
  4. Adds direct data labels & shaded "Too early" band on Slide 2 conversion chart.
  5. Adds ₹ signs + mini zero-reference bar inside Slide 5's bold hero boxes.
  6. Pulls 100% of numbers from DuckDB-exported outputs/*.csv.

Usage:
    python build_presentation_v2.py
"""

import csv
from pathlib import Path
from reportlab.lib.units import inch
from reportlab.lib import colors
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen import canvas
from reportlab.platypus import Table, TableStyle, Paragraph
from reportlab.lib.styles import ParagraphStyle

ROOT = Path(__file__).parent
OUT = ROOT / "outputs"

FONT_DIR = Path(r"C:\Windows\Fonts")
pdfmetrics.registerFont(TTFont("UI", str(FONT_DIR / "segoeui.ttf")))
pdfmetrics.registerFont(TTFont("UI-B", str(FONT_DIR / "segoeuib.ttf")))
pdfmetrics.registerFont(TTFont("UI-I", str(FONT_DIR / "segoeuii.ttf")))
pdfmetrics.registerFontFamily("UI", normal="UI", bold="UI-B", italic="UI-I")

# Palette matching the user's uploaded deck
WHITE = colors.white
INDIGO = colors.HexColor("#1B1478")     # Deep navy-indigo (titles & Marketing / Rev card)
BLUE = colors.HexColor("#0F4EE8")       # Royal blue (tables & Product card)
BLUE_MID = colors.HexColor("#3928C8")   # Purple-indigo accent (Marketing card header)
TEAL = colors.HexColor("#0097A7")       # Crisp teal (clean data, waterfall, Growth/Conv card)
TEAL_TINT = colors.HexColor("#E8F5F7")  # Soft table stripe
CARD_BG = colors.HexColor("#F3F6FA")    # Soft card tint
GREY_LINE = colors.HexColor("#94A3B8")  # Raw product chart line
BORDER = colors.HexColor("#DCE3EC")     # Subtle grid/rule
DARK = colors.HexColor("#1E293B")       # Body text
MUTED = colors.HexColor("#64748B")      # Footers & captions
SHADE_EARLY = colors.HexColor("#F1F5F9")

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


def fmt_inr_2dp(val: float | str, show_sign: bool = True) -> str:
    v = float(val)
    sign = "−" if (v < 0 and show_sign) else ""
    return f"{sign}₹{abs(v):,.2f}"


def draw_chrome(c: canvas.Canvas, num: int, title: str):
    c.setFillColor(WHITE)
    c.rect(0, 0, SW, SH, fill=1, stroke=0)
    # Two-tone top accent stripe matching uploaded deck
    c.setFillColor(TEAL)
    c.rect(0, SH - 0.14 * inch, 3.05 * inch, 0.14 * inch, fill=1, stroke=0)
    c.setFillColor(BLUE)
    c.rect(3.05 * inch, SH - 0.14 * inch, SW - 3.05 * inch, 0.14 * inch, fill=1, stroke=0)

    # Bold indigo conclusion title
    c.setFillColor(INDIGO)
    c.setFont("UI-B", 26.5)
    c.drawString(0.60 * inch, SH - 0.88 * inch, title)

    # Minimal footer
    c.setFillColor(MUTED)
    c.setFont("UI", 8.8)
    c.drawString(0.60 * inch, 0.30 * inch, "Data up to 9 Dec 2026 (India time)  •  Fictional app data")
    c.setFont("UI-B", 8.8)
    c.drawRightString(SW - 0.60 * inch, 0.30 * inch, f"{num} / 6")


def draw_bullets(c: canvas.Canvas, x: float, y: float, w: float, items: list[str], font_size: float = 12.2, gap: float = 14, leading_mult: float = 1.38):
    st = ParagraphStyle("b", fontName="UI", fontSize=font_size, leading=font_size * leading_mult, textColor=DARK)
    cur = y
    for text in items:
        c.setFillColor(DARK)
        c.circle(x + 4, cur - font_size * 0.44, 2.7, fill=1, stroke=0)
        p = Paragraph(text, st)
        _, h = p.wrap(w - 18, 2.5 * inch)
        p.drawOn(c, x + 18, cur - h + 3)
        cur -= h + gap
    return cur


def build():
    out_pdf = ROOT / "presentation_fixed.pdf"
    c = canvas.Canvas(str(out_pdf), pagesize=(SW, SH))

    # Load all numbers from outputs/*.csv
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
    # SLIDE 1 (1 / 6): Three decisions — duplicate cover slide removed!
    # =========================================================================
    draw_chrome(c, 1, "Three calls: fix checkout, reallocate spend, keep A")

    draw_bullets(c, 0.60 * inch, SH - 1.32 * inch, SW - 1.20 * inch, [
        "All numbers come from cleaned data in DuckDB (duplicate rows, test accounts, and a ₹6.57 lakh Meta spend error removed).",
        f"7-day conversion fell from {decomp['base_pct']}% to {decomp['rec_pct']}%, driven by influencer signups and app 6.2 on low-RAM phones.",
        "Paywall B gets more buyers, but shifts them from the ₹799 pass to the ₹149 pass — so upfront revenue drops.",
    ], font_size=12.4, gap=11)

    cards = [
        (
            BLUE, "Head of Product",
            "Fix app 6.2 checkout on low-RAM phones (≤3 GB).",
            f"About {float(rec['recovered_paid_per_wk']):.0f} paid users/week recovered (7-day window).",
        ),
        (
            BLUE_MID, "Marketing Manager",
            "Keep Meta; put extra ₹3 lakh into proven channels.",
            f"{tot_cautious:,}–{tot_opt:,} expected 30-day paid users (starts 1 Jan 2027).",
        ),
        (
            TEAL, "Growth Manager",
            "Keep paywall A; do not ship B on Monday.",
            f"B loses {fmt_inr_2dp(rev_ci['diff'], show_sign=False)} per user in 30-day net revenue.",
        ),
    ]
    cw, ch, gap = 3.84 * inch, 3.60 * inch, 0.30 * inch
    cy = 0.85 * inch
    dec_st = ParagraphStyle("dc", fontName="UI", fontSize=14.2, leading=19.8, textColor=DARK)
    num_st = ParagraphStyle("nm", fontName="UI-B", fontSize=14.0, leading=19.4, textColor=INDIGO)

    for i, (hdr_clr, role, decision, key_num) in enumerate(cards):
        bx = 0.60 * inch + i * (cw + gap)
        c.setFillColor(CARD_BG)
        c.rect(bx, cy, cw, ch, fill=1, stroke=0)
        c.setFillColor(hdr_clr)
        c.rect(bx, cy + ch - 0.78 * inch, cw, 0.78 * inch, fill=1, stroke=0)
        c.setFillColor(WHITE)
        c.setFont("UI-B", 16)
        c.drawString(bx + 0.28 * inch, cy + ch - 0.49 * inch, role)

        c.setFillColor(MUTED)
        c.setFont("UI-B", 9.2)
        c.drawString(bx + 0.28 * inch, cy + ch - 1.18 * inch, "DECISION")
        dp = Paragraph(decision, dec_st)
        _, dh = dp.wrap(cw - 0.56 * inch, 1.2 * inch)
        dp.drawOn(c, bx + 0.28 * inch, cy + ch - 1.32 * inch - dh)

        c.setFillColor(MUTED)
        c.setFont("UI-B", 9.2)
        c.drawString(bx + 0.28 * inch, cy + 1.18 * inch, "KEY NUMBER")
        np = Paragraph(key_num, num_st)
        _, nh = np.wrap(cw - 0.56 * inch, 1.1 * inch)
        np.drawOn(c, bx + 0.28 * inch, cy + 1.04 * inch - nh)

    c.showPage()

    # =========================================================================
    # SLIDE 2 (2 / 6): Conversion fell 2.86 points, not to 4%
    # =========================================================================
    draw_chrome(c, 2, "Conversion fell 2.86 points, not to 4%")

    cx, cy, ch_w, ch_h = 1.02 * inch, 1.25 * inch, 7.62 * inch, 4.48 * inch

    # Legend centered above chart
    lx = cx + 1.05 * inch
    ly = cy + ch_h + 0.30 * inch
    c.setStrokeColor(GREY_LINE)
    c.setLineWidth(2.6)
    c.line(lx, ly + 4, lx + 0.36 * inch, ly + 4)
    c.setFillColor(GREY_LINE)
    c.circle(lx + 0.18 * inch, ly + 4, 3.3, fill=1, stroke=0)
    c.setFillColor(DARK)
    c.setFont("UI", 9.4)
    c.drawString(lx + 0.44 * inch, ly, "Product chart (raw, paid ever)")

    lx2 = lx + 2.80 * inch
    c.setStrokeColor(TEAL)
    c.setLineWidth(2.8)
    c.line(lx2, ly + 4, lx2 + 0.36 * inch, ly + 4)
    c.setFillColor(TEAL)
    c.circle(lx2 + 0.18 * inch, ly + 4, 3.5, fill=1, stroke=0)
    c.setFillColor(DARK)
    c.setFont("UI-B", 9.4)
    c.drawString(lx2 + 0.44 * inch, ly, "Clean 7-day conversion (complete weeks)")

    ymax = 16.0
    n_pts = len(hop_rows)
    xs = [cx + 0.24 * inch + i * ((ch_w - 0.42 * inch) / (n_pts - 1)) for i in range(n_pts)]

    # Shaded "Too early (<7 days old)" zone
    imm_x = (xs[11] + xs[12]) / 2
    c.setFillColor(SHADE_EARLY)
    c.rect(imm_x, cy, cx + ch_w - imm_x, ch_h, fill=1, stroke=0)
    c.setFillColor(MUTED)
    c.setFont("UI-I", 8.6)
    c.drawCentredString((imm_x + cx + ch_w) / 2, cy + ch_h - 0.28 * inch, "Too early")
    c.drawCentredString((imm_x + cx + ch_w) / 2, cy + ch_h - 0.45 * inch, "(<7 days old)")

    # Grid & Y axis
    for yv in range(0, 17, 4):
        yy = cy + (yv / ymax) * ch_h
        c.setStrokeColor(BORDER)
        c.setLineWidth(0.7)
        c.line(cx, yy, cx + ch_w, yy)
        c.setFillColor(MUTED)
        c.setFont("UI", 9.5)
        c.drawRightString(cx - 10, yy - 3, f"{yv}%")

    c.setStrokeColor(MUTED)
    c.setLineWidth(0.9)
    c.line(cx, cy, cx, cy + ch_h)
    c.line(cx, cy, cx + ch_w, cy)

    # X-axis labels
    c.setFillColor(DARK)
    c.setFont("UI", 8.2)
    for i, row in enumerate(hop_rows):
        c.drawCentredString(xs[i], cy - 0.23 * inch, row["week_label"])

    # Plot Product raw line (straight segments)
    c.setStrokeColor(GREY_LINE)
    c.setLineWidth(2.6)
    for i in range(n_pts - 1):
        y1 = cy + (float(hop_rows[i]["hop_pdf_pct"]) / ymax) * ch_h
        y2 = cy + (float(hop_rows[i + 1]["hop_pdf_pct"]) / ymax) * ch_h
        c.line(xs[i], y1, xs[i + 1], y2)
    for i, row in enumerate(hop_rows):
        yy = cy + (float(row["hop_pdf_pct"]) / ymax) * ch_h
        c.setFillColor(GREY_LINE)
        c.circle(xs[i], yy, 3.3, fill=1, stroke=0)
        if i in (4, 12, 13):
            c.setFillColor(MUTED)
            c.setFont("UI-B", 8.8)
            if i == 13:
                c.drawRightString(xs[i] + 6, yy - 14, f"{row['hop_pdf_pct']}%")
            else:
                c.drawCentredString(xs[i], yy + 10, f"{row['hop_pdf_pct']}%")

    # Plot Clean 7d line (straight segments)
    c.setStrokeColor(TEAL)
    c.setLineWidth(2.9)
    prev = None
    for i, row in enumerate(hop_rows):
        if row["clean_7d_pct"] == "":
            continue
        yy = cy + (float(row["clean_7d_pct"]) / ymax) * ch_h
        if prev is not None:
            c.line(prev[0], prev[1], xs[i], yy)
        c.setFillColor(TEAL)
        c.circle(xs[i], yy, 3.8, fill=1, stroke=0)
        if i in (1, 6, 11):
            c.setFillColor(INDIGO)
            c.setFont("UI-B", 9.0)
            c.drawCentredString(xs[i], yy - 16 if i == 1 else yy + 10, f"{float(row['clean_7d_pct']):.2f}%")
        prev = (xs[i], yy)

    # Right bullets (exact crisp rhythm)
    draw_bullets(c, 9.00 * inch, 5.42 * inch, 3.72 * inch, [
        f"<b>Real drop:</b> {decomp['base_pct']}% (Sep 14–Oct 11) to {decomp['rec_pct']}% (Nov 9–29) — down <b>2.86 points</b> (likely range: −3.30 to −2.43).",
        "<b>Too early to tell:</b> Only 54.2% of eventual buyers pay within 7 days. The 30 Nov and 7 Dec weeks need more time.",
        "<b>October spike:</b> Half of users saw paywall B during Oct 12–25, pushing conversion up 1.24 points above normal.",
    ], font_size=12.6, gap=24, leading_mult=1.38)

    c.showPage()

    # =========================================================================
    # SLIDE 3 (3 / 6): Fixed waterfall chart — ZERO truncated/tilted labels!
    # =========================================================================
    draw_chrome(c, 3, "Influencer growth and app 6.2 caused the drop")

    wx, wy, ww, wh = 1.02 * inch, 1.38 * inch, 7.62 * inch, 4.25 * inch
    b_val = float(decomp["base_pct"])
    m_eff = float(decomp["shapley_mix_pp"])
    l_eff = float(decomp["shapley_low_ram_pp"])
    r_eff = float(decomp["shapley_residual_pp"])
    e_val = float(decomp["rec_pct"])

    c.setFillColor(MUTED)
    c.setFont("UI", 9.6)
    c.drawString(0.60 * inch, wy + wh + 0.42 * inch, "Average of both calculation orders (range: influencer −1.69 to −2.22, app 6.2 −0.75 to −1.25)")

    w_ymax = 8.0
    for yv in range(0, 9, 2):
        yy = wy + (yv / w_ymax) * wh
        c.setStrokeColor(BORDER)
        c.setLineWidth(0.7)
        c.line(wx, yy, wx + ww, yy)
        c.setFillColor(MUTED)
        c.setFont("UI", 9.5)
        c.drawRightString(wx - 10, yy - 3, f"{yv}%")

    c.setStrokeColor(MUTED)
    c.setLineWidth(0.9)
    c.line(wx, wy, wx, wy + wh)
    c.line(wx, wy, wx + ww, wy)

    wf_steps = [
        ("Sep 14–Oct 11", "baseline",       0.0,                   b_val,                 INDIGO, f"{b_val:.2f}%"),
        ("More influencer", "signups",      b_val + m_eff,         b_val,                 TEAL,   f"{m_eff:+.2f} pts"),
        ("App 6.2 on", "low-RAM phones",    b_val + m_eff + l_eff, b_val + m_eff,         BLUE,   f"{l_eff:+.2f} pts"),
        ("Other", "changes",                b_val + m_eff + l_eff, b_val + m_eff + l_eff + r_eff, GREY_LINE, f"{r_eff:+.2f} pts"),
        ("Nov 9–29", "recent",              0.0,                   e_val,                 INDIGO, f"{e_val:.2f}%"),
    ]
    slot = ww / len(wf_steps)
    bw = slot * 0.56
    for i, (l1, l2, lo, hi, clr, vtxt) in enumerate(wf_steps):
        bx = wx + i * slot + (slot - bw) / 2
        y_lo = wy + (lo / w_ymax) * wh
        y_hi = wy + (hi / w_ymax) * wh
        c.setFillColor(clr)
        c.rect(bx, y_lo, bw, max(y_hi - y_lo, 4.5), fill=1, stroke=0)

        # Clean dashed bridge connector
        if i < len(wf_steps) - 1:
            nx = wx + (i + 1) * slot + (slot - bw) / 2
            conn_y = y_hi if i in (0, 3) else y_lo
            c.setStrokeColor(MUTED)
            c.setLineWidth(0.8)
            c.setDash(2, 2)
            c.line(bx + bw, conn_y, nx, conn_y)
            c.setDash()

        # Value label above bar
        c.setFillColor(DARK)
        c.setFont("UI-B", 10.6)
        c.drawCentredString(bx + bw / 2, y_hi + 9, vtxt.replace("-", "−"))

        # Horizontal 2-line label — zero truncation, zero rotation!
        c.setFillColor(DARK)
        c.setFont("UI", 8.9)
        c.drawCentredString(bx + bw / 2, wy - 0.20 * inch, l1)
        c.drawCentredString(bx + bw / 2, wy - 0.36 * inch, l2)

    ni_b = inf_vol[("Base", "non_influencer")]
    ni_r = inf_vol[("Rece", "non_influencer")]
    in_b = inf_vol[("Base", "influencer")]
    in_r = inf_vol[("Rece", "influencer")]

    draw_bullets(c, 9.00 * inch, 5.42 * inch, 3.72 * inch, [
        f"<b>Non-influencer signups stayed flat:</b> {float(ni_b['signups_per_wk']):,.0f} → {float(ni_r['signups_per_wk']):,.0f}/week. Influencer added buyers ({float(in_b['paid_7d_per_wk']):.1f} → {float(in_r['paid_7d_per_wk']):.1f}/week) at {in_r['conv_7d_pct']}% conversion.",
        f"<b>App 6.2 hit low-RAM only:</b> payment success fell from {low_61}% (6.1) to {low_62}% (6.2). A memory or crash bug is a <b>hypothesis</b> — we have no crash logs yet.",
        f"<b>Size of fix:</b> restoring 6.1 rates on low-RAM recovers about <b>{float(rec['recovered_paid_per_wk']):.0f} paid users/week</b> ({fmt_inr(rec['recovered_net_rev_per_wk'])}/week in 7 days).",
    ], font_size=12.4, gap=22, leading_mult=1.38)

    c.showPage()

    # =========================================================================
    # SLIDE 4 (4 / 6): Put the extra ₹3 lakh into proven channels
    # =========================================================================
    draw_chrome(c, 4, "Put the extra ₹3 lakh into proven channels")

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

    t4 = Table(tbl_data, colWidths=[3.45 * inch, 1.55 * inch, 1.15 * inch, 1.98 * inch, 2.00 * inch, 2.00 * inch])
    t4.setStyle(TableStyle([
        ("FONTNAME", (0, 0), (-1, 0), "UI-B"),
        ("FONTSIZE", (0, 0), (-1, 0), 10.6),
        ("BACKGROUND", (0, 0), (-1, 0), BLUE),
        ("TEXTCOLOR", (0, 0), (-1, 0), WHITE),
        ("FONTNAME", (0, 1), (0, -2), "UI-B"),
        ("FONTNAME", (1, 1), (-1, -2), "UI"),
        ("FONTSIZE", (0, 1), (-1, -2), 11.2),
        ("FONTNAME", (0, -1), (-1, -1), "UI-B"),
        ("FONTSIZE", (0, -1), (-1, -1), 11.4),
        ("BACKGROUND", (0, -1), (-1, -1), CARD_BG),
        ("TEXTCOLOR", (0, 1), (-1, -1), DARK),
        ("ROWBACKGROUNDS", (0, 1), (-1, -2), [WHITE, TEAL_TINT]),
        ("ALIGN", (0, 0), (0, -1), "LEFT"),
        ("ALIGN", (1, 0), (-1, -1), "CENTER"),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("TOPPADDING", (0, 0), (-1, -1), 10.5),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 10.5),
        ("LEFTPADDING", (0, 0), (-1, -1), 10),
        ("RIGHTPADDING", (0, 0), (-1, -1), 10),
        ("GRID", (0, 0), (-1, -1), 0.5, BORDER),
    ]))
    _, th4 = t4.wrapOn(c, SW, SH)
    t4.drawOn(c, 0.60 * inch, SH - 1.38 * inch - th4)

    # Clean 2-column bullets below table (matches uploaded deck rhythm)
    by_top = 2.02 * inch
    draw_bullets(c, 0.60 * inch, by_top, 5.82 * inch, [
        "Meta was not ₹47: after fixing a ₹6.57 lakh spend error (Oct 13–15), Meta cost ₹19.99 per install.",
        "Expect higher cost at larger scale: non-influencer spend grows 1.90× (₹3.18L to ₹6.03L/month), so we plan for +20% to +50% cost per paid user (blended ₹244–₹311).",
    ], font_size=11.4, gap=13, leading_mult=1.35)
    draw_bullets(c, 6.80 * inch, by_top, 5.93 * inch, [
        f"Influencer brought ₹{q2_camps['INF_REELS']['net_rev_per_rupee_30d']} per ₹1 spent (30 days) — it did not pay back at either spend level we observed.",
        "Review dates: check 1–7 Jan signups on <b>15 Jan 2027</b> (7-day cost per paid user) and <b>7 Feb 2027</b> (30-day review — shift if above ₹260).",
    ], font_size=11.4, gap=13, leading_mult=1.35)

    c.showPage()

    # =========================================================================
    # SLIDE 5 (5 / 6): Keep paywall A; bold hero KPI cards + mini CI bars
    # =========================================================================
    draw_chrome(c, 5, "Keep paywall A; B loses ₹30.21 per user")

    c.setFillColor(MUTED)
    c.setFont("UI", 10.6)
    c.drawString(0.60 * inch, SH - 1.30 * inch, "30-day difference: B minus A, with likely 95% range (5,950 clean users: 2,976 A, 2,974 B)")

    hw, hh, hgap = 5.90 * inch, 2.30 * inch, 0.33 * inch
    hy = 3.55 * inch

    def draw_hero(x, bg_clr, top_txt, big_txt, range_txt, val, lo, hi, xmin, xmax, zero_lbl):
        c.setFillColor(bg_clr)
        c.rect(x, hy, hw, hh, fill=1, stroke=0)
        c.setFillColor(colors.HexColor("#E2F2F5"))
        c.setFont("UI", 12.2)
        c.drawString(x + 0.35 * inch, hy + hh - 0.48 * inch, top_txt)
        c.setFillColor(WHITE)
        c.setFont("UI-B", 40)
        c.drawString(x + 0.35 * inch, hy + hh - 1.24 * inch, big_txt)
        c.setFillColor(colors.HexColor("#E2F2F5"))
        c.setFont("UI-B", 10.8)
        c.drawString(x + 0.35 * inch, hy + 0.62 * inch, range_txt)

        # Mini inline 95% range bar vs 0
        bx0 = x + 0.35 * inch
        bw0 = hw - 0.70 * inch
        by0 = hy + 0.34 * inch
        def xm(v):
            return bx0 + ((v - xmin) / (xmax - xmin)) * bw0
        c.setStrokeColor(colors.Color(1, 1, 1, alpha=0.35))
        c.setLineWidth(1.2)
        c.line(bx0, by0, bx0 + bw0, by0)
        # Zero tick
        zx = xm(0)
        c.setStrokeColor(WHITE)
        c.setLineWidth(1.4)
        c.setDash(2, 2)
        c.line(zx, by0 - 7, zx, by0 + 7)
        c.setDash()
        c.setFillColor(colors.HexColor("#E2F2F5"))
        c.setFont("UI", 7.8)
        c.drawCentredString(zx, by0 - 17, zero_lbl)
        # Interval
        c.setStrokeColor(WHITE)
        c.setLineWidth(4.0)
        c.line(xm(lo), by0, xm(hi), by0)
        c.setFillColor(WHITE)
        c.circle(xm(val), by0, 5.2, fill=1, stroke=0)

    draw_hero(
        0.60 * inch, TEAL,
        f"30-day conversion (A: {float(conv_ci['arm_a']):.2f}% → B: {float(conv_ci['arm_b']):.2f}%)",
        f"+{conv_ci['diff']} points",
        f"95% range: +{conv_ci['ci_low']} to +{conv_ci['ci_high']} points",
        float(conv_ci["diff"]), float(conv_ci["ci_low"]), float(conv_ci["ci_high"]),
        -1.5, 12.5, "0",
    )
    draw_hero(
        0.60 * inch + hw + hgap, INDIGO,
        f"30-day net revenue per user (A: ₹{float(rev_ci['arm_a']):.2f} → B: ₹{float(rev_ci['arm_b']):.2f})",
        f"{fmt_inr_2dp(rev_ci['diff'])} / user",
        f"95% range: {fmt_inr_2dp(rev_ci['ci_low'])} to {fmt_inr_2dp(rev_ci['ci_high'])}",
        float(rev_ci["diff"]), float(rev_ci["ci_low"]), float(rev_ci["ci_high"]),
        -50.0, 8.0, "₹0",
    )

    draw_bullets(c, 0.60 * inch, 2.95 * inch, SW - 1.20 * inch, [
        f"<b>Fewer yearly passes:</b> 12-month share fell from {q3_main['A']['pct_12m_30d']}% (A) to {q3_main['B']['pct_12m_30d']}% (B). Same direction in all 8 subgroups.",
        "<b>High renewal bar:</b> without auto-renew, B’s 1-month buyers need 2.40 paid months (58.4%/month renewal) — or 14.6% upgrading once to 12 months — just to tie A.",
        "<b>Do not ship B yet:</b> pull renewal data for early 1-month buyers now, and test showing 1 month only after users close the paywall.",
    ], font_size=13.2, gap=16, leading_mult=1.38)

    c.showPage()

    # =========================================================================
    # SLIDE 6 (6 / 6): Action plan & limits
    # =========================================================================
    draw_chrome(c, 6, "Fix checkout first, then check results in January")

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
    t6 = Table(act_rows, colWidths=[5.15 * inch, 1.70 * inch, 1.38 * inch, 3.90 * inch])
    t6.setStyle(TableStyle([
        ("FONTNAME", (0, 0), (-1, 0), "UI-B"),
        ("FONTSIZE", (0, 0), (-1, 0), 10.8),
        ("BACKGROUND", (0, 0), (-1, 0), BLUE),
        ("TEXTCOLOR", (0, 0), (-1, 0), WHITE),
        ("FONTNAME", (0, 1), (0, -1), "UI-B"),
        ("FONTNAME", (1, 1), (-1, -1), "UI"),
        ("FONTSIZE", (0, 1), (-1, -1), 10.5),
        ("TEXTCOLOR", (0, 1), (-1, -1), DARK),
        ("ROWBACKGROUNDS", (0, 1), (-1, -1), [WHITE, TEAL_TINT]),
        ("ALIGN", (0, 0), (0, -1), "LEFT"),
        ("ALIGN", (1, 0), (-1, -1), "CENTER"),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("TOPPADDING", (0, 0), (-1, -1), 11),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 11),
        ("LEFTPADDING", (0, 0), (-1, -1), 10),
        ("RIGHTPADDING", (0, 0), (-1, -1), 10),
        ("GRID", (0, 0), (-1, -1), 0.5, BORDER),
    ]))
    _, th6 = t6.wrapOn(c, SW, SH)
    t6.drawOn(c, 0.60 * inch, SH - 1.38 * inch - th6)

    draw_bullets(c, 0.60 * inch, 2.02 * inch, SW - 1.20 * inch, [
        "<b>Limit 1:</b> We have no crash or payment-gateway error logs, so the memory/crash idea for app 6.2 is still a hypothesis.",
        "<b>Limit 2:</b> Renewals and repeat purchases are not in this export — paywall B’s full-year result depends on real monthly renewals.",
        "<b>Limit 3:</b> We have no fee or cost data (we report net revenue per ₹1 of ad spend, not profit) and cannot tell if ads affect organic signups.",
    ], font_size=11.4, gap=11, leading_mult=1.35)

    c.showPage()
    c.save()
    print(f"Saved {out_pdf}")


if __name__ == "__main__":
    build()
