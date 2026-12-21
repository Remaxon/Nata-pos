import 'package:material_ui/material_ui.dart';

import '../../auth/domain/rbac_guard.dart';

/// Identitas target widget yang disorot pada panduan interaktif pengguna baru.
enum TourTargetId {
  kasirSearchAndScan,
  kasirProductArea,
  kasirGantiShift,
  navTabBarang,
  barangAddButton,
  barangImportButton,
  navTabTransaksi,
  transaksiSubtabSwitch,
  navTabProfil,
  profilMainMenuCard,
}

/// Tahap state panduan interaktif pengguna baru.
enum OnboardingTourPhase {
  idle,
  welcome,
  active,
}

/// Spesifikasi satu langkah panduan interaktif (spotlight + penunjuk + kartu).
class TourStepSpec {
  const TourStepSpec({
    required this.targetId,
    required this.requiredTab,
    required this.title,
    required this.description,
    required this.actionHint,
    this.switchToTabOnAdvance,
    this.highlightPadding = const EdgeInsets.all(6),
    this.highlightRadius = 12,
    this.maxHighlightHeight,
  });

  final TourTargetId targetId;
  final AppTab requiredTab;
  final String title;
  final String description;
  final String actionHint;
  final AppTab? switchToTabOnAdvance;
  final EdgeInsets highlightPadding;
  final double highlightRadius;
  final double? maxHighlightHeight;
}

/// Menyusun daftar langkah panduan sesuai role (`MASTER`: 10 langkah, `KASIR`: 8 langkah)
/// dan kondisi katalog saat ini (kosong vs sudah berisi produk).
List<TourStepSpec> buildOnboardingTourSteps({
  required bool isMaster,
  required bool storeHasProducts,
}) {
  final step2Title = storeHasProducts
      ? 'Ketuk barang untuk mulai jualan'
      : 'Tambah barang dagangan pertama';
  final step2Description = storeHasProducts
      ? 'Pilih barang di sini agar langsung masuk keranjang. Jika barang punya beberapa satuan, pilihannya muncul otomatis.'
      : 'Toko Anda masih kosong. Ketuk tombol ini atau buka Tab Barang untuk mencatat produk pertama.';

  final steps = <TourStepSpec>[
    const TourStepSpec(
      targetId: TourTargetId.kasirSearchAndScan,
      requiredTab: AppTab.kasir,
      title: 'Cari dan scan barang cepat',
      description:
          'Ketik nama barang untuk mencari instan, atau ketuk tombol barcode di kanan untuk memindai banyak barang sekaligus.',
      actionHint: 'Ketuk area sorotan atau Lanjut',
      highlightPadding: EdgeInsets.all(6),
      highlightRadius: 12,
    ),
    TourStepSpec(
      targetId: TourTargetId.kasirProductArea,
      requiredTab: AppTab.kasir,
      title: step2Title,
      description: step2Description,
      actionHint: 'Ketuk area sorotan atau Lanjut',
      highlightPadding: const EdgeInsets.all(8),
      highlightRadius: 14,
      maxHighlightHeight: 220,
    ),
    const TourStepSpec(
      targetId: TourTargetId.kasirGantiShift,
      requiredTab: AppTab.kasir,
      title: 'Ganti shift kasir dengan aman',
      description:
          'Gunakan tombol ini saat pergantian petugas agar setiap kasir masuk menggunakan PIN masing-masing.',
      actionHint: 'Ketuk area sorotan atau Lanjut',
      highlightPadding: EdgeInsets.all(6),
      highlightRadius: 12,
    ),
    const TourStepSpec(
      targetId: TourTargetId.navTabBarang,
      requiredTab: AppTab.kasir,
      switchToTabOnAdvance: AppTab.barang,
      title: 'Buka menu Barang',
      description:
          'Ketuk Tab Barang untuk melihat stok dan menambahkan daftar dagangan warung Anda.',
      actionHint: 'Ketuk Tab Barang untuk lanjut',
      highlightPadding: EdgeInsets.fromLTRB(22, 8, 22, 22),
      highlightRadius: 14,
    ),
    const TourStepSpec(
      targetId: TourTargetId.barangAddButton,
      requiredTab: AppTab.barang,
      title: 'Tambah barang satuan',
      description:
          'Ketuk tombol ini untuk mencatat barang baru lengkap dengan harga modal, harga jual, stok awal, dan satuan.',
      actionHint: 'Ketuk area sorotan atau Lanjut',
      highlightPadding: EdgeInsets.all(6),
      highlightRadius: 12,
    ),
    const TourStepSpec(
      targetId: TourTargetId.barangImportButton,
      requiredTab: AppTab.barang,
      title: 'Import banyak barang sekaligus',
      description:
          'Sudah punya daftar barang di Excel atau CSV? Gunakan tombol ini untuk memasukkan banyak produk sekaligus.',
      actionHint: 'Ketuk area sorotan atau Lanjut',
      highlightPadding: EdgeInsets.all(6),
      highlightRadius: 12,
    ),
    const TourStepSpec(
      targetId: TourTargetId.navTabTransaksi,
      requiredTab: AppTab.barang,
      switchToTabOnAdvance: AppTab.transaksi,
      title: 'Buka menu Transaksi',
      description:
          'Ketuk Tab Transaksi untuk melihat nota penjualan dan catatan utang pelanggan.',
      actionHint: 'Ketuk Tab Transaksi untuk lanjut',
      highlightPadding: EdgeInsets.fromLTRB(22, 8, 22, 22),
      highlightRadius: 14,
    ),
    TourStepSpec(
      targetId: TourTargetId.transaksiSubtabSwitch,
      requiredTab: AppTab.transaksi,
      title: 'Riwayat transaksi dan buku kasbon',
      description:
          'Cek nota sebelumnya untuk cetak ulang atau kirim WhatsApp, lalu pindah ke Buku Kasbon untuk mencatat cicilan pelanggan.',
      actionHint: isMaster
          ? 'Ketuk area sorotan atau Lanjut'
          : 'Ketuk area sorotan atau Selesai',
      highlightPadding: const EdgeInsets.all(6),
      highlightRadius: 14,
    ),
  ];

  if (isMaster) {
    steps.addAll(const [
      TourStepSpec(
        targetId: TourTargetId.navTabProfil,
        requiredTab: AppTab.transaksi,
        switchToTabOnAdvance: AppTab.profil,
        title: 'Buka pengaturan Pemilik',
        description:
            'Ketuk Tab Profil untuk mengatur seluruh kebutuhan toko khusus Pemilik.',
        actionHint: 'Ketuk Tab Profil untuk lanjut',
        highlightPadding: EdgeInsets.fromLTRB(22, 8, 22, 22),
        highlightRadius: 14,
      ),
      TourStepSpec(
        targetId: TourTargetId.profilMainMenuCard,
        requiredTab: AppTab.profil,
        title: 'Pusat pengaturan dan laporan toko',
        description:
            'Atur profil toko, template struk, laporan laba rugi, printer Bluetooth, serta putar ulang panduan ini kapan saja lewat menu Panduan aplikasi.',
        actionHint: 'Ketuk area sorotan atau Selesai',
        highlightPadding: EdgeInsets.all(4),
        highlightRadius: 14,
        maxHighlightHeight: 220,
      ),
    ]);
  }

  return steps;
}
