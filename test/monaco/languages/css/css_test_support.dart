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
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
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

/// Loads the wave145 document-link oracle captured from
/// `vscode-css-languageservice@6.2.14` (`findDocumentLinks`,
/// `findDocumentLinks2`, `toPathVariations`) by
/// `tools/capture_css_document_links.mjs`.
Map<String, dynamic> loadUpstreamCssDocumentLinksReference() {
  final File file = File(
    'test/monaco/languages/css/reference/upstream_css_document_links_reference.json',
  );
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

/// The named list of cases in the document-link oracle (`syncCases`,
/// `asyncCases`, `pathVariationCases`).
List<Map<String, dynamic>> documentLinkReferenceCases(String name) {
  return (loadUpstreamCssDocumentLinksReference()[name] as List<dynamic>)
      .cast<Map<String, dynamic>>();
}

/// `{range, target}` JSON shape used by the document-link oracle.
Map<String, dynamic> documentLinkToJson(CssDocumentLink link) {
  return <String, dynamic>{
    'range': rangeList(link.range),
    'target': link.target,
  };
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

/// Completion cases from the upstream reference (`completion.cases`).
List<Map<String, dynamic>> referenceCompletionCases() {
  final Map<String, dynamic> completion =
      loadUpstreamCssReference()['completion'] as Map<String, dynamic>;
  return (completion['cases'] as List<dynamic>).cast<Map<String, dynamic>>();
}

/// Documentation samples from the upstream reference
/// (`completion.documentationSamples`).
List<Map<String, dynamic>> referenceCompletionDocumentationSamples() {
  final Map<String, dynamic> completion =
      loadUpstreamCssReference()['completion'] as Map<String, dynamic>;
  return (completion['documentationSamples'] as List<dynamic>)
      .cast<Map<String, dynamic>>();
}

/// Completion cases for the SCSS/LESS services (`scssCompletion` /
/// `lessCompletion` sections), captured with `getSCSSLanguageService` /
/// `getLESSLanguageService` by `tools/capture_upstream.mjs`.
List<Map<String, dynamic>> referenceLanguageCompletionCases(String section) {
  final Map<String, dynamic> data =
      loadUpstreamCssReference()[section] as Map<String, dynamic>;
  return (data['cases'] as List<dynamic>).cast<Map<String, dynamic>>();
}

List<Map<String, dynamic>> referenceLanguageCompletionDocumentationSamples(
  String section,
) {
  final Map<String, dynamic> data =
      loadUpstreamCssReference()[section] as Map<String, dynamic>;
  return (data['documentationSamples'] as List<dynamic>)
      .cast<Map<String, dynamic>>();
}

List<Map<String, dynamic>> referenceScssCompletionCases() =>
    referenceLanguageCompletionCases('scssCompletion');

/// SCSS completion calls that throw upstream instead of returning a list
/// (`scssCompletionThrows` section): the port pins an empty-list deviation.
List<Map<String, dynamic>> referenceScssCompletionThrows() {
  final List<dynamic> throws =
      loadUpstreamCssReference()['scssCompletionThrows'] as List<dynamic>;
  return throws.cast<Map<String, dynamic>>();
}

List<Map<String, dynamic>> referenceLessCompletionCases() =>
    referenceLanguageCompletionCases('lessCompletion');

/// Hover cases from the upstream reference (`hover`).
List<Map<String, dynamic>> referenceHoverCases() {
  return (loadUpstreamCssReference()['hover'] as List<dynamic>)
      .cast<Map<String, dynamic>>();
}

/// Serializes a [CssCompletionItem] to the upstream reference JSON shape.
Map<String, dynamic> completionItemToJson(CssCompletionItem item) {
  final Map<String, dynamic> out = <String, dynamic>{
    'label': item.label,
    'kind': item.kind.lspValue,
  };
  if (item.textEdit != null) {
    out['textEdit'] = <String, dynamic>{
      'range': rangeList(item.textEdit!.range),
      'newText': item.textEdit!.newText,
    };
  }
  if (item.insertText != null) out['insertText'] = item.insertText;
  if (item.insertTextFormat != null) {
    out['insertTextFormat'] = item.insertTextFormat!.lspValue;
  }
  if (item.sortText != null) out['sortText'] = item.sortText;
  if (item.detail != null) out['detail'] = item.detail;
  if (item.command != null) {
    out['command'] = <String, dynamic>{
      'title': item.command!.title,
      'command': item.command!.command,
    };
  }
  if (item.tags != null) {
    out['tags'] = <String>[
      for (final CssCompletionItemTag tag in item.tags!)
        tag == CssCompletionItemTag.deprecated ? 'deprecated' : tag.name,
    ];
  }
  final CssCompletionDocumentation? documentation = item.documentation;
  if (documentation != null) {
    out['documentation'] = documentation.isMarkdown
        ? <String, dynamic>{
            'kind': 'markdown',
            'value': documentation.value,
          }
        : documentation.value;
  }
  return out;
}

/// Serializes a [CssCompletionList] to the upstream reference JSON shape.
Map<String, dynamic> completionListToJson(CssCompletionList list) {
  return <String, dynamic>{
    'isIncomplete': list.isIncomplete,
    'itemDefaults': <String, dynamic>{
      'editRange': rangeList(list.itemDefaults.editRange),
    },
    'items': <Map<String, dynamic>>[
      for (final CssCompletionItem item in list.items)
        completionItemToJson(item),
    ],
  };
}

Object? completionDocumentationToJson(CssCompletionDocumentation? documentation) {
  if (documentation == null) return null;
  return documentation.isMarkdown
      ? <String, dynamic>{'kind': 'markdown', 'value': documentation.value}
      : documentation.value;
}

/// Serializes a [CssHover] to the upstream reference JSON shape.
Object? hoverToJson(CssHover? hover) {
  if (hover == null) return null;
  Object contents;
  switch (hover.kind) {
    case CssHoverContentsKind.markdown:
      contents = <String, dynamic>{'kind': 'markdown', 'value': hover.markdown};
    case CssHoverContentsKind.markedStrings:
      contents = <Object>[
        for (final CssHoverMarkedString markedString in hover.markedStrings)
          markedString.language == null
              ? markedString.value
              : <String, dynamic>{
                  'language': markedString.language,
                  'value': markedString.value,
                },
      ];
  }
  return <String, dynamic>{
    'contents': contents,
    'range': hover.range == null ? null : rangeList(hover.range!),
  };
}

// ---------------------------------------------------------------------------
// Navigation (definition / references / highlights / rename).
// ---------------------------------------------------------------------------

/// The literal replacement used by the captured `doRename` cases.
const String navigationRenameTo = 'renamedName';

/// Navigation fixtures from the upstream reference (`navigation`).
List<Map<String, dynamic>> referenceNavigationCases() {
  return (loadUpstreamCssReference()['navigation'] as List<dynamic>)
      .cast<Map<String, dynamic>>();
}

/// Looks up one named navigation fixture, failing with a clear message.
Map<String, dynamic> referenceNavigationCase(String name) {
  for (final Map<String, dynamic> entry in referenceNavigationCases()) {
    if (entry['name'] == name) return entry;
  }
  throw StateError('navigation reference case "$name" not found');
}

/// Serializes all navigation results at [position] to the upstream reference
/// shape (1-based ranges, upstream highlight kind numbers, `RENAME_TO` edits).
Map<String, dynamic> navigationResultToJson(
  CssNavigation navigation,
  Position position,
) {
  final CssLocation? definition = navigation.findDefinition(position);
  final List<CssDocumentHighlight> highlights = navigation.findDocumentHighlights(
    position,
  );
  final List<CssLocation> references = navigation.findReferences(position);
  final Range? prepare = navigation.prepareRename(position);
  final List<CssTextEdit> edits = navigation.doRename(
    position,
    navigationRenameTo,
  );
  return <String, dynamic>{
    'position': <int>[position.lineNumber, position.column],
    'definition': definition == null ? null : rangeList(definition.range),
    'highlights': <Map<String, dynamic>>[
      for (final CssDocumentHighlight highlight in highlights)
        <String, dynamic>{
          'range': rangeList(highlight.range),
          'kind': highlight.kind.lspValue,
        },
    ],
    'references': <List<int>>[
      for (final CssLocation location in references)
        rangeList(location.range),
    ],
    'prepareRename': prepare == null ? null : rangeList(prepare),
    'rename': <Map<String, dynamic>>[
      for (final CssTextEdit edit in edits)
        <String, dynamic>{
          'range': rangeList(edit.range),
          'newText': edit.newText,
        },
    ],
  };
}
