// CSS folding tests: upstream parity for blocks, comments, regions and limits.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';

import 'css_test_support.dart';

void main() {
  final CssLanguageService service = CssLanguageService();

  group('upstream folding parity', () {
    for (final Map<String, dynamic> entry in referenceSection('folding')) {
      final String name = entry['name'] as String;
      final String text = entry['text'] as String;
      final int? rangeLimit = entry['rangeLimit'] as int?;
      final List<Map<String, dynamic>> expected =
          (entry['ranges'] as List<dynamic>).cast<Map<String, dynamic>>();
      test(name, () {
        final List<CssFoldingRange> actual = service.foldingRanges(
          text,
          rangeLimit: rangeLimit,
        );
        expectJsonEquals(
          actual.map(foldingRangeToJson).toList(),
          expected,
          reason: 'folding/$name',
        );
      });
    }
  });

  group('folding details', () {
    test('range kinds map to Monaco folding kinds', () {
      const String text = '/* #region A */\n'
          'a {\n'
          '  color: red;\n'
          '}\n'
          '/* one\ntwo */\n'
          '/* #endregion */\n';
      final List<CssFoldingRange> ranges = service.foldingRanges(text);
      expect(ranges, hasLength(3));
      final CssFoldingRange region = ranges.firstWhere(
        (CssFoldingRange r) => r.kind == CssFoldingRangeKind.region,
      );
      expect((region.startLine, region.endLine), (1, 7));
      final CssFoldingRange comment = ranges.firstWhere(
        (CssFoldingRange r) => r.kind == CssFoldingRangeKind.comment,
      );
      expect((comment.startLine, comment.endLine), (5, 6));
      expect(
        ranges.where((CssFoldingRange r) => r.kind == null).single.startLine,
        2,
      );
    });

    test('single-line and empty documents have no folding ranges', () {
      expect(service.foldingRanges('a { color: red; }'), isEmpty);
      expect(service.foldingRanges(''), isEmpty);
      expect(service.foldingRanges('\n\n'), isEmpty);
    });

    test('rangeLimit 0 behaves like no limit', () {
      const String text = 'a {\n  color: red;\n}\nb {\n  color: blue;\n}\n';
      expect(service.foldingRanges(text, rangeLimit: 0), hasLength(2));
      expect(service.foldingRanges(text, rangeLimit: 1), hasLength(1));
    });
  });
}
