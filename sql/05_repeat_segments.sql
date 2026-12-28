-- Repeat purchase and segments for buyers whose first recorded purchase was on 1-14 Oct.
-- Each buyer is followed for 30 days after that day, so follow-up ends by 13 Nov, before the spike.
-- "First recorded" is not "first ever": some are existing customers.
CREATE TEMP TABLE purchases AS
WITH p AS (
    SELECT user_id, event_time::DATE AS day, price, coalesce(split_part(category_code, '.', 1), 'Unknown') AS category
    FROM events WHERE event_type = 'purchase'
), firsts AS (SELECT user_id, min(day) AS first_day FROM p GROUP BY user_id HAVING min(day) <= '2019-10-14')
SELECT p.*, first_day FROM p JOIN firsts USING (user_id) WHERE day <= first_day + 30;

CREATE TEMP TABLE buyers AS
WITH b AS (
    SELECT user_id, count(DISTINCT day) AS purchase_days, sum(price) AS spend,
           sum(price) FILTER (day = first_day) AS first_day_spend,
           min(day) FILTER (day > first_day) - any_value(first_day) AS days_to_second
    FROM purchases GROUP BY user_id
)
SELECT *, purchase_days > 1 AS is_repeat,
       spend >= (SELECT quantile_cont(spend, 0.8) FROM b) AS is_high_spend,
       ntile(5) OVER (ORDER BY first_day_spend, user_id) AS first_spend_fifth
FROM b;

-- 1. Repeat rate (bought again on a different day) and how soon
SELECT count(*) AS buyers, count(*) FILTER (is_repeat) AS repeat_buyers,
       round(100 * avg(is_repeat::INT), 1) AS repeat_pct,
       round(100 * avg((purchase_days > 2)::INT), 1) AS pct_3_or_more_days,
       median(days_to_second) AS median_days_to_second,
       round(100 * count(*) FILTER (days_to_second <= 7) / count(*) FILTER (is_repeat), 1) AS pct_of_repeats_within_7_days,
       round(100 * sum(spend) FILTER (is_repeat) / sum(spend), 1) AS repeat_share_of_spend
FROM buyers;

-- 2. Four segments. High spend = top 20% of buyers by 30-day spend.
SELECT CASE WHEN is_repeat THEN 'Repeat' ELSE 'One-time' END || ', ' ||
       CASE WHEN is_high_spend THEN 'high spend' ELSE 'low spend' END AS segment,
       count(*) AS buyers, round(100 * count(*) / sum(count(*)) OVER (), 1) AS pct_buyers,
       round(100 * sum(spend) / sum(sum(spend)) OVER (), 1) AS pct_spend,
       round(avg(spend), 0) AS avg_spend, round(median(spend), 0) AS median_spend,
       round(avg(purchase_days), 1) AS avg_purchase_days, min(spend) AS lowest_spend
FROM buyers GROUP BY is_repeat, is_high_spend ORDER BY is_repeat, is_high_spend;

-- 3. Does first-day spend predict a return? Avoids the built-in link between repeating and total spend.
SELECT first_spend_fifth, count(*) AS buyers, min(first_day_spend) AS from_spend, max(first_day_spend) AS to_spend,
       round(100 * avg(is_repeat::INT), 1) AS repeat_pct
FROM buyers GROUP BY first_spend_fifth ORDER BY first_spend_fifth;

-- 4. Repeat rate by the category each buyer spent most on that first day
WITH spend AS (
    SELECT user_id, category, sum(price) AS spend FROM purchases WHERE day = first_day GROUP BY ALL
), main AS (SELECT user_id, arg_max(category, (spend, category)) AS category FROM spend GROUP BY user_id)
SELECT category, count(*) AS buyers, round(100 * avg(is_repeat::INT), 1) AS repeat_pct,
       round(196 * sqrt(avg(is_repeat::INT) * (1 - avg(is_repeat::INT)) / count(*)), 1) AS margin_95
FROM main JOIN buyers USING (user_id) GROUP BY category HAVING count(*) >= 500 ORDER BY buyers DESC;
