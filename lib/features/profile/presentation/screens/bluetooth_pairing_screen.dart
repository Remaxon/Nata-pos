import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../data/local/database_provider.dart';
import '../../../auth/domain/rbac_guard.dart';
import '../../../auth/providers/session_provider.dart';
import '../../providers/profile_providers.dart';
import '../../services/bluetooth_device_service.dart';

/// Halaman Pairing Bluetooth Scanner & Printer Thermal (`print_bluetooth_thermal`)
/// lengkap dengan tombol **Test Print** terpisah yang aman bila printer mati.
class BluetoothPairingScreen extends ConsumerStatefulWidget {
  const BluetoothPairingScreen({super.key});

  @override
  ConsumerState<BluetoothPairingScreen> createState() =>
      _BluetoothPairingScreenState();
}

class _BluetoothPairingScreenState
    extends ConsumerState<BluetoothPairingScreen> {
  bool _loading = true;
  bool _bluetoothEnabled = false;
  bool _permissionGranted = false;
  bool _connected = false;
  PairedBluetoothDevice? _savedPrinter;
  List<PairedBluetoothDevice> _pairedDevices = const [];

  bool _connecting = false;
  bool _testingPrint = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _refreshDevices(requestPermissionIfNeeded: true);
  }

  Future<void> _refreshDevices({bool requestPermissionIfNeeded = false}) async {
    setState(() {
      _loading = true;
    });
    try {
      final bt = ref.read(bluetoothDeviceServiceProvider);
      var permission = await bt.isPermissionGranted();
      if (!permission && requestPermissionIfNeeded) {
        permission = await bt.requestBluetoothPermission();
      }
      final enabled = await bt.isBluetoothEnabled();
      final connected = permission ? await bt.isConnected() : false;
      final saved = await bt.getSavedPrinter();
      final devices = (enabled && permission)
          ? await bt.getPairedDevices()
          : <PairedBluetoothDevice>[];

      if (!mounted) return;
      setState(() {
        _bluetoothEnabled = enabled;
        _permissionGranted = permission;
        _connected = connected;
        _savedPrinter = saved;
        _pairedDevices = devices;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Gagal memeriksa perangkat Bluetooth: $e';
        _statusIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _requestPermission() async {
    final bt = ref.read(bluetoothDeviceServiceProvider);
    final granted = await bt.requestBluetoothPermission();
    if (!mounted) return;
    if (!granted) {
      setState(() {
        _statusMessage = 'Izin Perangkat Terdekat (Bluetooth) belum diberikan. Ketuk "Buka Pengaturan" jika dialog izin tidak muncul.';
        _statusIsError = true;
      });
    } else {
      setState(() {
        _statusMessage = 'Izin Bluetooth berhasil diaktifkan.';
        _statusIsError = false;
      });
    }
    await _refreshDevices();
  }

  Future<void> _openSettings() async {
    await ref.read(bluetoothDeviceServiceProvider).openAppSettings();
  }

  Future<void> _connectDevice(PairedBluetoothDevice device) async {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _statusMessage = null;
    });
    final res = await ref
        .read(bluetoothDeviceServiceProvider)
        .connectAndSave(device);
    if (!mounted) return;
    setState(() {
      _connecting = false;
      _statusMessage = res.message;
      _statusIsError = !res.isSuccess;
      if (res.isSuccess) {
        _connected = true;
        _savedPrinter = device;
      }
    });
  }

  Future<void> _disconnect() async {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _statusMessage = null;
    });
    final res = await ref.read(bluetoothDeviceServiceProvider).disconnect();
    if (!mounted) return;
    setState(() {
      _connecting = false;
      _connected = false;
      _statusMessage = res.message;
      _statusIsError = !res.isSuccess;
    });
  }

  Future<void> _handleTestPrint() async {
    final store = ref.read(sessionProvider).store;
    if (store == null || _testingPrint) return;

    setState(() {
      _testingPrint = true;
      _statusMessage = null;
    });

    final showLogo = ref.read(receiptShowLogoProvider).value ?? false;
    final res = await ref
        .read(bluetoothDeviceServiceProvider)
        .sendTestPrint(store: store, showLogo: showLogo);

    if (!mounted) return;
    setState(() {
      _testingPrint = false;
      _statusMessage = res.message;
      _statusIsError = !res.isSuccess;
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!RbacGuard.canAccessProfile(session.activeRole)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Akses Ditolak')),
        body: const Center(child: Text('Halaman ini khusus Role Master.')),
      );
    }

    final store = session.store;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Scanner & Printer Bluetooth'),
        actions: [
          IconButton(
            key: const Key('bt_refresh_button'),
            tooltip: 'Segarkan perangkat',
            onPressed: _loading ? null : _refreshDevices,
            icon: const Icon(LucideIcons.refreshCw, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Status Bluetooth & Printer Terhubung
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: _connected
                                ? NataColors.successBg
                                : NataColors.primarySoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            LucideIcons.printer,
                            color: _connected
                                ? NataColors.success
                                : NataColors.primary,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _savedPrinter?.name ?? 'Belum Ada Printer',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NataTextStyles.title,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _connected
                                    ? 'Terhubung · ${_savedPrinter?.macAddress ?? '-'}'
                                    : (_savedPrinter != null
                                          ? 'Tersimpan (${_savedPrinter!.macAddress}) · Belum terhubung'
                                          : 'Pilih printer thermal 58mm/80mm dari daftar di bawah.'),
                                softWrap: true,
                                style: NataTextStyles.caption,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _StatusPill(
                          label: _bluetoothEnabled
                              ? 'Bluetooth Aktif'
                              : 'Bluetooth Mati',
                          isOk: _bluetoothEnabled,
                        ),
                        _StatusPill(
                          label: _permissionGranted
                              ? 'Izin Bluetooth OK'
                              : 'Perlu Izin Bluetooth',
                          isOk: _permissionGranted,
                        ),
                        _StatusPill(
                          label: 'Kertas ${store?.paperSize ?? 58}mm',
                          isOk: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            key: const Key('bt_test_print_button'),
                            onPressed: _testingPrint ? null : _handleTestPrint,
                            icon: _testingPrint
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: NataColors.surface,
                                    ),
                                  )
                                : const Icon(LucideIcons.printer, size: 18),
                            label: Text(
                              _testingPrint ? 'Mencetak...' : 'Test Print',
                            ),
                          ),
                        ),
                        if (_connected) ...[
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: _connecting ? null : _disconnect,
                            child: const Text('Putuskan'),
                          ),
                        ] else if (_savedPrinter != null &&
                            _permissionGranted &&
                            _bluetoothEnabled) ...[
                          const SizedBox(width: 8),
                          OutlinedButton(
                            key: const Key('bt_reconnect_saved_button'),
                            onPressed: _connecting
                                ? null
                                : () => _connectDevice(_savedPrinter!),
                            child: Text(
                              _connecting ? 'Menyambung...' : 'Hubungkan Ulang',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),

            if (!_loading && !_permissionGranted) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('bt_permission_banner'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: NataColors.warningBg,
                  borderRadius: BorderRadius.circular(NataRadius.card),
                  border: Border.all(color: NataColors.warning),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Izin Bluetooth (Android 12+) Diperlukan',
                      style: NataTextStyles.title.copyWith(
                        color: NataColors.warning,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Berikan izin Perangkat Terdekat agar NATA POS dapat membaca daftar printer thermal yang sudah dipasangkan dan menyambungkan otomatis.',
                      softWrap: true,
                      style: NataTextStyles.caption.copyWith(
                        color: NataColors.warning,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            key: const Key('bt_request_permission_button'),
                            onPressed: _requestPermission,
                            child: const Text('Minta Izin Bluetooth'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          key: const Key('bt_open_settings_button'),
                          onPressed: _openSettings,
                          child: const Text('Pengaturan'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],

            if (_statusMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('bt_status_banner'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _statusIsError
                      ? NataColors.dangerBg
                      : NataColors.successBg,
                  borderRadius: BorderRadius.circular(NataRadius.button),
                  border: Border.all(
                    color: _statusIsError
                        ? NataColors.danger
                        : NataColors.success,
                  ),
                ),
                child: Text(
                  _statusMessage!,
                  softWrap: true,
                  style: NataTextStyles.caption.copyWith(
                    color: _statusIsError
                        ? NataColors.danger
                        : NataColors.success,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],

            const SizedBox(height: 16),
            // Info Scanner Barcode Bluetooth (HID)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: NataColors.primarySoft,
                borderRadius: BorderRadius.circular(NataRadius.card),
                border: Border.all(color: NataColors.primaryBorder),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    LucideIcons.scanBarcode,
                    color: NataColors.primaryDark,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Barcode Scanner Bluetooth & Kamera HP',
                          style: NataTextStyles.title.copyWith(
                            color: NataColors.primaryDark,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Scanner Bluetooth (mode HID) cukup dipasangkan lewat Pengaturan Bluetooth HP dan otomatis siap memindai di kolom pencarian Kasir. Tanpa scanner fisik, gunakan Mode Scan Kamera di Tab Kasir.',
                          softWrap: true,
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.primaryDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Daftar Perangkat Bluetooth Terpasang (Paired)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Printer Bluetooth Terpasang (Paired)',
                    style: NataTextStyles.title,
                  ),
                ),
                TextButton(
                  onPressed: _loading ? null : _refreshDevices,
                  child: const Text('Muat Ulang'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(color: NataColors.primary),
                ),
              )
            else if (_pairedDevices.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        LucideIcons.bluetooth,
                        size: 36,
                        color: NataColors.textMuted,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Belum ada printer Bluetooth terpasang',
                        textAlign: TextAlign.center,
                        style: NataTextStyles.title,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Pasangkan printer thermal (mis. RPP02N / Epson / Panda) di Pengaturan Bluetooth Android lalu ketuk Muat Ulang.',
                        textAlign: TextAlign.center,
                        softWrap: true,
                        style: NataTextStyles.caption,
                      ),
                    ],
                  ),
                ),
              )
            else
              for (final device in _pairedDevices) ...[
                Card(
                  child: ListTile(
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: NataColors.primarySoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        LucideIcons.bluetooth,
                        color: NataColors.primary,
                        size: 18,
                      ),
                    ),
                    title: Text(
                      device.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NataTextStyles.title,
                    ),
                    subtitle: Text(
                      device.macAddress,
                      style: NataTextStyles.caption,
                    ),
                    trailing: FilledButton(
                      onPressed: _connecting
                          ? null
                          : () => _connectDevice(device),
                      child: Text(
                        _connected &&
                                _savedPrinter?.macAddress == device.macAddress
                            ? 'Terhubung'
                            : 'Hubungkan',
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
          ],
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.isOk});

  final String label;
  final bool isOk;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isOk ? NataColors.successBg : NataColors.warningBg,
        borderRadius: BorderRadius.circular(NataRadius.pill),
      ),
      child: Text(
        label,
        style: NataTextStyles.caption.copyWith(
          color: isOk ? NataColors.success : NataColors.warning,
        ),
      ),
    );
  }
}
