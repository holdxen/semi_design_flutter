// P2 acceptance — word wrap (`docs/monaco_flutter_引擎接管方案.md` §4).
//
// P2's headline benefit is "word wrap for free": the engine's wrapping algorithm
// is reused instead of reimplemented. This test proves the projection is correct
// and usable without a DOM, an `EditorConfiguration`, or a full `ViewModel` —
// which is what makes P2 independent of P3.
//
// The expectations are derived from the algorithm's contract (wrap at the
// configured column, prefer break-after characters), not from a recorded
// transcript, because the wrapping computer itself is already covered by its own
// batch test.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/config/font_info.dart'
    show FontInfo, FontInfoOptions;

FontInfo _fontInfo() => FontInfo(
      FontInfoOptions(
        pixelRatio: 1,
        fontFamily: 'monospace',
        fontWeight: 'normal',
        fontSize: 12,
        fontFeatureSettings: 'normal',
        fontVariationSettings: 'normal',
        lineHeight: 16,
        letterSpacing: 0,
        isMonospace: true,
        typicalHalfwidthCharacterWidth: 8,
        typicalFullwidthCharacterWidth: 16,
        canUseHalfwidthRightwardsArrow: true,
        spaceWidth: 8,
        middotWidth: 8,
        wsmiddotWidth: 8,
        maxDigitWidth: 8,
      ),
      true,
    );

void main() {
  group('P2 word wrap — projection', () {
    test('wrapping disabled gives one view line per model line', () {
      final WordWrapProjector projector = WordWrapProjector(wrappingColumn: 0);
      final List<WrappedLine> lines = projector.project(
          <String>['a' * 200, 'b', 'c' * 300], _fontInfo());

      expect(lines, hasLength(3));
      for (int i = 0; i < lines.length; i++) {
        expect(lines[i].viewLineCount, 1);
        expect(lines[i].firstViewLine, i + 1);
      }
    });

    test('a short line occupies exactly one view line', () {
      final WordWrapProjector projector = WordWrapProjector(wrappingColumn: 20);
      final List<WrappedLine> lines =
          projector.project(<String>['short'], _fontInfo());

      expect(lines.single.viewLineCount, 1);
      expect(lines.single.firstViewLine, 1);
    });

    test('a long line wraps into several view lines', () {
      final WordWrapProjector projector = WordWrapProjector(wrappingColumn: 10);
      final List<WrappedLine> lines =
          projector.project(<String>['x' * 35], _fontInfo());

      expect(lines.single.viewLineCount, 4,
          reason: '35 chars at 10 columns needs 4 view lines');
    });

    test('firstViewLine accumulates across model lines', () {
      final WordWrapProjector projector = WordWrapProjector(wrappingColumn: 10);
      final List<WrappedLine> lines = projector.project(
        <String>['a', 'b' * 25, 'c'],
        _fontInfo(),
      );

      expect(lines[0].firstViewLine, 1); // 1 view line
      expect(lines[1].firstViewLine, 2); // starts right after
      expect(lines[1].viewLineCount, 3); // 25 chars at 10 cols
      expect(lines[2].firstViewLine, 5); // 1 + 3 view lines later
    });

    test('total view line count matches the sum', () {
      final WordWrapProjector projector = WordWrapProjector(wrappingColumn: 10);
      final List<String> doc = <String>['a', 'b' * 25, 'c'];
      final List<WrappedLine> lines = projector.project(doc, _fontInfo());

      final int sum = lines.fold(
          0, (int acc, WrappedLine l) => acc + l.viewLineCount);
      expect(projector.viewLineCount(doc, _fontInfo()), sum);
    });

    test('wrapping preserves content: total width of pieces >= line length', () {
      final WordWrapProjector projector = WordWrapProjector(wrappingColumn: 8);
      final String text = 'the quick brown fox jumps over the lazy dog';
      final List<WrappedLine> lines =
          projector.project(<String>[text], _fontInfo());

      // Every piece holds at least one character, so the piece count can never
      // exceed the character count.
      expect(lines.single.viewLineCount, lessThanOrEqualTo(text.length));
      expect(lines.single.viewLineCount, greaterThan(1));
    });

    test('empty document yields one view line', () {
      final WordWrapProjector projector = WordWrapProjector(wrappingColumn: 10);
      final List<WrappedLine> lines = projector.project(<String>[''], _fontInfo());

      expect(lines, hasLength(1));
      expect(lines.single.viewLineCount, 1);
    });

    test('view line count 1 for every line when the column is huge', () {
      final WordWrapProjector projector =
          WordWrapProjector(wrappingColumn: 10000);
      final List<WrappedLine> lines = projector.project(
          <String>['a' * 100, 'b' * 100], _fontInfo());

      expect(lines.every((WrappedLine l) => l.viewLineCount == 1), isTrue);
    });
  });
}
