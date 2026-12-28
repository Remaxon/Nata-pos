import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/services/app_error_logger.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/nata_bottom_sheet.dart';
import '../../../../data/local/app_database.dart';
import '../../../../data/local/database_provider.dart';
import '../../../auth/providers/session_provider.dart';
import '../../../catalog/providers/product_search_provider.dart';
import '../../../cloud/providers/cloud_sync_provider.dart';
import '../../../profile/providers/profile_providers.dart';
import '../../../transactions/providers/transactions_provider.dart';
import '../../data/checkout_repository.dart';
import '../../domain/cart_models.dart';
import '../../providers/cart_provider.dart';

/// Menghasilkan tombol saran nominal cepat Tunai (`Uang Pas` + 2 pecahan Rupiah
/// terdekat di atas [totalAmount]) agar tetap relevan untuk nominal berapapun.
List<({String label, int value})> buildQuickCashAmounts(int totalAmount) {
  if (totalAmount <= 0) {
    return const [(label: 'Uang Pas', value: 0)];
  }

  const baseDenominations = <int>[2000, 5000, 10000, 20000, 50000, 100000];

  final suggestions = <int>[];
  if (totalAmount < 50000) {
    for (final denom in baseDenominations) {
      if (denom > totalAmount) {
        suggestions.add(denom);
        if (suggestions.length == 2) break;
      }
    }
  } else {
    final next50k = ((totalAmount ~/ 50000) + 1) * 50000;
    suggestions.add(next50k);
    suggestions.add(next50k + 50000);
  }

  return <({String label, int value})>[
    (label: 'Uang Pas', value: totalAmount),
    for (final amount in suggestions)
      (label: formatRupiah(amount), value: amount),
  ];
}

/// Layar 10, 11, & 12 — Checkout Responsif:
/// - HP (`< 600dp`): Bottom sheet vertikal via [showNataModalBottomSheet].
/// - Tablet (`>= 600dp`): Dialog 2 kolom lebar agar seluruh rincian item,
///   metode bayar, & tombol proses langsung terlihat utuh tanpa scroll utama.
Future<CheckoutReceipt?> showCheckoutSheet({required BuildContext context}) {
  final isTablet =
      MediaQuery.sizeOf(context).width >= NataConstants.tabletBreakpoint;
  if (!isTablet) {
    return showNataModalBottomSheet<CheckoutReceipt>(
      context: context,
      builder: (_) => const _CheckoutSheetBody(isTabletDialog: false),
    );
  }

  return showDialog<CheckoutReceipt>(
    context: context,
    builder: (ctx) {
      final media = MediaQuery.of(ctx);
      final maxAvailableHeight = math.max(
        320.0,
        media.size.height - media.viewInsets.bottom - 32,
      );
      final dialogHeight = math.min(620.0, maxAvailableHeight);

      return Dialog(
        key: const Key('tablet_checkout_dialog'),
        backgroundColor: NataColors.surface,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NataRadius.card),
          side: const BorderSide(color: NataColors.border, width: 1),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 880, maxHeight: dialogHeight),
          child: const Padding(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: _CheckoutSheetBody(isTabletDialog: true),
          ),
        ),
      );
    },
  );
}

class _CheckoutSheetBody extends ConsumerStatefulWidget {
  const _CheckoutSheetBody({required this.isTabletDialog});

  final bool isTabletDialog;

  @override
  ConsumerState<_CheckoutSheetBody> createState() => _CheckoutSheetBodyState();
}

class _CheckoutSheetBodyState extends ConsumerState<_CheckoutSheetBody> {
  String _paymentMethod = PaymentMethod.tunai;
  final _orderDiscountController = TextEditingController();
  final _paidAmountController = TextEditingController();
  final _customerNameController = TextEditingController();
  final _customerPhoneController = TextEditingController();
  final _customerAddressController = TextEditingController();
  bool _processing = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    final cart = ref.read(cartProvider);
    if (cart.orderDiscount > 0) {
      _orderDiscountController.text = '${cart.orderDiscount}';
    }
    _paidAmountController.text = '${cart.totalAmount}';
  }

  @override
  void dispose() {
    _orderDiscountController.dispose();
    _paidAmountController.dispose();
    _customerNameController.dispose();
    _customerPhoneController.dispose();
    _customerAddressController.dispose();
    super.dispose();
  }

  void _syncInputsAfterCartChange({bool updatePaidToTotal = false}) {
    final nextCart = ref.read(cartProvider);
    final nextDiscountText = nextCart.orderDiscount > 0
        ? '${nextCart.orderDiscount}'
        : '';
    if (_orderDiscountController.text.trim() != nextDiscountText) {
      _orderDiscountController.text = nextDiscountText;
    }

    final currentPaid = int.tryParse(_paidAmountController.text.trim()) ?? 0;
    if (updatePaidToTotal || currentPaid < nextCart.totalAmount) {
      _paidAmountController.text = '${nextCart.totalAmount}';
    }
  }

  void _applyOrderDiscount(String raw) {
    final value = raw.trim().isEmpty ? 0 : (int.tryParse(raw.trim()) ?? -1);
    final res = ref.read(cartProvider.notifier).setOrderDiscount(value);
    setState(() {
      _errorMsg = res.isSuccess ? null : res.errorMessage;
      if (res.isSuccess) {
        final newTotal = ref.read(cartProvider).totalAmount;
        final currentPaid =
            int.tryParse(_paidAmountController.text.trim()) ?? 0;
        if (currentPaid < newTotal) {
          _paidAmountController.text = '$newTotal';
        }
      }
    });
  }

  Future<void> _editItemDiscount(CartItem item) async {
    final applied = await showDialog<bool>(
      context: context,
      builder: (_) => _ItemDiscountDialog(
        item: item,
        onApply: (parsed) =>
            ref.read(cartProvider.notifier).setItemDiscount(item.key, parsed),
      ),
    );
    if (applied == true && mounted) {
      setState(() {
        _syncInputsAfterCartChange(updatePaidToTotal: true);
      });
    }
  }

  Future<void> _processCheckout() async {
    if (_processing) return;
    final cart = ref.read(cartProvider);
    final session = ref.read(sessionProvider);
    if (session.storeId == null || session.activeUserId == null) return;

    final rawDiscount = _orderDiscountController.text.trim();
    final parsedDiscount = rawDiscount.isEmpty
        ? 0
        : (int.tryParse(rawDiscount) ?? -1);
    if (parsedDiscount < 0 || parsedDiscount > cart.subtotal) {
      setState(() {
        _errorMsg =
            'Diskon nota harus antara Rp0 dan ${formatRupiah(cart.subtotal)}.';
      });
      return;
    }

    final paidAmount = _paymentMethod == PaymentMethod.tunai
        ? (int.tryParse(_paidAmountController.text.trim()) ?? 0)
        : (_paymentMethod == PaymentMethod.kasbon ? 0 : cart.totalAmount);

    setState(() {
      _processing = true;
      _errorMsg = null;
    });

    try {
      final receipt = await ref
          .read(checkoutRepositoryProvider)
          .processCheckout(
            CheckoutRequest(
              storeId: session.storeId!,
              cashierId: session.activeUserId!,
              cashierRole: session.activeRole,
              items: cart.items,
              orderDiscount: parsedDiscount,
              paymentMethod: _paymentMethod,
              paidAmount: paidAmount,
              customerName: _customerNameController.text,
              customerPhone: _customerPhoneController.text,
              customerAddress: _customerAddressController.text,
            ),
          );

      ref.read(cartProvider.notifier).clearCart();
      ref.invalidate(storeCatalogProvider);
      ref.invalidate(productSearchResultsProvider);
      ref.invalidate(transactionHistoryProvider);
      ref.invalidate(kasbonListProvider);
      ref.invalidate(activityLogsProvider);
      ref.invalidate(monthlyProfitLossProvider);
      await ref.read(cloudSyncProvider.notifier).refreshStatus();

      if (mounted) Navigator.of(context).pop(receipt);
    } on CheckoutValidationException catch (e) {
      if (mounted) setState(() => _errorMsg = e.message);
    } catch (e, st) {
      AppErrorLogger.instance.recordError(
        error: e,
        stackTrace: st,
        source: AppErrorSource.appAction,
        context: 'CheckoutSheet._processCheckout',
      );
      if (mounted) setState(() => _errorMsg = 'Gagal menyimpan transaksi: $e');
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Widget _buildHeader(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text('Keranjang & Checkout', style: NataTextStyles.headline),
        ),
        IconButton(
          tooltip: 'Tutup',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(LucideIcons.x, size: 20),
        ),
      ],
    );
  }

  Widget _buildCartItemRow(CartItem item) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.product.name,
                  style: NataTextStyles.title.copyWith(fontSize: 14),
                ),
                Text(
                  '${item.qty} ${item.unit.unitName} × ${formatRupiah(item.unit.unitPrice)}',
                  style: NataTextStyles.caption,
                ),
                if (item.itemDiscount > 0)
                  Text(
                    'Diskon item: -${formatRupiah(item.itemDiscount)}',
                    style: NataTextStyles.caption.copyWith(
                      color: NataColors.danger,
                    ),
                  ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatRupiah(item.lineSubtotal),
                style: NataTextStyles.price,
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _editItemDiscount(item),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: NataColors.primarySoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Diskon',
                        style: NataTextStyles.caption.copyWith(
                          color: NataColors.primaryDark,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    key: Key('checkout_item_minus_${item.key}'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      ref
                          .read(cartProvider.notifier)
                          .updateItemQty(item.key, item.qty - 1);
                      setState(() {
                        _errorMsg = null;
                        _syncInputsAfterCartChange();
                      });
                    },
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: NataColors.background,
                        border: Border.all(color: NataColors.border),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(LucideIcons.minus, size: 14),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      '${item.qty}',
                      style: NataTextStyles.bodyTabular.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  InkWell(
                    key: Key('checkout_item_plus_${item.key}'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      final res = ref
                          .read(cartProvider.notifier)
                          .updateItemQty(item.key, item.qty + 1);
                      setState(() {
                        if (!res.isSuccess) {
                          _errorMsg = res.errorMessage;
                        } else {
                          _errorMsg = null;
                          _syncInputsAfterCartChange();
                        }
                      });
                    },
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: NataColors.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        LucideIcons.plus,
                        size: 14,
                        color: NataColors.surface,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOrderSummary(CartState cart) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NataColors.background,
        borderRadius: BorderRadius.circular(NataRadius.button),
        border: Border.all(color: NataColors.border),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Subtotal', style: NataTextStyles.caption),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  formatRupiah(cart.subtotal),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NataTextStyles.bodyTabular.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('checkout_order_discount_field'),
            controller: _orderDiscountController,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: _applyOrderDiscount,
            decoration: const InputDecoration(
              labelText: 'Diskon Total Nota (Rp)',
              hintText: '0',
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Total Bayar', style: NataTextStyles.title),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    formatRupiah(cart.totalAmount),
                    key: const Key('checkout_total_amount'),
                    style: NataTextStyles.displayTotal.copyWith(
                      color: NataColors.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentMethodSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Metode Pembayaran', style: NataTextStyles.title),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final method in const [
              (id: PaymentMethod.tunai, label: 'Tunai'),
              (id: PaymentMethod.transfer, label: 'Transfer'),
              (id: PaymentMethod.qris, label: 'QRIS'),
              (id: PaymentMethod.kasbon, label: 'Kasbon'),
            ]) ...[
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: InkWell(
                    key: Key('payment_method_${method.id}'),
                    borderRadius: BorderRadius.circular(NataRadius.input),
                    onTap: () => setState(() {
                      _paymentMethod = method.id;
                      _errorMsg = null;
                    }),
                    child: Container(
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _paymentMethod == method.id
                            ? NataColors.primarySoft
                            : NataColors.surface,
                        borderRadius: BorderRadius.circular(NataRadius.input),
                        border: Border.all(
                          color: _paymentMethod == method.id
                              ? NataColors.primary
                              : NataColors.border,
                          width: _paymentMethod == method.id ? 1.5 : 1,
                        ),
                      ),
                      child: Text(
                        method.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NataTextStyles.caption.copyWith(
                          color: _paymentMethod == method.id
                              ? NataColors.primaryDark
                              : NataColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildPaymentPanel({
    required CartState cart,
    required Store? store,
    required List<({String label, int value})> quickAmounts,
    required int paidParsed,
    required int changePreview,
  }) {
    if (_paymentMethod == PaymentMethod.tunai) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (var i = 0; i < quickAmounts.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    key: Key('quick_cash_button_$i'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: paidParsed == quickAmounts[i].value
                          ? NataColors.primary
                          : NataColors.surface,
                      foregroundColor: paidParsed == quickAmounts[i].value
                          ? NataColors.surface
                          : NataColors.textPrimary,
                      side: BorderSide(
                        color: paidParsed == quickAmounts[i].value
                            ? NataColors.primary
                            : NataColors.border,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: () {
                      setState(() {
                        _paidAmountController.text = '${quickAmounts[i].value}';
                        _errorMsg = null;
                      });
                    },
                    child: Text(
                      quickAmounts[i].label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('checkout_paid_amount_field'),
            controller: _paidAmountController,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() => _errorMsg = null),
            decoration: const InputDecoration(labelText: 'Uang Diterima (Rp)'),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: changePreview >= 0
                  ? NataColors.successBg
                  : NataColors.dangerBg,
              borderRadius: BorderRadius.circular(NataRadius.input),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  changePreview >= 0 ? 'Kembalian' : 'Kurang Bayar',
                  style: NataTextStyles.caption.copyWith(
                    color: changePreview >= 0
                        ? NataColors.success
                        : NataColors.danger,
                  ),
                ),
                Text(
                  formatRupiah(changePreview.abs()),
                  style: NataTextStyles.price.copyWith(
                    color: changePreview >= 0
                        ? NataColors.success
                        : NataColors.danger,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (_paymentMethod == PaymentMethod.transfer) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: NataColors.primarySoft,
          border: Border.all(color: NataColors.primaryBorder),
          borderRadius: BorderRadius.circular(NataRadius.button),
        ),
        child: Row(
          children: [
            const Icon(
              LucideIcons.landmark,
              color: NataColors.primaryDark,
              size: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Pastikan bukti transfer sebesar ${formatRupiah(cart.totalAmount)} sudah masuk ke rekening toko sebelum konfirmasi.',
                style: NataTextStyles.caption.copyWith(
                  color: NataColors.primaryDark,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_paymentMethod == PaymentMethod.qris) {
      return _QrisStaticPanel(
        storeName: store?.storeName ?? 'TOKO NATA',
        qrisImagePath: store?.qrisImagePath,
        totalAmount: cart.totalAmount,
        qrSize: widget.isTabletDialog ? 136 : 180,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('kasbon_customer_name_field'),
          controller: _customerNameController,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Nama Pelanggan *',
            hintText: 'Contoh: Bu Sari',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('kasbon_customer_phone_field'),
          controller: _customerPhoneController,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Nomor WhatsApp (Opsional)',
            hintText: 'Contoh: 0812-3456-7890',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('kasbon_customer_address_field'),
          controller: _customerAddressController,
          textCapitalization: TextCapitalization.sentences,
          maxLines: 2,
          minLines: 1,
          decoration: const InputDecoration(
            labelText: 'Alamat (Opsional)',
            hintText: 'Contoh: RT 03 / Jl. Melati No. 5',
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Nomor WhatsApp & alamat membantu membedakan pembeli lama/baru serta memudahkan pengiriman nota WA.',
          softWrap: true,
          style: NataTextStyles.caption.copyWith(
            color: NataColors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildErrorBanner() {
    if (_errorMsg == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        key: const Key('checkout_error_banner'),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: NataColors.dangerBg,
          borderRadius: BorderRadius.circular(NataRadius.input),
        ),
        child: Text(
          _errorMsg!,
          style: NataTextStyles.caption.copyWith(color: NataColors.danger),
        ),
      ),
    );
  }

  Widget _buildSubmitButton() {
    return FilledButton(
      key: const Key('checkout_submit_button'),
      onPressed: _processing ? null : _processCheckout,
      child: Text(
        _processing
            ? 'Menyimpan Transaksi...'
            : switch (_paymentMethod) {
                PaymentMethod.qris => 'Konfirmasi Sudah Dibayar',
                PaymentMethod.kasbon => 'Catat ke Buku Kasbon',
                PaymentMethod.transfer => 'Konfirmasi Transfer Diterima',
                _ => 'Proses Pembayaran',
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final store = ref.watch(sessionProvider).store;

    if (cart.isEmpty) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Keranjang kosong.', style: NataTextStyles.title),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Tutup'),
          ),
        ],
      );
    }

    final paidParsed = int.tryParse(_paidAmountController.text.trim()) ?? 0;
    final changePreview = paidParsed - cart.totalAmount;
    final quickAmounts = buildQuickCashAmounts(cart.totalAmount);

    if (widget.isTabletDialog) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(context),
          const Divider(),
          const SizedBox(height: 10),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Kolom Kiri Tablet: Daftar Item (scroll internal) + Ringkasan Total
                Expanded(
                  flex: 11,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Rincian Barang (${cart.totalQty} item)',
                        style: NataTextStyles.title,
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: ListView.builder(
                          padding: const EdgeInsets.only(right: 8),
                          itemCount: cart.items.length,
                          itemBuilder: (_, index) =>
                              _buildCartItemRow(cart.items[index]),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _buildOrderSummary(cart),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: VerticalDivider(width: 1, thickness: 1),
                ),
                // Kolom Kanan Tablet: Metode Bayar + Nominal + Kembalian + Tombol Proses
                Expanded(
                  flex: 10,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildPaymentMethodSelector(),
                      const SizedBox(height: 12),
                      Expanded(
                        child: SingleChildScrollView(
                          child: _buildPaymentPanel(
                            cart: cart,
                            store: store,
                            quickAmounts: quickAmounts,
                            paidParsed: paidParsed,
                            changePreview: changePreview,
                          ),
                        ),
                      ),
                      _buildErrorBanner(),
                      const SizedBox(height: 12),
                      _buildSubmitButton(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(context),
        const Divider(),
        const SizedBox(height: 10),
        for (final item in cart.items) _buildCartItemRow(item),
        _buildOrderSummary(cart),
        const SizedBox(height: 14),
        _buildPaymentMethodSelector(),
        const SizedBox(height: 12),
        _buildPaymentPanel(
          cart: cart,
          store: store,
          quickAmounts: quickAmounts,
          paidParsed: paidParsed,
          changePreview: changePreview,
        ),
        _buildErrorBanner(),
        const SizedBox(height: 16),
        _buildSubmitButton(),
      ],
    );
  }
}

/// Layar 11 — Kartu QRIS Statis Offline Lokal (tanpa payment gateway berbayar).
class _QrisStaticPanel extends StatelessWidget {
  const _QrisStaticPanel({
    required this.storeName,
    required this.qrisImagePath,
    required this.totalAmount,
    this.qrSize = 180,
  });

  final String storeName;
  final String? qrisImagePath;
  final int totalAmount;
  final double qrSize;

  @override
  Widget build(BuildContext context) {
    final hasLocalFile =
        qrisImagePath != null &&
        qrisImagePath!.trim().isNotEmpty &&
        File(qrisImagePath!).existsSync();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NataColors.surface,
        borderRadius: BorderRadius.circular(NataRadius.card),
        border: Border.all(color: NataColors.primaryBorder),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: NataColors.textPrimary,
              borderRadius: BorderRadius.circular(NataRadius.pill),
            ),
            child: Text(
              'QRIS STATIS OFFLINE',
              style: NataTextStyles.caption.copyWith(color: NataColors.surface),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            storeName.toUpperCase(),
            style: NataTextStyles.title,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          if (hasLocalFile)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(qrisImagePath!),
                width: qrSize,
                height: qrSize,
                fit: BoxFit.contain,
              ),
            )
          else
            Container(
              width: qrSize,
              height: qrSize,
              decoration: BoxDecoration(
                color: NataColors.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: NataColors.border),
              ),
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.qrCode,
                    size: qrSize * 0.42,
                    color: NataColors.textPrimary,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Atur gambar QRIS di Profil',
                    textAlign: TextAlign.center,
                    style: NataTextStyles.caption,
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          Text(
            'Pembeli scan QR toko & masukkan nominal ${formatRupiah(totalAmount)}',
            textAlign: TextAlign.center,
            style: NataTextStyles.caption,
          ),
          const SizedBox(height: 4),
          Text(
            'Berlaku offline · Cek bukti bayar di HP pembeli',
            textAlign: TextAlign.center,
            style: NataTextStyles.caption.copyWith(
              color: NataColors.primaryDark,
            ),
          ),
        ],
      ),
    );
  }
}

/// Dialog Diskon Item dengan lifecycle `TextEditingController` aman di `State.dispose()`.
class _ItemDiscountDialog extends StatefulWidget {
  const _ItemDiscountDialog({required this.item, required this.onApply});

  final CartItem item;
  final CartMutationResult Function(int discount) onApply;

  @override
  State<_ItemDiscountDialog> createState() => _ItemDiscountDialogState();
}

class _ItemDiscountDialogState extends State<_ItemDiscountDialog> {
  late final TextEditingController _controller;
  String? _dialogError;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.item.itemDiscount > 0 ? '${widget.item.itemDiscount}' : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Diskon · ${widget.item.product.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Subtotal item: ${formatRupiah(widget.item.grossSubtotal)}',
            style: NataTextStyles.caption,
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: 'Nominal Diskon Item (Rp)',
              hintText: '0',
              errorText: _dialogError,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () {
            final raw = _controller.text.trim();
            final parsed = raw.isEmpty ? 0 : (int.tryParse(raw) ?? -1);
            final res = widget.onApply(parsed);
            if (!res.isSuccess) {
              setState(() => _dialogError = res.errorMessage);
              return;
            }
            Navigator.of(context).pop(true);
          },
          child: const Text('Terapkan'),
        ),
      ],
    );
  }
}
