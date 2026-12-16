import 'package:flutter/foundation.dart';

import '../internal/data_grid/semi_types.dart';

String _colToKey(SemiGridColumn column) =>
    column.id ?? '${column.group ?? ''}/${column.title}';

bool _looseCompareCol(SemiGridColumn a, String key) => _colToKey(a) == key;

double _sortIndexFor(
  SemiGridColumn needle,
  List<SemiGridColumn> current,
  List<String> keys,
) {
  final index = current.indexOf(needle);
  if (index == -1) return double.maxFinite;
  final remapped = keys.indexWhere((key) => _looseCompareCol(needle, key));
  if (remapped != -1) return remapped.toDouble();
  for (var n = index; n >= 0; n--) {
    final ind = keys.indexWhere((key) => _looseCompareCol(current[n], key));
    if (ind != -1) return ind + 0.5;
  }
  return -1;
}

List<SemiGridColumn> _orderColumns(
  List<SemiGridColumn> columnsIn,
  List<String> keys,
) {
  final indexed = [
    for (var i = 0; i < columnsIn.length; i++) (column: columnsIn[i], index: i),
  ];
  indexed.sort((a, b) {
    final orderA = _sortIndexFor(a.column, columnsIn, keys);
    final orderB = _sortIndexFor(b.column, columnsIn, keys);
    final byOrder = orderA.compareTo(orderB);
    return byOrder != 0 ? byOrder : a.index.compareTo(b.index);
  });
  return [for (final entry in indexed) entry.column];
}

/// Flutter adaptation of `useMoveableColumns`
/// (`packages/source/src/use-movable-columns.ts`).
///
/// Holds the column order and remaps the caller's `getCellContent` so the
/// grid can present reordered columns while the data callbacks keep using
/// the original order.
class SemiMovableColumns extends ChangeNotifier {
  SemiMovableColumns({
    required List<SemiGridColumn> columns,
    required this.getCellContentOriginal,
    this.onColumnMoved,
  }) : _columnsIn = columns,
       _keys = columns.map(_colToKey).toList();

  final SemiGridCell Function(SemiItem cell, [bool? forceStrict])
  getCellContentOriginal;
  final void Function(int from, int to)? onColumnMoved;

  List<SemiGridColumn> _columnsIn;
  List<String> _keys;

  /// The caller-provided columns in their current logical order.
  List<SemiGridColumn> get columnsIn => _columnsIn;

  /// The display order derived from the current key ordering.
  List<SemiGridColumn> get columns => _orderColumns(_columnsIn, _keys);

  /// Updates the underlying columns while preserving existing key order.
  void updateColumns(List<SemiGridColumn> columns) {
    if (identical(columns, _columnsIn)) return;
    final nextKeys = _orderColumns(columns, _keys).map(_colToKey).toList();
    _columnsIn = columns;
    _keys = nextKeys;
    notifyListeners();
  }

  /// `onColumnMoved` from the hook: reorders keys and forwards the move.
  void moveColumn(int startIndex, int endIndex) {
    if (startIndex < 0 ||
        startIndex >= _keys.length ||
        endIndex < 0 ||
        endIndex >= _keys.length) {
      return;
    }
    final newKeys = List<String>.of(_keys);
    final moved = newKeys.removeAt(startIndex);
    newKeys.insert(endIndex, moved);
    _keys = newKeys;
    notifyListeners();
    onColumnMoved?.call(startIndex, endIndex);
  }

  /// The hook's remapped `getCellContent`.
  SemiGridCell getCellContent(SemiItem cell, [bool? forceStrict]) {
    final columnsNow = columns;
    if (cell.col < 0 || cell.col >= columnsNow.length) {
      return getCellContentOriginal(cell, forceStrict);
    }
    final index = _columnsIn.indexOf(columnsNow[cell.col]);
    return getCellContentOriginal(SemiItem(index, cell.row), forceStrict);
  }
}
