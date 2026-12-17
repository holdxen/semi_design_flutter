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
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Map<String, dynamic>? _cachedReference;

/// Loads the captured upstream reference JSON (cached: the v2 reference is
/// ~1.9 MB and the completion/hover/formatting tests look up many sections).
Map<String, dynamic> loadUpstreamHtmlReference() {
  return _cachedReference ??= () {
    final File file = File(
      'test/monaco/languages/html/reference/upstream_html_reference.json',
    );
    return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  }();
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

// ---------------------------------------------------------------------------
// v2: completion / hover / formatting helpers.
// ---------------------------------------------------------------------------

/// FNV-1a (32 bit) over UTF-16 code units; the capture script hashes long
/// completion documentation with the same loop instead of storing it twice.
///
/// Matches JS `Math.imul(hash, 16777619) >>> 0` because the 64-bit Dart
/// intermediate holds the exact product of two 32-bit operands.
int fnv1a32(String value) {
  int hash = 0x811c9dc5;
  for (int i = 0; i < value.length; i++) {
    hash = (hash ^ value.codeUnitAt(i)) & 0xFFFFFFFF;
    hash = (hash * 16777619) & 0xFFFFFFFF;
  }
  return hash;
}

/// 1-based position from a reference `[line, column]` pair.
Position referencePosition(List<dynamic> value) =>
    Position(value[0] as int, value[1] as int);

/// Completion options from the reference `options` object (upstream
/// `settings`).
HtmlCompletionOptions completionOptionsFromJson(Map<String, dynamic> json) {
  HtmlAttributeDefaultValue attributeDefaultValue =
      HtmlAttributeDefaultValue.doubleQuotes;
  switch (json['attributeDefaultValue']) {
    case 'singlequotes':
      attributeDefaultValue = HtmlAttributeDefaultValue.singleQuotes;
    case 'empty':
      attributeDefaultValue = HtmlAttributeDefaultValue.empty;
    case null:
    case 'doublequotes':
      break;
  }
  return HtmlCompletionOptions(
    attributeDefaultValue: attributeDefaultValue,
    hideAutoCompleteProposals: json['hideAutoCompleteProposals'] == true,
    disabledProviderIds: <String>{
      for (final Object? id
          in (json['disabledProviders'] as List<dynamic>?) ??
              const <dynamic>[])
        id as String,
    },
  );
}

/// Hover documentation options from the reference `options` object (upstream
/// `html.hover` settings).
HtmlDocumentationOptions documentationOptionsFromJson(
  Map<String, dynamic> json,
) {
  return HtmlDocumentationOptions(
    documentation: json['documentation'] != false,
    references: json['references'] != false,
  );
}

/// `HtmlFormatOptions` from a reference `options` object (only the fields the
/// conservative formatter honours are passed; the rest keep their defaults, as
/// the capture passed `{tabSize, insertSpaces}` only).
HtmlFormatOptions formatOptionsFromJson(Map<String, dynamic> json) {
  return HtmlFormatOptions(
    tabSize: (json['tabSize'] as int?) ?? 4,
    insertSpaces: json['insertSpaces'] as bool? ?? false,
    endWithNewline: json['endWithNewline'] as bool? ?? false,
    indentEmptyLines: json['indentEmptyLines'] as bool? ?? false,
    preserveNewLines: json['preserveNewLines'] as bool? ?? true,
    wrapLineLength: (json['wrapLineLength'] as int?) ?? 120,
    unformatted: _tagListOption(json['unformatted']),
    contentUnformatted: _tagListOption(json['contentUnformatted']),
  );
}

/// Upstream `getTagsFormatOption`: a comma separated string becomes a
/// lower-cased/trimmed list; `null`/non-string keeps the caller's default.
List<String>? _tagListOption(Object? value) {
  if (value is! String) return null;
  if (value.isEmpty) return const <String>[];
  return value
      .split(',')
      .map((String tag) => tag.trim().toLowerCase())
      .toList(growable: false);
}

/// `HtmlCompletionItem` -> capture-shaped JSON (documentation as
/// `{type, kind?, length, hash}`, `sortText` always null upstream).
Map<String, dynamic> completionItemToJson(HtmlCompletionItem item) {
  final HtmlCompletionDocumentation? documentation = item.documentation;
  final Map<String, dynamic> json = <String, dynamic>{
    'label': item.label,
    'kind': item.kind.lspValue,
    'insertTextFormat': item.insertTextFormat?.lspValue,
    'textEdit': <String, dynamic>{
      'range': rangeList(item.textEdit.range),
      'newText': item.textEdit.newText,
    },
    'documentation': documentation == null
        ? null
        : documentation.isPlainString
        ? <String, dynamic>{
            'type': 'string',
            'length': documentation.value.length,
            'hash': fnv1a32(documentation.value),
          }
        : <String, dynamic>{
            'type': 'markup',
            'kind': documentation.kind,
            'length': documentation.value.length,
            'hash': fnv1a32(documentation.value),
          },
    'sortText': item.sortText,
  };
  if (item.filterText != null) json['filterText'] = item.filterText;
  if (item.command != null) {
    json['command'] = <String, dynamic>{
      'title': item.command!.title,
      'command': item.command!.command,
    };
  }
  return json;
}

/// `HtmlHover` -> capture-shaped JSON.
Map<String, dynamic> hoverToJson(HtmlHover hover) {
  final Map<String, dynamic> contents = hover.kind == HtmlHoverContentsKind.string
      ? <String, dynamic>{'type': 'string', 'value': hover.value}
      : <String, dynamic>{
          'type': 'markup',
          'kind': hover.kind == HtmlHoverContentsKind.markdown
              ? 'markdown'
              : 'plaintext',
          'value': hover.value,
        };
  return <String, dynamic>{
    'contents': contents,
    'range': hover.range == null ? null : rangeList(hover.range!),
  };
}

bool _isEntityCompletionItem(HtmlCompletionItem item) {
  return item.documentation?.isPlainString == true &&
      item.documentation!.value.startsWith('Character entity representing ');
}

/// The `HtmlCompletionList` items that are not character-entity proposals
/// (upstream appends entity items after every provider item).
List<HtmlCompletionItem> nonEntityCompletionItems(
  HtmlCompletionList list,
) {
  return list.items.where((HtmlCompletionItem item) {
    return !_isEntityCompletionItem(item);
  }).toList(growable: false);
}

/// The character-entity completion proposals of [list] (the trailing group).
List<HtmlCompletionItem> entityCompletionItems(HtmlCompletionList list) {
  return list.items.where(_isEntityCompletionItem).toList(growable: false);
}
