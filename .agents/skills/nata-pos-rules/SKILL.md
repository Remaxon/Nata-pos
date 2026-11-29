---
name: nata-pos-rules
description: Aturan bisnis POS, arsitektur Flutter (Riverpod + Drift SQLite + Supabase Free), dan Design System Biru Solid untuk proyek Aplikasi Kasir NATA. Wajib dibaca sebelum membuat atau mengubah kode apa pun di proyek ini.
---

# NATA POS — Project Rules & Architecture Skill

Acuan tunggal ini merangkum `Dokumen_SRS_Terpadu_NATA_Lengkap_Final.docx` dan `Spesifikasi_Teknis_Lanjutan_dan_Test_Plan_NATA.docx`.

## 1. Tech Stack & Arsitektur (100% Gratis untuk Dev)
- **Framework**: Flutter (Dart), Single Codebase Android (HP < 600dp Portrait, Tablet >= 600dp Split View + Navigation Rail, siap Desktop).
- **State Management**: Flutter Riverpod (`flutter_riverpod`).
- **Database Lokal (Plan Free & Pro)**: SQLite via **Drift ORM** + Virtual Table **FTS5** (`products_fts`).
- **Cloud Backend (Khusus Plan Pro)**: **Supabase** (PostgreSQL Free Plan + Auth Email/Google + RLS per `store_id`).
- **Hardware**: `mobile_scanner` (CameraX/MLKit) untuk Mode Scan Barcode Berkelanjutan, `print_bluetooth_thermal` (ESC/POS 58mm/80mm), `share_plus` (Android Share Intent WhatsApp).

## 2. Aturan Database & Integritas Data (WAJIB)
1. **Primary Key UUID v4 (String)**: Dilarang memakai auto-increment integer untuk primary key agar tidak bentrok lintas perangkat saat sinkronisasi Plan Pro.
2. **Tipe Data Uang & Stok = `INTEGER`**: Seluruh nominal Rupiah (`cost_price`, `sell_price`, `subtotal`, `discount_amount`, `total_amount`, `paid_amount`, `change_amount`, `total_debt`, `paid_debt`) dan `stock_qty` wajib `INTEGER` (satuan terkecil / `base_unit`). Dilarang `DOUBLE`/`REAL`.
3. **Transaksi ACID Checkout**: Penyimpanan `transactions`, `transaction_items`, potong `products.stock_qty` (`qty * conversion_qty`), pencatatan `stock_price_logs` (`SALE`), pembuatan `kasbon_records` (jika Kasbon), dan antrean `sync_queue` (jika Plan Pro) **WAJIB** dalam 1 blok `db.transaction()`.
4. **HPP Snapshot**: `transaction_items` wajib menyimpan `product_name_snapshot`, `unit_name_snapshot`, `conversion_qty_snapshot`, `sell_price_snapshot`, dan `cost_price_snapshot` saat checkout agar perubahan harga di masa depan tidak merusak laporan laba historis.
5. **Larangan Hard-Delete**:
   - Transaksi selesai (`COMPLETED`) tidak pernah dihapus permanen; pembatalan hanya mengubah `status = 'VOID'` oleh **Role Master** dengan `void_reason` (min. 5 karakter), cek anti-double-void, kembalikan stok (`VOID_RESTORE`), dan ubah kasbon terkait menjadi `VOID`.
   - Produk yang dihapus memakai **soft-delete** (`is_archived = true`, `archived_at`), disembunyikan dari katalog & FTS5, tetapi tetap utuh di riwayat transaksi.
6. **Audit Log Penuh (`BR-02`)**: Seluruh perubahan harga dan stok manual oleh **Kasir maupun Master** wajib tercatat di `stock_price_logs` beserta `actor_user_id`, `actor_role`, dan `stock_delta`.
7. **Format Invoice Anti-Bentrok**: `NATA-[device_code]-[YYMMDD]-[4digit]`, contoh `NATA-D1-261125-0001`.

## 3. Aturan Bisnis POS Terkunci
- **2 Role (RBAC)**: `MASTER` (akses penuh, 4 Tab: Kasir, Barang, Transaksi, Profil) dan `KASIR` (3 Tab saja — Tab Profil **disembunyikan**; Riwayat Transaksi *Read-Only*; diblokir di UI dan lapisan repository dari Profil, Laba/Rugi, dan Void).
- **PIN 4 Digit**: Disimpan sebagai salted hash (`pin_hash` + `pin_salt`). Salah 5x berturut-turut mengunci input 30 detik (`failed_attempts`, `locked_until`).
- **Mode Scan Berkelanjutan (FR-05)**: Saat tombol Scan diklik, kamera memindai terus-menerus dengan **debounce 1,2 detik** + bunyi beep/haptic, menampilkan detail item + qty `+/-` di panel bawah tanpa menutup kamera.
- **Diskon**: Mendukung `item_discount` (per item) dan `discount_amount` (total nota). Validasi keras: `0 <= item_discount <= qty * sell_price_snapshot` dan `0 <= discount_amount <= subtotal` (total minimal Rp0).
- **QRIS Statis Offline**: Menampilkan gambar QRIS toko lokal (`stores.qris_image_path`) + tombol konfirmasi manual kasir (tanpa payment gateway berbayar).
- **Laporan Laba/Rugi (Basis Akrual)**: Menghitung transaksi `COMPLETED` saja. `Laba Bersih = Omzet Kotor - Total Diskon - Total HPP`. Wajib menampilkan baris terpisah **`Piutang Belum Tertagih`** (`SUM(total_debt - paid_debt)` dari kasbon `BELUM_LUNAS`).
- **Plan Free vs Pro**: Plan Free 100% lokal (1 `device_id`, tanpa Cloud, ada ekspor/impor backup lokal JSON). Plan Pro memakai `sync_queue` (outbox) + `stock_delta` atomik di Supabase.

## 4. Aturan UI / Design System (Biru Solid — Anti-AI-Slop)
Lihat detail lengkap di `docs/DESIGN_SYSTEM.md`:
- **Biru Solid, ZERO Gradien**: Warna utama `#1D63ED` solid. **DILARANG** `LinearGradient`, `RadialGradient`, warna ungu/violet, atau *drop shadow* tebal.
- **Hierarki Warna**: `#1D63ED` hanya untuk aksi utama (*Checkout*, *Bayar*, tab aktif, header utama). Harga produk menggunakan teks gelap tebal `#0F172A` dengan `FontFeature.tabularFigures()`.
- **Kontras & Ergonomi Warung**: Teks minimum `12sp` (target sentuh tombol minimal `48x48dp`), kontras badge & ikon nonaktif minimal `4.5:1` WCAG AA.
- **Edge-to-Edge SafeArea Android 15/16 (WAJIB untuk semua modal & halaman)**: Seluruh `showModalBottomSheet` wajib menggunakan `isScrollControlled: true` dan `useSafeArea: true`, serta membungkus isinya dengan `SafeArea(top: false)` + `SingleChildScrollView` dengan padding bawah `MediaQuery.viewInsetsOf(context).bottom + 16` (gunakan helper standar `showNataModalBottomSheet` di `lib/core/widgets/nata_bottom_sheet.dart`) agar tombol bawah tidak pernah tertutup 3-button nav bar, gesture bar, atau keyboard (dan tetap rapi 0dp di HP tombol fisik).
- **Cetak Printer Terpisah dari DB**: Kegagalan Bluetooth printer tidak boleh membatalkan transaksi `COMPLETED`; selalu sediakan opsi Coba Lagi atau Kirim Nota WhatsApp.
