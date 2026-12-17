// HTML offset/position helper parity tests.
//
// `HtmlTextDocument` mirrors `vscode-languageserver-textdocument`
// (`positionAt` / `offsetAt` / `lineCount`), the helper every upstream HTML
// feature uses. The reference records offsets and 1-based positions for every
// boundary of a few documents (including CRLF, trailing newlines and emoji).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'html_test_support.dart';

void main() {
  final List<Map<String, dynamic>> offsetCases = referenceSection('offsets');

  group('HtmlTextDocument matches upstream TextDocument', () {
    for (final Map<String, dynamic> entry in offsetCases) {
      final String name = entry['name'] as String;
      final String text = entry['text'] as String;
      test(name, () {
        final HtmlTextDocument document = HtmlTextDocument(text);
        expect(document.lineCount, entry['lineCount']);
        final List<Map<String, dynamic>> actual =
            <Map<String, dynamic>>[
              for (final Object? position
                  in entry['positions'] as List<dynamic>)
                <String, dynamic>{
                  'offset': (position as Map<String, dynamic>)['offset'],
                  'position': <int>[
                    document
                        .positionAt(position['offset'] as int)
                        .lineNumber,
                    document
                        .positionAt(position['offset'] as int)
                        .column,
                  ],
                },
            ];
        expectJsonEquals(actual, entry['positions']);
      });
    }
  });

  group('HtmlTextDocument helpers', () {
    test('offsetAt clamps to the document', () {
      final HtmlTextDocument document = HtmlTextDocument('ab\ncd');
      expect(document.offsetAt(const Position(1, 1)), 0);
      expect(document.offsetAt(const Position(2, 1)), 3);
      expect(document.offsetAt(const Position(9, 1)), 5);
      expect(document.offsetAt(const Position(1, 99)), 3);
    });

    test('lineStartOffset and lineEndOffset', () {
      final HtmlTextDocument document = HtmlTextDocument('ab\ncd');
      expect(document.lineStartOffset(1), 0);
      expect(document.lineStartOffset(2), 3);
      expect(document.lineEndOffset(1), 2);
      expect(document.lineEndOffset(2), 5);
      expect(document.lineEndOffset(9), 5);
    });

    test('length and text are exposed', () {
      final HtmlTextDocument document = HtmlTextDocument('<p>x</p>');
      expect(document.length, 8);
      expect(document.text, '<p>x</p>');
    });
  });
}
