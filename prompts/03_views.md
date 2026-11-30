# Prompt 03 — Phase 2B: create and test the 9 views

Read CLAUDE.md first. The views are already written in `02_views/v_member1.sql`, `v_member2.sql`, `v_member3.sql` and were tested on PostgreSQL 16 with 5% data. They deliberately use only the operations from the mentor's reference views (no CASE, coalesce, FILTER, LATERAL, window functions). Do not redesign them; if something fails on PostgreSQL 18, make the minimal fix and explain it in a SQL comment.

All commands from the project root, with `-h localhost`.

1. Create the views in the test database:
   `for f in 02_views/v_member1.sql 02_views/v_member2.sql 02_views/v_member3.sql; do psql -U postgres -h localhost -d tech_shop_test -v ON_ERROR_STOP=1 -f "$f"; done`
2. Run `psql -U postgres -h localhost -d tech_shop_test -f 02_views/test_views.sql > 02_views/test_views_output.txt 2>&1`. All 9 queries must run without errors.
3. In `docs/02b_podatoci_i_pogledi.md`, section 5: replace each example output block (currently from the 5% PostgreSQL 16 run) with the matching rows from `02_views/test_views_output.txt`. Change the note above the overview table to say the examples are from `tech_shop_test` (1%, PostgreSQL 18) and add the run date. Keep the rest of the text.
4. Do NOT create the views in `tech_shop` yet (it has no data until the full load); the full-load prompt will do it.
5. Add an entry to `docs/CHANGELOG.md`. Commit.

Reply briefly: which views ran, any fixes, and the slowest query time from the output.
