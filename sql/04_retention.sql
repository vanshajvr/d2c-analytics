-- Weekly visit retention by the week a user is first seen, in 7-day blocks from 1 Oct.
-- "First seen" is not "new": many early users will have visited before the data starts.
-- Weeks count from each user's own first day: week 1 = days 7-13, week 2 = days 14-20, and so on.
CREATE TEMP TABLE activity AS
WITH days AS (SELECT DISTINCT user_id, event_time::DATE AS day FROM events),
firsts AS (SELECT user_id, min(day) AS first_day FROM days GROUP BY user_id)
SELECT DISTINCT user_id, (first_day - DATE '2019-10-01') // 7 AS cohort, (day - first_day) // 7 AS week
FROM days JOIN firsts USING (user_id);

-- Keep a cell only if even the cohort's last user had the full week before the data ends on 30 Nov.
CREATE TEMP TABLE retention AS
WITH cells AS (SELECT cohort, week, count(*) AS users FROM activity GROUP BY ALL),
sized AS (
    SELECT *, max(users) FILTER (week = 0) OVER (PARTITION BY cohort) AS cohort_users,
           DATE '2019-10-01' + (7 * (cohort + week))::INT AS window_start,
           DATE '2019-10-01' + (7 * (cohort + week) + 12)::INT AS window_end
    FROM cells
)
SELECT *, 100 * users / cohort_users AS pct,
       window_start <= DATE '2019-11-17' AND window_end >= DATE '2019-11-14' AS includes_spike
FROM sized WHERE window_end <= DATE '2019-11-30';

-- 1. Retention table: % of each cohort visiting again. * = the week can include the 14-17 Nov spike.
SELECT strftime(DATE '2019-10-01' + (7 * cohort)::INT, '%d %b') AS first_seen_week_of, any_value(cohort_users) AS users,
       max(cell) FILTER (week = 1) AS week_1, max(cell) FILTER (week = 2) AS week_2,
       max(cell) FILTER (week = 3) AS week_3, max(cell) FILTER (week = 4) AS week_4,
       max(cell) FILTER (week = 5) AS week_5, max(cell) FILTER (week = 6) AS week_6
FROM (SELECT *, printf('%.1f', pct) || CASE WHEN includes_spike THEN '*' ELSE '' END AS cell FROM retention)
GROUP BY cohort HAVING max(week) > 0 ORDER BY cohort;

-- 2. How many cohort users visited on one day only? 30 days of follow-up for everyone first seen in October
WITH days AS (SELECT DISTINCT user_id, event_time::DATE AS day FROM events),
firsts AS (SELECT user_id, min(day) AS first_day FROM days GROUP BY user_id HAVING min(day) <= '2019-10-31')
SELECT count(*) AS october_users, round(100 * avg((active_days = 1)::INT), 1) AS pct_one_day_only
FROM (SELECT user_id, count(*) FILTER (day <= first_day + 30) AS active_days
      FROM days JOIN firsts USING (user_id) GROUP BY user_id);
