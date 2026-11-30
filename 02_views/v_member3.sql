-- =====================================================================
--  Погледи — Член 3: Купувачи, постпродажба и администрација
--    1. v_customer_overview     — профил на купувач: нарачки, потрошено, враќања, пријави (посложен)
--    2. v_return_requests       — барања за враќање со производ, купувач и вработен
--    3. v_employee_permissions  — вработени со нивните улоги и дозволи
--  Операции: SELECT, JOIN, LEFT JOIN, WHERE, GROUP BY со SUM/COUNT,
--  подпрашање во FROM, ||, аритметика.
--  Се пушта: psql -U postgres -h localhost -d tech_shop -v ON_ERROR_STOP=1 -f 02_views/v_member3.sql
-- =====================================================================

DROP VIEW IF EXISTS v_support_workload;   -- стар поглед, заменет со v_employee_permissions

-- ---------------------------------------------------------------------
-- 1. v_customer_overview
--    Намена: CRM профил на купувач.
--    Примарната адреса има ист ID како купувачот. Три подпрашања во FROM:
--    неоткажани нарачки, враќања и пријави до поддршка.
--    Празна колона значи дека купувачот нема такви записи.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_customer_overview;
CREATE VIEW v_customer_overview AS
SELECT cu.customer_id,
       cu.name || ' ' || cu.surname AS customer_name,
       cu.email,
       cu.phone,
       a.city,
       a.country,
       cu.created_at::date          AS registered_on,
       cu.is_active,
       os.orders_count,
       os.total_spent,
       rs.returns_count,
       sp.support_tickets
FROM customer cu
         JOIN address a ON a.address_id = cu.customer_id
         LEFT JOIN (SELECT o.customer_id,
                           count(*)      AS orders_count,
                           sum(o.amount) AS total_spent
                    FROM orders o
                    WHERE o.status <> 'cancelled'
                    GROUP BY o.customer_id) os ON os.customer_id = cu.customer_id
         LEFT JOIN (SELECT o.customer_id,
                           count(*) AS returns_count
                    FROM returns r
                             JOIN order_item oi ON oi.order_item_id = r.order_item_id
                             JOIN orders o ON o.order_id = oi.order_id
                    GROUP BY o.customer_id) rs ON rs.customer_id = cu.customer_id
         LEFT JOIN (SELECT t.customer_id,
                           count(*) AS support_tickets
                    FROM customer_support_report t
                    GROUP BY t.customer_id) sp ON sp.customer_id = cu.customer_id;

-- ---------------------------------------------------------------------
-- 2. v_return_requests
--    Намена: екран за вработените што обработуваат враќања.
--    Вработениот е LEFT JOIN, бидејќи новите барања уште немаат вработен.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_return_requests;
CREATE VIEW v_return_requests AS
SELECT r.return_id,
       r.date                       AS requested_on,
       r.status,
       r.reason,
       r.quantity,
       oi.order_id,
       oi.order_item_id,
       p.name                       AS product_name,
       oi.unit_price,
       r.quantity * oi.unit_price   AS refund_amount,
       cu.customer_id,
       cu.name || ' ' || cu.surname AS customer_name,
       cu.email                     AS customer_email,
       sh.delivered_date,
       r.date - sh.delivered_date   AS days_after_delivery,
       e.name || ' ' || e.surname   AS handled_by,
       r.resolved_at
FROM returns r
         JOIN order_item oi ON oi.order_item_id = r.order_item_id
         JOIN orders o ON o.order_id = oi.order_id
         JOIN customer cu ON cu.customer_id = o.customer_id
         JOIN product p ON p.product_id = oi.product_id
         LEFT JOIN shipping sh ON sh.shipping_id = o.shipping_id
         LEFT JOIN employee e ON e.employee_id = r.employee_id;

-- ---------------------------------------------------------------------
-- 3. v_employee_permissions
--    Намена: администрација — што смее да прави секој вработен.
--    Еден ред = вработен + улога + дозвола.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS v_employee_permissions;
CREATE VIEW v_employee_permissions AS
SELECT e.employee_id,
       e.name || ' ' || e.surname AS employee_name,
       e.email,
       e.is_active,
       r.role,
       p.name                     AS permission,
       p.description              AS permission_description
FROM employee e
         JOIN employee_role er ON er.employee_id = e.employee_id
         JOIN role r ON r.role_id = er.role_id
         JOIN role_permission rp ON rp.role_id = r.role_id
         JOIN permission p ON p.permission_id = rp.permission_id;
