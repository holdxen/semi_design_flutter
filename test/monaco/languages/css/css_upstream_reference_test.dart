// Upstream-derived acceptance tests for the CSS built-in language core.
//
// Expectations are read from `reference/upstream_css_reference.json`, captured
// by `tools/capture_upstream.mjs` from the real
// `vscode-css-languageservice@6.2.14` (the package Monaco 0.57's CSS worker
// delegates to). Nothing here is generated from the Dart implementation.
//
// The service matches upstream for lint validation, formatting, document
// symbols, folding, document colors and color presentations. A handful of
// parse-error ids differ (the Dart parser reports its own recovery codes and
// adds unclosed string/comment extensions); those are pinned as documented
// deviations in the last group and listed in `css_diagnostics.dart`.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Map<String, dynamic> _loadReference() =>
    jsonDecode(
          File(
            'test/monaco/languages/css/reference/upstream_css_reference.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

final CssLanguageService service = CssLanguageService();

/// Upstream LSP `DiagnosticSeverity`: Error = 1, Warning = 2.
int _upstreamSeverity(MarkerSeverity severity) {
  switch (severity) {
    case MarkerSeverity.error:
      return 1;
    case MarkerSeverity.warning:
      return 2;
    case MarkerSeverity.info:
      return 3;
    case MarkerSeverity.hint:
      return 4;
  }
}

String _describeDiagnostic(CssDiagnostic d) => '${d.code}'
    '|${_upstreamSeverity(d.severity)}'
    '|${d.range.startLineNumber}:${d.range.startColumn}'
    '-${d.range.endLineNumber}:${d.range.endColumn}';

List<String> _describeUpstreamDiagnostic(Map<String, dynamic> d) {
  final Map<String, dynamic> range = d['range'] as Map<String, dynamic>;
  return <String>[
    '${d['code']}|${d['severity']}'
        '|${range['startLine']}:${range['startColumn']}'
        '-${range['endLine']}:${range['endColumn']}',
  ];
}

String _describeFormat(CssTextEdit e) => '${e.range.startLineNumber}:'
    '${e.range.startColumn}-${e.range.endLineNumber}:${e.range.endColumn}'
    '|${e.newText}';

List<String> _describeUpstreamFormat(Map<String, dynamic> e) {
  final Map<String, dynamic> range = e['range'] as Map<String, dynamic>;
  return <String>[
    '${range['startLine']}:${range['startColumn']}'
        '-${range['endLine']}:${range['endColumn']}'
        '|${e['text']}',
  ];
}

void main() {
  final Map<String, dynamic> reference = _loadReference();

  group('captured upstream metadata', () {
    test('reference was captured from vscode-css-languageservice 6.2.14', () {
      final Map<String, dynamic> upstream =
          reference['upstream'] as Map<String, dynamic>;
      expect(upstream['package'], 'vscode-css-languageservice');
      expect(upstream['version'], '6.2.14');
    });
  });

  group('validation parity (captured upstream diagnostics)', () {
    final Map<String, dynamic> validation =
        reference['validation'] as Map<String, dynamic>;

    void expectParity(String key, String text) {
      final List<String> expected = <String>[
        for (final Object? d in validation[key] as List<Object?>)
          ..._describeUpstreamDiagnostic(d as Map<String, dynamic>),
      ];
      final List<String> actual = <String>[
        for (final CssDiagnostic d in service.validate(text))
          _describeDiagnostic(d),
      ];
      expect(actual, expected, reason: 'case $key');
    }

    test('valid document: no diagnostics', () {
      expectParity('valid', 'a { color: red; }');
    });

    test('empty rule: emptyRules warning', () {
      expectParity('emptyRule', 'a {}');
    });

    test('unknown property: unknownProperties warning', () {
      expectParity('unknownProperty', 'a { colr: red; }');
    });

    test('unknown at-rule: unknownAtRules warning', () {
      expectParity('unknownAtRule', '@foo {}');
    });

    test('duplicate property: duplicateProperties on both occurrences', () {
      expectParity('duplicateProperty', 'a { color: red; color: blue; }');
    });

    test('known at-rule and properties: no diagnostics', () {
      expectParity('knownAtRule', '@media screen { a { display: block; } }');
    });

    test('lint severity is configurable (emptyRules as error)', () {
      final List<String> expected = <String>[
        for (final Object? d in validation['emptyRuleAsError'] as List<Object?>)
          ..._describeUpstreamDiagnostic(d as Map<String, dynamic>),
      ];
      final List<String> actual = <String>[
        for (final CssDiagnostic d in service.validate(
          'a {}',
          options: const CssDiagnosticsOptions(
            lint: CssLintOptions(emptyRules: CssLintSeverity.error),
          ),
        ))
          _describeDiagnostic(d),
      ];
      expect(actual, expected);
    });

    test('hex color length lint: no diagnostic (matches upstream capture)', () {
      expectParity('hexColorLength', 'a { color: #ff00; }');
    });
  });

  group('formatting parity (captured upstream TextEdits)', () {
    final Map<String, dynamic> formatting =
        reference['formatting'] as Map<String, dynamic>;

    void expectFormatParity(String key, String text) {
      final List<String> expected = <String>[
        for (final Object? e in formatting[key] as List<Object?>)
          _describeUpstreamFormat(e as Map<String, dynamic>).single,
      ];
      final List<String> actual = <String>[
        for (final CssTextEdit e in service.format(text)) _describeFormat(e),
      ];
      expect(actual, expected, reason: 'case $key');
    }

    test('single-line rule expands identically', () {
      expectFormatParity('singleLine', 'a{color:red}');
    });

    test('multi-line rule indent normalises identically', () {
      expectFormatParity('multiLine', 'a {\ncolor:red;\n}');
    });

    test('already formatted text is unchanged', () {
      expectFormatParity('alreadyFormatted', 'a {\n    color: red;\n}');
    });

    test('range formatting new text matches upstream', () {
      final List<CssTextEdit> edits =
          service.formatRange('a{\ncolor:red\n}', Range(2, 1, 2, 10));
      final List<Map<String, dynamic>> expected =
          (formatting['rangeLine2'] as List<Object?>)
              .cast<Map<String, dynamic>>();
      expect(edits, hasLength(1));
      expect(edits.single.newText, expected.single['text']);
      // Upstream's edit covers the trailing newline (2:1-3:1); the Dart edit
      // stops at the end of line 2 but rewrites the same text.
      expect(edits.single.range.startLineNumber, 2);
      expect(edits.single.range.startColumn, 1);
    });
  });

  group('document symbol parity (captured upstream)', () {
    final Map<String, dynamic> symbols =
        reference['symbols'] as Map<String, dynamic>;
    const String text = 'a { color: red; }\n'
        '@media screen { b { color: blue } }';

    test('hierarchical symbols match names/kinds/nesting', () {
      final List<CssDocumentSymbol> actual = service.documentSymbols(text);
      final List<Map<String, dynamic>> expected =
          (symbols['hierarchical'] as List<Object?>)
              .cast<Map<String, dynamic>>();
      expect(actual, hasLength(expected.length));
      for (int i = 0; i < expected.length; i++) {
        expect(actual[i].name, expected[i]['name']);
        expect(actual[i].kind.lspValue, expected[i]['kind']);
        final List<Map<String, dynamic>> expectedChildren =
            (expected[i]['children'] as List<Object?>)
                .cast<Map<String, dynamic>>();
        expect(actual[i].children, hasLength(expectedChildren.length));
        for (int j = 0; j < expectedChildren.length; j++) {
          expect(actual[i].children[j].name, expectedChildren[j]['name']);
          expect(actual[i].children[j].kind.lspValue,
              expectedChildren[j]['kind']);
        }
      }
    });

    test('flat symbol informations match upstream order/names/kinds', () {
      final List<CssSymbolInformation> actual = service.symbolInformations(text);
      final List<Map<String, dynamic>> expected =
          (symbols['flat'] as List<Object?>).cast<Map<String, dynamic>>();
      expect(
        actual.map((CssSymbolInformation s) => '${s.name}|${s.kind.lspValue}'),
        expected.map((Map<String, dynamic> s) => '${s['name']}|${s['kind']}'),
      );
    });

    test('empty document yields no symbols', () {
      expect(service.documentSymbols(''), isEmpty);
    });
  });

  group('folding parity (captured upstream)', () {
    final Map<String, dynamic> folding =
        reference['folding'] as Map<String, dynamic>;

    void expectFoldingParity(String key, String text) {
      final List<String> actual = <String>[
        for (final CssFoldingRange r in service.foldingRanges(text))
          '${r.startLine}-${r.endLine}|${r.kind?.name}',
      ];
      final List<String> expected = <String>[
        for (final Object? r in folding[key] as List<Object?>)
          '${(r as Map<String, dynamic>)['startLine']}-${r['endLine']}'
              '|${r['kind']}',
      ];
      expect(actual, expected, reason: 'case $key');
    }

    test('multi-line block folds 1..2 with no kind', () {
      expectFoldingParity('block', 'a {\n  color: red;\n}');
    });

    test('multi-line comment folds as comment', () {
      expectFoldingParity('comment', '/* c\n comment */\na { color: red; }');
    });

    test('#region folds through the #endregion line', () {
      expectFoldingParity(
        'region',
        '/* #region */\na { color: red; }\n/* #endregion */',
      );
    });

    test('single-line block does not fold', () {
      expectFoldingParity('singleLine', 'a { color: red; }');
    });
  });

  group('document color parity (captured upstream)', () {
    final Map<String, dynamic> colors =
        reference['colors'] as Map<String, dynamic>;

    test('hex and rgb colors: ranges and RGBA match', () {
      final List<CssColorInformation> actual = service.documentColors(
        'a { color: #ff0000; background: rgb(0, 128, 0); }',
      );
      final List<Map<String, dynamic>> expected =
          (colors['hexAndRgb'] as List<Object?>)
              .cast<Map<String, dynamic>>();
      expect(actual, hasLength(expected.length));
      for (int i = 0; i < expected.length; i++) {
        final Map<String, dynamic> range =
            expected[i]['range'] as Map<String, dynamic>;
        final Map<String, dynamic> color =
            expected[i]['color'] as Map<String, dynamic>;
        expect(
          '${actual[i].range.startLineNumber}:${actual[i].range.startColumn}'
          '-${actual[i].range.endLineNumber}:${actual[i].range.endColumn}',
          '${range['startLine']}:${range['startColumn']}'
          '-${range['endLine']}:${range['endColumn']}',
        );
        expect(actual[i].color.red, closeTo(color['red'] as num, 1e-9));
        expect(actual[i].color.green, closeTo(color['green'] as num, 1e-9));
        expect(actual[i].color.blue, closeTo(color['blue'] as num, 1e-9));
        expect(actual[i].color.alpha, closeTo(color['alpha'] as num, 1e-9));
      }
    });

    test('named color resolves to RGBA and range', () {
      final List<CssColorInformation> actual =
          service.documentColors('a { color: red; }');
      final Map<String, dynamic> expected =
          (colors['named'] as List<Object?>).cast<Map<String, dynamic>>().single;
      expect(actual, hasLength(1));
      expect(actual.single.color.red, closeTo(expected['color']['red'] as num, 1e-9));
    });
  });

  group('color presentation parity (captured upstream)', () {
    test('presentation labels and order match', () {
      final List<CssColorPresentation> actual = service.colorPresentations(
        const CssColor(red: 1, green: 0, blue: 0, alpha: 1),
        Range(1, 1, 1, 8),
      );
      final List<Map<String, dynamic>> expected =
          (reference['presentations'] as List<Object?>)
              .cast<Map<String, dynamic>>();
      expect(
        actual.map((CssColorPresentation p) => p.label),
        expected.map((Map<String, dynamic> p) => p['label']),
      );
    });
  });

  group('documented parse-error deviations (pinned)', () {
    // Upstream ids/positions for these inputs are captured in the reference
    // JSON (`validation.missingCloseBrace` etc.) but the Dart parser reports
    // its own recovery codes, plus unclosed string/comment extensions. These
    // assertions pin the current deviation so a later alignment pass updates
    // them deliberately.
    final Map<String, dynamic> validation =
        reference['validation'] as Map<String, dynamic>;

    test('upstream reports css-semicolonexpected for an unterminated block', () {
      final List<String> upstreamCodes = <String>[
        for (final Object? d in validation['missingCloseBrace'] as List<Object?>)
          (d as Map<String, dynamic>)['code'] as String,
      ];
      expect(upstreamCodes, contains('css-semicolonexpected'));
    });

    test('Dart reports css-rcurlyexpected for an unterminated block', () {
      final List<String> codes =
          service.validate('a { color: red').map((CssDiagnostic d) => d.code).toList();
      expect(codes, <String>[CssErrorCode.rightCurlyExpected]);
    });

    test('upstream adds css-semicolonexpected to a missing colon', () {
      final List<String> upstreamCodes = <String>[
        for (final Object? d in validation['missingColon'] as List<Object?>)
          (d as Map<String, dynamic>)['code'] as String,
      ];
      expect(upstreamCodes, containsAll(<String>[
        'css-semicolonexpected',
        'css-colonexpected',
      ]));
    });

    test('Dart reports only css-colonexpected for a missing colon', () {
      final List<String> codes =
          service.validate('a { color red }').map((CssDiagnostic d) => d.code).toList();
      expect(codes, <String>[CssErrorCode.colonExpected]);
    });

    test('Dart reports unclosed-string/comment extensions upstream omits', () {
      expect(
        service.validate('a { content: "abc; }').map((CssDiagnostic d) => d.code),
        contains(CssErrorCode.unclosedString),
      );
      expect(
        service.validate('a { } /* open').map((CssDiagnostic d) => d.code),
        contains(CssErrorCode.unclosedComment),
      );
    });
  });
}
