-- =====================================================================
--  Проба на сите 9 погледи: по едно реално прашање од апликацијата, со LIMIT.
--  psql -U postgres -h localhost -d tech_shop_test -f 02_views/test_views.sql > 02_views/test_views_output.txt
-- =====================================================================
\pset pager off
\timing on

\echo '== 1. v_category_tree — мени на категории'
SELECT category_id, category_name, depth, path, own_active_products, subtree_active_products
FROM v_category_tree ORDER BY path LIMIT 10;

\echo '== 2. v_product_catalog — најоценети производи со барем 20 рецензии'
SELECT product_id, product_name, category_name, final_price, units_in_stock, avg_rating, review_count
FROM v_product_catalog WHERE review_count >= 20 ORDER BY avg_rating DESC, review_count DESC LIMIT 5;

\echo '== 3. v_warehouse_stock — што треба да се нарача во Скопје 1'
SELECT warehouse_name, product_name, in_stock, reserved, sold_last_90_days, avg_monthly_sales, stock_status
FROM v_warehouse_stock WHERE warehouse_id = 1 AND stock_status <> 'доволно'
ORDER BY sold_last_90_days DESC LIMIT 5;

\echo '== 4. v_order_details — последните 3 нарачки на рати'
SELECT order_id, date_ordered::date, order_status, customer_name, method_payment, amount, item_lines, units,
       shipping_status, installments_total, installments_paid, amount_outstanding
FROM v_order_details WHERE method_payment = 'installments' ORDER BY order_id DESC LIMIT 3;

\echo '== 5. v_monthly_sales_by_category — ноември 2025'
SELECT month, main_category, orders, units, revenue, share_of_month_pct, yoy_growth_pct
FROM v_monthly_sales_by_category WHERE month = '2025-11-01' ORDER BY revenue DESC;

\echo '== 6. v_overdue_installments — доцнење по групи'
SELECT overdue_bucket, count(*) AS installments, sum(amount) AS amount, count(DISTINCT customer_id) AS customers
FROM v_overdue_installments GROUP BY overdue_bucket ORDER BY overdue_bucket;

\echo '== 7. v_customer_overview — сегменти на купувачи'
SELECT segment, count(*) AS customers, round(avg(total_spent)) AS avg_spent, round(avg(orders_count), 1) AS avg_orders
FROM v_customer_overview GROUP BY segment ORDER BY customers DESC;

\echo '== 8. v_return_requests — отворени барања'
SELECT return_id, requested_on, status, reason, product_name, refund_amount, serial_codes, days_after_delivery
FROM v_return_requests WHERE status IN ('requested', 'approved') ORDER BY requested_on LIMIT 5;

\echo '== 9. v_support_workload — топ 5 вработени по решени пријави'
SELECT employee_name, tickets_total, tickets_open, tickets_solved, order_related_pct,
       avg_hours_to_resolve, median_hours_to_resolve
FROM v_support_workload ORDER BY tickets_solved DESC LIMIT 5;
