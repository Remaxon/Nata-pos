# Part 4 — Modul Barang: Stok, Bulk Import Excel, Retur, Daftar Kulakan & Audit Log

## 1. Brief Episode & Persiapan Sebelum Rekam

- **Target Durasi**: ~8 menit (estimasi baca narasi ~1.050 kata @ 130 kata/menit)
- **Tujuan Episode**: Menjelaskan pengelolaan inventaris warung di **Tab Barang** — alert stok menipis & kedaluwarsa, form tambah/edit multi-satuan, **Bulk Import Excel/CSV**, **Retur Barang** dengan **Audit Log Penuh (`BR-02` untuk Master & Kasir)**, **Soft-Delete (`is_archived`)**, serta **Daftar Kulakan otomatis + estimasi modal yang siap kirim ke WhatsApp Supplier**.
- **Perintah Persiapan Sebelum Tekan Record OBS**:
  ```powershell
  .\tools\video_autotyper\toggle_record_mode.ps1 -On
  python tools/video_autotyper/autotyper.py --prepare part4
  ```
- **Tab yang Wajib Dibuka di VS Code (Urut Kiri → Kanan)**:
  1. `tools/video_autotyper/sandbox/part4_barang_kulakan_audit.dart`
  2. `lib/features/catalog/data/inventory_repository.dart`
  3. `lib/features/catalog/services/kulakan_formatter.dart`
  4. `lib/features/catalog/services/bulk_product_import_service.dart`
  5. `lib/features/catalog/presentation/barang_tab_screen.dart`
  6. `lib/features/catalog/presentation/product_form_screen.dart`
  7. `lib/features/catalog/presentation/kulakan_screen.dart`
- **Persiapan HP (`scrcpy`)**: Buka **Tab Barang** (pastikan terlihat beberapa produk dengan badge merah "Stok Menipis" atau "Expired" dari data Toko Ayuk agar demo Daftar Kulakan langsung terisi otomatis!).

---

## 2. Storyboard & Cue Sheet (Rekam Layar Senyap)

| Scene | Durasi | Scene OBS | Aksi Visual di Layar (Eksak) | Cue Editing / Zoom | Ringkasan Narasi |
|---|---|---|---|---|---|
| **4.0 Intro & Peta Modul Barang** | 00:00 – 00:50 | Split (`Scene 2`) | Tampilkan Tab Barang di HP `scrcpy` (tunjukkan filter chip `Semua`, `Stok Menipis`, `Expired` + tombol Daftar Kulakan & Import Excel) + buka `barang_tab_screen.dart` sekilas. | Lower-third: `PART 4 — Modul Barang, Retur & Daftar Kulakan` | Kenapa pengelolaan stok warung sering bocor — dan bagaimana Tab Barang NATA POS menutup celah itu. |
| **4.1 Auto-Typer: Evaluasi Expired & Saran Kulakan** | 00:50 – 02:15 | Full Editor (`Scene 1`) | Buka `sandbox/part4_barang_kulakan_audit.dart`. Jalankan Auto-Typer **`p4_s1`** (atau `nata-p4-1`). Lalu buka `lib/features/catalog/data/inventory_repository.dart:121-151` & `:640-715` (`importProductsBatch` Bulk Import Excel/CSV). | Zoom 125% ke `evaluateExpiry` (`<= 0`, `<= 30`) dan `suggestKulakanQty`. | Deteksi barang kedaluwarsa (peringatan H-30), rekomendasi jumlah kulakan otomatis, dan fitur Bulk Import Excel 1 transaksi ACID anti-duplikat. |
| **4.2 Auto-Typer: Retur Barang & Audit Log BR-02** | 02:15 – 04:00 | Full Editor (`Scene 1`) | Kembali ke `sandbox/part4_barang_kulakan_audit.dart`. Jalankan Auto-Typer **`p4_s2`** (atau `nata-p4-2`). Buka `lib/features/catalog/data/inventory_repository.dart:476-562`. | Zoom 125% ke `stockDelta: -deductedBase`, `actorUserId`, `actorRole`. | Aturan bisnis BR-02: setiap ubah harga, tambah stok, atau retur oleh **Kasir maupun Master** wajib tercatat siapa pelakunya dan berapa selisihnya (`stock_delta`). |
| **4.3 Auto-Typer: Soft-Delete & Format WA Kulakan** | 04:00 – 05:35 | Full Editor (`Scene 1`) | Kembali ke `sandbox/part4_barang_kulakan_audit.dart`. Jalankan Auto-Typer **`p4_s3`** (atau `nata-p4-3`). Buka `lib/features/catalog/services/kulakan_formatter.dart:42-90` & `inventory_repository.dart:775-802`. | Zoom 125% ke `isArchived: const Value(true)` dan `estimatedCapital`. | Soft-delete yang menjaga histori penjualan + generator pesan Daftar Kulakan lengkap estimasi modal untuk WhatsApp Supplier. |
| **4.4 Demo HP: Tambah/Edit, Retur & Daftar Kulakan** | 05:35 – 07:10 | Split (`Scene 2`) | Di HP `scrcpy`: (1) Filter chip `Stok Menipis` → tunjukkan badge peringatan merah. (2) Tap 1 produk → buka form/penyesuaian stok → contohkan catat **Retur Barang** (alasan Barang Rusak). (3) Tap tombol **Daftar Kulakan** → tunjukkan daftar otomatis + total estimasi modal → tap **Kirim WA Supplier** (tampil Share Sheet pesan rapi!). | Zoom penuh ke `scrcpy` saat tampil Daftar Kulakan & preview teks WA Supplier. | Pembuktian alur stok & kulakan harian pemilik warung. |
| **4.5 Bukti Unit Test & Outro** | 07:10 – 08:00 | Full Terminal (`Scene 1`) | Jalankan `flutter test test/features/catalog/inventory_audit_and_kulakan_test.dart test/features/catalog/bulk_product_import_and_continuous_add_test.dart` hingga hijau semua. | Zoom 130% ke `All tests passed!`. Lower-third: `Next: Part 5 — Riwayat Transaksi, Void & Kasbon`. | Verifikasi TC-08 (soft-delete, audit log Kasir/Master, retur, bulk import) + teaser Part 5. |

---

## 3. Skrip Teleprompter Kata-per-Kata (Siap Baca Saat Dubbing)

### [Scene 4.0 — Intro & Peta Modul Barang | 00:00 – 00:50]
Halo teman-teman, selamat datang di **Part 4** seri pembuatan **NATA POS**!
Setelah Modul Kasir beres di Part 3, sekarang kita beralih ke tab kedua: **Modul Barang**.
Di warung sembako, masalah terbesar pemilik biasanya ada tiga: tidak sadar barang sudah habis atau mendekati tanggal kedaluwarsa, malas input ratusan barang baru satu per satu, dan stok sering berkurang tanpa ketahuan siapa yang mengubahnya.

Nah, di Part 4 ini kita akan membedah bagaimana `InventoryRepository` menyelesaikan seluruh masalah itu sekaligus — mulai dari deteksi *expired*, *Bulk Import Excel*, Retur Barang dengan Audit Log penuh, Soft-Delete, sampai fitur favorit pemilik toko: **Daftar Kulakan Otomatis via WhatsApp**!

### [Scene 4.1 — Auto-Typer: Evaluasi Expired & Saran Kulakan | 00:50 – 02:15]
`[AUTO-TYPER p4_s1]`

Pertama, kita tulis dua fungsi pintar di `InventoryRepository`: **`evaluateExpiry`** dan **`suggestKulakanQty`**.
Di `evaluateExpiry`, kita membandingkan tanggal kedaluwarsa produk (`YYYY-MM-DD`) dengan tanggal hari ini. Jika selisih harinya sudah 0 atau minus, statusnya langsung merah **`expired`**. Jika masih 1 sampai 30 hari lagi, statusnya kuning **`nearExpiry`** supaya pemilik sempat memberi diskon cuci gudang sebelum basi!

Sementara di `suggestKulakanQty`, begitu stok produk turun di bawah batas `minStock`, sistem otomatis menghitung rekomendasi jumlah belanja ke supplier sebesar `2 x minStock - stockQty` (dengan minimal 5 satuan). Jadi pemilik warung tidak perlu lagi cek rak satu-satu dengan kertas catatan.

`[SOROT inventory_repository.dart:640-715]`

Oh ya, buat toko yang baru pindah dari catatan manual dan sudah punya ratusan produk di spreadsheet, kita juga menyediakan fitur **Bulk Import Excel dan CSV** di `BulkProductImportService` dan `importProductsBatch()`. Uniknya, proses impor ratusan baris itu berjalan dalam **1 blok transaksi ACID**, otomatis menormalisasi nama & mendeteksi duplikat barcode agar katalog tetap bersih!

### [Scene 4.2 — Auto-Typer: Retur Barang & Audit Log BR-02 | 02:15 – 04:00]
`[AUTO-TYPER p4_s2]`

Sekarang kita masuk ke aturan pengawasan internal paling penting di NATA POS, yaitu **Aturan Bisnis BR-02: Audit Log Penuh**.
Di toko sungguhan, kasir memang kadang perlu mencatat barang masuk dari sales atau meretur barang yang kemasannya bocor. Tapi jika tidak dicatat siapa pelakunya, ini rawan kecurangan atau salah hitung.

Lihat implementasi **`recordStockReturn()`** yang baru saja kita tulis:
Pertama, jumlah retur dikonversi ke satuan dasar lewat `UnitConverter.toBaseUnits`, lalu divalidasi keras agar jumlah retur tidak boleh melebihi stok yang tersedia.
Kedua, setelah `stockQty` dikurangi di dalam `db.transaction()`, kita **wajib** memanggil `_insertAuditLog()` yang menyimpan catatan permanen ke tabel **`stock_price_logs`**.
Perhatikan kolom yang direkam: **`actorUserId`**, **`actorRole`** (baik itu `MASTER` maupun `KASIR`), jenis aksi `RETUR`, nilai **`stockDelta`** negatif, stok lama (`oldValue`), stok baru (`newValue`), serta alasan retur (Barang Rusak, Kedaluwarsa, atau Ke Supplier). Jadi di Tab Profil Master nanti, pemilik bisa melacak setiap pergerakan 1 butir stok pun dengan transparan!

### [Scene 4.3 — Auto-Typer: Soft-Delete & Format WA Kulakan | 04:00 – 05:35]
`[AUTO-TYPER p4_s3]`

Lanjut ke dua fungsi pamungkas di Modul Barang.
Pertama, **`archiveProduct()`**. Seperti yang kita rancang di Part 1, saat pengguna menekan tombol Hapus Barang, kita **tidak** memanggil `DELETE`. Kita hanya mengubah `isArchived: true` dan mencatat `archivedAt`. Begitu baris ini ter-update, trigger SQLite dari Part 1 langsung menghapus barang ini dari indeks pencarian FTS5, sementara riwayat struk bulan lalu tetap aman tanpa error!

Kedua, lihat **`KulakanFormatter.formatSupplierOrder()`** di `lib/features/catalog/services/kulakan_formatter.dart`.
Dari daftar barang yang stoknya menipis, sistem mengalikan jumlah order dengan `costPrice` (harga beli/HPP) untuk menghasilkan **Total Estimasi Modal Kulakan**, lalu menyusunnya menjadi teks WhatsApp berformat bold rapi siap kirim ke nomor supplier!

### [Scene 4.4 — Demo HP: Tambah/Edit, Retur & Daftar Kulakan | 05:35 – 07:10]
`[DEMO HP scrcpy]`

Yuk kita lihat aksinya langsung di HP!
Di **Tab Barang**, teman-teman bisa melihat filter cepat di bagian atas: ada `Semua`, `Stok Menipis`, dan `Expired`. Begitu saya tap `Stok Menipis`, langsung tampil produk-produk yang perlu segera dibeli ulang dengan badge peringatan merah yang kontras.

Sekarang saya buka salah satu barang untuk mendemokan **Retur Barang**: saya pilih alasan "Barang Rusak", masukkan jumlah 1, lalu simpan. Stok langsung berkurang dan otomatis tercatat di `stock_price_logs` — bahkan nanti juga ikut tampil di Riwayat Transaksi filter Retur!

Terakhir, kita buka tombol **Daftar Kulakan**. Semua barang yang stoknya di bawah batas minimal otomatis masuk daftar lengkap dengan rekomendasi jumlah dan **Total Estimasi Modal** di bagian bawah. Tinggal tap **Kirim WA Supplier**, langsung terbuka Share Sheet Android dengan daftar belanja yang super rapi — pemilik toko tinggal pilih kontak grosir lalu klik kirim!

### [Scene 4.5 — Bukti Unit Test & Outro | 07:10 – 08:00]
`[JALANKAN FLUTTER TEST DI TERMINAL]`

Mari kita jalankan dua suite unit test Modul Barang:
`flutter test test/features/catalog/inventory_audit_and_kulakan_test.dart test/features/catalog/bulk_product_import_and_continuous_add_test.dart`.
Di sini diuji pencatatan audit log untuk perubahan stok & harga oleh Master maupun Kasir, validasi retur tidak melebihi stok, soft-delete TC-08 yang tetap mempertahankan histori transaksi lama, format estimasi modal kulakan, serta bulk import Excel/CSV anti-duplikat.

`[JEDA 1 DETIK — HASIL HIJAU]`

Semua test hijau 100 persen!
Di **Part 5** berikutnya, kita akan membedah **Modul Transaksi** — bagaimana membedakan tampilan Riwayat Read-Only bagi Kasir vs tombol **Void Anti-Double** khusus Master yang otomatis mengembalikan stok dan membatalkan kasbon, serta alur lengkap **Buku Kasbon & Cicilan**. Sampai jumpa di Part 5!

---

## 4. Kartu "Paham Konsep" & Bank Q&A Siap Ditanya Dosen

### Rangkuman 4 Konsep Inti Part 4
1. **Audit Trail (`stock_price_logs` — BR-02)**: Buku catatan mutasi yang bersifat *append-only* (hanya ditambah, tidak diubah) untuk mencatat siapa (`actor_user_id`, `actor_role`), kapan, jenis aksi (`SALE`, `RESTOCK`, `RETUR`, `MANUAL_ADJUST`, `PRICE_CHANGE`, `VOID_RESTORE`), dan besaran perubahan (`stock_delta`).
2. **Stok Delta (`stock_delta`)**: Menyimpan *selisih perubahan* (misal `-5` atau `+20`) di samping nilai lama/baru. Pola ini sangat krusial bukan hanya untuk audit, tapi juga fondasi sinkronisasi multi-perangkat bebas konflik di Part 7.
3. **Soft-Delete Terindeks**: Menandai data nonaktif lewat boolean `is_archived` agar integritas referensial histori laporan keuangan tetap terjaga, sementara pencarian aktif tetap bersih lewat trigger FTS5.
4. **Estimasi Modal Kulakan**: Perhitungan `orderQty * costPrice` (memakai HPP/harga beli, bukan harga jual) agar pemilik warung tahu persis berapa uang tunai yang harus dibawa saat kulakan ke agen.

### Bank Pertanyaan Kritis Dosen & Jawaban Siap Ucap
- **T: "Kenapa Kasir tetap diizinkan mengubah stok atau mencatat retur di Tab Barang? Bukannya rawan disalahgunakan?"**
  - **J**: "Di operasional warung nyata, saat pemilik sedang tidak di tempat, kasir sering menerima kiriman barang dari sales atau menemukan barang rusak. Jadi kami tetap memberi akses operasional, tetapi menguncinya dengan aturan **BR-02**: setiap perubahan harga dan stok oleh Kasir wajib tercatat permanen di `stock_price_logs` beserta `actor_user_id`, `actor_role`, `old_value`, `new_value`, dan `stock_delta`, yang bisa diaudit kapan saja oleh Master di menu Log Aktivitas."
- **T: "Bagaimana Bulk Import Excel mencegah duplikasi produk kalau file Excel-nya tidak sengaja diimpor dua kali?"**
  - **J**: "Di `InventoryRepository.importProductsBatch()` baris 660–706, sebelum menyisipkan setiap baris, sistem memuat daftar nama produk (yang dinormalisasi huruf kecil dan spasi) serta daftar barcode aktif toko ke dalam `Set`. Jika nama atau barcode sudah ada, baris tersebut otomatis dilewati dan dilaporkan sebagai `skippedDuplicateCount` tanpa membatalkan baris valid lainnya."
- **T: "Kalau produk sudah di-soft-delete, apakah barcode-nya bisa dipakai lagi jika suatu hari ada produk baru?"**
  - **J**: "Ya! Di `app_database.dart` baris 73–79, kami menggunakan **Partial Unique Index**: `CREATE UNIQUE INDEX idx_products_barcode_active ON products(store_id, barcode) WHERE barcode IS NOT NULL AND is_archived = 0`. Jadi keunikan barcode hanya berlaku untuk produk aktif, sementara produk lama yang diarsipkan tetap aman di histori."

---

## 5. Checklist Verifikasi Akhir Part 4

- [ ] `tools/video_autotyper/sandbox/part4_barang_kulakan_audit.dart` selesai terekam (`p4_s1`, `p4_s2`, `p4_s3`).
- [ ] Demo HP (`scrcpy`): Filter Stok Menipis/Expired, catat Retur Barang, Daftar Kulakan + Share WA Supplier.
- [ ] Perintah bukti akhir hijau:
  ```powershell
  flutter test test/features/catalog/inventory_audit_and_kulakan_test.dart test/features/catalog/bulk_product_import_and_continuous_add_test.dart
  ```
