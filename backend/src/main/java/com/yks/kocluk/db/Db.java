package com.yks.kocluk.db;

import org.springframework.stereotype.Component;

import javax.sql.DataSource;
import java.math.BigDecimal;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.ResultSetMetaData;
import java.sql.SQLException;
import java.sql.Statement;
import java.sql.Timestamp;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Veritabanı erişiminin tek noktası: saf JDBC + elle yönetilen transaction.
 *
 * Her API isteği şu kalıpla çalışır:
 *
 *   BEGIN;                         -> connection.setAutoCommit(false)
 *   SET LOCAL ROLE yks_student;    -> giriş yapan kullanıcının veritabanı rolü
 *   ... bir veya daha fazla SQL ... (hepsi PreparedStatement, parametreler "?" ile)
 *   COMMIT;                        -> connection.commit()       (her şey başarılıysa)
 *   ROLLBACK;                      -> connection.rollback()     (herhangi bir adım hata verirse)
 *
 * "SET LOCAL" yalnızca o transaction için geçerlidir; COMMIT/ROLLBACK ile rol
 * otomatik olarak yks_app'e döner. Bu yüzden havuzdaki bağlantı bir sonraki
 * istekte başka bir kullanıcının rolüyle karışmaz.
 */
@Component
public class Db {

    private final DataSource dataSource;

    public Db(DataSource dataSource) {
        this.dataSource = dataSource;
    }

    /** Transaction içinde çalışacak iş. */
    @FunctionalInterface
    public interface Work<T> {
        T run(Tx tx) throws SQLException;
    }

    /**
     * İşi tek bir transaction içinde çalıştırır.
     *
     * @param dbRole "yks_student", "yks_coach", "yks_admin" ya da null (yalnızca giriş için:
     *               rol değiştirilmez, yks_app'in kendi yetkileri kullanılır)
     */
    public <T> T transaction(String dbRole, Work<T> work) {
        try (Connection c = dataSource.getConnection()) {
            c.setAutoCommit(false);                                    // BEGIN
            try {
                if (dbRole != null) {
                    // Rol adı kullanıcıdan gelmez; DbRoles'taki sabit listeden gelir (SQL enjeksiyonu yok).
                    try (Statement s = c.createStatement()) {
                        s.execute("SET LOCAL ROLE " + DbRoles.requireKnown(dbRole));
                    }
                }
                T result = work.run(new Tx(c));
                c.commit();                                            // COMMIT
                return result;
            } catch (SQLException e) {
                c.rollback();                                          // ROLLBACK
                throw new DbException(e);
            } catch (RuntimeException e) {
                c.rollback();                                          // ROLLBACK (ör. iş kuralı hatası)
                throw e;
            } finally {
                c.setAutoCommit(true);
            }
        } catch (SQLException e) {
            throw new DbException(e);
        }
    }

    /**
     * Bir transaction içindeki SQL çalıştırma yardımcıları.
     * Tüm değerler PreparedStatement parametresi olarak gönderilir; SQL metnine eklenmez.
     */
    public static class Tx {
        private final Connection c;

        Tx(Connection c) {
            this.c = c;
        }

        /** SELECT: tüm satırları sütun adı -> değer eşlemesi olarak döndürür. */
        public List<Map<String, Object>> query(String sql, Object... params) throws SQLException {
            try (PreparedStatement ps = prepare(sql, params);
                 ResultSet rs = ps.executeQuery()) {
                ResultSetMetaData md = rs.getMetaData();
                List<Map<String, Object>> rows = new ArrayList<>();
                while (rs.next()) {
                    Map<String, Object> row = new LinkedHashMap<>();
                    for (int i = 1; i <= md.getColumnCount(); i++) {
                        row.put(md.getColumnLabel(i), toJsonValue(rs.getObject(i)));
                    }
                    rows.add(row);
                }
                return rows;
            }
        }

        /** Tek satır bekleyen SELECT; satır yoksa null. */
        public Map<String, Object> queryOne(String sql, Object... params) throws SQLException {
            List<Map<String, Object>> rows = query(sql, params);
            return rows.isEmpty() ? null : rows.get(0);
        }

        /** INSERT / UPDATE / DELETE: etkilenen satır sayısını döndürür. */
        public int update(String sql, Object... params) throws SQLException {
            try (PreparedStatement ps = prepare(sql, params)) {
                return ps.executeUpdate();
            }
        }

        /** "INSERT ... RETURNING id" çalıştırır ve yeni satırın id'sini döndürür. */
        public long insertReturningId(String sql, Object... params) throws SQLException {
            try (PreparedStatement ps = prepare(sql, params);
                 ResultSet rs = ps.executeQuery()) {
                rs.next();
                return rs.getLong(1);
            }
        }

        private PreparedStatement prepare(String sql, Object... params) throws SQLException {
            PreparedStatement ps = c.prepareStatement(sql);
            for (int i = 0; i < params.length; i++) {
                ps.setObject(i + 1, params[i]);
            }
            return ps;
        }

        /** Tarih/saat ve sayı türlerini JSON'da okunaklı olacak şekilde çevirir. */
        private static Object toJsonValue(Object v) {
            if (v instanceof java.sql.Date d) return d.toLocalDate().toString();   // 2026-11-13
            if (v instanceof Timestamp t) return t.toInstant().toString();         // 2026-11-13T08:30:00Z
            if (v instanceof BigDecimal b) return b.doubleValue();
            return v;
        }
    }

    /** SQLException'ı taşıyan, kontrol edilmeyen (unchecked) istisna. */
    public static class DbException extends RuntimeException {
        private final String sqlState;

        public DbException(SQLException e) {
            super(e.getMessage(), e);
            this.sqlState = e.getSQLState();
        }

        public String getSqlState() {
            return sqlState;
        }
    }
}
