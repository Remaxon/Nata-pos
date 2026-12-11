import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/currency_formatter.dart';
import '../../../data/local/app_database.dart';
import '../../auth/providers/session_provider.dart';
import '../domain/cart_models.dart';

/// Riverpod 3.x [Notifier] untuk mengelola keranjang POS, validasi stok ketat,
/// serta validasi diskon per-item & diskon nota (**TC-05**).
class CartNotifier extends Notifier<CartState> {
  @override
  CartState build() {
    // Otomatis kosongkan keranjang saat ganti pengguna / ganti shift
    ref.watch(sessionProvider.select((s) => s.activeUserId));
    return const CartState();
  }

  /// Menambahkan produk dengan satuan terpilih ke keranjang.
  /// Memvalidasi total pemakaian satuan dasar terhadap `product.stockQty`.
  CartMutationResult addItem({
    required Product product,
    required ProductUnit unit,
    int qty = 1,
  }) {
    if (qty < 1) {
      return const CartMutationResult.failure('Jumlah barang minimal 1.');
    }
    if (product.isArchived) {
      return CartMutationResult.failure(
        '${product.name} sudah diarsipkan dan tidak dapat dijual.',
      );
    }
    if (product.stockQty <= 0) {
      return CartMutationResult.failure(
        'Stok ${product.name} habis (0 ${product.baseUnit}).',
      );
    }

    final currentUsedBase = state.baseUnitsInCartForProduct(product.productId);
    final requestedBase = qty * unit.conversionQty;
    if (currentUsedBase + requestedBase > product.stockQty) {
      return CartMutationResult.failure(
        'Stok ${product.name} tidak mencukupi (tersedia ${product.stockQty} ${product.baseUnit}).',
      );
    }

    final key = '${product.productId}::${unit.unitId}';
    final existingIndex = state.items.indexWhere((e) => e.key == key);
    final updated = List<CartItem>.from(state.items);
    late final CartItem resultingItem;

    if (existingIndex >= 0) {
      final existing = updated[existingIndex];
      resultingItem = existing.copyWith(
        product: product,
        unit: unit,
        qty: existing.qty + qty,
      );
      updated[existingIndex] = resultingItem;
    } else {
      resultingItem = CartItem(product: product, unit: unit, qty: qty);
      updated.add(resultingItem);
    }

    state = state.copyWith(items: updated);
    return CartMutationResult.success(item: resultingItem);
  }

  /// Mengubah qty item pada keranjang (hapus jika `newQty <= 0`, tolak jika
  /// melebihi stok tersedia).
  CartMutationResult updateItemQty(String key, int newQty) {
    final index = state.items.indexWhere((e) => e.key == key);
    if (index < 0) {
      return const CartMutationResult.failure(
        'Item tidak ditemukan di keranjang.',
      );
    }

    final existing = state.items[index];
    if (newQty <= 0) {
      removeItem(key);
      return const CartMutationResult.success();
    }

    final otherUnitsBase = state.items
        .where(
          (e) =>
              e.product.productId == existing.product.productId && e.key != key,
        )
        .fold<int>(0, (sum, e) => sum + e.baseUnitsUsed);
    final requestedBase = newQty * existing.unit.conversionQty;
    if (otherUnitsBase + requestedBase > existing.product.stockQty) {
      return CartMutationResult.failure(
        'Stok ${existing.product.name} tidak mencukupi (tersedia ${existing.product.stockQty} ${existing.product.baseUnit}).',
      );
    }

    final newGross = newQty * existing.unit.unitPrice;
    final clampedItemDiscount = existing.itemDiscount > newGross
        ? newGross
        : existing.itemDiscount;

    final updated = List<CartItem>.from(state.items);
    final nextItem = existing.copyWith(
      qty: newQty,
      itemDiscount: clampedItemDiscount,
    );
    updated[index] = nextItem;

    final nextSubtotal = updated.fold<int>(
      0,
      (sum, item) => sum + item.lineSubtotal,
    );
    final nextOrderDiscount = state.orderDiscount > nextSubtotal
        ? nextSubtotal
        : state.orderDiscount;

    state = CartState(items: updated, orderDiscount: nextOrderDiscount);
    return CartMutationResult.success(item: nextItem);
  }

  /// Menyetel diskon per-item dengan validasi keras `0 <= discount <= grossSubtotal`.
  CartMutationResult setItemDiscount(String key, int discount) {
    final index = state.items.indexWhere((e) => e.key == key);
    if (index < 0) {
      return const CartMutationResult.failure(
        'Item tidak ditemukan di keranjang.',
      );
    }
    final existing = state.items[index];
    if (discount < 0) {
      return const CartMutationResult.failure(
        'Diskon item tidak boleh bernilai negatif.',
      );
    }
    if (discount > existing.grossSubtotal) {
      return CartMutationResult.failure(
        'Diskon item maksimal ${formatRupiah(existing.grossSubtotal)}.',
      );
    }

    final updated = List<CartItem>.from(state.items);
    final nextItem = existing.copyWith(itemDiscount: discount);
    updated[index] = nextItem;

    final nextSubtotal = updated.fold<int>(
      0,
      (sum, item) => sum + item.lineSubtotal,
    );
    final nextOrderDiscount = state.orderDiscount > nextSubtotal
        ? nextSubtotal
        : state.orderDiscount;

    state = CartState(items: updated, orderDiscount: nextOrderDiscount);
    return CartMutationResult.success(item: nextItem);
  }

  /// Menyetel diskon total nota dengan validasi keras `0 <= discount <= subtotal`.
  CartMutationResult setOrderDiscount(int discount) {
    if (discount < 0) {
      return const CartMutationResult.failure(
        'Diskon nota tidak boleh bernilai negatif.',
      );
    }
    if (discount > state.subtotal) {
      return CartMutationResult.failure(
        'Diskon nota (${formatRupiah(discount)}) tidak boleh melebihi subtotal (${formatRupiah(state.subtotal)}).',
      );
    }
    state = state.copyWith(orderDiscount: discount);
    return const CartMutationResult.success();
  }

  void removeItem(String key) {
    final updated = state.items.where((e) => e.key != key).toList();
    final nextSubtotal = updated.fold<int>(
      0,
      (sum, item) => sum + item.lineSubtotal,
    );
    final nextOrderDiscount = state.orderDiscount > nextSubtotal
        ? nextSubtotal
        : state.orderDiscount;
    state = CartState(items: updated, orderDiscount: nextOrderDiscount);
  }

  void clearCart() {
    state = const CartState();
  }
}

final cartProvider = NotifierProvider<CartNotifier, CartState>(
  CartNotifier.new,
);
