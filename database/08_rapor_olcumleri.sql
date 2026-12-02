-- =====================================================================
-- 08 — Final raporu için ölçümler (yalnızca okuma + ROLLBACK; kalıcı değişiklik yapmaz)
-- Çalıştırma (PowerShell, database klasöründe):
--   $env:PGCLIENTENCODING="UTF8"; $env:PGPASSWORD="<postgres şifreniz>"
--   & "C:\Program Files\PostgreSQL\16\bin\psql.exe" -U postgres -d postgres -f 08_rapor_olcumleri.sql *> rapor_olcumleri.txt
-- "*>" hem sonuçları hem hata mesajlarını aynı dosyaya yazar.
-- Hata satırları (permission denied, duplicate key, check constraint) BEKLENEN çıktıdır:
-- rol ve kısıt gösterimleridir.
-- =====================================================================
\pset pager off
\echo '=== 1. VTYS sürümü ve ayarlar ==='
SELECT version();
SHOW server_encoding;
SHOW shared_buffers;
SHOW work_mem;
SHOW random_page_cost;

\echo '=== 2. Tablo satır sayıları ve boyutlar ==='
SELECT c.relname AS tablo,
       (xpath('/row/n/text()', query_to_xml(format('SELECT count(*) AS n FROM yks.%I', c.relname), false, true, '')))[1]::text::bigint AS satir,
       pg_size_pretty(pg_total_relation_size(c.oid)) AS toplam_boyut
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'yks' AND c.relkind = 'r'
ORDER BY satir DESC;
SELECT pg_size_pretty(pg_database_size(current_database())) AS veritabani_boyutu;

\echo '=== 3. İndeksler ==='
SELECT indexrelname AS indeks, relname AS tablo, pg_size_pretty(pg_relation_size(indexrelid)) AS boyut
FROM pg_stat_user_indexes WHERE schemaname = 'yks' ORDER BY relname, indexrelname;

\echo '=== 4. Rol ve yetki gösterimi (hatalar beklenir) ==='
-- 4a: öğrenci kullanıcı silemez -> permission denied
BEGIN; SET LOCAL ROLE yks_student;
DELETE FROM yks.users WHERE email = 'ogrenci@yks.test';
ROLLBACK;
-- 4b: admin de kullanıcı silemez (yalnızca pasifleştirir) -> permission denied
BEGIN; SET LOCAL ROLE yks_admin;
DELETE FROM yks.users WHERE email = 'ogrenci@yks.test';
ROLLBACK;
-- 4c: öğrenci plan maddesinin hedef süresini değiştiremez (sütun düzeyi yetki) -> permission denied
BEGIN; SET LOCAL ROLE yks_student;
UPDATE yks.plan_items SET target_minutes = 1 WHERE id = 1;
ROLLBACK;
-- 4d: öğrenci gerçekleşen süreyi güncelleyebilir (izinli sütun) -> UPDATE 1, sonra geri alınır
BEGIN; SET LOCAL ROLE yks_student;
UPDATE yks.plan_items SET version = version WHERE id = 1;
ROLLBACK;

\echo '=== 5. Kısıt gösterimi (hatalar beklenir) ==='
-- 5a: aynı öğrenciye ikinci aktif koç -> duplicate key (uq_active_assignment)
BEGIN;
INSERT INTO yks.coach_assignments (coach_id, student_id)
SELECT coach_id, student_id FROM yks.coach_assignments WHERE ends_at IS NULL LIMIT 1;
ROLLBACK;
-- 5b: gerçekleşen süre girilmeden madde tamamlanamaz -> check constraint
BEGIN;
UPDATE yks.plan_items SET status = 'completed', completed_at = now()
WHERE id = (SELECT id FROM yks.plan_items WHERE status = 'open' LIMIT 1);
ROLLBACK;

\echo '=== Bitti ==='
