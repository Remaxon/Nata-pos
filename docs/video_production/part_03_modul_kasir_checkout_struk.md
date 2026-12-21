# Part 3 — Modul Kasir: FTS5, Multi-Satuan, Continuous Barcode Scan, Checkout ACID & Struk

## 1. Brief Episode & Persiapan Sebelum Rekam

- **Target Durasi**: ~10 menit (estimasi baca narasi ~1.300 kata @ 130 kata/menit)
- **Tujuan Episode**: Menjelaskan operasional inti kasir warung — pencarian barang cepat FTS5, pemilihan multi-satuan (Pcs/Renceng/Dus), **Mode Scan Barcode Berkelanjutan** dengan `BarcodeDebouncer` (jeda 2 detik untuk barcode sama, 0 detik untuk barang berbeda), **Checkout ACID dalam 1 blok `db.transaction()`** dengan HPP Snapshot & 4 metode bayar (Tunai, Transfer, QRIS Statis Offline, Kasbon), serta **isolasi cetak struk Bluetooth 58/80mm + kirim nota WhatsApp**.
- **Perintah Persiapan Sebelum Tekan Record OBS**:
  ```powershell
  .\tools\video_autotyper\toggle_record_mode.ps1 -On
  python tools/video_autotyper/autotyper.py --prepare part3
  ```
- **Tab yang Wajib Dibuka di VS Code (Urut Kiri → Kanan)**:
  1. `tools/video_autotyper/sandbox/part3_kasir_checkout_struk.dart`
  2. `lib/features/pos/domain/barcode_debouncer.dart`
  3. `lib/features/pos/presentation/continuous_scan_screen.dart`
  4. `lib/features/pos/data/checkout_repository.dart`
  5. `lib/features/pos/presentation/widgets/checkout_sheet.dart`
  6. `lib/features/pos/services/receipt_output_service.dart`
  7. `lib/features/pos/services/receipt_formatter.dart`
  8. `lib/features/pos/presentation/kasir_tab_screen.dart`
- **Persiapan HP (`scrcpy`)**:
  - Login sebagai Master (`1234`) atau Kasir (`0000`) di **Tab Kasir**.
  - Siapkan **2 produk kemasan fisik** di meja yang barcode-nya sudah didaftarkan di Tab Barang (atau siapkan 2 gambar barcode produk Toko Ayuk di layar HP kedua) agar adegan **Continuous Barcode Scan** langsung bunyi beep & masuk keranjang secara live!

---

## 2. Storyboard & Cue Sheet (Rekam Layar Senyap)

| Scene | Durasi | Scene OBS | Aksi Visual di Layar (Eksak) | Cue Editing / Zoom | Ringkasan Narasi |
|---|---|---|---|---|---|
| **3.0 Intro & Bedah Layar Kasir** | 00:00 – 01:00 | Split (`Scene 2`) | Tampilkan Tab Kasir di HP `scrcpy` (ketik `"minyak"` di search bar → muncul instan, tap produk → tampil modal `UnitPickerSheet` Pcs/Dus) + sekilas buka `lib/features/pos/presentation/kasir_tab_screen.dart`. | Lower-third: `PART 3 — Modul Kasir, Scan & Checkout ACID` | Pengantar alur kerja kasir tercepat: cari FTS5, pilih satuan grosir/eceran, dan keranjang real-time Riverpod. |
| **3.1 Auto-Typer: BarcodeDebouncer** | 01:00 – 02:35 | Full Editor (`Scene 1`) | Buka `sandbox/part3_kasir_checkout_struk.dart`. Jalankan Auto-Typer **`p3_s1`** (atau `nata-p3-1`). Lanjut buka `lib/features/pos/presentation/continuous_scan_screen.dart` sekilas untuk tunjukkan `MobileScanner` + panel bawah qty `+/-`. | Zoom 125% ke `if (_lastBarcode == normalized && ...)`. | Masalah kamera 30fps yang bisa scan 1 barang 10x sedetik — diatasi `BarcodeDebouncer` (jeda 2 dtk untuk barang sama, 0 dtk untuk barang baru). |
| **3.2 Auto-Typer: ACID Checkout & HPP Snapshot** | 02:35 – 04:55 | Full Editor (`Scene 1`) | Kembali ke `sandbox/part3_kasir_checkout_struk.dart`. Jalankan Auto-Typer **`p3_s2`** (atau `nata-p3-2`). Lalu buka `lib/features/pos/data/checkout_repository.dart:114-280` untuk sorot validasi 4 metode bayar, format invoice `NATA-D1-YYMMDD-0001`, dan `costPriceSnapshot`. | Zoom 125% ke `_db.transaction(() async { ... })` dan `costPriceSnapshot`. | Kenapa 6 operasi checkout wajib 1 blok ACID (`all-or-nothing`) dan kenapa harga modal (HPP) wajib di-snapshot saat transaksi. |
| **3.3 Auto-Typer: Isolasi Printer Bluetooth & WA** | 04:55 – 06:30 | Full Editor (`Scene 1`) | Kembali ke `sandbox/part3_kasir_checkout_struk.dart`. Jalankan Auto-Typer **`p3_s3`** (atau `nata-p3-3`). Buka `lib/features/pos/services/receipt_output_service.dart:19-66` (tunjukkan `BluetoothPrinterAdapter` untuk testing) & `receipt_formatter.dart` sekilas. | Zoom 125% ke `.timeout(printTimeout)` dan `PrintReceiptResult.failure(...)`. | Aturan emas POS: printer Bluetooth mati / kertas habis **tidak boleh** membatalkan transaksi `COMPLETED`; wajib fallback Coba Lagi atau Nota WA. |
| **3.4 Demo Live HP: Continuous Scan, Checkout & Share WA** | 06:30 – 08:45 | Split (`Scene 2`) | Di HP `scrcpy`: (1) Tap tombol **Scan** → arahkan kamera ke 2 barcode fisik berturut-turut → tunjukkan panel bawah tampil detail barang & qty `+/-` tanpa keluar kamera! (2) Tap **Bayar** → tunjukkan 4 tab metode bayar (Tunai dengan tombol pecahan cepat, Transfer, QRIS Statis offline, Kasbon) + input diskon. (3) Selesaikan 1 transaksi **Tunai** → masuk Layar Pembayaran Berhasil → tap **Kirim Nota WhatsApp** sampai Android Share Sheet / preview teks nota WA tampil rapi! | Zoom penuh ke jendela `scrcpy` selama adegan kamera scan barcode & Share Nota WA. | Pembuktian langsung alur kasir end-to-end di HP Android asli! |
| **3.5 Bukti Unit Test & Outro** | 08:45 – 09:45 | Full Terminal (`Scene 1`) | Jalankan `flutter test test/features/pos/pos_checkout_and_scanner_test.dart` di terminal VS Code hingga hijau semua. | Zoom 130% ke `All tests passed!`. Lower-third: `Next: Part 4 — Modul Barang, Retur & Daftar Kulakan`. | Verifikasi TC-02, TC-04, TC-05, & TC-09 (termasuk simulasi printer gagal) + teaser Part 4. |

---

## 3. Skrip Teleprompter Kata-per-Kata (Siap Baca Saat Dubbing)

### [Scene 3.0 — Intro & Bedah Layar Kasir | 00:00 – 01:00]
Halo teman-teman, selamat datang di **Part 3** seri pembuatan aplikasi kasir **NATA POS**!
Kalau di Part 1 kita bangun pondasi database dan di Part 2 kita bangun login PIN serta RBAC, sekarang kita masuk ke layar yang paling sering dipakai kasir dari pagi sampai malam: **Modul Kasir dan Checkout**!

`[DEMO HP: KETIK PENCARIAN & PILIH SATUAN]`

Di layar Kasir ini, teman-teman bisa lihat bagaimana FTS5 yang kita buat di Part 1 langsung bekerja: begitu kasir mengetik beberapa huruf, hasil barang langsung muncul seketika. Kalau barang punya lebih dari satu satuan — misalnya eceran Botol dan grosir Dus — tinggal tap barangnya, maka muncul modal **Pilih Satuan** lengkap dengan keterangan hematnya.

Nah, di Part 3 ini ada **tiga logika inti** yang wajib kita bedah dan tulis: pertama, **Mode Scan Barcode Berkelanjutan** yang anti dobel-scan; kedua, **Transaksi ACID Checkout dengan HPP Snapshot**; dan ketiga, **Isolasi Cetak Struk Bluetooth & Nota WhatsApp**. Yuk mulai dari yang pertama!

### [Scene 3.1 — Auto-Typer: BarcodeDebouncer | 01:00 – 02:35]
`[AUTO-TYPER p3_s1]`

Bayangkan kasir di minimarket sedang memindai 5 barang belanjaan pelanggan menggunakan kamera HP. Kalau kita memakai plugin `mobile_scanner` mentah-mentah tanpa pengaman, kamera 30 frame per detik bisa membaca barcode yang sama hingga 10 kali dalam satu detik! Akibatnya baru scan 1 botol teh, di keranjang malah langsung masuk 10 botol.

Untuk mengatasi itu, kita membuat kelas ringan tapi super efektif bernama **`BarcodeDebouncer`** di `lib/features/pos/domain/barcode_debouncer.dart`.
Coba lihat logikanya di method `shouldAccept`:
Kita menyimpan `_lastBarcode` dan waktu terakhir diterima `_lastAcceptedAt`.
Jika kamera membaca **barcode yang SAMA** dalam rentang kurang dari `debounceDuration` — yaitu **2 detik** di `NataConstants` — fungsi mengembalikan `false`, jadi scan dobel otomatis diabaikan.
**TAPI**, jika kamera langsung diarahkan ke **barang BERBEDA**, kondisi `_lastBarcode == normalized` tidak terpenuhi sehingga langsung diterima dalam **0 detik** tanpa menunggu jeda!

`[SOROT continuous_scan_screen.dart]`

Di layar `ContinuousScanScreen`, begitu barcode diterima, HP langsung berbunyi *beep* plus getar *haptic*, lalu di bagian bawah layar muncul panel ringkas berisi nama barang, harga, dan tombol tambah kurang kuantitas — **semuanya tanpa menutup kamera**, jadi kasir bisa terus memindai barang berikutnya secepat kilat!

### [Scene 3.2 — Auto-Typer: ACID Checkout & HPP Snapshot | 02:35 – 04:55]
`[AUTO-TYPER p3_s2]`

Sekarang kita masuk ke fungsi paling sakral di seluruh aplikasi POS: **`CheckoutRepository.processCheckout()`**.
Saat kasir menekan tombol **Bayar**, sebenarnya ada **6 sampai 7 pekerjaan database** yang terjadi bersamaan:
1. Validasi stok terbaru di database dan validasi diskon agar tidak boleh negatif maupun melebihi subtotal.
2. Membuat nomor struk anti-bentrok dengan format `NATA-[device_code]-[YYMMDD]-[4digit]`, contohnya `NATA-D1-261125-0001`.
3. Menyimpan header ke tabel `transactions` berstatus `COMPLETED`.
4. Menyimpan rincian item ke `transaction_items`.
5. Memotong `products.stock_qty` sebesar `qty * conversionQty`.
6. Mencatat mutasi stok `SALE` ke tabel audit `stock_price_logs`.
7. Dan bila pembayarannya Kasbon, membuat catatan piutang di `kasbon_records` — plus memasukkan antrean `sync_queue` bila toko memakai Plan Pro.

Bayangkan apa yang terjadi jika HP tiba-tiba kehabisan baterai tepat di langkah ke-4: transaksi sudah tersimpan, tapi stok belum terpotong!
Solusinya wajib membungkus seluruh langkah itu ke dalam **satu blok `_db.transaction(() async { ... })`**. Ini menerapkan sifat **ACID** (*Atomicity*): semua berhasil bersama, atau jika satu langkah saja gagal, seluruh perubahan otomatis di-*rollback* sehingga data tidak pernah pincang!

`[SOROT checkout_repository.dart:114-280]`

Perhatikan juga satu detail akuntansi yang sangat penting di baris `transactionItems`: kita menyimpan **`productNameSnapshot`**, **`sellPriceSnapshot`**, dan **`costPriceSnapshot`** (HPP modal per satuan) pada saat checkout!
Kenapa harus di-snapshot? Karena bulan depan harga kulakan Minyak Goreng bisa saja naik dari Rp28.000 menjadi Rp32.000. Kalau laporan laba rugi mengambil harga dari tabel `products` yang baru, maka laba penjualan bulan lalu bakal ikut berubah dan menjadi tidak akurat! Dengan HPP Snapshot, angka histori terkunci selamanya.

Selain itu, di `checkout_repository.dart` kita juga memvalidasi 4 metode pembayaran: **Tunai** (cek uang cukup & hitung kembalian), **Transfer**, **QRIS Statis Offline** (menampilkan gambar QRIS lokal toko tanpa butuh payment gateway berbayar), serta **Kasbon** (wajib nama pelanggan minimal 2 karakter dan total tagihan > Rp0).

### [Scene 3.3 — Auto-Typer: Isolasi Printer Bluetooth & WA | 04:55 – 06:30]
`[AUTO-TYPER p3_s3]`

Satu lagi aturan bisnis yang sangat sering jadi jebakan di aplikasi kasir: **apa yang terjadi kalau kertas printer thermal habis atau Bluetooth HP terputus saat selesai bayar?**
Jangan pernah menaruh kode cetak printer di dalam `db.transaction()`!
Di NATA POS, cetak struk dipisahkan sepenuhnya di **`ReceiptOutputService`** (`lib/features/pos/services/receipt_output_service.dart`).

Perhatikan bagaimana `printThermalBytes()` bekerja: setiap panggilan ke Bluetooth diberi **batas timeout 5 detik** dan dibungkus `try-catch` yang mengembalikan `PrintReceiptResult.failure(...)` secara aman tanpa melempar crash. Bahkan jika sebelumnya sudah ada MAC address printer tersimpan, sistem mencoba *auto-reconnect* terlebih dahulu.
Jika tetap gagal, transaksi di database **tetap aman berstatus `COMPLETED`**, dan UI langsung menawarkan dua tombol penyelamat: **Coba Lagi** atau **Kirim Nota WhatsApp** via Android Share Intent (`share_plus`)!
Selain itu, karena kita membungkus akses Bluetooth di balik interface `BluetoothPrinterAdapter`, kita bisa mengetes skenario "printer mati atau timeout" secara otomatis di unit test tanpa harus membawa printer fisik!

### [Scene 3.4 — Demo Live HP: Continuous Scan, Checkout & Share WA | 06:30 – 08:45]
`[DEMO HP scrcpy — ZOOM KE LAYAR HP]`

Sekarang bagian paling seru — yuk kita tes langsung di HP Android asli!
Di Tab Kasir, saya tap tombol **Scan Barcode** biru di kanan atas. Kamera langsung aktif dalam mode berkelanjutan.
Saya arahkan ke barcode barang pertama... *beep!* Langsung muncul di panel bawah lengkap dengan tombol `+` dan `-`. Coba saya tahan di barcode yang sama kurang dari 2 detik — aman, tidak terhitung ganda berkat `BarcodeDebouncer`!
Sekarang saya arahkan ke barang kedua... *beep!* Langsung masuk 0 detik tanpa jeda, kamera tetap menyala!

`[JEDA 1 DETIK]`

Setelah selesai memindai, saya tap tombol **Checkout / Bayar**.
Di *bottom sheet* Checkout ini, teman-teman bisa lihat seluruh modal memakai `SafeArea` agar tidak pernah tertutup tombol navigasi bawah Android 15 maupun keyboard. Ada 4 pilihan pembayaran: **Tunai** lengkap dengan tombol nominal pecahan cepat, **Transfer**, **QRIS Statis** yang menampilkan gambar QRIS lokal toko secara offline, serta **Kasbon**. Kita juga bisa memberi diskon per item maupun diskon total nota.

Kali ini saya pilih **Tunai**, tap pecahan pas, lalu tekan **Konfirmasi Bayar**.
Langsung masuk ke layar **Pembayaran Berhasil** lengkap dengan nomor struk unik `NATA-D1-...` dan kembalian. Karena saat ini tidak tersambung printer thermal, saya tekan tombol **Kirim Nota WhatsApp** — nah, langsung terbuka Share Sheet Android berisi teks nota yang rapi sejajar siap kirim ke pelanggan!

### [Scene 3.5 — Bukti Unit Test & Outro | 08:45 – 09:45]
`[JALANKAN FLUTTER TEST DI TERMINAL]`

Terakhir, kita verifikasi seluruh modul Kasir ini dengan menjalankan:
`flutter test test/features/pos/pos_checkout_and_scanner_test.dart`.
Di dalam test suite ini, semua skenario kritis diuji otomatis: debouncer scan 2 detik vs barcode berbeda, checkout multi-satuan yang memotong stok dasar, penolakan diskon negatif/berlebih, penyimpanan HPP Snapshot, sampai simulasi printer Bluetooth gagal (TC-09) yang membuktikan transaksi tetap `COMPLETED` dan fallback WA tetap berjalan.

`[JEDA 1 DETIK — HASIL HIJAU]`

Semua test hijau sempurna!
Di **Part 4** nanti, kita akan pindah ke tab sebelah: **Modul Barang** — membahas peringatan stok menipis & kedaluwarsa, **Bulk Import Excel**, **Retur Barang**, **Daftar Kulakan otomatis ke WA Supplier**, dan **Audit Log Penuh** untuk Master maupun Kasir. Sampai ketemu di Part 4!

---

## 4. Kartu "Paham Konsep" & Bank Q&A Siap Ditanya Dosen

### Rangkuman 4 Konsep Inti Part 3
1. **ACID Transaction (`db.transaction()`)**: Sifat database (*Atomicity, Consistency, Isolation, Durability*) yang menjamin sekelompok query (insert transaksi + potong stok + catat log + buat kasbon) dieksekusi sebagai satu kesatuan. Jika salah satu gagal, semuanya dibatalkan (*rollback*).
2. **HPP Snapshot (`cost_price_snapshot`)**: Menyalin harga modal & harga jual ke tabel `transaction_items` pada detik transaksi terjadi, sehingga perubahan harga barang di masa depan tidak merusak laporan keuangan masa lalu.
3. **Debounce Selektif (`BarcodeDebouncer`)**: Menahan input berulang untuk nilai yang *sama* dalam jangka waktu tertentu (2 detik), tetapi langsung meloloskan nilai yang *berbeda* agar kecepatan kasir tidak terganggu.
4. **Dependency Inversion / Adapter Pattern (`BluetoothPrinterAdapter`)**: Memisahkan logika bisnis pencetakan dari plugin hardware asli melalui *abstract interface*, sehingga skenario error Bluetooth (mati, disconnect, timeout 5 detik) dapat diuji secara deterministik lewat unit test.

### Bank Pertanyaan Kritis Dosen & Jawaban Siap Ucap
- **T: "Bagaimana sistem mencegah stok menjadi minus jika kasir membeli barang yang sama dalam 2 satuan berbeda di satu keranjang (misal 1 Dus isi 12 + 5 Botol, padahal stok tinggal 15 Botol)?"**
  - **J**: "Di `CheckoutRepository.processCheckout()` baris 185–215, sebelum menyimpan transaksi kami mengakumulasi total kebutuhan dalam satuan dasar (`requestedBaseByProduct`) lintas semua satuan di keranjang, lalu membandingkannya langsung dengan `stockQty` terbaru di SQLite di dalam transaksi. Karena 12 + 5 = 17 > 15, sistem langsung melempar `CheckoutValidationException` dan membatalkan transaksi."
- **T: "Kenapa QRIS di NATA POS disebut QRIS Statis Offline, bukan integrasi payment gateway seperti Midtrans/Xendit?"**
  - **J**: "Karena target NATA POS adalah warung UMKM dengan skema 100% gratis tanpa biaya potongan MDR tambahan dan tetap bisa berjalan saat sinyal kurang stabil. Pemilik cukup menyimpan foto gambar QRIS warungnya di lokal (`stores.qris_image_path`), lalu saat pelanggan scan dan menunjukkan bukti bayar, kasir menekan konfirmasi lunas secara manual."
- **T: "Bagaimana jika saat tombol Bayar ditekan, printer thermal Bluetooth tiba-tiba kehabisan baterai atau disconnect?"**
  - **J**: "Pencetakan printer sengaja dipisahkan total dari `db.transaction()`. Transaksi disimpan ke SQLite terlebih dahulu sampai berstatus `COMPLETED`. Baru setelah itu di layar Pembayaran Berhasil, `ReceiptOutputService` mencetak dengan batas timeout 5 detik. Kalau gagal, transaksi tetap sah tercatat dan kasir langsung mendapat opsi Coba Lagi atau Kirim Nota WhatsApp."

---

## 5. Checklist Verifikasi Akhir Part 3

- [ ] `tools/video_autotyper/sandbox/part3_kasir_checkout_struk.dart` selesai terekam (`p3_s1`, `p3_s2`, `p3_s3`).
- [ ] Demo HP (`scrcpy`): Search FTS5, Pilih Multi-Satuan, Live Kamera Continuous Barcode Scan, Checkout + Kirim Nota WA.
- [ ] Perintah bukti akhir hijau:
  ```powershell
  flutter test test/features/pos/pos_checkout_and_scanner_test.dart
  ```
