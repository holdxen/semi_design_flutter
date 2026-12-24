// SCSS / LESS formatting parity (wave153).
//
// Upstream `vscode-css-languageservice@6.2.14` exposes the same `format`
// function from `getCSSLanguageService`, `getSCSSLanguageService` and
// `getLESSLanguageService` (`services/cssFormatter.js` + bundled
// `beautify-css.js`; formatting never looks at the parsed stylesheet). VS
// Code's css-language-features client registers the formatter for the
// `['css','scss','less']` document selector. The port's language services
// delegate to the same `CssFormatter` for all three language ids, so SCSS /
// LESS formatting was never a functional gap — only the oracle had CSS
// fixtures. The SCSS/LESS fixtures are captured by
// `tools/capture_scss_less_formatting.mjs` into
// `reference/upstream_scss_less_formatting_reference.json`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'css_test_support.dart';

const String _referencePath =
    'test/monaco/languages/css/reference/'
    'upstream_scss_less_formatting_reference.json';

Map<String, dynamic> _loadReference() {
  return jsonDecode(File(_referencePath).readAsStringSync())
      as Map<String, dynamic>;
}

List<Map<String, dynamic>> _section(String name) {
  return (_loadReference()[name] as List<dynamic>)
      .cast<Map<String, dynamic>>();
}

List<Map<String, dynamic>> _editsToJson(List<CssTextEdit> edits) {
  return <Map<String, dynamic>>[
    for (final CssTextEdit edit in edits)
      <String, dynamic>{
        'range': rangeList(edit.range),
        'newText': edit.newText,
      },
  ];
}

void main() {
  group('upstream SCSS/LESS formatting parity', () {
    for (final Map<String, dynamic> entry in _section('formatting')) {
      final String name = entry['name'] as String;
      final String language = entry['language'] as String;
      final String text = entry['text'] as String;
      final CssFormattingOptions options = cssFormattingOptionsFromJson(
        entry['options'] as Map<String, dynamic>,
      );
      final List<Map<String, dynamic>> expected =
          (entry['edits'] as List<dynamic>).cast<Map<String, dynamic>>();
      test('$language/$name', () {
        final CssLanguageService service = CssLanguageService(
          languageId: language,
        );
        expectJsonEquals(
          _editsToJson(service.format(text, options: options)),
          expected,
          reason: 'formatting/$name',
        );
      });
    }
  });

  group('upstream SCSS/LESS range formatting parity', () {
    for (final Map<String, dynamic> entry in _section('rangeFormatting')) {
      final String name = entry['name'] as String;
      final String language = entry['language'] as String;
      final String text = entry['text'] as String;
      final List<int> range = (entry['range'] as List<dynamic>).cast<int>();
      final CssFormattingOptions options = cssFormattingOptionsFromJson(
        entry['options'] as Map<String, dynamic>,
      );
      final List<Map<String, dynamic>> expected =
          (entry['edits'] as List<dynamic>).cast<Map<String, dynamic>>();
      test('$language/$name', () {
        final CssLanguageService service = CssLanguageService(
          languageId: language,
        );
        expectJsonEquals(
          _editsToJson(
            service.formatRange(
              text,
              rangeFromJson(range),
              options: options,
            ),
          ),
          expected,
          reason: 'rangeFormatting/$name',
        );
      });
    }
  });

  group('shared formatter across css/scss/less', () {
    const CssFormattingOptions options = CssFormattingOptions(
      tabSize: 2,
      insertSpaces: true,
    );
    const String text = 'a{color:red;background:blue}';

    test('all three language services produce the same edits', () {
      final List<CssTextEdit> css = CssLanguageService(languageId: 'css')
          .format(text, options: options);
      final List<CssTextEdit> scss = CssLanguageService(languageId: 'scss')
          .format(text, options: options);
      final List<CssTextEdit> less = CssLanguageService(languageId: 'less')
          .format(text, options: options);
      expectJsonEquals(_editsToJson(scss), _editsToJson(css));
      expectJsonEquals(_editsToJson(less), _editsToJson(css));
      expect(
        CssFormatter.applyEdits(text, scss),
        'a {\n  color: red;\n  background: blue\n}',
      );
    });

    test('scss/less formatting ignores the language-specific parser', () {
      // SCSS-only syntax (variables, interpolation, nested rule) formats with
      // the CSS beautifier rules; the language service never parses it.
      const String scssText = r'$p:red;.a{color:$p;.b{margin:0}}';
      final String scssOut = CssFormatter.applyEdits(
        scssText,
        CssLanguageService(languageId: 'less').format(
          scssText,
          options: options,
        ),
      );
      expect(
        scssOut,
        '\$p: red;\n\n.a {\n  color: \$p;\n\n  .b {\n    margin: 0\n  }\n}',
      );
      final String lessOut = CssFormatter.applyEdits(
        '@p:red;.a{color:@p;.b{margin:0}}',
        CssLanguageService(languageId: 'scss').format(
          '@p:red;.a{color:@p;.b{margin:0}}',
          options: options,
        ),
      );
      expect(
        lessOut,
        '@p: red;\n\n.a {\n  color: @p;\n\n  .b {\n    margin: 0\n  }\n}',
      );
    });

    test('formatting ranges with the scss/less services works too', () {
      const String text = '@mixin m(\$a) {\n  color: \$a;\n}\n.a { @include m(red); }\n';
      final CssLanguageService scss = CssLanguageService(languageId: 'scss');
      final List<CssTextEdit> edits = scss.formatRange(
        text,
        Range(2, 3, 2, 13),
        options: options,
      );
      expect(edits, hasLength(1));
      expect(edits.single.range, Range(2, 1, 2, 13));
      expect(edits.single.newText, '  color: \$a;');
    });
  });

  group('formatting providers for scss and less', () {
    CancellationToken activeToken() => CancellationTokenSource().token;

    test('CssFormattingProvider formats SCSS documents', () async {
      final CssFormattingProvider provider = CssFormattingProvider(
        CssLanguageService(languageId: 'scss'),
        options: const CssFormattingOptions(tabSize: 2, insertSpaces: true),
      );
      final Document model = Document.create(r'$p:red;.a{color:$p}');
      final List<MonacoTextEdit>? edits = await provider
          .provideDocumentFormattingEdits(model, activeToken());
      expect(edits, isNotNull);
      expect(edits!.single.newText, '\$p: red;\n\n.a {\n  color: \$p\n}');
    });

    test('CssFormattingProvider formats LESS documents', () async {
      final CssFormattingProvider provider = CssFormattingProvider(
        CssLanguageService(languageId: 'less'),
        options: const CssFormattingOptions(tabSize: 2, insertSpaces: true),
      );
      final Document model = Document.create('@p:red;.a{color:@p}');
      final List<MonacoTextEdit>? edits = await provider
          .provideDocumentFormattingEdits(model, activeToken());
      expect(edits, isNotNull);
      expect(edits!.single.newText, '@p: red;\n\n.a {\n  color: @p\n}');
    });

    test('CssRangeFormattingProvider formats SCSS ranges', () async {
      final CssRangeFormattingProvider provider = CssRangeFormattingProvider(
        CssLanguageService(languageId: 'scss'),
        options: const CssFormattingOptions(tabSize: 2, insertSpaces: true),
      );
      const String text = '.a {\n  color: \$p;\n  background: blue;\n}\n';
      final List<MonacoTextEdit>? edits = await provider
          .provideDocumentRangeFormattingEdits(
            Document.create(text),
            Range(2, 3, 2, 12),
            activeToken(),
          );
      expect(edits, isNotNull);
      expect(edits, hasLength(1));
      expect(edits!.single.range, Range(2, 1, 2, 12));
      expect(edits.single.newText, '  color: \$p');
    });

    test('CssRangeFormattingProvider formats LESS ranges', () async {
      final CssRangeFormattingProvider provider = CssRangeFormattingProvider(
        CssLanguageService(languageId: 'less'),
        options: const CssFormattingOptions(tabSize: 2, insertSpaces: true),
      );
      const String text = '.a {\n  color: @p;\n  background: blue;\n}\n';
      final List<MonacoTextEdit>? edits = await provider
          .provideDocumentRangeFormattingEdits(
            Document.create(text),
            Range(2, 3, 2, 12),
            activeToken(),
          );
      expect(edits, isNotNull);
      expect(edits, hasLength(1));
      expect(edits!.single.range, Range(2, 1, 2, 12));
      expect(edits.single.newText, '  color: @p');
    });

    test('scss/less document formatting providers respect cancellation',
        () async {
      final CancellationTokenSource source = CancellationTokenSource()..cancel();
      for (final String language in <String>['scss', 'less']) {
        final CssLanguageService service = CssLanguageService(
          languageId: language,
        );
        expect(
          await CssFormattingProvider(service)
              .provideDocumentFormattingEdits(
                Document.create('.a{color:red}'),
                source.token,
              ),
          isNull,
        );
        expect(
          await CssRangeFormattingProvider(service)
              .provideDocumentRangeFormattingEdits(
                Document.create('.a{color:red}'),
                Range(1, 1, 1, 2),
                source.token,
              ),
          isNull,
        );
      }
    });
  });
}
