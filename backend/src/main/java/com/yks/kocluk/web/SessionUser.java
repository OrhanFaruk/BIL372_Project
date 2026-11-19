package com.yks.kocluk.web;

import com.yks.kocluk.db.DbRoles;

import java.io.Serializable;

/**
 * Giriş yapmış kullanıcı; HTTP oturumunda (session) saklanır.
 *
 * @param id          users.id
 * @param role        users.role  ("student", "coach", "admin")
 * @param email       users.email
 * @param displayName profil tablosundaki ad (admin için e-posta)
 */
public record SessionUser(long id, String role, String email, String displayName) implements Serializable {

    /** Oturumda ve istek özniteliğinde kullanılan anahtar. */
    public static final String KEY = "yksUser";

    /** Bu kullanıcının transaction başında geçeceği veritabanı rolü. */
    public String dbRole() {
        return DbRoles.forAppRole(role);
    }
}
