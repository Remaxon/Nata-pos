# Panduan Produksi Video Seri Pembuatan NATA POS (7 Part Hybrid)

Panduan ini dirancang khusus agar Anda bisa menghasilkan **7 episode video tutorial + dokumentasi tugas kuliah** (durasi **7–10 menit/Part**) yang terlihat profesional seperti kreator YouTube coding — **tanpa perlu menghafal satu baris kode pun** dan **tanpa risiko merusak proyek Flutter `lib/`**.

---

## 1. Peta Seri 7 Part & File Panduan

| Part | Judul Episode | Durasi Target | Dokumen Storyboard & Skrip |
|---|---|---|---|
| **Part 1** | Pondasi Proyek, Design System Biru Solid & Drift SQLite (10 Tabel + FTS5) | ~9 menit | `part_01_pondasi_drift_fts5.md` |
| **Part 2** | First-Time Setup, Login PIN 4 Digit (Salted Hash + Lockout), RBAC & Navigasi Adaptif | ~8 menit | `part_02_auth_pin_rbac_navigasi.md` |
| **Part 3** | Modul Kasir: FTS5, Multi-Satuan, Continuous Barcode Scan, Checkout ACID & Struk | ~10 menit | `part_03_modul_kasir_checkout_struk.md` |
| **Part 4** | Modul Barang: Stok, Bulk Import Excel, Retur, Daftar Kulakan & Audit Log | ~8 menit | `part_04_modul_barang_kulakan_audit.md` |
| **Part 5** | Modul Transaksi: Riwayat Read-Only/Master, Void Anti-Double & Buku Kasbon | ~8 menit | `part_05_modul_transaksi_void_kasbon.md` |
| **Part 6** | Modul Profil Master: Laporan Laba/Rugi Akrual, Template Struk, Bluetooth & Backup JSON | ~9 menit | `part_06_modul_profil_laporan_backup.md` |
| **Part 7** | Plan Pro Cloud: Supabase Auth, Outbox Sync Worker, Atomic Stock Delta & Pengujian Penuh | ~9 menit | `part_07_plan_pro_supabase_sync.md` |

---

## 2. Alur Produksi 4 Langkah "Anti-Grogi" (Rahasia YouTuber Coding)

Jangan pernah mencoba **ngetik + bicara + pegang HP** secara bersamaan! Gunakan alur terpisah berikut:

```text
[1. Persiapan 2 Menit]  --->  [2. Rekam Layar SENYAP]  --->  [3. Rekam Suara TERPISAH]  --->  [4. Edit Cepat]
 - Record Mode ON              - Tidak perlu bicara           - Buka Skrip Teleprompter        - Gabung video + audio
 - Prepare Sandbox             - Jalankan Auto-Typer          - Baca santai kata-per-kata      - Potong jeda kosong
 - Mirror HP (scrcpy)          - Buka/sorot file asli         - Salah ucap? Diam 2 dtk         - Zoom 125% ke kode
 - Buka tab sesuai Brief       - Demo HP & flutter test         lalu ulangi 1 kalimat          - Export 1080p MP4
```

### Kenapa Rekam Layar & Suara Terpisah Jauh Lebih Ringan?
1. Saat **rekam layar**, pikiran Anda 100% tenang hanya mengikuti tabel **Storyboard / Cue Sheet** (klik file, tekan Enter di Auto-Typer, tap demo HP).
2. Saat **rekam suara**, Anda hanya membaca **Skrip Teleprompter** (boleh dibuka di layar HP atau jendela sebelah) tanpa takut lupa klik editor atau salah tombol.
3. Di tahap **editing (CapCut / DaVinci Resolve / Clipchamp)**, Anda tinggal mempercepat sedikit (`1.2x–1.5x`) atau memperpanjang jeda klip ketikan agar pas dengan tempo bacaan suara Anda.

---

## 3. Setup Alat Rekam Gratis (OBS Studio + `scrcpy`)

### A. Pengaturan OBS Studio (Sekali Setup)
1. **Settings → Video**:
   - Base & Output Resolution: **`1920x1080`**
   - Common FPS Values: **`30`** (cukup mulus untuk teks kode & hemat ukuran file).
2. **Settings → Output → Recording**:
   - Recording Format: **`Matroska Video (.mkv)`** *(aman jika laptop tiba-tiba mati; setelah selesai tinggal klik `File → Remux Recordings` ke `.mp4` dalam 2 detik)*.
   - Encoder: `NVENC H.264` (laptop GPU NVIDIA seperti Lenovo LOQ) atau `x264`, Rate Control `CQP` = `20`.
3. **Audio Mic (Untuk Tahap Dubbing)**:
   - Klik ikon gerigi pada *Mic/Aux* → **Filters** → tambahkan:
     1. **Noise Suppression** (`RNNoise` — menghilangkan suara kipas laptop).
     2. **Compressor** (default — membuat volume suara stabil).
4. **Buat 2 Scene di OBS**:
   - **`Scene 1 — Full Editor`**: Window Capture **VS Code / Antigravity IDE** penuh (`1920x1080`). Gunakan untuk adegan Auto-Typer, Bedah Kode, dan `flutter test`.
   - **`Scene 2 — Split Editor + HP`**: VS Code di sisi kiri (~70% layar) + Window Capture **`scrcpy`** di sisi kanan (~30% layar). Gunakan untuk adegan Demo Aplikasi.
   - *(Opsional)* Pasang Hotkey OBS: `F9` = Start/Stop Recording, `F10` = pindah ke Scene 1, `F11` = pindah ke Scene 2.

### B. Setup Mirror HP Android (`scrcpy`)
1. Aktifkan **USB Debugging** di HP Android (*Developer Options*) lalu sambungkan kabel USB ke laptop.
2. Jalankan perintah berikut di PowerShell agar jendela HP tampil bersih tanpa border tebal:
   ```powershell
   scrcpy --window-title "NATA POS Demo" --max-size 1080 --stay-awake --always-on-top
   ```
3. Pastikan aplikasi **NATA POS** sudah ter-install di HP (atau jalankan `flutter run --release` sekali sebelum mulai merekam agar transisinya super mulus tanpa banner `DEBUG`).
4. **Kredensial Demo Bawaan (`Toko Ayuk` — `toko_ayuk_seeder.dart`)**:
   - **Master**: `Ayuk (Pemilik)` — PIN **`1234`**
   - **Kasir**: PIN **`0000`**
   - **Tip Demo Barcode (Part 3)**: Siapkan 2–3 produk kemasan fisik yang ada barcode-nya di meja (mis. botol minum / snack / mie instan) dan daftarkan barcode-nya di Tab Barang sebelum rekam Part 3, **atau** cetak/tampilkan 2 kode barcode produk Toko Ayuk di HP kedua!

---

## 4. Cara Memakai Alat Bantu Anti-Nyontek (Auto-Typer & Snippets)

Seluruh pengetikan otomatis berjalan di folder terisolasi **`tools/video_autotyper/sandbox/`** — kode asli di `lib/` **tidak pernah diubah**.

### Langkah Wajib Sebelum Mulai Rekam (Per Sesi)
```powershell
# 1. Aktifkan Record Mode VS Code (font 17px, matikan minimap, auto-closing bracket & autocomplete)
.\tools\video_autotyper\toggle_record_mode.ps1 -On

# 2. Siapkan file starter untuk Part yang akan direkam (misal Part 1)
python tools/video_autotyper/autotyper.py --prepare part1
```
Buka file `tools/video_autotyper/sandbox/part1_pondasi_drift_fts5.dart` di VS Code, taruh kursor di baris paling bawah (di bawah header komentar).

### Menjalankan Auto-Typer (Pilih Cara Ternyaman)
- **Cara Paling Praktis (Menu Interaktif per Part)**:
  Buka jendela PowerShell terpisah (di luar tangkapan OBS atau di monitor ke-2 / ditumpuk lalu diminimize saat countdown):
  ```powershell
  python tools/video_autotyper/autotyper.py --part 1
  ```
  Pilih angka `1`, `2`, atau `3` → muncul hitung mundur **4 detik** → klik area editor VS Code → kode akan mengetik otomatis huruf-per-huruf!
- **Kontrol Darurat Saat Pengetikan Berlangsung**:
  - Tekan **`F8`** → **Pause / Resume** (jeda sejenak jika ingin berhenti di tengah blok).
  - Tekan **`ESC`** → **Stop Darurat** seketika.
- **Atur Kecepatan**:
  Tambahkan `--speed 1.3` (lebih cepat) atau `--speed 0.8` (lebih lambat).
- **Mode Cadangan #1 — `--mode file-stream` (Anti Gagal Fokus Jendela)**:
  Jika Anda tidak ingin klik-klik jendela VS Code saat countdown, jalankan:
  ```powershell
  python tools/video_autotyper/autotyper.py --scene p1_s1 --mode file-stream
  ```
  Skrip akan menulis langsung ke file sandbox dan VS Code akan otomatis menampilkan teksnya secara bertahap!
- **Mode Cadangan #2 — VS Code Snippets Instan**:
  Di dalam editor file `.dart` (atau `.sql` untuk `p7_s3`), cukup ketik prefix seperti `nata-p1-1` lalu tekan **`Tab`** — seluruh blok kode langsung muncul rapi.
- **Salah Rekam / Ingin Retake?**
  ```powershell
  python tools/video_autotyper/autotyper.py --prepare part1
  ```
  File sandbox langsung kembali bersih seperti awal!

### Langkah Wajib Setelah Selesai Rekam
```powershell
# Kembalikan pengaturan VS Code Anda persis seperti semula
.\tools\video_autotyper\toggle_record_mode.ps1 -Off

# (Opsional) Bersihkan seluruh file latihan di sandbox/
python tools/video_autotyper/autotyper.py --reset
```

---

## 5. Master Cheat Sheet Perintah (Part 1 s.d. Part 7)

| Part | Prepare Sandbox | 3 Scene Auto-Typer (Snippet) | Perintah `flutter test` Bukti Akhir Part |
|---|---|---|---|
| **1** | `--prepare part1` | `p1_s1` (`nata-p1-1`), `p1_s2` (`nata-p1-2`), `p1_s3` (`nata-p1-3`) | `flutter test test/data/database_fts_and_units_test.dart test/core/unit_converter_and_formatter_test.dart` |
| **2** | `--prepare part2` | `p2_s1` (`nata-p2-1`), `p2_s2` (`nata-p2-2`), `p2_s3` (`nata-p2-3`) | `flutter test test/features/auth/auth_rbac_lockout_test.dart` |
| **3** | `--prepare part3` | `p3_s1` (`nata-p3-1`), `p3_s2` (`nata-p3-2`), `p3_s3` (`nata-p3-3`) | `flutter test test/features/pos/pos_checkout_and_scanner_test.dart` |
| **4** | `--prepare part4` | `p4_s1` (`nata-p4-1`), `p4_s2` (`nata-p4-2`), `p4_s3` (`nata-p4-3`) | `flutter test test/features/catalog/inventory_audit_and_kulakan_test.dart test/features/catalog/bulk_product_import_and_continuous_add_test.dart` |
| **5** | `--prepare part5` | `p5_s1` (`nata-p5-1`), `p5_s2` (`nata-p5-2`), `p5_s3` (`nata-p5-3`) | `flutter test test/features/transactions/transactions_kasbon_void_test.dart test/features/transactions/kasbon_receipt_and_retur_history_test.dart` |
| **6** | `--prepare part6` | `p6_s1` (`nata-p6-1`), `p6_s2` (`nata-p6-2`), `p6_s3` (`nata-p6-3`) | `flutter test test/features/profile/profile_master_features_test.dart` |
| **7** | `--prepare part7` | `p7_s1` (`nata-p7-1`), `p7_s2` (`nata-p7-2`), `p7_s3` (`nata-p7-3` di `.sql`) | `flutter test test/features/cloud/cloud_sync_tc10_test.dart` lalu `flutter test` |

---

## 6. Panduan Dubbing Teleprompter & Editing Cepat

1. **Cara Baca Teleprompter**:
   - Buka file `part_0X_*.md` di HP (atau layar sebelah), gulir ke seksi **Skrip Teleprompter**.
   - Atur tempo baca santai (~130 kata/menit). Tanda `[JEDA 1 DETIK]` berguna memberi ruang napas sekaligus memudahkan memotong klip saat editing.
   - Jangan ulang dari awal jika keseleo lidah! Cukup **diam 2 detik**, lalu ulangi dari awal kalimat terakhir. Saat melihat grafik gelombang audio (*waveform*) di CapCut/DaVinci, celah 2 detik itu langsung terlihat jelas sehingga mudah dipotong!
2. **Tips Editing Biar Terlihat Pro dalam 15 Menit/Part**:
   - Pasang **BGM lo-fi / instrumental pelan** di volume `-26 dB` hingga `-30 dB` (jangan pernah lebih keras dari suara).
   - Saat suara menyebut nama fungsi/baris tertentu (penanda `[ZOOM]` di Storyboard), tambahkan *keyframe scale* `120%–135%` mengarah ke baris tersebut.
   - Saat adegan Auto-Typer lebih panjang dari narasi, percepat klip ketikan menjadi `1.3x–1.6x` agar penonton tidak menunggu diam.
   - Tambahkan teks judul kecil (*lower-third*) tiap ganti bab (misal: `1. Design System Biru Solid`, `2. Tabel Drift & FTS5`, `3. Live Demo & Unit Test`).

---

## 7. Paket Metadata YouTube Siap Copy-Paste (Part 1–7)

### Daftar Judul Seri
- **Part 1**: `Bikin Aplikasi Kasir POS Flutter (Part 1) — Arsitektur, Design System Biru Solid & Drift SQLite FTS5`
- **Part 2**: `Bikin Aplikasi Kasir POS Flutter (Part 2) — Login PIN 4 Digit Salted Hash, Lockout 30 Detik & RBAC 2 Role`
- **Part 3**: `Bikin Aplikasi Kasir POS Flutter (Part 3) — Continuous Barcode Scan, Checkout ACID & Cetak Struk Bluetooth/WA`
- **Part 4**: `Bikin Aplikasi Kasir POS Flutter (Part 4) — Manajemen Stok, Multi-Satuan, Retur, Daftar Kulakan & Audit Log`
- **Part 5**: `Bikin Aplikasi Kasir POS Flutter (Part 5) — Riwayat Transaksi, Void Anti-Double & Buku Kasbon Cicilan`
- **Part 6**: `Bikin Aplikasi Kasir POS Flutter (Part 6) — Laporan Laba/Rugi Akrual (PDF/Excel), Template Struk & Backup JSON`
- **Part 7**: `Bikin Aplikasi Kasir POS Flutter (Part 7) — Sync Cloud Offline-First Supabase, Outbox Queue & Atomic Stock Delta`

### Template Deskripsi YouTube
```text
Seri pembuatan Aplikasi Kasir UMKM "NATA POS" berbasis Flutter, Riverpod, Drift SQLite (FTS5), dan Supabase Offline-First!

Di Part [X] ini kita membahas step-by-step:
- [Poin 1 dari Brief Part X]
- [Poin 2 dari Brief Part X]
- [Poin 3 dari Brief Part X]
- Live Demo di HP Android & Verifikasi Otomatis dengan Flutter Test

Tech Stack NATA POS (100% Gratis untuk Dev):
- Flutter + Riverpod
- SQLite lokal via Drift ORM + FTS5 Search (< 100ms)
- Supabase PostgreSQL + Row Level Security (Plan Pro Cloud)
- mobile_scanner, print_bluetooth_thermal, share_plus, pdf, excel

Timestamps:
00:00 Intro & Target Part [X]
00:45 [Bab 1]
03:00 [Bab 2]
05:15 [Bab 3]
07:00 Live Demo Aplikasi & Unit Test
08:30 Ringkasan & Preview Part Selanjutnya

#Flutter #FlutterIndonesia #AplikasiKasir #POS #DriftSQLite #Supabase #Riverpod #TutorialFlutter
```

---

## 8. Cara Menggunakan "Kartu Paham Konsep" Sebelum Presentasi Dosen

Jika dosen bertanya detail teknis tentang proyek Anda (meskipun banyak bagian awal dibangun dengan bantuan AI / *vibe coding*), baca seksi **Kartu "Paham Konsep" & Bank Q&A Dosen** di bagian bawah tiap file `part_01` sampai `part_07` selama 15 menit sebelum presentasi. Di sana sudah dirangkum **mengapa** setiap keputusan arsitektur dipilih (contoh: kenapa Primary Key wajib UUID v4, kenapa Rupiah wajib `INTEGER`, kenapa HPP harus di-snapshot saat checkout, kenapa stok Cloud dikirim sebagai *delta* bukan menimpa angka akhir) lengkap dengan jawaban ringkasnya!
