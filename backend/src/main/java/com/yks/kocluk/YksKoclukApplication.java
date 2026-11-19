package com.yks.kocluk;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

/**
 * Uygulamanın giriş noktası.
 *
 * Mimari (3 katman):
 *   1) Sunum   : React arayüzü (frontend/ klasörü; derlenmiş hali resources/static içinde)
 *   2) İş/API  : Bu Spring Boot uygulaması (REST uç noktaları, *Controller sınıfları)
 *   3) Veri    : PostgreSQL; JDBC ile bağlanılır, tüm SQL'ler parametreli (PreparedStatement)
 *
 * Çalıştırma: backend klasöründe "mvn spring-boot:run", sonra tarayıcıda http://localhost:8080
 */
@SpringBootApplication
public class YksKoclukApplication {
    public static void main(String[] args) {
        SpringApplication.run(YksKoclukApplication.class, args);
    }
}
