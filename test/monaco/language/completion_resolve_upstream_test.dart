// Upstream-derived tests for the optional
// `CompletionProvider.resolveCompletionItem` capability (MON-F-56, wave 120).
//
// Reference: VS Code `bfbf12b35b9` (1.148.0).
//  * `editor/common/languages.ts:705-735`: `resolveCompletionItem?(item,
//    token)` is an optional function on `CompletionItemProvider`; providers
//    "can either fill in all properties or declare the
//    `resolveCompletionItem`-function";
//  * `contrib/suggest/browser/suggest.ts:123-161`: the suggest item caches the
//    provider's resolve promise (`_resolveCache`) and calls it with the
//    completion it created; the resolved value is
//    `Object.assign(this.completion, value)`;
//  * `suggestController.ts:212`: a focusable item can resolve when
//    `Boolean(item.provider.resolveCompletionItem)` (or it already carries
//    documentation / a differing detail).
//
// The port models the optional function as the
// `CompletionItemResolveProvider` capability interface, remembers which
// provider produced each item in a weak identity map, and exposes
// `CompletionService.resolveCompletionItem` + `mergeResolvedCompletionItem`.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart'
    show MonacoCommand;
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _PlainProvider implements CompletionProvider {
  _PlainProvider(this.items);
  final List<CompletionItem> items;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(items: items);
}

/// A provider that also declares the resolve capability.
class _ResolvingProvider
    implements CompletionProvider, CompletionItemResolveProvider {
  _ResolvingProvider(this.items, {required this.onResolve});

  final List<CompletionItem> items;
  final Future<CompletionItem?> Function(
    Document model,
    CompletionItem item,
    CancellationToken token,
  )
  onResolve;

  int resolveCalls = 0;
  final List<CompletionItem> receivedItems = <CompletionItem>[];

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    return CompletionList(items: items);
  }

  @override
  Future<CompletionItem?> resolveCompletionItem(
    Document model,
    CompletionItem item,
    CancellationToken token,
  ) {
    resolveCalls++;
    receivedItems.add(item);
    return onResolve(model, item, token);
  }
}

CompletionService _serviceWith(CompletionProvider provider) {
  final CompletionService service = CompletionService();
  service.registry.register(
    selector: LanguageSelector.language('dart'),
    provider: provider,
  );
  return service;
}

Future<
  ({
    CompletionService service,
    CompletionList list,
    MonacoEditorController controller,
  })
>
_complete(CompletionProvider provider) async {
  final CompletionService service = _serviceWith(provider);
  final MonacoEditorController controller = MonacoEditorController(
    text: 'alpha',
    languageId: 'dart',
  );
  final CompletionList? list = await service.provideCompletions(
    controller: controller,
    position: Position(1, 6),
  );
  return (service: service, list: list!, controller: controller);
}

void main() {
  group('capability detection', () {
    test('a plain provider cannot resolve and is never asked to', () async {
      final _PlainProvider provider = _PlainProvider(<CompletionItem>[
        CompletionItem(label: 'alpha'),
      ]);
      final ({
        CompletionService service,
        CompletionList list,
        MonacoEditorController controller,
      })
      result = await _complete(provider);
      addTearDown(result.controller.dispose);

      final CompletionItem item = result.list.items.single;
      expect(result.service.canResolveCompletionItem(item), isFalse);
      expect(
        await result.service.resolveCompletionItem(
          model: result.controller.model,
          item: item,
        ),
        isNull,
      );
    });

    test('a CompletionItemResolveProvider item reports canResolve', () async {
      final _ResolvingProvider provider = _ResolvingProvider(
        <CompletionItem>[CompletionItem(label: 'alpha')],
        onResolve: (
          Document model,
          CompletionItem item,
          CancellationToken token,
        ) async => item,
      );
      final ({
        CompletionService service,
        CompletionList list,
        MonacoEditorController controller,
      })
      result = await _complete(provider);
      addTearDown(result.controller.dispose);
      expect(
        result.service.canResolveCompletionItem(result.list.items.single),
        isTrue,
      );
    });

    test(
      'word-based suggestions are not provider items and cannot resolve',
      () async {
        final _PlainProvider provider = _PlainProvider(<CompletionItem>[
          CompletionItem(label: 'a'),
        ]);
        final CompletionService service = _serviceWith(provider);
        final MonacoEditorController controller = MonacoEditorController(
          text: 'alpha beta',
          languageId: 'dart',
        );
        addTearDown(controller.dispose);
        final CompletionList? words = await service.provideCompletions(
          controller: controller,
          position: Position(1, 6),
          includeWordBasedSuggestions: true,
        );
        CompletionItem? beta;
        for (final CompletionItem item in words!.items) {
          if (item.label == 'beta') beta = item;
        }
        expect(beta, isNotNull);
        expect(service.canResolveCompletionItem(beta!), isFalse);
      },
    );
  });

  group('resolve + merge', () {
    test(
      'resolve calls the producing provider and overlays the resolved fields',
      () async {
        final MonacoTextEdit edit = MonacoTextEdit(
          range: Range(3, 1, 3, 1),
          newText: '// resolved',
        );
        final CompletionItem original = CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          detail: 'alpha',
          kind: CompletionItemKind.function,
          sortText: 's',
          range: Range(1, 1, 1, 6),
        );
        final _ResolvingProvider provider = _ResolvingProvider(
          <CompletionItem>[original],
          onResolve:
              (
                Document model,
                CompletionItem item,
                CancellationToken token,
              ) async => CompletionItem(
                label: 'ignored label',
                insertText: 'RESOLVED',
                detail: 'resolved detail',
                documentation: 'resolved docs',
                additionalTextEdits: <MonacoTextEdit>[edit],
              ),
        );
        final ({
          CompletionService service,
          CompletionList list,
          MonacoEditorController controller,
        })
        result = await _complete(provider);
        addTearDown(result.controller.dispose);

        final CompletionItem? resolved = await result.service
            .resolveCompletionItem(
              model: result.controller.model,
              item: result.list.items.single,
            );
        expect(provider.resolveCalls, 1);
        expect(identical(provider.receivedItems.single, original), isTrue);
        expect(resolved, isNotNull);
        // Upstream caches `textLabel` at item creation and `Object.assign`
        // does not update it, so the resolved label never replaces the
        // original.
        expect(resolved!.label, 'alpha');
        expect(resolved.insertText, 'RESOLVED');
        expect(resolved.detail, 'resolved detail');
        expect(resolved.documentation, 'resolved docs');
        expect(resolved.additionalTextEdits.single.newText, '// resolved');
        // The resolved patch omitted `kind`/`sortText`/`range`; the port's
        // merge keeps the original values for fields the patch did not set.
        expect(resolved.kind, CompletionItemKind.function);
        expect(resolved.sortText, 's');
        expect(resolved.range, Range(1, 1, 1, 6));
        // The merged replacement is still linked to the provider.
        expect(result.service.canResolveCompletionItem(resolved), isTrue);
      },
    );

    test('merge keeps original fields the resolved patch does not set', () {
      final CompletionItem original = CompletionItem(
        label: 'a',
        insertText: 'A',
        detail: 'orig detail',
        documentation: 'orig docs',
        kind: CompletionItemKind.method,
        sortText: 'orig sort',
        filterText: 'orig filter',
        commitCharacters: <String>['.'],
        range: Range(1, 1, 1, 3),
        insertRange: Range(1, 1, 1, 2),
        deprecated: true,
        preselect: true,
        insertTextRules: CompletionItemInsertTextRule.keepWhitespace,
        additionalTextEdits: <MonacoTextEdit>[
          MonacoTextEdit(range: Range(2, 1, 2, 1), newText: '// orig'),
        ],
        command: const MonacoCommand(
          id: 'orig.cmd',
          title: 'Original command',
          arguments: <Object?>[1, 'orig'],
        ),
        data: const <String, Object?>{'origin': 'original'},
        insertTextMode: CompletionItemInsertTextMode.asIs,
      );
      // A patch that sets nothing (all defaults) keeps the original item.
      final CompletionItem untouched = mergeResolvedCompletionItem(
        original,
        CompletionItem(label: 'x'),
      );
      expect(untouched.label, 'a');
      expect(untouched.insertText, 'A');
      expect(untouched.detail, 'orig detail');
      expect(untouched.documentation, 'orig docs');
      expect(untouched.kind, CompletionItemKind.method);
      expect(untouched.sortText, 'orig sort');
      expect(untouched.filterText, 'orig filter');
      expect(untouched.commitCharacters, <String>['.']);
      expect(untouched.range, Range(1, 1, 1, 3));
      expect(untouched.insertRange, Range(1, 1, 1, 2));
      expect(untouched.deprecated, isTrue);
      expect(untouched.preselect, isTrue);
      expect(
        untouched.insertTextRules,
        CompletionItemInsertTextRule.keepWhitespace,
      );
      expect(untouched.additionalTextEdits.single.newText, '// orig');
      expect(untouched.command?.id, 'orig.cmd');
      expect(untouched.command?.title, 'Original command');
      expect(untouched.command?.arguments, <Object?>[1, 'orig']);
      expect(untouched.data, const <String, Object?>{'origin': 'original'});
      expect(untouched.insertTextMode, CompletionItemInsertTextMode.asIs);

      // Explicit non-default values replace their original counterparts.
      final CompletionItem replaces = mergeResolvedCompletionItem(
        original,
        CompletionItem(
          label: 'x',
          insertText: 'B',
          detail: 'new detail',
          documentation: 'new docs',
          kind: CompletionItemKind.property,
          sortText: 'new sort',
          filterText: 'new filter',
          commitCharacters: <String>[':', ','],
          range: Range(4, 1, 4, 2),
          insertRange: Range(4, 1, 4, 1),
          preselect: false,
          deprecated: false,
          insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
          additionalTextEdits: <MonacoTextEdit>[
            MonacoTextEdit(range: Range(5, 1, 5, 1), newText: '// new'),
          ],
          command: const MonacoCommand(
            id: 'new.cmd',
            title: 'New command',
            arguments: <Object?>['new'],
          ),
          data: const <String, Object?>{'origin': 'resolved'},
          insertTextMode: CompletionItemInsertTextMode.adjustIndentation,
        ),
      );
      expect(replaces.insertText, 'B');
      expect(replaces.detail, 'new detail');
      expect(replaces.documentation, 'new docs');
      expect(replaces.kind, CompletionItemKind.property);
      expect(replaces.sortText, 'new sort');
      expect(replaces.filterText, 'new filter');
      expect(replaces.commitCharacters, <String>[':', ',']);
      expect(replaces.range, Range(4, 1, 4, 2));
      expect(replaces.insertRange, Range(4, 1, 4, 1));
      // Flags are OR-ed: a resolved patch cannot clear deprecated/preselect.
      expect(replaces.deprecated, isTrue);
      expect(replaces.preselect, isTrue);
      expect(
        replaces.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(replaces.additionalTextEdits.single.newText, '// new');
      expect(replaces.command?.id, 'new.cmd');
      expect(replaces.command?.title, 'New command');
      expect(replaces.command?.arguments, <Object?>['new']);
      expect(replaces.data, const <String, Object?>{'origin': 'resolved'});
      expect(
        replaces.insertTextMode,
        CompletionItemInsertTextMode.adjustIndentation,
      );
    });

    test('each item resolves through the provider that produced it', () async {
      final _ResolvingProvider resolverA = _ResolvingProvider(
        <CompletionItem>[CompletionItem(label: 'a')],
        onResolve: (
          Document model,
          CompletionItem item,
          CancellationToken token,
        ) async => CompletionItem(label: 'a', detail: 'from A'),
      );
      final _PlainProvider plain = _PlainProvider(<CompletionItem>[
        CompletionItem(label: 'b'),
      ]);
      final _ResolvingProvider resolverC = _ResolvingProvider(
        <CompletionItem>[CompletionItem(label: 'c')],
        onResolve: (
          Document model,
          CompletionItem item,
          CancellationToken token,
        ) async => CompletionItem(label: 'c', detail: 'from C'),
      );
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: LanguageSelector.language('dart'),
        provider: resolverA,
        priority: 1,
      );
      service.registry.register(
        selector: LanguageSelector.language('dart'),
        provider: plain,
        priority: 2,
      );
      service.registry.register(
        selector: LanguageSelector.language('dart'),
        provider: resolverC,
        priority: 3,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final CompletionList? list = await service.provideCompletions(
        controller: controller,
        position: Position(1, 2),
      );
      final Map<String, CompletionItem> byLabel = <String, CompletionItem>{
        for (final CompletionItem item in list!.items) item.label: item,
      };

      expect(service.canResolveCompletionItem(byLabel['a']!), isTrue);
      expect(service.canResolveCompletionItem(byLabel['b']!), isFalse);
      expect(service.canResolveCompletionItem(byLabel['c']!), isTrue);

      expect(
        (await service.resolveCompletionItem(
          model: controller.model,
          item: byLabel['a']!,
        ))!.detail,
        'from A',
      );
      expect(
        await service.resolveCompletionItem(
          model: controller.model,
          item: byLabel['b']!,
        ),
        isNull,
      );
      expect(
        (await service.resolveCompletionItem(
          model: controller.model,
          item: byLabel['c']!,
        ))!.detail,
        'from C',
      );
      expect(resolverA.resolveCalls, 1);
      expect(resolverC.resolveCalls, 1);
    });
  });

  group('cancellation and errors', () {
    test('an already-cancelled token never calls the resolver', () async {
      final _ResolvingProvider provider = _ResolvingProvider(
        <CompletionItem>[CompletionItem(label: 'alpha')],
        onResolve: (
          Document model,
          CompletionItem item,
          CancellationToken token,
        ) async => item,
      );
      final ({
        CompletionService service,
        CompletionList list,
        MonacoEditorController controller,
      })
      result = await _complete(provider);
      addTearDown(result.controller.dispose);
      final CancellationTokenSource cts = CancellationTokenSource()..cancel();
      expect(
        await result.service.resolveCompletionItem(
          model: result.controller.model,
          item: result.list.items.single,
          token: cts.token,
        ),
        isNull,
      );
      expect(provider.resolveCalls, 0);
    });

    test('a token cancelled while resolving discards the result', () async {
      final Completer<CompletionItem?> completer = Completer<CompletionItem?>();
      final _ResolvingProvider provider = _ResolvingProvider(
        <CompletionItem>[CompletionItem(label: 'alpha')],
        onResolve: (
          Document model,
          CompletionItem item,
          CancellationToken token,
        ) => completer.future,
      );
      final ({
        CompletionService service,
        CompletionList list,
        MonacoEditorController controller,
      })
      result = await _complete(provider);
      addTearDown(result.controller.dispose);
      final CancellationTokenSource cts = CancellationTokenSource();
      final Future<CompletionItem?> pending = result.service
          .resolveCompletionItem(
            model: result.controller.model,
            item: result.list.items.single,
            token: cts.token,
          );
      await Future<void>.delayed(Duration.zero);
      expect(provider.resolveCalls, 1);
      cts.cancel();
      completer.complete(CompletionItem(label: 'alpha', detail: 'late'));
      expect(await pending, isNull);
    });

    test('provider errors propagate to the caller', () async {
      final _ResolvingProvider provider = _ResolvingProvider(
        <CompletionItem>[CompletionItem(label: 'alpha')],
        onResolve: (
          Document model,
          CompletionItem item,
          CancellationToken token,
        ) async => throw StateError('resolve failed'),
      );
      final ({
        CompletionService service,
        CompletionList list,
        MonacoEditorController controller,
      })
      result = await _complete(provider);
      addTearDown(result.controller.dispose);
      await expectLater(
        result.service.resolveCompletionItem(
          model: result.controller.model,
          item: result.list.items.single,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('a null result leaves the item unchanged', () async {
      final _ResolvingProvider provider = _ResolvingProvider(
        <CompletionItem>[CompletionItem(label: 'alpha', detail: 'orig')],
        onResolve: (
          Document model,
          CompletionItem item,
          CancellationToken token,
        ) async => null,
      );
      final ({
        CompletionService service,
        CompletionList list,
        MonacoEditorController controller,
      })
      result = await _complete(provider);
      addTearDown(result.controller.dispose);
      expect(
        await result.service.resolveCompletionItem(
          model: result.controller.model,
          item: result.list.items.single,
        ),
        isNull,
      );
      expect(result.list.items.single.detail, 'orig');
    });
  });
}
