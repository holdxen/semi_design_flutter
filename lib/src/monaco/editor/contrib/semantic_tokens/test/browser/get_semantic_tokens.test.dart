// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/semanticTokens/test/browser/getSemanticTokens.test.ts
// @bfbf12b — the single issue #136540 case preserved.
// ---------------------------------------------------------------------------

import '../../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../../base/common/errors.dart' show CancellationError;
import '../../../../../base/common/lifecycle.dart' show DisposableStore;
import '../../../../../base/common/uri.dart' show URI;
import '../../../../common/language_feature_registry.dart'
    show LanguageFeatureRegistry;
import '../../../semanticTokens/common/get_semantic_tokens.dart'
    show
        IDocumentSemanticTokensProvider,
        ISemanticTokensModel,
        SemanticTokensLegend,
        getDocumentSemanticTokens;

class _Model implements ISemanticTokensModel {
  @override
  URI get uri => URI.parse('file:///test');
  @override
  String getLanguageId() => 'testLang';
  @override
  bool isTooLargeForSyncing() => false;
  @override
  bool get isForSimpleWidget => false;
}

class _CancelingProvider implements IDocumentSemanticTokensProvider {
  @override
  Future<Object?> provideDocumentSemanticTokens(
          Object model, String? lastResultId, CancellationToken token) async =>
      throw CancellationError();
  @override
  void releaseDocumentSemanticTokens(String resultId) {}
  @override
  SemanticTokensLegend getLegend() =>
      SemanticTokensLegend(<String>['test'], <String>[]);
}

/// 1:1: `test('issue #136540: semantic highlighting flickers')`
Future<void> testIssue136540() async {
  final DisposableStore disposables = DisposableStore();
  final LanguageFeatureRegistry<IDocumentSemanticTokensProvider> registry =
      LanguageFeatureRegistry<IDocumentSemanticTokensProvider>();
  final _CancelingProvider provider = _CancelingProvider();
  disposables.add(registry.register('testLang', provider));

  final _Model textModel = _Model();
  bool rejected = false;
  try {
    await getDocumentSemanticTokens(
        registry, textModel, null, null, CancellationToken.none);
  } catch (err) {
    rejected = true;
    assert(err != null, 'error should be truthy');
  }
  assert(rejected, 'provider cancellation should reject');
  disposables.dispose();
}

Future<void> runAll() => testIssue136540();
