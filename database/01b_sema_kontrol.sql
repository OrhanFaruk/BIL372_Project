-- NOT: Bu betik BOŞ şema üzerinde çalışır (01_schema.sql'den hemen sonra, 02'den önce).
--      Sonunda ROLLBACK yaptığı için veritabanında değişiklik bırakmaz.
-- YKS Koçluk Sistemi — 01_schema.sql kontrol betiği
-- Kullanım: önce 01_schema.sql, sonra bu dosya çalıştırılır.
-- Her test sonucu "GEÇTİ" / "KALDI" olarak yazdırılır.
-- Betik sonunda her şey ROLLBACK edilir; veritabanında hiçbir değişiklik kalmaz.

BEGIN;

DO $$
DECLARE
  n int;
BEGIN
  -- 1) Yapı kontrolleri ------------------------------------------------
  SELECT count(*) INTO n FROM information_schema.tables
   WHERE table_schema = 'yks' AND table_type = 'BASE TABLE';
  RAISE NOTICE '% 1. Tablo sayısı 16 (bulunan: %)', CASE WHEN n = 16 THEN 'GEÇTİ' ELSE 'KALDI' END, n;

  SELECT count(*) INTO n FROM information_schema.views WHERE table_schema = 'yks';
  RAISE NOTICE '% 2. View sayısı 2 (bulunan: %)', CASE WHEN n = 2 THEN 'GEÇTİ' ELSE 'KALDI' END, n;

  SELECT count(*) INTO n FROM information_schema.table_constraints
   WHERE table_schema = 'yks' AND constraint_type = 'PRIMARY KEY';
  RAISE NOTICE '% 3. Her tablonun birincil anahtarı var (PK sayısı: %)', CASE WHEN n = 16 THEN 'GEÇTİ' ELSE 'KALDI' END, n;

  SELECT count(*) INTO n FROM information_schema.table_constraints
   WHERE table_schema = 'yks' AND constraint_type = 'FOREIGN KEY';
  RAISE NOTICE '% 4. Yabancı anahtar sayısı 22 (bulunan: %)', CASE WHEN n = 22 THEN 'GEÇTİ' ELSE 'KALDI' END, n;

  -- Örnek veri (testler için) -----------------------------------------
  INSERT INTO yks.users(email, password_hash, role) VALUES
    ('koc@test', 'x', 'coach'), ('ogr1@test', 'x', 'student'), ('ogr2@test', 'x', 'student');
  INSERT INTO yks.exam_cycles(exam_year) VALUES (2027);
  INSERT INTO yks.coach_profiles(user_id, display_name)
    SELECT id, 'Koç' FROM yks.users WHERE email = 'koc@test';
  INSERT INTO yks.student_profiles(user_id, display_name, exam_cycle_id)
    SELECT u.id, 'Öğrenci', e.id FROM yks.users u, yks.exam_cycles e WHERE u.email LIKE 'ogr%';
  INSERT INTO yks.courses(exam_cycle_id, exam_type, name, question_count)
    SELECT id, 'TYT', 'Matematik', 40 FROM yks.exam_cycles;
  INSERT INTO yks.topics(course_id, name) SELECT id, 'Problemler' FROM yks.courses;
  INSERT INTO yks.learning_outcomes(topic_id, code, description) SELECT id, 'M1', 'Yaş problemleri' FROM yks.topics;
  INSERT INTO yks.coach_assignments(coach_id, student_id)
    SELECT c.user_id, s.user_id FROM yks.coach_profiles c, yks.student_profiles s
    WHERE s.user_id = (SELECT id FROM yks.users WHERE email = 'ogr1@test');
  INSERT INTO yks.study_plans(student_id, coach_id, week_start)
    SELECT s.user_id, c.user_id, DATE '2026-10-19' FROM yks.student_profiles s, yks.coach_profiles c
    WHERE s.user_id = (SELECT id FROM yks.users WHERE email = 'ogr1@test');
  RAISE NOTICE 'GEÇTİ 5. Geçerli örnek veri hatasız eklendi';

  -- 2) Kısıt kontrolleri: her biri REDDEDİLMELİ ------------------------
  BEGIN
    INSERT INTO yks.users(email, password_hash, role) VALUES ('koc@test', 'x', 'coach');
    RAISE NOTICE 'KALDI 6. Aynı e-posta ikinci kez eklenebildi';
  EXCEPTION WHEN unique_violation THEN RAISE NOTICE 'GEÇTİ 6. Aynı e-posta reddedildi (UQ)'; END;

  BEGIN
    INSERT INTO yks.users(email, password_hash, role) VALUES ('x@test', 'x', 'teacher');
    RAISE NOTICE 'KALDI 7. Geçersiz rol eklenebildi';
  EXCEPTION WHEN check_violation THEN RAISE NOTICE 'GEÇTİ 7. Geçersiz rol reddedildi (CHECK)'; END;

  BEGIN
    INSERT INTO yks.coach_assignments(coach_id, student_id)
      SELECT c.user_id, s.user_id FROM yks.coach_profiles c, yks.student_profiles s
      WHERE s.user_id = (SELECT id FROM yks.users WHERE email = 'ogr1@test');
    RAISE NOTICE 'KALDI 8. Öğrenciye ikinci aktif koç atanabildi';
  EXCEPTION WHEN unique_violation THEN RAISE NOTICE 'GEÇTİ 8. İkinci aktif koç reddedildi (kısmi UQ)'; END;

  BEGIN
    UPDATE yks.coach_assignments SET ends_at = now() + interval '1 second';
    INSERT INTO yks.coach_assignments(coach_id, student_id)
      SELECT c.user_id, s.user_id FROM yks.coach_profiles c, yks.student_profiles s
      WHERE s.user_id = (SELECT id FROM yks.users WHERE email = 'ogr1@test');
    RAISE NOTICE 'GEÇTİ 9. Eski atama bitirilince yeni atama yapılabildi';
  EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'KALDI 9. Eski atama bitirildiği hâlde yeni atama yapılamadı: %', SQLERRM; END;

  BEGIN
    INSERT INTO yks.study_plans(student_id, coach_id, week_start)
      SELECT s.user_id, c.user_id, DATE '2026-10-21' FROM yks.student_profiles s, yks.coach_profiles c LIMIT 1;
    RAISE NOTICE 'KALDI 10. Pazartesi olmayan hafta başlangıcı eklenebildi';
  EXCEPTION WHEN check_violation THEN RAISE NOTICE 'GEÇTİ 10. Pazartesi olmayan hafta reddedildi (CHECK)'; END;

  BEGIN
    INSERT INTO yks.study_plans(student_id, coach_id, week_start)
      SELECT s.user_id, c.user_id, DATE '2026-10-19' FROM yks.student_profiles s, yks.coach_profiles c
      WHERE s.user_id = (SELECT id FROM yks.users WHERE email = 'ogr1@test');
    RAISE NOTICE 'KALDI 11. Aynı öğrenciye aynı hafta için ikinci plan eklenebildi';
  EXCEPTION WHEN unique_violation THEN RAISE NOTICE 'GEÇTİ 11. Aynı hafta için ikinci plan reddedildi (UQ)'; END;

  BEGIN
    INSERT INTO yks.plan_items(plan_id, outcome_id, due_date, target_minutes, status)
      SELECT p.id, lo.id, DATE '2026-10-21', 60, 'completed' FROM yks.study_plans p, yks.learning_outcomes lo;
    RAISE NOTICE 'KALDI 12. Gerçekleşen süre girilmeden madde tamamlanabildi';
  EXCEPTION WHEN check_violation THEN RAISE NOTICE 'GEÇTİ 12. Süresi girilmemiş tamamlama reddedildi (CHECK)'; END;

  BEGIN
    INSERT INTO yks.outcome_prerequisites SELECT id, id FROM yks.learning_outcomes;
    RAISE NOTICE 'KALDI 13. Kazanım kendi ön koşulu yapılabildi';
  EXCEPTION WHEN check_violation THEN RAISE NOTICE 'GEÇTİ 13. Kazanımın kendi ön koşulu olması reddedildi (CHECK)'; END;

  BEGIN
    INSERT INTO yks.practice_exams(student_id, exam_type, taken_on) VALUES (999999, 'TYT', CURRENT_DATE);
    RAISE NOTICE 'KALDI 14. Olmayan öğrenciye deneme eklenebildi';
  EXCEPTION WHEN foreign_key_violation THEN RAISE NOTICE 'GEÇTİ 14. Olmayan öğrenciye deneme reddedildi (FK)'; END;

  -- 3) Silme kuralları -------------------------------------------------
  BEGIN
    DELETE FROM yks.exam_cycles;
    RAISE NOTICE 'KALDI 15. Kullanılan sınav döngüsü silinebildi';
  EXCEPTION WHEN foreign_key_violation THEN RAISE NOTICE 'GEÇTİ 15. Kullanılan sınav döngüsü silinemedi (RESTRICT)'; END;

  INSERT INTO yks.practice_exams(student_id, exam_type, taken_on)
    SELECT user_id, 'TYT', CURRENT_DATE FROM yks.student_profiles LIMIT 1;
  INSERT INTO yks.practice_results(practice_exam_id, course_id, correct, incorrect, blank)
    SELECT pe.id, c.id, 28, 8, 4 FROM yks.practice_exams pe, yks.courses c;
  DELETE FROM yks.practice_exams;
  SELECT count(*) INTO n FROM yks.practice_results;
  RAISE NOTICE '% 16. Deneme silinince ders sonuçları da silindi (CASCADE)', CASE WHEN n = 0 THEN 'GEÇTİ' ELSE 'KALDI' END;

  -- 4) View kontrolü ---------------------------------------------------
  INSERT INTO yks.practice_exams(student_id, exam_type, taken_on)
    SELECT user_id, 'TYT', CURRENT_DATE FROM yks.student_profiles LIMIT 1;
  INSERT INTO yks.practice_results(practice_exam_id, course_id, correct, incorrect, blank)
    SELECT pe.id, c.id, 28, 8, 4 FROM yks.practice_exams pe, yks.courses c;
  SELECT count(*) INTO n FROM yks.v_practice_nets WHERE net = 26;
  RAISE NOTICE '% 17. v_practice_nets neti doğru hesaplıyor (28 - 8/4 = 26)', CASE WHEN n = 1 THEN 'GEÇTİ' ELSE 'KALDI' END;
END $$;

ROLLBACK;   -- test verilerinin hiçbiri kalıcı olmaz
