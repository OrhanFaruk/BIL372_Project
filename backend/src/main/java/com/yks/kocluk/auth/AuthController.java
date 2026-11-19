package com.yks.kocluk.auth;

import com.yks.kocluk.db.Db;
import com.yks.kocluk.web.ApiException;
import com.yks.kocluk.web.SessionUser;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpSession;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestAttribute;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.Map;

/**
 * Giriş / çıkış.
 * Şifreler veritabanında BCrypt özeti olarak durur; girilen şifre özetle karşılaştırılır.
 */
@RestController
@RequestMapping("/api/auth")
public class AuthController {

    /** Şifre özetleme için tek, paylaşılan nesne (BCrypt, maliyet 10). */
    public static final BCryptPasswordEncoder PASSWORDS = new BCryptPasswordEncoder(10);

    private final Db db;

    public AuthController(Db db) {
        this.db = db;
    }

    public record LoginRequest(String email, String password) {
    }

    @PostMapping("/login")
    public SessionUser login(@RequestBody LoginRequest body, HttpServletRequest request) {
        if (body.email() == null || body.password() == null) {
            throw ApiException.badRequest("E-posta ve şifre gerekli.");
        }

        // Rol değiştirilmeden (yks_app olarak) çalışır: yks_app yalnızca users tablosunu okuyabilir.
        // Profil adı bu aşamada okunamaz; girişten sonra ilgili rolle okunur.
        Map<String, Object> row = db.transaction(null, tx -> tx.queryOne("""
                SELECT id, email, password_hash, role, status
                FROM yks.users
                WHERE email = ?
                """, body.email().trim().toLowerCase(java.util.Locale.ROOT)));

        if (row == null || !PASSWORDS.matches(body.password(), (String) row.get("password_hash"))) {
            throw new ApiException(401, "E-posta veya şifre hatalı.");
        }
        if (!"active".equals(row.get("status"))) {
            throw ApiException.forbidden("Hesabınız pasif durumda. Yöneticinize başvurun.");
        }

        long id = ((Number) row.get("id")).longValue();
        String role = (String) row.get("role");
        String email = (String) row.get("email");

        // Görünen ad: kullanıcının kendi rolüyle profil tablosundan okunur.
        SessionUser temp = new SessionUser(id, role, email, email);
        String displayName = db.transaction(temp.dbRole(), tx -> {
            Map<String, Object> p = switch (role) {
                case "student" -> tx.queryOne("SELECT display_name FROM yks.student_profiles WHERE user_id = ?", id);
                case "coach" -> tx.queryOne("SELECT display_name FROM yks.coach_profiles WHERE user_id = ?", id);
                default -> null;
            };
            return p == null ? email : (String) p.get("display_name");
        });

        SessionUser user = new SessionUser(id, role, email, displayName);

        // Eski oturum varsa kapat, yenisini aç (oturum sabitleme saldırısına karşı).
        HttpSession old = request.getSession(false);
        if (old != null) {
            old.invalidate();
        }
        request.getSession(true).setAttribute(SessionUser.KEY, user);
        return user;
    }

    @PostMapping("/logout")
    public Map<String, String> logout(HttpServletRequest request) {
        HttpSession session = request.getSession(false);
        if (session != null) {
            session.invalidate();
        }
        return Map.of("message", "Çıkış yapıldı.");
    }

    /** Sayfa yenilendiğinde arayüz, oturumun hâlâ açık olup olmadığını buradan öğrenir. */
    @GetMapping("/me")
    public SessionUser me(@RequestAttribute(SessionUser.KEY) SessionUser user) {
        return user;
    }
}
