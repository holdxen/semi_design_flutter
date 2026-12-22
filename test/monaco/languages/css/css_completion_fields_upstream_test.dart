// Upstream-derived completion-field mapping tests for the CSS provider
// binding.
//
// Source mapping: Monaco's `CompletionAdapter.provideCompletionItems`
// (`src/languages/features/common/lspLanguageFeatures.ts:194-226`, Monaco
// 0.57):
//   * `entry.textEdit!.newText` -> `insertText` (the `InsertReplaceEdit` shape
//     sets `range` to the replace range and `insertRange` to the insert range);
//   * `insertTextFormat === Snippet` -> `insertTextRules =
//     CompletionItemInsertTextRule.InsertAsSnippet` (raw template, expanded by
//     the snippet session on accept — never pre-expanded by the adapter);
//   * `additionalTextEdits` -> `MonacoTextEdit` in document coordinates;
//   * `tags` / `detail` / `documentation` / `filterText` / `preselect` /
//     `commitCharacters` forwarded (LSP `CompletionItem` fields that the
//     languageservice type carries even where vscode-css-languageservice
//     6.2.14 does not emit them today).
//
// Real items come from the ported vscode-css-languageservice@6.2.14 completion
// (`reference/upstream_css_reference.json`: `property_prefix`, `value_color`).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

CssCompletionItem _item(
  CssLanguageService service,
  String text,
  List<int> position,
  String label,
) {
  final CssCompletionList list = service.completion(
    text,
    Position(position[0], position[1]),
  );
  return list.items.firstWhere((CssCompletionItem item) => item.label == label);
}

void main() {
  final CssLanguageService service = CssLanguageService();

  group('real CSS service items (vscode-css-languageservice 6.2.14)', () {
    test('property snippet keeps raw template and sets InsertAsSnippet', () {
      final CssCompletionItem item = _item(service, 'a {\n  col\n}\n', <int>[
        2,
        6,
      ], 'additive-symbols');
      expect(item.insertTextFormat, CssInsertTextFormat.snippet);
      expect(item.textEdit!.newText, r'additive-symbols: $0;');

      final CompletionItem mapped = cssToCompletionItem(item);
      expect(mapped.label, 'additive-symbols');
      expect(mapped.insertText, r'additive-symbols: $0;');
      expect(
        mapped.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(mapped.insertAsSnippet, isTrue);
      expect(mapped.range, Range(2, 3, 2, 6));
      expect(mapped.insertRange, isNull);
      expect(mapped.kind, CompletionItemKind.property);
      expect(mapped.sortText, startsWith('d_'));
      expect(mapped.documentation, contains('@counter'));
      expect(mapped.additionalTextEdits, isEmpty);
      expect(mapped.commitCharacters, isEmpty);
      expect(mapped.preselect, isFalse);
      expect(mapped.deprecated, isFalse);
    });

    test('value function snippet keeps raw template (rgb)', () {
      final CssCompletionItem item = _item(
        service,
        'a {\n  color: \n}\n',
        <int>[2, 10],
        'rgb',
      );
      expect(item.insertTextFormat, CssInsertTextFormat.snippet);
      expect(item.textEdit!.newText, r'rgb(${1:red}, ${2:green}, ${3:blue})');

      final CompletionItem mapped = cssToCompletionItem(item);
      // The raw `${1:...}` template is not expanded here.
      expect(mapped.insertText, r'rgb(${1:red}, ${2:green}, ${3:blue})');
      expect(
        mapped.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(mapped.insertAsSnippet, isTrue);
      expect(mapped.range, Range(2, 10, 2, 10));
      expect(mapped.detail, item.detail);
      expect(mapped.detail, 'rgb(\$red, \$green, \$blue)');
      expect(mapped.kind, CompletionItemKind.function);
      expect(
        mapped.documentation,
        'Creates a Color from red, green, and blue values.',
      );
    });

    test('plain value stays plain and has no snippet rule', () {
      final CssCompletionItem item = _item(
        service,
        'a {\n  color: \n}\n',
        <int>[2, 10],
        'aliceblue',
      );
      expect(item.insertTextFormat, isNull);

      final CompletionItem mapped = cssToCompletionItem(item);
      expect(mapped.insertText, 'aliceblue');
      expect(mapped.insertTextRules, CompletionItemInsertTextRule.none);
      expect(mapped.insertAsSnippet, isFalse);
      expect(mapped.kind, CompletionItemKind.value);
      expect(mapped.documentation, '#f0f8ff');
    });

    test('deprecated tag maps to CompletionItem.deprecated', () {
      final CssCompletionItem item = _item(service, 'a {\n  col\n}\n', <int>[
        2,
        6,
      ], 'grid-column-gap');
      expect(item.tags, <CssCompletionItemTag>[
        CssCompletionItemTag.deprecated,
      ]);
      final CompletionItem mapped = cssToCompletionItem(item);
      expect(mapped.deprecated, isTrue);
      expect(mapped.insertText, r'grid-column-gap: $0;');
      expect(
        mapped.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );

      final CssCompletionItem live = _item(service, 'a {\n  col\n}\n', <int>[
        2,
        6,
      ], 'color');
      expect(cssToCompletionItem(live).deprecated, isFalse);
    });
  });

  group('LSP CompletionItem fields forwarded', () {
    test('snippet item forwards insertRange, edits, preselect, deprecated and '
        'commitCharacters', () {
      final CssCompletionItem item = CssCompletionItem(
        label: 'gap',
        kind: CssCompletionItemKind.property,
        textEdit: CssTextEdit(range: Range(2, 3, 2, 6), newText: r'gap: $1;'),
        insertTextFormat: CssInsertTextFormat.snippet,
        sortText: 'd_ff',
        detail: 'gap detail',
        documentation: const CssCompletionDocumentation.markdown(
          'gap **docs**',
        ),
        command: const CssCompletionCommand(
          title: 'Suggest',
          command: 'editor.action.triggerSuggest',
          arguments: <Object?>['--trigger'],
        ),
        tags: const <CssCompletionItemTag>[CssCompletionItemTag.deprecated],
        filterText: 'gap-filter',
        // LSP InsertReplaceEdit: `textEdit.range` is the replace range and
        // `insertRange` is the insert range.
        insertRange: Range(2, 3, 2, 5),
        preselect: true,
        commitCharacters: const <String>[';', ' '],
        additionalTextEdits: <CssTextEdit>[
          CssTextEdit(range: Range(1, 1, 1, 5), newText: '--x: 1;\n'),
          CssTextEdit(range: Range(3, 1, 3, 2), newText: '/* note */'),
        ],
        data: const <String, Object?>{'origin': 'css'},
        insertTextMode: CssInsertTextMode.adjustIndentation,
      );

      final CompletionItem mapped = cssToCompletionItem(item);
      expect(mapped.label, 'gap');
      expect(mapped.insertText, r'gap: $1;');
      expect(
        mapped.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      // replace range comes from textEdit.range; insert end is separate.
      expect(mapped.range, Range(2, 3, 2, 6));
      expect(mapped.insertRange, Range(2, 3, 2, 5));
      expect(mapped.detail, 'gap detail');
      expect(mapped.documentation, 'gap **docs**');
      expect(mapped.sortText, 'd_ff');
      expect(mapped.filterText, 'gap-filter');
      expect(mapped.deprecated, isTrue);
      expect(mapped.preselect, isTrue);
      expect(mapped.commitCharacters, <String>[';', ' ']);
      expect(mapped.additionalTextEdits, hasLength(2));
      expect(mapped.additionalTextEdits[0].range, Range(1, 1, 1, 5));
      expect(mapped.additionalTextEdits[0].newText, '--x: 1;\n');
      expect(mapped.additionalTextEdits[1].range, Range(3, 1, 3, 2));
      expect(mapped.additionalTextEdits[1].newText, '/* note */');
      // LSP `command`/`data`/`insertTextMode` reach the typed CompletionItem
      // fields.
      expect(mapped.command, isNotNull);
      expect(mapped.command!.id, 'editor.action.triggerSuggest');
      expect(mapped.command!.title, 'Suggest');
      expect(mapped.command!.arguments, <Object?>['--trigger']);
      expect(mapped.data, const <String, Object?>{'origin': 'css'});
      expect(
        mapped.insertTextMode,
        CompletionItemInsertTextMode.adjustIndentation,
      );
    });

    test('plain item keeps its literal text and gets no snippet rule', () {
      final CssCompletionItem item = CssCompletionItem(
        label: 'content',
        kind: CssCompletionItemKind.value,
        textEdit: CssTextEdit(
          range: Range(1, 1, 1, 8),
          newText: r'"$1" {value}',
        ),
        insertTextFormat: CssInsertTextFormat.plainText,
        tags: const <CssCompletionItemTag>[],
      );
      final CompletionItem mapped = cssToCompletionItem(item);
      // A plain item is never interpreted as snippet syntax; escaping/keeping
      // the literal text is the suggest accept path's job.
      expect(mapped.insertText, r'"$1" {value}');
      expect(mapped.insertTextRules, CompletionItemInsertTextRule.none);
      expect(mapped.insertAsSnippet, isFalse);
      expect(mapped.deprecated, isFalse);
      expect(mapped.additionalTextEdits, isEmpty);
      expect(mapped.insertRange, isNull);
      expect(mapped.command, isNull);
      expect(mapped.data, isNull);
      expect(mapped.insertTextMode, isNull);
    });
  });

  group('CssCompletionProvider', () {
    test(
      'provider output keeps the raw template and InsertAsSnippet',
      () async {
        final Document model = Document.create('a {\n  col\n}\n');
        final CompletionList? list = await CssCompletionProvider(service)
            .provideCompletionItems(
              model,
              const Position(2, 6),
              CancellationTokenSource().token,
            );
        final CompletionItem item = list!.items.firstWhere(
          (CompletionItem item) => item.label == 'additive-symbols',
        );
        expect(item.insertText, r'additive-symbols: $0;');
        expect(
          item.insertTextRules,
          CompletionItemInsertTextRule.insertAsSnippet,
        );
      },
    );
  });
}
