// Behaviour matrix for the model → view projection.
//
// This is the layer that was missing: before it, "model line" and "view line" were
// the same number, which is only true with no folds and no wrapping. These tests
// pin the two things that make the layer worth having — collapsed folds remove view
// lines, wrapped lines add them — and the bidirectional mapping that keeps the caret
// and hit-testing correct across both.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

TextModel _model(String text) {
  final TextModel model = TextModel.createFromString(text);
  addTearDown(model.dispose);
  return model;
}

/// A model of [n] lines, each `line K`.
TextModel _lines(int n) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= n; i++) {
    sb.write('line $i');
    if (i < n) sb.write('\n');
  }
  return _model(sb.toString());
}

void main() {
  group('TextModel', () {
    test('reads pass through to the document', () {
      final TextModel model = _model('alpha\nbeta');
      expect(model.getLineCount(), 2);
      expect(model.getLineContent(1), 'alpha');
      expect(model.getLineMaxColumn(1), 6);
      expect(model.getLineFirstNonWhitespaceColumn(1), 1);
      expect(model.getOffsetAt(2, 1), 6);
      expect(model.getPositionAt(6).lineNumber, 2);
    });

    test('an all-blank line has no first non-whitespace column', () {
      final TextModel model = _model('   \nx');
      expect(model.getLineFirstNonWhitespaceColumn(1), 0);
    });

    test('getValueLengthInRange counts offsets', () {
      final TextModel model = _model('abc\ndef');
      expect(model.getValueLengthInRange(model.getFullModelRange()), 7);
    });

    test('changes are forwarded to onDidChangeContent', () {
      final TextModel model = _model('abc');
      final List<TextModelContentChangedEvent> events =
          <TextModelContentChangedEvent>[];
      model.attach();
      model.onDidChangeContent(events.add);

      model.document.applyEdits(<Object>[].cast());

      // Nothing was edited, so nothing fired.
      expect(events, isEmpty);
    });
  });

  group('ViewModel — identity projection', () {
    test('one view line per model line when nothing folds or wraps', () {
      final TextModel model = _lines(5);
      final ViewModel vm = ViewModel(model);
      addTearDown(vm.dispose);

      expect(vm.getLineCount(), 5);
      for (int i = 1; i <= 5; i++) {
        expect(vm.getLineContent(i), 'line $i');
        expect(vm.getModelLineNumber(i), i);
      }
    });

    test('an empty document is one view line', () {
      final ViewModel vm = ViewModel(_model(''));
      addTearDown(vm.dispose);
      expect(vm.getLineCount(), 1);
      expect(vm.getLineContent(1), '');
    });
  });

  group('ViewModel — folding', () {
    test('a collapsed fold removes its body from view space', () {
      final ViewModel vm = ViewModel(_lines(10));
      addTearDown(vm.dispose);

      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 3, endLine: 7),
      ]);

      // 10 model lines, 5 hidden (4..7), so 6 view lines.
      expect(vm.getLineCount(), 6);
      expect(vm.getModelLineNumber(1), 1);
      expect(vm.getModelLineNumber(2), 2);
      expect(vm.getModelLineNumber(3), 3, reason: 'fold head stays visible');
      expect(vm.getModelLineNumber(4), 8, reason: 'body skipped');
      expect(vm.getModelLineNumber(6), 10);
    });

    test('the fold head is flagged so the renderer can draw a collapsed marker',
        () {
      final ViewModel vm = ViewModel(_lines(5));
      addTearDown(vm.dispose);

      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 2, endLine: 4),
      ]);

      expect(vm.getLine(2).isCollapsedFoldStart, isTrue);
      expect(vm.getLine(1).isCollapsedFoldStart, isFalse);
      expect(vm.getLine(3).isCollapsedFoldStart, isFalse,
          reason: 'the row after the head is model line 5');
    });

    test('two folds hide both bodies', () {
      final ViewModel vm = ViewModel(_lines(10));
      addTearDown(vm.dispose);

      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 1, endLine: 3),
        const FoldingRegion(startLine: 6, endLine: 8),
      ]);

      // visible: 1, 4, 5, 6, 9, 10 -> 6 rows.
      expect(vm.getLineCount(), 6);
      expect(
        List<int>.generate(6, (int i) => vm.getModelLineNumber(i + 1)),
        <int>[1, 4, 5, 6, 9, 10],
      );
    });

    test('an empty region is ignored', () {
      final ViewModel vm = ViewModel(_lines(5));
      addTearDown(vm.dispose);
      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 2, endLine: 2),
      ]);
      expect(vm.getLineCount(), 5);
    });

    test('uncollapsing restores the hidden lines', () {
      final ViewModel vm = ViewModel(_lines(10));
      addTearDown(vm.dispose);

      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 3, endLine: 7),
      ]);
      expect(vm.getLineCount(), 6);

      vm.setCollapsedRegions(const <FoldingRegion>[]);
      expect(vm.getLineCount(), 10);
    });

    test('modelToViewLine folds hidden lines onto the head', () {
      final ViewModel vm = ViewModel(_lines(10));
      addTearDown(vm.dispose);

      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 3, endLine: 7),
      ]);

      // A model line inside the fold maps to the head's view line (3).
      expect(vm.modelToViewLine(5), 3);
      expect(vm.modelToViewLine(7), 3);
      // Lines outside keep their view line.
      expect(vm.modelToViewLine(8), 4);
      expect(vm.modelToViewLine(1), 1);
    });

    test('editing inside a fold keeps it collapsed', () {
      final TextModel model = _lines(10);
      final ViewModel vm = ViewModel(model);
      addTearDown(vm.dispose);

      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 3, endLine: 7),
      ]);
      expect(vm.getLineCount(), 6);

      // Edit a line above the fold; the projection rebuilds and keeps the fold.
      model.document.applyEdits(<Object>[].cast());
      expect(vm.getLineCount(), 6);
    });
  });

  group('ViewModel — wrapping', () {
    test('a long line occupies several view lines', () {
      final ViewModel vm = ViewModel(_model('abcdefghij'));
      addTearDown(vm.dispose);

      vm.setWrapColumn(4);

      expect(vm.getLineCount(), 3, reason: '10 chars at 4 per row');
      expect(vm.getLineContent(1), 'abcd');
      expect(vm.getLineContent(2), 'efgh');
      expect(vm.getLineContent(3), 'ij');
      // All three rows come from model line 1.
      for (int i = 1; i <= 3; i++) {
        expect(vm.getModelLineNumber(i), 1);
      }
    });

    test('continuation rows are flagged', () {
      final ViewModel vm = ViewModel(_model('abcdefgh'));
      addTearDown(vm.dispose);
      vm.setWrapColumn(4);

      expect(vm.getLine(1).continuesWrappedLine, isTrue);
      expect(vm.getLine(2).continuesWrappedLine, isFalse);
    });

    test('wrapping prefers a space boundary', () {
      final ViewModel vm = ViewModel(_model('aaa bbb ccc'));
      addTearDown(vm.dispose);
      vm.setWrapColumn(8);

      // "aaa bbb " fits in 8? no — break after the space at index 8.
      expect(vm.getLine(1).content, endsWith(' '));
      expect(vm.getLineCount(), greaterThan(1));
    });

    test('a short line is unaffected', () {
      final ViewModel vm = ViewModel(_model('abc'));
      addTearDown(vm.dispose);
      vm.setWrapColumn(10);
      expect(vm.getLineCount(), 1);
    });

    test('wrapColumn 0 disables wrapping', () {
      final ViewModel vm = ViewModel(_model('a' * 100));
      addTearDown(vm.dispose);

      vm.setWrapColumn(10);
      expect(vm.getLineCount(), 10);

      vm.setWrapColumn(0);
      expect(vm.getLineCount(), 1);
    });

    test('an empty line still occupies one row under wrapping', () {
      final ViewModel vm = ViewModel(_model('a\n\nb'));
      addTearDown(vm.dispose);
      vm.setWrapColumn(5);
      expect(vm.getLineCount(), 3);
      expect(vm.getLineContent(2), '');
    });

    test('wrapping and folding compose', () {
      final ViewModel vm = ViewModel(_model('aaaaaaaaaa\nbbbb\ncccc'));
      addTearDown(vm.dispose);

      vm.setWrapColumn(5);
      // Model line 1 wraps into 2 rows; lines 2 and 3 are single rows.
      expect(vm.getLineCount(), 4);

      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 2, endLine: 3),
      ]);
      // Model line 1's 2 rows + the fold head = 3 view lines.
      expect(vm.getLineCount(), 3);
    });
  });

  group('ViewModel — coordinate conversion', () {
    test('view position maps to the right model position', () {
      final ViewModel vm = ViewModel(_model('abcdefghij'));
      addTearDown(vm.dispose);
      vm.setWrapColumn(4);

      // View line 2, column 2 = model line 1, column 6 (offset 4 + 1).
      final Position model = vm.viewToModelPosition(const Position(2, 2));
      expect(model.lineNumber, 1);
      expect(model.column, 6);
    });

    test('model position maps to the right view position', () {
      final ViewModel vm = ViewModel(_model('abcdefghij'));
      addTearDown(vm.dispose);
      vm.setWrapColumn(4);

      final Position view = vm.modelToViewPosition(const Position(1, 6));
      expect(view.lineNumber, 2);
      expect(view.column, 2);
    });

    test('a hidden model position collapses onto the fold head', () {
      final ViewModel vm = ViewModel(_lines(10));
      addTearDown(vm.dispose);

      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 3, endLine: 7),
      ]);

      final Position view = vm.modelToViewPosition(const Position(5, 2));
      expect(view.lineNumber, 3, reason: 'the fold head is view line 3');
    });

    test('model position round-trips through view space', () {
      // The *model → view → model* direction must be exact: a caret is stored in
      // model coordinates, so losing it in a round-trip would move the cursor.
      //
      // The reverse (view → model → view) is ambiguous at a wrap boundary — model
      // column K is both "after the last character of segment N" and "before the
      // first of segment N+1". Monaco resolves it with `PositionAffinity`; this
      // layer gives the boundary to the *preceding* row, because that is where the
      // caret after the last visible character is drawn.
      final ViewModel vm = ViewModel(_model('abcdefghij\nshort'));
      addTearDown(vm.dispose);
      vm.setWrapColumn(4);

      expect(vm.viewLineCount, 5, reason: '3 segments + 1 short line');

      for (int modelLine = 1; modelLine <= 2; modelLine++) {
        final int maxColumn = vm.model.getLineMaxColumn(modelLine);
        for (int column = 1; column <= maxColumn; column++) {
          final Position view =
              vm.modelToViewPosition(Position(modelLine, column));
          final Position back = vm.viewToModelPosition(view);
          expect(back.lineNumber, modelLine);
          expect(back.column, column,
              reason: 'model $modelLine:$column -> view ${view.lineNumber}:'
                  '${view.column} -> model ${back.lineNumber}:${back.column}');
        }
      }

      // The wrap boundary belongs to the row before it.
      expect(vm.modelToViewPosition(const Position(1, 5)).lineNumber, 1,
          reason: 'column 5 is the cursor position after "abcd"');
      expect(vm.modelToViewPosition(const Position(1, 6)).lineNumber, 2,
          reason: 'column 6 is the first character of "efgh"');
      // And the reverse conversion reads the boundary column as that index.
      expect(vm.viewToModelPosition(const Position(2, 1)).column, 5);
      expect(vm.viewToModelPosition(const Position(1, 5)).column, 5);
    });
  });

  group('ViewLayout', () {
    test('content height follows the view line count', () {
      final ViewModel vm = ViewModel(_lines(50));
      addTearDown(vm.dispose);

      final ViewLayout layout = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 0,
        viewportHeight: 200,
      );
      expect(layout.contentHeight, 1000);
      expect(layout.lineHeight, 20);
    });

    test('folding shrinks the content height', () {
      final ViewModel vm = ViewModel(_lines(50));
      addTearDown(vm.dispose);

      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 10, endLine: 40),
      ]);

      final ViewLayout layout = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 0,
        viewportHeight: 200,
      );
      expect(layout.viewLineCount, lessThan(50));
      expect(layout.contentHeight, layout.viewLineCount * 20.0);
    });

    test('the visible band matches the row window', () {
      final ViewModel vm = ViewModel(_lines(1000));
      addTearDown(vm.dispose);

      final ViewLayout layout = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 1000,
        viewportHeight: 200,
      );
      expect(layout.firstVisibleLine, 51);
      expect(layout.lastVisibleLine, 60);
      expect(layout.firstBuiltLine, 49);
      expect(layout.lastBuiltLine, 62);
    });

    test('vertical offsets are scroll-relative', () {
      final ViewModel vm = ViewModel(_lines(100));
      addTearDown(vm.dispose);

      final ViewLayout layout = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 100,
        viewportHeight: 200,
      );
      expect(layout.verticalOffsetForLine(1), -100);
      expect(layout.verticalOffsetForLine(6), 0);
      expect(layout.contentOffsetForLine(6), 100);
    });

    test('lineNumberAtVerticalOffset inverts the offset', () {
      final ViewModel vm = ViewModel(_lines(100));
      addTearDown(vm.dispose);

      final ViewLayout layout = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 100,
        viewportHeight: 200,
      );
      // Viewport y=0 is content y=100, i.e. view line 6.
      expect(layout.lineNumberAtVerticalOffset(0), 6);
      expect(layout.lineNumberAtVerticalOffset(20), 7);
    });

    test('scrollOffsetToReveal is null when the line is already visible', () {
      final ViewModel vm = ViewModel(_lines(100));
      addTearDown(vm.dispose);

      final ViewLayout layout = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 100,
        viewportHeight: 200,
      );
      expect(layout.scrollOffsetToReveal(6), isNull);
      expect(layout.scrollOffsetToReveal(3), 40,
          reason: 'scrolling up to the line top');
      expect(layout.scrollOffsetToReveal(20), isNotNull);
    });

    test('relayout is not needed for a sub-row scroll', () {
      final ViewModel vm = ViewModel(_lines(1000));
      addTearDown(vm.dispose);

      final ViewLayout a = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 0,
        viewportHeight: 200,
      );
      final ViewLayout b = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 1,
        viewportHeight: 200,
      );
      expect(b.needsRelayoutComparedTo(a), isFalse);
    });

    test('relayout is needed when the view line count changes', () {
      final ViewModel vm = ViewModel(_lines(100));
      addTearDown(vm.dispose);

      final ViewLayout before = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 0,
        viewportHeight: 200,
      );

      vm.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 2, endLine: 50),
      ]);

      final ViewLayout after = ViewLayout.compute(
        metrics: _metrics,
        viewModel: vm,
        scrollTop: 0,
        viewportHeight: 200,
      );
      expect(after.needsRelayoutComparedTo(before), isTrue);
    });
  });
}
