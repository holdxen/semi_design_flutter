// CSS validation tests.
//
// Two groups:
//   1. Upstream parity: every case captured from `vscode-css-languageservice`
//      in `reference/upstream_css_reference.json` must produce the same
//      diagnostics (order, range, severity, message, code, source).
//   2. Documented extensions over upstream (lexical errors, missing-semicolon
//      recovery and invalid-value diagnostics) plus lint option switches.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';

import 'css_test_support.dart';

void main() {
  final CssLanguageService service = CssLanguageService();

  group('upstream validation parity', () {
    for (final Map<String, dynamic> entry in referenceSection('validation')) {
      final String name = entry['name'] as String;
      final String text = entry['text'] as String;
      final List<Map<String, dynamic>> expected =
          (entry['diagnostics'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      test(name, () {
        final List<CssDiagnostic> actual = service.validate(text);
        final List<Map<String, dynamic>> actualJson = <Map<String, dynamic>>[
          for (final CssDiagnostic d in actual)
            <String, dynamic>{
              'range': rangeList(d.range),
              'severity': d.severity.name,
              'message': d.message,
              'code': d.code,
              'source': d.source,
            },
        ];
        expectJsonEquals(actualJson, expected, reason: name);
      });
    }
  });

  group('documented extensions (not reported by upstream)', () {
    test('unclosed block comment', () {
      const String text = 'a { color: red; } /* hi';
      final List<CssDiagnostic> diagnostics = service.validate(text);
      expect(diagnostics, hasLength(1));
      final CssDiagnostic d = diagnostics.single;
      expect(d.code, CssErrorCode.unclosedComment);
      expect(d.severity, MarkerSeverity.error);
      expect(d.message, 'Unterminated comment');
      // From the `/*` (col 19) to the end of the document.
      expect(rangeList(d.range), <int>[1, 19, 1, 24]);
      expect(d.source, 'css');
    });

    test('unclosed string at end of line', () {
      const String text = 'a { content: "hi; }';
      final List<CssDiagnostic> diagnostics = service.validate(text);
      expect(diagnostics, hasLength(1));
      final CssDiagnostic d = diagnostics.single;
      expect(d.code, CssErrorCode.unclosedString);
      expect(d.severity, MarkerSeverity.error);
      expect(d.message, 'Unterminated string');
      // Opening quote at col 14 to the end of the line (col 20).
      expect(rangeList(d.range), <int>[1, 14, 1, 20]);
    });

    test('unclosed string before a newline suppresses later parse errors', () {
      const String text = 'a { content: "hi\nthere; }';
      final List<CssDiagnostic> diagnostics = service.validate(text);
      expect(diagnostics, hasLength(1));
      final CssDiagnostic d = diagnostics.single;
      expect(d.code, CssErrorCode.unclosedString);
      // The bad string ends before the line break.
      expect(rangeList(d.range), <int>[1, 14, 1, 17]);
    });

    test('missing semicolon between declarations is reported at the next '
        'property', () {
      const String text = 'a {\n  color: red\n  background: blue;\n}';
      final List<CssDiagnostic> diagnostics = service.validate(text);
      expect(diagnostics, hasLength(1));
      final CssDiagnostic d = diagnostics.single;
      expect(d.code, CssErrorCode.semiColonExpected);
      expect(d.message, 'semi-colon expected');
      // Points at `background` on line 3.
      expect(rangeList(d.range), <int>[3, 3, 3, 13]);
    });

    test('invalid hex color value', () {
      const String text = 'a { color: #12; }';
      final List<CssDiagnostic> diagnostics = service.validate(text);
      expect(diagnostics, hasLength(1));
      final CssDiagnostic d = diagnostics.single;
      expect(d.code, CssErrorCode.invalidValue);
      expect(d.severity, MarkerSeverity.error);
      expect(d.message, "invalid property value '#12'");
      expect(rangeList(d.range), <int>[1, 12, 1, 15]);
    });

    test('invalid hex inside a function argument', () {
      const String text = 'a { color: rgb(#12, 0, 0); }';
      final List<CssDiagnostic> diagnostics = service.validate(text);
      expect(diagnostics.map((CssDiagnostic d) => d.code), <String>[
        CssErrorCode.invalidValue,
      ]);
    });
  });

  group('options', () {
    test('validate: false disables every diagnostic', () {
      const CssDiagnosticsOptions options = CssDiagnosticsOptions(
        validate: false,
      );
      expect(service.validate('a { colr: #12; }', options: options), isEmpty);
      expect(
        service.validate('a { content: "unterminated', options: options),
        isEmpty,
      );
    });

    test('lint severities are configurable', () {
      const CssDiagnosticsOptions options = CssDiagnosticsOptions(
        lint: CssLintOptions(
          emptyRules: CssLintSeverity.error,
          duplicateProperties: CssLintSeverity.ignore,
          unknownProperties: CssLintSeverity.ignore,
          unknownAtRules: CssLintSeverity.ignore,
        ),
      );
      expect(
        service
            .validate('a { }', options: options)
            .map((CssDiagnostic d) => d.severity.name),
        <String>['error'],
      );
      expect(
        service.validate(
          'a { color: red; color: blue; }',
          options: options,
        ),
        isEmpty,
      );
      expect(
        service.validate('a { colr: red; }', options: options),
        isEmpty,
      );
      expect(service.validate('@foo { }', options: options), isEmpty);
    });

    test('unknownVendorSpecificProperties can be enabled', () {
      const CssDiagnosticsOptions options = CssDiagnosticsOptions(
        lint: CssLintOptions(
          unknownVendorSpecificProperties: CssLintSeverity.warning,
        ),
      );
      final List<CssDiagnostic> diagnostics = service.validate(
        'a { -foo-bar: 1; }',
        options: options,
      );
      expect(diagnostics, hasLength(1));
      expect(diagnostics.single.code, 'unknownVendorSpecificProperties');
      expect(diagnostics.single.message, 'Unknown vendor specific property.');
      expect(rangeList(diagnostics.single.range), <int>[1, 5, 1, 13]);
    });
  });

  group('documented lint gaps (unimplemented upstream rules)', () {
    test('vendorPrefix warning is not emitted', () {
      // Upstream emits `vendorPrefix` for `-webkit-transform` without the
      // standard property; that lint rule is documented as unimplemented in
      // `css_diagnostics.dart`, so this slice reports no diagnostic.
      const CssDiagnosticsOptions options = CssDiagnosticsOptions(
        lint: CssLintOptions(vendorPrefix: CssLintSeverity.warning),
      );
      expect(
        service.validate('a { -webkit-transform: none; }', options: options),
        isEmpty,
      );
    });

    test('unimplemented rules stay silent even when set to warning/error', () {
      const CssDiagnosticsOptions options = CssDiagnosticsOptions(
        lint: CssLintOptions(
          boxModel: CssLintSeverity.error,
          important: CssLintSeverity.error,
          idSelector: CssLintSeverity.error,
          universalSelector: CssLintSeverity.error,
        ),
      );
      final List<CssDiagnostic> diagnostics = service.validate(
        'div#id * { width: 10px; padding: 1px; color: red !important; }',
        options: options,
      );
      // Only unknown-property style diagnostics could fire here; none of the
      // unimplemented rules do.
      expect(
        diagnostics.where(
          (CssDiagnostic d) => const <String>{
            'boxModel',
            'important',
            'idSelector',
            'universalSelector',
          }.contains(d.code),
        ),
        isEmpty,
      );
    });
  });

  group('markers', () {
    test('validateMarkers keeps string codes and 1-based ranges', () {
      final List<MarkerData> markers = service.validateMarkers('a { colr: red; }');
      expect(markers, hasLength(1));
      expect(markers.single.range.startLineNumber, 1);
      expect(markers.single.range.startColumn, 5);
      expect(markers.single.range.endColumn, 9);
      expect(markers.single.code, 'unknownProperties');
      expect(markers.single.source, 'css');
      expect(markers.single.severity, MarkerSeverity.warning);
    });

    test('empty document produces no markers', () {
      expect(service.validateMarkers(''), isEmpty);
    });
  });

  group('wave151 keyframes identifier recovery', () {
    test('missing identifier reports at the first token after @keyframes', () {
      // CSS `_parseKeyframeIdent` accepts exactly one Ident token: `;` is not
      // an identifier, so `css-identifierexpected` lands there and the
      // `[CurlyR]` resync scans the following ruleset to its closing `}`.
      final List<CssDiagnostic> semi = service.validate(
        '@keyframes;\n.b { color: red; }\n',
      );
      expect(
        semi.map((CssDiagnostic d) => d.code),
        <String>[CssErrorCode.identifierExpected],
      );
      expect(rangeList(semi.single.range), <int>[1, 11, 1, 12]);

      // A parsed identifier must be followed by `{`; the extra prelude token
      // reports `css-lcurlyexpected` and `[CurlyR, SemiColon]` resync consumes
      // the declaration's `;`, so `.a` still parses afterwards.
      final List<CssDiagnostic> extra = service.validate(
        '@keyframes fade x; .a { color: red; }\n',
      );
      expect(
        extra.map((CssDiagnostic d) => d.code),
        <String>[CssErrorCode.leftCurlyExpected],
      );
      expect(rangeList(extra.single.range), <int>[1, 17, 1, 18]);
    });
  });
}
