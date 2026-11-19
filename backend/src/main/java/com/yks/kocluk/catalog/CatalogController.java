package com.yks.kocluk.catalog;

import com.yks.kocluk.db.Db;
import com.yks.kocluk.web.SessionUser;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestAttribute;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;
import java.util.Map;

/**
 * Müfredat kataloğunu okuma (tüm roller): deneme formundaki dersler,
 * plan maddesi formundaki kazanım listesi gibi seçim kutuları için.
 */
@RestController
@RequestMapping("/api/catalog")
public class CatalogController {

    private final Db db;

    public CatalogController(Db db) {
        this.db = db;
    }

    /** Aktif sınav döngüsünün dersleri. */
    @GetMapping("/courses")
    public List<Map<String, Object>> courses(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> tx.query("""
                SELECT c.id, c.exam_type, c.name, c.question_count
                FROM yks.courses c
                JOIN yks.exam_cycles ec ON ec.id = c.exam_cycle_id
                WHERE ec.status = 'active'
                ORDER BY c.exam_type DESC, c.id
                """));
    }

    /** Aktif kazanımlar, ders ve konu adlarıyla. */
    @GetMapping("/outcomes")
    public List<Map<String, Object>> outcomes(@RequestAttribute(SessionUser.KEY) SessionUser me) {
        return db.transaction(me.dbRole(), tx -> tx.query("""
                SELECT lo.id, lo.code, lo.description, t.name AS topic_name,
                       c.name AS course_name, c.exam_type
                FROM yks.learning_outcomes lo
                JOIN yks.topics t  ON t.id = lo.topic_id
                JOIN yks.courses c ON c.id = t.course_id
                WHERE lo.active
                ORDER BY c.exam_type DESC, c.id, t.id, lo.code
                """));
    }
}
