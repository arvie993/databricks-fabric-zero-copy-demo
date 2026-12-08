-- Optional, insert-only expansion for the synthetic demo source tables.
-- Replace both catalog/schema placeholders with the existing demo catalog and schema.
-- Expected starting counts: 8 customers, 16 sales, and 9 monthly churn snapshots.
-- Expected final counts: 1,000 customers, 10,000 sales, and 36 monthly churn snapshots.
-- This script only inserts missing keys; it never updates or deletes existing rows.
USE CATALOG `replace_with_demo_catalog`;
USE SCHEMA `replace_with_demo_schema`;

-- Preflight: inspect current counts and reserved-key collisions before running the MERGE statements.
SELECT 'customers' AS table_name, COUNT(*) AS row_count FROM customers
UNION ALL
SELECT 'sales', COUNT(*) FROM sales
UNION ALL
SELECT 'churn_metrics', COUNT(*) FROM churn_metrics;

SELECT COUNT(*) AS customer_id_collisions
FROM customers
WHERE customer_id BETWEEN 1001 AND 1992;

SELECT COUNT(*) AS sale_id_collisions
FROM sales
WHERE sale_id BETWEEN 1001 AND 10984;

SELECT COUNT(*) AS churn_snapshot_collisions
FROM churn_metrics
WHERE month BETWEEN DATE '2025-12-01' AND DATE '2026-08-01';

-- Add 992 synthetic dimension rows. Any optional customer_name column is left NULL.
MERGE INTO customers AS target
USING (
    SELECT
        CAST(id AS INT) AS customer_id,
        CASE pmod(id, 3)
            WHEN 0 THEN 'SMB'
            WHEN 1 THEN 'MidMarket'
            ELSE 'Enterprise'
        END AS segment,
        CASE pmod(id, 4)
            WHEN 0 THEN 'North'
            WHEN 1 THEN 'South'
            WHEN 2 THEN 'East'
            ELSE 'West'
        END AS region
    FROM range(1001, 1993)
) AS source
ON target.customer_id = source.customer_id
WHEN NOT MATCHED THEN INSERT (customer_id, segment, region)
VALUES (source.customer_id, source.segment, source.region);

-- Add 9,984 deterministic transactions linked to the new customers.
MERGE INTO sales AS target
USING (
    SELECT
        CAST(id AS INT) AS sale_id,
        date_add(DATE '2025-12-01', CAST(pmod(id, 365) AS INT)) AS sale_date,
        CAST(1001 + pmod(id - 1001, 992) AS INT) AS customer_id,
        CASE pmod(id, 3)
            WHEN 0 THEN 'Analytics'
            WHEN 1 THEN 'Platform'
            ELSE 'Support'
        END AS product,
        CAST(1 + pmod(id, 5) AS INT) AS quantity,
        CAST(500 + pmod(id, 20) * 75 AS DECIMAL(12, 2)) AS revenue
    FROM range(1001, 10985)
) AS source
ON target.sale_id = source.sale_id
WHEN NOT MATCHED THEN INSERT (sale_id, sale_date, customer_id, product, quantity, revenue)
VALUES (source.sale_id, source.sale_date, source.customer_id, source.product, source.quantity, source.revenue);

-- Add 27 snapshots for the nine months before the existing September-November 2026 snapshots.
MERGE INTO churn_metrics AS target
USING (
    SELECT
        calendar.month,
        segments.segment,
        CAST(80 + month_index * 4 + segments.segment_offset * 15 AS INT) AS active_customers,
        CAST(3 + pmod(month_index + segments.segment_offset, 5) AS INT) AS churned_customers
    FROM (
        SELECT
            month,
            CAST(months_between(month, DATE '2025-12-01') AS INT) AS month_index
        FROM (
            SELECT explode(sequence(DATE '2025-12-01', DATE '2026-08-01', INTERVAL 1 MONTH)) AS month
        ) AS calendar_months
    ) AS calendar
    CROSS JOIN VALUES
        ('SMB', 0),
        ('MidMarket', 1),
        ('Enterprise', 2)
    AS segments(segment, segment_offset)
) AS source
ON target.month = source.month AND target.segment = source.segment
WHEN NOT MATCHED THEN INSERT (month, segment, active_customers, churned_customers)
VALUES (source.month, source.segment, source.active_customers, source.churned_customers);

-- Postflight: confirm the final counts before refreshing the Fabric semantic model.
SELECT 'customers' AS table_name, COUNT(*) AS row_count FROM customers
UNION ALL
SELECT 'sales', COUNT(*) FROM sales
UNION ALL
SELECT 'churn_metrics', COUNT(*) FROM churn_metrics;
