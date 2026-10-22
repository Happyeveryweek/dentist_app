import 'primary_store.dart';

/// Optional, cheaper snapshot reads a primary transaction may implement.
/// Stores that do not implement it fall back to [PrimaryTransaction.listRows].
abstract interface class PrimarySnapshotReads {
  /// Lists rows with [excluded] columns projected as NULL (not transferred).
  Future<List<Map<String, Object?>>> listRowsWithout(
    String table,
    Set<String> excluded,
  );

  /// Total stored bytes of a blob column.
  Future<int> sumBlobBytes(String table, String column);
}

extension PrimarySnapshotReadsFallback on PrimaryTransaction {
  Future<List<Map<String, Object?>>> listRowsExcluding(
    String table,
    Set<String> excluded,
  ) async {
    final self = this;
    if (self is PrimarySnapshotReads) {
      return (self as PrimarySnapshotReads).listRowsWithout(table, excluded);
    }
    return [
      for (final row in await listRows(table))
        {
          for (final e in row.entries)
            e.key: excluded.contains(e.key) ? null : e.value
        },
    ];
  }

  Future<int> blobBytes(String table, String column) async {
    final self = this;
    if (self is PrimarySnapshotReads) {
      return (self as PrimarySnapshotReads).sumBlobBytes(table, column);
    }
    var total = 0;
    for (final row in await listRows(table)) {
      final value = row[column];
      if (value is List<int>) total += value.length;
    }
    return total;
  }
}
