package com.yks.kocluk.student;

import com.yks.kocluk.db.Db;
import com.yks.kocluk.web.ApiException;
import com.yks.kocluk.web.SessionUser;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestAttribute;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.LocalDate;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * ÖĞRENCİ PANELİ (ara rapor 4.1)
 *   Ana Sayfa, Planım, Çalışma Geçmişi, Kazanımlar, Denemeler, Geri Bildirimler, Profil
 *
 * Tüm sorgular "yks_student" veritabanı rolüyle çalışır ve
 * WHERE ... student_id = ? ile yalnızca giriş yapan öğrencinin verisini okur.
 */
@RestController
@RequestMapping("/api/student")
public class StudentController {

    private final Db db;

    public StudentController(Db db) {
        this.db = db;
    }

    // -----------------------------------------------------------------
    // Ana Sayfa: bu haftanın planı, son denemeler, kazanım özeti
    // -----------------------------------------------------------------
    @GetMapping("/home")
    public Map<String, Object> home(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> {
            Map<String, Object> result = new LinkedHashMap<>();
            result.put("thisWeek", tx.queryOne("""
                    SELECT p.week_start,
                           count(pi.id)                                        AS planned_items,
                           count(pi.id) FILTER (WHERE pi.status = 'completed') AS completed_items,
                           coalesce(sum(pi.target_minutes), 0)                 AS target_minutes,
                           coalesce(sum(pi.actual_minutes), 0)                 AS actual_minutes
                    FROM yks.study_plans p
                    LEFT JOIN yks.plan_items pi ON pi.plan_id = p.id
                    WHERE p.student_id = ? AND p.status = 'published'
                      AND p.week_start = date_trunc('week', current_date)::date
                    GROUP BY p.week_start
                    """, me.id()));
            result.put("recentExams", recentExams(tx, me.id(), 5));
            result.put("outcomeSummary", tx.query("""
                    SELECT status, count(*) AS count
                    FROM yks.student_outcomes
                    WHERE student_id = ?
                    GROUP BY status
                    """, me.id()));
            return result;
        });
    }

    // -----------------------------------------------------------------
    // Planım: yayımlanmış haftalık plan ve maddeleri
    // -----------------------------------------------------------------
    @GetMapping("/plan")
    public Map<String, Object> plan(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                    @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate week) {
        LocalDate day = week != null ? week : LocalDate.now();
        return db.transaction(me.dbRole(), tx -> {
            Map<String, Object> result = new LinkedHashMap<>();
            // Öğrenci yalnızca koçunun YAYIMLADIĞI planları görür (taslaklar gizli).
            Map<String, Object> plan = tx.queryOne("""
                    SELECT p.id, p.week_start, p.status, cp.display_name AS coach_name
                    FROM yks.study_plans p
                    JOIN yks.coach_profiles cp ON cp.user_id = p.coach_id
                    WHERE p.student_id = ? AND p.status = 'published'
                      AND p.week_start = date_trunc('week', ?::date)::date
                    """, me.id(), day);
            result.put("plan", plan);
            result.put("items", plan == null ? List.of() : tx.query("""
                    SELECT pi.id, pi.due_date, pi.target_minutes, pi.status,
                           pi.actual_minutes, pi.actual_questions, pi.completed_at,
                           lo.code, lo.description, t.name AS topic_name, c.name AS course_name, c.exam_type
                    FROM yks.plan_items pi
                    JOIN yks.learning_outcomes lo ON lo.id = pi.outcome_id
                    JOIN yks.topics t             ON t.id  = lo.topic_id
                    JOIN yks.courses c            ON c.id  = t.course_id
                    WHERE pi.plan_id = ?
                    ORDER BY pi.due_date, pi.id
                    """, plan.get("id")));
            // Hafta seçici için: yayımlanmış son 12 hafta
            result.put("weeks", tx.query("""
                    SELECT week_start FROM yks.study_plans
                    WHERE student_id = ? AND status = 'published'
                    ORDER BY week_start DESC LIMIT 12
                    """, me.id()));
            return result;
        });
    }

    public record CompleteItemRequest(Integer actualMinutes, Integer actualQuestions) {
    }

    /**
     * TRANSACTION 1 — Plan maddesini tamamlama (ara rapor 4.4)
     *   1. plan_items       : madde "completed" yapılır, gerçekleşen dakika/soru yazılır
     *   2. student_outcomes : kazanım "başlanmadı" ise (veya hiç kaydı yoksa) "çalışılıyor" yapılır
     *   3. outcome_events   : bu durum değişikliği olay olarak kaydedilir
     * Herhangi bir adım hata verirse hiçbiri yazılmaz (ROLLBACK).
     */
    @PostMapping("/plan-items/{itemId}/complete")
    public Map<String, Object> completeItem(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                            @PathVariable long itemId,
                                            @RequestBody CompleteItemRequest body) {
        if (body.actualMinutes() == null || body.actualMinutes() <= 0) {
            throw ApiException.badRequest("Gerçekleşen süre (dakika) 0'dan büyük olmalı.");
        }
        if (body.actualQuestions() == null || body.actualQuestions() < 0) {
            throw ApiException.badRequest("Çözülen soru sayısı 0 veya daha büyük olmalı.");
        }

        return db.transaction(me.dbRole(), tx -> {
            // Maddeyi kilitle (FOR UPDATE): aynı anda iki kez tamamlanmasın.
            Map<String, Object> item = tx.queryOne("""
                    SELECT pi.id, pi.status, pi.outcome_id, p.status AS plan_status
                    FROM yks.plan_items pi
                    JOIN yks.study_plans p ON p.id = pi.plan_id
                    WHERE pi.id = ? AND p.student_id = ?
                    FOR UPDATE OF pi
                    """, itemId, me.id());
            if (item == null) {
                throw ApiException.notFound("Plan maddesi bulunamadı.");
            }
            if (!"published".equals(item.get("plan_status"))) {
                throw ApiException.badRequest("Bu plan henüz yayımlanmadı.");
            }
            if (!"open".equals(item.get("status"))) {
                throw ApiException.badRequest("Bu madde zaten tamamlanmış.");
            }

            // 1) Plan maddesini tamamla
            tx.update("""
                    UPDATE yks.plan_items
                    SET status = 'completed', actual_minutes = ?, actual_questions = ?,
                        completed_at = now(), version = version + 1
                    WHERE id = ?
                    """, body.actualMinutes(), body.actualQuestions(), itemId);

            // 2) + 3) Kazanım durumu ve olay kaydı
            long outcomeId = ((Number) item.get("outcome_id")).longValue();
            Map<String, Object> so = tx.queryOne("""
                    SELECT id, status FROM yks.student_outcomes
                    WHERE student_id = ? AND outcome_id = ?
                    FOR UPDATE
                    """, me.id(), outcomeId);

            boolean outcomeChanged = false;
            if (so == null) {
                long soId = tx.insertReturningId("""
                        INSERT INTO yks.student_outcomes (student_id, outcome_id, status)
                        VALUES (?, ?, 'in_progress') RETURNING id
                        """, me.id(), outcomeId);
                insertEvent(tx, soId);
                outcomeChanged = true;
            } else if ("not_started".equals(so.get("status"))) {
                long soId = ((Number) so.get("id")).longValue();
                tx.update("""
                        UPDATE yks.student_outcomes
                        SET status = 'in_progress', updated_at = now(), version = version + 1
                        WHERE id = ?
                        """, soId);
                insertEvent(tx, soId);
                outcomeChanged = true;
            }

            Map<String, Object> result = new LinkedHashMap<>();
            result.put("message", outcomeChanged
                    ? "Madde tamamlandı; kazanım durumu \"çalışılıyor\" olarak güncellendi."
                    : "Madde tamamlandı.");
            result.put("outcomeChanged", outcomeChanged);
            return result;
        });
    }

    private static void insertEvent(Db.Tx tx, long studentOutcomeId) throws java.sql.SQLException {
        tx.update("""
                INSERT INTO yks.outcome_events (student_outcome_id, old_status, new_status, source)
                VALUES (?, 'not_started', 'in_progress', 'plan_completion')
                """, studentOutcomeId);
    }

    // -----------------------------------------------------------------
    // Çalışma Geçmişi: haftalık hedef / gerçekleşen karşılaştırması
    // -----------------------------------------------------------------
    @GetMapping("/history")
    public Map<String, Object> history(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> {
            Map<String, Object> result = new LinkedHashMap<>();
            // v_student_weekly_progress görünümü (01_schema.sql) kullanılır.
            result.put("weeks", tx.query("""
                    SELECT v.week_start, v.planned_items, v.completed_items,
                           v.target_minutes, v.actual_minutes, v.actual_questions
                    FROM yks.v_student_weekly_progress v
                    JOIN yks.study_plans p ON p.student_id = v.student_id
                                          AND p.week_start = v.week_start
                                          AND p.status = 'published'
                    WHERE v.student_id = ?
                    ORDER BY v.week_start DESC
                    LIMIT 12
                    """, me.id()));
            result.put("completedItems", tx.query("""
                    SELECT pi.completed_at, pi.actual_minutes, pi.actual_questions, pi.target_minutes,
                           lo.code, lo.description, c.name AS course_name
                    FROM yks.plan_items pi
                    JOIN yks.study_plans p        ON p.id  = pi.plan_id
                    JOIN yks.learning_outcomes lo ON lo.id = pi.outcome_id
                    JOIN yks.topics t             ON t.id  = lo.topic_id
                    JOIN yks.courses c            ON c.id  = t.course_id
                    WHERE p.student_id = ? AND pi.status = 'completed'
                    ORDER BY pi.completed_at DESC
                    LIMIT 30
                    """, me.id()));
            return result;
        });
    }

    // -----------------------------------------------------------------
    // Kazanımlar: ders/konu bazında durumlar + değişiklik geçmişi (salt okunur)
    // -----------------------------------------------------------------
    @GetMapping("/outcomes")
    public List<Map<String, Object>> outcomes(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> tx.query("""
                SELECT lo.id AS outcome_id, so.id AS student_outcome_id,
                       c.exam_type, c.name AS course_name, t.name AS topic_name,
                       lo.code, lo.description,
                       coalesce(so.status, 'not_started') AS status, so.updated_at
                FROM yks.learning_outcomes lo
                JOIN yks.topics t  ON t.id = lo.topic_id
                JOIN yks.courses c ON c.id = t.course_id
                LEFT JOIN yks.student_outcomes so ON so.outcome_id = lo.id AND so.student_id = ?
                WHERE lo.active
                ORDER BY c.id, t.id, lo.code
                """, me.id()));
    }

    @GetMapping("/outcomes/{studentOutcomeId}/events")
    public List<Map<String, Object>> outcomeEvents(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                                   @PathVariable long studentOutcomeId) {
        return db.transaction(me.dbRole(), tx -> tx.query("""
                SELECT e.old_status, e.new_status, e.source, e.occurred_at
                FROM yks.outcome_events e
                JOIN yks.student_outcomes so ON so.id = e.student_outcome_id
                WHERE e.student_outcome_id = ? AND so.student_id = ?
                ORDER BY e.occurred_at DESC
                """, studentOutcomeId, me.id()));
    }

    // -----------------------------------------------------------------
    // Denemeler: liste, ders bazında net değişimi, yeni deneme girme
    // -----------------------------------------------------------------
    @GetMapping("/exams")
    public Map<String, Object> exams(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> {
            Map<String, Object> result = new LinkedHashMap<>();
            result.put("exams", recentExams(tx, me.id(), 20));
            // Netlerin zaman içindeki değişimi: v_practice_nets görünümünden, son 10 deneme
            result.put("netTrend", tx.query("""
                    SELECT v.practice_exam_id, v.taken_on, pe.exam_type, v.course_name,
                           round(v.net, 2) AS net
                    FROM yks.v_practice_nets v
                    JOIN yks.practice_exams pe ON pe.id = v.practice_exam_id
                    WHERE v.student_id = ?
                      AND v.practice_exam_id IN (SELECT id FROM yks.practice_exams
                                                 WHERE student_id = ?
                                                 ORDER BY taken_on DESC, id DESC LIMIT 10)
                    ORDER BY v.taken_on, v.course_name
                    """, me.id(), me.id()));
            return result;
        });
    }

    @GetMapping("/exams/{examId}")
    public List<Map<String, Object>> examDetail(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                                @PathVariable long examId) {
        return db.transaction(me.dbRole(), tx -> tx.query("""
                SELECT v.course_name, v.correct, v.incorrect, v.blank, round(v.net, 2) AS net
                FROM yks.v_practice_nets v
                WHERE v.practice_exam_id = ? AND v.student_id = ?
                ORDER BY v.course_id
                """, examId, me.id()));
    }

    public record ExamResult(Long courseId, Integer correct, Integer incorrect, Integer blank) {
    }

    public record NewExamRequest(String examType, LocalDate takenOn, List<ExamResult> results) {
    }

    /**
     * TRANSACTION 2 — Deneme sınavı kaydetme (ara rapor 4.4)
     *   1. practice_exams   : deneme başlığı eklenir
     *   2. practice_results : her ders için doğru/yanlış/boş eklenir
     * Bir dersin doğru+yanlış+boş toplamı o dersin soru sayısını tutmazsa
     * denemenin TAMAMI geri alınır (ROLLBACK); yarım deneme kalmaz.
     */
    @PostMapping("/exams")
    public Map<String, Object> createExam(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                          @RequestBody NewExamRequest body) {
        if (body.examType() == null || body.takenOn() == null || body.results() == null || body.results().isEmpty()) {
            throw ApiException.badRequest("Deneme türü, tarihi ve en az bir ders sonucu gerekli.");
        }
        if (body.takenOn().isAfter(LocalDate.now())) {
            throw ApiException.badRequest("Deneme tarihi ileri bir tarih olamaz.");
        }

        return db.transaction(me.dbRole(), tx -> {
            long examId = tx.insertReturningId("""
                    INSERT INTO yks.practice_exams (student_id, exam_type, taken_on)
                    VALUES (?, ?, ?) RETURNING id
                    """, me.id(), body.examType(), body.takenOn());

            Set<Long> seen = new HashSet<>();
            for (ExamResult r : body.results()) {
                if (r.courseId() == null || r.correct() == null || r.incorrect() == null || r.blank() == null) {
                    throw ApiException.badRequest("Her ders için doğru, yanlış ve boş sayısı girilmeli.");
                }
                if (!seen.add(r.courseId())) {
                    throw ApiException.badRequest("Aynı ders iki kez girilmiş.");
                }
                // Ders bu deneme türüne ait mi, soru sayısı kaç?
                Map<String, Object> course = tx.queryOne("""
                        SELECT name, question_count FROM yks.courses
                        WHERE id = ? AND exam_type = ?
                        """, r.courseId(), body.examType());
                if (course == null) {
                    throw ApiException.badRequest("Ders bu deneme türüne (" + body.examType() + ") ait değil.");
                }
                int questionCount = ((Number) course.get("question_count")).intValue();
                if (r.correct() + r.incorrect() + r.blank() != questionCount) {
                    // Bu istisna transaction'ı geri alır: daha önce eklenen satırlar da silinir.
                    throw ApiException.badRequest(course.get("name") + ": doğru + yanlış + boş = "
                            + (r.correct() + r.incorrect() + r.blank()) + ", ama ders " + questionCount
                            + " soru. Deneme kaydedilmedi.");
                }
                tx.update("""
                        INSERT INTO yks.practice_results (practice_exam_id, course_id, correct, incorrect, blank)
                        VALUES (?, ?, ?, ?, ?)
                        """, examId, r.courseId(), r.correct(), r.incorrect(), r.blank());
            }
            return Map.<String, Object>of("id", examId, "message", "Deneme kaydedildi.");
        });
    }

    // -----------------------------------------------------------------
    // Geri Bildirimler
    // -----------------------------------------------------------------
    @GetMapping("/feedback")
    public List<Map<String, Object>> feedback(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> tx.query("""
                SELECT f.id, f.body, f.created_at, cp.display_name AS coach_name
                FROM yks.coach_feedback f
                JOIN yks.coach_profiles cp ON cp.user_id = f.coach_id
                WHERE f.student_id = ?
                ORDER BY f.created_at DESC
                LIMIT 50
                """, me.id()));
    }

    // -----------------------------------------------------------------
    // Profil
    // -----------------------------------------------------------------
    @GetMapping("/profile")
    public Map<String, Object> profile(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> tx.queryOne("""
                SELECT u.email, u.created_at, sp.display_name,
                       ec.exam_year, ec.status AS cycle_status,
                       cp.display_name AS coach_name, ca.starts_at AS coach_since
                FROM yks.users u
                JOIN yks.student_profiles sp ON sp.user_id = u.id
                JOIN yks.exam_cycles ec      ON ec.id = sp.exam_cycle_id
                LEFT JOIN yks.coach_assignments ca ON ca.student_id = u.id AND ca.ends_at IS NULL
                LEFT JOIN yks.coach_profiles cp    ON cp.user_id = ca.coach_id
                WHERE u.id = ?
                """, me.id()));
    }

    /** Son denemeler ve toplam netleri (Ana Sayfa ve Denemeler ortak). */
    static List<Map<String, Object>> recentExams(Db.Tx tx, long studentId, int limit) throws java.sql.SQLException {
        return tx.query("""
                SELECT pe.id, pe.exam_type, pe.taken_on, round(sum(v.net), 2) AS total_net
                FROM yks.practice_exams pe
                JOIN yks.v_practice_nets v ON v.practice_exam_id = pe.id
                WHERE pe.student_id = ?
                GROUP BY pe.id, pe.exam_type, pe.taken_on
                ORDER BY pe.taken_on DESC, pe.id DESC
                LIMIT ?
                """, studentId, limit);
    }
}
