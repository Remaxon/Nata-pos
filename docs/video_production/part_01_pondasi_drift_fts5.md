# Part 1 — Pondasi Proyek, Design System Biru Solid & Database Drift (10 Tabel + FTS5)

## 1. Brief Episode & Persiapan Sebelum Rekam

- **Target Durasi**: ~9 menit (estimasi baca narasi ~1.150 kata @ 130 kata/menit)
- **Tujuan Episode**: Memperkenalkan arsitektur *feature-first* NATA POS, menjelaskan Design System Biru Solid anti-gradien, membangun skema database lokal SQLite berbasis **Drift ORM** (UUID v4 + `INTEGER` Rupiah + Soft-Delete), serta mengimplementasikan **Virtual Table FTS5** untuk pencarian barang < 100ms.
- **Perintah Persiapan Sebelum Tekan Record OBS**:
  ```powershell
  .\tools\video_autotyper\toggle_record_mode.ps1 -On
  python tools/video_autotyper/autotyper.py --prepare part1
  ```
- **Tab yang Wajib Dibuka di VS Code (Urut Kiri → Kanan)**:
  1. `tools/video_autotyper/sandbox/part1_pondasi_drift_fts5.dart` *(tab ketik Auto-Typer)*
  2. `lib/core/theme/app_theme.dart`
  3. `docs/ERD_SCHEMA.md`
  4. `lib/data/local/tables/pos_tables.dart`
  5. `lib/data/local/app_database.dart`
  6. `lib/data/local/daos/product_dao.dart`
  7. `lib/core/utils/unit_converter.dart`
  8. `lib/data/local/seed/toko_ayuk_seeder.dart`
- **Persiapan HP (`scrcpy`)**: Aplikasi NATA POS terbuka di layar Login / Kasir (tampilan tema Biru Solid `#1D63ED`).

---

## 2. Storyboard & Cue Sheet (Rekam Layar Senyap)

| Scene | Durasi | Scene OBS | Aksi Visual di Layar (Eksak) | Cue Editing / Zoom | Ringkasan Narasi |
|---|---|---|---|---|---|
| **1.0 Intro & Peta Proyek** | 00:00 – 01:05 | Split Editor + HP (`Scene 2`) | Tampilkan HP NATA POS (halaman Kasir sekilas) + buka sidebar Explorer VS Code (`lib/core`, `lib/data`, `lib/features`). | Lower-third: `PART 1 — Pondasi & Database Drift FTS5` | Salam pembuka, perkenalan NATA POS & struktur folder *feature-first* 7 modul. |
| **1.1 Auto-Typer: Design System Biru Solid** | 01:05 – 02:45 | Full Editor (`Scene 1`) | Buka `sandbox/part1_pondasi_drift_fts5.dart`. Jalankan Auto-Typer **`p1_s1`** (atau snippet `nata-p1-1`). Setelah selesai, pindah sebentar ke `lib/core/theme/app_theme.dart:11-107` dan gulir perlahan. | Zoom 125% ke `Color(0xFF1D63ED)` dan `FontFeature.tabularFigures()`. Percepat ketikan 1.3x jika perlu. | Alasan pilih Biru Solid `#1D63ED` tanpa gradien (ergonomi warung & kontras WCAG AA) + angka tabular biar kolom harga rata sejajar. |
| **1.2 Bedah ERD & Aturan Data** | 02:45 – 03:45 | Full Editor (`Scene 1`) | Buka `docs/ERD_SCHEMA.md` (sorot daftar 10 tabel) lalu buka `lib/data/local/tables/pos_tables.dart:9-65` (tunjukkan `generateUuidV4()` dan `Stores` / `Users`). | Zoom 120% ke `generateUuidV4()`. | Kenapa wajib UUID v4 (bukan auto-increment) dan wajib `INTEGER` untuk uang Rupiah (bebas galat koma `double`). |
| **1.3 Auto-Typer: Tabel Products & ProductUnits** | 03:45 – 05:25 | Full Editor (`Scene 1`) | Kembali ke `sandbox/part1_pondasi_drift_fts5.dart`. Jalankan Auto-Typer **`p1_s2`** (atau `nata-p1-2`). Lanjut buka `lib/core/utils/unit_converter.dart:22-96` untuk tunjukkan `toBaseUnits` & `calculateUnitHpp`. | Zoom 125% ke `isArchived`, `costPrice`, `conversionQty`. | Implementasi tabel barang & multi-satuan (Pcs/Renceng/Dus) + konsep *soft-delete* `is_archived`. |
| **1.4 Auto-Typer: Virtual Table FTS5 & Trigger** | 05:25 – 07:15 | Full Editor (`Scene 1`) | Kembali ke `sandbox/part1_pondasi_drift_fts5.dart`. Jalankan Auto-Typer **`p1_s3`** (atau `nata-p1-3`). Lalu buka `lib/data/local/app_database.dart:46-160` (tunjukkan `PRAGMA journal_mode = WAL` & 4 trigger FTS5) dan `lib/data/local/daos/product_dao.dart:50-92` (`ORDER BY bm25`). | Zoom 125% ke `CREATE VIRTUAL TABLE products_fts` & `trg_products_fts_au_archived`. | Rahasia pencarian instan < 100ms pakai FTS5 `unicode61` dan trigger otomatis yang membersihkan barang terarsip dari indeks. |
| **1.5 Demo Seeder, Tampilan HP & Unit Test** | 07:15 – 08:40 | Split (`Scene 2`) → Full Terminal (`Scene 1`) | Buka `lib/data/local/seed/toko_ayuk_seeder.dart:24-75`, tunjukkan tampilan Biru Solid di HP `scrcpy`. Lalu buka Terminal VS Code dan jalankan perintah `flutter test` Part 1 hingga muncul `All tests passed!`. | Zoom 130% ke hasil hijau `All tests passed!` di terminal. | Demo data contoh Toko Ayuk, bukti UI kontras tinggi di HP, & verifikasi otomatis FTS5 + konversi satuan via `flutter test`. |
| **1.6 Outro & Teaser Part 2** | 08:40 – 09:05 | Split (`Scene 2`) | Tampilkan layar Login PIN di HP sekilas. | Lower-third: `Next: Part 2 — Login PIN 4 Digit, Lockout & RBAC` | Rangkuman Part 1 & ajakan lanjut ke Part 2. |

---

## 3. Skrip Teleprompter Kata-per-Kata (Siap Baca Saat Dubbing)

### [Scene 1.0 — Intro & Peta Proyek | 00:00 – 01:05]
Halo teman-teman, selamat datang di seri pembuatan aplikasi kasir UMKM **NATA POS** menggunakan Flutter.
Di seri ini, kita akan membedah sekaligus mempraktikkan langkah demi langkah cara membangun aplikasi kasir yang beneran siap dipakai di warung atau toko kelontong — mulai dari database lokal yang super cepat, sistem login dua role, scan barcode berkelanjutan, cetak struk thermal, laporan laba rugi, sampai sinkronisasi cloud offline-first menggunakan Supabase.

`[JEDA 1 DETIK]`

Biar videonya tidak kepanjangan dan enak diikuti, seluruh proses pembuatannya kita pecah menjadi **7 Part**, di mana 1 modul besar dibahas di 1 Part.
Nah, khusus di **Part 1** ini, kita fokus membangun **pondasinya dulu**:
Pertama, struktur folder *feature-first* dan **Design System Biru Solid**.
Kedua, arsitektur database lokal **SQLite via Drift ORM** dengan 10 tabel penuh.
Dan ketiga, fitur pencarian instan menggunakan **Virtual Table FTS5**.

`[SOROT SIDEBAR EXPLORER VS CODE]`

Kalau teman-teman lihat di panel kiri VS Code, kita membagi `lib/` menjadi tiga lapisan utama: `core` untuk tema dan utilitas bersama, `data/local` untuk database SQLite Drift, serta `features` yang memisahkan setiap modul bisnis seperti `auth`, `pos`, `catalog`, `transactions`, `profile`, dan `cloud`. Tujuannya sederhana: supaya saat aplikasinya makin besar, kode tiap fitur tetap rapi dan tidak saling tumpang tindih.

### [Scene 1.1 — Auto-Typer: Design System Biru Solid | 01:05 – 02:45]
`[AUTO-TYPER p1_s1]`

Oke, langkah pertama kita bangun dulu identitas visualnya lewat `NataColors` dan `NataTextStyles`.
Di aplikasi kasir warung, tampilan UI itu **bukan buat pamer animasi mewah**, melainkan harus jelas dibaca saat kondisi warung ramai atau di bawah lampu terang. Makanya di NATA POS, kita mengunci aturan **Biru Solid `#1D63ED`** dan **nol gradien** — dilarang memakai `LinearGradient` atau warna neon yang bikin mata kasir cepat lelah.

Perhatikan pemisahan perannya: biru `#1D63ED` kita simpan khusus untuk aksi utama seperti tombol Bayar, tab aktif, dan header. Sementara untuk teks harga produk di `NataTextStyles.price`, kita memakai warna gelap pekat `#0F172A` dengan `FontWeight.w700`, ditambah satu properti penting yang sering dilupakan developer pemula: **`FontFeature.tabularFigures()`**.

`[JEDA 1 DETIK — SOROT app_theme.dart]`

Kenapa `tabularFigures` itu penting di aplikasi kasir? Karena tanpa fitur ini, lebar angka 1 dan angka 8 itu berbeda, sehingga deretan harga di struk atau daftar keranjang terlihat miring dan tidak sejajar. Dengan angka tabular, setiap digit punya lebar yang sama persis, jadi angka satuan, ribuan, sampai ratusan ribu selalu lurus rapi ke bawah. Di file aslinya `lib/core/theme/app_theme.dart`, aturan ini juga dilengkapi dengan ukuran teks minimum 12sp dan target sentuh tombol minimal 48 kali 48 dp sesuai standar keterbacaan WCAG.

### [Scene 1.2 — Bedah ERD & Aturan Integritas Data | 02:45 – 03:45]
`[SOROT docs/ERD_SCHEMA.md & pos_tables.dart]`

Setelah tema siap, sekarang kita masuk ke jantung aplikasinya: **Database Lokal SQLite dengan Drift ORM**.
Di NATA POS, ada 10 tabel inti yang bisa teman-teman lihat di `ERD_SCHEMA.md` — mulai dari `stores`, `users`, `products`, `product_units`, `transactions`, `transaction_items`, `kasbon_records`, `kasbon_payments`, `stock_price_logs`, sampai `sync_queue`.

Sebelum menulis tabelnya, ada **dua aturan emas database** yang kita kunci sejak baris pertama di `pos_tables.dart`:
Pertama, **Primary Key wajib UUID v4 berupa String** lewat helper `generateUuidV4()`. Kenapa kita melarang `auto-increment` integer 1, 2, 3? Karena nanti di Part 7 untuk Plan Pro, dua HP kasir bisa bertransaksi secara offline di saat bersamaan. Kalau pakai integer auto-increment, kedua HP akan sama-sama menghasilkan transaksi ID 101 dan langsung bentrok saat sinkronisasi ke Cloud! Dengan UUID v4, setiap perangkat menghasilkan ID unik secara independen tanpa takut tabrakan.

Kedua, **seluruh nominal uang Rupiah dan jumlah stok wajib bertipe `INTEGER`**, dilarang keras memakai `double` atau `real`. Alasannya jelas: tipe floating-point di komputer bisa memunculkan error pembulatan seperti `0.1 + 0.2 = 0.30000000000000004`. Untuk uang Rupiah yang memang tidak mengenal sen, `INTEGER` jauh lebih aman dan presisi 100 persen.

### [Scene 1.3 — Auto-Typer: Tabel Products & ProductUnits | 03:45 – 05:25]
`[AUTO-TYPER p1_s2]`

Sekarang mari kita tuliskan dua tabel katalog utamanya: `Products` dan `ProductUnits`.
Perhatikan bahwa semua kolom harga seperti `costPrice` (HPP/harga modal) dan `sellPrice` (harga jual) memakai `IntColumn` lengkap dengan constraint `.check(isBiggerOrEqualValue(0))` di level database, sehingga nominal negatif otomatis ditolak.

Lalu lihat kolom `baseUnit` dan `stockQty`. Di warung sembako, satu barang sering dijual dengan banyak satuan — misalnya Minyak Goreng stoknya disimpan dalam satuan terkecil yaitu **Botol** (`baseUnit`), tapi saat jualan kasir bisa menjual eceran 1 Botol atau grosir 1 **Dus** yang isinya 12 Botol. Nah, di sinilah tabel `ProductUnits` berperan lewat kolom `conversionQty` dan `unitPrice`.

`[SOROT unit_converter.dart]`

Kalau kita intip `lib/core/utils/unit_converter.dart`, saat kasir menjual 2 Dus isi 12 Botol, fungsi `toBaseUnits()` langsung mengonversinya menjadi 24 Botol, dan `calculateUnitHpp()` menghitung modal satu Dus secara otomatis. Jadi stok tidak pernah berantakan!

Satu lagi detail krusial di tabel `Products`: kita punya kolom `isArchived` dan `archivedAt`. Di NATA POS, **produk tidak pernah dihapus permanen (*hard-delete*)**, melainkan menggunakan **soft-delete**. Kenapa? Supaya kalau produk tersebut pernah terjual minggu lalu, laporan laba rugi dan riwayat struk lama tidak ikut rusak atau error referensi.

### [Scene 1.4 — Auto-Typer: Virtual Table FTS5 & Trigger | 05:25 – 07:15]
`[AUTO-TYPER p1_s3]`

Sekarang pertanyaannya: bagaimana caranya agar saat kasir mengetik `"miny"` di kolom pencarian, daftar barang langsung muncul di bawah 100 milidetik meskipun katalog toko sudah punya ribuan produk?
Kalau kita memakai query SQL biasa `LIKE '%miny%'`, SQLite terpaksa memindai seluruh baris tabel satu per satu dan itu akan terasa lambat di HP kelas terjangkau.

Solusinya di NATA POS adalah **SQLite FTS5** (*Full-Text Search 5*). Kita membuat virtual table `products_fts` dengan tokenizer `unicode61` yang mengindeks nama produk, barcode, dan kategori.

Yang keren, kita tidak perlu menyinkronkan indeks ini secara manual di setiap fungsi Dart! Di `app_database.dart`, kita memasang **4 Trigger SQLite otomatis**: begitu produk baru masuk, diubah, atau di-soft-delete dengan `is_archived = 1`, trigger `trg_products_fts_au_archived` otomatis menghapus produk tersebut dari `products_fts`. Jadi barang yang sudah diarsipkan langsung hilang dari hasil pencarian kasir!

`[SOROT app_database.dart & product_dao.dart]`

Di `app_database.dart` juga kita aktifkan `PRAGMA foreign_keys = ON` untuk menjaga integritas relasi, dan `PRAGMA journal_mode = WAL` (*Write-Ahead Logging*) supaya operasi baca dan tulis di SQLite jauh lebih ngebut. Sementara di `ProductDao.buildFtsMatchQuery`, setiap input ketikan kasir disanitasi terlebih dahulu dari karakter spesial agar aman dari syntax error FTS5, lalu diurutkan relevansinya memakai skor `bm25`.

### [Scene 1.5 — Demo Seeder, Tampilan HP & Unit Test | 07:15 – 08:40]
`[DEMO HP scrcpy + SOROT toko_ayuk_seeder.dart]`

Untuk mempermudah pengujian dan demo, kita juga menyiapkan `TokoAyukSeeder` di `lib/data/local/seed/toko_ayuk_seeder.dart` yang otomatis mengisi data contoh "Toko Ayuk" secara idempoten saat database pertama kali kosong.
Teman-teman bisa lihat di layar HP sebelah kanan: tampilan Biru Solid `#1D63ED` terlihat bersih, kontras teks harganya tajam, dan seluruh angka nominal tampil sejajar rapi.

`[JALANKAN FLUTTER TEST DI TERMINAL]`

Sekarang mari kita buktikan bahwa pondasi database, FTS5, trigger soft-delete, dan konversi multi-satuan ini benar-benar bekerja dengan menjalankan unit test-nya di terminal:
`flutter test test/data/database_fts_and_units_test.dart test/core/unit_converter_and_formatter_test.dart`.

`[JEDA 2 DETIK — TUNGGU HASIL HIJAU]`

Nah, terlihat semua test langsung **PASS** hijau! Artinya pencarian FTS5 prefix, penghapusan otomatis dari indeks saat barang diarsipkan, serta perhitungan konversi satuan dan HPP sudah terverifikasi 100 persen.

### [Scene 1.6 — Outro & Teaser Part 2 | 08:40 – 09:05]
Oke, pondasi tema Biru Solid dan database Drift SQLite + FTS5 kita di Part 1 sudah beres tuntas.
Di **Part 2** nanti, kita akan masuk ke sistem keamanan aplikasinya: bagaimana membuat **First-Time Setup**, hashing **PIN 4 digit pakai salted SHA-256**, fitur **lockout otomatis 30 detik setelah 5 kali salah PIN**, serta pembatasan hak akses **RBAC 2 Role** antara Master dan Kasir.
Terima kasih sudah menonton, dan sampai jumpa di Part 2!

---

## 4. Kartu "Paham Konsep" & Bank Q&A Siap Ditanya Dosen

### Rangkuman 4 Konsep Inti Part 1
1. **Drift ORM**: Library ORM resmi untuk SQLite di Flutter yang menghasilkan kode *type-safe* (`.g.dart`), sehingga salah ketik nama kolom langsung ketahuan saat compile, bukan saat aplikasi crash di HP.
2. **UUID v4 vs Auto-Increment**: UUID v4 adalah kode acak 128-bit (`550e8400-e29b-...`). Wajib dipakai pada aplikasi *offline-first* multi-perangkat agar data dari HP Kasir 1 dan HP Kasir 2 tidak bentrok ID-nya ketika disinkronkan ke server.
3. **FTS5 + BM25**: Mesin indeks pencarian teks bawaan SQLite. Alih-alih membaca seluruh tabel (`LIKE '%kata%'`), FTS5 mencari lewat indeks kata terbalik (*inverted index*) dan mengurutkan kecocokan terbaik memakai algoritma ranking `bm25`.
4. **PRAGMA WAL (Write-Ahead Logging)**: Mode penyimpanan SQLite di mana penulisan dicatat dulu ke file log terpisah, sehingga proses *read* (tampilan katalog) tidak saling mengunci dengan proses *write* (checkout).

### Bank Pertanyaan Kritis Dosen & Jawaban Siap Ucap
- **T: "Kenapa di NATA POS semua uang Rupiah disimpan sebagai `INTEGER`, bukan `DOUBLE` atau `DECIMAL`?"**
  - **J**: "Karena di Dart dan SQLite, `DOUBLE` menggunakan representasi floating-point IEEE-754 yang rawan galat presisi pembulatan. Sementara mata uang Rupiah di transaksi warung tidak memakai desimal sen, jadi `INTEGER` menjamin hitungan omzet, diskon, dan laba bersih presisi 100% serta lebih ringan di memori."
- **T: "Apa bedanya Soft-Delete (`is_archived = true`) dengan `DELETE FROM products` biasa? Kalau di-soft-delete, apa tidak muncul lagi di pencarian kasir?"**
  - **J**: "Kalau pakai hard-delete, data referensi produk pada riwayat transaksi lama dan log audit bisa rusak. Dengan soft-delete, data tetap utuh di tabel `products` untuk keperluan histori, tetapi kami memasang trigger SQLite `trg_products_fts_au_archived` yang otomatis menghapus entri produk tersebut dari virtual table `products_fts` dan menyaringnya dengan `is_archived = 0`, sehingga otomatis hilang dari katalog kasir."
- **T: "Kenapa tidak langsung pakai Supabase saja dari awal tanpa SQLite lokal?"**
  - **J**: "Target pengguna NATA POS adalah warung dan toko kelontong UMKM yang sering berada di area sinyal tidak stabil dan tidak mau terbebani biaya langganan cloud (Plan Free). Arsitektur *local-first* dengan SQLite menjamin aplikasi tetap berjalan 100% cepat meski tanpa internet, lalu Plan Pro tinggal menyinkronkan perubahan ke Supabase di latar belakang."
- **T: "Untuk apa ada `FontFeature.tabularFigures()` pada Design System?"**
  - **J**: "Agar lebar setiap angka 0 sampai 9 seragam (*monospaced digits*), sehingga kolom harga, subtotal, dan angka laporan di UI maupun struk sejajar lurus secara vertikal dan mudah dipindai mata kasir."

---

## 5. Checklist Verifikasi Akhir Part 1

- [ ] `tools/video_autotyper/sandbox/part1_pondasi_drift_fts5.dart` selesai terekam untuk 3 adegan (`p1_s1`, `p1_s2`, `p1_s3`).
- [ ] File asli `app_theme.dart`, `ERD_SCHEMA.md`, `pos_tables.dart`, `app_database.dart`, `product_dao.dart`, dan `unit_converter.dart` sudah disorot jelas.
- [ ] Demo tampilan UI Biru Solid di HP (`scrcpy`) terekam.
- [ ] Perintah bukti akhir hijau:
  ```powershell
  flutter test test/data/database_fts_and_units_test.dart test/core/unit_converter_and_formatter_test.dart
  ```
