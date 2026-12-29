-- Daily table and model inputs for a 7-day demand forecast. Uses tables from 06_demand.sql and 07_lost_sales.sql.
-- One row per store-product pair and day, 6:00 to 22:00. `demand` includes the estimated lost sales, `recorded` does not.

-- The final week, 26 Jun to 2 Jul, filled with normal levels learned from the 90 days before it
CREATE TEMP TABLE final_week AS
WITH h AS (
    SELECT store_id, product_id, dt::DATE AS day, discount, activity_flag, holiday_flag, stock_hour6_22_cnt AS hours_out,
           unnest(range(6, 22)) AS hour, unnest(hours_sale[7:22]) AS sales, unnest(hours_stock_status[7:22]) = 1 AS is_out
    FROM demand_final_week WHERE city_id = 0 AND first_category_id = 4 AND discount > 0 AND discount <= 1
)
SELECT store_id, product_id, day, any_value(discount) AS discount, any_value(activity_flag) AS promotion,
       any_value(holiday_flag) AS holiday, any_value(hours_out) AS hours_out, sum(sales) AS recorded,
       coalesce(sum(sales) FILTER (NOT is_out), 0) AS seen,
       seen + coalesce(sum(stocked_sales / stocked_days * hour_share) FILTER (is_out), 0)
              * pace(seen, coalesce(sum(stocked_sales / stocked_days * hour_share) FILTER (NOT is_out), 0), 2) AS demand
FROM h JOIN stocked USING (store_id, product_id) JOIN hour_shape USING (product_id, hour)
GROUP BY store_id, product_id, day;

CREATE TEMP TABLE daily AS
SELECT store_id, product_id, day, discount, on_promotion::INT AS promotion, is_holiday::INT AS holiday, hours_out, recorded, demand
FROM days JOIN (SELECT store_id, product_id, day, sum(sales) AS recorded, sum(demand) AS demand FROM filled_hours GROUP BY ALL)
     USING (store_id, product_id, day)
UNION ALL
SELECT store_id, product_id, day, discount, promotion, holiday, hours_out, recorded, demand FROM final_week;

-- Forecasts are made at the end of `origin`, for the 7 days after it. Origins are a week apart, back from 25 June.
-- Each needs 28 days of history, so the first is 30 April. (The lost-sales levels behind `demand` use all 90 days, so
-- practice rounds see a little of their own week through them. The final week does not have this problem.)
CREATE TEMP TABLE origins AS
SELECT DATE '2024-06-25' - (7 * i)::INT AS origin FROM range(0, 9) AS t(i);

-- `target` is demand, or recorded sales to show what happens when stockouts are ignored. `actual` is always demand.
CREATE TEMP MACRO inputs(use_recorded) AS TABLE
WITH d AS (SELECT *, CASE WHEN use_recorded THEN recorded ELSE demand END AS y FROM daily),
history AS (
    SELECT store_id, product_id, origin, avg(y) AS mean_28, avg(y) FILTER (day > origin - 14) AS mean_14,
           avg(y) FILTER (day > origin - 7) AS mean_7, avg(discount) AS discount_28, avg(promotion) AS promotion_28,
           avg(hours_out) / 16 AS out_28
    FROM d JOIN origins ON day > origin - 28 AND day <= origin GROUP BY ALL
), weekday AS (
    SELECT store_id, product_id, origin, isodow(day) AS weekday, avg(y) AS same_weekday, max_by(y, day) AS last_same_weekday,
           avg(discount) AS discount_same_weekday
    FROM d JOIN origins ON day > origin - 28 AND day <= origin GROUP BY ALL
)
SELECT t.store_id, t.product_id, t.day, origin, t.day - origin AS days_ahead, weekday, t.demand AS actual, t.y AS target,
       t.hours_out = 0 AS fully_stocked, same_weekday, last_same_weekday, mean_7, mean_14, mean_28,
       avg(mean_28) OVER (PARTITION BY t.product_id, origin) AS product_mean, avg(mean_7) OVER (PARTITION BY t.product_id, origin) AS product_mean_7,
       avg(mean_28) OVER (PARTITION BY t.store_id, origin) AS store_mean,
       t.discount, t.discount - discount_same_weekday AS discount_change, discount_28, t.promotion, promotion_28, out_28, t.holiday
FROM d AS t JOIN origins ON t.day > origin AND t.day <= origin + 7
JOIN history AS h USING (store_id, product_id, origin)
JOIN weekday AS w ON w.store_id = t.store_id AND w.product_id = t.product_id AND w.origin = origins.origin AND w.weekday = isodow(t.day);
