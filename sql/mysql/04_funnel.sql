-- Purpose: one row per visit, with the time of the first view / cart / checkout / purchase
USE funnel_db;

DROP TABLE IF EXISTS funnel_visits;

CREATE TABLE funnel_visits AS
SELECT
  s.session_id,
  s.full_visitor_id,
  s.session_date,
  s.visit_number,
  s.channel_grouping,
  s.device_category,
  s.country,
  s.is_extreme_session,
  s.is_hit_cap_session,
  v.first_view_ts,
  v.first_cart_ts,
  v.first_checkout_ts,
  v.first_purchase_ts
FROM sessions AS s
LEFT JOIN (
  SELECT
    session_id,
    MIN(CASE WHEN event_name = 'product_view' THEN event_ts END) AS first_view_ts,
    MIN(CASE WHEN event_name = 'add_to_cart'  THEN event_ts END) AS first_cart_ts,
    MIN(CASE WHEN event_name = 'checkout'     THEN event_ts END) AS first_checkout_ts,
    MIN(CASE WHEN event_name = 'purchase'     THEN event_ts END) AS first_purchase_ts
  FROM events
  GROUP BY session_id
) AS v ON v.session_id = s.session_id
WHERE s.is_continuation_row = 0;

ALTER TABLE funnel_visits
  ADD PRIMARY KEY (session_id),
  ADD INDEX idx_fv_channel (channel_grouping),
  ADD INDEX idx_fv_device (device_category),
  ADD INDEX idx_fv_date (session_date);
  
-- stage reached
WITH f AS (
	SELECT COUNT(first_view_ts)		AS viewed,
		   COUNT(first_cart_ts)		AS carted,
           COUNT(first_checkout_ts)	AS checked_out,
		   COUNT(first_purchase_ts)	AS purchased
	FROM funnel_visits
)
SELECT 'product_view -> add_to_cart' AS step, viewed AS from_n, carted AS to_n,
		ROUND(100 * carted / viewed, 1) AS conversion_pct,
        ROUND(100 - 100 * carted / viewed, 1) AS dropoff_pct FROM f
UNION ALL
SELECT 'add_to_cart -> checkout', carted, checked_out,
		ROUND(100 * checked_out / carted, 1), ROUND(100 - 100 * checked_out / carted, 1) FROM f
UNION ALL
SELECT 'checkout -> purchase', checked_out, purchased,
		ROUND(100 * purchased / checked_out, 1), ROUND(100 - 100 * purchased / checked_out, 1) FROM f;
    
-- sequence
WITH f AS (
	SELECT
		SUM(first_view_ts IS NOT NULL) AS viewed,
        SUM(first_cart_ts >= first_view_ts) AS carted,
        SUM(first_cart_ts >= first_view_ts 
			AND first_checkout_ts >= first_cart_ts) AS checked_out,
        SUM(first_cart_ts >= first_view_ts 
			AND first_checkout_ts >= first_cart_ts
            AND first_purchase_ts >= first_checkout_ts) AS purchased
	FROM funnel_visits
)
SELECT 'product_view -> add_to_cart' AS step, viewed AS from_n, carted AS to_n,
		ROUND(100 * carted / viewed, 1) AS conversion_pct,
        ROUND(100 - 100 * carted / viewed, 1) AS dropoff_pct FROM f
UNION ALL
SELECT 'add_to_cart -> checkout', carted, checked_out,
		ROUND(100 * checked_out / carted, 1), ROUND(100 - 100 * checked_out / carted, 1) FROM f
UNION ALL
SELECT 'checkout -> purchase', checked_out, purchased,
		ROUND(100 * purchased / checked_out, 1), ROUND(100 - 100 * purchased / checked_out, 1) FROM f;
        
-- overall conversion rate
SELECT
	COUNT(*) AS all_visits,
    COUNT(first_view_ts) AS visits_with_view,
    COUNT(first_purchase_ts) AS visits_with_purchase,
    ROUND(100 * COUNT(first_purchase_ts) / COUNT(*), 2) AS session_to_purchase_pct,
    ROUND(100 * SUM(first_view_ts IS NOT NULL AND first_purchase_ts IS NOT NULL)
		  / COUNT(first_view_ts), 2) AS product_view_based_pct
FROM funnel_visits;

-- classify every purchasing visit by the first place
SELECT
	CASE
		WHEN first_view_ts IS NULL THEN '1 no product view recorded'
        WHEN first_cart_ts IS NULL THEN '2 no add-to-cart recorded'
        WHEN first_cart_ts < first_view_ts THEN '3 first cart before first view'
        WHEN first_checkout_ts IS NULL THEN '4 no checkout recorded'
        WHEN first_checkout_ts < first_cart_ts THEN '5 first checkout before first cart'
        WHEN first_purchase_ts < first_checkout_ts THEN '6 purchase before checkout'
        ELSE '0 full strict sequence'
	END AS pattern,
	COUNT(*) AS purchase_visits,
	ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct
FROM funnel_visits
WHERE first_purchase_ts IS NOT NULL
GROUP BY pattern
ORDER BY pattern;
    
-- channel segments
SELECT
	channel_grouping,
    COUNT(*) AS visits,
    COUNT(first_view_ts)	 AS viewed,
    COUNT(first_cart_ts)	 AS carted,
    COUNT(first_checkout_ts) AS checked_out,
    COUNT(first_purchase_ts) AS purchase,
    ROUND(100 * COUNT(first_purchase_ts) / COUNT(*), 2) AS visit_to_purchase_pct,
    ROUND(100 * COUNT(first_cart_ts) / NULLIF(COUNT(first_view_ts), 0), 1) AS visit_to_cart_pct,
    ROUND(100 * COUNT(first_checkout_ts) / NULLIF(COUNT(first_cart_ts), 0), 1) AS cart_to_checkout_pct,
    ROUND(100 * COUNT(first_purchase_ts) / NULLIF(COUNT(first_checkout_ts), 0), 1) AS checkout_to_purchase_pct
FROM funnel_visits
GROUP BY channel_grouping
ORDER BY visits DESC;

-- device segment
SELECT
	device_category,
    COUNT(*) AS visits,
    COUNT(first_view_ts)	 AS viewed,
    COUNT(first_cart_ts)	 AS carted,
    COUNT(first_checkout_ts) AS checked_out,
    COUNT(first_purchase_ts) AS purchase,
    ROUND(100 * COUNT(first_purchase_ts) / COUNT(*), 2) AS visit_to_purchase_pct,
    ROUND(100 * COUNT(first_cart_ts) / NULLIF(COUNT(first_view_ts), 0), 1) AS visit_to_cart_pct,
    ROUND(100 * COUNT(first_checkout_ts) / NULLIF(COUNT(first_cart_ts), 0), 1) AS cart_to_checkout_pct,
    ROUND(100 * COUNT(first_purchase_ts) / NULLIF(COUNT(first_checkout_ts), 0), 1) AS checkout_to_purchase_pct
FROM funnel_visits
GROUP BY device_category
ORDER BY visits DESC;

-- country
SELECT
	country,
    COUNT(*) AS visits,
    COUNT(first_view_ts)	 AS viewed,
    COUNT(first_cart_ts)	 AS carted,
    COUNT(first_checkout_ts) AS checked_out,
    COUNT(first_purchase_ts) AS purchase,
    ROUND(100 * COUNT(first_purchase_ts) / COUNT(*), 2) AS visit_to_purchase_pct,
    ROUND(100 * COUNT(first_cart_ts) / NULLIF(COUNT(first_view_ts), 0), 1) AS visit_to_cart_pct,
    ROUND(100 * COUNT(first_checkout_ts) / NULLIF(COUNT(first_cart_ts), 0), 1) AS cart_to_checkout_pct,
    ROUND(100 * COUNT(first_purchase_ts) / NULLIF(COUNT(first_checkout_ts), 0), 1) AS checkout_to_purchase_pct
FROM funnel_visits
WHERE country <> '(not set)'
GROUP BY country
ORDER BY visits DESC
LIMIT 10;

-- month trend
SELECT
  DATE_FORMAT(session_date, '%Y-%m') AS month,
  COUNT(*) AS visits,
  COUNT(first_view_ts)     AS viewed,
  COUNT(first_cart_ts)     AS carted,
  COUNT(first_checkout_ts) AS checked_out,
  COUNT(first_purchase_ts) AS purchased,
  ROUND(100 * COUNT(first_purchase_ts) / COUNT(*), 2) AS visit_to_purchase_pct,
  ROUND(100 * COUNT(first_cart_ts)     / NULLIF(COUNT(first_view_ts), 0), 1)     AS view_to_cart_pct,
  ROUND(100 * COUNT(first_checkout_ts) / NULLIF(COUNT(first_cart_ts), 0), 1)     AS cart_to_checkout_pct,
  ROUND(100 * COUNT(first_purchase_ts) / NULLIF(COUNT(first_checkout_ts), 0), 1) AS checkout_to_purchase_pct
FROM funnel_visits
WHERE session_date < '2017-08-01'
GROUP BY month
ORDER BY month;

-- Does the device gap persist within each big channel?
SELECT channel_grouping, device_category,
       COUNT(*) AS visits,
       COUNT(first_purchase_ts) AS purchased,
       ROUND(100 * COUNT(first_purchase_ts) / COUNT(*), 2) AS visit_to_purchase_pct
FROM funnel_visits
WHERE channel_grouping IN ('Organic Search', 'Direct', 'Referral', 'Social')
GROUP BY channel_grouping, device_category
ORDER BY channel_grouping, device_category;

-- US versus everywhere else
SELECT CASE WHEN country = 'United States' THEN 'US' ELSE 'Non-US' END AS region,
       COUNT(*) AS visits,
       COUNT(first_checkout_ts) AS checked_out,
       COUNT(first_purchase_ts) AS purchased,
       ROUND(100 * COUNT(first_purchase_ts) / NULLIF(COUNT(first_checkout_ts), 0), 1) AS checkout_to_purchase_pct
FROM funnel_visits
WHERE country <> '(not set)'
GROUP BY region;

-- Traffic mix by month: did the Oct-Nov surge come from Social or non-US visitors?
SELECT DATE_FORMAT(session_date, '%Y-%m') AS month,
       COUNT(*) AS visits,
       ROUND(100 * SUM(channel_grouping = 'Social')         / COUNT(*), 1) AS social_pct,
       ROUND(100 * SUM(channel_grouping = 'Organic Search') / COUNT(*), 1) AS organic_pct,
       ROUND(100 * SUM(channel_grouping = 'Direct')         / COUNT(*), 1) AS direct_pct,
       ROUND(100 * SUM(channel_grouping = 'Referral')       / COUNT(*), 1) AS referral_pct,
       ROUND(100 * SUM(country = 'United States')           / COUNT(*), 1) AS us_pct
FROM funnel_visits
WHERE session_date < '2017-08-01'
GROUP BY month
ORDER BY month;

-- Channel within US / non-US
SELECT channel_grouping,
       CASE WHEN country = 'United States' THEN 'US' ELSE 'Non-US' END AS region,
       COUNT(*) AS visits,
       COUNT(first_checkout_ts) AS checked_out,
       COUNT(first_purchase_ts) AS purchased,
       ROUND(100 * COUNT(first_purchase_ts) / COUNT(*), 2) AS visit_to_purchase_pct
FROM funnel_visits
WHERE country <> '(not set)'
  AND channel_grouping IN ('Organic Search', 'Direct', 'Referral', 'Social')
GROUP BY channel_grouping, region
ORDER BY channel_grouping, region;

-- Device within US / non-US
SELECT device_category,
       CASE WHEN country = 'United States' THEN 'US' ELSE 'Non-US' END AS region,
       COUNT(*) AS visits,
       COUNT(first_purchase_ts) AS purchased,
       ROUND(100 * COUNT(first_purchase_ts) / COUNT(*), 2) AS visit_to_purchase_pct
FROM funnel_visits
WHERE country <> '(not set)'
GROUP BY device_category, region
ORDER BY device_category, region;