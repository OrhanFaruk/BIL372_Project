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
