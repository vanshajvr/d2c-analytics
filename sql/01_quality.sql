-- Data quality checks to run before defining the funnel.

-- 1. Volume by month and event type
WITH counts AS (
    SELECT strftime(event_time, '%Y-%m') AS month, event_type,
           count(*) AS events, count(DISTINCT user_id) AS users
    FROM events GROUP BY 1, 2
)
SELECT *, round(100 * events / sum(events) OVER (PARTITION BY month), 2) AS pct_of_month
FROM counts ORDER BY month, events DESC;

-- 2. Missing values, zero prices and date range
SELECT count(*) AS events, min(event_time) AS first_event, max(event_time) AS last_event,
       round(100 * avg((category_code IS NULL)::INT), 2) AS pct_no_category,
       round(100 * avg((brand IS NULL)::INT), 2) AS pct_no_brand,
       count(*) FILTER (price <= 0) AS zero_price,
       count(*) FILTER (price <= 0 AND event_type = 'purchase') AS zero_price_purchases,
       count(*) FILTER (user_session IS NULL) AS no_session,
       count(*) FILTER (user_id IS NULL) AS no_user
FROM events;

-- 3. Exact duplicates: same user, session, product, event, price and second
SELECT event_type, sum(n - 1) AS extra_copies, round(100 * sum(n - 1) / sum(n), 3) AS pct_of_events
FROM (SELECT event_type, count(*) AS n FROM events
      GROUP BY event_type, event_time, user_id, user_session, product_id, price)
GROUP BY event_type ORDER BY extra_copies DESC;

-- 4. Carts and purchases by day: gaps or jumps suggest a tracking change
SELECT event_time::DATE AS day,
       count(*) FILTER (event_type = 'view') AS views,
       count(*) FILTER (event_type = 'cart') AS carts,
       count(*) FILTER (event_type = 'purchase') AS purchases,
       round(count(*) FILTER (event_type = 'cart') / count(*) FILTER (event_type = 'purchase'), 2) AS carts_per_purchase
FROM events GROUP BY day ORDER BY day;

-- 5. Purchased user-product pairs: was there an earlier view or cart, in the same month?
WITH pairs AS (
    SELECT strftime(event_time, '%Y-%m') AS month, user_id, product_id,
           min(event_time) FILTER (event_type = 'view') AS first_view,
           min(event_time) FILTER (event_type = 'cart') AS first_cart,
           min(event_time) FILTER (event_type = 'purchase') AS first_purchase
    FROM events GROUP BY ALL
)
SELECT month, count(*) AS purchased_pairs,
       round(100 * avg((first_view IS NULL)::INT), 2) AS pct_never_viewed,
       round(100 * avg((first_cart IS NULL)::INT), 2) AS pct_never_carted,
       round(100 * avg(coalesce(first_cart > first_purchase, false)::INT), 2) AS pct_cart_after_purchase
FROM pairs WHERE first_purchase IS NOT NULL GROUP BY month ORDER BY month;

-- 6. Same question at session level
WITH sessions AS (
    SELECT strftime(min(event_time), '%Y-%m') AS month, user_session,
           bool_or(event_type = 'view') AS viewed, bool_or(event_type = 'cart') AS carted,
           bool_or(event_type = 'purchase') AS purchased, count(DISTINCT user_id) AS users
    FROM events WHERE user_session IS NOT NULL GROUP BY user_session
)
SELECT month, count(*) AS sessions, count(*) FILTER (users > 1) AS sessions_with_several_users,
       count(*) FILTER (purchased) AS purchase_sessions,
       round(100 * count(*) FILTER (purchased AND NOT carted) / count(*) FILTER (purchased), 2) AS pct_purchase_no_cart,
       round(100 * count(*) FILTER (purchased AND NOT viewed) / count(*) FILTER (purchased), 2) AS pct_purchase_no_view
FROM sessions GROUP BY month ORDER BY month;

-- 7. Purchase sessions with no cart event, by period: does the cart tracking change on 8 Nov matter?
WITH sessions AS (
    SELECT min(event_time)::DATE AS day, user_session,
           bool_or(event_type = 'cart') AS carted, bool_or(event_type = 'purchase') AS purchased
    FROM events WHERE user_session IS NOT NULL GROUP BY user_session
)
SELECT CASE WHEN day < '2019-11-08' THEN '1: 1 Oct - 7 Nov' WHEN day < '2019-11-14' THEN '2: 8 - 13 Nov'
            WHEN day < '2019-11-18' THEN '3: 14 - 17 Nov' ELSE '4: 18 - 30 Nov' END AS period,
       count(*) AS sessions, count(*) FILTER (carted) AS cart_sessions,
       count(*) FILTER (purchased) AS purchase_sessions,
       round(100 * count(*) FILTER (carted) / count(*), 2) AS pct_carted,
       round(100 * count(*) FILTER (purchased) / count(*), 2) AS pct_purchased,
       round(100 * count(*) FILTER (purchased AND NOT carted) / count(*) FILTER (purchased), 2) AS pct_purchase_no_cart
FROM sessions GROUP BY period ORDER BY period;
