// JSON/JSONC formatting tests.
//
// Expectations come from captured upstream `vscode-json-languageservice.format`
// (= `jsonc-parser` `format`) output in
// `reference/upstream_json_reference.json`, plus explicit assertions for
// indentation, key-order/string preservation, EOL handling, selection
// formatting and invalid input.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'json_test_support.dart';

JsonFormattingOptions _optionsFromJson(Map<String, dynamic> json) {
  return JsonFormattingOptions(
    tabSize: json['tabSize'] as int,
    insertSpaces: json['insertSpaces'] as bool,
    insertFinalNewline: json['insertFinalNewline'] as bool,
    keepLines: json['keepLines'] as bool,
  );
}

String _apply(String text, List<JsonTextEdit> edits) =>
    JsonFormatter.applyEdits(text, edits);

void main() {
  final JsonLanguageService service = JsonLanguageService();

  group('upstream reference: formatting', () {
    for (final Map<String, dynamic> f in referenceSection('formatting')) {
      test(f['name'] as String, () {
        final String text = f['text'] as String;
        final JsonFormattingOptions options =
            _optionsFromJson(f['options'] as Map<String, dynamic>);
        final List<JsonTextEdit> edits = f['range'] == null
            ? JsonFormatter.format(text, options: options)
            : JsonFormatter.formatRange(
                text,
                rangeFromJson(f['range'] as List<dynamic>),
                options: options,
              );
        final List<Map<String, dynamic>> actualEdits = <Map<String, dynamic>>[
          for (final JsonTextEdit edit in edits)
            <String, dynamic>{
              'range': rangeList(edit.range),
              'newText': edit.newText,
            },
        ];
        expect(actualEdits, f['edits']);
        expect(_apply(text, edits), f['result']);
      });
    }
  });

  group('formatting behavior', () {
    test('indents containers/commas and keeps key order', () {
      final List<JsonTextEdit> edits = service.format(
        '{"z":1,"a":2,"m":3}',
        options: const JsonFormattingOptions(tabSize: 2),
      );
      expect(
        _apply('{"z":1,"a":2,"m":3}', edits),
        '{\n  "z": 1,\n  "a": 2,\n  "m": 3\n}',
      );
    });

    test('never rewrites string contents, escapes, unicode or key order', () {
      const String text =
          '{"quote":"a,b:c { [ ] }","escaped":"x\\"y","unicode":"\\u00e9","url":"http://x/y"}';
      final String result = _apply(
        text,
        service.format(
          text,
          options: const JsonFormattingOptions(tabSize: 2),
        ),
      );
      expect(
        result,
        '{\n'
        '  "quote": "a,b:c { [ ] }",\n'
        '  "escaped": "x\\"y",\n'
        '  "unicode": "\\u00e9",\n'
        '  "url": "http://x/y"\n'
        '}',
      );
      // The string tokens are byte-for-byte present in the output.
      expect(result, contains('"a,b:c { [ ] }"'));
      expect(result, contains('"x\\"y"'));
      expect(result, contains('"\\u00e9"'));
      expect(result, contains('"http://x/y"'));
    });

    test('indentation options: tabSize and insertSpaces=false (tabs)', () {
      const String text = '{"a":1,"b":[2,3]}';
      expect(
        _apply(
          text,
          service.format(
            text,
            options: const JsonFormattingOptions(tabSize: 4),
          ),
        ),
        '{\n    "a": 1,\n    "b": [\n        2,\n        3\n    ]\n}',
      );
      expect(
        _apply(
          text,
          service.format(
            text,
            options: const JsonFormattingOptions(
              tabSize: 4,
              insertSpaces: false,
            ),
          ),
        ),
        '{\n\t"a": 1,\n\t"b": [\n\t\t2,\n\t\t3\n\t]\n}',
      );
    });

    test('preserves CRLF line endings', () {
      const String text = '{\r\n"a":1,\r\n"b":[1,2]\r\n}';
      final String result = _apply(
        text,
        service.format(
          text,
          options: const JsonFormattingOptions(tabSize: 2),
        ),
      );
      expect(
        result,
        '{\r\n  "a": 1,\r\n  "b": [\r\n    1,\r\n    2\r\n  ]\r\n}',
      );
      expect(result.replaceAll('\r\n', ''), isNot(contains('\n')));
      expect(result.replaceAll('\r\n', ''), isNot(contains('\r')));
    });

    test('already formatted document produces no edits', () {
      const String formatted = '{\n  "a": 1,\n  "b": [\n    2,\n    3\n  ]\n}';
      expect(
        service.format(
          formatted,
          options: const JsonFormattingOptions(tabSize: 2),
        ),
        isEmpty,
      );
      // Also without a trailing newline (default insertFinalNewline=false).
      const String withNewline = '{\n  "a": 1\n}\n';
      expect(
        service.format(
          withNewline,
          options: const JsonFormattingOptions(tabSize: 2),
        ),
        hasLength(1),
      );
      expect(
        _apply(
          withNewline,
          service.format(
            withNewline,
            options: const JsonFormattingOptions(tabSize: 2),
          ),
        ),
        '{\n  "a": 1\n}',
      );
    });

    test('insertFinalNewline adds one newline and removes extras', () {
      const JsonFormattingOptions options = JsonFormattingOptions(
        tabSize: 2,
        insertFinalNewline: true,
      );
      expect(
        _apply('{"a":1}', service.format('{"a":1}', options: options)),
        '{\n  "a": 1\n}\n',
      );
      expect(
        _apply('{"a":1}\n', service.format('{"a":1}\n', options: options)),
        '{\n  "a": 1\n}\n',
      );
      // A document with no tokens stays untouched (upstream firstToken==EOF).
      expect(service.format('   ', options: options), isEmpty);
      expect(service.format('', options: options), isEmpty);
      expect(_apply('{}\n', service.format('{}\n', options: options)), '{}\n');
    });

    test('empty/whitespace/empty containers are left untouched', () {
      for (final String text in <String>['', '   ', '{}', '[]']) {
        expect(service.format(text), isEmpty, reason: text);
      }
      // Whitespace *inside* an empty container is collapsed by upstream.
      expect(
        _apply(
          '{ }',
          service.format(
            '{ }',
            options: const JsonFormattingOptions(tabSize: 2),
          ),
        ),
        '{}',
      );
      expect(
        _apply(
          '[ ]',
          service.format(
            '[ ]',
            options: const JsonFormattingOptions(tabSize: 2),
          ),
        ),
        '[]',
      );
    });

    test('trailing commas are preserved (formatter does not validate)', () {
      const String text = '{"a": 1, "b": [2, 3,]}';
      final String result = _apply(
        text,
        service.format(
          text,
          options: const JsonFormattingOptions(tabSize: 2),
        ),
      );
      expect(
        result,
        '{\n  "a": 1,\n  "b": [\n    2,\n    3,\n  ]\n}',
      );
      // Comma count is unchanged by formatting.
      expect(','.allMatches(result).length, ','.allMatches(text).length);
    });

    test('keepLines preserves existing line breaks where possible', () {
      const String text = '{"a":1,\n"b":[2,3]}';
      final String result = _apply(
        text,
        service.format(
          text,
          options: const JsonFormattingOptions(tabSize: 2, keepLines: true),
        ),
      );
      expect(result, '{ "a": 1,\n  "b": [ 2, 3 ] }');
    });

    test('invalid token stops later edits but keeps earlier ones', () {
      const String text = '{"a": }';
      final List<JsonTextEdit> edits = service.format(
        text,
        options: const JsonFormattingOptions(tabSize: 2),
      );
      expect(_apply(text, edits), '{\n  "a":\n}');
      expect(edits, hasLength(2));
    });

    test('unclosed container still formats what it can', () {
      const String text = '{"a": [1, 2';
      final String result = _apply(
        text,
        service.format(
          text,
          options: const JsonFormattingOptions(tabSize: 2),
        ),
      );
      expect(result, '{\n  "a": [\n    1,\n    2');
    });
  });

  group('range formatting', () {
    test('only touches lines overlapping the requested range', () {
      const String text = '{\n"a":1,\n"b":{"c":2},\n"d":4\n}';
      final List<JsonTextEdit> edits = service.formatRange(
        text,
        Range(2, 1, 2, 7),
        options: const JsonFormattingOptions(tabSize: 2),
      );
      expect(
        edits.map((JsonTextEdit e) => rangeList(e.range)),
        <List<int>>[
          <int>[2, 5, 2, 5],
        ],
      );
      expect(
        _apply(text, edits),
        '{\n"a": 1,\n"b":{"c":2},\n"d":4\n}',
      );
    });

    test('range in already formatted text produces no edits', () {
      const String text = '{\n  "a": 1,\n  "b": 2\n}';
      expect(
        service.formatRange(
          text,
          Range(2, 1, 2, 10),
          options: const JsonFormattingOptions(tabSize: 2),
        ),
        isEmpty,
      );
    });

    test('range expands to full lines and preserves the line indent level', () {
      const String text = '{\n  "a": {\n    "b": 1,\n    "c": [1, 2]\n  }\n}';
      final String result = _apply(
        text,
        service.formatRange(
          text,
          Range(3, 1, 4, 16),
          options: const JsonFormattingOptions(tabSize: 2),
        ),
      );
      // Line 3 is already formatted; line 4 splits the array inside the
      // existing 4-space level (`initialIndentLevel` = 2).
      expect(
        result,
        '{\n  "a": {\n    "b": 1,\n    "c": [\n      1,\n      2\n    ]\n  }\n}',
      );
    });

    test('range formatting does not modify lines outside the range', () {
      const String text = '{\n"a":1,\n"b":{"c":2}\n}';
      final List<JsonTextEdit> edits = service.formatRange(
        text,
        Range(2, 1, 2, 7),
        options: const JsonFormattingOptions(tabSize: 2),
      );
      expect(_apply(text, edits), '{\n"a": 1,\n"b":{"c":2}\n}');
      // Line 3 remains exactly as written.
      expect(_apply(text, edits).split('\n')[2], '"b":{"c":2}');
    });
  });

  group('applyEdits', () {
    test('applies edits in reverse offset order and returns text unchanged for no edits',
        () {
      expect(JsonFormatter.applyEdits('abc', const <JsonTextEdit>[]), 'abc');
      final List<JsonTextEdit> edits = service.format(
        '{"a":1}',
        options: const JsonFormattingOptions(tabSize: 2),
      );
      expect(_apply('{"a":1}', edits), '{\n  "a": 1\n}');
      // Re-applying to already formatted text is a no-op.
      expect(
        JsonFormatter.applyEdits('{\n  "a": 1\n}', const <JsonTextEdit>[]),
        '{\n  "a": 1\n}',
      );
    });
  });
}
