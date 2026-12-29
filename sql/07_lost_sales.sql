-- Demand lost while products were out of stock, 6:00 to 22:00. Uses `days` from 06_demand.sql.
-- Three ways to fill an out-of-stock hour:
--   ignore    nothing was lost
--   normal    the pair's average fully stocked day x the product's usual share of sales in that hour
--   adjusted  normal, scaled up or down by how the day was selling while in stock

CREATE TEMP TABLE day_hours AS
SELECT store_id, product_id, day, fully_stocked, unnest(range(6, 22)) AS hour,
       unnest(hourly_sales) AS sales, unnest(hourly_out) = 1 AS is_out
FROM days;

-- Share of a fully stocked day's sales that falls in each hour, by product
CREATE TEMP TABLE hour_shape AS
SELECT product_id, hour, sum(sales) / sum(sum(sales)) OVER (PARTITION BY product_id) AS hour_share
FROM day_hours WHERE fully_stocked GROUP BY product_id, hour;

-- Fully stocked days per pair. Every pair has at least 5.
CREATE TEMP TABLE stocked AS
SELECT store_id, product_id, count(*) AS stocked_days, sum(list_sum(hourly_sales)) AS stocked_sales
FROM days WHERE fully_stocked GROUP BY store_id, product_id;

-- How fast the day was selling, against normal. k decides how far to trust it: with a small k the scale follows
-- the day closely, with a large k it stays near 1. Query 1 shows why k = 2.
CREATE TEMP MACRO pace(seen, seen_normal, k) AS (seen + k) / (seen_normal + k);

-- TWO TESTS on fully stocked days, where the true total is known. Each one hides some hours:
--   random    the hours that were out of stock on a randomly chosen real stockout day of the same product
--   runs out  every hour after sales reach the amount the same pair sold on a randomly chosen real stockout day.
--             Closer to real life: days that sell fast run out first.
CREATE TEMP TABLE patterns AS
SELECT product_id, hourly_out AS pattern,
       row_number() OVER (PARTITION BY product_id ORDER BY hash(store_id, day, 1), store_id, day) AS pattern_number
FROM days WHERE NOT fully_stocked;

CREATE TEMP TABLE stock_amounts AS
SELECT store_id, product_id, list_sum(hourly_sales) AS stock,
       row_number() OVER (PARTITION BY store_id, product_id ORDER BY hash(day, 5), day) AS amount_number
FROM days WHERE NOT fully_stocked;

-- The normal level leaves out the day being tested, so a day never helps to predict itself
CREATE TEMP TABLE test_hours AS
WITH picks AS (
    SELECT store_id, product_id, day, hourly_sales, (stocked_sales - list_sum(hourly_sales)) / (stocked_days - 1) AS level,
           1 + hash(store_id, day, 2) % patterns AS pattern_number, 1 + hash(day, 6) % amounts AS amount_number
    FROM days JOIN stocked USING (store_id, product_id)
    JOIN (SELECT product_id, count(*) AS patterns FROM patterns GROUP BY product_id) USING (product_id)
    LEFT JOIN (SELECT store_id, product_id, count(*) AS amounts FROM stock_amounts GROUP BY ALL) USING (store_id, product_id)
    WHERE fully_stocked
), h AS (
    SELECT store_id, product_id, day, level, stock, unnest(range(6, 22)) AS hour,
           unnest(hourly_sales) AS sales, unnest(pattern) = 1 AS hidden_random
    FROM picks JOIN patterns USING (product_id, pattern_number)
    LEFT JOIN stock_amounts USING (store_id, product_id, amount_number)
)
SELECT h.*, level * hour_share AS normal_sales,
       coalesce(round(sum(sales) OVER (PARTITION BY store_id, product_id, day ORDER BY hour
                                       ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 6), 0) >= round(stock, 6) AS hidden_runs_out
FROM h JOIN hour_shape USING (product_id, hour);

-- One row per test day that has at least one hidden hour. Half are for choosing k, half for the final score.
CREATE TEMP TABLE test_days AS
SELECT test, hash(store_id, product_id, day, 3) % 2 = 0 AS is_tuning, sum(sales) AS true_sales,
       coalesce(sum(sales) FILTER (NOT hidden), 0) AS seen, coalesce(sum(normal_sales) FILTER (NOT hidden), 0) AS seen_normal,
       sum(sales) FILTER (hidden) AS hidden_true, sum(normal_sales) FILTER (hidden) AS hidden_normal
FROM (SELECT 'random' AS test, *, hidden_random AS hidden FROM test_hours
      UNION ALL SELECT 'runs out', *, hidden_runs_out FROM test_hours WHERE stock IS NOT NULL)
GROUP BY test, store_id, product_id, day HAVING bool_or(hidden);

CREATE TEMP TABLE filled_hours AS
WITH h AS (
    SELECT store_id, product_id, day, hour, sales, is_out, stocked_sales / stocked_days * hour_share AS normal_sales
    FROM day_hours JOIN stocked USING (store_id, product_id) JOIN hour_shape USING (product_id, hour)
), d AS (
    SELECT store_id, product_id, day,
           pace(coalesce(sum(sales) FILTER (NOT is_out), 0), coalesce(sum(normal_sales) FILTER (NOT is_out), 0), 2) AS day_pace
    FROM h GROUP BY ALL
)
SELECT h.*, CASE WHEN is_out THEN normal_sales * day_pace ELSE sales END AS demand,
       CASE WHEN is_out THEN normal_sales ELSE sales END AS demand_at_normal
FROM h JOIN d USING (store_id, product_id, day);

-- 1. Choosing k on the tuning half. k = 2 is within 0.3 points of the lowest error, and its total is closest to the truth
--    in the runs-out test. The total is what the headline uses.
SELECT test, k, round(100 * sum(abs(seen + hidden_normal * pace(seen, seen_normal, k) - true_sales)) / sum(true_sales), 2) AS day_error_pct,
       round(100 * (sum(hidden_normal * pace(seen, seen_normal, k)) / sum(hidden_true) - 1), 2) AS lost_sales_bias_pct
FROM test_days, (VALUES (0.25), (0.5), (1), (2), (4), (8)) AS t(k)
WHERE is_tuning GROUP BY test, k ORDER BY test, k;

-- 2. The three methods on the other half. Error: average miss on a day's total. Bias: miss on all hidden sales together.
SELECT test, method, count(*) AS test_days, round(100 * sum(abs(seen + guess - true_sales)) / sum(true_sales), 1) AS day_error_pct,
       round(100 * (sum(guess) / sum(hidden_true) - 1), 1) AS lost_sales_bias_pct
FROM test_days, LATERAL (VALUES (1, 'ignore', 0), (2, 'normal', hidden_normal),
                                (3, 'adjusted', hidden_normal * pace(seen, seen_normal, 2))) AS m(method_order, method, guess)
WHERE NOT is_tuning GROUP BY test, method_order, method ORDER BY test, method_order;

-- 3. Lost demand, as a share of all estimated demand
SELECT round(sum(sales), 0) AS recorded, round(sum(demand), 0) AS estimated_demand,
       round(100 * (1 - sum(sales) / sum(demand)), 1) AS lost_pct,
       round(100 * (1 - sum(sales) / sum(demand_at_normal)), 1) AS lost_pct_normal_method
FROM filled_hours;

-- 4. By hour
SELECT hour, round(avg(sales), 4) AS recorded_sales, round(avg(demand), 4) AS estimated_demand,
       round(100 * (1 - sum(sales) / sum(demand)), 1) AS lost_pct
FROM filled_hours GROUP BY hour ORDER BY hour;
