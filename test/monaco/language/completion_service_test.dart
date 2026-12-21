import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _Provider implements CompletionProvider {
  _Provider(this.labels, {this.incomplete = false});
  final List<String> labels;
  final bool incomplete;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async =>
      CompletionList(
        items: <CompletionItem>[
          for (final String label in labels) CompletionItem(label: label),
        ],
        isIncomplete: incomplete,
      );
}

class _FailingProvider implements CompletionProvider {
  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async =>
      throw StateError('boom');
}

class _ListProvider implements CompletionProvider {
  _ListProvider(this.items);
  final List<CompletionItem> items;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(items: items);
}

void main() {
  test('completion service merges providers in priority order', () async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(<String>['low']),
      priority: 1,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(<String>['high'], incomplete: true),
      priority: 5,
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'ab', languageId: 'dart');
    final CompletionList? list = await service.provideCompletions(
      controller: controller,
      position: const Position(1, 2),
    );
    expect(list!.items.map((CompletionItem i) => i.label),
        <String>['high', 'low']);
    expect(list.isIncomplete, isTrue);
    controller.dispose();
  });

  test('failing completion provider is skipped', () async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FailingProvider(),
      priority: 10,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(<String>['ok']),
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'ab', languageId: 'dart');
    final CompletionList? list = await service.provideCompletions(
      controller: controller,
      position: const Position(1, 1),
    );
    expect(list!.items.single.label, 'ok');
    controller.dispose();
  });

  test('no matching provider returns null', () async {
    final CompletionService service = CompletionService();
    final MonacoEditorController controller =
        MonacoEditorController(text: 'ab', languageId: 'dart');
    expect(
      await service.provideCompletions(
        controller: controller,
        position: const Position(1, 1),
      ),
      isNull,
    );
    controller.dispose();
  });

  // `defaultComparator` (`contrib/suggest/browser/suggest.ts:339-358`) breaks
  // sortText+label ties by the numeric `CompletionItemKind` value
  // (`common/languages.ts:350-383`): Method=0 … Text=18 … User=25, Issue=26,
  // Tool=27, Snippet=28 "highest value (used for compare!)". The Dart enum's
  // declaration order differs from that, so the port maps kinds with
  // `completionItemKindOrder` instead of comparing `kind.index`.
  test(
    'defaultComparator breaks ties by upstream kind numeric order',
    () async {
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _ListProvider(<CompletionItem>[
          // Same label -> same `sortText ?? label`, so the kind tie-break decides.
          const CompletionItem(label: 'same', kind: CompletionItemKind.snippet),
          const CompletionItem(label: 'same', kind: CompletionItemKind.tool),
          const CompletionItem(label: 'same', kind: CompletionItemKind.text),
          const CompletionItem(label: 'same', kind: CompletionItemKind.method),
          const CompletionItem(label: 'same', kind: CompletionItemKind.issue),
          const CompletionItem(label: 'same', kind: CompletionItemKind.user),
        ]),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 's',
        languageId: 'dart',
      );
      final CompletionList? list = await service.provideCompletions(
        controller: controller,
        position: const Position(1, 1),
      );
      expect(
        list!.items.map((CompletionItem item) => item.kind),
        <CompletionItemKind>[
          CompletionItemKind.method, // 0
          CompletionItemKind.text, // 18
          CompletionItemKind.user, // 25
          CompletionItemKind.issue, // 26
          CompletionItemKind.tool, // 27
          CompletionItemKind.snippet, // 28
        ],
      );
      controller.dispose();
    },
  );

  // `provideSuggestionItems` (`suggest.ts`) only filters/sorts items and
  // keeps their payload intact; the port's merge must not drop the
  // `insertTextRules` / `additionalTextEdits` fields added in wave119.
  test('completion service preserves item rules and additional edits', () async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _ListProvider(<CompletionItem>[
        CompletionItem(
          label: 'alpha',
          insertText: r'alpha(${1:x})',
          kind: CompletionItemKind.function,
          insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
          additionalTextEdits: <MonacoTextEdit>[
            MonacoTextEdit(
              range: Range(2, 1, 2, 1),
              newText: '// add\n',
            ),
          ],
        ),
      ]),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a',
      languageId: 'dart',
    );
    final CompletionList? list = await service.provideCompletions(
      controller: controller,
      position: const Position(1, 2),
    );
    final CompletionItem item = list!.items.single;
    expect(item.insertTextRules, CompletionItemInsertTextRule.insertAsSnippet);
    expect(item.insertAsSnippet, isTrue);
    expect(item.keepWhitespace, isFalse);
    expect(item.additionalTextEdits, hasLength(1));
    expect(item.additionalTextEdits.single.newText, '// add\n');
    controller.dispose();
  });
}
