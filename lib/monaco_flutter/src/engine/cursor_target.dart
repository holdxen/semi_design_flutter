// P1 (remaining half): multi-cursor moves to the engine's `CursorsController`.
//
// The component layer keeps its own selection list (`_extraSelections`) plus a
// hand-written normalisation pass. The engine already owns a cursor collection
// with the real VS Code rules: sort by position, merge overlapping selections,
// respect `multiCursorLimit`. Adopting it is what P1's acceptance calls for.
//
// This seam deliberately exposes only selection state, not editing: the
// component layer still drives text changes through `EditorEditTarget`, and the
// cursor collection follows because it is attached to the same view model.

import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_edit_source.dart'
    show EditSources;
import 'package:semi_design_flutter/src/monaco/editor/common/cursor/cursor.dart'
    show CursorsController;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model_event_dispatcher.dart'
    show ViewModelEventsCollector;

/// Cursor-reason values the engine expects on `setSelections`.
///
/// 1:1: `CursorChangeReason` in `cursorCommon.ts`. Only the two the component
/// layer triggers are listed; anything else is "not set".
class CursorChangeReason {
  static const int notSet = 0;
  static const int contentFlushed = 1;
  static const int contentChanged = 2;
  static const int recoverFromMarkers = 3;
  static const int explicit = 4;
}

/// The cursor-collection surface the component layer uses.
abstract class EditorCursorTarget {
  /// 1:1: `CursorsController.getSelections` — model coordinates.
  List<({int startLine, int startColumn, int endLine, int endColumn})>
      getSelections();

  /// 1:1: `CursorsController.setSelections`.
  ///
  /// The engine sorts and de-duplicates as part of this call, so callers do not
  /// need their own normalisation.
  void setSelections(
      List<({int startLine, int startColumn, int endLine, int endColumn})>
          selections);

  /// 1:1: `CursorsController.executeEdits`.
  ///
  /// The engine's edit entry point: it reads the current selections as
  /// `beforeCursorState`, applies [edits], runs [cursorStateComputer] to derive
  /// the new cursors, and records one undo element. This is what makes
  /// multi-cursor work without the caller tracking offsets itself.
  void executeEdits(
      List<Object?> edits,
      List<Selection>? Function(List<Object?> undoEdits) cursorStateComputer);
}

/// [EditorCursorTarget] backed by the ported `CursorsController`.
class RealCursorTarget implements EditorCursorTarget {
  RealCursorTarget(this._cursors);

  final CursorsController _cursors;

  /// The underlying controller, for callers needing a member this seam omits.
  CursorsController get cursors => _cursors;

  @override
  List<({int startLine, int startColumn, int endLine, int endColumn})>
      getSelections() {
    return _cursors.getSelections().map((Selection s) {
      // `Selection` normalises to start<=end on construction, but the anchor
      // order (backwards selection) is preserved in selectionStart/position.
      return (
        startLine: s.selectionStartLineNumber,
        startColumn: s.selectionStartColumn,
        endLine: s.positionLineNumber,
        endColumn: s.positionColumn,
      );
    }).toList();
  }

  @override
  void setSelections(
      List<({int startLine, int startColumn, int endLine, int endColumn})>
          selections) {
    final List<Selection> engineSelections = selections
        .map((({int startLine, int startColumn, int endLine, int endColumn}) s) =>
            Selection(s.startLine, s.startColumn, s.endLine, s.endColumn))
        .toList();
    _cursors.setSelections(
      ViewModelEventsCollector(),
      'flutter',
      engineSelections,
      CursorChangeReason.explicit,
    );
  }

  @override
  void executeEdits(List<Object?> edits,
      List<Selection>? Function(List<Object?> undoEdits) cursorStateComputer) {
    _cursors.executeEdits(
      ViewModelEventsCollector(),
      'flutter',
      edits,
      (List<Object?> undoEdits) => cursorStateComputer(undoEdits),
      EditSources.unknown(name: 'type'),
    );
  }
}
