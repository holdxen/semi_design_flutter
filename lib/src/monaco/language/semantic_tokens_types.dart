// Semantic-token data types shared by providers, styling and rendering.
//
// 1:1 reference: VS Code `bfbf12b35b9`
//  * `src/vs/editor/common/languages.ts` — `SemanticTokensLegend`,
//    `SemanticTokens` (`resultId?`, `data: Uint32Array`), `SemanticTokensEdit`,
//    `SemanticTokensEdits`;
//  * `src/vs/editor/contrib/semanticTokens/common/getSemanticTokens.ts` —
//    the `isSemanticTokens` / `isSemanticTokensEdits` discriminators;
//  * `src/vs/editor/contrib/semanticTokens/browser/documentSemanticTokens.ts`
//    (`ModelSemanticColoring._setDocumentSemanticTokens`) — the delta-application
//    loop (walk the edits backwards, copy the untouched tails).
//
// This file is deliberately free of service/controller imports: it is the
// vocabulary the provider drivers, the styling layer
// (`semantic_token_styling.dart`) and the render layer share. Providers, the
// delta handshake and `getDocumentSemanticTokens` live in
// `semantic_tokens.dart`, which re-exports everything here so existing imports
// keep working.
//
// The port keeps two shapes side by side:
//  * [SemanticTokens.data] — the decoded, Flutter-friendly token list the view
//    layer paints (0-based line/character, resolved type name and modifier
//    names);
//  * [SemanticTokens.rawData] / [SemanticTokens.resultId] — upstream's
//    delta-encoded `Uint32Array` and `resultId`, needed for delta requests and
//    `releaseDocumentSemanticTokens`.
//
// Documented deviations:
//  * upstream decodes with `SemanticTokensProviderStyling` (theme-driven token
//    metadata); the port decodes with the plain legend
//    ([decodeSemanticTokens]) and resolves colours in the styling layer.
//  * `SemanticTokensEdits` are merged into the raw array here
//    ([applySemanticTokensEdits]) instead of inside the provider driver, because
//    the port has no worker/`ModelSemanticColoring` split.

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
    this.legend,
  });

  /// Decoded tokens (the shape the port's view layer paints).
  final List<SemanticToken> data;

  /// Upstream `resultId`: opaque id the provider can use for delta requests.
  final String? resultId;

  /// Upstream `data`: the flat delta-encoded `Uint32Array` (5 integers per
  /// token: deltaLine, deltaStart, length, tokenType, tokenModifiers).
  final List<int> rawData;

  /// The legend the answering provider declared (`getLegend()`), attached by
  /// the token services.
  ///
  /// Port extension: upstream resolves styling per provider
  /// (`SemanticTokensStylingService.getStyling(provider)`), so the legend of
  /// the provider whose result won is what `rawData`'s token-type indexes and
  /// modifier bits refer to. Carrying it on the result lets a driver that was
  /// handed one fixed `SemanticTokenStyling` restyle the result with the
  /// winner's legend (see `SemanticTokenStyling.withLegend`). `null` when the
  /// result did not come from one of the services (providers, direct
  /// construction), in which case the driver's own styling legend is used.
  final SemanticTokensLegend? legend;

  /// A copy of this result stamped with [legend].
  ///
  /// Returns `this` when [legend] is already the attached legend (identity).
  SemanticTokens withLegend(SemanticTokensLegend legend) =>
      identical(this.legend, legend)
      ? this
      : SemanticTokens(
          data: data,
          resultId: resultId,
          rawData: rawData,
          legend: legend,
        );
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

/// 1:1: the inverse of [decodeSemanticTokens] — re-encodes decoded tokens into
/// upstream's flat `data` array (5 integers per token: deltaLine, deltaStart,
/// length, tokenTypeIndex, tokenModifierSet).
///
/// Needed because the port has two provider shapes: providers that hand over the
/// decoded [SemanticTokens.data] only (the LSP adapter, the built-in providers)
/// and providers that also return upstream's [SemanticTokens.rawData]. The
/// styling pipeline works on the flat form, so the decoded form is re-encoded
/// here.
///
/// A token type that is not in [legend] is encoded with an index one past the
/// legend, which resolves to "not in legend" and therefore to no styling —
/// matching [decodeSemanticTokens]' handling of an out-of-range index.
List<int> encodeSemanticTokens(
  List<SemanticToken> tokens,
  SemanticTokensLegend legend,
) {
  final List<int> data = <int>[];
  int lastLine = 0;
  int lastStart = 0;
  for (final SemanticToken token in tokens) {
    final int typeIndex = legend.tokenTypes.indexOf(token.tokenType);
    final int encodedType =
        typeIndex >= 0 ? typeIndex : legend.tokenTypes.length;
    int modifierMask = 0;
    for (int bit = 0; bit < legend.tokenModifiers.length; bit++) {
      if (token.tokenModifiers.contains(legend.tokenModifiers[bit])) {
        modifierMask |= 1 << bit;
      }
    }
    final int deltaLine = token.line - lastLine;
    final int deltaStart =
        deltaLine == 0 ? token.character - lastStart : token.character;
    data
      ..add(deltaLine)
      ..add(deltaStart)
      ..add(token.length)
      ..add(encodedType)
      ..add(modifierMask);
    lastLine = token.line;
    lastStart = token.character;
  }
  return data;
}
