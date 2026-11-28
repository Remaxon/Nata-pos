# NATA POS — Design System (Biru Solid, Non-Gradien)

Dokumen ini mengunci *design tokens*, tipografi, aturan kontras WCAG, dan pedoman komponen Flutter untuk aplikasi kasir **NATA**, mengikuti gaya **biru solid** dari 24 mockup di SRS Terpadu sambil memperbaiki kontras dan keterbacaan di lingkungan warung/toko.

## 1. Prinsip Visual Utama
1. **Biru Solid, Tanpa Gradien**: Seluruh header, tombol utama, dan kartu ringkasan memakai warna biru solid `#1D63ED` (atau `#1E40AF` untuk *pressed state*). Dilarang memakai gradasi (`LinearGradient`), efek kaca (*glassmorphism*), warna ungu, atau bayangan tebal.
2. **Kontras Tinggi (WCAG AA >= 4.5:1)**: Semua teks badge, label sekunder, dan ikon nonaktif dipergelap agar tetap tajam di layar HP entry-level (RAM 3 GB) di bawah lampu toko terang.
3. **Angka Tabular**: Semua nominal Rupiah wajib memakai `fontFeatures: [FontFeature.tabularFigures()]` agar digit selalu sejajar rapi.
4. **Ergonomi Kasir**: Area sentuh tombol aksi minimal `48 x 48 dp`, ukuran font minimum `12 sp` (hindari teks 10px pada tombol/harga).

## 2. Color Tokens (Whitelist Resmi NATA)

| Token | Hex | Kegunaan | Catatan Kontras |
| :--- | :--- | :--- | :--- |
| `primary` | `#1D63ED` | Tombol utama (Checkout, Bayar, Simpan), Header, Tab Aktif | Putih di atas `#1D63ED` = 4.95:1 (Lolos AA) |
| `primaryDark` | `#1E40AF` | State *pressed*, badge sekunder di atas primary | Putih di atas `#1E40AF` = 8.59:1 (AAA) |
| `primarySoft` | `#EFF6FF` | Latar tab aktif, chip terpilih, kotak info | Teks `#1E40AF` di atas `#EFF6FF` = 7.9:1 |
| `primaryBorder` | `#BFDBFE` | Border kartu terpilih / kotak info | — |
| `background` | `#F8FAFC` | Latar belakang utama halaman | — |
| `surface` | `#FFFFFF` | Permukaan kartu, modal *bottom sheet*, input form | — |
| `border` | `#E2E8F0` | Garis pemisah (*divider*) & border kartu `1px` | — |
| `textPrimary` | `#0F172A` | Judul, nama barang, **harga produk tebal** | 17.8:1 di atas putih |
| `textSecondary` | `#475569` | Subjudul, info stok, tanggal transaksi | 7.5:1 di atas putih |
| `textMuted` | `#64748B` | Ikon tab nonaktif, placeholder input | 4.76:1 di atas putih (Lolos AA) |
| `success` | `#166534` | Teks status Aman, Lunas, Kembalian | 6.7:1 di atas `#DCFCE7` |
| `successBg` | `#DCFCE7` | Latar badge Aman / Lunas / Kembalian | — |
| `warning` | `#92400E` | Teks status Menipis, Belum Lunas, Kasbon | 6.4:1 di atas `#FEF3C7` |
| `warningBg` | `#FEF3C7` | Latar badge Menipis / Belum Lunas | — |
| `danger` | `#991B1B` | Teks Void, Habis, tombol destruktif | 6.8:1 di atas `#FEE2E2` |
| `dangerBg` | `#FEE2E2` | Latar alert stok kritis & blok Void | — |

## 3. Tipografi (Plus Jakarta Sans / Inter)
- **Font Family**: `Plus Jakarta Sans` (fallback `Inter` / `Roboto`), *Receipt Preview* memakai `JetBrains Mono` / `monospace`.
- **Skala Ukuran**:
  - `displayTotal`: `24 sp`, `FontWeight.w800`, tabular (Total Tagihan, Laba Bersih).
  - `headline`: `18 sp`, `FontWeight.w700` (Judul AppBar & Bottom Sheet).
  - `title`: `15 sp`, `FontWeight.w700` (Nama Produk, Harga Produk `#0F172A`, Nomor Struk).
  - `body`: `13.5 sp`, `FontWeight.w500` (Teks form, deskripsi, item struk).
  - `caption`: `12 sp`, `FontWeight.w600` (Minimum! Stok, timestamp, label Bottom Nav, teks badge).

## 4. Aturan Komponen & Responsif Multi-Perangkat
- **Radius**: Kartu & Bottom Sheet `14–16 dp`, Tombol utama `12 dp`, Input form `10 dp`, Chip/Badge `999 dp`.
- **Elevation**: `0` (datar dengan border `1px #E2E8F0`), kecuali *floating checkout bar* (`elevation: 2` halus).
- **Navigasi Adaptif**:
  - `< 600 dp` (HP Portrait): `BottomNavigationBar` — Master 4 Tab (`Kasir`, `Barang`, `Transaksi`, `Profil`), Kasir 3 Tab (Tab `Profil` disembunyikan; akses Ganti Shift di pojok kanan atas layar Kasir).
  - `>= 600 dp` (Tablet / Desktop): `NavigationRail` di kiri + *Left-Right Split View* (Katalog/Scan di kiri, Keranjang & Pembayaran langsung di kanan).
- **Ikonografi**: Gunakan satu paket ikon konsisten (`lucide_icons_flutter` atau `Icons.*_rounded`), `strokeWidth: 1.8`.
