// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/controller/mouseTarget.ts @bfbf12b
// (1215 lines). Translated 1:1 for the pure-logic parts:
//   * `PartFingerprint` / `ElementPath` (the ten path predicates)
//   * `MouseTarget` (all eleven factories, `_deduceRage`, `_typeToString`,
//     `toString`)
//   * `MouseTargetType` (the full const enum)
//   * `HitTestContext.getZoneAtCoord` (the view-zone branch logic)
//   * `createEmptyContentDataInLines` / `EMPTY_CONTENT_AFTER_LINES`
//
// Adaptations (no algorithm/control-flow change):
//   * `HTMLElement | null` handles are `Object?`.
//   * `IMouseTarget*` shapes are [MouseTargetData] carriers with the same
//     fields; `element`/`detail` stay dynamic.
//   * `Position` / `Range` come from the port's core types.
//   * The DOM hit-test walk (`MouseTargetFactory._createMouseTarget` and the
//     element-path collection) stays out of scope: it needs the unported
//     FastDomNode/view-parts tree.
// ---------------------------------------------------------------------------

import '../../common/core/position.dart' show IPosition, Position;
import '../../common/core/range.dart' show Range;

/// 1:1: `PartFingerprint`.
abstract final class PartFingerprint {
  static const int None = 0;
  static const int ContentWidgets = 1;
  static const int OverflowingContentWidgets = 2;
  static const int OverflowGuard = 3;
  static const int OverlayWidgets = 4;
  static const int OverflowingOverlayWidgets = 5;
  static const int ScrollableElement = 6;
  static const int TextArea = 7;
  static const int ViewLines = 8;
  static const int Minimap = 9;
  static const int ViewLinesGpu = 10;
}

/// 1:1: `MouseTargetType` (full const enum, source order).
abstract final class MouseTargetType {
  static const int UNKNOWN = 0;
  static const int TEXTAREA = 1;
  static const int GUTTER_GLYPH_MARGIN = 2;
  static const int GUTTER_LINE_NUMBERS = 3;
  static const int GUTTER_LINE_DECORATIONS = 4;
  static const int GUTTER_VIEW_ZONE = 5;
  static const int CONTENT_TEXT = 6;
  static const int CONTENT_EMPTY = 7;
  static const int CONTENT_VIEW_ZONE = 8;
  static const int CONTENT_WIDGET = 9;
  static const int OVERVIEW_RULER = 10;
  static const int SCROLLBAR = 11;
  static const int OVERLAY_WIDGET = 12;
  static const int OUTSIDE_EDITOR = 13;
}

/// 1:1: `class ElementPath` (the fingerprint predicates).
class ElementPath {
  static bool isTextArea(List<int> path) =>
      path.length == 2 &&
      path[0] == PartFingerprint.OverflowGuard &&
      path[1] == PartFingerprint.TextArea;

  static bool isChildOfViewLines(List<int> path) =>
      path.length >= 4 &&
      path[0] == PartFingerprint.OverflowGuard &&
      path[3] == PartFingerprint.ViewLines;

  static bool isStrictChildOfViewLines(List<int> path) =>
      path.length > 4 &&
      path[0] == PartFingerprint.OverflowGuard &&
      path[3] == PartFingerprint.ViewLines;

  static bool isChildOfScrollableElement(List<int> path) =>
      path.length >= 2 &&
      path[0] == PartFingerprint.OverflowGuard &&
      path[1] == PartFingerprint.ScrollableElement;

  static bool isChildOfMinimap(List<int> path) =>
      path.length >= 2 &&
      path[0] == PartFingerprint.OverflowGuard &&
      path[1] == PartFingerprint.Minimap;

  static bool isChildOfContentWidgets(List<int> path) =>
      path.length >= 4 &&
      path[0] == PartFingerprint.OverflowGuard &&
      path[3] == PartFingerprint.ContentWidgets;

  static bool isChildOfOverflowGuard(List<int> path) =>
      path.length >= 1 && path[0] == PartFingerprint.OverflowGuard;

  static bool isChildOfOverflowingContentWidgets(List<int> path) =>
      path.length >= 1 &&
      path[0] == PartFingerprint.OverflowingContentWidgets;

  static bool isChildOfOverlayWidgets(List<int> path) =>
      path.length >= 2 &&
      path[0] == PartFingerprint.OverflowGuard &&
      path[1] == PartFingerprint.OverlayWidgets;

  static bool isChildOfOverflowingOverlayWidgets(List<int> path) =>
      path.length >= 1 &&
      path[0] == PartFingerprint.OverflowingOverlayWidgets;
}

/// 1:1: `IMouseTarget` carrier.
class MouseTargetData {
  MouseTargetData({
    required this.type,
    required this.element,
    required this.mouseColumn,
    required this.position,
    required this.range,
    this.detail,
    this.outsidePosition,
    this.outsideDistance,
  });

  final int type;
  final Object? element;
  final int mouseColumn;
  final IPosition? position;
  final Range? range;
  final Object? detail;
  final String? outsidePosition;
  final num? outsideDistance;
}

/// 1:1: `IMouseTargetContentEmptyData` (two shapes).
class MouseTargetContentEmptyData {
  const MouseTargetContentEmptyData({
    required this.isAfterLines,
    this.horizontalDistanceToText,
  });

  final bool isAfterLines;
  final num? horizontalDistanceToText;
}

/// 1:1: `EMPTY_CONTENT_AFTER_LINES`.
const MouseTargetContentEmptyData EMPTY_CONTENT_AFTER_LINES =
    MouseTargetContentEmptyData(isAfterLines: true);

/// 1:1: `createEmptyContentDataInLines(horizontalDistanceToText)`.
MouseTargetContentEmptyData createEmptyContentDataInLines(
        num horizontalDistanceToText) =>
    MouseTargetContentEmptyData(
      isAfterLines: false,
      horizontalDistanceToText: horizontalDistanceToText,
    );

/// 1:1: `export class MouseTarget`.
class MouseTarget {
  /// 1:1: `_deduceRage(position, range?)`.
  static Range? _deduceRage(IPosition? position, [Range? range]) {
    if (range == null && position != null) {
      return Range(position.lineNumber, position.column, position.lineNumber,
          position.column);
    }
    return range;
  }

  static MouseTargetData createUnknown(
          Object? element, int mouseColumn, IPosition? position) =>
      MouseTargetData(
        type: MouseTargetType.UNKNOWN,
        element: element,
        mouseColumn: mouseColumn,
        position: position,
        range: _deduceRage(position),
      );

  static MouseTargetData createTextarea(Object? element, int mouseColumn) =>
      MouseTargetData(
        type: MouseTargetType.TEXTAREA,
        element: element,
        mouseColumn: mouseColumn,
        position: null,
        range: null,
      );

  static MouseTargetData createMargin(
    int type,
    Object? element,
    int mouseColumn,
    IPosition position,
    Range range,
    Object? detail,
  ) =>
      MouseTargetData(
        type: type,
        element: element,
        mouseColumn: mouseColumn,
        position: position,
        range: range,
        detail: detail,
      );

  static MouseTargetData createViewZone(
    int type,
    Object? element,
    int mouseColumn,
    IPosition position,
    Object? detail,
  ) =>
      MouseTargetData(
        type: type,
        element: element,
        mouseColumn: mouseColumn,
        position: position,
        range: _deduceRage(position),
        detail: detail,
      );

  static MouseTargetData createContentText(
    Object? element,
    int mouseColumn,
    IPosition position,
    Range? range,
    Object? detail,
  ) =>
      MouseTargetData(
        type: MouseTargetType.CONTENT_TEXT,
        element: element,
        mouseColumn: mouseColumn,
        position: position,
        range: _deduceRage(position, range),
        detail: detail,
      );

  static MouseTargetData createContentEmpty(
    Object? element,
    int mouseColumn,
    IPosition position,
    Object? detail,
  ) =>
      MouseTargetData(
        type: MouseTargetType.CONTENT_EMPTY,
        element: element,
        mouseColumn: mouseColumn,
        position: position,
        range: _deduceRage(position),
        detail: detail,
      );

  static MouseTargetData createContentWidget(
          Object? element, int mouseColumn, String detail) =>
      MouseTargetData(
        type: MouseTargetType.CONTENT_WIDGET,
        element: element,
        mouseColumn: mouseColumn,
        position: null,
        range: null,
        detail: detail,
      );

  static MouseTargetData createScrollbar(
          Object? element, int mouseColumn, IPosition position) =>
      MouseTargetData(
        type: MouseTargetType.SCROLLBAR,
        element: element,
        mouseColumn: mouseColumn,
        position: position,
        range: _deduceRage(position),
      );

  static MouseTargetData createOverlayWidget(
          Object? element, int mouseColumn, String detail) =>
      MouseTargetData(
        type: MouseTargetType.OVERLAY_WIDGET,
        element: element,
        mouseColumn: mouseColumn,
        position: null,
        range: null,
        detail: detail,
      );

  static MouseTargetData createOutsideEditor(
    int mouseColumn,
    IPosition position,
    String outsidePosition,
    num outsideDistance,
  ) =>
      MouseTargetData(
        type: MouseTargetType.OUTSIDE_EDITOR,
        element: null,
        mouseColumn: mouseColumn,
        position: position,
        range: _deduceRage(position),
        outsidePosition: outsidePosition,
        outsideDistance: outsideDistance,
      );

  /// 1:1: `_typeToString(type)`.
  static String _typeToString(int type) {
    switch (type) {
      case MouseTargetType.TEXTAREA:
        return 'TEXTAREA';
      case MouseTargetType.GUTTER_GLYPH_MARGIN:
        return 'GUTTER_GLYPH_MARGIN';
      case MouseTargetType.GUTTER_LINE_NUMBERS:
        return 'GUTTER_LINE_NUMBERS';
      case MouseTargetType.GUTTER_LINE_DECORATIONS:
        return 'GUTTER_LINE_DECORATIONS';
      case MouseTargetType.GUTTER_VIEW_ZONE:
        return 'GUTTER_VIEW_ZONE';
      case MouseTargetType.CONTENT_TEXT:
        return 'CONTENT_TEXT';
      case MouseTargetType.CONTENT_EMPTY:
        return 'CONTENT_EMPTY';
      case MouseTargetType.CONTENT_VIEW_ZONE:
        return 'CONTENT_VIEW_ZONE';
      case MouseTargetType.CONTENT_WIDGET:
        return 'CONTENT_WIDGET';
      case MouseTargetType.OVERVIEW_RULER:
        return 'OVERVIEW_RULER';
      case MouseTargetType.SCROLLBAR:
        return 'SCROLLBAR';
      case MouseTargetType.OVERLAY_WIDGET:
        return 'OVERLAY_WIDGET';
    }
    return 'UNKNOWN';
  }

  /// 1:1: `toString(target)`.
  static String toStringOf(MouseTargetData target) =>
      '${_typeToString(target.type)}: ${target.position} - '
      '${target.range} - ${_jsonOf(target.detail)}';
}

String _jsonOf(Object? detail) {
  if (detail == null) {
    return 'undefined';
  }
  if (detail is Map) {
    final List<String> parts = <String>[];
    detail.forEach((Object? k, Object? v) {
      parts.add('"$k":${_jsonOf(v)}');
    });
    return '{${parts.join(',')}}';
  }
  if (detail is num || detail is bool) {
    return '$detail';
  }
  return '"$detail"';
}

/// 1:1: `IMouseTargetViewZoneData`.
class MouseTargetViewZoneData {
  MouseTargetViewZoneData({
    required this.zoneId,
    required this.afterLineNumber,
    required this.position,
    this.positionBefore,
    this.positionAfter,
  });

  final String zoneId;
  final int afterLineNumber;
  final IPosition position;
  final IPosition? positionBefore;
  final IPosition? positionAfter;
}

/// 1:1: the `IViewLayout` / `IViewModel` members `getZoneAtCoord` reads.
abstract class IZoneAtCoordContext {
  ({int verticalOffset, int height, int afterLineNumber})?
      getWhitespaceAtVerticalOffset(num mouseVerticalOffset);
  int getLineCount();
  int getLineMaxColumn(int lineNumber);
}

/// 1:1: `HitTestContext.getZoneAtCoord(context, mouseVerticalOffset)`.
MouseTargetViewZoneData? getZoneAtCoord(
    IZoneAtCoordContext context, num mouseVerticalOffset) {
  // The target is either a view zone or the empty space after the last view-line
  final ({int verticalOffset, int height, int afterLineNumber})?
      viewZoneWhitespace =
      context.getWhitespaceAtVerticalOffset(mouseVerticalOffset);

  if (viewZoneWhitespace == null) {
    return null;
  }

  final num viewZoneMiddle =
      viewZoneWhitespace.verticalOffset + viewZoneWhitespace.height / 2;
  final int lineCount = context.getLineCount();
  IPosition? positionBefore;
  late IPosition position;
  IPosition? positionAfter;

  if (viewZoneWhitespace.afterLineNumber != lineCount) {
    // There are more lines after this view zone
    positionAfter =
        Position(viewZoneWhitespace.afterLineNumber + 1, 1);
  }
  if (viewZoneWhitespace.afterLineNumber > 0) {
    // There are more lines above this view zone
    positionBefore = Position(
      viewZoneWhitespace.afterLineNumber,
      context.getLineMaxColumn(viewZoneWhitespace.afterLineNumber),
    );
  }

  if (positionAfter == null) {
    position = positionBefore!;
  } else if (positionBefore == null) {
    position = positionAfter;
  } else if (mouseVerticalOffset < viewZoneMiddle) {
    position = positionBefore;
  } else {
    position = positionAfter;
  }

  return MouseTargetViewZoneData(
    zoneId: '${viewZoneWhitespace.verticalOffset}',
    afterLineNumber: viewZoneWhitespace.afterLineNumber,
    position: position,
    positionBefore: positionBefore,
    positionAfter: positionAfter,
  );
}
