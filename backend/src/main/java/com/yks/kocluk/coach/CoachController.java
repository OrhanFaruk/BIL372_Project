package com.yks.kocluk.coach;

import com.yks.kocluk.db.Db;
import com.yks.kocluk.web.ApiException;
import com.yks.kocluk.web.SessionUser;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestAttribute;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.sql.SQLException;
import java.time.DayOfWeek;
import java.time.LocalDate;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * KOÇ PANELİ (ara rapor 4.2)
 *   Öğrencilerim, Öğrenci Detayı, Haftalık Plan, Deneme Analizi, Kazanım Takibi, Geri Bildirim
 *
 * Tüm sorgular "yks_coach" veritabanı rolüyle çalışır. Koç yalnızca AKTİF olarak
 * atandığı öğrencilerin verisine erişebilir (assertMyStudent kontrolü).
 *
 * Ara rapordaki 5 analitik sorgu (database/05_sorgular.sql) bu sınıfta kullanılır:
 *   S1 -> /reports/low-completion   S2 -> /reports/exam-trend   S3 -> /reports/review-needed
 *   S4 -> /reports/overdue          S5 -> /students (Öğrencilerim listesi)
 */
@RestController
@RequestMapping("/api/coach")
public class CoachController {

    private static final Set<String> OUTCOME_STATUSES =
            Set.of("not_started", "in_progress", "learned", "review_needed");

    private final Db db;

    public CoachController(Db db) {
        this.db = db;
    }

    /** Raporların başlangıç tarihi: 4 hafta önceki pazartesi. */
    private static LocalDate fromDate() {
        return LocalDate.now().with(DayOfWeek.MONDAY).minusWeeks(4);
    }

    /** Öğrenci bu koça aktif olarak atanmış mı? Değilse 403. */
    private static void assertMyStudent(Db.Tx tx, long coachId, long studentId) throws SQLException {
        Map<String, Object> row = tx.queryOne("""
                SELECT 1 FROM yks.coach_assignments
                WHERE coach_id = ? AND student_id = ? AND ends_at IS NULL
                """, coachId, studentId);
        if (row == null) {
            throw ApiException.forbidden("Bu öğrenci size atanmış değil.");
        }
    }

    // =================================================================
    // Öğrencilerim — S5: öğrenci başına çalışma süresi, portföy ortalaması, sıralama
    // =================================================================
    @GetMapping("/students")
    public List<Map<String, Object>> students(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> tx.query("""
                WITH active_students AS (
                  SELECT ca.student_id
                  FROM yks.coach_assignments ca
                  WHERE ca.coach_id = ? AND ca.ends_at IS NULL
                ),
                per_student AS (
                  SELECT sp.user_id AS student_id, sp.display_name,
                         coalesce(sum(pi.actual_minutes), 0) AS minutes,
                         count(pi.id) AS completed_items
                  FROM active_students a
                  JOIN yks.student_profiles sp ON sp.user_id = a.student_id
                  LEFT JOIN yks.study_plans p  ON p.student_id = sp.user_id
                  LEFT JOIN yks.plan_items pi  ON pi.plan_id = p.id
                                          AND pi.completed_at >= ?
                  GROUP BY sp.user_id, sp.display_name
                )
                SELECT student_id, display_name, minutes, completed_items,
                       round(avg(minutes) OVER (), 1)       AS portfolio_avg_minutes,
                       rank() OVER (ORDER BY minutes DESC)  AS rank_in_portfolio
                FROM per_student
                ORDER BY rank_in_portfolio
                """, me.id(), fromDate()));
    }

    // =================================================================
    // S1: plan tamamlama oranı %50'nin altında olan öğrenciler
    // =================================================================
    @GetMapping("/reports/low-completion")
    public List<Map<String, Object>> lowCompletion(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> tx.query("""
                WITH active_students AS (
                  SELECT ca.student_id
                  FROM yks.coach_assignments ca
                  WHERE ca.coach_id = ? AND ca.ends_at IS NULL
                )
                SELECT sp.user_id AS student_id, sp.display_name,
                       count(pi.id)                                        AS planned,
                       count(pi.id) FILTER (WHERE pi.status = 'completed') AS completed,
                       coalesce(sum(pi.actual_minutes), 0)                 AS actual_minutes
                FROM active_students a
                JOIN yks.student_profiles sp ON sp.user_id = a.student_id
                JOIN yks.study_plans p       ON p.student_id = sp.user_id
                JOIN yks.plan_items pi       ON pi.plan_id = p.id
                WHERE p.week_start >= ?
                GROUP BY sp.user_id, sp.display_name
                HAVING count(pi.id) FILTER (WHERE pi.status = 'completed') * 2 < count(pi.id)
                ORDER BY count(pi.id) FILTER (WHERE pi.status = 'completed')::numeric / count(pi.id)
                """, me.id(), fromDate()));
    }

    // =================================================================
    // Deneme Analizi — S2: ders bazında son 3 deneme neti ve bir öncekine göre değişim
    // =================================================================
    @GetMapping("/reports/exam-trend")
    public List<Map<String, Object>> examTrend(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> tx.query("""
                WITH ranked AS (
                  SELECT pe.student_id, c.id AS course_id, c.name AS course_name,
                         pe.taken_on, pr.correct - pr.incorrect / 4.0 AS net,
                         row_number() OVER (PARTITION BY pe.student_id, c.id
                                            ORDER BY pe.taken_on DESC, pe.id DESC) AS rn
                  FROM yks.practice_exams pe
                  JOIN yks.practice_results pr ON pr.practice_exam_id = pe.id
                  JOIN yks.courses c           ON c.id = pr.course_id
                  WHERE pe.student_id IN (
                    SELECT ca.student_id FROM yks.coach_assignments ca
                    WHERE ca.coach_id = ? AND ca.ends_at IS NULL
                  )
                )
                SELECT r.student_id, sp.display_name, r.course_id, r.course_name, r.taken_on,
                       round(r.net, 2) AS net,
                       round(r.net - lag(r.net) OVER (PARTITION BY r.student_id, r.course_id
                                                      ORDER BY r.taken_on, r.rn DESC), 2) AS change_from_previous
                FROM ranked r
                JOIN yks.student_profiles sp ON sp.user_id = r.student_id
                WHERE r.rn <= 3
                ORDER BY sp.display_name, r.course_id, r.taken_on
                """, me.id()));
    }

    // =================================================================
    // Kazanım Takibi — S3: en az 2 öğrencide "tekrar gerekli" olan kazanımlar
    // =================================================================
    @GetMapping("/reports/review-needed")
    public List<Map<String, Object>> reviewNeeded(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> tx.query("""
                SELECT c.name AS course_name, t.name AS topic_name, lo.code, lo.description,
                       count(*) AS students_needing_review
                FROM yks.student_outcomes so
                JOIN yks.learning_outcomes lo ON lo.id = so.outcome_id
                JOIN yks.topics t             ON t.id  = lo.topic_id
                JOIN yks.courses c            ON c.id  = t.course_id
                WHERE so.status = 'review_needed'
                  AND so.student_id IN (
                    SELECT ca.student_id FROM yks.coach_assignments ca
                    WHERE ca.coach_id = ? AND ca.ends_at IS NULL
                  )
                GROUP BY c.name, t.name, lo.code, lo.description
                HAVING count(*) >= 2
                ORDER BY students_needing_review DESC
                """, me.id()));
    }

    // =================================================================
    // Kazanım Takibi — S4: en az iki kez planlanıp süresi geçmiş, hiç tamamlanmamış kazanımlar
    // =================================================================
    @GetMapping("/reports/overdue")
    public List<Map<String, Object>> overdue(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> tx.query("""
                SELECT p.student_id, sp.display_name, lo.code, lo.description,
                       count(*) AS overdue_items
                FROM yks.study_plans p
                JOIN yks.student_profiles sp  ON sp.user_id = p.student_id
                JOIN yks.plan_items pi        ON pi.plan_id = p.id
                JOIN yks.learning_outcomes lo ON lo.id = pi.outcome_id
                WHERE p.student_id IN (
                    SELECT ca.student_id FROM yks.coach_assignments ca
                    WHERE ca.coach_id = ? AND ca.ends_at IS NULL
                  )
                  AND pi.status = 'open' AND pi.due_date < CURRENT_DATE
                  AND NOT EXISTS (
                    SELECT 1
                    FROM yks.plan_items pi2
                    JOIN yks.study_plans p2 ON p2.id = pi2.plan_id
                    WHERE p2.student_id = p.student_id
                      AND pi2.outcome_id = pi.outcome_id
                      AND pi2.status = 'completed'
                  )
                GROUP BY p.student_id, sp.display_name, lo.code, lo.description
                HAVING count(*) >= 2
                ORDER BY overdue_items DESC, sp.display_name
                """, me.id()));
    }

    // =================================================================
    // Öğrenci Detayı
    // =================================================================
    @GetMapping("/students/{studentId}")
    public Map<String, Object> studentDetail(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                             @PathVariable long studentId) {
        return db.transaction(me.dbRole(), tx -> {
            assertMyStudent(tx, me.id(), studentId);
            Map<String, Object> result = new LinkedHashMap<>();
            result.put("profile", tx.queryOne("""
                    SELECT sp.user_id AS student_id, sp.display_name, u.email, ec.exam_year,
                           ca.starts_at AS assigned_since
                    FROM yks.student_profiles sp
                    JOIN yks.users u        ON u.id = sp.user_id
                    JOIN yks.exam_cycles ec ON ec.id = sp.exam_cycle_id
                    JOIN yks.coach_assignments ca ON ca.student_id = sp.user_id AND ca.ends_at IS NULL
                    WHERE sp.user_id = ?
                    """, studentId));
            result.put("weeks", tx.query("""
                    SELECT v.week_start, v.planned_items, v.completed_items,
                           v.target_minutes, v.actual_minutes, v.actual_questions, p.status
                    FROM yks.v_student_weekly_progress v
                    JOIN yks.study_plans p ON p.student_id = v.student_id AND p.week_start = v.week_start
                    WHERE v.student_id = ?
                    ORDER BY v.week_start DESC
                    LIMIT 8
                    """, studentId));
            result.put("exams", tx.query("""
                    SELECT pe.id, pe.exam_type, pe.taken_on, round(sum(v.net), 2) AS total_net
                    FROM yks.practice_exams pe
                    JOIN yks.v_practice_nets v ON v.practice_exam_id = pe.id
                    WHERE pe.student_id = ?
                    GROUP BY pe.id, pe.exam_type, pe.taken_on
                    ORDER BY pe.taken_on DESC, pe.id DESC
                    LIMIT 10
                    """, studentId));
            result.put("outcomeSummary", tx.query("""
                    SELECT status, count(*) AS count
                    FROM yks.student_outcomes WHERE student_id = ?
                    GROUP BY status
                    """, studentId));
            result.put("feedback", tx.query("""
                    SELECT body, created_at FROM yks.coach_feedback
                    WHERE student_id = ? ORDER BY created_at DESC LIMIT 5
                    """, studentId));
            return result;
        });
    }

    // =================================================================
    // Haftalık Plan: görüntüleme, oluşturma, madde ekleme/silme, yayımlama
    // =================================================================
    @GetMapping("/students/{studentId}/plan")
    public Map<String, Object> plan(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                    @PathVariable long studentId,
                                    @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate week) {
        LocalDate day = week != null ? week : LocalDate.now();
        return db.transaction(me.dbRole(), tx -> {
            assertMyStudent(tx, me.id(), studentId);
            Map<String, Object> result = new LinkedHashMap<>();
            result.put("weekStart", day.with(DayOfWeek.MONDAY).toString());
            Map<String, Object> plan = tx.queryOne("""
                    SELECT id, week_start, status, created_at
                    FROM yks.study_plans
                    WHERE student_id = ? AND week_start = date_trunc('week', ?::date)::date
                    """, studentId, day);
            result.put("plan", plan);
            result.put("items", plan == null ? List.of() : tx.query("""
                    SELECT pi.id, pi.outcome_id, pi.due_date, pi.target_minutes, pi.status,
                           pi.actual_minutes, pi.actual_questions,
                           lo.code, lo.description, c.name AS course_name, c.exam_type
                    FROM yks.plan_items pi
                    JOIN yks.learning_outcomes lo ON lo.id = pi.outcome_id
                    JOIN yks.topics t             ON t.id  = lo.topic_id
                    JOIN yks.courses c            ON c.id  = t.course_id
                    WHERE pi.plan_id = ?
                    ORDER BY pi.due_date, pi.id
                    """, plan.get("id")));
            return result;
        });
    }

    public record NewPlanRequest(LocalDate weekStart) {
    }

    @PostMapping("/students/{studentId}/plans")
    public Map<String, Object> createPlan(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                          @PathVariable long studentId,
                                          @RequestBody NewPlanRequest body) {
        if (body.weekStart() == null) {
            throw ApiException.badRequest("Hafta seçilmedi.");
        }
        LocalDate monday = body.weekStart().with(DayOfWeek.MONDAY);
        return db.transaction(me.dbRole(), tx -> {
            assertMyStudent(tx, me.id(), studentId);
            // Aynı haftaya ikinci plan UNIQUE (student_id, week_start) kısıtıyla reddedilir.
            long id = tx.insertReturningId("""
                    INSERT INTO yks.study_plans (student_id, coach_id, week_start, status)
                    VALUES (?, ?, ?, 'draft') RETURNING id
                    """, studentId, me.id(), monday);
            return Map.<String, Object>of("id", id, "message", "Taslak plan oluşturuldu.");
        });
    }

    public record NewItemRequest(Long outcomeId, LocalDate dueDate, Integer targetMinutes) {
    }

    @PostMapping("/plans/{planId}/items")
    public Map<String, Object> addItem(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                       @PathVariable long planId,
                                       @RequestBody NewItemRequest body) {
        if (body.outcomeId() == null || body.dueDate() == null || body.targetMinutes() == null) {
            throw ApiException.badRequest("Kazanım, teslim tarihi ve hedef dakika gerekli.");
        }
        if (body.targetMinutes() <= 0) {
            throw ApiException.badRequest("Hedef dakika 0'dan büyük olmalı.");
        }
        return db.transaction(me.dbRole(), tx -> {
            Map<String, Object> plan = lockMyDraftPlan(tx, me.id(), planId);
            LocalDate weekStart = LocalDate.parse((String) plan.get("week_start"));
            if (body.dueDate().isBefore(weekStart) || body.dueDate().isAfter(weekStart.plusDays(6))) {
                throw ApiException.badRequest("Teslim tarihi planın haftası içinde olmalı ("
                        + weekStart + " – " + weekStart.plusDays(6) + ").");
            }
            long id = tx.insertReturningId("""
                    INSERT INTO yks.plan_items (plan_id, outcome_id, due_date, target_minutes)
                    VALUES (?, ?, ?, ?) RETURNING id
                    """, planId, body.outcomeId(), body.dueDate(), body.targetMinutes());
            return Map.<String, Object>of("id", id, "message", "Madde eklendi.");
        });
    }

    @DeleteMapping("/plan-items/{itemId}")
    public Map<String, Object> deleteItem(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                          @PathVariable long itemId) {
        return db.transaction(me.dbRole(), tx -> {
            Map<String, Object> item = tx.queryOne("SELECT plan_id FROM yks.plan_items WHERE id = ?", itemId);
            if (item == null) {
                throw ApiException.notFound("Madde bulunamadı.");
            }
            lockMyDraftPlan(tx, me.id(), ((Number) item.get("plan_id")).longValue());
            tx.update("DELETE FROM yks.plan_items WHERE id = ?", itemId);
            return Map.<String, Object>of("message", "Madde silindi.");
        });
    }

    @PostMapping("/plans/{planId}/publish")
    public Map<String, Object> publish(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                       @PathVariable long planId) {
        return db.transaction(me.dbRole(), tx -> {
            lockMyDraftPlan(tx, me.id(), planId);
            Map<String, Object> count = tx.queryOne(
                    "SELECT count(*) AS n FROM yks.plan_items WHERE plan_id = ?", planId);
            if (((Number) count.get("n")).intValue() == 0) {
                throw ApiException.badRequest("Boş plan yayımlanamaz; önce madde ekleyin.");
            }
            tx.update("UPDATE yks.study_plans SET status = 'published' WHERE id = ?", planId);
            return Map.<String, Object>of("message", "Plan yayımlandı; öğrenci artık görebilir.");
        });
    }

    /**
     * Plan bu koçun aktif öğrencisine mi ait ve hâlâ taslak mı? Satırı kilitler (FOR UPDATE).
     * Yayımlanmış plan değiştirilemez; öğrenci onu görmeye başlamıştır.
     */
    private static Map<String, Object> lockMyDraftPlan(Db.Tx tx, long coachId, long planId) throws SQLException {
        Map<String, Object> plan = tx.queryOne("""
                SELECT p.id, p.status, p.week_start
                FROM yks.study_plans p
                JOIN yks.coach_assignments ca ON ca.student_id = p.student_id
                                             AND ca.coach_id = ? AND ca.ends_at IS NULL
                WHERE p.id = ?
                FOR UPDATE OF p
                """, coachId, planId);
        if (plan == null) {
            throw ApiException.notFound("Plan bulunamadı veya bu öğrenci size atanmış değil.");
        }
        if (!"draft".equals(plan.get("status"))) {
            throw ApiException.badRequest("Yayımlanmış plan değiştirilemez.");
        }
        return plan;
    }

    // =================================================================
    // Kazanım Takibi: öğrencinin kazanımları ve durum belirleme
    // =================================================================
    @GetMapping("/students/{studentId}/outcomes")
    public List<Map<String, Object>> studentOutcomes(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                                     @PathVariable long studentId) {
        return db.transaction(me.dbRole(), tx -> {
            assertMyStudent(tx, me.id(), studentId);
            return tx.query("""
                    SELECT lo.id AS outcome_id, c.exam_type, c.name AS course_name, t.name AS topic_name,
                           lo.code, lo.description,
                           coalesce(so.status, 'not_started') AS status, so.updated_at
                    FROM yks.learning_outcomes lo
                    JOIN yks.topics t  ON t.id = lo.topic_id
                    JOIN yks.courses c ON c.id = t.course_id
                    LEFT JOIN yks.student_outcomes so ON so.outcome_id = lo.id AND so.student_id = ?
                    WHERE lo.active
                    ORDER BY c.id, t.id, lo.code
                    """, studentId);
        });
    }

    public record OutcomeStatusRequest(String status) {
    }

    /**
     * TRANSACTION 4 — Kazanım durumu belirleme (ara rapor 4.4)
     *   1. student_outcomes : durum güncellenir (kayıt yoksa oluşturulur)
     *   2. outcome_events   : eski -> yeni durum olayı yazılır (kaynak: coach)
     * İkisi birlikte yazılır; biri başarısız olursa hiçbiri yazılmaz.
     */
    @PutMapping("/students/{studentId}/outcomes/{outcomeId}")
    public Map<String, Object> setOutcomeStatus(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                                @PathVariable long studentId,
                                                @PathVariable long outcomeId,
                                                @RequestBody OutcomeStatusRequest body) {
        if (body.status() == null || !OUTCOME_STATUSES.contains(body.status())) {
            throw ApiException.badRequest("Geçersiz kazanım durumu.");
        }
        return db.transaction(me.dbRole(), tx -> {
            assertMyStudent(tx, me.id(), studentId);
            Map<String, Object> so = tx.queryOne("""
                    SELECT id, status FROM yks.student_outcomes
                    WHERE student_id = ? AND outcome_id = ?
                    FOR UPDATE
                    """, studentId, outcomeId);

            long soId;
            String oldStatus;
            if (so == null) {
                // Kayıt yoksa öğrenci bu kazanıma hiç başlamamış demektir.
                soId = tx.insertReturningId("""
                        INSERT INTO yks.student_outcomes (student_id, outcome_id, status)
                        VALUES (?, ?, 'not_started') RETURNING id
                        """, studentId, outcomeId);
                oldStatus = "not_started";
            } else {
                soId = ((Number) so.get("id")).longValue();
                oldStatus = (String) so.get("status");
            }
            if (oldStatus.equals(body.status())) {
                throw ApiException.badRequest("Kazanım zaten bu durumda.");
            }

            tx.update("""
                    UPDATE yks.student_outcomes
                    SET status = ?, updated_at = now(), version = version + 1
                    WHERE id = ?
                    """, body.status(), soId);
            tx.update("""
                    INSERT INTO yks.outcome_events (student_outcome_id, old_status, new_status, source)
                    VALUES (?, ?, ?, 'coach')
                    """, soId, oldStatus, body.status());
            return Map.<String, Object>of("message", "Kazanım durumu güncellendi.");
        });
    }

    // =================================================================
    // Geri Bildirim
    // =================================================================
    public record FeedbackRequest(String body) {
    }

    @PostMapping("/students/{studentId}/feedback")
    public Map<String, Object> feedback(@RequestAttribute(SessionUser.KEY) SessionUser me,
                                        @PathVariable long studentId,
                                        @RequestBody FeedbackRequest body) {
        if (body.body() == null || body.body().isBlank()) {
            throw ApiException.badRequest("Geri bildirim metni boş olamaz.");
        }
        return db.transaction(me.dbRole(), tx -> {
            assertMyStudent(tx, me.id(), studentId);
            long id = tx.insertReturningId("""
                    INSERT INTO yks.coach_feedback (student_id, coach_id, body)
                    VALUES (?, ?, ?) RETURNING id
                    """, studentId, me.id(), body.body().trim());
            return Map.<String, Object>of("id", id, "message", "Geri bildirim gönderildi.");
        });
    }
}
