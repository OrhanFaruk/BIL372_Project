-- =====================================================================
-- 03 — Toplu (bulk) sentetik veri yükleme
-- Çalıştırma sırası: 02_seed_katalog_ve_demo.sql'den SONRA.
--
-- Rehber, ana işlem tablolarında en az 250.000 satır ve satır satır değil
-- TOPLU yükleme istiyor. Bu betikte her tablo TEK bir
-- "INSERT ... SELECT ... FROM generate_series(...)" ifadesiyle doldurulur:
-- PostgreSQL satırları kendi içinde üretip tek seferde yazar (set-based bulk insert).
--
-- Üretilen yaklaşık satır sayıları:
--   users / profiller        ~2.050
--   study_plans             ~52.000   (öğrenci başına 26 hafta)
--   plan_items             ~468.000   (plan başına 6-12 madde)   <- ana işlem tablosu
--   practice_exams          ~64.000   (öğrenci başına 32 deneme)
--   practice_results       ~256.000   (deneme başına 4 ders)     <- ana işlem tablosu
--   student_outcomes       ~240.000   (öğrenci x 120 kazanım)
--   outcome_events         ~150.000   (kazanım durum geçmişi)
--
-- Tarihler "bugüne" göre üretilir; demo gününde de "bu hafta" ve
-- "geciken maddeler" anlamlı görünür. Süre: sıradan bir laptopta 1-3 dakika.
-- =====================================================================

-- Dosya UTF-8'dir; Türkçe karakterlerin bozulmaması için istemci kodlaması UTF-8 yapılır.
SET client_encoding = 'UTF8';

BEGIN;

SELECT setseed(0.372);   -- random() her çalıştırmada benzer veri üretsin

-- 1) Koçlar: 50 sentetik koç ------------------------------------------------
INSERT INTO yks.users (email, password_hash, role)
SELECT 'koc' || lpad(g::text, 3, '0') || '@yks.test',
       '$2b$10$w3DCcw7yNiPISbw77.7xfO.IDaBfxdonWisgU5bcN3/ILFNOgR00y', 'coach'
FROM generate_series(1, 50) g;

INSERT INTO yks.coach_profiles (user_id, display_name, specialty)
SELECT u.id,
       (ARRAY['Elif','Zeynep','Can','Burak','Selin','Emre','Deniz','Ece','Mert','Ceren'])[1 + u.id % 10]
         || ' ' ||
       (ARRAY['Kaya','Şahin','Çelik','Yıldız','Aydın','Öztürk','Arslan','Doğan','Kılıç','Koç'])[1 + (u.id / 10) % 10],
       (ARRAY['Matematik','Türkçe','Fen Bilimleri','Sosyal Bilimler'])[1 + u.id % 4]
FROM yks.users u
WHERE u.email ~ '^koc[0-9]{3}@yks\.test$';

-- 2) Öğrenciler: 2.000 sentetik öğrenci -------------------------------------
INSERT INTO yks.users (email, password_hash, role)
SELECT 'ogr' || lpad(g::text, 4, '0') || '@yks.test',
       '$2b$10$w3DCcw7yNiPISbw77.7xfO.IDaBfxdonWisgU5bcN3/ILFNOgR00y', 'student'
FROM generate_series(1, 2000) g;

INSERT INTO yks.student_profiles (user_id, display_name, exam_cycle_id)
SELECT u.id,
       (ARRAY['Ahmet','Ayşe','Ali','Fatma','Mustafa','Zehra','Yusuf','Merve','Ömer','Esra',
              'Kerem','Sude','Arda','İrem','Efe','Buse','Berk','Nisa','Kaan','Defne'])[1 + u.id % 20]
         || ' ' ||
       (ARRAY['Yılmaz','Kaya','Demir','Çelik','Şahin','Yıldız','Yıldırım','Öztürk','Aydın','Özdemir',
              'Arslan','Doğan','Kılıç','Aslan','Çetin','Kara','Koç','Kurt','Özkan','Şimşek'])[1 + (u.id / 20) % 20],
       (SELECT id FROM yks.exam_cycles WHERE exam_year = 2027)
FROM yks.users u
WHERE u.email ~ '^ogr[0-9]{4}@yks\.test$';

-- 3) Koç atamaları ----------------------------------------------------------
-- Her öğrencinin bir aktif koçu olur; demo koç da havuzdadır (~40 öğrencisi olur).
-- Öğrencilerin %20'sinde daha önce bitmiş bir atama vardır (koç değiştirme geçmişi).
WITH coach_pool AS (
  SELECT user_id, row_number() OVER (ORDER BY user_id) - 1 AS idx, count(*) OVER () AS n
  FROM yks.coach_profiles
), students AS (
  SELECT user_id, row_number() OVER (ORDER BY user_id) AS rn FROM yks.student_profiles
)
INSERT INTO yks.coach_assignments (coach_id, student_id, starts_at, ends_at)
SELECT old_c.user_id, s.user_id, now() - interval '300 days', now() - interval '200 days'
FROM students s
JOIN coach_pool old_c ON old_c.idx = (s.rn + 7) % old_c.n
WHERE s.rn % 5 = 0
UNION ALL
SELECT c.user_id, s.user_id,
       CASE WHEN s.rn % 5 = 0 THEN now() - interval '199 days' ELSE now() - interval '250 days' END,
       NULL
FROM students s
JOIN coach_pool c ON c.idx = s.rn % c.n;

-- Demo öğrencinin koçu demo koç olsun (yukarıdaki dağıtım farklı birini verdiyse düzelt).
UPDATE yks.coach_assignments ca
SET coach_id = (SELECT id FROM yks.users WHERE email = 'koc@yks.test')
WHERE ca.ends_at IS NULL
  AND ca.student_id = (SELECT id FROM yks.users WHERE email = 'ogrenci@yks.test');

-- 4) Haftalık planlar: her öğrenciye son 26 hafta (bu hafta dahil) -----------
INSERT INTO yks.study_plans (student_id, coach_id, week_start, status, created_at)
SELECT ca.student_id, ca.coach_id,
       (date_trunc('week', current_date)::date - 7 * w) AS week_start,
       'published',
       (date_trunc('week', current_date)::date - 7 * w - 2)::timestamptz
FROM yks.coach_assignments ca
CROSS JOIN generate_series(0, 25) w
WHERE ca.ends_at IS NULL;

-- 5) Plan maddeleri: her plana 6-12 madde, haftanın günlerine rastgele dağıtılır --
-- Bazı günlerde 2-3 görev olur, bazı günler boş kalır (bir güne birden fazla madde
-- konabilir; şemada bunu engelleyen bir kısıt yoktur).
-- Her öğrencinin bir "düzenlilik" düzeyi vardır (%35-%95): geçmiş haftalardaki maddelerin
-- bu oranı tamamlanır, tamamlanmayanlar "geciken" olur.
-- Bu haftada yalnızca günü geçmiş maddelerin bir kısmı tamamlanmış.
WITH outcomes AS (SELECT array_agg(id ORDER BY id) AS ids FROM yks.learning_outcomes),
raw AS (
  SELECT p.id AS plan_id,
         o.ids[1 + floor(random() * array_length(o.ids, 1))::int] AS outcome_id,
         p.week_start + floor(random() * 7)::int AS due_date,
         (30 + 15 * floor(random() * 7))::smallint AS target_minutes,
         random() AS r,
         0.35 + 0.6 * ((p.student_id * 31) % 100) / 100.0 AS diligence  -- öğrencinin düzenlilik düzeyi
  FROM (SELECT sp.*, 6 + floor(random() * 7)::int AS item_count   -- plan başına 6-12 madde
        FROM yks.study_plans sp) p
  CROSS JOIN LATERAL generate_series(1, p.item_count) i
  CROSS JOIN outcomes o
)
INSERT INTO yks.plan_items (plan_id, outcome_id, due_date, target_minutes, status,
                            actual_minutes, actual_questions, completed_at)
SELECT plan_id, outcome_id, due_date, target_minutes,
       CASE WHEN done THEN 'completed' ELSE 'open' END,
       CASE WHEN done THEN greatest(10, target_minutes + (random() * 40 - 25)::int)::smallint END,
       CASE WHEN done THEN (random() * 60)::smallint END,
       CASE WHEN done THEN due_date + time '18:00' + random() * interval '5 hours' END
FROM (SELECT raw.*,
             (due_date < current_date AND r < CASE WHEN due_date >= date_trunc('week', current_date)
                                                   THEN diligence * 0.75 ELSE diligence END) AS done
      FROM raw) x;

-- 6) Deneme sınavları: her öğrenciye 32 deneme (yaklaşık 5 günde bir) ---------
-- Her 4 denemeden 3'ü TYT, 1'i AYT.
INSERT INTO yks.practice_exams (student_id, exam_type, taken_on, created_at)
SELECT sp.user_id,
       CASE WHEN k % 4 = 3 THEN 'AYT' ELSE 'TYT' END,
       current_date - (k * 5 + sp.user_id % 5)::int,
       (current_date - (k * 5 + sp.user_id % 5)::int)::timestamptz + interval '20 hours'
FROM yks.student_profiles sp
CROSS JOIN generate_series(0, 31) k;

-- 7) Deneme sonuçları: denemenin türündeki her ders için bir satır -----------
-- doğru + yanlış + boş = dersin soru sayısı (rapordaki kural) her satırda sağlanır.
-- Öğrencinin "yetenek" düzeyi id'sine göre sabittir; zamanla hafifçe artar.
INSERT INTO yks.practice_results (practice_exam_id, course_id, correct, incorrect, blank)
SELECT exam_id, course_id, correct, incorrect, (q - correct - incorrect)::smallint
FROM (
  SELECT exam_id, course_id, q, correct,
         least(q - correct, round((q - correct) * (0.3 + random() * 0.5)))::smallint AS incorrect
  FROM (
    SELECT pe.id AS exam_id, c.id AS course_id, c.question_count AS q,
           least(c.question_count,
                 greatest(0, round(c.question_count *
                   (0.25 + 0.5 * ((pe.student_id * 7919) % 100) / 100.0      -- yetenek
                         + 0.15 * (1 - (current_date - pe.taken_on) / 160.0)  -- gelişim
                         + (random() - 0.5) * 0.2))))::smallint AS correct      -- gürültü
    FROM yks.practice_exams pe
    JOIN yks.courses c ON c.exam_type = pe.exam_type
  ) a
) b;

-- 8) Öğrenci-kazanım durumları: her öğrenci x her kazanım ---------------------
-- Durum, öğrencinin o kazanımdaki tamamlanmış madde sayısından türetilir.
WITH done AS (
  SELECT p.student_id, pi.outcome_id,
         count(*) AS completed_count,
         min(pi.completed_at) AS first_done,
         max(pi.completed_at) AS last_done
  FROM yks.plan_items pi
  JOIN yks.study_plans p ON p.id = pi.plan_id
  WHERE pi.status = 'completed'
  GROUP BY p.student_id, pi.outcome_id
)
INSERT INTO yks.student_outcomes (student_id, outcome_id, status, updated_at, version)
SELECT sp.user_id, lo.id, s.status,
       coalesce(d.last_done, now() - interval '200 days'),
       CASE s.status WHEN 'not_started' THEN 1 WHEN 'in_progress' THEN 2
                     WHEN 'learned' THEN 3 ELSE 4 END
FROM yks.student_profiles sp
CROSS JOIN yks.learning_outcomes lo
LEFT JOIN done d ON d.student_id = sp.user_id AND d.outcome_id = lo.id
CROSS JOIN LATERAL (
  SELECT CASE
           WHEN d.completed_count IS NULL THEN 'not_started'
           WHEN d.completed_count < 3     THEN 'in_progress'
           WHEN random() < 0.25           THEN 'review_needed'
           ELSE 'learned'
         END AS status
) s;

-- 9) Kazanım olayları (durum geçmişi) -----------------------------------------
-- not_started -> in_progress   : ilk tamamlanan maddede (kaynak: plan_completion)
-- in_progress -> learned       : koç kararıyla (kaynak: coach)
-- learned     -> review_needed : koç kararıyla (kaynak: coach)
WITH done AS (
  SELECT p.student_id, pi.outcome_id,
         min(pi.completed_at) AS first_done, max(pi.completed_at) AS last_done
  FROM yks.plan_items pi
  JOIN yks.study_plans p ON p.id = pi.plan_id
  WHERE pi.status = 'completed'
  GROUP BY p.student_id, pi.outcome_id
)
INSERT INTO yks.outcome_events (student_outcome_id, old_status, new_status, source, occurred_at)
SELECT so.id, e.old_status, e.new_status, e.source, e.at
FROM yks.student_outcomes so
JOIN done d ON d.student_id = so.student_id AND d.outcome_id = so.outcome_id
CROSS JOIN LATERAL (VALUES
  (1, 'not_started',  'in_progress',   'plan_completion', d.first_done),
  (2, 'in_progress',  'learned',       'coach',           d.last_done + interval '1 hour'),
  (3, 'learned',      'review_needed', 'coach',           d.last_done + interval '2 hours')
) AS e(step, old_status, new_status, source, at)
WHERE e.step = 1
   OR (e.step = 2 AND so.status IN ('learned', 'review_needed'))
   OR (e.step = 3 AND so.status = 'review_needed');

-- 10) Koç geri bildirimleri: her öğrenciye ~8 geri bildirim -------------------
INSERT INTO yks.coach_feedback (student_id, coach_id, body, created_at)
SELECT ca.student_id, ca.coach_id,
       (ARRAY['Bu hafta planına çok iyi uydun, böyle devam!',
              'Paragraf sorularında süre yönetimine dikkat edelim.',
              'Geciken maddeleri hafta sonu tamamlamaya çalış.',
              'Son denemede netin arttı, tebrikler.',
              'Türev konusunu tekrar etmen gerekiyor.',
              'Günlük soru hedefini 10 artıralım.'])[1 + (ca.student_id + f) % 6],
       now() - (f * 21 || ' days')::interval
FROM yks.coach_assignments ca
CROSS JOIN generate_series(0, 7) f
WHERE ca.ends_at IS NULL;

COMMIT;

-- İstatistikleri güncelle: sorgu planlayıcı doğru tahmin yapsın.
ANALYZE;

-- Sonuç: tablo başına satır sayıları
SELECT 'plan_items' AS tablo, count(*) FROM yks.plan_items
UNION ALL SELECT 'practice_results', count(*) FROM yks.practice_results
UNION ALL SELECT 'outcome_events',   count(*) FROM yks.outcome_events
UNION ALL SELECT 'student_outcomes', count(*) FROM yks.student_outcomes
UNION ALL SELECT 'study_plans',      count(*) FROM yks.study_plans
UNION ALL SELECT 'practice_exams',   count(*) FROM yks.practice_exams;
