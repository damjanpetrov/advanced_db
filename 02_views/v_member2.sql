-- =====================================================================
--  Погледи — Член 2: Нарачки и плаќање
--    1. v_order_details         — сè за една нарачка: купувач, адреса, пратка, ставки, рати (посложен)
--    2. v_order_items           — ставки на нарачка (сметка)
--    3. v_overdue_installments  — доспеани неплатени рати
--  Операции: SELECT, JOIN, LEFT JOIN, WHERE, GROUP BY со SUM/COUNT,
--  подпрашање во FROM, IS NULL, ||, аритметика.
--  Се пушта: psql -U postgres -h localhost -d tech_shop -v ON_ERROR_STOP=1 -f 02_views/v_member2.sql
-- =====================================================================

DROP VIEW IF EXISTS v_monthly_sales_by_category;   -- стар поглед, заменет со v_order_items

-- ---------------------------------------------------------------------
-- 1. v_order_details
--    Намена: екран „Детали за нарачка“ и „Мои нарачки“.
--    Три подпрашања во FROM: ставки по нарачка, сите рати и неплатените рати.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_order_details;
CREATE VIEW v_order_details AS
SELECT o.order_id,
       o.date_ordered,
       o.status                      AS order_status,
       o.customer_id,
       cu.name || ' ' || cu.surname  AS customer_name,
       cu.email                      AS customer_email,
       a.street || ' ' || a.number || ', ' || a.city || ', ' || a.country AS delivery_address,
       o.method_payment,
       o.date_paid,
       o.amount,
       it.item_lines,
       it.units,
       sh.status                     AS shipping_status,
       sh.carrier,
       sh.tracking_number,
       sh.date                       AS shipped_date,
       sh.delivered_date,
       inst.installments_total,
       unpaid.installments_unpaid,
       unpaid.amount_outstanding
FROM orders o
         JOIN customer cu ON cu.customer_id = o.customer_id
         JOIN address a ON a.address_id = o.address_id
         LEFT JOIN shipping sh ON sh.shipping_id = o.shipping_id
         JOIN (SELECT oi.order_id,
                      count(*)         AS item_lines,
                      sum(oi.quantity) AS units
               FROM order_item oi
               GROUP BY oi.order_id) it ON it.order_id = o.order_id
         LEFT JOIN (SELECT i.order_id,
                           count(*) AS installments_total
                    FROM installments i
                    GROUP BY i.order_id) inst ON inst.order_id = o.order_id
         LEFT JOIN (SELECT i.order_id,
                           count(*)      AS installments_unpaid,
                           sum(i.amount) AS amount_outstanding
                    FROM installments i
                    WHERE i.paid_at IS NULL
                    GROUP BY i.order_id) unpaid ON unpaid.order_id = o.order_id;

-- ---------------------------------------------------------------------
-- 2. v_order_items
--    Намена: ставките на нарачката, т.е. сметката.
--    unit_price е цената во моментот на купување.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_order_items;
CREATE VIEW v_order_items AS
SELECT oi.order_item_id,
       oi.order_id,
       o.date_ordered,
       p.product_id,
       p.name                      AS product_name,
       c.name                      AS category_name,
       oi.quantity,
       oi.unit_price,
       oi.quantity * oi.unit_price AS line_total,
       oi.status
FROM order_item oi
         JOIN orders o ON o.order_id = oi.order_id
         JOIN product p ON p.product_id = oi.product_id
         JOIN category c ON c.category_id = p.category_id;

-- ---------------------------------------------------------------------
-- 3. v_overdue_installments
--    Намена: листа за финансии — рати што не се платени, а рокот поминал.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_overdue_installments;
CREATE VIEW v_overdue_installments AS
SELECT i.installment_id,
       i.order_id,
       i.installment_no,
       i.bank,
       i.amount,
       i.due_date,
       current_date - i.due_date     AS days_overdue,
       cu.customer_id,
       cu.name || ' ' || cu.surname  AS customer_name,
       cu.email,
       cu.phone
FROM installments i
         JOIN orders o ON o.order_id = i.order_id
         JOIN customer cu ON cu.customer_id = o.customer_id
WHERE i.paid_at IS NULL
  AND i.due_date < current_date;
