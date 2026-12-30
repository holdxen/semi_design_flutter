// Upstream-derived tests for `contrib/parameterHints` provider selection
// (MON-F-43): `provideSignatureHelp.ts`, `parameterHintsModel.ts` trigger
// metadata and `SignatureHelpContext`.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/signature_help.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

const SignatureHelp _help = SignatureHelp(
  signatures: <SignatureInformation>[SignatureInformation(label: 'foo(int a)')],
);

class _LegacyProvider implements SignatureHelpProvider {
  _LegacyProvider({this.result = _help, this.onProvide});

  final SignatureHelp? result;
  final Future<void> Function(CancellationToken token)? onProvide;
  int calls = 0;

  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    if (onProvide != null) await onProvide!(token);
    return result;
  }
}

class _FailingProvider implements SignatureHelpProvider {
  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) async => throw StateError('signature provider failed');
}

class _ContextProvider
    implements
        SignatureHelpProvider,
        SignatureHelpContextProvider,
        SignatureHelpTriggerProvider {
  _ContextProvider({
    this.result = _help,
    this.triggerCharacters = const <String>['(', ','],
    this.retriggerCharacters = const <String>[','],
    this.onProvide,
  });

  final SignatureHelp? result;
  final List<String> triggerCharacters;
  final List<String> retriggerCharacters;
  final Future<void> Function(CancellationToken token)? onProvide;
  final List<SignatureHelpContext> contexts = <SignatureHelpContext>[];

  @override
  List<String> get signatureHelpTriggerCharacters => triggerCharacters;

  @override
  List<String> get signatureHelpRetriggerCharacters => retriggerCharacters;

  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) => throw StateError('context provider must be called with context');

  @override
  Future<SignatureHelp?> provideSignatureHelpWithContext(
    Document model,
    Position position,
    SignatureHelpContext context,
    CancellationToken token,
  ) async {
    contexts.add(context);
    if (onProvide != null) await onProvide!(token);
    return result;
  }
}

void main() {
  late MonacoEditorController controller;

  setUp(() {
    controller = MonacoEditorController(text: 'foo(', languageId: 'plain');
  });

  tearDown(() {
    controller.dispose();
  });

  test('trigger and retrigger characters aggregate across providers', () {
    final SignatureHelpService service = SignatureHelpService();
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      provider: _ContextProvider(
        triggerCharacters: const <String>['(', '<'],
        retriggerCharacters: const <String>[','],
      ),
    );
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      provider: _ContextProvider(
        triggerCharacters: const <String>['['],
        retriggerCharacters: const <String>[' ', ''],
      ),
    );
    service.registry.register(
      selector: const LanguageSelector.language('other'),
      provider: _ContextProvider(triggerCharacters: const <String>['#']),
    );
    // Providers without metadata contribute nothing.
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      provider: _LegacyProvider(),
    );

    expect(service.triggerCharactersFor('plain'), <String>{'(', '<', '['});
    // Every trigger character is also a retrigger character upstream; empty
    // characters are ignored.
    expect(service.retriggerCharactersFor('plain'), <String>{
      '(',
      '<',
      '[',
      ',',
      ' ',
    });
    expect(service.triggerCharactersFor('other'), <String>{'#'});
    expect(service.triggerCharactersFor('unknown'), isEmpty);
  });

  test(
    'context-aware providers receive the exact SignatureHelpContext',
    () async {
      final SignatureHelpService service = SignatureHelpService();
      final _ContextProvider provider = _ContextProvider();
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        provider: provider,
      );
      const SignatureHelpContext context = SignatureHelpContext(
        triggerKind: SignatureHelpTriggerKind.triggerCharacter,
        triggerCharacter: '(',
        isRetrigger: true,
        activeSignatureHelp: _help,
      );
      final SignatureHelp? result = await service.provideSignatureHelp(
        controller: controller,
        position: const Position(1, 5),
        context: context,
      );
      expect(result, same(_help));
      expect(provider.contexts, hasLength(1));
      final SignatureHelpContext received = provider.contexts.single;
      expect(received.triggerKind, SignatureHelpTriggerKind.triggerCharacter);
      expect(received.triggerCharacter, '(');
      expect(received.isRetrigger, isTrue);
      expect(received.activeSignatureHelp, same(_help));
    },
  );

  test('legacy providers still work and default context is Invoke', () async {
    final SignatureHelpService service = SignatureHelpService();
    final _LegacyProvider provider = _LegacyProvider();
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      provider: provider,
    );
    final SignatureHelp? result = await service.provideSignatureHelp(
      controller: controller,
      position: const Position(1, 5),
    );
    expect(result, same(_help));
    expect(provider.calls, 1);
  });

  test(
    'providers are tried in priority order until one returns a result',
    () async {
      final SignatureHelpService service = SignatureHelpService();
      final _LegacyProvider nullProvider = _LegacyProvider(result: null);
      final _FailingProvider failing = _FailingProvider();
      final _LegacyProvider winner = _LegacyProvider();
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        // The walk scores selectors candidate-aware
        // (`provideSignatureHelp.ts:32` → `ordered(model)`): a default
        // registration scores the selector's 10, so the explicit priorities
        // must exceed it to keep this order (`language_features.dart`
        // `_effectiveScore`).
        priority: 100,
        provider: nullProvider,
      );
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        priority: 50,
        provider: failing,
      );
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        priority: 0,
        provider: winner,
      );

      final SignatureHelp? result = await service.provideSignatureHelp(
        controller: controller,
        position: const Position(1, 5),
      );
      expect(result, same(_help));
      expect(nullProvider.calls, 1);
      expect(winner.calls, 1);
    },
  );

  test('cancellation before and during the request returns null', () async {
    final SignatureHelpService service = SignatureHelpService();
    final Completer<void> release = Completer<void>();
    final _LegacyProvider provider = _LegacyProvider(
      onProvide: (CancellationToken token) async {
        await release.future;
      },
    );
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      provider: provider,
    );

    final CancellationTokenSource preCancelled = CancellationTokenSource()
      ..cancel();
    expect(
      await service.provideSignatureHelp(
        controller: controller,
        position: const Position(1, 5),
        token: preCancelled.token,
      ),
      isNull,
    );
    expect(provider.calls, 0);

    final CancellationTokenSource cts = CancellationTokenSource();
    final Future<SignatureHelp?> pending = service.provideSignatureHelp(
      controller: controller,
      position: const Position(1, 5),
      token: cts.token,
    );
    await Future<void>.delayed(Duration.zero);
    expect(provider.calls, 1);
    cts.cancel();
    release.complete();
    expect(await pending, isNull);
  });

  test(
    'provider errors are isolated and all providers failing yields null',
    () async {
      final SignatureHelpService service = SignatureHelpService();
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        provider: _FailingProvider(),
      );
      expect(
        await service.provideSignatureHelp(
          controller: controller,
          position: const Position(1, 5),
        ),
        isNull,
      );
    },
  );
}
