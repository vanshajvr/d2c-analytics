"""Save the summary tables behind the Tableau dashboard as small CSVs.

Usage: python scripts/export.py            all users, saved to exports/
       python scripts/export.py --sample   quick test, saved to data/exports_sample/

Each group reuses the tables built in its SQL file, so definitions live in one place.
Files hold totals only, never user IDs. Every *_rate column is a fraction (0.05 = 5%).
"""
import sys
from pathlib import Path

import duckdb

from run import ROOT, connect

RELIABLE = """(day BETWEEN DATE '2019-11-08' AND DATE '2019-11-13'
            OR day BETWEEN DATE '2019-11-18' AND DATE '2019-11-30')"""

# One row per group, from a table with one row per session and group
FUNNEL_COLUMNS = """
    count(*) FILTER (viewed) AS view_sessions,
    count(*) FILTER (viewed AND carted) AS cart_sessions,
    count(*) FILTER (viewed AND carted AND purchased) AS purchase_sessions,
    round(cart_sessions / view_sessions, 6) AS view_to_cart_rate,
    round(purchase_sessions / cart_sessions, 6) AS cart_to_purchase_rate,
    round(purchase_sessions / view_sessions, 6) AS view_to_purchase_rate"""

FLAGS = """bool_or(event_type = 'view') AS viewed, bool_or(event_type = 'cart') AS carted,
           bool_or(event_type = 'purchase') AS purchased"""

# (SQL files to set up, {CSV name: query})
EXPORTS = [
    # Page 1: funnel
    (["02_funnel.sql"], {
        # 8-13 and 18-30 Nov
        "funnel_steps": f"""
            WITH steps AS (
                SELECT {FUNNEL_COLUMNS} FROM (SELECT *, started_at::DATE AS day FROM sessions) WHERE {RELIABLE}
            )
            SELECT step_order, step, sessions, round(sessions / view_sessions, 6) AS of_views_rate,
                   round(sessions / previous, 6) AS of_previous_step_rate
            FROM steps, LATERAL (VALUES (1, 'View', view_sessions, view_sessions),
                                        (2, 'Cart', cart_sessions, view_sessions),
                                        (3, 'Purchase', purchase_sessions, cart_sessions))
                                 AS t(step_order, step, sessions, previous)
            ORDER BY step_order""",
        # Every day. view_to_purchase_rate ignores carts, so it is comparable throughout.
        # full_funnel_rate also needs a cart, so it is blank on days without reliable cart tracking.
        "funnel_daily": f"""
            SELECT started_at::DATE AS day, {RELIABLE} AS in_cart_funnel,
                   CASE WHEN day < DATE '2019-11-08' THEN 'Before cart tracking change'
                        WHEN day BETWEEN DATE '2019-11-14' AND DATE '2019-11-17' THEN 'Sale spike, incomplete purchases'
                        ELSE 'Reliable cart tracking' END AS period,
                   count(*) FILTER (viewed) AS view_sessions,
                   count(*) FILTER (viewed AND carted) AS cart_sessions,
                   count(*) FILTER (viewed AND purchased) AS purchase_sessions,
                   round(cart_sessions / view_sessions, 6) AS view_to_cart_rate,
                   round(purchase_sessions / view_sessions, 6) AS view_to_purchase_rate,
                   CASE WHEN in_cart_funnel THEN
                       round(count(*) FILTER (viewed AND carted AND purchased) / view_sessions, 6) END AS full_funnel_rate
            FROM sessions GROUP BY day ORDER BY day""",
        # Page 2. Cumulative: share of abandoned-cart sessions whose user has bought within each number of hours
        "cart_return_timing": """
            SELECT hours_after, count(*) AS abandoned_sessions,
                   count(*) FILTER (wait <= hours_after * INTERVAL 1 HOUR) AS bought_sessions,
                   round(bought_sessions / abandoned_sessions, 6) AS bought_rate,
                   round(bought_sessions / count(wait), 6) AS of_7_day_buyers_rate
            FROM cart_returns, range(0, 169) AS t(hours_after) GROUP BY hours_after ORDER BY hours_after""",
    }),
    # Groups overlap: a session counts once in each category or price band it viewed
    (["03_funnel_splits.sql"], {
        "funnel_by_category": f"""
            SELECT category, {FUNNEL_COLUMNS}
            FROM (SELECT user_session, category, {FLAGS} FROM grouped GROUP BY ALL)
            GROUP BY category ORDER BY view_to_purchase_rate DESC""",
        "funnel_by_category_price": f"""
            SELECT category, band[1]::INT AS price_band_order, band[4:] AS price_band, {FUNNEL_COLUMNS}
            FROM (SELECT user_session, category, price_band AS band, {FLAGS}
                  FROM grouped WHERE price_band IS NOT NULL GROUP BY ALL)
            GROUP BY category, band ORDER BY category, price_band_order""",
        # Product types with enough sessions for a steady rate. Those with no category code are left out.
        "funnel_by_product_type": f"""
            SELECT category, replace(split_part(category_code, '.', -1), '_', ' ') AS product_type,
                   category_code, {FUNNEL_COLUMNS}
            FROM (SELECT user_session, category, category_code, {FLAGS}
                  FROM grouped WHERE category_code IS NOT NULL GROUP BY ALL)
            GROUP BY category, category_code HAVING view_sessions >= 10000 ORDER BY view_sessions DESC""",
    }),
    # Page 2: retention and segments
    (["04_retention.sql", "05_repeat_segments.sql"], {
        "retention_cohorts": """
            SELECT DATE '2019-10-01' + (7 * cohort)::INT AS first_seen_week, week AS weeks_later,
                   cohort_users, users AS returning_users, round(users / cohort_users, 6) AS retention_rate,
                   includes_spike
            FROM retention WHERE week > 0 ORDER BY first_seen_week, weeks_later""",
        "segments": """
            SELECT CASE WHEN is_repeat THEN 'Repeat' ELSE 'One-time' END || ', ' ||
                   CASE WHEN is_high_spend THEN 'high spend' ELSE 'low spend' END AS segment,
                   count(*) AS buyers, round(count(*) / sum(count(*)) OVER (), 6) AS share_of_buyers_rate,
                   round(sum(spend), 0)::BIGINT AS spend,
                   round(sum(spend) / sum(sum(spend)) OVER (), 6) AS share_of_spend_rate,
                   round(median(spend), 0)::INT AS median_spend
            FROM buyers GROUP BY is_repeat, is_high_spend ORDER BY is_repeat, is_high_spend""",
        "repeat_by_first_day_spend": """
            SELECT first_spend_fifth, round(min(first_day_spend), 0)::INT AS spend_from,
                   count(*) AS buyers, count(*) FILTER (is_repeat) AS repeat_buyers,
                   round(repeat_buyers / count(*), 6) AS repeat_rate
            FROM buyers GROUP BY first_spend_fifth ORDER BY first_spend_fifth""",
        # next_week_return_rate: users first seen 15-28 Oct, whose week 1 ends before the sale spike
        "retention_tiles": """
            SELECT (SELECT round(sum(users) / sum(cohort_users), 6) FROM retention
                    WHERE cohort IN (2, 3) AND week = 1) AS next_week_return_rate,
                   round(avg(is_repeat::INT), 6) AS repeat_purchase_rate,
                   median(days_to_second)::INT AS median_days_to_second_purchase,
                   round(sum(spend) FILTER (is_repeat) / sum(spend), 6) AS repeat_buyer_spend_rate
            FROM buyers""",
    }),
    # Module 2: one city and category from FreshRetailNet-50K, 28 Mar to 25 Jun 2024. Sales are scaled, so only relative.
    (["06_demand.sql"], {
        "demand_hourly": """
            SELECT hour, round(avg(is_out::INT), 6) AS out_of_stock_rate,
                   round(avg(sales) FILTER (NOT is_out), 6) AS in_stock_sales
            FROM hours GROUP BY hour ORDER BY hour""",
        # sales_index: 100 = the average day
        "demand_daily": """
            SELECT day, round(100 * sum(sales) / avg(sum(sales)) OVER (), 2) AS sales_index,
                   round(sum(hours_out) / (16 * count(*)), 6) AS out_of_stock_rate,
                   round(1 - avg(discount), 6) AS average_discount_rate
            FROM days GROUP BY day ORDER BY day""",
        # sales_vs_normal: 1 = the same store-product pairs' average at 5% off or less, fully stocked days only
        "demand_by_discount": """
            SELECT band_order, discount_band, count(*) FILTER (fully_stocked) AS fully_stocked_days,
                   round(sum(sales) FILTER (fully_stocked) / sum(normal_sales) FILTER (fully_stocked), 6) AS sales_vs_normal,
                   round(avg(on_promotion::INT) FILTER (fully_stocked), 6) AS on_promotion_rate
            FROM discount_days GROUP BY band_order, discount_band ORDER BY band_order""",
    }),
    (["06_demand.sql", "07_lost_sales.sql"], {
        # Average per store-product pair and day, in scaled units
        "lost_sales_hourly": """
            SELECT hour, round(avg(sales), 6) AS recorded_sales, round(avg(demand), 6) AS estimated_demand,
                   round(1 - sum(sales) / sum(demand), 6) AS lost_rate
            FROM filled_hours GROUP BY hour ORDER BY hour""",
        "lost_sales_tiles": """
            SELECT round(1 - sum(sales) / sum(demand), 6) AS lost_demand_rate,
                   round(1 - sum(sales) / sum(demand_at_normal), 6) AS lost_demand_rate_normal_method,
                   round(sum(demand - sales) FILTER (hour >= 16) / sum(demand - sales), 6) AS lost_after_16_rate
            FROM filled_hours""",
        # Final half of the test days only. day_error_rate: average miss on a day's total
        "lost_sales_methods": """
            SELECT test, method_order, method, round(sum(abs(seen + guess - true_sales)) / sum(true_sales), 6) AS day_error_rate,
                   round(sum(guess) / sum(hidden_true) - 1, 6) AS lost_sales_bias_rate
            FROM test_days, LATERAL (VALUES (1, 'Ignore it', 0), (2, 'Normal day', hidden_normal),
                (3, 'Adjusted normal day', hidden_normal * pace(seen, seen_normal, 2))) AS m(method_order, method, guess)
            WHERE NOT is_tuning GROUP BY test, method_order, method ORDER BY test, method_order""",
    }),
]


# Overview page: three grids of 100 dots, filled from the top left, with one lit dot per 1%
OVERVIEW = """
    WITH shares AS (
        SELECT 1 AS panel_order, 'Visits' AS panel, of_views_rate AS share FROM '{out}/funnel_steps.csv' WHERE step = 'Purchase'
        UNION ALL SELECT 2, 'Buyers', share_of_buyers_rate FROM '{out}/segments.csv' WHERE segment = 'Repeat, high spend'
        UNION ALL SELECT 3, 'Demand', lost_demand_rate FROM '{out}/lost_sales_tiles.csv')
    SELECT panel_order, panel, dot, (dot - 1) // 10 + 1 AS dot_row, (dot - 1) % 10 + 1 AS dot_column,
           CASE WHEN dot <= round(share * 100) THEN 'Yes' ELSE 'No' END AS lit
    FROM shares, range(1, 101) AS dots(dot)
    ORDER BY panel_order, dot"""


def main(folder, out):
    out.mkdir(parents=True, exist_ok=True)
    for sql_files, queries in EXPORTS:
        con = connect(folder)
        setup = "\n".join((ROOT / "sql" / name).read_text() for name in sql_files)
        for statement in duckdb.extract_statements(setup):
            if statement.type == duckdb.StatementType.CREATE:
                con.execute(statement.query)
        for name, query in queries.items():
            rows = con.sql(query)
            rows.write_csv(str(out / f"{name}.csv"), header=True)
            print(f"{name}.csv: {len(rows)} rows")
        con.close()
    dots = duckdb.sql(OVERVIEW.format(out=out))
    dots.write_csv(str(out / "overview_dots.csv"), header=True)
    print(f"overview_dots.csv: {len(dots)} rows")


if __name__ == "__main__":
    if "--sample" in sys.argv:
        main("sample", ROOT / "data" / "exports_sample")
    else:
        main("full", ROOT / "exports")
