-- Дополнителни проверки за договорените подобрувања на реалистичноста.
-- Сите грешки мора да бидат 0; при неуспех скриптата прекинува.
\set ON_ERROR_STOP on
CREATE TEMP TABLE diversity_checks AS
SELECT 'category_description' AS check_name, count(*) AS errors FROM category WHERE description IS NULL OR btrim(description)=''
UNION ALL SELECT 'address_duplicates',count(*) FROM (
 SELECT country,city,street,number FROM address GROUP BY 1,2,3,4 HAVING count(*)>1) d
UNION ALL SELECT 'phone_contact_without_phone',count(*) FROM customer_attribute a JOIN customer c USING(customer_id)
 WHERE a.name='preferred_contact' AND a.text='phone' AND c.phone IS NULL
UNION ALL SELECT 'attribute_count',count(*) FROM (
 SELECT customer_id FROM customer_attribute GROUP BY 1 HAVING count(*) NOT BETWEEN 1 AND 4) d
UNION ALL SELECT 'general_support_text',count(*) FROM customer_support_report
 WHERE order_id IS NULL AND complaint NOT IN ('Не можам да се најавам на профилот.','Ми треба помош за ресетирање лозинка.','Дали производот е достапен?','Прашање за техничка компатибилност.','Како да ги изменам податоците на профилот?')
UNION ALL SELECT 'support_order_owner',count(*) FROM customer_support_report r JOIN orders o USING(order_id) WHERE r.customer_id<>o.customer_id
UNION ALL SELECT 'return_resolution',count(*) FROM returns WHERE
 (status IN ('completed','rejected') AND resolved_at IS NULL) OR
 (status IN ('requested','approved') AND resolved_at IS NOT NULL) OR
 resolved_at<date OR resolved_at>=timestamp '2026-10-01' OR
 resolved_at::time<time '08:00' OR resolved_at::time>=time '18:00'
UNION ALL SELECT 'supplier_identity',count(*) FROM supplier WHERE company<>name||' ДООЕЛ' OR email NOT LIKE 'sales@%' OR email ~ 'supplier[0-9]'
UNION ALL SELECT 'wishlist_count',count(*) FROM (
 SELECT customer_id FROM wishlist GROUP BY 1 HAVING count(*) NOT BETWEEN 1 AND 3 OR count(*)<>count(DISTINCT name)) d
UNION ALL SELECT 'wishlist_dates',count(*) FROM wishlist_items i JOIN wishlist w USING(wishlist_id) JOIN product p USING(product_id)
 WHERE i.added_at<w.created_at OR i.added_at<p.created_at OR i.added_at>=timestamp '2026-10-01'
UNION ALL SELECT 'wishlist_theme',count(*) FROM wishlist_items i JOIN wishlist w USING(wishlist_id)
 JOIN seed.wishlist_templates t ON t.name=w.name JOIN product p USING(product_id) JOIN category c USING(category_id)
 WHERE t.categories IS NOT NULL AND NOT (c.parent_category_id=ANY(t.categories));
TABLE diversity_checks;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM diversity_checks WHERE errors<>0) THEN
 RAISE EXCEPTION 'Неуспешна проверка за реалистичност'; END IF;
 IF (SELECT count(DISTINCT split_part(number,'/',1)) FROM address)<50
 OR (SELECT count(DISTINCT name) FROM customer_attribute)<>6
 OR (SELECT count(DISTINCT name) FROM wishlist)<>8
 OR (SELECT count(DISTINCT resolved_at::time) FROM returns)<10
 OR (SELECT count(*) FILTER(WHERE number='4')::numeric / greatest(count(*),1) FROM address)>0.05
 THEN RAISE EXCEPTION 'Недоволна разновидност во тест-податоците'; END IF;
END $$;
-- Мерења на разновидност; се прегледуваат заедно со проверките погоре.
SELECT count(DISTINCT split_part(number,'/',1)) AS house_numbers,
 round(100.0*count(*) FILTER(WHERE number='4')/count(*),2) AS percent_number_four FROM address;
SELECT name,count(*) FROM customer_attribute GROUP BY 1 ORDER BY 1;
SELECT count(DISTINCT resolved_at::time) AS resolution_times FROM returns;
SELECT name,count(*) FROM wishlist GROUP BY 1 ORDER BY 1;
SELECT address_id,street,number,city FROM address ORDER BY address_id LIMIT 15;
SELECT name,company,email FROM supplier ORDER BY supplier_id LIMIT 5;
