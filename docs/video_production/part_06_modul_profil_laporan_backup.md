# Part 6 — Modul Profil Master: Laporan Laba/Rugi Akrual, Template Struk, Bluetooth & Backup JSON

## 1. Brief Episode & Persiapan Sebelum Rekam

- **Target Durasi**: ~9 menit (estimasi baca narasi ~1.150 kata @ 130 kata/menit)
- **Tujuan Episode**: Menjelaskan seluruh fitur kontrol pemilik toko di **Tab Profil (khusus Role Master)** — rumus **Laporan Laba/Rugi Bulanan Basis Akrual** dengan pemisahan baris **`Piutang Belum Tertagih`**, **Ekspor PDF & Excel 3 Sheet**, manajemen **Akun Kasir & Log Aktivitas**, pengaturan **Template Struk 58/80mm + Preview & Pairing Bluetooth**, **Log Error Offline**, serta **Ekspor/Impor Backup Lokal JSON 10 Tabel dengan validasi `schema_version` & PIN Master**.
- **Perintah Persiapan Sebelum Tekan Record OBS**:
  ```powershell
  .\tools\video_autotyper\toggle_record_mode.ps1 -On
  python tools/video_autotyper/autotyper.py --prepare part6
  ```
- **Tab yang Wajib Dibuka di VS Code (Urut Kiri → Kanan)**:
  1. `tools/video_autotyper/sandbox/part6_profil_laporan_backup.dart`
  2. `lib/features/profile/services/profit_loss_report_service.dart`
  3. `lib/features/profile/services/local_backup_service.dart`
  4. `lib/features/profile/presentation/profil_tab_screen.dart`
  5. `lib/features/profile/presentation/screens/profit_loss_report_screen.dart`
  6. `lib/features/profile/presentation/screens/receipt_template_screen.dart`
  7. `lib/features/profile/presentation/screens/bluetooth_pairing_screen.dart`
  8. `lib/features/profile/presentation/screens/backup_and_plan_screen.dart`
- **Persiapan HP (`scrcpy`)**: Login sebagai **Master (`1234`)** dan buka **Tab Profil** (pastikan sudah ada beberapa transaksi & kasbon di bulan berjalan agar grafik mingguan & angka Laba/Rugi tampil berisi!).

---

## 2. Storyboard & Cue Sheet (Rekam Layar Senyap)

| Scene | Durasi | Scene OBS | Aksi Visual di Layar (Eksak) | Cue Editing / Zoom | Ringkasan Narasi |
|---|---|---|---|---|---|
| **6.0 Intro & Peta Tab Profil Master** | 00:00 – 00:55 | Split (`Scene 2`) | Tampilkan Tab Profil di HP `scrcpy` (gulir pelan melihat semua menu: Profil Toko, Kelola Kasir & Log, Template Struk, Printer Bluetooth, Laporan Laba/Rugi, Backup & Plan, Log Error Offline) + buka `profil_tab_screen.dart` sekilas. | Lower-third: `PART 6 — Profil Master, Laba/Rugi & Backup JSON` | Pengantar: ruang kontrol pemilik toko yang disembunyikan total dari Kasir. |
| **6.1 Auto-Typer: Laporan Laba/Rugi Basis Akrual** | 00:55 – 02:45 | Full Editor (`Scene 1`) | Buka `sandbox/part6_profil_laporan_backup.dart`. Jalankan Auto-Typer **`p6_s1`** (atau `nata-p6-1`). Lalu buka `lib/features/profile/services/profit_loss_report_service.dart:174-275` & gulir sebentar ke fungsi ekspor PDF & Excel di bagian bawah file. | Zoom 125% ke `trx.status != TransactionStatus.completed`, `costPriceSnapshot`, dan `netProfit`. | Rumus `Laba Bersih = Omzet Kotor - Total Diskon - Total HPP (Snapshot)` + ekspor PDF & Excel 3 Sheet (Ringkasan, Transaksi, Stok/Piutang). |
| **6.2 Auto-Typer: Baris Piutang Belum Tertagih** | 02:45 – 04:15 | Full Editor (`Scene 1`) | Kembali ke `sandbox/part6_profil_laporan_backup.dart`. Jalankan Auto-Typer **`p6_s2`** (atau `nata-p6-2`). Buka `lib/features/profile/services/profit_loss_report_service.dart:296-335`. | Zoom 125% ke `KasbonStatus.belumLunas` dan `uncollectedReceivables`. | Kenapa pemisahan `Piutang Belum Tertagih` penting secara akuntansi agar pemilik warung tidak bingung bedanya untung di atas kertas vs uang kas di laci. |
| **6.3 Auto-Typer: Backup Lokal JSON & Validasi Schema** | 04:15 – 05:55 | Full Editor (`Scene 1`) | Kembali ke `sandbox/part6_profil_laporan_backup.dart`. Jalankan Auto-Typer **`p6_s3`** (atau `nata-p6-3`). Buka `lib/features/profile/services/local_backup_service.dart:74-220` (tunjukkan `validateBackupJson` + proteksi PIN Master saat restore ACID). | Zoom 125% ke `schema_version` dan 10 tabel ERD. | Solusi cadangan data 100% gratis bagi pengguna Plan Free saat ganti HP — lengkap validasi `schema_version` dan wajib konfirmasi PIN Master sebelum menimpa DB. |
| **6.4 Demo HP: Laporan, Struk, Kasir/Log & Backup** | 05:55 – 08:05 | Split (`Scene 2`) | Di HP `scrcpy`: (1) Buka **Laporan Laba/Rugi Bulanan** → tunjukkan kartu Omzet, HPP, Laba Bersih, grafik mingguan, & baris khusus **Piutang Belum Tertagih**, lalu tap tombol **Ekspor PDF / Excel**. (2) Buka **Template Struk** → ubah ukuran 58mm/80mm & tunjukkan live preview struknya! (3) Buka sekilas **Pairing Bluetooth**, **Kelola Kasir & Log Aktivitas** (tunjukkan jejak log BR-02 dari Part 4–5!), dan **Backup JSON Lokal**. | Zoom ke `scrcpy` saat menampilkan kartu Laba/Rugi, baris Piutang, dan Live Preview Template Struk. | Demo menyeluruh ruang kendali pemilik warung di HP Android! |
| **6.5 Bukti Unit Test & Outro** | 08:05 – 08:55 | Full Terminal (`Scene 1`) | Jalankan `flutter test test/features/profile/profile_master_features_test.dart` hingga hijau semua. | Zoom 130% ke `All tests passed!`. Lower-third: `Next: Part 7 — Plan Pro Cloud & Outbox Sync Supabase`. | Verifikasi otomatis Laba/Rugi, PDF/Excel, Backup/Restore JSON, & manajemen Kasir + teaser Episode Final Part 7! |

---

## 3. Skrip Teleprompter Kata-per-Kata (Siap Baca Saat Dubbing)

### [Scene 6.0 — Intro & Peta Tab Profil Master | 00:00 – 00:55]
Halo teman-teman, selamat datang di **Part 6** seri pembuatan **NATA POS**!
Sekarang kita masuk ke tab keempat yang paling eksklusif — yaitu **Tab Profil**, yang seperti kita kunci di Part 2 hanya boleh dilihat oleh **Role Master (Pemilik Toko)**.

Di sini berkumpul seluruh fitur strategis pemilik warung: mulai dari **Laporan Laba/Rugi Bulanan** beserta ekspor PDF dan Excel, **Kelola Akun Kasir & Log Aktivitas**, pengaturan **Template Struk 58 atau 80 milimeter**, **Pairing Printer Thermal Bluetooth**, **Log Error Offline**, sampai fitur penyelamat pengguna Plan Free: **Ekspor dan Impor Backup Lokal JSON**.
Yuk kita bedah dan tulis tiga logika paling krusial di modul ini!

### [Scene 6.1 — Auto-Typer: Laporan Laba/Rugi Basis Akrual | 00:55 – 02:45]
`[AUTO-TYPER p6_s1]`

Pertama, kita bangun mesin perhitungan keuangan di **`ProfitLossReportService`** (`lib/features/profile/services/profit_loss_report_service.dart`).
Perhatikan empat aturan akuntansi yang kita jaga ketat di sini:
1. Di baris pertama, **`RbacGuard.assertMasterAccess()`** memastikan Kasir tidak bisa memanggil layanan laporan ini lewat jalur mana pun.
2. Kita hanya menghitung transaksi yang berstatus **`COMPLETED`** — seluruh transaksi `VOID` langsung dilewati (`continue`) supaya tidak menggelembungkan omzet palsu.
3. Untuk menghitung **Total HPP (modal)**, kita mengalikan `item.qty` dengan **`item.costPriceSnapshot`**, bukan harga beli terkini di tabel `products`. Inilah hasil nyata dari keputusan HPP Snapshot yang kita bangun di Part 3 — laporan bulan lalu tetap akurat 100 persen walau harga kulakan bulan ini naik!
4. Rumus akhirnya bersih dan presisi integer: **`Laba Bersih = Omzet Kotor - Total Diskon - Total HPP`**.

`[SOROT profit_loss_report_service.dart — BAGIAN EKSPOR PDF & EXCEL]`

Di bagian bawah file `profit_loss_report_service.dart`, angka-angka ini juga kita kelompokkan menjadi 4 bucket mingguan (Minggu 1 sampai 4) untuk grafik tren, serta bisa langsung diekspor menjadi **Dokumen PDF** rapi menggunakan package `pdf` maupun **File Excel (`.xlsx`) 3 Sheet** (Ringkasan Laba/Rugi, Rincian Transaksi, dan Daftar Stok & Piutang) menggunakan package `excel`!

### [Scene 6.2 — Auto-Typer: Baris Piutang Belum Tertagih | 02:45 – 04:15]
`[AUTO-TYPER p6_s2]`

Nah, ada satu detail bisnis warung yang sering bikin pemilik toko bingung saat melihat laporan akrual:
*"Lho, di laporan tertulis Laba Bersih saya bulan ini Rp3 juta, tapi kenapa uang tunai di laci cuma ada Rp2,4 juta?"*
Jawabannya: **karena sebagian transaksi dibayar pakai Kasbon dan belum dilunasi pelanggan!**

Dalam akuntansi berbasis akrual (*accrual basis*), penjualan Kasbon tetap diakui sebagai omzet ketika barang diserahkan. Agar pemilik toko tidak salah sangka antara "untung di catatan" dan "uang kas yang sudah di tangan", kita wajib menambahkan baris terpisah bernama **`Piutang Belum Tertagih`**.
Caranya jelas seperti yang baru kita ketik: kita query tabel `kasbon_records` dengan filter `status = 'BELUM_LUNAS'`, lalu menjumlahkan seluruh `totalDebt - paidDebt`. Jadi dalam satu pandangan, pemilik langsung tahu berapa laba bersihnya **dan** berapa uang yang masih nyangkut di pelanggan!

### [Scene 6.3 — Auto-Typer: Backup Lokal JSON & Validasi Schema | 04:15 – 05:55]
`[AUTO-TYPER p6_s3]`

Sekarang pikirkan skenario pengguna **Plan Free** yang 100 persen offline tanpa server Cloud. Bagaimana kalau suatu hari HP kasirnya rusak atau mau pindah ke HP baru?
Solusinya adalah **`LocalBackupService`** di `lib/features/profile/services/local_backup_service.dart`!

Di method `exportBackupJson()`, seluruh isi 10 tabel ERD toko diserialisasi ke satu file JSON terstruktur lengkap dengan stempel `exported_at` dan **`schema_version`** database Drift saat ini, lalu bisa langsung dibagikan/disimpan ke Google Drive pribadi atau WhatsApp lewat `share_plus`.

`[SOROT local_backup_service.dart:145-220]`

Yang tak kalah penting adalah proses **Restore / Impor**-nya: sebelum menimpa database lokal dalam 1 blok transaksi ACID, `LocalBackupService` menjalankan validasi keras pada `validateBackupJson()` — mengecek kecocokan `schema_version`, memastikan tabel `stores` dan akun `MASTER` utuh tidak korup, serta mewajibkan **konfirmasi PIN Master 4 digit** agar tidak ada yang bisa sembarangan menimpa data toko!

### [Scene 6.4 — Demo HP: Laporan, Struk, Kasir/Log & Backup | 05:55 – 08:05]
`[DEMO HP scrcpy]`

Yuk kita tur langsung ke **Tab Profil Master** di HP!
Pertama, saya buka menu **Laporan Laba/Rugi Bulanan**. Teman-teman bisa lihat tampilannya super bersih: ada pemilih bulan, kartu ringkasan Omzet Kotor, Diskon, Total HPP, **Laba Bersih** besar dengan angka tabular, grafik batang per minggu, dan persis di bawahnya ada kartu terpisah berwarna kontras untuk **Piutang Belum Tertagih**! Kalau kita tap tombol Ekspor di atas, kita bisa langsung membuat dan membagikan file **PDF** atau **Excel 3 Sheet**.

Kedua, saya buka **Template Struk**. Pemilik bisa mengganti nama header, catatan kaki ucapan terima kasih, memilih ukuran kertas **58mm atau 80mm**, dan langsung melihat **live preview struk** persis seperti hasil cetaknya! Untuk **Pairing Printer Bluetooth**, di menu sebelahnya tersedia pemindaian perangkat Bluetooth ter-pair, simpan MAC address otomatis, dan tombol **Test Print**.

Ketiga, saya buka sekilas **Kelola Kasir & Log Aktivitas** — di sinilah pemilik bisa menambah, menonaktifkan, atau menghapus akun Kasir, sekaligus memantau seluruh jejak audit stok dan harga `BR-02` yang terjadi di Part 3, 4, dan 5 tadi!
Terakhir, di menu **Backup & Paket**, pemilik bisa langsung menekan **Ekspor Backup JSON** dalam satu tap untuk mengamankan data Plan Free.

### [Scene 6.5 — Bukti Unit Test & Outro | 08:05 – 08:55]
`[JALANKAN FLUTTER TEST DI TERMINAL]`

Mari kita jalankan verifikasi otomatis Modul Profil Master:
`flutter test test/features/profile/profile_master_features_test.dart`.
Di suite ini kita menguji akurasi rumus Laba/Rugi akrual (mengabaikan VOID, memakai HPP Snapshot, menghitung Piutang Belum Tertagih), pembuatan byte dokumen PDF & Excel 3 Sheet yang valid, validasi ekspor-impor Backup JSON beserta penolakan file rusak/PIN salah, dan pengelolaan akun Kasir.

`[JEDA 1 DETIK — HASIL HIJAU]`

Semua test hijau sempurna!
Tinggal satu episode pamungkas lagi: di **Part 7 (Episode Final)**, kita akan membedah arsitektur tingkat lanjut **Plan Pro Cloud dengan Supabase** — bagaimana **Outbox Sync Worker** mengantrekan data secara FIFO dengan *Exponential Backoff*, bagaimana fungsi PostgreSQL **`apply_stock_delta`** mencegah bentrok stok saat 2 HP kasir transaksi offline bersamaan, dan kita akan menjalankan **seluruh 16 test suite NATA POS** dari awal sampai akhir! Sampai jumpa di Part 7!

---

## 4. Kartu "Paham Konsep" & Bank Q&A Siap Ditanya Dosen

### Rangkuman 4 Konsep Inti Part 6
1. **Basis Akrual (*Accrual Basis*) + Piutang Terpisah**: Omzet dan laba dicatat saat transaksi penjualan terjadi (`COMPLETED`), termasuk penjualan Kasbon, namun sisa kasbon yang belum dibayar ditampilkan eksplisit pada baris terpisah `Piutang Belum Tertagih` agar laporan tetap jujur dan mudah dipahami pemilik UMKM.
2. **Ekspor Client-Side PDF & Excel**: Dokumen laporan PDF dan `.xlsx` 3 Sheet dibangun 100% di dalam HP menggunakan library Dart (`pdf` & `excel`) tanpa butuh server backend — berjalan seketika meski HP tidak punya paket data internet.
3. **Schema-Versioned JSON Backup**: Menyertakan nomor `schema_version` Drift di dalam payload JSON agar proses restore aman di masa depan dan menolak file korup/tidak kompatibel sebelum menghapus data lokal.
4. **Offline Error Logging (`AppErrorLogger`)**: Mencatat error tak terduga ke penyimpanan lokal yang dapat diperiksa di layar `ErrorLogScreen`, memudahkan troubleshooting di lapangan meski warung tidak terhubung internet.

### Bank Pertanyaan Kritis Dosen & Jawaban Siap Ucap
- **T: "Apa bedanya basis akrual dan basis kas pada Laporan Laba/Rugi di aplikasi Anda?"**
  - **J**: "Pada basis akrual yang kami terapkan, begitu barang keluar dalam transaksi `COMPLETED` (termasuk Kasbon), omzet dan HPP-nya langsung dihitung pada bulan tersebut sehingga margin keuntungan barang akurat. Namun karena uang dari transaksi Kasbon belum tentu sudah masuk ke laci, kami menampilkan baris terpisah `Piutang Belum Tertagih = SUM(total_debt - paid_debt)` dari kasbon `BELUM_LUNAS` agar pemilik langsung melihat selisih antara laba catatan dan kas riil."
- **T: "Jika saat Restore Backup JSON tiba-tiba gagal di tengah jalan karena file tidak lengkap, apakah data toko sebelumnya ikut hilang?"**
  - **J**: "Tidak, karena ada dua pengaman di `LocalBackupService`: pertama, file JSON divalidasi penuh lebih dulu oleh `validateBackupJson()` (cek struktur 10 tabel, `schema_version`, dan keberadaan akun Master) sebelum menyentuh database; kedua, proses penulisan ulang seluruh tabel dibungkus dalam satu blok ACID `db.transaction()` sehingga bila gagal di tengah jalan, seluruh database otomatis di-rollback ke kondisi semula."
- **T: "Kenapa di fitur Backup JSON tetap perlu konfirmasi PIN Master padahal menu Tab Profil sudah khusus Master?"**
  - **J**: "Karena Restore Backup bersifat destruktif — menimpa seluruh data lokal. Meminta ulang PIN Master 4 digit bertindak sebagai konfirmasi niat (*re-authentication*) untuk mencegah insiden tertekan tidak sengaja saat HP sedang terbuka di meja kasir."

---

## 5. Checklist Verifikasi Akhir Part 6

- [ ] `tools/video_autotyper/sandbox/part6_profil_laporan_backup.dart` selesai terekam (`p6_s1`, `p6_s2`, `p6_s3`).
- [ ] Demo HP (`scrcpy`): Laporan Laba/Rugi + Piutang Belum Tertagih + Export PDF/Excel, Live Preview Template Struk 58/80mm, Kelola Kasir & Log Aktivitas, Backup JSON.
- [ ] Perintah bukti akhir hijau:
  ```powershell
  flutter test test/features/profile/profile_master_features_test.dart
  ```
