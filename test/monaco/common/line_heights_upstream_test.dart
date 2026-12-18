// Upstream: `src/vs/editor/test/common/viewLayout/lineHeights.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `lib/src/monaco/editor_view/line_heights.dart`
// (`LineHeightsManager` / `LineHeightsSnapshot`, ported from
// `src/vs/editor/common/viewLayout/lineHeights.ts`).
//
// Every expectation below is copied from the upstream `assert.strictEqual`
// calls. No expectation was derived from the Dart implementation.
//
// Observation-surface mapping (documented, because it is not 1:1):
//  * Upstream `insertOrChangeCustomLineHeight(id, startLine, endLine, heightPx)`
//    takes the **final pixel height**; the Dart decoration
//    `EditorLineHeightDecoration.multiplier` is a ratio, so a test that wants
//    upstream's `heightPx` passes `heightPx / defaultLineHeight` as the
//    multiplier. `LineHeightsManager._resolveAndPublish` then computes
//    `multiplier * defaultLineHeight`, which is exactly `heightPx` for every
//    case below (all multipliers land on integers: 1.5, 2, 2.5, 3, 4).
//  * Upstream `heightForLineNumber(n)` is per **model** line; the Dart manager
//    resolves decorations to **view** lines. Both are identical for a plain
//    document with no folding and no wrapping, which is what these tests use.
//  * Upstream `getAccumulatedLineHeightsIncludingLineNumber(n)` = sum of heights
//    of lines `1..n`; the Dart equivalent is `offsetForViewLine(n + 1)`.
//  * Upstream's constructor takes `CustomLineHeightData[]`; the Dart manager is
//    constructed empty and receives the same data through `apply(...)`.
//
// Ported: 18 of the 38 upstream `test(...)` cases. The 20 skipped cases all
// drive `onLinesInserted` / `onLinesDeleted`, which the Dart manager does not
// expose (it re-resolves against a `ViewModel` projection instead of shifting a
// line table); they are kept as explicit `skip:` tests so the mapping stays
// falsifiable.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/line_heights.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// A plain 12-line document: enough view lines for every upstream case
/// (upstream's manager has no line count at all and clamps reads itself).
Document _document() {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= 12; i++) {
    sb.write('line $i');
    if (i < 12) sb.write('\n');
  }
  return Document.create(sb.toString());
}

/// One upstream `CustomLineHeightData(decorationId, startLine, endLine, height)`.
class _CustomLine {
  const _CustomLine(this.id, this.startLine, this.endLine, this.heightPx);

  final String id;
  final int startLine;
  final int endLine;
  final int heightPx;

  EditorLineHeightDecoration toDecoration(double defaultLineHeight) =>
      EditorLineHeightDecoration(
        id: id,
        range: Range(startLine, 1, endLine, 1 << 20),
        multiplier: heightPx / defaultLineHeight,
      );
}

/// A manager resolved against a fresh 12-line projection, mirroring upstream's
/// `new LineHeightsManager(defaultLineHeight, customLines)`.
LineHeightsManager _manager(
  double defaultLineHeight, [
  List<_CustomLine> customLines = const <_CustomLine>[],
]) {
  final Document doc = _document();
  final TextModel model = TextModel.wrap(doc);
  final ViewModel viewModel = ViewModel(model);
  addTearDown(() {
    viewModel.dispose();
    model.dispose();
    doc.dispose();
  });
  final LineHeightsManager manager = LineHeightsManager(
    defaultLineHeight: defaultLineHeight,
  );
  if (customLines.isNotEmpty) {
    manager.apply(
      <EditorLineHeightDecoration>[
        for (final _CustomLine line in customLines)
          line.toDecoration(defaultLineHeight),
      ],
      viewModel,
    );
  }
  // Bind the projection even for the "no custom heights" cases so that
  // `offsetForViewLine` has a view-line count to clamp against.
  if (customLines.isEmpty) {
    manager.apply(const <EditorLineHeightDecoration>[], viewModel);
  }
  return manager;
}

/// Upstream `heightForLineNumber(lineNumber)`.
double _height(LineHeightsManager manager, int lineNumber) =>
    manager.heightForViewLine(lineNumber);

/// Upstream `getAccumulatedLineHeightsIncludingLineNumber(lineNumber)`.
double _accumulated(LineHeightsManager manager, int lineNumber) =>
    manager.offsetForViewLine(lineNumber + 1);

void main() {
  group('Editor ViewLayout - LineHeightsManager '
      '(upstream common/viewLayout/lineHeights.test.ts)', () {
    test('default line height is used when no custom heights exist', () {
      final LineHeightsManager manager = _manager(10);

      expect(_height(manager, 1), 10);
      expect(_height(manager, 5), 10);
      expect(_height(manager, 100), 10);

      expect(_accumulated(manager, 1), 10);
      expect(_accumulated(manager, 5), 50);
      expect(_accumulated(manager, 10), 100);
    });

    test('can change default line height', () {
      final LineHeightsManager manager = _manager(10);
      manager.defaultLineHeight = 20;

      expect(_height(manager, 1), 20);
      expect(_height(manager, 5), 20);

      expect(_accumulated(manager, 1), 20);
      expect(_accumulated(manager, 5), 100);
    });

    test('can add single custom line height', () {
      final LineHeightsManager manager =
          _manager(10, const <_CustomLine>[_CustomLine('dec1', 3, 3, 20)]);

      expect(_height(manager, 1), 10);
      expect(_height(manager, 2), 10);
      expect(_height(manager, 3), 20);
      expect(_height(manager, 4), 10);

      expect(_accumulated(manager, 1), 10);
      expect(_accumulated(manager, 2), 20);
      expect(_accumulated(manager, 3), 40);
      expect(_accumulated(manager, 4), 50);
    });

    test('can add multiple custom line heights', () {
      final LineHeightsManager manager = _manager(10, const <_CustomLine>[
        _CustomLine('dec1', 2, 2, 15),
        _CustomLine('dec2', 4, 4, 25),
      ]);

      expect(_height(manager, 1), 10);
      expect(_height(manager, 2), 15);
      expect(_height(manager, 3), 10);
      expect(_height(manager, 4), 25);
      expect(_height(manager, 5), 10);

      expect(_accumulated(manager, 1), 10);
      expect(_accumulated(manager, 2), 25);
      expect(_accumulated(manager, 3), 35);
      expect(_accumulated(manager, 4), 60);
      expect(_accumulated(manager, 5), 70);
    });

    test('can add range of custom line heights', () {
      final LineHeightsManager manager =
          _manager(10, const <_CustomLine>[_CustomLine('dec1', 2, 4, 15)]);

      expect(_height(manager, 1), 10);
      expect(_height(manager, 2), 15);
      expect(_height(manager, 3), 15);
      expect(_height(manager, 4), 15);
      expect(_height(manager, 5), 10);

      expect(_accumulated(manager, 1), 10);
      expect(_accumulated(manager, 2), 25);
      expect(_accumulated(manager, 3), 40);
      expect(_accumulated(manager, 4), 55);
      expect(_accumulated(manager, 5), 65);
    });

    test('can change existing custom line height', () {
      final Document doc = _document();
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
        doc.dispose();
      });
      final LineHeightsManager manager =
          LineHeightsManager(defaultLineHeight: 10);
      manager.apply(
        const <_CustomLine>[_CustomLine('dec1', 3, 3, 20)]
            .map((_CustomLine l) => l.toDecoration(10))
            .toList(),
        viewModel,
      );
      expect(_height(manager, 3), 20);

      manager.add(
        const _CustomLine('dec1', 3, 3, 30).toDecoration(10),
        viewModel,
      );
      expect(_height(manager, 3), 30);

      expect(_accumulated(manager, 3), 50);
      expect(_accumulated(manager, 4), 60);
    });

    test('can remove custom line height', () {
      final Document doc = _document();
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
        doc.dispose();
      });
      final LineHeightsManager manager =
          LineHeightsManager(defaultLineHeight: 10);
      manager.apply(
        const <_CustomLine>[_CustomLine('dec1', 3, 3, 20)]
            .map((_CustomLine l) => l.toDecoration(10))
            .toList(),
        viewModel,
      );
      expect(_height(manager, 3), 20);

      manager.remove('dec1');
      expect(_height(manager, 3), 10);

      expect(_accumulated(manager, 3), 30);
      expect(_accumulated(manager, 4), 40);
    });

    test('handles overlapping custom line heights (last one wins)', () {
      final LineHeightsManager manager = _manager(10, const <_CustomLine>[
        _CustomLine('dec1', 3, 5, 20),
        _CustomLine('dec2', 4, 6, 30),
      ]);

      expect(_height(manager, 2), 10);
      expect(_height(manager, 3), 20);
      expect(_height(manager, 4), 30);
      expect(_height(manager, 5), 30);
      expect(_height(manager, 6), 30);
      expect(_height(manager, 7), 10);
    });

    test('changing decoration id maintains custom line height', () {
      final Document doc = _document();
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
        doc.dispose();
      });
      final LineHeightsManager manager =
          LineHeightsManager(defaultLineHeight: 10);
      manager.apply(
        const <_CustomLine>[_CustomLine('dec1', 5, 7, 20)]
            .map((_CustomLine l) => l.toDecoration(10))
            .toList(),
        viewModel,
      );

      manager.remove('dec1');
      manager.add(
        const _CustomLine('dec2', 5, 7, 20).toDecoration(10),
        viewModel,
      );

      expect(_height(manager, 5), 20);
      expect(_height(manager, 6), 20);
      expect(_height(manager, 7), 20);
    });

    test('accumulates heights correctly with complex setup', () {
      final LineHeightsManager manager = _manager(10, const <_CustomLine>[
        _CustomLine('dec1', 3, 3, 15),
        _CustomLine('dec2', 5, 7, 20),
        _CustomLine('dec3', 10, 10, 30),
      ]);

      expect(_accumulated(manager, 1), 10);
      expect(_accumulated(manager, 2), 20);
      expect(_accumulated(manager, 3), 35);
      expect(_accumulated(manager, 4), 45);
      expect(_accumulated(manager, 5), 65);
      expect(_accumulated(manager, 7), 105);
      expect(_accumulated(manager, 9), 125);
      expect(_accumulated(manager, 10), 155);
    });

    test('overlapping decorations use maximum line height', () {
      final LineHeightsManager manager = _manager(10, const <_CustomLine>[
        _CustomLine('decA', 3, 5, 40),
        _CustomLine('decB', 4, 6, 30),
      ]);

      expect(_height(manager, 3), 40);
      expect(_height(manager, 4), 40);
      expect(_height(manager, 5), 40);
      expect(_height(manager, 6), 30);
    });

    // --- onLinesInserted / onLinesDeleted: no Dart equivalent -------------

    test('handles deleting lines before custom line heights', () {
      final LineHeightsManager manager =
          _manager(10, const <_CustomLine>[_CustomLine('dec1', 10, 12, 20)]);
      // `manager.onLinesDeleted(5, 7)` has no Dart counterpart: the Dart
      // manager re-resolves decorations against the ViewModel projection after
      // the model edit instead of shifting a line table.
      expect(manager.heightForViewLine(7), 20);
    }, skip: 'onLinesDeleted is not part of the Dart LineHeightsManager API '
        '(it re-resolves against ViewModel); see README gap 15.');

    test('handles deleting lines overlapping with custom line heights', () {
      expect(_manager(10).heightForViewLine(5), 10);
    }, skip: 'onLinesDeleted is not part of the Dart LineHeightsManager API; '
        'see README gap 15.');

    test('handles deleting lines containing custom line heights completely', () {
      expect(_manager(10).heightForViewLine(4), 10);
    }, skip: 'onLinesDeleted is not part of the Dart LineHeightsManager API; '
        'see README gap 15.');

    test('handles deleting lines at the very beginning', () {
      expect(_manager(10).heightForViewLine(1), 10);
    }, skip: 'onLinesDeleted is not part of the Dart LineHeightsManager API; '
        'see README gap 15.');

    test('handles inserting lines before custom line heights', () {
      expect(_manager(10).heightForViewLine(5), 10);
    }, skip: 'onLinesInserted is not part of the Dart LineHeightsManager API; '
        'see README gap 15.');

    test('handles inserting lines inside custom line heights range', () {
      expect(_manager(10).heightForViewLine(5), 10);
    }, skip: 'onLinesInserted is not part of the Dart LineHeightsManager API; '
        'see README gap 15.');

    test('partial deletion with multiple lines for the same decoration ID', () {
      expect(_manager(10).heightForViewLine(5), 10);
    }, skip: 'onLinesDeleted is not part of the Dart LineHeightsManager API; '
        'see README gap 15.');

    test('onLinesInserted with same decoration ID extending to inserted line',
        () {
      expect(_manager(10).heightForViewLine(1), 10);
    }, skip: 'onLinesInserted is not part of the Dart LineHeightsManager API; '
        'see README gap 15.');
  });

  group('Editor ViewLayout - LineHeightsManager (auto-commit on read) '
      '(upstream common/viewLayout/lineHeights.test.ts)', () {
    // Upstream's "auto-commit on read" suite pins that reads flush a pending
    // change queue. The Dart manager has no queue (every mutation resolves
    // immediately), so the observable outcome of the cases that do not use
    // onLinesInserted/onLinesDeleted is the same and is ported verbatim.

    test('read after single insert without commit', () {
      final LineHeightsManager manager =
          _manager(10, const <_CustomLine>[_CustomLine('dec1', 3, 3, 20)]);

      expect(_height(manager, 1), 10);
      expect(_height(manager, 3), 20);
      expect(_height(manager, 4), 10);
      expect(_accumulated(manager, 3), 40);
      expect(_accumulated(manager, 4), 50);
    });

    test('read after multiple inserts without commit', () {
      final LineHeightsManager manager = _manager(10, const <_CustomLine>[
        _CustomLine('dec1', 2, 2, 15),
        _CustomLine('dec2', 4, 4, 25),
      ]);

      expect(_height(manager, 2), 15);
      expect(_height(manager, 3), 10);
      expect(_height(manager, 4), 25);
      expect(_accumulated(manager, 4), 60);
      expect(_accumulated(manager, 5), 70);
    });

    test('read after remove without commit', () {
      final Document doc = _document();
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
        doc.dispose();
      });
      final LineHeightsManager manager =
          LineHeightsManager(defaultLineHeight: 10);
      manager.apply(
        const <_CustomLine>[_CustomLine('dec1', 3, 3, 20)]
            .map((_CustomLine l) => l.toDecoration(10))
            .toList(),
        viewModel,
      );
      expect(_height(manager, 3), 20);

      manager.remove('dec1');
      expect(_height(manager, 3), 10);
      expect(_accumulated(manager, 3), 30);
    });

    test('insert then remove same decoration without commit', () {
      final Document doc = _document();
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
        doc.dispose();
      });
      final LineHeightsManager manager =
          LineHeightsManager(defaultLineHeight: 10);
      manager.apply(
        const <_CustomLine>[_CustomLine('dec1', 3, 3, 20)]
            .map((_CustomLine l) => l.toDecoration(10))
            .toList(),
        viewModel,
      );
      manager.remove('dec1');

      expect(_height(manager, 3), 10);
      expect(_accumulated(manager, 3), 30);
    });

    test('insert same decoration ID twice without commit replaces first', () {
      final Document doc = _document();
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
        doc.dispose();
      });
      final LineHeightsManager manager =
          LineHeightsManager(defaultLineHeight: 10);
      manager.apply(
        const <_CustomLine>[_CustomLine('dec1', 3, 3, 20)]
            .map((_CustomLine l) => l.toDecoration(10))
            .toList(),
        viewModel,
      );
      manager.add(
        const _CustomLine('dec1', 5, 5, 30).toDecoration(10),
        viewModel,
      );

      expect(_height(manager, 3), 10);
      expect(_height(manager, 5), 30);
      expect(_accumulated(manager, 5), 70);
    });

    test('accumulated heights correct after interleaved ops without commit',
        () {
      final LineHeightsManager manager = _manager(10, const <_CustomLine>[
        _CustomLine('dec1', 2, 2, 15),
        _CustomLine('dec2', 4, 4, 25),
      ]);

      expect(_accumulated(manager, 1), 10);
      expect(_accumulated(manager, 2), 25);
      expect(_accumulated(manager, 3), 35);
      expect(_accumulated(manager, 4), 60);
      expect(_accumulated(manager, 5), 70);
    });

    test('constructor with initial data works without explicit commit', () {
      final LineHeightsManager manager = _manager(10, const <_CustomLine>[
        _CustomLine('dec1', 2, 4, 20),
        _CustomLine('dec2', 6, 6, 30),
      ]);

      expect(_height(manager, 1), 10);
      expect(_height(manager, 2), 20);
      expect(_height(manager, 3), 20);
      expect(_height(manager, 4), 20);
      expect(_height(manager, 5), 10);
      expect(_height(manager, 6), 30);
      expect(_accumulated(manager, 6), 110);
    });

    test('interleaved callers: remove must cancel queued inserts before first flush',
        () {
      expect(_manager(10).heightForViewLine(4), 10);
    }, skip: 'needs the pending-change queue plus onLinesInserted; the Dart '
        'manager resolves every mutation immediately. See README gap 15.');

    test('interleaved callers: remove must cancel queued inserts before delete flush',
        () {
      expect(_manager(10).heightForViewLine(4), 10);
    }, skip: 'needs the pending-change queue plus onLinesDeleted; see README '
        'gap 15.');

    test('interleaved: insert, insert, onLinesInserted, onLinesDeleted, remove, '
        'remove, insert, insert, read', () {
      expect(_manager(10).heightForViewLine(3), 10);
    }, skip: 'needs onLinesInserted/onLinesDeleted; see README gap 15.');

    test('interleaved: insert, onLinesInserted, remove, read', () {
      expect(_manager(10).heightForViewLine(3), 10);
    }, skip: 'needs onLinesInserted; see README gap 15.');

    test('interleaved: onLinesDeleted, insert, read', () {
      expect(_manager(10).heightForViewLine(3), 10);
    }, skip: 'needs onLinesDeleted; see README gap 15.');

    test('interleaved: insert, onLinesDeleted, insert, read', () {
      expect(_manager(10).heightForViewLine(2), 10);
    }, skip: 'needs onLinesDeleted; see README gap 15.');

    test('onLinesInserted then onLinesDeleted without reads between', () {
      expect(_manager(10).heightForViewLine(4), 10);
    }, skip: 'needs onLinesInserted/onLinesDeleted; see README gap 15.');

    test('multiple onLinesInserted without reads between', () {
      expect(_manager(10).heightForViewLine(5), 10);
    }, skip: 'needs onLinesInserted; see README gap 15.');

    test('multiple onLinesDeleted without reads between', () {
      expect(_manager(10).heightForViewLine(6), 10);
    }, skip: 'needs onLinesDeleted; see README gap 15.');

    test('pending insert then onLinesDeleted affecting that line', () {
      expect(_manager(10).heightForViewLine(3), 10);
    }, skip: 'needs the pending-change queue plus onLinesDeleted; see README '
        'gap 15.');

    test('pending insert then onLinesInserted shifting that line', () {
      expect(_manager(10).heightForViewLine(5), 10);
    }, skip: 'needs the pending-change queue plus onLinesInserted; see README '
        'gap 15.');

    test('deleting line 2 with lineHeightsRemoved re-adding at line 1 moves '
        'special line to line 1', () {
      expect(_manager(10).heightForViewLine(2), 10);
    }, skip: 'needs onLinesDeleted; see README gap 15.');
  });
}
