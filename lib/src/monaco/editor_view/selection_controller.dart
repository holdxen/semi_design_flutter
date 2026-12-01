// Selection: an anchor plus a caret.
//
// A selection is not a `Range`. A `Range` is normalised — `Range(5,1,2,1)` silently
// becomes `Range(2,1,5,1)` — which is right for painting and wrong for editing: pressing
// Shift+Left from column 3 must leave the *caret* at column 2 and the anchor at 3, and
// knowing which end moved is what lets the next Shift+Left keep growing the selection
// leftwards instead of flipping it.
//
// So the state is the pair the keyboard actually manipulates:
//
//   anchor — where the selection started (fixed while Shift is held)
//   caret  — where the caret is (moves on every key)
//
// and `Range` is derived on demand for painting. That derivation is what this file owns.
//
// Reference: `CursorState` / `Selection` in vscode, reduced to a single selection. Multi-
// cursor is a list of these, which is why the class holds nothing that could not be
// repeated.

import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';

/// An anchor and a caret.
///
/// Immutable: every move returns a new instance, so a widget can compare `==` to decide
/// whether a repaint is needed, and so an undo history could store them safely.
class SelectionState {
  const SelectionState({required this.anchor, required this.caret});

  /// A collapsed selection at [position] — a bare caret.
  factory SelectionState.collapsed(Position position) =>
      SelectionState(anchor: position, caret: position);

  /// Where the selection started. Stays fixed while Shift is held.
  final Position anchor;

  /// Where the caret is; moves on every key.
  final Position caret;

  bool get isEmpty => anchor == caret;
  bool get isNotEmpty => anchor != caret;

  /// Whether the caret is before the anchor, i.e. the selection grows leftwards/upwards.
  ///
  /// Needed to know which end is "active" when the selection is later extended: a
  /// leftwards selection shrinks from the right when Shift+Right is pressed.
  bool get isReversed =>
      caret.lineNumber < anchor.lineNumber ||
      (caret.lineNumber == anchor.lineNumber && caret.column < anchor.column);

  /// The normalised range, for painting and for the model.
  Range get range => Range(
        anchor.lineNumber,
        anchor.column,
        caret.lineNumber,
        caret.column,
      );

  /// The selection's start in document order.
  Position get start => isReversed ? caret : anchor;

  /// The selection's end in document order.
  Position get end => isReversed ? anchor : caret;

  /// Moves the caret, keeping the anchor — a Shift+key.
  SelectionState extendTo(Position newCaret) =>
      SelectionState(anchor: anchor, caret: newCaret);

  /// Moves both ends — a plain key.
  ///
  /// The anchor follows the caret, which is what makes a plain arrow collapse a selection
  /// in the direction of travel. VS Code collapses to the *edge* it is moving from, which
  /// this reproduces because the caller passes the already-moved caret.
  SelectionState moveTo(Position newCaret) =>
      SelectionState(anchor: newCaret, caret: newCaret);

  /// Clamps both ends into [document].
  ///
  /// Called after an edit: a selection that used to cover lines that no longer exist would
  /// paint outside the document and report a range the model rejects.
  SelectionState clampTo(Document document) {
    final int lineCount = document.getLineCount();
    Position clamp(Position p) {
      final int line = p.lineNumber.clamp(1, lineCount);
      return Position(line, p.column.clamp(1, document.getLineMaxColumn(line)));
    }

    return SelectionState(anchor: clamp(anchor), caret: clamp(caret));
  }

  @override
  bool operator ==(Object other) =>
      other is SelectionState && other.anchor == anchor && other.caret == caret;

  @override
  int get hashCode => Object.hash(anchor, caret);

  @override
  String toString() => isNotEmpty
      ? 'SelectionState($anchor..$caret${isReversed ? ', reversed' : ''})'
      : 'SelectionState($caret)';
}

/// The selection of one editor, plus the anchor rules the keyboard needs.
///
/// A thin mutable wrapper so a widget holds one field instead of two positions and a set of
/// invariants. Every mutator returns whether anything changed, so a caller can skip a
/// `setState`.
class SelectionController {
  SelectionController({Position? position})
      : _selection = SelectionState.collapsed(position ?? const Position(1, 1));

  SelectionState _selection;

  SelectionState get selection => _selection;

  Position get caret => _selection.caret;
  bool get hasSelection => _selection.isNotEmpty;

  /// The range to paint, or null when nothing is selected.
  ///
  /// Returning null rather than a collapsed range makes "paint nothing" the default, which
  /// is what the layer does and what the caret layer expects.
  Range? get selectionRange => _selection.isNotEmpty ? _selection.range : null;

  /// Moves the caret to [position]. With [extend] the anchor is kept; without it the
  /// selection collapses.
  bool moveTo(Position position, {bool extend = false}) {
    final SelectionState next =
        extend ? _selection.extendTo(position) : _selection.moveTo(position);
    if (next == _selection) return false;
    _selection = next;
    return true;
  }

  /// Sets both ends, e.g. after a click that clears a selection.
  bool set(SelectionState selection) {
    if (selection == _selection) return false;
    _selection = selection;
    return true;
  }

  /// Selects the whole document.
  bool selectAll(Document document) {
    final int lastLine = document.getLineCount();
    return set(SelectionState(
      anchor: const Position(1, 1),
      caret: Position(lastLine, document.getLineMaxColumn(lastLine)),
    ));
  }

  /// Re-clamps after the document changed.
  bool clampTo(Document document) {
    final SelectionState next = _selection.clampTo(document);
    if (next == _selection) return false;
    _selection = next;
    return true;
  }

  @override
  String toString() => 'SelectionController($_selection)';
}
