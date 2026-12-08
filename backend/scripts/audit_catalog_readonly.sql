-- READ-ONLY catalog audit for the Boom Bala launch. Run by the DB owner against a
-- read-only connection (or a restored copy): psql "$READONLY_URL" -f audit_catalog_readonly.sql
-- Changes nothing. There is no brand column: the only separation between the
-- Boom Bala launch catalog and legacy StarKids/Shymkent rows is branches.is_active
-- and the data hanging off each branch. Do NOT delete rows; the owner deactivates
-- non-launch branches in the admin panel after reviewing this output.
\echo '== 1. Branches (what GET /branches returns = is_active rows). Mark each row: LAUNCH / NOT A LAUNCH BRANCH'
SELECT slug, name, city, address, is_active, display_order,
       (phone = '' ) AS no_phone, (working_hours = '') AS no_hours
FROM branches ORDER BY is_active DESC, display_order, slug;

\echo '== 2. Active branches with missing launch data (each must be 0 rows before release)'
SELECT b.slug,
       (SELECT count(*) FROM branch_ticket_items t WHERE t.branch_id = b.id AND t.is_active)  AS active_ticket_items,
       (SELECT count(*) FROM branch_rules r WHERE r.branch_id = b.id AND r.is_active)         AS active_rules,
       (SELECT count(*) FROM birthday_packages p WHERE p.branch_id = b.id AND p.is_active)    AS active_packages
FROM branches b WHERE b.is_active
  AND ((SELECT count(*) FROM branch_ticket_items t WHERE t.branch_id = b.id AND t.is_active) = 0
    OR (SELECT count(*) FROM branch_rules r WHERE r.branch_id = b.id AND r.is_active) = 0
    OR (SELECT count(*) FROM birthday_packages p WHERE p.branch_id = b.id AND p.is_active) = 0);

\echo '== 3. Suspicious prices on active rows (zero, negative or placeholder-looking)'
SELECT 'ticket_item' AS kind, b.slug, t.title, t.price_tenge::text AS price
FROM branch_ticket_items t JOIN branches b ON b.id = t.branch_id
WHERE t.is_active AND b.is_active AND t.price_tenge <= 0
UNION ALL
SELECT 'package', b.slug, p.name, p.price_label || ' / from ' || p.price_from::text
FROM birthday_packages p JOIN branches b ON b.id = p.branch_id
WHERE p.is_active AND b.is_active AND (p.price_from <= 0 OR p.price_label ~* '(test|тест|todo|xxx|0 ?₸)');

\echo '== 4. Rows mentioning the legacy brand or placeholders on active branches (review text by hand)'
SELECT 'branch' AS kind, slug AS ref, name AS text FROM branches
 WHERE is_active AND (name || ' ' || description || ' ' || address) ~* '(star ?kids|старкидс|стар кидс|test|тест|lorem|todo)'
UNION ALL
SELECT 'package', b.slug, p.name FROM birthday_packages p JOIN branches b ON b.id = p.branch_id
 WHERE p.is_active AND (p.name || ' ' || p.description) ~* '(star ?kids|старкидс|стар кидс|test|тест|lorem|todo)'
UNION ALL
SELECT 'promotion', pr.id, pr.title FROM promotions pr
 WHERE pr.is_active AND pr.is_published AND (pr.title || ' ' || pr.description) ~* '(star ?kids|старкидс|стар кидс|test|тест|lorem|todo)';

\echo '== 5. Published promotions and news visible to the app (all must be approved launch content)'
SELECT 'promotion' AS kind, title, is_published, start_at, end_at FROM promotions WHERE is_active
UNION ALL
SELECT 'news', title, true, publish_at, NULL FROM news WHERE is_active
ORDER BY 1, 2;

\echo '== 6. Pass plans (online purchase stays disabled; shown read-only)'
SELECT name, price_tenge, visit_limit, validity_days, branch_id, is_active FROM pass_plans ORDER BY is_active DESC, name;

\echo '== 7. Mobile accounts that look like test or seed data (counts only)'
SELECT count(*) AS mobile_users, count(*) FILTER (WHERE email ~* '(@example\.|test|seed|dev-)') AS looks_test FROM mobile_users;
