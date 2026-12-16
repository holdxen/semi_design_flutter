// JSON/JSONC validation tests.
//
// Every expected diagnostic is either asserted explicitly from the upstream
// behavior captured in `reference/upstream_json_reference.json` or driven by
// that reference file (captured from vscode-json-languageservice 5.3.11).
// The assertions check full diagnostic records (range, severity, message,
// numeric code, source), not just "there is an error".

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'json_test_support.dart';

void main() {
  final JsonLanguageService jsonService = JsonLanguageService();
  final JsonLanguageService jsoncService =
      JsonLanguageService(languageId: 'jsonc');

  group('upstream reference: validation', () {
    for (final Map<String, dynamic> c in referenceSection('validation')) {
      final String name = c['name'] as String;
      test(name, () {
        final JsonLanguageService service = JsonLanguageService(
          languageId: c['languageId'] as String,
          diagnostics:
              diagnosticsOptionsFromJson(c['options'] as Map<String, dynamic>),
        );
        final List<Map<String, dynamic>> actual = <Map<String, dynamic>>[
          for (final JsonDiagnostic d in service.validate(c['text'] as String))
            diagnosticToJson(d),
        ];
        expect(actual, c['diagnostics']);
      });
    }
  });

  group('valid documents', () {
    test('valid object/array/scalars produce no diagnostics', () {
      const List<String> valid = <String>[
        '{"name": "demo", "version": 1, "ok": true, "nil": null}',
        '[1, "two", true, null, [], {}]',
        '42',
        '"hello"',
        '{}',
        '[]',
        '{"": 1}',
        '{"a": 1, "//": 2, "//": 3}',
        '{\n  "nested": {\n    "list": [1, 2, 3]\n  }\n}',
      ];
      for (final String text in valid) {
        expect(jsonService.validate(text), isEmpty, reason: text);
        expect(jsoncService.validate(text), isEmpty, reason: text);
      }
    });

    test('empty and whitespace-only documents produce no diagnostics', () {
      expect(jsonService.validate(''), isEmpty);
      expect(jsonService.validate('  \n\t\n'), isEmpty);
      expect(jsonService.validateMarkers(''), isEmpty);
    });

    test('top-level scalars are valid JSON values (not an object-only check)', () {
      expect(jsonService.validate('true'), isEmpty);
      expect(jsonService.validate('null'), isEmpty);
      expect(jsonService.validate('"text"'), isEmpty);
      expect(jsonService.validate('-12.5e3'), isEmpty);
    });
  });

  group('syntax errors', () {
    test('value expected', () {
      final List<JsonDiagnostic> diagnostics = jsonService.validate('{"a": }');
      expect(diagnostics, hasLength(1));
      final JsonDiagnostic d = diagnostics.single;
      expect(rangeList(d.range), <int>[1, 7, 1, 8]);
      expect(d.severity, MarkerSeverity.error);
      expect(d.message, 'Value expected');
      expect(d.code, JsonErrorCode.valueExpected);
      expect(d.source, 'json');
    });

    test('missing comma', () {
      final JsonDiagnostic d =
          jsonService.validate('{"a": 1 "b": 2}').single;
      expect(rangeList(d.range), <int>[1, 9, 1, 12]);
      expect(d.message, 'Expected comma');
      expect(d.code, JsonErrorCode.commaExpected);
      expect(d.severity, MarkerSeverity.error);
    });

    test('missing colon', () {
      final JsonDiagnostic d = jsonService.validate('{"a" 1}').single;
      expect(rangeList(d.range), <int>[1, 6, 1, 7]);
      expect(d.message, 'Colon expected');
      expect(d.code, JsonErrorCode.colonExpected);
    });

    test('unterminated object and array report the expected closer', () {
      final JsonDiagnostic object = jsonService.validate('{"a": 1').single;
      expect(object.message, 'Expected comma or closing brace');
      expect(object.code, JsonErrorCode.commaOrCloseBraceExpected);
      expect(rangeList(object.range), <int>[1, 7, 1, 8]);

      final JsonDiagnostic array = jsonService.validate('[1, 2').single;
      expect(array.message, 'Expected comma or closing bracket');
      expect(array.code, JsonErrorCode.commaOrCloseBracketExpected);
      expect(rangeList(array.range), <int>[1, 5, 1, 6]);
    });

    test('unterminated string reports both scan error and container error', () {
      final List<JsonDiagnostic> diagnostics =
          jsonService.validate('{"a": "x}');
      expect(diagnostics, hasLength(2));
      expect(diagnostics[0].message, 'Unexpected end of string.');
      expect(diagnostics[0].code, JsonErrorCode.unexpectedEndOfString);
      expect(rangeList(diagnostics[0].range), <int>[1, 7, 1, 10]);
      expect(diagnostics[1].message, 'Expected comma or closing brace');
      expect(diagnostics[1].code, JsonErrorCode.commaOrCloseBraceExpected);
      expect(rangeList(diagnostics[1].range), <int>[1, 9, 1, 10]);
    });

    test('trailing garbage and stray root comma', () {
      final JsonDiagnostic garbage = jsonService.validate('{"a":1} x').single;
      expect(garbage.message, 'End of file expected.');
      expect(garbage.code, JsonErrorCode.undefined);
      expect(rangeList(garbage.range), <int>[1, 9, 1, 10]);

      final JsonDiagnostic comma = jsonService.validate('{"a":1},').single;
      expect(comma.message, 'End of file expected.');
      expect(rangeList(comma.range), <int>[1, 8, 1, 9]);
    });

    test('string scan errors: escape, unicode and control characters', () {
      final JsonDiagnostic escape =
          jsonService.validate('{"a": "x\\q"}').single;
      expect(escape.message, 'Invalid escape character in string.');
      expect(escape.code, JsonErrorCode.invalidEscapeCharacter);
      expect(rangeList(escape.range), <int>[1, 7, 1, 12]);

      final JsonDiagnostic unicode =
          jsonService.validate('{"a": "x\\u12"}').single;
      expect(unicode.message, 'Invalid unicode sequence in string.');
      expect(unicode.code, JsonErrorCode.invalidUnicode);
      expect(rangeList(unicode.range), <int>[1, 7, 1, 14]);

      final JsonDiagnostic control =
          jsonService.validate('{"a": "x\u0001y"}').single;
      expect(
        control.message,
        'Invalid characters in string. Control characters must be escaped.',
      );
      expect(control.code, JsonErrorCode.invalidCharacter);
      expect(rangeList(control.range), <int>[1, 7, 1, 12]);
    });

    test('numbers: unexpected end and malformed layouts', () {
      final JsonDiagnostic dot = jsonService.validate('{"a": 1.}').single;
      expect(dot.message, 'Unexpected end of number.');
      expect(dot.code, JsonErrorCode.unexpectedEndOfNumber);
      expect(rangeList(dot.range), <int>[1, 7, 1, 9]);

      final JsonDiagnostic minus = jsonService.validate('{"a": -}').single;
      expect(minus.message, 'Value expected');
      expect(rangeList(minus.range), <int>[1, 7, 1, 8]);

      final JsonDiagnostic zero = jsonService.validate('{"a": 01}').single;
      expect(zero.message, 'Expected comma');
      expect(rangeList(zero.range), <int>[1, 8, 1, 9]);
    });

    test('unquoted and single-quoted keys', () {
      final JsonDiagnostic unquoted =
          jsonService.validate('{a: 1}').single;
      expect(unquoted.message, 'Property keys must be doublequoted');
      expect(unquoted.code, JsonErrorCode.propertyKeysMustBeDoublequoted);
      expect(rangeList(unquoted.range), <int>[1, 2, 1, 3]);

      final JsonDiagnostic single =
          jsonService.validate("{'a': 1}").single;
      expect(single.message, 'Property keys must be doublequoted');
      expect(rangeList(single.range), <int>[1, 2, 1, 5]);
    });

    test('extra comma in array is Value expected; extra comma in object is Property expected',
        () {
      final JsonDiagnostic array = jsonService.validate('[1,,2]').single;
      expect(array.message, 'Value expected');
      expect(array.code, JsonErrorCode.valueExpected);
      expect(rangeList(array.range), <int>[1, 4, 1, 5]);

      final JsonDiagnostic object =
          jsonService.validate('{"a":1,,"b":2}').single;
      expect(object.message, 'Property expected');
      expect(object.code, JsonErrorCode.propertyExpected);
      expect(rangeList(object.range), <int>[1, 8, 1, 9]);
    });
  });

  group('trailing commas and comments (JSON vs JSONC)', () {
    test('JSON reports trailing commas as errors; JSONC reports warnings', () {
      final List<JsonDiagnostic> strict =
          jsonService.validate('{"a": 1,}');
      expect(strict, hasLength(1));
      expect(strict.single.message, 'Trailing comma');
      expect(strict.single.code, JsonErrorCode.trailingComma);
      expect(strict.single.severity, MarkerSeverity.error);
      expect(strict.single.source, 'json');
      expect(rangeList(strict.single.range), <int>[1, 8, 1, 9]);

      final List<JsonDiagnostic> jsonc =
          jsoncService.validate('{"a": 1,}');
      expect(jsonc, hasLength(1));
      expect(jsonc.single.message, 'Trailing comma');
      expect(jsonc.single.severity, MarkerSeverity.warning);
      expect(jsonc.single.source, 'jsonc');
      expect(rangeList(jsonc.single.range), <int>[1, 8, 1, 9]);
    });

    test('trailing comma in an array, including CRLF and UTF-16 columns', () {
      final List<JsonDiagnostic> array =
          jsonService.validate('[1, 2, ]');
      expect(array.single.message, 'Trailing comma');
      expect(rangeList(array.single.range), <int>[1, 6, 1, 7]);

      final List<JsonDiagnostic> crlf =
          jsonService.validate('{\r\n  "a": 1,\r\n  "b": [2, 3,]\r\n}');
      expect(crlf, hasLength(1));
      expect(crlf.single.message, 'Trailing comma');
      expect(rangeList(crlf.single.range), <int>[3, 13, 3, 14]);

      final List<JsonDiagnostic> multiline = jsonService.validate(
        '{\n  "a": 1,\n  "b": [2, 3,]\n}',
      );
      expect(rangeList(multiline.single.range), <int>[3, 13, 3, 14]);
    });

    test('line and block comments are errors in JSON, ignored in JSONC', () {
      const List<String> commented = <String>[
        '// hi\n{"a": 1}',
        '/* c */ {"a": 1}',
        '{"a": 1} // tail',
        '[1, /* c */ 2]',
      ];
      for (final String text in commented) {
        final List<JsonDiagnostic> jsonDiagnostics =
            jsonService.validate(text);
        expect(jsonDiagnostics, hasLength(1), reason: text);
        expect(jsonDiagnostics.single.message,
            'Comments are not permitted in JSON.');
        expect(jsonDiagnostics.single.code,
            JsonErrorCode.commentNotPermitted);
        expect(jsonDiagnostics.single.severity, MarkerSeverity.error);
        // Upstream creates comment diagnostics without a source.
        expect(jsonDiagnostics.single.source, isNull);
        expect(jsoncService.validate(text), isEmpty, reason: text);
      }
    });

    test('comment ranges include the full // or /* */ token', () {
      final JsonDiagnostic line =
          jsonService.validate('// hi\n{"a": 1}').single;
      expect(rangeList(line.range), <int>[1, 1, 1, 6]);

      final JsonDiagnostic block =
          jsonService.validate('/* c */ {"a": 1}').single;
      expect(rangeList(block.range), <int>[1, 1, 1, 8]);

      final JsonDiagnostic tail =
          jsonService.validate('{"a": 1} // tail').single;
      expect(rangeList(tail.range), <int>[1, 10, 1, 17]);
    });

    test('options: comments severity overrides and allowComments/ignore', () {
      const String text = '// hi\n{"a": 1}';

      final List<JsonDiagnostic> warning = jsonService.validate(
        text,
        options: JsonDiagnosticsOptions.json.copyWith(
          comments: JsonSeverity.warning,
        ),
      );
      expect(warning.single.severity, MarkerSeverity.warning);
      expect(warning.single.code, JsonErrorCode.commentNotPermitted);

      expect(
        jsonService.validate(
          text,
          options: JsonDiagnosticsOptions.json.copyWith(
            comments: JsonSeverity.ignore,
          ),
        ),
        isEmpty,
      );

      // allowComments only applies when `comments` is unset.
      final List<JsonDiagnostic> disallowed = jsonService.validate(
        text,
        options: const JsonDiagnosticsOptions(
          allowComments: false,
          trailingCommas: JsonSeverity.error,
        ),
      );
      expect(disallowed, hasLength(1));
      expect(disallowed.single.severity, MarkerSeverity.error);
      expect(disallowed.single.message, 'Comments are not permitted in JSON.');

      // With comments unset and allowComments true, comments are tolerated.
      expect(
        jsonService.validate(
          text,
          options: const JsonDiagnosticsOptions(
            allowComments: true,
            trailingCommas: JsonSeverity.error,
          ),
        ),
        isEmpty,
      );
    });

    test('options: trailingCommas ignore/warning and validate false', () {
      const String text = '{"a": 1,}';
      expect(
        jsonService.validate(
          text,
          options: JsonDiagnosticsOptions.json.copyWith(
            trailingCommas: JsonSeverity.ignore,
          ),
        ),
        isEmpty,
      );
      final List<JsonDiagnostic> warning = jsonService.validate(
        text,
        options: JsonDiagnosticsOptions.json.copyWith(
          trailingCommas: JsonSeverity.warning,
        ),
      );
      expect(warning.single.severity, MarkerSeverity.warning);

      expect(
        jsonService.validate(
          '{"a": }',
          options: JsonDiagnosticsOptions.json.copyWith(validate: false),
        ),
        isEmpty,
      );
    });

    test('unterminated block comment: syntax error always, comment error only in JSON',
        () {
      final List<JsonDiagnostic> strict =
          jsonService.validate('{"a":1} /* x');
      expect(strict.map((JsonDiagnostic d) => d.message), <String>[
        'Unexpected end of comment.',
        'Comments are not permitted in JSON.',
      ]);
      expect(strict[0].code, JsonErrorCode.unexpectedEndOfComment);
      expect(rangeList(strict[0].range), <int>[1, 9, 1, 13]);
      expect(strict[1].source, isNull);

      final List<JsonDiagnostic> jsonc =
          jsoncService.validate('{"a":1} /* x');
      expect(jsonc, hasLength(1));
      expect(jsonc.single.message, 'Unexpected end of comment.');
      expect(jsonc.single.source, 'jsonc');
    });
  });

  group('duplicate keys', () {
    test('both duplicate keys get a warning, in upstream order', () {
      final List<JsonDiagnostic> diagnostics =
          jsonService.validate('{"a": 1, "a": 2}');
      expect(diagnostics, hasLength(2));
      expect(diagnostics[0].message, 'Duplicate object key');
      expect(diagnostics[0].code, JsonErrorCode.duplicateKey);
      expect(diagnostics[0].severity, MarkerSeverity.warning);
      expect(rangeList(diagnostics[0].range), <int>[1, 10, 1, 13]);
      expect(diagnostics[1].severity, MarkerSeverity.warning);
      expect(rangeList(diagnostics[1].range), <int>[1, 2, 1, 5]);
      // Duplicate keys are created via _errorAtRange, which carries the
      // document language id as source.
      expect(diagnostics[0].source, 'json');
      expect(jsoncService.validate('{"a": 1, "a": 2}').first.source, 'jsonc');
    });

    test('"//" keys are exempt from duplicate reporting (upstream convention)',
        () {
      expect(jsonService.validate('{"//": 1, "//": 2}'), isEmpty);
    });

    test('nested duplicate keys are reported per object', () {
      final List<JsonDiagnostic> diagnostics = jsonService.validate(
        '{"outer": {"k": 1, "k": 2}}',
      );
      expect(diagnostics, hasLength(2));
      for (final JsonDiagnostic d in diagnostics) {
        expect(d.message, 'Duplicate object key');
        expect(d.severity, MarkerSeverity.warning);
      }
    });
  });

  group('coordinates', () {
    test('emoji count as two UTF-16 columns (Monaco range units)', () {
      final List<JsonDiagnostic> diagnostics =
          jsonService.validate('{"😀": 1 "b": 2}');
      expect(diagnostics, hasLength(1));
      expect(diagnostics.single.message, 'Expected comma');
      // The key "😀" is 4 UTF-16 units incl. quotes; the `"b"` at column 10 is
      // reported by upstream at 1:10-1:13.
      expect(rangeList(diagnostics.single.range), <int>[1, 10, 1, 13]);
    });

    test('diagnostic ranges are 1-based and inclusive-exclusive like Monaco',
        () {
      final JsonDiagnostic d = jsonService.validate('{"a": 1,}').single;
      expect(d.range.startLineNumber, 1);
      expect(d.range.startColumn, 8);
      expect(d.range.endLineNumber, 1);
      expect(d.range.endColumn, 9);
    });
  });

  group('markers conversion', () {
    test('toMarkerData: numeric code becomes string, source/severity kept', () {
      final JsonDiagnostic d = jsonService.validate('{"a": }').single;
      final MarkerData marker = d.toMarkerData();
      expect(marker.range, d.range);
      expect(marker.severity, MarkerSeverity.error);
      expect(marker.message, 'Value expected');
      expect(marker.code, '516');
      expect(marker.source, 'json');
    });

    test('validateMarkers maps all diagnostics, including comment markers', () {
      final List<MarkerData> markers =
          jsonService.validateMarkers('// c\n{"a": 1,}');
      expect(markers, hasLength(2));
      expect(markers[0].message, 'Trailing comma');
      expect(markers[0].code, '519');
      expect(markers[0].source, 'json');
      expect(markers[1].message, 'Comments are not permitted in JSON.');
      expect(markers[1].code, '521');
      expect(markers[1].source, isNull);
    });

    test('JsonDiagnostic.copyWith can replace severity without losing code/source',
        () {
      final JsonDiagnostic original = jsonService.validate('{"a": 1,}').single;
      final JsonDiagnostic warning =
          original.copyWith(severity: MarkerSeverity.warning);
      expect(warning.severity, MarkerSeverity.warning);
      expect(warning.code, original.code);
      expect(warning.message, original.message);
      expect(warning.source, original.source);
      expect(warning.range, original.range);
    });
  });

  group('JsonDiagnosticsOptions', () {
    test('json and jsonc presets match Monaco and VS Code defaults', () {
      expect(JsonDiagnosticsOptions.json.validate, isTrue);
      expect(JsonDiagnosticsOptions.json.allowComments, isTrue);
      expect(JsonDiagnosticsOptions.json.comments, JsonSeverity.error);
      expect(JsonDiagnosticsOptions.json.trailingCommas, JsonSeverity.error);

      expect(JsonDiagnosticsOptions.jsonc.validate, isTrue);
      expect(JsonDiagnosticsOptions.jsonc.allowComments, isTrue);
      expect(JsonDiagnosticsOptions.jsonc.comments, JsonSeverity.ignore);
      expect(JsonDiagnosticsOptions.jsonc.trailingCommas, JsonSeverity.warning);
    });

    test('copyWith can clear comments/trailingCommas back to null', () {
      final JsonDiagnosticsOptions cleared =
          JsonDiagnosticsOptions.json.copyWith(
        comments: null,
        trailingCommas: null,
      );
      expect(cleared.comments, isNull);
      expect(cleared.trailingCommas, isNull);
      // `ignore` is preserved, not treated as "unset".
      final JsonDiagnosticsOptions keep =
          JsonDiagnosticsOptions.json.copyWith(comments: JsonSeverity.ignore);
      expect(keep.comments, JsonSeverity.ignore);
      expect(keep.trailingCommas, JsonSeverity.error);
    });

    test('error codes match upstream numeric ErrorCode values', () {
      expect(JsonErrorCode.undefined, 0);
      expect(JsonErrorCode.unexpectedEndOfComment, 257);
      expect(JsonErrorCode.unexpectedEndOfString, 258);
      expect(JsonErrorCode.unexpectedEndOfNumber, 259);
      expect(JsonErrorCode.invalidUnicode, 260);
      expect(JsonErrorCode.invalidEscapeCharacter, 261);
      expect(JsonErrorCode.invalidCharacter, 262);
      expect(JsonErrorCode.propertyExpected, 513);
      expect(JsonErrorCode.commaExpected, 514);
      expect(JsonErrorCode.colonExpected, 515);
      expect(JsonErrorCode.valueExpected, 516);
      expect(JsonErrorCode.commaOrCloseBracketExpected, 517);
      expect(JsonErrorCode.commaOrCloseBraceExpected, 518);
      expect(JsonErrorCode.trailingComma, 519);
      expect(JsonErrorCode.duplicateKey, 520);
      expect(JsonErrorCode.commentNotPermitted, 521);
      expect(JsonErrorCode.propertyKeysMustBeDoublequoted, 528);
    });
  });

  group('Range via existing types', () {
    test('diagnostic ranges are usable with existing Range helpers', () {
      final Range range = jsonService.validate('{"a": }').single.range;
      expect(Range.isEmpty(range), isFalse);
      expect(Range.containsPosition(range, const Position(1, 7)), isTrue);
    });
  });
}
