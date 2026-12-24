// Live host boundary for document-symbol labels (F-55, wave145).
//
// Upstream assigns the outline label at registration time:
// `extHostLanguageFeatures.ts:2314-2319`
//   `const displayName = (metadata && metadata.label) || _extLabel(extension);`
// `_extLabel(ext) = ext.displayName || ext.name` (`:2304-2310`), and
// `mainThreadLanguageFeatures.ts:179-185` stores it on the registered
// provider, which `OutlineModel.create` reads as
// `provider.displayName ?? 'Unknown Outline Provider'`
// (`outlineModel.ts:204`).
//
// The port has no `IExtensionDescription`, and LSP carries no label of its
// own. The live host boundary is therefore the runtime: the host supplies the
// extension label through
//   * `MonacoLanguageServiceSet.documentSymbolLabelResolver` /
//     `MonacoLanguageRuntimeOptions.documentSymbolLabelResolver` (the
//     `_extLabel(extension)` counterpart, installed as
//     `DocumentSymbolService.labelResolver`),
//   * `MonacoLanguageRuntimeOptions.jsonDocumentSymbolLabel` /
//     `jsoncDocumentSymbolLabel` (stored on the JSON provider's
//     `displayName`, like the main-thread store),
//   * `MonacoLspServerConfig.documentSymbolLabel` and
//     `attachLspClient(..., documentSymbolLabel:)` (stored on
//     `LspLanguageFeatures.documentSymbolDisplayName`, which the binding
//     registers as the label).
//
// These tests cover the runtime/service wiring and the label's propagation
// into `orderedOutlineProviders` and `StickyOutlineGroup.displayName`, the
// `Unknown Outline Provider` fallback, and empty-string preservation.
// `SemiCodeEditor` itself only consumes the sticky model's selected
// `outlineProviderId`/symbols and does not render group labels; see the wave
// report for the remaining semi wiring note.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/sticky_scroll_model.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_language_mode.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_provider_bindings.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/runtime/runtime.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import '../lsp/support/fake_lsp_server.dart';
import '../lsp/support/lsp_language_test_support.dart';
import '../lsp/support/lsp_test_utils.dart';

const String _dartText = 'void main() {\n  print("hi");\n}';
const String _jsonText = '{"name": "demo", "age": 30}';

DocumentSymbol _mainSymbol() => DocumentSymbol(
  name: 'main',
  kind: 'function',
  range: Range(1, 1, 2, 1),
  selectionRange: Range(1, 1, 1, 5),
);

/// Hierarchical provider with an optional structural `displayName` (null when
/// the host passed no label at all).
class _LabelProvider implements DocumentSymbolProvider {
  _LabelProvider({this.displayName});

  final String? displayName;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => <DocumentSymbol>[_mainSymbol()];
}

/// Legacy flat provider with an optional structural `displayName`.
class _LabelInfoProvider implements SymbolInformationProvider {
  @override
  Future<List<SymbolInformation>?> provideSymbolInformation(
    Document model,
    CancellationToken token,
  ) async => <SymbolInformation>[
    SymbolInformation(name: 'main', range: Range(1, 1, 4, 1)),
  ];
}

MonacoEditorController _controller({
  String languageId = 'dart',
  String text = _dartText,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
  );
  addTearDown(controller.dispose);
  return controller;
}

MonacoLanguageRuntime _runtime({
  String? jsonLabel,
  String? jsoncLabel,
  String? Function(Object provider)? resolver,
  bool enableJson = true,
  bool enableJsonc = true,
  List<MonacoLspServerConfig> lspServers = const <MonacoLspServerConfig>[],
  MonacoLanguageServiceSet? services,
}) {
  final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
    options: MonacoLanguageRuntimeOptions(
      enableJson: enableJson,
      enableJsonc: enableJsonc,
      jsonDocumentSymbolLabel: jsonLabel,
      jsoncDocumentSymbolLabel: jsoncLabel,
      documentSymbolLabelResolver: resolver,
    ),
    services: services,
    lspServers: lspServers,
  );
  addTearDown(runtime.dispose);
  return runtime;
}

/// The non-empty outline groups the sticky model builder produces for
/// [controller] through [service], i.e. the `StickyOutlineGroup`s carrying
/// `provider.displayName ?? 'Unknown Outline Provider'`.
Future<List<StickyOutlineGroup>> _outlineGroups(
  DocumentSymbolService service,
  MonacoEditorController controller,
) async {
  final StickyModelFromOutlineProvider provider =
      StickyModelFromOutlineProvider(service: service, controller: controller);
  return provider.computeOutlineGroups(CancellationTokenSource().token);
}

void main() {
  group('MonacoLanguageServiceSet label resolver wiring', () {
    test(
      'a fresh service set passes the resolver to DocumentSymbolService',
      () {
        String? resolver(Object provider) => 'Extension Label';
        final MonacoLanguageServiceSet services = MonacoLanguageServiceSet(
          documentSymbolLabelResolver: resolver,
        );
        expect(services.documentSymbolLabelResolver, same(resolver));
        expect(services.documentSymbols.labelResolver, same(resolver));
      },
    );

    test(
      'no configured resolver leaves the document-symbol service hook null',
      () {
        final MonacoLanguageServiceSet services = MonacoLanguageServiceSet();
        expect(services.documentSymbolLabelResolver, isNull);
        expect(services.documentSymbols.labelResolver, isNull);
      },
    );

    test(
      'an adopted service without a resolver receives the configured hook',
      () {
        String? resolver(Object provider) => 'Extension Label';
        final DocumentSymbolService adopted = DocumentSymbolService();
        expect(adopted.labelResolver, isNull);
        final MonacoLanguageServiceSet services = MonacoLanguageServiceSet(
          documentSymbols: adopted,
          documentSymbolLabelResolver: resolver,
        );
        // The service object is adopted, not replaced.
        expect(services.documentSymbols, same(adopted));
        expect(adopted.labelResolver, same(resolver));
      },
    );

    test('an adopted service with its own resolver keeps it', () {
      String? ownResolver(Object provider) => 'Own Label';
      String? runtimeResolver(Object provider) => 'Runtime Label';
      final DocumentSymbolService adopted = DocumentSymbolService(
        null,
        null,
        ownResolver,
      );
      final MonacoLanguageServiceSet services = MonacoLanguageServiceSet(
        documentSymbols: adopted,
        documentSymbolLabelResolver: runtimeResolver,
      );
      expect(services.documentSymbols.labelResolver, same(ownResolver));

      final _LabelProvider provider = _LabelProvider();
      adopted.registerDocumentSymbolProvider(
        provider,
        selector: const LanguageSelector.language('dart'),
      );
      expect(
        adopted.orderedOutlineProviders('dart').single.displayName,
        'Own Label',
      );
    });
  });

  group('runtime options label resolver', () {
    test('the runtime installs its resolver on a fresh service set', () {
      String? resolver(Object provider) => 'Extension Label';
      final MonacoLanguageRuntime runtime = _runtime(
        resolver: resolver,
        enableJson: false,
        enableJsonc: false,
      );
      expect(runtime.services.documentSymbolLabelResolver, same(resolver));
      expect(runtime.services.documentSymbols.labelResolver, same(resolver));
    });

    test('the runtime installs its resolver on an adopted service set', () {
      String? resolver(Object provider) => 'Extension Label';
      final MonacoLanguageServiceSet services = MonacoLanguageServiceSet();
      expect(services.documentSymbols.labelResolver, isNull);
      final MonacoLanguageRuntime runtime = _runtime(
        resolver: resolver,
        enableJson: false,
        enableJsonc: false,
        services: services,
      );
      expect(runtime.services, same(services));
      expect(services.documentSymbols.labelResolver, same(resolver));
    });

    test('the runtime does not override an adopted service resolver', () {
      String? ownResolver(Object provider) => 'Own Label';
      String? runtimeResolver(Object provider) => 'Runtime Label';
      final DocumentSymbolService adopted = DocumentSymbolService(
        null,
        null,
        ownResolver,
      );
      final MonacoLanguageServiceSet services = MonacoLanguageServiceSet(
        documentSymbols: adopted,
      );
      _runtime(
        resolver: runtimeResolver,
        enableJson: false,
        enableJsonc: false,
        services: services,
      );
      expect(services.documentSymbols, same(adopted));
      expect(adopted.labelResolver, same(ownResolver));
    });

    test(
      'a resolver labels an extension-less provider in ordered providers and '
      'sticky groups',
      () async {
        final List<Object> seen = <Object>[];
        final MonacoLanguageRuntime runtime = _runtime(
          resolver: (Object provider) {
            seen.add(provider);
            return 'Dart Language Features';
          },
          enableJson: false,
          enableJsonc: false,
        );
        final _LabelProvider provider = _LabelProvider();
        runtime.services.documentSymbols.registerDocumentSymbolProvider(
          provider,
          selector: const LanguageSelector.language('dart'),
        );

        final List<OutlineProviderEntry> ordered = runtime
            .services
            .documentSymbols
            .orderedOutlineProviders('dart');
        expect(ordered, hasLength(1));
        expect(ordered.single.provider, same(provider));
        expect(ordered.single.displayName, 'Dart Language Features');

        final MonacoEditorController controller = _controller();
        final List<StickyOutlineGroup> groups = await _outlineGroups(
          runtime.services.documentSymbols,
          controller,
        );
        expect(groups, hasLength(1));
        expect(groups.single.displayName, 'Dart Language Features');
        expect(groups.single.label, 'Dart Language Features');
        // The resolver receives the provider object itself, like
        // `_extLabel(extension)` at registration time.
        expect(seen, everyElement(same(provider)));
        expect(seen, isNotEmpty);
      },
    );

    test(
      'the resolver also labels a legacy SymbolInformation provider',
      () async {
        final MonacoLanguageRuntime runtime = _runtime(
          resolver: (Object provider) => 'Flat Extension Label',
          enableJson: false,
          enableJsonc: false,
        );
        final _LabelInfoProvider flat = _LabelInfoProvider();
        runtime.services.documentSymbols.registerSymbolInformationProvider(
          flat,
          selector: const LanguageSelector.language('dart'),
        );

        final List<OutlineProviderEntry> ordered = runtime
            .services
            .documentSymbols
            .orderedOutlineProviders('dart');
        expect(ordered.single.isLegacy, isTrue);
        expect(ordered.single.displayName, 'Flat Extension Label');

        final List<StickyOutlineGroup> groups = await _outlineGroups(
          runtime.services.documentSymbols,
          _controller(),
        );
        expect(groups.single.displayName, 'Flat Extension Label');
      },
    );

    test('no resolver, no registration label and no displayName fall back to '
        'Unknown in sticky groups', () async {
      final MonacoLanguageRuntime runtime = _runtime(
        enableJson: false,
        enableJsonc: false,
      );
      final _LabelProvider provider = _LabelProvider();
      runtime.services.documentSymbols.registerDocumentSymbolProvider(
        provider,
        selector: const LanguageSelector.language('dart'),
      );
      expect(
        runtime.services.documentSymbols
            .orderedOutlineProviders('dart')
            .single
            .displayName,
        isNull,
      );
      final List<StickyOutlineGroup> groups = await _outlineGroups(
        runtime.services.documentSymbols,
        _controller(),
      );
      expect(groups.single.displayName, unknownOutlineProviderLabel);
      expect(groups.single.displayName, 'Unknown Outline Provider');
    });

    test(
      'an empty resolver label is kept verbatim, not treated as missing',
      () async {
        final MonacoLanguageRuntime runtime = _runtime(
          resolver: (Object provider) => '',
          enableJson: false,
          enableJsonc: false,
        );
        runtime.services.documentSymbols.registerDocumentSymbolProvider(
          _LabelProvider(displayName: 'Provider Label'),
          selector: const LanguageSelector.language('dart'),
        );
        expect(
          runtime.services.documentSymbols
              .orderedOutlineProviders('dart')
              .single
              .displayName,
          '',
        );
        final List<StickyOutlineGroup> groups = await _outlineGroups(
          runtime.services.documentSymbols,
          _controller(),
        );
        expect(groups.single.displayName, '');
      },
    );

    test(
      'a null resolver return falls through to the provider displayName',
      () async {
        final MonacoLanguageRuntime runtime = _runtime(
          resolver: (Object provider) => null,
          enableJson: false,
          enableJsonc: false,
        );
        runtime.services.documentSymbols.registerDocumentSymbolProvider(
          _LabelProvider(displayName: 'Provider Label'),
          selector: const LanguageSelector.language('dart'),
        );
        expect(
          runtime.services.documentSymbols
              .orderedOutlineProviders('dart')
              .single
              .displayName,
          'Provider Label',
        );
        final List<StickyOutlineGroup> groups = await _outlineGroups(
          runtime.services.documentSymbols,
          _controller(),
        );
        expect(groups.single.displayName, 'Provider Label');
      },
    );

    test('a non-empty registration label wins over the resolver', () async {
      final MonacoLanguageRuntime runtime = _runtime(
        resolver: (Object provider) => 'Extension Label',
        enableJson: false,
        enableJsonc: false,
      );
      runtime.services.documentSymbols.registerDocumentSymbolProvider(
        _LabelProvider(displayName: 'Provider Label'),
        selector: const LanguageSelector.language('dart'),
        label: 'Registered Label',
      );
      expect(
        runtime.services.documentSymbols
            .orderedOutlineProviders('dart')
            .single
            .displayName,
        'Registered Label',
      );
      final List<StickyOutlineGroup> groups = await _outlineGroups(
        runtime.services.documentSymbols,
        _controller(),
      );
      expect(groups.single.displayName, 'Registered Label');
    });

    test(
      'an empty registration label falls through like `||` to the resolver',
      () async {
        final MonacoLanguageRuntime runtime = _runtime(
          resolver: (Object provider) => 'Extension Label',
          enableJson: false,
          enableJsonc: false,
        );
        runtime.services.documentSymbols.registerDocumentSymbolProvider(
          _LabelProvider(),
          selector: const LanguageSelector.language('dart'),
          label: '',
        );
        expect(
          runtime.services.documentSymbols
              .orderedOutlineProviders('dart')
              .single
              .displayName,
          'Extension Label',
        );
      },
    );
  });

  group('JSON built-in labels through the runtime', () {
    test('default JSON/JSONC providers stay label-less and sticky groups use '
        'Unknown', () async {
      final MonacoLanguageRuntime runtime = _runtime();
      for (final String languageId in <String>['json', 'jsonc']) {
        final JsonLanguageMode mode = languageId == 'json'
            ? runtime.jsonMode!
            : runtime.jsoncMode!;
        final List<OutlineProviderEntry> ordered = runtime
            .services
            .documentSymbols
            .orderedOutlineProviders(languageId);
        expect(ordered, hasLength(1));
        expect(ordered.single.displayName, isNull);
        expect(mode.documentSymbolProvider.displayName, isNull);
        final List<StickyOutlineGroup> groups = await _outlineGroups(
          runtime.services.documentSymbols,
          _controller(languageId: languageId, text: _jsonText),
        );
        expect(groups, hasLength(1));
        expect(groups.single.displayName, unknownOutlineProviderLabel);
      }
    });

    test(
      'jsonDocumentSymbolLabel is stored on the JSON provider, registered and '
      'propagated into sticky groups',
      () async {
        final MonacoLanguageRuntime runtime = _runtime(
          jsonLabel: 'JSON Language Features',
        );
        final JsonLanguageMode jsonMode = runtime.jsonMode!;
        expect(
          jsonMode.documentSymbolProvider.displayName,
          'JSON Language Features',
        );
        expect(
          runtime.services.documentSymbols.registry
              .orderedEntriesFor('json')
              .single
              .label,
          'JSON Language Features',
        );
        expect(
          runtime.services.documentSymbols
              .orderedOutlineProviders('json')
              .single
              .displayName,
          'JSON Language Features',
        );
        final List<StickyOutlineGroup> groups = await _outlineGroups(
          runtime.services.documentSymbols,
          _controller(languageId: 'json', text: _jsonText),
        );
        expect(groups.map((StickyOutlineGroup g) => g.displayName), <String>[
          'JSON Language Features',
        ]);
        // The jsonc mode is configured independently and stays label-less.
        expect(runtime.jsoncMode!.documentSymbolProvider.displayName, isNull);
        expect(
          runtime.services.documentSymbols
              .orderedOutlineProviders('jsonc')
              .single
              .displayName,
          isNull,
        );
      },
    );

    test(
      'jsoncDocumentSymbolLabel applies to the jsonc provider only',
      () async {
        final MonacoLanguageRuntime runtime = _runtime(
          jsoncLabel: 'JSONC Language Features',
        );
        expect(
          runtime.jsoncMode!.documentSymbolProvider.displayName,
          'JSONC Language Features',
        );
        expect(
          runtime.services.documentSymbols
              .orderedOutlineProviders('jsonc')
              .single
              .displayName,
          'JSONC Language Features',
        );
        final List<StickyOutlineGroup> groups = await _outlineGroups(
          runtime.services.documentSymbols,
          _controller(languageId: 'jsonc', text: _jsonText),
        );
        expect(groups.single.displayName, 'JSONC Language Features');
        expect(runtime.jsonMode!.documentSymbolProvider.displayName, isNull);
        expect(
          runtime.services.documentSymbols
              .orderedOutlineProviders('json')
              .single
              .displayName,
          isNull,
        );
      },
    );

    test('an empty jsonDocumentSymbolLabel is kept verbatim', () async {
      final MonacoLanguageRuntime runtime = _runtime(jsonLabel: '');
      expect(runtime.jsonMode!.documentSymbolProvider.displayName, '');
      expect(
        runtime.services.documentSymbols
            .orderedOutlineProviders('json')
            .single
            .displayName,
        '',
        reason: 'an empty displayName stays empty (outlineModel.ts:204)',
      );
      final List<StickyOutlineGroup> groups = await _outlineGroups(
        runtime.services.documentSymbols,
        _controller(languageId: 'json', text: _jsonText),
      );
      expect(groups.single.displayName, '');
    });

    test('the runtime resolver labels the JSON provider when no explicit label '
        'is configured', () async {
      final MonacoLanguageRuntime runtime = _runtime(
        resolver: (Object provider) => provider is JsonDocumentSymbolProvider
            ? 'JSON Extension Label'
            : null,
      );
      expect(
        runtime.jsonMode!.documentSymbolProvider.displayName,
        isNull,
        reason: 'the extension hook is stored on the service, not the mode',
      );
      expect(
        runtime.services.documentSymbols
            .orderedOutlineProviders('json')
            .single
            .displayName,
        'JSON Extension Label',
      );
      expect(
        runtime.services.documentSymbols
            .orderedOutlineProviders('jsonc')
            .single
            .displayName,
        'JSON Extension Label',
      );
      final List<StickyOutlineGroup> groups = await _outlineGroups(
        runtime.services.documentSymbols,
        _controller(languageId: 'json', text: _jsonText),
      );
      expect(groups.single.displayName, 'JSON Extension Label');
    });

    test('a configured JSON label wins over the runtime resolver', () async {
      final MonacoLanguageRuntime runtime = _runtime(
        jsonLabel: 'Configured JSON',
        resolver: (Object provider) => 'Resolver JSON',
      );
      expect(
        runtime.services.documentSymbols
            .orderedOutlineProviders('json')
            .single
            .displayName,
        'Configured JSON',
      );
    });
  });

  group('LSP labels through the runtime', () {
    test('MonacoLspServerConfig.documentSymbolLabel reaches the feature, '
        'registration, ordered providers and sticky groups', () async {
      final _LspLabelEnv env = _LspLabelEnv(
        label: 'Dart Language Features',
        resolver: (Object provider) => 'Resolver Label',
      );
      addTearDown(env.dispose);
      final MonacoLspClientHandle handle = await env.start();

      expect(
        handle.features.documentSymbolDisplayName,
        'Dart Language Features',
      );
      expect(
        handle.features.documentSymbols.displayName,
        'Dart Language Features',
      );
      expect(handle.binding.documentSymbolLabel, 'Dart Language Features');
      expect(
        env.runtime.services.documentSymbols.registry
            .orderedEntriesFor('dart')
            .single
            .label,
        'Dart Language Features',
      );
      expect(
        env.runtime.services.documentSymbols
            .orderedOutlineProviders('dart')
            .single
            .displayName,
        'Dart Language Features',
      );
      final List<StickyOutlineGroup> groups = await _outlineGroups(
        env.runtime.services.documentSymbols,
        env.controller,
      );
      expect(groups.single.displayName, 'Dart Language Features');
      expect(groups.single.id, 'root/provider_0');
    });

    test(
      'an LSP server without a label uses Unknown as the outline group label',
      () async {
        final _LspLabelEnv env = _LspLabelEnv();
        addTearDown(env.dispose);
        final MonacoLspClientHandle handle = await env.start();

        expect(handle.features.documentSymbolDisplayName, isNull);
        expect(handle.features.documentSymbols.displayName, isNull);
        expect(handle.binding.documentSymbolLabel, isNull);
        expect(
          env.runtime.services.documentSymbols
              .orderedOutlineProviders('dart')
              .single
              .displayName,
          isNull,
        );
        final List<StickyOutlineGroup> groups = await _outlineGroups(
          env.runtime.services.documentSymbols,
          env.controller,
        );
        expect(groups.single.displayName, unknownOutlineProviderLabel);
      },
    );

    test('an empty LSP documentSymbolLabel is kept verbatim', () async {
      final _LspLabelEnv env = _LspLabelEnv(label: '');
      addTearDown(env.dispose);
      final MonacoLspClientHandle handle = await env.start();

      expect(handle.features.documentSymbolDisplayName, '');
      expect(handle.binding.documentSymbolLabel, '');
      expect(
        env.runtime.services.documentSymbols
            .orderedOutlineProviders('dart')
            .single
            .displayName,
        '',
      );
      final List<StickyOutlineGroup> groups = await _outlineGroups(
        env.runtime.services.documentSymbols,
        env.controller,
      );
      expect(groups.single.displayName, '');
    });

    test(
      'the runtime resolver labels an LSP provider with no configured label',
      () async {
        final _LspLabelEnv env = _LspLabelEnv(
          resolver: (Object provider) =>
              provider is LspDocumentSymbolProvider ? 'Server Extension' : null,
        );
        addTearDown(env.dispose);
        final MonacoLspClientHandle handle = await env.start();

        // The LSP protocol carries no label; the host extension hook is the
        // registration-time `_extLabel(extension)` source here.
        expect(handle.features.documentSymbolDisplayName, isNull);
        expect(
          env.runtime.services.documentSymbols
              .orderedOutlineProviders('dart')
              .single
              .displayName,
          'Server Extension',
        );
        final List<StickyOutlineGroup> groups = await _outlineGroups(
          env.runtime.services.documentSymbols,
          env.controller,
        );
        expect(groups.single.displayName, 'Server Extension');
      },
    );

    test('an externally attached client accepts documentSymbolLabel through '
        'attachLspClient', () async {
      final _LspLabelEnv env = _LspLabelEnv(
        external: true,
        label: 'External Dart Extension',
      );
      addTearDown(env.dispose);
      final MonacoLspClientHandle handle = await env.start();

      expect(handle.id, 'external-lsp');
      expect(
        handle.features.documentSymbolDisplayName,
        'External Dart Extension',
      );
      expect(
        env.runtime.services.documentSymbols
            .orderedOutlineProviders('dart')
            .single
            .displayName,
        'External Dart Extension',
      );
      final List<StickyOutlineGroup> groups = await _outlineGroups(
        env.runtime.services.documentSymbols,
        env.controller,
      );
      expect(groups.single.displayName, 'External Dart Extension');
    });
  });
}

/// Runtime + fake LSP server fixture for the label tests, using either the
/// declarative `lspServers` config or an external `attachLspClient` client.
class _LspLabelEnv {
  _LspLabelEnv({this.label, this.resolver, this.external = false}) {
    harness = FakeLspServerHarness(
      capabilities: allFeatureCapabilities(),
      customize: registerDefaultBridgeHandlers,
    );
    final MonacoLanguageRuntimeOptions options = MonacoLanguageRuntimeOptions(
      enableJson: false,
      enableJsonc: false,
      documentSymbolLabelResolver: resolver,
    );
    if (external) {
      client = LspClient(
        id: 'external-lsp',
        createTransport: harness.createTransport,
        restartPolicy: const LspRestartPolicy.disabled(),
        initializeTimeout: const Duration(seconds: 2),
        shutdownTimeout: const Duration(seconds: 2),
        defaultRequestTimeout: const Duration(seconds: 2),
      );
      runtime = MonacoLanguageRuntime(options: options);
      runtime.attachLspClient(
        client!,
        languageIds: const <String>{'dart'},
        documentSymbolLabel: label,
      );
    } else {
      runtime = MonacoLanguageRuntime(
        options: options,
        lspServers: <MonacoLspServerConfig>[
          MonacoLspServerConfig(
            id: 'dart-server',
            createTransport: harness.createTransport,
            languageIds: const <String>{'dart'},
            restartPolicy: const LspRestartPolicy.disabled(),
            documentSymbolLabel: label,
          ),
        ],
      );
    }
    controller = runtime.createController(text: _dartText, languageId: 'dart');
  }

  final String? label;
  final String? Function(Object provider)? resolver;
  final bool external;

  late final FakeLspServerHarness harness;
  late final MonacoLanguageRuntime runtime;
  late final MonacoEditorController controller;
  LspClient? client;

  Future<MonacoLspClientHandle> start() async {
    await runtime.startLsp();
    final MonacoLspClientHandle handle = runtime.lspClient(
      external ? 'external-lsp' : 'dart-server',
    )!;
    await waitFor(
      () => handle.binding.isRegistered,
      description: 'LSP providers registered after initialize',
    );
    return handle;
  }

  Future<void> dispose() async {
    await runtime.dispose();
    if (external) await client?.dispose();
    controller.dispose();
    await harness.closeAll();
  }
}
