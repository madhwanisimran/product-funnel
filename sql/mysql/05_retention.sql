-- one row per (visitor, day after first visit) with a qualifying return, 
-- plus each visitor's first return day
USE funnel_db;
DROP TABLE IF EXISTS user_return_days;
DROP TABLE IF EXISTS user_first_return;

CREATE TABLE user_return_days AS
SELECT DISTINCT
	u.full_visitor_id,
    DATEDIFF(s.session_date, u.first_session_date) AS day_n
FROM users AS u
JOIN sessions AS s
	ON s.full_visitor_id = u.full_visitor_id
WHERE u.in_cohort_analysis = 1
	AND s.visit_number > u.first_visit_number
    AND s.is_bounce = 0
    AND s.session_date > u.first_session_date;

ALTER TABLE user_return_days ADD PRIMARY KEY (full_visitor_id, day_n);

CREATE TABLE user_first_return AS
SELECT full_visitor_id, MIN(day_n) AS first_return_day
FROM user_return_days
GROUP BY full_visitor_id;

ALTER TABLE user_first_return ADD PRIMARY KEY (full_visitor_id);

-- checking it
SELECT COUNT(*) AS return_day_rows,
       COUNT(DISTINCT full_visitor_id) AS users_who_returned,
       MIN(day_n) AS min_day, MAX(day_n) AS max_day
FROM user_return_days;

SELECT COUNT(*) AS cohort_users FROM users WHERE in_cohort_analysis = 1;   
SELECT COUNT(*) AS rows_first_return FROM user_first_return;               

-- overall day1, day7, day30
                                         

-- cohort table
WITH days AS (SELECT 1 AS n UNION ALL SELECT 7 UNION ALL SELECT 30),
cohort_sizes AS (
  SELECT cohort_month, COUNT(*) AS cohort_users
  FROM users
  WHERE in_cohort_analysis = 1
  GROUP BY cohort_month
),
eligible AS (
  SELECT d.n, u.cohort_month, u.full_visitor_id
  FROM days AS d
  JOIN users AS u
    ON u.in_cohort_analysis = 1
   AND DATE_ADD(u.first_session_date, INTERVAL d.n DAY) <= '2017-08-01'
)
SELECT
  e.cohort_month,
  e.n AS day_n,
  c.cohort_users,
  COUNT(*) AS eligible_users,
  ROUND(100 * COUNT(*) / c.cohort_users, 1) AS eligible_share_pct,
  SUM(x.full_visitor_id IS NOT NULL) AS returned_exact,
  SUM(w.full_visitor_id IS NOT NULL) AS returned_within,
  ROUND(100 * SUM(x.full_visitor_id IS NOT NULL) / COUNT(*), 2) AS retention_exact_pct,
  ROUND(100 * SUM(w.full_visitor_id IS NOT NULL) / COUNT(*), 2) AS retention_within_pct
FROM eligible AS e
JOIN cohort_sizes AS c ON c.cohort_month = e.cohort_month
LEFT JOIN user_return_days AS x
  ON x.full_visitor_id = e.full_visitor_id AND x.day_n = e.n
LEFT JOIN user_first_return AS w
  ON w.full_visitor_id = e.full_visitor_id AND w.first_return_day <= e.n
GROUP BY e.cohort_month, e.n, c.cohort_users
ORDER BY e.cohort_month, e.n;