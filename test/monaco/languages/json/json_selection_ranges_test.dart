// JSON selection range tests.
//
// Expectations come from captured upstream `getSelectionRanges` output
// (`reference/upstream_json_reference.json`) plus explicit assertions for
// string content/quotes, property comma extension, array items, root
// boundaries and empty/whitespace documents.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'json_test_support.dart';

void main() {
  final JsonLanguageService service = JsonLanguageService();

  group('upstream reference: selection', () {
    for (final Map<String, dynamic> f in referenceSection('selection')) {
      test(f['name'] as String, () {
        final List<Position> positions = <Position>[
          for (final dynamic p in f['positions'] as List<dynamic>)
            Position((p as List<dynamic>)[0] as int, p[1] as int),
        ];
        final List<List<List<int>>> actual = <List<List<int>>>[
          for (final JsonSelectionRange range
              in service.selectionRanges(f['text'] as String, positions))
            selectionChainToJson(range),
        ];
        expect(actual, f['chains']);
      });
    }
  });

  group('strings', () {
    test('inside a string: content without quotes, then the quoted string', () {
      final List<JsonSelectionRange> ranges = service.selectionRanges(
        '"hello"',
        const <Position>[Position(1, 4)],
      );
      expect(selectionChainToJson(ranges.single), <List<int>>[
        <int>[1, 2, 1, 7], // hello
        <int>[1, 1, 1, 8], // "hello"
      ]);
    });

    test('opening quote position has no content range; closing-quote position does',
        () {
      final List<JsonSelectionRange> atOpen = service.selectionRanges(
        '"hello"',
        const <Position>[Position(1, 1)],
      );
      expect(selectionChainToJson(atOpen.single), <List<int>>[
        <int>[1, 1, 1, 8],
      ]);

      final List<JsonSelectionRange> atClose = service.selectionRanges(
        '"hello"',
        const <Position>[Position(1, 7)],
      );
      expect(selectionChainToJson(atClose.single), <List<int>>[
        <int>[1, 2, 1, 7],
        <int>[1, 1, 1, 8],
      ]);
    });

    test('property key string: content, key string, property, ..., object', () {
      final List<JsonSelectionRange> ranges = service.selectionRanges(
        '{"a": 1, "b": 2}',
        const <Position>[Position(1, 4)],
      );
      expect(selectionChainToJson(ranges.single), <List<int>>[
        <int>[1, 3, 1, 4], // a
        <int>[1, 2, 1, 5], // "a"
        <int>[1, 2, 1, 8], // "a": 1
        <int>[1, 2, 1, 9], // "a": 1, (comma included)
        <int>[1, 2, 1, 16], // object contents
        <int>[1, 1, 1, 17], // { ... }
      ]);
    });
  });

  group('properties, arrays and comma extension', () {
    test('property value inside object extends to include the following comma',
        () {
      final List<JsonSelectionRange> ranges = service.selectionRanges(
        '{"a": 1, "b": 2}',
        const <Position>[Position(1, 7)],
      );
      expect(selectionChainToJson(ranges.single), <List<int>>[
        <int>[1, 7, 1, 8], // 1
        <int>[1, 2, 1, 8], // "a": 1
        <int>[1, 2, 1, 9], // "a": 1,
        <int>[1, 2, 1, 16], // object contents
        <int>[1, 1, 1, 17], // { ... }
      ]);
    });

    test('last property without a comma has no comma-extended range', () {
      final List<JsonSelectionRange> ranges = service.selectionRanges(
        '{"a": 1, "b": 2}',
        const <Position>[Position(1, 10)],
      );
      expect(selectionChainToJson(ranges.single), <List<int>>[
        <int>[1, 10, 1, 13], // "b"
        <int>[1, 10, 1, 16], // "b": 2
        <int>[1, 2, 1, 16], // object contents
        <int>[1, 1, 1, 17],
      ]);
    });

    test('array items extend to include the following comma', () {
      final List<JsonSelectionRange> ranges =
          service.selectionRanges('[1, 2]', const <Position>[Position(1, 2)]);
      expect(selectionChainToJson(ranges.single), <List<int>>[
        <int>[1, 2, 1, 3], // 1
        <int>[1, 2, 1, 4], // 1,
        <int>[1, 2, 1, 6], // array contents
        <int>[1, 1, 1, 7], // [1, 2]
      ]);

      final List<JsonSelectionRange> atComma =
          service.selectionRanges('[1, 2]', const <Position>[Position(1, 4)]);
      expect(selectionChainToJson(atComma.single), <List<int>>[
        <int>[1, 2, 1, 6],
        <int>[1, 1, 1, 7],
      ]);
    });

    test('property node itself contains the colon offset', () {
      final List<JsonSelectionRange> ranges = service.selectionRanges(
        '{"a": 1, "b": 2}',
        const <Position>[Position(1, 5)],
      );
      expect(selectionChainToJson(ranges.single), <List<int>>[
        <int>[1, 2, 1, 5], // "a"
        <int>[1, 2, 1, 8], // "a": 1
        <int>[1, 2, 1, 9], // "a": 1,
        <int>[1, 2, 1, 16],
        <int>[1, 1, 1, 17],
      ]);
    });
  });

  group('boundaries and empty input', () {
    test('position at root boundaries yields chain of enclosing nodes', () {
      final List<JsonSelectionRange> atStart =
          service.selectionRanges('{"a": 1}', const <Position>[Position(1, 1)]);
      expect(selectionChainToJson(atStart.single), <List<int>>[
        <int>[1, 1, 1, 9],
      ]);

      final List<JsonSelectionRange> atEnd =
          service.selectionRanges('{"a": 1}', const <Position>[Position(1, 9)]);
      expect(selectionChainToJson(atEnd.single), <List<int>>[
        <int>[1, 1, 1, 9],
      ]);
    });

    test('position in a comment still resolves to the enclosing object', () {
      final List<JsonSelectionRange> ranges = service.selectionRanges(
        '{\n  "a": 1 // c\n}',
        const <Position>[Position(2, 10)],
      );
      expect(selectionChainToJson(ranges.single), <List<int>>[
        <int>[1, 2, 3, 1], // object contents
        <int>[1, 1, 3, 2], // { ... }
      ]);
    });

    test('empty and whitespace-only documents return an empty range at the position',
        () {
      final List<JsonSelectionRange> emptyDoc =
          service.selectionRanges('', const <Position>[Position(1, 1)]);
      expect(selectionChainToJson(emptyDoc.single), <List<int>>[
        <int>[1, 1, 1, 1],
      ]);

      final List<JsonSelectionRange> whitespace = service.selectionRanges(
        '   ',
        const <Position>[Position(1, 3), Position(1, 4)],
      );
      expect(selectionChainToJson(whitespace[0]), <List<int>>[
        <int>[1, 3, 1, 3],
      ]);
      expect(selectionChainToJson(whitespace[1]), <List<int>>[
        <int>[1, 4, 1, 4],
      ]);
    });

    test('multiple positions preserve order and length; empty query returns empty',
        () {
      const String text = '{"a": [1, 2]}';
      final List<JsonSelectionRange> ranges = service.selectionRanges(
        text,
        const <Position>[Position(1, 3), Position(1, 8), Position(1, 11)],
      );
      expect(ranges, hasLength(3));
      expect(
        selectionChainToJson(ranges[0]).first,
        <int>[1, 3, 1, 4], // key "a" content
      );
      expect(
        selectionChainToJson(ranges[1]).first,
        <int>[1, 8, 1, 9], // 1
      );
      expect(
        selectionChainToJson(ranges[2]).first,
        <int>[1, 11, 1, 12], // 2
      );

      expect(service.selectionRanges(text, const <Position>[]), isEmpty);
    });
  });

  group('chain structure', () {
    test('parent links match the chain order; ranges are nested', () {
      final List<JsonSelectionRange> ranges = service.selectionRanges(
        '{"a": 1, "b": 2}',
        const <Position>[Position(1, 4)],
      );
      final JsonSelectionRange root = ranges.single;
      final List<Range> chain = root.chain;
      expect(chain.length, greaterThan(1));

      // Walk parent links manually and compare with chain.
      final List<Range> walked = <Range>[];
      JsonSelectionRange? current = root;
      while (current != null) {
        walked.add(current.range);
        current = current.parent;
      }
      expect(walked, chain);

      // Innermost first, each outer range contains the previous one.
      for (int i = 0; i < chain.length - 1; i++) {
        expect(
          Range.containsRange(chain[i + 1], chain[i]),
          isTrue,
          reason: '${chain[i]} should be inside ${chain[i + 1]}',
        );
      }
      // Every chain range contains the queried position (upstream contract).
      for (final Range range in chain) {
        expect(Range.containsPosition(range, const Position(1, 4)), isTrue);
      }
    });
  });
}
