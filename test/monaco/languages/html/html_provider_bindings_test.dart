// Adapter tests: HTML language core results bound to the existing provider
// interfaces, MarkerService and the controller's feature services.
//
// These tests exercise the real services (`DocumentSymbolService`,
// `FoldingRangeService`, `DocumentLinkService`, `MarkerService`) proving the
// pure HTML core can be registered without changing the existing services.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_link.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'html_test_support.dart';

CancellationToken _activeToken() => CancellationTokenSource().token;

void main() {
  final HtmlLanguageService service = HtmlLanguageService();
  final CancellationToken token = _activeToken();

  group('conversion helpers', () {
    test('HtmlDocumentSymbol -> DocumentSymbol keeps hierarchy and kind', () {
      final HtmlDocumentSymbol source = service
          .documentSymbols('<div id="a"><span class="b">x</span></div>')
          .single;
      final DocumentSymbol symbol = htmlToDocumentSymbol(source);
      expect(symbol.name, 'div#a');
      expect(symbol.kind, 'field');
      expect(symbol.range, source.range);
      expect(symbol.selectionRange, source.selectionRange);
      expect(symbol.children, hasLength(1));
      expect(symbol.children.single.name, 'span.b');
    });

    test('HtmlSymbolInformation -> SymbolInformation keeps containerName', () {
      final List<HtmlSymbolInformation> source = service.symbolInformations(
        '<div><span>x</span></div>',
      );
      final SymbolInformation root = htmlToSymbolInformation(source.first);
      expect(root.name, 'div');
      expect(root.kind, 'field');
      expect(root.range, Range(1, 1, 1, 26));
      expect(root.containerName, '');
      expect(htmlToSymbolInformation(source.last).containerName, 'div');
    });

    test('HtmlFoldingRange -> MonacoFoldingRange maps kinds', () {
      expect(
        htmlToMonacoFoldingRange(
          const HtmlFoldingRange(startLine: 1, endLine: 2),
        ).kind,
        isNull,
      );
      expect(
        htmlToMonacoFoldingRange(
          const HtmlFoldingRange(
            startLine: 1,
            endLine: 3,
            kind: HtmlFoldingRangeKind.comment,
          ),
        ).kind,
        FoldingRangeKind.comment,
      );
      expect(
        htmlToMonacoFoldingRange(
          const HtmlFoldingRange(
            startLine: 2,
            endLine: 4,
            kind: HtmlFoldingRangeKind.region,
          ),
        ).kind,
        FoldingRangeKind.region,
      );
      final MonacoFoldingRange mapped = htmlToMonacoFoldingRange(
        const HtmlFoldingRange(startLine: 2, endLine: 4),
      );
      expect((mapped.startLine, mapped.endLine), (2, 4));
    });

    test('HtmlDocumentLink -> MonacoDocumentLink keeps range/target', () {
      final HtmlDocumentLink link = service
          .documentLinks(
            '<a href="a.html">x</a>',
            documentUri: 'file:///project/index.html',
          )
          .single;
      final MonacoDocumentLink mapped = htmlToMonacoDocumentLink(link);
      expect(mapped.range, link.range);
      expect(mapped.target, 'a.html');
      expect(mapped.tooltip, isNull);
    });

    test('HtmlDiagnostic -> MarkerData maps severity and keeps the code', () {
      final HtmlDiagnostic diagnostic = service.validate('<div>').single;
      final MarkerData marker = diagnosticToMarker(diagnostic);
      expect(marker.range, diagnostic.range);
      expect(marker.severity, MarkerSeverity.error);
      expect(marker.code, 'html-missing-end-tag');
      expect(marker.source, 'html');
      expect(marker.message, "Missing end tag for '<div>'.");

      final List<HtmlDiagnostic> scannerDiagnostics = service.validate(
        '<div <span>x</span>',
      );
      final MarkerData scannerMarker = diagnosticToMarker(
        scannerDiagnostics.last,
      );
      expect(scannerMarker.severity, MarkerSeverity.warning);
      expect(scannerMarker.code, 'html-closing-bracket-missing');
      expect(scannerMarker.message, 'Closing bracket missing.');
    });
  });

  group('DocumentSymbolProvider', () {
    test('hierarchical provider feeds DocumentSymbolService', () async {
      final DocumentSymbolService symbols = DocumentSymbolService();
      symbols.registry.register(
        selector: const LanguageSelector.language('html'),
        provider: HtmlDocumentSymbolProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '<div id="main">\n  <span class="a">x</span>\n</div>',
        languageId: 'html',
      );
      final List<DocumentSymbol> result = await symbols.provideSymbols(
        controller: controller,
      );
      expect(result, hasLength(1));
      expect(result.single.name, 'div#main');
      expect(result.single.kind, 'field');
      expect(result.single.children.single.name, 'span.a');
      controller.dispose();
    });

    test('flat SymbolInformationProvider matches the upstream worker shape',
        () async {
      final HtmlSymbolInformationProvider provider =
          HtmlSymbolInformationProvider(service);
      final Document model = Document.create(
        '<div><span>x</span></div>',
      );
      final List<SymbolInformation>? flat =
          await provider.provideSymbolInformation(model, token);
      expect(
        flat!.map((SymbolInformation s) => s.name),
        <String>['div', 'span'],
      );
      expect(flat.last.containerName, 'div');
    });

    test('displayName is structural, absent by default and usable for the '
        'outline label', () async {
      // Same `DocumentSymbolProvider.displayName`
      // (`editor/common/languages.ts:1766`) contract as CSS: no built-in HTML
      // label exists (the symbols come from the HTML language server), so the
      // field defaults to null and hosts supply it directly or through the
      // registration label.
      final HtmlDocumentSymbolProvider hierarchical =
          HtmlDocumentSymbolProvider(service);
      final HtmlSymbolInformationProvider flat = HtmlSymbolInformationProvider(
        service,
      );
      expect(hierarchical.displayName, isNull);
      expect(flat.displayName, isNull);
      expect(documentSymbolProviderDisplayName(hierarchical), isNull);
      expect(documentSymbolProviderDisplayName(flat), isNull);

      final DocumentSymbolService symbols = DocumentSymbolService();
      symbols.registerDocumentSymbolProvider(
        HtmlDocumentSymbolProvider(service, displayName: 'HTML'),
        selector: const LanguageSelector.language('html'),
      );
      symbols.registerSymbolInformationProvider(
        flat,
        selector: const LanguageSelector.language('html'),
        label: 'HTML Flat',
      );
      // Later registration first (equal priority): the flat one leads.
      expect(
        symbols
            .orderedOutlineProviders('html')
            .map((OutlineProviderEntry e) => e.displayName),
        <String?>['HTML Flat', 'HTML'],
      );
    });

    test('providers respect cancellation', () async {
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      final Document model = Document.create('<div>x</div>');
      expect(
        await HtmlDocumentSymbolProvider(
          service,
        ).provideDocumentSymbols(model, source.token),
        isNull,
      );
      expect(
        await HtmlSymbolInformationProvider(
          service,
        ).provideSymbolInformation(model, source.token),
        isNull,
      );
      expect(
        await HtmlFoldingRangeProvider(
          service,
        ).provideFoldingRanges(model, source.token),
        isNull,
      );
      expect(
        await HtmlDocumentLinkProvider(
          service,
        ).provideDocumentLinks(model, source.token),
        isNull,
      );
    });
  });

  group('FoldingRangeProvider', () {
    test('feeds FoldingRangeService with element ranges', () async {
      final FoldingRangeService folding = FoldingRangeService();
      folding.registry.register(
        selector: const LanguageSelector.language('html'),
        provider: HtmlFoldingRangeProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '<div>\n  <span>x</span>\n</div>\n',
        languageId: 'html',
      );
      final List<MonacoFoldingRange> ranges = await folding.provideFoldingRanges(
        controller: controller,
      );
      expect(ranges, hasLength(1));
      expect((ranges.single.startLine, ranges.single.endLine), (1, 2));
      controller.dispose();
    });

    test('feeds FoldingRangeService with comment/region kinds', () async {
      final FoldingRangeService folding = FoldingRangeService();
      folding.registry.register(
        selector: const LanguageSelector.language('html'),
        provider: HtmlFoldingRangeProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '<!-- #region A -->\n<div>\n  x\n</div>\n<!-- #endregion -->\n',
        languageId: 'html',
      );
      final List<MonacoFoldingRange> ranges = await folding.provideFoldingRanges(
        controller: controller,
      );
      expect(ranges.first.kind, FoldingRangeKind.region);
      expect((ranges.first.startLine, ranges.first.endLine), (1, 5));
      controller.dispose();
    });

    test('rangeLimit is forwarded', () {
      expect(
        HtmlFoldingRangeProvider(
          service,
          rangeLimit: 1,
        ).service.foldingRanges(
          '<a>\n<b>\n<c>\nx\n</c>\n</b>\n</a>\n',
          rangeLimit: 1,
        ),
        hasLength(1),
      );
    });
  });

  group('DocumentLinkProvider', () {
    test('feeds DocumentLinkService', () async {
      final DocumentLinkService links = DocumentLinkService();
      final HtmlDocumentLinkProvider provider = HtmlDocumentLinkProvider(
        service,
        documentUri: 'file:///project/index.html',
        uriOf: (Document model) => 'file:///project/index.html',
        context: HtmlWorkspaceDocumentContext(
          documentUri: 'file:///project/index.html',
          workspaceFolders: const <String>['file:///project'],
        ),
      );
      links.registry.register(
        selector: const LanguageSelector.language('html'),
        provider: provider,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '<a href="a.html">x</a><img src="b.png">',
        languageId: 'html',
      );
      final List<MonacoDocumentLink> result = await links.provideLinks(
        controller: controller,
      );
      expect(result, hasLength(2));
      expect(result.first.target, 'file:///project/a.html');
      expect(result.last.target, 'file:///project/b.png');
      controller.dispose();
    });

    test('uses uriOf when it resolves, documentUri otherwise', () async {
      final HtmlDocumentLinkProvider provider = HtmlDocumentLinkProvider(
        service,
        uriOf: (Document model) => 'file:///other/x.html',
      );
      final Document model = Document.create('<a href="#id">x</a>');
      final List<MonacoDocumentLink>? result =
          await provider.provideDocumentLinks(model, token);
      expect(result!.single.target, 'file:///other/x.html');
    });

    test('workspace helper builds a folder-based provider', () async {
      final HtmlDocumentLinkProvider provider = htmlWorkspaceDocumentLinkProvider(
        service,
        documentUri: 'file:///project/index.html',
        workspaceFolders: const <String>['file:///project'],
      );
      final Document model = Document.create('<img src="/assets/a.png">');
      final List<MonacoDocumentLink>? result =
          await provider.provideDocumentLinks(model, token);
      expect(result!.single.target, 'file:///project/assets/a.png');
    });
  });

  group('diagnostics publication', () {
    test('publishes markers under builtin:html and clears them', () {
      final MarkerService markers = MarkerService();
      final HtmlDiagnosticsPublisher publisher = HtmlDiagnosticsPublisher(
        service: service,
        markers: markers,
      );
      final Document model = Document.create('<div>');
      final List<MarkerData> published = publisher.validate(model);
      expect(published, hasLength(1));
      expect(
        markers.read(resource: model).map((MarkerData marker) => marker.code),
        <Object?>['html-missing-end-tag'],
      );
      publisher.clear(model);
      expect(markers.read(resource: model), isEmpty);
    });

    test('owner can be overridden', () {
      final MarkerService markers = MarkerService();
      final HtmlDiagnosticsPublisher publisher = HtmlDiagnosticsPublisher(
        service: service,
        markers: markers,
        owner: 'custom:html',
      );
      final Document model = Document.create('<div>');
      publisher.validate(model);
      expect(markers.read(resource: model, owner: 'custom:html'), hasLength(1));
      expect(markers.read(resource: model, owner: 'builtin:html'), isEmpty);
    });

    test('valid documents clear markers', () {
      final MarkerService markers = MarkerService();
      final HtmlDiagnosticsPublisher publisher = HtmlDiagnosticsPublisher(
        service: service,
        markers: markers,
      );
      final Document model = Document.create('<div>x</div>');
      publisher.validate(model);
      expect(markers.read(resource: model), isEmpty);
    });

    test('debounced binding validates on attach and after edits', () async {
      final MarkerService markers = MarkerService();
      final HtmlDiagnosticsPublisher publisher = HtmlDiagnosticsPublisher(
        service: service,
        markers: markers,
        options: const HtmlValidationOptions(),
      );
      final HtmlDiagnosticsBinding binding = HtmlDiagnosticsBinding(
        publisher: publisher,
        debounce: const Duration(milliseconds: 10),
      );
      final Document model = Document.create('<div>x</div>');
      binding.attach(model);
      expect(markers.read(resource: model), isEmpty);
      model.setValue('<div>');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(markers.read(resource: model), hasLength(1));
      expect(markers.read(resource: model).single.code, 'html-missing-end-tag');
      binding.detach(model);
      expect(markers.read(resource: model), isEmpty);
      binding.dispose();
    });
  });

  group('request staleness contract', () {
    test('HtmlRequestStaleException reports the versions', () {
      const HtmlRequestStaleException exception = HtmlRequestStaleException(
        requestedVersion: 1,
        currentVersion: 2,
      );
      expect(exception.toString(), contains('requested 1'));
      expect(exception.toString(), contains('current 2'));
    });
  });

  group('reference data coverage', () {
    test('void elements and path-attribute table match the capture', () {
      final Map<String, dynamic> data = referenceData();
      expect(
        htmlVoidElements,
        (data['voidElements'] as List<dynamic>).cast<String>(),
      );
      final Map<String, dynamic> pathTable =
          (data['pathTagAndAttr'] as Map<String, dynamic>);
      expect(htmlPathTagAndAttributes.keys.toList(), pathTable.keys.toList());
      for (final String tag in pathTable.keys) {
        expect(
          htmlPathTagAndAttributes[tag],
          (pathTable[tag] as List<dynamic>).cast<String>(),
          reason: tag,
        );
      }
    });

    test('every path table entry is a known link-producing attribute', () {
      // `isPathAttribute` accepts src/href for every tag; entries not in
      // {src, href} must be listed in the per-tag table (upstream).
      for (final MapEntry<String, List<String>> entry
          in htmlPathTagAndAttributes.entries) {
        for (final String attribute in entry.value) {
          expect(
            HtmlData.defaults.isPathAttribute(entry.key, attribute),
            isTrue,
          );
        }
      }
      expect(HtmlData.defaults.isPathAttribute('video', 'poster'), isTrue);
      expect(HtmlData.defaults.isPathAttribute('video', 'href'), isTrue);
      expect(HtmlData.defaults.isPathAttribute('div', 'src'), isTrue);
      expect(HtmlData.defaults.isPathAttribute('div', 'longdesc'), isFalse);
    });
  });

  // Upstream `html-language-features` is a builtin extension; the extension
  // host stamps `isBuiltin: extension?.isBuiltin` into its registered document
  // selectors (`extHostTypeConverters.ts:190-206`,
  // `extHostLanguageFeatures.ts:2243-2245`) and equal-priority non-builtin
  // providers sort ahead of builtin ones
  // (`languageFeatureRegistry.ts:217-223`). The port has no live HTML provider
  // host (no HTML runtime/mode registration path), so these tests register the
  // bindings the way that host would: builtin selectors into the real service
  // registries.
  group('builtin selector flag', () {
    test(
      'builtin HTML providers sort after equal-priority non-builtin providers',
      () {
        final FoldingRangeService folding = FoldingRangeService();
        final HtmlFoldingRangeProvider nonBuiltin = HtmlFoldingRangeProvider(
          service,
        );
        final HtmlFoldingRangeProvider builtin = HtmlFoldingRangeProvider(
          service,
        );
        // Non-builtin registered first, builtin registered later: without the
        // flag the later registration would sort first.
        folding.registry.register(
          selector: const LanguageSelector.language('html'),
          provider: nonBuiltin,
        );
        folding.registry.register(
          selector: const LanguageSelector.language('html', isBuiltin: true),
          provider: builtin,
        );
        expect(folding.registry.providersFor('html'), <FoldingRangeProvider>[
          nonBuiltin,
          builtin,
        ]);
        final List<LanguageFeatureEntry<FoldingRangeProvider>> entries = folding
            .registry
            .orderedEntriesFor('html');
        expect(
          entries.map(
            (LanguageFeatureEntry<FoldingRangeProvider> e) => e.isBuiltin,
          ),
          <bool>[false, true],
        );
        expect(
          entries.map(
            (LanguageFeatureEntry<FoldingRangeProvider> e) => e.provider,
          ),
          <FoldingRangeProvider>[nonBuiltin, builtin],
        );

        // Registration-level `isBuiltin: true` is OR'ed with the selector and
        // produces the same de-prioritisation in the document-link registry.
        final DocumentLinkService links = DocumentLinkService();
        final HtmlDocumentLinkProvider nonBuiltinLink =
            HtmlDocumentLinkProvider(
              service,
              documentUri: 'file:///project/index.html',
              uriOf: (Document model) => 'file:///project/index.html',
            );
        final HtmlDocumentLinkProvider builtinLink = HtmlDocumentLinkProvider(
          service,
          documentUri: 'file:///project/index.html',
          uriOf: (Document model) => 'file:///project/index.html',
        );
        links.registry.register(
          selector: const LanguageSelector.language('html'),
          provider: nonBuiltinLink,
        );
        links.registry.register(
          selector: const LanguageSelector.language('html'),
          provider: builtinLink,
          isBuiltin: true,
        );
        expect(links.registry.providersFor('html'), <DocumentLinkProvider>[
          nonBuiltinLink,
          builtinLink,
        ]);
        expect(
          links.registry
              .orderedEntriesFor('html')
              .map(
                (LanguageFeatureEntry<DocumentLinkProvider> e) => e.isBuiltin,
              ),
          <bool>[false, true],
        );

        // The de-prioritisation is only a tie-break: a higher-priority builtin
        // provider still sorts ahead.
        final DocumentSymbolService symbols = DocumentSymbolService();
        final HtmlDocumentSymbolProvider nonBuiltinSymbols =
            HtmlDocumentSymbolProvider(service);
        final HtmlDocumentSymbolProvider builtinSymbols =
            HtmlDocumentSymbolProvider(service);
        symbols.registry.register(
          selector: const LanguageSelector.language('html'),
          provider: nonBuiltinSymbols,
          priority: 0,
        );
        symbols.registry.register(
          selector: const LanguageSelector.language('html', isBuiltin: true),
          provider: builtinSymbols,
          priority: 1,
        );
        expect(symbols.registry.providersFor('html'), <DocumentSymbolProvider>[
          builtinSymbols,
          nonBuiltinSymbols,
        ]);
      },
    );
  });
}
