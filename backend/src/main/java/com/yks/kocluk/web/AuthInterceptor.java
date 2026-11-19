package com.yks.kocluk.web;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import jakarta.servlet.http.HttpSession;
import org.springframework.web.servlet.HandlerInterceptor;

/**
 * Her /api/** isteğinden önce çalışır (giriş isteği hariç):
 *   1) Oturum açılmış mı?          Hayır -> 401
 *   2) Rol bu adrese uygun mu?     /api/student/** yalnızca öğrenci,
 *                                  /api/coach/**   yalnızca koç,
 *                                  /api/admin/**   yalnızca admin.
 * Bu kontrol uygulama katmanındadır. Ayrıca veritabanı da SET ROLE ile
 * rolün yetkisi olmayan işlemleri reddeder (iki katmanlı güvenlik).
 */
public class AuthInterceptor implements HandlerInterceptor {

    @Override
    public boolean preHandle(HttpServletRequest request, HttpServletResponse response, Object handler) {
        HttpSession session = request.getSession(false);
        SessionUser user = session == null ? null : (SessionUser) session.getAttribute(SessionUser.KEY);
        if (user == null) {
            throw new ApiException(401, "Oturum açmanız gerekiyor.");
        }

        String path = request.getRequestURI();
        if (path.startsWith("/api/student/") && !"student".equals(user.role())
                || path.startsWith("/api/coach/") && !"coach".equals(user.role())
                || path.startsWith("/api/admin/") && !"admin".equals(user.role())) {
            throw ApiException.forbidden("Bu sayfaya erişim yetkiniz yok.");
        }

        // Controller'lar kullanıcıya @RequestAttribute(SessionUser.KEY) ile ulaşır.
        request.setAttribute(SessionUser.KEY, user);
        return true;
    }
}
