// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/stableEditorScroll.ts
// (107 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../common/core/position.dart' show Position;
import '../common/editor_common.dart' show ScrollType;

/// 1:1: `export class StableEditorScrollState`.
class StableEditorScrollState {
  /// 1:1: `public static capture(editor)`.
  static StableEditorScrollState capture(Object editor) {
    if ((editor as dynamic).getScrollTop() == 0 ||
        (editor as dynamic).hasPendingScrollAnimation()) {
      return StableEditorScrollState(
        (editor as dynamic).getScrollTop(),
        (editor as dynamic).getContentHeight(),
        null,
        0,
        null,
      );
    }

    Position? visiblePosition;
    int visiblePositionScrollDelta = 0;
    final List<dynamic> visibleRanges =
        ((editor as dynamic).getVisibleRanges() as List<dynamic>);
    if (visibleRanges.isNotEmpty) {
      visiblePosition = (visibleRanges[0] as dynamic).getStartPosition() as Position;
      final int visiblePositionScrollTop = (editor as dynamic)
          .getTopForPosition(visiblePosition.lineNumber, visiblePosition.column);
      visiblePositionScrollDelta =
          (editor as dynamic).getScrollTop() - visiblePositionScrollTop;
    }
    return StableEditorScrollState(
      (editor as dynamic).getScrollTop(),
      (editor as dynamic).getContentHeight(),
      visiblePosition,
      visiblePositionScrollDelta,
      (editor as dynamic).getPosition(),
    );
  }

  StableEditorScrollState(
    this._initialScrollTop,
    this._initialContentHeight,
    this._visiblePosition,
    this._visiblePositionScrollDelta,
    this._cursorPosition,
  );

  final int _initialScrollTop;
  final int _initialContentHeight;
  final Position? _visiblePosition;
  final int _visiblePositionScrollDelta;
  final Position? _cursorPosition;

  /// 1:1: `public restore(editor)`.
  void restore(Object editor) {
    if (_initialContentHeight == (editor as dynamic).getContentHeight() &&
        _initialScrollTop == (editor as dynamic).getScrollTop()) {
      return;
    }

    if (_visiblePosition != null) {
      final int visiblePositionScrollTop = (editor as dynamic)
          .getTopForPosition(_visiblePosition.lineNumber, _visiblePosition.column);
      (editor as dynamic).setScrollTop(
          visiblePositionScrollTop + _visiblePositionScrollDelta);
    }
  }

  /// 1:1: `public restoreRelativeVerticalPositionOfCursor(editor)`.
  void restoreRelativeVerticalPositionOfCursor(Object editor) {
    if (_initialContentHeight == (editor as dynamic).getContentHeight() &&
        _initialScrollTop == (editor as dynamic).getScrollTop()) {
      return;
    }

    final Position? currentCursorPosition = (editor as dynamic).getPosition();

    if (_cursorPosition == null || currentCursorPosition == null) {
      return;
    }

    final int offset = (editor as dynamic)
            .getTopForLineNumber(currentCursorPosition.lineNumber) -
        (editor as dynamic).getTopForLineNumber(_cursorPosition.lineNumber);
    (editor as dynamic).setScrollTop(
        ((editor as dynamic).getScrollTop() as int) + offset, ScrollType.Immediate);
  }
}

/// 1:1: `export class StableEditorBottomScrollState`.
class StableEditorBottomScrollState {
  /// 1:1: `public static capture(editor)`.
  static StableEditorBottomScrollState capture(Object editor) {
    if ((editor as dynamic).hasPendingScrollAnimation()) {
      return StableEditorBottomScrollState(
        (editor as dynamic).getScrollTop(),
        (editor as dynamic).getContentHeight(),
        null,
        0,
      );
    }

    Position? visiblePosition;
    int visiblePositionScrollDelta = 0;
    final List<dynamic> visibleRanges =
        ((editor as dynamic).getVisibleRanges() as List<dynamic>);
    if (visibleRanges.isNotEmpty) {
      visiblePosition = (visibleRanges.last as dynamic).getEndPosition() as Position;
      final int visiblePositionScrollBottom = (editor as dynamic)
          .getBottomForLineNumber(visiblePosition.lineNumber);
      visiblePositionScrollDelta =
          visiblePositionScrollBottom - ((editor as dynamic).getScrollTop() as int);
    }
    return StableEditorBottomScrollState(
      (editor as dynamic).getScrollTop(),
      (editor as dynamic).getContentHeight(),
      visiblePosition,
      visiblePositionScrollDelta,
    );
  }

  StableEditorBottomScrollState(
    this._initialScrollTop,
    this._initialContentHeight,
    this._visiblePosition,
    this._visiblePositionScrollDelta,
  );

  final int _initialScrollTop;
  final int _initialContentHeight;
  final Position? _visiblePosition;
  final int _visiblePositionScrollDelta;

  /// 1:1: `public restore(editor)`.
  void restore(Object editor) {
    if (_initialContentHeight == (editor as dynamic).getContentHeight() &&
        _initialScrollTop == (editor as dynamic).getScrollTop()) {
      return;
    }

    if (_visiblePosition != null) {
      final int visiblePositionScrollBottom = (editor as dynamic)
          .getBottomForLineNumber(_visiblePosition.lineNumber);
      (editor as dynamic).setScrollTop(
          visiblePositionScrollBottom - _visiblePositionScrollDelta,
          ScrollType.Immediate);
    }
  }
}
