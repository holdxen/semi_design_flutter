// The multi-cursor state rules. These tests are deliberately pure Dart: they
// call the collection directly, without a Widget or a ViewModel, so a failure
// points at cursor semantics instead of rendering.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/cursor_collection.dart';
import 'package:semi_design_flutter/src/monaco/controller/cursor_movement.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection sel(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);

void main() {
  late Document document;

  setUp(() {
    document = Document.create('abcdef\nab\nabcdef');
  });

  tearDown(() {
    document.dispose();
  });

  test('default collection has a single caret at the document start', () {
    final CursorCollection cursors = CursorCollection(document);
    expect(cursors.length, 1);
    expect(cursors.primarySelection, Selection.collapsed(const Position(1, 1)));
  });

  test('setSelections keeps the first selection as primary', () {
    final CursorCollection cursors = CursorCollection(document);
    cursors.setSelections(<Selection>[sel(1, 3, 1, 3), sel(3, 2, 3, 2)]);
    expect(cursors.length, 2);
    expect(cursors.primarySelection, sel(1, 3, 1, 3));
    expect(cursors.selections[1], sel(3, 2, 3, 2));
  });

  test('empty selections normalise to one caret at (1,1)', () {
    final CursorCollection cursors = CursorCollection(document);
    cursors.setSelections(<Selection>[]);
    expect(cursors.length, 1);
    expect(cursors.primarySelection, Selection.collapsed(const Position(1, 1)));
  });

  test('moving a caret keeps extension anchor and reverses direction', () {
    final CursorCollection cursors = CursorCollection(document);
    cursors.setSelections(<Selection>[sel(1, 4, 1, 4)]);

    expect(cursors.moveSelections(CursorMove.left, extend: true), isTrue);
    expect(cursors.primarySelection, sel(1, 4, 1, 3));

    expect(cursors.moveSelections(CursorMove.left, extend: true), isTrue);
    expect(cursors.primarySelection, sel(1, 4, 1, 2));
    expect(cursors.primarySelection.isReversed(), isTrue);

    // A plain arrow collapses to the selection edge without moving a character.
    expect(cursors.moveSelections(CursorMove.right), isTrue);
    expect(cursors.primarySelection, Selection.collapsed(const Position(1, 4)));
  });

  test('vertical movement remembers the preferred column', () {
    final CursorCollection cursors = CursorCollection(document);
    cursors.setSelections(<Selection>[sel(1, 5, 1, 5)]);
    cursors.moveSelections(CursorMove.down);
    expect(cursors.primarySelection.getPosition(), const Position(2, 3));
    cursors.moveSelections(CursorMove.down);
    expect(cursors.primarySelection.getPosition(), const Position(3, 5));

    // A horizontal move clears the memory.
    cursors.moveSelections(CursorMove.left);
    cursors.moveSelections(CursorMove.down);
    expect(cursors.primarySelection.getPosition(), const Position(3, 4));
  });

  test('identical collapsed cursors merge', () {
    final CursorCollection cursors = CursorCollection(document);
    cursors.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
      Selection.collapsed(const Position(1, 2)),
      Selection.collapsed(const Position(2, 1)),
    ]);
    expect(cursors.length, 2);
    expect(
      cursors.selections.contains(Selection.collapsed(const Position(1, 2))),
      isTrue,
    );
  });

  test('overlapping selections merge and the primary keeps its direction', () {
    final CursorCollection cursors = CursorCollection(document);
    cursors.setSelections(<Selection>[
      sel(1, 5, 1, 2), // primary, reversed, covers 2..5
      sel(1, 4, 1, 6), // secondary, covers 4..6
    ]);
    expect(cursors.length, 1);
    // Union is 2..6; the primary's reversed direction is kept.
    expect(cursors.primarySelection, sel(1, 6, 1, 2));
  });

  test('touching cursors merge only when one is collapsed', () {
    final CursorCollection cursors = CursorCollection(document);
    // Two non-collapsed ranges touching at column 3 do not overlap.
    cursors.setSelections(<Selection>[sel(1, 1, 1, 3), sel(1, 3, 1, 5)]);
    expect(cursors.length, 2);

    // A collapsed cursor at the end of a range touches it, so it merges.
    cursors.setSelections(<Selection>[
      sel(1, 1, 1, 3),
      Selection.collapsed(const Position(1, 3)),
    ]);
    expect(cursors.length, 1);
    expect(cursors.primarySelection, sel(1, 1, 1, 3));
  });

  test('secondary cursors can be removed without touching the primary', () {
    final CursorCollection cursors = CursorCollection(document);
    cursors.setSelections(<Selection>[
      sel(1, 1, 1, 1),
      sel(2, 1, 2, 1),
      sel(3, 1, 3, 1),
    ]);
    cursors.removeCursor(0); // primary is not removable
    expect(cursors.length, 3);
    cursors.removeCursor(2);
    expect(cursors.length, 2);
    cursors.killSecondaryCursors();
    expect(cursors.selections, <Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
  });

  test('clamping after a document shrink pulls cursors inside', () {
    final CursorCollection cursors = CursorCollection(document);
    cursors.setSelections(<Selection>[
      Selection.collapsed(const Position(3, 7)),
      Selection.collapsed(const Position(2, 3)),
    ]);
    document.applyEdits(<ValidAnnotatedEditOperation>[
      ValidAnnotatedEditOperation(
        null,
        Range(2, 1, 3, 7),
        null,
        false,
        false,
        false,
      ),
    ]);
    cursors.clampToDocument();
    // Both cursors collapse onto the same position, so they merge.
    expect(cursors.length, 1);
    expect(cursors.primarySelection, Selection.collapsed(const Position(2, 1)));
  });
}
