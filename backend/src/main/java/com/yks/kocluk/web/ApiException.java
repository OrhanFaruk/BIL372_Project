package com.yks.kocluk.web;

/**
 * İş kuralı ihlallerinde fırlatılır (ör. "plan yayımlanmamış").
 * Transaction içinde fırlatılırsa Db.transaction() ROLLBACK yapar;
 * GlobalErrorHandler bunu verilen HTTP durum koduyla kullanıcıya döndürür.
 */
public class ApiException extends RuntimeException {
    private final int status;

    public ApiException(int status, String message) {
        super(message);
        this.status = status;
    }

    public int getStatus() {
        return status;
    }

    public static ApiException badRequest(String message) {
        return new ApiException(400, message);
    }

    public static ApiException notFound(String message) {
        return new ApiException(404, message);
    }

    public static ApiException forbidden(String message) {
        return new ApiException(403, message);
    }
}
