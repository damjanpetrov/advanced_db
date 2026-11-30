-- =====================================================================
-- Фаза 2Б — Погледи, верзија 2 (поедноставени) — Член 3: купувачи и постпродажба
-- Без UNION ALL, CASE, coalesce и прозорски функции.
-- =====================================================================

-- 7. Адреси на купувачите (избор на адреса при плаќање)
DROP VIEW IF EXISTS v_customer_addresses;
CREATE VIEW v_customer_addresses AS
SELECT cu.customer_id,
       cu.name || ' ' || cu.surname AS customer_name,
       cu.email,
       cu.phone,
       a.address_id,
       a.street,
       a.number,
       a.city,
       a.country
FROM customer cu
JOIN address_customer ac ON ac.customer_id = cu.customer_id
JOIN address a           ON a.address_id = ac.address_id;

-- 8. Рецензии на производи (страница на производ)
DROP VIEW IF EXISTS v_product_reviews;
CREATE VIEW v_product_reviews AS
SELECT r.review_id,
       p.product_id,
       p.name                       AS product_name,
       r.rating,
       r.comment,
       r.date::date                 AS review_date,
       cu.name || ' ' || cu.surname AS customer_name
FROM review r
JOIN order_item oi ON oi.order_item_id = r.order_item_id
JOIN product p     ON p.product_id = oi.product_id
JOIN orders o      ON o.order_id = oi.order_id
JOIN customer cu   ON cu.customer_id = o.customer_id;

-- 9. Отворени пријави до корисничката поддршка
DROP VIEW IF EXISTS v_open_support_tickets;
CREATE VIEW v_open_support_tickets AS
SELECT t.report_id,
       t.date                       AS reported_at,
       current_date - t.date::date  AS days_open,
       t.complaint,
       t.order_id,
       cu.customer_id,
       cu.name || ' ' || cu.surname AS customer_name,
       cu.email,
       cu.phone,
       e.name || ' ' || e.surname   AS assigned_employee
FROM customer_support_report t
JOIN customer cu      ON cu.customer_id = t.customer_id
LEFT JOIN employee e  ON e.employee_id = t.employee_id
WHERE NOT t.issue_solved;
