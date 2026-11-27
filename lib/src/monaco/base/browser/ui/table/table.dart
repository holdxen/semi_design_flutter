// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/table/table.ts
// (40 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased list interfaces are local opaque carriers; `Event<void>`
// uses the ported Event typedef from base/common/event.dart.
// ---------------------------------------------------------------------------

import '../../../common/event.dart' show Event;

/// 1:1: `export interface ITableColumn<TRow, TCell>`.
abstract class ITableColumn<TRow, TCell> {
  String get label;
  String? get tooltip;
  num get weight;
  String get templateId;
  num? get minimumWidth;
  num? get maximumWidth;
  Event<void>? get onDidChangeWidthConstraints;
  TCell project(TRow row);
}

/// 1:1: `export interface ITableVirtualDelegate<TRow>`.
abstract class ITableVirtualDelegate<TRow> {
  num get headerRowHeight;
  num getHeight(TRow row);
}

/// 1:1: `export interface ITableRenderer<TCell, TTemplateData>`
/// (erased `IListRenderer` base).
abstract class ITableRenderer<TCell, TTemplateData> {}

/// 1:1: `ITableEvent<TRow>` (erased `IListEvent` base).
abstract class ITableEvent<TRow> {}

/// 1:1: `ITableMouseEvent<TRow>`.
abstract class ITableMouseEvent<TRow> {}

/// 1:1: `ITableTouchEvent<TRow>`.
abstract class ITableTouchEvent<TRow> {}

/// 1:1: `ITableGestureEvent<TRow>`.
abstract class ITableGestureEvent<TRow> {}

/// 1:1: `ITableContextMenuEvent<TRow>`.
abstract class ITableContextMenuEvent<TRow> {}

/// 1:1: `export class TableError extends Error`.
class TableError implements Exception {
  TableError(String user, String message)
      : message = 'TableError [$user] $message';

  final String message;

  @override
  String toString() => message;
}
