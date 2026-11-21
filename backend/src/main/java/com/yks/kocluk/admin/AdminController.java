package com.yks.kocluk.admin;

import com.yks.kocluk.auth.AuthController;
import com.yks.kocluk.db.Db;
import com.yks.kocluk.web.ApiException;
import com.yks.kocluk.web.SessionUser;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestAttribute;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * ADMIN PANELİ (ara rapor 4.3)
 *   Kullanıcılar, Koç Atamaları, Müfredat, Raporlar
 * Tüm sorgular "yks_admin" veritabanı rolüyle çalışır.
 */
@RestController
@RequestMapping("/api/admin")
public class AdminController {

    private static final Set<String> EXAM_TYPES = Set.of("TYT", "AYT", "YDT");

    private final Db db;

    public AdminController(Db db) {
        this.db = db;
    }

    // =================================================================
    // Kullanıcılar: listeleme, hesap açma, pasifleştirme
    // =================================================================
    @GetMapping("/users")
    public List<Map<String, Object>> users(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                           @RequestParam(required = false) String role,
                                           @RequestParam(required = false) String q) {
        String roleFilter = role == null || role.isBlank() ? null : role;
        String search = q == null || q.isBlank() ? null : q.trim();
        return db.transaction(me.dbRole(), tx -> tx.query("""
                SELECT u.id, u.email, u.role, u.status, u.created_at,
                       coalesce(sp.display_name, cp.display_name) AS display_name
                FROM yks.users u
                LEFT JOIN yks.student_profiles sp ON sp.user_id = u.id
                LEFT JOIN yks.coach_profiles cp   ON cp.user_id = u.id
                WHERE (?::text IS NULL OR u.role = ?::text)
                  AND (?::text IS NULL
                       OR u.email ILIKE '%' || ?::text || '%'
                       OR coalesce(sp.display_name, cp.display_name) ILIKE '%' || ?::text || '%')
                ORDER BY u.id
                LIMIT 100
                """, roleFilter, roleFilter, search, search, search));
    }

    public record NewUserRequest(String email, String password, String role,
                                 String displayName, String specialty) {
    }

    /** Hesap + profil tek transaction'da açılır: profil eklenemezse kullanıcı da eklenmez. */
    @PostMapping("/users")
    public Map<String, Object> createUser(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                          @RequestBody NewUserRequest body) {
        if (body.email() == null || body.email().isBlank() || body.password() == null || body.password().length() < 8) {
            throw ApiException.badRequest("E-posta gerekli, şifre en az 8 karakter olmalı.");
        }
        if (!Set.of("student", "coach").contains(body.role())) {
            throw ApiException.badRequest("Rol öğrenci veya koç olmalı.");
        }
        if (body.displayName() == null || body.displayName().isBlank()) {
            throw ApiException.badRequest("Ad soyad gerekli.");
        }
        String hash = AuthController.PASSWORDS.encode(body.password());

        return db.transaction(me.dbRole(), tx -> {
            long id = tx.insertReturningId("""
                    INSERT INTO yks.users (email, password_hash, role)
                    VALUES (?, ?, ?) RETURNING id
                    """, body.email().trim().toLowerCase(java.util.Locale.ROOT), hash, body.role());

            if ("student".equals(body.role())) {
                // Öğrenci aktif sınav döngüsüne kaydedilir.
                Map<String, Object> cycle = tx.queryOne("""
                        SELECT id FROM yks.exam_cycles WHERE status = 'active'
                        ORDER BY exam_year LIMIT 1
                        """);
                if (cycle == null) {
                    throw ApiException.badRequest("Aktif sınav döngüsü yok; önce Müfredat'tan ekleyin.");
                }
                tx.update("""
                        INSERT INTO yks.student_profiles (user_id, display_name, exam_cycle_id)
                        VALUES (?, ?, ?)
                        """, id, body.displayName().trim(), cycle.get("id"));
            } else {
                tx.update("""
                        INSERT INTO yks.coach_profiles (user_id, display_name, specialty)
                        VALUES (?, ?, ?)
                        """, id, body.displayName().trim(), body.specialty());
            }
            return Map.<String, Object>of("id", id, "message", "Hesap oluşturuldu.");
        });
    }

    public record StatusRequest(String status) {
    }

    /** Kullanıcı silinmez, pasifleştirilir; geçmiş verileri (plan, deneme) korunur. */
    @PatchMapping("/users/{userId}/status")
    public Map<String, Object> setStatus(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                         @PathVariable long userId,
                                         @RequestBody StatusRequest body) {
        if (!Set.of("active", "inactive").contains(body.status())) {
            throw ApiException.badRequest("Durum 'active' veya 'inactive' olmalı.");
        }
        if (userId == me.id()) {
            throw ApiException.badRequest("Kendi hesabınızı pasifleştiremezsiniz.");
        }
        return db.transaction(me.dbRole(), tx -> {
            int n = tx.update("UPDATE yks.users SET status = ? WHERE id = ?", body.status(), userId);
            if (n == 0) {
                throw ApiException.notFound("Kullanıcı bulunamadı.");
            }
            return Map.<String, Object>of("message", "Durum güncellendi.");
        });
    }

    // =================================================================
    // Koç Atamaları
    // =================================================================
    @GetMapping("/assignments")
    public List<Map<String, Object>> assignments(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                                 @RequestParam(required = false) String q) {
        String search = q == null || q.isBlank() ? null : q.trim();
        return db.transaction(me.dbRole(), tx -> tx.query("""
                SELECT sp.user_id AS student_id, sp.display_name AS student_name, u.email AS student_email,
                       ca.coach_id, cp.display_name AS coach_name, ca.starts_at
                FROM yks.student_profiles sp
                JOIN yks.users u ON u.id = sp.user_id
                LEFT JOIN yks.coach_assignments ca ON ca.student_id = sp.user_id AND ca.ends_at IS NULL
                LEFT JOIN yks.coach_profiles cp    ON cp.user_id = ca.coach_id
                WHERE ?::text IS NULL
                   OR sp.display_name ILIKE '%' || ?::text || '%'
                   OR u.email ILIKE '%' || ?::text || '%'
                ORDER BY sp.display_name, sp.user_id
                LIMIT 100
                """, search, search, search));
    }

    @GetMapping("/coaches")
    public List<Map<String, Object>> coaches(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> tx.query("""
                SELECT cp.user_id AS coach_id, cp.display_name, cp.specialty,
                       count(ca.id) AS active_students
                FROM yks.coach_profiles cp
                JOIN yks.users u ON u.id = cp.user_id AND u.status = 'active'
                LEFT JOIN yks.coach_assignments ca ON ca.coach_id = cp.user_id AND ca.ends_at IS NULL
                GROUP BY cp.user_id, cp.display_name, cp.specialty
                ORDER BY cp.display_name
                """));
    }

    @GetMapping("/assignments/{studentId}/history")
    public List<Map<String, Object>> assignmentHistory(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                                       @PathVariable long studentId) {
        return db.transaction(me.dbRole(), tx -> tx.query("""
                SELECT ca.id, cp.display_name AS coach_name, ca.starts_at, ca.ends_at
                FROM yks.coach_assignments ca
                JOIN yks.coach_profiles cp ON cp.user_id = ca.coach_id
                WHERE ca.student_id = ?
                ORDER BY ca.starts_at DESC
                """, studentId));
    }

    public record AssignRequest(Long studentId, Long coachId) {
    }

    /**
     * TRANSACTION 3 — Koç değiştirme (ara rapor 4.4)
     *   1. coach_assignments : öğrencinin aktif ataması bitirilir (ends_at = now())
     *   2. coach_assignments : yeni koçla yeni atama eklenir
     * Kısmi benzersiz indeks (uq_active_assignment) aynı anda iki aktif koça izin vermez.
     * Hata olursa eski atama aynen korunur (ROLLBACK).
     */
    @PostMapping("/assignments")
    public Map<String, Object> assign(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                      @RequestBody AssignRequest body) {
        if (body.studentId() == null || body.coachId() == null) {
            throw ApiException.badRequest("Öğrenci ve koç seçilmeli.");
        }
        return db.transaction(me.dbRole(), tx -> {
            Map<String, Object> coach = tx.queryOne("""
                    SELECT cp.user_id FROM yks.coach_profiles cp
                    JOIN yks.users u ON u.id = cp.user_id
                    WHERE cp.user_id = ? AND u.status = 'active'
                    """, body.coachId());
            if (coach == null) {
                throw ApiException.badRequest("Koç bulunamadı veya pasif.");
            }
            Map<String, Object> current = tx.queryOne("""
                    SELECT id, coach_id FROM yks.coach_assignments
                    WHERE student_id = ? AND ends_at IS NULL
                    FOR UPDATE
                    """, body.studentId());
            if (current != null && ((Number) current.get("coach_id")).longValue() == body.coachId()) {
                throw ApiException.badRequest("Öğrenci zaten bu koça atanmış.");
            }

            // 1) Eski atamayı bitir
            if (current != null) {
                tx.update("UPDATE yks.coach_assignments SET ends_at = now() WHERE id = ?", current.get("id"));
            }
            // 2) Yeni atamayı ekle (öğrenci yoksa FK hatası -> ROLLBACK)
            tx.update("""
                    INSERT INTO yks.coach_assignments (coach_id, student_id)
                    VALUES (?, ?)
                    """, body.coachId(), body.studentId());
            return Map.<String, Object>of("message",
                    current == null ? "Koç atandı." : "Koç değiştirildi; eski atama sonlandırıldı.");
        });
    }

    // =================================================================
    // Müfredat: sınav döngüsü, ders, konu, kazanım, ön koşul
    // =================================================================
    @GetMapping("/curriculum")
    public Map<String, Object> curriculum(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> {
            Map<String, Object> r = new LinkedHashMap<>();
            r.put("cycles", tx.query("SELECT id, exam_year, status FROM yks.exam_cycles ORDER BY exam_year DESC"));
            r.put("courses", tx.query("""
                    SELECT id, exam_cycle_id, exam_type, name, question_count
                    FROM yks.courses ORDER BY exam_cycle_id, exam_type DESC, id
                    """));
            r.put("topics", tx.query("SELECT id, course_id, name FROM yks.topics ORDER BY course_id, id"));
            r.put("outcomes", tx.query("""
                    SELECT id, topic_id, code, description, active
                    FROM yks.learning_outcomes ORDER BY topic_id, code
                    """));
            r.put("prerequisites", tx.query("""
                    SELECT op.outcome_id, o.code AS outcome_code,
                           op.prerequisite_id, p.code AS prerequisite_code
                    FROM yks.outcome_prerequisites op
                    JOIN yks.learning_outcomes o ON o.id = op.outcome_id
                    JOIN yks.learning_outcomes p ON p.id = op.prerequisite_id
                    ORDER BY o.code
                    """));
            return r;
        });
    }

    public record CycleRequest(Integer examYear, String status) {
    }

    @PostMapping("/curriculum/cycles")
    public Map<String, Object> addCycle(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                        @RequestBody CycleRequest b) {
        if (b.examYear() == null) {
            throw ApiException.badRequest("Sınav yılı gerekli.");
        }
        String status = b.status() == null ? "planned" : b.status();
        return db.transaction(me.dbRole(), tx -> Map.<String, Object>of("id", tx.insertReturningId(
                "INSERT INTO yks.exam_cycles (exam_year, status) VALUES (?, ?) RETURNING id",
                b.examYear(), status)));
    }

    public record CourseRequest(Long examCycleId, String examType, String name, Integer questionCount) {
    }

    @PostMapping("/curriculum/courses")
    public Map<String, Object> addCourse(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                         @RequestBody CourseRequest b) {
        if (b.examCycleId() == null || !EXAM_TYPES.contains(b.examType()) || isBlank(b.name()) || b.questionCount() == null) {
            throw ApiException.badRequest("Döngü, sınav türü (TYT/AYT/YDT), ders adı ve soru sayısı gerekli.");
        }
        return db.transaction(me.dbRole(), tx -> Map.<String, Object>of("id", tx.insertReturningId("""
                INSERT INTO yks.courses (exam_cycle_id, exam_type, name, question_count)
                VALUES (?, ?, ?, ?) RETURNING id
                """, b.examCycleId(), b.examType(), b.name().trim(), b.questionCount())));
    }

    public record TopicRequest(Long courseId, String name) {
    }

    @PostMapping("/curriculum/topics")
    public Map<String, Object> addTopic(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                        @RequestBody TopicRequest b) {
        if (b.courseId() == null || isBlank(b.name())) {
            throw ApiException.badRequest("Ders ve konu adı gerekli.");
        }
        return db.transaction(me.dbRole(), tx -> Map.<String, Object>of("id", tx.insertReturningId(
                "INSERT INTO yks.topics (course_id, name) VALUES (?, ?) RETURNING id",
                b.courseId(), b.name().trim())));
    }

    public record OutcomeRequest(Long topicId, String code, String description) {
    }

    @PostMapping("/curriculum/outcomes")
    public Map<String, Object> addOutcome(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                          @RequestBody OutcomeRequest b) {
        if (b.topicId() == null || isBlank(b.code()) || isBlank(b.description())) {
            throw ApiException.badRequest("Konu, kazanım kodu ve açıklama gerekli.");
        }
        return db.transaction(me.dbRole(), tx -> Map.<String, Object>of("id", tx.insertReturningId("""
                INSERT INTO yks.learning_outcomes (topic_id, code, description)
                VALUES (?, ?, ?) RETURNING id
                """, b.topicId(), b.code().trim(), b.description().trim())));
    }

    public record PrerequisiteRequest(Long outcomeId, Long prerequisiteId) {
    }

    @PostMapping("/curriculum/prerequisites")
    public Map<String, Object> addPrerequisite(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                               @RequestBody PrerequisiteRequest b) {
        if (b.outcomeId() == null || b.prerequisiteId() == null) {
            throw ApiException.badRequest("Kazanım ve ön koşul seçilmeli.");
        }
        // Kazanımın kendi ön koşulu olması CHECK kısıtıyla reddedilir.
        return db.transaction(me.dbRole(), tx -> {
            tx.update("INSERT INTO yks.outcome_prerequisites (outcome_id, prerequisite_id) VALUES (?, ?)",
                    b.outcomeId(), b.prerequisiteId());
            return Map.<String, Object>of("message", "Ön koşul eklendi.");
        });
    }

    @DeleteMapping("/curriculum/prerequisites")
    public Map<String, Object> deletePrerequisite(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                                  @RequestParam long outcomeId,
                                                  @RequestParam long prerequisiteId) {
        return db.transaction(me.dbRole(), tx -> {
            tx.update("DELETE FROM yks.outcome_prerequisites WHERE outcome_id = ? AND prerequisite_id = ?",
                    outcomeId, prerequisiteId);
            return Map.<String, Object>of("message", "Ön koşul silindi.");
        });
    }

    // =================================================================
    // Raporlar: tablo satır sayıları ve genel istatistikler
    // =================================================================
    @GetMapping("/reports")
    public Map<String, Object> reports(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> {
            Map<String, Object> r = new LinkedHashMap<>();
            r.put("tableCounts", tx.query("""
                    SELECT 'users' AS table_name, count(*) AS row_count FROM yks.users
                    UNION ALL SELECT 'exam_cycles', count(*) FROM yks.exam_cycles
                    UNION ALL SELECT 'student_profiles', count(*) FROM yks.student_profiles
                    UNION ALL SELECT 'coach_profiles', count(*) FROM yks.coach_profiles
                    UNION ALL SELECT 'coach_assignments', count(*) FROM yks.coach_assignments
                    UNION ALL SELECT 'courses', count(*) FROM yks.courses
                    UNION ALL SELECT 'topics', count(*) FROM yks.topics
                    UNION ALL SELECT 'learning_outcomes', count(*) FROM yks.learning_outcomes
                    UNION ALL SELECT 'outcome_prerequisites', count(*) FROM yks.outcome_prerequisites
                    UNION ALL SELECT 'student_outcomes', count(*) FROM yks.student_outcomes
                    UNION ALL SELECT 'outcome_events', count(*) FROM yks.outcome_events
                    UNION ALL SELECT 'study_plans', count(*) FROM yks.study_plans
                    UNION ALL SELECT 'plan_items', count(*) FROM yks.plan_items
                    UNION ALL SELECT 'practice_exams', count(*) FROM yks.practice_exams
                    UNION ALL SELECT 'practice_results', count(*) FROM yks.practice_results
                    UNION ALL SELECT 'coach_feedback', count(*) FROM yks.coach_feedback
                    ORDER BY row_count DESC
                    """));
            r.put("stats", tx.queryOne("""
                    SELECT
                      (SELECT count(*) FROM yks.users WHERE role = 'student' AND status = 'active') AS active_students,
                      (SELECT count(*) FROM yks.users WHERE role = 'coach'   AND status = 'active') AS active_coaches,
                      (SELECT count(*) FROM yks.practice_exams
                        WHERE taken_on >= current_date - 30)                                         AS exams_last_30_days,
                      (SELECT round(100.0 * count(*) FILTER (WHERE status = 'completed') / nullif(count(*), 0), 1)
                         FROM yks.plan_items
                        WHERE due_date >= current_date - 28 AND due_date < current_date)              AS completion_rate_4_weeks
                    """));
            return r;
        });
    }

    private static boolean isBlank(String s) {
        return s == null || s.isBlank();
    }
}
