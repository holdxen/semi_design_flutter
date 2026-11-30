// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inline_completions/browser/view/inline_edits/inlineEditWithChanges.ts
// (47 lines). Translated 1:1. Do not refactor.
//
// Adaptations: inline suggestion item / action / command are opaque carriers.
// ---------------------------------------------------------------------------

import '../../../../../common/core/edits/line_edit.dart' show LineReplacement;
import '../../../../../common/core/edits/text_edit.dart' show TextEdit;
import '../../../../../common/core/position.dart' show Position;
import '../../../../../common/core/ranges/line_range.dart' show LineRange;
import '../../../../../common/core/text/abstract_text.dart' show AbstractText;

/// 1:1: `InlineSuggestionAction` subset used here (opaque carrier).
class InlineSuggestionAction {
  InlineSuggestionAction({this.kind, this.position});
  final String? kind;
  final Position? position;
}

/// 1:1: `export class InlineEditWithChanges`.
class InlineEditWithChanges {
  InlineEditWithChanges(
    this.originalText,
    this.action,
    this.edit,
    this.cursorPosition,
    this.multiCursorPositions,
    this.commands,
    this.inlineCompletion,
  );

  final AbstractText originalText;
  final InlineSuggestionAction? action;
  final TextEdit? edit;
  final Position cursorPosition;
  final List<Position> multiCursorPositions;
  final List<Object> commands;
  final Object inlineCompletion;

  /// 1:1: `get lineEdit()`.
  LineReplacement get lineEdit {
    if (action?.kind == 'jumpTo') {
      return LineReplacement(
          LineRange.ofLength(action!.position!.lineNumber, 0),
          const <String>[]);
    } else if (action?.kind == 'edit') {
      return LineReplacement.fromSingleTextEdit(
          edit!.toReplacement(originalText), originalText);
    }
    return LineReplacement(LineRange(1, 1), const <String>[]);
  }

  LineRange get originalLineRange => lineEdit.lineRange;

  LineRange get modifiedLineRange =>
      lineEdit.toLineEdit().getNewLineRanges()[0];

  LineRange? get displayRange => originalText.lineRange.intersect(
        originalLineRange.join(LineRange.ofLength(
            originalLineRange.startLineNumber, lineEdit.newLines.length)),
      );
}
