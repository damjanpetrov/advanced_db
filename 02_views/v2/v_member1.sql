-- =====================================================================
-- Фаза 2Б — Погледи, верзија 2 (поедноставени) — Член 1: каталог и магацин
-- Без UNION ALL, CASE, coalesce и прозорски функции.
-- =====================================================================

-- 1. Листа на производи со категорија (каталог во продавницата)
DROP VIEW IF EXISTS v_product_list;
CREATE VIEW v_product_list AS
SELECT p.product_id,
       p.name          AS product_name,
       p.manufacturer,
       p.price,
       c.name          AS category_name,
       pc.name         AS parent_category_name,
       p.created_at::date AS available_since
FROM product p
JOIN category c       ON c.category_id = p.category_id
LEFT JOIN category pc ON pc.category_id = c.parent_category_id
WHERE p.is_active;

-- 2. Акции со цена по попуст
DROP VIEW IF EXISTS v_promotion_prices;
CREATE VIEW v_promotion_prices AS
SELECT pr.promotion_id,
       p.product_id,
       p.name        AS product_name,
       p.price       AS regular_price,
       pr.percent,
       round(p.price * (1 - pr.percent / 100), 2) AS discounted_price,
       pr.start_date,
       pr.end_date,
       current_date BETWEEN pr.start_date AND pr.end_date AS active_now
FROM promotion pr
JOIN product p ON p.product_id = pr.product_id;

-- 3. Залиха по магацин и производ
DROP VIEW IF EXISTS v_stock_by_warehouse;
CREATE VIEW v_stock_by_warehouse AS
SELECT w.warehouse_id,
       w.name      AS warehouse_name,
       w.city,
       p.product_id,
       p.name      AS product_name,
       count(*)    AS units_in_stock
FROM serial_number s
JOIN warehouse w ON w.warehouse_id = s.warehouse_id
JOIN product p   ON p.product_id = s.product_id
WHERE s.status = 'in_stock'
GROUP BY w.warehouse_id, w.name, w.city, p.product_id, p.name;
