-- =====================================================================
--  Погледи — Член 1: Каталог и магацин
--    1. v_category_tree     — дрво на категории со патека и број на производи
--    2. v_product_catalog   — картичка на производ: категорија, цена, акција, залиха, оценки, атрибути
--    3. v_warehouse_stock   — залиха по магацин и производ со предлог за нарачување
--  Се пушта: psql -U postgres -h localhost -d tech_shop -v ON_ERROR_STOP=1 -f 02_views/v_member1.sql
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. v_category_tree
--    Намена: мени и „breadcrumb“ на веб-продавницата, админ-преглед на каталогот.
--    Рекурзивен CTE ја гради хиерархијата (длабочина + целосна патека);
--    бројот на активни производи (корелирани подпрашања) е за самата категорија и за целото поддрво.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_category_tree;
CREATE VIEW v_category_tree AS
WITH RECURSIVE tree AS (
    SELECT c.category_id, c.parent_category_id, c.name, 0 AS depth, c.name::text AS path, c.category_id AS root_id
    FROM category c WHERE c.parent_category_id IS NULL
    UNION ALL
    SELECT c.category_id, c.parent_category_id, c.name, t.depth + 1, t.path || ' > ' || c.name, t.root_id
    FROM category c JOIN tree t ON t.category_id = c.parent_category_id
)
SELECT t.category_id, t.parent_category_id, t.name AS category_name, t.depth, t.path,
       r.name AS root_category,
       (SELECT count(*) FROM product p
        WHERE p.category_id = t.category_id AND p.is_active)            AS own_active_products,
       (SELECT count(*) FROM tree t2 JOIN product p ON p.category_id = t2.category_id
        WHERE p.is_active AND (t2.path = t.path OR t2.path LIKE t.path || ' > %')) AS subtree_active_products
FROM tree t
JOIN category r ON r.category_id = t.root_id;

COMMENT ON VIEW v_category_tree IS 'Хиерархија на категории (длабочина, патека) со број на активни производи во категоријата и поддрвото.';

-- ---------------------------------------------------------------------
-- 2. v_product_catalog
--    Намена: страница на производ / листа на производи во продавницата.
--    Тековната цена и активната акција (на денешниот датум) даваат конечна цена;
--    залихата е бројот на уреди „in_stock“; оценката е од рецензиите на купени ставки;
--    атрибутите се споени во еден текст. Кога нема акција/залиха/рецензии, LEFT JOIN дава NULL,
--    па со CASE WHEN … IS NULL се прикажува редовната цена или 0.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_product_catalog;
CREATE VIEW v_product_catalog AS
SELECT p.product_id, p.name AS product_name, p.manufacturer,
       c.name AS category_name, pc.name AS parent_category_name,
       p.price AS regular_price,
       pr.percent AS promo_percent,
       CASE WHEN pr.percent IS NULL THEN p.price
            ELSE round(p.price * (1 - pr.percent / 100), 2) END            AS final_price,
       CASE WHEN st.units_in_stock IS NULL THEN 0 ELSE st.units_in_stock END AS units_in_stock,
       st.units_in_stock IS NOT NULL                                       AS in_stock,
       rv.avg_rating,
       CASE WHEN rv.review_count IS NULL THEN 0 ELSE rv.review_count END   AS review_count,
       at.attributes,
       p.created_at::date AS available_since
FROM product p
JOIN category c        ON c.category_id = p.category_id
LEFT JOIN category pc  ON pc.category_id = c.parent_category_id
LEFT JOIN promotion pr ON pr.product_id = p.product_id AND current_date BETWEEN pr.start_date AND pr.end_date
LEFT JOIN (SELECT product_id, count(*) AS units_in_stock
           FROM serial_number WHERE status = 'in_stock'
           GROUP BY product_id) st ON st.product_id = p.product_id
LEFT JOIN (SELECT oi.product_id, round(avg(r.rating), 2) AS avg_rating, count(*) AS review_count
           FROM review r JOIN order_item oi ON oi.order_item_id = r.order_item_id
           GROUP BY oi.product_id) rv ON rv.product_id = p.product_id
LEFT JOIN (SELECT product_id, string_agg(name || ': ' || value, '; ' ORDER BY name) AS attributes
           FROM product_attribute GROUP BY product_id) at ON at.product_id = p.product_id
WHERE p.is_active;

COMMENT ON VIEW v_product_catalog IS 'Активни производи со категорија, редовна и конечна цена (акција денес), залиха, просечна оценка и атрибути.';

-- ---------------------------------------------------------------------
-- 3. v_warehouse_stock
--    Намена: табла за магационерите и набавката.
--    За секој магацин и производ: парчиња по статус, вредност на залихата по
--    најниската набавна цена, продажба во последните 90 дена (од тој магацин)
--    и предлог „нарачај“ кога залихата е под продажбата за 30 дена.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_warehouse_stock;
CREATE VIEW v_warehouse_stock AS
SELECT w.warehouse_id,
       w.name                                                   AS warehouse_name,
       w.city,
       p.product_id,
       p.name                                                   AS product_name,
       s.in_stock,
       s.reserved,
       s.defective,
       s.sold_last_90_days,
       round(s.sold_last_90_days / 3.0, 1)                      AS avg_monthly_sales,
       ps.min_purchase_price,
       round(s.in_stock * ps.min_purchase_price, 2)             AS stock_value,
       CASE WHEN s.in_stock = 0 AND s.sold_last_90_days > 0 THEN 'нема залиха'
            WHEN s.in_stock < s.sold_last_90_days / 3.0         THEN 'нарачај'
            ELSE 'доволно' END                                  AS stock_status
FROM (SELECT sn.warehouse_id, sn.product_id,
             count(*) FILTER (WHERE sn.status = 'in_stock')  AS in_stock,
             count(*) FILTER (WHERE sn.status = 'reserved')  AS reserved,
             count(*) FILTER (WHERE sn.status = 'defective') AS defective,
             count(*) FILTER (WHERE sn.status = 'sold'
                                AND o.date_ordered >= current_date - 90) AS sold_last_90_days
      FROM serial_number sn
      LEFT JOIN order_item oi ON oi.order_item_id = sn.order_item_id
      LEFT JOIN orders o      ON o.order_id = oi.order_id
      WHERE sn.status IN ('in_stock', 'reserved', 'defective')
         OR o.date_ordered >= current_date - 90
      GROUP BY sn.warehouse_id, sn.product_id) s
JOIN warehouse w ON w.warehouse_id = s.warehouse_id
JOIN product p   ON p.product_id = s.product_id
LEFT JOIN (SELECT product_id, min(purchase_price) AS min_purchase_price
           FROM product_supplier GROUP BY product_id) ps ON ps.product_id = p.product_id;

COMMENT ON VIEW v_warehouse_stock IS 'Залиха по магацин и производ (по статус), вредност на залихата, продажба во последните 90 дена и предлог за нарачување.';

-- Примери за користење:
-- SELECT * FROM v_category_tree ORDER BY path;
-- SELECT * FROM v_product_catalog WHERE category_name = 'Gaming лаптопи' ORDER BY final_price;
-- SELECT * FROM v_product_catalog WHERE product_id = 42;
-- SELECT * FROM v_warehouse_stock WHERE warehouse_id = 1 AND stock_status <> 'доволно';
