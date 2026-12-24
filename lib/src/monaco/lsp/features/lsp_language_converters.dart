// Pure LSP response → existing Dart provider-type conversions.
//
// The bridge talks to `LspClient.request`, which returns decoded JSON. Every
// function here is a pure conversion of that JSON into the repo's existing
// `language/` types (or into the richer adapter types in
// `lsp_language_types.dart`). No network/state is involved, so the mapping
// rules are unit-testable without a server.
//
// Error policy:
//  * an invalid top-level payload (wrong type, missing required field) throws
//    [FormatException]; the bridge wraps it in [LspFeatureException];
//  * malformed entries inside a collection are skipped (mirroring
//    `LspDiagnosticsFeature`, which skips a single bad diagnostic) so valid
//    siblings still reach the host;
//  * optional fields with an unexpected type are treated as absent where the
//    field is numeric/boolean, and throw for string/documentation fields so a
//    broken payload is not silently guessed at.
//
// Coordinates follow upstream monaco-lsp-client: LSP ranges/positions are
// 0-based, existing Monaco ranges/positions are 1-based; folding-range lines
// are +1 (0-based inclusive → 1-based inclusive); completion/symbol kinds are
// mapped by their LSP numeric codes.

import '../../language/completion.dart';
import '../../language/color.dart';
import '../../language/document_highlight.dart';
import '../../language/document_link.dart';
import '../../language/document_symbol.dart';
import '../../language/folding_range.dart';
import '../../language/formatting.dart';
import '../../language/hover.dart';
import '../../language/inlay_hint.dart';
import '../../language/linked_editing.dart';
import '../../language/navigation.dart';
import '../../language/rename.dart';
import '../../language/selection_range.dart';
import '../../language/semantic_tokens.dart';
import '../../language/signature_help.dart';
import '../../language/workspace_symbol.dart';
import '../../textbuffer/range.dart';
import '../diagnostics/lsp_diagnostics.dart';
import '../lsp_converters.dart';
import 'lsp_language_types.dart';

// ---------------------------------------------------------------------------
// Small JSON helpers
// ---------------------------------------------------------------------------

Map<String, Object?> _object(Object? value, String what) {
  if (value is Map) return Map<String, Object?>.from(value);
  throw FormatException(
    'LSP $what must be a JSON object, got ${value.runtimeType}',
  );
}

List<Object?> _array(Object? value, String what) {
  if (value is List) return List<Object?>.from(value);
  throw FormatException(
    'LSP $what must be a JSON array, got ${value.runtimeType}',
  );
}

String _string(Object? value, String what) {
  if (value is String) return value;
  throw FormatException('LSP $what must be a string, got ${value.runtimeType}');
}

String? _optionalString(Object? value, String what) {
  if (value == null) return null;
  return _string(value, what);
}

int _integer(Object? value, String what) {
  if (value is int) return value;
  if (value is num && value == value.truncate()) return value.toInt();
  throw FormatException('LSP $what must be an integer, got $value');
}

/// Optional integer: `null`/wrong type → `null` (treated as omitted).
int? _optionalInt(Object? value) {
  if (value is int) return value;
  if (value is num && value == value.truncate()) return value.toInt();
  return null;
}

/// `string | MarkupContent` → string (`MarkupContent.value`).
String? _markupText(Object? value, String what) {
  if (value == null) return null;
  if (value is String) return value;
  if (value is Map && value['value'] is String) {
    return value['value']! as String;
  }
  throw FormatException('LSP $what must be a string or MarkupContent');
}

Range _range(Object? value, String what) =>
    LspRange.fromJson(value).toMonacoRange();

// ---------------------------------------------------------------------------
// Hover
// ---------------------------------------------------------------------------

/// Converts LSP `Hover.contents` (`MarkupContent | MarkedString | MarkedString[]`)
/// to the single string [MonacoHover.contents] carries.
///
/// `MarkedString` objects become fenced code blocks (` ```lang ... ``` `), the
/// array form is joined with a blank line, and `MarkupContent.value` is used
/// as-is. Returns `null` when nothing non-empty remains.
String? lspHoverContentsToMarkdown(Object? contents) {
  if (contents == null) return null;
  final List<String> blocks = <String>[];
  void addBlock(Object? content) {
    final String block = _hoverBlock(content);
    if (block.isNotEmpty) blocks.add(block);
  }

  if (contents is List) {
    for (final Object? part in contents) {
      addBlock(part);
    }
  } else {
    addBlock(contents);
  }
  if (blocks.isEmpty) return null;
  return blocks.join('\n\n');
}

String _hoverBlock(Object? content) {
  if (content is String) return content;
  if (content is Map) {
    final Object? value = content['value'];
    if (value is! String) {
      throw const FormatException(
        'LSP MarkupContent/MarkedString requires a string value',
      );
    }
    final Object? language = content['language'];
    if (language is String && !content.containsKey('kind')) {
      return '```$language\n$value\n```';
    }
    return value;
  }
  throw FormatException(
    'LSP Hover.contents entries must be strings or objects, got '
    '${content.runtimeType}',
  );
}

/// Converts an LSP `Hover` result to [MonacoHover].
///
/// `null` result, an empty `contents`, or contents that only contain empty
/// strings yield `null` (the server has nothing to show). `MarkupContent.kind`
/// is ignored: [MonacoHover.contents] is rendered as markdown/plain text by the
/// host.
MonacoHover? lspHoverFromJson(Object? json) {
  if (json == null) return null;
  final Map<String, Object?> map = _object(json, 'Hover');
  final String? contents = lspHoverContentsToMarkdown(map['contents']);
  if (contents == null) return null;
  final Object? rawRange = map['range'];
  return MonacoHover(
    contents: contents,
    range: rawRange == null ? null : _range(rawRange, 'Hover.range'),
  );
}

// ---------------------------------------------------------------------------
// Completion
// ---------------------------------------------------------------------------

/// LSP `CompletionItemKind` (1..25) → [CompletionItemKind].
///
/// LSP `Unit` (11) and `Color` (16) have no Dart counterpart and map to
/// [CompletionItemKind.value]; omitted/unknown kinds map to
/// [CompletionItemKind.text], mirroring upstream `toMonacoCompletionItemKind`.
CompletionItemKind lspCompletionItemKindToMonaco(int? kind) {
  switch (kind) {
    case 2:
      return CompletionItemKind.method;
    case 3:
      return CompletionItemKind.function;
    case 4:
      return CompletionItemKind.constructor;
    case 5:
      return CompletionItemKind.field;
    case 6:
      return CompletionItemKind.variable;
    case 7:
      return CompletionItemKind.class_;
    case 8:
      return CompletionItemKind.interface;
    case 9:
      return CompletionItemKind.module;
    case 10:
      return CompletionItemKind.property;
    case 11:
      return CompletionItemKind.value;
    case 12:
      return CompletionItemKind.value;
    case 13:
      return CompletionItemKind.enum_;
    case 14:
      return CompletionItemKind.keyword;
    case 15:
      return CompletionItemKind.snippet;
    case 16:
      return CompletionItemKind.value;
    case 17:
      return CompletionItemKind.file;
    case 18:
      return CompletionItemKind.reference;
    case 19:
      return CompletionItemKind.folder;
    case 20:
      return CompletionItemKind.enumMember;
    case 21:
      return CompletionItemKind.constant;
    case 22:
      return CompletionItemKind.struct;
    case 23:
      return CompletionItemKind.event;
    case 24:
      return CompletionItemKind.operator;
    case 25:
      return CompletionItemKind.typeParameter;
    default:
      return CompletionItemKind.text;
  }
}

/// Converts one LSP `CompletionItem` to the rich [LspCompletionItem].
///
/// Mapping notes:
///  * `insertText` = `textEdit.newText` → `insertText` → `label`;
///  * `insertTextFormat: 2` (snippet) keeps the raw snippet template in
///    [LspCompletionItem.insertText] and marks [LspCompletionItem.isSnippet];
///    the projection to [CompletionItem] sets the `InsertAsSnippet` rule, so
///    the suggest accept path expands it exactly like the extension-host
///    conversion of a `SnippetString` (`extHostLanguageFeatures.ts:1354-1358`);
///  * `textEdit` may be a `TextEdit` (`{range, newText}`) or an
///    `InsertReplaceEdit` (`{insert, replace, newText}`); [LspCompletionItem.range]
///    is the replacement range and the separate ranges are kept;
///  * `documentation` accepts a string or `MarkupContent` (`value` is used);
///  * `additionalTextEdits`, `command`, `preselect`, `tags`, `data` and
///    `insertTextMode` (`1` = asIs, `2` = adjustIndentation; other values are
///    ignored) are preserved on the rich type; [toCompletionItem] forwards
///    `command`/`data`/`insertTextMode` to the typed `CompletionItem` fields.
LspCompletionItem lspCompletionItemFromJson(Object? json) {
  final Map<String, Object?> map = _object(json, 'CompletionItem');
  final String label = _string(map['label'], 'CompletionItem.label');

  final List<MonacoTextEdit> additionalTextEdits;
  final Object? rawAdditional = map['additionalTextEdits'];
  additionalTextEdits = rawAdditional == null
      ? const <MonacoTextEdit>[]
      : lspTextEditsFromJson(rawAdditional);

  String? insertText;
  Range? range;
  Range? insertRange;
  Range? replaceRange;
  final Object? rawTextEdit = map['textEdit'];
  if (rawTextEdit != null) {
    final Map<String, Object?> textEdit = _object(
      rawTextEdit,
      'CompletionItem.textEdit',
    );
    insertText = _string(
      textEdit['newText'],
      'CompletionItem.textEdit.newText',
    );
    final Object? rawRange = textEdit['range'];
    final Object? rawInsert = textEdit['insert'];
    final Object? rawReplace = textEdit['replace'];
    if (rawRange is Map) {
      range = _range(rawRange, 'CompletionItem.textEdit.range');
    } else if (rawInsert is Map && rawReplace is Map) {
      insertRange = _range(rawInsert, 'CompletionItem.textEdit.insert');
      replaceRange = _range(rawReplace, 'CompletionItem.textEdit.replace');
      range = replaceRange;
    } else {
      throw const FormatException(
        'LSP CompletionItem.textEdit must contain range or insert/replace',
      );
    }
  }
  insertText ??= _optionalString(
    map['insertText'],
    'CompletionItem.insertText',
  );
  if (range == null && map['range'] is Map) {
    range = _range(map['range'], 'CompletionItem.range');
  }

  final bool isSnippet = _optionalInt(map['insertTextFormat']) == 2;
  final String resolvedInsertText = insertText ?? label;

  final List<String> commitCharacters = <String>[
    for (final Object? entry
        in map['commitCharacters'] is List
            ? map['commitCharacters']! as List
            : const <Object?>[])
      if (entry is String) entry,
  ];
  final List<int> tags = <int>[
    for (final Object? entry
        in map['tags'] is List ? map['tags']! as List : const <Object?>[])
      if (entry is num) entry.toInt(),
  ];
  final CompletionItemInsertTextMode? insertTextMode =
      CompletionItemInsertTextMode.fromLspValue(
        _optionalInt(map['insertTextMode']),
      );

  return LspCompletionItem(
    label: label,
    insertText: resolvedInsertText,
    kind: lspCompletionItemKindToMonaco(_optionalInt(map['kind'])),
    detail: _optionalString(map['detail'], 'CompletionItem.detail'),
    documentation: _markupText(
      map['documentation'],
      'CompletionItem.documentation',
    ),
    isSnippet: isSnippet,
    sortText: _optionalString(map['sortText'], 'CompletionItem.sortText'),
    filterText: _optionalString(map['filterText'], 'CompletionItem.filterText'),
    commitCharacters: commitCharacters,
    range: range,
    insertRange: insertRange,
    replaceRange: replaceRange,
    additionalTextEdits: additionalTextEdits,
    command: map['command'] == null ? null : lspCommandFromJson(map['command']),
    preselect: map['preselect'] == true,
    tags: tags,
    data: map['data'],
    insertTextMode: insertTextMode,
    raw: Map<String, Object?>.unmodifiable(map),
  );
}

/// Converts an LSP completion result: `CompletionItem[] | CompletionList`.
///
/// Malformed items are skipped. `isIncomplete` is `true` only for the
/// `CompletionList` form with `isIncomplete: true`.
LspCompletionResult lspCompletionResultFromJson(Object? json) {
  if (json is List) {
    return LspCompletionResult(items: _completionItems(json));
  }
  final Map<String, Object?> map = _object(json, 'CompletionList');
  final Object? rawItems = map['items'];
  if (rawItems is! List) {
    throw const FormatException('LSP CompletionList.items must be an array');
  }
  return LspCompletionResult(
    items: _completionItems(rawItems),
    isIncomplete: map['isIncomplete'] == true,
  );
}

List<LspCompletionItem> _completionItems(List<Object?> rawItems) {
  final List<LspCompletionItem> items = <LspCompletionItem>[];
  for (final Object? raw in rawItems) {
    try {
      items.add(lspCompletionItemFromJson(raw));
    } on FormatException {
      // Skip the malformed item; valid siblings still reach the host.
    }
  }
  return items;
}

// ---------------------------------------------------------------------------
// Locations (definition / declaration / implementation / type definition /
// references)
// ---------------------------------------------------------------------------

/// Converts one LSP `Location` or `LocationLink`.
///
/// For a `LocationLink`, [MonacoLocation.uri] is `targetUri` and
/// [MonacoLocation.range] is `targetSelectionRange` (falling back to
/// `targetRange`), because the existing type has a single range and navigation
/// should land on the selected symbol (VS Code resolves links through
/// `targetSelectionRange`). Upstream monaco-lsp-client keeps both ranges; this
/// is a documented limitation of [MonacoLocation].
MonacoLocation lspLocationFromJson(Object? json) {
  final Map<String, Object?> map = _object(json, 'Location');
  final Object? targetUri = map['targetUri'];
  if (targetUri != null) {
    final Object? selection = map['targetSelectionRange'];
    final Object? targetRange = map['targetRange'];
    final Range range = selection is Map
        ? _range(selection, 'LocationLink.targetSelectionRange')
        : _range(targetRange, 'LocationLink.targetRange');
    return MonacoLocation(
      uri: _string(targetUri, 'LocationLink.targetUri'),
      range: range,
    );
  }
  return MonacoLocation(
    uri: _string(map['uri'], 'Location.uri'),
    range: _range(map['range'], 'Location.range'),
  );
}

/// Converts a go-to/reference result: `Location | LocationLink | (Location |
/// LocationLink)[] | null`.
///
/// `null` → `null` (no locations); a single object → one-element list; array
/// entries that fail conversion are skipped.
List<MonacoLocation>? lspLocationsFromJson(Object? json) {
  if (json == null) return null;
  if (json is Map) {
    return <MonacoLocation>[lspLocationFromJson(json)];
  }
  if (json is List) {
    final List<MonacoLocation> locations = <MonacoLocation>[];
    for (final Object? raw in json) {
      try {
        locations.add(lspLocationFromJson(raw));
      } on FormatException {
        // Skip the malformed location.
      }
    }
    return locations;
  }
  throw FormatException(
    'LSP location result must be an object, array or null, got '
    '${json.runtimeType}',
  );
}

// ---------------------------------------------------------------------------
// Text edits and WorkspaceEdit
// ---------------------------------------------------------------------------

/// Converts one LSP `TextEdit` (or `AnnotatedTextEdit`) to [MonacoTextEdit].
MonacoTextEdit lspTextEditFromJson(Object? json) {
  final Map<String, Object?> map = _object(json, 'TextEdit');
  return MonacoTextEdit(
    range: _range(map['range'], 'TextEdit.range'),
    newText: _string(map['newText'], 'TextEdit.newText'),
  );
}

/// Converts an LSP `TextEdit[]`; malformed entries are skipped.
List<MonacoTextEdit> lspTextEditsFromJson(Object? json) {
  final List<Object?> raw = _array(json, 'TextEdit[]');
  final List<MonacoTextEdit> edits = <MonacoTextEdit>[];
  for (final Object? entry in raw) {
    try {
      edits.add(lspTextEditFromJson(entry));
    } on FormatException {
      // Skip the malformed edit.
    }
  }
  return edits;
}

/// Converts an LSP `WorkspaceEdit` (`changes` and/or `documentChanges`).
///
/// `changes` edits are grouped by URI; `documentChanges` text-document edits
/// keep their optional `textDocument.version` and are flattened into the same
/// list. Malformed edits are skipped; malformed top-level `changes` /
/// `documentChanges` throw [FormatException]. `CreateFile` / `RenameFile` /
/// `DeleteFile` entries are not text edits and are counted in
/// [LspWorkspaceEdit.unsupportedResourceOperations].
LspWorkspaceEdit lspWorkspaceEditFromJson(Object? json) {
  final Map<String, Object?> map = _object(json, 'WorkspaceEdit');
  final List<LspWorkspaceTextEdit> edits = <LspWorkspaceTextEdit>[];
  int unsupportedResourceOperations = 0;

  final Object? rawChanges = map['changes'];
  if (rawChanges != null) {
    final Map<String, Object?> changes = _object(
      rawChanges,
      'WorkspaceEdit.changes',
    );
    for (final MapEntry<String, Object?> entry in changes.entries) {
      final Object? rawEdits = entry.value;
      if (rawEdits is! List) {
        throw FormatException(
          'LSP WorkspaceEdit.changes["${entry.key}"] must be an array',
        );
      }
      for (final Object? rawEdit in rawEdits) {
        try {
          final MonacoTextEdit edit = lspTextEditFromJson(rawEdit);
          edits.add(
            LspWorkspaceTextEdit(
              uri: entry.key,
              range: edit.range,
              newText: edit.newText,
            ),
          );
        } on FormatException {
          // Skip the malformed edit.
        }
      }
    }
  }

  final Object? rawDocumentChanges = map['documentChanges'];
  if (rawDocumentChanges != null) {
    final List<Object?> documentChanges = _array(
      rawDocumentChanges,
      'WorkspaceEdit.documentChanges',
    );
    for (final Object? rawChange in documentChanges) {
      if (rawChange is! Map) {
        unsupportedResourceOperations++;
        continue;
      }
      final Map<String, Object?> change = Map<String, Object?>.from(rawChange);
      final Object? rawTextDocument = change['textDocument'];
      if (rawTextDocument == null) {
        // CreateFile / RenameFile / DeleteFile: not representable as text edits.
        unsupportedResourceOperations++;
        continue;
      }
      final Map<String, Object?> textDocument = _object(
        rawTextDocument,
        'TextDocumentEdit.textDocument',
      );
      final String uri = _string(
        textDocument['uri'],
        'TextDocumentEdit.textDocument.uri',
      );
      final int? version = _optionalInt(textDocument['version']);
      final Object? rawEdits = change['edits'];
      if (rawEdits is! List) continue;
      for (final Object? rawEdit in rawEdits) {
        try {
          final MonacoTextEdit edit = lspTextEditFromJson(rawEdit);
          edits.add(
            LspWorkspaceTextEdit(
              uri: uri,
              range: edit.range,
              newText: edit.newText,
              version: version,
            ),
          );
        } on FormatException {
          // Skip the malformed edit.
        }
      }
    }
  }

  return LspWorkspaceEdit(
    edits: edits,
    unsupportedResourceOperations: unsupportedResourceOperations,
  );
}

// ---------------------------------------------------------------------------
// Rename
// ---------------------------------------------------------------------------

/// Converts an LSP `textDocument/prepareRename` result to [RenamePrepareResult].
///
///  * `null` → `null` (the server cannot prepare a rename here; the existing
///    service falls back to the next provider / default word behaviour, which
///    is how VS Code treats a `null` result);
///  * `{defaultBehavior: true}` → an empty [RenamePrepareResult] (use the
///    default word at the position);
///  * `{defaultBehavior: false}` → a rejection with a generic reason, because
///    [RenamePrepareResult] has no boolean field and the server sent no text;
///  * `Range` → range only, `{range, placeholder}` → both.
RenamePrepareResult? lspRenamePrepareResultFromJson(Object? json) {
  if (json == null) return null;
  final Map<String, Object?> map = _object(json, 'PrepareRenameResult');
  if (map.containsKey('defaultBehavior')) {
    if (map['defaultBehavior'] == true) return const RenamePrepareResult();
    return const RenamePrepareResult(
      rejectReason: 'Rename is not allowed at this position',
    );
  }
  if (map.containsKey('range')) {
    return RenamePrepareResult(
      range: _range(map['range'], 'PrepareRenameResult.range'),
      placeholder: _optionalString(
        map['placeholder'],
        'PrepareRenameResult.placeholder',
      ),
    );
  }
  if (map.containsKey('start') && map.containsKey('end')) {
    return RenamePrepareResult(range: _range(map, 'PrepareRenameResult'));
  }
  throw const FormatException(
    'LSP PrepareRenameResult must be a Range, {range, placeholder} or '
    '{defaultBehavior}',
  );
}

// ---------------------------------------------------------------------------
// Document symbols
// ---------------------------------------------------------------------------

/// LSP `SymbolKind` (1..26) → the string carried by [DocumentSymbol.kind].
///
/// The repo's [DocumentSymbol.kind] is a free-form string; existing built-in
/// providers use lowercase names (`'function'`, `'class'`, `'module'`, …), so
/// LSP kinds use lowerCamelCase names (`'enumMember'`, `'typeParameter'`).
/// Unknown kinds → `null`.
String? lspSymbolKindToName(int? kind) {
  switch (kind) {
    case 1:
      return 'file';
    case 2:
      return 'module';
    case 3:
      return 'namespace';
    case 4:
      return 'package';
    case 5:
      return 'class';
    case 6:
      return 'method';
    case 7:
      return 'property';
    case 8:
      return 'field';
    case 9:
      return 'constructor';
    case 10:
      return 'enum';
    case 11:
      return 'interface';
    case 12:
      return 'function';
    case 13:
      return 'variable';
    case 14:
      return 'constant';
    case 15:
      return 'string';
    case 16:
      return 'number';
    case 17:
      return 'boolean';
    case 18:
      return 'array';
    case 19:
      return 'object';
    case 20:
      return 'key';
    case 21:
      return 'null';
    case 22:
      return 'enumMember';
    case 23:
      return 'struct';
    case 24:
      return 'event';
    case 25:
      return 'operator';
    case 26:
      return 'typeParameter';
    default:
      return null;
  }
}

/// Converts an LSP `textDocument/documentSymbol` result.
///
/// Both response shapes are accepted:
///  * `DocumentSymbol[]` (hierarchical, `range` + `selectionRange` + optional
///    `children`) → mapped recursively;
///  * `SymbolInformation[]` (`location`) → flat symbols; entries whose
///    `location.uri` does not match [uri] are dropped because
///    [DocumentSymbol] has no URI field (a documented gap). `selectionRange`
///    equals `range`, matching upstream. `tags` and `containerName` are
///    dropped.
///
/// `tags` on `DocumentSymbol` and `deprecated` are not representable either.
/// Malformed symbols (and malformed children) are skipped.
List<DocumentSymbol> lspDocumentSymbolsFromJson(Object? json, {String? uri}) {
  final List<Object?> raw = _array(json, 'DocumentSymbol[]');
  if (raw.isEmpty) return const <DocumentSymbol>[];
  final Object? first = raw.first;
  if (first is! Map) {
    throw FormatException(
      'LSP document symbols must be objects, got ${first.runtimeType}',
    );
  }
  final bool symbolInformation = first.containsKey('location');
  final List<DocumentSymbol> result = <DocumentSymbol>[];
  for (final Object? entry in raw) {
    try {
      if (symbolInformation) {
        final DocumentSymbol? symbol = _symbolInformationFromJson(entry, uri);
        if (symbol != null) result.add(symbol);
      } else {
        result.add(_documentSymbolFromJson(entry));
      }
    } on FormatException {
      // Skip the malformed symbol.
    }
  }
  return result;
}

DocumentSymbol _documentSymbolFromJson(Object? json) {
  final Map<String, Object?> map = _object(json, 'DocumentSymbol');
  final String name = _string(map['name'], 'DocumentSymbol.name');
  final Range range = _range(map['range'], 'DocumentSymbol.range');
  final Range selectionRange = _range(
    map['selectionRange'],
    'DocumentSymbol.selectionRange',
  );
  final List<DocumentSymbol> children = <DocumentSymbol>[];
  final Object? rawChildren = map['children'];
  if (rawChildren != null) {
    for (final Object? rawChild in _array(
      rawChildren,
      'DocumentSymbol.children',
    )) {
      try {
        children.add(_documentSymbolFromJson(rawChild));
      } on FormatException {
        // Skip the malformed child.
      }
    }
  }
  return DocumentSymbol(
    name: name,
    detail: _optionalString(map['detail'], 'DocumentSymbol.detail'),
    kind: lspSymbolKindToName(_optionalInt(map['kind'])),
    range: range,
    selectionRange: selectionRange,
    children: children,
  );
}

DocumentSymbol? _symbolInformationFromJson(Object? json, String? uri) {
  final Map<String, Object?> map = _object(json, 'SymbolInformation');
  final Map<String, Object?> location = _object(
    map['location'],
    'SymbolInformation.location',
  );
  final String locationUri = _string(
    location['uri'],
    'SymbolInformation.location.uri',
  );
  if (uri != null && locationUri.toLowerCase() != uri.toLowerCase()) {
    return null;
  }
  final Range range = _range(
    location['range'],
    'SymbolInformation.location.range',
  );
  return DocumentSymbol(
    name: _string(map['name'], 'SymbolInformation.name'),
    kind: lspSymbolKindToName(_optionalInt(map['kind'])),
    range: range,
    selectionRange: range,
  );
}

// ---------------------------------------------------------------------------
// Folding ranges
// ---------------------------------------------------------------------------

/// Converts an LSP `FoldingRange[]`.
///
/// LSP lines are 0-based inclusive; [MonacoFoldingRange] lines are 1-based
/// inclusive, so both ends are shifted by +1 (matching upstream). `kind` maps
/// `comment`/`imports`/`region` and is `null` for anything else. Character
/// positions and `collapsedText` are not representable in
/// [MonacoFoldingRange] and are dropped. Malformed entries are skipped.
List<MonacoFoldingRange> lspFoldingRangesFromJson(Object? json) {
  final List<Object?> raw = _array(json, 'FoldingRange[]');
  final List<MonacoFoldingRange> ranges = <MonacoFoldingRange>[];
  for (final Object? entry in raw) {
    try {
      final Map<String, Object?> map = _object(entry, 'FoldingRange');
      final int startLine = _integer(
        map['startLine'],
        'FoldingRange.startLine',
      );
      final int endLine = _integer(map['endLine'], 'FoldingRange.endLine');
      final String? kind = _optionalString(map['kind'], 'FoldingRange.kind');
      ranges.add(
        MonacoFoldingRange(
          startLine: startLine + 1,
          endLine: endLine + 1,
          kind: switch (kind) {
            'comment' => FoldingRangeKind.comment,
            'imports' => FoldingRangeKind.imports,
            'region' => FoldingRangeKind.region,
            _ => null,
          },
        ),
      );
    } on FormatException {
      // Skip the malformed range.
    }
  }
  return ranges;
}

// ---------------------------------------------------------------------------
// Code actions
// ---------------------------------------------------------------------------

/// Converts one LSP `Command` (`{title, command, arguments?}`).
LspCommand lspCommandFromJson(Object? json) {
  final Map<String, Object?> map = _object(json, 'Command');
  final Object? rawArguments = map['arguments'];
  if (rawArguments != null && rawArguments is! List) {
    throw const FormatException('LSP Command.arguments must be an array');
  }
  return LspCommand(
    command: _string(map['command'], 'Command.command'),
    title: _string(map['title'], 'Command.title'),
    arguments: rawArguments is List
        ? List<Object?>.from(rawArguments)
        : const <Object?>[],
  );
}

/// Converts one LSP `CodeAction` or `Command`.
///
/// A JSON object whose `command` is a string is an LSP `Command` (no edit);
/// otherwise it is a `CodeAction` whose `command` is a nested Command object.
/// `disabled.reason` becomes [LspCodeAction.disabledReason]; `edit` becomes an
/// [LspWorkspaceEdit]. `kind` strings are passed through (`quickfix`,
/// `refactor.extract`, …), matching the LSP/Monaco shared spelling.
LspCodeAction? lspCodeActionFromJson(Object? json) {
  final Map<String, Object?> map = _object(json, 'CodeAction');
  final String title = _string(map['title'], 'CodeAction.title');
  final Object? rawCommand = map['command'];
  if (rawCommand is String) {
    // LSP Command.
    final Object? rawArguments = map['arguments'];
    if (rawArguments != null && rawArguments is! List) {
      throw const FormatException('LSP Command.arguments must be an array');
    }
    return LspCodeAction(
      title: title,
      command: LspCommand(
        command: rawCommand,
        title: title,
        arguments: rawArguments is List
            ? List<Object?>.from(rawArguments)
            : const <Object?>[],
      ),
    );
  }
  final LspCommand? command = rawCommand == null
      ? null
      : lspCommandFromJson(rawCommand);
  final LspWorkspaceEdit? edit = map['edit'] == null
      ? null
      : lspWorkspaceEditFromJson(map['edit']);
  final Object? rawDisabled = map['disabled'];
  String? disabledReason;
  if (rawDisabled is Map) {
    disabledReason = _optionalString(
      rawDisabled['reason'],
      'CodeAction.disabled.reason',
    );
  } else if (rawDisabled is String) {
    disabledReason = rawDisabled;
  } else if (rawDisabled != null) {
    throw const FormatException(
      'LSP CodeAction.disabled must be an object or string',
    );
  }
  return LspCodeAction(
    title: title,
    kind: _optionalString(map['kind'], 'CodeAction.kind'),
    edit: edit,
    command: command,
    disabledReason: disabledReason,
    isPreferred: map['isPreferred'] == true,
    data: map['data'],
    raw: Map<String, Object?>.unmodifiable(map),
  );
}

/// Converts an LSP `textDocument/codeAction` result: `(CodeAction | Command)[]`
/// or a single `CodeAction`/`Command`. Malformed entries are skipped.
List<LspCodeAction> lspCodeActionsFromJson(Object? json) {
  final List<Object?> raw;
  if (json is List) {
    raw = List<Object?>.from(json);
  } else if (json is Map) {
    raw = <Object?>[json];
  } else {
    throw FormatException(
      'LSP code action result must be an array or object, got '
      '${json.runtimeType}',
    );
  }
  final List<LspCodeAction> actions = <LspCodeAction>[];
  for (final Object? entry in raw) {
    try {
      final LspCodeAction? action = lspCodeActionFromJson(entry);
      if (action != null) actions.add(action);
    } on FormatException {
      // Skip the malformed action.
    }
  }
  return actions;
}

// ---------------------------------------------------------------------------
// Signature help
// ---------------------------------------------------------------------------

/// Converts an LSP `SignatureHelp` result.
///
/// `null` result or a response without usable signatures yields `null`
/// (nothing to show). `documentation` accepts a string or `MarkupContent`;
/// parameter labels given as `[start, end]` offsets are sliced out of the
/// signature label (invalid offsets fall back to the raw JSON spelling).
/// `activeSignature`/`activeParameter` are clamped to the available range so
/// the UI never indexes out of bounds.
SignatureHelp? lspSignatureHelpFromJson(Object? json) {
  if (json == null) return null;
  final Map<String, Object?> map = _object(json, 'SignatureHelp');
  final List<Object?> rawSignatures = _array(
    map['signatures'],
    'SignatureHelp.signatures',
  );
  final List<SignatureInformation> signatures = <SignatureInformation>[];
  for (final Object? rawSignature in rawSignatures) {
    try {
      signatures.add(_signatureInformationFromJson(rawSignature));
    } on FormatException {
      // Skip the malformed signature.
    }
  }
  if (signatures.isEmpty) return null;
  final int activeSignature = (_optionalInt(map['activeSignature']) ?? 0).clamp(
    0,
    signatures.length - 1,
  );
  final SignatureInformation active = signatures[activeSignature];
  final int maxParameter = active.parameters.isEmpty
      ? 0
      : active.parameters.length - 1;
  final int activeParameter = (_optionalInt(map['activeParameter']) ?? 0).clamp(
    0,
    maxParameter,
  );
  return SignatureHelp(
    signatures: signatures,
    activeSignature: activeSignature,
    activeParameter: activeParameter,
  );
}

SignatureInformation _signatureInformationFromJson(Object? json) {
  final Map<String, Object?> map = _object(json, 'SignatureInformation');
  final String label = _string(map['label'], 'SignatureInformation.label');
  final List<ParameterInformation> parameters = <ParameterInformation>[];
  final Object? rawParameters = map['parameters'];
  if (rawParameters != null) {
    for (final Object? rawParameter in _array(
      rawParameters,
      'SignatureInformation.parameters',
    )) {
      try {
        final Map<String, Object?> parameter = _object(
          rawParameter,
          'ParameterInformation',
        );
        parameters.add(
          ParameterInformation(
            label: _parameterLabel(parameter['label'], label),
            documentation: _markupText(
              parameter['documentation'],
              'ParameterInformation.documentation',
            ),
          ),
        );
      } on FormatException {
        // Skip the malformed parameter.
      }
    }
  }
  return SignatureInformation(
    label: label,
    documentation: _markupText(
      map['documentation'],
      'SignatureInformation.documentation',
    ),
    parameters: parameters,
  );
}

String _parameterLabel(Object? value, String signatureLabel) {
  if (value is String) return value;
  if (value is List &&
      value.length == 2 &&
      value[0] is num &&
      value[1] is num) {
    final int length = signatureLabel.length;
    final int start = (value[0] as num).toInt().clamp(0, length);
    final int end = (value[1] as num).toInt().clamp(start, length);
    return signatureLabel.substring(start, end);
  }
  if (value != null) return value.toString();
  throw const FormatException(
    'LSP ParameterInformation.label must be a string or [start, end]',
  );
}

// ---------------------------------------------------------------------------
// Document highlight
// ---------------------------------------------------------------------------

/// Converts an LSP `DocumentHighlight[]`.
///
/// `kind`: 1 text, 2 read, 3 write; omitted/unknown → [DocumentHighlightKind.text].
/// Malformed entries are skipped.
List<DocumentHighlight> lspDocumentHighlightsFromJson(Object? json) {
  final List<Object?> raw = _array(json, 'DocumentHighlight[]');
  final List<DocumentHighlight> highlights = <DocumentHighlight>[];
  for (final Object? entry in raw) {
    try {
      final Map<String, Object?> map = _object(entry, 'DocumentHighlight');
      highlights.add(
        DocumentHighlight(
          range: _range(map['range'], 'DocumentHighlight.range'),
          kind: switch (_optionalInt(map['kind'])) {
            2 => DocumentHighlightKind.read,
            3 => DocumentHighlightKind.write,
            _ => DocumentHighlightKind.text,
          },
        ),
      );
    } on FormatException {
      // Skip the malformed highlight.
    }
  }
  return highlights;
}

// ---------------------------------------------------------------------------
// Selection ranges
// ---------------------------------------------------------------------------

/// Converts an LSP `SelectionRange[]` (one entry per requested position) into
/// chains ordered innermost → outermost, matching [SelectionRangeProvider].
///
/// The outer list always has the same length as the server response; a
/// malformed entry produces an empty chain (the existing
/// [SelectionRangeService] then rejects a mismatched result on its own). A
/// malformed `parent` ends the chain at the last valid range.
List<List<SelectionRange>> lspSelectionRangesFromJson(Object? json) {
  final List<Object?> raw = _array(json, 'SelectionRange[]');
  final List<List<SelectionRange>> result = <List<SelectionRange>>[];
  for (final Object? entry in raw) {
    final List<SelectionRange> chain = <SelectionRange>[];
    Object? current = entry;
    while (current is Map) {
      final Map<String, Object?> map = Map<String, Object?>.from(current);
      try {
        chain.add(
          SelectionRange(range: _range(map['range'], 'SelectionRange.range')),
        );
      } on FormatException {
        break;
      }
      current = map['parent'];
    }
    result.add(chain);
  }
  return result;
}

// ---------------------------------------------------------------------------
// Document links
// ---------------------------------------------------------------------------

/// Converts an LSP `DocumentLink[]`.
///
/// `data` is dropped because [MonacoDocumentLink] has no field for it and
/// `documentLink/resolve` is not part of this bridge. Malformed entries are
/// skipped.
List<MonacoDocumentLink> lspDocumentLinksFromJson(Object? json) {
  final List<Object?> raw = _array(json, 'DocumentLink[]');
  final List<MonacoDocumentLink> links = <MonacoDocumentLink>[];
  for (final Object? entry in raw) {
    try {
      final Map<String, Object?> map = _object(entry, 'DocumentLink');
      links.add(
        MonacoDocumentLink(
          range: _range(map['range'], 'DocumentLink.range'),
          target: _optionalString(map['target'], 'DocumentLink.target'),
          tooltip: _optionalString(map['tooltip'], 'DocumentLink.tooltip'),
        ),
      );
    } on FormatException {
      // Skip the malformed link.
    }
  }
  return links;
}

// ---------------------------------------------------------------------------
// Formatting options
// ---------------------------------------------------------------------------

/// LSP `FormattingOptions` from the existing [MonacoFormattingOptions].
Map<String, Object?> lspFormattingOptionsToJson(
  MonacoFormattingOptions options,
) => <String, Object?>{
  'tabSize': options.tabSize,
  'insertSpaces': options.insertSpaces,
};

// ---------------------------------------------------------------------------
// Shared JSON re-encoding helpers (resolve round trips)
// ---------------------------------------------------------------------------

/// Merges a server `resolve` response over the original request object.
///
/// Resolution responses may repeat or omit fields; overlaying them on the
/// request object preserves `data` and unchanged fields. Throws
/// [FormatException] when [overlay] is not a JSON object.
Map<String, Object?> lspMergeResolveJson(
  Map<String, Object?> base,
  Object? overlay,
  String what,
) {
  if (overlay is! Map) {
    throw FormatException(
      'LSP $what must be a JSON object, got ${overlay.runtimeType}',
    );
  }
  return <String, Object?>{...base, ...Map<String, Object?>.from(overlay)};
}

/// Re-encodes one LSP `Command` (`{title, command, arguments?}`).
///
/// `arguments` is omitted when empty, matching the wire shape most servers
/// send; an explicitly empty `arguments: []` is semantically equivalent.
Map<String, Object?> lspCommandToJson(LspCommand command) => <String, Object?>{
  'title': command.title,
  'command': command.command,
  if (command.arguments.isNotEmpty) 'arguments': command.arguments,
};

/// Re-encodes one [MonacoTextEdit] as an LSP `TextEdit`.
Map<String, Object?> lspTextEditToJson(MonacoTextEdit edit) =>
    <String, Object?>{
      'range': monacoRangeToLspRange(edit.range).toJson(),
      'newText': edit.newText,
    };

/// Re-encodes a [LspWorkspaceEdit] as a `changes`-only `WorkspaceEdit`.
///
/// Used only as a fallback for host-constructed edits; server-sent edits keep
/// their original JSON (`raw`) and are sent back verbatim.
Map<String, Object?> lspWorkspaceEditToJson(LspWorkspaceEdit edit) {
  final Map<String, Object?> changes = <String, Object?>{};
  for (final LspWorkspaceTextEdit textEdit in edit.edits) {
    final List<Object?> list =
        changes.putIfAbsent(textEdit.uri, () => <Object?>[])! as List<Object?>;
    list.add(<String, Object?>{
      'range': monacoRangeToLspRange(textEdit.range).toJson(),
      'newText': textEdit.newText,
    });
  }
  return <String, Object?>{'changes': changes};
}

// ---------------------------------------------------------------------------
// Code lens
// ---------------------------------------------------------------------------

/// Converts one LSP `CodeLens` (`{range, command?, data?}`).
LspCodeLens lspCodeLensFromJson(Object? json) {
  final Map<String, Object?> map = _object(json, 'CodeLens');
  return LspCodeLens(
    range: _range(map['range'], 'CodeLens.range'),
    command: map['command'] == null ? null : lspCommandFromJson(map['command']),
    data: map['data'],
    raw: Map<String, Object?>.unmodifiable(map),
  );
}

/// Converts an LSP `textDocument/codeLens` result (`CodeLens[] | null`).
///
/// `null` → `null`; malformed entries are skipped. The array is required to be
/// an array when non-null.
List<LspCodeLens>? lspCodeLensesFromJson(Object? json) {
  if (json == null) return null;
  final List<Object?> raw = _array(json, 'CodeLens[]');
  final List<LspCodeLens> lenses = <LspCodeLens>[];
  for (final Object? entry in raw) {
    try {
      lenses.add(lspCodeLensFromJson(entry));
    } on FormatException {
      // Skip the malformed lens.
    }
  }
  return lenses;
}

/// Re-encodes a [LspCodeLens] for `codeLens/resolve`.
///
/// The original server JSON is sent verbatim when available; a
/// host-constructed lens falls back to `{range, command?, data?}`.
Map<String, Object?> lspCodeLensToJson(LspCodeLens lens) {
  final Map<String, Object?>? raw = lens.raw;
  if (raw != null) return Map<String, Object?>.from(raw);
  return <String, Object?>{
    'range': monacoRangeToLspRange(lens.range).toJson(),
    if (lens.command != null) 'command': lspCommandToJson(lens.command!),
    if (lens.data != null) 'data': lens.data,
  };
}

// ---------------------------------------------------------------------------
// Inlay hints
// ---------------------------------------------------------------------------

/// Converts an LSP `InlayHintKind` code (`1` type, `2` parameter).
///
/// Omitted/unknown kinds map to [InlayHintKind.other].
InlayHintKind lspInlayHintKindToMonaco(int? kind) => switch (kind) {
  1 => InlayHintKind.type,
  2 => InlayHintKind.parameter,
  _ => InlayHintKind.other,
};

/// Converts `InlayHint.label` (`string | InlayHintLabelPart[]`) to text.
///
/// Label parts are concatenated in order, matching how they render as one
/// label; part `location`/`command`/`tooltip` are not representable on
/// [LspInlayHint.label] and are dropped.
String lspInlayHintLabelToText(Object? label) {
  if (label is String) return label;
  if (label is List) {
    final StringBuffer buffer = StringBuffer();
    for (final Object? entry in label) {
      final Map<String, Object?> part = _object(entry, 'InlayHintLabelPart');
      buffer.write(_string(part['value'], 'InlayHintLabelPart.value'));
    }
    return buffer.toString();
  }
  throw FormatException(
    'LSP InlayHint.label must be a string or an array of label parts, got '
    '${label.runtimeType}',
  );
}

/// Converts one LSP `InlayHint`.
///
/// `paddingLeft`/`paddingRight` default to `false` when omitted (LSP default),
/// not to [MonacoInlayHint]'s `true`; the explicit values are stored on
/// [LspInlayHint].
LspInlayHint lspInlayHintFromJson(Object? json) {
  final Map<String, Object?> map = _object(json, 'InlayHint');
  final Object? rawTextEdits = map['textEdits'];
  return LspInlayHint(
    position: lspPositionToMonacoPosition(
      LspPosition.fromJson(map['position']),
    ),
    label: lspInlayHintLabelToText(map['label']),
    kind: lspInlayHintKindToMonaco(_optionalInt(map['kind'])),
    paddingLeft: map['paddingLeft'] == true,
    paddingRight: map['paddingRight'] == true,
    tooltip: _markupText(map['tooltip'], 'InlayHint.tooltip'),
    textEdits: rawTextEdits == null
        ? const <MonacoTextEdit>[]
        : lspTextEditsFromJson(rawTextEdits),
    data: map['data'],
    raw: Map<String, Object?>.unmodifiable(map),
  );
}

/// Converts an LSP `textDocument/inlayHint` result (`InlayHint[] | null`).
///
/// `null` → `null`; malformed entries are skipped.
List<LspInlayHint>? lspInlayHintsFromJson(Object? json) {
  if (json == null) return null;
  final List<Object?> raw = _array(json, 'InlayHint[]');
  final List<LspInlayHint> hints = <LspInlayHint>[];
  for (final Object? entry in raw) {
    try {
      hints.add(lspInlayHintFromJson(entry));
    } on FormatException {
      // Skip the malformed hint.
    }
  }
  return hints;
}

/// Re-encodes a [LspInlayHint] for `inlayHint/resolve`.
///
/// The original server JSON is sent verbatim when available (preserving label
/// parts and `data`); a host-constructed hint falls back to
/// `{position, label, kind?, paddingLeft?, paddingRight?, tooltip?, textEdits?,
/// data?}`.
Map<String, Object?> lspInlayHintToJson(LspInlayHint hint) {
  final Map<String, Object?>? raw = hint.raw;
  if (raw != null) return Map<String, Object?>.from(raw);
  return <String, Object?>{
    'position': monacoPositionToLspPosition(hint.position).toJson(),
    'label': hint.label,
    if (hint.kind == InlayHintKind.type)
      'kind': 1
    else if (hint.kind == InlayHintKind.parameter)
      'kind': 2,
    if (hint.paddingLeft) 'paddingLeft': true,
    if (hint.paddingRight) 'paddingRight': true,
    if (hint.tooltip != null) 'tooltip': hint.tooltip,
    if (hint.textEdits.isNotEmpty)
      'textEdits': <Map<String, Object?>>[
        for (final MonacoTextEdit edit in hint.textEdits)
          lspTextEditToJson(edit),
      ],
    if (hint.data != null) 'data': hint.data,
  };
}

// ---------------------------------------------------------------------------
// Semantic tokens
// ---------------------------------------------------------------------------

/// Reads the `semanticTokensProvider.legend` from server capabilities.
///
/// Missing/invalid entries yield an empty legend rather than throwing: a
/// server that advertises `semanticTokensProvider` without a usable legend can
/// still answer, but its tokens cannot be mapped to type names and are
/// skipped by [lspDecodeSemanticTokensData].
SemanticTokensLegend lspSemanticTokensLegendFromCapabilities(
  Map<String, Object?>? capabilities,
) {
  final Object? provider = capabilities?['semanticTokensProvider'];
  final Object? legend = provider is Map ? provider['legend'] : null;
  if (legend is! Map) return const SemanticTokensLegend();
  final Object? rawTypes = legend['tokenTypes'];
  final Object? rawModifiers = legend['tokenModifiers'];
  return SemanticTokensLegend(
    tokenTypes: <String>[
      if (rawTypes is List)
        for (final Object? entry in rawTypes)
          if (entry is String) entry,
    ],
    tokenModifiers: <String>[
      if (rawModifiers is List)
        for (final Object? entry in rawModifiers)
          if (entry is String) entry,
    ],
  );
}

/// Validates an LSP semantic-tokens `data` array.
///
/// Every entry must be a non-negative integer. Relative encoding is decoded by
/// [lspDecodeSemanticTokensData].
List<int> lspSemanticTokensDataFromJson(Object? json) {
  final List<Object?> raw = _array(json, 'SemanticTokens.data');
  final List<int> data = <int>[];
  for (final Object? entry in raw) {
    final int value = _integer(entry, 'SemanticTokens.data entry');
    if (value < 0) {
      throw FormatException(
        'LSP SemanticTokens.data entries must be non-negative, got $value',
      );
    }
    data.add(value);
  }
  return data;
}

/// Decodes the flat LSP `data` array into [SemanticToken]s.
///
/// Each group of five integers is `(deltaLine, deltaStart, length, tokenType,
/// tokenModifiers)`:
///  * `line += deltaLine`; when `deltaLine == 0`, `character += deltaStart`,
///    otherwise `character = deltaStart` (absolute start on the new line);
///  * `length` is in UTF-16 code units, matching [SemanticToken.length];
///  * `tokenType` indexes `legend.tokenTypes`; an out-of-range index makes the
///    entry unmappable and is skipped (its delta still advances the cursor);
///  * `tokenModifiers` is a bit set over `legend.tokenModifiers`; bits beyond
///    the legend are ignored.
///
/// Throws [FormatException] when the array length is not a multiple of five or
/// an entry is negative. There is no +1 shift: [SemanticToken] is 0-based.
List<SemanticToken> lspDecodeSemanticTokensData(
  List<int> data,
  SemanticTokensLegend legend,
) {
  if (data.length % 5 != 0) {
    throw FormatException(
      'LSP SemanticTokens.data length must be a multiple of 5, got '
      '${data.length}',
    );
  }
  final List<SemanticToken> tokens = <SemanticToken>[];
  int line = 0;
  int character = 0;
  for (int i = 0; i < data.length; i += 5) {
    final int deltaLine = data[i];
    final int deltaStart = data[i + 1];
    final int length = data[i + 2];
    final int typeIndex = data[i + 3];
    final int modifierBits = data[i + 4];
    if (deltaLine < 0 || deltaStart < 0 || length < 0 || typeIndex < 0) {
      throw FormatException(
        'LSP SemanticTokens.data has a negative value at index $i',
      );
    }
    line += deltaLine;
    character = deltaLine == 0 ? character + deltaStart : deltaStart;
    if (typeIndex >= legend.tokenTypes.length) continue;
    final List<String> modifiers = <String>[];
    for (int bit = 0; bit < legend.tokenModifiers.length; bit++) {
      if ((modifierBits & (1 << bit)) != 0) {
        modifiers.add(legend.tokenModifiers[bit]);
      }
    }
    tokens.add(
      SemanticToken(
        line: line,
        character: character,
        length: length,
        tokenType: legend.tokenTypes[typeIndex],
        tokenModifiers: modifiers,
      ),
    );
  }
  return tokens;
}

/// Parses a `SemanticTokensDelta.edits` array.
List<LspSemanticTokensEdit> lspSemanticTokensEditsFromJson(Object? json) {
  final List<Object?> raw = _array(json, 'SemanticTokensDelta.edits');
  final List<LspSemanticTokensEdit> edits = <LspSemanticTokensEdit>[];
  for (final Object? entry in raw) {
    final Map<String, Object?> map = _object(entry, 'SemanticTokensEdit');
    final int start = _integer(map['start'], 'SemanticTokensEdit.start');
    final int deleteCount = _integer(
      map['deleteCount'],
      'SemanticTokensEdit.deleteCount',
    );
    if (start < 0 || deleteCount < 0) {
      throw FormatException(
        'LSP SemanticTokensEdit start/deleteCount must be non-negative',
      );
    }
    final Object? rawData = map['data'];
    edits.add(
      LspSemanticTokensEdit(
        start: start,
        deleteCount: deleteCount,
        data: rawData == null ? null : lspSemanticTokensDataFromJson(rawData),
      ),
    );
  }
  return edits;
}

/// Applies delta [edits] to the previous flat `data` array.
///
/// Edit `start`/`deleteCount` are offsets into the *previous* array (the same
/// coordinate space VS Code's `SemanticTokensEdits` application uses); edits
/// may be given in any order but must not overlap. Throws [FormatException]
/// for out-of-bounds/overlapping ranges or when replacement `data` is not a
/// multiple of five entries.
List<int> lspApplySemanticTokensEdits(
  List<int> previous,
  List<LspSemanticTokensEdit> edits,
) {
  if (edits.isEmpty) return List<int>.of(previous);
  final List<LspSemanticTokensEdit> sorted =
      List<LspSemanticTokensEdit>.of(edits)..sort(
        (LspSemanticTokensEdit a, LspSemanticTokensEdit b) =>
            a.start.compareTo(b.start),
      );
  final List<int> result = <int>[];
  int cursor = 0;
  for (final LspSemanticTokensEdit edit in sorted) {
    if (edit.start < 0 ||
        edit.deleteCount < 0 ||
        edit.start < cursor ||
        edit.start + edit.deleteCount > previous.length) {
      throw FormatException(
        'LSP SemanticTokensEdit range (${edit.start}, ${edit.deleteCount}) '
        'is invalid for data length ${previous.length}',
      );
    }
    final List<int> replacement = edit.data ?? const <int>[];
    if (replacement.length % 5 != 0) {
      throw FormatException(
        'LSP SemanticTokensEdit.data length must be a multiple of 5, got '
        '${replacement.length}',
      );
    }
    if (replacement.any((int value) => value < 0)) {
      throw FormatException(
        'LSP SemanticTokensEdit.data entries must be non-negative',
      );
    }
    result.addAll(previous.sublist(cursor, edit.start));
    result.addAll(replacement);
    cursor = edit.start + edit.deleteCount;
  }
  result.addAll(previous.sublist(cursor));
  return result;
}

String? _semanticTokensResultId(Map<String, Object?> map) =>
    _optionalString(map['resultId'], 'SemanticTokens.resultId');

/// Converts an LSP `SemanticTokens` result (`{resultId?, data}`).
LspSemanticTokensResult lspSemanticTokensFullFromJson(
  Object? json,
  SemanticTokensLegend legend,
) {
  final Map<String, Object?> map = _object(json, 'SemanticTokens');
  final List<int> data = lspSemanticTokensDataFromJson(map['data']);
  return LspSemanticTokensResult(
    resultId: _semanticTokensResultId(map),
    rawData: data,
    tokens: lspDecodeSemanticTokensData(data, legend),
  );
}

/// Converts an LSP `textDocument/semanticTokens/range` result.
///
/// The range response has the same `{resultId?, data}` shape; `resultId` is
/// preserved on the rich result but never used to drive deltas.
LspSemanticTokensResult lspSemanticTokensRangeFromJson(
  Object? json,
  SemanticTokensLegend legend,
) => lspSemanticTokensFullFromJson(json, legend);

/// Converts a `textDocument/semanticTokens/full/delta` result.
///
/// The response is either a `SemanticTokensDelta` (`{resultId?, edits}`) or a
/// full `SemanticTokens` (`{resultId?, data}`, accepted as a fallback);
/// [previousData] is required for deltas. Throws [FormatException] for
/// malformed payloads.
LspSemanticTokensResult lspSemanticTokensDeltaFromJson(
  Object? json, {
  required List<int> previousData,
  required SemanticTokensLegend legend,
}) {
  final Map<String, Object?> map = _object(json, 'SemanticTokensDelta');
  final String? resultId = _semanticTokensResultId(map);
  final Object? rawData = map['data'];
  if (rawData != null) {
    final List<int> data = lspSemanticTokensDataFromJson(rawData);
    return LspSemanticTokensResult(
      resultId: resultId,
      rawData: data,
      tokens: lspDecodeSemanticTokensData(data, legend),
    );
  }
  if (!map.containsKey('edits')) {
    throw const FormatException(
      'LSP SemanticTokensDelta must contain "edits" or "data"',
    );
  }
  final List<LspSemanticTokensEdit> edits = lspSemanticTokensEditsFromJson(
    map['edits'],
  );
  final List<int> data = lspApplySemanticTokensEdits(previousData, edits);
  return LspSemanticTokensResult(
    resultId: resultId,
    rawData: data,
    edits: edits,
    tokens: lspDecodeSemanticTokensData(data, legend),
  );
}

// ---------------------------------------------------------------------------
// Document color / color presentations
// ---------------------------------------------------------------------------

double _unitNumber(Object? value, String what) {
  if (value is num && value.isFinite) return value.toDouble();
  throw FormatException('LSP $what must be a finite number, got $value');
}

/// Converts an LSP `Color` (`{red, green, blue, alpha}` in `[0, 1]`) to
/// [MonacoColor].
///
/// Channels are clamped to `[0, 1]` and rounded to the nearest 8-bit value;
/// alpha uses [MonacoColor.fromRgba]'s rounding. Missing/non-numeric channels
/// throw [FormatException].
MonacoColor lspColorFromJson(Object? json) {
  final Map<String, Object?> map = _object(json, 'Color');
  double channel(String name) =>
      _unitNumber(map[name], 'Color.$name').clamp(0.0, 1.0).toDouble();
  return MonacoColor.fromRgba(
    red: (channel('red') * 255).round(),
    green: (channel('green') * 255).round(),
    blue: (channel('blue') * 255).round(),
    alpha: channel('alpha'),
  );
}

/// Converts [MonacoColor] back to an LSP `Color` (`0..1` doubles).
Map<String, Object?> monacoColorToLspColor(MonacoColor color) =>
    <String, Object?>{
      'red': color.red / 255.0,
      'green': color.green / 255.0,
      'blue': color.blue / 255.0,
      'alpha': color.alpha / 255.0,
    };

/// Converts an LSP `textDocument/documentColor` result (`ColorInformation[]`).
///
/// `null` → `null`; entries with a malformed range/color are skipped.
List<MonacoColorInformation>? lspDocumentColorsFromJson(Object? json) {
  if (json == null) return null;
  final List<Object?> raw = _array(json, 'ColorInformation[]');
  final List<MonacoColorInformation> colors = <MonacoColorInformation>[];
  for (final Object? entry in raw) {
    try {
      final Map<String, Object?> map = _object(entry, 'ColorInformation');
      colors.add(
        MonacoColorInformation(
          range: _range(map['range'], 'ColorInformation.range'),
          color: lspColorFromJson(map['color']),
        ),
      );
    } on FormatException {
      // Skip the malformed color information.
    }
  }
  return colors;
}

/// Converts an LSP `textDocument/colorPresentation` result
/// (`ColorPresentation[]`).
///
/// `null` → `null`; malformed entries are skipped. `textEdit` is optional;
/// `additionalTextEdits` defaults to an empty list.
List<LspColorPresentation>? lspColorPresentationsFromJson(Object? json) {
  if (json == null) return null;
  final List<Object?> raw = _array(json, 'ColorPresentation[]');
  final List<LspColorPresentation> presentations = <LspColorPresentation>[];
  for (final Object? entry in raw) {
    try {
      final Map<String, Object?> map = _object(entry, 'ColorPresentation');
      final Object? rawTextEdit = map['textEdit'];
      final Object? rawAdditional = map['additionalTextEdits'];
      presentations.add(
        LspColorPresentation(
          label: _string(map['label'], 'ColorPresentation.label'),
          textEdit: rawTextEdit == null
              ? null
              : lspTextEditFromJson(rawTextEdit),
          additionalTextEdits: rawAdditional == null
              ? const <MonacoTextEdit>[]
              : lspTextEditsFromJson(rawAdditional),
        ),
      );
    } on FormatException {
      // Skip the malformed presentation.
    }
  }
  return presentations;
}

// ---------------------------------------------------------------------------
// Linked editing
// ---------------------------------------------------------------------------

/// Converts an LSP `textDocument/linkedEditingRange` result to
/// [LinkedEditingRanges].
///
/// `null` → `null`. `wordPattern` is a JS regex source; it is preserved in
/// [LinkedEditingRanges.wordPatternSource] and also compiled with
/// [compileLinkedEditingWordPattern] into [LinkedEditingRanges.wordPattern]
/// when possible (unsupported JS-only constructs leave it `null`, which the
/// linked-editing controller handles). Malformed ranges are skipped.
LinkedEditingRanges? lspLinkedEditingRangesFromJson(Object? json) {
  if (json == null) return null;
  final Map<String, Object?> map = _object(json, 'LinkedEditingRanges');
  final List<Object?> rawRanges = _array(
    map['ranges'],
    'LinkedEditingRanges.ranges',
  );
  final List<Range> ranges = <Range>[];
  for (final Object? entry in rawRanges) {
    try {
      ranges.add(_range(entry, 'LinkedEditingRanges.ranges entry'));
    } on FormatException {
      // Skip the malformed range.
    }
  }
  final String? wordPatternSource = _optionalString(
    map['wordPattern'],
    'LinkedEditingRanges.wordPattern',
  );
  return LinkedEditingRanges.fromSource(
    ranges: ranges,
    wordPattern: compileLinkedEditingWordPattern(wordPatternSource),
    wordPatternSource: wordPatternSource,
  );
}

// ---------------------------------------------------------------------------
// Workspace symbols
// ---------------------------------------------------------------------------

/// Converts one LSP `WorkspaceSymbol` into the existing [WorkspaceSymbol].
///
/// `location` may be a `Location` (`{uri, range}`) or the LSP 3.17
/// `WorkspaceSymbolLocation` (`{uri}` only). [WorkspaceSymbol] requires a
/// [MonacoLocation] with a range, so a uri-only location falls back to
/// `Range(1, 1, 1, 1)` and sets [WorkspaceSymbol.hasRange] to `false`;
/// [lspWorkspaceSymbolToJson] re-encodes such a symbol as `{uri}` only (the
/// port's counterpart of vscode-languageclient's `ProtocolWorkspaceSymbol`).
/// A `Location` with an explicit range is preserved. `kind` maps through
/// [lspSymbolKindToName]; `tags` (LSP `SymbolTag`, 1 = Deprecated) map to the
/// lower-case [WorkspaceSymbol.tags] names used by `DocumentSymbol.tags`; the
/// opaque `data` is kept for `workspaceSymbol/resolve`.
WorkspaceSymbol lspWorkspaceSymbolFromJson(Object? json) {
  final Map<String, Object?> map = _object(json, 'WorkspaceSymbol');
  final String name = _string(map['name'], 'WorkspaceSymbol.name');
  final Map<String, Object?> location = _object(
    map['location'],
    'WorkspaceSymbol.location',
  );
  final String uri = _string(location['uri'], 'WorkspaceSymbol.location.uri');
  final bool hasRange = location['range'] is Map;
  final Range range = hasRange
      ? _range(location['range'], 'WorkspaceSymbol.location.range')
      : Range(1, 1, 1, 1);
  final Set<String> tags = <String>{};
  final Object? rawTags = map['tags'];
  if (rawTags != null) {
    if (rawTags is! List) {
      throw FormatException(
        'LSP WorkspaceSymbol.tags must be a JSON array, got '
        '${rawTags.runtimeType}',
      );
    }
    for (final Object? tag in rawTags) {
      // LSP `SymbolTag`: 1 = Deprecated. Unknown tags are ignored (clients
      // have to handle unknown tags gracefully).
      if (tag == 1) tags.add(documentSymbolTagDeprecated);
    }
  }
  return WorkspaceSymbol(
    name: name,
    kind: lspSymbolKindToName(_optionalInt(map['kind'])),
    containerName: _optionalString(
      map['containerName'],
      'WorkspaceSymbol.containerName',
    ),
    location: MonacoLocation(uri: uri, range: range),
    tags: tags,
    data: map['data'],
    hasRange: hasRange,
  );
}

/// Converts an LSP `workspace/symbol` result (`WorkspaceSymbol[] | null`).
///
/// `null` → `null`; malformed entries are skipped.
List<WorkspaceSymbol>? lspWorkspaceSymbolsFromJson(Object? json) {
  if (json == null) return null;
  final List<Object?> raw = _array(json, 'WorkspaceSymbol[]');
  final List<WorkspaceSymbol> symbols = <WorkspaceSymbol>[];
  for (final Object? entry in raw) {
    try {
      symbols.add(lspWorkspaceSymbolFromJson(entry));
    } on FormatException {
      // Skip the malformed symbol.
    }
  }
  return symbols;
}

/// LSP `SymbolKind` code for a [WorkspaceSymbol.kind] name.
///
/// Counterpart of vscode-languageclient's `asSymbolKind`: the port stores the
/// upstream 0-based numeric kind as a lower-case name
/// ([symbolKindNumber]); protocol codes are 1-based (`File` = 1), so the number
/// is shifted by one. A `null`/unknown kind falls back to
/// `SymbolKind.Property` (`7`), matching upstream's fallback.
int lspSymbolKindFromName(String? kind) {
  final int? number = symbolKindNumber(kind);
  if (number == null || number < 0 || number > 25) return 7;
  return number + 1;
}

/// Re-encodes one [WorkspaceSymbol] as an LSP `WorkspaceSymbol`.
///
/// Mirrors vscode-languageclient's `asWorkspaceSymbol` (`codeConverter.ts`):
/// the symbol is rebuilt from its fields rather than echoed as raw JSON;
/// `location` carries a 0-based `range` unless [WorkspaceSymbol.hasRange] is
/// `false` (then only `{uri}` is sent); `tags` (`deprecated` → `1`),
/// `containerName` (omitted when null/empty), and the opaque `data` are sent
/// back for `workspaceSymbol/resolve`.
Map<String, Object?> lspWorkspaceSymbolToJson(WorkspaceSymbol symbol) {
  final List<int> tags = <int>[
    for (final String tag in symbol.tags)
      if (tag == documentSymbolTagDeprecated) 1,
  ];
  final String? containerName = symbol.containerName;
  return <String, Object?>{
    'name': symbol.name,
    'kind': lspSymbolKindFromName(symbol.kind),
    if (tags.isNotEmpty) 'tags': tags,
    if (containerName != null && containerName.isNotEmpty)
      'containerName': containerName,
    'location': symbol.hasRange
        ? <String, Object?>{
            'uri': symbol.location.uri,
            'range': monacoRangeToLspRange(symbol.location.range).toJson(),
          }
        : <String, Object?>{'uri': symbol.location.uri},
    if (symbol.data != null) 'data': symbol.data,
  };
}

// ---------------------------------------------------------------------------
// Completion / code action re-encoding (resolve round trips)
// ---------------------------------------------------------------------------

/// Maps [CompletionItemKind] back to its LSP `CompletionItemKind` code
/// (`vscode-languageserver-types` `CompletionItemKind`, 1-based).
///
/// Only used when re-encoding a host-constructed [LspCompletionItem] without
/// `raw`. Codes follow the protocol order (`Text` = 1 … `TypeParameter` = 25);
/// `Unit` (11) and `Value` (12) are distinct protocol codes, so the earlier
/// off-by-one `Value` mapping is fixed here.
///
/// VS Code has four kinds the protocol does not define (`Customcolor`, `User`,
/// `Issue`, `Tool`). Upstream `extHostTypeConverters`' kind map
/// (`extHostTypeConverters.ts:1299-1342`) passes `User`/`Issue` through as
/// their `vscode.d.ts` numbers (25/26) and falls back to `Property` for
/// `Customcolor` and `Tool` (neither is in the `_to` map); doing the same keeps
/// the round trip inside VS Code consistent (an LSP peer treats 25/26 as
/// unknown, exactly like upstream).
int lspCompletionItemKindToCode(CompletionItemKind kind) => switch (kind) {
  CompletionItemKind.text => 1,
  CompletionItemKind.method => 2,
  CompletionItemKind.function => 3,
  CompletionItemKind.constructor => 4,
  CompletionItemKind.field => 5,
  CompletionItemKind.variable => 6,
  CompletionItemKind.class_ => 7,
  CompletionItemKind.interface => 8,
  CompletionItemKind.module => 9,
  CompletionItemKind.property => 10,
  CompletionItemKind.unit => 11,
  CompletionItemKind.value => 12,
  CompletionItemKind.enum_ => 13,
  CompletionItemKind.keyword => 14,
  CompletionItemKind.snippet => 15,
  CompletionItemKind.color => 16,
  CompletionItemKind.file => 17,
  CompletionItemKind.reference => 18,
  CompletionItemKind.folder => 19,
  CompletionItemKind.enumMember => 20,
  CompletionItemKind.constant => 21,
  CompletionItemKind.struct => 22,
  CompletionItemKind.event => 23,
  CompletionItemKind.operator => 24,
  CompletionItemKind.typeParameter => 25,
  CompletionItemKind.user => 25,
  CompletionItemKind.issue => 26,
  // `Customcolor` has no protocol code; upstream maps it to `Property`.
  CompletionItemKind.customcolor => 10,
  // `Tool` (`common/languages.ts:381`) has no LSP code either; upstream
  // `CompletionItemKind.to` (`extHostTypeConverters.ts:1337-1339`) falls back
  // to `Property`.
  CompletionItemKind.tool => 10,
};

/// Re-encodes a [LspCompletionItem] for `completionItem/resolve`.
///
/// Server-sent items keep their original JSON (`raw`) so `data` and every
/// default field are echoed verbatim; a host-constructed item falls back to a
/// minimal object built from its fields.
Map<String, Object?> lspCompletionItemToJson(LspCompletionItem item) {
  final Map<String, Object?>? raw = item.raw;
  if (raw != null) return Map<String, Object?>.from(raw);
  return <String, Object?>{
    'label': item.label,
    if (item.kind != CompletionItemKind.text)
      'kind': lspCompletionItemKindToCode(item.kind),
    if (item.detail != null) 'detail': item.detail,
    if (item.documentation != null) 'documentation': item.documentation,
    if (item.sortText != null) 'sortText': item.sortText,
    if (item.filterText != null) 'filterText': item.filterText,
    if (item.commitCharacters.isNotEmpty)
      'commitCharacters': item.commitCharacters,
    if (item.insertText != item.label) 'insertText': item.insertText,
    if (item.isSnippet) 'insertTextFormat': 2,
    if (item.additionalTextEdits.isNotEmpty)
      'additionalTextEdits': <Map<String, Object?>>[
        for (final MonacoTextEdit edit in item.additionalTextEdits)
          lspTextEditToJson(edit),
      ],
    if (item.command != null) 'command': lspCommandToJson(item.command!),
    if (item.preselect) 'preselect': true,
    if (item.tags.isNotEmpty) 'tags': item.tags,
    if (item.data != null) 'data': item.data,
  };
}

/// Re-encodes a [LspCodeAction] for `codeAction/resolve`.
///
/// Server-sent actions keep their original JSON (`raw`); a host-constructed
/// action falls back to `{title, kind?, edit?, command?, disabled?,
/// isPreferred?, data?}`.
Map<String, Object?> lspCodeActionToJson(LspCodeAction action) {
  final Map<String, Object?>? raw = action.raw;
  if (raw != null) return Map<String, Object?>.from(raw);
  return <String, Object?>{
    'title': action.title,
    if (action.kind != null) 'kind': action.kind,
    if (action.edit != null) 'edit': lspWorkspaceEditToJson(action.edit!),
    if (action.command != null) 'command': lspCommandToJson(action.command!),
    if (action.disabledReason != null)
      'disabled': <String, Object?>{'reason': action.disabledReason},
    if (action.isPreferred) 'isPreferred': true,
    if (action.data != null) 'data': action.data,
  };
}

// ---------------------------------------------------------------------------
// Document links (rich + resolve)
// ---------------------------------------------------------------------------

/// Converts one LSP `DocumentLink` to the rich [LspDocumentLink].
///
/// `data` (needed for `documentLink/resolve`) and the original JSON are kept.
LspDocumentLink lspDocumentLinkFromJson(Object? json) {
  final Map<String, Object?> map = _object(json, 'DocumentLink');
  return LspDocumentLink(
    range: _range(map['range'], 'DocumentLink.range'),
    target: _optionalString(map['target'], 'DocumentLink.target'),
    tooltip: _optionalString(map['tooltip'], 'DocumentLink.tooltip'),
    data: map['data'],
    raw: Map<String, Object?>.unmodifiable(map),
  );
}

/// Converts an LSP `textDocument/documentLink` result to rich links.
///
/// `null` → `null`; malformed entries are skipped.
List<LspDocumentLink>? lspDocumentLinksDetailedFromJson(Object? json) {
  if (json == null) return null;
  final List<Object?> raw = _array(json, 'DocumentLink[]');
  final List<LspDocumentLink> links = <LspDocumentLink>[];
  for (final Object? entry in raw) {
    try {
      links.add(lspDocumentLinkFromJson(entry));
    } on FormatException {
      // Skip the malformed link.
    }
  }
  return links;
}

/// Re-encodes a [LspDocumentLink] for `documentLink/resolve`.
Map<String, Object?> lspDocumentLinkToJson(LspDocumentLink link) {
  final Map<String, Object?>? raw = link.raw;
  if (raw != null) return Map<String, Object?>.from(raw);
  return <String, Object?>{
    'range': monacoRangeToLspRange(link.range).toJson(),
    if (link.target != null) 'target': link.target,
    if (link.tooltip != null) 'tooltip': link.tooltip,
    if (link.data != null) 'data': link.data,
  };
}

// ---------------------------------------------------------------------------
// Pull diagnostics (textDocument/diagnostic)
// ---------------------------------------------------------------------------

/// Converts a `DocumentDiagnosticReport` (`full` or `unchanged`).
///
/// Throws [FormatException] when the payload is not an object, `kind` is
/// missing/unknown, or a `full` report lacks an `items` array. Malformed
/// diagnostics and malformed `relatedDocuments` entries are skipped so valid
/// siblings still reach the host (same policy as push diagnostics).
LspPullDiagnosticsResult? lspPullDiagnosticsResultFromJson(Object? json) {
  if (json == null) return null;
  final Map<String, Object?> map = _object(json, 'DocumentDiagnosticReport');
  final LspDocumentDiagnosticReportKind kind =
      LspDocumentDiagnosticReportKind.fromWire(map['kind']);
  final String? resultId = _optionalString(
    map['resultId'],
    'DocumentDiagnosticReport.resultId',
  );

  List<LspDiagnostic> items = const <LspDiagnostic>[];
  if (kind == LspDocumentDiagnosticReportKind.full) {
    final List<Object?> rawItems = _array(
      map['items'],
      'DocumentDiagnosticReport.items',
    );
    final List<LspDiagnostic> parsed = <LspDiagnostic>[];
    for (final Object? raw in rawItems) {
      try {
        parsed.add(LspDiagnostic.fromJson(raw));
      } on FormatException {
        // Skip the malformed diagnostic.
      }
    }
    items = parsed;
  }

  final Map<String, LspRelatedDocumentDiagnostics> related =
      <String, LspRelatedDocumentDiagnostics>{};
  final Object? rawRelated = map['relatedDocuments'];
  if (rawRelated is Map) {
    for (final MapEntry<Object?, Object?> entry in rawRelated.entries) {
      final Object? uri = entry.key;
      if (uri is! String || uri.isEmpty) continue;
      try {
        final Map<String, Object?> relatedMap = _object(
          entry.value,
          'RelatedDocumentDiagnostics',
        );
        final LspDocumentDiagnosticReportKind relatedKind =
            LspDocumentDiagnosticReportKind.fromWire(relatedMap['kind']);
        List<LspDiagnostic> relatedItems = const <LspDiagnostic>[];
        if (relatedKind == LspDocumentDiagnosticReportKind.full) {
          final List<LspDiagnostic> parsed = <LspDiagnostic>[];
          final Object? rawItems = relatedMap['items'];
          if (rawItems is List) {
            for (final Object? raw in rawItems) {
              try {
                parsed.add(LspDiagnostic.fromJson(raw));
              } on FormatException {
                // Skip the malformed diagnostic.
              }
            }
          }
          relatedItems = parsed;
        }
        related[uri] = LspRelatedDocumentDiagnostics(
          uri: uri,
          kind: relatedKind,
          resultId: _optionalString(
            relatedMap['resultId'],
            'RelatedDocumentDiagnostics.resultId',
          ),
          items: relatedItems,
        );
      } on FormatException {
        // Skip the malformed related-document report.
      }
    }
  }

  return LspPullDiagnosticsResult(
    kind: kind,
    resultId: resultId,
    items: items,
    relatedDocuments: Map<String, LspRelatedDocumentDiagnostics>.unmodifiable(
      related,
    ),
  );
}
