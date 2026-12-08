-- Run on the Fabric mirrored catalog's SQL analytics endpoint, not in Databricks.
SELECT 'customers' AS table_name, COUNT_BIG(*) AS row_count FROM zero_copy_demo.customers
UNION ALL
SELECT 'sales', COUNT_BIG(*) FROM zero_copy_demo.sales
UNION ALL
SELECT 'churn_metrics', COUNT_BIG(*) FROM zero_copy_demo.churn_metrics;

SELECT SUM(revenue) AS total_revenue, COUNT_BIG(*) AS transactions, SUM(quantity) AS total_units
FROM zero_copy_demo.sales;

SELECT customer.segment, SUM(sale.revenue) AS total_revenue
FROM zero_copy_demo.sales AS sale
JOIN zero_copy_demo.customers AS customer ON sale.customer_id = customer.customer_id
GROUP BY customer.segment
ORDER BY total_revenue DESC;

SELECT month_start, segment,
       CAST(100.0 * churned_customers / NULLIF(active_customers + churned_customers, 0)
            AS DECIMAL(6, 2)) AS churn_percent
FROM zero_copy_demo.churn_metrics
ORDER BY month_start, segment;
