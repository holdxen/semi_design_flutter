// Upstream-derived tests for JSON completion contributions and resolve
// (wave 124, MON-CORE-17 "completion collection contributions").
//
// Source mapping (`vscode-json-languageservice@5.3.11`, installed under
// `~/Documents/Code/Html/monaco-editor/node_modules`):
//   * `lib/umd/jsonContributions.d.ts:3-21`: `JSONWorkerContribution`
//     (`collectPropertyCompletions(uri, location, currentWord, addValue,
//     isLast, result)`, `collectValueCompletions(uri, location, propertyKey,
//     result)`, `collectDefaultCompletions(uri, result)`, optional
//     `resolveCompletion(item)`) and `CompletionsCollector` (`add`, `error`,
//     `setAsIncomplete`, `getNumberOfProposals`). `JSONCompletionItem` is
//     `CompletionItem & { insertText: string }` (LSP fields: label, kind,
//     textEdit, filterText, sortText, documentation, detail, labelDetails,
//     insertTextFormat, tags, additionalTextEdits, command, data,
//     insertTextMode, preselect, commitCharacters, ...).
//   * `lib/umd/services/jsonCompletion.js:33-44`: `doResolve` walks the
//     contributions last-registered first, calls `resolveCompletion(item)`
//     and returns the first resolver (Thenable) it finds, else the item.
//   * `jsonCompletion.js:77-115`: collector label newline -> `↵`, >60-char
//     shortening, `textEdit = TextEdit.replace(overwriteRange, insertText)`,
//     commit characters, and duplicate merge of documentation/detail/
//     labelDetails.
//   * `jsonCompletion.js:158-177,189-191,192-203,485-512`: property
//     contributions run after the schema/schema-less property proposals and
//     before the schema-less `currentWord` fallback item; value contributions
//     run through `getContributedValueCompletions` (default completions when
//     there is no node, property-value completions at `offset > colonOffset`);
//     every returned Thenable is awaited via `Promise.all`; the filler
//     proposals only run when `collector.getNumberOfProposals() === 0`.
//
// Upstream's 5.3.11 test suite (`src/test/completion.test.ts` on tag
// `v5.3.11`) does not cover completion contributions (only
// `src/test/hover.test.ts:162-182` installs a no-op contributor). The
// expected labels, ranges, call arguments and ordering asserted below were
// captured from the installed package by calling
// `getLanguageService({ contributions }).configure({ schemas }).doComplete`
// on the same fixtures, then translating LSP 0-based positions/ranges to this
// package's 1-based `Position`/`Range`.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _uri = 'file:///test.json';

/// Fixture text plus 1-based completion position from a `|` cursor marker.
class _At {
  const _At(this.text, this.position);

  final String text;
  final Position position;
}

_At _at(String source) {
  int offset = source.indexOf('<|>');
  int markerLength = 3;
  if (offset < 0) {
    offset = source.indexOf('|');
    markerLength = 1;
  }
  if (offset < 0) throw StateError('missing cursor in "$source"');
  final String text =
      source.substring(0, offset) + source.substring(offset + markerLength);
  int line = 1;
  int column = 1;
  for (int i = 0; i < offset; i++) {
    if (text.codeUnitAt(i) == 0x0A) {
      line++;
      column = 1;
    } else {
      column++;
    }
  }
  return _At(text, Position(line, column));
}

List<int> _range(Range range) => <int>[
  range.startLineNumber,
  range.startColumn,
  range.endLineNumber,
  range.endColumn,
];

List<String> _labels(JsonCompletionList list) => <String>[
  for (final JsonCompletionItem item in list.items) item.label,
];

JsonCompletionItem _itemByLabel(JsonCompletionList list, String label) =>
    list.items.firstWhere((JsonCompletionItem item) => item.label == label);

const Map<String, Object?> _propertySchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'name': <String, Object?>{'type': 'string'},
    'other': <String, Object?>{'type': 'string', 'description': 'schema doc'},
  },
};

JsonLanguageService _serviceWithSchema(Map<String, Object?> schema) {
  return JsonLanguageService(
    schemas: <JsonSchemaAssociation>[
      JsonSchemaAssociation(
        uri: 'http://example.com/schema.json',
        fileMatch: const <String>['*.json'],
        schema: schema,
      ),
    ],
  );
}

/// Completion for a `|`-marked fixture with the core's extension templates
/// disabled (strict upstream parity, like the other reference tests).
JsonCompletionList _complete(
  JsonLanguageService service,
  String source, {
  List<JsonCompletionContribution>? contributions,
  bool includeValueTemplates = false,
  bool includeColorHexTemplates = false,
}) {
  final _At at = _at(source);
  return service.complete(
    at.text,
    at.position,
    uri: _uri,
    includeValueTemplates: includeValueTemplates,
    includeColorHexTemplates: includeColorHexTemplates,
    contributions: contributions,
  );
}

Future<JsonCompletionList> _completeAsync(
  JsonLanguageService service,
  String source, {
  List<JsonCompletionContribution>? contributions,
  bool includeValueTemplates = false,
  bool includeColorHexTemplates = false,
}) {
  final _At at = _at(source);
  return service.completeAsync(
    at.text,
    at.position,
    uri: _uri,
    includeValueTemplates: includeValueTemplates,
    includeColorHexTemplates: includeColorHexTemplates,
    contributions: contributions,
  );
}

class _PropertyCall {
  _PropertyCall(
    this.uri,
    this.location,
    this.currentWord,
    this.addValue,
    this.isLast,
    this.proposals,
  );

  final String uri;
  final List<Object?> location;
  final String currentWord;
  final bool addValue;
  final bool isLast;
  final int proposals;
}

class _ValueCall {
  _ValueCall(this.uri, this.location, this.propertyKey, this.proposals);

  final String uri;
  final List<Object?> location;
  final String propertyKey;
  final int proposals;
}

class _DefaultCall {
  _DefaultCall(this.uri, this.proposals);

  final String uri;
  final int proposals;
}

typedef _PropertyHook = FutureOr<void> Function(
  String uri,
  List<Object?> location,
  String currentWord,
  bool addValue,
  bool isLast,
  JsonCompletionCollector collector,
);

typedef _ValueHook = FutureOr<void> Function(
  String uri,
  List<Object?> location,
  String propertyKey,
  JsonCompletionCollector collector,
);

typedef _DefaultHook = FutureOr<void> Function(
  String uri,
  JsonCompletionCollector collector,
);

typedef _ResolveHook = FutureOr<JsonCompletionItem?> Function(
  JsonCompletionItem item,
);

/// A [JsonCompletionContribution] whose hooks are injected as closures.
class _TestContribution extends JsonCompletionContribution {
  _TestContribution({
    this.onProperty,
    this.onValue,
    this.onDefault,
    this.onResolve,
  });

  final _PropertyHook? onProperty;
  final _ValueHook? onValue;
  final _DefaultHook? onDefault;
  final _ResolveHook? onResolve;

  @override
  FutureOr<void> collectPropertyCompletions(
    String uri,
    List<Object?> location,
    String currentWord,
    bool addValue,
    bool isLast,
    JsonCompletionCollector collector,
  ) {
    return onProperty?.call(
      uri,
      location,
      currentWord,
      addValue,
      isLast,
      collector,
    );
  }

  @override
  FutureOr<void> collectValueCompletions(
    String uri,
    List<Object?> location,
    String propertyKey,
    JsonCompletionCollector collector,
  ) {
    return onValue?.call(uri, location, propertyKey, collector);
  }

  @override
  FutureOr<void> collectDefaultCompletions(
    String uri,
    JsonCompletionCollector collector,
  ) {
    return onDefault?.call(uri, collector);
  }

  @override
  FutureOr<JsonCompletionItem?> resolveCompletion(JsonCompletionItem item) {
    final _ResolveHook? hook = onResolve;
    if (hook == null) return null;
    return hook(item);
  }
}

JsonCompletionItem _plainItem(String label) {
  return JsonCompletionItem(
    label: label,
    kind: JsonCompletionItemKind.property,
    textEdit: JsonTextEdit(range: Range(1, 1, 1, 1), newText: r'"x": $1'),
    insertText: r'"x": $1',
    documentation: _doc('base'),
  );
}

JsonMarkupContent _doc(String value) => JsonMarkupContent.plainText(value);

void main() {
  group('upstream property completion contributions', () {
    test('run after schema properties, carry upstream arguments, and merge '
        'documentation/detail into duplicates', () {
      final List<_PropertyCall> calls = <_PropertyCall>[];
      final _TestContribution contribution = _TestContribution(
        onProperty:
            (
              String uri,
              List<Object?> location,
              String currentWord,
              bool addValue,
              bool isLast,
              JsonCompletionCollector collector,
            ) {
              calls.add(
                _PropertyCall(
                  uri,
                  location,
                  currentWord,
                  addValue,
                  isLast,
                  collector.getNumberOfProposals(),
                ),
              );
              // Same label as schema property "name" (which has no description):
              // upstream fills the missing documentation from the contribution.
              collector.add(
                label: 'name',
                kind: JsonCompletionItemKind.property,
                insertText: r'"name": $1',
                documentation: _doc('from contribution'),
              );
              // "other" already has schema documentation/detail-less schema:
              // schema doc wins, contribution detail fills the empty detail.
              collector.add(
                label: 'other',
                kind: JsonCompletionItemKind.property,
                insertText: r'"other": $1',
                documentation: _doc('contrib other'),
                detail: 'cd',
              );
              collector.add(
                label: 'newkey',
                kind: JsonCompletionItemKind.property,
                insertText: r'"newkey": $1',
                insertTextFormat: JsonInsertTextFormat.snippet,
              );
            },
      );

      final JsonCompletionList list = _complete(
        _serviceWithSchema(_propertySchema),
        '{"<|>"}',
        contributions: <JsonCompletionContribution>[contribution],
      );

      // Upstream `jsonCompletion.js:162-167`: uri, object path, currentWord,
      // addValue, `separatorAfter === ''` (isLast), collector proposal count
      // observed after the 2 schema property proposals were added.
      expect(calls, hasLength(1));
      expect(calls.single.uri, _uri);
      expect(calls.single.location, isEmpty);
      expect(calls.single.currentWord, '');
      expect(calls.single.addValue, isTrue);
      expect(calls.single.isLast, isTrue);
      expect(calls.single.proposals, 2);

      // Schema properties first, contribution-only item last.
      expect(_labels(list), <String>['name', 'other', 'newkey']);
      expect(list.isIncomplete, isFalse);

      final JsonCompletionItem name = _itemByLabel(list, 'name');
      expect(name.insertText, r'"name": "$1"');
      expect(name.documentation?.value, 'from contribution');
      expect(name.detail, isNull);
      expect(name.filterText, '"name"');
      expect(name.insertTextFormat, JsonInsertTextFormat.snippet);
      expect(name.kind, JsonCompletionItemKind.property);
      expect(_range(name.textEdit.range), <int>[1, 2, 1, 4]);
      expect(name.textEdit.newText, r'"name": "$1"');

      final JsonCompletionItem other = _itemByLabel(list, 'other');
      expect(other.insertText, r'"other": "$1"');
      expect(other.documentation?.value, 'schema doc');
      expect(other.detail, 'cd');
      expect(other.filterText, '"other"');
      expect(_range(other.textEdit.range), <int>[1, 2, 1, 4]);

      final JsonCompletionItem newkey = _itemByLabel(list, 'newkey');
      expect(newkey.insertText, r'"newkey": $1');
      expect(newkey.documentation, isNull);
      expect(newkey.filterText, isNull);
      expect(newkey.sortText, isNull);
      expect(newkey.insertTextFormat, JsonInsertTextFormat.snippet);
      expect(newkey.kind, JsonCompletionItemKind.property);
      expect(_range(newkey.textEdit.range), <int>[1, 2, 1, 4]);
      expect(newkey.textEdit.newText, r'"newkey": $1');
    });

    test('receive currentWord/addValue/isLast/location per cursor context and '
        'cannot re-add existing keys', () {
      final List<_PropertyCall> calls = <_PropertyCall>[];
      final _TestContribution contribution = _TestContribution(
        onProperty:
            (
              String uri,
              List<Object?> location,
              String currentWord,
              bool addValue,
              bool isLast,
              JsonCompletionCollector collector,
            ) {
              calls.add(
                _PropertyCall(
                  uri,
                  location,
                  currentWord,
                  addValue,
                  isLast,
                  collector.getNumberOfProposals(),
                ),
              );
              collector.add(
                label: 'contrib',
                kind: JsonCompletionItemKind.property,
                insertText: r'"contrib": $1',
                insertTextFormat: JsonInsertTextFormat.snippet,
              );
            },
      );
      final JsonLanguageService service = _serviceWithSchema(_propertySchema);

      // Cursor inside the key of a property that already has a value:
      // addValue false, isLast true (separatorAfter stays ''), existing
      // "name" is reserved so only 1 schema proposal is present.
      JsonCompletionList list = _complete(
        service,
        '{"name": "x", "na<|>": "y"}',
        contributions: <JsonCompletionContribution>[contribution],
      );
      expect(calls, hasLength(1));
      expect(calls.single.currentWord, 'na');
      expect(calls.single.addValue, isFalse);
      expect(calls.single.isLast, isTrue);
      expect(calls.single.location, isEmpty);
      expect(calls.single.proposals, 1);
      expect(_labels(list), <String>['other', 'contrib']);

      // Unquoted new key followed by a colon: addValue true, the next token
      // is ':' so evaluateSeparatorAfter returns ',' -> isLast false.
      calls.clear();
      list = _complete(
        service,
        '{"na<|>": }',
        contributions: <JsonCompletionContribution>[contribution],
      );
      expect(calls.single.currentWord, 'na');
      expect(calls.single.addValue, isTrue);
      expect(calls.single.isLast, isFalse);
      expect(calls.single.proposals, 2);
      expect(_labels(list), <String>['name', 'other', 'contrib']);

      // New key without a colon: isLast true.
      calls.clear();
      list = _complete(
        service,
        '{"na<|>"}',
        contributions: <JsonCompletionContribution>[contribution],
      );
      expect(calls.single.currentWord, 'na');
      expect(calls.single.addValue, isTrue);
      expect(calls.single.isLast, isTrue);
      expect(calls.single.proposals, 2);

      // Cursor inside an existing key of an object value: "name" is
      // reserved (not proposed again), contribution is still appended.
      calls.clear();
      list = _complete(
        service,
        '{"name": "x", "na<|>"}',
        contributions: <JsonCompletionContribution>[contribution],
      );
      expect(calls.single.proposals, 1);
      expect(_labels(list), <String>['other', 'contrib']);

      // Nested object under a key and an object inside an array: location is
      // `getNodePath(node)` of the enclosing object.
      calls.clear();
      list = _complete(
        service,
        '{"a": {"<|>"}}',
        contributions: <JsonCompletionContribution>[contribution],
      );
      expect(calls.single.location, <Object?>['a']);
      expect(_labels(list), <String>['contrib']);

      calls.clear();
      list = _complete(
        service,
        '{"a": [{"<|>"}]}',
        contributions: <JsonCompletionContribution>[contribution],
      );
      expect(calls.single.location, <Object?>['a', 0]);
      expect(_labels(list), <String>['contrib']);
    });

    test('contributions cannot re-add keys already present in the object', () {
      final _TestContribution contribution = _TestContribution(
        onProperty:
            (
              String uri,
              List<Object?> location,
              String currentWord,
              bool addValue,
              bool isLast,
              JsonCompletionCollector collector,
            ) {
              collector.add(
                label: 'name',
                kind: JsonCompletionItemKind.property,
                insertText: r'"name": $1',
                documentation: _doc('should not replace the reserved key'),
              );
              collector.add(
                label: 'fresh',
                kind: JsonCompletionItemKind.property,
                insertText: r'"fresh": $1',
                insertTextFormat: JsonInsertTextFormat.snippet,
              );
            },
      );
      final JsonCompletionList list = _complete(
        _serviceWithSchema(_propertySchema),
        '{"name": "x", "<|>"}',
        contributions: <JsonCompletionContribution>[contribution],
      );
      // Upstream pre-populates existing keys in `proposed` before the
      // contributions run, so "name" stays absent.
      expect(_labels(list), <String>['other', 'fresh']);
    });

    test('schema-less currentWord fallback runs after contributions and sets '
        'isIncomplete', () {
      final List<_PropertyCall> calls = <_PropertyCall>[];
      final _TestContribution contribution = _TestContribution(
        onProperty:
            (
              String uri,
              List<Object?> location,
              String currentWord,
              bool addValue,
              bool isLast,
              JsonCompletionCollector collector,
            ) {
              calls.add(
                _PropertyCall(
                  uri,
                  location,
                  currentWord,
                  addValue,
                  isLast,
                  collector.getNumberOfProposals(),
                ),
              );
              collector.add(
                label: 'contribProp',
                kind: JsonCompletionItemKind.property,
                insertText: r'"contribProp": $1',
                insertTextFormat: JsonInsertTextFormat.snippet,
              );
            },
      );
      final JsonCompletionList list = _complete(
        JsonLanguageService(),
        '{na<|>}',
        contributions: <JsonCompletionContribution>[contribution],
      );
      // `getNumberOfProposals` sees the schema-less $schema proposal.
      expect(calls.single.currentWord, 'na');
      expect(calls.single.proposals, 1);
      expect(calls.single.addValue, isTrue);
      expect(calls.single.isLast, isTrue);
      // Order (jsonCompletion.js:158-177): $schema, contribution, then the
      // schema-less current-word item which sets isIncomplete.
      expect(_labels(list), <String>[r'$schema', 'contribProp', '"na"']);
      expect(list.isIncomplete, isTrue);

      final JsonCompletionItem fallback = list.items.last;
      expect(fallback.label, '"na"');
      expect(fallback.insertText, '"na"');
      expect(fallback.documentation?.value, '');
      expect(fallback.insertTextFormat, JsonInsertTextFormat.snippet);
      expect(_range(fallback.textEdit.range), <int>[1, 2, 1, 4]);

      // With a resolved schema there is no current-word fallback item and
      // isIncomplete stays false.
      final JsonCompletionList withSchema = _complete(
        _serviceWithSchema(_propertySchema),
        '{na<|>}',
        contributions: <JsonCompletionContribution>[contribution],
      );
      expect(_labels(withSchema), <String>['name', 'other', 'contribProp']);
      expect(withSchema.isIncomplete, isFalse);
    });
  });

  group('early-return contexts skip contributions like upstream', () {
    test(
      'cursor before an opening brace or inside a comment calls no hook',
      () {
        final List<String> calls = <String>[];
        final _TestContribution contribution = _TestContribution(
          onProperty:
              (
                String uri,
                List<Object?> location,
                String currentWord,
                bool addValue,
                bool isLast,
                JsonCompletionCollector collector,
              ) {
                calls.add('property');
              },
          onValue:
              (
                String uri,
                List<Object?> location,
                String propertyKey,
                JsonCompletionCollector collector,
              ) {
                calls.add('value');
              },
          onDefault: (String uri, JsonCompletionCollector collector) {
            calls.add('default');
          },
        );
        final JsonLanguageService service = JsonLanguageService();

        // `node.offset === offset` early return (jsonCompletion.js:143-145).
        expect(
          _complete(
            service,
            '<|>{}',
            contributions: <JsonCompletionContribution>[contribution],
          ).items,
          isEmpty,
        );
        expect(
          _complete(
            service,
            '{"a": <|>{}}',
            contributions: <JsonCompletionContribution>[contribution],
          ).items,
          isEmpty,
        );
        // `isInComment` early return (jsonCompletion.js:53-55).
        expect(
          _complete(
            service,
            '{// <|>\n}',
            contributions: <JsonCompletionContribution>[contribution],
          ).items,
          isEmpty,
        );
        expect(
          _complete(
            service,
            '{/* <|> */}',
            contributions: <JsonCompletionContribution>[contribution],
          ).items,
          isEmpty,
        );
        expect(calls, isEmpty);
      },
    );
  });

  group('upstream value completion contributions', () {
    const Map<String, Object?> roleSchema = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'role': <String, Object?>{
          'type': 'string',
          'enum': <String>['admin', 'user'],
        },
      },
    };

    test('run after schema value proposals in registration order with upstream '
        'arguments and collector defaults', () {
      final List<_ValueCall> calls = <_ValueCall>[];
      _TestContribution contributor(String label) {
        return _TestContribution(
          onValue:
              (
                String uri,
                List<Object?> location,
                String propertyKey,
                JsonCompletionCollector collector,
              ) {
                calls.add(
                  _ValueCall(
                    uri,
                    location,
                    propertyKey,
                    collector.getNumberOfProposals(),
                  ),
                );
                collector.add(
                  label: label,
                  kind: JsonCompletionItemKind.value,
                  insertText: '"$label"',
                  detail: 'from $label',
                  // No insertTextFormat: upstream leaves it unset (plain text).
                );
                if (label == 'contrib') {
                  collector.add(
                    label: 'snippetContrib',
                    kind: JsonCompletionItemKind.value,
                    insertText: '"snippetContrib"',
                    insertTextFormat: JsonInsertTextFormat.snippet,
                  );
                }
              },
        );
      }

      final JsonCompletionList list = _complete(
        _serviceWithSchema(roleSchema),
        '{"role": <|>}',
        contributions: <JsonCompletionContribution>[
          contributor('contrib'),
          contributor('secondContrib'),
        ],
      );

      // Upstream `getContributedValueCompletions`: location is the path of
      // the property's parent, key is the property name; at call time the
      // two schema enum proposals are already collected.
      expect(calls, hasLength(2));
      expect(calls[0].uri, _uri);
      expect(calls[0].location, isEmpty);
      expect(calls[0].propertyKey, 'role');
      expect(calls[0].proposals, 2);
      expect(calls[1].propertyKey, 'role');
      expect(calls[1].proposals, 4);

      expect(_labels(list), <String>[
        '"admin"',
        '"user"',
        'contrib',
        'snippetContrib',
        'secondContrib',
      ]);
      expect(list.isIncomplete, isFalse);

      final JsonCompletionItem contrib = _itemByLabel(list, 'contrib');
      expect(contrib.kind, JsonCompletionItemKind.value);
      expect(contrib.insertText, '"contrib"');
      expect(contrib.detail, 'from contrib');
      expect(contrib.documentation, isNull);
      expect(contrib.filterText, isNull);
      expect(contrib.sortText, isNull);
      expect(contrib.insertTextFormat, isNull); // plain text default
      expect(_range(contrib.textEdit.range), <int>[1, 10, 1, 10]);
      expect(contrib.textEdit.newText, '"contrib"');

      final JsonCompletionItem snippet = _itemByLabel(list, 'snippetContrib');
      expect(snippet.insertTextFormat, JsonInsertTextFormat.snippet);
      expect(snippet.textEdit.newText, '"snippetContrib"');
    });

    test(
      'receive nested locations and replace the current string value range',
      () {
        final List<_ValueCall> calls = <_ValueCall>[];
        final _TestContribution contribution = _TestContribution(
          onValue:
              (
                String uri,
                List<Object?> location,
                String propertyKey,
                JsonCompletionCollector collector,
              ) {
                calls.add(
                  _ValueCall(
                    uri,
                    location,
                    propertyKey,
                    collector.getNumberOfProposals(),
                  ),
                );
                collector.add(
                  label: 'nestedVal',
                  kind: JsonCompletionItemKind.value,
                  insertText: '"nestedVal"',
                  insertTextFormat: JsonInsertTextFormat.snippet,
                  detail: 'nested',
                );
              },
        );
        final JsonLanguageService service = JsonLanguageService();

        JsonCompletionList list = _complete(
          service,
          '{"a": {"b": <|>}}',
          contributions: <JsonCompletionContribution>[contribution],
        );
        expect(calls, hasLength(1));
        expect(calls.single.location, <Object?>['a']);
        expect(calls.single.propertyKey, 'b');
        expect(calls.single.proposals, 0);
        expect(_labels(list), <String>['nestedVal']);
        final JsonCompletionItem nested = list.items.single;
        expect(_range(nested.textEdit.range), <int>[1, 13, 1, 13]);
        expect(nested.textEdit.newText, '"nestedVal"');

        // Cursor inside an existing string value: upstream unwraps the scalar
        // node to its property and replaces the whole string range.
        calls.clear();
        list = _complete(
          service,
          '{"a": {"b": "x<|>"}}',
          contributions: <JsonCompletionContribution>[contribution],
        );
        expect(calls, hasLength(1));
        expect(calls.single.location, <Object?>['a']);
        expect(calls.single.propertyKey, 'b');
        expect(_labels(list), <String>['nestedVal']);
        final JsonCompletionItem inside = list.items.single;
        expect(_range(inside.textEdit.range), <int>[1, 13, 1, 16]);
        expect(inside.textEdit.newText, '"nestedVal"');
      },
    );

    test('collectDefaultCompletions runs only for an empty document after the '
        'built-in Empty object/Empty array proposals', () {
      final List<_DefaultCall> calls = <_DefaultCall>[];
      final _TestContribution contribution = _TestContribution(
        onDefault: (String uri, JsonCompletionCollector collector) {
          calls.add(_DefaultCall(uri, collector.getNumberOfProposals()));
          collector.add(
            label: 'fromDefault',
            kind: JsonCompletionItemKind.value,
            insertText: '1',
          );
          collector.setAsIncomplete();
        },
      );

      final JsonCompletionList list = _complete(
        JsonLanguageService(),
        '<|>',
        contributions: <JsonCompletionContribution>[contribution],
      );
      expect(calls, hasLength(1));
      expect(calls.single.uri, _uri);
      expect(calls.single.proposals, 2);
      expect(_labels(list), <String>[
        'Empty object',
        'Empty array',
        'fromDefault',
      ]);
      expect(list.isIncomplete, isTrue);
      final JsonCompletionItem item = list.items.last;
      expect(item.insertText, '1');
      expect(item.insertTextFormat, isNull);
      expect(_range(item.textEdit.range), <int>[1, 1, 1, 1]);

      // When a node exists the default hook is not called.
      final JsonCompletionList withNode = _complete(
        JsonLanguageService(),
        '{"<|>"}',
        contributions: <JsonCompletionContribution>[contribution],
      );
      expect(calls, hasLength(1));
      expect(_labels(withNode), <String>[r'$schema']);
    });
  });

  group('contribution items carry upstream JSONCompletionItem fields', () {
    test('all LSP fields from a contribution reach the item and adapter', () {
      final _TestContribution contribution = _TestContribution(
        onProperty:
            (
              String uri,
              List<Object?> location,
              String currentWord,
              bool addValue,
              bool isLast,
              JsonCompletionCollector collector,
            ) {
              collector.add(
                label: 'rich',
                kind: JsonCompletionItemKind.property,
                insertText: r'"rich": $1',
                filterText: '"rich"',
                sortText: '0_rich',
                documentation: _doc('rich docs'),
                detail: 'rich detail',
                labelDetails: const JsonCompletionLabelDetails(
                  description: 'desc',
                  detail: 'ld',
                ),
                insertTextFormat: JsonInsertTextFormat.snippet,
                tags: const <JsonCompletionItemTag>[
                  JsonCompletionItemTag.deprecated,
                ],
                insertRange: Range(1, 1, 1, 2),
                additionalTextEdits: <JsonTextEdit>[
                  JsonTextEdit(range: Range(2, 1, 2, 1), newText: 'tail'),
                ],
                commitCharacters: const <String>[';'],
                preselect: true,
                command: const JsonCompletionCommand(
                  title: 'Run',
                  command: 'my.cmd',
                  arguments: <Object?>[1, 'a'],
                ),
                data: const <String, Object?>{'origin': 'contribution'},
                insertTextMode: JsonInsertTextMode.adjustIndentation,
              );
              // No insertTextFormat: upstream leaves it unset (plain text).
              collector.add(
                label: 'plain',
                kind: JsonCompletionItemKind.value,
                insertText: 'plain',
              );
              // Upstream encodes the retrigger command as a `command` object;
              // the port also exposes it as the triggerSuggest flag.
              collector.add(
                label: 'conditional',
                kind: JsonCompletionItemKind.property,
                insertText: r'"conditional": $1',
                triggerSuggest: true,
              );
            },
      );

      final JsonCompletionList list = _complete(
        JsonLanguageService(),
        '{"<|>"}',
        contributions: <JsonCompletionContribution>[contribution],
      );
      expect(_labels(list), <String>[
        r'$schema',
        'rich',
        'plain',
        'conditional',
      ]);

      final JsonCompletionItem rich = _itemByLabel(list, 'rich');
      // The collector replaces textEdit with replace(overwriteRange, insertText).
      expect(rich.textEdit.newText, r'"rich": $1');
      expect(_range(rich.textEdit.range), <int>[1, 2, 1, 4]);
      expect(rich.insertText, r'"rich": $1');
      expect(rich.insertTextFormat, JsonInsertTextFormat.snippet);
      expect(rich.filterText, '"rich"');
      expect(rich.sortText, '0_rich');
      expect(rich.documentation?.value, 'rich docs');
      expect(rich.detail, 'rich detail');
      expect(rich.labelDetails?.description, 'desc');
      expect(rich.labelDetails?.detail, 'ld');
      expect(rich.deprecated, isTrue);
      expect(rich.insertRange, Range(1, 1, 1, 2));
      expect(rich.additionalTextEdits, hasLength(1));
      expect(rich.additionalTextEdits.single.newText, 'tail');
      expect(rich.commitCharacters, <String>[';']);
      expect(rich.preselect, isTrue);
      expect(rich.command?.title, 'Run');
      expect(rich.command?.command, 'my.cmd');
      expect(rich.command?.arguments, <Object?>[1, 'a']);
      expect(rich.data, <String, Object?>{'origin': 'contribution'});
      expect(rich.insertTextMode, JsonInsertTextMode.adjustIndentation);
      expect(rich.triggerSuggest, isFalse);

      final JsonCompletionItem plain = _itemByLabel(list, 'plain');
      expect(plain.insertTextFormat, isNull);
      expect(plain.command, isNull);
      expect(plain.triggerSuggest, isFalse);

      final JsonCompletionItem conditional = _itemByLabel(list, 'conditional');
      expect(conditional.triggerSuggest, isTrue);
      expect(conditional.command?.command, 'editor.action.triggerSuggest');
      expect(conditional.command?.title, 'Suggest');

      final CompletionItem mapped = jsonCompletionItemToCompletionItem(rich);
      expect(mapped.label, 'rich');
      expect(mapped.insertText, r'"rich": $1');
      expect(mapped.detail, 'desc');
      expect(mapped.documentation, 'rich docs');
      expect(mapped.kind, CompletionItemKind.property);
      expect(mapped.sortText, '0_rich');
      expect(mapped.filterText, '"rich"');
      expect(mapped.commitCharacters, <String>[';']);
      expect(mapped.range, Range(1, 2, 1, 4));
      expect(mapped.insertRange, Range(1, 1, 1, 2));
      expect(mapped.deprecated, isTrue);
      expect(mapped.preselect, isTrue);
      expect(
        mapped.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(mapped.additionalTextEdits, hasLength(1));
      expect(mapped.additionalTextEdits.single.newText, 'tail');
      // `command`/`data`/`insertTextMode` reach the typed CompletionItem
      // fields; the adapter keeps the contribution's full command, not only
      // the retrigger one.
      expect(mapped.command?.id, 'my.cmd');
      expect(mapped.command?.title, 'Run');
      expect(mapped.command?.arguments, <Object?>[1, 'a']);
      expect(mapped.data, const <String, Object?>{'origin': 'contribution'});
      expect(
        mapped.insertTextMode,
        CompletionItemInsertTextMode.adjustIndentation,
      );
      final CompletionItem mappedPlain = jsonCompletionItemToCompletionItem(
        plain,
      );
      expect(mappedPlain.insertTextRules, CompletionItemInsertTextRule.none);
      expect(mappedPlain.command, isNull);
      expect(mappedPlain.data, isNull);
      expect(mappedPlain.insertTextMode, isNull);
      final CompletionItem mappedConditional =
          jsonCompletionItemToCompletionItem(conditional);
      expect(mappedConditional.command?.id, 'editor.action.triggerSuggest');
      expect(mappedConditional.command?.title, 'Suggest');
      expect(mappedConditional.command?.arguments, isEmpty);
      expect(mappedConditional.insertTextMode, isNull);
      expect(mappedConditional.data, isNull);
    });

    test('collector applies label newline mapping, >60-char shortening, commit '
        'characters, duplicate merge, error sink and proposal count', () {
      final List<String> errors = <String>[];
      final JsonCompletionCollector collector = JsonCompletionCollector(
        Range(1, 1, 1, 1),
        supportsCommitCharacters: true,
        onError: errors.add,
      );
      expect(collector.getNumberOfProposals(), 0);

      collector.add(
        label: 'line1\nline2',
        kind: JsonCompletionItemKind.property,
        insertText: 'a',
      );
      expect(collector.getNumberOfProposals(), 1);
      expect(collector.items.single.label, 'line1↵line2');
      expect(
        collector.items.single.commitCharacters,
        jsonPropertyCommitCharacters,
      );
      expect(collector.items.single.insertTextFormat, isNull);

      final String longLabel = 'a' * 70;
      collector.add(
        label: longLabel,
        kind: JsonCompletionItemKind.value,
        insertText: 'b',
      );
      expect(collector.items[1].label, '${'a' * 57}...');
      expect(collector.items[1].commitCharacters, jsonValueCommitCharacters);

      // Duplicate: first item's text/insertText win; missing documentation,
      // detail and labelDetails are filled from the later proposal.
      collector.add(
        label: 'dup',
        kind: JsonCompletionItemKind.property,
        insertText: 'first',
      );
      collector.add(
        label: 'dup',
        kind: JsonCompletionItemKind.value,
        insertText: 'second',
        documentation: _doc('merged docs'),
        detail: 'merged detail',
        labelDetails: const JsonCompletionLabelDetails(description: 'ld'),
      );
      expect(collector.getNumberOfProposals(), 3);
      final JsonCompletionItem dup = collector.items[2];
      expect(dup.label, 'dup');
      expect(dup.insertText, 'first');
      expect(dup.kind, JsonCompletionItemKind.property);
      expect(dup.documentation?.value, 'merged docs');
      expect(dup.detail, 'merged detail');
      expect(dup.labelDetails?.description, 'ld');

      collector.setAsIncomplete();
      expect(collector.isIncomplete, isTrue);
      collector.error('contribution failed');
      expect(errors, <String>['contribution failed']);
    });
  });

  group('async contribution collection', () {
    test(
      'completeAsync awaits every returned future before filler and result',
      () async {
        final List<String> events = <String>[];
        final Completer<void> slowCompleter = Completer<void>();
        final Completer<void> fastCompleter = Completer<void>();
        final _TestContribution slow = _TestContribution(
          onProperty:
              (
                String uri,
                List<Object?> location,
                String currentWord,
                bool addValue,
                bool isLast,
                JsonCompletionCollector collector,
              ) {
                return slowCompleter.future.then((_) {
                  collector.add(
                    label: 'slow',
                    kind: JsonCompletionItemKind.property,
                    insertText: r'"slow"',
                    insertTextFormat: JsonInsertTextFormat.snippet,
                  );
                  collector.setAsIncomplete();
                  events.add('slow');
                });
              },
        );
        final _TestContribution fast = _TestContribution(
          onProperty:
              (
                String uri,
                List<Object?> location,
                String currentWord,
                bool addValue,
                bool isLast,
                JsonCompletionCollector collector,
              ) {
                return fastCompleter.future.then((_) {
                  collector.add(
                    label: 'fast',
                    kind: JsonCompletionItemKind.property,
                    insertText: r'"fast"',
                    insertTextFormat: JsonInsertTextFormat.snippet,
                  );
                  events.add('fast');
                });
              },
        );
        final _TestContribution empty = _TestContribution(
          onProperty: (
            String uri,
            List<Object?> location,
            String currentWord,
            bool addValue,
            bool isLast,
            JsonCompletionCollector collector,
          ) => Future<void>.value(),
        );
        final JsonLanguageService service = _serviceWithSchema(_propertySchema);

        final Future<JsonCompletionList> pending = _completeAsync(
          service,
          '{"<|>"}',
          contributions: <JsonCompletionContribution>[slow, fast, empty],
        );
        // Let the synchronous collection step run and register its futures.
        await Future<void>.delayed(Duration.zero);
        expect(events, isEmpty, reason: 'both contribution futures pending');

        fastCompleter.complete();
        await Future<void>.delayed(Duration.zero);
        expect(events, <String>['fast']);

        slowCompleter.complete();
        final JsonCompletionList list = await pending;
        expect(events, <String>['fast', 'slow']);
        // Registration order is not item order for async participants: items
        // are appended when each promise adds them, after schema proposals.
        expect(_labels(list), <String>['name', 'other', 'fast', 'slow']);
        expect(list.isIncomplete, isTrue);
      },
    );

    test(
      'an async contribution proposal suppresses the schema filler item',
      () async {
        const Map<String, Object?> fillerSchema = <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'obj': <String, Object?>{'type': 'object'},
          },
        };
        final JsonLanguageService service = _serviceWithSchema(fillerSchema);

        final JsonCompletionList baseline = await _completeAsync(
          service,
          '{"obj": <|>}',
        );
        expect(_labels(baseline), <String>['{}']);

        final _TestContribution contribution = _TestContribution(
          onValue:
              (
                String uri,
                List<Object?> location,
                String propertyKey,
                JsonCompletionCollector collector,
              ) async {
                await Future<void>.delayed(const Duration(milliseconds: 5));
                collector.add(
                  label: 'fromAsync',
                  kind: JsonCompletionItemKind.value,
                  insertText: '1',
                  insertTextFormat: JsonInsertTextFormat.snippet,
                );
              },
        );
        final JsonCompletionList withContribution = await _completeAsync(
          service,
          '{"obj": <|>}',
          contributions: <JsonCompletionContribution>[contribution],
        );
        // Upstream `jsonCompletion.js:192-203`: filler only when
        // `getNumberOfProposals() === 0`, checked after `Promise.all`.
        expect(_labels(withContribution), <String>['fromAsync']);
      },
    );

    test('synchronous complete rejects future-returning contributions; '
        'completeAsync resolves the same contribution', () async {
      final _TestContribution contribution = _TestContribution(
        onProperty:
            (
              String uri,
              List<Object?> location,
              String currentWord,
              bool addValue,
              bool isLast,
              JsonCompletionCollector collector,
            ) {
              return Future<void>.value().then((_) {
                collector.add(
                  label: 'asyncProp',
                  kind: JsonCompletionItemKind.property,
                  insertText: r'"asyncProp": $1',
                  insertTextFormat: JsonInsertTextFormat.snippet,
                );
              });
            },
      );
      final JsonLanguageService service = _serviceWithSchema(_propertySchema);

      expect(
        () => _complete(
          service,
          '{"<|>"}',
          contributions: <JsonCompletionContribution>[contribution],
        ),
        throwsStateError,
      );

      final JsonCompletionList list = await _completeAsync(
        service,
        '{"<|>"}',
        contributions: <JsonCompletionContribution>[contribution],
      );
      expect(_labels(list), <String>['name', 'other', 'asyncProp']);
    });

    test('a contribution future error propagates from completeAsync', () async {
      final _TestContribution contribution = _TestContribution(
        onProperty: (
          String uri,
          List<Object?> location,
          String currentWord,
          bool addValue,
          bool isLast,
          JsonCompletionCollector collector,
        ) => Future<void>.error(StateError('contributor failed')),
      );
      await expectLater(
        _completeAsync(
          _serviceWithSchema(_propertySchema),
          '{"<|>"}',
          contributions: <JsonCompletionContribution>[contribution],
        ),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message,
            'message',
            'contributor failed',
          ),
        ),
      );
    });

    test('service-level completionContributions apply unless a call overrides them', () async {
      final _TestContribution serviceContribution = _TestContribution(
        onProperty:
            (
              String uri,
              List<Object?> location,
              String currentWord,
              bool addValue,
              bool isLast,
              JsonCompletionCollector collector,
            ) {
              collector.add(
                label: 'fromService',
                kind: JsonCompletionItemKind.property,
                insertText: r'"fromService": $1',
                insertTextFormat: JsonInsertTextFormat.snippet,
              );
            },
      );
      final _TestContribution callContribution = _TestContribution(
        onProperty:
            (
              String uri,
              List<Object?> location,
              String currentWord,
              bool addValue,
              bool isLast,
              JsonCompletionCollector collector,
            ) {
              collector.add(
                label: 'fromCall',
                kind: JsonCompletionItemKind.property,
                insertText: r'"fromCall": $1',
                insertTextFormat: JsonInsertTextFormat.snippet,
              );
            },
      );
      final JsonLanguageService service = JsonLanguageService(
        completionContributions: <JsonCompletionContribution>[
          serviceContribution,
        ],
      );

      expect(_labels(_complete(service, '{"<|>"}')), <String>[
        r'$schema',
        'fromService',
      ]);
      expect(
        _labels(
          _complete(
            service,
            '{"<|>"}',
            contributions: <JsonCompletionContribution>[callContribution],
          ),
        ),
        <String>[r'$schema', 'fromCall'],
      );
      expect(_labels(await _completeAsync(service, '{"<|>"}')), <String>[
        r'$schema',
        'fromService',
      ]);
    });
  });

  group('upstream resolveCompletion contributions', () {
    test('resolveAsync consults contributions last-registered first and awaits '
        'futures', () async {
      final JsonCompletionItem item = _plainItem('hero');
      final _TestContribution first = _TestContribution(
        onResolve: (JsonCompletionItem item) =>
            item.copyWith(documentation: _doc('first')),
      );
      final _TestContribution second = _TestContribution(
        onResolve: (JsonCompletionItem item) async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          return item.copyWith(documentation: _doc('second'));
        },
      );
      final _TestContribution deferrer = _TestContribution(
        onResolve: (JsonCompletionItem item) => null,
      );

      // Last-registered non-null resolver wins; async result is awaited.
      final JsonCompletionItem resolved =
          await JsonCompletionComputer.resolveAsync(
            item,
            contributions: <JsonCompletionContribution>[
              first,
              second,
              deferrer,
            ],
          );
      expect(resolved.documentation?.value, 'second');

      // null defers to the earlier contribution (which is synchronous).
      final JsonCompletionItem deferred =
          await JsonCompletionComputer.resolveAsync(
            item,
            contributions: <JsonCompletionContribution>[first, deferrer],
          );
      expect(deferred.documentation?.value, 'first');

      // No contribution resolving the item returns it unchanged.
      final JsonCompletionItem unchanged =
          await JsonCompletionComputer.resolveAsync(
            item,
            contributions: <JsonCompletionContribution>[deferrer],
          );
      expect(identical(unchanged, item), isTrue);
      final JsonCompletionItem noContributions =
          await JsonCompletionComputer.resolveAsync(item);
      expect(identical(noContributions, item), isTrue);
    });

    test(
      'resolveCompletion receives contribution-added items including data',
      () async {
        final _TestContribution contribution = _TestContribution(
          onProperty:
              (
                String uri,
                List<Object?> location,
                String currentWord,
                bool addValue,
                bool isLast,
                JsonCompletionCollector collector,
              ) {
                collector.add(
                  label: 'needsResolve',
                  kind: JsonCompletionItemKind.property,
                  insertText: r'"needsResolve": $1',
                  insertTextFormat: JsonInsertTextFormat.snippet,
                  data: const <String, Object?>{'origin': 'contribution'},
                );
              },
          onResolve: (JsonCompletionItem item) {
            final Object? data = item.data;
            if (data is Map &&
                data['origin'] == 'contribution' &&
                item.label == 'needsResolve') {
              return item.copyWith(
                documentation: _doc('resolved ${item.label}'),
              );
            }
            return null;
          },
        );
        final JsonLanguageService service = JsonLanguageService(
          completionContributions: <JsonCompletionContribution>[contribution],
        );
        final JsonCompletionList list = _complete(service, '{"<|>"}');
        final JsonCompletionItem item = _itemByLabel(list, 'needsResolve');
        expect(item.data, <String, Object?>{'origin': 'contribution'});

        final JsonCompletionItem resolved = await service
            .resolveCompletionItemAsync(item);
        expect(resolved.label, 'needsResolve');
        expect(resolved.documentation?.value, 'resolved needsResolve');
        expect(resolved.data, <String, Object?>{'origin': 'contribution'});
      },
    );

    test(
      'service resolveCompletionItemAsync uses service contributions, allows '
      'per-call overrides, and keeps legacy resolvers working',
      () async {
        final JsonCompletionItem item = _plainItem('hero');
        final _TestContribution serviceResolver = _TestContribution(
          onResolve: (JsonCompletionItem item) =>
              item.copyWith(documentation: _doc('service')),
        );
        final _TestContribution callResolver = _TestContribution(
          onResolve: (JsonCompletionItem item) async {
            await Future<void>.value();
            return item.copyWith(documentation: _doc('call'));
          },
        );
        final JsonLanguageService service = JsonLanguageService(
          completionContributions: <JsonCompletionContribution>[
            serviceResolver,
          ],
        );

        final JsonCompletionItem fromService = await service
            .resolveCompletionItemAsync(item);
        expect(fromService.documentation?.value, 'service');

        final JsonCompletionItem fromCall = await service
            .resolveCompletionItemAsync(
              item,
              contributions: <JsonCompletionContribution>[callResolver],
            );
        expect(fromCall.documentation?.value, 'call');

        // Legacy JsonCompletionResolveContribution callbacks are consulted
        // first (last-registered first), like the synchronous resolve API.
        final JsonCompletionItem legacy = await service
            .resolveCompletionItemAsync(
              item,
              resolveContributions: <JsonCompletionResolveContribution>[
                (JsonCompletionItem item) =>
                    item.copyWith(documentation: _doc('old')),
                (JsonCompletionItem item) =>
                    item.copyWith(documentation: _doc('newer')),
              ],
            );
        expect(legacy.documentation?.value, 'newer');

        // Legacy callbacks returning null defer to the participants.
        final JsonCompletionItem legacyDeferred = await service
            .resolveCompletionItemAsync(
              item,
              resolveContributions: <JsonCompletionResolveContribution>[
                (JsonCompletionItem item) => null,
              ],
            );
        expect(legacyDeferred.documentation?.value, 'service');

        // No contributions: identity, matching upstream with no registered
        // contributions.
        final JsonLanguageService bare = JsonLanguageService();
        final JsonCompletionItem unchanged = await bare
            .resolveCompletionItemAsync(item);
        expect(identical(unchanged, item), isTrue);
      },
    );

    test(
      'jsonResolveCompletionItemAsync adapts an async contribution result and '
      'forwards resolved fields',
      () async {
        final JsonCompletionItem item = _plainItem('hero');
        final _TestContribution contribution = _TestContribution(
          onResolve: (JsonCompletionItem item) async {
            await Future<void>.delayed(const Duration(milliseconds: 5));
            return item.copyWith(
              documentation: _doc('Resolved docs'),
              detail: 'Resolved detail',
            );
          },
        );
        final CompletionItem adapted = await jsonResolveCompletionItemAsync(
          item,
          contributions: <JsonCompletionContribution>[contribution],
        );
        expect(adapted.label, 'hero');
        expect(adapted.documentation, 'Resolved docs');
        expect(adapted.detail, 'Resolved detail');
        expect(adapted.insertText, r'"x": $1');

        final CompletionItem legacyAdapted =
            await jsonResolveCompletionItemAsync(
              item,
              resolveContributions: <JsonCompletionResolveContribution>[
                (JsonCompletionItem item) =>
                    item.copyWith(documentation: _doc('Legacy docs')),
              ],
            );
        expect(legacyAdapted.documentation, 'Legacy docs');
      },
    );
  });

  group('contributions through the JsonLanguageMode executor path', () {
    test('JsonLanguageModeConfig.completionContributions are awaited by '
        'mode.complete', () async {
      final _TestContribution contribution = _TestContribution(
        onProperty:
            (
              String uri,
              List<Object?> location,
              String currentWord,
              bool addValue,
              bool isLast,
              JsonCompletionCollector collector,
            ) async {
              await Future<void>.delayed(const Duration(milliseconds: 5));
              collector.add(
                label: 'viaMode',
                kind: JsonCompletionItemKind.property,
                insertText: r'"viaMode": $1',
                insertTextFormat: JsonInsertTextFormat.snippet,
              );
            },
      );
      final JsonLanguageMode mode = JsonLanguageMode(
        config: JsonLanguageModeConfig(
          uri: _uri,
          completionContributions: <JsonCompletionContribution>[contribution],
        ),
        markers: MarkerService(),
      );
      addTearDown(mode.dispose);
      final _At at = _at('{"<|>"}');
      final JsonCompletionList list = await mode.complete(
        Document.create(at.text),
        at.position,
      );
      expect(_labels(list), <String>[r'$schema', 'viaMode']);
    });

    test(
      'mode.resolveCompletionItemAsync uses service participants and per-call '
      'overrides',
      () async {
        final _TestContribution serviceResolver = _TestContribution(
          onResolve: (JsonCompletionItem item) =>
              item.copyWith(documentation: _doc('mode service')),
        );
        final _TestContribution callResolver = _TestContribution(
          onResolve: (JsonCompletionItem item) async {
            await Future<void>.value();
            return item.copyWith(documentation: _doc('mode call'));
          },
        );
        final JsonLanguageMode mode = JsonLanguageMode(
          config: JsonLanguageModeConfig(
            uri: _uri,
            completionContributions: <JsonCompletionContribution>[
              serviceResolver,
            ],
          ),
          markers: MarkerService(),
        );
        addTearDown(mode.dispose);
        final JsonCompletionItem item = _plainItem('hero');

        final JsonCompletionItem fromService = await mode
            .resolveCompletionItemAsync(item);
        expect(fromService.documentation?.value, 'mode service');

        final JsonCompletionItem fromCall = await mode
            .resolveCompletionItemAsync(
              item,
              contributions: <JsonCompletionContribution>[callResolver],
            );
        expect(fromCall.documentation?.value, 'mode call');
      },
    );
  });

  group('no contributions keeps upstream completion unchanged', () {
    test(
      'empty contribution lists behave like the default completion path',
      () {
        final JsonLanguageService schemaService = _serviceWithSchema(
          _propertySchema,
        );
        final JsonLanguageService bare = JsonLanguageService();

        for (final (JsonLanguageService service, String source)
            in <(JsonLanguageService, String)>[
              (schemaService, '{"<|>"}'),
              (schemaService, '{"name": <|>}'),
              (schemaService, '{na<|>}'),
              (bare, '{na<|>}'),
              (bare, '<|>'),
              (bare, '{"a": {"b": "x<|>"}}'),
            ]) {
          final JsonCompletionList plain = _complete(service, source);
          final JsonCompletionList empty = _complete(
            service,
            source,
            contributions: const <JsonCompletionContribution>[],
          );
          expect(_labels(empty), _labels(plain), reason: source);
          expect(empty.isIncomplete, plain.isIncomplete, reason: source);
          for (int i = 0; i < plain.items.length; i++) {
            expect(
              empty.items[i].label,
              plain.items[i].label,
              reason: '$source item[$i]',
            );
            expect(
              empty.items[i].kind,
              plain.items[i].kind,
              reason: '$source item[$i]',
            );
            expect(empty.items[i].insertText, plain.items[i].insertText);
            expect(
              empty.items[i].documentation?.kind,
              plain.items[i].documentation?.kind,
            );
            expect(
              empty.items[i].documentation?.value,
              plain.items[i].documentation?.value,
            );
            expect(empty.items[i].detail, plain.items[i].detail);
            expect(empty.items[i].filterText, plain.items[i].filterText);
            expect(empty.items[i].sortText, plain.items[i].sortText);
            expect(
              empty.items[i].insertTextFormat,
              plain.items[i].insertTextFormat,
            );
            expect(
              empty.items[i].triggerSuggest,
              plain.items[i].triggerSuggest,
            );
            expect(
              empty.items[i].command?.command,
              plain.items[i].command?.command,
            );
            expect(
              _range(empty.items[i].textEdit.range),
              _range(plain.items[i].textEdit.range),
            );
            expect(
              empty.items[i].textEdit.newText,
              plain.items[i].textEdit.newText,
            );
          }
        }
      },
    );

    test(
      'completeAsync with no contributions matches synchronous complete',
      () async {
        final JsonLanguageService schemaService = _serviceWithSchema(
          _propertySchema,
        );
        final _At at = _at('{"name": <|>}');
        final JsonCompletionList sync = schemaService.complete(
          at.text,
          at.position,
          uri: _uri,
          includeValueTemplates: false,
          includeColorHexTemplates: false,
        );
        final JsonCompletionList async = await schemaService.completeAsync(
          at.text,
          at.position,
          uri: _uri,
          includeValueTemplates: false,
          includeColorHexTemplates: false,
        );
        expect(_labels(async), _labels(sync));
        expect(async.isIncomplete, sync.isIncomplete);
        for (int i = 0; i < sync.items.length; i++) {
          expect(async.items[i].insertText, sync.items[i].insertText);
          expect(
            _range(async.items[i].textEdit.range),
            _range(sync.items[i].textEdit.range),
          );
        }
      },
    );
  });
}
