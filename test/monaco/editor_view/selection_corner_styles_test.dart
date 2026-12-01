// Geometry matrix for the selection layer.
//
// The corner classification is the part of `SelectionsOverlay` that is easy to
// get plausibly-but-wrong: flat edges where lines line up, convex corners at the
// ends of a selection, concave fillets where a line starts or stops further in.
// These assertions replay the upstream conditions with a fixed 8px character.
import 'dart:ui' show Offset, Path, Rect, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/selection_geometry.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

EditorLayerGeometry _geometry({
  int firstVisibleLine = 1,
  int lastVisibleLine = 10,
}) => EditorLayerGeometry(
  viewport: const Size(400, 200),
  scrollTop: 0,
  scrollLeft: 0,
  lineHeight: 20,
  charWidth: 8,
  contentLeft: 50,
  paddingTop: 0,
  firstVisibleLine: firstVisibleLine,
  lastVisibleLine: lastVisibleLine,
);

void main() {
  test('an empty selection produces no pieces', () {
    final Document doc = Document.create('abc');
    expect(
      selectionPieces(
        geometry: _geometry(),
        document: doc,
        selection: Range(1, 2, 1, 2),
      ),
      isEmpty,
    );
  });

  test('a one-character selection is one character wide and rounded', () {
    final Document doc = Document.create('abcdef');
    final List<SelectionPiece> pieces = selectionPieces(
      geometry: _geometry(),
      document: doc,
      selection: Range(1, 2, 1, 3),
    );

    expect(pieces, hasLength(1));
    expect(pieces.single.rect, const Rect.fromLTWH(58, 0, 8, 20));
    expect(pieces.single.topLeft, SelectionCornerStyle.extern);
    expect(pieces.single.topRight, SelectionCornerStyle.extern);
    expect(pieces.single.bottomLeft, SelectionCornerStyle.extern);
    expect(pieces.single.bottomRight, SelectionCornerStyle.extern);
  });

  test('a line break is a full character wide', () {
    final Document doc = Document.create('abc\ndef');
    final List<SelectionPiece> pieces = selectionPieces(
      geometry: _geometry(),
      document: doc,
      selection: Range(1, 1, 2, 1),
    );

    // "abc" is 24px; the newline adds one more 8px cell.
    expect(pieces.first.rect.width, 32);
  });

  test('corners follow the neighbouring lines', () {
    final Document doc = Document.create('abc\ndef\nghi');
    final List<SelectionPiece> pieces = selectionPieces(
      geometry: _geometry(),
      document: doc,
      selection: Range(1, 2, 3, 2),
    );

    expect(pieces.map((SelectionPiece p) => p.lineNumber), <int>[1, 2, 3]);

    // Line 1 starts at column 2 and continues below, which steps the left edge
    // outward: concave at the bottom-left, flat on the right where line 2
    // continues at the same end.
    final SelectionPiece line1 = pieces[0];
    expect(line1.topLeft, SelectionCornerStyle.extern);
    expect(line1.topRight, SelectionCornerStyle.extern);
    expect(line1.bottomLeft, SelectionCornerStyle.intern);
    expect(line1.bottomRight, SelectionCornerStyle.flat);

    // Line 2 starts at column 1 (further left than line 1) and ends at the same
    // right edge: both top-left and bottom-left join flatly; the right edge is
    // convex because line 3 stops earlier.
    final SelectionPiece line2 = pieces[1];
    expect(line2.topLeft, SelectionCornerStyle.extern);
    expect(line2.topRight, SelectionCornerStyle.flat);
    expect(line2.bottomLeft, SelectionCornerStyle.flat);
    expect(line2.bottomRight, SelectionCornerStyle.extern);

    // Line 3 is the last line: the left edge joins flatly, the right edge stops
    // inside line 2 and is therefore concave.
    final SelectionPiece line3 = pieces[2];
    expect(line3.topLeft, SelectionCornerStyle.flat);
    expect(line3.topRight, SelectionCornerStyle.intern);
    expect(line3.bottomLeft, SelectionCornerStyle.extern);
    expect(line3.bottomRight, SelectionCornerStyle.extern);
  });

  test('uses the real neighbours outside the viewport', () {
    // The visible window starts on line 2 of a selection that began mid-line on
    // line 1. Monaco's previous-frame cache converges to this; computing it
    // directly avoids the one-frame rounded corner when scrolling into a
    // selection.
    final Document doc = Document.create('abc\ndef\nghi');
    final List<SelectionPiece> pieces = selectionPieces(
      geometry: _geometry(firstVisibleLine: 2, lastVisibleLine: 3),
      document: doc,
      selection: Range(1, 2, 3, 2),
    );

    expect(pieces.map((SelectionPiece p) => p.lineNumber), <int>[2, 3]);
    expect(pieces.first.topLeft, SelectionCornerStyle.extern);
    expect(pieces.first.bottomLeft, SelectionCornerStyle.flat);
  });

  test('a selection outside the visible window produces no pieces', () {
    final Document doc = Document.create('a\nb\nc\nd\ne\nf');
    expect(
      selectionPieces(
        geometry: _geometry(firstVisibleLine: 5, lastVisibleLine: 6),
        document: doc,
        selection: Range(1, 1, 2, 2),
      ),
      isEmpty,
    );
  });

  test('a concave corner is a sliver, not a disc glued to the corner', () {
    const SelectionPiece piece = SelectionPiece(
      lineNumber: 1,
      rect: Rect.fromLTWH(8, 20, 16, 20),
      topLeft: SelectionCornerStyle.intern,
      topRight: SelectionCornerStyle.extern,
      bottomLeft: SelectionCornerStyle.extern,
      bottomRight: SelectionCornerStyle.extern,
    );
    final Path path = selectionPiecePath(piece);

    // Just outside the rectangle, at the corner: the fillet is selected.
    expect(path.contains(const Offset(7.5, 20.5)), isTrue);
    // The quarter disc inside the fillet's square is background, not selection.
    // Painting the disc instead of its complement produced the visible bump.
    expect(path.contains(const Offset(7, 21)), isFalse);
    // The rectangle itself stays selected.
    expect(path.contains(const Offset(10, 30)), isTrue);
    // Outside both the rectangle and the r×r fillet square: background.
    expect(path.contains(const Offset(4, 30)), isFalse);
  });

  test('a convex corner is cut, and radius 0 restores the sharp corner', () {
    const SelectionPiece piece = SelectionPiece(
      lineNumber: 1,
      rect: Rect.fromLTWH(8, 20, 16, 20),
      topLeft: SelectionCornerStyle.extern,
      topRight: SelectionCornerStyle.extern,
      bottomLeft: SelectionCornerStyle.extern,
      bottomRight: SelectionCornerStyle.extern,
    );

    expect(
      selectionPiecePath(piece).contains(const Offset(8.2, 20.2)),
      isFalse,
      reason: 'the 3px radius removes the outermost corner pixel',
    );
    expect(
      selectionPiecePath(piece, radius: 0).contains(const Offset(8.2, 20.2)),
      isTrue,
      reason: 'radius 0 is a plain rectangle',
    );
    expect(selectionPiecePath(piece).contains(const Offset(16, 30)), isTrue);
  });
}
