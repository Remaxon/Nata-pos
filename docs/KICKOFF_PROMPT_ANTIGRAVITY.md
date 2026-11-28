# Panduan Kickoff Coding Flutter NATA di Google Antigravity

## Langkah 0: Persiapan Terminal di `C:\nata` (Jalankan Sekali)

```powershell
# 1. Rapikan dokumen versi lama agar agent tidak salah baca
mkdir docs\archive -Force
Move-Item "docs\Dokumen_SRS_Aplikasi_NATAv2.docx" "docs\archive\" -ErrorAction SilentlyContinue
Move-Item "docs\Analisis Fitur, Alur Logika & Saran Perbaikan - Aplikasi Kasir NATA (1).docx" "docs\archive\" -ErrorAction SilentlyContinue

# 2. Inisialisasi proyek Flutter (tidak menimpa docs/ atau .agents/)
flutter create --org com.nata --project-name nata_pos .

# 3. Pasang dependensi inti MVP (100% gratis)
flutter pub add flutter_riverpod drift drift_flutter sqlite3_flutter_libs uuid crypto intl google_fonts lucide_icons_flutter mobile_scanner print_bluetooth_thermal share_plus pdf excel file_picker supabase_flutter
flutter pub add --dev drift_dev build_runner
```

Setelah selesai, **reload jendela Google Antigravity** agar `.agents/skills/nata-pos-rules/SKILL.md` aktif otomatis.

---

## Prompt Tahap 1 — Pondasi Proyek, Database Drift (9 Tabel + FTS5) & Theme Biru Solid

```text
Baca skill nata-pos-rules, docs/DESIGN_SYSTEM.md, dan docs/ERD_SCHEMA.md.
Bangun Pondasi Tahap 1 proyek Flutter NATA dengan struktur feature-first (lib/core/, lib/data/local/, lib/features/):

1. Buat AppTheme (Biru Solid #1D63ED, ZERO gradient, warna kontras WCAG, Plus Jakarta Sans + tabular figures) di lib/core/theme/app_theme.dart.
2. Implementasikan database SQLite lokal menggunakan Drift ORM sesuai docs/ERD_SCHEMA.md (semua 10 tabel termasuk products_fts FTS5, UUID v4 PK, INTEGER Rupiah, is_archived soft-delete, dan seed data contoh Toko Ayuk untuk testing).
3. Jalankan `dart run build_runner build --delete-conflicting-outputs` dan pastikan `flutter analyze` nol error.
4. Buat unit test dasar untuk query FTS5 dan konversi multi-satuan.
Tampilkan rencana singkat dulu sebelum menulis file.
```

## Prompt Tahap 2 — First-Time Setup, Login 2 Role (PIN 4 Digit) & Navigasi Adaptif

```text
Lanjutkan Tahap 2 berdasarkan skill nata-pos-rules dan mockup Layar 01–05:
1. Buat Splash Screen & cek sesi (stores.plan_type & device_id).
2. Buat layar Pilih Paket Awal (Plan Free 1 Perangkat Offline vs Plan Pro) + First-Time Setup (nama toko & PIN Master 4 digit).
3. Buat layar Login 2 Role (Master & pemilih akun Kasir) dengan validasi PIN 4 digit salted hash + lockout 30 detik setelah 5x salah.
4. Buat Shell Navigasi Adaptif: BottomNavigationBar (<600dp) dan NavigationRail (>=600dp). Master melihat 4 Tab (Kasir, Barang, Transaksi, Profil); Kasir hanya melihat 3 Tab (Tab Profil disembunyikan total) + tombol Ganti Shift di pojok kanan atas layar Kasir.
5. Tulis unit test untuk TC-01 (RBAC & lockout PIN).
```

## Prompt Tahap 3 — Modul Kasir, Continuous Scan, Checkout & Struk

```text
Lanjutkan Tahap 3 berdasarkan skill nata-pos-rules dan mockup Layar 06–13:
1. Halaman Kasir: katalog grid + filter kategori, Search Bar Autocomplete (FTS5 < 100ms), modal Pilih Satuan (Pcs/Renceng/Dus), dan Mode Scan Barcode Berkelanjutan (debounce 1,2 detik + panel bawah detail item & qty +/- tanpa keluar kamera).
2. Checkout: 4 metode bayar (Tunai dengan pecahan cepat, Transfer manual, QRIS Statis lokal offline, Kasbon + nomor WA), input diskon item & total nota dengan validasi non-negatif.
3. Simpan transaksi dalam 1 blok ACID db.transaction() (simpan HPP snapshot, potong stok berdasarkan conversion_qty, catat stock_price_logs, buat kasbon_records jika Kasbon).
4. Layar Pembayaran Berhasil: cetak struk Bluetooth 58/80mm (terpisah dari transaksi DB) dan kirim nota teks WhatsApp via Share Intent.
5. Tulis unit test untuk TC-02, TC-04, dan TC-05.
```

## Prompt Tahap 4 — Modul Barang, Daftar Kulakan, Riwayat/Void, Kasbon & Profil Master

```text
Lanjutkan Tahap 4 berdasarkan skill nata-pos-rules dan mockup Layar 14–24:
1. Tab Barang: daftar stok + alert merah menipis & expired, form Tambah/Edit Barang & multi-satuan, form Retur Barang, Daftar Kulakan otomatis (+ estimasi modal & kirim WA Supplier), dan soft-delete produk (is_archived). Pastikan semua mutasi Master & Kasir terekam di stock_price_logs.
2. Tab Transaksi: Riwayat Transaksi (Read-Only bagi Kasir; Detail & Void dengan alasan + kembalikan stok & void kasbon bagi Master), serta Buku Kasbon + modal catat cicilan (kasbon_payments).
3. Tab Profil (Khusus Master): edit profil toko & PIN, kelola & nonaktifkan akun Kasir + Log Aktivitas, pengaturan Template Struk 58/80mm + preview, pairing Bluetooth + Test Print, Laporan Laba/Rugi Bulanan (basis akrual + baris Piutang Belum Tertagih + ekspor PDF/Excel), dan ekspor/impor backup lokal JSON Plan Free.
4. Tulis unit test untuk TC-06, TC-07, dan TC-08.
```

## Prompt Tahap 5 — Aktivasi Plan Pro & Sinkronisasi Supabase (Offline-First)

```text
Lanjutkan Tahap 5 (Plan Pro Cloud):
1. Integrasikan Supabase Auth (Email/Password & Google Sign-In) pada layar Daftar/Masuk Akun Toko Pro.
2. Implementasikan Outbox Sync Worker yang membaca sync_queue secara FIFO dengan exponential backoff (5s, 15s, 60s, 5m) dan memanggil RPC apply_stock_delta di Supabase agar bebas konflik stok.
3. Implementasikan Initial Push migrasi data Plan Free ke Plan Pro serta indikator status sync di header aplikasi.
4. Tulis unit test untuk TC-10 (simulasi 2 perangkat offline stock delta).
```
