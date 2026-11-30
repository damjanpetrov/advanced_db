-- =====================================================================
-- Фаза 2Б — Погледи, верзија 2 (поедноставени) — Член 2: нарачки и плаќање
-- Без UNION ALL, CASE, coalesce и прозорски функции.
-- =====================================================================

-- 4. Преглед на нарачка: купувач, адреса, плаќање, пратка
DROP VIEW IF EXISTS v_order_summary;
CREATE VIEW v_order_summary AS
SELECT o.order_id,
       o.date_ordered,
       o.status,
       o.amount,
       o.method_payment,
       o.date_paid,
       cu.customer_id,
       cu.name || ' ' || cu.surname AS customer_name,
       cu.email,
       a.street,
       a.number,
       a.city,
       a.country,
       sh.status          AS shipping_status,
       sh.carrier,
       sh.tracking_number,
       sh.delivered_date
FROM orders o
JOIN customer cu      ON cu.customer_id = o.customer_id
JOIN address a        ON a.address_id = o.address_id
LEFT JOIN shipping sh ON sh.shipping_id = o.shipping_id;

-- 5. Ставки на нарачка (сметка)
DROP VIEW IF EXISTS v_order_lines;
CREATE VIEW v_order_lines AS
SELECT oi.order_item_id,
       oi.order_id,
       p.product_id,
       p.name                      AS product_name,
       c.name                      AS category_name,
       oi.quantity,
       oi.unit_price,
       oi.quantity * oi.unit_price AS line_total,
       oi.status
FROM order_item oi
JOIN product p  ON p.product_id = oi.product_id
JOIN category c ON c.category_id = p.category_id;

-- 6. Дневна продажба (без откажани нарачки)
DROP VIEW IF EXISTS v_daily_sales;
CREATE VIEW v_daily_sales AS
SELECT o.date_ordered::date        AS day,
       count(*)                    AS orders,
       sum(o.amount)               AS revenue,
       round(avg(o.amount), 2)     AS avg_order_value,
       count(DISTINCT o.customer_id) AS customers
FROM orders o
WHERE o.status <> 'cancelled'
GROUP BY o.date_ordered::date;
