// Dev-only comparison of the Dart JSON core against the captured upstream
// reference. Not a test (name does not end in `_test.dart`); run manually:
//   dart run test/monaco/languages/json/tools/compare_reference.dart
//
// Prints every mismatch; exits non-zero when any case differs. The actual
// regression suite is `test/monaco/languages/json/*_test.dart`.

import 'dart:convert';
import 'dart:io';

import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

List<int> rangeList(Range r) => <int>[
      r.startLineNumber,
      r.startColumn,
      r.endLineNumber,
      r.endColumn,
    ];

Range rangeFrom(List<dynamic> v) =>
    Range(v[0] as int, v[1] as int, v[2] as int, v[3] as int);

JsonDiagnosticsOptions optionsFrom(Map<String, dynamic> o) {
  return JsonDiagnosticsOptions(
    validate: o['validate'] as bool,
    allowComments: o['allowComments'] as bool,
    comments: o['comments'] == null
        ? null
        : JsonSeverity.values.byName(o['comments'] as String),
    trailingCommas: o['trailingCommas'] == null
        ? null
        : JsonSeverity.values.byName(o['trailingCommas'] as String),
  );
}

Map<String, dynamic> symbolToJson(JsonDocumentSymbol s) => <String, dynamic>{
      'name': s.name,
      'detail': s.detail,
      'kind': s.kind.name,
      'range': rangeList(s.range),
      'selectionRange': rangeList(s.selectionRange),
      'children': s.children.map(symbolToJson).toList(),
    };

int failures = 0;

void check(String label, Object? actual, Object? expected) {
  final String a = jsonEncode(actual);
  final String e = jsonEncode(expected);
  if (a != e) {
    failures++;
    stdout.writeln('MISMATCH $label\n  actual:   $a\n  expected: $e');
  }
}

Future<void> main() async {
  final File script = File.fromUri(Platform.script);
  final File refFile = File(
    '${script.parent.parent.path}/reference/upstream_json_reference.json',
  );
  final Map<String, dynamic> ref =
      jsonDecode(refFile.readAsStringSync()) as Map<String, dynamic>;

  // Validation.
  for (final dynamic raw in ref['validation'] as List<dynamic>) {
    final Map<String, dynamic> c = raw as Map<String, dynamic>;
    final JsonLanguageService service = JsonLanguageService(
      languageId: c['languageId'] as String,
      diagnostics: optionsFrom(c['options'] as Map<String, dynamic>),
    );
    final List<Map<String, dynamic>> actual = <Map<String, dynamic>>[
      for (final JsonDiagnostic d in service.validate(c['text'] as String))
        <String, dynamic>{
          'range': rangeList(d.range),
          'severity': d.severity.name,
          'message': d.message,
          'code': d.code,
          'source': d.source,
        },
    ];
    check('validation:${c['name']}', actual, c['diagnostics']);
  }

  // Formatting.
  for (final dynamic raw in ref['formatting'] as List<dynamic>) {
    final Map<String, dynamic> f = raw as Map<String, dynamic>;
    final Map<String, dynamic> o = f['options'] as Map<String, dynamic>;
    final JsonFormattingOptions options = JsonFormattingOptions(
      tabSize: o['tabSize'] as int,
      insertSpaces: o['insertSpaces'] as bool,
      insertFinalNewline: o['insertFinalNewline'] as bool,
      keepLines: o['keepLines'] as bool,
    );
    final String text = f['text'] as String;
    final List<JsonTextEdit> edits = f['range'] == null
        ? JsonFormatter.format(text, options: options)
        : JsonFormatter.formatRange(
            text,
            rangeFrom(f['range'] as List<dynamic>),
            options: options,
          );
    final List<Map<String, dynamic>> actualEdits = <Map<String, dynamic>>[
      for (final JsonTextEdit e in edits)
        <String, dynamic>{'range': rangeList(e.range), 'newText': e.newText},
    ];
    check('format:${f['name']}:edits', actualEdits, f['edits']);
    check('format:${f['name']}:result',
        JsonFormatter.applyEdits(text, edits), f['result']);
  }

  // Symbols.
  for (final dynamic raw in ref['symbols'] as List<dynamic>) {
    final Map<String, dynamic> f = raw as Map<String, dynamic>;
    final JsonLanguageService service = JsonLanguageService();
    final List<Map<String, dynamic>> actual = service
        .documentSymbols(f['text'] as String)
        .map(symbolToJson)
        .toList();
    check('symbols:${f['name']}', actual, f['symbols']);
  }

  // Folding.
  for (final dynamic raw in ref['folding'] as List<dynamic>) {
    final Map<String, dynamic> f = raw as Map<String, dynamic>;
    final JsonLanguageService service = JsonLanguageService();
    final List<Map<String, dynamic>> actual = <Map<String, dynamic>>[
      for (final JsonFoldingRange r in service.foldingRanges(
        f['text'] as String,
        rangeLimit: f['rangeLimit'] as int?,
      ))
        <String, dynamic>{
          'startLine': r.startLine,
          'endLine': r.endLine,
          'kind': r.kind?.name,
        },
    ];
    check('folding:${f['name']}', actual, f['ranges']);
  }

  // Selection.
  for (final dynamic raw in ref['selection'] as List<dynamic>) {
    final Map<String, dynamic> f = raw as Map<String, dynamic>;
    final JsonLanguageService service = JsonLanguageService();
    final List<Position> positions = <Position>[
      for (final dynamic p in f['positions'] as List<dynamic>)
        Position((p as List<dynamic>)[0] as int, p[1] as int),
    ];
    final List<List<List<int>>> actual = <List<List<int>>>[
      for (final JsonSelectionRange r
          in service.selectionRanges(f['text'] as String, positions))
        <List<int>>[
          for (final Range range in r.chain) rangeList(range),
        ],
    ];
    check('selection:${f['name']}', actual, f['chains']);
  }

  // Colors.
  for (final dynamic raw in ref['colors'] as List<dynamic>) {
    final Map<String, dynamic> f = raw as Map<String, dynamic>;
    final List<JsonSchemaAssociation> schemas = <JsonSchemaAssociation>[
      for (final dynamic s in f['schemas'] as List<dynamic>)
        JsonSchemaAssociation(
          uri: (s as Map<String, dynamic>)['uri'] as String,
          fileMatch: <String>[
            for (final dynamic p in s['fileMatch'] as List<dynamic>)
              p as String,
          ],
          schema: s['schema'] == null
              ? null
              : Map<String, Object?>.from(s['schema'] as Map),
        ),
    ];
    final JsonLanguageService service = JsonLanguageService(schemas: schemas);
    final String text = f['text'] as String;
    final List<JsonColorInformation> infos =
        service.documentColors(text, uri: f['uri'] as String?);
    final List<Map<String, dynamic>> actual = <Map<String, dynamic>>[];
    for (final JsonColorInformation info in infos) {
      final Map<String, dynamic> expected = (f['colors'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .firstWhere((Map<String, dynamic> e) =>
              jsonEncode(e['range']) == jsonEncode(rangeList(info.range)));
      for (final String channel in <String>['red', 'green', 'blue', 'alpha']) {
        final double a = <double>[
          info.color.red,
          info.color.green,
          info.color.blue,
          info.color.alpha,
        ][<String>['red', 'green', 'blue', 'alpha'].indexOf(channel)];
        final double e = (expected[channel] as num).toDouble();
        if ((a - e).abs() > 1e-12) {
          failures++;
          stdout.writeln(
            'MISMATCH color:${f['name']} channel $channel at '
            '${rangeList(info.range)}: actual $a expected $e',
          );
        }
      }
      actual.add(<String, dynamic>{
        'range': rangeList(info.range),
        'red': info.color.red,
        'green': info.color.green,
        'blue': info.color.blue,
        'alpha': info.color.alpha,
      });
    }
    check('color:${f['name']}:ranges',
        actual.map((Map<String, dynamic> m) => m['range']).toList(),
        (f['colors'] as List<dynamic>)
            .map((dynamic c) => (c as Map<String, dynamic>)['range'])
            .toList());
    final List<Map<String, dynamic>> actualPresentations =
        <Map<String, dynamic>>[];
    for (final JsonColorInformation info in infos) {
      for (final JsonColorPresentation p
          in service.colorPresentations(info.color, info.range)) {
        actualPresentations.add(<String, dynamic>{
          'label': p.label,
          'newText': p.textEdit.newText,
          'range': rangeList(p.textEdit.range),
        });
      }
    }
    check('color:${f['name']}:presentations', actualPresentations,
        f['presentations']);
  }

  if (failures == 0) {
    stdout.writeln('all reference checks matched');
  } else {
    stdout.writeln('$failures mismatches');
    exitCode = 1;
  }
}
