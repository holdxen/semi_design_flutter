// HTML folding parity tests.
//
// Compares `getFoldingRanges` output (element/comment/region ranges with
// `rangeLimit` truncation) with the captured upstream output. Lines are 1-based
// inclusive here; the capture shifts upstream's 0-based LSP lines by +1.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';

import 'html_test_support.dart';

void main() {
  final HtmlLanguageService service = HtmlLanguageService();
  final List<Map<String, dynamic>> foldingCases = referenceSection('folding');

  group('HTML folding ranges match upstream', () {
    for (final Map<String, dynamic> entry in foldingCases) {
      final String name = entry['name'] as String;
      final String text = entry['text'] as String;
      final int? rangeLimit = entry['rangeLimit'] as int?;
      test(name, () {
        final List<HtmlFoldingRange> ranges = service.foldingRanges(
          text,
          rangeLimit: rangeLimit,
        );
        expectJsonEquals(
          <Map<String, dynamic>>[
            for (final HtmlFoldingRange range in ranges) foldingToJson(range),
          ],
          entry['ranges'],
        );
      });
    }
  });

  group('HTML folding semantics', () {
    test('a range ends one line before the closing tag line', () {
      final List<HtmlFoldingRange> ranges = service.foldingRanges(
        '<div>\n  <span>x</span>\n</div>\n',
      );
      expect(ranges, <HtmlFoldingRange>[
        const HtmlFoldingRange(startLine: 1, endLine: 2),
      ]);
    });

    test('single-line elements do not fold', () {
      expect(service.foldingRanges('<div><span>x</span></div>\n'), isEmpty);
    });

    test('comments and regions carry their kinds', () {
      final List<HtmlFoldingRange> comment = service.foldingRanges(
        '<!-- one\ntwo -->\n<div>x</div>\n',
      );
      expect(comment.single.kind, HtmlFoldingRangeKind.comment);
      final List<HtmlFoldingRange> region = service.foldingRanges(
        '<!-- #region A -->\n<div>x</div>\n<!-- #endregion -->\n',
      );
      expect(region.single.kind, HtmlFoldingRangeKind.region);
      expect(
        (region.single.startLine, region.single.endLine),
        (1, 3),
      );
    });

    test('region markers are detected on the comment content token', () {
      // Upstream hard-codes `^\s*#(region\b)|(endregion\b)` on the comment text
      // (the scanner strips `<!--`/`-->`), independent of the language
      // configuration markers.
      expect(
        service.foldingRanges(
          '<!-- #region not closed -->\n<div>x</div>\n',
        ),
        isEmpty,
      );
    });

    test('void elements do not fold but end tags still resolve', () {
      final List<HtmlFoldingRange> ranges = service.foldingRanges(
        '<div>\n  <br>\n  <img src="a">\n</div>\n',
      );
      expect(ranges.single, const HtmlFoldingRange(startLine: 1, endLine: 3));
    });

    test('rangeLimit keeps outer levels first', () {
      const String text = '<a>\n<b>\n<c>\n<d>\nx\n</d>\n</c>\n</b>\n</a>\n';
      final List<HtmlFoldingRange> limited = service.foldingRanges(
        text,
        rangeLimit: 2,
      );
      expect(limited, <HtmlFoldingRange>[
        const HtmlFoldingRange(startLine: 1, endLine: 8),
        const HtmlFoldingRange(startLine: 2, endLine: 7),
      ]);
    });

    test('empty and blank documents fold nothing', () {
      expect(service.foldingRanges(''), isEmpty);
      expect(service.foldingRanges('\n\n'), isEmpty);
    });
  });
}
