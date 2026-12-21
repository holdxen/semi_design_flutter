// Upstream-derived completion-field mapping tests for the JSON provider
// binding.
//
// Source mapping: Monaco's `CompletionAdapter.provideCompletionItems`
// (`src/languages/features/common/lspLanguageFeatures.ts:194-226`, Monaco
// 0.57) applied to `vscode-json-languageservice@5.3.11` JSON completion items
// (`services/jsonCompletion.js`: every collector-add gets
// `insertTextFormat: InsertTextFormat.Snippet` and `textEdit = replace(range,
// insertText)`):
//   * `entry.textEdit.newText` -> `insertText` (the `InsertReplaceEdit` shape
//     sets `range` to the replace range and `insertRange` to the insert range);
//   * `insertTextFormat === Snippet` -> `insertTextRules =
//     CompletionItemInsertTextRule.insertAsSnippet` (raw template, expanded by
//     the snippet session on accept — never pre-expanded by the adapter);
//   * `additionalTextEdits` -> `MonacoTextEdit` in document coordinates;
//   * `tags` / `detail` / `documentation` / `filterText` / `preselect` /
//     `commitCharacters` forwarded (LSP `CompletionItem` fields that the JSON
//     completion item type carries even though jsonCompletion.js 5.3.11 emits
//     none of tags/edits/preselect/insertRange today).
//
// Real items come from the ported JSON completion (`JsonLanguageService.complete`);
// the LSP-shaped field tests construct `JsonCompletionItem` directly, like the
// CSS/HTML equivalents (css_completion_fields_upstream_test.dart).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _testUri = 'file:///test.json';

JsonLanguageService _service() {
  return JsonLanguageService(
    schemas: <JsonSchemaAssociation>[
      JsonSchemaAssociation(
        uri: 'http://example.com/schema.json',
        fileMatch: const <String>['*.json'],
        schema: const <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'name': <String, Object?>{
              'type': 'string',
              'default': 'demo',
              'description': 'The name',
            },
            'age': <String, Object?>{'type': 'integer', 'default': 30},
            'role': <String, Object?>{
              'type': 'string',
              'enum': <String>['admin', 'user'],
            },
            'color': <String, Object?>{'type': 'string', 'format': 'color'},
          },
        },
      ),
    ],
  );
}

JsonCompletionItem _item(
  JsonLanguageService service,
  String text,
  Position position,
  String label,
) {
  final JsonCompletionList list = service.complete(
    text,
    position,
    uri: _testUri,
  );
  return list.items.firstWhere(
    (JsonCompletionItem item) => item.label == label,
  );
}

void main() {
  final JsonLanguageService service = _service();

  group('real JSON service items (vscode-json-languageservice 5.3.11)', () {
    test('property snippet keeps raw template and sets InsertAsSnippet', () {
      final JsonCompletionItem raw = _item(
        service,
        '{\n  ""\n}',
        const Position(2, 4),
        'name',
      );
      expect(raw.insertTextFormat, JsonInsertTextFormat.snippet);
      expect(raw.textEdit.newText, r'"name": "${1:demo}"');

      final CompletionItem mapped = jsonCompletionItemToCompletionItem(raw);
      expect(mapped.label, 'name');
      expect(mapped.insertText, r'"name": "${1:demo}"');
      expect(
        mapped.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(mapped.insertAsSnippet, isTrue);
      expect(mapped.keepWhitespace, isFalse);
      expect(mapped.range, Range(2, 3, 2, 5));
      expect(mapped.insertRange, isNull);
      expect(mapped.kind, CompletionItemKind.property);
      expect(mapped.documentation, 'The name');
      expect(mapped.filterText, '"name"');
      expect(mapped.additionalTextEdits, isEmpty);
      expect(mapped.commitCharacters, isEmpty);
      expect(mapped.preselect, isFalse);
      expect(mapped.deprecated, isFalse);
    });

    test('value snippet keeps raw template (color hex)', () {
      final JsonCompletionItem raw = _item(
        service,
        '{"color": ""}',
        const Position(1, 12),
        '"#RRGGBB"',
      );
      expect(raw.insertTextFormat, JsonInsertTextFormat.snippet);
      expect(raw.textEdit.newText, r'"#${1:RRGGBB}"');

      final CompletionItem mapped = jsonCompletionItemToCompletionItem(raw);
      // The raw `${1:...}` template is not expanded here.
      expect(mapped.insertText, r'"#${1:RRGGBB}"');
      expect(
        mapped.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(mapped.insertAsSnippet, isTrue);
      expect(mapped.range, Range(1, 11, 1, 13));
      expect(mapped.detail, isNull);
      expect(mapped.documentation, 'Hex color');
      expect(mapped.filterText, '"#RRGGBB"');
      expect(mapped.kind, CompletionItemKind.value);
      expect(mapped.additionalTextEdits, isEmpty);
      expect(mapped.deprecated, isFalse);
    });

    test('value without a default stays raw with the snippet rule', () {
      final JsonCompletionItem role = _item(
        service,
        '{\n  ""\n}',
        const Position(2, 4),
        'role',
      );
      expect(role.insertTextFormat, JsonInsertTextFormat.snippet);
      expect(role.textEdit.newText, r'"role": $1');
      final CompletionItem mapped = jsonCompletionItemToCompletionItem(role);
      expect(mapped.insertText, r'"role": $1');
      expect(
        mapped.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
    });

    test('a property ending in a tab stop carries the triggerSuggest command '
        'through the adapter', () {
      // `jsonCompletion.js` sets `command: {title: 'Suggest', command:
      // 'editor.action.triggerSuggest'}` when the property insert text ends
      // in `$1` plus the separator; the enum value `role` has no default, so
      // its template is `"role": $1`.
      final JsonCompletionItem raw = _item(
        service,
        '{\n  ""\n}',
        const Position(2, 4),
        'role',
      );
      expect(raw.command?.title, 'Suggest');
      expect(raw.command?.command, 'editor.action.triggerSuggest');
      expect(raw.triggerSuggest, isTrue);
      expect(raw.data, isNull);
      expect(raw.insertTextMode, isNull);

      final CompletionItem mapped = jsonCompletionItemToCompletionItem(raw);
      expect(mapped.command, isNotNull);
      expect(mapped.command!.id, 'editor.action.triggerSuggest');
      expect(mapped.command!.title, 'Suggest');
      expect(mapped.command!.arguments, isEmpty);
      expect(mapped.data, isNull);
      expect(mapped.insertTextMode, isNull);
      // A property without the trailing tab stop has no command.
      final CompletionItem name = jsonCompletionItemToCompletionItem(
        _item(service, '{\n  ""\n}', const Position(2, 4), 'name'),
      );
      expect(name.command, isNull);
    });

    test('every item emitted by the completion computer is snippet format', () {
      final List<JsonCompletionList> lists = <JsonCompletionList>[
        service.complete('{\n  ""\n}', const Position(2, 4), uri: _testUri),
        service.complete('{"color": ""}', const Position(1, 12), uri: _testUri),
        // Schema-less value templates also emit InsertTextFormat.Snippet.
        JsonLanguageService().complete('{"a": }', const Position(1, 7)),
      ];
      int count = 0;
      for (final JsonCompletionList list in lists) {
        for (final JsonCompletionItem item in list.items) {
          count++;
          expect(
            item.insertTextFormat,
            JsonInsertTextFormat.snippet,
            reason: 'item ${item.label}',
          );
        }
      }
      expect(count, greaterThan(0));
    });
  });

  group('LSP CompletionItem fields forwarded', () {
    test('snippet item forwards insertRange, edits, preselect, deprecated and '
        'commitCharacters', () {
      final JsonCompletionItem item = JsonCompletionItem(
        label: 'hero',
        kind: JsonCompletionItemKind.property,
        textEdit: JsonTextEdit(
          range: Range(2, 3, 2, 6),
          newText: r'"hero": $1',
        ),
        insertText: r'"hero": $1',
        insertTextFormat: JsonInsertTextFormat.snippet,
        sortText: 'a_hero',
        detail: 'hero detail',
        documentation: const JsonMarkupContent.plainText('hero docs'),
        tags: const <JsonCompletionItemTag>[JsonCompletionItemTag.deprecated],
        filterText: 'hero-filter',
        // LSP InsertReplaceEdit: `textEdit.range` is the replace range and
        // `insertRange` is the insert range.
        insertRange: Range(2, 3, 2, 5),
        preselect: true,
        commitCharacters: const <String>[':', ' '],
        additionalTextEdits: <JsonTextEdit>[
          JsonTextEdit(range: Range(1, 1, 1, 5), newText: '--x: 1\n'),
          JsonTextEdit(range: Range(3, 1, 3, 2), newText: '/* note */'),
        ],
      );

      final CompletionItem mapped = jsonCompletionItemToCompletionItem(item);
      expect(mapped.label, 'hero');
      expect(mapped.insertText, r'"hero": $1');
      expect(
        mapped.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      // replace range comes from textEdit.range; insert end is separate.
      expect(mapped.range, Range(2, 3, 2, 6));
      expect(mapped.insertRange, Range(2, 3, 2, 5));
      expect(mapped.detail, 'hero detail');
      expect(mapped.documentation, 'hero docs');
      expect(mapped.sortText, 'a_hero');
      expect(mapped.filterText, 'hero-filter');
      expect(mapped.deprecated, isTrue);
      expect(mapped.preselect, isTrue);
      expect(mapped.commitCharacters, <String>[':', ' ']);
      expect(mapped.additionalTextEdits, hasLength(2));
      expect(mapped.additionalTextEdits[0].range, Range(1, 1, 1, 5));
      expect(mapped.additionalTextEdits[0].newText, '--x: 1\n');
      expect(mapped.additionalTextEdits[1].range, Range(3, 1, 3, 2));
      expect(mapped.additionalTextEdits[1].newText, '/* note */');
    });

    test('plain item keeps its literal text and gets no snippet rule', () {
      final JsonCompletionItem item = JsonCompletionItem(
        label: 'content',
        kind: JsonCompletionItemKind.value,
        textEdit: JsonTextEdit(
          range: Range(1, 1, 1, 8),
          newText: r'"$1" {value}',
        ),
        insertText: r'"$1" {value}',
        insertTextFormat: JsonInsertTextFormat.plainText,
        tags: const <JsonCompletionItemTag>[],
      );
      final CompletionItem mapped = jsonCompletionItemToCompletionItem(item);
      // A plain item is never interpreted as snippet syntax; keeping the
      // literal text is the suggest accept path's job.
      expect(mapped.insertText, r'"$1" {value}');
      expect(mapped.insertTextRules, CompletionItemInsertTextRule.none);
      expect(mapped.insertAsSnippet, isFalse);
      expect(mapped.deprecated, isFalse);
      expect(mapped.additionalTextEdits, isEmpty);
      expect(mapped.insertRange, isNull);
    });

    test('omitted insertTextFormat is LSP default plainText', () {
      final JsonCompletionItem item = JsonCompletionItem(
        label: 'x',
        kind: JsonCompletionItemKind.value,
        textEdit: JsonTextEdit(range: Range(1, 1, 1, 1), newText: r'$1'),
        insertText: r'$1',
      );
      expect(item.insertTextFormat, isNull);
      final CompletionItem mapped = jsonCompletionItemToCompletionItem(item);
      expect(mapped.insertText, r'$1');
      expect(mapped.insertTextRules, CompletionItemInsertTextRule.none);
      expect(mapped.insertAsSnippet, isFalse);
    });

    test(
      'command, data and insertTextMode are forwarded to CompletionItem',
      () {
        final JsonCompletionItem item = JsonCompletionItem(
          label: 'hero',
          kind: JsonCompletionItemKind.property,
          textEdit: JsonTextEdit(
            range: Range(2, 3, 2, 6),
            newText: r'"hero": $1',
          ),
          insertText: r'"hero": $1',
          insertTextFormat: JsonInsertTextFormat.snippet,
          command: const JsonCompletionCommand(
            title: 'Run command',
            command: 'hero.run',
            arguments: <Object?>[1, 'two'],
          ),
          data: const <String, Object?>{'origin': 'schema', 'index': 3},
          insertTextMode: JsonInsertTextMode.asIs,
        );
        final CompletionItem mapped = jsonCompletionItemToCompletionItem(item);
        expect(mapped.command, isNotNull);
        expect(mapped.command!.id, 'hero.run');
        expect(mapped.command!.title, 'Run command');
        expect(mapped.command!.arguments, <Object?>[1, 'two']);
        expect(mapped.data, const <String, Object?>{
          'origin': 'schema',
          'index': 3,
        });
        expect(mapped.insertTextMode, CompletionItemInsertTextMode.asIs);

        final JsonCompletionItem adjusted = item.copyWith(
          insertTextMode: JsonInsertTextMode.adjustIndentation,
        );
        expect(
          jsonCompletionItemToCompletionItem(adjusted).insertTextMode,
          CompletionItemInsertTextMode.adjustIndentation,
        );
      },
    );

    test(
      'deprecated comes from the tags list; labelDetails wins over detail',
      () {
        final JsonCompletionItem item = JsonCompletionItem(
          label: 'old',
          kind: JsonCompletionItemKind.property,
          textEdit: JsonTextEdit(range: Range(1, 1, 1, 1), newText: 'old'),
          insertText: 'old',
          insertTextFormat: JsonInsertTextFormat.snippet,
          labelDetails: const JsonCompletionLabelDetails(
            description: 'Deprecated',
          ),
          detail: 'fallback',
          tags: const <JsonCompletionItemTag>[JsonCompletionItemTag.deprecated],
        );
        final CompletionItem mapped = jsonCompletionItemToCompletionItem(item);
        expect(mapped.deprecated, isTrue);
        expect(mapped.detail, 'Deprecated');
        expect(
          mapped.insertTextRules,
          CompletionItemInsertTextRule.insertAsSnippet,
        );
      },
    );
  });

  group('resolve contributions preserve LSP fields', () {
    test(
      'jsonResolveCompletionItem forwards fields added by a contribution',
      () {
        final JsonCompletionItem original = JsonCompletionItem(
          label: 'hero',
          kind: JsonCompletionItemKind.property,
          textEdit: JsonTextEdit(
            range: Range(1, 1, 1, 1),
            newText: r'"hero": $1',
          ),
          insertText: r'"hero": $1',
          insertTextFormat: JsonInsertTextFormat.snippet,
        );
        JsonCompletionItem resolved(JsonCompletionItem item) {
          return JsonCompletionItem(
            label: item.label,
            kind: item.kind,
            textEdit: item.textEdit,
            insertText: item.insertText,
            insertTextFormat: JsonInsertTextFormat.snippet,
            documentation: const JsonMarkupContent.plainText('Resolved docs'),
            insertRange: Range(1, 1, 1, 6),
            preselect: true,
            tags: const <JsonCompletionItemTag>[
              JsonCompletionItemTag.deprecated,
            ],
            additionalTextEdits: <JsonTextEdit>[
              JsonTextEdit(range: Range(2, 1, 2, 1), newText: '\n"tail": 1'),
            ],
          );
        }

        final CompletionItem adapted = jsonResolveCompletionItem(
          original,
          contributions: <JsonCompletionResolveContribution>[resolved],
        );
        expect(adapted.documentation, 'Resolved docs');
        expect(adapted.insertText, r'"hero": $1');
        expect(
          adapted.insertTextRules,
          CompletionItemInsertTextRule.insertAsSnippet,
        );
        expect(adapted.insertRange, Range(1, 1, 1, 6));
        expect(adapted.preselect, isTrue);
        expect(adapted.deprecated, isTrue);
        expect(adapted.additionalTextEdits, hasLength(1));
        expect(adapted.additionalTextEdits.single.newText, '\n"tail": 1');
      },
    );
  });

  group('JsonCompletionProvider', () {
    test(
      'provider output keeps the raw template and InsertAsSnippet',
      () async {
        final Document model = Document.create('{\n  ""\n}');
        final CompletionList? list =
            await JsonCompletionProvider(
              service,
              uri: _testUri,
            ).provideCompletionItems(
              model,
              const Position(2, 4),
              CancellationTokenSource().token,
            );
        final CompletionItem item = list!.items.firstWhere(
          (CompletionItem item) => item.label == 'name',
        );
        expect(item.insertText, r'"name": "${1:demo}"');
        expect(
          item.insertTextRules,
          CompletionItemInsertTextRule.insertAsSnippet,
        );
        expect(item.insertAsSnippet, isTrue);
      },
    );
  });
}
