-- Листи со различни имиња: 10% купувачи добиваат 1–3 различни листи.
-- Тематските листи избираат соодветни категории; секој производ е еднаш.
\echo '== 10_wishlists.sql' `date +%T`
SELECT setseed(0.1010);

CREATE TABLE seed.wishlist_templates (id int PRIMARY KEY, name text, categories int[]);
INSERT INTO seed.wishlist_templates VALUES
 (1,'Омилени',NULL),(2,'Следно купување',NULL),(3,'За дома',ARRAY[4,6,7,8]),
 (4,'За работа',ARRAY[1,4,5,6]),(5,'Gaming опрема',ARRAY[3,4,5]),
 (6,'Нов компјутер',ARRAY[3]),(7,'Роденденски подароци',NULL),(8,'За учење',ARRAY[1,4,5]);

INSERT INTO wishlist (name, created_at, customer_id)
SELECT t.name, c.created_at + random() * (timestamp '2026-09-30' - c.created_at), c.customer_id
FROM (SELECT customer_id, created_at, 1 + floor(random()*3)::int AS n,
             floor(random()*8)::int AS start_id FROM customer WHERE random() < 0.10) c
CROSS JOIN LATERAL generate_series(0,c.n-1) k
JOIN seed.wishlist_templates t ON t.id = 1 + (c.start_id+k) % 8;

-- Базенот користи производи присутни пред почетокот на периодот;
-- така секој избор постои на датумот на додавање без скапо пребарување по листа.
CREATE TABLE seed.wishlist_products AS
SELECT t.id AS template_id, p.product_id,
       row_number() OVER (PARTITION BY t.id ORDER BY p.product_id) AS rank,
       count(*) OVER (PARTITION BY t.id) AS n
FROM seed.wishlist_templates t
JOIN product p ON p.created_at < timestamp '2021-01-01'
JOIN category c ON c.category_id=p.category_id
WHERE t.categories IS NULL OR c.parent_category_id=ANY(t.categories);
ALTER TABLE seed.wishlist_products ADD PRIMARY KEY(template_id,rank);
ANALYZE seed.wishlist_products;

INSERT INTO wishlist_items (added_at, wishlist_id, product_id)
SELECT DISTINCT ON (x.wishlist_id,p.product_id) x.added_at,x.wishlist_id,p.product_id
FROM (
 SELECT w.wishlist_id,t.id AS template_id,
        -- Референцата на k бара различен избор по ставка.
        greatest(w.created_at,timestamp '2021-01-01') + random() *
          (timestamp '2026-09-30' - greatest(w.created_at,timestamp '2021-01-01'))
          + 0*k*interval '1 second' AS added_at,
        1 + floor(sz.n*power(random(),2))::bigint + 0*k AS rank
 FROM (SELECT *,1+floor(random()*5)::int AS n FROM wishlist) w
 JOIN seed.wishlist_templates t ON t.name=w.name
 JOIN seed.wishlist_products sz ON sz.template_id=t.id AND sz.rank=1
 CROSS JOIN LATERAL generate_series(1,w.n) k
) x
JOIN seed.wishlist_products p ON p.template_id=x.template_id AND p.rank=x.rank
ORDER BY x.wishlist_id,p.product_id,x.added_at;
