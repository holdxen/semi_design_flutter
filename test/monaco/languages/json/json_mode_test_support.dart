// Shared helpers for the JSON language mode / executor tests.
//
// Expected values come from `reference/upstream_json_reference.json` (captured
// from Monaco 0.57 / `vscode-json-languageservice@5.3.11`) via the same helpers
// as the core tests in `json_test_support.dart`.

import 'dart:async';

import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'json_test_support.dart';

/// Executor policy with a 1 ms cancellation poll so in-flight cancellation tests
/// settle quickly without mocking timers.
const JsonExecutorPolicy fastPolicy = JsonExecutorPolicy(
  cancellationPollInterval: Duration(milliseconds: 1),
);

/// A token that starts active and is never cancelled.
CancellationToken activeToken() => CancellationTokenSource().token;

/// Polls [condition] until it is true or [timeout] elapses.
Future<void> waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 2),
  String? reason,
}) async {
  final Stopwatch stopwatch = Stopwatch()..start();
  while (!condition()) {
    if (stopwatch.elapsed > timeout) {
      throw TimeoutException(
        'waitFor timed out after ${stopwatch.elapsedMilliseconds}ms'
        '${reason == null ? '' : ': $reason'}',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

JsonFormattingOptions formattingOptionsFromJson(Map<String, dynamic> json) {
  return JsonFormattingOptions(
    tabSize: json['tabSize'] as int,
    insertSpaces: json['insertSpaces'] as bool,
    insertFinalNewline: json['insertFinalNewline'] as bool,
    keepLines: json['keepLines'] as bool,
  );
}

List<JsonSchemaAssociation> schemaAssociationsFromJson(List<dynamic> raw) {
  return <JsonSchemaAssociation>[
    for (final dynamic entry in raw)
      JsonSchemaAssociation(
        uri: (entry as Map<String, dynamic>)['uri'] as String,
        fileMatch: <String>[
          for (final dynamic pattern in entry['fileMatch'] as List<dynamic>)
            pattern as String,
        ],
        schema: entry['schema'] == null
            ? null
            : Map<String, Object?>.from(entry['schema'] as Map),
      ),
  ];
}

/// Maps a provider [DocumentSymbol] to the upstream reference JSON shape.
Map<String, dynamic> documentSymbolToJson(DocumentSymbol symbol) {
  return <String, dynamic>{
    'name': symbol.name,
    'detail': symbol.detail,
    'kind': symbol.kind,
    'range': rangeList(symbol.range),
    'selectionRange': rangeList(symbol.selectionRange),
    'children': <Map<String, dynamic>>[
      for (final DocumentSymbol child in symbol.children)
        documentSymbolToJson(child),
    ],
  };
}

/// Maps provider folding ranges to the reference shape.
///
/// Upstream JSON emits `object`/`array` folding kinds that Monaco's
/// [FoldingRangeKind] cannot represent; the adapter turns those into `null`.
/// Expected reference `object`/`array` kinds are normalized to `null` too.
List<Map<String, dynamic>> foldingRangesToJson(
  List<MonacoFoldingRange> ranges,
) {
  return <Map<String, dynamic>>[
    for (final MonacoFoldingRange range in ranges)
      <String, dynamic>{
        'startLine': range.startLine,
        'endLine': range.endLine,
        'kind': range.kind?.name,
      },
  ];
}

List<Map<String, dynamic>> expectedFoldingRangesFromReference(
  List<dynamic> raw,
) {
  return <Map<String, dynamic>>[
    for (final dynamic entry in raw)
      <String, dynamic>{
        'startLine': (entry as Map<String, dynamic>)['startLine'],
        'endLine': entry['endLine'],
        'kind': entry['kind'] == 'object' || entry['kind'] == 'array'
            ? null
            : entry['kind'],
      },
  ];
}

/// Maps provider selection-range chains (innermost first) to reference chains.
List<List<List<int>>> selectionChainsToJson(List<List<SelectionRange>> chains) {
  return <List<List<int>>>[
    for (final List<SelectionRange> chain in chains)
      <List<int>>[
        for (final SelectionRange selection in chain)
          rangeList(selection.range),
      ],
  ];
}

List<Map<String, dynamic>> monacoEditsToJson(List<MonacoTextEdit> edits) {
  return <Map<String, dynamic>>[
    for (final MonacoTextEdit edit in edits)
      <String, dynamic>{
        'range': rangeList(edit.range),
        'newText': edit.newText,
      },
  ];
}

List<Map<String, dynamic>> jsonEditsToJson(List<JsonTextEdit> edits) {
  return <Map<String, dynamic>>[
    for (final JsonTextEdit edit in edits)
      <String, dynamic>{
        'range': rangeList(edit.range),
        'newText': edit.newText,
      },
  ];
}

/// Applies provider edits to [text] (range edits are applied bottom-up, like
/// `TextModel.applyEdits`).
String applyMonacoEdits(String text, List<MonacoTextEdit> edits) {
  return JsonFormatter.applyEdits(text, <JsonTextEdit>[
    for (final MonacoTextEdit edit in edits)
      JsonTextEdit(range: edit.range, newText: edit.newText),
  ]);
}

/// Maps markers to the reference diagnostics shape (`code` is a string in
/// markers and a number in the upstream reference).
Map<String, dynamic> markerToJson(MarkerData marker) {
  return <String, dynamic>{
    'range': rangeList(marker.range),
    'severity': marker.severity.name,
    'message': marker.message,
    'code': marker.code,
    'source': marker.source,
  };
}

List<Map<String, dynamic>> expectedMarkersFromReference(
  List<dynamic> diagnostics,
) {
  return <Map<String, dynamic>>[
    for (final dynamic raw in diagnostics)
      <String, dynamic>{
        'range': (raw as Map<String, dynamic>)['range'],
        'severity': raw['severity'],
        'message': raw['message'],
        'code': '${raw['code']}',
        'source': raw['source'],
      },
  ];
}

/// Upstream ARGB produced by the provider conversion for a reference color
/// (`red`/`green`/`blue`/`alpha` in 0..1).
int expectedArgbFromReferenceColor(Map<String, dynamic> color) {
  return jsonToMonacoColor(
    JsonColor(
      red: (color['red'] as num).toDouble(),
      green: (color['green'] as num).toDouble(),
      blue: (color['blue'] as num).toDouble(),
      alpha: (color['alpha'] as num).toDouble(),
    ),
  ).argb;
}

/// `Range` from a JSON `[line, col, line, col]` list (reference coordinates are
/// 1-based like this package's).
Range rangeFromReference(List<dynamic> value) => rangeFromJson(value);
