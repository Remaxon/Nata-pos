/// Helper memecah query `IN (...)` menjadi potongan kecil (default 500 elemen)
/// agar aman terhadap batas `SQLITE_MAX_VARIABLE_NUMBER` (999 pada Android lama)
/// saat jumlah produk, transaksi, atau kasbon mencapai ribuan baris.
Future<List<R>> fetchInChunks<T, R>(
  Iterable<T> ids,
  Future<List<R>> Function(List<T> chunk) fetcher, {
  int chunkSize = 500,
}) async {
  final list = ids.toList(growable: false);
  if (list.isEmpty) return <R>[];
  if (list.length <= chunkSize) {
    return fetcher(list);
  }
  final results = <R>[];
  for (var i = 0; i < list.length; i += chunkSize) {
    final end = (i + chunkSize < list.length) ? i + chunkSize : list.length;
    final part = await fetcher(list.sublist(i, end));
    results.addAll(part);
  }
  return results;
}
