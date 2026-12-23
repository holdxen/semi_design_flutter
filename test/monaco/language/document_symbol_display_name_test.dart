// Production document-symbol provider labels (F-55): the port of upstream
// `DocumentSymbolProvider.displayName` and the extension flow that assigns it.
//
// Upstream contract:
//  * `common/languages.ts:1766-1772` — `DocumentSymbolProvider.displayName?:
//    string`; `contrib/documentSymbols/browser/outlineModel.ts:204` labels an
//    outline group `provider.displayName ?? 'Unknown Outline Provider'` and
//    only coalesces null/undefined (an empty string stays empty).
//  * The label is assigned by the extension host, not by the provider:
//    `extHostLanguageFeatures.ts:2314-2319`
//    `(metadata && metadata.label) || _extLabel(extension)` with
//    `_extLabel(ext) = ext.displayName || ext.name`
//    (`extHostLanguageFeatures.ts:2308-2310`), sent through
//    `$registerDocumentSymbolProvider`, and stored on the registered provider
//    by `mainThreadLanguageFeatures.ts:179-185`.
//  * `LanguageFeatureRegistry.register(selector, provider)`
//    (`languageFeatureRegistry.ts:66-73`) stores no label; the label lives on
//    the provider object. The port's `LanguageFeatureRegistry.register(label:)`
//    is the equivalent storage for hosts that cannot wrap the provider.
//  * Built-in labels that do exist upstream: TypeScript's document-symbol
//    provider registers `{ label: 'TypeScript' }`
//    (`typescript-language-features/src/languageFeatures/documentSymbol.ts:127-135`).
//    JSON/CSS/HTML have no built-in labelled provider (their symbols come from
//    language servers through `vscode-languageclient`, which registers without
//    metadata, so the extension-host label would be the localized extension
//    display name); this port therefore keeps those providers label-less by
//    default and only exposes the structural label a host supplies.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/language/sticky_scroll_model.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css_bindings.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html_bindings.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_language_mode.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_provider_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

DocumentSymbol _symbol(String name, {int startLine = 1, int endLine = 5}) =>
    DocumentSymbol(
      name: name,
      kind: 'function',
      range: Range(startLine, 1, endLine, 1),
      selectionRange: Range(startLine, 1, startLine, 5),
    );

CancellationToken _token() => CancellationTokenSource().token;

MonacoEditorController _controller({String languageId = 'dart', String? text}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text ?? 'x\n' * 20,
    languageId: languageId,
  );
  addTearDown(controller.dispose);
  return controller;
}

/// Hierarchical provider with an optional structural `displayName`.
class _LabelledProvider implements DocumentSymbolProvider {
  _LabelledProvider(this.symbols, {this.displayName});

  final List<DocumentSymbol> symbols;
  final String? displayName;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => symbols;
}

/// Hierarchical provider that does not declare `displayName` at all.
class _PlainProvider implements DocumentSymbolProvider {
  _PlainProvider(this.symbols);

  final List<DocumentSymbol> symbols;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => symbols;
}

/// Provider whose label comes from the `labelResolver` extension hook.
class _ExtProvider implements DocumentSymbolProvider {
  _ExtProvider(this.symbols);

  final List<DocumentSymbol> symbols;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => symbols;
}

/// Legacy flat provider with an optional structural `displayName`.
class _LabelledInfoProvider implements SymbolInformationProvider {
  _LabelledInfoProvider(this.infos, {this.displayName});

  final List<SymbolInformation> infos;
  final String? displayName;

  @override
  Future<List<SymbolInformation>?> provideSymbolInformation(
    Document model,
    CancellationToken token,
  ) async => infos;
}

List<SymbolInformation> _info(String name) => <SymbolInformation>[
  SymbolInformation(name: name, range: Range(1, 1, 4, 1)),
];

void main() {
  group('documentSymbolProviderLabel (exthost label resolution)', () {
    // `const displayName = (metadata && metadata.label) || _extLabel(extension)`
    // (`extHostLanguageFeatures.ts:2316`): a non-empty metadata label wins,
    // otherwise the extension label (`ext.displayName || ext.name`).
    test('a non-empty registration label wins over everything', () {
      final _LabelledProvider provider = _LabelledProvider(<DocumentSymbol>[
        _symbol('a'),
      ], displayName: 'Provider');
      expect(
        documentSymbolProviderLabel(
          provider: provider,
          registrationLabel: 'Metadata',
          extensionLabel: 'Extension',
        ),
        'Metadata',
      );
    });

    test(
      'an empty registration label falls through to the extension label',
      () {
        // `'' || x` is `x` in JS: an empty metadata label is not used.
        final _PlainProvider provider = _PlainProvider(<DocumentSymbol>[
          _symbol('a'),
        ]);
        expect(
          documentSymbolProviderLabel(
            provider: provider,
            registrationLabel: '',
            extensionLabel: 'Extension',
          ),
          'Extension',
        );
      },
    );

    test('without a registration label the extension label is used, then the '
        'provider displayName', () {
      final _LabelledProvider provider = _LabelledProvider(<DocumentSymbol>[
        _symbol('a'),
      ], displayName: 'Provider');
      expect(documentSymbolProviderLabel(provider: provider), 'Provider');
      expect(
        documentSymbolProviderLabel(
          provider: provider,
          extensionLabel: 'nullExtensionLabelIsNotUsed',
          registrationLabel: '  ',
        ),
        '  ',
        reason: 'a whitespace-only label is still a non-empty string',
      );
      // An extension label passed verbatim wins over the provider label,
      // including the empty string a non-null upstream extension label yields.
      expect(
        documentSymbolProviderLabel(provider: provider, extensionLabel: ''),
        '',
      );
      // No label anywhere: callers apply the 'Unknown Outline Provider'
      // fallback.
      expect(
        documentSymbolProviderLabel(
          provider: _PlainProvider(<DocumentSymbol>[_symbol('a')]),
        ),
        isNull,
      );
    });

    test('the provider displayName is read structurally and kept verbatim', () {
      expect(
        documentSymbolProviderDisplayName(
          _LabelledProvider(<DocumentSymbol>[], displayName: ''),
        ),
        '',
        reason: 'outlineModel.ts:204 only coalesces null/undefined',
      );
      expect(
        documentSymbolProviderDisplayName(
          _LabelledProvider(<DocumentSymbol>[], displayName: 'Dart'),
        ),
        'Dart',
      );
      expect(
        documentSymbolProviderDisplayName(_PlainProvider(<DocumentSymbol>[])),
        isNull,
      );
    });
  });

  group('DocumentSymbolService label registration', () {
    test('registerDocumentSymbolProvider stores the label on the entry', () {
      final DocumentSymbolService service = DocumentSymbolService();
      service.registerDocumentSymbolProvider(
        _PlainProvider(<DocumentSymbol>[_symbol('labelled')]),
        selector: const LanguageSelector.language('dart'),
        label: 'Registered Label',
      );
      service.registerDocumentSymbolProvider(
        _LabelledProvider(<DocumentSymbol>[
          _symbol('own', startLine: 3),
        ], displayName: 'Own Label'),
        selector: const LanguageSelector.language('dart'),
        priority: 1,
      );
      final List<OutlineProviderEntry> ordered = service
          .orderedOutlineProviders('dart');
      expect(ordered.map((OutlineProviderEntry e) => e.displayName), <String?>[
        'Own Label',
        'Registered Label',
      ]);
    });

    test('a registration label wins over the provider displayName', () {
      // `mainThreadLanguageFeatures.ts:179-185` stores the resolved
      // `(metadata.label) || extLabel` on the registered provider; the port
      // keeps the provider untouched and resolves at query time instead.
      final DocumentSymbolService service = DocumentSymbolService();
      service.registerDocumentSymbolProvider(
        _LabelledProvider(<DocumentSymbol>[
          _symbol('a'),
        ], displayName: 'Provider Label'),
        selector: const LanguageSelector.language('dart'),
        label: 'Metadata Label',
      );
      expect(
        service.orderedOutlineProviders('dart').single.displayName,
        'Metadata Label',
      );
    });

    test('an empty registration label falls back to the provider label', () {
      final DocumentSymbolService service = DocumentSymbolService();
      service.registerDocumentSymbolProvider(
        _LabelledProvider(<DocumentSymbol>[_symbol('a')]),
        selector: const LanguageSelector.language('dart'),
        label: '',
      );
      // No extension label hook and no provider displayName -> null.
      expect(
        service.orderedOutlineProviders('dart').single.displayName,
        isNull,
      );
      // With a provider label the empty registration label falls through.
      service.registerDocumentSymbolProvider(
        _LabelledProvider(<DocumentSymbol>[
          _symbol('b', startLine: 2),
        ], displayName: 'Provider Label'),
        selector: const LanguageSelector.language('dart'),
        priority: 1,
        label: '',
      );
      expect(
        service.orderedOutlineProviders('dart').first.displayName,
        'Provider Label',
      );
    });

    test('labelResolver supplies the extension label when no registration '
        'label was passed', () {
      // The port counterpart of `_extLabel(extension)`; only consulted for
      // providers registered without a label, exactly like the `||` chain.
      final DocumentSymbolService service = DocumentSymbolService(
        null,
        null,
        (Object provider) =>
            provider is _ExtProvider ? 'typescript-language-features' : null,
      );
      // No registration label and no extension label: the provider's own
      // displayName is the only source.
      service.registerDocumentSymbolProvider(
        _LabelledProvider(<DocumentSymbol>[
          _symbol('a'),
        ], displayName: 'Provider Label'),
        selector: const LanguageSelector.language('dart'),
        priority: 2,
      );
      // No registration label, extension label available: it wins over the
      // provider's displayName (upstream never reaches the provider label in
      // the extension flow).
      service.registerDocumentSymbolProvider(
        _ExtProvider(<DocumentSymbol>[_symbol('b')]),
        selector: const LanguageSelector.language('dart'),
        priority: 1,
      );
      // A registration label wins over the extension label
      // (`metadata.label || extLabel`).
      service.registerDocumentSymbolProvider(
        _ExtProvider(<DocumentSymbol>[_symbol('c')]),
        selector: const LanguageSelector.language('dart'),
        label: 'Metadata Label',
      );
      // Equal registrations are ordered later-first (`_compareByScoreAndTime`
      // `_time` descending), which is the upstream `ordered(model)` shape.
      expect(
        service
            .orderedOutlineProviders('dart')
            .map((OutlineProviderEntry e) => e.displayName),
        <String?>[
          'Provider Label',
          'typescript-language-features',
          'Metadata Label',
        ],
      );
    });

    test('registerSymbolInformationProvider carries a label into the merged '
        'outline list', () {
      final DocumentSymbolService service = DocumentSymbolService();
      service.registerDocumentSymbolProvider(
        _PlainProvider(<DocumentSymbol>[_symbol('hier')]),
        selector: const LanguageSelector.language('dart'),
        label: 'Hierarchical',
      );
      service.registerSymbolInformationProvider(
        _LabelledInfoProvider(_info('flat')),
        selector: const LanguageSelector.language('dart'),
        priority: 1,
        label: 'Legacy',
      );
      // A legacy provider's own structural displayName is used when its
      // registration has no label (the same resolution as hierarchical ones).
      service.registerSymbolInformationProvider(
        _LabelledInfoProvider(_info('flat-own'), displayName: 'Legacy Own'),
        selector: const LanguageSelector.language('dart'),
        priority: 2,
      );
      final List<OutlineProviderEntry> ordered = service
          .orderedOutlineProviders('dart');
      expect(ordered.map((OutlineProviderEntry e) => e.isLegacy), <bool>[
        true,
        true,
        false,
      ]);
      expect(ordered.map((OutlineProviderEntry e) => e.displayName), <String?>[
        'Legacy Own',
        'Legacy',
        'Hierarchical',
      ]);
    });
  });

  group('sticky outline groups take the labels from registration', () {
    test('group displayName follows registration label > extension label > '
        'provider label > Unknown', () async {
      final DocumentSymbolService service = DocumentSymbolService(
        null,
        null,
        (Object provider) => provider is _ExtProvider ? 'Ext Label' : null,
      );
      // Priorities select a deterministic order: 3, 2, 1, 0.
      service.registerDocumentSymbolProvider(
        _PlainProvider(<DocumentSymbol>[_symbol('registered')]),
        selector: const LanguageSelector.language('dart'),
        priority: 3,
        label: 'Registered',
      );
      service.registerDocumentSymbolProvider(
        _ExtProvider(<DocumentSymbol>[_symbol('ext', startLine: 6)]),
        selector: const LanguageSelector.language('dart'),
        priority: 2,
      );
      service.registerDocumentSymbolProvider(
        _LabelledProvider(<DocumentSymbol>[
          _symbol('provider', startLine: 9),
        ], displayName: 'Provider Only'),
        selector: const LanguageSelector.language('dart'),
        priority: 1,
      );
      service.registerSymbolInformationProvider(
        _LabelledInfoProvider(_info('flat')),
        selector: const LanguageSelector.language('dart'),
        priority: 0,
      );
      final StickyModelFromOutlineProvider sticky =
          StickyModelFromOutlineProvider(
            service: service,
            controller: _controller(),
          );
      final List<StickyOutlineGroup> groups = await sticky.computeOutlineGroups(
        _token(),
      );
      expect(groups.map((StickyOutlineGroup g) => g.id), <String>[
        'root/provider_0',
        'root/provider_1',
        'root/provider_2',
        'root/provider_3',
      ]);
      // Priority 2's provider has a displayName but the extension label wins
      // (upstream would never store the provider label in that case).
      expect(groups.map((StickyOutlineGroup g) => g.displayName), <String>[
        'Registered',
        'Ext Label',
        'Provider Only',
        unknownOutlineProviderLabel,
      ]);
      expect(
        groups.map((StickyOutlineGroup g) => g.label),
        groups.map((StickyOutlineGroup g) => g.displayName),
      );
    });
  });

  group('production providers expose no invented labels', () {
    test('JSON/JSONC providers default to no displayName, registration can '
        'supply one', () {
      final MarkerService markers = MarkerService();
      final JsonLanguageMode mode = JsonLanguageMode(markers: markers);
      addTearDown(mode.dispose);
      // Upstream has no labelled built-in JSON document-symbol provider: the
      // symbols come from the JSON language server, so no stable label exists.
      expect(mode.documentSymbolProvider.displayName, isNull);
      expect(
        documentSymbolProviderDisplayName(mode.documentSymbolProvider),
        isNull,
      );

      final DocumentSymbolService documentSymbols = DocumentSymbolService();
      mode.register(documentSymbols: documentSymbols);
      expect(
        documentSymbols.orderedOutlineProviders('json').single.displayName,
        isNull,
        reason: 'no label passed, so outline groups use the fallback',
      );

      // A host that knows the extension label can pass it at registration,
      // which is what the extension flow does upstream.
      final JsonLanguageMode labelled = JsonLanguageMode(markers: markers);
      addTearDown(labelled.dispose);
      final DocumentSymbolService withLabel = DocumentSymbolService();
      labelled.register(
        documentSymbols: withLabel,
        documentSymbolLabel: 'JSON Language Features',
      );
      expect(
        withLabel.orderedOutlineProviders('json').single.displayName,
        'JSON Language Features',
      );
    });

    test('JSON provider can be constructed with a displayName', () {
      final MarkerService markers = MarkerService();
      final JsonLanguageMode mode = JsonLanguageMode(markers: markers);
      addTearDown(mode.dispose);
      final JsonLanguageService service = JsonLanguageService(
        languageId: 'json',
      );
      final JsonDocumentSymbolProvider provider = JsonDocumentSymbolProvider(
        service,
        label: 'JSON',
      );
      expect(provider.displayName, 'JSON');
      // A provider constructed without a label exposes none, so outline
      // groups use the fallback unless a registration supplies one.
      expect(JsonDocumentSymbolProvider(service).displayName, isNull);
    });

    test(
      'CSS providers default to no displayName and carry a supplied one',
      () {
        final CssLanguageService service = CssLanguageService();
        final CssDocumentSymbolProvider hierarchical =
            CssDocumentSymbolProvider(service);
        final CssSymbolInformationProvider flat = CssSymbolInformationProvider(
          service,
        );
        expect(hierarchical.displayName, isNull);
        expect(flat.displayName, isNull);
        expect(documentSymbolProviderDisplayName(hierarchical), isNull);
        expect(documentSymbolProviderDisplayName(flat), isNull);

        final CssDocumentSymbolProvider labelled = CssDocumentSymbolProvider(
          service,
          displayName: 'CSS Language Features',
        );
        expect(
          documentSymbolProviderDisplayName(labelled),
          'CSS Language Features',
        );

        final DocumentSymbolService documentSymbols = DocumentSymbolService();
        documentSymbols.registerDocumentSymbolProvider(
          hierarchical,
          selector: const LanguageSelector.language('css'),
          label: 'CSS (registration)',
        );
        documentSymbols.registerSymbolInformationProvider(
          flat,
          selector: const LanguageSelector.language('css'),
          priority: 1,
          label: 'CSS Flat (registration)',
        );
        expect(
          documentSymbols
              .orderedOutlineProviders('css')
              .map((OutlineProviderEntry e) => e.displayName),
          <String?>['CSS Flat (registration)', 'CSS (registration)'],
        );
      },
    );

    test(
      'HTML providers default to no displayName and carry a supplied one',
      () {
        final HtmlLanguageService service = HtmlLanguageService();
        final HtmlDocumentSymbolProvider hierarchical =
            HtmlDocumentSymbolProvider(service);
        final HtmlSymbolInformationProvider flat =
            HtmlSymbolInformationProvider(service);
        expect(hierarchical.displayName, isNull);
        expect(flat.displayName, isNull);
        expect(documentSymbolProviderDisplayName(hierarchical), isNull);
        expect(documentSymbolProviderDisplayName(flat), isNull);
        expect(
          documentSymbolProviderDisplayName(
            HtmlDocumentSymbolProvider(service, displayName: 'HTML'),
          ),
          'HTML',
        );
        expect(
          documentSymbolProviderDisplayName(
            HtmlSymbolInformationProvider(service, displayName: ''),
          ),
          '',
          reason: 'an empty displayName is kept, like outlineModel.ts:204',
        );
      },
    );
  });
}
