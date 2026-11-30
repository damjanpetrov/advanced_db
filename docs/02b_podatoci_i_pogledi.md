# Фаза 2Б — Податоци и погледи

**Статус:** во тек — тестот на 1% на PostgreSQL 18.3 е успешен и одобрен; 9 погледи се направени (дел 5); полното полнење не е извршено.
**Скрипти:** `01_data/` (по редослед на извршување), `02_views/`

## 1. Пристап кон генерирањето податоци

Податоците се генерираат со SQL, според [PLAN.md](../01_data/PLAN.md), во редоследот `00_seed_schema.sql`–`11_finalize.sql` преку `run_all.sql`. Прво се подготвуваат помошните табели во шемата `seed`, потоа администрацијата, каталогот, цените, купувачите, нарачките, ратите, сериските броеви и постпродажбата. На крај се усогласуваат секвенците, се бришат staging табелите и се извршува `VACUUM ANALYZE`.

CSV листите се внесуваат со `\copy`. `generate_series` создава редици, `random()` распределува вредности, а `setseed()` се користи во поединечните скрипти. Имиња и презимиња од иста група се комбинираат во базен на луѓе и се отстрануваат дупликатите по латинската форма. Градовите и производите се избираат со тежини, наместо со сортирање на милиони редици. `CROSS JOIN LATERAL` овозможува различен број ставки, рати и уреди по нарачка. Нарачките прво се пресметуваат во `UNLOGGED` staging табели; вметнувањето се потврдува по години за да се ограничи големината на трансакциите.

Реалистичноста се моделира преку раст по години, сезонски тежини и вечерни нарачки, нерамномерна популарност на производи, историски цени и акции. Купувачот мора да е регистриран пред нарачката, а производот да постои на датумот на купувањето. Телефоните и адресите се конструираат да бидат уникатни. Сериските броеви ги следат количините на неоткажаните ставки; рецензиите и враќањата се поврзани со доставени ставки.

### Проверка на 1% — 2026-10-31

Тестот е извршен на локален PostgreSQL 18.3 (Homebrew), `localhost:5432`, во посебната база `tech_shop_test`, со `scale=0.01`. Базата е создадена и DDL е применет пред полнењето. Во `tech_shop` е применета само одобрената миграција `001_customer_phone_international.sql`, извршени се тестовите со `ROLLBACK` и е обновен речникот на податоци. Потврдено: 27 табели во `public` и 0 купувачи во `tech_shop` по тестовите. Генерираните податоци се само во тест-базата; скриптите за генерирање не се менувани.

Команди (од коренот на проектот):

```bash
psql -X -w -U postgres -h localhost -d tech_shop_test -v scale=0.01 -f 01_data/run_all.sql > 01_data/logs/run_test.log 2>&1
psql -X -w -U postgres -h localhost -d tech_shop_test -v ON_ERROR_STOP=1 -f 01_data/verify.sql > 01_data/logs/verify_test.txt 2>&1
```

Во логот нема `ERROR` или `FATAL`. Временските ознаки од вистинското извршување се:

```text
== run_all.sql, scale = 0.01 17:04:06
== 04_customers.sql 17:04:08
== 11_finalize.sql 17:04:15
== готово 17:04:16

 големина_на_базата
--------------------
 132 MB

Filesystem      Size    Used   Avail Capacity iused ifree %iused  Mounted on
/dev/disk3s5   460Gi   181Gi   258Gi    42%    2.3M  2.7G    0%   /System/Volumes/Data
```

Вкупно: **10 секунди** според ознаките во логот. Скриптите 04–10 траат **7 секунди** (од почетокот на 04 до почетокот на 11). Според правилото од prompt 01, проценката за полното полнење е `7 × 100 = 700 секунди`, односно **11 минути и 40 секунди**. Ова е линеарна проценка од мал тест, не измерено време за полниот обем. Големината на тест-базата е **132 MB**, а слободниот простор е **258 GiB**. Малите табели и тековната залиха не се намалуваат пропорционално со `scale`.

Сите **18 проверки** за интегритет и уникатност враќаат **0**:

```text
проверка                          | грешки
-----------------------------------------------------------+--------
 иста адреса (држава, град, улица, број) кај две адреси    |      0
 адреса врзана за повеќе од еден купувач                   |      0
 исто име и презиме кај двајца луѓе (купувачи + вработени) |      0
 ист телефон кај двајца луѓе (вклучува +389 = 0 форма)     |      0
 ист email кај двајца луѓе                                 |      0
 нарачки по 2026-09-30                                     |      0
 збир на рати ≠ износ на нарачката                         |      0
 враќање за ставка што не е доставена                      |      0
 нарачка на рати без рати                                  |      0
 рецензија за ставка што не е доставена                    |      0
 нарачка пред регистрацијата на купувачот                  |      0
 рецензија пред доставата                                  |      0
 доставена пратка со нарачка што не е доставена            |      0
 ставка со производ што не постоел на датумот              |      0
 износ на нарачка ≠ збир на ставки                         |      0
 сериски врзан за откажана ставка                          |      0
 сериски примен по датумот на нарачката                    |      0
 ставка (не откажана) без точно quantity сериски           |      0
```

Суровите локални излези се во `01_data/logs/run_test.log`, `verify_test.txt`, `ddl_test.log` и `constraints_main.log`. Папката е исклучена од Git; резултатите потребни за преглед се зачувани погоре и во `00_ddl/constraint_tests_output.txt`. Деловите 2–4 подолу остануваат за мерењата од идното полно полнење.

### Подобрен генератор и повторен тест — 2026-11-22

По прегледот на податоците се изменети `02_catalog.sql`, `04_customers.sql`, `09_after_sales.sql` и `10_wishlists.sql`. Адресите користат пермутација на уникатни комбинации улица × број, наместо прво сите улици да добиваат ист број. Множителот е заемно прост со капацитетот, па не се создаваат дупликати; дополнителните циклуси се разликуваат со стан. Категориите имаат описи, а имињата и email домените на добавувачите се изведени од истите компоненти на името на компанијата.

Купувачите добиваат различни комбинации од шест видови атрибути, со 1–4 атрибути по избран купувач. Општите пријави имаат текстови за профил, достапност или компатибилност; пријавите поврзани со нарачки имаат соодветни текстови. `NULL` во `order_id` останува валиден за општите прашања. Решените враќања добиваат различни времиња во работниот ден 08:00–18:00.

Листите на желби имаат осум можни имиња и 1–3 различни листи по избран купувач. Тематските листи избираат соодветни категории. За ефикасно генерирање се користи базен од производи присутни пред 2021; датумот на додавање е по создавањето на листата и не пред 2021. Ова значи дека поновите модели не се избираат во листите во овој генератор.

Промените се само во генерирањето податоци: нема промена на DDL или ЕР. Одново е применет DDL во `tech_shop_test`, потоа `run_all.sql` со `scale=0.01`. `tech_shop` не е менувана во оваа задача. Полнењето заврши без грешки, од 21:31:21 до 21:31:31 (**10 секунди**), а тест-базата зафаќа **135 MB**. Постојните **18 проверки** враќаат 0; дополнителните **11 проверки** во `verify_diversity.sql` исто враќаат 0, а поминуваат и праговите за разновидност.

Измерена разновидност:

| Мерка | Резултат |
| --- | --- |
| Различни куќни броеви | 150 |
| Адреси со `number = '4'` | 0,65% |
| Видови атрибути | 6 |
| Имиња на листи | 8 |
| Различни времиња на решавање | 1098 |

Суровите излези се зачувани во репото: [полнење](../01_data/test_results/run_test_20261122.log), [интегритет](../01_data/test_results/verify_test_20261122.txt), [дополнителни проверки и примери](../01_data/test_results/diversity_test_20261122.txt). Тестот се повторува со:

```bash
psql -X -w -U postgres -h localhost -d tech_shop_test -v ON_ERROR_STOP=1 -f 00_ddl/ddl_v2.sql
psql -X -w -U postgres -h localhost -d tech_shop_test -v scale=0.01 -f 01_data/run_all.sql
psql -X -w -U postgres -h localhost -d tech_shop_test -v ON_ERROR_STOP=1 -f 01_data/verify.sql
psql -X -w -U postgres -h localhost -d tech_shop_test -v ON_ERROR_STOP=1 -f 01_data/verify_diversity.sql
```

### Усогласување на називот на државата — 2026-11-22

По барање на корисникот, англискиот назив во податоците е `Macedonia`, а македонскиот е „Македонија“. Променети се генераторот `00_seed_schema.sql` и стандардните вредности за `address.country` и `warehouse.country` во `ddl_v2.sql`. Називот на домашниот поштенски превозник е „Пошта на Македонија“.

Миграцијата `00_ddl/002_country_name_macedonia.sql` е применета во една трансакција на постојните `tech_shop_test` и `tech_shop`. Таа ги ажурира постојните вредности во `address`, `warehouse`, `shipping` и, ако постои, помошната шема `seed`. Базите и табелите не се рекреирани; не е извршено повторно полнење.

Во тест-базата се ажурирани **1935 адреси**, **6 магацини** и **40913 пратки**. Бројот на адреси и нарачки е зачуван:

```text
 stage  | addresses | orders
--------+-----------+--------
 before |     10494 | 101064
 after  |     10494 | 101064
```

Во `tech_shop` нема редици за ажурирање во овие табели; усогласени се стандардните вредности. Обновен е речникот на податоци. Проверени се постојните 18 проверки за интегритет и 11 дополнителни проверки за разновидност (сите со 0 грешки), како и праговите за разновидност. Тест-скриптата за ограничувања пријавува 48 PASS и 0 FAIL, со претходно документираното ограничување на три негативни тестови.

Докази: [миграција во тест-базата](../01_data/test_results/country_migration_20261122.txt), [миграција во главната база](../01_data/test_results/country_main_migration_20261122.txt), [ограничувања](../01_data/test_results/constraints_country_20261122.txt). Излезите од `verify.sql` и `verify_diversity.sql` се обновени од постојната тест-база, за извештајот да ги прикажува тековните вредности.

## 2. Обем на табелите

Колоната **„Тест 1%“** е вистински резултат од `verify.sql` во `tech_shop_test` (PostgreSQL 18.3, 22.11.2026, `scale = 0.01`). Целосниот излез е во [`01_data/test_results/verify_test_20261122.txt`](../01_data/test_results/verify_test_20261122.txt). Базата при тестот имаше 142 MB.

Колоната **„Полно (scale = 1)“** е проценка: тестот × 100, освен за табелите што не зависат од обемот (каталог, администрација). За `orders` и `customer` бројот е пресметан точно од генераторот. Вистинските бројки ќе се внесат по полното полнење.

| Табела | Тест 1% | Полно (scale = 1) | Класа | Зошто толку |
| --- | --- | --- | --- | --- |
| `serial_number` | 214.489 | ~12.500.000 | **10M+** | секое продадено парче има свој сериски број + ~90.000 на залиха |
| `order_item` | 124.630 | ~12.500.000 | **10M+** | 80% нарачки имаат 1 производ, 15% два, 5% три |
| `orders` | 101.064 | **10.001.041** | **10M+** | 5,75 години продажба, со раст ~25% годишно и сезонски шилци |
| `shipping` | 90.929 | ~9.100.000 | 1M+ | една пратка за секоја нарачка што не е откажана/неплатена |
| `installments` | 12.270 | ~1.230.000 | 1M+ | ~2,2% нарачки на рати × 3/6/12 рати |
| `address`, `address_customer` | 10.494 | ~1.050.000 | 1M+ | секој купувач има адреса, 5% имаат и втора |
| `customer` | 10.000 | **1.000.000** | 1M+ | регистрирани купувачи од МК и 15 други држави |
| `price_history` | 111.241 | 111.241 | — | квартална цена за 5.000 производи (не зависи од обемот) |
| `wishlist_items` / `wishlist` | 6.284 / 2.068 | ~630.000 / ~210.000 | — | 1–3 листи по избран купувач |
| `review` | 5.565 | ~560.000 | — | ~5% од доставените ставки |
| `customer_attribute` | 4.859 | ~490.000 | — | 1–4 атрибути кај избрани купувачи |
| `returns` | 1.124 | ~110.000 | — | ~1% од доставените ставки |
| `customer_support_report` | 508 | ~50.000 | — | поплаки со и без нарачка |
| `product_attribute`, `promotion`, `product_supplier`, `product` | 16.264 / 14.229 / 6.666 / 5.000 | исто | — | каталог |
| `employee_role`, `employee`, `role_permission`, `supplier`, `category`, `permission`, `role`, `warehouse` | 167 / 150 / 74 / 40 / 34 / 24 / 8 / 6 | исто | — | администрација и шифрарници |

Табелите над 10M се `orders`, `order_item` и `serial_number`. Нивниот обем следува од моделот: секоја нарачка има барем една ставка, а секое продадено парче има свој сериски број. Над 1M се `shipping`, `installments`, `customer`, `address` и `address_customer`.

## 3. Реалистичност на податоците

Резултати од тестот на 1% (PostgreSQL 18.3, 22.11.2026):

| Правило | Резултат |
| --- | --- |
| Раст низ годините (~25%/год.) | 2021: 10.066 → 2025: 24.305 нарачки |
| Сезона: ноември + декември | 29,3% од нарачките во годината (рамномерно би било 16,7%) |
| Врв во текот на денот | 20 ч (8.630 нарачки), минимум 3–5 ч (~710) |
| Статус на нарачки | доставени 89,6%, откажани 10,0%, во тек 0,5% (последните 30 дена) |
| Начин на плаќање | картичка 55,4%, поузеќе 32,3%, трансфер 10,0%, рати 2,2% (само ≥ 15.000 ден.) |
| Парето кај производите | топ 20% производи = **75,1%** од продадените парчиња |
| Оценки на рецензии | 5★ 44,8%, 4★ 27,7%, 3★ 12,5%, 2★ 5,8%, 1★ 9,2% |
| Сериски броеви | продадени 122.438, на залиха 90.021, дефектни 933, вратени 816, резервирани 281 |
| Купувачи по држава | Македонија 18,5%, Германија 14%, Шпанија и Италија по 9%, САД и Грција по 8%, … |
| Цени | просечна нарачка ~24.400–25.400 ден., стабилна низ годините |

Примерок купувачи:

```text
 Vesna    | Volarić   | vesna.volaric@hotmail.com    |               | Vlaška 25, Cres, Croatia
 Сања     | Христоска | sanja.khristoska@outlook.com | 072542273     | Мирче Ацев 15, Скопје, Macedonia
 Леон     | Миновски  | leon.minovski@gmail.com      | +38977635747  | Димитар Влахов 2, Радовиш, Macedonia
 Ευθαλία  | Τσαχάκη   | euthalia.tsakhake@yahoo.com  | +306918634649 | Κριμηνίου 14, Ηγουμενίτσα, Greece
 Alban    | Scheibe   | alban.scheibe@outlook.com    | +4915011274998| Simon-Briemer-Ring 7, Stadtsteinach, Germany
```

Македонците се 18,5% од купувачите поради правилото за уникатни име + презиме, email, телефон и адреса. Македонските имиња и презимиња даваат ~245.000 уникатни комбинации, а потребни се 1.000.000 купувачи. Затоа се вклучени и купувачи од регионот и ЕУ (дијаспора и меѓународна достава), со имиња, градови и улици од нивните држави.

## 4. Проверка на интегритет

Сите PK, FK, CHECK и UNIQUE ограничувања се **вклучени** за време на полнењето. Секој вметнат ред ги поминал.

[`01_data/verify.sql`](../01_data/verify.sql) има 18 проверки; секоја брои прекршувања и мора да врати **0**. Во тестот на 1% (PostgreSQL 18.3) **сите 18 враќаат 0**:

| Проверка | Грешки |
| --- | --- |
| Исто име и презиме кај двајца луѓе (купувачи + вработени) | 0 |
| Ист email кај двајца луѓе | 0 |
| Ист телефон кај двајца луѓе (`+389…` и `0…` се сметаат за ист број) | 0 |
| Иста адреса (држава, град, улица, број) | 0 |
| Адреса врзана за повеќе од еден купувач | 0 |
| Износ на нарачка ≠ збир на ставките | 0 |
| Ставка (не откажана) без точно `quantity` сериски броеви | 0 |
| Сериски број врзан за откажана ставка | 0 |
| Сериски број примен по датумот на нарачката | 0 |
| Нарачка пред регистрацијата на купувачот | 0 |
| Ставка со производ што не постоел на датумот | 0 |
| Рецензија за ставка што не е доставена | 0 |
| Рецензија пред доставата | 0 |
| Враќање за ставка што не е доставена | 0 |
| Збир на рати ≠ износ на нарачката | 0 |
| Нарачка на рати без рати | 0 |
| Доставена пратка со нарачка што не е доставена | 0 |
| Нарачки по 2026-09-30 | 0 |

Дополнително, [`01_data/verify_diversity.sql`](../01_data/verify_diversity.sql) има 11 проверки за разновидност и логика на помошните податоци: описи на категории, имиња на добавувачи, текстови на пријави, време на решавање враќања, тематски листи на желби, датуми на листите, сопственик на нарачката кај пријавите итн. Во тестот на 1% **сите 11 враќаат 0** ([`diversity_test_20261122.txt`](../01_data/test_results/diversity_test_20261122.txt)).

## 5. Погледи

Направени се **9 погледи, по 3 за секој член**, според модулите од поделбата. Секој поглед апликацијата навистина би го користела: екран во продавницата, екран за вработените или извештај. Сложеноста е според референтниот проект. Се користат `JOIN`/`LEFT JOIN`, `GROUP BY`, агрегатни функции со `FILTER`, подпрашања, CTE (вклучително рекурзивен) и `LATERAL`. Намерно не се користат `coalesce` и прозорски функции (`OVER`); наместо нив се користат `CASE WHEN … IS NULL` и подпрашања.

**Фајлови:**

- [`02_views/v_member1.sql`](../02_views/v_member1.sql), [`v_member2.sql`](../02_views/v_member2.sql), [`v_member3.sql`](../02_views/v_member3.sql) ги креираат погледите. Секој фајл може да се пушти повеќе пати (`DROP VIEW IF EXISTS` + `CREATE VIEW`).
- [`02_views/test_views.sql`](../02_views/test_views.sql) пушта по едно реално прашање за секој поглед.

**Извршување:**

```bash
for f in 02_views/v_member1.sql 02_views/v_member2.sql 02_views/v_member3.sql; do
  psql -U postgres -h localhost -d tech_shop -v ON_ERROR_STOP=1 -f "$f"
done
psql -U postgres -h localhost -d tech_shop -f 02_views/test_views.sql
```

> Примерите за излез се од проба на **5% од обемот** (PostgreSQL 16) и ќе се заменат со излезот од нашата база.
>
> Погледите што зависат од време користат `current_date` („денес“), како што би работела вистинската апликација. Податоците завршуваат на **30.09.2026**, па бројките „последните 30/90 дена“ и „доцнење“ зависат од денот кога се пушта прашањето. На пр. рати со рок во октомври/ноември 2026 се прикажуваат како доспеани, бидејќи по 30.09 нема евидентирано плаќање.

### Преглед

| # | Поглед | Член | Каде се користи | SQL техники |
| --- | --- | --- | --- | --- |
| 1 | `v_category_tree` | 1 — Каталог | мени и breadcrumb | рекурзивен CTE, `JOIN`, корелирани подпрашања со `count(*)`, `LIKE` |
| 2 | `v_product_catalog` | 1 — Каталог | страница/листа на производи | 6 `JOIN`/`LEFT JOIN`, подпрашања со `GROUP BY`, `avg`, `string_agg`, `CASE WHEN … IS NULL` |
| 3 | `v_warehouse_stock` | 1 — Магацин | табла за магацин и набавка | `count(*) FILTER`, `LEFT JOIN` низ 3 табели, `GROUP BY`, `CASE` |
| 4 | `v_order_details` | 2 — Нарачки | „Детали за нарачка“, „Мои нарачки“ | `JOIN LATERAL`, `count`/`sum` со `CASE`, `HAVING`, конкатенација на текст |
| 5 | `v_monthly_sales_by_category` | 2 — Нарачки | месечен извештај за продажба | CTE, `GROUP BY`, `count(DISTINCT)`, `JOIN` со месечен збир, `LEFT JOIN` на истиот CTE |
| 6 | `v_overdue_installments` | 2 — Плаќање | листа за наплата | `JOIN` со две подпрашања со `GROUP BY`, `CASE`, разлика во датуми |
| 7 | `v_customer_overview` | 3 — Купувачи | CRM профил на купувач | 3 агрегатни подпрашања со `LEFT JOIN`, `FILTER`, `count(DISTINCT)`, `CASE` |
| 8 | `v_return_requests` | 3 — Постпродажба | обработка на враќања | 7 `JOIN`/`LEFT JOIN`, `string_agg`, `IN (подпрашање)`, разлика во датуми |
| 9 | `v_support_workload` | 3 — Администрација | табла за менаџерот на поддршка | `JOIN` низ 3 табели, `LEFT JOIN`, `GROUP BY` + `FILTER`, `avg`, `percentile_cont` |

**Општо правило:** `JOIN` се користи кога поврзаниот податок **мора** да постои (секоја нарачка има купувач). `LEFT JOIN` се користи кога **може да го нема** (пратка, акција, рати). Тогаш вредноста е NULL, која со `CASE WHEN … IS NULL` ја претвораме во 0 или во редовна вредност.

### 5.1 `v_category_tree` (Член 1 — Каталог)

**Намена:** Мени со категории во продавницата и „патека“ (breadcrumb) над производот, на пр. *Компјутерски компоненти > SSD дискови*.

**Табели:** `category`, `product`

**Како работи:**

1. **Рекурзивен CTE `tree`** ја гради хиерархијата:
   - првиот дел ги зема главните категории (`parent_category_id IS NULL`), со `depth = 0`, патека = името и `root_id` = нивниот ID;
   - вториот дел (по `UNION ALL`) за секоја веќе најдена категорија ги наоѓа нејзините деца (`c.parent_category_id = t.category_id`). Длабочината е +1, патеката е `патека > име`, а `root_id` се пренесува од родителот;
   - PostgreSQL го повторува вториот дел сè додека наоѓа нови деца, па погледот работи за произволен број нивоа.
2. **`JOIN category r`** го дава името на главната категорија (`root_category`).
3. **Прво корелирано подпрашање** брои активни производи директно во категоријата.
4. **Второ корелирано подпрашање** брои активни производи во категоријата и во сите нејзини подкатегории: категориите чија патека е иста или почнува со `патека > `. Затоа главната категорија „Додатоци“ има 0 свои производи, а збирот од поддрвото е 561.

**Колони:**

| Колона | Значење |
| --- | --- |
| `category_id`, `parent_category_id` | ID на категоријата и на родителот |
| `category_name` | име |
| `depth` | 0 = главна`, `1 = подкатегорија |
| `path` | целосна патека од врвот |
| `root_category` | главната категорија |
| `own_active_products` | активни производи директно во категоријата |
| `subtree_active_products` | активни производи во категоријата + сите подкатегории |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_category_tree ORDER BY path;   -- целото мени, подредено како дрво
```

**Пример излез** (5%, PostgreSQL 16):

```text
 category_id | category_name           | depth | path                                   | own_active_products | subtree_active_products
           3 | Компјутерски компоненти |     0 | Компјутерски компоненти                |                   0 |                    1101
          34 | RAM меморија            |     1 | Компјутерски компоненти > RAM меморија |                 137 |                     137
          35 | SSD дискови             |     1 | Компјутерски компоненти > SSD дискови  |                 200 |                     200
```

### 5.2 `v_product_catalog` (Член 1 — Каталог)

**Намена:** Листа на производи во категорија и страница на еден производ во продавницата.

**Табели:** `product`, `category` (×2), `promotion`, `serial_number`, `review`, `order_item`, `product_attribute`

**Како работи:**

1. Почнува од **`product`**; `WHERE p.is_active` ги зема само производите што се продаваат.
2. **`JOIN category c`** е категоријата на производот (пр. „Gaming лаптопи“). **`LEFT JOIN category pc`** е нејзиниот родител (пр. „Лаптопи“); `LEFT` е затоа што главните категории немаат родител.
3. **`LEFT JOIN promotion`**: акцијата се зема само ако **денес** е меѓу `start_date` и `end_date`. Ако нема акција, `pr.percent` е NULL.
4. **Подпрашање `st`**: за секој производ брои уреди со статус `in_stock` во `serial_number`. Тоа е залихата.
5. **Подпрашање `rv`**: рецензиите се поврзуваат со производот преку ставката (`review → order_item → product_id`). Се пресметуваат просечна оценка и број на рецензии.
6. **Подпрашање `at`**: сите атрибути на производот се спојуваат во еден текст со `string_agg`, подредени по име.
7. **`CASE` изрази:**
   - `final_price`: без акција е редовната цена; со акција е `цена × (1 − процент/100)`;
   - `units_in_stock` и `review_count`: ако подпрашањето нема ред за производот (NULL), се прикажува 0;
   - `in_stock`: `true` ако има барем едно парче на залиха.

**Колони:**

| Колона | Значење |
| --- | --- |
| `product_id`, `product_name`, `manufacturer` | основни податоци |
| `category_name`, `parent_category_name` | подкатегорија и главна категорија |
| `regular_price` | тековна цена (`product.price`) |
| `promo_percent` | попуст денес (празно ако нема) |
| `final_price` | цена што ја плаќа купувачот денес |
| `units_in_stock`, `in_stock` | парчиња на залиха / дали има |
| `avg_rating`, `review_count` | просечна оценка и број на рецензии |
| `attributes` | технички карактеристики во еден текст |
| `available_since` | од кога е во продажба |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_product_catalog WHERE category_name = 'Gaming лаптопи' ORDER BY final_price;
SELECT * FROM v_product_catalog WHERE product_id = 42;
```

**Пример излез** (5%, PostgreSQL 16):

```text
 product_id | product_name                  | category_name | final_price | units_in_stock | avg_rating | review_count
       1779 | Samsung Crystal UHD 8C979 55" | Телевизори    |    29090.00 |             30 |       4.38 |           24
        287 | Corsair RM 91387 750W         | Напојувања    |     8890.00 |             27 |       4.36 |           22
       1876 | AMD Ryzen 7 BA176 7800X3D     | Процесори     |    14590.00 |              5 |       4.35 |           46
```

### 5.3 `v_warehouse_stock` (Член 1 — Магацин)

**Намена:** Табла за магационерите и набавката: што има на залиха, што се продава и што треба да се нарача, по магацин.

**Табели:** `serial_number`, `order_item`, `orders`, `warehouse`, `product`, `product_supplier`

**Како работи:**

1. **Внатрешно подпрашање `s`** работи над `serial_number`, каде секое парче е еден ред:
   - `LEFT JOIN order_item` и `LEFT JOIN orders` го наоѓаат датумот на нарачката за продадените парчиња; `LEFT` е затоа што парчињата на залиха немаат нарачка;
   - `WHERE` задржува парчиња на залиха, резервирани или дефектни, **или** продадени во последните 90 дена;
   - `GROUP BY warehouse_id, product_id` дава еден ред за секој магацин и производ;
   - `count(*) FILTER (WHERE …)` во истиот ред брои по статус: на залиха, резервирани, дефектни, продадени во последните 90 дена.
2. **`JOIN warehouse`** и **`JOIN product`** ги додаваат имињата.
3. **Подпрашање `ps`**: најниската набавна цена на производот кај сите добавувачи.
4. **Пресметки:**
   - `avg_monthly_sales` = продажба за 90 дена / 3;
   - `stock_value` = парчиња на залиха × најниска набавна цена;
   - `stock_status`: `нема залиха` (залиха 0, а има продажба), `нарачај` (залиха помала од месечната продажба), `доволно` (останато).

**Колони:**

| Колона | Значење |
| --- | --- |
| `warehouse_id`, `warehouse_name`, `city` | магацин |
| `product_id`, `product_name` | производ |
| `in_stock`, `reserved`, `defective` | парчиња по статус |
| `sold_last_90_days`, `avg_monthly_sales` | продажба од тој магацин |
| `min_purchase_price`, `stock_value` | набавна цена и вредност на залихата |
| `stock_status` | доволно / нарачај / нема залиха |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_warehouse_stock WHERE warehouse_id = 1 AND stock_status <> 'доволно';   -- листа за набавка за Скопје 1
```

**Пример излез** (5%, PostgreSQL 16):

```text
 warehouse_name       | product_name                     | in_stock | reserved | sold_last_90_days | avg_monthly_sales | stock_status
 Скопје 1 — централен | Targus City Smart C8224 15.6"    |        2 |      117 |              1509 |             503.0 | нарачај
 Скопје 1 — централен | Samsung Galaxy S B4355 8GB/128GB |        2 |       15 |               142 |              47.3 | нарачај
 Скопје 1 — централен | Anker PowerCore 8B535 26800mAh   |        0 |        7 |                90 |              30.0 | нема залиха
```

### 5.4 `v_order_details` (Член 2 — Нарачки)

**Намена:** Екранот „Детали за нарачка“ во администрацијата и „Мои нарачки“ кај купувачот.

**Табели:** `orders`, `customer`, `address`, `shipping`, `order_item`, `installments`

**Како работи:**

1. Почнува од **`orders`**, по еден ред по нарачка.
2. **`JOIN customer`** дава име и email на купувачот.
3. **`JOIN address`** ја зема адресата **на која се испорачува** (`o.address_id`) и ја спојува во еден текст `улица број, град, држава`. Ако нема број, `CASE` го прескокнува.
4. **`LEFT JOIN shipping`**: статус, курир, tracking број, датуми на испраќање и достава. `LEFT` е затоа што откажаните и неплатените нарачки немаат пратка.
5. **`JOIN LATERAL` над `order_item`**: за **оваа** нарачка брои ставки и собира парчиња. `LATERAL` значи дека подпрашањето го гледа `o.order_id` од тековниот ред.
6. **`LEFT JOIN LATERAL` над `installments`**: вкупно рати, платени рати (`count(t.paid_at)` ги брои само тие со датум на плаќање) и преостанат долг (`sum(CASE WHEN неплатена THEN износ ELSE 0 END)`). `HAVING count(*) > 0` значи: ако нарачката нема рати, колоните остануваат празни.
7. `delivery_days` = датум на достава − датум на нарачка.

**Колони:**

| Колона | Значење |
| --- | --- |
| `order_id`, `date_ordered`, `order_status` | нарачка |
| `customer_id`, `customer_name`, `customer_email` | купувач |
| `delivery_address` | адреса за достава во еден текст |
| `method_payment`, `date_paid`, `amount` | плаќање |
| `item_lines`, `units` | број на ставки и парчиња |
| `shipping_status`, `carrier`, `tracking_number`, `shipped_date`, `delivered_date`, `delivery_days` | пратка |
| `installments_total`, `installments_paid`, `amount_outstanding` | рати: вкупно`, `платени`, `преостанат долг |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_order_details WHERE order_id = 123456;
SELECT * FROM v_order_details WHERE customer_id = 42 ORDER BY date_ordered DESC;   -- „Мои нарачки“
```

**Пример излез** (5%, PostgreSQL 16):

```text
 order_id | date_ordered | order_status | customer_name  | method_payment |  amount   | item_lines | units | shipping_status | installments_total | installments_paid | amount_outstanding
   500934 | 2026-09-30   | paid         | Melina Taccola | installments   |  59990.00 |          1 |     1 | preparing       |                 12 |                 0 |           59990.00
      104 | 2021-01-02   | delivered    | Kay van Mil    | installments   | 101980.00 |          1 |     2 | delivered       |                  6 |                 6 |               0.00
```

### 5.5 `v_monthly_sales_by_category` (Член 2 — Нарачки)

**Намена:** Месечен извештај за менаџментот: колку се продало по главна категорија и дали расте во однос на претходната година.

**Табели:** `order_item`, `orders`, `product`, `category` (×2)

**Како работи:**

1. **CTE `monthly`**:
   - тргнува од ставките и ги исклучува откажаните (`WHERE oi.status <> 'cancelled'`);
   - преку `orders` го зема месецот (`date_trunc('month', date_ordered)`);
   - преку `product → category → родител` ја наоѓа **главната категорија**: ако категоријата има родител, се зема родителот, инаку самата категорија (`CASE`);
   - `GROUP BY месец, главна категорија` брои различни нарачки (`count(DISTINCT order_id)`), собира парчиња и приход (`quantity × unit_price`, цената при купување).
2. **CTE `month_total`**: вкупниот приход за секој месец.
3. **Главниот SELECT**:
   - `JOIN month_total`: удел во месецот = приход на категоријата / вкупно за месецот × 100;
   - `LEFT JOIN monthly ly`: истиот CTE уште еднаш, за **истиот месец претходната година** и иста категорија. Од тоа се пресметува раст во %. За 2021 нема претходна година, па колоните се празни;
   - `avg_unit_price` = приход / парчиња.

**Колони:**

| Колона | Значење |
| --- | --- |
| `month` | прв ден од месецот |
| `main_category_id`, `main_category` | главна категорија |
| `orders`, `units`, `revenue` | нарачки`, `парчиња`, `приход (ден.) |
| `avg_unit_price` | просечна цена по парче |
| `share_of_month_pct` | % од вкупниот приход во месецот |
| `revenue_same_month_last_year`, `yoy_growth_pct` | приход пред една година и раст во % |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_monthly_sales_by_category WHERE month = '2025-11-01' ORDER BY revenue DESC;
SELECT * FROM v_monthly_sales_by_category WHERE main_category = 'Лаптопи' ORDER BY month;
```

**Пример излез** (5%, PostgreSQL 16):

```text
 month      | main_category    | orders | units |   revenue    | share_of_month_pct | yoy_growth_pct
 2025-11-01 | Лаптопи          |   2912 |  3304 | 211390255.60 |               45.4 |           34.1
 2025-11-01 | Мобилни телефони |   2162 |  2444 |  75951221.40 |               16.3 |           97.1
 2025-11-01 | Монитори         |   1360 |  1531 |  21617064.70 |                4.6 |          -15.1
```

### 5.6 `v_overdue_installments` (Член 2 — Плаќање)

**Намена:** Листа за финансии: кој доцни со ратите, со колку пари и колку долго.

**Табели:** `installments`, `orders`, `customer`

**Како работи:**

1. Почнува од **`installments`**. `WHERE` ги задржува само ратите **без датум на плаќање** чиј рок **поминал** (`due_date < current_date`).
2. **`JOIN orders` → `JOIN customer`**: на кој купувач му припаѓа ратата, со email и телефон за контакт.
3. **Подпрашање `n`**: колку рати има целиот план на нарачката, за приказ „рата 2 од 6“.
4. **Подпрашање `ct`**: за секој купувач, вкупен доспеан долг и број на доспеани рати (истиот `WHERE`, `GROUP BY customer_id`). Се додава на секоја рата за сортирање по најголеми должници.
5. **Пресметки:** `days_overdue` = денес − рок; `overdue_bucket` (`CASE`): `до 30 дена`, `31–90 дена`, `90+ дена`.

**Колони:**

| Колона | Значење |
| --- | --- |
| `installment_id`, `order_id`, `installment_no`, `installments_in_plan` | рата и план |
| `bank`, `amount`, `due_date` | банка`, `износ`, `рок |
| `days_overdue`, `overdue_bucket` | денови доцнење и група |
| `customer_id`, `customer_name`, `email`, `phone` | купувач за контакт |
| `customer_total_overdue`, `customer_overdue_count` | вкупен доспеан долг на купувачот и број на рати |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_overdue_installments WHERE overdue_bucket = '90+ дена' ORDER BY customer_total_overdue DESC;
SELECT overdue_bucket, count(*), sum(amount) FROM v_overdue_installments GROUP BY overdue_bucket;
```

**Пример излез** (5%, PostgreSQL 16):

```text
 overdue_bucket | installments |   amount    | customers
 до 30 дена     |         1155 | 10579104.34 |      1142
 31–90 дена     |         1138 | 10839299.47 |      1099
 90+ дена       |         1046 | 10017566.25 |       961
```

### 5.7 `v_customer_overview` (Член 3 — Купувачи)

**Намена:** CRM профил: на поддршката и маркетингот им покажува кој е купувачот, колку купува и колку е вреден.

**Табели:** `customer`, `address`, `orders`, `order_item`, `returns`, `review`, `customer_support_report`

**Како работи:**

1. Почнува од **`customer`**. `JOIN address` ја зема **примарната адреса** (`address_id = customer_id`) за град и држава.
2. **Подпрашање `os`** (по купувач, од `orders`) пресметува:
   - број на неоткажани нарачки (`count(*) FILTER (WHERE status <> 'cancelled')`) и број на откажани;
   - вкупно потрошено (збир на износите на неоткажаните);
   - прва нарачка и последна неоткажана нарачка.
3. **Подпрашање `rs`**: од `orders → order_item → returns / review` брои враќања и рецензии на купувачот. `count(DISTINCT …)` спречува двојно броење.
4. **Подпрашање `sp`**: број на пријави до поддршката.
5. Сите три се со **`LEFT JOIN`**, бидејќи купувач може да нема нарачки, враќања или пријави. Тогаш `CASE WHEN … IS NULL THEN 0` прикажува 0.
6. **Пресметки:**
   - `avg_order_value` = потрошено / број на нарачки;
   - `days_since_last_order` = денес − последна нарачка;
   - `segment` (`CASE`, по ред):
     - `без нарачка` — нема ниту една нарачка;
     - `VIP` — потрошил ≥ 500.000 ден.;
     - `неактивен` — последната нарачка е пред повеќе од 365 дена;
     - `нов` — има една нарачка;
     - `редовен` — сите останати.

**Колони:**

| Колона | Значење |
| --- | --- |
| `customer_id`, `customer_name`, `email`, `city`, `country` | купувач |
| `registered_on`, `is_active` | регистрација и статус |
| `orders_count`, `cancelled_count` | нарачки и откажани |
| `total_spent`, `avg_order_value` | потрошено и просечна нарачка |
| `first_order`, `last_order`, `days_since_last_order` | активност |
| `returns_count`, `reviews_count`, `support_tickets` | постпродажба |
| `segment` | VIP / редовен / нов / неактивен / без нарачка |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_customer_overview WHERE customer_id = 42;
SELECT segment, count(*), round(avg(total_spent)) FROM v_customer_overview GROUP BY segment;
```

**Пример излез** (5%, PostgreSQL 16):

```text
 segment     | customers | avg_spent | avg_orders
 редовен     |     31228 |    172891 |        7.6
 VIP         |      6136 |    863482 |       31.3
 без нарачка |      5143 |         0 |        0.0
 нов         |      4357 |     25079 |        1.0
 неактивен   |      3136 |    128717 |        5.3
```

### 5.8 `v_return_requests` (Член 3 — Постпродажба)

**Намена:** Екранот на вработените што обработуваат враќања: сè што им треба за да одлучат за барањето.

**Табели:** `returns`, `order_item`, `orders`, `customer`, `product`, `shipping`, `employee`, `serial_number`

**Како работи:**

1. Почнува од **`returns`**, по еден ред по барање.
2. **`JOIN order_item`** е ставката што се враќа: цена при купување, производ, нарачка.
3. **`JOIN orders` → `JOIN customer`** е купувачот, со email. **`JOIN product`** е името на производот.
4. **`LEFT JOIN shipping`** е датумот на достава, за проверка дали барањето е во рокот.
5. **`LEFT JOIN employee`** е вработениот што го обработил барањето. `LEFT` е затоа што новите барања уште немаат вработен.
6. **Подпрашање `sn`**: сериските броеви на сите парчиња од ставката, споени во еден текст (`string_agg`). Се обработуваат само ставките што имаат враќање (`IN (SELECT order_item_id FROM returns)`), за да не се читаат милиони сериски броеви.
7. **Пресметки:**
   - `refund_amount` = количина × цена при купување;
   - `days_after_delivery` = датум на барање − датум на достава;
   - `hours_to_resolve` = време од барањето до решавањето, во часови.

**Колони:**

| Колона | Значење |
| --- | --- |
| `return_id`, `requested_on`, `status`, `reason`, `quantity` | барање |
| `order_id`, `order_item_id`, `product_name`, `unit_price` | што се враќа |
| `refund_amount` | износ за враќање |
| `serial_codes` | сериски броеви на парчињата |
| `customer_id`, `customer_name`, `customer_email` | купувач |
| `delivered_date`, `days_after_delivery` | проверка на рокот |
| `handled_by`, `resolved_at`, `hours_to_resolve` | обработка |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_return_requests WHERE status IN ('requested', 'approved') ORDER BY requested_on;   -- отворени барања
```

**Пример излез** (5%, PostgreSQL 16):

```text
 return_id | requested_on | status   | reason                           | product_name                              | refund_amount | serial_codes                             | days_after_delivery
      5272 | 2026-08-31   | approved | Погрешен производ испратен       | AMD Ryzen 5 C8683 7600X                   |       6990.00 | AMD-2026-0000590595                      |                  10
      5323 | 2026-09-02   | approved | Дефект по неколку дена користење | Lenovo Legion 5 D9481 16GB/512GB RTX 4060 |      68890.00 | LEN-2026-0000595172, LEN-2026-0000595173 |                   1
```

### 5.9 `v_support_workload` (Член 3 — Администрација)

**Намена:** Табла за менаџерот на корисничката поддршка: кој вработен колку пријави има и колку брзо ги решава.

**Табели:** `employee`, `employee_role`, `role`, `customer_support_report`

**Како работи:**

1. **`employee` → `employee_role` → `role`** со услов `ro.role = 'Корисничка поддршка'` ги задржува само вработените со таа улога.
2. **`LEFT JOIN customer_support_report`**: сите пријави на секој вработен. `LEFT` е за да се прикаже и вработен без ниту една пријава.
3. **`GROUP BY` по вработен**, а со `FILTER` во истиот ред се бројат: вкупно пријави, отворени (`NOT issue_solved`), решени (`issue_solved`) и пријави во последните 30 дена.
4. **Пресметки:**
   - `order_related_pct`: % пријави поврзани со нарачка. `count(t.order_id)` ги брои само тие со `order_id`, а `CASE` спречува делење со 0;
   - `avg_hours_to_resolve`: просечно време до решение, во часови (`extract(epoch …)` дава секунди, / 3600 = часови);
   - `median_hours_to_resolve`: медијана со `percentile_cont(0.5) WITHIN GROUP` — средната вредност кога времињата се подредени. Подобра е од просекот кога има неколку многу долги случаи.

**Колони:**

| Колона | Значење |
| --- | --- |
| `employee_id`, `employee_name`, `is_active` | вработен |
| `tickets_total`, `tickets_open`, `tickets_solved` | пријави |
| `tickets_last_30_days` | пријави во последните 30 дена |
| `order_related_pct` | % поврзани со нарачка |
| `avg_hours_to_resolve`, `median_hours_to_resolve` | брзина на решавање |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_support_workload ORDER BY tickets_solved DESC;
SELECT * FROM v_support_workload ORDER BY tickets_open DESC;
```

**Пример излез** (5%, PostgreSQL 16):

```text
 employee_name     | tickets_total | tickets_open | tickets_solved | order_related_pct | avg_hours_to_resolve | median_hours_to_resolve
 Павле Наумов      |            99 |           14 |             85 |              62.6 |                 61.2 |                    53.3
 Габриел Апостолов |            94 |           12 |             82 |              59.6 |                 64.3 |                    56.4
 Василка Пенева    |            88 |            9 |             79 |              62.5 |                 67.5 |                    54.8
```

### 5.10 Белешка за Фаза 3

Погледите се напишани како што ги бара апликацијата, без дополнителни индекси (во DDL има само индекси за PK и UNIQUE). Неколку ќе бидат бавни на полниот обем и се природни кандидати за оптимизација:

- `v_monthly_sales_by_category` и `v_customer_overview` агрегираат низ 10M+ редици;
- `v_order_details` бара ставки и рати по `order_id`;
- `v_warehouse_stock` и `v_product_catalog` бројат сериски броеви по производ.

Мерењата пред и по додавањето индекси ќе бидат во [`03_optimizacija.md`](03_optimizacija.md).

## 6. Погледи — верзија 2 (поедноставени)

Покрај погледите од делот 5, направена е **втора, поедноставена верзија**: 9 погледи, по 3 за член. Секој поглед е еден чест екран или извештај во апликацијата и користи само основни SQL конструкции: `JOIN`, `LEFT JOIN`, `WHERE`, `GROUP BY` и агрегатни функции (`count`, `sum`, `avg`). **Не се користат** `UNION ALL`, `CASE`, `coalesce`, прозорски функции (`OVER`), CTE и `LATERAL`.

Погледите од делот 5 остануваат непроменети. Двете верзии имаат различни имиња, па можат да постојат истовремено во базата.

**Фајлови:**

- [`02_views/v2/v_member1.sql`](../02_views/v2/v_member1.sql), [`v_member2.sql`](../02_views/v2/v_member2.sql), [`v_member3.sql`](../02_views/v2/v_member3.sql) ги креираат погледите;
- [`02_views/v2/test_views.sql`](../02_views/v2/test_views.sql) пушта по едно реално прашање за секој поглед.

**Извршување:**

```bash
for f in 02_views/v2/v_member1.sql 02_views/v2/v_member2.sql 02_views/v2/v_member3.sql; do
  psql -U postgres -h localhost -d tech_shop -v ON_ERROR_STOP=1 -f "$f"
done
psql -U postgres -h localhost -d tech_shop -f 02_views/v2/test_views.sql
```

> Примерите за излез се од проба на **5% од обемот** (PostgreSQL 16).

### Преглед

| # | Поглед | Член | Каде се користи | SQL |
| --- | --- | --- | --- | --- |
| 1 | `v_product_list` | 1 — Каталог | листа на производи | `JOIN`, `LEFT JOIN`, `WHERE` |
| 2 | `v_promotion_prices` | 1 — Каталог | страница „Акции“ | `JOIN`, пресметка, логички израз |
| 3 | `v_stock_by_warehouse` | 1 — Магацин | залиха по магацин | `JOIN`, `WHERE`, `GROUP BY`, `count` |
| 4 | `v_order_summary` | 2 — Нарачки | „Мои нарачки“, екран за нарачка | `JOIN`, `LEFT JOIN` |
| 5 | `v_order_lines` | 2 — Нарачки | сметка / ставки | `JOIN`, пресметка |
| 6 | `v_daily_sales` | 2 — Нарачки | извештај за продажба | `WHERE`, `GROUP BY`, `count`/`sum`/`avg` |
| 7 | `v_customer_addresses` | 3 — Купувачи | избор на адреса при плаќање | `JOIN` преку M:N табела |
| 8 | `v_product_reviews` | 3 — Постпродажба | рецензии на производ | 4 `JOIN` |
| 9 | `v_open_support_tickets` | 3 — Поддршка | работна листа за поддршка | `JOIN`, `LEFT JOIN`, `WHERE`, разлика во датуми |

### 6.1 `v_product_list` (Член 1 — Каталог)

**Намена:** Листа на активни производи со категорија и главна категорија. Од неа апликацијата ги прикажува производите во категорија и ги филтрира по производител или цена.

**Табели:** `product`, `category` (×2)

**Како работи:**

1. `product` се спојува со неговата категорија (`JOIN category c`).
2. `LEFT JOIN category pc` е родителот на категоријата. `LEFT` е затоа што главните категории немаат родител, па таму колоната е празна.
3. `WHERE p.is_active` ги прикажува само производите што се продаваат.

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_product_list WHERE category_name = 'SSD дискови' ORDER BY price;
```

**Пример излез** (5%, PostgreSQL 16):

```text
 product_id |       product_name       | manufacturer |  price  | category_name |  parent_category_name   
------------+--------------------------+--------------+---------+---------------+-------------------------
       2973 | Kingston NV2 E3373 500GB | Kingston     | 2190.00 | SSD дискови   | Компјутерски компоненти
       4509 | Kingston NV2 F8109 1TB   | Kingston     | 2390.00 | SSD дискови   | Компјутерски компоненти
       2077 | Kingston NV2 81377 500GB | Kingston     | 2390.00 | SSD дискови   | Компјутерски компоненти
       3293 | Kingston NV2 CA693 2TB   | Kingston     | 2390.00 | SSD дискови   | Компјутерски компоненти
        285 | Kingston NV2 0E385 500GB | Kingston     | 2490.00 | SSD дискови   | Компјутерски компоненти
```

### 6.2 `v_promotion_prices` (Член 1 — Каталог)

**Намена:** Сите акции со пресметана цена по попуст. Се користи за страницата „Акции“ и за проверка на попустите од страна на вработените.

**Табели:** `promotion`, `product`

**Како работи:**

1. Секоја акција се спојува со производот за да се добијат името и редовната цена.
2. `discounted_price` = цена × (1 − процент / 100), заокружено на 2 децимали.
3. `active_now` е логички израз (`current_date BETWEEN start_date AND end_date`): `true` ако акцијата важи денес. Не е потребен `CASE`, бидејќи самата споредба враќа `true`/`false`.

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_promotion_prices WHERE active_now;   -- акции што важат денес
```

**Пример излез** (5%, PostgreSQL 16):

```text
             product_name             | regular_price | percent | discounted_price | start_date |  end_date  | active_now 
--------------------------------------+---------------+---------+------------------+------------+------------+------------
 Dell Latitude 5540 E7810 i7/32GB/1TB |      64990.00 |   20.00 |         51992.00 | 2026-10-08 | 2026-10-22 | f
 Razer BlackWidow 07835 V4            |       5890.00 |   12.00 |          5183.20 | 2026-10-08 | 2026-10-21 | f
 Sony WH-1000XM BC316 XM4             |      11890.00 |   18.00 |          9749.80 | 2026-10-07 | 2026-10-17 | f
 Kingston NV2 A9301 2TB               |       5690.00 |   10.00 |          5121.00 | 2026-10-07 | 2026-10-15 | f
 Anker Nano 88470 30W                 |       1290.00 |    9.00 |          1173.90 | 2026-10-07 | 2026-10-13 | f
```

### 6.3 `v_stock_by_warehouse` (Член 1 — Магацин)

**Намена:** Колку парчиња од секој производ има на залиха во секој магацин. Се користи за проверка дали производ може да се испорача и од кој магацин.

**Табели:** `serial_number`, `warehouse`, `product`

**Како работи:**

1. Секое парче е еден ред во `serial_number`. `WHERE s.status = 'in_stock'` ги задржува само парчињата на залиха.
2. `JOIN warehouse` и `JOIN product` ги додаваат имињата.
3. `GROUP BY` магацин и производ, а `count(*)` го дава бројот на парчиња.

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_stock_by_warehouse WHERE product_id = 42;   -- каде има од производот
```

**Пример излез** (5%, PostgreSQL 16):

```text
    warehouse_name    |      product_name      | units_in_stock 
----------------------+------------------------+----------------
 Скопје 1 — централен | AMD Ryzen 5 14623 7600 |              1
 Скопје 1 — централен | AMD Ryzen 5 1F483 7600 |              1
 Скопје 1 — централен | AMD Ryzen 5 22691 7600 |              1
 Скопје 1 — централен | AMD Ryzen 5 24115 7600 |              1
 Скопје 1 — централен | AMD Ryzen 5 41815 7600 |              1
```

### 6.4 `v_order_summary` (Член 2 — Нарачки)

**Намена:** Заглавие на нарачката: купувач, адреса за достава, плаќање и пратка на едно место. Се користи за „Мои нарачки“ и за екранот на вработените.

**Табели:** `orders`, `customer`, `address`, `shipping`

**Како работи:**

1. `JOIN customer` го дава купувачот, а `JOIN address` адресата на која се испорачува нарачката.
2. `LEFT JOIN shipping` ги дава статусот, курирот и tracking бројот. `LEFT` е затоа што откажаните и неплатените нарачки немаат пратка; таму колоните се празни.

**SQL:**

```sql
CREATE VIEW v_order_summary AS
SELECT o.order_id,
       o.date_ordered,
       o.status,
       o.amount,
       o.method_payment,
       o.date_paid,
       cu.customer_id,
       cu.name || ' ' || cu.surname AS customer_name,
       cu.email,
       a.street,
       a.number,
       a.city,
       a.country,
       sh.status          AS shipping_status,
       sh.carrier,
       sh.tracking_number,
       sh.delivered_date
FROM orders o
JOIN customer cu      ON cu.customer_id = o.customer_id
JOIN address a        ON a.address_id = o.address_id
LEFT JOIN shipping sh ON sh.shipping_id = o.shipping_id;
```

**Користење:**

```sql
SELECT * FROM v_order_summary WHERE customer_id = 42 ORDER BY date_ordered DESC;
```

**Пример излез** (5%, PostgreSQL 16):

```text
 order_id | date_ordered | status  |  amount  |  method_payment  |    customer_name     |           city           | shipping_status |       carrier       
----------+--------------+---------+----------+------------------+----------------------+--------------------------+-----------------+---------------------
   501035 | 2026-09-30   | pending |  7990.00 | cash_on_delivery | Emanuel Waltl        | Drosendorf-Zissersdorf 1 | preparing       | Пошта на Македонија
   501034 | 2026-09-30   | paid    | 10190.00 | card             | Glauco Montalbán     | Alicante                 | preparing       | Пошта на Македонија
   501033 | 2026-09-30   | paid    |  7790.00 | card             | Leon Papak           | Kutina                   | preparing       | Пошта на Македонија
   501032 | 2026-09-30   | pending | 72570.00 | card             | Giuseppina Gilardoni | Volturara Appula         |                 | 
   501031 | 2026-09-30   | pending | 17090.00 | cash_on_delivery | David Keller         | Staciefurt               | preparing       | Пошта на Македонија
```

### 6.5 `v_order_lines` (Член 2 — Нарачки)

**Намена:** Ставките на нарачката со производ, категорија и износ по ставка. Тоа е содржината на сметката/фактурата.

**Табели:** `order_item`, `product`, `category`

**Како работи:**

1. Секоја ставка се спојува со производот и неговата категорија.
2. `unit_price` е цената **во моментот на купување** (од `order_item`), не тековната цена на производот.
3. `line_total` = количина × цена.

**SQL:**

```sql
CREATE VIEW v_order_lines AS
SELECT oi.order_item_id,
       oi.order_id,
       p.product_id,
       p.name                      AS product_name,
       c.name                      AS category_name,
       oi.quantity,
       oi.unit_price,
       oi.quantity * oi.unit_price AS line_total,
       oi.status
FROM order_item oi
JOIN product p  ON p.product_id = oi.product_id
JOIN category c ON c.category_id = p.category_id;
```

**Користење:**

```sql
SELECT * FROM v_order_lines WHERE order_id = 123456;
```

**Пример излез** (5%, PostgreSQL 16):

```text
 order_id |            product_name            | quantity | unit_price | line_total 
----------+------------------------------------+----------+------------+------------
   501032 | MSI PRO 74173 H610M                |        2 |    7290.00 |   14580.00
   501032 | HP ProBook 450 7D793 i5/16GB/512GB |        1 |   57990.00 |   57990.00
```

### 6.6 `v_daily_sales` (Член 2 — Нарачки)

**Намена:** Продажба по ден: број на нарачки, приход, просечна нарачка и број на купувачи. Основа за дневен/месечен извештај и графикон.

**Табели:** `orders`

**Како работи:**

1. `WHERE o.status <> 'cancelled'` ги исклучува откажаните нарачки.
2. `GROUP BY o.date_ordered::date` ги групира нарачките по ден (времето се отстранува).
3. `count(*)`, `sum`, `avg` и `count(DISTINCT customer_id)` ги даваат бројките за денот.

**SQL:**

```sql
CREATE VIEW v_daily_sales AS
SELECT o.date_ordered::date        AS day,
       count(*)                    AS orders,
       sum(o.amount)               AS revenue,
       round(avg(o.amount), 2)     AS avg_order_value,
       count(DISTINCT o.customer_id) AS customers
FROM orders o
WHERE o.status <> 'cancelled'
GROUP BY o.date_ordered::date;
```

**Користење:**

```sql
SELECT * FROM v_daily_sales WHERE day >= '2025-11-01' AND day < '2025-12-01' ORDER BY day;
```

**Пример излез** (5%, PostgreSQL 16):

```text
    day     | orders |   revenue   | avg_order_value | customers 
------------+--------+-------------+-----------------+-----------
 2025-12-01 |   1425 | 33091929.70 |        23222.41 |      1406
 2025-11-26 |   1394 | 32713950.10 |        23467.68 |      1367
 2025-11-30 |   1402 | 32302373.30 |        23040.21 |      1379
 2025-11-28 |   1381 | 31709305.00 |        22961.12 |      1351
 2025-11-27 |   1393 | 31314566.30 |        22479.95 |      1366
```

### 6.7 `v_customer_addresses` (Член 3 — Купувачи)

**Намена:** Сите адреси на секој купувач, со контакт податоци. Се користи при плаќање, кога купувачот бира адреса за достава.

**Табели:** `customer`, `address_customer`, `address`

**Како работи:**

1. `address_customer` е врската M:N меѓу купувач и адреса.
2. Двата `JOIN` даваат по еден ред за секоја адреса на купувачот; купувач со две адреси има два реда.

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_customer_addresses WHERE customer_id = 42;
```

**Пример излез** (5%, PostgreSQL 16):

```text
 customer_id |  customer_name   |      street      | number |        city        |  country  
-------------+------------------+------------------+--------+--------------------+-----------
          49 | Greca Gremese    | Canale Bocelli   | 136    | Pellare            | Italy
          49 | Greca Gremese    | Strada Ernesto   | 50     | Pizzo              | Italy
          77 | Лидија Танческа  | Наум Охридски    | 62     | Неготино           | Macedonia
          77 | Лидија Танческа  | Георги Димитров  | 44     | Скопје             | Macedonia
         126 | Nicolò Nicolucci | Borgo Soprano    | 144    | Colognola Al Piano | Italy
         126 | Nicolò Nicolucci | Canale Gianpaolo | 45     | Volturara Appula   | Italy
```

### 6.8 `v_product_reviews` (Член 3 — Постпродажба)

**Намена:** Рецензиите со производот и името на купувачот. Се прикажуваат на страницата на производот; од нив лесно се пресметува просечна оценка.

**Табели:** `review`, `order_item`, `product`, `orders`, `customer`

**Како работи:**

1. Рецензијата е врзана за купена ставка (`order_item`). Преку ставката се доаѓа до производот.
2. Преку `orders` се доаѓа до купувачот што ја напишал рецензијата.
3. Така се гарантира дека секоја рецензија е од вистински купувач.

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_product_reviews WHERE product_id = 42 ORDER BY review_date DESC;
SELECT product_name, round(avg(rating), 2), count(*) FROM v_product_reviews GROUP BY product_id, product_name;
```

**Пример излез** (5%, PostgreSQL 16):

```text
           product_name           | avg_rating | reviews 
----------------------------------+------------+---------
 Samsung Crystal UHD 8C979 55"    |       4.38 |      24
 Corsair RM 91387 750W            |       4.36 |      22
 AMD Ryzen 7 BA176 7800X3D        |       4.35 |      46
 HyperX Cloud 1A317 II            |       4.32 |      37
 Xiaomi Power Bank D1474 10000mAh |       4.29 |      31
```

### 6.9 `v_open_support_tickets` (Член 3 — Поддршка)

**Намена:** Нерешените пријави до поддршката, со купувачот за контакт и одговорниот вработен. Работна листа за тимот за поддршка.

**Табели:** `customer_support_report`, `customer`, `employee`

**Како работи:**

1. `WHERE NOT t.issue_solved` ги задржува само отворените пријави.
2. `JOIN customer` го дава купувачот со email и телефон.
3. `LEFT JOIN employee` го дава вработениот. `LEFT` е затоа што пријавата може уште да нема доделен вработен.
4. `days_open` = денес − датум на пријавата.

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_open_support_tickets ORDER BY reported_at;   -- најстарите први
```

**Пример излез** (5%, PostgreSQL 16):

```text
 report_id | reported_at | days_open |  customer_name  | assigned_employee  |                 complaint                  
-----------+-------------+-----------+-----------------+--------------------+--------------------------------------------
         1 | 2021-01-09  |      2151 | Manolo Narváez  | Симона Радевска    | Добив погрешен производ.
         6 | 2021-02-10  |      2119 | Calisto Valdés  | Кристина Тричкоска | Фактурата за нарачката не е точна.
         7 | 2021-02-12  |      2117 | Agnolo Eco      | Кирил Наковски     | Нарачката доцни повеќе од очекуваното.
      1544 | 2021-03-12  |      2089 | Dragica Jüttner | Арсен Горјановски  | Како да ги изменам податоците на профилот?
        31 | 2021-05-15  |      2025 | Elodia Conde    | Милан Зафироски    | Курирот не ме контактираше пред доставата.
```
