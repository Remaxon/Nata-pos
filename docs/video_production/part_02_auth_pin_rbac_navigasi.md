# Part 2 — First-Time Setup, Login PIN 4 Digit (Salted Hash + Lockout), RBAC & Navigasi Adaptif

## 1. Brief Episode & Persiapan Sebelum Rekam

- **Target Durasi**: ~8 menit (estimasi baca narasi ~1.050 kata @ 130 kata/menit)
- **Tujuan Episode**: Menjelaskan alur onboarding pertama kali (*Plan Free* vs *Plan Pro*), keamanan penyimpanan PIN 4 digit dengan **Salted SHA-256 + Constant-Time Compare**, mekanisme **Lockout 30 detik setelah 5x salah PIN**, proteksi **RBAC 2 Role (Master vs Kasir)** di level UI sekaligus repository, serta **Shell Navigasi Adaptif** (`BottomNavigationBar` untuk HP & `NavigationRail` untuk Tablet).
- **Perintah Persiapan Sebelum Tekan Record OBS**:
  ```powershell
  .\tools\video_autotyper\toggle_record_mode.ps1 -On
  python tools/video_autotyper/autotyper.py --prepare part2
  ```
- **Tab yang Wajib Dibuka di VS Code (Urut Kiri → Kanan)**:
  1. `tools/video_autotyper/sandbox/part2_auth_pin_rbac.dart`
  2. `lib/core/utils/pin_hasher.dart`
  3. `lib/features/auth/data/auth_repository.dart`
  4. `lib/features/auth/domain/rbac_guard.dart`
  5. `lib/features/navigation/presentation/adaptive_shell_screen.dart`
  6. `lib/features/auth/presentation/package_selection_screen.dart`
  7. `lib/features/auth/presentation/pin_login_screen.dart`
- **Persiapan HP (`scrcpy`)**: Aplikasi NATA POS terbuka di layar **Login PIN** (siapkan demo salah PIN 5x pada akun Kasir/Master, lalu login Master PIN `1234` dan Ganti Shift ke Kasir PIN `0000`).

---

## 2. Storyboard & Cue Sheet (Rekam Layar Senyap)

| Scene | Durasi | Scene OBS | Aksi Visual di Layar (Eksak) | Cue Editing / Zoom | Ringkasan Narasi |
|---|---|---|---|---|---|
| **2.0 Intro & Alur Onboarding** | 00:00 – 00:55 | Split (`Scene 2`) | Buka `lib/features/auth/presentation/package_selection_screen.dart` sekilas lalu tampilkan layar Login PIN di HP `scrcpy`. | Lower-third: `PART 2 — Auth PIN, Lockout & RBAC 2 Role` | Pengantar: warung butuh login cepat (PIN 4 digit) tapi tetap aman dari kasir iseng atau salah pencet. |
| **2.1 Auto-Typer: PinHasher (Salted SHA-256)** | 00:55 – 02:35 | Full Editor (`Scene 1`) | Buka `sandbox/part2_auth_pin_rbac.dart`. Jalankan Auto-Typer **`p2_s1`** (atau `nata-p2-1`). Lalu buka `lib/core/utils/pin_hasher.dart:7-32`. | Zoom 125% ke `Random.secure()`, `'$salt:$pin'`, dan loop XOR `diff |= ...`. | Kenapa PIN tidak boleh disimpan plaintext, fungsi salt acak 16-byte per user, dan perbandingan *constant-time*. |
| **2.2 Auto-Typer: Lockout 30 Detik (5x Salah)** | 02:35 – 04:20 | Full Editor (`Scene 1`) | Kembali ke `sandbox/part2_auth_pin_rbac.dart`. Jalankan Auto-Typer **`p2_s2`** (atau `nata-p2-2`). Lanjut buka `lib/features/auth/data/auth_repository.dart:168-248` (First-Time Setup + Pertanyaan Pemulihan Offline) & `:310-395` (`loginWithPin`). | Zoom 125% ke `lockedUntil` dan `maxFailedPinAttempts`. | Proteksi anti-bruteforce untuk PIN 4 digit: setelah 5 kali salah berturut-turut, input dikunci 30 detik berbasis waktu UTC + reset lupa PIN offline. |
| **2.3 Auto-Typer: RbacGuard & Navigasi Adaptif** | 04:20 – 06:00 | Full Editor (`Scene 1`) | Kembali ke `sandbox/part2_auth_pin_rbac.dart`. Jalankan Auto-Typer **`p2_s3`** (atau `nata-p2-3`). Buka `lib/features/navigation/presentation/adaptive_shell_screen.dart:34-133`. | Zoom 125% ke `allowedTabsForRole`, `assertMasterAccess`, dan `constraints.maxWidth >= NataConstants.tabletBreakpoint`. | Proteksi ganda RBAC (UI + Repository) & shell adaptif: < 600dp `BottomNavigationBar`, >= 600dp `NavigationRail`. |
| **2.4 Demo HP: Lockout, Master vs Kasir** | 06:00 – 07:20 | Split (`Scene 2`) | Di HP `scrcpy`: (1) Masukkan PIN salah 5x berturut-turut → tunjukkan pesan terkunci 30 detik. (2) Login sebagai Master (`1234`) → tunjukkan **4 Tab** bawah (Kasir, Barang, Transaksi, Profil). (3) Tap tombol **Ganti Shift** → login Kasir (`0000`) → tunjukkan **3 Tab** (Tab Profil hilang total!). | Zoom ke bottom nav bar saat berpindah Master (4 tab) → Kasir (3 tab). | Pembuktian langsung lockout 30 detik & pembedaan hak akses Master vs Kasir tanpa perlu keluar aplikasi. |
| **2.5 Bukti Unit Test & Outro** | 07:20 – 08:05 | Full Terminal (`Scene 1`) | Jalankan `flutter test test/features/auth/auth_rbac_lockout_test.dart` di terminal VS Code hingga hijau semua. | Zoom 130% ke output `All tests passed!`. Lower-third: `Next: Part 3 — Modul Kasir & Continuous Scan`. | Verifikasi TC-01 (RBAC & lockout PIN) + teaser Part 3. |

---

## 3. Skrip Teleprompter Kata-per-Kata (Siap Baca Saat Dubbing)

### [Scene 2.0 — Intro & Alur Onboarding | 00:00 – 00:55]
Halo teman-teman, kembali lagi di seri pembuatan **NATA POS**!
Di Part 1 kemarin, pondasi tema Biru Solid dan database Drift SQLite dengan FTS5 sudah selesai kita bangun.
Nah, di **Part 2** ini kita akan membangun gerbang masuk dan sistem keamanan aplikasinya: yaitu **First-Time Setup**, **Login PIN 4 digit dengan Salted Hash**, **Lockout otomatis 30 detik**, **pembatasan 2 Role (Master dan Kasir)**, serta **Navigasi Adaptif** yang otomatis menyesuaikan layar HP maupun Tablet.

`[JEDA 1 DETIK]`

Kenapa kasir warung pakai PIN 4 digit, bukan email dan password panjang? Karena dalam sehari, shift kasir bisa berganti beberapa kali saat toko ramai. PIN 4 digit bikin proses masuk super cepat dalam 2 detik, tapi tetap harus kita amankan dengan serius di balik layar. Yuk langsung kita lihat kode intinya!

### [Scene 2.1 — Auto-Typer: PinHasher (Salted SHA-256) | 00:55 – 02:35]
`[AUTO-TYPER p2_s1]`

Kesalahan paling fatal yang sering terjadi di aplikasi pemula adalah menyimpan PIN langsung sebagai teks polos — misalnya `"1234"` disimpan mentah di kolom SQLite. Kalau file database-nya dicadangkan atau diintip, semua PIN pemilik dan kasir langsung ketahuan!

Di NATA POS, kita membuat kelas utilitas `PinHasher` di `lib/core/utils/pin_hasher.dart`.
Ada tiga teknik keamanan yang kita terapkan di sini:
Pertama, **`generateSalt()`** memakai `Random.secure()` untuk menghasilkan 16-byte angka acak unik bagi setiap akun. Jadi meskipun Master dan Kasir kebetulan memakai PIN yang sama, hasil hash di database keduanya akan berbeda total!
Kedua, **`hashPin()`** menggabungkan `salt` dan `pin` lalu meng-hash-nya dengan **SHA-256** dari package `crypto`.
Ketiga, perhatikan fungsi **`verifyPin()`**. Kita tidak membandingkan string pakai `actual == expectedHash` biasa, melainkan membandingkan setiap karakter dengan operasi bitwise XOR dalam loop penuh. Ini disebut **constant-time comparison** — tujuannya agar waktu verifikasi selalu sama sehingga kebal terhadap *timing attack*.

### [Scene 2.2 — Auto-Typer: Lockout 30 Detik (5x Salah) | 02:35 – 04:20]
`[AUTO-TYPER p2_s2]`

Karena PIN hanya terdiri dari 4 digit angka — yang kombinasinya cuma 10.000 kemungkinan — kita wajib memasang rem anti-tebak (*anti-bruteforce*).
Di `AuthRepository.loginWithPin`, setiap kali pengguna memasukkan PIN, sistem pertama-tama mengecek apakah kolom `lockedUntil` masih berada di masa depan dibandingkan jam UTC saat ini. Kalau masih terkunci, login langsung ditolak dan aplikasi menampilkan sisa detik hitung mundurnya.

Kalau PIN benar, `failedAttempts` langsung di-reset ke 0 dan waktu `lastLoginAt` dicatat.
Sebaliknya, kalau PIN salah, `failedAttempts` bertambah 1. Begitu salah **5 kali berturut-turut**, sistem otomatis menulis `lockedUntil = sekarang + 30 detik` ke SQLite! Dan karena status kunci ini disimpan di database lokal, meng-close paksa aplikasi lalu membukanya lagi **tidak bisa mengakali** timer lockout-nya.

`[SOROT auth_repository.dart:168-248]`

Tambahan penting lainnya di `AuthRepository`: saat **First-Time Setup** (`setupNewStore`), pemilik toko tidak hanya mengisi nama toko dan PIN Master, tapi juga **pertanyaan pemulihan lokal** yang jawabannya ikut di-hash dengan salt. Jadi untuk pengguna Plan Free yang 100 persen offline tanpa email, kalau suatu hari lupa PIN Master, mereka tetap bisa reset PIN secara mandiri tanpa terkunci selamanya!

### [Scene 2.3 — Auto-Typer: RbacGuard & Navigasi Adaptif | 04:20 – 06:00]
`[AUTO-TYPER p2_s3]`

Sekarang kita masuk ke aturan bisnis **RBAC 2 Role** (*Role-Based Access Control*): **Master (Pemilik)** dan **Kasir (Karyawan)**.
Banyak aplikasi hanya menyembunyikan tombol di UI, padahal itu belum cukup aman secara arsitektur. Di NATA POS, kita membuat satu kelas penjaga tunggal bernama `RbacGuard` di `lib/features/auth/domain/rbac_guard.dart`.

`RbacGuard` bekerja di **dua lapis sekaligus**:
Di **lapisan UI**, method `allowedTabsForRole()` mengembalikan 4 tab untuk `MASTER` (`Kasir`, `Barang`, `Transaksi`, `Profil`), sedangkan untuk `KASIR` hanya mengembalikan 3 tab — Tab `Profil` disembunyikan total!
Di **lapisan Repository & Service**, method `assertMasterAccess()` kita panggil di awal setiap fungsi sensitif seperti Void Transaksi, Laporan Laba/Rugi, Kelola Kasir, dan Backup JSON. Jika sewaktu-waktu ada celah yang memanggil fungsi itu menggunakan role `KASIR`, sistem langsung melempar `UnauthorizedRoleException`.

`[SOROT adaptive_shell_screen.dart:34-133]`

Nah, hasil daftar tab dari `RbacGuard` ini kemudian dipakai oleh `AdaptiveShellScreen`. Perhatikan `LayoutBuilder` di baris 68: jika lebar layar kurang dari 600dp (HP Portrait), Flutter otomatis merender `BottomNavigationBar` di bawah. Tapi jika dibuka di Tablet atau layar lebar >= 600dp, shell-nya otomatis berubah menjadi `NavigationRail` di sebelah kiri! Satu kode sumber, langsung responsif untuk HP maupun Tablet kasir.

### [Scene 2.4 — Demo HP: Lockout, Master vs Kasir | 06:00 – 07:20]
`[DEMO HP scrcpy]`

Yuk kita buktikan langsung di HP Android!
Pertama, di layar Login PIN, coba saya sengaja memasukkan PIN yang salah sebanyak 5 kali berturut-turut: satu... dua... tiga... empat... lima. Nah! Langsung muncul peringatan merah bahwa input dikunci selama 30 detik dan tombol keypad tidak bisa ditembus.

`[JEDA 1 DETIK]`

Sekarang saya pilih akun **Master** (`Ayuk`) dan masukkan PIN benar `1234`. Perhatikan navigasi di bagian bawah layar: muncul lengkap **4 Tab** — Kasir, Barang, Transaksi, dan Profil.
Sekarang bayangkan shift jaga mau berganti ke karyawan. Di pojok kanan atas layar Kasir, kita tinggal tap **Ganti Shift**, lalu masuk sebagai akun **Kasir** dengan PIN `0000`.
Lihat perbedaannya! Sekarang di bawah hanya muncul **3 Tab**: Kasir, Barang, dan Transaksi. Tab **Profil** hilang total sehingga kasir tidak bisa mengintip laporan laba rugi, tidak bisa menghapus akun, dan nanti di Part 5 juga tidak bisa membatalkan (Void) transaksi!

### [Scene 2.5 — Bukti Unit Test & Outro | 07:20 – 08:05]
`[JALANKAN FLUTTER TEST DI TERMINAL]`

Seperti biasa, kita tutup dengan verifikasi otomatis memakai `flutter test test/features/auth/auth_rbac_lockout_test.dart`.
Di file test ini kita menguji hashing PIN salted, pengujian lockout tepat di percobaan ke-5 dan pembukaan kunci setelah 30 detik berlalu, reset PIN lewat pertanyaan pemulihan, hingga pemblokiran RBAC di level repository.

`[JEDA 1 DETIK — HASIL HIJAU]`

Semua test hijau sempurna!
Di **Part 3** berikutnya, kita akan masuk ke layar paling seru sekaligus jantung operasional warung: **Modul Kasir** — lengkap dengan pencarian FTS5, pilih multi-satuan, **Continuous Barcode Scan** pakai kamera HP, transaksi **ACID Checkout**, sampai **cetak struk Bluetooth dan kirim nota ke WhatsApp**. Sampai ketemu di Part 3!

---

## 4. Kartu "Paham Konsep" & Bank Q&A Siap Ditanya Dosen

### Rangkuman 4 Konsep Inti Part 2
1. **Salted Hash (SHA-256 + Random Salt)**: Menambahkan string acak unik (`salt`) ke PIN sebelum di-hash. Melindungi dari *rainbow table attack* dan memastikan dua user dengan PIN sama tetap punya hash berbeda.
2. **Constant-Time Verification**: Teknik membandingkan dua hash dengan durasi konstan (memeriksa seluruh karakter lewat bitwise XOR, bukan berhenti di karakter pertama yang beda) untuk mencegah serangan analisis waktu (*timing attack*).
3. **Defense-in-Depth RBAC**: Validasi otorisasi dipasang ganda — di UI (menyembunyikan tab/tombol) sekaligus di lapisan bisnis/repository (`RbacGuard.assertMasterAccess`) agar aturan hak akses tidak bisa dilewati.
4. **Adaptive Shell (`LayoutBuilder` 600dp)**: Pola responsif Material Design di Flutter yang otomatis mengganti `BottomNavigationBar` (HP) menjadi `NavigationRail` (Tablet/Desktop) menggunakan satu codebase.

### Bank Pertanyaan Kritis Dosen & Jawaban Siap Ucap
- **T: "Kenapa lockout 30 detik disimpan di kolom database `locked_until`, bukan pakai variabel `Timer` di memory Flutter saja?"**
  - **J**: "Kalau pakai variabel di RAM/state Flutter saja, pelaku tinggal menutup paksa (*force close*) aplikasi lalu membukanya kembali untuk mereset hitungan percobaan salah. Dengan menyimpannya di kolom `users.locked_until` (format ISO-8601 UTC) di SQLite, status kunci tetap bertahan meskipun aplikasi ditutup atau HP direstart."
- **T: "Kalau pemilik toko Plan Free lupa PIN Master, kan tidak ada server email — bagaimana cara bukanya?"**
  - **J**: "Pada saat First-Time Setup di `AuthRepository.setupNewStore()`, pemilik wajib membuat Pertanyaan Pemulihan Lokal. Jawabannya juga di-hash dengan salt menggunakan `PinHasher` dan disimpan di `local_settings`, sehingga reset PIN Master tetap bisa dilakukan secara offline dengan aman."
- **T: "Apa bukti bahwa Kasir tidak bisa mengakses Laporan Laba/Rugi atau Void Transaksi?"**
  - **J**: "Di lapisan UI, `AdaptiveShellScreen` merender tab berdasarkan `RbacGuard.allowedTabsForRole('KASIR')` yang hanya berisi 3 tab (tanpa Profil), ditambah proteksi ganda di `_buildTabContent`. Di lapisan bisnis, `ProfitLossReportService` dan `TransactionRepository.voidTransaction` langsung memanggil `RbacGuard.assertMasterAccess()` yang melempar `UnauthorizedRoleException` jika dipanggil oleh Kasir — dan semua ini sudah teruji otomatis di `auth_rbac_lockout_test.dart`."

---

## 5. Checklist Verifikasi Akhir Part 2

- [ ] `tools/video_autotyper/sandbox/part2_auth_pin_rbac.dart` selesai terekam (`p2_s1`, `p2_s2`, `p2_s3`).
- [ ] Demo HP (`scrcpy`): salah PIN 5x (lockout 30 detik), login Master (`1234` → 4 tab), Ganti Shift ke Kasir (`0000` → 3 tab).
- [ ] Perintah bukti akhir hijau:
  ```powershell
  flutter test test/features/auth/auth_rbac_lockout_test.dart
  ```
