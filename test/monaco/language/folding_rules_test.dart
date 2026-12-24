// `LanguageConfiguration.foldingRules` (`languageConfiguration.ts`): the
// off-side rule (empty lines belong to the next block) and region markers
// (`#region` / `#endregion`). This pins both paths in `computeIndentRanges`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

List<(int, int)> _pairs(List<MonacoFoldingRange> ranges) => <(int, int)>[
  for (final MonacoFoldingRange range in ranges)
    (range.startLine, range.endLine),
];

/// Upstream `Fold Whitespace Python` fixture
/// (`indentRangeProvider.test.ts:123-134`): blank / whitespace-only lines
/// between the two `def` blocks.
const List<String> _pythonWhitespace = <String>[
  'def a:',
  '  pass',
  '   ',
  '  def b:',
  '    pass',
  '  ',
  '      ',
  'def c: # since there was a deintent here',
];

void main() {
  group('offSide', () {
    test(
      'offSide true ends blocks above blank runs (upstream Python fixture)',
      () {
        // wave151 F-55 parity: `computeIndentRanges` is now upstream
        // `computeRanges` (`indentRangeProvider.ts:126-225`). With offSide true
        // blank lines are associated to the following block, so the bottom-up
        // scan ends the block before the blank run: `def a:` ends at line 5 and
        // `def b:` at line 5 (the same result as the sticky indentation path).
        final doc = Document.create(_pythonWhitespace.join('\n'));
        addTearDown(doc.dispose);
        final ranges = computeIndentRanges(
          doc,
          tabSize: 4,
          foldingRules: const FoldingRules(offSide: true),
        );
        expect(_pairs(ranges), <(int, int)>[
          (1, 5),
          (4, 5),
        ], reason: 'upstream `Fold Whitespace Python` (offSide true)');
      },
    );

    test('offSide false keeps trailing whitespace inside the blocks', () {
      final doc = Document.create(_pythonWhitespace.join('\n'));
      addTearDown(doc.dispose);
      final ranges = computeIndentRanges(
        doc,
        tabSize: 4,
        foldingRules: const FoldingRules(offSide: false),
      );
      // Without off-side the whitespace-only lines are skipped and stay in
      // the enclosing block, so the two blocks extend to line 7.
      expect(_pairs(ranges), <(int, int)>[(1, 7), (4, 7)]);
    });

    test('offSide true on the old func-a fixture follows upstream (1,3), not the old port heuristic', () {
      // The pre-wave151 port applied off-side to a top-down marker pass and
      // expected (2,4) here; upstream `computeRanges` (bottom-up) yields
      // (1,3) for both offSide values on this fixture, matching the sticky
      // indentation path (`folding_model_parity_test.dart` compares them).
      const List<String> lines = <String>['func a() {', '', '  b();', '}', ''];
      for (final bool offSide in <bool>[true, false]) {
        final doc = Document.create(lines.join('\n'));
        addTearDown(doc.dispose);
        expect(
          _pairs(
            computeIndentRanges(
              doc,
              tabSize: 4,
              foldingRules: FoldingRules(offSide: offSide),
            ),
          ),
          <(int, int)>[(1, 3)],
          reason: 'upstream computeRanges, offSide $offSide',
        );
      }
    });

    test('default (null foldingRules) keeps the previous behaviour', () {
      final doc = Document.create('func a() {\n\n  b();\n}\n');
      addTearDown(doc.dispose);
      final ranges = computeIndentRanges(doc, tabSize: 4);
      expect(ranges.any((r) => r.startLine == 1 && r.endLine == 3), isTrue);
    });
  });

  group('markers', () {
    test('region markers produce foldable ranges', () {
      final doc = Document.create('#region foo\na\nb\n#endregion\n');
      final ranges = computeIndentRanges(
        doc,
        tabSize: 4,
        foldingRules: const FoldingRules(
          markers: FoldingMarkers(start: r'^#region', end: r'^#endregion'),
        ),
      );
      // The region spans lines 1-4.
      expect(ranges.any((r) => r.startLine == 1 && r.endLine == 4), isTrue);
    });

    test('multiple regions produce multiple ranges', () {
      final doc = Document.create(
        '#region a\nx\n#endregion\n#region b\ny\n#endregion\n',
      );
      final ranges = computeIndentRanges(
        doc,
        tabSize: 4,
        foldingRules: const FoldingRules(
          markers: FoldingMarkers(start: r'^#region', end: r'^#endregion'),
        ),
      );
      expect(ranges.where((r) => r.startLine == 1).length, 1);
      expect(ranges.where((r) => r.startLine == 4).length, 1);
    });

    test('unclosed region produces no range', () {
      final doc = Document.create('#region foo\na\nb\n');
      final ranges = computeIndentRanges(
        doc,
        tabSize: 4,
        foldingRules: const FoldingRules(
          markers: FoldingMarkers(start: r'^#region', end: r'^#endregion'),
        ),
      );
      expect(ranges, isEmpty);
    });
  });
}
