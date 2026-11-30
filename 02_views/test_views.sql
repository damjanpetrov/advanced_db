-- Тест на погледите: по едно реално прашање за секој поглед.
-- Се пушта: psql -U postgres -h localhost -d tech_shop -f 02_views/test_views.sql
\pset pager off
\timing on

\echo '== 1. v_category_tree: целото дрво'
SELECT category_id, category_name, depth, path, root_category, active_products
FROM v_category_tree ORDER BY path LIMIT 8;

\echo '== 2. v_product_catalog: Gaming лаптопи по цена'
SELECT product_id, product_name, parent_category_name, regular_price, promo_percent, promo_price
FROM v_product_catalog WHERE category_name = 'Gaming лаптопи' ORDER BY regular_price LIMIT 5;

\echo '== 3. v_warehouse_stock: најголема вредност на залиха во магацин 1'
SELECT warehouse_name, product_name, units_in_stock, unit_price, stock_value
FROM v_warehouse_stock WHERE warehouse_id = 1 ORDER BY stock_value DESC LIMIT 5;

\echo '== 4. v_order_details: една нарачка на рати'
SELECT order_id, date_ordered::date, order_status, customer_name, delivery_address, amount,
       item_lines, units, shipping_status, installments_total, installments_unpaid, amount_outstanding
FROM v_order_details
WHERE order_id = (SELECT max(order_id) FROM installments);

\echo '== 5. v_order_items: ставки на една нарачка'
SELECT order_id, product_name, category_name, quantity, unit_price, line_total
FROM v_order_items
WHERE order_id = (SELECT max(order_id) FROM order_item WHERE quantity > 1);

\echo '== 6. v_overdue_installments: најстари доспеани рати'
SELECT installment_id, order_id, installment_no, bank, amount, due_date, days_overdue, customer_name
FROM v_overdue_installments ORDER BY due_date LIMIT 5;

\echo '== 7. v_customer_overview: еден купувач'
SELECT customer_id, customer_name, city, country, orders_count, total_spent, returns_count, support_tickets
FROM v_customer_overview WHERE customer_id = 42;

\echo '== 8. v_return_requests: отворени барања'
SELECT return_id, requested_on, status, product_name, refund_amount, customer_name, days_after_delivery, handled_by
FROM v_return_requests WHERE status IN ('requested', 'approved') ORDER BY requested_on LIMIT 5;

\echo '== 9. v_employee_permissions: дозволи на еден вработен'
SELECT employee_name, role, permission
FROM v_employee_permissions
WHERE employee_id = (SELECT min(employee_id) FROM employee_role WHERE role_id = 1)
ORDER BY role, permission;
