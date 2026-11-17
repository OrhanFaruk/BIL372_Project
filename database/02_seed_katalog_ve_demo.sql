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
