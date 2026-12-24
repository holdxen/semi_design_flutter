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
//     Wave136 closed the last 13 recorded deviations (missing `@include`
//     names, unclosed function parentheses, declarations in `@function`
//     bodies, SCSS nested properties, `@use`/`@forward` preludes and the
//     SCSS/LESS unclosed string/comment lexical extensions). Wave137 closed
//     the non-term value-continuation residual and added 165 fixtures covering
//     the upstream value-term grammar. Wave138 closed malformed interpolation
//     cascades (SCSS property names; LESS property/selector names), statements
//     starting at `!`, `!default`/`!global` in parameter defaults, `@include`
//     argument priority and comma-selector `css-selectorexpected` recovery,
//     adding 75 fixtures. Wave139 closed the remaining 10 broad-probe
//     residuals and the adjacent non-oracle parser gaps (LESS detached
//     rulesets/lookups/guards, mixin-declaration `!default` fallback,
//     unknown-at-rule delimiter scans, SCSS control-flow prelude recovery
//     including `@else`/`@for`/`@each`/`@while`, unary `not`, LESS backtick
//     escapes, `@content(...)` argument markers), adding 126 fixtures and 11
//     unit tests; the reference is 614/614 `covered: true`; the deviations
//     group and note validation stay in place for future captures.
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
      // `covered:false` fixtures are optional: wave136 closed the last 13
      // recorded deviations so this capture has none. A new deviation is
      // recorded with `covered:false` and a `note` (validated above; the
      // deviations group asserts the port still differs from upstream).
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

    test('SCSS/LESS unclosed string/comment follow upstream scanner tolerance', () {
      // Upstream's SCSS/LESS scanners silently return a BadString token ending
      // at the newline/EOF and skip an unclosed block comment. The port's
      // `css-unclosedstring` / `css-unclosedcomment` lexical extensions stay
      // CSS-slice-only (see `css_validation_test.dart`); SCSS/LESS report the
      // declarations-loop `css-semicolonexpected` at EOF instead, and an
      // unclosed trailing comment produces no diagnostics.
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      final List<CssDiagnostic> unclosedString = scss.validate(
        'a { content: "hi; }',
      );
      expect(unclosedString.single.code, CssErrorCode.semiColonExpected);
      expect(unclosedString.single.source, 'scss');
      expect(rangeList(unclosedString.single.range), <int>[1, 20, 1, 20]);

      final CssLanguageService less = CssLanguageService(languageId: 'less');
      final List<CssDiagnostic> lessString = less.validate(
        'a { content: "hi; }',
      );
      expect(lessString.single.code, CssErrorCode.semiColonExpected);
      expect(lessString.single.source, 'less');
      expect(rangeList(lessString.single.range), <int>[1, 20, 1, 20]);
      expect(less.validate('a { color: red; } /* hi'), isEmpty);
      expect(scss.validate('a { color: red; } /* hi'), isEmpty);

      // The CSS slice keeps its lexical extensions.
      final CssLanguageService css = CssLanguageService();
      expect(
        css.validate('a { content: "hi; }').map((CssDiagnostic d) => d.code),
        contains(CssErrorCode.unclosedString),
      );
      expect(
        css.validate('a { color: red; } /* hi').map((CssDiagnostic d) => d.code),
        contains(CssErrorCode.unclosedComment),
      );
    });
  });

  group('wave134 LESS interpolation / missing-semicolon recovery', () {
    List<Map<String, dynamic>> diagnosticsJson(String text) {
      return _portDiagnostics('less', text);
    }

    test(r'`@x: foo; a { width: foo-@{x} }` reports rule then semicolon', () {
      final List<Map<String, dynamic>> actual =
          diagnosticsJson('@x: foo; a { width: foo-@{x} }');
      expect(
        actual.map((Map<String, dynamic> d) => d['code']).toList(),
        <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.semiColonExpected,
        ],
      );
      expectJsonEquals(
        actual.map((Map<String, dynamic> d) => d['range']).toList(),
        <Object>[
          <int>[1, 30, 1, 31],
          <int>[1, 25, 1, 26],
        ],
      );
      // The same recovery with a real `;` after the interpolation still
      // reports the missing declaration semicolon at `@`.
      expect(
        diagnosticsJson('@x: foo; a { width: foo-@{x}; }')
            .map((Map<String, dynamic> d) => d['code'])
            .toList(),
        <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.semiColonExpected,
        ],
      );
    });

    test(r'`${x}` declaration value reports rule then property value expected', () {
      final List<Map<String, dynamic>> actual = diagnosticsJson(
        '@x: foo; a { width: \${x} }',
      );
      expect(
        actual.map((Map<String, dynamic> d) => d['code']).toList(),
        <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.propertyValueExpected,
        ],
      );
      expectJsonEquals(
        actual.map((Map<String, dynamic> d) => d['range']).toList(),
        <Object>[
          <int>[1, 26, 1, 27],
          <int>[1, 21, 1, 22],
        ],
      );
      expect(
        diagnosticsJson('@x: foo; a { width: foo-\${x} }')
            .map((Map<String, dynamic> d) => d['code'])
            .toList(),
        <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.semiColonExpected,
        ],
      );
    });

    test(r'missing variable value resyncs to EOF: `@x: ${foo};`', () {
      final List<Map<String, dynamic>> bare = diagnosticsJson(
        '@x: \${foo}; a { color: red; }',
      );
      expect(
        bare.map((Map<String, dynamic> d) => d['code']).toList(),
        <String>[CssErrorCode.variableValueExpected],
      );
      expectJsonEquals(bare.single['range'], <int>[1, 5, 1, 6]);
    });

    test(r'`@x: foo-${bar};` reports semicolon then `{` expected', () {
      final List<Map<String, dynamic>> actual =
          diagnosticsJson('@x: foo-\${bar};');
      expect(
        actual.map((Map<String, dynamic> d) => d['code']).toList(),
        <String>[
          CssErrorCode.semiColonExpected,
          CssErrorCode.leftCurlyExpected,
        ],
      );
      expectJsonEquals(
        actual.map((Map<String, dynamic> d) => d['range']).toList(),
        <Object>[
          <int>[1, 9, 1, 10],
          <int>[1, 15, 1, 16],
        ],
      );
    });

    test(r'nested bare `${bar}`: EOF semicolon marker precedes varvalue', () {
      final List<Map<String, dynamic>> actual =
          diagnosticsJson('a { @y: \${bar}; }');
      expect(
        actual.map((Map<String, dynamic> d) => d['code']).toList(),
        <String>[
          CssErrorCode.semiColonExpected,
          CssErrorCode.variableValueExpected,
        ],
      );
      expectJsonEquals(
        actual.map((Map<String, dynamic> d) => d['range']).toList(),
        <Object>[
          <int>[1, 18, 1, 18],
          <int>[1, 9, 1, 10],
        ],
      );
    });
  });

  group('wave135 generic in-block missing-semicolon recovery', () {
    test('SCSS in-block cascade matches upstream recovery and AST shape', () {
      const String text = 'a { color: red\n  background: blue; }';
      final CssLanguageService service = CssLanguageService(
        languageId: 'scss',
      );
      final List<Map<String, dynamic>> actual = _portDiagnostics(
        'scss',
        text,
      );
      // Upstream pre-order collection: the Stylesheet's stray `}` marker is
      // listed before the Declarations node's missing-semicolon marker at
      // the `:` of `background`.
      expectJsonEquals(actual, <Object>[
        <String, Object>{
          'range': <int>[2, 21, 2, 22],
          'severity': 'error',
          'message': 'at-rule or selector expected',
          'code': 'css-ruleorselectorexpected',
          'source': 'scss',
        },
        <String, Object>{
          'range': <int>[2, 13, 2, 14],
          'severity': 'error',
          'message': 'semi-colon expected',
          'code': 'css-semicolonexpected',
          'source': 'scss',
        },
      ]);

      final CssParseResult parsed = service.parse(text);
      expect(parsed.parseErrors.map((CssParseError e) => e.code), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.semiColonExpected,
      ]);
      expect(parsed.parseErrors[0].start, 35); // `}`
      expect(parsed.parseErrors[1].start, 27); // `:`
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      final CssDeclarations declarations = rule.declarations!;
      // `red background` is one value expression; the resync consumes
      // `: blue;`, so the rule ends after the `;` and never closes its block.
      expect(text.substring(11, 27), 'red\n  background');
      expect(declarations.declarations, hasLength(1));
      final CssDeclaration declaration = declarations.declarations.single;
      expect(declaration.name, 'color');
      expect(declaration.value!.start, 11);
      expect(declaration.value!.end, 27);
      expect(declaration.semicolonOffset, isNull);
      expect(declarations.end, 34);
      expect(declarations.closed, isFalse);
      expect(rule.end, 34);
    });

    test('LESS in-block cascade matches upstream recovery and AST shape', () {
      const String text = 'a { color: red\n  background: blue; }';
      expectJsonEquals(_portDiagnostics('less', text), <Object>[
        <String, Object>{
          'range': <int>[2, 21, 2, 22],
          'severity': 'error',
          'message': 'at-rule or selector expected',
          'code': 'css-ruleorselectorexpected',
          'source': 'less',
        },
        <String, Object>{
          'range': <int>[2, 13, 2, 14],
          'severity': 'error',
          'message': 'semi-colon expected',
          'code': 'css-semicolonexpected',
          'source': 'less',
        },
      ]);
      final CssParseResult parsed = CssLanguageService(
        languageId: 'less',
      ).parse(text);
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      expect(rule.declarations!.declarations, hasLength(1));
      expect(rule.declarations!.declarations.single.name, 'color');
      expect(rule.declarations!.declarations.single.value!.end, 27);
      expect(rule.declarations!.end, 34);
    });

    test('missing semicolon before `}` consumes the `}` as the resync stop', () {
      const String text = 'a { color: red\n  background: blue }';
      for (final String language in <String>['scss', 'less']) {
        final List<Map<String, dynamic>> actual = _portDiagnostics(
          language,
          text,
        );
        // Only the missing semicolon at `:`: the resync consumes the block's
        // closing `}`, so there is no trailing Stylesheet error.
        expect(actual, hasLength(1), reason: language);
        expect(actual.single['code'], CssErrorCode.semiColonExpected);
        expectJsonEquals(actual.single['range'], <int>[2, 13, 2, 14]);

        final CssParseResult parsed = CssLanguageService(
          languageId: language,
        ).parse(text);
        final CssRuleSet rule =
            parsed.stylesheet.children.single as CssRuleSet;
        final CssDeclarations declarations = rule.declarations!;
        // The node text ends with the consumed `}`, so completion treats the
        // block as closed like upstream `declarations.endsWith('}')`.
        expect(declarations.end, 35, reason: language);
        expect(declarations.closed, isTrue, reason: language);
        expect(rule.end, 35, reason: language);
        expect(declarations.declarations, hasLength(1), reason: language);
        expect(declarations.declarations.single.value!.end, 27,
            reason: language);
      }
    });

    test('missing semicolon at EOF reports only css-semicolonexpected', () {
      const String text = 'a { color: red';
      for (final String language in <String>['scss', 'less']) {
        final List<Map<String, dynamic>> actual = _portDiagnostics(
          language,
          text,
        );
        expect(actual.map((Map<String, dynamic> d) => d['code']), <String>[
          CssErrorCode.semiColonExpected,
        ], reason: language);
        expectJsonEquals(actual.single['range'], <int>[1, 15, 1, 15]);
        final CssParseResult parsed = CssLanguageService(
          languageId: language,
        ).parse(text);
        expect(
          parsed.parseErrors.map((CssParseError e) => e.code),
          <String>[CssErrorCode.semiColonExpected],
          reason: language,
        );
        expect(parsed.parseErrors.single.start, 14);
        expect(parsed.parseErrors.single.end, 14);
        final CssRuleSet rule =
            parsed.stylesheet.children.single as CssRuleSet;
        // No `css-rcurlyexpected`: upstream returns from the declarations
        // loop through the missing-semicolon resync before the block-close
        // check.
        expect(rule.declarations!.end, 14, reason: language);
        expect(rule.declarations!.declarations, hasLength(1),
            reason: language);
      }
    });

    test('variable declarations use the same missing-semicolon resync', () {
      const String scss = 'a { \$x: 1\n  color: red; }';
      const String less = 'a { @y: 1\n  color: red; }';
      for (final List<String> entry in <List<String>>[
        <String>['scss', scss],
        <String>['less', less],
      ]) {
        final String language = entry[0];
        final List<Map<String, dynamic>> actual = _portDiagnostics(
          language,
          entry[1],
        );
        expect(
          actual.map((Map<String, dynamic> d) => d['code']),
          <String>[
            CssErrorCode.ruleOrSelectorExpected,
            CssErrorCode.semiColonExpected,
          ],
          reason: language,
        );
        expectJsonEquals(
          actual.map((Map<String, dynamic> d) => d['range']).toList(),
          <Object>[
            <int>[2, 15, 2, 16],
            <int>[2, 8, 2, 9],
          ],
        );
        final CssParseResult parsed = CssLanguageService(
          languageId: language,
        ).parse(entry[1]);
        final CssRuleSet rule =
            parsed.stylesheet.children.single as CssRuleSet;
        final CssDeclarations declarations = rule.declarations!;
        expect(declarations.children, hasLength(1), reason: language);
        expect(declarations.children.single, isA<CssVariableDeclaration>());
        // `1 color` is the value; `:` is a terminator for the value parser
        // and becomes the missing-semicolon marker token.
        expect(declarations.children.single.end, 17, reason: language);
        expect(declarations.end, 23, reason: language); // after `red;`
        expect(declarations.closed, isFalse, reason: language);
      }
    });

    test('SCSS @include without `;` reports at the next token and resyncs', () {
      const String text = 'a { @include m\n  color: red; }';
      final List<Map<String, dynamic>> actual = _portDiagnostics('scss', text);
      expect(
        actual.map((Map<String, dynamic> d) => d['code']).toList(),
        <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.semiColonExpected,
        ],
      );
      expectJsonEquals(
        actual.map((Map<String, dynamic> d) => d['range']).toList(),
        <Object>[
          <int>[2, 15, 2, 16],
          <int>[2, 3, 2, 8],
        ],
      );
      final CssParseResult parsed = CssLanguageService(
        languageId: 'scss',
      ).parse(text);
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      // Upstream `MixinReference` without a content block needs a semicolon.
      expect(rule.declarations!.children.single, isA<CssMixinReference>());
      expect(rule.declarations!.end, 28);
      expect(rule.declarations!.closed, isFalse);
    });

    test('LESS top-level recovery keeps `@c` inside the ruleset, no lint', () {
      const String text = '@c: red\na { color: @c; }';
      final CssLanguageService service = CssLanguageService(
        languageId: 'less',
      );
      final List<CssDiagnostic> diagnostics = service.validate(text);
      expect(
        diagnostics.map((CssDiagnostic d) => d.code),
        <String>[
          CssErrorCode.semiColonExpected,
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.leftCurlyExpected,
        ],
      );
      expect(
        diagnostics.any((CssDiagnostic d) => d.code == CssErrorCode.unknownAtRules),
        isFalse,
      );
      expectJsonEquals(
        diagnostics.map((CssDiagnostic d) => rangeList(d.range)).toList(),
        <Object>[
          <int>[2, 3, 2, 4],
          <int>[2, 16, 2, 17],
          <int>[2, 10, 2, 11],
        ],
      );
      final CssParseResult parsed = service.parse(text);
      expect(parsed.parseErrors.map((CssParseError e) => e.code), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expect(parsed.parseErrors.map((CssParseError e) => e.start), <int>[
        10,
        23,
        17,
      ]);
      // No UnknownAtRule node is produced: the recovery ruleset starting at
      // `color` consumes `: @c;` through its `css-lcurlyexpected` resync.
      expect(parsed.stylesheet.children.whereType<CssAtRule>(), isEmpty);
      expect(parsed.stylesheet.children, hasLength(2));
      final CssRuleSet rule = parsed.stylesheet.children.last as CssRuleSet;
      expect(rule.start, 12);
      expect(rule.end, 22);
      expect(rule.declarations, isNull);
      expect(text.substring(rule.start, rule.end), 'color: @c;');
    });
  });

  group('wave135 malformed / unclosed SCSS interpolation recovery', () {
    test(r'`#{$}` reports expression expected then the stray `}` rule error', () {
      const String text = 'a { color: #{\$}; }';
      final CssLanguageService service = CssLanguageService(languageId: 'scss');
      final List<CssDiagnostic> diagnostics = service.validate(text);
      expect(
        diagnostics.map((CssDiagnostic d) => d.code).toList(),
        <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.expressionExpected,
        ],
      );
      expectJsonEquals(
        diagnostics.map((CssDiagnostic d) => rangeList(d.range)).toList(),
        <Object>[
          <int>[1, 18, 1, 19],
          <int>[1, 14, 1, 15],
        ],
      );

      final CssParseResult parsed = service.parse(text);
      // The interpolation's `css-expressionexpected` is on `$` (offset 13);
      // the declarations-loop missing-semicolon marker on the same token is
      // deduplicated, and the resync consumes the interpolation's `}` so the
      // Stylesheet reports the leftover outer `}`.
      expect(parsed.parseErrors.map((CssParseError e) => e.code), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.expressionExpected,
      ]);
      expect(parsed.parseErrors.map((CssParseError e) => e.start), <int>[
        17,
        13,
      ]);
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      final CssDeclarations declarations = rule.declarations!;
      final CssDeclaration declaration = declarations.declarations.single;
      // The value/identifier/interpolation keep the two-character `#{` span.
      expect(text.substring(declaration.value!.start, declaration.value!.end),
          '#{');
      expect(declaration.value!.start, 11);
      expect(declaration.value!.end, 13);
      expect(declarations.end, 15); // resync consumed the interpolation `}`
      expect(declarations.closed, isTrue);
      expect(rule.end, 15);
      expect(
        parsed.parseErrors.map((CssParseError e) => e.code),
        isNot(contains(CssErrorCode.semiColonExpected)),
      );
    });

    test(r'`#{$c; }` reports `css-rcurlyexpected` at the `;` only', () {
      const String text = 'a { color: #{\$c; }';
      final CssLanguageService service = CssLanguageService(languageId: 'scss');
      final List<CssDiagnostic> diagnostics = service.validate(text);
      expect(diagnostics.map((CssDiagnostic d) => d.code), <String>[
        CssErrorCode.rightCurlyExpected,
      ]);
      expectJsonEquals(rangeList(diagnostics.single.range), <int>[
        1,
        16,
        1,
        17,
      ]);

      final CssParseResult parsed = service.parse(text);
      expect(parsed.parseErrors.map((CssParseError e) => e.code), <String>[
        CssErrorCode.rightCurlyExpected,
      ]);
      expect(parsed.parseErrors.single.start, 15);
      expect(parsed.parseErrors.single.end, 16);
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      final CssDeclarations declarations = rule.declarations!;
      final CssDeclaration declaration = declarations.declarations.single;
      expect(declaration.value!.start, 11);
      expect(declaration.value!.end, 15); // ends at `$c`, before `;`
      // The declaration then accepts the real `;` and the block's `}` closes
      // normally: no extra cascade.
      expect(declarations.end, 18);
      expect(declarations.closed, isTrue);
      expect(rule.end, 18);
    });

    test('empty `#{}` and closed interpolations stay valid', () {
      final CssLanguageService service = CssLanguageService(languageId: 'scss');
      expect(service.validate('a { color: #{}; }'), isEmpty);
      expect(service.validate('a { color: #{\$c } }'), isEmpty);
      expect(service.validate('a { color: #{ }; }'), isEmpty);
    });

    test('closed interpolation with an unclosed rule reports semicolon at EOF', () {
      const String text = 'a { color: #{\$c }';
      final CssLanguageService service = CssLanguageService(languageId: 'scss');
      final List<CssDiagnostic> diagnostics = service.validate(text);
      // The interpolation is closed; the declaration then needs a semicolon
      // at EOF, so the declarations-loop resync returns before the block's
      // `css-rcurlyexpected` check (upstream behaves the same).
      expect(diagnostics.map((CssDiagnostic d) => d.code), <String>[
        CssErrorCode.semiColonExpected,
      ]);
      expectJsonEquals(rangeList(diagnostics.single.range), <int>[
        1,
        18,
        1,
        18,
      ]);
      final CssParseResult parsed = service.parse(text);
      expect(parsed.parseErrors.single.start, 17);
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      expect(rule.declarations!.end, 17);
      expect(rule.declarations!.closed, isFalse);
    });
  });

  group('wave135 SCSS invalid hex color values', () {
    test('`#12` fails as a property value and the resync consumes `#12;`', () {
      const String text = 'a { color: #12; }';
      final CssLanguageService service = CssLanguageService(languageId: 'scss');
      final List<CssDiagnostic> diagnostics = service.validate(text);
      expect(
        diagnostics.map((CssDiagnostic d) => d.code).toList(),
        <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.propertyValueExpected,
        ],
      );
      expectJsonEquals(
        diagnostics.map((CssDiagnostic d) => rangeList(d.range)).toList(),
        <Object>[
          <int>[1, 17, 1, 18],
          <int>[1, 12, 1, 15],
        ],
      );

      final CssParseResult parsed = service.parse(text);
      // The property-value marker and the declarations-loop missing-semicolon
      // marker share the hash token, so the semicolon marker is deduplicated
      // (upstream `lastErrorToken`); the resync then consumes `#12;`.
      expect(parsed.parseErrors.map((CssParseError e) => e.code), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.propertyValueExpected,
      ]);
      expect(parsed.parseErrors.map((CssParseError e) => e.start), <int>[
        16,
        11,
      ]);
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      final CssDeclarations declarations = rule.declarations!;
      final CssDeclaration declaration = declarations.declarations.single;
      expect(declaration.value, isNull);
      expect(declaration.end, 10); // colon end
      expect(declarations.end, 15); // after `#12;`
      expect(declarations.closed, isFalse);
      expect(rule.end, 15);
    });

    test('invalid hex after a valid value reports semicolon at the hash', () {
      const String text = 'a { color: #fff #12; }';
      final CssLanguageService service = CssLanguageService(languageId: 'scss');
      final List<CssDiagnostic> diagnostics = service.validate(text);
      expect(
        diagnostics.map((CssDiagnostic d) => d.code).toList(),
        <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.semiColonExpected,
        ],
      );
      expectJsonEquals(
        diagnostics.map((CssDiagnostic d) => rangeList(d.range)).toList(),
        <Object>[
          <int>[1, 22, 1, 23],
          <int>[1, 17, 1, 20],
        ],
      );
      final CssParseResult parsed = service.parse(text);
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      final CssDeclaration declaration =
          rule.declarations!.declarations.single;
      expect(declaration.value!.start, 11);
      expect(declaration.value!.end, 15); // `#fff`
      expect(rule.declarations!.end, 20); // after `;`
      expect(rule.declarations!.closed, isFalse);
    });

    test('missing `;`/`}` after invalid hex consumes the resync stop', () {
      final CssLanguageService service = CssLanguageService(languageId: 'scss');
      final List<CssDiagnostic> beforeClose = service.validate(
        'a { color: #12 }',
      );
      expect(beforeClose.map((CssDiagnostic d) => d.code), <String>[
        CssErrorCode.propertyValueExpected,
      ]);
      expectJsonEquals(rangeList(beforeClose.single.range), <int>[
        1,
        12,
        1,
        15,
      ]);
      final CssParseResult parsed = service.parse('a { color: #12 }');
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      // The resync stops at and consumes the block's `}`, so the declarations
      // node text ends with `}` and no extra rule error is reported.
      expect(rule.declarations!.end, 16);
      expect(rule.declarations!.closed, isTrue);
      expect(rule.end, 16);

      final List<CssDiagnostic> atEof = service.validate('a { color: #12');
      expect(atEof.map((CssDiagnostic d) => d.code), <String>[
        CssErrorCode.propertyValueExpected,
      ]);
      expectJsonEquals(rangeList(atEof.single.range), <int>[1, 12, 1, 15]);
      final CssParseResult eofParsed = service.parse('a { color: #12');
      final CssRuleSet eofRule =
          eofParsed.stylesheet.children.single as CssRuleSet;
      expect(eofRule.declarations!.end, 14);
      expect(eofRule.declarations!.closed, isFalse);
    });

    test('LESS keeps tolerating invalid hash values (mixin reference term)', () {
      final CssLanguageService less = CssLanguageService(languageId: 'less');
      expect(less.validate('a { color: #12; }'), isEmpty);
      expect(less.validate('a { color: #ff; }'), isEmpty);
      expect(less.validate('a { color: #ggg; }'), isEmpty);
      expect(less.validate('a { color: #fff #12; }'), isEmpty);
      // Valid hex values and `url(#12)` stay valid in SCSS too.
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      expect(scss.validate('a { color: #abc; }'), isEmpty);
      expect(scss.validate('a { color: #12345678; }'), isEmpty);
      expect(scss.validate('a { background: url(#12); }'), isEmpty);
    });
  });

  group('wave136 SCSS/LESS validation recovery', () {
    List<String> codes(String language, String text) {
      return _portDiagnostics(language, text)
          .map((Map<String, dynamic> d) => d['code'] as String)
          .toList();
    }

    List<Object> ranges(String language, String text) {
      return _portDiagnostics(language, text)
          .map((Map<String, dynamic> d) => d['range'] as Object)
          .toList();
    }

    test('missing @include name reports the block marker before identifier', () {
      // Upstream `finish(node, IdentifierExpected, [CurlyR])`: resync consumes
      // `;` then the block's `}`; the parent `Declarations` node then reports
      // `css-semicolonexpected` at EOF. Pre-order collection puts the block
      // marker first even though the child marker was produced during parsing.
      expect(codes('scss', 'a { @include ; }'), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.identifierExpected,
      ]);
      expectJsonEquals(ranges('scss', 'a { @include ; }'), <Object>[
        <int>[1, 17, 1, 17],
        <int>[1, 14, 1, 15],
      ]);
      final CssParseResult parsed =
          CssLanguageService(languageId: 'scss').parse('a { @include ; }');
      expect(parsed.parseErrors.map((CssParseError e) => e.code).toList(), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.identifierExpected,
      ]);
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      final CssDeclarations declarations = rule.declarations!;
      expect(declarations.closed, isFalse);
      expect(declarations.children.single, isA<CssMixinReference>());
      final CssMixinReference reference =
          declarations.children.single as CssMixinReference;
      expect(reference.name, '');
      expect(reference.identifier, isNull);
      expect(reference.start, 4);
      expect(reference.end, 16); // resync consumed `;` and the block's `}`
      // Completion-facing shape (`a { @include  }` cursor inside the
      // MixinReference) still resolves the cursor to the reference node.
      expect(parsed.stylesheet.findChildAtOffset(13), isNotNull);
    });

    test('top-level missing @include name keeps only the identifier marker', () {
      expect(codes('scss', '@include ;'), <String>[
        CssErrorCode.identifierExpected,
      ]);
      expectJsonEquals(ranges('scss', '@include ;'), <Object>[
        <int>[1, 10, 1, 11],
      ]);
      final CssParseResult parsed =
          CssLanguageService(languageId: 'scss').parse('@include ;');
      expect(parsed.stylesheet.children.single, isA<CssMixinReference>());
      expect(parsed.parseErrors.single.code, CssErrorCode.identifierExpected);
    });

    test('missing @include name pre-empts the block marker for follow-up tokens', () {
      // After resync consumes the block's `}`, the next token `color` makes the
      // block emit `css-semicolonexpected` and resync to `;`.
      expect(codes('scss', 'a { @include ; color: red; }'), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.identifierExpected,
      ]);
      expectJsonEquals(
        ranges('scss', 'a { @include ; color: red; }'),
        <Object>[
          <int>[1, 29, 1, 29],
          <int>[1, 14, 1, 15],
        ],
      );
      // With a following rule the root recovery error is listed first
      // (Stylesheet marker), then the block marker, then the child marker.
      expect(
        codes('scss', 'a { @include ; }\nb { color: red; }'),
        <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.semiColonExpected,
          CssErrorCode.identifierExpected,
        ],
      );
      expectJsonEquals(
        ranges('scss', 'a { @include ; }\nb { color: red; }'),
        <Object>[
          <int>[2, 17, 2, 18],
          <int>[2, 1, 2, 2],
          <int>[1, 14, 1, 15],
        ],
      );
      // Missing name at EOF / before `}` reports only the identifier marker
      // at the token and a semicolon marker at EOF.
      expect(codes('scss', 'a { @include'), <String>[
        CssErrorCode.identifierExpected,
      ]);
      expectJsonEquals(ranges('scss', 'a { @include'), <Object>[
        <int>[1, 13, 1, 13],
      ]);
      expect(codes('scss', 'a { @include }'), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.identifierExpected,
      ]);
      expectJsonEquals(ranges('scss', 'a { @include }'), <Object>[
        <int>[1, 15, 1, 15],
        <int>[1, 14, 1, 15],
      ]);
    });

    test('module accessor missing identifier reports at the semicolon', () {
      expect(codes('scss', 'a { @include m.; }'), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.identifierExpected,
      ]);
      expectJsonEquals(ranges('scss', 'a { @include m.; }'), <Object>[
        <int>[1, 19, 1, 19],
        <int>[1, 16, 1, 17],
      ]);
      expect(codes('scss', 'a { @include m.; color: red; }'), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.identifierExpected,
      ]);
      expectJsonEquals(
        ranges('scss', 'a { @include m.; color: red; }'),
        <Object>[
          <int>[1, 31, 1, 31],
          <int>[1, 16, 1, 17],
        ],
      );
      // Whitespace after the dot skips the module-accessor branch upstream:
      // no error, reference finishes at the dot.
      expect(codes('scss', 'a { @include m. }'), isEmpty);
      final CssMixinReference reference = (CssLanguageService(languageId: 'scss')
              .parse('a { @include m. }')
              .stylesheet
              .children
              .single as CssRuleSet)
          .declarations!
          .children
          .single as CssMixinReference;
      expect(reference.name, 'm');
      expect(reference.identifier, isNotNull);
    });

    test('SCSS unclosed function parenthesis reports at the current token', () {
      expect(codes('scss', 'a { color: rgb(1, 2; }'), <String>[
        CssErrorCode.rightParenthesisExpected,
      ]);
      expectJsonEquals(ranges('scss', 'a { color: rgb(1, 2; }'), <Object>[
        <int>[1, 20, 1, 21],
      ]);
      expectJsonEquals(ranges('scss', 'a { color: rgb(1, 2 }'), <Object>[
        <int>[1, 21, 1, 22],
      ]);
      expectJsonEquals(ranges('scss', 'a { color: rgb(1, 2'), <Object>[
        <int>[1, 20, 1, 20],
      ]);
      // A nested unclosed parenthesised expression and the enclosing function
      // report the same token: `lastErrorToken` deduplicates to one marker.
      expectJsonEquals(ranges('scss', 'a { color: calc(1 + (2; }'), <Object>[
        <int>[1, 23, 1, 24],
      ]);
      // After a comma an argument that cannot start reports
      // `css-expressionexpected` (the `RightParenthesisExpected` on the same
      // token is deduplicated).
      expect(codes('scss', 'a { color: rgb(1, ; }'), <String>[
        CssErrorCode.expressionExpected,
      ]);
      expectJsonEquals(ranges('scss', 'a { color: rgb(1, ; }'), <Object>[
        <int>[1, 19, 1, 20],
      ]);
    });

    test('LESS unclosed function parenthesis separates expression/recovery', () {
      // LESS accepts `;` between `_parseMixinArgument`s: after the separator a
      // token that cannot start an argument reports `css-expressionexpected`
      // at that token (here the block's `}`), not a missing `)`.
      expect(codes('less', 'a { color: rgb(1, 2; }'), <String>[
        CssErrorCode.expressionExpected,
      ]);
      expectJsonEquals(ranges('less', 'a { color: rgb(1, 2; }'), <Object>[
        <int>[1, 22, 1, 23],
      ]);
      // A plain missing `)` still reports `css-rparentexpected`.
      expect(codes('less', 'a { color: rgb(1, 2 }'), <String>[
        CssErrorCode.rightParenthesisExpected,
      ]);
      expectJsonEquals(ranges('less', 'a { color: rgb(1, 2 }'), <Object>[
        <int>[1, 21, 1, 22],
      ]);
      expect(codes('less', 'a { color: rgb(1, 2'), <String>[
        CssErrorCode.rightParenthesisExpected,
      ]);
      expectJsonEquals(ranges('less', 'a { color: rgb(1, 2'), <Object>[
        <int>[1, 20, 1, 20],
      ]);
      expect(
        CssLanguageService(languageId: 'less')
            .validate('a { color: rgb(1, 2; 3) }'),
        isEmpty,
      );
    });

    test('@function body rejects plain declarations with rule error first', () {
      const String text = '@function f() { color: red; }';
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      final List<CssDiagnostic> diagnostics = scss.validate(text);
      expect(diagnostics.map((CssDiagnostic d) => d.code).toList(), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.rightCurlyExpected,
      ]);
      expectJsonEquals(
        diagnostics.map((CssDiagnostic d) => rangeList(d.range)).toList(),
        <Object>[
          <int>[1, 29, 1, 30],
          <int>[1, 17, 1, 22],
        ],
      );
      final CssParseResult parsed = scss.parse(text);
      final CssFunctionDeclaration function =
          parsed.stylesheet.children.single as CssFunctionDeclaration;
      expect(function.name, 'f');
      final CssDeclarations body = function.declarations!;
      // The plain declaration is not a function-body statement: the body ends
      // at the `;` resync stop (resyncStop consumed it), the closing `}` is
      // left to the Stylesheet's `css-ruleorselectorexpected` recovery.
      expect(body.children, isEmpty);
      expect(body.end, 27); // after `;`
      expect(body.closed, isFalse);
      expect(parsed.stylesheet.children, hasLength(1));

      // Without the `;` the resync consumes the closing `}` as its stop and
      // the Stylesheet has nothing left: only the body marker remains.
      expect(codes('scss', '@function f() { color: red }'), <String>[
        CssErrorCode.rightCurlyExpected,
      ]);
      expectJsonEquals(
        ranges('scss', '@function f() { color: red }'),
        <Object>[
          <int>[1, 17, 1, 22],
        ],
      );
      expect(
        codes('scss', '@function f() { color: red; }\nb { color: blue; }'),
        <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.rightCurlyExpected,
        ],
      );
      expect(
        codes('scss', '@function f() { @mixin x; }'),
        <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.rightCurlyExpected,
        ],
      );
    });

    test('@function body accepts variables, @return and @warn; missing ; recovers', () {
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      expect(scss.validate('@function f() { \$x: 1 }'), isEmpty);
      expect(scss.validate('@function f() { @return 1; }'), isEmpty);
      expect(scss.validate('@function f() { @warn 1; @return 2; }'), isEmpty);
      // `\$x: 1 color` parses as one variable value ending at `:`; the block
      // reports the missing semicolon there, resyncs through `;`, and the
      // Stylesheet reports the leftover `}`.
      expect(codes('scss', '@function f() { \$x: 1 color: red; }'), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.semiColonExpected,
      ]);
      expectJsonEquals(
        ranges('scss', '@function f() { \$x: 1 color: red; }'),
        <Object>[
          <int>[1, 35, 1, 36],
          <int>[1, 28, 1, 29],
        ],
      );
      // A variable declaration without `:` is a normal variable error inside
      // the function body (the `;` is left for the declarations loop).
      // `lastErrorToken` deduplicates the follow-up semicolon marker on the
      // same token; the resync consumes `;` and the leftover `}` is a
      // Stylesheet rule error.
      expect(codes('scss', '@function f() { \$x 1; }'), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.colonExpected,
      ]);
      expectJsonEquals(
        ranges('scss', '@function f() { \$x 1; }'),
        <Object>[
          <int>[1, 23, 1, 24],
          <int>[1, 20, 1, 21],
        ],
      );
      expect(codes('scss', '@function f() { \$x 1 }'), <String>[
        CssErrorCode.colonExpected,
      ]);
      expectJsonEquals(
        ranges('scss', '@function f() { \$x 1 }'),
        <Object>[
          <int>[1, 20, 1, 21],
        ],
      );
    });

    test('SCSS nested properties parse as nested declarations and skip lint', () {
      const String text = 'a { font: { family: serif; } }';
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      expect(scss.validate(text), isEmpty);
      final CssParseResult parsed = scss.parse(text);
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      expect(rule.declarations!.children, hasLength(1));
      final CssDeclaration font =
          rule.declarations!.declarations.single;
      expect(font.name, 'font');
      expect(font.value, isNull);
      expect(font.nestedProperties, isNotNull);
      expect(font.children, contains(font.nestedProperties));
      final CssDeclarations nested = font.nestedProperties!;
      expect(nested.closed, isTrue);
      expect(nested.start, 10);
      expect(nested.end, 28);
      final CssDeclaration family = nested.declarations.single;
      expect(family.name, 'family');
      expect(family.value!.start, 20);
      expect(family.value!.end, 25);
      // Nested declarations sit under the parent Declaration, not the rule's
      // property table; upstream's lint visitor likewise does not check them
      // as `unknownProperties` (full name would be `fontfamily`).
      expect(
        rule.declarations!.children
            .whereType<CssDeclaration>()
            .map((CssDeclaration d) => d.name)
            .toList(),
        <String>['font'],
      );
      expect(scss.validate('a { font: { weight: bold; family: serif; } }'), isEmpty);
      expect(scss.validate('a { font: { family: { x: y; } } }'), isEmpty);
      expect(scss.validate('a { font: { } }'), isEmpty);
      expect(scss.validate('a { font: { family: serif } }'), isEmpty);
    });

    test('SCSS nested properties invalid child reports at the variable token', () {
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      expect(codes('scss', 'a { color: { \$c }; }'), <String>[
        CssErrorCode.rightCurlyExpected,
      ]);
      // Upstream's SCSS scanner emits `\$c` as one VariableName token.
      expectJsonEquals(ranges('scss', 'a { color: { \$c }; }'), <Object>[
        <int>[1, 14, 1, 16],
      ]);
      expect(codes('scss', 'a { color: { \$c } }'), <String>[
        CssErrorCode.rightCurlyExpected,
      ]);
      expectJsonEquals(ranges('scss', 'a { color: { \$c } }'), <Object>[
        <int>[1, 14, 1, 16],
      ]);
      final CssParseResult parsed = scss.parse('a { color: { \$c }; }');
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      final CssDeclaration color = rule.declarations!.declarations.single;
      expect(color.name, 'color');
      expect(color.value, isNull);
      final CssDeclarations nested = color.nestedProperties!;
      // `\$c` starts no declaration; the nested block's resync consumes `}`.
      expect(nested.declarations, isEmpty);
      expect(nested.closed, isTrue);
      expect(nested.end, 17);
      // The parent declaration then accepts the `;` and the outer block closes.
      expect(color.end, 17);
      expect(color.semicolonOffset, 17);
      expect(rule.declarations!.closed, isTrue);
      expect(rule.end, 20);
    });

    test('@use bad keyword / missing module identifier', () {
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      expect(codes('scss', '@use "x" foo;'), <String>[
        CssErrorCode.unknownKeyword,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('scss', '@use "x" foo;'), <Object>[
        <int>[1, 10, 1, 13],
        <int>[1, 13, 1, 14],
      ]);
      // The Use finishes at the module string; `foo` becomes a recovery
      // ruleset whose missing `{` resync consumes `;`.
      final CssParseResult parsed = scss.parse('@use "x" foo;');
      expect(parsed.stylesheet.children, hasLength(2));
      final CssAtRule use = parsed.stylesheet.children.first as CssAtRule;
      expect(use.lowerName, 'use');
      expect(use.end, 8);
      final CssRuleSet recovery = parsed.stylesheet.children[1] as CssRuleSet;
      expect(recovery.selectorList!.start, 9);
      expect(recovery.end, 13);
      expect(codes('scss', '@use "x" foo bar;'), <String>[
        CssErrorCode.unknownKeyword,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('scss', '@use "x" foo bar;'), <Object>[
        <int>[1, 10, 1, 13],
        <int>[1, 17, 1, 18],
      ]);
      expect(codes('scss', '@use "x" as;'), <String>[
        CssErrorCode.identifierOrWildcardExpected,
      ]);
      expectJsonEquals(ranges('scss', '@use "x" as;'), <Object>[
        <int>[1, 12, 1, 13],
      ]);
      // Missing string literal: the stylesheet then recovers on `x` as a
      // ruleset (`css-lcurlyexpected` at `;`).
      expect(codes('scss', '@use x;'), <String>[
        CssErrorCode.stringLiteralExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('scss', '@use x;'), <Object>[
        <int>[1, 6, 1, 7],
        <int>[1, 7, 1, 8],
      ]);
    });

    test('@use with (...) validates module configuration values', () {
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      expect(codes('scss', '@use "x" with (\$x: );'), <String>[
        CssErrorCode.variableValueExpected,
      ]);
      expectJsonEquals(ranges('scss', '@use "x" with (\$x: );'), <Object>[
        <int>[1, 20, 1, 21],
      ]);
      expect(codes('scss', '@use "x" with (\$x: 1, \$y: );'), <String>[
        CssErrorCode.variableValueExpected,
      ]);
      expectJsonEquals(
        ranges('scss', '@use "x" with (\$x: 1, \$y: );'),
        <Object>[
          <int>[1, 27, 1, 28],
        ],
      );
      // The error recovery consumes `)` and `;`, so a following rule parses
      // normally and no stray-`}` cascade is reported.
      expect(codes('scss', '@use "x" with (\$x: ); a { color: red; }'), <String>[
        CssErrorCode.variableValueExpected,
      ]);
      expect(codes('scss', '@use "x" as m with (\$x: );'), <String>[
        CssErrorCode.variableValueExpected,
      ]);
      expectJsonEquals(
        ranges('scss', '@use "x" as m with (\$x: );'),
        <Object>[
          <int>[1, 25, 1, 26],
        ],
      );
      // An empty configuration list reports the missing variable name.
      expect(codes('scss', '@use "x" with ( );'), <String>[
        CssErrorCode.variableNameExpected,
      ]);
      expectJsonEquals(ranges('scss', '@use "x" with ( );'), <Object>[
        <int>[1, 17, 1, 18],
      ]);
      // Valid module statements stay clean.
      expect(scss.validate('@use "x" with (\$x: 1);'), isEmpty);
      expect(scss.validate('@use "x" as m;'), isEmpty);
      expect(scss.validate('@use "x" as m with (\$x: 1);'), isEmpty);
      final CssAtRule use = scss.parse('@use "x" with (\$x: );').stylesheet
          .children
          .single as CssAtRule;
      expect(use.lowerName, 'use');
      expect(use.semicolonOffset, 20);
      expect(use.end, 21);
      expect(use.children.whereType<CssStringLiteral>(), hasLength(1));
    });

    test('@forward visibility and wildcard validation', () {
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      expect(codes('scss', '@forward "x" show;'), <String>[
        CssErrorCode.identifierOrVariableExpected,
      ]);
      expectJsonEquals(ranges('scss', '@forward "x" show;'), <Object>[
        <int>[1, 18, 1, 19],
      ]);
      expect(codes('scss', '@forward "x" hide;'), <String>[
        CssErrorCode.identifierOrVariableExpected,
      ]);
      expectJsonEquals(ranges('scss', '@forward "x" hide;'), <Object>[
        <int>[1, 18, 1, 19],
      ]);
      // Valid visibility lists (idents, comma list, variables) stay clean.
      expect(scss.validate('@forward "x" hide a;'), isEmpty);
      expect(scss.validate('@forward "x" show a, b;'), isEmpty);
      expect(scss.validate('@forward "x" show \$a;'), isEmpty);
      // A bad visibility followed by a rule keeps only the visibility error.
      expect(codes('scss', '@forward "x" show; a { color: red; }'), <String>[
        CssErrorCode.identifierOrVariableExpected,
      ]);
      expect(codes('scss', '@forward "x" as;'), <String>[
        CssErrorCode.identifierExpected,
      ]);
      expectJsonEquals(ranges('scss', '@forward "x" as;'), <Object>[
        <int>[1, 16, 1, 17],
      ]);
      expect(scss.validate('@forward "x" as m*;'), isEmpty);
      expect(codes('scss', '@forward "x" as m *;'), <String>[
        CssErrorCode.wildcardExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('scss', '@forward "x" as m *;'), <Object>[
        <int>[1, 19, 1, 20],
        <int>[1, 20, 1, 21],
      ]);
      expect(codes('scss', '@forward "x" foo;'), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('scss', '@forward "x" foo;'), <Object>[
        <int>[1, 14, 1, 17],
        <int>[1, 17, 1, 18],
      ]);
      // `@forward ... with (...)` shares the module-configuration validation.
      expect(codes('scss', '@forward "x" with (\$x: );'), <String>[
        CssErrorCode.variableValueExpected,
      ]);
      expectJsonEquals(
        ranges('scss', '@forward "x" with (\$x: );'),
        <Object>[
          <int>[1, 24, 1, 25],
        ],
      );
    });
  });

  group('wave137 non-term value continuation and term grammar', () {
    List<String> codes(String language, String text) {
      return _portDiagnostics(language, text)
          .map((Map<String, dynamic> d) => d['code'] as String)
          .toList();
    }

    List<Object> ranges(String language, String text) {
      return _portDiagnostics(language, text)
          .map((Map<String, dynamic> d) => d['range'] as Object)
          .toList();
    }

    test('next-line nested selectors end the value at the selector token', () {
      const String dotted = 'a { color: red\n  .b { color: blue; } }';
      for (final String language in <String>['scss', 'less']) {
        expect(codes(language, dotted), <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.semiColonExpected,
        ]);
        expectJsonEquals(ranges(language, dotted), <Object>[
          <int>[2, 21, 2, 22],
          <int>[2, 3, 2, 4],
        ]);
        // The expression stops at `.b`; the value is `red`, not `red . b`.
        final CssParseResult parsed =
            CssLanguageService(languageId: language).parse(dotted);
        final CssRuleSet rule =
            parsed.stylesheet.children.single as CssRuleSet;
        final CssDeclaration declaration =
            rule.declarations!.children.single as CssDeclaration;
        expect(
          parsed.text.substring(declaration.value!.start, declaration.value!.end),
          'red',
        );
      }
      // `&` is an SCSS nesting-selector value term, so the value is `red &`
      // and the missing-semicolon marker lands on `:`; LESS has no `&` term
      // and stops at `&` itself.
      expectJsonEquals(
        ranges('scss', 'a { color: red\n  &:hover { color: blue; } }'),
        <Object>[
          <int>[2, 26, 2, 27],
          <int>[2, 4, 2, 5],
        ],
      );
      expectJsonEquals(
        ranges('less', 'a { color: red\n  &:hover { color: blue; } }'),
        <Object>[
          <int>[2, 26, 2, 27],
          <int>[2, 3, 2, 4],
        ],
      );
      // A tight `color:red` is a valid pseudo-class selector: the line is a
      // nested ruleset, not a declaration, and has no diagnostics.
      for (final String language in <String>['scss', 'less']) {
        expect(
          CssLanguageService(languageId: language)
              .validate('a { color:red\n .b { color: blue; } }'),
          isEmpty,
        );
      }
    });

    test('SCSS &-b is a nesting-selector term forming nested properties', () {
      const String text = 'a { color: red\n  &-b { color: blue; } }';
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      expect(scss.validate(text), isEmpty);
      final CssParseResult parsed = scss.parse(text);
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      final CssDeclaration declaration =
          rule.declarations!.children.single as CssDeclaration;
      expect(
        parsed.text.substring(declaration.value!.start, declaration.value!.end),
        'red\n  &-b',
      );
      // Upstream SCSS `_parseDeclaration`: after the expression, `{` attaches
      // `_parseNestedProperties()`; a declaration with nested properties needs
      // no trailing semicolon.
      expect(declaration.nestedProperties, isNotNull);
      expect(
        declaration.nestedProperties!.children.single,
        isA<CssDeclaration>(),
      );
      // LESS: no nesting-selector value term -> missing semicolon at `&`.
      expect(codes('less', text), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.semiColonExpected,
      ]);
      expectJsonEquals(ranges('less', text), <Object>[
        <int>[2, 22, 2, 23],
        <int>[2, 3, 2, 4],
      ]);
    });

    test('SCSS next-line at-keywords end the expression at the at-keyword', () {
      const List<String> atRules = <String>[
        '@extend .b;',
        '@extend .b !optional;',
        '@warn 1;',
        '@debug 1;',
        '@import "x";',
        '@include m;',
        r'@include m(1px, $x: 2);',
        '@return 1;',
        '@media screen { color: blue; }',
        r'@if $x { color: blue; }',
        r'@for $i from 1 to 2 { color: blue; }',
        r'@each $x in a, b { color: blue; }',
        r'@while $x { color: blue; }',
        '@mixin m { color: blue; }',
        '@function f() { @return 1; }',
        '@supports (display: grid) { color: blue; }',
        '@keyframes k { from { color: blue; } }',
        '@font-face { font-family: x; }',
        '@content;',
        '@error 1;',
        '@use "x";',
        '@forward "x";',
        '@at-root .b { color: blue; }',
        '@plugin "x";',
      ];
      for (final String atRule in atRules) {
        final String text = 'a { color: red\n  $atRule }';
        expect(
          codes('scss', text),
          <String>[
            CssErrorCode.ruleOrSelectorExpected,
            CssErrorCode.semiColonExpected,
          ],
          reason: atRule,
        );
        final List<int> atRange =
            (ranges('scss', text).last as List<dynamic>).cast<int>();
        final String name = atRule.split(RegExp(r'[ ;({]')).first;
        expect(
          atRange,
          <int>[2, 3, 2, 3 + name.length],
          reason: atRule,
        );
      }
      final CssParseResult parsed = CssLanguageService(languageId: 'scss')
          .parse('a { color: red\n  @warn 1; }');
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      final CssDeclaration declaration =
          rule.declarations!.children.single as CssDeclaration;
      expect(
        parsed.text.substring(declaration.value!.start, declaration.value!.end),
        'red',
      );
      // LESS parses `@name` as a `_parseVariable` value term: these are valid
      // values (no missing-semicolon marker).
      final CssLanguageService less = CssLanguageService(languageId: 'less');
      for (final String atRule in <String>[
        '@warn 1;',
        '@debug 1;',
        '@include m;',
        '@return 1;',
        '@extend .b;',
        '@import "x";',
        '@plugin "x";',
      ]) {
        expect(
          less.validate('a { color: red\n  $atRule }'),
          isEmpty,
          reason: atRule,
        );
      }
      // `@media (...)` is a variable + parenthesised value: `min-width:`
      // fails with `css-rparentexpected` at `:`, then the block resync leaves
      // the stray `}` to the Stylesheet.
      const String media =
          'a { color: red\n  @media (min-width: 1px) { color: blue; } }';
      expect(codes('less', media), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.rightParenthesisExpected,
      ]);
      expectJsonEquals(ranges('less', media), <Object>[
        <int>[2, 42, 2, 43],
        <int>[2, 20, 2, 21],
      ]);
    });

    test('LESS @plugin prelude validation and unknown-at-rule lint', () {
      final CssLanguageService less = CssLanguageService(languageId: 'less');
      expect(less.validate('@plugin "x";'), isEmpty);
      expect(codes('less', '@plugin "x" foo;'), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('less', '@plugin "x" foo;'), <Object>[
        <int>[1, 13, 1, 16],
        <int>[1, 16, 1, 17],
      ]);
      expect(codes('less', '@plugin;'), <String>[
        CssErrorCode.stringLiteralExpected,
      ]);
      expectJsonEquals(ranges('less', '@plugin;'), <Object>[
        <int>[1, 8, 1, 9],
      ]);
      expect(codes('less', '@plugin "x"'), <String>[
        CssErrorCode.semiColonExpected,
      ]);
      expectJsonEquals(ranges('less', '@plugin "x"'), <Object>[
        <int>[1, 12, 1, 12],
      ]);
      // Inside a style rule body `@plugin` falls through to the unknown
      // at-rule handler in both languages.
      for (final String language in <String>['scss', 'less']) {
        expect(codes(language, 'a { @plugin "x"; }'), <String>['unknownAtRules']);
        expectJsonEquals(ranges(language, 'a { @plugin "x"; }'), <Object>[
          <int>[1, 5, 1, 12],
        ]);
      }
    });

    test('missing value does not consume the token and leaves the stop to the loop', () {
      for (final String language in <String>['scss', 'less']) {
        // `a { color: .b; }`: upstream SCSS `_parseDeclaration` reports
        // `css-propertyvalueexpected` at `.` without consuming it; the block
        // resync consumes `.b;`, returns early and leaves the closing `}` to
        // the Stylesheet (`css-ruleorselectorexpected`, listed first).
        if (language == 'scss') {
          expect(codes(language, 'a { color: .b; }'), <String>[
            CssErrorCode.ruleOrSelectorExpected,
            CssErrorCode.propertyValueExpected,
          ]);
        } else {
          expect(codes(language, 'a { color: &; }'), <String>[
            CssErrorCode.ruleOrSelectorExpected,
            CssErrorCode.propertyValueExpected,
          ]);
        }
        // Empty-value shapes: the `;` accept path keeps the next declaration
        // (no bogus `css-semicolonexpected` at `width`).
        for (final String text in <String>[
          'a { color: ; }',
          'a { color: ; width: 1px; }',
          'a { color: ; ; width: 1px; }',
          'a { color: }',
        ]) {
          expect(codes(language, text), <String>[
            CssErrorCode.propertyValueExpected,
          ], reason: text);
          expectJsonEquals(ranges(language, text), <Object>[
            <int>[1, 12, 1, 13],
          ], reason: text);
        }
        expect(codes(language, 'a { color:'), <String>[
          CssErrorCode.propertyValueExpected,
        ]);
        expectJsonEquals(ranges(language, 'a { color:'), <Object>[
          <int>[1, 11, 1, 11],
        ]);
      }
      final CssParseResult parsed = CssLanguageService(languageId: 'scss')
          .parse('a { color: ; width: 1px; }');
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      final List<CssNode> children = rule.declarations!.children;
      expect(children, hasLength(2));
      expect((children[0] as CssDeclaration).value, isNull);
      expect((children[1] as CssDeclaration).property.name, 'width');
    });

    test('!important and SCSS !default/!global follow upstream _parsePrio', () {
      for (final String language in <String>['scss', 'less']) {
        for (final String text in <String>[
          'a { color: red !important; }',
          'a { color: red ! important; }',
          'a { color: red!important; }',
          'a { color: red !important }',
          'a { color: red !important; width: 1px; }',
          'a { margin: 1px 2px !important; }',
          // `_parsePrio` consumes the `!` even when `important` is missing;
          // the declaration then ends at `foo` and the missing-semicolon
          // recovery reports there (deduplicated from the same token).
          'a { color: red !; }',
        ]) {
          expect(
            CssLanguageService(languageId: language).validate(text),
            isEmpty,
            reason: '$language $text',
          );
        }
        expect(codes(language, 'a { color: red !foo; }'), <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.semiColonExpected,
        ]);
        expectJsonEquals(ranges(language, 'a { color: red !foo; }'), <Object>[
          <int>[1, 22, 1, 23],
          <int>[1, 17, 1, 20],
        ]);
      }
      final CssParseResult parsed = CssLanguageService(languageId: 'scss')
          .parse('a { color: red !important; }');
      final CssRuleSet rule = parsed.stylesheet.children.single as CssRuleSet;
      final CssDeclaration declaration =
          rule.declarations!.children.single as CssDeclaration;
      expect(declaration.children.whereType<CssPriority>(), hasLength(1));
      expect(
        parsed.text.substring(declaration.start, declaration.end),
        'color: red !important',
      );

      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      for (final String text in <String>[
        r'$x: 1 !important;',
        r'$x: 1 !default;',
        r'$x: 1 !global;',
        r'$x: 1 !default !global;',
        r'$x: 1 !important !default;',
        r'a { $x: 1 !default; color: $x; }',
      ]) {
        expect(scss.validate(text), isEmpty, reason: text);
      }
      // Unknown SCSS flag: `css-unknownkeyword` at the token after `!`, no
      // resync; the leftover `;` becomes a Stylesheet ruleset error.
      expect(codes('scss', r'$x: 1 !foo;'), <String>[
        CssErrorCode.unknownKeyword,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('scss', r'$x: 1 !foo;'), <Object>[
        <int>[1, 8, 1, 11],
        <int>[1, 11, 1, 12],
      ]);
      // Bare `!` at EOF of the flag loop: `css-unknownkeyword` at `;`.
      expect(codes('scss', r'$x: 1 !;'), <String>[
        CssErrorCode.unknownKeyword,
      ]);
      expectJsonEquals(ranges('scss', r'$x: 1 !;'), <Object>[
        <int>[1, 8, 1, 9],
      ]);
      final CssParseResult variableParsed =
          scss.parse(r'$x: 1 !default;');
      final CssVariableDeclaration variableDeclaration =
          variableParsed.stylesheet.children.single as CssVariableDeclaration;
      expect(
        variableParsed.text.substring(variableDeclaration.start, variableDeclaration.end),
        r'$x: 1 !default',
      );
      expect(variableDeclaration.children.whereType<CssPriority>(), isEmpty);

      // LESS variable declarations: one non-try `_parsePrio()` after the
      // value; `!default` / `!global` are not LESS flags.
      final CssLanguageService less = CssLanguageService(languageId: 'less');
      expect(less.validate(r'@x: 1 !important;'), isEmpty);
      expect(less.validate(r'a { @x: 1 !important; color: red; }'), isEmpty);
      expect(codes('less', r'@x: 1 !foo;'), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('less', r'@x: 1 !foo;'), <Object>[
        <int>[1, 8, 1, 11],
        <int>[1, 11, 1, 12],
      ]);
      expect(codes('less', r'@x: 1 !default;'), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('less', r'@x: 1 !default;'), <Object>[
        <int>[1, 8, 1, 15],
        <int>[1, 15, 1, 16],
      ]);
    });

    test('operators and css-termexpected follow _parseBinaryExpr', () {
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      final CssLanguageService less = CssLanguageService(languageId: 'less');
      for (final CssLanguageService service in <CssLanguageService>[scss, less]) {
        for (final String text in <String>[
          'a { width: 10px * 2; }',
          'a { width: 10px / 2; }',
          'a { width: 10px + 2px; }',
          'a { width: 10px - 2px; }',
          'a { font-family: a, b !important; }',
        ]) {
          expect(service.validate(text), isEmpty, reason: text);
        }
        expect(codes(service.languageId, 'a { width: 10px + ; }'), <String>[
          CssErrorCode.termExpected,
        ]);
        expectJsonEquals(ranges(service.languageId, 'a { width: 10px + ; }'),
            <Object>[
          <int>[1, 19, 1, 20],
        ]);
      }
      // SCSS `_parseOperator` adds comparison/logical operators; the ported
      // value parser handles the split two-character scanner tokens.
      for (final String text in <String>[
        r'@function f() { @return $x >= 2; }',
        r'@function f() { @return $x == 2; }',
        r'@function f() { @return $x != 2; }',
        r'@function f() { @return $x * 2; }',
      ]) {
        expect(scss.validate(text), isEmpty, reason: text);
      }
      // LESS guard comparisons (`_parseGuardOperator`).
      expect(
        less.validate('.m(@x) when (@x > 1) { width: @x; }'),
        isEmpty,
      );
    });

    test('SCSS maps, parenthesised lists and group expressions', () {
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      final CssLanguageService less = CssLanguageService(languageId: 'less');
      expect(scss.validate(r'$map: (a: 1, b: 2);'), isEmpty);
      expect(scss.validate(r'$map: (a: 1, b: 2,);'), isEmpty);
      expect(scss.validate(r'$x: (1, 2, 3);'), isEmpty);
      // A missing map value: `_parseListElement` reports
      // `css-expressionexpected` at the `)` after the colon.
      expect(codes('scss', r'$map: (a: );'), <String>[
        CssErrorCode.expressionExpected,
      ]);
      expectJsonEquals(ranges('scss', r'$map: (a: );'), <Object>[
        <int>[1, 11, 1, 12],
      ]);
      for (final CssLanguageService service in <CssLanguageService>[scss, less]) {
        expect(
          service.validate('a { width: (10px + 2px); }'),
          isEmpty,
        );
        expect(codes(service.languageId, 'a { width: (1 + 2; }'), <String>[
          CssErrorCode.rightParenthesisExpected,
        ]);
        expectJsonEquals(ranges(service.languageId, 'a { width: (1 + 2; }'),
            <Object>[
          <int>[1, 18, 1, 19],
        ]);
      }
      // SCSS `_parseOperation` parses `key: value` list entries inside a
      // parenthesised value.
      expect(scss.validate('a { width: (min-width: 1px); }'), isEmpty);
      // LESS / base `_parseOperation` is a plain expression: a colon fails
      // the closing `)` and is reported at the colon.
      expectJsonEquals(
        ranges('less', 'a { color: red\n  @media (min-width: 1px) { color: blue; } }'),
        <Object>[
          <int>[2, 42, 2, 43],
          <int>[2, 20, 2, 21],
        ],
      );
    });

    test('named lines and SCSS module members follow _parseTermExpression', () {
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      final CssLanguageService less = CssLanguageService(languageId: 'less');
      for (final CssLanguageService service in <CssLanguageService>[scss, less]) {
        expect(
          service.validate('a { grid-template-columns: [a] 1fr [b]; }'),
          isEmpty,
        );
        expect(codes(service.languageId, 'a { grid-template-columns: [a; }'),
            <String>[
          CssErrorCode.rightSquareBracketExpected,
        ]);
        expectJsonEquals(
          ranges(service.languageId, 'a { grid-template-columns: [a; }'),
          <Object>[
            <int>[1, 30, 1, 31],
          ],
        );
      }
      expect(
        scss.validate('@use "sass:math"; a { width: math.div(10px, 2); }'),
        isEmpty,
      );
      expect(
        scss.validate(r'@use "sass:math"; a { width: math.$pi; }'),
        isEmpty,
      );
      // `_parseModuleMember` failure consumes `module.` and reports
      // `css-idorvarexpected` at the token after the dot.
      expect(codes('scss', 'a { width: math.; }'), <String>[
        CssErrorCode.identifierOrVariableExpected,
      ]);
      expectJsonEquals(ranges('scss', 'a { width: math.; }'), <Object>[
        <int>[1, 17, 1, 18],
      ]);
      expect(codes('scss', 'a { width: math.foo; }'), <String>[
        CssErrorCode.identifierOrVariableExpected,
      ]);
      expectJsonEquals(ranges('scss', 'a { width: math.foo; }'), <Object>[
        <int>[1, 17, 1, 20],
      ]);
      // Whitespace after the dot restores the mark: only `math` is a term and
      // the missing semicolon is reported at `.` (the completion-facing
      // `width: math. }` fallback from wave128 stays intact).
      expect(codes('scss', 'a { width: math. }'), <String>[
        CssErrorCode.semiColonExpected,
      ]);
      expectJsonEquals(ranges('scss', 'a { width: math. }'), <Object>[
        <int>[1, 16, 1, 17],
      ]);
    });

    test('LESS escaped strings and mixin-reference value terms', () {
      final CssLanguageService less = CssLanguageService(languageId: 'less');
      expect(less.validate('a { width: ~"1px"; }'), isEmpty);
      expect(codes('less', 'a { width: ~1px; }'), <String>[
        CssErrorCode.termExpected,
      ]);
      expectJsonEquals(ranges('less', 'a { width: ~1px; }'), <Object>[
        <int>[1, 13, 1, 16],
      ]);
      expect(less.validate('a { width: .mixin(1px); }'), isEmpty);
      expect(less.validate('a { width: .mixin; }'), isEmpty);
      // Namespaced mixin references accept whitespace around `>`.
      expect(
        less.validate('a { color: red\n  #ns > .mixin(); }'),
        isEmpty,
      );
      // Mixin-reference terms without arguments require a `;` / `}` / EOF
      // boundary; a next-line `{` selector ends the value at the hash/dot.
      expect(less.validate('a { color: red\n  .b; }'), isEmpty);
      expect(less.validate('a { color: red\n  #id; }'), isEmpty);
      expect(codes('less', 'a { color: red\n  #id { color: blue; } }'), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.semiColonExpected,
      ]);
      expectJsonEquals(
        ranges('less', 'a { color: red\n  #id { color: blue; } }'),
        <Object>[
          <int>[2, 22, 2, 23],
          <int>[2, 3, 2, 6],
        ],
      );
      // Invalid `#name` hashes are not hex colours but remain tolerated as
      // mixin-reference terms before `;`.
      expect(less.validate('a { color: #ff; }'), isEmpty);
      expect(less.validate('a { color: #fff #12; }'), isEmpty);
      expect(less.validate('a { color: #ggg; }'), isEmpty);
    });

    test('variable declaration values end at the same non-term tokens', () {
      // Top-level variable declaration without `;`: Stylesheet marker at the
      // next token (there is no resync).
      expect(codes('scss', r'$x: red' '\n@warn 1;'), <String>[
        CssErrorCode.semiColonExpected,
      ]);
      expectJsonEquals(ranges('scss', r'$x: red' '\n@warn 1;'), <Object>[
        <int>[2, 1, 2, 6],
      ]);
      expect(codes('less', '@x: red\n.b { color: blue; }'), <String>[
        CssErrorCode.semiColonExpected,
      ]);
      expectJsonEquals(ranges('less', '@x: red\n.b { color: blue; }'), <Object>[
        <int>[2, 1, 2, 2],
      ]);
      // In-block variable declarations use the same missing-semicolon resume
      // as property declarations.
      expect(codes('scss', r'a { $x: red' '\n  .b { color: blue; } }'), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.semiColonExpected,
      ]);
      expectJsonEquals(
        ranges('scss', r'a { $x: red' '\n  .b { color: blue; } }'),
        <Object>[
          <int>[2, 21, 2, 22],
          <int>[2, 3, 2, 4],
        ],
      );
      expect(codes('less', 'a { @x: red\n  .b { color: blue; } }'), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.semiColonExpected,
      ]);
      expectJsonEquals(
        ranges('less', 'a { @x: red\n  .b { color: blue; } }'),
        <Object>[
          <int>[2, 21, 2, 22],
          <int>[2, 3, 2, 4],
        ],
      );
      expectJsonEquals(
        ranges('scss', r'a { $x: red' '\n  &:hover { color: blue; } }'),
        <Object>[
          <int>[2, 26, 2, 27],
          <int>[2, 4, 2, 5],
        ],
      );
      expectJsonEquals(
        ranges('less', 'a { @x: red\n  &:hover { color: blue; } }'),
        <Object>[
          <int>[2, 26, 2, 27],
          <int>[2, 3, 2, 4],
        ],
      );
      expect(codes('less',
          'a { @x: red\n  @media (min-width: 1px) { color: blue; } }'),
          <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.rightParenthesisExpected,
      ]);
    });

    test('genuine nested rulesets and nested properties still parse', () {
      for (final String language in <String>['scss', 'less']) {
        final CssLanguageService service =
            CssLanguageService(languageId: language);
        expect(
          service.validate('a { color: red; .b { color: blue; } }'),
          isEmpty,
          reason: '$language .b',
        );
        expect(
          service.validate('a { color: red; &:hover { color: blue; } }'),
          isEmpty,
          reason: '$language &:hover',
        );
        expect(
          service.validate('a { color: red; > .b { color: blue; } }'),
          isEmpty,
          reason: '$language > .b',
        );
      }
      final CssParseResult nested = CssLanguageService(languageId: 'scss')
          .parse('a { font: { family: serif; } }');
      final CssRuleSet rule = nested.stylesheet.children.single as CssRuleSet;
      final CssDeclaration declaration =
          rule.declarations!.children.single as CssDeclaration;
      expect(declaration.value, isNull);
      expect(declaration.nestedProperties, isNotNull);
    });
  });

  group('wave138 malformed interpolation and bang recovery', () {
    List<String> codes(String language, String text) =>
        CssLanguageService(languageId: language)
            .validate(text)
            .map((CssDiagnostic d) => d.code)
            .toList();

    List<Object> ranges(String language, String text) => <Object>[
          for (final CssDiagnostic d in
              CssLanguageService(languageId: language).validate(text))
            rangeList(d.range),
        ];

    CssParseResult parse(String language, String text) =>
        CssLanguageService(languageId: language).parse(text);

    test('SCSS malformed property interpolation cascades in pre-order', () {
      const String text = 'a { foo-#{\$}: 1px; }';
      expect(codes('scss', text), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.semiColonExpected,
        CssErrorCode.expressionExpected,
      ]);
      expectJsonEquals(ranges('scss', text), <Object>[
        <int>[1, 20, 1, 21],
        <int>[1, 15, 1, 18],
        <int>[1, 11, 1, 12],
      ]);
      final CssRuleSet rule =
          parse('scss', text).stylesheet.children.single as CssRuleSet;
      final CssDeclarations declarations = rule.declarations!;
      // `foo-#{` stays the property (the interpolation failed at `$`); the
      // colon resync skipped `$}` and consumed the declaration colon, so the
      // declaration has no value and the missing-semicolon resync stopped at
      // `;` (not `}`).
      expect(declarations.declarations, hasLength(1));
      final CssDeclaration declaration = declarations.declarations.single;
      expect(declaration.name, 'foo-#{');
      expect(declaration.value, isNull);
      expect(declarations.closed, isFalse);
      // The pre-order listing puts the Declarations marker before the child
      // interpolation's expression marker (parseErrors already is that order).
      expect(
        parse('scss', text).parseErrors.map((CssParseError e) => e.code),
        <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.semiColonExpected,
          CssErrorCode.expressionExpected,
        ],
      );

      // Bare interpolation property and spaced variants take the same path.
      expect(codes('scss', 'a { #{\$}: red; }'), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.semiColonExpected,
        CssErrorCode.expressionExpected,
      ]);
      expect(codes('scss', 'a { foo-#{: 1px; }'), <String>[
        CssErrorCode.expressionExpected,
      ]);
      // A well-formed interpolation property is still a valid declaration.
      expect(codes('scss', 'a { foo-#{\$x}: 1px; }'), isEmpty);
    });

    test('LESS malformed property interpolation cascades in pre-order', () {
      const String text = 'a { @{}: red; }';
      expect(codes('less', text), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.semiColonExpected,
        CssErrorCode.identifierExpected,
      ]);
      expectJsonEquals(ranges('less', text), <Object>[
        <int>[1, 15, 1, 16],
        <int>[1, 10, 1, 13],
        <int>[1, 7, 1, 8],
      ]);
      final CssRuleSet rule =
          parse('less', text).stylesheet.children.single as CssRuleSet;
      final CssDeclarations declarations = rule.declarations!;
      expect(declarations.declarations, hasLength(1));
      final CssDeclaration declaration = declarations.declarations.single;
      expect(declaration.name, '@{');
      expect(declaration.value, isNull);
      expect(declarations.closed, isFalse);

      // Embedded interpolation in the property name cascades the same way.
      expect(codes('less', 'a { foo-@{}: red; }'), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.semiColonExpected,
        CssErrorCode.identifierExpected,
      ]);
      expect(codes('less', 'a { \${}: red; }'), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.semiColonExpected,
        CssErrorCode.identifierExpected,
      ]);
      // `@{}` followed immediately by the declaration colon: the identifier
      // marker lands on that colon and the colon is then accepted, so only
      // the identifier error remains.
      expect(codes('less', 'a { @{: red; }'), <String>[
        CssErrorCode.identifierExpected,
      ]);
      expectJsonEquals(ranges('less', 'a { @{: red; }'), <Object>[
        <int>[1, 7, 1, 8],
      ]);
    });

    test('LESS malformed selector interpolation: identifier marker then left curly',
        () {
      const String text = '@{} { color: red; }';
      expect(codes('less', text), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.identifierExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('less', text), <Object>[
        <int>[1, 5, 1, 6],
        <int>[1, 19, 1, 20],
        <int>[1, 3, 1, 4],
        <int>[1, 12, 1, 13],
      ]);
      // Same cascade with a prefixed ident and as a later selector.
      expect(codes('less', 'foo-@{} { color: red; }'), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.identifierExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('less', 'a, @{} { color: red; }'), <Object>[
        <int>[1, 8, 1, 9],
        <int>[1, 22, 1, 23],
        <int>[1, 6, 1, 7],
        <int>[1, 15, 1, 16],
      ]);
      // At stylesheet level `@{}: red;` is a failed selector with the same
      // identifier marker (the left-curly marker is deduplicated on `}`).
      expect(codes('less', '@{}: red;'), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.identifierExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
    });

    test('LESS interpolated property identifiers are valid declarations', () {
      const Map<String, String> cases = <String, String>{
        'a { @{x}: red; }': '@{x}',
        'a { foo-@{x}: red; }': 'foo-@{x}',
        'a { foo-@{x}-bar: red; }': 'foo-@{x}-bar',
        'a { @{x}-bar: red; }': '@{x}-bar',
        'a { \${x}: red; }': '\${x}',
        'a { foo-\${x}: red; }': 'foo-\${x}',
      };
      for (final MapEntry<String, String> entry in cases.entries) {
        expect(codes('less', entry.key), isEmpty, reason: entry.key);
        final CssRuleSet rule =
            parse('less', entry.key).stylesheet.children.single as CssRuleSet;
        final CssDeclaration declaration =
            rule.declarations!.declarations.single;
        expect(declaration.name, entry.value, reason: entry.key);
        expect(declaration.value, isNotNull, reason: entry.key);
      }
    });

    test('statements starting at ! stop the declarations loop', () {
      for (final String language in <String>['scss', 'less']) {
        const String text = 'a { color: red; !important; }';
        expect(codes(language, text), <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.rightCurlyExpected,
        ], reason: language);
        expectJsonEquals(ranges(language, text), <Object>[
          <int>[1, 29, 1, 30],
          <int>[1, 17, 1, 18],
        ], reason: language);
        final CssRuleSet rule =
            parse(language, text).stylesheet.children.single as CssRuleSet;
        final CssDeclarations declarations = rule.declarations!;
        // The `!important` token is not a second declaration; the block's
        // right-curly resync consumed the `;` after it which the Stylesheet
        // then rejects as a stray `}`.
        expect(declarations.declarations, hasLength(1), reason: language);
        expect(declarations.declarations.single.name, 'color');
        expect(declarations.closed, isFalse, reason: language);

        expect(codes(language, 'a { color: red; !foo; }'), <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.rightCurlyExpected,
        ], reason: language);
        expectJsonEquals(ranges(language, 'a { color: red; !foo; }'), <Object>[
          <int>[1, 23, 1, 24],
          <int>[1, 17, 1, 18],
        ], reason: language);

        // A `!` as the first token: rcurly at `!`, resync consumes `;`,
        // Stylesheet reports the leftover `}`; the rule is linted empty.
        expect(codes(language, 'a { !important; }'), <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.rightCurlyExpected,
          CssErrorCode.emptyRules,
        ], reason: language);
        expectJsonEquals(ranges(language, 'a { !important; }'), <Object>[
          <int>[1, 17, 1, 18],
          <int>[1, 5, 1, 6],
          <int>[1, 1, 1, 2],
        ], reason: language);
        expect(codes(language, 'a { ! }'), <String>[
          CssErrorCode.rightCurlyExpected,
          CssErrorCode.emptyRules,
        ], reason: language);
        expect(codes(language, 'a { color: red; ! }'), <String>[
          CssErrorCode.rightCurlyExpected,
        ], reason: language);
      }
    });

    test('SCSS nested-property declaration followed by ! follows the same reset', () {
      const String text = 'a { font: { family: serif; } !important; }';
      expect(codes('scss', text), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.rightCurlyExpected,
      ]);
      expectJsonEquals(ranges('scss', text), <Object>[
        <int>[1, 42, 1, 43],
        <int>[1, 30, 1, 31],
      ]);
      final CssRuleSet rule =
          parse('scss', text).stylesheet.children.single as CssRuleSet;
      final CssDeclarations declarations = rule.declarations!;
      expect(declarations.declarations, hasLength(1));
      final CssDeclaration declaration = declarations.declarations.single;
      expect(declaration.name, 'font');
      expect(declaration.nestedProperties, isNotNull);
      expect(declaration.nestedProperties!.declarations.single.name, 'family');
      expect(declarations.closed, isFalse);

      // Without the trailing `;` the resync consumes the closing `}` itself.
      const String noSemi = 'a { font: { family: serif; } !important }';
      expect(codes('scss', noSemi), <String>[
        CssErrorCode.rightCurlyExpected,
      ]);
      expectJsonEquals(ranges('scss', noSemi), <Object>[
        <int>[1, 30, 1, 31],
      ]);
      final CssRuleSet rule2 =
          parse('scss', noSemi).stylesheet.children.single as CssRuleSet;
      expect(rule2.declarations!.closed, isTrue);
      // A declaration before the nested properties does not change it.
      expect(codes('scss', 'a { color: red; font: { family: serif; } !important }'),
          <String>[CssErrorCode.rightCurlyExpected]);
      expectJsonEquals(
        ranges('scss', 'a { color: red; font: { family: serif; } !important }'),
        <Object>[
          <int>[1, 42, 1, 43],
        ],
      );
    });

    test('leading semicolons inside a block are not empty statements', () {
      for (final String language in <String>['scss', 'less']) {
        expect(codes(language, 'a { ; color: red; }'), <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.rightCurlyExpected,
          CssErrorCode.leftCurlyExpected,
          CssErrorCode.emptyRules,
        ], reason: language);
        expectJsonEquals(ranges(language, 'a { ; color: red; }'), <Object>[
          <int>[1, 19, 1, 20],
          <int>[1, 5, 1, 6],
          <int>[1, 12, 1, 13],
          <int>[1, 1, 1, 2],
        ], reason: language);
        expect(codes(language, 'a { ;; }'), <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.rightCurlyExpected,
          CssErrorCode.emptyRules,
        ], reason: language);
        final CssRuleSet rule =
            parse(language, 'a { ;; }').stylesheet.children.single as CssRuleSet;
        expect(rule.declarations!.declarations, isEmpty, reason: language);
        // Empty statements AFTER a declaration remain valid.
        expect(codes(language, 'a { color: red; ; }'), isEmpty,
            reason: language);
      }
    });

    test('SCSS parameter defaults do not accept a priority suffix', () {
      const String fn = '@function f(\$x: 1px !default) { }';
      expect(codes('scss', fn), <String>[CssErrorCode.rightParenthesisExpected]);
      expectJsonEquals(ranges('scss', fn), <Object>[
        <int>[1, 21, 1, 22],
      ]);
      final CssFunctionDeclaration declaration =
          parse('scss', fn).stylesheet.children.single as CssFunctionDeclaration;
      expect(declaration.name, 'f');
      // The parameter itself parsed (`$x: 1px` keeps its default value), but
      // the missing-`)` resync consumed the body's `}` so no body exists.
      expect(declaration.parameters, hasLength(1));
      expect(declaration.parameters.single.name, r'$x');
      expect(declaration.parameters.single.defaultValueText, '1px');
      expect(declaration.declarations, isNull);

      // The body after `!default` is never parsed (the resync consumes the
      // `}`): only the single rparent marker at `!`, at `!` in the body case.
      const String body = '@function f(\$x: 1px !default) { @return \$x; }';
      expect(codes('scss', body), <String>[
        CssErrorCode.rightParenthesisExpected,
      ]);
      expectJsonEquals(ranges('scss', body), <Object>[
        <int>[1, 21, 1, 22],
      ]);
      expect(
        (parse('scss', body).stylesheet.children.single
                as CssFunctionDeclaration)
            .declarations,
        isNull,
      );

      // Mixin parameters use the same `_parseParameterDeclaration`.
      const String mixin = '@mixin m(\$x: 1px !default) { }';
      expect(codes('scss', mixin), <String>[
        CssErrorCode.rightParenthesisExpected,
      ]);
      expectJsonEquals(ranges('scss', mixin), <Object>[
        <int>[1, 18, 1, 19],
      ]);
      final CssMixinDeclaration mixinDeclaration =
          parse('scss', mixin).stylesheet.children.single as CssMixinDeclaration;
      expect(mixinDeclaration.parameters, hasLength(1));
      expect(mixinDeclaration.declarations, isNull);
      expect(codes('scss', '@mixin m(\$x: 1px !global) { }'), <String>[
        CssErrorCode.rightParenthesisExpected,
      ]);
      // A missing closing paren is reported even without a flag.
      expect(codes('scss', '@function f(\$x: 1px { }'), <String>[
        CssErrorCode.rightParenthesisExpected,
      ]);
      expectJsonEquals(ranges('scss', '@function f(\$x: 1px { }'), <Object>[
        <int>[1, 21, 1, 22],
      ]);
      expect(codes('scss', '@function f(\$x: 1px { @return \$x; }'), <String>[
        CssErrorCode.rightParenthesisExpected,
      ]);
      // Valid parameter defaults and flag-like identifiers in default
      // expressions are unaffected: `!important` is not parsed here, it ends
      // the expression and leaves a missing `)` too.
      expect(codes('scss', '@function f(\$x: 1px) { }'), isEmpty);
      expect(codes('scss', '@function f(\$x: 1px !important) { }'), <String>[
        CssErrorCode.rightParenthesisExpected,
      ]);
      expect(codes('scss', '@mixin m { color: red; }'), isEmpty);
    });

    test('@include argument priority: !important valid, other flags report at the flag',
        () {
      // `_parseFunctionArgument` runs non-try `_parsePrio` after the value:
      // `!important` is a valid argument suffix.
      expect(codes('scss', '@include m(\$x: 1px !important);'), isEmpty);
      final CssMixinReference validRef = parse(
        'scss',
        '@include m(\$x: 1px !important);',
      ).stylesheet.children.single as CssMixinReference;
      expect(validRef.name, 'm');
      expect(validRef.arguments, isNotNull);
      final CssFunctionArgument validArg =
          validRef.arguments!.children.whereType<CssFunctionArgument>().single;
      expect(validArg.children.whereType<CssPriority>(), hasLength(1));

      // `!default` is consumed by `_parsePrio` (not `important`), so the
      // mixin reference reports at the flag ident, then resyncs like a
      // missing-`)` mixin reference.
      const String include = '@include m(\$x: 1px !default);';
      expect(codes('scss', include), <String>[
        CssErrorCode.rightParenthesisExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('scss', include), <Object>[
        <int>[1, 21, 1, 28],
        <int>[1, 28, 1, 29],
      ]);
      expect(
        parse('scss', include).stylesheet.children.first,
        isA<CssMixinReference>(),
      );
      expect(codes('scss', '@include m(\$x: 1px !global);'), <String>[
        CssErrorCode.rightParenthesisExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expect(codes('scss', '@include m(\$x: 1px !foo);'), <String>[
        CssErrorCode.rightParenthesisExpected,
        CssErrorCode.leftCurlyExpected,
      ]);

      // Inside a rule: the declarations loop deduplicates its missing-semicolon
      // marker at the flag ident and the resync consumes `;`, leaving `}` to
      // the Stylesheet; with `}` directly the resync consumes it and no rule
      // error follows.
      const String inRule = 'a { @include m(\$x: 1px !default); }';
      expect(codes('scss', inRule), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.rightParenthesisExpected,
      ]);
      expectJsonEquals(ranges('scss', inRule), <Object>[
        <int>[1, 35, 1, 36],
        <int>[1, 25, 1, 32],
      ]);
      final CssRuleSet rule =
          parse('scss', inRule).stylesheet.children.single as CssRuleSet;
      expect(rule.declarations!.closed, isFalse);
      expect(
        rule.declarations!.children.whereType<CssMixinReference>(),
        hasLength(1),
      );
      expect(rule.declarations!.declarations, isEmpty);

      const String inRuleNoSemi = 'a { @include m(\$x: 1px !default) }';
      expect(codes('scss', inRuleNoSemi), <String>[
        CssErrorCode.rightParenthesisExpected,
      ]);
      expectJsonEquals(ranges('scss', inRuleNoSemi), <Object>[
        <int>[1, 25, 1, 32],
      ]);
      final CssRuleSet rule2 = parse('scss', inRuleNoSemi)
          .stylesheet.children.single as CssRuleSet;
      expect(rule2.declarations!.closed, isTrue);
    });

    test('selector list failing after comma stops the ruleset immediately', () {
      for (final String language in <String>['scss', 'less']) {
        const String text = 'a, { color: red; }';
        expect(codes(language, text), <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.selectorExpected,
          CssErrorCode.leftCurlyExpected,
        ], reason: language);
        expectJsonEquals(ranges(language, text), <Object>[
          <int>[1, 18, 1, 19],
          <int>[1, 4, 1, 5],
          <int>[1, 11, 1, 12],
        ], reason: language);
        final CssRuleSet rule = parse(language, text)
            .stylesheet.children.first as CssRuleSet;
        // The selector marker is emitted on the Ruleset, so no `<expected`
        // resync consumes the `{`: the rule has selectors but no body and the
        // Stylesheet's error on the same `{` is deduplicated.
        expect(rule.selectorList, isNotNull, reason: language);
        expect(rule.selectorList!.children, hasLength(1), reason: language);
        expect(rule.declarations, isNull, reason: language);
      }
    });

    test('multi-argument @include !default cascade: selector then variable declaration',
        () {
      const String text = '@include m(\$x: 1px !default, \$y: 2px);';
      expect(codes('scss', text), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.rightParenthesisExpected,
        CssErrorCode.selectorExpected,
      ]);
      expectJsonEquals(ranges('scss', text), <Object>[
        <int>[1, 37, 1, 38],
        <int>[1, 21, 1, 28],
        <int>[1, 30, 1, 32],
      ]);
      final CssParseResult parsed = parse('scss', text);
      expect(parsed.stylesheet.children, hasLength(3));
      expect(parsed.stylesheet.children[0], isA<CssMixinReference>());
      final CssRuleSet rule = parsed.stylesheet.children[1] as CssRuleSet;
      expect(rule.selectorList, isNotNull);
      expect(rule.selectorList!.children, hasLength(1));
      expect(rule.declarations, isNull);
      // After the selector marker on `$y` (no resync), the Stylesheet parses
      // `$y: 2px` as a variable declaration; the leftover `)` is reported as
      // `css-semicolonexpected` on the Stylesheet (pre-order, listed first).
      final CssVariableDeclaration variable =
          parsed.stylesheet.children[2] as CssVariableDeclaration;
      expect(variable.name, r'$y');
      expect(variable.value, isNotNull);
      expect(
        parsed.text.substring(variable.value!.start, variable.value!.end),
        '2px',
      );
    });
  });

  group('wave139 detached rulesets, guards, preludes and escapes', () {
    List<String> codes(String language, String text) =>
        CssLanguageService(languageId: language)
            .validate(text)
            .map((CssDiagnostic d) => d.code)
            .toList();

    List<Object> ranges(String language, String text) => <Object>[
          for (final CssDiagnostic d in
              CssLanguageService(languageId: language).validate(text))
            rangeList(d.range),
        ];

    CssParseResult parse(String language, String text) =>
        CssLanguageService(languageId: language).parse(text);

    test('LESS detached ruleset values are declarations bodies with no ;', () {
      const String text = '@detached: { color: red; };';
      expect(codes('less', text), isEmpty);
      final CssParseResult parsed = parse('less', text);
      final CssVariableDeclaration declaration =
          parsed.stylesheet.children.single as CssVariableDeclaration;
      expect(declaration.name, '@detached');
      expect(declaration.value, isNull);
      expect(declaration.detachedRuleSet, isNotNull);
      expect(declaration.needsSemicolon, isFalse);
      expect(declaration.semicolonOffset, 26);
      expect(parsed.text.substring(declaration.start, declaration.end),
          '@detached: { color: red; }');
      final CssDeclarations body = declaration.detachedRuleSet!;
      expect(body.closed, isTrue);
      expect(body.children, hasLength(1));
      expect(body.children.single, isA<CssDeclaration>());

      // No trailing semicolon: still no missing-semicolon marker (upstream
      // `needsSemicolon = false` when a detached ruleset value is set).
      const String noSemi = '@detached: { color: red; }';
      expect(codes('less', noSemi), isEmpty);
      final CssVariableDeclaration noSemiDecl =
          parse('less', noSemi).stylesheet.children.single
              as CssVariableDeclaration;
      expect(noSemiDecl.detachedRuleSet, isNotNull);
      expect(noSemiDecl.needsSemicolon, isFalse);
      expect(noSemiDecl.semicolonOffset, isNull);

      // The tolerant body parser accepts rulesets, mixin calls and variable
      // declarations (`_parseRuleSetDeclaration`).
      expect(
        (parse('less', '@d: { .a { color: red; } };')
                .stylesheet.children.single as CssVariableDeclaration)
            .detachedRuleSet!
            .children
            .single,
        isA<CssRuleSet>(),
      );
      expect(
        (parse('less', '@d: { .m(); };')
                .stylesheet.children.single as CssVariableDeclaration)
            .detachedRuleSet!
            .children
            .single,
        isA<CssMixinReference>(),
      );
      expect(
        (parse('less', '@d: { @x: 1; };')
                .stylesheet.children.single as CssVariableDeclaration)
            .detachedRuleSet!
            .children
            .single,
        isA<CssVariableDeclaration>(),
      );
      // Anonymous-mixin parameter lists are accepted before the body.
      expect(codes('less', '@d: .(@a) { color: @a; };'), isEmpty);
      expect(codes('less', '@d: #(@a) { color: @a; };'), isEmpty);
      // A broken anonymous parameter list falls back to the plain value path.
      expect(codes('less', '@d: .(@a !default) { };'), <String>[
        CssErrorCode.variableValueExpected,
      ]);
    });

    test('LESS detached rulesets are mixin arguments and parameter defaults',
        () {
      const String arg = '.mixin({ color: red; });';
      expect(codes('less', arg), isEmpty);
      final CssMixinReference reference =
          parse('less', arg).stylesheet.children.single as CssMixinReference;
      expect(reference.arguments, isNotNull);
      expect(
        reference.arguments!.children
            .whereType<CssFunctionArgument>()
            .single
            .children
            .whereType<CssDeclarations>(),
        hasLength(1),
      );
      expect(codes('less', '.mixin(@x: { color: red; });'), isEmpty);

      const String param = '.m(@x: { color: red; }) { color: red; }';
      expect(codes('less', param), isEmpty);
      final CssMixinDeclaration declaration =
          parse('less', param).stylesheet.children.single
              as CssMixinDeclaration;
      expect(declaration.parameters.single.defaultValueText,
          '{ color: red; }');
      expect(declaration.declarations, isNotNull);
      expect(declaration.declarations!.closed, isTrue);
    });

    test('LESS lookups are part of the variable term and restore when broken',
        () {
      const String text = '@map: { a: 1; }; a { width: @map[a]; }';
      expect(codes('less', text), isEmpty);
      final CssRuleSet rule =
          parse('less', text).stylesheet.children[1] as CssRuleSet;
      final CssDeclaration declaration =
          rule.declarations!.declarations.single;
      final CssValueExpression value = declaration.value!;
      expect(text.substring(value.start, value.end), '@map[a]');
      expect(codes('less', '@map: { a: 1; }; a { width: @map[a][b]; }'),
          isEmpty);
      expect(codes('less', '@map: { a: 1; }; a { width: @map[]; }'), isEmpty);
      expect(codes('less', '@d: { color: red; }; a { width: @d[color]; }'),
          isEmpty);
      expect(codes('less', 'a { width: @map[a]; }'), isEmpty);
      expect(codes('less', '@x: 1; a { width: @x[a]; }'), isEmpty);
      expect(codes('less', '@map: { a: 1; }; a { color: @map[@x]; }'),
          isEmpty);

      // A malformed lookup restores the whole variable: property value expected
      // at `@map`, then the declarations-loop missing-semicolon resync consumes
      // `@map[a;` and leaves the stray `}` to the Stylesheet.
      const String bad = '@map: { a: 1; }; a { width: @map[a; }';
      expect(codes('less', bad), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.propertyValueExpected,
      ]);
      expectJsonEquals(ranges('less', bad), <Object>[
        <int>[1, 37, 1, 38],
        <int>[1, 29, 1, 33],
      ]);
      final CssRuleSet badRule =
          parse('less', bad).stylesheet.children[1] as CssRuleSet;
      final CssDeclaration badDecl = badRule.declarations!.declarations.single;
      expect(badDecl.value, isNull);
      expect(badRule.declarations!.closed, isFalse);
    });

    test('LESS guards report prelude markers and keep the mixin body', () {
      const String missingRparen = '.m(@x) when (@x > { color: @x; }';
      expect(codes('less', missingRparen), <String>[
        CssErrorCode.termExpected,
      ]);
      expectJsonEquals(ranges('less', missingRparen), <Object>[
        <int>[1, 19, 1, 20],
      ]);
      final CssMixinDeclaration guarded = parse('less', missingRparen)
          .stylesheet.children.single as CssMixinDeclaration;
      expect(guarded.declarations, isNotNull);
      expect(guarded.declarations!.closed, isTrue);
      expect(guarded.parameters.single.name, '@x');

      const String noCond = '.m(@x) when { width: @x; }';
      expect(codes('less', noCond), <String>[CssErrorCode.conditionExpected]);
      expectJsonEquals(ranges('less', noCond), <Object>[
        <int>[1, 13, 1, 14],
      ]);

      const String notBare = '.m(@x) when not { width: @x; }';
      expect(codes('less', notBare), <String>[CssErrorCode.leftParentExpected]);
      expectJsonEquals(ranges('less', notBare), <Object>[
        <int>[1, 17, 1, 18],
      ]);

      expect(codes('less', '.m(@x) when (@x > 1) and { width: @x; }'),
          <String>[CssErrorCode.conditionExpected]);
      expectJsonEquals(
          ranges('less', '.m(@x) when (@x > 1) and { width: @x; }'), <Object>[
        <int>[1, 26, 1, 27],
      ]);

      // Valid guard shapes: `and`, `not`, comparisons, comma list, empty
      // parens, and the already-oracled `.m(@x) when (@x > 1) { ... }`.
      for (final String text in <String>[
        '.m(@x) when (@x > 1) and (@x < 5) { width: @x; }',
        '.m(@x) when not (@x > 1) { width: @x; }',
        '.m(@x) when (@x >= 1) { width: @x; }',
        '.m(@x) when (@x > 1), (@x < 0) { width: @x; }',
        '.m(@x) when () { width: @x; }',
      ]) {
        expect(codes('less', text), isEmpty, reason: text);
      }

      // A guard with no `{` restores the declaration attempt: the mixin
      // reference ends at `)` and its missing `;` is reported on the
      // Stylesheet at `when`; the recovery ruleset then misses `{` at `(`.
      const String noBody = '.m(@x) when (@x > 1);';
      expect(codes('less', noBody), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('less', noBody), <Object>[
        <int>[1, 8, 1, 12],
        <int>[1, 13, 1, 14],
      ]);
      expect(parse('less', noBody).stylesheet.children.first,
          isA<CssMixinReference>());
    });

    test('LESS selector guards break only when a block follows', () {
      const String valid = 'a when (@x > 1) { color: red; }';
      expect(codes('less', valid), isEmpty);
      final CssRuleSet guarded =
          parse('less', valid).stylesheet.children.single as CssRuleSet;
      expect(guarded.declarations, isNotNull);
      expect(guarded.selectorList!.selectors.single.end, 15);

      const String noCond = 'a when { color: red; }';
      expect(codes('less', noCond), <String>[CssErrorCode.conditionExpected]);
      expectJsonEquals(ranges('less', noCond), <Object>[
        <int>[1, 8, 1, 9],
      ]);
      expect(
        (parse('less', noCond).stylesheet.children.single as CssRuleSet)
            .declarations,
        isNotNull,
      );

      // Upstream adds the guard node before checking `peek(CurlyL)`; without
      // `{` only the scanner mark is restored, so the `condition expected`
      // marker stays and `when b` continues as a descendant selector.
      const String ident = 'a when b { color: red; }';
      expect(codes('less', ident), <String>[CssErrorCode.conditionExpected]);
      expectJsonEquals(ranges('less', ident), <Object>[
        <int>[1, 8, 1, 9],
      ]);
      final CssRuleSet identRule =
          parse('less', ident).stylesheet.children.single as CssRuleSet;
      expect(identRule.declarations, isNotNull);
      expect(identRule.selectorList!.selectors.single.end, 8);

      // Guard followed by a selector instead of `{` restores and the recovery
      // ruleset misses `{` at the `b` token.
      const String then = 'a when (@x > 1) b { color: red; }';
      expect(codes('less', then), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('less', then), <Object>[
        <int>[1, 33, 1, 34],
        <int>[1, 8, 1, 9],
      ]);
    });

    test('LESS mixin declaration !default falls back to a mixin reference', () {
      const String missing = '.m(@x: 1px !default) { }';
      expect(codes('less', missing), <String>[
        CssErrorCode.rightParenthesisExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('less', missing), <Object>[
        <int>[1, 12, 1, 13],
        <int>[1, 20, 1, 21],
      ]);
      final CssParseResult parsed = parse('less', missing);
      expect(parsed.stylesheet.children, hasLength(2));
      final CssMixinReference reference =
          parsed.stylesheet.children[0] as CssMixinReference;
      expect(reference.name, '.m');
      expect(reference.end, 10); // `.m(@x: 1px`
      expect(reference.arguments!.children, hasLength(1));
      final CssRuleSet recovery =
          parsed.stylesheet.children[1] as CssRuleSet;
      expect(recovery.declarations, isNull);
      expect(recovery.selectorList!.children, hasLength(1));

      // `!important` takes the same parameter-default failure.
      const String important = '.m(@x: 1px !important) { }';
      expect(codes('less', important), <String>[
        CssErrorCode.rightParenthesisExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('less', important), <Object>[
        <int>[1, 12, 1, 13],
        <int>[1, 22, 1, 23],
      ]);

      // With a second parameter the recovery ruleset fails its selector at the
      // `@y` variable (`css-selectorexpected`), then `@y: 2px` is parsed as a
      // top-level variable whose missing `;` is reported at `)` (listed first
      // as a Stylesheet marker).
      const String second = '.m(@x: 1px !default, @y: 2px) { }';
      expect(codes('less', second), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.rightParenthesisExpected,
        CssErrorCode.selectorExpected,
      ]);
      expectJsonEquals(ranges('less', second), <Object>[
        <int>[1, 29, 1, 30],
        <int>[1, 12, 1, 13],
        <int>[1, 22, 1, 24],
      ]);
      final CssParseResult parsedSecond = parse('less', second);
      expect(parsedSecond.stylesheet.children, hasLength(3));
      expect(parsedSecond.stylesheet.children[0], isA<CssMixinReference>());
      final CssRuleSet secondRule =
          parsedSecond.stylesheet.children[1] as CssRuleSet;
      expect(secondRule.declarations, isNull);
      final CssVariableDeclaration secondVar =
          parsedSecond.stylesheet.children[2] as CssVariableDeclaration;
      expect(secondVar.name, '@y');
      expect(secondVar.needsSemicolon, isTrue);

      // At a top-level call the same fallback: the reference reports at `!`,
      // the recovery ruleset misses `{` at the closing `)`.
      const String call = '.m(@x: 1px !default);';
      expect(codes('less', call), <String>[
        CssErrorCode.rightParenthesisExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('less', call), <Object>[
        <int>[1, 12, 1, 13],
        <int>[1, 20, 1, 21],
      ]);
      expect(parse('less', call).stylesheet.children, hasLength(2));

      // Valid parameter lists still parse as mixin declarations.
      const String valid = '.m(@x: 1px) { }';
      expect(codes('less', valid), isEmpty);
      expect(parse('less', valid).stylesheet.children.single,
          isA<CssMixinDeclaration>());
    });

    test('unknown at-rules track delimiter depth and report at the stop', () {
      // `@m(@x: 1px { }`: the block closes while `(` is still open; upstream
      // consumes the `}` and reports at the following EOF (empty range).
      const String parenBlock = '@m(@x: 1px { }';
      expect(codes('less', parenBlock), <String>[
        CssErrorCode.rightParenthesisExpected,
        CssErrorCode.unknownAtRules,
      ]);
      expectJsonEquals(ranges('less', parenBlock), <Object>[
        <int>[1, 15, 1, 15],
        <int>[1, 1, 1, 3],
      ]);
      final CssAtRule parenRule =
          parse('less', parenBlock).stylesheet.children.single as CssAtRule;
      expect(parenRule.kind, CssAtRuleKind.unknown);
      expect(parenRule.end, 14);
      expect(parenRule.block, isNull);
      expect(parenRule.semicolonOffset, isNull);
      expect(
        parse('less', parenBlock).parseErrors.map((CssParseError e) => e.code),
        <String>[CssErrorCode.rightParenthesisExpected],
      );
      expect(codes('less', '@foo(@x: 1px { }'), <String>[
        CssErrorCode.rightParenthesisExpected,
        CssErrorCode.unknownAtRules,
      ]);
      expectJsonEquals(ranges('less', '@foo(@x: 1px { }'), <Object>[
        <int>[1, 17, 1, 17],
        <int>[1, 1, 1, 5],
      ]);

      // EOF depth checks: open bracket -> `] expected`, open paren -> `) expected`.
      const String bracket = '@foo[bar';
      expect(codes('less', bracket), <String>[
        CssErrorCode.rightSquareBracketExpected,
        CssErrorCode.unknownAtRules,
      ]);
      expectJsonEquals(ranges('less', bracket), <Object>[
        <int>[1, 9, 1, 9],
        <int>[1, 1, 1, 5],
      ]);
      const String openParen = '@foo(bar';
      expect(codes('less', openParen), <String>[
        CssErrorCode.rightParenthesisExpected,
        CssErrorCode.unknownAtRules,
      ]);
      expectJsonEquals(ranges('less', openParen), <Object>[
        <int>[1, 9, 1, 9],
        <int>[1, 1, 1, 5],
      ]);
      // A paren inside an unknown at-rule block still closes at the block's `}`.
      const String inBlock = '@foo { a( }';
      expect(codes('less', inBlock), <String>[
        CssErrorCode.rightParenthesisExpected,
        CssErrorCode.unknownAtRules,
      ]);
      expectJsonEquals(ranges('less', inBlock), <Object>[
        <int>[1, 12, 1, 12],
        <int>[1, 1, 1, 5],
      ]);

      // Unmatched closers: `css-lparentexpected` / `css-rbracketexpected` at
      // the closer itself (left unconsumed; the recovery error on it is
      // deduplicated by upstream `lastErrorToken`).
      const String strayParen = '@foo(bar));';
      expect(codes('less', strayParen), <String>[
        CssErrorCode.leftParentExpected,
        CssErrorCode.unknownAtRules,
      ]);
      expectJsonEquals(ranges('less', strayParen), <Object>[
        <int>[1, 10, 1, 11],
        <int>[1, 1, 1, 5],
      ]);
      expect(codes('less', '@foo[bar] ]'), <String>[
        CssErrorCode.leftSquareBracketExpected,
        CssErrorCode.unknownAtRules,
      ]);
      expectJsonEquals(ranges('less', '@foo[bar] ]'), <Object>[
        <int>[1, 11, 1, 12],
        <int>[1, 1, 1, 5],
      ]);

      // Balanced unknown at-rules keep the tolerant block/completion AST.
      const String balanced = '@foo(bar) { a { color: red; } }';
      expect(codes('less', balanced), <String>[CssErrorCode.unknownAtRules]);
      final CssAtRule balancedRule =
          parse('less', balanced).stylesheet.children.single as CssAtRule;
      expect(balancedRule.hasBlock, isTrue);
      expect(balancedRule.block, isNotNull);
      expect(balancedRule.block!.closed, isTrue);
      expect(codes('less', '@foo(bar);'), <String>[
        CssErrorCode.unknownAtRules,
      ]);
      // SCSS shares the unknown-at-rule scanner (its `@m` is not an at-rule
      // handler either).
      expect(codes('scss', '@m(@x: 1px { }'), <String>[
        CssErrorCode.rightParenthesisExpected,
        CssErrorCode.unknownAtRules,
      ]);
    });

    test('SCSS malformed @if preludes recover through the stylesheet', () {
      // A missing condition finishes the IfStatement at `{` (no body); the
      // leftover `{` is silently consumed in recovery, `color: red;` becomes a
      // recovery ruleset that misses `{` at `:`, and the trailing `}` is the
      // Stylesheet's rule error. Pre-order lists the Stylesheet marker first.
      const String missing = '@if { color: red; }';
      expect(codes('scss', missing), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.expressionExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('scss', missing), <Object>[
        <int>[1, 19, 1, 20],
        <int>[1, 5, 1, 6],
        <int>[1, 12, 1, 13],
      ]);
      final CssParseResult parsed = parse('scss', missing);
      expect(parsed.stylesheet.children, hasLength(2));
      final CssAtRule ifRule = parsed.stylesheet.children[0] as CssAtRule;
      expect(ifRule.name, 'if');
      expect(ifRule.end, 3);
      expect(ifRule.block, isNull);
      expect(ifRule.hasBlock, isFalse);
      final CssRuleSet recovery =
          parsed.stylesheet.children[1] as CssRuleSet;
      expect(recovery.declarations, isNull);

      // `_parseExpr(true)` consumes `$x color` (adjacent terms) and stops at
      // `:`, where `_parseBody` reports the missing block and resyncs
      // `[CurlyR, SemiColon]` over `: red;`; the leftover `}` is the root
      // recovery error.
      const String partial = r'@if $x color: red; }';
      expect(codes('scss', partial), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('scss', partial), <Object>[
        <int>[1, 20, 1, 21],
        <int>[1, 13, 1, 14],
      ]);
      final CssAtRule partialRule =
          parse('scss', partial).stylesheet.children.single as CssAtRule;
      expect(partialRule.end, 18);
      expect(partialRule.semicolonOffset, 17);
      expect(partialRule.block, isNull);
      final CssValueExpression condition =
          partialRule.children.whereType<CssValueExpression>().single;
      expect(partial.substring(condition.start, condition.end), r'$x color');

      // Unary `not` is consumed before its missing term: the failure is at the
      // `{` (`expression expected`), with the same recovery cascade.
      const String notMissing = '@if not { color: red; }';
      expect(codes('scss', notMissing), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.expressionExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('scss', notMissing), <Object>[
        <int>[1, 23, 1, 24],
        <int>[1, 9, 1, 10],
        <int>[1, 16, 1, 17],
      ]);

      // Valid condition forms stay silent: `and`, comparisons, functions.
      for (final String text in <String>[
        r'@if $x and $y { color: red; }',
        r'@if not $x { color: red; }',
        r'@if index($list, $x) { color: red; }',
        r'@if $x == 1 { color: red; }',
        r'@if not ($x) { color: red; }',
        r'@if $x { a { color: red; } } @else { b { color: blue; } }',
        r'@if $x { a { color: red; } } @else if $y { b { color: blue; } }',
      ]) {
        expect(codes('scss', text), isEmpty, reason: text);
      }
    });

    test('SCSS @while parses one binary expression and unary not is a term', () {
      // `@while not { ... }`: unary `not` is consumed, the missing term
      // reports `css-expressionexpected` at `{`, and resync `[CurlyR]`
      // consumes the closing `}` (the block is not parsed).
      const String notMissing = '@while not { color: red; }';
      expect(codes('scss', notMissing), <String>[
        CssErrorCode.expressionExpected,
      ]);
      expectJsonEquals(ranges('scss', notMissing), <Object>[
        <int>[1, 12, 1, 13],
      ]);
      final CssAtRule notRule =
          parse('scss', notMissing).stylesheet.children.single as CssAtRule;
      expect(notRule.name, 'while');
      expect(notRule.end, 26);
      expect(notRule.block, isNull);
      expect(notRule.children, isEmpty);

      // `_parseBinaryExpr()` stops after `$x`: `y` is where `_parseBody` misses
      // `{` and resync `[CurlyR, SemiColon]` consumes the declaration `;`.
      const String twoTerms = r'@while $x y { color: red; }';
      expect(codes('scss', twoTerms), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.leftCurlyExpected,
      ]);
      expectJsonEquals(ranges('scss', twoTerms), <Object>[
        <int>[1, 27, 1, 28],
        <int>[1, 11, 1, 12],
      ]);
      final CssAtRule twoRule =
          parse('scss', twoTerms).stylesheet.children.single as CssAtRule;
      expect(twoRule.block, isNull);
      final CssValueExpression expr =
          twoRule.children.whereType<CssValueExpression>().single;
      expect(twoTerms.substring(expr.start, expr.end), r'$x');

      // Unary `not` as a value term: consumed without restoring on failure.
      const String bare = 'a { color: not; }';
      expect(codes('scss', bare), <String>[
        CssErrorCode.propertyValueExpected,
      ]);
      expectJsonEquals(ranges('scss', bare), <Object>[
        <int>[1, 15, 1, 16],
      ]);
      expect(codes('scss', 'a { color: not red; }'), isEmpty);
    });

    test('LESS backtick escaped JavaScript is scanned as a value term', () {
      const String plain = 'a { width: `1px`; }';
      expect(codes('less', plain), isEmpty);
      final CssParseResult parsedPlain = parse('less', plain);
      final CssToken escaped = parsedPlain.tokens
          .singleWhere((CssToken t) =>
              t.type == CssTokenType.escapedJavaScript);
      expect(escaped.start, 11);
      expect(escaped.end, 16);
      expect(parsedPlain.text.substring(escaped.start, escaped.end), '`1px`');
      final CssRuleSet plainRule =
          parsedPlain.stylesheet.children.single as CssRuleSet;
      final CssValueExpression plainValue =
          plainRule.declarations!.declarations.single.value!;
      expect(parsedPlain.text.substring(plainValue.start, plainValue.end), '`1px`');

      const String tilde = 'a { width: ~`1px`; }';
      expect(codes('less', tilde), isEmpty);
      final CssRuleSet tildeRule =
          parse('less', tilde).stylesheet.children.single as CssRuleSet;
      final CssValueExpression tildeValue =
          tildeRule.declarations!.declarations.single.value!;
      expect(tilde.substring(tildeValue.start, tildeValue.end), '~`1px`');

      // Unclosed backtick: the bad token runs to EOF. `~` only accepts the
      // closed `EscapedJavaScript`, so it reports `css-termexpected` at the
      // bad token's start and the bad token still continues the value; the
      // declarations loop then reports its missing `;` at EOF (pre-order,
      // before the child declaration's term marker).
      const String badTilde = 'a { width: ~`1px; }';
      expect(codes('less', badTilde), <String>[
        CssErrorCode.semiColonExpected,
        CssErrorCode.termExpected,
      ]);
      expectJsonEquals(ranges('less', badTilde), <Object>[
        <int>[1, 20, 1, 20],
        <int>[1, 13, 1, 20],
      ]);
      final CssParseResult parsedBad = parse('less', badTilde);
      expect(
        parsedBad.tokens
            .where((CssToken t) => t.type == CssTokenType.badEscapedJavaScript)
            .single
            .start,
        12,
      );
      const String badBare = 'a { width: `1px; }';
      expect(codes('less', badBare), <String>[
        CssErrorCode.semiColonExpected,
      ]);
      expectJsonEquals(ranges('less', badBare), <Object>[
        <int>[1, 19, 1, 19],
      ]);

      // In a mixin argument / after a declaration the token closes normally.
      expect(codes('less', 'a { width: `1px`; color: red; }'), isEmpty);
      expect(codes('less', '.m(`1px`);'), isEmpty);
      expect(codes('less', '.m(~`1px`);'), isEmpty);
    });

    test('SCSS @content leaves its terminator to the enclosing loop', () {
      // A following declaration is not a missing-semicolon cascade: the `;`
      // stays for `_parseDeclarations`.
      const String followed = '@mixin m { @content; color: red; }';
      expect(codes('scss', followed), isEmpty);
      final CssMixinDeclaration mixin =
          parse('scss', followed).stylesheet.children.single
              as CssMixinDeclaration;
      final CssDeclarations body = mixin.declarations!;
      expect(body.closed, isTrue);
      expect(body.children, hasLength(2));
      expect(body.children[0], isA<CssAtRule>());
      expect((body.children[0] as CssAtRule).name, 'content');
      expect(body.children[1], isA<CssDeclaration>());
      expect(codes('scss', '@content; a { color: red; }'), isEmpty);

      // A missing `)` reports at the current token (the `;` or `,`).
      const String unclosed = '@mixin m { @content(1; }';
      expect(codes('scss', unclosed), <String>[
        CssErrorCode.rightParenthesisExpected,
      ]);
      expectJsonEquals(ranges('scss', unclosed), <Object>[
        <int>[1, 22, 1, 23],
      ]);
      final CssMixinDeclaration unclosedMixin =
          parse('scss', unclosed).stylesheet.children.single
              as CssMixinDeclaration;
      expect(unclosedMixin.declarations!.closed, isTrue);
      expect(unclosedMixin.declarations!.children.single, isA<CssAtRule>());

      // An empty first argument leaves the missing `)` at the `,`; the
      // declarations-loop semicolon marker on that token is deduplicated and
      // the resync consumes the `;`, leaving `}` to the Stylesheet.
      const String badComma = '@mixin m { @content(,); }';
      expect(codes('scss', badComma), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.rightParenthesisExpected,
      ]);
      expectJsonEquals(ranges('scss', badComma), <Object>[
        <int>[1, 25, 1, 26],
        <int>[1, 21, 1, 22],
      ]);

      // An argument failing after the comma reports `css-expressionexpected`
      // at `;`; the declarations loop then closes with `css-rcurlyexpected`
      // at `)` and resyncs `[SemiColon, CurlyR]` over `;`, leaving the final
      // `}` to the Stylesheet (listed first in pre-order).
      const String badSecond = '@mixin m { @content(1, ;); }';
      expect(codes('scss', badSecond), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.rightCurlyExpected,
        CssErrorCode.expressionExpected,
      ]);
      expectJsonEquals(ranges('scss', badSecond), <Object>[
        <int>[1, 28, 1, 29],
        <int>[1, 25, 1, 26],
        <int>[1, 24, 1, 25],
      ]);

      // Without a paren the `@content` node ends at the keyword; a following
      // `color: red;` is a recovery ruleset whose missing `{` is reported at
      // `:` and whose declaration resyncs to `;`; the stray `}` is the root
      // recovery error.
      const String noParen = '@mixin m { @content color: red; }';
      expect(codes('scss', noParen), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.semiColonExpected,
      ]);
      expectJsonEquals(ranges('scss', noParen), <Object>[
        <int>[1, 33, 1, 34],
        <int>[1, 21, 1, 26],
      ]);

      // `@content` followed by a block is not a valid content statement.
      const String withBlock = '@mixin m { @content { color: red; } }';
      expect(codes('scss', withBlock), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.semiColonExpected,
      ]);
      expectJsonEquals(ranges('scss', withBlock), <Object>[
        <int>[1, 35, 1, 36],
        <int>[1, 21, 1, 22],
      ]);
      expect(codes('scss', '@mixin m { @content, ; }'), <String>[
        CssErrorCode.ruleOrSelectorExpected,
        CssErrorCode.semiColonExpected,
      ]);
    });
  });

  group('wave151 keyframes identifier recovery markers', () {
    List<String> codesOf(String language, String text) => _portDiagnostics(
      language,
      text,
    ).map((Map<String, dynamic> d) => d['code'] as String).toList();
    List<Object> rangesOf(String language, String text) => _portDiagnostics(
      language,
      text,
    ).map((Map<String, dynamic> d) => d['range'] as Object).toList();

    test('missing identifier reports at the first token after @keyframes', () {
      // `@keyframes;` scans the `;` and the following ruleset, consuming
      // `.b`'s `}` (upstream `finish(IdentifierExpected, [CurlyR])`).
      for (final String lang in <String>['scss', 'less']) {
        const String semi = '@keyframes;\n.b { color: red; }\n';
        expect(
          codesOf(lang, semi),
          <String>[CssErrorCode.identifierExpected],
          reason: lang,
        );
        expectJsonEquals(
          rangesOf(lang, semi),
          <Object>[
            <int>[1, 11, 1, 12],
          ],
          reason: lang,
        );
      }
      // `@keyframes { ... }`: the resync ends at the first keyframe selector's
      // `}`; the outer `}` is a Stylesheet-level recovery error, listed first
      // (upstream pre-order).
      const String brace = '@keyframes {\n  from { opacity: 0; }\n}\n';
      for (final String lang in <String>['scss', 'less']) {
        expect(
          codesOf(lang, brace),
          <String>[
            CssErrorCode.ruleOrSelectorExpected,
            CssErrorCode.identifierExpected,
          ],
          reason: lang,
        );
        expectJsonEquals(
          rangesOf(lang, brace),
          <Object>[
            <int>[3, 1, 3, 2],
            <int>[1, 12, 1, 13],
          ],
          reason: lang,
        );
      }
      // SCSS `$name` is not a keyframes identifier (LESS accepts `@name` as a
      // variable): the marker spans the whole `$name` token like upstream.
      const String scssVar =
          '\$name: fade;\n@keyframes \$name {\n  from { opacity: 0; }\n}\n';
      expect(
        codesOf('scss', scssVar),
        <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.identifierExpected,
        ],
      );
      expectJsonEquals(
        rangesOf('scss', scssVar),
        <Object>[
          <int>[4, 1, 4, 2],
          <int>[2, 12, 2, 17],
        ],
      );
      // A parsed identifier must be followed by `{`: `x` reports
      // `css-lcurlyexpected` and resync `[CurlyR, SemiColon]` consumes `;`,
      // leaving `.a` to parse normally.
      for (final String lang in <String>['scss', 'less']) {
        const String extra = '@keyframes fade x; .a { color: red; }\n';
        expect(
          codesOf(lang, extra),
          <String>[CssErrorCode.leftCurlyExpected],
          reason: lang,
        );
        expectJsonEquals(
          rangesOf(lang, extra),
          <Object>[
            <int>[1, 17, 1, 18],
          ],
          reason: lang,
        );
      }
    });
  });
}
