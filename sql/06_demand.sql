-- Sales, stockouts and discounts for the largest city and category in FreshRetailNet-50K.
-- One row per store, product and day, 28 Mar to 25 Jun 2024. The 7 test days are not read here.
-- Hours run 6:00 to 22:00 (16 hours), matching the dataset's own stockout count.
-- Discount is the share of full price paid: 0.8 means 20% off. Values of 0 or above 1 look like errors.
CREATE TEMP TABLE days AS
SELECT store_id, product_id, dt::DATE AS day, sale_amount AS sales,
       hours_sale[7:22] AS hourly_sales, hours_stock_status[7:22] AS hourly_out,
       stock_hour6_22_cnt AS hours_out, hours_out = 0 AS fully_stocked,
       discount, activity_flag = 1 AS on_promotion, holiday_flag = 1 AS is_holiday
FROM demand
WHERE city_id = 0 AND first_category_id = 4 AND discount > 0 AND discount <= 1;

CREATE TEMP TABLE hours AS
SELECT store_id, product_id, day, unnest(range(6, 22)) AS hour,
       unnest(hourly_sales) AS sales, unnest(hourly_out) = 1 AS is_out
FROM days;

-- Normal level of each store-product pair: average sales on fully stocked days at 5% off or less.
-- Pairs need at least 5 such days, so that the level is not one lucky day.
CREATE TEMP TABLE normal AS
SELECT store_id, product_id, avg(sales) AS normal_sales
FROM days WHERE fully_stocked AND discount >= 0.95
GROUP BY ALL HAVING count(*) >= 5 AND avg(sales) > 0;

CREATE TEMP TABLE discount_days AS
SELECT *, CASE WHEN discount >= 0.95 THEN 1 WHEN discount >= 0.9 THEN 2 WHEN discount >= 0.8 THEN 3
               WHEN discount >= 0.7 THEN 4 ELSE 5 END AS band_order,
       ['0-5% off', '5-10% off', '10-20% off', '20-30% off', 'over 30% off'][band_order] AS discount_band
FROM days JOIN normal USING (store_id, product_id);

-- 1. Size of the group, and what the discount filter removes
SELECT count(*) AS rows, count(DISTINCT (store_id, product_id)) AS pairs, count(DISTINCT store_id) AS stores,
       count(DISTINCT product_id) AS products, min(day) AS first_day, max(day) AS last_day,
       round(100 * avg((hours_out > 0)::INT), 1) AS pct_days_with_stockout,
       round(100 * sum(hours_out) / (16 * count(*)), 1) AS pct_hours_out,
       round(100 * avg((discount < 0.95)::INT), 1) AS pct_days_discounted,
       (SELECT count(*) FROM demand WHERE city_id = 0 AND first_category_id = 4) - count(*) AS rows_removed
FROM days;

-- 2. By day
SELECT day, round(sum(sales), 1) AS sales, round(sum(hours_out) / (16 * count(*)), 4) AS out_of_stock_rate,
       round(avg((discount < 0.95)::INT), 4) AS discounted_rate, round(1 - avg(discount), 4) AS average_discount_rate,
       bool_or(is_holiday) AS is_holiday
FROM days GROUP BY day ORDER BY day;

-- 3. By hour: how often products are out, and what sells while they are in stock
SELECT hour, round(avg(is_out::INT), 4) AS out_of_stock_rate, round(avg(sales) FILTER (NOT is_out), 4) AS in_stock_sales,
       round(sum(sales) FILTER (is_out) / sum(sales), 4) AS share_of_sales_while_out
FROM hours GROUP BY hour ORDER BY hour;

-- 4. By discount: sales compared with the same pairs' normal level. A pattern, not a price effect:
--    nearly every deep discount is also a promotion.
SELECT discount_band, count(*) FILTER (fully_stocked) AS fully_stocked_days,
       round(sum(sales) FILTER (fully_stocked) / sum(normal_sales) FILTER (fully_stocked), 3) AS sales_vs_normal,
       round(avg(on_promotion::INT) FILTER (fully_stocked), 3) AS on_promotion_rate,
       round(avg((hours_out > 0)::INT), 3) AS days_with_stockout_rate
FROM discount_days GROUP BY band_order, discount_band ORDER BY band_order;

-- 5. By weekday
SELECT isodow(day) AS weekday_order, dayname(day) AS weekday, round(avg(sales), 3) AS average_sales,
       round(sum(hours_out) / (16 * count(*)), 4) AS out_of_stock_rate, round(1 - avg(discount), 4) AS average_discount_rate
FROM days GROUP BY ALL ORDER BY weekday_order;
