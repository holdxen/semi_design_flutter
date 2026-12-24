// Registration/lifecycle tests for [LspLanguageFeatureBinding]:
// providers are registered into the existing service registries only after
// `initialize` succeeds, follow tracked languages (or an explicit selector),
// respect server capabilities and registration priority, and are removed on
// shutdown/failure/restart.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'support/fake_lsp_server.dart';
import 'support/lsp_language_test_support.dart';
import 'support/lsp_test_utils.dart';

CancellationToken liveToken() => CancellationTokenSource().token;

class _FixedHover implements HoverProvider {
  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const MonacoHover(contents: 'built-in');
}

/// Manual fixture: client is not started yet so registration can be observed
/// before `initialize`.
class _Manual {
  _Manual({
    Map<String, Object?>? capabilities,
    void Function(FakeLspServer server)? customize,
    LspRestartPolicy restartPolicy = const LspRestartPolicy.disabled(),
  }) {
    harness = FakeLspServerHarness(
      capabilities: capabilities ?? allFeatureCapabilities(),
      customize: (FakeLspServer server) {
        registerDefaultBridgeHandlers(server);
        customize?.call(server);
      },
    );
    client = LspClient(
      id: 'binding',
      createTransport: harness.createTransport,
      restartPolicy: restartPolicy,
      initializeTimeout: const Duration(seconds: 2),
      shutdownTimeout: const Duration(seconds: 2),
      defaultRequestTimeout: const Duration(seconds: 2),
    );
    document = Document.create(bridgeText);
    client.trackDocument(bridgeUri, 'dart', document);
    features = LspLanguageFeatures(client: client);
    services = LspLanguageServiceSet(
      completion: completion,
      hover: hover,
      rename: rename,
      documentSymbols: documentSymbols,
      formatting: formatting,
    );
    binding = LspLanguageFeatureBinding(features: features, services: services);
  }

  late final FakeLspServerHarness harness;
  late final LspClient client;
  late final Document document;
  late final LspLanguageFeatures features;
  late final LspLanguageServiceSet services;
  late final LspLanguageFeatureBinding binding;

  final CompletionService completion = CompletionService();
  final HoverService hover = HoverService();
  final RenameService rename = RenameService();
  final DocumentSymbolService documentSymbols = DocumentSymbolService();
  final DocumentFormattingService formatting = DocumentFormattingService();

  Future<void> dispose() async {
    binding.detach();
    await client.dispose();
    await harness.closeAll();
  }
}

void main() {
  group('registration lifecycle', () {
    test(
      'registers only after initialize and unregisters on shutdown',
      () async {
        final _Manual m = _Manual();
        addTearDown(m.dispose);

        m.binding.attach();
        expect(m.binding.isAttached, isTrue);
        expect(m.binding.isRegistered, isFalse);
        expect(m.binding.registrationCount, 0);
        expect(m.hover.registry.hasProvidersFor('dart'), isFalse);
        expect(m.completion.registry.hasProvidersFor('dart'), isFalse);
        expect(m.rename.registry.hasProvidersFor('dart'), isFalse);

        await m.client.start();
        await waitFor(
          () => m.binding.isRegistered,
          description: 'binding registers after initialize',
        );
        expect(m.client.isRunning, isTrue);
        expect(m.binding.registrationCount, 5);
        expect(m.binding.registeredLanguages, <String>['dart']);
        expect(m.hover.registry.hasProvidersFor('dart'), isTrue);
        expect(
          m.hover.registry.providersFor('dart').single,
          isA<LspHoverProvider>(),
        );
        expect(
          m.completion.registry.providersFor('dart').single,
          isA<LspCompletionProvider>(),
        );
        expect(
          m.rename.registry.providersFor('dart').single,
          isA<LspRenameProvider>(),
        );
        // Only tracked languages get providers.
        expect(m.hover.registry.hasProvidersFor('json'), isFalse);
        expect(m.hover.registry.hasProvidersFor('typescript'), isFalse);

        // The provider actually works through the service once running.
        final MonacoEditorController controller = _controllerFor(m);
        addTearDown(controller.dispose);
        final MonacoHover? hover = await m.hover.provideHover(
          controller: controller,
          position: const Position(1, 7),
        );
        expect(hover!.contents, '**void** main()');

        await m.client.shutdown();
        await pumpLsp();
        expect(m.binding.isRegistered, isFalse);
        expect(m.binding.registrationCount, 0);
        expect(m.hover.registry.hasProvidersFor('dart'), isFalse);
        expect(m.completion.registry.hasProvidersFor('dart'), isFalse);
        expect(m.rename.registry.hasProvidersFor('dart'), isFalse);
      },
    );

    test(
      'attach after start registers immediately; detach removes providers',
      () async {
        final FakeLspServerHarness harness = FakeLspServerHarness(
          capabilities: allFeatureCapabilities(),
          customize: registerDefaultBridgeHandlers,
        );
        final LspClient client = LspClient(
          id: 'attach-late',
          createTransport: harness.createTransport,
          restartPolicy: const LspRestartPolicy.disabled(),
        );
        final Document document = Document.create(bridgeText);
        client.trackDocument(bridgeUri, 'dart', document);
        await client.start();
        await pumpLsp();
        addTearDown(() async {
          await client.dispose();
          await harness.closeAll();
        });

        final HoverService hover = HoverService();
        final LspLanguageFeatures features = LspLanguageFeatures(
          client: client,
        );
        final LspLanguageFeatureBinding binding = LspLanguageFeatureBinding(
          features: features,
          services: LspLanguageServiceSet(hover: hover),
        );
        addTearDown(binding.detach);

        binding.attach();
        // Already running: sync() in attach registers synchronously.
        expect(binding.isRegistered, isTrue);
        expect(hover.registry.hasProvidersFor('dart'), isTrue);

        binding.detach();
        expect(binding.isAttached, isFalse);
        expect(binding.isRegistered, isFalse);
        expect(hover.registry.hasProvidersFor('dart'), isFalse);

        // attach() is idempotent and can be called again after detach.
        binding.attach();
        expect(binding.isRegistered, isTrue);
        binding.attach();
        expect(binding.registrationCount, 1);
      },
    );

    test('failed initialize never registers', () async {
      final _Manual m = _Manual(
        customize: (FakeLspServer server) {
          server.registerRequestHandler(
            'initialize',
            (JsonRpcRequest _) =>
                throw const LspResponseError(-32002, 'not ready'),
          );
        },
      );
      addTearDown(m.dispose);
      m.binding.attach();

      final Object? error = await captureThrown(m.client.start());
      expect(error, isA<LspResponseError>());
      await pumpLsp();
      expect(m.client.state, LspClientState.failed);
      expect(m.binding.isRegistered, isFalse);
      expect(m.hover.registry.hasProvidersFor('dart'), isFalse);
    });

    test('re-registers after a reconnect', () async {
      final _Manual m = _Manual(
        restartPolicy: const LspRestartPolicy(
          delays: <Duration>[Duration(milliseconds: 20)],
        ),
      );
      addTearDown(m.dispose);
      m.binding.attach();
      await m.client.start();
      await waitFor(
        () => m.binding.isRegistered,
        description: 'initial registration',
      );
      expect(m.client.generation, 1);

      await m.harness.latest.crash();
      await waitFor(
        () => m.client.generation == 2 && m.client.isRunning,
        timeout: const Duration(seconds: 5),
        description: 'client reconnects',
      );
      await waitFor(
        () => m.binding.isRegistered,
        timeout: const Duration(seconds: 5),
        description: 'binding re-registers after reconnect',
      );
      expect(m.binding.registrationCount, 5);
      expect(m.hover.registry.hasProvidersFor('dart'), isTrue);

      // The re-registered provider talks to the new server generation.
      final MonacoEditorController controller = _controllerFor(m);
      addTearDown(controller.dispose);
      final MonacoHover? hover = await m.hover.provideHover(
        controller: controller,
        position: const Position(1, 7),
      );
      expect(hover!.contents, '**void** main()');
      expect(m.harness.latest.requestsFor('textDocument/hover'), hasLength(1));
    });
  });

  group('language selection and priority', () {
    test(
      'follows tracked documents across track/untrack/language change',
      () async {
        final _Manual m = _Manual();
        addTearDown(m.dispose);
        m.binding.attach();
        await m.client.start();
        await waitFor(() => m.binding.isRegistered);

        // Track a second language while running.
        final Document jsonDoc = Document.create('{}');
        m.client.trackDocument('file:///Project/data.json', 'json', jsonDoc);
        await waitFor(
          () => m.hover.registry.hasProvidersFor('json'),
          description: 'json provider registered',
        );
        expect(m.binding.registeredLanguages, <String>['dart', 'json']);
        expect(m.binding.registrationCount, 10);

        // Untracking removes only that language's providers.
        m.client.untrackDocument('file:///Project/data.json');
        await waitFor(
          () => !m.hover.registry.hasProvidersFor('json'),
          description: 'json provider unregistered',
        );
        expect(m.hover.registry.hasProvidersFor('dart'), isTrue);
        expect(m.binding.registrationCount, 5);

        // Changing a tracked document's language moves the registration.
        m.client.documents.setLanguageId(bridgeUri, 'typescript');
        await waitFor(
          () => m.hover.registry.hasProvidersFor('typescript'),
          description: 'typescript provider registered',
        );
        await waitFor(
          () => !m.hover.registry.hasProvidersFor('dart'),
          description: 'dart provider unregistered',
        );
        expect(m.binding.registeredLanguages, <String>['typescript']);
      },
    );

    test(
      'explicit selector pins registration regardless of tracked languages',
      () async {
        final _Manual m = _Manual();
        addTearDown(m.dispose);
        final HoverService hover = HoverService();
        final LspLanguageFeatureBinding binding = LspLanguageFeatureBinding(
          features: m.features,
          services: LspLanguageServiceSet(hover: hover),
          selector: const LanguageSelector.language('dart'),
        );
        addTearDown(binding.detach);
        // The tracked document is JSON, but the explicit selector is dart.
        m.client.documents.setLanguageId(bridgeUri, 'json');
        binding.attach();
        await m.client.start();
        await waitFor(() => binding.isRegistered);

        expect(hover.registry.hasProvidersFor('dart'), isTrue);
        expect(hover.registry.hasProvidersFor('json'), isFalse);
        expect(binding.registeredLanguages, isEmpty);
      },
    );

    test('LSP providers register at priority 100 ahead of built-ins', () async {
      final HoverService hover = HoverService();
      hover.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _FixedHover(),
        priority: 0,
      );
      final _Manual m = _Manual();
      addTearDown(m.dispose);
      final LspLanguageFeatureBinding binding = LspLanguageFeatureBinding(
        features: m.features,
        services: LspLanguageServiceSet(hover: hover),
      );
      addTearDown(binding.detach);
      binding.attach();
      await m.client.start();
      await waitFor(() => binding.isRegistered);

      final List<HoverProvider> providers = hover.registry.providersFor('dart');
      expect(providers, hasLength(2));
      expect(providers.first, isA<LspHoverProvider>());
      expect(providers.last, isA<_FixedHover>());

      // The service asks the highest-priority provider first.
      final MonacoEditorController controller = MonacoEditorController(
        text: bridgeText,
        languageId: 'dart',
      );
      m.client.trackDocument('file:///Second.dart', 'dart', controller.model);
      addTearDown(controller.dispose);
      final MonacoHover? result = await hover.provideHover(
        controller: controller,
        position: const Position(1, 7),
      );
      // HoverService merges every provider; the LSP result comes first.
      expect(result!.contents, '**void** main()\n\n---\n\nbuilt-in');
    });
  });

  group('capability gating', () {
    test('only server-advertised features are registered', () async {
      final Map<String, Object?> capabilities = <String, Object?>{
        'textDocumentSync': 2,
        'hoverProvider': true,
      };
      final _Manual m = _Manual(capabilities: capabilities);
      addTearDown(m.dispose);
      m.binding.attach();
      await m.client.start();
      await waitFor(() => m.binding.isRegistered);

      expect(m.features.supports(LspLanguageFeature.hover), isTrue);
      expect(m.features.supports(LspLanguageFeature.completion), isFalse);
      expect(m.features.supports(LspLanguageFeature.rename), isFalse);
      expect(m.hover.registry.hasProvidersFor('dart'), isTrue);
      expect(m.completion.registry.hasProvidersFor('dart'), isFalse);
      expect(m.rename.registry.hasProvidersFor('dart'), isFalse);
      expect(m.documentSymbols.registry.hasProvidersFor('dart'), isFalse);
      expect(m.formatting.registry.hasProvidersFor('dart'), isFalse);
      expect(m.binding.registrationCount, 1);
    });

    test(
      'requireServerCapability: false registers every configured service',
      () async {
        final Map<String, Object?> capabilities = <String, Object?>{
          'textDocumentSync': 2,
        };
        final _Manual m = _Manual(capabilities: capabilities);
        final LspLanguageFeatureBinding binding = LspLanguageFeatureBinding(
          features: m.features,
          services: m.services,
          requireServerCapability: false,
        );
        addTearDown(binding.detach);
        addTearDown(m.dispose);
        binding.attach();
        await m.client.start();
        await waitFor(() => binding.isRegistered);

        expect(m.features.supports(LspLanguageFeature.hover), isFalse);
        expect(binding.registrationCount, 5);
        expect(m.hover.registry.hasProvidersFor('dart'), isTrue);
        expect(m.completion.registry.hasProvidersFor('dart'), isTrue);
        expect(m.rename.registry.hasProvidersFor('dart'), isTrue);
        expect(m.documentSymbols.registry.hasProvidersFor('dart'), isTrue);
        expect(m.formatting.registry.hasProvidersFor('dart'), isTrue);
      },
    );
  });

  group('document symbol label', () {
    // Upstream `DocumentSymbolProvider.displayName` is assigned by the
    // extension host (`extHostLanguageFeatures.ts:2316`
    // `(metadata && metadata.label) || _extLabel(extension)`) and stored on the
    // registered provider (`mainThreadLanguageFeatures.ts:179-185`). The LSP
    // protocol itself has no label field: neither `textDocument/documentSymbol`
    // nor the `initialize` `documentSymbolProvider` capability carries one, so
    // this binding only registers a label when a host supplies one.
    test(
      'no label by default: the provider exposes none and the outline group '
      'uses the Unknown fallback',
      () async {
        final _Manual m = _Manual();
        addTearDown(m.dispose);
        m.binding.attach();
        await m.client.start();
        await waitFor(() => m.binding.isRegistered);

        expect(m.binding.documentSymbolLabel, isNull);
        final LspDocumentSymbolProvider provider = m.features.documentSymbols;
        expect(provider.displayName, isNull);
        expect(documentSymbolProviderDisplayName(provider), isNull);
        final List<OutlineProviderEntry> ordered = m.documentSymbols
            .orderedOutlineProviders('dart');
        expect(ordered.single.provider, same(provider));
        expect(ordered.single.displayName, isNull);
        // No label on the registration entry either.
        expect(
          m.documentSymbols.registry.orderedEntriesFor('dart').single.label,
          isNull,
        );
      },
    );

    test(
      'the binding passes documentSymbolLabel as the registration label',
      () async {
        final _Manual m = _Manual();
        final LspLanguageFeatureBinding binding = LspLanguageFeatureBinding(
          features: m.features,
          services: m.services,
          documentSymbolLabel: 'Dart Language Server',
        );
        addTearDown(binding.detach);
        addTearDown(m.dispose);
        binding.attach();
        await m.client.start();
        await waitFor(() => binding.isRegistered);

        expect(binding.documentSymbolLabel, 'Dart Language Server');
        expect(
          m.documentSymbols.registry.orderedEntriesFor('dart').single.label,
          'Dart Language Server',
        );
        expect(
          m.documentSymbols.orderedOutlineProviders('dart').single.displayName,
          'Dart Language Server',
        );
        // Only the document-symbol feature has a label upstream.
        expect(m.hover.registry.orderedEntriesFor('dart').single.label, isNull);
      },
    );

    test(
      'the label defaults to LspLanguageFeatures.documentSymbolDisplayName',
      () async {
        final _Manual m = _Manual();
        final LspLanguageFeatures features = LspLanguageFeatures(
          client: m.client,
          documentSymbolDisplayName: 'Configured',
        );
        final LspLanguageFeatureBinding binding = LspLanguageFeatureBinding(
          features: features,
          services: m.services,
        );
        addTearDown(binding.detach);
        addTearDown(m.dispose);
        expect(features.documentSymbols.displayName, 'Configured');
        binding.attach();
        await m.client.start();
        await waitFor(() => binding.isRegistered);
        expect(binding.documentSymbolLabel, 'Configured');
        expect(
          m.documentSymbols.orderedOutlineProviders('dart').single.displayName,
          'Configured',
        );
      },
    );

    test('a label is kept verbatim across the registration lifecycle', () async {
      final _Manual m = _Manual();
      final LspLanguageFeatureBinding binding = LspLanguageFeatureBinding(
        features: m.features,
        services: m.services,
        documentSymbolLabel: '',
      );
      addTearDown(binding.detach);
      addTearDown(m.dispose);
      binding.attach();
      await m.client.start();
      await waitFor(() => binding.isRegistered);
      // An explicitly empty label is stored verbatim; the provider's own
      // displayName stays null (the label lives on the registration).
      expect(
        m.documentSymbols.registry.orderedEntriesFor('dart').single.label,
        '',
      );
      expect(m.features.documentSymbols.displayName, isNull);
      // `documentSymbolProviderLabel` treats an empty registration label as
      // `'' || x` (falls through), so with no other source the group keeps the
      // Unknown fallback.
      expect(
        m.documentSymbols.orderedOutlineProviders('dart').single.displayName,
        isNull,
      );

      // detach/shutdown drop the registration, so the label disappears with it
      // and re-attaching restores it.
      binding.detach();
      expect(m.documentSymbols.registry.hasProvidersFor('dart'), isFalse);
      binding.attach();
      expect(m.documentSymbols.registry.hasProvidersFor('dart'), isTrue);
      expect(
        m.documentSymbols.registry.orderedEntriesFor('dart').single.label,
        '',
      );
    });
  });

  // Upstream `LanguageFilter.isBuiltin` (`languageSelector.ts:20-24`) is
  // stamped per extension by the extension host (`extHostTypeConverters.ts:
  // 190-206`) and folds into every selector filter
  // (`extHostLanguageFeatures.ts:2243-2245`); equal-priority non-builtin
  // providers sort ahead of builtin ones (`languageFeatureRegistry.ts:217-223`).
  // The LSP binding is the port's extension-host registration seam: an
  // explicitly attached server is non-builtin by default, and a host embedding
  // a builtin language server opts in with `isBuiltin: true`.
  group('builtin registration flag', () {
    test('defaults to non-builtin and keeps the LSP priority', () async {
      final _Manual m = _Manual();
      addTearDown(m.dispose);
      m.binding.attach();
      await m.client.start();
      await waitFor(() => m.binding.isRegistered);

      expect(m.binding.isBuiltin, isFalse);
      final List<LanguageFeatureEntry<HoverProvider>> hoverEntries = m
          .hover
          .registry
          .orderedEntriesFor('dart');
      expect(hoverEntries, hasLength(1));
      expect(hoverEntries.single.priority, 100);
      expect(hoverEntries.single.isBuiltin, isFalse);
      expect(
        m.completion.registry.orderedEntriesFor('dart').single.isBuiltin,
        isFalse,
      );
      expect(
        m.rename.registry.orderedEntriesFor('dart').single.isBuiltin,
        isFalse,
      );
      expect(
        m.documentSymbols.registry.orderedEntriesFor('dart').single.isBuiltin,
        isFalse,
      );
      expect(
        m.formatting.registry.orderedEntriesFor('dart').single.isBuiltin,
        isFalse,
      );
    });

    test(
      'isBuiltin: true marks every tracked-language provider builtin',
      () async {
        final _Manual m = _Manual();
        final LspLanguageFeatureBinding binding = LspLanguageFeatureBinding(
          features: m.features,
          services: m.services,
          isBuiltin: true,
        );
        addTearDown(binding.detach);
        addTearDown(m.dispose);
        binding.attach();
        await m.client.start();
        await waitFor(() => binding.isRegistered);

        expect(binding.isBuiltin, isTrue);
        expect(binding.registeredLanguages, <String>['dart']);
        for (final LanguageFeatureEntry<Object> entry
            in <LanguageFeatureEntry<Object>>[
              ...m.completion.registry.orderedEntriesFor('dart'),
              ...m.hover.registry.orderedEntriesFor('dart'),
              ...m.rename.registry.orderedEntriesFor('dart'),
              ...m.documentSymbols.registry.orderedEntriesFor('dart'),
              ...m.formatting.registry.orderedEntriesFor('dart'),
            ]) {
          expect(entry.isBuiltin, isTrue);
          expect(entry.priority, 100);
        }
      },
    );

    test('isBuiltin: true is folded into an explicit selector', () async {
      final _Manual m = _Manual();
      final HoverService hover = HoverService();
      final LspLanguageFeatureBinding binding = LspLanguageFeatureBinding(
        features: m.features,
        services: LspLanguageServiceSet(hover: hover),
        selector: const LanguageSelector.language('dart'),
        isBuiltin: true,
      );
      addTearDown(binding.detach);
      addTearDown(m.dispose);
      binding.attach();
      await m.client.start();
      await waitFor(() => binding.isRegistered);

      final LanguageFeatureEntry<HoverProvider> entry = hover.registry
          .orderedEntriesFor('dart')
          .single;
      expect(entry.isBuiltin, isTrue);
      expect(entry.priority, 100);
    });

    test('a builtin LanguageSelector marks the registration builtin', () async {
      final _Manual m = _Manual();
      final HoverService hover = HoverService();
      final LspLanguageFeatureBinding binding = LspLanguageFeatureBinding(
        features: m.features,
        services: LspLanguageServiceSet(hover: hover),
        selector: const LanguageSelector.language('dart', isBuiltin: true),
      );
      addTearDown(binding.detach);
      addTearDown(m.dispose);
      binding.attach();
      await m.client.start();
      await waitFor(() => binding.isRegistered);

      expect(hover.registry.orderedEntriesFor('dart').single.isBuiltin, isTrue);
    });

    test(
      'builtin LSP providers sort after equal-priority non-builtin providers '
      'registered before them',
      () async {
        final _Manual m = _Manual();
        m.hover.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _FixedHover(),
          priority: 100,
        );
        final LspLanguageFeatureBinding binding = LspLanguageFeatureBinding(
          features: m.features,
          services: LspLanguageServiceSet(hover: m.hover),
          isBuiltin: true,
        );
        addTearDown(binding.detach);
        addTearDown(m.dispose);
        binding.attach();
        await m.client.start();
        await waitFor(() => binding.isRegistered);

        final List<LanguageFeatureEntry<HoverProvider>> entries = m
            .hover
            .registry
            .orderedEntriesFor('dart');
        expect(entries, hasLength(2));
        expect(entries.first.provider, isA<_FixedHover>());
        expect(entries.first.isBuiltin, isFalse);
        expect(entries.first.priority, 100);
        expect(entries.last.provider, isA<LspHoverProvider>());
        expect(entries.last.isBuiltin, isTrue);
        expect(entries.last.priority, 100);
        expect(m.hover.registry.providersFor('dart').first, isA<_FixedHover>());
      },
    );

    test('a non-builtin LSP provider keeps later-registration-first order at '
        'equal priority', () async {
      final _Manual m = _Manual();
      m.hover.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _FixedHover(),
        priority: 100,
      );
      addTearDown(m.dispose);
      m.binding.attach();
      await m.client.start();
      await waitFor(() => m.binding.isRegistered);

      final List<LanguageFeatureEntry<HoverProvider>> entries = m.hover.registry
          .orderedEntriesFor('dart');
      expect(entries, hasLength(2));
      expect(entries.first.provider, isA<LspHoverProvider>());
      expect(entries.first.isBuiltin, isFalse);
      expect(entries.last.provider, isA<_FixedHover>());
      expect(entries.last.isBuiltin, isFalse);
    });

    test('builtin de-prioritisation stays within the same priority', () async {
      final _Manual m = _Manual();
      m.hover.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _FixedHover(),
        priority: 50,
      );
      final LspLanguageFeatureBinding binding = LspLanguageFeatureBinding(
        features: m.features,
        services: LspLanguageServiceSet(hover: m.hover),
        isBuiltin: true,
      );
      addTearDown(binding.detach);
      addTearDown(m.dispose);
      binding.attach();
      await m.client.start();
      await waitFor(() => binding.isRegistered);

      final List<LanguageFeatureEntry<HoverProvider>> entries = m.hover.registry
          .orderedEntriesFor('dart');
      expect(entries, hasLength(2));
      expect(entries.first.provider, isA<LspHoverProvider>());
      expect(entries.first.isBuiltin, isTrue);
      expect(entries.first.priority, 100);
      expect(entries.last.provider, isA<_FixedHover>());
      expect(entries.last.priority, 50);
    });
  });
}

/// A controller over the fixture's tracked document, so the provider under
/// test resolves the tracked URI.
MonacoEditorController _controllerFor(_Manual m) {
  final MonacoEditorController controller = MonacoEditorController(
    model: m.document,
    languageId: 'dart',
  );
  return controller;
}
