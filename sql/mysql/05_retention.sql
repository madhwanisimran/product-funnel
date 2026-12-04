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
WITH days AS (SELECT 1 AS n UNION ALL SELECT 7 UNION ALL SELECT 30),
eligible AS (
  SELECT d.n, u.full_visitor_id
  FROM days AS d
  JOIN users AS u
    ON u.in_cohort_analysis = 1
   AND DATE_ADD(u.first_session_date, INTERVAL d.n DAY) <= '2017-08-01'
)
SELECT
  e.n AS day_n,
  COUNT(*) AS eligible_users,
  SUM(x.full_visitor_id IS NOT NULL) AS returned_exact,
  SUM(w.full_visitor_id IS NOT NULL) AS returned_within,
  ROUND(100 * SUM(x.full_visitor_id IS NOT NULL) / COUNT(*), 2) AS retention_exact_pct,
  ROUND(100 * SUM(w.full_visitor_id IS NOT NULL) / COUNT(*), 2) AS retention_within_pct
FROM eligible AS e
LEFT JOIN user_return_days AS x
  ON x.full_visitor_id = e.full_visitor_id AND x.day_n = e.n
LEFT JOIN user_first_return AS w
  ON w.full_visitor_id = e.full_visitor_id AND w.first_return_day <= e.n
GROUP BY e.n;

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

-- retention by first touch channel
WITH days AS (SELECT 1 AS N UNION ALL SELECT 7 UNION ALL SELECT 30),
eligible AS (
	SELECT d.n, u.first_channel AS segment, u.full_visitor_id
    FROM days AS d
    JOIN users AS u
      ON u.in_cohort_analysis = 1
	 AND u.first_channel <> '(Other)'
     AND DATE_ADD(u.first_session_date, INTERVAL d.n DAY) <= '2017-08-01'
)
SELECT
	e.segment,
    e.n AS day_n,
    COUNT(*) AS eligible_users,
    SUM(x.full_visitor_id IS NOT NULL) AS returned_exact,
    SUM(w.full_visitor_id IS NOT NULL) AS returned_within,
    ROUND(100 * SUM(x.full_visitor_id IS NOT NULL) / COUNT(*), 2) AS retention_exact_pct,
    ROUND(100 * SUM(w.full_visitor_id IS NOT NULL) / COUNT(*), 2) AS retention_within_pct
FROM eligible AS e
LEFT JOIN user_return_days AS x
  ON x.full_visitor_id = e.full_visitor_id AND x.day_n = e.n
LEFT JOIN user_first_return AS w
  ON w.full_visitor_id = e.full_visitor_id AND w.first_return_day <= e.n
GROUP BY e.segment, e.n
ORDER BY e.segment, e.n;

-- retention by first touch device
WITH days AS (SELECT 1 AS N UNION ALL SELECT 7 UNION ALL SELECT 30),
eligible AS (
	SELECT d.n, u.first_category AS segment, u.full_visitor_id
    FROM days AS d
    JOIN users AS u
      ON u.in_cohort_analysis = 1
     AND DATE_ADD(u.first_session_date, INTERVAL d.n DAY) <= '2017-08-01'
)
SELECT
	e.segment,
    e.n AS day_n,
    COUNT(*) AS eligible_users,
    SUM(x.full_visitor_id IS NOT NULL) AS returned_exact,
    SUM(w.full_visitor_id IS NOT NULL) AS returned_within,
    ROUND(100 * SUM(x.full_visitor_id IS NOT NULL) / COUNT(*), 2) AS retention_exact_pct,
    ROUND(100 * SUM(w.full_visitor_id IS NOT NULL) / COUNT(*), 2) AS retention_within_pct
FROM eligible AS e
LEFT JOIN user_return_days AS x
  ON x.full_visitor_id = e.full_visitor_id AND x.day_n = e.n
LEFT JOIN user_first_return AS w
  ON w.full_visitor_id = e.full_visitor_id AND w.first_return_day <= e.n
GROUP BY e.segment, e.n
ORDER BY e.segment, e.n;

-- retention by region
WITH days AS (SELECT 1 AS N UNION ALL SELECT 7 UNION ALL SELECT 30),
eligible AS (
	SELECT d.n, 
		CASE WHEN u.first_country = 'United States' THEN 'US'
		     WHEN u.first_country = '(not set)' THEN 'not set'
			 ELSE 'Non-US' END AS segment,
		u.full_visitor_id
    FROM days AS d
    JOIN users AS u
      ON u.in_cohort_analysis = 1
     AND DATE_ADD(u.first_session_date, INTERVAL d.n DAY) <= '2017-08-01'
)
SELECT
	e.segment,
    e.n AS day_n,
    COUNT(*) AS eligible_users,
    SUM(x.full_visitor_id IS NOT NULL) AS returned_exact,
    SUM(w.full_visitor_id IS NOT NULL) AS returned_within,
    ROUND(100 * SUM(x.full_visitor_id IS NOT NULL) / COUNT(*), 2) AS retention_exact_pct,
    ROUND(100 * SUM(w.full_visitor_id IS NOT NULL) / COUNT(*), 2) AS retention_within_pct
FROM eligible AS e
LEFT JOIN user_return_days AS x
  ON x.full_visitor_id = e.full_visitor_id AND x.day_n = e.n
LEFT JOIN user_first_return AS w
  ON w.full_visitor_id = e.full_visitor_id AND w.first_return_day <= e.n
GROUP BY e.segment, e.n
ORDER BY e.segment, e.n;

-- within-30-day retention by cohort month
SELECT
  u.cohort_month,
  CASE WHEN u.first_channel = 'Social' THEN 'Social' ELSE 'Other channels' END AS grp,
  COUNT(*) AS users,
  SUM(w.full_visitor_id IS NOT NULL) AS returned_within_30,
  ROUND(100 * SUM(w.full_visitor_id IS NOT NULL) / COUNT(*), 2) AS retention_within_30_pct
FROM users AS u
LEFT JOIN user_first_return AS w
  ON w.full_visitor_id = u.full_visitor_id AND w.first_return_day <= 30
WHERE u.in_cohort_analysis = 1
  AND u.first_session_date <= '2017-07-02'
GROUP BY u.cohort_month, grp
ORDER BY u.cohort_month, grp;

-- what share of orders happen on a first visit and on later visits?
SELECT
  CASE WHEN s.visit_number = 1 THEN 'first visit'
       WHEN s.visit_number <= 3 THEN 'visit 2-3'
       ELSE 'visit 4+' END AS visit_group,
  COUNT(*) AS orders,
  ROUND(SUM(CASE WHEN o.is_valid_order = 1 THEN o.revenue_usd END), 2) AS revenue_usd
FROM orders AS o
JOIN sessions AS s ON s.session_key = o.session_key
JOIN users AS u ON u.full_visitor_id = o.full_visitor_id
WHERE o.is_large_order_outlier = 0
  AND u.is_heavy_buyer = 0
GROUP BY visit_group
ORDER BY visit_group;

SELECT u.first_channel,
       CASE WHEN u.first_country = 'United States' THEN 'US' ELSE 'Non-US' END AS region,
       COUNT(*) AS users,
       SUM(w.full_visitor_id IS NOT NULL) AS returned_within_30,
       ROUND(100 * SUM(w.full_visitor_id IS NOT NULL) / COUNT(*), 2) AS retention_within_30_pct
FROM users AS u
LEFT JOIN user_first_return AS w
  ON w.full_visitor_id = u.full_visitor_id AND w.first_return_day <= 30
WHERE u.in_cohort_analysis = 1
  AND u.first_session_date <= '2017-07-02'
  AND u.first_country <> '(not set)'
  AND u.first_channel IN ('Organic Search', 'Direct', 'Referral', 'Social')
GROUP BY u.first_channel, region
ORDER BY u.first_channel, region;