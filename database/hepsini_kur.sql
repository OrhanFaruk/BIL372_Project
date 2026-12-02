-- =====================================================================
-- TEK DOSYADA KURULUM
-- Bu dosya şu betiklerin sırayla birleştirilmiş hâlidir:
--   00_sifirla → 01_schema → 02_seed_katalog_ve_demo → 03_toplu_veri
--   → 04_indeksler → 07_roller_ve_yetkiler
-- DBeaver'da postgres bağlantısında açıp Alt+X ile çalıştırın (1-3 dakika).
-- DİKKAT: En başta yks şemasını SİLİP baştan kurar; mevcut veriler gider.
-- DBeaver "DROP içeren sorgu" uyarısı verirse onaylayın.
-- (Ayrı dosyalar ders anlatımı için duruyor; içerikleri bununla aynıdır.)
-- =====================================================================


-- #####################################################################
-- 00_sifirla.sql
-- #####################################################################
-- =====================================================================
-- 00 — SIFIRLAMA (yalnızca baştan kurmak gerekirse)
-- yks şemasını ve içindeki her şeyi siler. Ardından 01'den itibaren tekrar çalıştırın.
-- Roller (yks_app vb.) sunucu genelinde olduğu için silinmez; 07 betiği onları yeniden yapılandırır.
-- =====================================================================
DROP SCHEMA IF EXISTS yks CASCADE;


-- #####################################################################
-- 01_schema.sql
-- #####################################################################
-- YKS Koçluk Sistemi — BIL372 Ara Rapor DDL taslağı (PostgreSQL 16)
-- Kapsam: 16 tablo (14 varlık + 2 M:N ilişki tablosu), PK/FK/UQ/CHECK kısıtları,
-- FK silme/güncelleme kuralları ve görünümler (view).
-- Roller/GRANT-REVOKE, ikincil indeksler ve toplu veri betikleri uyarlama aşamasında eklenecektir.

BEGIN;

CREATE SCHEMA IF NOT EXISTS yks;

-- ---------------------------------------------------------------
-- Kullanıcılar, sınav döngüsü ve profiller
-- ---------------------------------------------------------------
CREATE TABLE yks.users (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  email          varchar(254) NOT NULL UNIQUE,
  password_hash  text         NOT NULL,
  role           varchar(16)  NOT NULL CHECK (role IN ('student','coach','admin')),
  status         varchar(16)  NOT NULL DEFAULT 'active' CHECK (status IN ('active','inactive')),
  created_at     timestamptz  NOT NULL DEFAULT now()
);

CREATE TABLE yks.exam_cycles (
  id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  exam_year  smallint    NOT NULL UNIQUE CHECK (exam_year BETWEEN 2020 AND 2100),
  status     varchar(16) NOT NULL DEFAULT 'planned' CHECK (status IN ('planned','active','closed'))
);

CREATE TABLE yks.student_profiles (
  user_id        bigint PRIMARY KEY
                 REFERENCES yks.users(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  display_name   varchar(100) NOT NULL,
  exam_cycle_id  bigint NOT NULL                       -- "enrolled in" ilişkisi (N:1)
                 REFERENCES yks.exam_cycles(id) ON DELETE RESTRICT ON UPDATE RESTRICT
);

CREATE TABLE yks.coach_profiles (
  user_id       bigint PRIMARY KEY
                REFERENCES yks.users(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  display_name  varchar(100) NOT NULL,
  specialty     varchar(100)
);

-- "coaches" M:N ilişkisi: atama geçmişi tutulur.
CREATE TABLE yks.coach_assignments (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  coach_id    bigint NOT NULL REFERENCES yks.coach_profiles(user_id)   ON DELETE RESTRICT ON UPDATE RESTRICT,
  student_id  bigint NOT NULL REFERENCES yks.student_profiles(user_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  starts_at   timestamptz NOT NULL DEFAULT now(),
  ends_at     timestamptz,
  CHECK (ends_at IS NULL OR ends_at > starts_at)
);
-- Bir öğrencinin aynı anda en fazla bir aktif koçu olur (kısmi benzersiz indeks).
CREATE UNIQUE INDEX uq_active_assignment
  ON yks.coach_assignments(student_id) WHERE ends_at IS NULL;

-- ---------------------------------------------------------------
-- Müfredat kataloğu: döngü → ders → konu → kazanım
-- ---------------------------------------------------------------
CREATE TABLE yks.courses (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  exam_cycle_id   bigint NOT NULL REFERENCES yks.exam_cycles(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  exam_type       varchar(3)   NOT NULL CHECK (exam_type IN ('TYT','AYT','YDT')),
  name            varchar(100) NOT NULL,
  question_count  smallint     NOT NULL CHECK (question_count > 0),
  UNIQUE (exam_cycle_id, exam_type, name)
);

CREATE TABLE yks.topics (
  id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  course_id  bigint NOT NULL REFERENCES yks.courses(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  name       varchar(150) NOT NULL,
  UNIQUE (course_id, name)
);

CREATE TABLE yks.learning_outcomes (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  topic_id     bigint NOT NULL REFERENCES yks.topics(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  code         varchar(30) NOT NULL,
  description  text        NOT NULL,
  active       boolean     NOT NULL DEFAULT true,
  UNIQUE (topic_id, code)
);

-- "requires" özyineli M:N ilişkisi.
CREATE TABLE yks.outcome_prerequisites (
  outcome_id       bigint NOT NULL REFERENCES yks.learning_outcomes(id) ON DELETE CASCADE ON UPDATE RESTRICT,
  prerequisite_id  bigint NOT NULL REFERENCES yks.learning_outcomes(id) ON DELETE CASCADE ON UPDATE RESTRICT,
  PRIMARY KEY (outcome_id, prerequisite_id),
  CHECK (outcome_id <> prerequisite_id)
);

-- ---------------------------------------------------------------
-- Kazanım takibi
-- ---------------------------------------------------------------
CREATE TABLE yks.student_outcomes (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  student_id  bigint NOT NULL REFERENCES yks.student_profiles(user_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  outcome_id  bigint NOT NULL REFERENCES yks.learning_outcomes(id)     ON DELETE RESTRICT ON UPDATE RESTRICT,
  status      varchar(16) NOT NULL DEFAULT 'not_started'
              CHECK (status IN ('not_started','in_progress','learned','review_needed')),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  version     integer     NOT NULL DEFAULT 1,
  UNIQUE (student_id, outcome_id)
);

CREATE TABLE yks.outcome_events (
  id                  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  student_outcome_id  bigint NOT NULL REFERENCES yks.student_outcomes(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  old_status          varchar(16) NOT NULL CHECK (old_status IN ('not_started','in_progress','learned','review_needed')),
  new_status          varchar(16) NOT NULL CHECK (new_status IN ('not_started','in_progress','learned','review_needed')),
  source              varchar(16) NOT NULL CHECK (source IN ('plan_completion','coach')),
  occurred_at         timestamptz NOT NULL DEFAULT now(),
  CHECK (old_status <> new_status)
);

-- ---------------------------------------------------------------
-- Planlama (gerçekleşen çalışma plan maddesinde tutulur)
-- ---------------------------------------------------------------
CREATE TABLE yks.study_plans (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  student_id  bigint NOT NULL REFERENCES yks.student_profiles(user_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  coach_id    bigint NOT NULL REFERENCES yks.coach_profiles(user_id)   ON DELETE RESTRICT ON UPDATE RESTRICT,
  week_start  date   NOT NULL CHECK (EXTRACT(ISODOW FROM week_start) = 1),  -- pazartesi
  status      varchar(16) NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','published')),
  created_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, week_start)
);

CREATE TABLE yks.plan_items (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  plan_id           bigint NOT NULL REFERENCES yks.study_plans(id)       ON DELETE RESTRICT ON UPDATE RESTRICT,
  outcome_id        bigint NOT NULL REFERENCES yks.learning_outcomes(id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  due_date          date     NOT NULL,
  target_minutes    smallint NOT NULL CHECK (target_minutes > 0),
  status            varchar(16) NOT NULL DEFAULT 'open' CHECK (status IN ('open','completed')),
  actual_minutes    smallint CHECK (actual_minutes > 0),
  actual_questions  smallint CHECK (actual_questions >= 0),
  completed_at      timestamptz,
  version           integer NOT NULL DEFAULT 1,
  -- Tamamlanmış maddede gerçekleşen değerler zorunlu, açık maddede boş olmalı.
  CHECK (
    (status = 'completed' AND completed_at IS NOT NULL AND actual_minutes IS NOT NULL AND actual_questions IS NOT NULL)
    OR
    (status = 'open' AND completed_at IS NULL AND actual_minutes IS NULL AND actual_questions IS NULL)
  )
);

-- ---------------------------------------------------------------
-- Denemeler
-- ---------------------------------------------------------------
CREATE TABLE yks.practice_exams (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  student_id  bigint NOT NULL REFERENCES yks.student_profiles(user_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  exam_type   varchar(3)   NOT NULL CHECK (exam_type IN ('TYT','AYT','YDT')),
  taken_on    date         NOT NULL,
  created_at  timestamptz  NOT NULL DEFAULT now()
);

-- correct + incorrect + blank = courses.question_count koşulu deneme kaydetme transaction içinde doğrulanır.
CREATE TABLE yks.practice_results (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  practice_exam_id  bigint NOT NULL REFERENCES yks.practice_exams(id) ON DELETE CASCADE  ON UPDATE RESTRICT,
  course_id         bigint NOT NULL REFERENCES yks.courses(id)        ON DELETE RESTRICT ON UPDATE RESTRICT,
  correct           smallint NOT NULL CHECK (correct   >= 0),
  incorrect         smallint NOT NULL CHECK (incorrect >= 0),
  blank             smallint NOT NULL CHECK (blank     >= 0),
  UNIQUE (practice_exam_id, course_id)
);

-- ---------------------------------------------------------------
-- Koç geri bildirimi
-- ---------------------------------------------------------------
CREATE TABLE yks.coach_feedback (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  student_id  bigint NOT NULL REFERENCES yks.student_profiles(user_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  coach_id    bigint NOT NULL REFERENCES yks.coach_profiles(user_id)   ON DELETE RESTRICT ON UPDATE RESTRICT,
  body        text   NOT NULL CHECK (length(body) > 0),
  created_at  timestamptz NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------
-- Görünümler (view)
-- ---------------------------------------------------------------
CREATE VIEW yks.v_practice_nets AS
SELECT pr.id AS practice_result_id, pe.id AS practice_exam_id, pe.student_id,
       pe.taken_on, c.id AS course_id, c.name AS course_name,
       pr.correct, pr.incorrect, pr.blank,
       pr.correct - pr.incorrect / 4.0 AS net
FROM yks.practice_results pr
JOIN yks.practice_exams pe ON pe.id = pr.practice_exam_id
JOIN yks.courses c         ON c.id  = pr.course_id;

CREATE VIEW yks.v_student_weekly_progress AS
SELECT p.student_id, p.week_start,
       count(pi.id)                                        AS planned_items,
       count(pi.id) FILTER (WHERE pi.status = 'completed') AS completed_items,
       coalesce(sum(pi.target_minutes), 0)                 AS target_minutes,
       coalesce(sum(pi.actual_minutes), 0)                 AS actual_minutes,
       coalesce(sum(pi.actual_questions), 0)               AS actual_questions
FROM yks.study_plans p
LEFT JOIN yks.plan_items pi ON pi.plan_id = p.id
GROUP BY p.student_id, p.week_start;

COMMIT;


-- #####################################################################
-- 02_seed_katalog_ve_demo.sql
-- #####################################################################
-- =====================================================================
-- 02 — Müfredat kataloğu ve demo hesapları
-- Çalıştırma sırası: 01_schema.sql'den SONRA.
-- Ne yapar:
--   * 2027 sınav döngüsünü, 8 dersi, 40 konuyu ve 120 kazanımı ekler.
--   * Kazanımlar arasında ön koşul (requires) ilişkileri kurar.
--   * Demoda kullanılacak 3 hesabı ekler (şifre hepsinde: Demo1234!).
-- Şifreler düz metin değil, BCrypt özeti (hash) olarak saklanır.
-- =====================================================================

-- Dosya UTF-8'dir; Türkçe karakterlerin bozulmaması için istemci kodlaması UTF-8 yapılır.
SET client_encoding = 'UTF8';

BEGIN;

-- Sınav döngüsü -------------------------------------------------------
INSERT INTO yks.exam_cycles (exam_year, status) VALUES (2027, 'active');

-- Dersler (soru sayıları YKS'deki gerçek sayılardır) -------------------
INSERT INTO yks.courses (exam_cycle_id, exam_type, name, question_count)
SELECT ec.id, c.exam_type, c.name, c.question_count
FROM yks.exam_cycles ec
CROSS JOIN (VALUES
  ('TYT', 'Türkçe',          40),
  ('TYT', 'Sosyal Bilimler', 20),
  ('TYT', 'Temel Matematik', 40),
  ('TYT', 'Fen Bilimleri',   20),
  ('AYT', 'Matematik',       40),
  ('AYT', 'Fizik',           14),
  ('AYT', 'Kimya',           13),
  ('AYT', 'Biyoloji',        13)
) AS c(exam_type, name, question_count)
WHERE ec.exam_year = 2027;

-- Konular: her derse 5 konu ---------------------------------------------
INSERT INTO yks.topics (course_id, name)
SELECT c.id, t.topic
FROM yks.courses c
JOIN (VALUES
  ('Türkçe', 'Sözcükte Anlam'), ('Türkçe', 'Cümlede Anlam'), ('Türkçe', 'Paragraf'),
  ('Türkçe', 'Ses Bilgisi'), ('Türkçe', 'Yazım ve Noktalama'),
  ('Sosyal Bilimler', 'Tarih'), ('Sosyal Bilimler', 'Coğrafya'), ('Sosyal Bilimler', 'Felsefe'),
  ('Sosyal Bilimler', 'Din Kültürü'), ('Sosyal Bilimler', 'Vatandaşlık'),
  ('Temel Matematik', 'Temel Kavramlar'), ('Temel Matematik', 'Bölünebilme'), ('Temel Matematik', 'Problemler'),
  ('Temel Matematik', 'Oran ve Orantı'), ('Temel Matematik', 'Geometri'),
  ('Fen Bilimleri', 'Fizik'), ('Fen Bilimleri', 'Kimya'), ('Fen Bilimleri', 'Biyoloji'),
  ('Fen Bilimleri', 'Madde ve Özellikleri'), ('Fen Bilimleri', 'Hücre'),
  ('Matematik', 'Fonksiyonlar'), ('Matematik', 'Polinomlar'), ('Matematik', 'Logaritma'),
  ('Matematik', 'Türev'), ('Matematik', 'İntegral'),
  ('Fizik', 'Vektörler'), ('Fizik', 'Newton Yasaları'), ('Fizik', 'Elektrik'),
  ('Fizik', 'Manyetizma'), ('Fizik', 'Dalgalar'),
  ('Kimya', 'Mol Kavramı'), ('Kimya', 'Gazlar'), ('Kimya', 'Çözeltiler'),
  ('Kimya', 'Kimyasal Tepkimeler'), ('Kimya', 'Organik Kimya'),
  ('Biyoloji', 'Sinir Sistemi'), ('Biyoloji', 'Kalıtım'), ('Biyoloji', 'Ekoloji'),
  ('Biyoloji', 'Bitki Biyolojisi'), ('Biyoloji', 'Fotosentez')
) AS t(course, topic) ON t.course = c.name;

-- Kazanımlar: her konuya 3 kazanım (temel → soru çözme → ileri düzey) -----
-- Kod örneği: TYT-TEM-03-2 = TYT Temel Matematik, 3. konu, 2. kazanım
INSERT INTO yks.learning_outcomes (topic_id, code, description)
SELECT t.id,
       c.exam_type || '-' || upper(left(translate(c.name, 'çğıöşüÇĞİÖŞÜ', 'cgiosuCGIOSU'), 3))
         || '-' || lpad(t.rn::text, 2, '0') || '-' || k.n,
       t.name || ': ' || k.label
FROM (SELECT tp.*, row_number() OVER (PARTITION BY tp.course_id ORDER BY tp.id) AS rn
      FROM yks.topics tp) t
JOIN yks.courses c ON c.id = t.course_id
CROSS JOIN (VALUES (1, 'temel kavramları açıklar'),
                   (2, 'standart soruları çözer'),
                   (3, 'ileri düzey ve karma soruları çözer')) AS k(n, label);

-- Ön koşullar: aynı konudaki 2. kazanım 1.'yi, 3. kazanım 2.'yi gerektirir ----
INSERT INTO yks.outcome_prerequisites (outcome_id, prerequisite_id)
SELECT cur.id, prev.id
FROM yks.learning_outcomes cur
JOIN yks.learning_outcomes prev
  ON prev.topic_id = cur.topic_id
 AND right(prev.code, 1)::int = right(cur.code, 1)::int - 1;

-- Demo hesapları (şifre: Demo1234!) --------------------------------------
INSERT INTO yks.users (email, password_hash, role) VALUES
  ('admin@yks.test', '$2b$10$w3DCcw7yNiPISbw77.7xfO.IDaBfxdonWisgU5bcN3/ILFNOgR00y', 'admin'),
  ('koc@yks.test',   '$2b$10$w3DCcw7yNiPISbw77.7xfO.IDaBfxdonWisgU5bcN3/ILFNOgR00y', 'coach'),
  ('ogrenci@yks.test','$2b$10$w3DCcw7yNiPISbw77.7xfO.IDaBfxdonWisgU5bcN3/ILFNOgR00y', 'student');

INSERT INTO yks.coach_profiles (user_id, display_name, specialty)
SELECT id, 'Ayşe Demir', 'Matematik' FROM yks.users WHERE email = 'koc@yks.test';

INSERT INTO yks.student_profiles (user_id, display_name, exam_cycle_id)
SELECT u.id, 'Mehmet Yılmaz', ec.id
FROM yks.users u, yks.exam_cycles ec
WHERE u.email = 'ogrenci@yks.test' AND ec.exam_year = 2027;

COMMIT;


-- #####################################################################
-- 03_toplu_veri.sql
-- #####################################################################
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


-- #####################################################################
-- 04_indeksler.sql
-- #####################################################################
-- =====================================================================
-- 04 — İkincil indeksler
-- Çalıştırma sırası: 03_toplu_veri.sql'den SONRA.
-- (İndeksi veriden sonra oluşturmak, veriyi indeksli tabloya tek tek
--  eklemekten çok daha hızlıdır.)
--
-- PK, UNIQUE ve kısmi benzersiz indeks (uq_active_assignment) zaten
-- 01_schema.sql'de var. PostgreSQL yabancı anahtarlara otomatik indeks
-- KOYMAZ; aşağıdakiler en sık çalışan JOIN ve filtrelere göre seçildi.
-- Hangi sorgunun hangi indeksi kullandığı 06_indeks_karsilastirma.sql'de gösterilir.
-- =====================================================================

-- Koçun AKTİF öğrencileri (Öğrencilerim menüsü ve 5 sorgunun hepsi).
-- Kısmi indeks: yalnızca bitmemiş atamaları içerir, bu yüzden küçüktür.
CREATE INDEX ix_coach_assignments_active_coach
  ON yks.coach_assignments (coach_id) WHERE ends_at IS NULL;

-- Plan -> plan maddeleri JOIN'i (Planım, Öğrenci Detayı, S1, S4, S5).
-- En büyük tablo (~468 bin satır) olduğu için en çok fark yaratan indeks budur.
CREATE INDEX ix_plan_items_plan
  ON yks.plan_items (plan_id);

-- Öğrencinin denemeleri, en yeni önce (Denemeler menüsü, S2).
CREATE INDEX ix_practice_exams_student_date
  ON yks.practice_exams (student_id, taken_on DESC);

-- "Tekrar gerekli" kazanımlar (Kazanım Takibi, S3).
-- Kısmi indeks: 240 bin satırın yalnızca ~%3'ü (~8 bin satır) bu durumdadır.
CREATE INDEX ix_student_outcomes_review
  ON yks.student_outcomes (student_id) WHERE status = 'review_needed';

-- Bir kazanımın durum geçmişi (Kazanımlar menüsü).
CREATE INDEX ix_outcome_events_student_outcome
  ON yks.outcome_events (student_outcome_id, occurred_at);

-- Öğrencinin geri bildirimleri, en yeni önce (Geri Bildirimler menüsü).
CREATE INDEX ix_coach_feedback_student
  ON yks.coach_feedback (student_id, created_at DESC);

ANALYZE;


-- #####################################################################
-- 07_roller_ve_yetkiler.sql
-- #####################################################################
-- =====================================================================
-- 07 — Rol bazlı erişim güvenliği (GRANT / REVOKE)
-- Çalıştırma sırası: 04_indeksler.sql'den SONRA (postgres kullanıcısıyla).
--
-- Yapı:
--   yks_admin, yks_coach, yks_student : grup rolleri (giriş yapamaz, NOLOGIN).
--                                       Her uygulama rolünün tablo yetkileri burada.
--   yks_app                           : uygulamanın veritabanına bağlandığı tek kullanıcı (LOGIN).
--                                       Kendi başına hiçbir domain tablosuna yazamaz; yalnızca
--                                       girişte users tablosunu okuyabilir.
--
-- Uygulama her istekte, giriş yapan kullanıcının rolüne göre transaction başında
--     SET LOCAL ROLE yks_student;   (veya yks_coach / yks_admin)
-- çalıştırır. Böylece kod hatalı bir SQL çalıştırsa bile veritabanı, o rolün
-- yetkisi olmayan işlemi reddeder (ör. öğrenci geri bildirim yazamaz).
-- "Hangi satır kime ait" kontrolü ise uygulamada WHERE student_id = ? ile yapılır.
--
-- Not: CREATE ROLE tüm sunucu için geçerlidir. Betik tekrar çalıştırılabilsin diye
-- roller yalnızca yoksa oluşturulur.
-- =====================================================================

-- 1) Roller -----------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'yks_admin')   THEN CREATE ROLE yks_admin   NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'yks_coach')   THEN CREATE ROLE yks_coach   NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'yks_student') THEN CREATE ROLE yks_student NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'yks_app')     THEN CREATE ROLE yks_app; END IF;
END $$;
-- Şifreyi değiştirirseniz backend/src/main/resources/application.properties dosyasını da güncelleyin.
ALTER ROLE yks_app LOGIN NOINHERIT PASSWORD 'yks_app_2026';

-- yks_app üç rolün de üyesidir ama NOINHERIT olduğu için yetkilerini
-- kendiliğinden almaz; yalnızca SET ROLE ile o role geçtiğinde alır.
GRANT yks_admin, yks_coach, yks_student TO yks_app;

-- 2) Önce her şeyi kapat (en az yetki ilkesi) ---------------------------------
REVOKE ALL ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON SCHEMA yks FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA yks FROM PUBLIC, yks_admin, yks_coach, yks_student, yks_app;

GRANT USAGE ON SCHEMA yks TO yks_admin, yks_coach, yks_student, yks_app;

-- 3) Uygulama kullanıcısı: yalnızca giriş için users okuma ----------------------
GRANT SELECT ON yks.users TO yks_app;

-- 4) Ortak okuma yetkileri: müfredat kataloğu herkese açık ----------------------
GRANT SELECT ON yks.exam_cycles, yks.courses, yks.topics,
                yks.learning_outcomes, yks.outcome_prerequisites
  TO yks_admin, yks_coach, yks_student;

-- 5) ÖĞRENCİ ----------------------------------------------------------------
GRANT SELECT ON yks.users, yks.student_profiles, yks.coach_profiles, yks.coach_assignments,
                yks.study_plans, yks.plan_items, yks.student_outcomes, yks.outcome_events,
                yks.practice_exams, yks.practice_results, yks.coach_feedback,
                yks.v_practice_nets, yks.v_student_weekly_progress
  TO yks_student;
-- Plan maddesini tamamlama: SÜTUN BAZLI yetki. Öğrenci hedef dakikayı veya
-- teslim tarihini değiştiremez; yalnızca gerçekleşen değerleri yazabilir.
GRANT UPDATE (status, actual_minutes, actual_questions, completed_at, version)
  ON yks.plan_items TO yks_student;
-- Madde tamamlanınca kazanım "çalışılıyor" olur ve olay kaydı düşülür (rapordaki transaction 1).
GRANT INSERT ON yks.student_outcomes TO yks_student;
GRANT UPDATE (status, updated_at, version) ON yks.student_outcomes TO yks_student;
GRANT INSERT ON yks.outcome_events TO yks_student;
-- Deneme sonucu girme (rapordaki transaction 2).
GRANT INSERT ON yks.practice_exams, yks.practice_results TO yks_student;

-- 6) KOÇ --------------------------------------------------------------------
GRANT SELECT ON yks.users, yks.student_profiles, yks.coach_profiles, yks.coach_assignments,
                yks.study_plans, yks.plan_items, yks.student_outcomes, yks.outcome_events,
                yks.practice_exams, yks.practice_results, yks.coach_feedback,
                yks.v_practice_nets, yks.v_student_weekly_progress
  TO yks_coach;
-- Haftalık plan oluşturma, madde ekleme/silme, yayımlama.
GRANT INSERT ON yks.study_plans TO yks_coach;
GRANT UPDATE (status) ON yks.study_plans TO yks_coach;
GRANT INSERT, DELETE ON yks.plan_items TO yks_coach;
-- Kazanım durumu belirleme (rapordaki transaction 4).
GRANT INSERT ON yks.student_outcomes TO yks_coach;
GRANT UPDATE (status, updated_at, version) ON yks.student_outcomes TO yks_coach;
GRANT INSERT ON yks.outcome_events TO yks_coach;
-- Geri bildirim yazma.
GRANT INSERT ON yks.coach_feedback TO yks_coach;

-- 7) ADMIN ------------------------------------------------------------------
-- Her şeyi okuyabilir; kullanıcı, atama ve müfredat yönetimi yapar.
GRANT SELECT ON ALL TABLES IN SCHEMA yks TO yks_admin;
GRANT INSERT, UPDATE ON yks.users, yks.student_profiles, yks.coach_profiles TO yks_admin;
GRANT INSERT, UPDATE ON yks.coach_assignments TO yks_admin;          -- koç değiştirme (transaction 3)
GRANT INSERT, UPDATE, DELETE ON yks.exam_cycles, yks.courses, yks.topics,
                               yks.learning_outcomes, yks.outcome_prerequisites TO yks_admin;
-- Admin kullanıcı SİLEMEZ; yalnızca pasifleştirir (users.status = 'inactive').
-- Bu yüzden users tablosunda DELETE yetkisi verilmedi.

-- 8) Kontrol: hangi rol hangi tabloda ne yapabilir? ---------------------------
SELECT grantee AS rol, table_name AS tablo,
       string_agg(privilege_type, ', ' ORDER BY privilege_type) AS yetkiler
FROM information_schema.role_table_grants
WHERE table_schema = 'yks' AND grantee LIKE 'yks\_%'
GROUP BY grantee, table_name
ORDER BY grantee, table_name;
