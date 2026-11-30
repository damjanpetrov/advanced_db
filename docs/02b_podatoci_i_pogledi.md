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

Направени се **9 погледи, по 3 за секој член**, според модулите од поделбата. Секој поглед е екран или извештај што апликацијата навистина би го користела. Секој член има **еден посложен** поглед и **два поедноставни**.

Се користат само операциите од референтниот документ со погледи (`querries.txt`):

- `SELECT` со алијаси и спојување текст со `||`;
- `JOIN` и `LEFT JOIN`, вклучително дополнителни услови во `ON`;
- `WHERE` со `=`, `<>`, `<`, `>=`, `IS NULL`, `AND`;
- подпрашање во `FROM` со `GROUP BY` и агрегатни функции (`sum`, `count`);
- `WITH RECURSIVE` со `UNION ALL` (дрво на категории);
- аритметика (`*`, `-`, `/`) и претворање тип (`::date`, `::text`).

Не се користат `CASE`, `coalesce`, прозорски функции (`OVER`), `LATERAL`, `FILTER` и корелирани подпрашања. Кога поврзан податок го нема (`LEFT JOIN`), колоната е празна (NULL).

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
> Погледите што зависат од време користат `current_date` („денес“). Податоците завршуваат на **30.09.2026**, па „доспеани рати“ и „акција денес“ зависат од денот кога се пушта прашањето.

### Преглед

| # | Поглед | Член | Тип | Каде се користи | SQL |
| --- | --- | --- | --- | --- | --- |
| 1 | `v_category_tree` | 1 — Каталог | посложен | мени и breadcrumb | `WITH RECURSIVE` + `UNION ALL`, `JOIN`, подпрашање во FROM со `GROUP BY` |
| 2 | `v_product_catalog` | 1 — Каталог | поедноставен | листа на производи | `JOIN`, `LEFT JOIN` со дополнителни услови во `ON`, аритметика |
| 3 | `v_warehouse_stock` | 1 — Магацин | поедноставен | залиха по магацин | подпрашање во FROM со `GROUP BY`, `JOIN` |
| 4 | `v_order_details` | 2 — Нарачки | посложен | „Детали за нарачка“, „Мои нарачки“ | 3 подпрашања во FROM со `GROUP BY`, `JOIN`/`LEFT JOIN`, `IS NULL`, `||` |
| 5 | `v_order_items` | 2 — Нарачки | поедноставен | сметка / ставки | `JOIN`, аритметика |
| 6 | `v_overdue_installments` | 2 — Плаќање | поедноставен | листа за наплата | `JOIN`, `WHERE` со `IS NULL`, разлика во датуми |
| 7 | `v_customer_overview` | 3 — Купувачи | посложен | CRM профил на купувач | 3 подпрашања во FROM со `GROUP BY`, `LEFT JOIN` |
| 8 | `v_return_requests` | 3 — Постпродажба | поедноставен | обработка на враќања | `JOIN`/`LEFT JOIN`, аритметика |
| 9 | `v_employee_permissions` | 3 — Администрација | поедноставен | улоги и дозволи | `JOIN` низ две M:N врски |

**Општо правило:** `JOIN` се користи кога поврзаниот податок **мора** да постои (секоја нарачка има купувач). `LEFT JOIN` се користи кога **може да го нема** (пратка, акција, рати); тогаш колоната е празна.

### 5.1 `v_category_tree` (Член 1 — Каталог, посложен)

**Намена:** Мени со категории во продавницата и „патека“ (breadcrumb) над производот, на пр. *Додатоци > Полначи*.

**Табели:** `category` (×2), `product`

**Како работи:**

1. **`WITH RECURSIVE tree`** ја гради хиерархијата (како `view_category_tree` во референтниот документ):
   - првиот дел ги зема главните категории (`parent_category_id IS NULL`), со `depth = 0`, патека = името и `root_id` = нивниот ID;
   - вториот дел, по `UNION ALL`, за секоја веќе најдена категорија ги наоѓа нејзините деца (`JOIN tree t ON t.category_id = c.parent_category_id`). Длабочината е +1, патеката е `патека || ' > ' || име`, а `root_id` се пренесува од родителот;
   - PostgreSQL го повторува вториот дел сè додека наоѓа нови деца, па погледот работи за произволен број нивоа.
2. **`JOIN category r`** на `root_id` го дава името на главната категорија.
3. **`LEFT JOIN` на подпрашање во FROM** (`pc`): ги групира активните производи по категорија (`GROUP BY category_id`, `count(*)`). `LEFT` е затоа што главните категории немаат директни производи; таму колоната е празна.

**Колони:**

| Колона | Значење |
| --- | --- |
| `category_id`, `parent_category_id` | ID на категоријата и на родителот |
| `category_name` | име |
| `depth` | 0 = главна`, `1 = подкатегорија |
| `path` | патека од врвот |
| `root_category_id`, `root_category` | главната категорија |
| `active_products` | активни производи во категоријата (празно = нема) |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_category_tree ORDER BY path;
SELECT * FROM v_category_tree WHERE category_id = 85;   -- патека за една категорија
```

**Пример излез** (5%, PostgreSQL 16):

```text
 category_id |      category_name      | depth |                  path                  |      root_category      | active_products 
-------------+-------------------------+-------+----------------------------------------+-------------------------+-----------------
           8 | Додатоци                |     0 | Додатоци                               | Додатоци                |                
          85 | Power bank              |     1 | Додатоци > Power bank                  | Додатоци                |             138
          81 | Кабли и адаптери        |     1 | Додатоци > Кабли и адаптери            | Додатоци                |             142
          84 | Мемориски картички      |     1 | Додатоци > Мемориски картички          | Додатоци                |              70
          82 | Полначи                 |     1 | Додатоци > Полначи                     | Додатоци                |             140
```

### 5.2 `v_product_catalog` (Член 1 — Каталог, поедноставен)

**Намена:** Листа на производи во продавницата, со категорија, главна категорија и акција ако важи денес.

**Табели:** `product`, `category` (×2), `promotion`

**Како работи:**

1. Почнува од **`product`**; `WHERE p.is_active = TRUE` ги зема само производите што се продаваат.
2. **`JOIN category c`** е категоријата на производот. **`LEFT JOIN category parent`** е нејзиниот родител; `LEFT` е затоа што главните категории немаат родител.
3. **`LEFT JOIN promotion`** со дополнителни услови во `ON` (како во референтниот `view_employee_current_warehouse`): акцијата се зема само ако `start_date <= current_date` и `end_date >= current_date`.
4. `promo_price` = цена − цена × процент / 100. Ако нема акција, `promo_percent` и `promo_price` се празни, а важи `regular_price`.

**Колони:**

| Колона | Значење |
| --- | --- |
| `product_id`, `product_name`, `manufacturer` | производ |
| `category_name`, `parent_category_name` | подкатегорија и главна категорија |
| `regular_price` | тековна цена |
| `promo_percent`, `promo_price` | попуст и цена со попуст денес (празно ако нема акција) |
| `available_since` | од кога е во продажба |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_product_catalog WHERE category_name = 'Gaming лаптопи' ORDER BY regular_price;
SELECT * FROM v_product_catalog WHERE promo_percent IS NOT NULL;   -- производи на акција денес
```

**Пример излез** (5%, PostgreSQL 16):

```text
 product_id |              product_name              | parent_category_name | regular_price | promo_percent | promo_price 
------------+----------------------------------------+----------------------+---------------+---------------+-------------
       2435 | Acer Nitro 5 B1735 16GB/512GB RTX 4050 | Лаптопи              |      38590.00 |               |            
       2627 | Acer Nitro 5 4D927 8GB/512GB RTX 3050  | Лаптопи              |      44690.00 |               |            
       1667 | Acer Nitro 5 15867 8GB/512GB RTX 3050  | Лаптопи              |      46690.00 |               |            
       1730 | MSI Katana 85930 16GB/1TB RTX 4060     | Лаптопи              |      48090.00 |               |            
       2819 | Acer Nitro 5 28219 16GB/512GB RTX 4050 | Лаптопи              |      48390.00 |               |
```

### 5.3 `v_warehouse_stock` (Член 1 — Магацин, поедноставен)

**Намена:** Колку парчиња од секој производ има на залиха во секој магацин и колку вреди залихата.

**Табели:** `serial_number`, `warehouse`, `product`

**Како работи:**

1. **Подпрашање во FROM** (`agg`, како `view_current_warehouse_stock` во референтниот документ): од `serial_number` ги зема парчињата со статус `in_stock`, ги групира по магацин и производ (`GROUP BY`) и ги брои (`count(*)`).
2. **`JOIN warehouse`** и **`JOIN product`** ги додаваат имињата и цената.
3. `stock_value` = парчиња × продажна цена.

**Колони:**

| Колона | Значење |
| --- | --- |
| `warehouse_id`, `warehouse_name`, `city` | магацин |
| `product_id`, `product_name` | производ |
| `units_in_stock` | парчиња на залиха |
| `unit_price` | продажна цена |
| `stock_value` | вредност на залихата |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_warehouse_stock WHERE warehouse_id = 1 ORDER BY stock_value DESC;
SELECT * FROM v_warehouse_stock WHERE product_id = 42;   -- каде има од производот
```

**Пример излез** (5%, PostgreSQL 16):

```text
    warehouse_name    |               product_name                | units_in_stock | unit_price | stock_value 
----------------------+-------------------------------------------+----------------+------------+-------------
 Скопје 1 — централен | Lenovo Legion 5 01413 32GB/1TB RTX 4070   |             12 |  101990.00 |  1223880.00
 Скопје 1 — централен | LG OLED 09596 55"                         |              8 |  135590.00 |  1084720.00
 Скопје 1 — централен | Lenovo Legion 5 63405 16GB/512GB RTX 4060 |              9 |  119390.00 |  1074510.00
 Скопје 1 — централен | Lenovo Legion 5 F4665 16GB/512GB RTX 4060 |              9 |  115690.00 |  1041210.00
 Скопје 1 — централен | LG OLED 5C452 65"                         |              9 |  106990.00 |   962910.00
```

### 5.4 `v_order_details` (Член 2 — Нарачки, посложен)

**Намена:** Екранот „Детали за нарачка“ во администрацијата и „Мои нарачки“ кај купувачот.

**Табели:** `orders`, `customer`, `address`, `shipping`, `order_item`, `installments`

**Како работи:**

1. Почнува од **`orders`**, по еден ред по нарачка. **`JOIN customer`** дава име и email на купувачот.
2. **`JOIN address`** ја зема адресата на која се испорачува нарачката и ја спојува во еден текст со `||`.
3. **`LEFT JOIN shipping`**: статус, курир, tracking број, датуми. `LEFT` е затоа што откажаните и неплатените нарачки немаат пратка.
4. **Три подпрашања во FROM**, секое групирано по `order_id`:
   - `it` (од `order_item`): број на ставки (`count(*)`) и парчиња (`sum(quantity)`). Секоја нарачка има ставки, па е `JOIN`;
   - `inst` (од `installments`): вкупен број рати;
   - `unpaid` (од `installments` со `WHERE paid_at IS NULL`): број на неплатени рати и преостанат долг (`sum(amount)`).
5. `inst` и `unpaid` се со **`LEFT JOIN`**, бидејќи повеќето нарачки немаат рати. Тогаш колоните се празни.

**Колони:**

| Колона | Значење |
| --- | --- |
| `order_id`, `date_ordered`, `order_status` | нарачка |
| `customer_id`, `customer_name`, `customer_email` | купувач |
| `delivery_address` | адреса за достава во еден текст |
| `method_payment`, `date_paid`, `amount` | плаќање |
| `item_lines`, `units` | број на ставки и парчиња |
| `shipping_status`, `carrier`, `tracking_number`, `shipped_date`, `delivered_date` | пратка |
| `installments_total`, `installments_unpaid`, `amount_outstanding` | рати: вкупно`, `неплатени`, `преостанат долг (празно ако нема) |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_order_details WHERE order_id = 123456;
SELECT * FROM v_order_details WHERE customer_id = 42 ORDER BY date_ordered DESC;   -- „Мои нарачки“
```

**Пример излез** (5%, PostgreSQL 16):

```text
 order_id | date_ordered | order_status | customer_name  |          delivery_address          |  amount  | item_lines | units | shipping_status | installments_total | installments_unpaid | amount_outstanding 
----------+--------------+--------------+----------------+------------------------------------+----------+------------+-------+-----------------+--------------------+---------------------+--------------------
   500934 | 2026-09-30   | paid         | Melina Taccola | Viale Veronica 113, Pellare, Italy | 59990.00 |          1 |     1 | preparing       |                 12 |                  12 |           59990.00
```

### 5.5 `v_order_items` (Член 2 — Нарачки, поедноставен)

**Намена:** Ставките на нарачката со производ, категорија и износ по ставка, т.е. сметката.

**Табели:** `order_item`, `orders`, `product`, `category`

**Како работи:**

1. Секоја ставка се спојува со нарачката (датум), производот и неговата категорија.
2. `unit_price` е цената **во моментот на купување** (од `order_item`), не тековната цена на производот.
3. `line_total` = количина × цена.

**Колони:**

| Колона | Значење |
| --- | --- |
| `order_item_id`, `order_id`, `date_ordered` | ставка и нарачка |
| `product_id`, `product_name`, `category_name` | производ |
| `quantity`, `unit_price`, `line_total` | количина`, `цена при купување`, `износ |
| `status` | статус на ставката |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_order_items WHERE order_id = 123456;
SELECT category_name, sum(line_total) FROM v_order_items WHERE date_ordered >= '2025-11-01' AND date_ordered < '2025-12-01' GROUP BY category_name;
```

**Пример излез** (5%, PostgreSQL 16):

```text
 order_id |            product_name            | category_name  | quantity | unit_price | line_total 
----------+------------------------------------+----------------+----------+------------+------------
   501032 | MSI PRO 74173 H610M                | Матични плочи  |        2 |    7290.00 |   14580.00
   501032 | HP ProBook 450 7D793 i5/16GB/512GB | Бизнис лаптопи |        1 |   57990.00 |   57990.00
```

### 5.6 `v_overdue_installments` (Член 2 — Плаќање, поедноставен)

**Намена:** Листа за финансии: рати што не се платени, а рокот им поминал, со купувачот за контакт.

**Табели:** `installments`, `orders`, `customer`

**Како работи:**

1. Почнува од **`installments`**. `WHERE paid_at IS NULL AND due_date < current_date` ги задржува само неплатените рати со поминат рок.
2. **`JOIN orders` → `JOIN customer`**: купувачот со email и телефон.
3. `days_overdue` = денес − рок.

**Колони:**

| Колона | Значење |
| --- | --- |
| `installment_id`, `order_id`, `installment_no` | рата |
| `bank`, `amount`, `due_date` | банка`, `износ`, `рок |
| `days_overdue` | денови доцнење |
| `customer_id`, `customer_name`, `email`, `phone` | купувач за контакт |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_overdue_installments ORDER BY days_overdue DESC;
SELECT * FROM v_overdue_installments WHERE customer_id = 42;
```

**Пример излез** (5%, PostgreSQL 16):

```text
 installment_id | order_id | installment_no |      bank       |  amount  |  due_date  | days_overdue |  customer_name  
----------------+----------+----------------+-----------------+----------+------------+--------------+-----------------
            418 |     3207 |              1 | Силк Роуд Банка | 12595.00 | 2021-03-06 |         2095 | Elena Galijn
            727 |     5527 |              1 | Силк Роуд Банка |  2615.00 | 2021-04-02 |         2068 | Leyre Navarrete
            736 |     5645 |              1 | ПроКредит Банка |  6863.33 | 2021-04-03 |         2067 | Leyre Navarrete
            198 |     1338 |              3 | НЛБ Банка       |  1557.50 | 2021-04-16 |         2054 | Olimpia Roselló
            908 |     6724 |              2 | Шпаркасе Банка  | 43791.67 | 2021-05-13 |         2027 | Lovre Tudor
```

### 5.7 `v_customer_overview` (Член 3 — Купувачи, посложен)

**Намена:** CRM профил: на поддршката и маркетингот им покажува кој е купувачот и колку купува.

**Табели:** `customer`, `address`, `orders`, `order_item`, `returns`, `customer_support_report`

**Како работи:**

1. Почнува од **`customer`**. `JOIN address` ја зема примарната адреса (`address_id = customer_id`) за град и држава.
2. **Три подпрашања во FROM**, секое групирано по `customer_id`:
   - `os` (од `orders` со `WHERE status <> 'cancelled'`): број на нарачки (`count(*)`) и вкупно потрошено (`sum(amount)`);
   - `rs` (`returns → order_item → orders`): број на враќања;
   - `sp` (од `customer_support_report`): број на пријави до поддршката.
3. Сите три се со **`LEFT JOIN`**, бидејќи купувачот може да нема нарачки, враќања или пријави. Тогаш колоната е празна.

**Колони:**

| Колона | Значење |
| --- | --- |
| `customer_id`, `customer_name`, `email`, `phone`, `city`, `country` | купувач |
| `registered_on`, `is_active` | регистрација и статус |
| `orders_count`, `total_spent` | неоткажани нарачки и потрошено |
| `returns_count` | враќања |
| `support_tickets` | пријави до поддршка |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_customer_overview WHERE customer_id = 42;
SELECT * FROM v_customer_overview WHERE total_spent > 500000 ORDER BY total_spent DESC;   -- најдобри купувачи
```

**Пример излез** (5%, PostgreSQL 16):

```text
 customer_id | customer_name  |   city   | country | orders_count | total_spent | returns_count | support_tickets 
-------------+----------------+----------+---------+--------------+-------------+---------------+-----------------
          42 | Jovita Galindo | Asturias | Spain   |           82 |  2125410.10 |             1 |
```

### 5.8 `v_return_requests` (Член 3 — Постпродажба, поедноставен)

**Намена:** Екранот на вработените што обработуваат враќања.

**Табели:** `returns`, `order_item`, `orders`, `customer`, `product`, `shipping`, `employee`

**Како работи:**

1. Почнува од **`returns`**, по еден ред по барање.
2. **`JOIN order_item`** е ставката што се враќа (цена при купување). Преку **`orders`** се стига до купувачот, а преку ставката до производот.
3. **`LEFT JOIN shipping`** го дава датумот на достава. `days_after_delivery` = датум на барањето − датум на доставата, за проверка на рокот од 14 дена.
4. **`LEFT JOIN employee`** е вработениот што го обработил барањето. `LEFT` е затоа што новите барања уште немаат вработен.
5. `refund_amount` = вратена количина × цена при купување.

**Колони:**

| Колона | Значење |
| --- | --- |
| `return_id`, `requested_on`, `status`, `reason`, `quantity` | барање |
| `order_id`, `order_item_id`, `product_name`, `unit_price` | што се враќа |
| `refund_amount` | износ за враќање |
| `customer_id`, `customer_name`, `customer_email` | купувач |
| `delivered_date`, `days_after_delivery` | проверка на рокот |
| `handled_by`, `resolved_at` | обработка |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_return_requests WHERE status IN ('requested', 'approved') ORDER BY requested_on;   -- отворени барања
```

**Пример излез** (5%, PostgreSQL 16):

```text
 return_id | requested_on |  status  |               product_name                | refund_amount |  customer_name  | days_after_delivery |    handled_by     
-----------+--------------+----------+-------------------------------------------+---------------+-----------------+---------------------+-------------------
      5272 | 2026-08-31   | approved | AMD Ryzen 5 C8683 7600X                   |       6990.00 | Mirjana Matana  |                  10 | Бранко Мартинов
      5299 | 2026-09-01   | approved | LG UltraGear 73570 24" FHD 144Hz          |      28890.00 | Jenny Mitschke  |                   9 | Јосиф Светиевски
      5292 | 2026-09-01   | approved | Lenovo Yoga Slim 7 02941 Ultra 7/16GB/1TB |      47690.00 | Sönke Henk      |                  10 | Цветанка Наумоска
      5302 | 2026-09-02   | approved | AMD Ryzen 5 96563 5600                    |       9890.00 | Antonio Sarabia |                   8 | Димка Шијаковска
      5323 | 2026-09-02   | approved | Lenovo Legion 5 D9481 16GB/512GB RTX 4060 |      68890.00 | Adamo Zarlino   |                   1 | Димка Шијаковска
```

### 5.9 `v_employee_permissions` (Член 3 — Администрација, поедноставен)

**Намена:** Што смее да прави секој вработен: улоги и дозволи. Апликацијата по ова проверува дали вработениот смее да изврши акција (на пр. `order.refund`).

**Табели:** `employee`, `employee_role`, `role`, `role_permission`, `permission`

**Како работи:**

1. **`employee` → `employee_role` → `role`**: улогите на вработениот (M:N).
2. **`role` → `role_permission` → `permission`**: дозволите на секоја улога (M:N).
3. Еден ред = вработен + улога + дозвола (како `view_employee_permissions` во референтниот документ).

**Колони:**

| Колона | Значење |
| --- | --- |
| `employee_id`, `employee_name`, `email`, `is_active` | вработен |
| `role` | улога |
| `permission`, `permission_description` | дозвола (код и опис) |

**SQL:**

```sql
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
```

**Користење:**

```sql
SELECT * FROM v_employee_permissions WHERE employee_id = 22;
SELECT * FROM v_employee_permissions WHERE employee_id = 22 AND permission = 'order.refund';   -- дали смее
```

**Пример излез** (5%, PostgreSQL 16):

```text
  employee_name   |     role      |     permission     
------------------+---------------+--------------------
 Влатко Србиноски | Администратор | customer.edit
 Влатко Србиноски | Администратор | customer.view
 Влатко Србиноски | Администратор | employee.manage
 Влатко Србиноски | Администратор | installment.manage
 Влатко Србиноски | Администратор | installment.view
```

### 5.10 Белешка за Фаза 3

Погледите се напишани како што ги бара апликацијата, без дополнителни индекси (во DDL има само индекси за PK и UNIQUE). Неколку ќе бидат бавни на полниот обем и се природни кандидати за оптимизација:

- `v_customer_overview` и `v_order_details` групираат низ 10M+ редици во подпрашањата; брзи се само кога условот (`customer_id`, `order_id`) може да се пренесе во подпрашањето и има индекс;
- `v_warehouse_stock` ги групира сите сериски броеви со статус `in_stock`;
- `v_overdue_installments` бара неплатени рати по рок.

Мерењата пред и по додавањето индекси ќе бидат во [`03_optimizacija.md`](03_optimizacija.md).

## 6. Погледи — верзија 2 (поедноставени)

Покрај погледите од делот 5, направена е **втора, поедноставена верзија**: 9 погледи, по 3 за член. Секој поглед е еден чест екран или извештај во апликацијата и користи само основни SQL конструкции: `JOIN`, `LEFT JOIN`, `WHERE`, `GROUP BY` и агрегатни функции (`count`, `sum`, `avg`). **Не се користат** `UNION ALL`, `CASE`, `coalesce`, прозорски функции (`OVER`), CTE и `LATERAL`.

Делот 5 е главната верзија. Двете верзии имаат различни имиња, па можат да постојат истовремено во базата.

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
