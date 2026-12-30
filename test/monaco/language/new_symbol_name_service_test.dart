import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/new_symbol_name.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _NewSymbolNameProvider implements NewSymbolNameProvider {
  _NewSymbolNameProvider(this.names, {this.onCall, this.throwError = false});

  final List<NewSymbolName>? names;
  final void Function(CancellationToken token)? onCall;
  final bool throwError;
  int calls = 0;
  Range? lastRange;
  NewSymbolNameTriggerKind? lastTriggerKind;

  @override
  Future<List<NewSymbolName>?> provideNewSymbolNames(
    Document model,
    Range range,
    NewSymbolNameTriggerKind triggerKind,
    CancellationToken token,
  ) async {
    calls++;
    lastRange = range;
    lastTriggerKind = triggerKind;
    onCall?.call(token);
    if (throwError) throw StateError('new symbol name failed');
    return names;
  }
}

/// A provider that also implements the optional automatic-trigger capability.
class _AutoNewSymbolNameProvider extends _NewSymbolNameProvider
    implements AutomaticNewSymbolNameProvider {
  _AutoNewSymbolNameProvider(
    super.names, {
    required this.supportsAutomatic,
    this.supportsFailure = false,
  });

  final bool supportsAutomatic;
  final bool supportsFailure;
  int supportsCalls = 0;

  @override
  Future<bool> supportsAutomaticTriggerKind() async {
    supportsCalls++;
    if (supportsFailure) throw StateError('capability failed');
    return supportsAutomatic;
  }
}

MonacoEditorController _controller({String languageId = 'dart'}) =>
    MonacoEditorController(text: 'final foo = 1;', languageId: languageId);

void main() {
  group('NewSymbolNameService', () {
    test(
      'invoke merges providers, drops blank names and deduplicates by name',
      () async {
        final NewSymbolNameService service = NewSymbolNameService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _NewSymbolNameProvider(<NewSymbolName>[
            NewSymbolName(newSymbolName: 'alpha'),
            NewSymbolName(newSymbolName: '   '),
            NewSymbolName(newSymbolName: 'beta'),
          ]),
          priority: 5,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _NewSymbolNameProvider(<NewSymbolName>[
            NewSymbolName(
              newSymbolName: 'beta',
              tags: <NewSymbolNameTag>[NewSymbolNameTag.aiGenerated],
            ),
            NewSymbolName(
              newSymbolName: 'gamma',
              tags: <NewSymbolNameTag>[NewSymbolNameTag.aiGenerated],
            ),
          ]),
          priority: 1,
        );
        final MonacoEditorController controller = _controller();
        final List<NewSymbolName> names = await service.provideNewSymbolNames(
          controller: controller,
          range: Range(1, 7, 1, 10),
        );
        expect(names.map((NewSymbolName name) => name.newSymbolName), <String>[
          'alpha',
          'beta',
          'gamma',
        ]);
        // The first (higher-priority) occurrence wins, including its tags.
        expect(names[0].tags, isEmpty);
        expect(names[1].tags, isEmpty);
        expect(names[2].tags, <NewSymbolNameTag>[NewSymbolNameTag.aiGenerated]);
        controller.dispose();
      },
    );

    test('forwards range and trigger kind to providers', () async {
      final NewSymbolNameService service = NewSymbolNameService();
      final _NewSymbolNameProvider provider = _NewSymbolNameProvider(
        <NewSymbolName>[NewSymbolName(newSymbolName: 'renamed')],
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = _controller();
      await service.provideNewSymbolNames(
        controller: controller,
        range: Range(1, 7, 1, 10),
        triggerKind: NewSymbolNameTriggerKind.invoke,
      );
      expect(provider.lastRange, Range(1, 7, 1, 10));
      expect(provider.lastTriggerKind, NewSymbolNameTriggerKind.invoke);
      controller.dispose();
    });

    test('automatic trigger only queries providers that opt in', () async {
      final NewSymbolNameService service = NewSymbolNameService();
      final _AutoNewSymbolNameProvider optedIn = _AutoNewSymbolNameProvider(
        <NewSymbolName>[NewSymbolName(newSymbolName: 'autoA')],
        supportsAutomatic: true,
      );
      final _NewSymbolNameProvider plain = _NewSymbolNameProvider(
        <NewSymbolName>[NewSymbolName(newSymbolName: 'plainB')],
      );
      final _AutoNewSymbolNameProvider optedOut = _AutoNewSymbolNameProvider(
        <NewSymbolName>[NewSymbolName(newSymbolName: 'autoC')],
        supportsAutomatic: false,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: optedIn,
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: plain,
        priority: 4,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: optedOut,
        priority: 3,
      );
      final MonacoEditorController controller = _controller();

      final List<NewSymbolName> automatic = await service.provideNewSymbolNames(
        controller: controller,
        range: Range(1, 7, 1, 10),
        triggerKind: NewSymbolNameTriggerKind.automatic,
      );
      expect(
        automatic.map((NewSymbolName name) => name.newSymbolName),
        <String>['autoA'],
      );
      expect(optedIn.supportsCalls, 1);
      expect(optedIn.lastTriggerKind, NewSymbolNameTriggerKind.automatic);
      expect(plain.calls, 0);
      expect(optedOut.supportsCalls, 1);
      expect(optedOut.calls, 0);

      // Invoke asks every matching provider, including ones without the
      // automatic capability.
      final List<NewSymbolName> invoked = await service.provideNewSymbolNames(
        controller: controller,
        range: Range(1, 7, 1, 10),
        triggerKind: NewSymbolNameTriggerKind.invoke,
      );
      expect(invoked.map((NewSymbolName name) => name.newSymbolName), <String>[
        'autoA',
        'plainB',
        'autoC',
      ]);
      expect(plain.calls, 1);
      expect(optedOut.calls, 1);
      controller.dispose();
    });

    test(
      'a failing automatic-capability check is treated as unsupported',
      () async {
        final NewSymbolNameService service = NewSymbolNameService();
        final _AutoNewSymbolNameProvider broken = _AutoNewSymbolNameProvider(
          <NewSymbolName>[NewSymbolName(newSymbolName: 'broken')],
          supportsAutomatic: true,
          supportsFailure: true,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: broken,
          priority: 5,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _AutoNewSymbolNameProvider(<NewSymbolName>[
            NewSymbolName(newSymbolName: 'good'),
          ], supportsAutomatic: true),
        );
        final MonacoEditorController controller = _controller();
        final List<NewSymbolName> names = await service.provideNewSymbolNames(
          controller: controller,
          range: Range(1, 7, 1, 10),
          triggerKind: NewSymbolNameTriggerKind.automatic,
        );
        expect(names.map((NewSymbolName name) => name.newSymbolName), <String>[
          'good',
        ]);
        expect(broken.calls, 0);
        controller.dispose();
      },
    );

    test(
      'failing providers, null results and other languages are ignored',
      () async {
        final NewSymbolNameService service = NewSymbolNameService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _NewSymbolNameProvider(null, throwError: true),
          priority: 10,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _NewSymbolNameProvider(null),
          priority: 9,
        );
        service.registry.register(
          selector: const LanguageSelector.language('json'),
          provider: _NewSymbolNameProvider(<NewSymbolName>[
            NewSymbolName(newSymbolName: 'jsonName'),
          ]),
          priority: 99,
        );
        final MonacoEditorController controller = _controller();
        expect(
          await service.provideNewSymbolNames(
            controller: controller,
            range: Range(1, 7, 1, 10),
          ),
          isEmpty,
        );
        controller.dispose();
      },
    );

    test(
      'cancelled token skips providers and drops in-flight results',
      () async {
        final NewSymbolNameService service = NewSymbolNameService();
        final _NewSymbolNameProvider provider = _NewSymbolNameProvider(
          <NewSymbolName>[NewSymbolName(newSymbolName: 'x')],
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        final MonacoEditorController controller = _controller();

        final CancellationTokenSource cancelled = CancellationTokenSource()
          ..cancel();
        expect(
          await service.provideNewSymbolNames(
            controller: controller,
            range: Range(1, 7, 1, 10),
            token: cancelled.token,
          ),
          isEmpty,
        );
        expect(provider.calls, 0);

        final NewSymbolNameService cancelling = NewSymbolNameService();
        final CancellationTokenSource source = CancellationTokenSource();
        final _NewSymbolNameProvider fallback = _NewSymbolNameProvider(
          <NewSymbolName>[NewSymbolName(newSymbolName: 'fallback')],
        );
        cancelling.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _NewSymbolNameProvider(<NewSymbolName>[
            NewSymbolName(newSymbolName: 'cancelled'),
          ], onCall: (CancellationToken token) => source.cancel()),
          // The walk now scores selectors candidate-aware
          // (`rename.ts:246` → `all(model)`): a default registration scores
          // the selector's 10, so an explicit priority must exceed it to keep
          // this cancelling provider first (`language_features.dart`
          // `_effectiveScore`).
          priority: 100,
        );
        cancelling.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: fallback,
        );
        expect(
          await cancelling.provideNewSymbolNames(
            controller: controller,
            range: Range(1, 7, 1, 10),
            token: source.token,
          ),
          isEmpty,
        );
        expect(fallback.calls, 0);
        controller.dispose();
      },
    );
  });
}
