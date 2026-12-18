// Upstream: `src/vs/editor/test/common/services/editorWebWorker.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart targets: `lib/src/monaco/editor_view/text_model.dart`,
// `lib/src/monaco/textbuffer/document.dart`,
// `lib/src/monaco/textbuffer/piece_tree_text_buffer.dart`.
//
// Upstream's `EditorWebWorker` is a worker host; the only part of that suite
// that observes an API this port has is the `ICommonModel` half (offset↔position
// mapping, `validatePosition`, `getValueInRange`). Upstream builds it through
// `worker.addModel(lines)`; here the same document is built with
// `Document.create(lines.join('\n'))` / `TextModel.wrap`, which is the same
// piece-tree buffer upstream's `_getModel` wraps.
//
// Every expectation below is copied from the upstream `assert.*` calls.
//
// Two inputs have no exact Dart representation because `IPosition` /
// `offsetAt` are integer-typed here (upstream passes `Number.MAX_VALUE` /
// `Number.MIN_VALUE`):
//  * `Number.MAX_VALUE` is replaced by `1 << 40`, a value far past the end of
//    the 95-character document; upstream's expectation for it is the clamped
//    end position, which is what the port must also produce.
//  * `Number.MIN_VALUE` (5e-324) is replaced by `0`; upstream floors it to
//    offset 0, so both inputs must yield position (1, 1).
//
// Ported: 4 of the 27 upstream `test(...)` cases (the `ICommonModel#*` ones).
// The other 23 drive `$computeStringDiff` / `$computeMoreMinimalEdits` /
// `$computeDiff` / `$textualSuggest` / the diff-computer fallback machinery,
// none of which exists as an observable API in this port (`outOfScopeCases`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// Upstream `Number.MAX_VALUE` stand-in: far past any end of document.
const int _maxValue = 1 << 40;

/// The `ICommonModel` fixture from the upstream `setup()`:
/// `['This is line one', 'and this is line number two', 'it is followed by #3',
/// 'and finished with the fourth.']` (95 characters).
TextModel _commonModel() {
  final Document doc = Document.create(<String>[
    'This is line one',
    'and this is line number two',
    'it is followed by #3',
    'and finished with the fourth.',
  ].join('\n'));
  final TextModel model = TextModel.wrap(doc);
  addTearDown(() {
    model.dispose();
    doc.dispose();
  });
  return model;
}

void main() {
  group('EditorWebWorker (upstream common/services/editorWebWorker.test.ts)',
      () {
    test('ICommonModel#offsetAt', () {
      final TextModel model = _commonModel();

      void assertOffsetAt(int lineNumber, int column, int offset) {
        expect(model.getOffsetAt(lineNumber, column), offset,
            reason: 'offsetAt($lineNumber, $column)');
      }

      assertOffsetAt(1, 1, 0);
      assertOffsetAt(1, 2, 1);
      assertOffsetAt(1, 17, 16);
      assertOffsetAt(2, 1, 17);
      assertOffsetAt(2, 4, 20);
      assertOffsetAt(3, 1, 45);
      assertOffsetAt(5, 30, 95);
      assertOffsetAt(5, 31, 95);
      assertOffsetAt(5, _maxValue, 95);
      assertOffsetAt(6, 30, 95);
      assertOffsetAt(_maxValue, 30, 95);
      assertOffsetAt(_maxValue, _maxValue, 95);
    });

    test('ICommonModel#positionAt', () {
      final TextModel model = _commonModel();

      void assertPositionAt(int offset, int lineNumber, int column) {
        final Position position = model.getPositionAt(offset);
        expect(position.lineNumber, lineNumber,
            reason: 'positionAt($offset).lineNumber');
        expect(position.column, column, reason: 'positionAt($offset).column');
      }

      assertPositionAt(0, 1, 1);
      // Upstream: `assertPositionAt(Number.MIN_VALUE, 1, 1)`; the smallest
      // representable integer offset here is 0.
      assertPositionAt(0, 1, 1);
      assertPositionAt(1, 1, 2);
      assertPositionAt(16, 1, 17);
      assertPositionAt(17, 2, 1);
      assertPositionAt(20, 2, 4);
      assertPositionAt(45, 3, 1);
      assertPositionAt(95, 4, 30);
      assertPositionAt(96, 4, 30);
      assertPositionAt(99, 4, 30);
      assertPositionAt(_maxValue, 4, 30);
    });

    test('ICommonModel#validatePosition, issue #15882', () {
      final Document doc = Document.create(
          '{"id": "0001","type": "donut","name": "Cake","image":{"url": '
          '"images/0001.jpg","width": 200,"height": 200},"thumbnail":{"url": '
          '"images/thumbnails/0001.jpg","width": 32,"height": 32}}');
      final TextModel model = TextModel.wrap(doc);
      addTearDown(() {
        model.dispose();
        doc.dispose();
      });

      expect(model.getOffsetAt(1, 2), 1);
    });

    test('ICommonModel#getValueInRange, issue #17424', () {
      final Document doc = Document.create(
          <String>['package main', 'func foo() {', '}'].join('\n'));
      final TextModel model = TextModel.wrap(doc);
      addTearDown(() {
        model.dispose();
        doc.dispose();
      });

      // `endLineNumber` 4 is one past the 3-line model; upstream
      // `TextModel.getValueInRange` validates the range first, so this reads
      // `'}'` instead of throwing.
      final String value = model.getValueInRange(Range(3, 1, 4, 1));
      expect(value, '}');
    });
  });
}
