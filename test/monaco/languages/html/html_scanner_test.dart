// HTML scanner parity tests.
//
// Every case is the captured upstream token stream from
// `vscode-html-languageservice@5.2.0` (`createScanner`, both the default mode
// and the parser's `emitPseudoCloseTags: true` mode). Token type names,
// offsets, lengths, raw texts, token errors and the scanner state after each
// token must match exactly.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';

import 'html_test_support.dart';

void main() {
  final List<Map<String, dynamic>> scannerCases = referenceSection('scanner');

  group('HTML scanner matches upstream', () {
    for (final Map<String, dynamic> entry in scannerCases) {
      final String name = entry['name'] as String;
      final String text = entry['text'] as String;
      final bool emitPseudoCloseTags = entry['emitPseudoCloseTags'] as bool;
      test(name, () {
        final List<Map<String, dynamic>> actual = scanAll(
          text,
          emitPseudoCloseTags: emitPseudoCloseTags,
        );
        expectJsonEquals(actual, entry['tokens']);
      });
    }
  });

  group('HTML scanner state machine', () {
    test('script bodies become one Script token', () {
      final List<Map<String, dynamic>> tokens = scanAll(
        '<script>var x = 1;</script>',
      );
      expect(
        tokens.map((Map<String, dynamic> t) => t['type']),
        <String>[
          'StartTagOpen',
          'StartTag',
          'StartTagClose',
          'Script',
          'EndTagOpen',
          'EndTag',
          'EndTagClose',
        ],
      );
      expect(tokens[3]['text'], 'var x = 1;');
    });

    test('style bodies become one Styles token', () {
      final List<Map<String, dynamic>> tokens = scanAll(
        '<style>a { color: red; }</style>',
      );
      expect(tokens[3]['type'], 'Styles');
      expect(tokens[3]['text'], 'a { color: red; }');
    });

    test('attribute names lower-case internally but keep raw token text', () {
      final List<Map<String, dynamic>> tokens = scanAll(
        '<DIV CLASS="A">x</DIV>',
      );
      expect(tokens[1]['type'], 'StartTag');
      expect(tokens[1]['text'], 'DIV');
      final Map<String, dynamic> attribute = tokens
          .firstWhere((Map<String, dynamic> t) => t['type'] == 'AttributeName');
      expect(attribute['text'], 'CLASS');
    });

    test('pseudo close tags carry the upstream error message', () {
      final List<Map<String, dynamic>> tokens = scanAll(
        '<div <span>x</span>',
        emitPseudoCloseTags: true,
      );
      final Map<String, dynamic> pseudo = tokens[3];
      expect(pseudo['type'], 'StartTagClose');
      expect(pseudo['length'], 0);
      expect(pseudo['error'], 'Closing bracket missing.');
    });

    test('initial offset and initial state are honoured', () {
      final HtmlScanner scanner = HtmlScanner.create(
        'prefix<div>',
        initialOffset: 6,
      );
      final List<String> types = <String>[];
      HtmlTokenType token = scanner.scan();
      while (token != HtmlTokenType.eos) {
        types.add(token.typeName);
        token = scanner.scan();
      }
      expect(types, <String>[
        'StartTagOpen',
        'StartTag',
        'StartTagClose',
      ]);
    });

    test('token error strings are the six upstream scanner messages', () {
      final Set<String> errors = <String>{};
      for (final Map<String, dynamic> entry in scannerCases) {
        for (final Object? token in entry['tokens'] as List<dynamic>) {
          final Object? error = (token as Map<String, dynamic>)['error'];
          if (error != null) errors.add(error as String);
        }
      }
      expect(errors, <String>{
        'Tag name must directly follow the open bracket.',
        'End tag name expected.',
        'Closing bracket expected.',
        'Start tag name expected.',
        'Closing bracket missing.',
        'Unexpected character in tag.',
      });
    });
  });
}
