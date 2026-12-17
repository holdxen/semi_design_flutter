// HTML formatter tests.
//
// Reference parity: the `formatting` cases captured from
// `vscode-html-languageservice@5.2.0#format` (the Monaco HTML worker entry).
// Cases are tagged by the capture:
//   * `category: "parity"` — the conservative re-indenter must reproduce the
//     upstream `TextEdit` byte for byte (and the expanded range);
//   * `category: "deviation"` — js-beautify rewrites line structure / token
//     text / embedded code (documented in `html_formatter.dart`); the test
//     asserts the conservative contract instead: the same edit range, a
//     whitespace-only difference to the upstream result and to the input
//     (ignoring whitespace) and idempotence.
//
// The whitespace-only contract is the honest statement of what "conservative
// re-indenter" means: it never changes anything but whitespace and never
// reflows lines.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'html_test_support.dart';

String _stripWhitespace(String value) => value.replaceAll(RegExp(r'\s+'), '');

String _normalizeEol(String value) =>
    value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

void main() {
  final HtmlLanguageService service = HtmlLanguageService();

  group('formatting reference', () {
    for (final Map<String, dynamic> formattingCase
        in referenceSection('formatting')) {
      final String name = formattingCase['name'] as String;
      final String category = formattingCase['category'] as String;
      test('$name ($category)', () {
        final List<dynamic>? referenceRange =
            formattingCase['range'] as List<dynamic>?;
        final HtmlFormatOptions options = formatOptionsFromJson(
          formattingCase['options'] as Map<String, dynamic>,
        );
        final List<HtmlFormatEdit> edits = service.format(
          formattingCase['text'] as String,
          range: referenceRange == null
              ? null
              : Range(
                  referenceRange[0] as int,
                  referenceRange[1] as int,
                  referenceRange[2] as int,
                  referenceRange[3] as int,
                ),
          options: options,
        );
        expect(edits, hasLength(1));
        final List<Map<String, dynamic>> expected =
            (formattingCase['edits'] as List<dynamic>)
                .cast<Map<String, dynamic>>();
        expect(edits, hasLength(expected.length));
        final Map<String, dynamic> expectedEdit = expected.single;
        expect(
          rangeList(edits.single.range),
          expectedEdit['range'],
          reason: '$name edit range',
        );
        final String upstream = expectedEdit['newText'] as String;
        if (category == 'parity') {
          expect(edits.single.newText, upstream, reason: '$name newText');
        } else {
          expect(category, 'deviation', reason: '$name category');
          // Same characters, whitespace moved around: compared against both
          // the upstream result and the input.
          expect(
            _stripWhitespace(edits.single.newText),
            _stripWhitespace(upstream),
            reason: '$name vs upstream ignoring whitespace',
          );
          expect(
            _stripWhitespace(edits.single.newText),
            _stripWhitespace(_normalizeEol(formattingCase['text'] as String)),
            reason: '$name vs input ignoring whitespace',
          );
          // A conservative reformat is a fixed point.
          final List<HtmlFormatEdit> again = service.format(
            edits.single.newText,
            range: null,
            options: options,
          );
          expect(again.single.newText, edits.single.newText, reason: '$name idempotent');
        }
      });
    }
  });

  group('formatting option surface', () {
    test('insertSpaces false uses one tab per level', () {
      final List<HtmlFormatEdit> edits = service.format(
        '<div>\n<span>x</span>\n</div>',
        options: const HtmlFormatOptions(tabSize: 4, insertSpaces: false),
      );
      expect(edits.single.newText, '<div>\n\t<span>x</span>\n</div>');
    });

    test('endWithNewline only appends when the range reaches the document end',
        () {
      final List<HtmlFormatEdit> atEnd = service.format(
        '<div>\n<span>x</span>\n</div>',
        options: const HtmlFormatOptions(endWithNewline: true),
      );
      expect(atEnd.single.newText, endsWith('</div>\n'));
      final List<HtmlFormatEdit> inMiddle = service.format(
        '<div>\n<span>x</span>\n</div>',
        range: Range(1, 1, 4, 1),
        options: const HtmlFormatOptions(endWithNewline: true),
      );
      expect(inMiddle.single.newText, startsWith('<div>\n'));
      expect(inMiddle.single.newText, endsWith('\n'));
    });

    test('indentEmptyLines indents blank lines with their nesting level', () {
      final List<HtmlFormatEdit> edits = service.format(
        '<div>\n\n<span>x</span>\n</div>',
        options: const HtmlFormatOptions(
          tabSize: 2,
          insertSpaces: true,
          indentEmptyLines: true,
        ),
      );
      expect(edits.single.newText, '<div>\n  \n  <span>x</span>\n</div>');
    });

    test('blank lines stay empty by default', () {
      final List<HtmlFormatEdit> edits = service.format(
        '<div>\n\n<span>x</span>\n</div>',
        options: const HtmlFormatOptions(tabSize: 2, insertSpaces: true),
      );
      expect(edits.single.newText, '<div>\n\n  <span>x</span>\n</div>');
    });

    test('formatting an empty document yields an empty edit', () {
      final List<HtmlFormatEdit> edits = service.format('');
      expect(edits, hasLength(1));
      expect(edits.single.newText, '');
      expect(rangeList(edits.single.range), <int>[1, 1, 1, 1]);
    });

    test('a range starting inside a start tag is returned unchanged', () {
      final List<HtmlFormatEdit> edits = service.format(
        '<div class="a">x</div>',
        range: Range(1, 6, 1, 15),
      );
      expect(edits.single.newText, 'class="a"');
      expect(rangeList(edits.single.range), <int>[1, 6, 1, 15]);
    });

    test('leading/trailing whitespace is trimmed like upstream', () {
      final List<HtmlFormatEdit> edits = service.format(
        '   <div>\n<span>x</span>\n</div>   \n\n',
        options: const HtmlFormatOptions(tabSize: 2, insertSpaces: true),
      );
      expect(edits.single.newText, '<div>\n  <span>x</span>\n</div>');
    });

    test('lines are never joined or split', () {
      final List<HtmlFormatEdit> edits = service.format(
        '<div><div><span>x</span></div></div>',
      );
      expect(edits.single.newText.split('\n'), hasLength(1));
      expect(
        service
            .format('<p>a</p><p>b</p>')
            .single
            .newText
            .split('\n'),
        hasLength(1),
      );
    });

    test('pre content lines keep their exact whitespace', () {
      final List<HtmlFormatEdit> edits = service.format(
        '<div>\n<pre>a\n   b\n</pre>\n</div>',
        options: const HtmlFormatOptions(tabSize: 2, insertSpaces: true),
      );
      expect(edits.single.newText, '<div>\n  <pre>a\n   b\n</pre>\n</div>');
    });

    test('position helper: formatting uses 1-based ranges', () {
      final HtmlTextDocument document = HtmlTextDocument('ab\ncd');
      expect(document.positionAt(0), const Position(1, 1));
      expect(document.positionAt(3), const Position(2, 1));
    });
  });
}
