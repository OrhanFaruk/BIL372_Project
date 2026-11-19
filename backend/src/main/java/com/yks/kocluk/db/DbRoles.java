package com.yks.kocluk.db;

import java.util.Map;

/**
 * Uygulama rolü (users.role) -> veritabanı rolü eşlemesi.
 * Veritabanı rolleri ve yetkileri: database/07_roller_ve_yetkiler.sql
 */
public final class DbRoles {

    private static final Map<String, String> APP_TO_DB = Map.of(
            "student", "yks_student",
            "coach", "yks_coach",
            "admin", "yks_admin");

    private DbRoles() {
    }

    /** users.role değerine karşılık gelen veritabanı rolü. */
    public static String forAppRole(String appRole) {
        String dbRole = APP_TO_DB.get(appRole);
        if (dbRole == null) {
            throw new IllegalArgumentException("Bilinmeyen rol: " + appRole);
        }
        return dbRole;
    }

    /** SET ROLE'a yalnızca bilinen rol adlarının gitmesini garanti eder. */
    static String requireKnown(String dbRole) {
        if (!APP_TO_DB.containsValue(dbRole)) {
            throw new IllegalArgumentException("Bilinmeyen veritabanı rolü: " + dbRole);
        }
        return dbRole;
    }
}
