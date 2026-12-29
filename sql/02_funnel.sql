-- Session funnel. One row per session, dated by its first event.
-- Cart tracking is only reliable from 8 Nov (see 01_quality.sql, checks 4 and 7).
-- 14-17 Nov is kept apart: traffic tripled and purchase records look incomplete.
CREATE TEMP TABLE sessions AS
SELECT user_session, min(event_time) AS started_at, max(event_time) AS ended_at,
       bool_or(event_type = 'view') AS viewed,
       bool_or(event_type = 'cart') AS carted,
       bool_or(event_type = 'purchase') AS purchased
FROM events WHERE user_session IS NOT NULL GROUP BY user_session;

-- 1. View -> cart -> purchase, 8-13 and 18-30 Nov. Each step needs all the steps before it.
WITH steps AS (
    SELECT count(*) FILTER (viewed) AS viewed,
           count(*) FILTER (viewed AND carted) AS carted,
           count(*) FILTER (viewed AND carted AND purchased) AS purchased
    FROM sessions
    WHERE started_at::DATE BETWEEN '2019-11-08' AND '2019-11-13'
       OR started_at::DATE BETWEEN '2019-11-18' AND '2019-11-30'
)
SELECT step, sessions, round(100 * sessions / viewed, 2) AS pct_of_views,
       round(100 * sessions / previous, 2) AS pct_of_previous_step, previous - sessions AS lost_here
FROM steps, LATERAL (VALUES (1, 'view', viewed, viewed), (2, 'cart', carted, viewed),
                            (3, 'purchase', purchased, carted)) AS t(n, step, sessions, previous)
ORDER BY n;

-- 2. The same rates in each window: are they stable enough to combine?
SELECT CASE WHEN started_at::DATE <= '2019-11-13' THEN '8-13 Nov' ELSE '18-30 Nov' END AS window,
       count(*) FILTER (viewed) AS view_sessions,
       round(100 * count(*) FILTER (viewed AND carted) / count(*) FILTER (viewed), 2) AS view_to_cart,
       round(100 * count(*) FILTER (viewed AND carted AND purchased) / count(*) FILTER (viewed AND carted), 2) AS cart_to_purchase
FROM sessions
WHERE started_at::DATE BETWEEN '2019-11-08' AND '2019-11-13' OR started_at::DATE BETWEEN '2019-11-18' AND '2019-11-30'
GROUP BY ALL ORDER BY view_sessions;

-- 3. View -> purchase for the whole period, which does not depend on cart tracking
SELECT CASE WHEN started_at < '2019-11-01' THEN '1: October' WHEN started_at < '2019-11-08' THEN '2: 1-7 Nov'
            WHEN started_at < '2019-11-14' THEN '3: 8-13 Nov' WHEN started_at < '2019-11-18' THEN '4: 14-17 Nov (sale, incomplete)'
            ELSE '5: 18-30 Nov' END AS period,
       count(*) FILTER (viewed) AS view_sessions, count(*) FILTER (viewed AND purchased) AS purchase_sessions,
       round(100 * count(*) FILTER (viewed AND purchased) / count(*) FILTER (viewed), 2) AS view_to_purchase
FROM sessions GROUP BY period ORDER BY period;

-- 4. Sanity check: sessions that run unusually long
SELECT count(*) AS sessions, round(100 * avg((ended_at - started_at > INTERVAL 1 DAY)::INT), 3) AS pct_over_1_day,
       round(100 * avg((ended_at - started_at > INTERVAL 1 DAY)::INT) FILTER (purchased), 3) AS pct_over_1_day_purchased,
       max(ended_at - started_at) AS longest
FROM sessions;

-- 5. Daily range of view -> cart -> purchase conversion: always quote this next to the average
WITH daily AS (
    SELECT started_at::DATE AS day,
           100 * count(*) FILTER (viewed AND carted AND purchased) / count(*) FILTER (viewed) AS conversion
    FROM sessions
    WHERE started_at::DATE BETWEEN '2019-11-08' AND '2019-11-13'
       OR started_at::DATE BETWEEN '2019-11-18' AND '2019-11-30'
    GROUP BY day
)
SELECT round(min(conversion), 2) AS lowest, arg_min(day, conversion) AS lowest_day,
       round(max(conversion), 2) AS highest, arg_max(day, conversion) AS highest_day FROM daily;

-- 6. Users over a fixed 7 days, 18-24 Nov. Longer windows give higher user rates, so never compare unequal ones.
WITH users AS (
    SELECT user_id, bool_or(event_type = 'view') AS viewed, bool_or(event_type = 'cart') AS carted,
           bool_or(event_type = 'purchase') AS purchased
    FROM events WHERE event_time >= '2019-11-18' AND event_time < '2019-11-25' GROUP BY user_id
)
SELECT count(*) FILTER (viewed) AS users_viewed,
       round(100 * count(*) FILTER (viewed AND carted) / count(*) FILTER (viewed), 2) AS view_to_cart,
       round(100 * count(*) FILTER (viewed AND carted AND purchased) / count(*) FILTER (viewed AND carted), 2) AS cart_to_purchase,
       round(100 * count(*) FILTER (viewed AND carted AND purchased) / count(*) FILTER (viewed), 2) AS view_to_purchase
FROM users;

-- Sessions of 18-22 Nov with a cart but no purchase, and how long until the user next bought anything (up to 7 days)
CREATE TEMP TABLE abandoned AS
SELECT user_session, any_value(user_id) AS user_id, max(event_time) AS ended_at
FROM events WHERE user_session IS NOT NULL GROUP BY user_session
HAVING min(event_time) >= '2019-11-18' AND min(event_time) < '2019-11-23' AND max(event_time) < '2019-11-24'
   AND bool_or(event_type = 'cart') AND NOT bool_or(event_type = 'purchase');

CREATE TEMP TABLE later_purchases AS
SELECT a.user_session, p.product_id, min(p.event_time - a.ended_at) AS wait
FROM abandoned a JOIN events p ON p.user_id = a.user_id AND p.event_type = 'purchase'
 AND p.event_time > a.ended_at AND p.event_time <= a.ended_at + INTERVAL 7 DAY
GROUP BY ALL;

CREATE TEMP TABLE cart_returns AS
SELECT user_session, min(wait) AS wait FROM abandoned LEFT JOIN later_purchases USING (user_session) GROUP BY user_session;

-- 7. Did the user buy within 7 days of the session ending?
WITH same_product AS (
    SELECT DISTINCT l.user_session FROM later_purchases l JOIN events c
      ON c.user_session = l.user_session AND c.product_id = l.product_id AND c.event_type = 'cart'
)
SELECT count(*) AS abandoned_sessions, round(100 * count(wait) / count(*), 2) AS pct_bought_anything,
       round(100 * (SELECT count(*) FROM same_product) / count(*), 2) AS pct_bought_carted_product
FROM cart_returns;

-- 8. How soon? Shows how many would have bought before a reminder could be sent.
SELECT h AS hours_after, round(100 * count(*) FILTER (wait <= h * INTERVAL 1 HOUR) / count(*), 1) AS pct_bought,
       round(100 * count(*) FILTER (wait <= h * INTERVAL 1 HOUR) / count(wait), 1) AS pct_of_7_day_buyers
FROM cart_returns, unnest([1, 6, 24, 48, 72, 120, 168]) AS t(h) GROUP BY h ORDER BY h;
