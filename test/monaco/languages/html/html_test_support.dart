// Shared helpers for the HTML language core tests.
//
// The canonical expectations live in
// `test/monaco/languages/html/reference/upstream_html_reference.json`, captured
// from `vscode-html-languageservice@5.2.0` in the local Monaco 0.57 checkout
// by `tools/capture_upstream.mjs`. All reference coordinates are 1-based,
// matching this package's `Range`/`Position`.

import 'dart:convert';
import 'dart:io';

import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// Loads the captured upstream reference JSON.
Map<String, dynamic> loadUpstreamHtmlReference() {
  final File file = File(
    'test/monaco/languages/html/reference/upstream_html_reference.json',
  );
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

/// The named section of the reference (`offsets`, `scanner`, `parser`,
/// `symbols`, `folding`, `links`, `data`).
List<Map<String, dynamic>> referenceSection(String name) {
  return (loadUpstreamHtmlReference()[name] as List<dynamic>)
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

Range rangeFromJson(List<dynamic> value) =>
    Range(value[0] as int, value[1] as int, value[2] as int, value[3] as int);

/// 0-based upstream scanner capture -> JSON-like map used by assertions.
Map<String, dynamic> tokenToJson(HtmlScanner scanner, HtmlTokenType type) {
  return <String, dynamic>{
    'type': type.typeName,
    'offset': scanner.getTokenOffset(),
    'length': scanner.getTokenLength(),
    'text': scanner.getTokenText(),
    'error': scanner.getTokenError(),
    'stateAfter': scanner.getScannerState().stateName,
  };
}

/// Runs a scanner over [text] and returns the captured token list.
List<Map<String, dynamic>> scanAll(
  String text, {
  bool emitPseudoCloseTags = false,
}) {
  final HtmlScanner scanner = HtmlScanner.create(
    text,
    emitPseudoCloseTags: emitPseudoCloseTags,
  );
  final List<Map<String, dynamic>> tokens = <Map<String, dynamic>>[];
  HtmlTokenType token = scanner.scan();
  while (token != HtmlTokenType.eos) {
    tokens.add(tokenToJson(scanner, token));
    if (tokens.length > 500) {
      throw StateError('scanner did not terminate for $text');
    }
    token = scanner.scan();
  }
  return tokens;
}

/// Serializes an [HtmlNode] the way the upstream capture does.
Map<String, dynamic> nodeToJson(HtmlNode node) {
  final Map<String, String?>? attributes = node.attributes;
  return <String, dynamic>{
    'tag': node.tag,
    'start': node.start,
    'startTagEnd': node.startTagEnd,
    'end': node.end,
    'endTagStart': node.endTagStart,
    'closed': node.closed,
    'attributes': attributes == null
        ? null
        : <Map<String, dynamic>>[
            for (final MapEntry<String, String?> entry in attributes.entries)
              <String, dynamic>{'name': entry.key, 'value': entry.value},
          ],
    'children': <Map<String, dynamic>>[
      for (final HtmlNode child in node.children) nodeToJson(child),
    ],
  };
}

/// [HtmlDocumentSymbol] -> capture-shaped JSON.
Map<String, dynamic> documentSymbolToJson(HtmlDocumentSymbol symbol) {
  final Map<String, dynamic> json = <String, dynamic>{
    'name': symbol.name,
    'kind': symbol.kind.lspValue,
    'range': rangeList(symbol.range),
    'selectionRange': rangeList(symbol.selectionRange),
  };
  if (symbol.children.isNotEmpty) {
    json['children'] = <Map<String, dynamic>>[
      for (final HtmlDocumentSymbol child in symbol.children)
        documentSymbolToJson(child),
    ];
  }
  return json;
}

/// [HtmlSymbolInformation] -> capture-shaped JSON.
Map<String, dynamic> symbolInformationToJson(HtmlSymbolInformation symbol) {
  return <String, dynamic>{
    'name': symbol.name,
    'kind': symbol.kind.lspValue,
    'range': rangeList(symbol.range),
    'containerName': symbol.containerName,
  };
}

/// [HtmlFoldingRange] -> capture-shaped JSON.
Map<String, dynamic> foldingToJson(HtmlFoldingRange range) {
  return <String, dynamic>{
    'startLine': range.startLine,
    'endLine': range.endLine,
    'kind': range.kind?.name,
  };
}

/// [HtmlDocumentLink] -> capture-shaped JSON.
Map<String, dynamic> linkToJson(HtmlDocumentLink link) {
  return <String, dynamic>{
    'range': rangeList(link.range),
    'target': link.target,
  };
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
      expectJsonEquals(
        actual[key],
        expected[key],
        reason: '${reason ?? ''}.$key',
      );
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

/// The reference's `data` section (void elements + path-attribute table).
Map<String, dynamic> referenceData() =>
    loadUpstreamHtmlReference()['data'] as Map<String, dynamic>;

/// The reference's `meta` section (capture provenance).
Map<String, dynamic> referenceMeta() =>
    loadUpstreamHtmlReference()['meta'] as Map<String, dynamic>;
