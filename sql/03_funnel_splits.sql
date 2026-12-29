-- Session funnel by category and price band, 8-13 and 18-30 Nov (see 02_funnel.sql).
-- A session counts once in every group it viewed, and the cart and purchase must be in the same group.
-- Groups therefore do not add up to the overall funnel.
CREATE TEMP TABLE funnel_events AS
WITH reliable AS (
    SELECT user_session FROM events WHERE user_session IS NOT NULL GROUP BY user_session
    HAVING min(event_time)::DATE BETWEEN '2019-11-08' AND '2019-11-13'
        OR min(event_time)::DATE BETWEEN '2019-11-18' AND '2019-11-30'
)
SELECT user_session, event_type, category_code, coalesce(split_part(category_code, '.', 1), 'Unknown') AS category,
       CASE WHEN price <= 0 THEN NULL WHEN price < 50 THEN '1: under 50' WHEN price < 150 THEN '2: 50-150'
            WHEN price < 350 THEN '3: 150-350' ELSE '4: 350 and over' END AS price_band
FROM events SEMI JOIN reliable USING (user_session);

CREATE TEMP TABLE top_categories AS
SELECT category FROM funnel_events WHERE event_type = 'view' AND category <> 'Unknown'
GROUP BY category ORDER BY count(DISTINCT user_session) DESC LIMIT 8;

CREATE TEMP TABLE grouped AS
SELECT user_session, price_band, event_type, category_code,
       CASE WHEN category = 'Unknown' OR category IN (FROM top_categories) THEN category ELSE 'Other' END AS category
FROM funnel_events;

-- 1. By category
WITH s AS (
    SELECT user_session, category, bool_or(event_type = 'view') AS viewed,
           bool_or(event_type = 'cart') AS carted, bool_or(event_type = 'purchase') AS purchased
    FROM grouped GROUP BY ALL
)
SELECT category, count(*) FILTER (viewed) AS view_sessions,
       count(*) FILTER (viewed AND carted AND purchased) AS purchase_sessions,
       round(100 * count(*) FILTER (viewed AND carted) / count(*) FILTER (viewed), 2) AS view_to_cart,
       round(100 * count(*) FILTER (viewed AND carted AND purchased) / count(*) FILTER (viewed AND carted), 2) AS cart_to_purchase,
       round(100 * count(*) FILTER (viewed AND carted AND purchased) / count(*) FILTER (viewed), 2) AS view_to_purchase
FROM s GROUP BY category ORDER BY view_sessions DESC;

-- 2. By price band
WITH s AS (
    SELECT user_session, price_band, bool_or(event_type = 'view') AS viewed,
           bool_or(event_type = 'cart') AS carted, bool_or(event_type = 'purchase') AS purchased
    FROM grouped WHERE price_band IS NOT NULL GROUP BY ALL
)
SELECT price_band, count(*) FILTER (viewed) AS view_sessions,
       count(*) FILTER (viewed AND carted AND purchased) AS purchase_sessions,
       round(100 * count(*) FILTER (viewed AND carted) / count(*) FILTER (viewed), 2) AS view_to_cart,
       round(100 * count(*) FILTER (viewed AND carted AND purchased) / count(*) FILTER (viewed AND carted), 2) AS cart_to_purchase,
       round(100 * count(*) FILTER (viewed AND carted AND purchased) / count(*) FILTER (viewed), 2) AS view_to_purchase
FROM s GROUP BY price_band ORDER BY price_band;

-- 3. View -> purchase by both: is a price difference really a category difference?
WITH s AS (
    SELECT user_session, category, price_band, bool_or(event_type = 'view') AS viewed,
           bool_or(event_type = 'cart') AS carted, bool_or(event_type = 'purchase') AS purchased
    FROM grouped WHERE price_band IS NOT NULL GROUP BY ALL
)
SELECT category,
       round(100 * count(*) FILTER (viewed AND carted AND purchased AND price_band[1] = '1') / count(*) FILTER (viewed AND price_band[1] = '1'), 2) AS under_50,
       round(100 * count(*) FILTER (viewed AND carted AND purchased AND price_band[1] = '2') / count(*) FILTER (viewed AND price_band[1] = '2'), 2) AS from_50_to_150,
       round(100 * count(*) FILTER (viewed AND carted AND purchased AND price_band[1] = '3') / count(*) FILTER (viewed AND price_band[1] = '3'), 2) AS from_150_to_350,
       round(100 * count(*) FILTER (viewed AND carted AND purchased AND price_band[1] = '4') / count(*) FILTER (viewed AND price_band[1] = '4'), 2) AS over_350
FROM s GROUP BY category ORDER BY count(*) FILTER (viewed) DESC;

-- 4. Product types with at least 10,000 view sessions: which get traffic but convert poorly?
WITH s AS (
    SELECT user_session, category_code, bool_or(event_type = 'view') AS viewed,
           bool_or(event_type = 'cart') AS carted, bool_or(event_type = 'purchase') AS purchased
    FROM grouped WHERE category_code IS NOT NULL GROUP BY ALL
)
SELECT category_code, count(*) FILTER (viewed) AS view_sessions,
       count(*) FILTER (viewed AND carted AND purchased) AS purchase_sessions,
       round(100 * count(*) FILTER (viewed AND carted) / count(*) FILTER (viewed), 2) AS view_to_cart,
       round(100 * count(*) FILTER (viewed AND carted AND purchased) / count(*) FILTER (viewed), 2) AS view_to_purchase
FROM s GROUP BY category_code HAVING count(*) FILTER (viewed) >= 10000 ORDER BY view_sessions DESC;
