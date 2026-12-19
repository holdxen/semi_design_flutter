// `LanguageConfiguration.foldingRules` (`languageConfiguration.ts`): the
// off-side rule (empty lines belong to the next block) and region markers
// (`#region` / `#endregion`). This pins both paths in `computeIndentRanges`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

void main() {
  group('offSide', () {
    test('empty lines belong to the next block when offSide is true', () {
      final doc = Document.create('func a() {\n\n  b();\n}\n');
      final ranges = computeIndentRanges(
        doc,
        tabSize: 4,
        foldingRules: const FoldingRules(offSide: true),
      );
      // The blank line inside `a()` is part of the block (off-side), so the
      // block spans lines 2-4 and is foldable.
      expect(ranges.any((r) => r.startLine == 2 && r.endLine == 4), isTrue);
    });

    test('empty lines belong to the previous block when offSide is false', () {
      final doc = Document.create('func a() {\n\n  b();\n}\n');
      final ranges = computeIndentRanges(
        doc,
        tabSize: 4,
        foldingRules: const FoldingRules(offSide: false),
      );
      // Without off-side the blank line is skipped, so the block spans
      // lines 1-3 (the content inside `func a() {`).
      expect(ranges.any((r) => r.startLine == 1 && r.endLine == 3), isTrue);
    });

    test('default (null foldingRules) keeps the previous behaviour', () {
      final doc = Document.create('func a() {\n\n  b();\n}\n');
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
          markers: FoldingMarkers(
            start: r'^#region',
            end: r'^#endregion',
          ),
        ),
      );
      // The region spans lines 1-4.
      expect(ranges.any((r) => r.startLine == 1 && r.endLine == 4), isTrue);
    });

    test('multiple regions produce multiple ranges', () {
      final doc = Document.create('#region a\nx\n#endregion\n#region b\ny\n#endregion\n');
      final ranges = computeIndentRanges(
        doc,
        tabSize: 4,
        foldingRules: const FoldingRules(
          markers: FoldingMarkers(
            start: r'^#region',
            end: r'^#endregion',
          ),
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
          markers: FoldingMarkers(
            start: r'^#region',
            end: r'^#endregion',
          ),
        ),
      );
      expect(ranges, isEmpty);
    });
  });
}
