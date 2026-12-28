"""Draw the README charts from the CSVs in exports/ and save them to charts/.

Usage: python scripts/charts.py   (run scripts/export.py first)
"""
import csv
from datetime import date
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.dates as mdates
import matplotlib.pyplot as plt
from matplotlib.colors import LinearSegmentedColormap

ROOT = Path(__file__).resolve().parent.parent
BLUE, ORANGE, INK, MUTED, GRID = "#257de0", "#f47230", "#191919", "#666666", "#e4e4e4"
BLUES = LinearSegmentedColormap.from_list("blues", ["#cce3fd", "#84b9f3", "#338ced", "#1b64be", "#0e3d7e"])

plt.rcParams.update({
    "font.size": 11, "text.color": INK, "axes.labelcolor": MUTED, "xtick.color": MUTED, "ytick.color": INK,
    "axes.spines.top": False, "axes.spines.right": False, "axes.spines.left": False, "axes.spines.bottom": False,
    "xtick.major.size": 0, "ytick.major.size": 0,
})


def read(name):
    with open(ROOT / "exports" / f"{name}.csv") as f:
        return list(csv.DictReader(f))


def finish(fig, name, title, subtitle):
    """Title and subtitle sit above the plot, aligned to the figure's left edge."""
    height = fig.get_figheight()
    fig.text(0.02, 1 - 0.32 / height, title, fontsize=14, fontweight="bold", va="center")
    fig.text(0.02, 1 - 0.62 / height, subtitle, fontsize=10.5, color=MUTED, va="center")
    fig.tight_layout(rect=(0, 0, 1, 1 - 0.8 / height))
    fig.savefig(ROOT / "charts" / f"{name}.png", dpi=180, facecolor="white")
    plt.close(fig)


def category():
    rows = read("funnel_by_category")[::-1]
    names = [r["category"].capitalize() for r in rows]
    values = [100 * float(r["view_to_purchase_rate"]) for r in rows]
    fig, ax = plt.subplots(figsize=(8, 4.6))
    ax.barh(names, values, height=0.6, color=BLUE)
    for y, v in enumerate(values):
        ax.text(v + 0.08, y, f"{v:.1f}%", va="center")
    ax.set_xticks([])
    ax.set_xlim(0, max(values) * 1.1)
    finish(fig, "category_conversion", "Electronics converts about four times as well as furniture",
           "Sessions that viewed, carted and purchased in the category, as % of sessions that viewed it")


def segments():
    rows = read("segments")[::-1]
    fig, ax = plt.subplots(figsize=(8, 4.4))
    for column, label, color, offset in (("share_of_buyers_rate", "Share of buyers", BLUE, 0.19),
                                         ("share_of_spend_rate", "Share of spend", ORANGE, -0.19)):
        values = [100 * float(r[column]) for r in rows]
        spots = [y + offset for y in range(len(rows))]
        ax.barh(spots, values, height=0.34, color=color, label=label)
        for y, v in zip(spots, values):
            ax.text(v + 0.8, y, f"{v:.0f}%", va="center")
    ax.set_yticks(range(len(rows)), [r["segment"] for r in rows])
    ax.set_xticks([])
    ax.set_xlim(0, 75)
    ax.legend(frameon=False, loc="upper right", bbox_to_anchor=(1, 0.8))
    finish(fig, "segments", "Repeat, high-spend customers: 16% of buyers, 67% of spend",
           "Buyers first seen purchasing 1–14 Oct, followed for 30 days. High spend = top 20% of buyers")


def cart_tracking():
    rows = read("funnel_daily")
    days = [date.fromisoformat(r["day"]) for r in rows]
    values = [100 * float(r["view_to_cart_rate"]) for r in rows]
    fig, ax = plt.subplots(figsize=(8, 4.2))
    ax.axvspan(date(2019, 11, 14), date(2019, 11, 17), color="#efefef", lw=0)
    ax.axvline(date(2019, 11, 8), color=MUTED, lw=1.5, ls=(0, (6, 4)))
    ax.plot(days, values, color=BLUE, lw=2)
    ax.text(date(2019, 11, 7), 31, "8 Nov: carts become\nconsistent with purchases", ha="right", va="center", color=MUTED)
    ax.text(date(2019, 11, 18), 31, "14–17 Nov:\nsale spike", ha="left", va="center", color=MUTED)
    ax.set_ylim(0, 36)
    ax.set_yticks([0, 10, 20, 30], ["0%", "10%", "20%", "30%"])
    ax.grid(axis="y", color=GRID, lw=0.8)
    ax.set_axisbelow(True)
    ax.xaxis.set_major_locator(mdates.DayLocator(bymonthday=(1, 15)))
    ax.xaxis.set_major_formatter(mdates.DateFormatter("%-d %b"))
    finish(fig, "cart_tracking", "Recorded cart use switches level overnight",
           "Sessions with a cart event, as % of sessions with a product view, by day")


def retention():
    rows = read("retention_cohorts")
    cohorts = sorted({r["first_seen_week"] for r in rows})
    sizes = {r["first_seen_week"]: int(r["cohort_users"]) for r in rows}
    fig, ax = plt.subplots(figsize=(8, 4.4))
    low, high = 15, 35
    for r in rows:
        x, y, v = int(r["weeks_later"]), cohorts.index(r["first_seen_week"]), 100 * float(r["retention_rate"])
        shade = (v - low) / (high - low)
        ax.add_patch(plt.Rectangle((x - 0.48, y - 0.46), 0.96, 0.92, color=BLUES(shade), lw=0))
        ax.text(x, y, f"{v:.0f}%" + ("*" if r["includes_spike"] == "true" else ""), ha="center", va="center",
                color="white" if shade > 0.5 else INK)
    labels = [f"{date.fromisoformat(c):%-d %b}  ({sizes[c] / 1000:,.0f}K users)" for c in cohorts]
    ax.set_yticks(range(len(cohorts)), labels)
    ax.set_xticks(range(1, 7), [f"Week {w}" for w in range(1, 7)])
    ax.xaxis.tick_top()
    ax.set_xlim(0.5, 6.5)
    ax.set_ylim(len(cohorts) - 0.5, -0.5)
    finish(fig, "retention", "About one in five users returns the following week",
           "% of users visiting again, by week first seen.  * = week can include the 14–17 Nov spike")


if __name__ == "__main__":
    (ROOT / "charts").mkdir(exist_ok=True)
    for draw in (category, segments, cart_tracking, retention):
        draw()
