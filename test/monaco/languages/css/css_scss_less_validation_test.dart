// SCSS / LESS validation tests (contained slice over wave128's parser).
//
// Upstream `vscode-css-languageservice@6.2.14` (the package Monaco 0.57's CSS
// worker drives) uses one `CSSValidation` implementation for all three
// services (`lib/umd/cssLanguageService.js` `doValidation` ->
// `services/cssValidation.js`):
//
//   entries = ParseErrorCollector.entries(stylesheet)
//           + LintVisitor.entries(stylesheet, document, lint, dataManager)
//   source  = document.languageId
//
// `getSCSSLanguageService` / `getLESSLanguageService` therefore differ from
// CSS only through their parsers (`parser/scssParser.js`, `parser/lessParser.js`
// + `parser/scssErrors.js`) and the language id used for `source` and by the
// lint visitor (`services/lint.js`: `isCSSDeclaration` skips value-less and
// interpolated-property declarations; SCSS/LESS directives are dedicated node
// types, never `UnknownAtRule`). The oracle for this file is captured from
// those services by `tools/capture_scss_less_validation.mjs` into
// `reference/upstream_scss_less_validation_reference.json`:
//
//   * `covered: true` cases must match upstream exactly (order, range,
//     severity, message, code, source);
//   * `covered: false` cases record known deviations with a `note`: the port
//     must still differ from upstream, so closing a gap fails the test and
//     forces the fixture to be promoted to `covered: true` (and the note
//     removed) after re-running the capture script.
//
// Dart never runs Node; every expectation below is committed test data.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css_validator.dart';

import 'css_test_support.dart';

const String _referencePath =
    'test/monaco/languages/css/reference/'
    'upstream_scss_less_validation_reference.json';

Map<String, dynamic> _loadReference() {
  final File file = File(_referencePath);
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

List<Map<String, dynamic>> _cases() {
  return (_loadReference()['cases'] as List<dynamic>)
      .cast<Map<String, dynamic>>();
}

Map<String, dynamic> _diagnosticJson(CssDiagnostic d) {
  return <String, dynamic>{
    'range': rangeList(d.range),
    'severity': d.severity.name,
    'message': d.message,
    'code': d.code,
    'source': d.source,
  };
}

List<Map<String, dynamic>> _portDiagnostics(
  String language,
  String text, {
  CssDiagnosticsOptions? options,
}) {
  final CssLanguageService service = CssLanguageService(languageId: language);
  return <Map<String, dynamic>>[
    for (final CssDiagnostic d in service.validate(text, options: options))
      _diagnosticJson(d),
  ];
}

void main() {
  final List<Map<String, dynamic>> cases = _cases();

  group('upstream SCSS/LESS validation parity', () {
    for (final Map<String, dynamic> entry in cases) {
      if (entry['covered'] != true) continue;
      final String name = entry['name'] as String;
      final String language = entry['language'] as String;
      final String text = entry['text'] as String;
      final List<Map<String, dynamic>> expected =
          (entry['diagnostics'] as List<dynamic>).cast<Map<String, dynamic>>();
      test('$language $name', () {
        final List<Map<String, dynamic>> actual = _portDiagnostics(
          language,
          text,
        );
        expectJsonEquals(actual, expected, reason: '$language $name');
      });
    }
  });

  group('documented deviations (port still differs from upstream)', () {
    for (final Map<String, dynamic> entry in cases) {
      if (entry['covered'] == true) continue;
      final String name = entry['name'] as String;
      final String language = entry['language'] as String;
      final String text = entry['text'] as String;
      final String note = entry['note'] as String? ?? '';
      final Object expected = entry['diagnostics'] as Object;
      test('$language $name', () {
        expect(
          note,
          isNotEmpty,
          reason: 'uncovered reference cases must document the deviation',
        );
        final List<Map<String, dynamic>> actual = _portDiagnostics(
          language,
          text,
        );
        expect(
          jsonEncode(actual),
          isNot(jsonEncode(expected)),
          reason:
              'The port now matches upstream for this fixture: promote it to '
              'covered:true in tools/capture_scss_less_validation.mjs, '
              'regenerate the reference and move it to the parity group.\n'
              'Recorded deviation: $note',
        );
      });
    }
  });

  group('reference bookkeeping', () {
    test('every case is classified as covered or a documented deviation', () {
      expect(cases, isNotEmpty);
      for (final Map<String, dynamic> entry in cases) {
        expect(entry['covered'], isA<bool>(), reason: '${entry['name']}');
        expect(entry['language'], anyOf('scss', 'less'));
        if (entry['covered'] == false) {
          expect(
            (entry['note'] as String? ?? '').trim(),
            isNotEmpty,
            reason: '${entry['name']} needs a deviation note',
          );
        } else {
          expect(
            entry.containsKey('note'),
            isFalse,
            reason: '${entry['name']}',
          );
        }
      }
      expect(
        cases.where((Map<String, dynamic> c) => c['covered'] == true),
        isNotEmpty,
      );
      expect(
        cases.where((Map<String, dynamic> c) => c['covered'] == false),
        isNotEmpty,
      );
    });

    test('the reference records the upstream service used', () {
      final Map<String, dynamic> meta =
          _loadReference()['meta'] as Map<String, dynamic>;
      expect(meta['cssLanguageServiceVersion'], '6.2.14');
      expect(meta['api'] as String, contains('getSCSSLanguageService'));
      expect(meta['api'] as String, contains('getLESSLanguageService'));
      expect(meta['api'] as String, contains('doValidation'));
    });
  });

  group('language source / service wiring', () {
    test('SCSS diagnostics carry source: scss', () {
      final CssLanguageService service = CssLanguageService(languageId: 'scss');
      final List<CssDiagnostic> diagnostics = service.validate(
        'a { colr: red; }',
      );
      expect(diagnostics, hasLength(1));
      expect(diagnostics.single.source, 'scss');
      expect(diagnostics.single.code, CssErrorCode.unknownProperties);
    });

    test('LESS diagnostics carry source: less', () {
      final CssLanguageService service = CssLanguageService(languageId: 'less');
      final List<CssDiagnostic> diagnostics = service.validate(
        'a { colr: red; }',
      );
      expect(diagnostics, hasLength(1));
      expect(diagnostics.single.source, 'less');
    });

    test('CSS diagnostics keep source: css', () {
      expect(
        CssLanguageService().validate('a { colr: red; }').single.source,
        'css',
      );
    });

    test(
      'validateMarkers converts SCSS/LESS diagnostics with the language id',
      () {
        final List<MarkerData> scss = CssLanguageService(languageId: 'scss')
            .validateMarkers('a { color: red;');
        expect(scss, hasLength(1));
        expect(scss.single.source, 'scss');
        expect(scss.single.code, CssErrorCode.rightCurlyExpected);
        expect(rangeList(scss.single.range), <int>[1, 16, 1, 16]);

        final List<MarkerData> less = CssLanguageService(languageId: 'less')
            .validateMarkers('a { colr: red; }');
        expect(less.single.source, 'less');
        expect(less.single.code, CssErrorCode.unknownProperties);
        expect(less.single.severity, MarkerSeverity.warning);
      },
    );

    test('CssValidator derives the source from the parse result language', () {
      final CssParseResult scss = CssLanguageService(languageId: 'scss')
          .parse('a { colr: red; }');
      final List<CssDiagnostic> derived = CssValidator.validate(scss);
      expect(derived.single.source, 'scss');

      final CssParseResult less = CssLanguageService(languageId: 'less')
          .parse('a { colr: red; }');
      expect(CssValidator.validate(less).single.source, 'less');

      // Explicit languageId (the service path) wins over the parse language.
      expect(
        CssValidator.validate(less, languageId: 'less').single.source,
        'less',
      );
    });

    test('a passed parsed result produced by parse() is validated as-is', () {
      final CssLanguageService service = CssLanguageService(languageId: 'scss');
      final CssParseResult parsed = service.parse('a { color red; }');
      final List<CssDiagnostic> diagnostics = service.validate(
        'ignored when parsed is passed',
        parsed: parsed,
      );
      expect(diagnostics.map((CssDiagnostic d) => d.code), <String>[
        CssErrorCode.colonExpected,
      ]);
      expect(diagnostics.single.source, 'scss');
    });
  });

  group('options', () {
    test('validate: false disables SCSS/LESS diagnostics', () {
      const CssDiagnosticsOptions off = CssDiagnosticsOptions(validate: false);
      expect(
        CssLanguageService(languageId: 'scss')
            .validate('a { colr: red;', options: off),
        isEmpty,
      );
      expect(
        CssLanguageService(languageId: 'less')
            .validate('a { colr: red; }', options: off),
        isEmpty,
      );
    });

    test('lint severities are configurable for SCSS', () {
      const CssDiagnosticsOptions options = CssDiagnosticsOptions(
        lint: CssLintOptions(
          unknownProperties: CssLintSeverity.error,
          unknownAtRules: CssLintSeverity.ignore,
          duplicateProperties: CssLintSeverity.ignore,
        ),
      );
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      final List<CssDiagnostic> diagnostics = scss.validate(
        '@foo { a { colr: red; } }',
        options: options,
      );
      expect(diagnostics, hasLength(1));
      expect(diagnostics.single.code, CssErrorCode.unknownProperties);
      expect(diagnostics.single.severity, MarkerSeverity.error);
      expect(diagnostics.single.source, 'scss');
    });

    test('unknownAtRules: ignore silences the SCSS/LESS unknown at-rule', () {
      const CssDiagnosticsOptions options = CssDiagnosticsOptions(
        lint: CssLintOptions(
          duplicateProperties: CssLintSeverity.ignore,
          unknownProperties: CssLintSeverity.ignore,
          unknownAtRules: CssLintSeverity.ignore,
        ),
      );
      expect(
        CssLanguageService(languageId: 'scss')
            .validate('@foo { a { color: red; } }', options: options),
        isEmpty,
      );
      expect(
        CssLanguageService(languageId: 'less')
            .validate('@foo { a { color: red; } }', options: options),
        isEmpty,
      );
    });
  });

  group('SCSS/LESS parser behaviour used by validation', () {
    test('SCSS // line comments are skipped without diagnostics', () {
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      expect(scss.validate('// comment\n@mixin m { color: red; }'), isEmpty);
      expect(scss.validate('a {\n  // comment\n  color: red;\n}'), isEmpty);
      expect(scss.validate('a { color: red; } // trailing'), isEmpty);
    });

    test('a comment-only rule body is an empty rule (upstream emptyRules)', () {
      final List<CssDiagnostic> diagnostics = CssLanguageService(
        languageId: 'scss',
      ).validate('a { // comment\n}');
      expect(diagnostics, hasLength(1));
      expect(diagnostics.single.code, CssErrorCode.emptyRules);
      expect(diagnostics.single.source, 'scss');
      expect(rangeList(diagnostics.single.range), <int>[1, 1, 1, 2]);
    });

    test('line comments inside unquoted url(...) are not comments', () {
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      expect(scss.validate('a { background: url(http://x/y.png); }'), isEmpty);
      expect(
        scss.validate('a { background: url( http://x/y.png ); }'),
        isEmpty,
      );
      expect(
        scss.validate('a { background: url("http://x/y.png"); }'),
        isEmpty,
      );
      final CssLanguageService less = CssLanguageService(languageId: 'less');
      expect(less.validate('a { background: url(http://x/y.png); }'), isEmpty);
    });

    test('SCSS/LESS variable declarations are not linted as properties', () {
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      expect(scss.validate('a { \$x: 1; }'), isEmpty);
      final CssLanguageService less = CssLanguageService(languageId: 'less');
      expect(less.validate('a { @x: 1; }'), isEmpty);
    });

    test('interpolated property names are skipped by unknownProperties', () {
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      expect(scss.validate('a { #{\$p}: red; }'), isEmpty);
      final CssLanguageService less = CssLanguageService(languageId: 'less');
      expect(less.validate('@name: foo;\na { @{name}: red; }'), isEmpty);
    });

    test(
      'SCSS directives / contextual @return and @else are known at-rules',
      () {
        final CssLanguageService scss = CssLanguageService(languageId: 'scss');
        expect(
          scss.validate(
            '@function f(\$x) { @return \$x; }\n'
            '@if \$x { a { color: red; } } @else { b { color: blue; } }\n'
            '@use "sass:math";\n@forward "src/list";',
          ),
          isEmpty,
        );
        // Top-level @return/@else/@extend are UnknownAtRule upstream.
        for (final String source in <String>[
          '@return 1;',
          '@else { a { color: red; } }',
          '@extend .b;',
        ]) {
          final List<CssDiagnostic> diagnostics = scss.validate(source);
          expect(diagnostics.map((CssDiagnostic d) => d.code), <String>[
            CssErrorCode.unknownAtRules,
          ], reason: source);
          expect(diagnostics.single.source, 'scss');
        }
      },
    );

    test(
      'LESS @plugin/@import-once are known; SCSS directives are unknown',
      () {
        final CssLanguageService less = CssLanguageService(languageId: 'less');
        expect(less.validate('@plugin "plugin";'), isEmpty);
        expect(less.validate('@import-once "base.less";'), isEmpty);
        final List<CssDiagnostic> unknownScss = less.validate('@mixin x;');
        expect(unknownScss.single.code, CssErrorCode.unknownAtRules);
        expect(unknownScss.single.source, 'less');

        final CssLanguageService scss = CssLanguageService(languageId: 'scss');
        expect(
          scss.validate('@mixin x;').single.code,
          CssErrorCode.leftCurlyExpected,
        );
      },
    );

    test('SCSS/LESS contain the same documented lexical extensions as CSS', () {
      // Lexical extensions are inherited from the CSS slice and are recorded
      // as `covered:false` fixtures in the reference.
      final List<CssDiagnostic> scss = CssLanguageService(languageId: 'scss')
          .validate('a { content: "hi; }');
      expect(scss.single.code, CssErrorCode.unclosedString);
      expect(scss.single.source, 'scss');
      final List<CssDiagnostic> less = CssLanguageService(languageId: 'less')
          .validate('a { color: red; } /* hi');
      expect(less.single.code, CssErrorCode.unclosedComment);
      expect(less.single.source, 'less');
    });
  });
}
