# Part 5 — Modul Transaksi: Riwayat Read-Only/Master, Void Anti-Double & Buku Kasbon

## 1. Brief Episode & Persiapan Sebelum Rekam

- **Target Durasi**: ~8 menit (estimasi baca narasi ~1.050 kata @ 130 kata/menit)
- **Tujuan Episode**: Menjelaskan pengelolaan **Tab Transaksi** yang memiliki dua sub-halaman — **Riwayat Transaksi** (*Read-Only* bagi Kasir, dilengkapi **Void Anti-Double** & **VOID_RESTORE stok otomatis** khusus Master, serta tampilan catatan Retur Barang) dan **Buku Kasbon** (pelacakan piutang pelanggan, pencatatan cicilan ACID, perubahan status otomatis ke `LUNAS`, serta bukti bayar cicilan ke printer/WhatsApp).
- **Perintah Persiapan Sebelum Tekan Record OBS**:
  ```powershell
  .\tools\video_autotyper\toggle_record_mode.ps1 -On
  python tools/video_autotyper/autotyper.py --prepare part5
  ```
- **Tab yang Wajib Dibuka di VS Code (Urut Kiri → Kanan)**:
  1. `tools/video_autotyper/sandbox/part5_transaksi_void_kasbon.dart`
  2. `lib/features/transactions/data/transaction_repository.dart`
  3. `lib/features/transactions/presentation/transaksi_tab_screen.dart`
  4. `lib/features/transactions/presentation/widgets/transaction_detail_sheet.dart`
  5. `lib/features/transactions/presentation/widgets/kasbon_payment_sheet.dart`
  6. `lib/features/transactions/services/kasbon_receipt_formatter.dart`
- **Persiapan HP (`scrcpy`)**: Pastikan sudah ada minimal 1 transaksi **Tunai** (untuk demo Void oleh Master) dan 1 transaksi **Kasbon** (untuk demo catat cicilan di Buku Kasbon).

---

## 2. Storyboard & Cue Sheet (Rekam Layar Senyap)

| Scene | Durasi | Scene OBS | Aksi Visual di Layar (Eksak) | Cue Editing / Zoom | Ringkasan Narasi |
|---|---|---|---|---|---|
| **5.0 Intro & Aturan Anti Hard-Delete** | 00:00 – 00:50 | Split (`Scene 2`) | Tampilkan Tab Transaksi di HP `scrcpy` (tunjukkan 2 sub-tab: `Riwayat` dengan filter `Hari Ini / 7 Hari / Bulan Ini / Void / Retur` dan `Buku Kasbon`) + buka `transaksi_tab_screen.dart` sekilas. | Lower-third: `PART 5 — Riwayat, Void Master & Buku Kasbon` | Kenapa transaksi kasir **haram dihapus permanen**, dan bagaimana alur Void + Kasbon bekerja. |
| **5.1 Auto-Typer: Void Master & Anti-Double-Void** | 00:50 – 02:25 | Full Editor (`Scene 1`) | Buka `sandbox/part5_transaksi_void_kasbon.dart`. Jalankan Auto-Typer **`p5_s1`** (atau `nata-p5-1`). Lalu buka `lib/features/transactions/data/transaction_repository.dart:345-394`. | Zoom 125% ke `RbacGuard.assertMasterAccess`, `minVoidReasonLength`, dan `trx.status != TransactionStatus.completed`. | 3 lapis pengaman Void: hanya Master, wajib alasan minimal 5 karakter, dan proteksi anti-double-void agar stok tidak kembali 2x. |
| **5.2 Auto-Typer: VOID_RESTORE Stok & Void Kasbon** | 02:25 – 04:05 | Full Editor (`Scene 1`) | Kembali ke `sandbox/part5_transaksi_void_kasbon.dart`. Jalankan Auto-Typer **`p5_s2`** (atau `nata-p5-2`). Lanjut buka `lib/features/transactions/data/transaction_repository.dart:396-486`. | Zoom 125% ke `conversionQtySnapshot`, `StockActionType.voidRestore`, dan `KasbonStatus.voided`. | Mengembalikan stok sesuai snapshot konversi satuan saat transaksi, mencatat log audit `VOID_RESTORE`, dan otomatis membatalkan piutang kasbon terkait. |
| **5.3 Auto-Typer: Cicilan Kasbon & Auto-LUNAS** | 04:05 – 05:35 | Full Editor (`Scene 1`) | Kembali ke `sandbox/part5_transaksi_void_kasbon.dart`. Jalankan Auto-Typer **`p5_s3`** (atau `nata-p5-3`). Buka `lib/features/transactions/data/transaction_repository.dart:597-670` & `kasbon_receipt_formatter.dart` sekilas. | Zoom 125% ke `remaining = record.totalDebt - record.paidDebt` dan `nextStatus = nextPaid >= record.totalDebt`. | Validasi cicilan kasbon agar tak melebihi sisa utang, otomatis ubah status ke `LUNAS` saat pas, plus bukti bayar cicilan ke WA/Bluetooth. |
| **5.4 Demo HP: Kasir Read-Only vs Master Void & Kasbon** | 05:35 – 07:15 | Split (`Scene 2`) | Di HP `scrcpy`: (1) Login Kasir (`0000`) → buka Detail Transaksi → tunjukkan *Read-Only* (tidak ada tombol Void!). (2) Ganti Shift ke Master (`1234`) → buka transaksi → tap **Void Transaksi**, isi alasan `"Pelanggan batal beli"`, konfirmasi → tunjukkan badge merah `VOID` + filter `Retur` sekilas. (3) Pindah ke sub-tab **Buku Kasbon** → pilih pelanggan → catat cicilan sebagian lalu lunasi → tunjukkan status berubah hijau `LUNAS` & opsi cetak/kirim bukti cicilan WA! | Zoom ke `scrcpy` saat modal Void & perubahan status Kasbon ke `LUNAS`. | Pembuktian live perbedaan hak akses Kasir vs Master + pelunasan Kasbon end-to-end. |
| **5.5 Bukti Unit Test & Outro** | 07:15 – 08:05 | Full Terminal (`Scene 1`) | Jalankan `flutter test test/features/transactions/transactions_kasbon_void_test.dart test/features/transactions/kasbon_receipt_and_retur_history_test.dart` hingga hijau semua. | Zoom 130% ke `All tests passed!`. Lower-third: `Next: Part 6 — Profil Master, Laba/Rugi & Backup`. | Verifikasi TC-06 & TC-07 (Void, anti-double-void, cicilan kasbon, bukti bayar, histori retur) + teaser Part 6. |

---

## 3. Skrip Teleprompter Kata-per-Kata (Siap Baca Saat Dubbing)

### [Scene 5.0 — Intro & Aturan Anti Hard-Delete | 00:00 – 00:50]
Halo teman-teman, selamat datang di **Part 5** seri pembuatan **NATA POS**!
Setelah berjualan di Modul Kasir dan mengelola stok di Modul Barang, sekarang kita masuk ke tab ketiga: **Modul Transaksi**.
Di tab ini ada dua kebutuhan vital warung: pertama, **Riwayat Transaksi** (termasuk pembatalan atau *Void* kalau pelanggan batal beli serta catatan Retur Barang); dan kedua, **Buku Kasbon** untuk mencatat utang dan cicilan pelanggan tetangga!

Di dunia akuntansi dan POS, ada satu prinsip yang tidak boleh dilanggar: **transaksi yang sudah `COMPLETED` tidak boleh pernah dihapus permanen (*hard-delete*)**. Kenapa? Karena kalau transaksi bisa dihapus begitu saja tanpa jejak, celah kecurangan kasir langsung terbuka lebar! Makanya di NATA POS, pembatalan hanya boleh lewat mekanisme **Void khusus Master**. Yuk langsung kita tulis logika intinya!

### [Scene 5.1 — Auto-Typer: Void Master & Anti-Double-Void | 00:50 – 02:25]
`[AUTO-TYPER p5_s1]`

Mari kita bangun fungsi **`voidTransaction()`** di `TransactionRepository`.
Perhatikan ada **tiga pagar keamanan bertingkat** sebelum status transaksi boleh diubah:
Pagar pertama: **`RbacGuard.assertMasterAccess()`** langsung di baris paling atas. Jadi hanya akun Role **MASTER** yang boleh membatalkan transaksi — akun Kasir diblokir di UI sekaligus di repository!
Pagar kedua: **`cleanReason.length < 5`**. Pemilik wajib menuliskan alasan pembatalan minimal 5 karakter (misalnya `"Salah input barang"` atau `"Pelanggan batal"`), agar nanti saat melihat laporan akhir bulan jelas kenapa transaksi itu dibatalkan.
Pagar ketiga — dan ini sering bikin bug fatal di aplikasi kasir lain: **cek anti-double-void**! Kita memeriksa `if (trx.status != TransactionStatus.completed)`. Kalau tombol Void tidak sengaja diklik dua kali atau dipanggil ulang pada transaksi yang sudah `VOID`, sistem langsung menolak! Tanpa pengaman ini, stok barang bisa dikembalikan 2 kali lipat secara ilegal!

Setelah ketiga pagar lolos, barulah status transaksi di-update dari `COMPLETED` menjadi `VOID`, sambil mencatat `voidReason`, `voidByUserId`, dan stempel waktu `voidAt`.

### [Scene 5.2 — Auto-Typer: VOID_RESTORE Stok & Void Kasbon | 02:25 – 04:05]
`[AUTO-TYPER p5_s2]`

Tentu saja, membatalkan transaksi tidak berhenti di mengubah status nota saja. Masih di dalam **satu blok ACID `db.transaction()` yang sama**, kita melakukan dua pembersihan otomatis:

Pertama, mengembalikan stok seluruh barang yang ada di transaksi tersebut!
Perhatikan bagian `UnitConverter.toBaseUnits(qty: item.qty, conversionQty: item.conversionQtySnapshot)`. Kita sengaja memakai **`conversionQtySnapshot`** dari tabel `transaction_items`, bukan membaca tabel `product_units` saat ini. Jadi kalaupun isi konversi satuan Dus sempat berubah minggu ini, jumlah stok yang dikembalikan tetap 100 persen akurat sesuai saat transaksi terjadi! Setiap pengembalian stok ini juga langsung dicatat ke tabel audit `stock_price_logs` dengan tipe aksi **`VOID_RESTORE`**.

Kedua, bagaimana jika transaksi yang di-Void tersebut tadinya dibayar pakai metode **Kasbon**?
Di bagian bawah blok transaksi, sistem otomatis mengecek tabel `kasbon_records` untuk `trxId` tersebut. Jika ada, status kasbonnya otomatis diubah menjadi **`VOID`**! Jadi pelanggan tidak akan ditagih utang atas transaksi yang sebenarnya sudah dibatalkan — dan angka Piutang Belum Tertagih di Laporan Laba/Rugi nanti tetap bersih!

### [Scene 5.3 — Auto-Typer: Cicilan Kasbon & Auto-LUNAS | 04:05 – 05:35]
`[AUTO-TYPER p5_s3]`

Sekarang kita pindah ke fitur yang sangat dekat dengan budaya warung Indonesia: **Buku Kasbon** lewat fungsi **`recordKasbonPayment()`**.
Pelanggan warung sering membayar utangnya secara menyicil — misal total utang Rp50.000, hari ini bayar Rp20.000 dulu, besok lunasi sisanya Rp30.000.

Di dalam 1 blok ACID `db.transaction()`, kita melakukan validasi ketat:
- Nominal cicilan harus lebih besar dari Rp0.
- Status kasbon harus masih `BELUM_LUNAS` (kasbon yang sudah `LUNAS` atau `VOID` langsung ditolak).
- Nominal cicilan tidak boleh melebihi sisa piutang (`totalDebt - paidDebt`).

Kalau valid, kita menyisipkan baris baru ke tabel riwayat `kasbon_payments` lengkap dengan metode bayar dan nama penerima cicilan, lalu menambah `paidDebt` di `kasbon_records`. Begitu `nextPaid >= totalDebt`, status kasbon otomatis berubah menjadi **`LUNAS`**!

`[SOROT kasbon_receipt_formatter.dart]`

Bahkan sebagai nilai tambah, di `KasbonReceiptFormatter` kita juga menyediakan bukti pembayaran cicilan yang bisa langsung dicetak ke printer thermal atau dikirim via WhatsApp ke pelanggan sebagai bukti sah sisa utang mereka!

### [Scene 5.4 — Demo HP: Kasir Read-Only vs Master Void & Kasbon | 05:35 – 07:15]
`[DEMO HP scrcpy]`

Yuk kita buktikan langsung di HP!
Pertama, saat saya login sebagai akun **Kasir** (`0000`) dan membuka Tab Transaksi lalu tap salah satu struk: teman-teman lihat, tampilannya murni **Read-Only** — kasir hanya bisa melihat rincian dan mencetak ulang struk, tidak ada tombol Void sama sekali!

Sekarang saya Ganti Shift kembali ke **Master** (`1234`), buka detail transaksi yang sama: nah, sekarang muncul tombol merah **Void Transaksi**! Saya tap, isi alasannya `"Pelanggan batal beli"`, lalu konfirmasi. Seketika status transaksi berubah jadi badge merah **`VOID`**, dan stok barang otomatis kembali ke rak! Oh ya, teman-teman juga bisa lihat chip filter **`Retur`** di atas — di sana seluruh catatan Retur Barang dari Part 4 ikut tercatat rapi agar riwayat pergerakan barang terpusat di satu tempat.

Lanjut kita geser ke sub-tab **Buku Kasbon**. Di sini langsung terlihat total piutang berjalan dan daftar pelanggan yang belum lunas. Saya tap satu pelanggan, klik **Catat Cicilan**, masukkan nominal cicilan pertama — sisa piutang langsung berkurang dan muncul di riwayat cicilan. Lalu saya bayar sisanya sampai pas — boom! Statusnya langsung berubah hijau **`LUNAS`** lengkap dengan opsi cetak atau kirim bukti pembayaran kasbon ke WhatsApp!

### [Scene 5.5 — Bukti Unit Test & Outro | 07:15 – 08:05]
`[JALANKAN FLUTTER TEST DI TERMINAL]`

Mari kita tutup Part 5 dengan menjalankan dua suite pengujian otomatisnya:
`flutter test test/features/transactions/transactions_kasbon_void_test.dart test/features/transactions/kasbon_receipt_and_retur_history_test.dart`.
Test ini memverifikasi pemblokiran Void oleh Kasir, validasi alasan min 5 karakter, proteksi anti-double-void, pengembalian stok `VOID_RESTORE`, pembatalan kasbon terkait, cicilan bertahap hingga `LUNAS`, sampai format struk cicilan kasbon dan histori retur.

`[JEDA 1 DETIK — HASIL HIJAU]`

Semua test hijau sempurna!
Di **Part 6** berikutnya, kita masuk ke ruang kendali khusus pemilik toko: **Tab Profil Master** — membahas perhitungan **Laporan Laba/Rugi Bulanan Basis Akrual + Ekspor PDF & Excel**, pengaturan **Template Struk 58/80mm**, **Pairing Printer Bluetooth**, dan **Backup/Restore JSON Lokal**. Sampai jumpa di Part 6!

---

## 4. Kartu "Paham Konsep" & Bank Q&A Siap Ditanya Dosen

### Rangkuman 4 Konsep Inti Part 5
1. **Immutability / No Hard-Delete Transaksi**: Catatan keuangan yang sudah sah tidak pernah dihapus dari database; pembatalan dilakukan dengan mengubah status menjadi `VOID` beserta metadata audit (`void_reason`, `void_by_user_id`, `void_at`).
2. **Idempotensi & Anti-Double-Void**: Memeriksa `trx.status == 'COMPLETED'` di dalam blok transaksi ACID sebelum mengembalikan stok, sehingga pemanggilan ganda tidak pernah menggandakan stok secara keliru.
3. **Snapshot-Based Restoration**: Saat mengembalikan stok (`VOID_RESTORE`), aplikasi mengalikan `qty * conversion_qty_snapshot` dari tabel `transaction_items`, menjamin akurasi stok meski definisi satuan produk di katalog sudah berubah.
4. **Cascading Void ke Piutang**: Transaksi Kasbon yang di-Void otomatis mengubah `kasbon_records.status = 'VOID'` dalam transaksi ACID yang sama, menjaga sinkronisasi antara laporan penjualan dan buku piutang.

### Bank Pertanyaan Kritis Dosen & Jawaban Siap Ucap
- **T: "Kenapa saat Void transaksi, stok tidak langsung ditambah lewat query terpisah, tapi tetap pakai `db.transaction()`?"**
  - **J**: "Karena proses Void menyentuh minimal 3 sampai 4 tabel sekaligus: update status `transactions`, tambah kembali `products.stock_qty`, insert audit log `VOID_RESTORE` di `stock_price_logs`, dan update status `kasbon_records` jika pembayaran awalnya Kasbon. Jika dibungkus 1 blok ACID `db.transaction()`, maka mustahil terjadi transaksi sudah berstatus VOID tapi stok lupa kembali atau kasbonnya masih menagih pelanggan."
- **T: "Bagaimana mencegah pelanggan membayar cicilan melebihi sisa utang kasbonnya?"**
  - **J**: "Di `TransactionRepository.recordKasbonPayment()` baris 638–643, sistem menghitung `remaining = record.totalDebt - record.paidDebt` dari data terbaru di SQLite di dalam transaksi, lalu melempar `TransactionActionException` jika `amount <= 0` atau `amount > remaining`."
- **T: "Apakah transaksi yang sudah di-Void masih muncul di Laporan Laba/Rugi?"**
  - **J**: "Transaksi `VOID` tetap muncul di daftar audit detail transaksi untuk transparansi (dengan keterangan VOID dan laba Rp0), tetapi **tidak dihitung** ke dalam Omzet Kotor, Total Diskon, Total HPP, maupun Laba Bersih di Laporan Laba/Rugi — hanya transaksi `COMPLETED` yang masuk hitungan keuangan."

---

## 5. Checklist Verifikasi Akhir Part 5

- [ ] `tools/video_autotyper/sandbox/part5_transaksi_void_kasbon.dart` selesai terekam (`p5_s1`, `p5_s2`, `p5_s3`).
- [ ] Demo HP (`scrcpy`): Kasir Read-Only, Master Void transaksi (alasan >= 5 char), filter Retur, Buku Kasbon cicilan hingga LUNAS + bukti WA.
- [ ] Perintah bukti akhir hijau:
  ```powershell
  flutter test test/features/transactions/transactions_kasbon_void_test.dart test/features/transactions/kasbon_receipt_and_retur_history_test.dart
  ```
