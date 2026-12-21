// Upstream-derived completion-field mapping tests for the HTML provider
// binding.
//
// Source mapping: Monaco's `CompletionAdapter.provideCompletionItems`
// (`src/languages/features/common/lspLanguageFeatures.ts:194-226`, Monaco
// 0.57):
//   * `entry.textEdit.newText` -> `insertText`; an `InsertReplaceEdit`
//     (`{insert, replace, newText}`) sets `range` to the replace range and
//     `insertRange` to the insert range;
//   * `insertTextFormat === Snippet` -> `insertTextRules =
//     CompletionItemInsertTextRule.InsertAsSnippet` (raw template, expanded by
//     the snippet session on accept — never pre-expanded by the adapter);
//   * `additionalTextEdits` -> `MonacoTextEdit` in document coordinates;
//   * `filterText`/`detail`/`documentation`/`preselect`/`commitCharacters` and
//     `tags` (`deprecated`) forwarded (LSP `CompletionItem` fields that the
//     languageservice type carries even where vscode-html-languageservice
//     5.2.0 does not emit them today).
//
// Real items come from the ported vscode-html-languageservice@5.2.0 completion
// (`reference/upstream_html_reference.json`: `auto_close_tag`,
// `tag_open_with_space`, `tag_open_empty`).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

HtmlCompletionItem _item(
  HtmlLanguageService service,
  String text,
  List<int> position,
  String label,
) {
  final HtmlCompletionList list = service.completion(
    text,
    Position(position[0], position[1]),
  );
  return list.items.firstWhere(
    (HtmlCompletionItem item) => item.label == label,
  );
}

void main() {
  final HtmlLanguageService service = HtmlLanguageService();

  group('real HTML service items (vscode-html-languageservice 5.2.0)', () {
    test('auto-close snippet keeps raw template and sets InsertAsSnippet', () {
      final HtmlCompletionItem item = _item(service, '<div>', <int>[
        1,
        6,
      ], '</div>');
      expect(item.insertTextFormat, HtmlInsertTextFormat.snippet);
      expect(item.textEdit.newText, r'$0</div>');
      expect(item.filterText, '</div>');

      final CompletionItem mapped = htmlToCompletionItem(item);
      expect(mapped.label, '</div>');
      expect(mapped.insertText, r'$0</div>');
      expect(
        mapped.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(mapped.insertAsSnippet, isTrue);
      expect(mapped.range, Range(1, 6, 1, 6));
      expect(mapped.insertRange, isNull);
      expect(mapped.filterText, '</div>');
      expect(mapped.kind, CompletionItemKind.property);
      expect(mapped.additionalTextEdits, isEmpty);
      expect(mapped.commitCharacters, isEmpty);
      expect(mapped.preselect, isFalse);
      expect(mapped.deprecated, isFalse);
    });

    test('attribute-name snippet keeps raw template (class)', () {
      final HtmlCompletionItem item = _item(service, '<div ', <int>[
        1,
        6,
      ], 'class');
      expect(item.insertTextFormat, HtmlInsertTextFormat.snippet);
      expect(item.textEdit.newText, r'class="$1"');

      final CompletionItem mapped = htmlToCompletionItem(item);
      expect(mapped.insertText, r'class="$1"');
      expect(
        mapped.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(mapped.insertAsSnippet, isTrue);
      expect(mapped.range, Range(1, 6, 1, 6));
      expect(mapped.kind, CompletionItemKind.value);
      expect(mapped.documentation, contains('class'));
      expect(mapped.detail, isNull);
      expect(mapped.filterText, isNull);
    });

    test('format-2 item without placeholders still gets InsertAsSnippet', () {
      // Upstream emits `hidden` with `insertTextFormat: Snippet` even though
      // its `newText` has no placeholders; only the format flag decides.
      final HtmlCompletionItem item = _item(service, '<div ', <int>[
        1,
        6,
      ], 'hidden');
      expect(item.insertTextFormat, HtmlInsertTextFormat.snippet);
      expect(item.textEdit.newText, 'hidden');
      final CompletionItem mapped = htmlToCompletionItem(item);
      expect(mapped.insertText, 'hidden');
      expect(
        mapped.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
    });

    test('plain tag item stays plain and has no snippet rule', () {
      final HtmlCompletionItem item = _item(service, '<', <int>[1, 2], 'div');
      expect(item.insertTextFormat, HtmlInsertTextFormat.plainText);
      final CompletionItem mapped = htmlToCompletionItem(item);
      expect(mapped.insertText, 'div');
      expect(mapped.insertTextRules, CompletionItemInsertTextRule.none);
      expect(mapped.insertAsSnippet, isFalse);
      expect(mapped.kind, CompletionItemKind.property);
      expect(mapped.documentation, contains('The div element'));
    });
  });

  group('LSP CompletionItem fields forwarded', () {
    test('snippet item forwards insertRange, edits, preselect, deprecated and '
        'commitCharacters', () {
      final HtmlCompletionItem item = HtmlCompletionItem(
        label: 'class',
        kind: HtmlCompletionItemKind.value,
        textEdit: HtmlCompletionTextEdit(
          range: Range(1, 6, 1, 11),
          newText: r'class="$1"',
        ),
        filterText: 'class',
        sortText: 'd_00',
        documentation: const HtmlCompletionDocumentation.markup(
          kind: 'markdown',
          value: 'class **docs**',
        ),
        insertTextFormat: HtmlInsertTextFormat.snippet,
        command: const HtmlCompletionCommand(
          title: 'Suggest',
          command: 'editor.action.triggerSuggest',
          arguments: <Object?>['--trigger'],
        ),
        detail: 'class detail',
        tags: const <HtmlCompletionItemTag>[HtmlCompletionItemTag.deprecated],
        // LSP InsertReplaceEdit: `textEdit.range` is the replace range and
        // `insertRange` is the insert range.
        insertRange: Range(1, 6, 1, 8),
        preselect: true,
        commitCharacters: const <String>['"', "'"],
        additionalTextEdits: <HtmlCompletionTextEdit>[
          HtmlCompletionTextEdit(
            range: Range(1, 1, 1, 5),
            newText: '<!-- x -->',
          ),
        ],
        data: const <String, Object?>{'origin': 'html'},
        insertTextMode: HtmlInsertTextMode.adjustIndentation,
      );

      final CompletionItem mapped = htmlToCompletionItem(item);
      expect(mapped.label, 'class');
      expect(mapped.insertText, r'class="$1"');
      expect(
        mapped.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      // replace range comes from textEdit.range; insert end is separate.
      expect(mapped.range, Range(1, 6, 1, 11));
      expect(mapped.insertRange, Range(1, 6, 1, 8));
      expect(mapped.detail, 'class detail');
      expect(mapped.documentation, 'class **docs**');
      expect(mapped.sortText, 'd_00');
      expect(mapped.filterText, 'class');
      expect(mapped.deprecated, isTrue);
      expect(mapped.preselect, isTrue);
      expect(mapped.commitCharacters, <String>['"', "'"]);
      expect(mapped.additionalTextEdits, hasLength(1));
      expect(mapped.additionalTextEdits.single.range, Range(1, 1, 1, 5));
      expect(mapped.additionalTextEdits.single.newText, '<!-- x -->');
      // LSP `command`/`data`/`insertTextMode` reach the typed CompletionItem
      // fields.
      expect(mapped.command, isNotNull);
      expect(mapped.command!.id, 'editor.action.triggerSuggest');
      expect(mapped.command!.title, 'Suggest');
      expect(mapped.command!.arguments, <Object?>['--trigger']);
      expect(mapped.data, const <String, Object?>{'origin': 'html'});
      expect(
        mapped.insertTextMode,
        CompletionItemInsertTextMode.adjustIndentation,
      );
    });

    test('plain item keeps its literal text and gets no snippet rule', () {
      final HtmlCompletionItem item = HtmlCompletionItem(
        label: 'data-x',
        kind: HtmlCompletionItemKind.value,
        textEdit: HtmlCompletionTextEdit(
          range: Range(1, 6, 1, 10),
          newText: r'data-x="$1"',
        ),
        insertTextFormat: HtmlInsertTextFormat.plainText,
        tags: const <HtmlCompletionItemTag>[],
      );
      final CompletionItem mapped = htmlToCompletionItem(item);
      // A plain item is never interpreted as snippet syntax; escaping/keeping
      // the literal text is the suggest accept path's job.
      expect(mapped.insertText, r'data-x="$1"');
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

  group('HtmlCompletionProvider', () {
    test(
      'provider output keeps the raw template and InsertAsSnippet',
      () async {
        final Document model = Document.create('<div>');
        final CompletionList? list = await HtmlCompletionProvider(service)
            .provideCompletionItems(
              model,
              const Position(1, 6),
              CancellationTokenSource().token,
            );
        final CompletionItem item = list!.items.single;
        expect(item.label, '</div>');
        expect(item.insertText, r'$0</div>');
        expect(
          item.insertTextRules,
          CompletionItemInsertTextRule.insertAsSnippet,
        );
      },
    );
  });
}
