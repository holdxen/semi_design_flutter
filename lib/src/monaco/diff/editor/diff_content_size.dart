// Diff editor content-size bookkeeping, 1:1 with VS Code
// `src/vs/editor/browser/widget/diffEditor/components/diffEditorEditors.ts`:
//
// ```ts
// private _constructInnerEditor(...): CodeEditorWidget {
//   const editor = this._createInnerEditor(...);
//   this._register(editor.onDidContentSizeChange(e => {
//     const width = this.original.getContentWidth() + this.modified.getContentWidth()
//       + OverviewRulerFeature.ENTIRE_DIFF_OVERVIEW_WIDTH;
//     this._onDidContentSizeChange.fire({
//       contentHeight: this.getContentHeight(),
//       contentWidth: width,
//       contentHeightChanged: e.contentHeightChanged,
//       contentWidthChanged: e.contentWidthChanged
//     });
//   }));
//   return editor;
// }
// ```
//
// (`diffEditorEditors.ts:128-137`; `getContentHeight()` is
// `Math.max(modified.getContentHeight(), original.getContentHeight())`,
// `diffEditorEditors.ts:44-46`; `OverviewRulerFeature.ONE_OVERVIEW_WIDTH = 15`
// and `ENTIRE_DIFF_OVERVIEW_WIDTH = ONE_OVERVIEW_WIDTH * 2 = 30`,
// `features/overviewRulerFeature.ts:25-27`.) `DiffEditorWidget` re-exports the
// event (`diffEditorWidget.ts:71` `public get onDidContentSizeChange()`).
//
// The port's inner editors are `MonacoEditorView`s that publish their measured
// row width through `onContentWidthChanged` (`editor_viewport.dart`'s
// `_reportContentWidth` + `MonacoEditorView`'s
// `contentWidth = widestRow + scrollBeyondLastColumn * charWidth +
// verticalScrollbarSize`, the `ViewLayout._computeContentWidth` formula from
// `viewLayout.ts:313-333`). The panes forward that value here, so the diff
// widget can sum the two panes exactly like upstream instead of using a single
// shared `EditorScrollState.contentWidth` (which only the modified pane owns
// in the split layout).

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../../editor_view/display_text.dart' show visualColumnForRawIndex;
import '../../editor_view/editor_line_metrics.dart';
import 'diff_overview_ruler.dart' show DiffOverviewRuler;

/// 1:1: upstream `IContentSizeChangedEvent` (`editorCommon.ts:142-149`).
class DiffContentSizeChangedEvent {
  const DiffContentSizeChangedEvent({
    required this.contentWidth,
    required this.contentHeight,
    required this.contentWidthChanged,
    required this.contentHeightChanged,
  });

  final double contentWidth;
  final double contentHeight;
  final bool contentWidthChanged;
  final bool contentHeightChanged;

  @override
  String toString() =>
      'DiffContentSizeChangedEvent(contentWidth: $contentWidth, '
      'contentHeight: $contentHeight, contentWidthChanged: '
      '$contentWidthChanged, contentHeightChanged: $contentHeightChanged)';
}

/// Bridge between a mounted `SemiDiffEditor` and the headless
/// `MonacoDiffEditor` facade for the diff content size.
///
/// Mirrors the other diff handles (`DiffEditorModelStateHandle` /
/// `DiffMovedBlockCompareHandle`): the widget owns the measured per-pane
/// content widths and reports the combined diff content size here; the facade
/// exposes the handle itself as `MonacoDiffEditor.onDidContentSizeChange`
/// (upstream `DiffEditorWidget.onDidContentSizeChange`,
/// `diffEditorWidget.ts:71`) so listeners receive the
/// [DiffContentSizeChangedEvent] payload. Pass the facade's
/// `contentSizeHandle` to the hosting `SemiDiffEditor`
/// (`contentSizeHandle: diff.contentSizeHandle`).
///
/// While unattached `current` is `null` and `MonacoDiffEditor
/// .getContentHeight()` falls back to the pane handles.
class DiffContentSizeHandle extends ChangeNotifier {
  DiffContentSizeChangedEvent? _current;
  bool _attached = false;
  bool _disposed = false;

  /// Whether a `SemiDiffEditor` is currently mounted with this handle.
  bool get isAttached => _attached;

  /// The latest reported diff content size, or `null` while no widget has
  /// reported one.
  DiffContentSizeChangedEvent? get current => _current;

  /// Called by the widget when it mounts (or re-attaches).
  void attach() {
    _attached = true;
  }

  /// Called by the widget when it unmounts (or receives another handle).
  void detach() {
    _attached = false;
  }

  /// Called by the widget once per content-size change
  /// (`diffEditorEditors.ts:131-137` `_onDidContentSizeChange.fire(...)`).
  void report(DiffContentSizeChangedEvent event) {
    if (_disposed) return;
    _current = event;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// 1:1: `diffEditorEditors.ts:129` — the diff widget's content width is the
/// sum of both inner editors' content widths plus the two overview rulers.
double diffContentWidth({
  required double originalContentWidth,
  required double modifiedContentWidth,
}) =>
    originalContentWidth +
    modifiedContentWidth +
    DiffOverviewRuler.entireDiffOverviewWidth;

/// 1:1: `diffEditorEditors.ts:44-46` — `getContentHeight()`.
double diffContentHeight({
  required double originalContentHeight,
  required double modifiedContentHeight,
}) => modifiedContentHeight > originalContentHeight
    ? modifiedContentHeight
    : originalContentHeight;

/// One pane's `ICodeEditor.getContentWidth()` from the row width its
/// `MonacoEditorView` reports through `onContentWidthChanged`.
///
/// The view's `contentWidth` is `widestRow + scrollBeyondLastColumn * charWidth
/// + verticalScrollbarSize` (`viewLayout.ts:313-333`); the report already
/// carries the widest visible row (plus CSS padding) so only the two constants
/// are added here. `scrollBeyondLastColumn` is the inner editor's
/// `editor.scrollBeyondLastColumn` (default 4; the diff panes keep the default,
/// `editorOptions.ts`), and `verticalScrollbarSize` is the pane's configured
/// `scrollbar.verticalScrollbarSize`.
double paneContentWidthFromReportedRow({
  required double reportedRowWidth,
  required EditorLineMetrics metrics,
  required double verticalScrollbarSize,
  int scrollBeyondLastColumn = 4,
}) =>
    reportedRowWidth +
    scrollBeyondLastColumn * metrics.charWidth +
    verticalScrollbarSize;

/// A pure fallback for one pane's `getContentWidth()` when its inner
/// `MonacoEditorView` has not reported a measured width yet (headless facade or
/// the frame right after mount).
///
/// Mirrors the port's `MonacoEditorView` content-width formula
/// (`monaco_editor_view.dart`: `widestRow + scrollBeyondLastColumn * charWidth
/// + verticalScrollbarSize`, see `viewLayout.ts:313-333`): the widest row is
/// its tab-expanded column count times `charWidth`; `scrollBeyondLastColumn`
/// defaults to 4 and `verticalScrollbarSize` defaults to 14 (the pane's
/// configured scrollbar size is passed in, matching the real inner editor).
///
/// This is the same character-grid estimate the viewport reports through
/// `onContentWidthChanged` while the rows are not materialised; once the view
/// is mounted its measured report is authoritative.
double estimatedPaneContentWidth({
  required List<String> lines,
  required EditorLineMetrics metrics,
  double verticalScrollbarSize = 14,
  int scrollBeyondLastColumn = 4,
  int tabSize = 4,
}) {
  double widestRow = 0;
  for (final String line in lines) {
    final double width =
        visualColumnForRawIndex(line, line.length, tabSize) * metrics.charWidth;
    if (width > widestRow) widestRow = width;
  }
  return widestRow +
      scrollBeyondLastColumn * metrics.charWidth +
      verticalScrollbarSize;
}
