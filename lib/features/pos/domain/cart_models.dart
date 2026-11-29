import '../../../core/utils/unit_converter.dart';
import '../../../data/local/app_database.dart';

/// Satu baris item pada keranjang Kasir POS (mengikat produk & satuan terpilih).
class CartItem {
  const CartItem({
    required this.product,
    required this.unit,
    required this.qty,
    this.itemDiscount = 0,
  });

  final Product product;
  final ProductUnit unit;
  final int qty;
  final int itemDiscount;

  /// Kunci unik gabungan produk + satuan agar kasir bisa menjual 1 Dus + 2 Botol.
  String get key => '${product.productId}::${unit.unitId}';

  /// Total satuan dasar (`base_unit`) yang akan dipotong saat checkout.
  int get baseUnitsUsed => UnitConverter.toBaseUnits(
        qty: qty,
        conversionQty: unit.conversionQty,
      );

  /// Subtotal kotor sebelum diskon per-item.
  int get grossSubtotal => qty * unit.unitPrice;

  /// Subtotal bersih baris setelah diskon per-item (`>= 0`).
  int get lineSubtotal => UnitConverter.calculateLineSubtotal(
        qty: qty,
        unitPrice: unit.unitPrice,
        itemDiscount: itemDiscount,
      );

  /// HPP snapshot per 1 satuan terpilih (`cost_price * conversion_qty`).
  int get unitHppSnapshot => UnitConverter.calculateUnitHpp(
        baseCostPrice: product.costPrice,
        conversionQty: unit.conversionQty,
      );

  CartItem copyWith({
    Product? product,
    ProductUnit? unit,
    int? qty,
    int? itemDiscount,
  }) {
    return CartItem(
      product: product ?? this.product,
      unit: unit ?? this.unit,
      qty: qty ?? this.qty,
      itemDiscount: itemDiscount ?? this.itemDiscount,
    );
  }
}

/// State keranjang belanja POS (seluruh nominal `int` Rupiah, non-negatif).
class CartState {
  const CartState({
    this.items = const [],
    this.orderDiscount = 0,
  });

  final List<CartItem> items;
  final int orderDiscount;

  bool get isEmpty => items.isEmpty;
  bool get isNotEmpty => items.isNotEmpty;

  /// Total jumlah satuan item di keranjang.
  int get totalQty => items.fold(0, (sum, item) => sum + item.qty);

  /// Subtotal seluruh item (setelah diskon item masing-masing).
  int get subtotal => items.fold(0, (sum, item) => sum + item.lineSubtotal);

  /// Total akumulasi diskon per-item.
  int get totalItemDiscounts =>
      items.fold(0, (sum, item) => sum + item.itemDiscount);

  /// Total seluruh diskon (diskon item + diskon nota).
  int get totalDiscounts => totalItemDiscounts + orderDiscount;

  /// Total akhir yang harus dibayar (`>= 0`).
  int get totalAmount {
    final total = subtotal - orderDiscount;
    return total < 0 ? 0 : total;
  }

  /// Total satuan dasar (`base_unit`) terpakai di keranjang untuk [productId].
  int baseUnitsInCartForProduct(String productId) {
    return items
        .where((item) => item.product.productId == productId)
        .fold(0, (sum, item) => sum + item.baseUnitsUsed);
  }

  /// Total jumlah item di keranjang untuk satu [productId] (lintas satuan).
  int totalQtyForProduct(String productId) {
    return items
        .where((item) => item.product.productId == productId)
        .fold(0, (sum, item) => sum + item.qty);
  }

  CartItem? findByKey(String key) {
    for (final item in items) {
      if (item.key == key) return item;
    }
    return null;
  }

  CartState copyWith({
    List<CartItem>? items,
    int? orderDiscount,
  }) {
    return CartState(
      items: items ?? this.items,
      orderDiscount: orderDiscount ?? this.orderDiscount,
    );
  }
}

/// Hasil operasi mutasi keranjang beserta pesan validasi (untuk UI & TC-05).
class CartMutationResult {
  const CartMutationResult.success({this.item})
      : isSuccess = true,
        errorMessage = null;

  const CartMutationResult.failure(this.errorMessage)
      : isSuccess = false,
        item = null;

  final bool isSuccess;
  final String? errorMessage;
  final CartItem? item;
}
