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
