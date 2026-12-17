// CSS formatter tests: document/range formatting parity with upstream
// (`vscode-css-languageservice` `cssFormatter.js` + bundled beautify-css).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';

import 'css_test_support.dart';

void main() {
  final CssLanguageService service = CssLanguageService();

  group('upstream formatting parity', () {
    for (final Map<String, dynamic> entry in referenceSection('formatting')) {
      final String name = entry['name'] as String;
      final String text = entry['text'] as String;
      final Map<String, dynamic> optionsJson =
          (entry['options'] as Map<String, dynamic>);
      final List<Map<String, dynamic>> expected =
          (entry['edits'] as List<dynamic>).cast<Map<String, dynamic>>();
      test(name, () {
        final CssFormattingOptions options = cssFormattingOptionsFromJson(
          optionsJson,
        );
        final List<CssTextEdit> actual = service.format(text, options: options);
        expectJsonEquals(
          <Map<String, dynamic>>[
            for (final CssTextEdit edit in actual)
              <String, dynamic>{
                'range': rangeList(edit.range),
                'newText': edit.newText,
              },
          ],
          expected,
          reason: 'formatting/$name',
        );
      });
    }
  });

  group('upstream range formatting parity', () {
    for (final Map<String, dynamic> entry in referenceSection('rangeFormatting')) {
      final String name = entry['name'] as String;
      final String text = entry['text'] as String;
      final List<int> range = (entry['range'] as List<dynamic>).cast<int>();
      final Map<String, dynamic> optionsJson =
          (entry['options'] as Map<String, dynamic>);
      final List<Map<String, dynamic>> expected =
          (entry['edits'] as List<dynamic>).cast<Map<String, dynamic>>();
      test(name, () {
        final CssFormattingOptions options = cssFormattingOptionsFromJson(
          optionsJson,
        );
        final List<CssTextEdit> actual = service.formatRange(
          text,
          rangeFromJson(range),
          options: options,
        );
        expectJsonEquals(
          <Map<String, dynamic>>[
            for (final CssTextEdit edit in actual)
              <String, dynamic>{
                'range': rangeList(edit.range),
                'newText': edit.newText,
              },
          ],
          expected,
          reason: 'rangeFormatting/$name',
        );
      });
    }
  });

  group('formatting properties', () {
    test('applyEdits reduces the single edit to the formatted document', () {
      const String text = 'a{color:red;background:blue}b{margin:0}';
      final CssFormattingOptions options = const CssFormattingOptions(
        tabSize: 2,
        insertSpaces: true,
      );
      final List<CssTextEdit> edits = service.format(text, options: options);
      expect(edits, hasLength(1));
      expect(
        CssFormatter.applyEdits(text, edits),
        'a {\n  color: red;\n  background: blue\n}\n\nb {\n  margin: 0\n}',
      );
    });

    test('strings and comments keep their contents', () {
      const String text = 'a {\n'
          '  content: "a  b; c}";\n'
          '  /* keep   this; } */\n'
          '  font-family: \'x  y\';\n'
          '}\n';
      const CssFormattingOptions options = CssFormattingOptions(
        tabSize: 2,
        insertSpaces: true,
      );
      final String formatted = CssFormatter.applyEdits(
        text,
        service.format(text, options: options),
      );
      expect(formatted, contains('"a  b; c}"'));
      expect(formatted, contains("'x  y'"));
      expect(formatted, contains('/* keep   this; } */'));
    });

    test('formatted output is stable when formatted again', () {
      const String text = 'a{color:red;background:blue}'
          '@media screen and (min-width:600px){b{margin:0}}';
      const CssFormattingOptions options = CssFormattingOptions(
        tabSize: 2,
        insertSpaces: true,
      );
      final String once = CssFormatter.applyEdits(
        text,
        service.format(text, options: options),
      );
      final String twice = CssFormatter.applyEdits(
        once,
        service.format(once, options: options),
      );
      expect(twice, once);
    });

    test('empty document formats to an empty edit result containing empty text', () {
      final List<CssTextEdit> edits = service.format('');
      expect(edits, hasLength(1));
      expect(edits.single.newText, '');
      expect(rangeList(edits.single.range), <int>[1, 1, 1, 1]);
    });

    test('tabSize and insertSpaces control indentation', () {
      final List<CssTextEdit> tabs = service.format(
        'a{color:red}',
        options: const CssFormattingOptions(
          tabSize: 4,
          insertSpaces: false,
        ),
      );
      expect(tabs.single.newText, 'a {\n\tcolor: red\n}');
      final List<CssTextEdit> spaces = service.format(
        'a{color:red}',
        options: const CssFormattingOptions(
          tabSize: 4,
          insertSpaces: true,
        ),
      );
      expect(spaces.single.newText, 'a {\n    color: red\n}');
    });
  });
}
