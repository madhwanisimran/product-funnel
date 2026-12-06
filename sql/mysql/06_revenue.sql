USE funnel_db;

-- overall revene, AOV and median
SELECT COUNT(*) AS orders,
	   SUM(is_valid_order) AS valid_orders,
       ROUND(SUM(CASE WHEN is_valid_order = 1 THEN revenue_usd END), 2) AS revenue,
       ROUND(AVG(CASE WHEN is_valid_order = 1 THEN revenue_usd END), 2) AS aov,
       ROUND(SUM(CASE WHEN is_valid_order = 1 AND is_large_order_outlier = 0 THEN revenue_usd END), 2) AS revenue_without_outliers,
       ROUND(AVG(CASE WHEN is_valid_order = 1 AND is_large_order_outlier = 0 THEN revenue_usd END), 2) AS aov_without_outliers
FROM orders;

-- median order value
SELECT ROUND(AVG(revenue_usd), 2) AS median_order_value
FROM (
	SELECT revenue_usd,
		   ROW_NUMBER() OVER (ORDER BY revenue_usd) AS rn,
           COUNT(*) OVER () AS cnt
	FROM orders
    WHERE is_valid_order = 1
) AS t
WHERE rn IN (FLOOR((cnt + 1) / 2), CEIL((cnt + 1) / 2));

-- MONTHLY REVENUE
SELECT DATE_FORMAT(order_date, '%Y-%m') AS month,
	   COUNT(*) AS orders,
       SUM(is_valid_order) AS valid_orders,
       ROUND(SUM(CASE WHEN is_valid_order = 1 THEN revenue_usd END), 2) AS revenue,
       ROUND(SUM(CASE WHEN is_valid_order = 1 THEN revenue_usd END) / SUM(is_valid_order), 2) AS aov,
       SUM(is_large_order_outlier) AS outlier_orders,
       ROUND(SUM(CASE WHEN is_valid_order = 1 AND is_large_order_outlier = 0 THEN revenue_usd END), 2) AS revenue_without_outliers
FROM orders
WHERE order_date < '2017-08-01'
GROUP BY month
ORDER BY month;

-- Revenue per acquired user = revenue from a group's users / number of users in the group
-- Users are summed to one row first, so orders are never multiplied.
WITH user_rev AS (
  SELECT u.full_visitor_id, u.first_channel,
         COUNT(CASE WHEN o.is_valid_order = 1 THEN 1 END) AS valid_orders,
         COALESCE(SUM(CASE WHEN o.is_valid_order = 1 THEN o.revenue_usd END), 0) AS revenue
  FROM users AS u
  LEFT JOIN orders AS o ON o.full_visitor_id = u.full_visitor_id
  WHERE u.in_cohort_analysis = 1
  GROUP BY u.full_visitor_id, u.first_channel
)
SELECT first_channel,
       COUNT(*) AS users,
       SUM(valid_orders > 0) AS buyers,
       ROUND(100 * SUM(valid_orders > 0) / COUNT(*), 2) AS buyer_pct,
       SUM(valid_orders) AS orders,
       ROUND(SUM(revenue), 2) AS revenue,
       ROUND(SUM(revenue) / COUNT(*), 2) AS revenue_per_user,
       ROUND(SUM(revenue) / NULLIF(SUM(valid_orders), 0), 2) AS aov
FROM user_rev
GROUP BY first_channel
ORDER BY revenue DESC;

-- revenue per acquired user in the first 30 days after first visit
WITH user_rev AS (
	SELECT u.full_visitor_id, u. first_channel,
		   COUNT(CASE WHEN o.is_valid_order = 1 THEN 1 END) AS valid_orders,
           COALESCE(SUM(CASE WHEN o.is_valid_order = 1 THEN o.revenue_usd END), 0) AS revenue_all,
           COALESCE(SUM(CASE WHEN o.is_valid_order = 1 and o.is_large_order_outlier = 0
							 THEN o.revenue_usd END), 0) AS revenue_no_outliers
                             
	FROM users AS u
    LEFT JOIN orders AS o
	  ON o.full_visitor_id = u.full_visitor_id
	 AND o.order_date BETWEEN u.first_session_date AND DATE_ADD(u.first_session_date, INTERVAL 30 DAY)
   WHERE u.in_cohort_analysis = 1
     AND u.first_session_date <= '2017-07-02'
	GROUP BY u.full_visitor_id, u.first_channel
)
SELECT first_channel,
	   COUNT(*) AS users,
       ROUND(100 * SUM(valid_orders > 0) / COUNT(*), 2) AS buyer_pct,
       ROUND(SUM(revenue_all) / COUNT(*), 2) AS revenue_per_user_30d,
       ROUND(SUM(revenue_no_outliers) / COUNT(*), 2) AS revenue_per_user_30d_no_outliers
FROM user_rev
GROUP BY first_channel
ORDER BY revenue_per_user_30d DESC;

-- repeat purchase rate (2 versions)
WITH ranked AS (
	SELECT full_visitor_id, order_date,
		   ROW_NUMBER() OVER (PARTITION BY full_visitor_id ORDER BY order_ts, transaction_id) AS rn
	FROM orders
    WHERE is_valid_order = 1
),
buyers AS (
	SELECT full_visitor_id,
		   MIN(CASE WHEN rn = 1 THEN order_date END) AS first_order_date,
           MIN(CASE WHEN rn = 2 THEN order_date END) AS second_order_date,
           COUNT(*) AS n_orders
	FROM ranked
    GROUP BY full_visitor_id
)

-- version a : over the whole period
SELECT 'whole period' AS version, COUNT(*) AS buyers,
		SUM(n_orders > 1) AS repeat_buyers,
        ROUND(100 * SUM(n_orders > 1) / COUNT(*), 2) AS repeat_rate_pct
FROM buyers
UNION ALL

-- version b: second order within 30 days
SELECT 'within 30 days', COUNT(*),
		SUM(second_order_date IS NOT NULL AND second_order_date <= DATE_ADD(first_order_date, INTERVAL 30 DAY)),
        ROUND(100 * SUM(second_order_date IS NOT NULL AND second_order_date <= DATE_ADD(first_order_date, INTERVAL 30 DAY)) / COUNT(*), 2)
FROM buyers
WHERE first_order_date <= '2017-07-02';
        
-- revenue concentration (buyers)
WITH buyer_rev AS (
  SELECT full_visitor_id, SUM(revenue_usd) AS revenue
  FROM orders
  WHERE is_valid_order = 1
  GROUP BY full_visitor_id
),
ranked AS (
  SELECT revenue,
         ROW_NUMBER() OVER (ORDER BY revenue DESC) AS rk,
         COUNT(*) OVER () AS n,
         SUM(revenue) OVER () AS total
  FROM buyer_rev
)
SELECT MAX(n) AS buyers,
       ROUND(100 * SUM(CASE WHEN rk <= 10 THEN revenue END) / MAX(total), 1) AS top_10_buyers_pct,
       ROUND(100 * SUM(CASE WHEN rk <= CEIL(0.01 * n) THEN revenue END) / MAX(total), 1) AS top_1pct_buyers_pct,
       ROUND(100 * SUM(CASE WHEN rk <= CEIL(0.10 * n) THEN revenue END) / MAX(total), 1) AS top_10pct_buyers_pct
FROM ranked;