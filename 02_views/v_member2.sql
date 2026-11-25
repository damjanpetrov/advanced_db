-- =====================================================================
--  Погледи — Член 2: Нарачки и плаќање
--    4. v_order_details              — детали за нарачка (купувач, адреса, пратка, ставки, рати)
--    5. v_monthly_sales_by_category  — продажба по месец и главна категорија, со удел во месецот
--    6. v_overdue_installments       — доспеани неплатени рати
--  Се пушта: psql -U postgres -h localhost -d tech_shop -v ON_ERROR_STOP=1 -f 02_views/v_member2.sql
-- =====================================================================

-- ---------------------------------------------------------------------
-- 4. v_order_details
--    Намена: екран „Детали за нарачка“ (администрација и „Мои нарачки“ кај купувачот).
--    Еден ред по нарачка: купувач, адреса за достава, плаќање, пратка,
--    број на ставки/парчиња и состојба на ратите.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_order_details;
CREATE VIEW v_order_details AS
SELECT o.order_id, o.date_ordered, o.status AS order_status, o.customer_id,
       c.name || ' ' || c.surname AS customer_name, c.email AS customer_email,
       CASE WHEN a.number IS NULL THEN a.street ELSE a.street || ' ' || a.number END
           || ', ' || a.city || ', ' || a.country                           AS delivery_address,
       o.method_payment, o.date_paid, o.amount,
       it.item_lines, it.units,
       s.status AS shipping_status, s.carrier, s.tracking_number,
       s.date AS shipped_date, s.delivered_date,
       s.delivered_date - o.date_ordered::date AS delivery_days,
       ins.installments_total, ins.installments_paid, ins.amount_outstanding
FROM orders o
JOIN customer c      ON c.customer_id = o.customer_id
JOIN address a       ON a.address_id = o.address_id
LEFT JOIN shipping s ON s.shipping_id = o.shipping_id
JOIN LATERAL (SELECT count(*) AS item_lines, sum(oi.quantity) AS units
              FROM order_item oi WHERE oi.order_id = o.order_id) it ON true
LEFT JOIN LATERAL (SELECT count(*) AS installments_total,
                          count(t.paid_at) AS installments_paid,
                          sum(CASE WHEN t.paid_at IS NULL THEN t.amount ELSE 0 END) AS amount_outstanding
                   FROM installments t WHERE t.order_id = o.order_id
                   HAVING count(*) > 0) ins ON true;

COMMENT ON VIEW v_order_details IS 'Една нарачка со купувач, адреса за достава, плаќање, пратка, број на ставки/парчиња и состојба на ратите.';

-- ---------------------------------------------------------------------
-- 5. v_monthly_sales_by_category
--    Намена: месечен извештај за продажба (менаџмент, маркетинг).
--    Само неоткажани ставки; приходот е quantity × unit_price (цената при купување).
--    Удел во месецот: JOIN со збирот за месецот (month_total).
--    Раст во однос на истиот месец претходната година: LEFT JOIN на истиот CTE со месец − 1 година.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_monthly_sales_by_category;
CREATE VIEW v_monthly_sales_by_category AS
WITH monthly AS (
    SELECT date_trunc('month', o.date_ordered)::date AS month,
           CASE WHEN pc.category_id IS NULL THEN c.category_id ELSE pc.category_id END AS main_category_id,
           CASE WHEN pc.category_id IS NULL THEN c.name        ELSE pc.name        END AS main_category,
           count(DISTINCT o.order_id) AS orders,
           sum(oi.quantity) AS units,
           sum(oi.quantity * oi.unit_price) AS revenue
    FROM order_item oi
    JOIN orders o         ON o.order_id = oi.order_id
    JOIN product p        ON p.product_id = oi.product_id
    JOIN category c       ON c.category_id = p.category_id
    LEFT JOIN category pc ON pc.category_id = c.parent_category_id
    WHERE oi.status <> 'cancelled'
    GROUP BY 1, 2, 3
),
month_total AS (SELECT month, sum(revenue) AS total_revenue FROM monthly GROUP BY month)
SELECT m.month, m.main_category_id, m.main_category, m.orders, m.units, m.revenue,
       round(m.revenue / m.units, 2)                       AS avg_unit_price,
       round(100.0 * m.revenue / mt.total_revenue, 1)      AS share_of_month_pct,
       ly.revenue                                          AS revenue_same_month_last_year,
       round(100.0 * (m.revenue / ly.revenue - 1), 1)      AS yoy_growth_pct
FROM monthly m
JOIN month_total mt ON mt.month = m.month
LEFT JOIN monthly ly ON ly.main_category_id = m.main_category_id
                    AND ly.month = (m.month - interval '1 year')::date;

COMMENT ON VIEW v_monthly_sales_by_category IS 'Приход, нарачки и парчиња по месец и главна категорија, удел во месецот и раст во однос на претходната година.';

-- ---------------------------------------------------------------------
-- 6. v_overdue_installments
--    Намена: листа за финансии / наплата.
--    Рати со рок пред денешниот ден што не се платени, со денови доцнење и
--    вкупен доспеан долг на купувачот (подпрашање со GROUP BY по купувач).
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_overdue_installments;
CREATE VIEW v_overdue_installments AS
SELECT t.installment_id, t.order_id, t.installment_no, n.installments_in_plan, t.bank, t.amount, t.due_date,
       current_date - t.due_date AS days_overdue,
       CASE WHEN current_date - t.due_date > 90 THEN '90+ дена'
            WHEN current_date - t.due_date > 30 THEN '31–90 дена'
            ELSE 'до 30 дена' END AS overdue_bucket,
       c.customer_id, c.name || ' ' || c.surname AS customer_name, c.email, c.phone,
       ct.customer_total_overdue, ct.customer_overdue_count
FROM installments t
JOIN orders o   ON o.order_id = t.order_id
JOIN customer c ON c.customer_id = o.customer_id
JOIN (SELECT order_id, count(*) AS installments_in_plan FROM installments GROUP BY order_id) n
     ON n.order_id = t.order_id
JOIN (SELECT o2.customer_id, sum(t2.amount) AS customer_total_overdue, count(*) AS customer_overdue_count
      FROM installments t2 JOIN orders o2 ON o2.order_id = t2.order_id
      WHERE t2.paid_at IS NULL AND t2.due_date < current_date
      GROUP BY o2.customer_id) ct ON ct.customer_id = c.customer_id
WHERE t.paid_at IS NULL AND t.due_date < current_date;

COMMENT ON VIEW v_overdue_installments IS 'Неплатени рати со поминат рок: доцнење во денови и групи, банка, купувач и неговиот вкупен доспеан долг.';

-- Примери за користење:
-- SELECT * FROM v_order_details WHERE order_id = 123456;
-- SELECT * FROM v_order_details WHERE customer_id = 42 ORDER BY date_ordered DESC;
-- SELECT * FROM v_monthly_sales_by_category WHERE month >= '2025-01-01' ORDER BY month, revenue DESC;
-- SELECT * FROM v_overdue_installments WHERE overdue_bucket = '90+ дена' ORDER BY customer_total_overdue DESC;
