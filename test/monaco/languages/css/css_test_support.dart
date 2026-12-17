// Shared helpers for the CSS language core tests.
//
// The canonical expectations live in
// `test/monaco/languages/css/reference/upstream_css_reference.json`, captured
// from `vscode-css-languageservice@6.2.14` in the local Monaco 0.57 checkout
// by `tools/capture_upstream.mjs`. All reference coordinates are 1-based,
// matching this package's `Range`/`Position`.

import 'dart:convert';
import 'dart:io';

import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// Loads the captured upstream reference JSON.
Map<String, dynamic> loadUpstreamCssReference() {
  final File file = File(
    'test/monaco/languages/css/reference/upstream_css_reference.json',
  );
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

/// The named section of the reference (`validation`, `formatting`,
/// `rangeFormatting`, `symbols`, `folding`, `selection`, `colors`).
List<Map<String, dynamic>> referenceSection(String name) {
  return (loadUpstreamCssReference()[name] as List<dynamic>)
      .cast<Map<String, dynamic>>();
}

/// Looks up one named reference case, failing with a clear message.
Map<String, dynamic> referenceCase(String section, String name) {
  for (final Map<String, dynamic> entry in referenceSection(section)) {
    if (entry['name'] == name) return entry;
  }
  throw StateError('reference case "$section/$name" not found');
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

Map<String, dynamic> formattingOptionsFromJson(
  Map<String, dynamic> json,
) {
  CssFormatConfiguration format = const CssFormatConfiguration();
  format = format.copyWith(
    newlineBetweenSelectors: json['newlineBetweenSelectors'] as bool?,
    newlineBetweenRules: json['newlineBetweenRules'] as bool?,
    spaceAroundSelectorSeparator:
        json['spaceAroundSelectorSeparator'] as bool?,
    braceStyle: json['braceStyle'] == null
        ? null
        : CssBraceStyle.values.byName(json['braceStyle'] as String),
    preserveNewLines: json['preserveNewLines'] as bool?,
    maxPreserveNewLines: json.containsKey('maxPreserveNewLines')
        ? json['maxPreserveNewLines'] as int?
        : null,
    insertFinalNewline: json['insertFinalNewline'] as bool?,
    indentEmptyLines: json['indentEmptyLines'] as bool?,
    wrapLineLength: json.containsKey('wrapLineLength')
        ? json['wrapLineLength'] as int?
        : null,
  );
  return <String, dynamic>{
    'tabSize': json['tabSize'] as int? ?? 4,
    'insertSpaces': json['insertSpaces'] as bool? ?? true,
    'format': format,
  };
}

CssFormattingOptions cssFormattingOptionsFromJson(
  Map<String, dynamic> json,
) {
  final Map<String, dynamic> options = formattingOptionsFromJson(json);
  return CssFormattingOptions(
    tabSize: options['tabSize'] as int,
    insertSpaces: options['insertSpaces'] as bool,
    format: options['format'] as CssFormatConfiguration,
  );
}

Map<String, dynamic> diagnosticToJson(CssDiagnostic diagnostic, Range range) {
  return <String, dynamic>{
    'range': rangeList(range),
    'severity': diagnostic.severity.name,
    'message': diagnostic.message,
    'code': diagnostic.code,
    'source': diagnostic.source,
  };
}

Map<String, dynamic> symbolToJson(CssDocumentSymbol symbol) {
  final Map<String, dynamic> json = <String, dynamic>{
    'name': symbol.name,
    'kind': symbol.kind.lspValue,
    'range': rangeList(symbol.range),
    'selectionRange': rangeList(symbol.selectionRange),
  };
  if (symbol.children.isNotEmpty) {
    json['children'] = symbol.children.map(symbolToJson).toList();
  }
  return json;
}

Map<String, dynamic> flatSymbolToJson(CssSymbolInformation symbol) {
  return <String, dynamic>{
    'name': symbol.name,
    'kind': symbol.kind.lspValue,
    'range': rangeList(symbol.range),
  };
}

Map<String, dynamic> foldingRangeToJson(CssFoldingRange range) {
  return <String, dynamic>{
    'startLine': range.startLine,
    'endLine': range.endLine,
    'kind': range.kind?.name,
  };
}

List<List<int>> selectionChainToJson(CssSelectionRange range) {
  return <List<int>>[
    for (final Range r in range.chain) rangeList(r),
  ];
}

/// Structural equality helper for JSON-like maps/lists/numbers; used to show
/// concise failures with the full expected/actual payloads.
void expectJsonEquals(Object? actual, Object? expected, {String? reason}) {
  if (expected is Map && actual is Map) {
    final Set<Object?> expectedKeys = expected.keys.toSet();
    final Set<Object?> actualKeys = actual.keys.toSet();
    if (expectedKeys.length != actualKeys.length ||
        !expectedKeys.containsAll(actualKeys)) {
      throw StateError(
        '${reason ?? ''} map keys differ: expected $expectedKeys, actual '
        '$actualKeys',
      );
    }
    for (final Object? key in expectedKeys) {
      expectJsonEquals(actual[key], expected[key], reason: '${reason ?? ''}.$key');
    }
    return;
  }
  if (expected is List && actual is List) {
    if (expected.length != actual.length) {
      throw StateError(
        '${reason ?? ''} list lengths differ: expected ${expected.length}, '
        'actual ${actual.length}\nexpected: $expected\nactual: $actual',
      );
    }
    for (int i = 0; i < expected.length; i++) {
      expectJsonEquals(actual[i], expected[i], reason: '${reason ?? ''}[$i]');
    }
    return;
  }
  if (expected is num && actual is num && expected is double) {
    if ((actual - expected).abs() > 1e-9) {
      throw StateError(
        '${reason ?? ''} numbers differ: expected $expected, actual $actual',
      );
    }
    return;
  }
  if (actual != expected) {
    throw StateError(
      '${reason ?? ''} values differ: expected $expected, actual $actual',
    );
  }
}

/// 1-based range of the [occurrence]-th [needle] in a single-line [text].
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
