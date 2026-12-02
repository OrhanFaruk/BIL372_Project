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
