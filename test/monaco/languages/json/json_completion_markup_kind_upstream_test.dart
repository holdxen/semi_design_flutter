// Upstream-captured completion documentation-markup and kind tests.
//
// Expected values come from
// `reference/upstream_json_completion_markup_reference.json`, captured from
// `vscode-json-languageservice@5.3.11` + `jsonc-parser` (the implementation
// behind Monaco's JSON worker, which constructs the service with
// `clientCapabilities: ClientCapabilities.LATEST`:
// `monaco-editor/src/languages/features/json/jsonWorker.ts:38`) by
// `tools/capture_completion_markup.mjs`.
//
// Upstream sources (`vscode-json-languageservice/lib/umd`):
//   * `services/jsonCompletion.js:941-955` `fromMarkup` / `doesSupportMarkdown`:
//     schema `markdownDescription` / `markdownEnumDescriptions` become
//     `{kind: 'markdown', value}` only when the client's
//     `textDocument.completion.completionItem.documentationFormat` includes
//     `'markdown'`; otherwise `undefined` and the plain `description` /
//     `enumDescriptions` fallback is used.
//   * `services/jsonCompletion.js:200-280,600-648,941-946`: property docs
//     (`fromMarkup || description || ''`), `propertyNames` enum docs
//     (`enumDescription || fromMarkup || description || ''`), enum/const docs
//     (`fromMarkup || description`, then `markdownEnumDescriptions[i]` when
//     supported or `enumDescriptions[i]`), and `defaultSnippets` docs.
//   * `jsonContributions.d.ts:11-20`: `JSONCompletionItem = CompletionItem &
//     {insertText}` / `CompletionsCollector.add(suggestion: JSONCompletionItem)`
//     — contributions may carry any LSP `CompletionItemKind` (1..25) and any
//     `CompletionItem.documentation` (`string | MarkupContent`); Monaco's own
//     completion only emits Module (9), Property (10) and Value (12).
//   * `services/jsonCompletion.js:86-104`: label dedup with
//     `if (!existing.documentation) existing.documentation =
//     suggestion.documentation` (same for `detail` and `labelDetails`), where
//     bare strings are truthy only when non-empty and `MarkupContent` objects
//     are always truthy (captured: `clear-empty-string`, `docfirst`,
//     `markdown-empty-object`, `hero`).
//
// The Dart item models these shapes directly: [JsonCompletionItemKind] has all
// 25 LSP numeric kinds, and [JsonCompletionItem.documentation] is a
// [JsonMarkupContent] (`kind` + `value`) with `isStringForm` recording whether
// upstream sent a bare string or a MarkupContent object. Derived tests at the
// end cover the kind enum/mapping and the provider adapter's flattening of
// `documentation.value` onto the package's String-only
// `CompletionItem.documentation`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _testUri = 'file:///test.json';

Map<String, dynamic> _loadReference() {
  final File file = File(
    'test/monaco/languages/json/reference/'
    'upstream_json_completion_markup_reference.json',
  );
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

List<JsonSchemaAssociation> _associationsFromJson(List<dynamic> raw) {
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

Map<String, dynamic>? _documentationToJson(JsonMarkupContent? doc) {
  if (doc == null) return null;
  return <String, dynamic>{'kind': doc.kind.lspValue, 'value': doc.value};
}

/// Normalized item fields, matching `resultItemToJson` in the capture script.
Map<String, dynamic> _actualItemToJson(JsonCompletionItem item) {
  return <String, dynamic>{
    'label': item.label,
    'kind': item.kind.lspValue,
    'documentation': _documentationToJson(item.documentation),
    'detail': item.detail,
    'labelDetails': item.labelDetails == null
        ? null
        : <String, dynamic>{
            'description': item.labelDetails!.description,
            'detail': item.labelDetails!.detail,
          },
    'sortText': item.sortText,
    'filterText': item.filterText,
    'insertTextFormat': item.insertTextFormat == JsonInsertTextFormat.snippet
        ? 'snippet'
        : 'plain',
    'textEditNewText': item.textEdit.newText,
  };
}

class _SuggestionContribution extends JsonCompletionContribution {
  _SuggestionContribution(this.suggestions);

  final List<Map<String, dynamic>> suggestions;

  @override
  void collectPropertyCompletions(
    String uri,
    List<Object?> location,
    String currentWord,
    bool addValue,
    bool isLast,
    JsonCompletionCollector collector,
  ) {
    for (final Map<String, dynamic> s in suggestions) {
      final Map<String, dynamic>? rawDoc =
          s['documentation'] as Map<String, dynamic>?;
      JsonMarkupContent? documentation;
      if (rawDoc != null) {
        final String value = rawDoc['value'] as String;
        final bool markdown = rawDoc['kind'] == 'markdown';
        documentation = s['documentationStringForm'] == true
            // A bare LSP string: plaintext and falsy when empty.
            ? JsonMarkupContent.plainText(value)
            // An explicit MarkupContent object: always truthy, even empty.
            : JsonMarkupContent(
                kind: markdown
                    ? JsonMarkupKind.markdown
                    : JsonMarkupKind.plaintext,
                value: value,
              );
      }
      final Map<String, dynamic>? rawLabelDetails =
          s['labelDetails'] as Map<String, dynamic>?;
      collector.add(
        label: s['label'] as String,
        kind: JsonCompletionItemKind.fromLspValue(s['kind'])!,
        insertText: s['insertText'] as String,
        documentation: documentation,
        detail: s['detail'] as String?,
        labelDetails: rawLabelDetails == null
            ? null
            : JsonCompletionLabelDetails(
                description: rawLabelDetails['description'] as String?,
                detail: rawLabelDetails['detail'] as String?,
              ),
      );
    }
  }
}

void main() {
  final Map<String, dynamic> reference = _loadReference();
  final List<Map<String, dynamic>> capabilityCases =
      (reference['capabilities'] as List<dynamic>).cast<Map<String, dynamic>>();
  final List<JsonSchemaAssociation> schemas = _associationsFromJson(
    reference['schemas'] as List<dynamic>,
  );
  final List<Map<String, dynamic>> contributionCases =
      (reference['contributions'] as List<dynamic>)
          .cast<Map<String, dynamic>>();

  group('upstream completion documentation capabilities', () {
    test('reference has both capability variants', () {
      expect(reference['meta'], isA<Map<String, dynamic>>());
      expect(
        capabilityCases.map((Map<String, dynamic> c) => c['capability']),
        containsAll(<String>['latest', 'plaintextOnly']),
      );
      expect(contributionCases, isNotEmpty);
    });

    for (final Map<String, dynamic> fixture in capabilityCases) {
      final String name = fixture['name'] as String;
      test(name, () {
        final String capability = fixture['capability'] as String;
        final List<dynamic> position = fixture['position'] as List<dynamic>;
        final JsonLanguageService service = JsonLanguageService(
          schemas: schemas,
        );
        final JsonCompletionList result = service.complete(
          fixture['text'] as String,
          Position(position[0] as int, position[1] as int),
          uri: _testUri,
          includeValueTemplates: false,
          includeColorHexTemplates: false,
          supportsMarkdown: capability == 'latest',
        );
        final List<Map<String, dynamic>> expected =
            (fixture['items'] as List<dynamic>).cast<Map<String, dynamic>>();
        expect(
          result.items.map((JsonCompletionItem i) => i.label).toList(),
          expected.map((Map<String, dynamic> i) => i['label']).toList(),
        );
        final List<String> diffs = <String>[];
        for (int i = 0; i < expected.length; i++) {
          final Map<String, dynamic> actual = _actualItemToJson(
            result.items[i],
          );
          if (jsonEncode(actual) != jsonEncode(expected[i])) {
            diffs.add(
              'item[$i] ${expected[i]['label']}: '
              'actual=${jsonEncode(actual)} '
              'expected=${jsonEncode(expected[i])}',
            );
          }
        }
        expect(diffs, isEmpty, reason: diffs.join('\n'));
        // Built-in JSON completion only emits Module (9), Property (10) and
        // Value (12); the full kind range is for contributions.
        for (final JsonCompletionItem item in result.items) {
          expect(
            item.kind,
            anyOf(
              JsonCompletionItemKind.module,
              JsonCompletionItemKind.property,
              JsonCompletionItemKind.value,
            ),
            reason: 'built-in item ${item.label}',
          );
        }
      });
    }
  });

  group('upstream contribution kinds and collector merge', () {
    test(contributionCases.single['name'] as String, () {
      final Map<String, dynamic> fixture = contributionCases.single;
      final List<dynamic> position = fixture['position'] as List<dynamic>;
      final List<Map<String, dynamic>> suggestions =
          (fixture['suggestions'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      final List<Map<String, dynamic>> expected =
          (fixture['items'] as List<dynamic>).cast<Map<String, dynamic>>();
      final JsonCompletionList result = JsonLanguageService().complete(
        fixture['text'] as String,
        Position(position[0] as int, position[1] as int),
        uri: _testUri,
        contributions: <JsonCompletionContribution>[
          _SuggestionContribution(suggestions),
        ],
      );
      expect(
        result.items.map((JsonCompletionItem i) => i.label).toList(),
        expected.map((Map<String, dynamic> i) => i['label']).toList(),
      );
      final List<String> diffs = <String>[];
      for (int i = 0; i < expected.length; i++) {
        final Map<String, dynamic> actual = _actualItemToJson(result.items[i]);
        if (jsonEncode(actual) != jsonEncode(expected[i])) {
          diffs.add(
            'item[$i] ${expected[i]['label']}: '
            'actual=${jsonEncode(actual)} '
            'expected=${jsonEncode(expected[i])}',
          );
        }
      }
      expect(diffs, isEmpty, reason: diffs.join('\n'));

      // Every LSP CompletionItemKind 1..25 survives the collector.
      expect(
        result.items
            .where((JsonCompletionItem i) => i.label.startsWith('kind-'))
            .map((JsonCompletionItem i) => i.kind.lspValue)
            .toSet(),
        <int>{for (int kind = 1; kind <= 25; kind++) kind},
      );

      JsonCompletionItem byLabel(String label) =>
          result.items.firstWhere((JsonCompletionItem i) => i.label == label);

      // First markdown documentation wins against a later plain string, and
      // the first item's kind/detail are kept (`jsonCompletion.js:98-104`).
      final JsonCompletionItem hero = byLabel('hero');
      expect(hero.kind, JsonCompletionItemKind.enumMember);
      expect(hero.kind.lspValue, 20);
      expect(hero.documentation?.kind, JsonMarkupKind.markdown);
      expect(hero.documentation?.value, '**hero markdown**');
      expect(hero.detail, 'hd');

      // Missing documentation is filled from the later duplicate.
      final JsonCompletionItem emptyFirst = byLabel('emptyfirst');
      expect(emptyFirst.kind, JsonCompletionItemKind.enum_);
      expect(emptyFirst.documentation?.kind, JsonMarkupKind.markdown);
      expect(emptyFirst.documentation?.value, '**later md**');

      // A truthy empty MarkupContent object is preserved...
      final JsonCompletionItem docFirst = byLabel('docfirst');
      expect(docFirst.kind, JsonCompletionItemKind.typeParameter);
      expect(docFirst.documentation?.kind, JsonMarkupKind.plaintext);
      expect(docFirst.documentation?.value, '');
      expect(docFirst.documentation?.isStringForm, isFalse);
      final JsonCompletionItem mdEmpty = byLabel('markdown-empty-object');
      expect(mdEmpty.documentation?.kind, JsonMarkupKind.markdown);
      expect(mdEmpty.documentation?.value, '');
      // ...while a bare empty string is falsy and gets overwritten (here the
      // later duplicate omits documentation, so the value is cleared to null).
      expect(byLabel('clear-empty-string').documentation, isNull);
      expect(byLabel('clear-detail-string').detail, isNull);
      expect(
        byLabel('labeldetails-first-wins').labelDetails?.description,
        'first ld',
      );
      expect(
        byLabel('labeldetails-missing-first').labelDetails?.description,
        'filled ld',
      );
    });
  });

  group('derived: full LSP CompletionItemKind interop', () {
    test('enum carries every LSP kind 1..25 with its numeric value', () {
      expect(JsonCompletionItemKind.values, hasLength(25));
      for (int i = 0; i < JsonCompletionItemKind.values.length; i++) {
        final JsonCompletionItemKind kind = JsonCompletionItemKind.values[i];
        expect(kind.lspValue, i + 1, reason: kind.name);
        expect(JsonCompletionItemKind.fromLspValue(kind.lspValue), kind);
        expect(JsonCompletionItemKind.fromLspValue('$i'), isNull);
      }
      expect(JsonCompletionItemKind.fromLspValue(0), isNull);
      expect(JsonCompletionItemKind.fromLspValue(26), isNull);
      expect(JsonCompletionItemKind.module.lspValue, 9);
      expect(JsonCompletionItemKind.property.lspValue, 10);
      expect(JsonCompletionItemKind.value.lspValue, 12);
    });

    test('jsonCompletionItemKindToMonaco maps every LSP kind', () {
      const List<CompletionItemKind> expected = <CompletionItemKind>[
        CompletionItemKind.text,
        CompletionItemKind.method,
        CompletionItemKind.function,
        CompletionItemKind.constructor,
        CompletionItemKind.field,
        CompletionItemKind.variable,
        CompletionItemKind.class_,
        CompletionItemKind.interface,
        CompletionItemKind.module,
        CompletionItemKind.property,
        CompletionItemKind.unit,
        CompletionItemKind.value,
        CompletionItemKind.enum_,
        CompletionItemKind.keyword,
        CompletionItemKind.snippet,
        CompletionItemKind.color,
        CompletionItemKind.file,
        CompletionItemKind.reference,
        CompletionItemKind.folder,
        CompletionItemKind.enumMember,
        CompletionItemKind.constant,
        CompletionItemKind.struct,
        CompletionItemKind.event,
        CompletionItemKind.operator,
        CompletionItemKind.typeParameter,
      ];
      expect(expected, hasLength(25));
      for (int i = 0; i < expected.length; i++) {
        expect(
          jsonCompletionItemKindToMonaco(JsonCompletionItemKind.values[i]),
          expected[i],
          reason: JsonCompletionItemKind.values[i].name,
        );
      }
    });

    test('contribution kind 20 reaches the adapter as enumMember', () {
      final List<Map<String, dynamic>> suggestions =
          (contributionCases.single['suggestions'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      final JsonCompletionItem hero = JsonLanguageService()
          .complete(
            '{}',
            const Position(1, 2),
            contributions: <JsonCompletionContribution>[
              _SuggestionContribution(suggestions),
            ],
          )
          .items
          .firstWhere((JsonCompletionItem i) => i.label == 'hero');
      expect(hero.kind, JsonCompletionItemKind.enumMember);
      final CompletionItem mapped = jsonCompletionItemToCompletionItem(hero);
      expect(mapped.kind, CompletionItemKind.enumMember);
      // The package's CompletionItem.documentation is String-only; the
      // binding flattens the MarkupContent value (markdown text preserved).
      expect(mapped.documentation, '**hero markdown**');
    });

    test(
      'adapter flattens markdown docs while the JSON item keeps the kind',
      () {
        final List<JsonSchemaAssociation> markupSchemas = schemas;
        final JsonLanguageService service = JsonLanguageService(
          schemas: markupSchemas,
        );
        final JsonCompletionItem raw = service
            .complete('{\n  ""\n}', const Position(2, 4), uri: _testUri)
            .items
            .firstWhere((JsonCompletionItem i) => i.label == 'md');
        expect(raw.documentation?.kind, JsonMarkupKind.markdown);
        expect(raw.documentation?.value, '**md prop**');
        final CompletionItem mapped = jsonCompletionItemToCompletionItem(raw);
        expect(mapped.documentation, '**md prop**');
        expect(mapped.kind, CompletionItemKind.property);

        // Plain descriptions become plaintext MarkupContent.
        final JsonCompletionItem plain = service
            .complete('{\n  ""\n}', const Position(2, 4), uri: _testUri)
            .items
            .firstWhere((JsonCompletionItem i) => i.label == 'plain');
        expect(plain.documentation?.kind, JsonMarkupKind.plaintext);
        expect(plain.documentation?.value, 'plain desc');
        expect(
          jsonCompletionItemToCompletionItem(plain).documentation,
          'plain desc',
        );
      },
    );

    test('completeAsync honours supportsMarkdown like the sync path', () async {
      final JsonLanguageService service = JsonLanguageService(schemas: schemas);
      final JsonCompletionItem latest = (await service.completeAsync(
        '{\n  ""\n}',
        const Position(2, 4),
        uri: _testUri,
        includeValueTemplates: false,
        includeColorHexTemplates: false,
      )).items.firstWhere((JsonCompletionItem i) => i.label == 'md');
      expect(latest.documentation?.kind, JsonMarkupKind.markdown);

      final JsonCompletionItem plaintext = (await service.completeAsync(
        '{\n  ""\n}',
        const Position(2, 4),
        uri: _testUri,
        includeValueTemplates: false,
        includeColorHexTemplates: false,
        supportsMarkdown: false,
      )).items.firstWhere((JsonCompletionItem i) => i.label == 'md');
      expect(plaintext.documentation?.kind, JsonMarkupKind.plaintext);
      expect(plaintext.documentation?.value, 'md plain desc');
    });

    test(
      'JSON item documentation round-trips MarkupContent kind and value',
      () {
        const JsonMarkupContent markdown = JsonMarkupContent.markdown('**x**');
        expect(markdown.kind, JsonMarkupKind.markdown);
        expect(markdown.kind.lspValue, 'markdown');
        expect(markdown.value, '**x**');
        expect(markdown.isMarkdown, isTrue);
        expect(markdown.isStringForm, isFalse);

        const JsonMarkupContent plain = JsonMarkupContent.plainText('x');
        expect(plain.kind, JsonMarkupKind.plaintext);
        expect(plain.kind.lspValue, 'plaintext');
        expect(plain.value, 'x');
        expect(plain.isMarkdown, isFalse);
        expect(plain.isStringForm, isTrue);

        const JsonMarkupContent explicitPlain = JsonMarkupContent(
          kind: JsonMarkupKind.plaintext,
          value: '',
        );
        expect(explicitPlain.isStringForm, isFalse);
        expect(explicitPlain.value, '');

        final JsonCompletionItem item = JsonCompletionItem(
          label: 'x',
          kind: JsonCompletionItemKind.value,
          textEdit: JsonTextEdit(range: Range(1, 1, 1, 1), newText: '"x"'),
          insertText: '"x"',
          documentation: markdown,
        );
        expect(item.copyWith(detail: 'd').documentation, markdown);
        expect(item.copyWith(detail: 'd').detail, 'd');
        expect(jsonEmptyDocumentation.kind, JsonMarkupKind.plaintext);
        expect(jsonEmptyDocumentation.value, '');
      },
    );
  });
}
