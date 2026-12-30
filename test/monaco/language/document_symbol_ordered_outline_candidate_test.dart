// `DocumentSymbolService.orderedOutlineProvidersForCandidate` next to the
// legacy `orderedOutlineProviders(languageId)`.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/quickAccess/browser/gotoSymbolQuickAccess.ts:81,
//    :120, :128` — `documentSymbolProvider.has(model)`;
//  * `src/vs/editor/contrib/documentSymbols/browser/outlineModel.ts:440-441` —
//    `const registry = …documentSymbolProvider; const provider =
//    registry.ordered(textModel);`, the candidate-scored list
//    `OutlineModel.create` walks;
//  * `languageFeatureRegistry.ts:171-189` — `has(model)` / `ordered(model)`
//    score `new MatchCandidate(model.uri, model.getLanguageId(), …)` with
//    `shouldSynchronizeModel(model)`.
//
// The legacy entry point keeps its language-id-only behaviour for existing
// callers and tests; production paths use the candidate entry point. These
// tests exercise `orderedOutlineProvidersForCandidate`, so they cannot
// compile against the pre-wave baseline (compile-RED there); the selection
// tests that do not need the new API live in
// `document_symbol_candidate_selector_test.dart`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _matchingUri = 'file:///work/lib/main.dart';

class _Provider implements DocumentSymbolProvider {
  _Provider(this.name);

  final String name;
  int calls = 0;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return <DocumentSymbol>[
      DocumentSymbol(
        name: name,
        range: Range(1, 1, 4, 2),
        selectionRange: Range(1, 1, 1, 2),
      ),
    ];
  }
}

void main() {
  test('orderedOutlineProviders(languageId) keeps the legacy language-id-only '
      'behaviour for existing callers', () {
    final DocumentSymbolService service = DocumentSymbolService();
    final _Provider glob = _Provider('glob');
    final _Provider language = _Provider('language');
    service.registry.register(
      selector: const LanguageSelector.globPattern('**/main.dart'),
      provider: glob,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: language,
    );
    expect(
      service
          .orderedOutlineProviders('dart')
          .map((OutlineProviderEntry entry) => entry.provider),
      <DocumentSymbolProvider>[language],
      reason: 'the legacy entry point must not start scoring globs',
    );
    expect(
      service
          .orderedOutlineProvidersForCandidate(
            LanguageFeatureCandidate.forDocument(
              languageId: 'dart',
              documentUri: _matchingUri,
            ),
          )
          .map((OutlineProviderEntry entry) => entry.provider),
      <DocumentSymbolProvider>[language, glob],
      reason: 'the candidate entry point sees both (later first)',
    );
  });

  test('the candidate entry point drops a registration whose scheme does not '
      'match', () {
    final DocumentSymbolService service = DocumentSymbolService();
    final _Provider untitled = _Provider('untitled');
    service.registry.register(
      selector: const LanguageSelector.filter(
        language: 'dart',
        scheme: 'untitled',
      ),
      provider: untitled,
    );
    final LanguageFeatureCandidate candidate =
        LanguageFeatureCandidate.forDocument(
          languageId: 'dart',
          documentUri: _matchingUri,
        );
    expect(service.orderedOutlineProvidersForCandidate(candidate), isEmpty);
    expect(
      service.orderedOutlineProviders('dart'),
      isNotEmpty,
      reason: 'the legacy boolean API still answers true for it',
    );
  });
}
