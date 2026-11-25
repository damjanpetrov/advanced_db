-- =====================================================================
--  Погледи — Член 3: Купувачи, постпродажба, администрација
--    7. v_customer_overview  — профил на купувач: потрошувачка, активност, сегмент
--    8. v_return_requests    — барања за враќање со производ, сериски броеви и рокови
--    9. v_support_workload   — оптовареност и брзина на вработените во поддршката
--  Се пушта: psql -U postgres -h localhost -d tech_shop -v ON_ERROR_STOP=1 -f 02_views/v_member3.sql
-- =====================================================================

-- ---------------------------------------------------------------------
-- 7. v_customer_overview
--    Намена: CRM профил на купувачот (поддршка, маркетинг).
--    Агрегати по купувач: нарачки, потрошено, прва/последна нарачка, враќања,
--    рецензии, пријави; сегмент според вредност и активност.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_customer_overview;
CREATE VIEW v_customer_overview AS
SELECT c.customer_id, c.name || ' ' || c.surname AS customer_name, c.email, a.city, a.country,
       c.created_at::date AS registered_on, c.is_active,
       CASE WHEN os.customer_id IS NULL THEN 0 ELSE os.orders_count END     AS orders_count,
       CASE WHEN os.customer_id IS NULL THEN 0 ELSE os.cancelled_count END  AS cancelled_count,
       CASE WHEN os.total_spent IS NULL THEN 0 ELSE os.total_spent END      AS total_spent,
       CASE WHEN os.orders_count > 0 THEN round(os.total_spent / os.orders_count, 2) END AS avg_order_value,
       os.first_order::date AS first_order, os.last_order::date AS last_order,
       current_date - os.last_order::date AS days_since_last_order,
       CASE WHEN rs.returns_count IS NULL THEN 0 ELSE rs.returns_count END  AS returns_count,
       CASE WHEN rs.reviews_count IS NULL THEN 0 ELSE rs.reviews_count END  AS reviews_count,
       CASE WHEN sp.tickets_count IS NULL THEN 0 ELSE sp.tickets_count END  AS support_tickets,
       CASE WHEN os.customer_id IS NULL                  THEN 'без нарачка'
            WHEN os.total_spent >= 500000                THEN 'VIP'
            WHEN current_date - os.last_order::date > 365 THEN 'неактивен'
            WHEN os.orders_count = 1                     THEN 'нов'
            ELSE 'редовен' END AS segment
FROM customer c
JOIN address a ON a.address_id = c.customer_id
LEFT JOIN (SELECT customer_id,
                  count(*) FILTER (WHERE status <> 'cancelled')          AS orders_count,
                  count(*) FILTER (WHERE status =  'cancelled')          AS cancelled_count,
                  sum(amount) FILTER (WHERE status <> 'cancelled')       AS total_spent,
                  min(date_ordered)                                      AS first_order,
                  max(date_ordered) FILTER (WHERE status <> 'cancelled') AS last_order
           FROM orders GROUP BY customer_id) os ON os.customer_id = c.customer_id
LEFT JOIN (SELECT o.customer_id,
                  count(DISTINCT r.return_id) AS returns_count,
                  count(DISTINCT v.review_id) AS reviews_count
           FROM orders o
           JOIN order_item oi ON oi.order_id = o.order_id
           LEFT JOIN returns r ON r.order_item_id = oi.order_item_id
           LEFT JOIN review v  ON v.order_item_id = oi.order_item_id
           WHERE r.return_id IS NOT NULL OR v.review_id IS NOT NULL
           GROUP BY o.customer_id) rs ON rs.customer_id = c.customer_id
LEFT JOIN (SELECT customer_id, count(*) AS tickets_count
           FROM customer_support_report GROUP BY customer_id) sp ON sp.customer_id = c.customer_id;

COMMENT ON VIEW v_customer_overview IS 'Профил на купувач: нарачки, потрошено, прва/последна нарачка, враќања, рецензии, пријави и сегмент.';

-- ---------------------------------------------------------------------
-- 8. v_return_requests
--    Намена: екран за обработка на враќања (вработени со улога „Обработка враќања“).
--    Барањето со купувачот, производот, сериските броеви на парчињата од ставката,
--    денови од доставата до барањето и времето на обработка.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_return_requests;
CREATE VIEW v_return_requests AS
SELECT r.return_id,
       r.date                                            AS requested_on,
       r.status,
       r.reason,
       r.quantity,
       oi.order_id,
       oi.order_item_id,
       p.name                                            AS product_name,
       oi.unit_price,
       r.quantity * oi.unit_price                        AS refund_amount,
       sn.serial_codes,
       c.customer_id,
       c.name || ' ' || c.surname                        AS customer_name,
       c.email                                           AS customer_email,
       s.delivered_date,
       r.date - s.delivered_date                         AS days_after_delivery,
       e.name || ' ' || e.surname                        AS handled_by,
       r.resolved_at,
       round(extract(epoch FROM r.resolved_at - r.date::timestamp) / 3600, 1) AS hours_to_resolve
FROM returns r
JOIN order_item oi   ON oi.order_item_id = r.order_item_id
JOIN orders o        ON o.order_id = oi.order_id
JOIN customer c      ON c.customer_id = o.customer_id
JOIN product p       ON p.product_id = oi.product_id
LEFT JOIN shipping s ON s.shipping_id = o.shipping_id
LEFT JOIN employee e ON e.employee_id = r.employee_id
LEFT JOIN (SELECT x.order_item_id, string_agg(x.serial_code, ', ' ORDER BY x.serial_code) AS serial_codes
           FROM serial_number x
           WHERE x.order_item_id IN (SELECT order_item_id FROM returns)      -- само ставките што имаат враќање
           GROUP BY x.order_item_id) sn ON sn.order_item_id = oi.order_item_id;

COMMENT ON VIEW v_return_requests IS 'Барања за враќање со купувач, производ, сериски броеви, износ за враќање, денови по доставата и обработувач.';

-- ---------------------------------------------------------------------
-- 9. v_support_workload
--    Намена: табла за менаџерот на корисничката поддршка.
--    За секој вработен со улога „Корисничка поддршка“: вкупно, отворени и решени
--    пријави, пријави во последните 30 дена, просечно и медијално време за решавање,
--    удел на пријави поврзани со нарачка.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_support_workload;
CREATE VIEW v_support_workload AS
SELECT e.employee_id, e.name || ' ' || e.surname AS employee_name, e.is_active,
       count(t.report_id) AS tickets_total,
       count(t.report_id) FILTER (WHERE NOT t.issue_solved)          AS tickets_open,
       count(t.report_id) FILTER (WHERE t.issue_solved)              AS tickets_solved,
       count(t.report_id) FILTER (WHERE t.date >= current_date - 30) AS tickets_last_30_days,
       CASE WHEN count(t.report_id) > 0 THEN round(100.0 * count(t.order_id) / count(t.report_id), 1) END AS order_related_pct,
       round(avg(extract(epoch FROM t.resolved_at - t.date) / 3600)::numeric, 1) AS avg_hours_to_resolve,
       round((percentile_cont(0.5) WITHIN GROUP (ORDER BY extract(epoch FROM t.resolved_at - t.date) / 3600))::numeric, 1) AS median_hours_to_resolve
FROM employee e
JOIN employee_role er ON er.employee_id = e.employee_id
JOIN role ro          ON ro.role_id = er.role_id AND ro.role = 'Корисничка поддршка'
LEFT JOIN customer_support_report t ON t.employee_id = e.employee_id
GROUP BY e.employee_id, e.name, e.surname, e.is_active;

COMMENT ON VIEW v_support_workload IS 'Пријави по вработен во корисничка поддршка: отворени/решени, последни 30 дена и време за решавање.';

-- Примери за користење:
-- SELECT * FROM v_customer_overview WHERE customer_id = 42;
-- SELECT segment, count(*), round(avg(total_spent)) FROM v_customer_overview GROUP BY segment;
-- SELECT * FROM v_return_requests WHERE status = 'requested' ORDER BY requested_on;
-- SELECT * FROM v_support_workload ORDER BY tickets_solved DESC;
