-- =====================================================================
-- 05 — Beş analitik sorgu (ara rapordaki sorguların aynısı)
-- Her sorgu: en az 3 tablo JOIN + alt sorgu (CTE / IN / NOT EXISTS)
--            + GROUP BY/HAVING veya pencere fonksiyonu.
--
-- Uygulamada koç kimliği ve tarih JDBC parametresi (?) olarak verilir.
-- Bu dosyada DBeaver'da doğrudan çalışabilmeleri için:
--   koç      = demo koç (koc@yks.test)
--   başlangıç = 4 hafta önceki pazartesi
-- DBeaver'da imleci bir sorgunun içine koyup Ctrl+Enter ile tek tek çalıştırın.
-- =====================================================================

-- Q1: Koçun aktif öğrencilerinden son dönemde plan tamamlama oranı yüzde 50 altında olanlar.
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

-- Q2: Öğrenci ve ders bazında son üç deneme neti ve bir önceki denemeye göre değişim.
WITH ranked AS (
  SELECT pe.student_id, c.id AS course_id, c.name AS course_name,
         pe.taken_on, pr.correct - pr.incorrect / 4.0 AS net,
         row_number() OVER (PARTITION BY pe.student_id, c.id
                            ORDER BY pe.taken_on DESC, pe.id DESC) AS rn
  FROM yks.practice_exams pe
  JOIN yks.practice_results pr ON pr.practice_exam_id = pe.id
  JOIN yks.courses c           ON c.id = pr.course_id
  WHERE pe.student_id IN (                -- alt sorgu: koçun aktif öğrencileri
    SELECT ca.student_id FROM yks.coach_assignments ca
    WHERE ca.coach_id = (SELECT id FROM yks.users WHERE email = 'koc@yks.test') AND ca.ends_at IS NULL
  )
)
SELECT student_id, course_id, course_name, taken_on, net,
       net - lag(net) OVER (PARTITION BY student_id, course_id
                            ORDER BY taken_on, rn DESC) AS change_from_previous
FROM ranked
WHERE rn <= 3;

-- Q3: Koçun portföyünde en az iki öğrencide "review_needed" olan kazanımlar (ders ve konu ile).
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

-- Q4: En az iki kez planlanıp süresi geçmiş, ama hiç tamamlanmamış kazanımlar.
SELECT p.student_id, sp.display_name, lo.code, lo.description,
       count(*) AS overdue_items
FROM yks.study_plans p
JOIN yks.student_profiles sp  ON sp.user_id = p.student_id
JOIN yks.plan_items pi        ON pi.plan_id = p.id
JOIN yks.learning_outcomes lo ON lo.id = pi.outcome_id
WHERE p.student_id IN (                   -- alt sorgu: koçun aktif öğrencileri
    SELECT ca.student_id FROM yks.coach_assignments ca
    WHERE ca.coach_id = (SELECT id FROM yks.users WHERE email = 'koc@yks.test') AND ca.ends_at IS NULL
  )
  AND pi.status = 'open' AND pi.due_date < CURRENT_DATE
  AND NOT EXISTS (                        -- alt sorgu: bu kazanım hiç tamamlanmamış
    SELECT 1
    FROM yks.plan_items pi2
    JOIN yks.study_plans p2 ON p2.id = pi2.plan_id
    WHERE p2.student_id = p.student_id
      AND pi2.outcome_id = pi.outcome_id
      AND pi2.status = 'completed'
  )
GROUP BY p.student_id, sp.display_name, lo.code, lo.description
HAVING count(*) >= 2;

-- Q5: Koç portföyünde öğrenci başına gerçekleşen çalışma süresi, portföy ortalaması ve sıralama.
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
