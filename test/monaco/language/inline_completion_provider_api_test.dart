// Upstream-derived tests for the inline completion provider surface
// (VS Code `bfbf12b35b9`, 1.148.0,
// `src/vs/editor/common/languages.ts:836-964`,
// `src/vs/editor/contrib/inlineCompletions/browser/model/inlineCompletionsModel.ts`):
//
//   * `InlineCompletion.warning?: InlineCompletionWarning` (`:896`) with
//     `InlineCompletionWarning { message: IMarkdownString | string; icon?:
//     IconPath }` (`:908-911`); `InlineCompletionItem.warning` reads the
//     selected item's warning (`inlineSuggestionItem.ts:117`) and
//     `InlineCompletionsModel.warning` exposes it (`:754-756`).
//   * `InlineCompletions.commands?: InlineCompletionCommand[]` (`:953-958`)
//     where `InlineCompletionCommand = { command: Command; icon?: ThemeIcon }`
//     (`:962`). The plural commands live on the list; `activeCommands` is
//     `selectedInlineCompletion.source.inlineSuggestions.commands ?? []`
//     (`inlineCompletionsModel.ts:575-577`).
//   * The port's `InlineCompletionService` previously returned only
//     `List<MonacoInlineCompletion>`, dropping the list wrapper; wave152 adds
//     `provideCompletionsList` so list-level `commands` reach the host.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

class _ListProvider implements InlineCompletionProvider {
  _ListProvider(this.answer);
  final InlineCompletionList? answer;

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async => answer;
}

class _FailingProvider implements InlineCompletionProvider {
  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async => throw StateError('provider failed');
}

class _ContextRecordingProvider
    implements InlineCompletionProvider, InlineCompletionContextProvider {
  InlineCompletionTriggerKind? seenTriggerKind;

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async =>
      throw StateError('contextual provider must use the context method');

  @override
  Future<InlineCompletionList?> provideInlineCompletionsWithContext(
    Document model,
    Position position,
    InlineCompletionContext context,
    CancellationToken token,
  ) async {
    seenTriggerKind = context.triggerKind;
    return InlineCompletionList(
      items: const <MonacoInlineCompletion>[
        MonacoInlineCompletion(insertText: 'context'),
      ],
    );
  }
}

void main() {
  group('MonacoInlineCompletion / InlineCompletionList provider fields', () {
    test(
      'items carry the optional upstream warning and lists carry commands',
      () {
        const MonacoInlineCompletion plain = MonacoInlineCompletion(
          insertText: 'foo',
        );
        expect(plain.warning, isNull);
        expect(plain.suppressSuggestions, isFalse);

        const InlineCompletionWarning warning = InlineCompletionWarning(
          message: 'No inline completions available.',
          icon: 'warning',
        );
        const InlineCompletionMarkdownString markdown =
            InlineCompletionMarkdownString('**No** suggestion');
        const MonacoInlineCompletion warned = MonacoInlineCompletion(
          insertText: 'foo',
          warning: warning,
        );
        expect(warned.warning, warning);
        expect(
          warning,
          const InlineCompletionWarning(
            message: 'No inline completions available.',
            icon: 'warning',
          ),
        );
        expect(
          const InlineCompletionWarning(message: markdown),
          const InlineCompletionWarning(
            message: InlineCompletionMarkdownString('**No** suggestion'),
          ),
        );

        const InlineCompletionCommand command = InlineCompletionCommand(
          id: 'inline.provider.explain',
          title: 'Explain This',
          tooltip: 'Ask the provider to explain',
          arguments: <Object?>[42, 'x'],
        );
        const InlineCompletionList list = InlineCompletionList(
          items: <MonacoInlineCompletion>[plain, warned],
          commands: <InlineCompletionCommand>[command],
        );
        expect(list.items, hasLength(2));
        expect(list.commands, <InlineCompletionCommand>[command]);
        expect(
          command,
          const InlineCompletionCommand(
            id: 'inline.provider.explain',
            title: 'Explain This',
            tooltip: 'Ask the provider to explain',
            arguments: <Object?>[42, 'x'],
          ),
        );
        // Default commands list is empty (`commands?: InlineCompletionCommand[]`).
        expect(
          const InlineCompletionList(items: <MonacoInlineCompletion>[])
              .commands,
          isEmpty,
        );
      },
    );
  });

  group('InlineCompletionService.provideCompletionsList', () {
    test('keeps the winning list wrapper, including list commands, and skips '
        'failing / empty providers', () async {
      final InlineCompletionService service = InlineCompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _FailingProvider(),
        priority: 30,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _ListProvider(
          const InlineCompletionList(
            items: <MonacoInlineCompletion>[],
            commands: <InlineCompletionCommand>[
              InlineCompletionCommand(id: 'empty.provider', title: 'Empty'),
            ],
          ),
        ),
        priority: 20,
      );
      const InlineCompletionCommand listCommand = InlineCompletionCommand(
        id: 'inline.provider.explain',
        title: 'Explain This',
        arguments: <Object?>[7],
      );
      const InlineCompletionList winning = InlineCompletionList(
        items: <MonacoInlineCompletion>[
          MonacoInlineCompletion(
            insertText: 'high',
            warning: InlineCompletionWarning(message: 'warn'),
          ),
        ],
        commands: <InlineCompletionCommand>[listCommand],
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _ListProvider(winning),
        priority: 10,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _ListProvider(
          const InlineCompletionList(
            items: <MonacoInlineCompletion>[
              MonacoInlineCompletion(insertText: 'low'),
            ],
          ),
        ),
        priority: 1,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'p',
        languageId: 'dart',
      );
      final InlineCompletionList? list = await service.provideCompletionsList(
        controller: controller,
        position: const Position(1, 2),
      );
      expect(list, same(winning));
      expect(list!.commands, <InlineCompletionCommand>[listCommand]);
      expect(list.items.single.insertText, 'high');
      expect(list.items.single.warning!.message, 'warn');

      // `provideCompletions` remains the items-only convenience and returns the
      // same selected provider's items.
      final List<MonacoInlineCompletion> items = await service
          .provideCompletions(
            controller: controller,
            position: const Position(1, 2),
          );
      expect(items, same(winning.items));
      controller.dispose();
    });

    test(
      'returns null when every provider fails or returns an empty list',
      () async {
        final InlineCompletionService service = InlineCompletionService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _FailingProvider(),
          priority: 10,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _ListProvider(
            const InlineCompletionList(items: <MonacoInlineCompletion>[]),
          ),
          priority: 5,
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'p',
          languageId: 'dart',
        );
        expect(
          await service.provideCompletionsList(
            controller: controller,
            position: const Position(1, 2),
          ),
          isNull,
        );
        expect(
          await service.provideCompletions(
            controller: controller,
            position: const Position(1, 2),
          ),
          isEmpty,
        );
        controller.dispose();
      },
    );

    test('passes the trigger context to context-aware providers', () async {
      final InlineCompletionService service = InlineCompletionService();
      final _ContextRecordingProvider provider = _ContextRecordingProvider();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'c',
        languageId: 'dart',
      );
      final InlineCompletionList? list = await service.provideCompletionsList(
        controller: controller,
        position: const Position(1, 2),
        context: const InlineCompletionContext(
          triggerKind: InlineCompletionTriggerKind.explicit,
        ),
      );
      expect(provider.seenTriggerKind, InlineCompletionTriggerKind.explicit);
      expect(list!.items.single.insertText, 'context');
      controller.dispose();
    });
  });
}
