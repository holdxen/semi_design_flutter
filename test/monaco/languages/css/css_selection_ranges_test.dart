// CSS selection-range tests (upstream parity for supported constructs).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'css_test_support.dart';

void main() {
  final CssLanguageService service = CssLanguageService();

  group('upstream selection parity', () {
    for (final Map<String, dynamic> entry in referenceSection('selection')) {
      final String name = entry['name'] as String;
      final String text = entry['text'] as String;
      final List<List<int>> positions = (entry['positions'] as List<dynamic>)
          .map((dynamic p) => (p as List<dynamic>).cast<int>())
          .toList();
      final List<List<List<int>>> expected =
          (entry['chains'] as List<dynamic>).map((dynamic chain) {
            return (chain as List<dynamic>)
                .map((dynamic range) => (range as List<dynamic>).cast<int>())
                .toList();
          }).toList();
      test(name, () {
        final List<Position> query = <Position>[
          for (final List<int> p in positions) Position(p[0], p[1]),
        ];
        final List<CssSelectionRange> actual = service.selectionRanges(
          text,
          query,
        );
        expectJsonEquals(
          actual.map(selectionChainToJson).toList(),
          expected,
          reason: 'selection/$name',
        );
      });
    }
  });

  group('selection details', () {
    test('positions outside any node collapse to the queried position', () {
      const String text = '/* comment */\na { color: red; }\n\n';
      final List<CssSelectionRange> ranges = service.selectionRanges(
        text,
        const <Position>[Position(1, 5), Position(4, 1)],
      );
      expect(ranges, hasLength(2));
      expect(rangeList(ranges[0].range), <int>[1, 5, 1, 5]);
      expect(ranges[0].parent, isNull);
      expect(rangeList(ranges[1].range), <int>[4, 1, 4, 1]);
      expect(ranges[1].parent, isNull);
    });

    test('empty document yields one collapsed range per position', () {
      final List<CssSelectionRange> ranges = service.selectionRanges(
        '',
        const <Position>[Position(1, 1), Position(3, 4)],
      );
      expect(ranges, hasLength(2));
      expect(rangeList(ranges[0].range), <int>[1, 1, 1, 1]);
      expect(rangeList(ranges[1].range), <int>[3, 4, 3, 4]);
    });

    test('declarations body expands from inner block to full rule', () {
      const String text = 'a {\n  color: red;\n}\n';
      final CssSelectionRange chain = service
          .selectionRanges(text, const <Position>[Position(2, 5)])
          .single;
      final List<List<int>> ranges = chain.chain
          .map(rangeList)
          .toList();
      expect(ranges, <List<int>>[
        <int>[2, 3, 2, 8], // `color`
        <int>[2, 3, 2, 13], // `color: red`
        <int>[1, 4, 3, 1], // inside `{ }`
        <int>[1, 3, 3, 2], // `{ ... }`
        <int>[1, 1, 3, 2], // full rule
      ]);
    });
  });
}
