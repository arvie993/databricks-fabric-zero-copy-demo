-- Run in a Unity Catalog SQL warehouse. Replace only the catalog name below.
-- Use a dedicated demo catalog. Existing tables are not changed on rerun.
USE CATALOG `replace_with_demo_catalog`;
CREATE SCHEMA IF NOT EXISTS zero_copy_demo;
USE SCHEMA zero_copy_demo;

CREATE TABLE IF NOT EXISTS customers USING DELTA AS
SELECT CAST(customer_id AS BIGINT) AS customer_id, segment, region
FROM VALUES
    (101, 'SMB',        'North'),
    (102, 'Mid-Market', 'West'),
    (103, 'Enterprise', 'East'),
    (104, 'SMB',        'South'),
    (105, 'Mid-Market', 'North'),
    (106, 'Enterprise', 'West'),
    (107, 'SMB',        'East'),
    (108, 'Mid-Market', 'South')
AS seed(customer_id, segment, region);

CREATE TABLE IF NOT EXISTS sales USING DELTA AS
SELECT CAST(sale_id AS BIGINT) AS sale_id,
       CAST(sale_date AS DATE) AS sale_date,
       CAST(customer_id AS BIGINT) AS customer_id,
       product,
       CAST(quantity AS BIGINT) AS quantity,
       CAST(revenue AS DECIMAL(12, 2)) AS revenue
FROM VALUES
    ( 1, '2025-01-04', 101, 'Basic',    2,  800),
    ( 2, '2025-01-08', 102, 'Basic',    3, 1200),
    ( 3, '2025-01-15', 103, 'Advanced', 2, 1500),
    ( 4, '2025-01-23', 104, 'Basic',    1,  500),
    ( 5, '2025-02-02', 105, 'Advanced', 2, 1250),
    ( 6, '2025-02-09', 106, 'Advanced', 1,  950),
    ( 7, '2025-02-13', 107, 'Basic',    3, 1400),
    ( 8, '2025-02-18', 108, 'Advanced', 2, 1600),
    ( 9, '2025-02-24', 101, 'Basic',    2, 1100),
    (10, '2025-03-03', 102, 'Basic',    2,  900),
    (11, '2025-03-06', 103, 'Advanced', 3, 1750),
    (12, '2025-03-11', 104, 'Advanced', 1, 1050),
    (13, '2025-03-16', 105, 'Basic',    4, 2000),
    (14, '2025-03-19', 106, 'Advanced', 1, 1000),
    (15, '2025-03-25', 107, 'Advanced', 2, 1350),
    (16, '2025-03-29', 108, 'Advanced', 2, 1250)
AS seed(sale_id, sale_date, customer_id, product, quantity, revenue);

CREATE TABLE IF NOT EXISTS churn_metrics USING DELTA AS
SELECT CAST(month_start AS DATE) AS month_start,
       segment,
       CAST(active_customers AS BIGINT) AS active_customers,
       CAST(churned_customers AS BIGINT) AS churned_customers
FROM VALUES
    ('2025-01-01', 'SMB',        10, 2),
    ('2025-01-01', 'Mid-Market', 20, 3),
    ('2025-01-01', 'Enterprise', 30, 1),
    ('2025-02-01', 'SMB',        11, 2),
    ('2025-02-01', 'Mid-Market', 21, 3),
    ('2025-02-01', 'Enterprise', 32, 1),
    ('2025-03-01', 'SMB',        14, 3),
    ('2025-03-01', 'Mid-Market', 25, 4),
    ('2025-03-01', 'Enterprise', 39, 1)
AS seed(month_start, segment, active_customers, churned_customers);
