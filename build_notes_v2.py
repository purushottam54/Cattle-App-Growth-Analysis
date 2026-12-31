"""
Build notes_fixed.pdf (EXACTLY 1 page, A4 portrait).
Matches the indigo / royal-blue / teal visual style of presentation_fixed.pdf
with bold lead-ins, crisp spacing, a color-coded data-checks table, balanced
2-column assumptions, and side-by-side AI usage / next-steps cards.

Usage:
    python build_notes_v2.py
"""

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

FONT_DIR = Path(r"C:\Windows\Fonts")
pdfmetrics.registerFont(TTFont("UI", str(FONT_DIR / "segoeui.ttf")))
pdfmetrics.registerFont(TTFont("UI-B", str(FONT_DIR / "segoeuib.ttf")))
pdfmetrics.registerFont(TTFont("UI-I", str(FONT_DIR / "segoeuii.ttf")))
pdfmetrics.registerFontFamily("UI", normal="UI", bold="UI-B", italic="UI-I")

# Exact palette matching presentation_fixed.pdf
WHITE = colors.white
INDIGO = colors.HexColor("#1B1478")     # Deep navy-indigo (title, card accent)
BLUE = colors.HexColor("#0F4EE8")       # Royal blue (table header, top accent)
TEAL = colors.HexColor("#0097A7")       # Crisp teal (section markers, arrows, top accent)
TEAL_TINT = colors.HexColor("#E8F5F7")  # Soft zebra stripe
BLUE_TINT = colors.HexColor("#EEF3FE")  # Subtle highlight card
CARD_BG = colors.HexColor("#F3F6FA")    # Soft card surface
BORDER = colors.HexColor("#DCE3EC")     # Hairline dividers
DARK = colors.HexColor("#1E293B")       # Primary body text
MUTED = colors.HexColor("#64748B")      # Secondary labels & footer


def draw_section_heading(c: canvas.Canvas, x: float, y: float, w: float, num: str, title: str, accent=TEAL) -> float:
    """Crisp pill badge + bold indigo heading + hairline rule."""
    # Number pill
    c.setFillColor(accent)
    c.roundRect(x, y - 2.2, 16, 14, 3, fill=1, stroke=0)
    c.setFillColor(WHITE)
    c.setFont("UI-B", 8.5)
    c.drawCentredString(x + 8, y + 1.2, num)

    # Heading text
    c.setFillColor(INDIGO)
    c.setFont("UI-B", 10.6)
    c.drawString(x + 22, y + 0.8, title)

    # Subtle full-width rule
    c.setStrokeColor(BORDER)
    c.setLineWidth(0.75)
    c.line(x, y - 6.5, x + w, y - 6.5)
    return y - 16


def draw_bullets(c: canvas.Canvas, x: float, y: float, w: float, items: list[tuple[str, str]],
                 font_size: float = 7.45, leading: float = 10.3, gap: float = 5.5, dot_color=TEAL) -> float:
    st = ParagraphStyle("bl", fontName="UI", fontSize=font_size, leading=leading, textColor=DARK)
    cur = y
    for lead, body in items:
        c.setFillColor(dot_color)
        c.circle(x + 2.6, cur - font_size * 0.50, 1.85, fill=1, stroke=0)
        p = Paragraph(f"<b>{lead}:</b> {body}", st)
        _, h = p.wrap(w - 10, 2.5 * inch)
        p.drawOn(c, x + 10, cur - h)
        cur -= h + gap
    return cur


def build_notes_fixed():
    out_pdf = ROOT / "notes_fixed.pdf"
    PW, PH = A4
    c = canvas.Canvas(str(out_pdf), pagesize=A4)

    margin = 0.48 * inch
    usable_w = PW - 2 * margin

    # Clean white canvas + matching two-tone top accent stripe
    c.setFillColor(WHITE)
    c.rect(0, 0, PW, PH, fill=1, stroke=0)
    c.setFillColor(TEAL)
    c.rect(0, PH - 0.11 * inch, 2.15 * inch, 0.11 * inch, fill=1, stroke=0)
    c.setFillColor(BLUE)
    c.rect(2.15 * inch, PH - 0.11 * inch, PW - 2.15 * inch, 0.11 * inch, fill=1, stroke=0)

    # Header block
    c.setFillColor(INDIGO)
    c.setFont("UI-B", 20.5)
    c.drawString(margin, PH - 0.50 * inch, "Assignment notes")

    # Right-aligned compact badge
    badge_w, badge_h = 1.98 * inch, 0.25 * inch
    c.setFillColor(TEAL_TINT)
    c.roundRect(PW - margin - badge_w, PH - 0.51 * inch, badge_w, badge_h, 4, fill=1, stroke=0)
    c.setFillColor(TEAL)
    c.setFont("UI-B", 7.8)
    c.drawCentredString(PW - margin - badge_w / 2, PH - 0.425 * inch, "Data up to 9 Dec 2026 (India time)")

    c.setFillColor(MUTED)
    c.setFont("UI", 8.9)
    c.drawString(margin, PH - 0.70 * inch, "How the project runs, data checks, assumptions, honest AI usage, and next steps")

    c.setStrokeColor(BORDER)
    c.setLineWidth(0.9)
    c.line(margin, PH - 0.83 * inch, PW - margin, PH - 0.83 * inch)

    y = PH - 0.99 * inch

    # =========================================================================
    # SECTION 1: How this project runs (clean color-coded flow cards)
    # =========================================================================
    y = draw_section_heading(c, margin, y, usable_w, "1", "How this project runs", accent=BLUE)

    box_h = 0.42 * inch
    by = y - box_h
    steps = [
        ("5 raw CSVs", "untouched inputs", CARD_BG, BORDER, DARK),
        ("analysis.sql", "DuckDB via run.py", BLUE_TINT, BLUE, BLUE),
        ("outputs/*.csv", "14 summary files", CARD_BG, BORDER, DARK),
        ("dashboard.xlsx", "1-page Excel view", CARD_BG, BORDER, DARK),
        ("PDFs", "6 slides + 1p notes", TEAL_TINT, TEAL, INDIGO),
    ]
    arrow_w = 0.22 * inch
    box_w = (usable_w - 4 * arrow_w) / 5
    for i, (top, sub, bg, stroke, tclr) in enumerate(steps):
        bx = margin + i * (box_w + arrow_w)
        c.setFillColor(bg)
        c.setStrokeColor(stroke)
        c.setLineWidth(1.0 if i in (1, 4) else 0.7)
        c.roundRect(bx, by, box_w, box_h, 5, fill=1, stroke=1)
        c.setFillColor(tclr)
        c.setFont("UI-B", 8.2)
        c.drawCentredString(bx + box_w / 2, by + 0.235 * inch, top)
        c.setFillColor(MUTED)
        c.setFont("UI", 6.8)
        c.drawCentredString(bx + box_w / 2, by + 0.085 * inch, sub)

        if i < len(steps) - 1:
            ax = bx + box_w + 3
            ay = by + box_h / 2
            c.setStrokeColor(TEAL)
            c.setLineWidth(1.2)
            c.line(ax, ay, ax + arrow_w - 7, ay)
            c.line(ax + arrow_w - 10, ay + 2.8, ax + arrow_w - 7, ay)
            c.line(ax + arrow_w - 10, ay - 2.8, ax + arrow_w - 7, ay)

    y = by - 9.5
    c.setFillColor(MUTED)
    c.setFont("UI-I", 6.9)
    c.drawString(margin, y, "Run order:  python run.py  →  python build_dashboard.py  →  python build_presentation_v2.py  →  python build_notes_v2.py   •   Standalone SQL: analysis_submit.sql")
    y -= 22

    # =========================================================================
    # SECTION 2: Data checks and impact (royal-blue header, soft teal stripes)
    # =========================================================================
    y = draw_section_heading(c, margin, y, usable_w, "2", "Data checks and what changed", accent=TEAL)

    th_st = ParagraphStyle("th", fontName="UI-B", fontSize=7.7, leading=9.5, textColor=WHITE)
    td_b = ParagraphStyle("tdb", fontName="UI-B", fontSize=7.15, leading=9.3, textColor=DARK)
    td_n = ParagraphStyle("tdn", fontName="UI", fontSize=7.15, leading=9.3, textColor=DARK)

    raw_rows = [
        ("Issue found", "Rows affected", "Action taken", "Impact (before → after)"),
        ("Same gateway txn ID twice (2–89s apart)", "316 extra rows", "Kept earliest row", "Rev ₹33.63L → ₹32.44L (−₹1.19L); all payers −₹1.51L"),
        ("Staff / test accounts (is_internal = 1)", "140 users; 124 pay; 20 test", "Excluded everywhere", "Paid 6,941 → 6,819; conv 9.00% → 8.85%; rev −₹59,981"),
        ("Pre-10 Sep signups (not in users.csv)", "2,941 rows (2,537 users)", "Flagged; outside cohort", "Avoided wrong 11.71% conv; ₹10.49L in total only"),
        ("Payments saved in UTC time", "832 looked pre-signup", "Added 5h 30m (to IST)", "Pre-signup payments dropped from 832 to 0"),
        ("Repeated app event IDs", "5,445 extra rows (1.5%)", "Kept 1 row per event ID", "No payment change; cleaned funnel counts"),
        ("Mixed state spellings and blanks", "6,285 users (1,088 blank)", "Standardized; blank = Unknown", "No payment change; kept every real user"),
        ("Paywall users in both A and B", "70 users (11 after 1 Nov)", "Dropped main; 1st-row check", "Main n=5,950; sensitivity n=6,020 (same result)"),
        ("Meta buyer spend 100× (13–15 Oct)", "3 rows", "Divided spend by 100", "Spend ₹19.11L → ₹12.54L; Meta CPI ₹47.34 → ₹19.99"),
        ("Ad platforms over-count installs", "All 6 paid / ref campaigns", "Used actual signups", "Google/Meta/Ref 1.14–1.15×; Inf. 1.46× (₹8.99 vs ₹6.17)"),
    ]
    dc_rows = [
        [Paragraph(col, th_st) for col in row] if i == 0
        else [Paragraph(row[0], td_b), Paragraph(row[1], td_n), Paragraph(row[2], td_n), Paragraph(row[3], td_n)]
        for i, row in enumerate(raw_rows)
    ]

    t_dc = Table(dc_rows, colWidths=[2.05 * inch, 1.29 * inch, 1.35 * inch, 2.62 * inch])
    t_dc.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), BLUE),
        ("ROWBACKGROUNDS", (0, 1), (-1, -1), [WHITE, TEAL_TINT]),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("TOPPADDING", (0, 0), (-1, 0), 4.2),
        ("BOTTOMPADDING", (0, 0), (-1, 0), 4.2),
        ("TOPPADDING", (0, 1), (-1, -1), 3.3),
        ("BOTTOMPADDING", (0, 1), (-1, -1), 3.3),
        ("LEFTPADDING", (0, 0), (-1, -1), 5),
        ("RIGHTPADDING", (0, 0), (-1, -1), 5),
        ("GRID", (0, 0), (-1, -1), 0.45, BORDER),
    ]))
    _, tdc_h = t_dc.wrapOn(c, usable_w, 4.5 * inch)
    t_dc.drawOn(c, margin, y - tdc_h)
    y -= tdc_h + 6

    cap_st = ParagraphStyle("cap", fontName="UI-I", fontSize=6.9, leading=9.1, textColor=MUTED)
    cap_p = Paragraph(
        "Also checked and clean: no duplicate user IDs, channels agree with campaign IDs, prices match plans (₹149 / ₹799), "
        "no missing marketing days, and app versions are stored as text (6.0, 6.1, 6.2). The 28 Oct influencer jump is real spend growth, kept as-is.",
        cap_st,
    )
    _, cap_h = cap_p.wrap(usable_w, 0.5 * inch)
    cap_p.drawOn(c, margin, y - cap_h)
    y -= cap_h + 21

    # =========================================================================
    # SECTION 3: Key assumptions (clean 2-column grid for effortless scanning)
    # =========================================================================
    y = draw_section_heading(c, margin, y, usable_w, "3", "Assumptions I made", accent=INDIGO)

    col_gap = 0.28 * inch
    col_w = (usable_w - col_gap) / 2
    left_x = margin
    right_x = margin + col_w + col_gap

    assumptions_left = [
        ("Files & data types", "CSVs sit directly in the project root, loaded by relative path in DuckDB. App version is read as text so 6.0 / 6.1 / 6.2 are not rounded."),
        ("Earlier payers", "Pre-10 Sep users (ID below 500,000) lack users.csv rows and staff flags. They stay in total revenue and are excluded from cohort conversion."),
        ("70 paywall repeats", "Every repeated user saw both A and B; all 11 rows after 1 Nov are second assignments. Dropped all 70 for main (5,950); 1st-row check = 6,020."),
        ("Meta 13–15 Oct spend", "Three days were ~100× normal per view, click, and install — consistent with paise typed as rupees, so divided by 100."),
    ]
    assumptions_right = [
        ("Comparison windows", "Used 7 full days after signup (54.22% of eventual payers buy within 7 days; 11 complete weeks). Baseline = Sep 14–Oct 11; recent = Nov 9–29. Drop split averages both calculation orders."),
        ("Recovery & ₹3L plan", "Recovery (~65 paid/wk; ₹30,341/wk in 7d) assumes fixed app 6.2 matches 6.1 on low-RAM (82.97%) across 144 attempts/wk. Spending 1.90× more non-influencer budget assumes +20% to +50% cost per paid user. No fee/cost data: we report revenue per ₹1 spent, not profit."),
        ("Renewal break-even", "Assumes manual renewals (no auto-renew), steady monthly retention across months 2–12, unchanged refund rates, no discounts, and no first payments after day 30."),
    ]

    y_l = draw_bullets(c, left_x, y, col_w, assumptions_left, font_size=7.25, leading=9.8, gap=5.2, dot_color=BLUE)
    y_r = draw_bullets(c, right_x, y, col_w, assumptions_right, font_size=7.25, leading=9.8, gap=5.2, dot_color=BLUE)

    # Subtle vertical divider between columns
    y_end_3 = min(y_l, y_r)
    c.setStrokeColor(BORDER)
    c.setLineWidth(0.6)
    c.line(margin + col_w + col_gap / 2, y - 2, margin + col_w + col_gap / 2, y_end_3 + 4)

    y = y_end_3 - 18

    # =========================================================================
    # SECTIONS 4 & 5: Side-by-side modern cards (indigo vs teal top stripes)
    # =========================================================================
    card_gap = 0.22 * inch
    ai_w = usable_w * 0.565 - card_gap / 2
    mt_w = usable_w * 0.435 - card_gap / 2
    ai_x = margin
    mt_x = margin + ai_w + card_gap
    card_bottom = 0.62 * inch
    card_top = y
    card_h = card_top - card_bottom

    # Card 4: Honest AI usage
    c.setFillColor(CARD_BG)
    c.rect(ai_x, card_bottom, ai_w, card_h, fill=1, stroke=0)
    c.setFillColor(INDIGO)
    c.rect(ai_x, card_top - 0.055 * inch, ai_w, 0.055 * inch, fill=1, stroke=0)
    c.setStrokeColor(BORDER)
    c.setLineWidth(0.6)
    c.rect(ai_x, card_bottom, ai_w, card_h, fill=0, stroke=1)

    c.setFillColor(INDIGO)
    c.roundRect(ai_x + 12, card_top - 24, 15, 13, 3, fill=1, stroke=0)
    c.setFillColor(WHITE)
    c.setFont("UI-B", 8.2)
    c.drawCentredString(ai_x + 19.5, card_top - 20.8, "4")
    c.setFillColor(INDIGO)
    c.setFont("UI-B", 10.2)
    c.drawString(ai_x + 33, card_top - 21.2, "Where I used AI")

    draw_bullets(c, ai_x + 12, card_top - 34, ai_w - 24, [
        ("Tools used", "Google Antigravity (Gemini)."),
        ("What AI built", "Helped turn the brief into a checklist, draft DuckDB audit, clean views, Q1–Q3 SQL, and CSV exports, plus Python scripts (run.py, build_dashboard.py, build_presentation_v2.py, build_notes_v2.py) for the Excel dashboard and PDFs."),
        ("AI review & fixes", "An AI review caught issues fixed before finalizing: aligning all 4 KPI cards to the Nov 23–29 7-day cohort, switching Q1 recovery to full 7-day cohorts (noting 28 mid-week upgraders), averaging both drop-split orders, updating ad reviews to 15 Jan / 7 Feb 2027 (+20% to +50% cost per paid user, +₹10k referral step), turning off Excel line smoothing and separating the 74.2 labels, and framing app 6.2’s memory/crash idea as a hypothesis."),
        ("What I verified", "Ran python run.py from a fresh in-memory DuckDB database to reproduce all numbers, checked the Excel dashboard and both PDFs visually, and am preparing to explain and edit analysis_submit.sql live on the call."),
    ], font_size=7.15, leading=9.6, gap=5.2, dot_color=INDIGO)

    # Card 5: With more time
    c.setFillColor(CARD_BG)
    c.rect(mt_x, card_bottom, mt_w, card_h, fill=1, stroke=0)
    c.setFillColor(TEAL)
    c.rect(mt_x, card_top - 0.055 * inch, mt_w, 0.055 * inch, fill=1, stroke=0)
    c.setStrokeColor(BORDER)
    c.setLineWidth(0.6)
    c.rect(mt_x, card_bottom, mt_w, card_h, fill=0, stroke=1)

    c.setFillColor(TEAL)
    c.roundRect(mt_x + 12, card_top - 24, 15, 13, 3, fill=1, stroke=0)
    c.setFillColor(WHITE)
    c.setFont("UI-B", 8.2)
    c.drawCentredString(mt_x + 19.5, card_top - 20.8, "5")
    c.setFillColor(INDIGO)
    c.setFont("UI-B", 10.2)
    c.drawString(mt_x + 33, card_top - 21.2, "With more time")

    draw_bullets(c, mt_x + 12, card_top - 34, mt_w - 24, [
        ("App & gateway logs", "Pull crash logs, phone models, Android versions, and payment error codes for app 6.2 on ≤3 GB phones to confirm why checkouts fail."),
        ("Renewal data", "Pull real monthly renewals and 12-month upgrades for early Oct 12–Nov 1 one-month buyers, and test showing the 1-month pass only after closing the paywall."),
        ("Ad lift test", "Run a small regional pause test to check whether paid ads (especially influencer Reels) add or cannibalize organic signups, and investigate the 1.46× install over-count."),
        ("Tighter tracking", "Add staff flags for pre-10 Sep users, confirm Meta 13–15 Oct invoices with finance, and investigate why 70 users were reassigned across paywall arms."),
    ], font_size=7.15, leading=9.6, gap=5.2, dot_color=TEAL)

    # =========================================================================
    # Footer
    # =========================================================================
    c.setStrokeColor(BORDER)
    c.setLineWidth(0.7)
    c.line(margin, 0.36 * inch, PW - margin, 0.36 * inch)
    c.setFillColor(MUTED)
    c.setFont("UI", 7.3)
    c.drawString(margin, 0.21 * inch, "Submission files:  analysis_submit.sql  •  dashboard.xlsx  •  presentation.pdf  •  notes.pdf  (fictional app data)")
    c.setFillColor(INDIGO)
    c.setFont("UI-B", 7.8)
    c.drawRightString(PW - margin, 0.21 * inch, "1 / 1")

    c.showPage()
    c.save()
    print(f"Saved {out_pdf}")


if __name__ == "__main__":
    build_notes_fixed()
