-- Тест на поедноставените погледи (верзија 2): по едно реално прашање за секој поглед.
\pset pager off
\echo '== 1. v_product_list: SSD дискови по цена'
SELECT product_id, product_name, manufacturer, price, category_name, parent_category_name
FROM v_product_list WHERE category_name = 'SSD дискови' ORDER BY price LIMIT 5;
\echo '== 2. v_promotion_prices: најнови акции'
SELECT product_name, regular_price, percent, discounted_price, start_date, end_date, active_now
FROM v_promotion_prices ORDER BY start_date DESC, percent DESC LIMIT 5;
\echo '== 3. v_stock_by_warehouse: најмала залиха во магацин 1'
SELECT warehouse_name, product_name, units_in_stock
FROM v_stock_by_warehouse WHERE warehouse_id = 1 ORDER BY units_in_stock, product_name LIMIT 5;
\echo '== 4. v_order_summary: последни нарачки'
SELECT order_id, date_ordered::date, status, amount, method_payment, customer_name, city, shipping_status, carrier
FROM v_order_summary ORDER BY order_id DESC LIMIT 5;
\echo '== 5. v_order_lines: ставки на една нарачка'
SELECT order_id, product_name, quantity, unit_price, line_total
FROM v_order_lines WHERE order_id = (SELECT max(order_id) FROM v_order_lines WHERE quantity > 1);
\echo '== 6. v_daily_sales: најдобри денови'
SELECT day, orders, revenue, avg_order_value, customers FROM v_daily_sales ORDER BY revenue DESC LIMIT 5;
\echo '== 7. v_customer_addresses: купувачи со повеќе адреси'
SELECT customer_id, customer_name, street, number, city, country
FROM v_customer_addresses
WHERE customer_id IN (SELECT customer_id FROM address_customer GROUP BY customer_id HAVING count(*) > 1)
ORDER BY customer_id, address_id LIMIT 6;
\echo '== 8. v_product_reviews: просечна оценка по производ (топ 5, мин. 20 рецензии)'
SELECT product_name, round(avg(rating), 2) AS avg_rating, count(*) AS reviews
FROM v_product_reviews GROUP BY product_id, product_name HAVING count(*) >= 20
ORDER BY avg_rating DESC LIMIT 5;
\echo '== 9. v_open_support_tickets: најстари отворени пријави'
SELECT report_id, reported_at::date, days_open, customer_name, assigned_employee, left(complaint, 50) AS complaint
FROM v_open_support_tickets ORDER BY reported_at LIMIT 5;
