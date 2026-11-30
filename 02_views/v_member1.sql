-- =====================================================================
--  Погледи — Член 1: Каталог и магацин
--    1. v_category_tree    — дрво на категории со патека и број на производи (посложен)
--    2. v_product_catalog  — производи со категорија, главна категорија и акција
--    3. v_warehouse_stock  — залиха по магацин и производ
--  Операции: SELECT, JOIN, LEFT JOIN, WHERE, GROUP BY со SUM/COUNT,
--  подпрашање во FROM, WITH RECURSIVE + UNION ALL, ||, аритметика.
--  Се пушта: psql -U postgres -h localhost -d tech_shop -v ON_ERROR_STOP=1 -f 02_views/v_member1.sql
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. v_category_tree
--    Намена: мени и „breadcrumb“ во продавницата.
--    Рекурзивниот CTE ја гради хиерархијата (длабочина, патека, главна категорија);
--    подпрашањето во FROM го брои бројот на активни производи по категорија.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_category_tree;
CREATE VIEW v_category_tree AS
WITH RECURSIVE tree AS (SELECT c.category_id,
                               c.parent_category_id,
                               c.name,
                               0             AS depth,
                               c.name::text  AS path,
                               c.category_id AS root_id
                        FROM category c
                        WHERE c.parent_category_id IS NULL

                        UNION ALL

                        SELECT c.category_id,
                               c.parent_category_id,
                               c.name,
                               t.depth + 1               AS depth,
                               t.path || ' > ' || c.name AS path,
                               t.root_id
                        FROM category c
                                 JOIN tree t ON t.category_id = c.parent_category_id)
SELECT t.category_id,
       t.parent_category_id,
       t.name         AS category_name,
       t.depth,
       t.path,
       t.root_id      AS root_category_id,
       r.name         AS root_category,
       pc.active_products
FROM tree t
         JOIN category r ON r.category_id = t.root_id
         LEFT JOIN (SELECT p.category_id,
                           count(*) AS active_products
                    FROM product p
                    WHERE p.is_active = TRUE
                    GROUP BY p.category_id) pc ON pc.category_id = t.category_id;

-- ---------------------------------------------------------------------
-- 2. v_product_catalog
--    Намена: листа на производи во продавницата.
--    Акцијата се зема само ако важи денес (дополнителни услови во ON).
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_product_catalog;
CREATE VIEW v_product_catalog AS
SELECT p.product_id,
       p.name                                 AS product_name,
       p.manufacturer,
       c.name                                 AS category_name,
       parent.name                            AS parent_category_name,
       p.price                                AS regular_price,
       pr.percent                             AS promo_percent,
       p.price - p.price * pr.percent / 100   AS promo_price,
       p.created_at::date                     AS available_since
FROM product p
         JOIN category c ON c.category_id = p.category_id
         LEFT JOIN category parent ON parent.category_id = c.parent_category_id
         LEFT JOIN promotion pr
                   ON pr.product_id = p.product_id
                       AND pr.start_date <= current_date
                       AND pr.end_date >= current_date
WHERE p.is_active = TRUE;

-- ---------------------------------------------------------------------
-- 3. v_warehouse_stock
--    Намена: колку парчиња има на залиха во секој магацин и колку вредат.
--    Подпрашањето ги групира сериските броеви со статус in_stock.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_warehouse_stock;
CREATE VIEW v_warehouse_stock AS
SELECT agg.warehouse_id,
       w.name                       AS warehouse_name,
       w.city,
       agg.product_id,
       p.name                       AS product_name,
       agg.units_in_stock,
       p.price                      AS unit_price,
       agg.units_in_stock * p.price AS stock_value
FROM (SELECT s.warehouse_id,
             s.product_id,
             count(*) AS units_in_stock
      FROM serial_number s
      WHERE s.status = 'in_stock'
      GROUP BY s.warehouse_id, s.product_id) agg
         JOIN warehouse w ON w.warehouse_id = agg.warehouse_id
         JOIN product p ON p.product_id = agg.product_id;
