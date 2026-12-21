// Shared helpers for the JSON language core tests.
//
// The canonical expectations live in
// `test/monaco/languages/json/reference/upstream_json_reference.json`, captured
// from `vscode-json-languageservice@5.3.11` / `jsonc-parser` in the Monaco
// checkout by `tools/capture_upstream.mjs`. All reference coordinates are
// 1-based, matching this package's `Range`/`Position`.

import 'dart:convert';
import 'dart:io';

import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// Loads the captured upstream reference JSON.
Map<String, dynamic> loadUpstreamJsonReference() {
  final File file = File(
    'test/monaco/languages/json/reference/upstream_json_reference.json',
  );
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

/// The named section of the reference (`validation`, `formatting`, `symbols`,
/// `folding`, `selection`, `colors`).
List<Map<String, dynamic>> referenceSection(String name) {
  return (loadUpstreamJsonReference()[name] as List<dynamic>)
      .cast<Map<String, dynamic>>();
}

List<int> rangeList(Range range) => <int>[
      range.startLineNumber,
      range.startColumn,
      range.endLineNumber,
      range.endColumn,
    ];

Range rangeFromJson(List<dynamic> value) => Range(
      value[0] as int,
      value[1] as int,
      value[2] as int,
      value[3] as int,
    );

/// 1-based range of the [occurrence]-th [needle] in a single-line [text].
///
/// Used by tests to anchor expected ranges to the fixture source text without
/// depending on the implementation under test.
List<int> singleLineRangeOf(String text, String needle, {int occurrence = 0}) {
  int index = -1;
  for (int i = 0; i <= occurrence; i++) {
    index = text.indexOf(needle, index + 1);
    if (index < 0) {
      throw StateError('needle "$needle" (occurrence $occurrence) not found');
    }
  }
  return <int>[1, index + 1, 1, index + needle.length + 1];
}

JsonDiagnosticsOptions diagnosticsOptionsFromJson(Map<String, dynamic> json) {
  return JsonDiagnosticsOptions(
    validate: json['validate'] as bool,
    allowComments: json['allowComments'] as bool,
    comments: json['comments'] == null
        ? null
        : JsonSeverity.values.byName(json['comments'] as String),
    trailingCommas: json['trailingCommas'] == null
        ? null
        : JsonSeverity.values.byName(json['trailingCommas'] as String),
    schemaValidation: json['schemaValidation'] == null
        ? null
        : JsonSeverity.values.byName(json['schemaValidation'] as String),
    schemaRequest: json['schemaRequest'] == null
        ? null
        : JsonSeverity.values.byName(json['schemaRequest'] as String),
  );
}

Map<String, dynamic> diagnosticToJson(JsonDiagnostic diagnostic) {
  return <String, dynamic>{
    'range': rangeList(diagnostic.range),
    'severity': diagnostic.severity.name,
    'message': diagnostic.message,
    'code': diagnostic.code,
    'source': diagnostic.source,
  };
}

Map<String, dynamic> symbolToJson(JsonDocumentSymbol symbol) {
  return <String, dynamic>{
    'name': symbol.name,
    'detail': symbol.detail,
    'kind': symbol.kind.name,
    'range': rangeList(symbol.range),
    'selectionRange': rangeList(symbol.selectionRange),
    'children': symbol.children.map(symbolToJson).toList(),
  };
}

Map<String, dynamic> foldingRangeToJson(JsonFoldingRange range) {
  return <String, dynamic>{
    'startLine': range.startLine,
    'endLine': range.endLine,
    'kind': range.kind?.name,
  };
}

List<List<int>> selectionChainToJson(JsonSelectionRange range) {
  return <List<int>>[
    for (final Range r in range.chain) rangeList(r),
  ];
}
