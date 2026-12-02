# YKS Koçluk ve Çalışma Takip Sistemi

BIL372 Veritabanı Sistemleri dönem projesi. YKS'ye hazırlanan öğrenciler, koçları ve
yöneticiler için haftalık plan, çalışma takibi, deneme sonuçları ve kazanım takibi yapan
bir web uygulaması.

## Mimari (3 katman)

```
 Tarayıcı (React)  ──HTTP/JSON──▶  Spring Boot REST API  ──JDBC──▶  PostgreSQL 16
 frontend/                         backend/                          database/
 Öğrenci / Koç / Admin             *Controller.java                  16 tablo, 2 view,
 panelleri                         Db.java (transaction)             roller, indeksler
```

- **Sunum katmanı:** React (Vite). Derlenmiş hâli `backend/src/main/resources/static` içindedir,
  Spring Boot tarafından sunulur.
- **Uygulama katmanı:** Spring Boot 3, Java 17. ORM kullanılmaz; SQL'ler elle yazılır ve
  JDBC `PreparedStatement` ile parametreli çalıştırılır (`Db.java`).
- **Veri katmanı:** PostgreSQL 16, `yks` şeması.

## Klasör yapısı

```
database/
  hepsini_kur.sql              00+01+02+03+04+07'nin tek dosyası (tek seferde kurulum)
  00_sifirla.sql               yks şemasını siler (yalnızca baştan kurmak için)
  01_schema.sql                16 tablo + 2 view (ara rapordaki DDL, değiştirilmedi)
  01b_sema_kontrol.sql         şema kısıt testleri (17 test, sonunda ROLLBACK)
  02_seed_katalog_ve_demo.sql  müfredat (8 ders, 40 konu, 120 kazanım) + 3 demo hesabı
  03_toplu_veri.sql            toplu sentetik veri (~1,3 milyon satır)
  04_indeksler.sql             ikincil indeksler
  05_sorgular.sql              5 analitik sorgu
  06_indeks_karsilastirma.sql  indeksli / indekssiz EXPLAIN ANALYZE karşılaştırması
  07_roller_ve_yetkiler.sql    roller ve GRANT / REVOKE
  08_rapor_olcumleri.sql       rapor ölçümleri ve rol/kısıt kontrolleri (psql)
docs/
  Final_Rapor.pdf              final rapor
  YKS_EER.png                  EER diyagramı
  olcumler/                    ham ölçüm çıktıları (rapor_olcumleri.txt, explain_cikti.txt)
backend/                       Spring Boot uygulaması
frontend/                      React arayüzü (kaynak kod)
```

## Kurulum

Gerekenler: PostgreSQL 16, Java 17, Maven, DBeaver (veya psql).
Node.js yalnızca arayüz kodunu değiştirecekler için gereklidir.

### 1) Veritabanı

DBeaver'da **PostgreSQL** bağlantısı (`localhost:5432`, veritabanı `postgres`, kullanıcı `postgres`)
açın.

**Kısa yol:** `database/hepsini_kur.sql` dosyasını açıp **Alt+X** ile çalıştırın. Aşağıdaki 00, 01, 02, 03, 04 ve 07
betiklerinin birleşik hâlidir; şemayı silip baştan kurar (1–3 dakika). Ayrı dosyalarla adım adım kurmak için: Aşağıdaki dosyaları **bu sırayla** açıp her birini **Alt+X (Execute script)** ile çalıştırın:

| Sıra | Dosya | Süre | Not |
|---|---|---|---|
| 1 | `01_schema.sql` | 1 sn | |
| 2 | `01b_sema_kontrol.sql` | 1 sn | İsteğe bağlı. Çıktıda 17 kez "GEÇTİ" görülmeli. Yalnızca boş şemada çalışır. |
| 3 | `02_seed_katalog_ve_demo.sql` | 1 sn | |
| 4 | `03_toplu_veri.sql` | 1–3 dk | Sonunda tablo başına satır sayılarını gösterir (plan_items ≈ 468 bin) |
| 5 | `04_indeksler.sql` | 10 sn | |
| 6 | `07_roller_ve_yetkiler.sql` | 1 sn | Uygulama bu betikteki `yks_app` kullanıcısıyla bağlanır |
| — | `05_sorgular.sql`, `06_indeks_karsilastirma.sql` | | Demo sırasında çalıştırılır |

Baştan kurmak gerekirse önce `00_sifirla.sql`, sonra yeniden 1. adımdan başlayın.

psql ile tek komutta (komut istemi `database` klasöründeyken):

```
"C:\Program Files\PostgreSQL\16\bin\psql.exe" -U postgres -d postgres -f 01_schema.sql -f 02_seed_katalog_ve_demo.sql -f 03_toplu_veri.sql -f 04_indeksler.sql -f 07_roller_ve_yetkiler.sql
```

### 2) Uygulama

```
cd backend
mvn spring-boot:run
```

İlk çalıştırmada Maven bağımlılıkları indirir (birkaç dakika). "Started YksKoclukApplication"
yazısı çıkınca tarayıcıda **http://localhost:8080** adresini açın.

Veritabanı başka bir adda kurulduysa `backend/src/main/resources/application.properties`
içindeki `spring.datasource.url` satırını düzenleyin.

### 3) Demo hesapları

Hepsinin şifresi: **Demo1234!** (Giriş ekranında tek tıkla doldurma düğmeleri var.)

| Rol | E-posta | Not |
|---|---|---|
| Öğrenci | `ogrenci@yks.test` | Mehmet Yılmaz; koçu demo koç |
| Koç | `koc@yks.test` | Ayşe Demir; ~40 öğrencisi var |
| Admin | `admin@yks.test` | |

Toplu veride ayrıca `koc001`…`koc050@yks.test` ve `ogr0001`…`ogr2000@yks.test` hesapları vardır
(şifre aynı).

### Arayüzü geliştirmek için (isteğe bağlı)

```
cd frontend
npm install
npm run dev      # http://localhost:5173 (backend 8080'de çalışıyor olmalı)
npm run build    # derlenmiş dosyaları backend/src/main/resources/static içine yazar
```

## Menüler ve kullanılan tablolar

Ara rapordaki bölüm 4 menüleriyle birebir aynıdır.

### Öğrenci paneli (`StudentController.java`, rol: `yks_student`)

| Menü | Uç nokta | Başlıca tablolar / görünümler |
|---|---|---|
| Ana Sayfa | `GET /api/student/home` | study_plans, plan_items, v_practice_nets, student_outcomes |
| Planım | `GET /api/student/plan`, `POST /api/student/plan-items/{id}/complete` | study_plans, plan_items, learning_outcomes — **Transaction 1**. Hafta ve gün sekmeleri; bir güne birden fazla görev olabilir |
| Çalışma Geçmişi | `GET /api/student/history` | v_student_weekly_progress, plan_items |
| Kazanımlar | `GET /api/student/outcomes`, `.../{id}/events` | student_outcomes, outcome_events |
| Denemeler | `GET/POST /api/student/exams` | practice_exams, practice_results, v_practice_nets — **Transaction 2** |
| Geri Bildirimler | `GET /api/student/feedback` | coach_feedback |
| Profil | `GET /api/student/profile` | users, student_profiles, exam_cycles, coach_assignments |

### Koç paneli (`CoachController.java`, rol: `yks_coach`)

| Menü | Uç nokta | Sorgu / tablolar |
|---|---|---|
| Öğrencilerim | `GET /api/coach/students`, `/reports/low-completion` | **S5** ve **S1** |
| Öğrenci Detayı | `GET /api/coach/students/{id}` | v_student_weekly_progress, v_practice_nets, student_outcomes |
| Haftalık Plan | `GET .../plan`, `POST .../plans`, `POST /plans/{id}/items`, `DELETE /plan-items/{id}`, `POST /plans/{id}/publish` | study_plans, plan_items |
| Deneme Analizi | `GET /api/coach/reports/exam-trend` | **S2** |
| Kazanım Takibi | `/reports/review-needed`, `/reports/overdue`, `PUT .../outcomes/{id}` | **S3**, **S4** — **Transaction 4** |
| Geri Bildirim | `POST /api/coach/students/{id}/feedback` | coach_feedback |

### Admin paneli (`AdminController.java`, rol: `yks_admin`)

| Menü | Uç nokta | Tablolar |
|---|---|---|
| Kullanıcılar | `GET/POST /api/admin/users`, `PATCH .../status` | users, student_profiles, coach_profiles |
| Koç Atamaları | `GET/POST /api/admin/assignments` | coach_assignments — **Transaction 3** |
| Müfredat | `GET /api/admin/curriculum`, `POST .../cycles|courses|topics|outcomes|prerequisites` | exam_cycles, courses, topics, learning_outcomes, outcome_prerequisites |
| Raporlar | `GET /api/admin/reports` | tüm tablolar (satır sayıları) |

## Transaction yönetimi

Her istek `Db.transaction()` içinde çalışır: `setAutoCommit(false)` (BEGIN) →
`SET LOCAL ROLE ...` → SQL'ler → `commit()` (COMMIT); herhangi bir hata veya iş kuralı ihlalinde
`rollback()` (ROLLBACK).

| # | İşlem | Tablolar | Geri alma örneği |
|---|---|---|---|
| 1 | Plan maddesini tamamlama | plan_items, student_outcomes, outcome_events | Madde zaten tamamlanmışsa hiçbir şey yazılmaz |
| 2 | Deneme kaydetme | practice_exams, practice_results | Bir dersin D+Y+B toplamı soru sayısını tutmazsa deneme başlığı da silinir |
| 3 | Koç değiştirme | coach_assignments (UPDATE + INSERT) | Yeni atama eklenemezse eski atama bitirilmemiş olarak kalır |
| 4 | Kazanım durumu belirleme | student_outcomes, outcome_events | Durum ve olay kaydı birlikte yazılır |

**Demoda göstermek için:** Öğrenci → Denemeler'de bir dersin toplamını bilerek yanlış girin.
Hata mesajı çıkar ve deneme listesinde yeni kayıt görünmez.

## Rol bazlı erişim güvenliği

`07_roller_ve_yetkiler.sql`:

- `yks_admin`, `yks_coach`, `yks_student` — giriş yapamayan (NOLOGIN) grup rolleri; tablo yetkileri bunlarda.
- `yks_app` — uygulamanın bağlandığı kullanıcı. Kendi başına yalnızca `users` tablosunu okuyabilir
  (giriş için). Her istekte `SET LOCAL ROLE` ile giriş yapan kullanıcının rolüne geçer.
- Öğrenci `plan_items` tablosunda yalnızca gerçekleşen değer sütunlarını güncelleyebilir
  (**sütun bazlı GRANT**). Hedef dakikayı veya tarihi değiştiremez.
- Admin kullanıcı silemez (DELETE yetkisi yok), yalnızca pasifleştirebilir.

**Demoda göstermek için** (DBeaver'da, `postgres` kullanıcısıyla):

```sql
BEGIN;
SET LOCAL ROLE yks_student;
INSERT INTO yks.coach_feedback (student_id, coach_id, body) VALUES (3, 2, 'deneme');
-- ERROR: permission denied for table coach_feedback
ROLLBACK;
```

## Toplu veri ve indeks performansı

`03_toplu_veri.sql` her tabloyu tek bir `INSERT ... SELECT ... FROM generate_series(...)`
ile toplu yükler:

| Tablo | Satır |
|---|---|
| plan_items | 468.313 |
| practice_results | 256.128 |
| student_outcomes | 240.120 |
| outcome_events | 207.383 |
| practice_exams | 64.032 |
| study_plans | 52.028 |

Satır sayıları ve aşağıdaki ölçümler aynı veritabanı kurulumunda, laptopta (i5-12500H,
16 GB RAM, NVMe SSD, PostgreSQL 16.16) alınmıştır. [Ham EXPLAIN ANALYZE çıktısı](docs/olcumler/explain_cikti.txt),
`06_indeks_karsilastirma.sql` betiğinin önbellek ısındıktan sonraki ikinci çalıştırmasına aittir.
Satır sayıları, tablo boyutları, rol ve kısıt kontrollerinin ham çıktısı
[`docs/olcumler/rapor_olcumleri.txt`](docs/olcumler/rapor_olcumleri.txt) dosyasındadır;
yeniden almak için [`database/08_rapor_olcumleri.sql`](database/08_rapor_olcumleri.sql) betiğinin başındaki psql yönergesini izleyin.

| Karşılaştırma | Tahmini maliyet (indekssiz → indeksli) | Gerçek süre (indekssiz → indeksli) |
|---|---|---|
| S1 — %50 altı tamamlama | 8.933 → 494 | 46,4 ms → 0,70 ms |
| S3 — tekrar gereken kazanımlar | 5.320 → 741 | 34,7 ms → 0,66 ms |
| S5 — portföy sıralaması | 13.014 → 1.442 | 69,1 ms → 5,0 ms |
| Denemeler menüsü (son 10 deneme) | 1.280 → 49 | 3,61 ms → 0,04 ms |

Sentetik veri tarihleri kurulum gününe göre üretildiği için farklı bir günde kurulan
veritabanında satır sayıları ve süreler birkaç binde bir oranında değişebilir.

S2 ve S4'te planlayıcı indeksi seçmez (büyük kısmı okunan tabloda Seq Scan + Hash Join daha ucuz).
Bu, "indeks her zaman kullanılmaz" örneği olarak anlatılabilir.

## Sorun giderme

| Belirti | Çözüm |
|---|---|
| `password authentication failed for user "yks_app"` | `07_roller_ve_yetkiler.sql` çalıştırılmamış veya şifre `application.properties` ile aynı değil |
| `relation "yks.users" does not exist` | Betikler başka bir veritabanına kurulmuş; `spring.datasource.url` içindeki veritabanı adını düzeltin |
| `relation ... already exists` (01 çalışırken) | Şema zaten var; `00_sifirla.sql` ile silip baştan kurun |
| Port 8080 kullanımda | `application.properties` içinde `server.port` değerini değiştirin |
| DBeaver'da tablolar görünmüyor | Bağlantıya sağ tık → Refresh; `postgres` → Schemas → `yks` |
