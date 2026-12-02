-- =====================================================================
-- 06 — İndeks performans karşılaştırması (demo için)
-- Çalıştırma sırası: 04_indeksler.sql'den SONRA.
--
-- Her karşılaştırma iki adımdır:
--   (a) İNDEKSSİZ: BEGIN ile transaction açılır, ilgili indeksler DROP edilir,
--       sorgu EXPLAIN ANALYZE ile çalıştırılır, sonra ROLLBACK yapılır.
--       PostgreSQL'de DDL de transaction içindedir; ROLLBACK indeksleri geri getirir,
--       veritabanında kalıcı bir değişiklik olmaz.
--   (b) İNDEKSLİ: aynı sorgu indeksler yerindeyken tekrar çalıştırılır.
-- Karşılaştırılacak satırlar: planın en üstündeki "cost=..." değeri (tahmini maliyet),
-- en alttaki "Execution Time" (gerçek süre) ve "Seq Scan" yerine "Index Scan" görülmesi.
--
-- DBeaver'da: dosyayı açıp Alt+X (Execute script). Her EXPLAIN ayrı bir sonuç sekmesinde çıkar.
-- Laptoptaki ölçüm (468 bin plan maddesi) README'de tablo olarak, ham çıktısı docs/olcumler/explain_cikti.txt'de verilmiştir.
--
-- Not: S2 ve S4 bu dosyada yok. S2'de planlayıcı 64 bin satırlık denemeler tablosunu
-- tek seferde okumayı (Seq Scan + Hash Join) daha ucuz buluyor; S4'teki NOT EXISTS de
-- tüm tamamlanmış maddeleri taradığı için indeksten belirgin kazanç sağlamıyor.
-- "İndeks her zaman kullanılmaz; planlayıcı maliyeti düşük olanı seçer" örneği olarak anlatılabilir.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Karşılaştırma 1: Q1: Koçun aktif öğrencilerinden son dönemde plan tamamlama oranı yüzde 50 altında olanlar.
-- Etkilenen indeksler: ix_plan_items_plan, ix_coach_assignments_active_coach
-- ---------------------------------------------------------------------
-- (a) İNDEKSSİZ
BEGIN;
DROP INDEX yks.ix_plan_items_plan;
DROP INDEX yks.ix_coach_assignments_active_coach;
EXPLAIN (ANALYZE, COSTS ON)
WITH active_students AS (                 -- alt sorgu: koçun aktif öğrencileri
  SELECT ca.student_id
  FROM yks.coach_assignments ca
  WHERE ca.coach_id = (SELECT id FROM yks.users WHERE email = 'koc@yks.test') AND ca.ends_at IS NULL
)
SELECT sp.user_id AS student_id, sp.display_name,
       count(pi.id)                                        AS planned,
       count(pi.id) FILTER (WHERE pi.status = 'completed') AS completed,
       coalesce(sum(pi.actual_minutes), 0)                 AS actual_minutes
FROM active_students a
JOIN yks.student_profiles sp ON sp.user_id = a.student_id
JOIN yks.study_plans p       ON p.student_id = sp.user_id
JOIN yks.plan_items pi       ON pi.plan_id = p.id
WHERE p.week_start >= (date_trunc('week', current_date)::date - 28)
GROUP BY sp.user_id, sp.display_name
HAVING count(pi.id) FILTER (WHERE pi.status = 'completed') * 2 < count(pi.id);
ROLLBACK;

-- (b) İNDEKSLİ
EXPLAIN (ANALYZE, COSTS ON)
WITH active_students AS (                 -- alt sorgu: koçun aktif öğrencileri
  SELECT ca.student_id
  FROM yks.coach_assignments ca
  WHERE ca.coach_id = (SELECT id FROM yks.users WHERE email = 'koc@yks.test') AND ca.ends_at IS NULL
)
SELECT sp.user_id AS student_id, sp.display_name,
       count(pi.id)                                        AS planned,
       count(pi.id) FILTER (WHERE pi.status = 'completed') AS completed,
       coalesce(sum(pi.actual_minutes), 0)                 AS actual_minutes
FROM active_students a
JOIN yks.student_profiles sp ON sp.user_id = a.student_id
JOIN yks.study_plans p       ON p.student_id = sp.user_id
JOIN yks.plan_items pi       ON pi.plan_id = p.id
WHERE p.week_start >= (date_trunc('week', current_date)::date - 28)
GROUP BY sp.user_id, sp.display_name
HAVING count(pi.id) FILTER (WHERE pi.status = 'completed') * 2 < count(pi.id);

-- ---------------------------------------------------------------------
-- Karşılaştırma 2: Q3: Koçun portföyünde en az iki öğrencide "review_needed" olan kazanımlar (ders ve konu ile).
-- Etkilenen indeksler: ix_student_outcomes_review, ix_coach_assignments_active_coach
-- ---------------------------------------------------------------------
-- (a) İNDEKSSİZ
BEGIN;
DROP INDEX yks.ix_student_outcomes_review;
DROP INDEX yks.ix_coach_assignments_active_coach;
EXPLAIN (ANALYZE, COSTS ON)
SELECT c.name AS course_name, t.name AS topic_name, lo.code, lo.description,
       count(*) AS students_needing_review
FROM yks.student_outcomes so
JOIN yks.learning_outcomes lo ON lo.id = so.outcome_id
JOIN yks.topics t             ON t.id  = lo.topic_id
JOIN yks.courses c            ON c.id  = t.course_id
WHERE so.status = 'review_needed'
  AND so.student_id IN (                  -- alt sorgu: koçun aktif öğrencileri
    SELECT ca.student_id FROM yks.coach_assignments ca
    WHERE ca.coach_id = (SELECT id FROM yks.users WHERE email = 'koc@yks.test') AND ca.ends_at IS NULL
  )
GROUP BY c.name, t.name, lo.code, lo.description
HAVING count(*) >= 2
ORDER BY students_needing_review DESC;
ROLLBACK;

-- (b) İNDEKSLİ
EXPLAIN (ANALYZE, COSTS ON)
SELECT c.name AS course_name, t.name AS topic_name, lo.code, lo.description,
       count(*) AS students_needing_review
FROM yks.student_outcomes so
JOIN yks.learning_outcomes lo ON lo.id = so.outcome_id
JOIN yks.topics t             ON t.id  = lo.topic_id
JOIN yks.courses c            ON c.id  = t.course_id
WHERE so.status = 'review_needed'
  AND so.student_id IN (                  -- alt sorgu: koçun aktif öğrencileri
    SELECT ca.student_id FROM yks.coach_assignments ca
    WHERE ca.coach_id = (SELECT id FROM yks.users WHERE email = 'koc@yks.test') AND ca.ends_at IS NULL
  )
GROUP BY c.name, t.name, lo.code, lo.description
HAVING count(*) >= 2
ORDER BY students_needing_review DESC;

-- ---------------------------------------------------------------------
-- Karşılaştırma 3: Q5: Koç portföyünde öğrenci başına gerçekleşen çalışma süresi, portföy ortalaması ve sıralama.
-- Etkilenen indeksler: ix_plan_items_plan, ix_coach_assignments_active_coach
-- ---------------------------------------------------------------------
-- (a) İNDEKSSİZ
BEGIN;
DROP INDEX yks.ix_plan_items_plan;
DROP INDEX yks.ix_coach_assignments_active_coach;
EXPLAIN (ANALYZE, COSTS ON)
WITH active_students AS (
  SELECT ca.student_id
  FROM yks.coach_assignments ca
  WHERE ca.coach_id = (SELECT id FROM yks.users WHERE email = 'koc@yks.test') AND ca.ends_at IS NULL
),
per_student AS (
  SELECT sp.user_id AS student_id, sp.display_name,
         coalesce(sum(pi.actual_minutes), 0) AS minutes
  FROM active_students a
  JOIN yks.student_profiles sp ON sp.user_id = a.student_id
  LEFT JOIN yks.study_plans p  ON p.student_id = sp.user_id
  LEFT JOIN yks.plan_items pi  ON pi.plan_id = p.id
                          AND pi.completed_at >= (date_trunc('week', current_date)::date - 28)
  GROUP BY sp.user_id, sp.display_name
)
SELECT student_id, display_name, minutes,
       round(avg(minutes) OVER (), 1)       AS portfolio_avg_minutes,
       rank() OVER (ORDER BY minutes DESC)  AS rank_in_portfolio
FROM per_student;
ROLLBACK;

-- (b) İNDEKSLİ
EXPLAIN (ANALYZE, COSTS ON)
WITH active_students AS (
  SELECT ca.student_id
  FROM yks.coach_assignments ca
  WHERE ca.coach_id = (SELECT id FROM yks.users WHERE email = 'koc@yks.test') AND ca.ends_at IS NULL
),
per_student AS (
  SELECT sp.user_id AS student_id, sp.display_name,
         coalesce(sum(pi.actual_minutes), 0) AS minutes
  FROM active_students a
  JOIN yks.student_profiles sp ON sp.user_id = a.student_id
  LEFT JOIN yks.study_plans p  ON p.student_id = sp.user_id
  LEFT JOIN yks.plan_items pi  ON pi.plan_id = p.id
                          AND pi.completed_at >= (date_trunc('week', current_date)::date - 28)
  GROUP BY sp.user_id, sp.display_name
)
SELECT student_id, display_name, minutes,
       round(avg(minutes) OVER (), 1)       AS portfolio_avg_minutes,
       rank() OVER (ORDER BY minutes DESC)  AS rank_in_portfolio
FROM per_student;

-- ---------------------------------------------------------------------
-- Karşılaştırma 4: Denemeler menüsü: öğrencinin son 10 denemesi
-- Etkilenen indeksler: ix_practice_exams_student_date
-- ---------------------------------------------------------------------
-- (a) İNDEKSSİZ
BEGIN;
DROP INDEX yks.ix_practice_exams_student_date;
EXPLAIN (ANALYZE, COSTS ON)
SELECT pe.id, pe.exam_type, pe.taken_on
FROM yks.practice_exams pe
WHERE pe.student_id = (SELECT id FROM yks.users WHERE email = 'ogrenci@yks.test')
ORDER BY pe.taken_on DESC
LIMIT 10;
ROLLBACK;

-- (b) İNDEKSLİ
EXPLAIN (ANALYZE, COSTS ON)
SELECT pe.id, pe.exam_type, pe.taken_on
FROM yks.practice_exams pe
WHERE pe.student_id = (SELECT id FROM yks.users WHERE email = 'ogrenci@yks.test')
ORDER BY pe.taken_on DESC
LIMIT 10;
