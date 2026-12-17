// Semantic-token providers and their feature service.
//
// 1:1 reference: VS Code `bfbf12b35b9`
//  * `src/vs/editor/common/languages.ts` — `SemanticTokensLegend`,
//    `SemanticTokens` (`resultId?`, `data: Uint32Array`), `SemanticTokensEdit`,
//    `SemanticTokensEdits`, `DocumentSemanticTokensProvider`
//    (`getLegend`, `provideDocumentSemanticTokens(model, lastResultId, token)`,
//    `releaseDocumentSemanticTokens(resultId)`, `onDidChange?`);
//  * `src/vs/editor/contrib/semanticTokens/common/getSemanticTokens.ts` —
//    provider group selection and the `isSemanticTokens` / `isSemanticTokensEdits`
//    discriminator;
//  * `src/vs/editor/contrib/semanticTokens/browser/documentSemanticTokens.ts`
//    (`ModelSemanticColoring._acceptBackgroundTokenization`) — the
//    delta-application algorithm (`_copy` of the unchanged tails, walking the
//    edits backwards) and the `resultId` handshake.
//
// The port keeps two shapes side by side:
//  * [SemanticTokens.data] — the decoded, Flutter-friendly token list the view
//    layer paints (0-based line/character, resolved type name and modifier
//    names), which the existing view code consumes;
//  * [SemanticTokens.rawData] / [SemanticTokens.resultId] — upstream's
//    delta-encoded `Uint32Array` and `resultId`, needed for delta requests and
//    `releaseDocumentSemanticTokens`.
//
// Documented deviations:
//  * upstream decodes with `SemanticTokensProviderStyling` (theme-driven token
//    metadata cache); the port decodes with the plain legend
//    ([decodeSemanticTokens]) and resolves colours in the view layer.
//  * `SemanticTokensEdits` are merged into the raw array here
//    ([applySemanticTokensEdits]) instead of inside the provider driver, because
//    the port has no worker/`ModelSemanticColoring` split.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import 'language_features.dart';

/// 1:1: `SemanticTokensLegend` (`languages.ts:2537`).
class SemanticTokensLegend {
  const SemanticTokensLegend({
    this.tokenTypes = const <String>[],
    this.tokenModifiers = const <String>[],
  });

  final List<String> tokenTypes;
  final List<String> tokenModifiers;
}

/// One decoded semantic token.
class SemanticToken {
  const SemanticToken({
    required this.line,
    required this.character,
    required this.length,
    required this.tokenType,
    this.tokenModifiers = const <String>[],
  });

  /// 0-based line number.
  final int line;

  /// 0-based character offset within the line.
  final int character;

  final int length;
  final String tokenType;
  final List<String> tokenModifiers;
}

/// 1:1: `SemanticTokens` (`languages.ts:2542`).
class SemanticTokens {
  const SemanticTokens({
    required this.data,
    this.resultId,
    this.rawData = const <int>[],
  });

  /// Decoded tokens (the shape the port's view layer paints).
  final List<SemanticToken> data;

  /// Upstream `resultId`: opaque id the provider can use for delta requests.
  final String? resultId;

  /// Upstream `data`: the flat delta-encoded `Uint32Array` (5 integers per
  /// token: deltaLine, deltaStart, length, tokenType, tokenModifiers).
  final List<int> rawData;
}

/// 1:1: `SemanticTokensEdit` (`languages.ts:2547`).
class SemanticTokensEdit {
  const SemanticTokensEdit({
    required this.start,
    required this.deleteCount,
    this.data,
  });

  final int start;
  final int deleteCount;
  final List<int>? data;
}

/// 1:1: `SemanticTokensEdits` (`languages.ts:2553`).
class SemanticTokensEdits {
  const SemanticTokensEdits({required this.edits, this.resultId});

  final List<SemanticTokensEdit> edits;
  final String? resultId;
}

/// 1:1: `isSemanticTokens(v)` (`getSemanticTokens.ts:23`).
bool isSemanticTokens(Object? value) => value is SemanticTokens;

/// 1:1: `isSemanticTokensEdits(v)` (`getSemanticTokens.ts:27`).
bool isSemanticTokensEdits(Object? value) => value is SemanticTokensEdits;

/// 1:1: `toMultilineTokens2`'s integer decoding (the token-major part of
/// `documentSemanticTokens.ts`): walks the flat array in 5-integer strides,
/// accumulating `deltaLine`/`deltaStart`, and resolves the type/modifiers
/// through the legend. A modifier index outside the legend is dropped (upstream
/// would have thrown while building the styling, and the legend comes from the
/// same provider).
List<SemanticToken> decodeSemanticTokens(
  List<int> data,
  SemanticTokensLegend legend,
) {
  final List<SemanticToken> result = <SemanticToken>[];
  int line = 0;
  int start = 0;
  for (int i = 0; i + 4 < data.length; i += 5) {
    final int deltaLine = data[i];
    final int deltaStart = data[i + 1];
    final int length = data[i + 2];
    final int tokenTypeIndex = data[i + 3];
    final int modifierMask = data[i + 4];
    line += deltaLine;
    start = deltaLine == 0 ? start + deltaStart : deltaStart;
    final String tokenType = tokenTypeIndex >= 0 &&
            tokenTypeIndex < legend.tokenTypes.length
        ? legend.tokenTypes[tokenTypeIndex]
        : '';
    final List<String> modifiers = <String>[];
    for (int bit = 0; bit < legend.tokenModifiers.length; bit++) {
      if ((modifierMask & (1 << bit)) != 0) {
        modifiers.add(legend.tokenModifiers[bit]);
      }
    }
    result.add(
      SemanticToken(
        line: line,
        character: start,
        length: length,
        tokenType: tokenType,
        tokenModifiers: modifiers,
      ),
    );
  }
  return result;
}

/// 1:1: the delta-application loop of
/// `ModelSemanticColoring._acceptBackgroundTokenization`
/// (`documentSemanticTokens.ts:353-397`).
///
/// Edits are applied **backwards** over the current data: the untouched tail
/// after each edit is copied first, then the edit's replacement data. Returns
/// `null` when an edit is invalid (upstream calls `rejectInvalidEdits(true)` and
/// re-requests the full tokens).
List<int>? applySemanticTokensEdits(
  List<int> currentData,
  SemanticTokensEdits edits,
) {
  if (edits.edits.isEmpty) return currentData;

  int deltaLength = 0;
  for (final SemanticTokensEdit edit in edits.edits) {
    deltaLength += (edit.data?.length ?? 0) - edit.deleteCount;
  }
  final int destinationLength = currentData.length + deltaLength;
  if (destinationLength < 0) return null;

  final List<int?> destination = List<int?>.filled(destinationLength, null);
  int sourceLastStart = currentData.length;
  int destinationLastStart = destinationLength;
  for (int i = edits.edits.length - 1; i >= 0; i--) {
    final SemanticTokensEdit edit = edits.edits[i];
    if (edit.start > currentData.length) return null;
    final int copyCount = sourceLastStart - (edit.start + edit.deleteCount);
    if (copyCount > 0) {
      for (int k = 0; k < copyCount; k++) {
        destination[destinationLastStart - copyCount + k] =
            currentData[sourceLastStart - copyCount + k];
      }
      destinationLastStart -= copyCount;
    }
    final List<int>? inserted = edit.data;
    if (inserted != null) {
      for (int k = 0; k < inserted.length; k++) {
        destination[destinationLastStart - inserted.length + k] = inserted[k];
      }
      destinationLastStart -= inserted.length;
    }
    sourceLastStart = edit.start;
  }
  if (sourceLastStart > 0) {
    for (int k = 0; k < sourceLastStart; k++) {
      destination[k] = currentData[k];
    }
  }
  // A malformed edit list can leave holes; upstream's `Uint32Array` would hold
  // zeros there, so the port fills them the same way.
  return <int>[for (final int? value in destination) value ?? 0];
}

/// 1:1: `DocumentSemanticTokensProvider` (`languages.ts:2558`).
///
/// The port's provider interface is the *legacy* shape: it returns decoded
/// tokens. Providers that also support deltas implement
/// [SemanticTokensDeltaProvider] and receive `lastResultId`.
abstract interface class SemanticTokensProvider {
  SemanticTokensLegend get legend;

  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  );
}

/// Optional capability mirroring upstream's `lastResultId` argument,
/// `releaseDocumentSemanticTokens(resultId)` and `onDidChange`.
abstract interface class SemanticTokensDeltaProvider {
  /// Upstream `provideDocumentSemanticTokens(model, lastResultId, token)`:
  /// returns either full [SemanticTokens] or [SemanticTokensEdits].
  Future<Object?> provideDocumentSemanticTokensWithResultId(
    Document model,
    String? lastResultId,
    CancellationToken token,
  );

  /// Upstream `releaseDocumentSemanticTokens(resultId)`.
  void releaseDocumentSemanticTokens(String? resultId);

  /// Upstream `onDidChange`: fires when the provider's tokens changed and the
  /// model must re-request them.
  void Function(void Function() listener)? get onDidChange;
}

/// 1:1: `getDocumentSemanticTokens` (`getSemanticTokens.ts:49`).
///
/// Only the **highest-priority provider group** is queried; every provider in
/// that group is asked in parallel and the first non-null result (in priority
/// order) wins. A provider that throws counts as a null result. When the last
/// used provider answers with a delta, it is applied to the previous raw data
/// ([applySemanticTokensEdits]) and the merged array is re-decoded.
class SemanticTokensService {
  SemanticTokensService([
    LanguageFeatureRegistry<SemanticTokensProvider>? registry,
  ]) : registry = registry ??
            LanguageFeatureRegistry<SemanticTokensProvider>();

  final LanguageFeatureRegistry<SemanticTokensProvider> registry;

  /// The provider/resultId pair the previous response came from
  /// (`_currentDocumentResponse` upstream).
  SemanticTokensProvider? _lastProvider;
  String? _lastResultId;
  List<int> _lastRawData = const <int>[];

  /// Upstream `DocumentSemanticTokensResult.provider` of the last response.
  SemanticTokensProvider? get lastProvider => _lastProvider;

  /// Upstream `DocumentSemanticTokensResult.tokens.resultId`.
  String? get lastResultId => _lastResultId;

  Future<SemanticTokens?> provideTokens({
    required MonacoEditorController controller,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    // `getDocumentSemanticTokensProviders`: only the highest group is consulted.
    final List<SemanticTokensProvider> providers =
        registry.highestPriorityGroupFor(controller.languageId);
    if (providers.isEmpty) return null;

    final List<Future<Object?>> pending = <Future<Object?>>[
      for (final SemanticTokensProvider provider in providers)
        _provideOrNull(provider, controller.model, effectiveToken),
    ];
    final List<Object?> results = await Future.wait(pending);
    if (effectiveToken.isCancelled) return null;

    // `getDocumentSemanticTokens` (getSemanticTokens.ts:71-88): "Try to return
    // the first result with actual tokens or the first result which threw an
    // error (!!)". The error is only rethrown when no provider in the group
    // produced tokens.
    Object? firstError;
    for (int i = 0; i < providers.length; i++) {
      final SemanticTokensProvider provider = providers[i];
      final Object? result = results[i];
      if (result is _ProviderFailure) {
        firstError ??= result.error;
        continue;
      }
      if (result == null) continue;
      if (result is SemanticTokens) {
        _lastProvider = provider;
        _lastResultId = result.resultId;
        _lastRawData = result.rawData;
        return result;
      }
      if (result is SemanticTokensEdits) {
        // Only the provider that produced the previous response may send a
        // delta (`provider === lastProvider ? lastResultId : null`).
        final bool sameProvider = identical(provider, _lastProvider);
        if (!sameProvider) continue;
        final List<int>? merged = applySemanticTokensEdits(
          _lastRawData,
          result,
        );
        if (merged == null) {
          // `rejectInvalidEdits(true)`: drop the response and ask again.
          _lastProvider = null;
          _lastResultId = null;
          _lastRawData = const <int>[];
          continue;
        }
        _lastProvider = provider;
        _lastResultId = result.resultId;
        _lastRawData = merged;
        return SemanticTokens(
          data: decodeSemanticTokens(merged, provider.legend),
          resultId: result.resultId,
          rawData: merged,
        );
      }
    }
    if (firstError != null) throw firstError;
    return null;
  }

  /// Releases the last response's `resultId` (`releaseDocumentSemanticTokens`).
  void releaseLastResult() {
    final SemanticTokensProvider? provider = _lastProvider;
    final String? resultId = _lastResultId;
    if (provider is SemanticTokensDeltaProvider) {
      (provider as SemanticTokensDeltaProvider)
          .releaseDocumentSemanticTokens(resultId);
    }
    _lastProvider = null;
    _lastResultId = null;
    _lastRawData = const <int>[];
  }

  Future<Object?> _provideOrNull(
    SemanticTokensProvider provider,
    Document model,
    CancellationToken token,
  ) async {
    try {
      if (provider is SemanticTokensDeltaProvider) {
        final SemanticTokensDeltaProvider deltaProvider =
            provider as SemanticTokensDeltaProvider;
        final bool sameProvider = identical(provider, _lastProvider);
        return await deltaProvider.provideDocumentSemanticTokensWithResultId(
          model,
          sameProvider ? _lastResultId : null,
          token,
        );
      }
      return await provider.provideDocumentSemanticTokens(model, token);
    } catch (error) {
      return _ProviderFailure(error);
    }
  }
}

/// Internal marker for a provider that threw
/// (`DocumentSemanticTokensResult.error`).
class _ProviderFailure {
  const _ProviderFailure(this.error);

  final Object error;
}
