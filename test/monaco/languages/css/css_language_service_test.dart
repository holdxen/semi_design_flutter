// Upstream-derived behaviour tests for the pure-Dart CSS language core
// (`lib/src/monaco/languages/css/`). Expectations mirror
// `vscode-css-languageservice@6.2.14` (the package Monaco 0.57's CSS worker
// delegates to) and VS Code's CSS `language-configuration.json`. Only the
// implemented slice is asserted here; the documented deviations (unimplemented
// lint rules, flat-vs-hierarchical symbols) are called out where relevant.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

void main() {
  final CssLanguageService service = CssLanguageService();

  group('language metadata (VS Code css language-configuration.json)', () {
    test('css definition carries id, aliases, extensions and mimetypes', () {
      expect(cssLanguage.id, 'css');
      expect(cssLanguage.aliases, containsAll(<String>['CSS', 'css']));
      expect(cssLanguage.extensions, contains('.css'));
      expect(cssLanguage.mimetypes, contains('text/css'));
    });

    test('definition lookup matches extensions and mimetypes', () {
      expect(cssLanguageDefinitionFor('css'), isNotNull);
      expect(cssLanguageDefinitionFor('scss'), isNull);
      expect(cssLanguage.matchesExtension('styles.css'), isTrue);
      expect(cssLanguage.matchesExtension('STYLES.CSS'), isTrue);
      expect(cssLanguage.matchesExtension('styles.scss'), isFalse);
      expect(cssLanguage.matchesMimetype('text/css'), isTrue);
      expect(cssLanguage.matchesMimetype('text/css; charset=utf-8'), isTrue);
    });

    test('configuration exposes block comment, brackets and auto-close pairs',
        () {
      final LanguageConfiguration config = cssLanguage.configuration;
      expect(config.comments?.blockComment, isNotNull);
      final List<String> bracketOpens =
          config.brackets.map((CharacterPair p) => p.open).toList();
      expect(bracketOpens, containsAll(<String>['{', '[', '(']));
      final List<String> autoCloseOpens =
          config.autoClosingPairs.map((CharacterPair p) => p.open).toList();
      expect(autoCloseOpens, containsAll(<String>['{', '[', '(', '"', "'"]));
    });

    test('folding region markers are the upstream #region / #endregion', () {
      expect(cssLanguage.foldingRegionStart, contains('#region'));
      expect(cssLanguage.foldingRegionEnd, contains('#endregion'));
    });
  });

  group('validation: parse errors', () {
    // NOTE: the exact parse-error ids below are this slice's own recovery
    // codes. Upstream `vscode-css-languageservice` reports different ids in
    // several cases (captured in `reference/upstream_css_reference.json` and
    // asserted in `css_upstream_reference_test.dart`); see the documented
    // deviations in `css_diagnostics.dart`.
    test('missing closing brace reports an error diagnostic', () {
      final List<CssDiagnostic> diagnostics = service.validate('a { color: red');
      expect(diagnostics, isNotEmpty);
      expect(
        diagnostics.map((CssDiagnostic d) => d.code),
        contains(CssErrorCode.rightCurlyExpected),
      );
      expect(diagnostics.first.severity, MarkerSeverity.error);
    });

    test('missing colon reports css-colonexpected', () {
      final List<CssDiagnostic> diagnostics = service.validate('a { color red }');
      expect(
        diagnostics.map((CssDiagnostic d) => d.code),
        contains(CssErrorCode.colonExpected),
      );
    });

    test('unclosed string is reported as css-unclosedstring (extension)', () {
      final List<CssDiagnostic> diagnostics =
          service.validate('a { content: "abc; }');
      expect(
        diagnostics.map((CssDiagnostic d) => d.code),
        contains(CssErrorCode.unclosedString),
      );
    });

    test('unclosed comment is reported as css-unclosedcomment (extension)', () {
      final List<CssDiagnostic> diagnostics = service.validate('a { } /* open');
      expect(
        diagnostics.map((CssDiagnostic d) => d.code),
        contains(CssErrorCode.unclosedComment),
      );
    });

    test('valid stylesheet produces no diagnostics', () {
      expect(service.validate('a { color: red; }'), isEmpty);
    });

    test('validate:false disables all diagnostics', () {
      const CssDiagnosticsOptions off = CssDiagnosticsOptions(validate: false);
      expect(
        service.validate('a { color: red', options: off),
        isEmpty,
      );
    });
  });

  group('validation: lint rules', () {
    test('empty rule reports emptyRules warning', () {
      final List<CssDiagnostic> diagnostics = service.validate('a {}');
      final CssDiagnostic empty = diagnostics.firstWhere(
        (CssDiagnostic d) => d.code == CssErrorCode.emptyRules,
      );
      expect(empty.severity, MarkerSeverity.warning);
    });

    test('unknown property reports unknownProperties warning', () {
      final List<CssDiagnostic> diagnostics =
          service.validate('a { colr: red; }');
      final CssDiagnostic unknown = diagnostics.firstWhere(
        (CssDiagnostic d) => d.code == CssErrorCode.unknownProperties,
      );
      expect(unknown.severity, MarkerSeverity.warning);
      expect(unknown.message, contains('colr'));
    });

    test('unknown at-rule reports unknownAtRules warning', () {
      final List<CssDiagnostic> diagnostics = service.validate('@foo {}');
      final CssDiagnostic unknown = diagnostics.firstWhere(
        (CssDiagnostic d) => d.code == CssErrorCode.unknownAtRules,
      );
      expect(unknown.severity, MarkerSeverity.warning);
    });

    test('duplicate property reports duplicateProperties warning', () {
      final List<CssDiagnostic> diagnostics =
          service.validate('a { color: red; color: blue; }');
      expect(
        diagnostics.map((CssDiagnostic d) => d.code),
        contains(CssErrorCode.duplicateProperties),
      );
    });

    test('known properties and at-rules do not warn', () {
      final List<CssDiagnostic> diagnostics =
          service.validate('@media screen { a { display: block; } }');
      expect(
        diagnostics.where(
          (CssDiagnostic d) =>
              d.code == CssErrorCode.unknownProperties ||
              d.code == CssErrorCode.unknownAtRules,
        ),
        isEmpty,
      );
    });

    test('lint severities are configurable', () {
      const CssDiagnosticsOptions options = CssDiagnosticsOptions(
        lint: CssLintOptions(emptyRules: CssLintSeverity.error),
      );
      final List<CssDiagnostic> diagnostics =
          service.validate('a {}', options: options);
      final CssDiagnostic empty = diagnostics.firstWhere(
        (CssDiagnostic d) => d.code == CssErrorCode.emptyRules,
      );
      expect(empty.severity, MarkerSeverity.error);
    });

    test('validateMarkers converts diagnostics to MarkerData', () {
      final List<MarkerData> markers = service.validateMarkers('a { color: red');
      expect(markers, isNotEmpty);
      expect(markers.first.severity, MarkerSeverity.error);
      expect(markers.first.source, 'css');
    });
  });

  group('formatting (upstream css formatter)', () {
    test('single-line rule is expanded to a block body', () {
      final List<CssTextEdit> edits = service.format('a{color:red}');
      expect(edits, hasLength(1));
      expect(edits.single.newText, 'a {\n    color: red\n}');
    });

    test('multi-line rule normalises indentation', () {
      final List<CssTextEdit> edits = service.format('a {\ncolor:red;\n}');
      expect(edits.single.newText, 'a {\n    color: red;\n}');
    });

    test('already formatted text is a no-op edit', () {
      const String text = 'a {\n    color: red;\n}';
      final List<CssTextEdit> edits = service.format(text);
      // Either no edit or an identity edit; applying must not change the text.
      expect(CssFormatter.applyEdits(text, edits), text);
    });

    test('formatRange only touches the requested lines', () {
      // Range formatting normalises the selected line's whitespace/content
      // without re-indenting relative to the enclosing rule when the range
      // does not include the rule's opening brace (upstream `_format` range
      // path). The edit is confined to line 2.
      const String text = 'a{\ncolor:red\n}';
      final List<CssTextEdit> edits =
          service.formatRange(text, Range(2, 1, 2, 10));
      expect(edits, hasLength(1));
      expect(edits.single.range.startLineNumber, 2);
      expect(edits.single.range.endLineNumber, 2);
      expect(edits.single.newText.trim(), 'color: red');
    });
  });

  group('document symbols', () {
    const String css = 'a { color: red; }\n'
        '@media screen { b { color: blue } }';

    test('hierarchical symbols nest rules under at-rules', () {
      final List<CssDocumentSymbol> symbols = service.documentSymbols(css);
      expect(symbols, hasLength(2));
      expect(symbols[0].name, 'a');
      expect(symbols[0].kind, CssSymbolKind.classKind);
      expect(symbols[0].children, isEmpty);
      expect(symbols[1].name, startsWith('@media'));
      expect(symbols[1].kind, CssSymbolKind.module);
      expect(symbols[1].children, hasLength(1));
      expect(symbols[1].children.single.name, 'b');
    });

    test('flat symbol informations list every rule in order', () {
      final List<CssSymbolInformation> flat = service.symbolInformations(css);
      expect(flat.map((CssSymbolInformation s) => s.name).toList(), <String>[
        'a',
        '@media screen',
        'b',
      ]);
    });

    test('selection range points at the selector text', () {
      final List<CssDocumentSymbol> symbols = service.documentSymbols(css);
      final CssDocumentSymbol first = symbols.first;
      expect(first.selectionRange.startLineNumber, 1);
      expect(first.selectionRange.startColumn, 1);
      expect(first.selectionRange.endColumn, 2);
    });

    test('empty document yields no symbols', () {
      expect(service.documentSymbols(''), isEmpty);
    });
  });

  group('folding ranges', () {
    test('multi-line block folds from brace line to closing brace', () {
      const String css = 'a {\n  color: red;\n}';
      final List<CssFoldingRange> ranges = service.foldingRanges(css);
      expect(ranges, hasLength(1));
      expect(ranges.single.startLine, 1);
      expect(ranges.single.endLine, 2);
      expect(ranges.single.kind, isNull); // block folds carry no kind upstream
    });

    test('multi-line block comment folds as comment kind', () {
      const String css = '/* c\n comment */\na { color: red; }';
      final List<CssFoldingRange> ranges = service.foldingRanges(css);
      final CssFoldingRange comment = ranges.firstWhere(
        (CssFoldingRange r) => r.kind == CssFoldingRangeKind.comment,
      );
      expect(comment.startLine, 1);
      expect(comment.endLine, 2);
    });

    test('#region ... #endregion folds as region kind', () {
      const String css = '/* #region */\na { color: red; }\n/* #endregion */';
      final List<CssFoldingRange> ranges = service.foldingRanges(css);
      expect(
        ranges.where((CssFoldingRange r) => r.kind == CssFoldingRangeKind.region),
        isNotEmpty,
      );
    });

    test('single-line block does not fold', () {
      expect(service.foldingRanges('a { color: red; }'), isEmpty);
    });
  });

  group('selection ranges', () {
    test('position inside a declaration yields an innermost chain', () {
      final List<CssSelectionRange> ranges =
          service.selectionRanges('a { color: red }', <Position>[
        const Position(1, 10),
      ]);
      expect(ranges, hasLength(1));
      expect(ranges.single.range.startLineNumber, 1);
    });
  });

  group('document colors', () {
    test('hex and rgb colors are detected with their ranges', () {
      final List<CssColorInformation> colors = service.documentColors(
        'a { color: #ff0000; background: rgb(0, 128, 0); }',
      );
      expect(colors, hasLength(2));
      expect(colors[0].color.red, closeTo(1.0, 1e-6));
      expect(colors[0].color.green, closeTo(0.0, 1e-6));
      expect(colors[1].color.green, closeTo(128 / 255, 1e-6));
    });

    test('named colors are resolved', () {
      final List<CssColorInformation> colors =
          service.documentColors('a { color: red; }');
      expect(colors, hasLength(1));
      expect(colors.single.color.red, closeTo(1.0, 1e-6));
    });

    test('color presentations offer hex and rgb forms', () {
      const CssColor color =
          CssColor(red: 1, green: 0, blue: 0, alpha: 1);
      final List<CssColorPresentation> presentations =
          service.colorPresentations(color, Range(1, 1, 1, 8));
      final List<String> labels =
          presentations.map((CssColorPresentation p) => p.label).toList();
      expect(labels, contains('#ff0000'));
      expect(labels, contains('rgb(255, 0, 0)'));
    });
  });

  group('parse result', () {
    test('parse exposes the AST and the full token stream', () {
      final CssParseResult result = service.parse('a { color: red; }');
      expect(result.stylesheet, isNotNull);
      expect(result.allTokens, isNotEmpty);
    });
  });
}
