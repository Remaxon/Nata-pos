# Part 7 (Final) — Plan Pro Cloud: Supabase Auth, Outbox Sync Worker, Atomic Stock Delta & Pengujian Penuh

## 1. Brief Episode & Persiapan Sebelum Rekam

- **Target Durasi**: ~9 menit (estimasi baca narasi ~1.150 kata @ 130 kata/menit)
- **Tujuan Episode**: Menutup seri dengan arsitektur *Offline-First Cloud Sync* untuk **Plan Pro** berbasis **Supabase PostgreSQL** — menjelaskan gating fitur rilis `NataFeatureFlags.enableProCloud`, migrasi **Initial Push** (batch 100 baris dari Plan Free ke Pro), **Outbox Sync Worker** dengan antrean FIFO berurutan dependensi FK & **Exponential Backoff (`5s → 15s → 60s → 5m`)**, fungsi PostgreSQL idempoten **`apply_stock_delta` + Row Level Security (RLS)** untuk mencegah *lost update* saat 2+ perangkat kasir offline bersamaan, serta menutup seri dengan menjalankan **seluruh 16 test suite NATA POS (`flutter test`)**.
- **Perintah Persiapan Sebelum Tekan Record OBS**:
  ```powershell
  .\tools\video_autotyper\toggle_record_mode.ps1 -On
  python tools/video_autotyper/autotyper.py --prepare part7
  ```
  *(Perintah `--prepare part7` otomatis menyiapkan DUA file sandbox sekaligus: `part7_cloud_sync_pro.dart` untuk Scene 7.1 & 7.2, serta `part7_apply_stock_delta.sql` untuk Scene 7.3!)*
- **Tab yang Wajib Dibuka di VS Code (Urut Kiri → Kanan)**:
  1. `tools/video_autotyper/sandbox/part7_cloud_sync_pro.dart`
  2. `tools/video_autotyper/sandbox/part7_apply_stock_delta.sql`
  3. `lib/core/constants/app_constants.dart` *(sorot `NataFeatureFlags.enableProCloud`)*
  4. `lib/features/cloud/config/supabase_config.dart`
  5. `lib/features/cloud/services/initial_push_service.dart`
  6. `lib/features/cloud/services/outbox_sync_worker.dart`
  7. `docs/supabase_migration.sql`
  8. `lib/features/cloud/presentation/widgets/sync_status_badge.dart`
- **Persiapan HP (`scrcpy`)**: Buka halaman **Backup & Paket** di Tab Profil (tunjukkan info Plan Free vs Plan Pro & Sync Status Badge jika menjalankan build `--dart-define=ENABLE_PRO_CLOUD=true`, atau tunjukkan layar Backup & Paket normal pada build rilis v1.0 Offline-First).

---

## 2. Storyboard & Cue Sheet (Rekam Layar Senyap)

| Scene | Durasi | Scene OBS | Aksi Visual di Layar (Eksak) | Cue Editing / Zoom | Ringkasan Narasi |
|---|---|---|---|---|---|
| **7.0 Intro & Arsitektur Offline-First Pro** | 00:00 – 01:05 | Full Editor (`Scene 1`) | Buka `lib/core/constants/app_constants.dart:6-22` (`NataFeatureFlags.enableProCloud`) & `lib/features/cloud/config/supabase_config.dart:11-37` (`--dart-define`), lalu tunjukkan `initial_push_service.dart:33-58` (migrasi batch 100 baris). | Lower-third: `PART 7 (FINAL) — Plan Pro Cloud & Outbox Sync Supabase` | Pengantar: bagaimana NATA POS dirancang siap skala ke multi-perangkat (Plan Pro) lewat arsitektur Outbox Pattern & feature flag rilis aman. |
| **7.1 Auto-Typer: Outbox FIFO & Exponential Backoff** | 01:05 – 02:55 | Full Editor (`Scene 1`) | Buka `sandbox/part7_cloud_sync_pro.dart`. Jalankan Auto-Typer **`p7_s1`** (atau `nata-p7-1`). Lalu buka `lib/features/cloud/services/outbox_sync_worker.dart:46-184` (sorot `processPendingQueue` & urutan FK ketat). | Zoom 125% ke `backoffSchedule` (`5s, 15s, 60s, 5m`) dan `_entityDependencyOrder`. | Kenapa antrean `sync_queue` harus FIFO berurutan FK (`stores → users → products → transactions`) dan pakai *Exponential Backoff* saat sinyal warung putus. |
| **7.2 Auto-Typer: Dispatch RPC `apply_stock_delta`** | 02:55 – 04:30 | Full Editor (`Scene 1`) | Kembali ke `sandbox/part7_cloud_sync_pro.dart`. Jalankan Auto-Typer **`p7_s2`** (atau `nata-p7-2`). Buka `lib/features/cloud/services/outbox_sync_worker.dart:227-265`. | Zoom 125% ke `SyncOperation.delta` dan `_gateway.applyStockDelta(...)`. | Masalah klasik 2 kasir offline (*Lost Update*): kenapa stok **tidak boleh** di-overwrite angka akhirnya, tapi dikirim sebagai **delta (`-3`, `-2`)**! |
| **7.3 Auto-Typer (SQL): Fungsi PostgreSQL Idempoten + RLS** | 04:30 – 06:15 | Full Editor (`Scene 1`) | Pindah ke tab `sandbox/part7_apply_stock_delta.sql`. Jalankan Auto-Typer **`p7_s3`** (atau `nata-p7-3`). Lalu buka `docs/supabase_migration.sql:308-425` (tunjukkan RLS `is_store_member` + fungsi `apply_stock_delta`). | Zoom 125% ke `ON CONFLICT (log_id) DO NOTHING` dan `stock_qty = stock_qty + p_stock_delta`. | Keamanan multi-tenant lewat PostgreSQL Row Level Security (`is_store_member`) & jaminan **idempotensi** agar retry jaringan tidak pernah memotong stok dua kali. |
| **7.4 Demo UI & Simulasi 2 Device Offline (TC-10)** | 06:15 – 07:45 | Split (`Scene 2`) → Full Terminal (`Scene 1`) | Tampilkan UI Paket/Backup di HP `scrcpy` & `sync_status_badge.dart` sekilas. Lalu jalankan di terminal VS Code: `flutter test test/features/cloud/cloud_sync_tc10_test.dart` (tunjukkan simulasi 2 perangkat offline jual stok bersamaan → hasil akhir Cloud 100% akurat tanpa lost update!). | Zoom 130% ke hasil test `cloud_sync_tc10_test.dart`. | Bukti nyata TC-10: HP Kasir A & HP Kasir B transaksi offline barengan, begitu online stok akhir terakumulasi presisi! |
| **7.5 Penutup Seri: Full Test Suite (`flutter test`)** | 07:45 – 08:55 | Full Terminal (`Scene 1`) | Jalankan **`flutter test`** (seluruh 16 file test dari Part 1 s.d. Part 7!) hingga seluruh test suite tampil hijau semua. | Zoom 130% ke baris akhir `All tests passed!`. Lower-third: `NATA POS — 7/7 Modul Selesai & Terverifikasi`. | Rekap perjalanan Part 1–7, ajakan eksplor repo GitHub, & salam penutup seri! |

---

## 3. Skrip Teleprompter Kata-per-Kata (Siap Baca Saat Dubbing)

### [Scene 7.0 — Intro & Arsitektur Offline-First Pro | 00:00 – 01:05]
Halo teman-teman, akhirnya kita tiba di **Part 7 — Episode Final** seri pembuatan aplikasi kasir **NATA POS**!
Dari Part 1 sampai Part 6 kemarin, kita sudah menyelesaikan aplikasi kasir yang 100 persen jalan lokal dan gratis (Plan Free) tanpa internet.
Nah, di Part 7 ini kita naik kelas ke arsitektur *distributed systems* yang sering bikin pusing developer mobile: **Sinkronisasi Cloud Offline-First Multi-Perangkat (Plan Pro) menggunakan Supabase PostgreSQL**!

`[SOROT app_constants.dart, supabase_config.dart & initial_push_service.dart]`

Sebelum masuk ke kode sync-nya, perhatikan dua praktik engineering rapi yang kita pasang:
Pertama, di `NataFeatureFlags.enableProCloud`, jalur Plan Pro Cloud kita bungkus dengan *compile-time feature flag* (`--dart-define=ENABLE_PRO_CLOUD=true`), dan kredensial Supabase dibaca lewat `--dart-define` di `SupabaseConfig` — bukan di-hardcode di kode sumber! Jadi rilis v1.0 di Play Store tetap 100 persen offline bersih, tapi kapan pun siap aktivasi Cloud, seluruh arsitekturnya sudah terpasang dan teruji.
Kedua, saat toko Plan Free melakukan upgrade ke Pro, **`InitialPushService`** akan mendorong seluruh 9 tabel lokal ke Supabase secara bertahap dalam **batch 100 baris** lengkap dengan *progress bar* agar tidak membebani memori HP.

### [Scene 7.1 — Auto-Typer: Outbox FIFO & Exponential Backoff | 01:05 – 02:55]
`[AUTO-TYPER p7_s1]`

Sekarang bayangkan toko punya 2 HP kasir yang tersambung ke Plan Pro, lalu tiba-tiba WiFi warung mati selama 2 jam. Apakah kasir berhenti jualan? **Tentu tidak!**
Di NATA POS, kita menerapkan **Transactional Outbox Pattern**: setiap kali terjadi transaksi di Plan Pro, transaksi disimpan ke SQLite lokal sekaligus dicatat antreannya di tabel `sync_queue` dalam 1 blok ACID yang sama.

Ketika sinyal kembali menyala, **`OutboxSyncWorker`** membaca tabel `sync_queue` secara **FIFO** (*First-In, First-Out*).
Perhatikan dua kunci ketangguhan yang baru kita ketik:
Pertama, **`_entityDependencyOrder()`**. Jika dalam satu milidetik yang sama tercipta data di banyak tabel, urutan pengirimannya dikunci mengikuti hierarki *Foreign Key*: `stores` → `users` → `products` → `product_units` → `transactions` → `transaction_items` → `kasbon_records` → `kasbon_payments` → `stock_price_logs`. Jadi di PostgreSQL tidak akan pernah muncul error *foreign key violation* karena item transaksi datang duluan sebelum headernya!
Kedua, **`backoffSchedule`**: kalau pengiriman gagal karena internet masih lemot, worker tidak langsung mengebom server tiap detik! Ia menerapkan **Exponential Backoff**: jeda 5 detik, gagal lagi tunggu 15 detik, gagal lagi 60 detik, lalu maksimal 5 menit — dan langsung berhenti memproses antrean belakangnya agar urutan FIFO tidak melompat.

### [Scene 7.2 — Auto-Typer: Dispatch RPC `apply_stock_delta` | 02:55 – 04:30]
`[AUTO-TYPER p7_s2]`

Nah, ini dia masalah klasik paling berbahaya pada aplikasi kasir multi-perangkat — yang dalam ilmu database disebut **Lost Update Problem**.
Coba bayangkan skenario ini: stok awal Minyak Goreng di toko adalah **10 Botol**. Tiba-tiba internet mati.
- **HP Kasir A** menjual **3 Botol** → stok lokal HP A jadi **7**.
- Di saat yang sama, **HP Kasir B** menjual **2 Botol** → stok lokal HP B jadi **8**.

Kalau aplikasi kasir pakai cara naif yaitu mengirim `UPDATE products SET stock_qty = 8` (menimpa angka akhir), maka begitu HP A dan HP B online, stok di Cloud akan tertimpa menjadi **8** — padahal terjual 3 + 2 = 5 botol, jadi stok seharusnya tinggal **5 Botol**! Penjualan Kasir A hilang begitu saja!

Solusi elegan di NATA POS bisa teman-teman lihat di **`_dispatchEntry()`**: untuk setiap mutasi stok (`SyncOperation.delta`), kita **tidak pernah** menimpa angka akhir stok di Cloud! Kita mengirim **selisihnya (`stock_delta`)** — yaitu `-3` dari Kasir A dan `-2` dari Kasir B — ke fungsi RPC atomik di Supabase bernama **`apply_stock_delta`**, lalu menyelaraskan stok lokal dengan hasil akhir stok dari Cloud!

### [Scene 7.3 — Auto-Typer (SQL): Fungsi PostgreSQL Idempoten + RLS | 04:30 – 06:15]
`[AUTO-TYPER p7_s3 DI FILE part7_apply_stock_delta.sql]`

Sekarang mari kita lihat sisi server-nya di PostgreSQL Supabase (`docs/supabase_migration.sql`)!
Fungsi **`apply_stock_delta`** ini melakukan tiga hal sekaligus dalam satu eksekusi atomik di server database:

Pertama, **Keamanan Multi-Tenant via RLS**: baris `is_store_member(p_store_id)` memverifikasi bahwa akun Supabase Auth yang login benar-benar pemilik atau anggota sah dari `store_id` tersebut. Jadi Toko A mustahil mengintip atau mengubah stok Toko B!
Kedua, **Idempotensi dengan `ON CONFLICT (log_id) DO NOTHING`**: bayangkan sinyal terputus tepat setelah server sukses memotong stok, sehingga HP mengira gagal dan mengirim ulang request yang sama. Karena setiap mutasi membawa `p_log_id` berformat UUID v4 unik, kiriman ulang akan otomatis diabaikan oleh PostgreSQL (`FOUND` bernilai `false`), sehingga stok **mustahil terpotong dua kali**!
Ketiga, jika benar-benar log baru (`IF FOUND`), barulah PostgreSQL menjalankan **`SET stock_qty = stock_qty + p_stock_delta`**. Jadi `10 + (-3) + (-2) = 5` — 100 persen bebas *lost update*!

### [Scene 7.4 — Demo UI & Simulasi 2 Device Offline (TC-10) | 06:15 – 07:45]
`[DEMO HP scrcpy + JALANKAN cloud_sync_tc10_test.dart]`

Di layar HP dan file `sync_status_badge.dart`, kita juga sudah menyiapkan indikator status sinkronisasi *real-time* di header aplikasi (hijau *Tersinkron*, kuning *Menunggu Antrean*, atau merah *Perlu Coba Lagi*) serta layar aktivasi akun Cloud.

Sekarang, tanpa perlu repot membawa 2 HP dan mematikan router WiFi sungguhan, kita bisa membuktikan skenario **TC-10 (Simulasi 2 Perangkat Offline Bersamaan)** secara deterministik dengan menjalankan:
`flutter test test/features/cloud/cloud_sync_tc10_test.dart`.

`[JEDA 2 DETIK — HASIL HIJAU]`

Lihat hasilnya! Semua skenario TC-10 **PASS** hijau: dua perangkat bertransaksi offline secara paralel, antrean FIFO dengan *exponential backoff* saat jaringan putus-nyambung, pengujian *idempotent retry* dengan `log_id` sama tidak memotong stok ganda, sampai migrasi *Initial Push* 100 baris per batch!

### [Scene 7.5 — Penutup Seri: Full Test Suite (`flutter test`) | 07:45 – 08:55]
`[JALANKAN FULL flutter test DI TERMINAL]`

Sebagai penutup seri 7 Part **NATA POS**, mari kita jalankan seluruh test suite proyek dari Part 1 sampai Part 7 sekaligus dengan satu perintah:
`flutter test`.

`[JEDA 3 DETIK — TUNGGU SEMUA TEST HIJAU]`

Luar biasa — seluruh pengujian dari 16 file test suite kita **All tests passed!** hijau semua tanpa satu pun error!

Kita sudah melewati perjalanan lengkap dari nol sampai aplikasi siap rilis:
- Part 1: Pondasi Design System Biru Solid & Drift SQLite 10 Tabel + FTS5.
- Part 2: Keamanan PIN 4 Digit Salted Hash, Lockout 30 Detik, RBAC 2 Role & Navigasi Adaptif.
- Part 3: Modul Kasir dengan Continuous Barcode Scan, Checkout ACID HPP Snapshot & Struk Bluetooth/WA.
- Part 4: Modul Barang dengan Bulk Import Excel, Retur, Audit Log BR-02 & Daftar Kulakan WA.
- Part 5: Modul Transaksi dengan Void Anti-Double & Buku Kasbon Cicilan.
- Part 6: Tab Profil Master dengan Laporan Laba/Rugi Akrual PDF/Excel & Backup JSON.
- Dan Part 7: Sinkronisasi Cloud Offline-First Supabase dengan Outbox Worker & Atomic Stock Delta.

Terima kasih banyak sudah mengikuti seri pembuatan **NATA POS** dari awal sampai akhir. Kalau ada pertanyaan, silakan tulis di kolom komentar — semoga bermanfaat dan sampai jumpa di proyek berikutnya!

---

## 4. Kartu "Paham Konsep" & Bank Q&A Siap Ditanya Dosen

### Rangkuman 4 Konsep Inti Part 7
1. **Transactional Outbox Pattern (`sync_queue`)**: Menyimpan pesan sinkronisasi di tabel lokal dalam transaksi database yang sama dengan mutasi bisnis, lalu diproses asinkron oleh worker terpisah — menjamin *at-least-once delivery* tanpa menghambat respons UI kasir.
2. **Exponential Backoff (`5s → 15s → 60s → 5m`)**: Strategi pengulangan otomatis yang melonggarkan jarak percobaan tiap kali jaringan gagal agar tidak menguras baterai HP maupun membanjiri kuota Supabase Free Plan.
3. **Lost Update vs Atomic Delta (`stock_qty = stock_qty + delta`)**: Mengirim selisih mutasi stok daripada menimpa nilai stok absolut, sehingga transaksi offline simultan dari 2+ kasir tetap menghasilkan stok akhir yang akurat.
4. **Idempotensi (`ON CONFLICT (log_id) DO NOTHING`) & RLS**: Menjamin pengiriman ulang request dengan UUID log yang sama tidak akan memproses ulang pengurangan stok, sementara *Row Level Security* PostgreSQL memastikan isolasi penuh antar toko (`store_id`).

### Bank Pertanyaan Kritis Dosen & Jawaban Siap Ucap
- **T: "Kalau 2 kasir sama-sama jual barang yang sama saat WiFi mati, bagaimana sistem Anda mencegah stoknya saling timpa saat online lagi?"**
  - **J**: "Kami tidak pernah mengirim nilai stok akhir (`SET stock_qty = 7`) ke server. Sebaliknya, setiap mutasi stok dimasukkan ke `sync_queue` dengan operasi `DELTA` berisi `stock_delta` negatif/positif dan `log_id` UUID v4 unik. Saat online, `OutboxSyncWorker` memanggil fungsi RPC PostgreSQL `apply_stock_delta` yang mengeksekusi `SET stock_qty = stock_qty + p_stock_delta` secara atomik. Sehingga stok awal 10 dikurangi 3 dari HP A dan dikurangi 2 dari HP B pasti menjadi 5."
- **T: "Apa yang terjadi jika internet putus tepat setelah server sukses menjalankan `apply_stock_delta`, lalu HP mengirim ulang request yang sama?"**
  - **J**: "Fungsi `apply_stock_delta` bersifat **idempoten**. Sebelum mengupdate stok, ia menyisipkan `p_log_id` ke `public.stock_price_logs` dengan klausa `ON CONFLICT (log_id) DO NOTHING`. Pada kiriman ulang, konflik primary key `log_id` terdeteksi sehingga variabel `FOUND` bernilai `false` dan perintah `UPDATE products` tidak dijalankan kedua kalinya."
- **T: "Bagaimana keamanan data antar toko di Supabase agar Toko A tidak bisa membaca transaksi Toko B?"**
  - **J**: "Di `docs/supabase_migration.sql`, seluruh tabel mengaktifkan PostgreSQL **Row Level Security (RLS)** dengan policy yang memanggil fungsi `public.is_store_member(store_id)` berbasis `auth.uid()` dari JWT Supabase Auth. Jadi isolasi data dijaga langsung di level engine database PostgreSQL, bukan hanya di kode Flutter."

---

## 5. Checklist Verifikasi Akhir Part 7 & Penutup Seri

- [ ] `tools/video_autotyper/sandbox/part7_cloud_sync_pro.dart` (`p7_s1`, `p7_s2`) & `part7_apply_stock_delta.sql` (`p7_s3`) selesai terekam.
- [ ] File `app_constants.dart`, `supabase_config.dart`, `initial_push_service.dart`, `outbox_sync_worker.dart`, dan `docs/supabase_migration.sql` sudah disorot jelas.
- [ ] Perintah bukti akhir hijau semua:
  ```powershell
  flutter test test/features/cloud/cloud_sync_tc10_test.dart
  flutter test
  ```
- [ ] Setelah seluruh 7 Part selesai direkam, kembalikan pengaturan VS Code normal:
  ```powershell
  .\tools\video_autotyper\toggle_record_mode.ps1 -Off
  python tools/video_autotyper/autotyper.py --reset
  ```
