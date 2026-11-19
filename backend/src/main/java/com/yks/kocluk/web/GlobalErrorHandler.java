package com.yks.kocluk.web;

import com.yks.kocluk.db.Db;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.ResponseEntity;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.bind.MissingServletRequestParameterException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;
import org.springframework.web.servlet.resource.NoResourceFoundException;

import java.util.Map;

/**
 * Hataları kullanıcıya {"message": "..."} biçiminde, Türkçe olarak döndürür.
 * Veritabanı kısıt ihlalleri SQLSTATE koduna göre anlamlı mesajlara çevrilir;
 * böylece CHECK / UNIQUE / FK kısıtlarının uygulamada da işe yaradığı görülür.
 */
@RestControllerAdvice
public class GlobalErrorHandler {

    private static final Logger log = LoggerFactory.getLogger(GlobalErrorHandler.class);

    @ExceptionHandler(ApiException.class)
    public ResponseEntity<Map<String, String>> api(ApiException e) {
        return ResponseEntity.status(e.getStatus()).body(Map.of("message", e.getMessage()));
    }

    @ExceptionHandler(Db.DbException.class)
    public ResponseEntity<Map<String, String>> db(Db.DbException e) {
        String state = e.getSqlState() == null ? "" : e.getSqlState();
        return switch (state) {
            case "23505" -> body(409, "Bu kayıt zaten var (benzersizlik kısıtı).");
            case "23514" -> body(400, "Girilen değerler veritabanı kurallarına uymuyor (CHECK kısıtı).");
            case "23503" -> body(400, "İlişkili kayıt bulunamadı veya kayıt başka verilerce kullanılıyor (yabancı anahtar).");
            case "23502" -> body(400, "Zorunlu bir alan boş bırakıldı.");
            case "42501" -> body(403, "Bu işlem için veritabanı yetkiniz yok (GRANT/REVOKE).");
            default -> {
                log.error("Veritabanı hatası", e);
                yield body(500, "Veritabanı hatası: " + e.getMessage());
            }
        };
    }

    @ExceptionHandler({HttpMessageNotReadableException.class, MethodArgumentTypeMismatchException.class,
            MissingServletRequestParameterException.class})
    public ResponseEntity<Map<String, String>> badInput(Exception e) {
        return body(400, "İstek verisi okunamadı; alanları kontrol edin.");
    }

    @ExceptionHandler(NoResourceFoundException.class)
    public ResponseEntity<Map<String, String>> notFound(NoResourceFoundException e) {
        return body(404, "Sayfa bulunamadı.");
    }

    @ExceptionHandler(Exception.class)
    public ResponseEntity<Map<String, String>> other(Exception e) {
        log.error("Beklenmeyen hata", e);
        return body(500, "Beklenmeyen bir hata oluştu.");
    }

    private static ResponseEntity<Map<String, String>> body(int status, String message) {
        return ResponseEntity.status(status).body(Map.of("message", message));
    }
}
