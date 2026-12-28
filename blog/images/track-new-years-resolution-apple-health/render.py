"""Draw this post's figure and both New Year social cards. Needs Pillow and the Inter font.
Run: python3 PATH/TO/render.py. The data is invented: see scripts/demo-data/README.md."""
import csv
from datetime import date
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
BG, PANEL, INK, MUTED, LINE = "#101d2b", "#1b2c3e", "#f6f3ec", "#b5c4d2", "#3c5368"
TEAL, AMBER = "#73ddd0", "#f2bd76"
INTER = Path("/usr/share/fonts/opentype/inter")


def font(size, weight="Regular"):
    return ImageFont.truetype(str(INTER / f"Inter-{weight}.otf"), size)


def weeks():
    rows = list(csv.DictReader(open(ROOT / "site/public/downloads/apple-health-new-year/four-weeks-example.csv")))
    for i in range(0, 28, 7):
        week = rows[i:i + 7]
        start = date.fromisoformat(week[0]["date"])
        yield (f"{start:%b} {start.day}", sum(int(r["exercise_minutes"]) for r in week),
               sum(int(r["strength_sessions"]) for r in week))


def baseline():
    im = Image.new("RGB", (1600, 1000), BG)
    d = ImageDraw.Draw(im)
    d.text((80, 64), "Which goal is worth setting?", font=font(58, "Bold"), fill=INK)
    d.text((80, 146), "Four weeks of one invented person, against the weekly guideline", font=font(30), fill=MUTED)
    data = list(weeks())
    for x, title, index, top, goal, unit, color in [
        (80, "Exercise minutes", 1, 600, 150, "150 minutes", TEAL),
        (830, "Strength workouts", 2, 2.4, 2, "2 workouts", AMBER),
    ]:
        d.rounded_rectangle((x, 230, x + 690, 880), radius=22, fill=PANEL)
        d.text((x + 40, 262), title, font=font(38, "SemiBold"), fill=INK)
        base, height = 800, 420
        for i, week in enumerate(data):
            value, left = week[index], x + 60 + i * 150
            y = base - height * value / top
            met = value >= goal
            d.rounded_rectangle((left, y, left + 110, base), radius=8, fill=color if met else BG,
                                outline=color, width=4)
            d.text((left + 55, y - 12), str(value), font=font(34, "SemiBold"), fill=INK, anchor="mb")
            d.text((left + 55, base + 18), week[0], font=font(26), fill=MUTED, anchor="mt")
        y = base - height * goal / top
        for dash in range(x + 40, x + 650, 24):
            d.line((dash, y, dash + 12, y), fill=INK, width=3)
        met = sum(week[index] >= goal for week in data)
        d.text((x + 650, 270), f"{met} of 4 weeks", font=font(30, "SemiBold"), fill=color, anchor="ra")
        d.text((x + 40, 316), f"Dashed line: {unit} a week", font=font(25), fill=MUTED)
    d.text((80, 922), "Made-up data. Weeks start on Monday.", font=font(25), fill=MUTED)
    im.save(HERE / "baseline.webp", quality=94, method=6)


def card(slug, lines, sub, bars):
    im = Image.new("RGB", (1200, 630), BG)
    d = ImageDraw.Draw(im)
    for i, line in enumerate(lines):
        d.text((76, 76 + i * 84), line, font=font(70, "Bold"), fill=INK)
    d.text((76, 92 + len(lines) * 84), sub, font=font(32), fill=MUTED)
    step = 1048 / len(bars)
    for i, value in enumerate(bars):
        left = 76 + i * step
        d.rounded_rectangle((left, 540 - 170 * value, left + step * 0.72, 540), radius=6,
                            fill=AMBER if value == max(bars) else TEAL)
    d.text((1124, 574), "PulsHealth", font=font(26, "SemiBold"), fill=MUTED, anchor="ra")
    im.save(ROOT / "blog/images" / slug / "social.webp", quality=94, method=6)


if __name__ == "__main__":
    baseline()
    daily = [int(r["exercise_minutes"]) for r in csv.DictReader(
        open(ROOT / "site/public/downloads/apple-health-new-year/four-weeks-example.csv"))]
    card("track-new-years-resolution-apple-health", ["Track your 2027 resolution", "with Apple Health"],
         "Start from what December already shows", [max(v, 4) / max(daily) for v in daily])
    year = [6100, 6650, 7900, 8350, 9240, 9010, 8420, 9580, 9130, 8260, 7020, 6480]  # invented
    card("apple-health-year-in-review", ["Your 2026", "in Apple Health"],
         "How to see your totals for the year", [v / max(year) for v in year])
