// JSON/JSONC folding range tests.
//
// Expectations come from captured upstream `getFoldingRanges` output
// (`reference/upstream_json_reference.json`; upstream 0-based lines converted
// to 1-based) plus explicit assertions for the folding rules: containers need
// at least one full body line, block comments fold when multi-line, unclosed
// block comments resume at the next line, `// #region` regions, and
// `rangeLimit` pruning.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';

import 'json_test_support.dart';

void main() {
  final JsonLanguageService service = JsonLanguageService();

  group('upstream reference: folding', () {
    for (final Map<String, dynamic> f in referenceSection('folding')) {
      test(f['name'] as String, () {
        final List<Map<String, dynamic>> actual = <Map<String, dynamic>>[
          for (final JsonFoldingRange range in service.foldingRanges(
            f['text'] as String,
            rangeLimit: f['rangeLimit'] as int?,
          ))
            foldingRangeToJson(range),
        ];
        expect(actual, f['ranges']);
      });
    }
  });

  group('container folding', () {
    test('object/array fold only when they span at least 3 lines', () {
      expect(service.foldingRanges('{"a":1}'), isEmpty);
      expect(service.foldingRanges('{\n"a":1}'), isEmpty);
      expect(
        service.foldingRanges('{\n  "a": 1\n}'),
        const <JsonFoldingRange>[
          JsonFoldingRange(
            startLine: 1,
            endLine: 2,
            kind: JsonFoldingRangeKind.object,
          ),
        ],
      );
      expect(
        service.foldingRanges('[\n  1\n]'),
        const <JsonFoldingRange>[
          JsonFoldingRange(
            startLine: 1,
            endLine: 2,
            kind: JsonFoldingRangeKind.array,
          ),
        ],
      );
    });

    test('nested containers close inner-first, then outer', () {
      final List<JsonFoldingRange> ranges = service.foldingRanges(
        '{\n'
        '  "a": [\n'
        '    1,\n'
        '    2\n'
        '  ],\n'
        '  "b": {\n'
        '    "c": 1\n'
        '  }\n'
        '}',
      );
      expect(ranges, const <JsonFoldingRange>[
        JsonFoldingRange(
          startLine: 2,
          endLine: 4,
          kind: JsonFoldingRangeKind.array,
        ),
        JsonFoldingRange(
          startLine: 6,
          endLine: 7,
          kind: JsonFoldingRangeKind.object,
        ),
        JsonFoldingRange(
          startLine: 1,
          endLine: 8,
          kind: JsonFoldingRangeKind.object,
        ),
      ]);
    });

    test('folding ranges are 1-based and inclusive', () {
      final List<JsonFoldingRange> ranges = service.foldingRanges('{\n"a":1\n}');
      expect(ranges.single.startLine, 1);
      expect(ranges.single.endLine, 2);
      // Body line 2 is hidden when folded: 1..2 inclusive.
      expect(ranges.single.startLine <= 1, isTrue);
      expect(ranges.single.endLine >= 2, isTrue);
    });

    test('CRLF line endings keep the same line numbers', () {
      final List<JsonFoldingRange> ranges = service.foldingRanges(
        '{\r\n  "a": [\r\n    1\r\n  ]\r\n}',
      );
      expect(ranges, const <JsonFoldingRange>[
        JsonFoldingRange(
          startLine: 2,
          endLine: 3,
          kind: JsonFoldingRangeKind.array,
        ),
        JsonFoldingRange(
          startLine: 1,
          endLine: 4,
          kind: JsonFoldingRangeKind.object,
        ),
      ]);
    });

    test('empty and whitespace-only documents have no folding ranges', () {
      expect(service.foldingRanges(''), isEmpty);
      expect(service.foldingRanges('  \n\t'), isEmpty);
      expect(service.foldingRanges('{\n}'), isEmpty);
      expect(service.foldingRanges('[\n]'), isEmpty);
    });

    test('unbalanced/malformed brackets do not throw and keep valid folds', () {
      // Missing close bracket: the object still closes? No close brace, so no
      // container range; the scanner must simply terminate.
      expect(service.foldingRanges('{\n  "a": [\n    1'), isEmpty);
      // A mismatched close does not pop a different container kind.
      final List<JsonFoldingRange> ranges =
          service.foldingRanges('{\n  "a": [\n    1\n  }\n]');
      // The `}` does not close the array; the `]` closes the array at line 5,
      // the `{` on line 1 is never closed by a brace.
      expect(ranges, const <JsonFoldingRange>[
        JsonFoldingRange(
          startLine: 2,
          endLine: 4,
          kind: JsonFoldingRangeKind.array,
        ),
      ]);
    });
  });

  group('comments', () {
    test('multi-line block comments fold as comment; single-line do not', () {
      final List<JsonFoldingRange> multi =
          service.foldingRanges('{\n  /*\n   * c\n   */\n  "a": 1\n}');
      expect(multi, const <JsonFoldingRange>[
        JsonFoldingRange(
          startLine: 2,
          endLine: 4,
          kind: JsonFoldingRangeKind.comment,
        ),
        JsonFoldingRange(
          startLine: 1,
          endLine: 5,
          kind: JsonFoldingRangeKind.object,
        ),
      ]);

      final List<JsonFoldingRange> oneLine =
          service.foldingRanges('{\n  /* c */\n  "a": 1\n}');
      expect(oneLine, const <JsonFoldingRange>[
        JsonFoldingRange(
          startLine: 1,
          endLine: 3,
          kind: JsonFoldingRangeKind.object,
        ),
      ]);
    });

    test('line comments do not fold as comments', () {
      final List<JsonFoldingRange> ranges =
          service.foldingRanges('{\n  // one\n  // two\n  "a": 1\n}');
      expect(ranges, const <JsonFoldingRange>[
        JsonFoldingRange(
          startLine: 1,
          endLine: 4,
          kind: JsonFoldingRangeKind.object,
        ),
      ]);
    });

    test('unclosed block comment resumes scanning at the next line', () {
      final List<JsonFoldingRange> ranges = service.foldingRanges(
        '/* start\n * line\n * end */\n{"a": 1}',
      );
      expect(ranges, const <JsonFoldingRange>[
        JsonFoldingRange(
          startLine: 1,
          endLine: 3,
          kind: JsonFoldingRangeKind.comment,
        ),
      ]);

      // Unclosed at the end of the document has no next line to resume on.
      expect(service.foldingRanges('{\n  /* c'), isEmpty);
    });
  });

  group('regions', () {
    test('// #region ... // #endregion folds as region after inner objects', () {
      final List<JsonFoldingRange> ranges = service.foldingRanges(
        '// #region A\n{\n  "a": 1\n}\n// #endregion A',
      );
      expect(ranges, const <JsonFoldingRange>[
        JsonFoldingRange(
          startLine: 2,
          endLine: 3,
          kind: JsonFoldingRangeKind.object,
        ),
        JsonFoldingRange(
          startLine: 1,
          endLine: 5,
          kind: JsonFoldingRangeKind.region,
        ),
      ]);
    });

    test('start requires `// #region`; end matches the upstream unanchored endregion',
        () {
      // `// region` without `#` does not start a region (upstream regex).
      expect(
        service.foldingRanges(
          '// region B\n{\n  "a": 1\n}\n// endregion B',
        ),
        const <JsonFoldingRange>[
          JsonFoldingRange(
            startLine: 2,
            endLine: 3,
            kind: JsonFoldingRangeKind.object,
          ),
        ],
      );

      // The end branch is unanchored: any line comment containing `endregion`
      // closes the region.
      final List<JsonFoldingRange> ranges = service.foldingRanges(
        '// #region R\n{\n  "a": 1\n}\n// close endregion here',
      );
      expect(ranges.last, const JsonFoldingRange(
        startLine: 1,
        endLine: 5,
        kind: JsonFoldingRangeKind.region,
      ));
    });

    test('unterminated region is not emitted; nested region closes innermost', () {
      expect(
        service.foldingRanges('// #region open\n{\n  "a": 1\n}'),
        const <JsonFoldingRange>[
          JsonFoldingRange(
            startLine: 2,
            endLine: 3,
            kind: JsonFoldingRangeKind.object,
          ),
        ],
      );

      final List<JsonFoldingRange> nested = service.foldingRanges(
        '// #region outer\n'
        '{\n'
        '  // #region inner\n'
        '  "a": 1\n'
        '  // #endregion inner\n'
        '}\n'
        '// #endregion outer',
      );
      expect(
        nested.where((JsonFoldingRange r) => r.kind == JsonFoldingRangeKind.region),
        const <JsonFoldingRange>[
          JsonFoldingRange(
            startLine: 3,
            endLine: 5,
            kind: JsonFoldingRangeKind.region,
          ),
          JsonFoldingRange(
            startLine: 1,
            endLine: 7,
            kind: JsonFoldingRangeKind.region,
          ),
        ],
      );
    });
  });

  group('rangeLimit', () {
    test('prunes by nesting level: complete outer levels first, then partial', () {
      const String text = '{\n'
          '  "a": {\n'
          '    "b": {\n'
          '      "c": [\n'
          '        1\n'
          '      ]\n'
          '    }\n'
          '  }\n'
          '}';
      // Upstream with rangeLimit 2 keeps the two outermost object ranges
      // (levels 1 and 0) and drops the deeper array/object.
      expect(
        service.foldingRanges(text, rangeLimit: 2),
        const <JsonFoldingRange>[
          JsonFoldingRange(
            startLine: 2,
            endLine: 7,
            kind: JsonFoldingRangeKind.object,
          ),
          JsonFoldingRange(
            startLine: 1,
            endLine: 8,
            kind: JsonFoldingRangeKind.object,
          ),
        ],
      );
      // Without a limit all four ranges are present (inner close first).
      expect(service.foldingRanges(text), hasLength(4));
    });
  });
}
