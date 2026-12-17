// Registration/lifecycle tests for the extended services: code lens, inlay
// hints, semantic tokens (full + range), document colors, linked editing and
// workspace symbols register only for advertised capabilities, work through the
// existing services, and unregister on shutdown.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/document_range_semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/linked_editing.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_symbol.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'support/lsp_language_test_support.dart';
import 'support/lsp_test_utils.dart';

CancellationToken liveToken() => CancellationTokenSource().token;

MonacoEditorController _controllerFor(Document model) =>
    MonacoEditorController(model: model, languageId: 'dart');

/// Extended service set + binding, attached to an already-started fixture.
class _ExtendedBinding {
  _ExtendedBinding(this.fixture, {bool requireServerCapability = true}) {
    services = LspLanguageServiceSet(
      codeLenses: codeLenses,
      inlayHints: inlayHints,
      semanticTokens: semanticTokens,
      rangeSemanticTokens: rangeSemanticTokens,
      documentColors: documentColors,
      linkedEditing: linkedEditing,
      workspaceSymbols: workspaceSymbols,
    );
    binding = LspLanguageFeatureBinding(
      features: fixture.features,
      services: services,
      requireServerCapability: requireServerCapability,
    );
    binding.attach();
  }

  final BridgeFixture fixture;
  late final LspLanguageServiceSet services;
  late final LspLanguageFeatureBinding binding;

  final CodeLensService codeLenses = CodeLensService();
  final InlayHintService inlayHints = InlayHintService();
  final SemanticTokensService semanticTokens = SemanticTokensService();
  final DocumentRangeSemanticTokensService rangeSemanticTokens =
      DocumentRangeSemanticTokensService();
  final DocumentColorService documentColors = DocumentColorService();
  final LinkedEditingRangeService linkedEditing = LinkedEditingRangeService();
  final WorkspaceSymbolService workspaceSymbols = WorkspaceSymbolService();

  Future<void> dispose() async {
    binding.detach();
    await fixture.dispose();
  }
}

void main() {
  group('extended service registration', () {
    test('registers all advertised features and works through each service', () async {
      final BridgeFixture fixture = await startBridge();
      final _ExtendedBinding m = _ExtendedBinding(fixture);
      addTearDown(m.dispose);
      final MonacoEditorController controller = _controllerFor(
        fixture.document,
      );
      addTearDown(controller.dispose);

      expect(
        m.binding.registrationCount,
        7,
        reason:
            'code lens, inlay hints, semantic tokens, range tokens, '
            'colors, linked editing, workspace symbols',
      );
      for (final String language in <String>['dart']) {
        expect(m.codeLenses.registry.hasProvidersFor(language), isTrue);
        expect(m.inlayHints.registry.hasProvidersFor(language), isTrue);
        expect(m.semanticTokens.registry.hasProvidersFor(language), isTrue);
        expect(
          m.rangeSemanticTokens.registry.hasProvidersFor(language),
          isTrue,
        );
        expect(m.documentColors.registry.hasProvidersFor(language), isTrue);
        expect(m.linkedEditing.registry.hasProvidersFor(language), isTrue);
        expect(m.workspaceSymbols.registry.hasProvidersFor(language), isTrue);
      }
      expect(
        m.codeLenses.registry.providersFor('dart').single,
        isA<LspCodeLensProvider>(),
      );
      expect(
        m.semanticTokens.registry.providersFor('dart').single,
        isA<LspSemanticTokensProvider>(),
      );

      // Code lens through CodeLensService: provide + resolve unresolved lenses.
      final List<MonacoCodeLens> lenses = await m.codeLenses.provideCodeLenses(
        controller: controller,
        token: liveToken(),
      );
      expect(lenses, hasLength(2));
      expect(lenses[0].command!.id, 'tool.run');
      expect(lenses[1].command, isNull);
      final List<MonacoCodeLens> resolved = await m.codeLenses
          .resolveCodeLenses(
            controller: controller,
            lenses: lenses,
            token: liveToken(),
          );
      expect(resolved, hasLength(2));
      expect(resolved[1].command!.id, 'tool.resolved');
      expect(resolved[1].command!.arguments, <Object?>['lens', 2]);
      expect(fixture.server.requestsFor('codeLens/resolve'), hasLength(1));

      // Inlay hints through InlayHintService.
      final List<MonacoInlayHint> hints = await m.inlayHints.provideHints(
        controller: controller,
        range: Range(1, 1, 2, 1),
        token: liveToken(),
      );
      expect(hints, hasLength(2));
      expect(hints[0].label, 'int');
      expect(hints[1].label, 'name:');

      // Semantic tokens + legend through the existing services.
      final SemanticTokens? tokens = await m.semanticTokens.provideTokens(
        controller: controller,
        token: liveToken(),
      );
      expect(tokens!.data, hasLength(3));
      expect(tokens.data[0].tokenType, 'namespace');
      expect(
        m.semanticTokens.registry.providersFor('dart').single,
        isA<SemanticTokensProvider>(),
      );

      final SemanticTokensLegend? rangeLegend = m.rangeSemanticTokens.legendFor(
        controller: controller,
      );
      expect(rangeLegend, isNotNull);
      expect(rangeLegend!.tokenTypes, semanticTokenTypes);
      final SemanticTokens? rangeTokens = await m.rangeSemanticTokens
          .provideTokens(
            controller: controller,
            range: Range(1, 1, 2, 1),
            token: liveToken(),
          );
      expect(rangeTokens!.data.single.tokenType, 'namespace');

      // Document colors.
      final List<MonacoColorInformation> colors = await m.documentColors
          .provideColors(controller: controller, token: liveToken());
      expect(colors.single.color, const MonacoColor(0xFFFF8000));

      // Linked editing ranges.
      final LinkedEditingRanges? ranges = await m.linkedEditing.provideRanges(
        controller: controller,
        position: const Position(1, 7),
        token: liveToken(),
      );
      expect(ranges!.ranges, hasLength(2));
      expect(ranges.wordPatternSource, '[A-Za-z]+');

      // Workspace symbols (the service is per-language, query only).
      final List<WorkspaceSymbol> symbols = await m.workspaceSymbols
          .provideSymbols(
            controller: controller,
            query: 'main',
            token: liveToken(),
          );
      expect(symbols, hasLength(2));
      // Upstream `getWorkspaceSymbols` de-duplicates with
      // `groupBy(all, compareItems)`; `groupBy` sorts by the comparator
      // (name, kind, uri, range, resolve, container) before grouping, so the
      // result is name-ordered rather than provider-ordered.
      expect(
        symbols.map((WorkspaceSymbol symbol) => symbol.name).toSet(),
        <String>{'main', 'Other'},
      );

      // Unregister on shutdown: no provider remains for any new service.
      await fixture.client.shutdown();
      await pumpLsp();
      await waitFor(
        () => !m.binding.isRegistered,
        description: 'binding unregisters after shutdown',
      );
      expect(m.binding.registrationCount, 0);
      expect(m.codeLenses.registry.hasProvidersFor('dart'), isFalse);
      expect(m.inlayHints.registry.hasProvidersFor('dart'), isFalse);
      expect(m.semanticTokens.registry.hasProvidersFor('dart'), isFalse);
      expect(m.rangeSemanticTokens.registry.hasProvidersFor('dart'), isFalse);
      expect(m.documentColors.registry.hasProvidersFor('dart'), isFalse);
      expect(m.linkedEditing.registry.hasProvidersFor('dart'), isFalse);
      expect(m.workspaceSymbols.registry.hasProvidersFor('dart'), isFalse);
    });

    test(
      'capability gating: only advertised extended features register',
      () async {
        final Map<String, Object?> capabilities = <String, Object?>{
          'textDocumentSync': 2,
          'codeLensProvider': true,
          'colorProvider': true,
        };
        final BridgeFixture fixture = await startBridge(
          capabilities: capabilities,
          registerHandlers: false,
        );
        final _ExtendedBinding m = _ExtendedBinding(fixture);
        addTearDown(m.dispose);
        final MonacoEditorController controller = _controllerFor(
          fixture.document,
        );
        addTearDown(controller.dispose);

        expect(m.binding.registrationCount, 2);
        expect(m.codeLenses.registry.hasProvidersFor('dart'), isTrue);
        expect(m.documentColors.registry.hasProvidersFor('dart'), isTrue);
        expect(m.inlayHints.registry.hasProvidersFor('dart'), isFalse);
        expect(m.semanticTokens.registry.hasProvidersFor('dart'), isFalse);
        expect(m.rangeSemanticTokens.registry.hasProvidersFor('dart'), isFalse);
        expect(m.linkedEditing.registry.hasProvidersFor('dart'), isFalse);
        expect(m.workspaceSymbols.registry.hasProvidersFor('dart'), isFalse);
      },
    );

    test(
      'requireServerCapability: false registers even without capabilities, '
      'but provider-level gating still prevents unadvertised requests',
      () async {
        final BridgeFixture fixture = await startBridge(
          capabilities: <String, Object?>{'textDocumentSync': 2},
          registerHandlers: false,
        );
        final _ExtendedBinding m = _ExtendedBinding(
          fixture,
          requireServerCapability: false,
        );
        addTearDown(m.dispose);
        final MonacoEditorController controller = _controllerFor(
          fixture.document,
        );
        addTearDown(controller.dispose);

        expect(m.binding.registrationCount, 7);
        expect(m.semanticTokens.registry.hasProvidersFor('dart'), isTrue);

        // Registered providers still gate on the server capability: no request.
        expect(
          await m.semanticTokens.provideTokens(
            controller: controller,
            token: liveToken(),
          ),
          isNull,
        );
        expect(
          await m.codeLenses.provideCodeLenses(
            controller: controller,
            token: liveToken(),
          ),
          isEmpty,
        );
        expect(
          await m.inlayHints.provideHints(
            controller: controller,
            range: Range(1, 1, 2, 1),
            token: liveToken(),
          ),
          isEmpty,
        );
        expect(
          await m.documentColors.provideColors(
            controller: controller,
            token: liveToken(),
          ),
          isEmpty,
        );
        expect(
          await m.linkedEditing.provideRanges(
            controller: controller,
            position: const Position(1, 7),
            token: liveToken(),
          ),
          isNull,
        );
        expect(
          await m.workspaceSymbols.provideSymbols(
            controller: controller,
            query: 'x',
            token: liveToken(),
          ),
          isEmpty,
        );
        expect(fixture.server.requestsFor('textDocument/codeLens'), isEmpty);
        expect(fixture.server.requestsFor('textDocument/inlayHint'), isEmpty);
        expect(
          fixture.server.requestsFor('textDocument/semanticTokens/full'),
          isEmpty,
        );
        expect(
          fixture.server.requestsFor('textDocument/documentColor'),
          isEmpty,
        );
        expect(
          fixture.server.requestsFor('textDocument/linkedEditingRange'),
          isEmpty,
        );
        expect(fixture.server.requestsFor('workspace/symbol'), isEmpty);
      },
    );
  });
}
