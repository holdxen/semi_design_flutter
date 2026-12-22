// Editor `LineTokens` over the encoded metadata stream (MON-CORE-01).
//
// Upstream reference (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/common/tokens/lineTokens.ts:55-62`
//       `LineTokens.convertToEndOffset(tokens, lineTextLength)`: providers and
//       `tokenizeEncoded` emit *start*-offset pairs `[startIndex, metadata,
//       ...]`; this turns them into the end-offset layout the editor stores
//       and renders: pair `i` becomes `[nextStartIndex, metadata]` and the
//       last pair's offset becomes `lineTextLength` (the first start index is
//       dropped; token 0 implicitly starts at 0).
//   * `:86-97` `LineTokens.defaultTokenMetadata`
//       (`FontStyle.None | ColorId.DefaultForeground | ColorId.DefaultBackground`).
//   * `:99-247` the `LineTokens` representation: `_tokens` stores
//       `[endOffset, metadata, ...]`, `getStartOffset(i)` is 0 for the first
//       token and the previous token's end otherwise, `getEndOffset(i)` is the
//       pair's offset; metadata getters (`getLanguageId`, `getStandardTokenType`,
//       `getForeground`, `getClassName`) read the packed word.
//   * `:61-84` `LineTokens.findIndexInTokensArray(tokens, desiredIndex)` —
//       binary search over end offsets; the token whose end equals the wanted
//       offset yields `mid + 1` (the next token starts there), and the result
//       is clamped to the first/last token.
//   * `src/vs/editor/common/encodedTokenAttributes.ts:125-144`
//       `TokenMetadata.getClassNameFromMetadata`: `mtk<foreground>` plus
//       `mtki` / `mtkb` / `mtku` / `mtks` for the font-style bits.
//   * `src/vs/editor/common/model/textModelTokens.ts:426-443` `safeTokenize`:
//       after `tokenizeEncoded` / `nullTokenizeEncoded` it runs
//       `LineTokens.convertToEndOffset(r.tokens, text.length)`.
//   * `src/vs/editor/standalone/browser/colorizer.ts:182-222`
//       `_actualColorize`: `tokenizeEncoded(line, true, state)` ->
//       `LineTokens.convertToEndOffset(tokenizeResult.tokens, line.length)` ->
//       `new LineTokens(...)` -> renderer (`tokens.getClassName(tokenIndex)` in
//       `viewLineRenderer.ts:597,1066-1077`).
//
// The port does not have upstream's `ILanguageIdCodec` class; the one method
// this file needs (`decodeLanguageId`) is the [LanguageIdDecoder] interface,
// implemented by the standalone facade's `LanguageIdCodec`.
//
// This file is a faithful contained subset of editor `LineTokens`: it covers
// the encoded representation and the getters consumed by the port's encoded
// consumers, plus (wave140) the view helpers upstream `LineTokens` exposes:
// `inflate`, `sliceAndInflate`, `sliceZeroCopy`, `withInserted`,
// `getTokensInRange`, `getPresentation` and `getInlineStyle`. The model-level
// encoded store is ported alongside it as
// `ModelLineEncodedTokens` / `TextModelTokenization` in
// `editor_view/text_model_tokens.dart` (end-offset pairs + end state, filled
// through `safeTokenizeEncodedLine`; `Monaco.colorizeModelLine` consumes it
// through `ModelLineEncodedTokens.toLineTokens`, which wraps this class).
// Feeding encoded metadata back into the typed editor renderer stays a
// remaining MON-CORE-01 gap; wave141 feeds the classic wrapper into the
// encoded store for classic supports while the typed store keeps the editor
// renderer working.
//
// Upstream references for the wave140 helpers:
//   * `common/tokens/lineTokens.ts:17-45` `IViewLineTokens` — the view-facing
//     interface implemented by `LineTokens` and by the file-private
//     `SliceLineTokens`;
//   * `:99-247` `LineTokens.inflate` (`return this`), `sliceAndInflate`
//     (`new SliceLineTokens(this, startOffset, endOffset, deltaOffset)`),
//     `sliceZeroCopy(range)` (`sliceAndInflate(range.start,
//     range.endExclusive, 0)`), `withInserted(insertTokens)` (sorted inserts,
//     `<=` puts an original token end before an insert at the same offset),
//     `getTokensInRange(range)` (`TokenArrayBuilder` over the token ranges
//     intersected with `range`, adding the intersection *length* with the
//     token's metadata), `forEach`;
//   * `:249-396` `SliceLineTokens`: shares `_source`, clamps end offsets with
//     `Math.min(endOffset, sourceEnd) - startOffset + deltaOffset`, subtracts
//     `_firstTokenIndex` from `findTokenIndexAtOffset`, and re-slices the
//     token text at both ends;
//   * `encodedTokenAttributes.ts:146-193` `TokenMetadata.getInlineStyleFromMetadata`
//     (`color: ${colorMap[foreground]};` + italic/bold/underline/
//     strikethrough fragments, no space after `text-decoration:`),
//     `getPresentationFromMetadata` (`ITokenPresentation`);
//   * `:411-570` `TokenArray`, `TokenInfo`, `TokenArrayBuilder` (length-based
//     token array returned by `getTokensInRange`; `toLineTokens` uses
//     `LineTokens.createFromTextAndMetadata`), and the static helpers
//     `LineTokens.createEmpty` / `createFromTextAndMetadata`.

import '../../diff/offset_range.dart' show OffsetRange;
import '../../textmate/encoded_token_attributes.dart';
import 'tokenization_types.dart';

/// Upstream `ILanguageIdCodec`'s decoder half
/// (`src/vs/editor/common/languages.ts`): turns the 8-bit language id in
/// metadata back into a language id string.
///
/// The standalone facade's `LanguageIdCodec` implements this, so encoded
/// consumers running through `Monaco` pass `monaco.languages.languageIdCodec`.
abstract interface class LanguageIdDecoder {
  String decodeLanguageId(int languageId);
}

/// 1:1: upstream `IViewLineTokens` (`common/tokens/lineTokens.ts:17-45`):
/// the read-only, view-facing contract of a tokenized line.
///
/// [EncodedLineTokens] (upstream `LineTokens`) implements it, and the slice
/// view returned by [EncodedLineTokens.sliceAndInflate] /
/// [EncodedLineTokens.sliceZeroCopy] (upstream file-private
/// `SliceLineTokens`) implements it by forwarding to its source. Like
/// upstream, the interface carries only the read methods; `inflate`,
/// `sliceAndInflate`, `sliceZeroCopy`, `withInserted` and `getTokensInRange`
/// belong to `LineTokens` itself, while a slice only answers the interface.
abstract interface class ViewLineTokens {
  LanguageIdDecoder get languageIdDecoder;
  bool equals(ViewLineTokens other);
  int getCount();
  int getStandardTokenType(int tokenIndex);
  int getForeground(int tokenIndex);
  int getEndOffset(int tokenIndex);
  String getClassName(int tokenIndex);
  String getInlineStyle(int tokenIndex, List<String?> colorMap);
  TokenPresentation getPresentation(int tokenIndex);
  int findTokenIndexAtOffset(int offset);
  String getLineContent();
  int getMetadata(int tokenIndex);
  String getLanguageId(int tokenIndex);
  String getTokenText(int tokenIndex);
  void forEach(void Function(int tokenIndex) callback);
}

/// 1:1 (contained subset): editor `LineTokens`
/// (`src/vs/editor/common/tokens/lineTokens.ts:99-247`) for the encoded
/// metadata stream.
///
/// [tokens] is the *end-offset* layout `[endOffset, metadata, ...]` produced by
/// [convertToEndOffset] / [fromStartOffsets]. Token `i` covers
/// `[getStartOffset(i), getEndOffset(i))`; `getStartOffset(0)` is 0 and
/// `getStartOffset(i)` is token `i - 1`'s end offset.
///
/// Like upstream, the constructor does not validate the pair count or clamp
/// the offsets: it stores the list as given (upstream reports
/// `Token length and text length do not match!` through `onUnexpectedError`
/// when the last end differs from the text length, but still constructs the
/// object). Consumers that need well-formed end offsets build one through
/// [EncodedLineTokens.fromStartOffsets] or [EncodedLineTokens.fromEncodedResult].
class EncodedLineTokens implements ViewLineTokens {
  EncodedLineTokens(this._tokens, this.text, this.languageIdDecoder);

  /// Builds the end-offset representation directly from a provider's
  /// start-offset pairs (`[startIndex, metadata, ...]`) and the line text,
  /// i.e. `new LineTokens(LineTokens.convertToEndOffset(tokens, text.length),
  /// text, decoder)`.
  ///
  /// The caller's list is never mutated: [convertToEndOffset] runs on a copy.
  factory EncodedLineTokens.fromStartOffsets(
    List<int> startOffsetTokens,
    String text,
    LanguageIdDecoder decoder,
  ) => EncodedLineTokens(
    endOffsetTokens(startOffsetTokens, text.length),
    text,
    decoder,
  );

  /// Builds the end-offset representation from an [EncodedTokenizationResult]
  /// (`[startIndex, metadata, ...]`), the way upstream's `safeTokenize` and
  /// `_actualColorize` wrap a provider result in `LineTokens`.
  factory EncodedLineTokens.fromEncodedResult(
    EncodedTokenizationResult result,
    String text,
    LanguageIdDecoder decoder,
  ) => EncodedLineTokens.fromStartOffsets(result.tokens, text, decoder);

  /// 1:1: `LineTokens.createEmpty(lineContent, decoder)`
  /// (`common/tokens/lineTokens.ts:47-55`): one token covering the whole line
  /// with [defaultTokenMetadata].
  factory EncodedLineTokens.createEmpty(
    String lineContent,
    LanguageIdDecoder decoder,
  ) => EncodedLineTokens(
    <int>[lineContent.length, defaultTokenMetadata],
    lineContent,
    decoder,
  );

  /// 1:1: `LineTokens.createFromTextAndMetadata(data, decoder)`
  /// (`common/tokens/lineTokens.ts:57-70`): builds end-offset pairs from
  /// `(text, metadata)` entries, concatenating the texts and accumulating
  /// their lengths (the caller's data is not mutated).
  factory EncodedLineTokens.createFromTextAndMetadata(
    List<TokenTextMetadata> data,
    LanguageIdDecoder decoder,
  ) {
    int offset = 0;
    final StringBuffer fullText = StringBuffer();
    final List<int> tokens = <int>[];
    for (final TokenTextMetadata entry in data) {
      offset += entry.text.length;
      tokens
        ..add(offset)
        ..add(entry.metadata);
      fullText.write(entry.text);
    }
    return EncodedLineTokens(tokens, fullText.toString(), decoder);
  }

  /// 1:1: `LineTokens.defaultTokenMetadata`
  /// (`common/tokens/lineTokens.ts:86-93`): no font style, default foreground
  /// and background, language id 0, standard token type Other.
  ///
  /// `0x02008000` — the same word
  /// `nullTokenizeEncodedMetadata(LanguageId.nullId)` produces.
  static const int defaultTokenMetadata = 0x02008000;

  /// 1:1: `LineTokens.convertToEndOffset(tokens, lineTextLength)`
  /// (`common/tokens/lineTokens.ts:55-62`).
  ///
  /// Mutates [tokens] in place, exactly like upstream's `Uint32Array` version
  /// (`tokenCount = tokens.length >>> 1`; each pair's offset is replaced by
  /// the next pair's; the last pair's offset is set to [lineTextLength]):
  ///
  /// * the first token's start index is dropped — the first token starts at
  ///   0 regardless of the provider's first offset (`getStartOffset(0) == 0`);
  /// * every remaining token's end offset is the *next* token's start index;
  /// * the last token's end offset is set to [lineTextLength], which extends
  ///   it when the provider's last start was before the line end and shortens
  ///   it when the provider's last start was past the line end;
  /// * no other clamping or monotonicity repair happens: a malformed provider
  ///   with decreasing/out-of-range intermediate starts keeps those values
  ///   (upstream `convertToEndOffset` does not normalize either; the
  ///   `_toClassicTokens` / `_toBinaryTokens` adapters do that separately for
  ///   classic scopes);
  /// * an empty token list is a no-op (upstream's typed-array store of
  ///   `tokens[-2]` is a no-op; Dart must not throw on the negative index);
  /// * an odd trailing element (not a complete pair) is ignored by the
  ///   `length >>> 1` pair count and left untouched, like upstream.
  static void convertToEndOffset(List<int> tokens, int lineTextLength) {
    final int tokenCount = tokens.length ~/ 2;
    final int lastTokenIndex = tokenCount - 1;
    for (int tokenIndex = 0; tokenIndex < lastTokenIndex; tokenIndex++) {
      tokens[tokenIndex << 1] = tokens[(tokenIndex + 1) << 1];
    }
    if (lastTokenIndex >= 0) {
      tokens[lastTokenIndex << 1] = lineTextLength;
    }
  }

  /// Non-mutating [convertToEndOffset]: returns a new list with the end-offset
  /// layout for [startOffsetTokens]. Used by the registry's safe encoded
  /// accessor (upstream `safeTokenize` mutates its result in place; the port
  /// copies so provider-owned lists are not modified).
  static List<int> endOffsetTokens(
    List<int> startOffsetTokens,
    int lineTextLength,
  ) {
    final List<int> tokens = List<int>.of(startOffsetTokens);
    convertToEndOffset(tokens, lineTextLength);
    return tokens;
  }

  /// 1:1: `TokenMetadata.getClassNameFromMetadata`
  /// (`encodedTokenAttributes.ts:125-144`): `mtk<foreground>` followed by
  /// `mtki` (italic), `mtkb` (bold), `mtku` (underline), `mtks`
  /// (strikethrough) when the corresponding [FontStyle] bit is set.
  static String classNameFromMetadata(int metadata) {
    final int foreground = EncodedTokenAttributes.getForeground(metadata);
    final StringBuffer className = StringBuffer('mtk$foreground');
    final int fontStyle = EncodedTokenAttributes.getFontStyle(metadata);
    if (fontStyle & FontStyle.italic != 0) className.write(' mtki');
    if (fontStyle & FontStyle.bold != 0) className.write(' mtkb');
    if (fontStyle & FontStyle.underline != 0) className.write(' mtku');
    if (fontStyle & FontStyle.strikethrough != 0) className.write(' mtks');
    return className.toString();
  }

  /// 1:1: `TokenMetadata.getInlineStyleFromMetadata(metadata, colorMap)`
  /// (`encodedTokenAttributes.ts:146-169`):
  ///
  /// ```ts
  /// let result = `color: ${colorMap[foreground]};`;
  /// if (fontStyle & FontStyle.Italic) result += 'font-style: italic;';
  /// if (fontStyle & FontStyle.Bold) result += 'font-weight: bold;';
  /// ...
  /// if (textDecoration) result += `text-decoration:${textDecoration};`;
  /// ```
  ///
  /// The fragments are concatenated with no whitespace between them; the
  /// `text-decoration` property has no space after its colon and lists
  /// `underline` before `line-through` (`' underline'` + `' line-through'`).
  /// [colorMap] is the theme's colour table (`List<String?>` in the port, the
  /// same shape `TokenizationRegistry.getColorMap` returns), indexed by the
  /// token's foreground [ColorId]; entries are interpolated verbatim.
  static String inlineStyleFromMetadata(
    int metadata,
    List<String?> colorMap,
  ) {
    final int foreground = EncodedTokenAttributes.getForeground(metadata);
    final int fontStyle = EncodedTokenAttributes.getFontStyle(metadata);
    String result = 'color: ${colorMap[foreground]};';
    if (fontStyle & FontStyle.italic != 0) {
      result += 'font-style: italic;';
    }
    if (fontStyle & FontStyle.bold != 0) {
      result += 'font-weight: bold;';
    }
    String textDecoration = '';
    if (fontStyle & FontStyle.underline != 0) {
      textDecoration += ' underline';
    }
    if (fontStyle & FontStyle.strikethrough != 0) {
      textDecoration += ' line-through';
    }
    if (textDecoration.isNotEmpty) {
      result += 'text-decoration:$textDecoration;';
    }
    return result;
  }

  /// 1:1: `TokenMetadata.getPresentationFromMetadata(metadata)`
  /// (`encodedTokenAttributes.ts:171-183`): the foreground id and the four
  /// individual [FontStyle] bits as an [ITokenPresentation].
  static TokenPresentation presentationFromMetadata(int metadata) {
    final int foreground = EncodedTokenAttributes.getForeground(metadata);
    final int fontStyle = EncodedTokenAttributes.getFontStyle(metadata);
    return TokenPresentation(
      foreground: foreground,
      italic: fontStyle & FontStyle.italic != 0,
      bold: fontStyle & FontStyle.bold != 0,
      underline: fontStyle & FontStyle.underline != 0,
      strikethrough: fontStyle & FontStyle.strikethrough != 0,
    );
  }

  final List<int> _tokens;

  /// The line content these tokens cover (`_text` upstream).
  final String text;

  @override
  final LanguageIdDecoder languageIdDecoder;

  int get _tokensCount => _tokens.length ~/ 2;

  /// 1:1: `LineTokens.getCount()`.
  @override
  int getCount() => _tokensCount;

  /// 1:1: `LineTokens.getTextLength()`.
  int getTextLength() => text.length;

  /// 1:1: `LineTokens.getLineContent()`.
  @override
  String getLineContent() => text;

  /// 1:1: `LineTokens.getStartOffset(tokenIndex)`.
  ///
  /// Token 0 starts at offset 0; token `i > 0` starts at token `i - 1`'s end
  /// offset (the end-offset layout stores no separate start).
  int getStartOffset(int tokenIndex) {
    if (tokenIndex > 0) return _tokens[(tokenIndex - 1) << 1];
    return 0;
  }

  /// 1:1: `LineTokens.getEndOffset(tokenIndex)`.
  @override
  int getEndOffset(int tokenIndex) => _tokens[tokenIndex << 1];

  /// 1:1: `LineTokens.getMetadata(tokenIndex)`.
  @override
  int getMetadata(int tokenIndex) => _tokens[(tokenIndex << 1) + 1];

  /// 1:1: `LineTokens.getLanguageId(tokenIndex)`: decodes the 8-bit language
  /// slot of the token's metadata through [languageIdDecoder].
  @override
  String getLanguageId(int tokenIndex) => languageIdDecoder.decodeLanguageId(
    EncodedTokenAttributes.getLanguageId(getMetadata(tokenIndex)),
  );

  /// 1:1: `LineTokens.getStandardTokenType(tokenIndex)` (upstream
  /// `TokenMetadata.getTokenType`).
  @override
  int getStandardTokenType(int tokenIndex) =>
      EncodedTokenAttributes.getTokenType(getMetadata(tokenIndex));

  /// Alias of [getStandardTokenType] under upstream `TokenMetadata`'s name
  /// (`getTokenType`), for callers that read the metadata-word helper.
  int getTokenType(int tokenIndex) => getStandardTokenType(tokenIndex);

  /// 1:1: `LineTokens.getForeground(tokenIndex)`.
  @override
  int getForeground(int tokenIndex) =>
      EncodedTokenAttributes.getForeground(getMetadata(tokenIndex));

  /// The token's background colour id (`TokenMetadata.getBackground`). The
  /// port's HTML colorizer renders only foreground + font-style classes
  /// (`TokenMetadata.getClassNameFromMetadata`), so this is exposed for
  /// metadata inspection rather than for styling.
  int getBackground(int tokenIndex) =>
      EncodedTokenAttributes.getBackground(getMetadata(tokenIndex));

  /// The token's [FontStyle] bits (`TokenMetadata.getFontStyle`).
  int getFontStyle(int tokenIndex) =>
      EncodedTokenAttributes.getFontStyle(getMetadata(tokenIndex));

  /// 1:1: `LineTokens.getClassName(tokenIndex)` — the CSS classes
  /// `TokenMetadata.getClassNameFromMetadata` produces; this is what
  /// upstream `renderViewLine` writes into each `<span>`'s `class`.
  @override
  String getClassName(int tokenIndex) =>
      classNameFromMetadata(getMetadata(tokenIndex));

  /// 1:1: `LineTokens.getInlineStyle(tokenIndex, colorMap)`
  /// (`common/tokens/lineTokens.ts:207-210`):
  /// `TokenMetadata.getInlineStyleFromMetadata(metadata, colorMap)` — see
  /// [inlineStyleFromMetadata] for the exact fragment layout.
  @override
  String getInlineStyle(int tokenIndex, List<String?> colorMap) =>
      inlineStyleFromMetadata(getMetadata(tokenIndex), colorMap);

  /// 1:1: `LineTokens.getPresentation(tokenIndex)`
  /// (`common/tokens/lineTokens.ts:212-215`):
  /// `TokenMetadata.getPresentationFromMetadata(metadata)` — see
  /// [presentationFromMetadata].
  @override
  TokenPresentation getPresentation(int tokenIndex) =>
      presentationFromMetadata(getMetadata(tokenIndex));

  /// 1:1: `LineTokens.getTokenText(tokenIndex)`:
  /// `_text.substring(getStartOffset(i), getEndOffset(i))`.
  @override
  String getTokenText(int tokenIndex) {
    final int start = getStartOffset(tokenIndex);
    final int end = getEndOffset(tokenIndex);
    if (start >= end || start < 0 || end > text.length) {
      // Upstream JS `substring` clamps an out-of-range end to the text length
      // and swaps start/end when start > end; Dart's `substring` throws. Keep
      // the value safe for malformed provider metadata.
      final int safeStart = start.clamp(0, text.length);
      final int safeEnd = end.clamp(safeStart, text.length);
      return text.substring(safeStart, safeEnd);
    }
    return text.substring(start, end);
  }

  /// 1:1: `LineTokens.findTokenIndexAtOffset(offset)` — see
  /// [findIndexInEncodedTokens] for the search rules.
  @override
  int findTokenIndexAtOffset(int offset) =>
      findIndexInEncodedTokens(_tokens, offset);

  /// 1:1: `LineTokens.forEach(callback)`: invokes [callback] for every token
  /// index from 0 to `getCount() - 1`.
  @override
  void forEach(void Function(int tokenIndex) callback) {
    final int tokenCount = getCount();
    for (int tokenIndex = 0; tokenIndex < tokenCount; tokenIndex++) {
      callback(tokenIndex);
    }
  }

  /// 1:1: `LineTokens.inflate()` (`common/tokens/lineTokens.ts:231-233`):
  /// a full [LineTokens] is already a view over its token store, so it returns
  /// itself. Only the slice representation returned by [sliceAndInflate]
  /// needs a separate object; this class is that "inflated" concrete view.
  ViewLineTokens inflate() => this;

  /// 1:1: `LineTokens.sliceAndInflate(startOffset, endOffset, deltaOffset)`
  /// (`common/tokens/lineTokens.ts:235-237`): a view over the tokens of this
  /// line between [startOffset] (inclusive) and [endOffset] (exclusive),
  /// shifting every reported end offset by [deltaOffset].
  ///
  /// The returned view shares this token store (zero copy): its
  /// `getLineContent()` is `text.substring(startOffset, endOffset)`, its
  /// `getEndOffset(i)` is `min(endOffset, sourceEnd) - startOffset +
  /// deltaOffset`, and its `getTokenText(i)` is re-sliced at both ends. It
  /// implements the same [ViewLineTokens] read contract as this class; use
  /// [sliceZeroCopy] when the offsets come from an [OffsetRange].
  ViewLineTokens sliceAndInflate(
    int startOffset,
    int endOffset,
    int deltaOffset,
  ) => _SliceEncodedLineTokens(this, startOffset, endOffset, deltaOffset);

  /// 1:1: `LineTokens.sliceZeroCopy(range)` (`common/tokens/lineTokens.ts:
  /// 239-241`): `sliceAndInflate(range.start, range.endExclusive, 0)`.
  ViewLineTokens sliceZeroCopy(OffsetRange range) =>
      sliceAndInflate(range.start, range.endExclusive, 0);

  /// 1:1: `LineTokens.withInserted(insertTokens)` (`common/tokens/lineTokens.ts:
  /// 246-292`): returns a new [EncodedLineTokens] with the sorted
  /// [insertTokens] spliced into this line's token stream, re-laying out the
  /// original text and metadata around them.
  ///
  /// * An empty insertion list returns this instance unchanged.
  /// * [insertTokens] must be sorted by offset; equal offsets are allowed and
  ///   are emitted in list order.
  /// * The loop compares `nextOriginalTokenEndOffset <= nextInsertToken.offset`:
  ///   an original token that *ends* at the insertion offset is emitted first,
  ///   then the insert follows as its own token. An insert inside a token
  ///   splits that token at [InsertedToken.offset] (the original metadata is
  ///   repeated for the prefix and continues for the suffix, exactly as
  ///   upstream does).
  /// * An insert past the end of the original line continues to be appended
  ///   after the last original token; [EncodedLineTokens.getTokenText] clamps
  ///   the last offset the same way [convertToEndOffset] does.
  /// * The returned object shares this line's [languageIdDecoder] and its
  ///   list is independent of both this token list and the insert list.
  EncodedLineTokens withInserted(List<InsertedToken> insertTokens) {
    if (insertTokens.isEmpty) {
      return this;
    }

    int nextOriginalTokenIdx = 0;
    int nextInsertTokenIdx = 0;
    final StringBuffer newText = StringBuffer();
    final List<int> newTokens = <int>[];

    int originalEndOffset = 0;
    while (true) {
      final int nextOriginalTokenEndOffset =
          nextOriginalTokenIdx < _tokensCount
              ? _tokens[nextOriginalTokenIdx << 1]
              : -1;
      final InsertedToken? nextInsertToken =
          nextInsertTokenIdx < insertTokens.length
              ? insertTokens[nextInsertTokenIdx]
              : null;

      if (nextOriginalTokenEndOffset != -1 &&
          (nextInsertToken == null ||
              nextOriginalTokenEndOffset <= nextInsertToken.offset)) {
        // original token ends before next insert token
        newText.write(text.substring(originalEndOffset, nextOriginalTokenEndOffset));
        final int metadata = _tokens[(nextOriginalTokenIdx << 1) + 1];
        newTokens
          ..add(newText.length)
          ..add(metadata);
        nextOriginalTokenIdx++;
        originalEndOffset = nextOriginalTokenEndOffset;
      } else if (nextInsertToken != null) {
        if (nextInsertToken.offset > originalEndOffset) {
          // insert token is in the middle of the next token.
          newText.write(text.substring(originalEndOffset, nextInsertToken.offset));
          final int metadata = _tokens[(nextOriginalTokenIdx << 1) + 1];
          newTokens
            ..add(newText.length)
            ..add(metadata);
          originalEndOffset = nextInsertToken.offset;
        }

        newText.write(nextInsertToken.text);
        newTokens
          ..add(newText.length)
          ..add(nextInsertToken.tokenMetadata);
        nextInsertTokenIdx++;
      } else {
        break;
      }
    }

    return EncodedLineTokens(
      newTokens,
      newText.toString(),
      languageIdDecoder,
    );
  }

  /// 1:1: `LineTokens.getTokensInRange(range)` (`common/tokens/lineTokens.ts:
  /// 294-310`): the intersection of each token covering [range] with [range],
  /// as a [TokenArray] of `(length, metadata)` entries.
  ///
  /// The walk runs from `findTokenIndexAtOffset(range.start)` through
  /// `findTokenIndexAtOffset(range.endExclusive)` inclusive, adding only the
  /// positive intersection lengths (`OffsetRange.intersectionLength`); a
  /// range entirely inside one token therefore yields that token's metadata
  /// with the range length, and an empty/out-of-line range yields an empty
  /// array.
  TokenArray getTokensInRange(OffsetRange range) {
    final TokenArrayBuilder builder = TokenArrayBuilder();

    final int startTokenIndex = findTokenIndexAtOffset(range.start);
    final int endTokenIndex = findTokenIndexAtOffset(range.endExclusive);

    for (int tokenIndex = startTokenIndex;
        tokenIndex <= endTokenIndex;
        tokenIndex++) {
      final OffsetRange tokenRange = OffsetRange(
        getStartOffset(tokenIndex),
        getEndOffset(tokenIndex),
      );
      final int length = tokenRange.intersectionLength(range);
      if (length > 0) {
        builder.add(length, getMetadata(tokenIndex));
      }
    }

    return builder.build();
  }

  /// 1:1: `LineTokens.slicedEquals(other, sliceFromTokenIndex,
  /// sliceTokenCount)` (`common/tokens/lineTokens.ts:145-160`): true when the
  /// two lines have identical text and token count, and the
  /// [sliceTokenCount] `(endOffset, metadata)` pairs starting at
  /// [sliceFromTokenIndex] are equal.
  ///
  /// The text/token-count precondition is upstream's: a slice compares the
  /// *whole* source lines first (`this._text !== other._text` and
  /// `this._tokensCount !== other._tokensCount`), not just the sliced text.
  bool slicedEquals(
    EncodedLineTokens other,
    int sliceFromTokenIndex,
    int sliceTokenCount,
  ) {
    if (text != other.text) return false;
    if (_tokensCount != other._tokensCount) return false;
    final int from = sliceFromTokenIndex << 1;
    final int to = from + (sliceTokenCount << 1);
    for (int i = from; i < to; i++) {
      if (_tokens[i] != other._tokens[i]) return false;
    }
    return true;
  }

  /// 1:1: `LineTokens.equals(other)` — same text, same token count and same
  /// `(endOffset, metadata)` pairs (upstream's `slicedEquals` over the full
  /// range).
  ///
  /// Upstream `LineTokens.equals` only recognizes another `LineTokens`
  /// (`other instanceof LineTokens`); a slice view returns false.
  @override
  bool equals(ViewLineTokens other) {
    if (other is EncodedLineTokens) {
      return slicedEquals(other, 0, _tokensCount);
    }
    return false;
  }

  @override
  String toString() {
    final StringBuffer result = StringBuffer();
    forEach((int i) {
      result
        ..write('[')
        ..write(getTokenText(i))
        ..write(']{')
        ..write(getClassName(i))
        ..write('}');
    });
    return result.toString();
  }
}

/// One `(text, metadata)` entry for [EncodedLineTokens.createFromTextAndMetadata]
/// (upstream's inline `{ text: string; metadata: number }` input type,
/// `common/tokens/lineTokens.ts:57-70`).
class TokenTextMetadata {
  const TokenTextMetadata({required this.text, required this.metadata});

  final String text;
  final int metadata;
}

/// One insertion for [EncodedLineTokens.withInserted] — the upstream inline
/// type `{ offset: number; text: string; tokenMetadata: number }`
/// (`common/tokens/lineTokens.ts:246-247`).
class InsertedToken {
  const InsertedToken({
    required this.offset,
    required this.text,
    required this.tokenMetadata,
  });

  /// Offset in the *original* line where [text] is inserted. Insertions must
  /// be sorted by this value.
  final int offset;

  /// The inserted text; it may be empty (a zero-length metadata marker).
  final String text;

  /// The metadata word the inserted text receives (upstream `tokenMetadata`).
  final int tokenMetadata;
}

/// 1:1: upstream `SliceLineTokens` (`common/tokens/lineTokens.ts:249-396`, a
/// file-private class in TS): the zero-copy view returned by
/// [EncodedLineTokens.sliceAndInflate] / [EncodedLineTokens.sliceZeroCopy].
///
/// It shares the source [EncodedLineTokens] token list (no copy), exposes
/// `text.substring(startOffset, endOffset)` as its line content, reports end
/// offsets clamped to [endOffset] and shifted by [deltaOffset], and forwards
/// metadata / class / style / presentation reads to the source token at
/// `_firstTokenIndex + tokenIndex`. `findTokenIndexAtOffset` translates the
/// offset back into source coordinates (`offset + startOffset - deltaOffset`)
/// and subtracts `_firstTokenIndex`.
///
/// `_firstTokenIndex` is `source.findTokenIndexAtOffset(startOffset)`; the
/// token count walks source tokens from there while their *start* offset is
/// below [endOffset] (so a token starting exactly at [endOffset] is excluded).
/// Like upstream, the slice does not validate `startOffset <= endOffset`; the
/// constructor only counts tokens.
class _SliceEncodedLineTokens implements ViewLineTokens {
  factory _SliceEncodedLineTokens(
    EncodedLineTokens source,
    int startOffset,
    int endOffset,
    int deltaOffset,
  ) {
    final int firstTokenIndex = source.findTokenIndexAtOffset(startOffset);
    int tokensCount = 0;
    for (int i = firstTokenIndex, len = source.getCount(); i < len; i++) {
      final int tokenStartOffset = source.getStartOffset(i);
      if (tokenStartOffset >= endOffset) {
        break;
      }
      tokensCount++;
    }
    return _SliceEncodedLineTokens._(
      source,
      startOffset,
      endOffset,
      deltaOffset,
      firstTokenIndex,
      tokensCount,
    );
  }

  _SliceEncodedLineTokens._(
    this._source,
    this._startOffset,
    this._endOffset,
    this._deltaOffset,
    this._firstTokenIndex,
    this._tokensCount,
  );

  final EncodedLineTokens _source;
  final int _startOffset;
  final int _endOffset;
  final int _deltaOffset;
  final int _firstTokenIndex;
  final int _tokensCount;

  @override
  LanguageIdDecoder get languageIdDecoder => _source.languageIdDecoder;

  @override
  int getMetadata(int tokenIndex) =>
      _source.getMetadata(_firstTokenIndex + tokenIndex);

  @override
  String getLanguageId(int tokenIndex) =>
      _source.getLanguageId(_firstTokenIndex + tokenIndex);

  @override
  String getLineContent() =>
      _source.getLineContent().substring(_startOffset, _endOffset);

  @override
  bool equals(ViewLineTokens other) {
    if (other is _SliceEncodedLineTokens) {
      return _startOffset == other._startOffset &&
          _endOffset == other._endOffset &&
          _deltaOffset == other._deltaOffset &&
          _source.slicedEquals(
            other._source,
            _firstTokenIndex,
            _tokensCount,
          );
    }
    return false;
  }

  @override
  int getCount() => _tokensCount;

  @override
  int getStandardTokenType(int tokenIndex) =>
      _source.getStandardTokenType(_firstTokenIndex + tokenIndex);

  @override
  int getForeground(int tokenIndex) =>
      _source.getForeground(_firstTokenIndex + tokenIndex);

  @override
  int getEndOffset(int tokenIndex) {
    final int tokenEndOffset = _source.getEndOffset(
      _firstTokenIndex + tokenIndex,
    );
    final int clampedEndOffset =
        _endOffset < tokenEndOffset ? _endOffset : tokenEndOffset;
    return clampedEndOffset - _startOffset + _deltaOffset;
  }

  @override
  String getClassName(int tokenIndex) =>
      _source.getClassName(_firstTokenIndex + tokenIndex);

  @override
  String getInlineStyle(int tokenIndex, List<String?> colorMap) =>
      _source.getInlineStyle(_firstTokenIndex + tokenIndex, colorMap);

  @override
  TokenPresentation getPresentation(int tokenIndex) =>
      _source.getPresentation(_firstTokenIndex + tokenIndex);

  @override
  int findTokenIndexAtOffset(int offset) =>
      _source.findTokenIndexAtOffset(offset + _startOffset - _deltaOffset) -
      _firstTokenIndex;

  @override
  String getTokenText(int tokenIndex) {
    final int adjustedTokenIndex = _firstTokenIndex + tokenIndex;
    final int tokenStartOffset = _source.getStartOffset(adjustedTokenIndex);
    final int tokenEndOffset = _source.getEndOffset(adjustedTokenIndex);
    String text = _source.getTokenText(adjustedTokenIndex);
    if (tokenStartOffset < _startOffset) {
      text = text.substring(_startOffset - tokenStartOffset);
    }
    if (tokenEndOffset > _endOffset) {
      text = text.substring(
        0,
        text.length - (tokenEndOffset - _endOffset),
      );
    }
    return text;
  }

  @override
  void forEach(void Function(int tokenIndex) callback) {
    for (int tokenIndex = 0; tokenIndex < getCount(); tokenIndex++) {
      callback(tokenIndex);
    }
  }

  @override
  String toString() {
    final StringBuffer result = StringBuffer();
    forEach((int i) {
      result
        ..write('[')
        ..write(getTokenText(i))
        ..write(']{')
        ..write(getClassName(i))
        ..write('}');
    });
    return result.toString();
  }
}

/// 1:1: upstream `TokenInfo` (`common/tokens/lineTokens.ts:508-514`): one
/// length-based token entry of a [TokenArray] (`length` + `metadata`).
class TokenInfo {
  const TokenInfo(this.length, this.metadata);

  final int length;
  final int metadata;

  @override
  bool operator ==(Object other) =>
      other is TokenInfo &&
      other.length == length &&
      other.metadata == metadata;

  @override
  int get hashCode => Object.hash(length, metadata);

  @override
  String toString() => 'TokenInfo(length: $length, metadata: $metadata)';
}

/// 1:1: upstream `TokenArray` (`common/tokens/lineTokens.ts:431-506`): a
/// sequence of `(length, metadata)` tokens, the result of
/// [EncodedLineTokens.getTokensInRange].
///
/// Unlike [EncodedLineTokens] (which stores end offsets over a line text),
/// this carries only relative lengths, so it can annotate a range of text and
/// be sliced/appended cheaply. [toLineTokens] turns it back into a
/// [EncodedLineTokens] over the given [lineContent] through
/// [EncodedLineTokens.createFromTextAndMetadata].
class TokenArray {
  TokenArray._(this._tokenInfo);

  /// 1:1: `TokenArray.fromLineTokens(lineTokens)`: one entry per token with
  /// its `[startOffset, endOffset)` length and metadata.
  factory TokenArray.fromLineTokens(EncodedLineTokens lineTokens) {
    final List<TokenInfo> tokenInfo = <TokenInfo>[];
    for (int i = 0; i < lineTokens.getCount(); i++) {
      tokenInfo.add(
        TokenInfo(
          lineTokens.getEndOffset(i) - lineTokens.getStartOffset(i),
          lineTokens.getMetadata(i),
        ),
      );
    }
    return TokenArray.create(tokenInfo);
  }

  /// 1:1: `TokenArray.create(tokenInfo)`.
  factory TokenArray.create(List<TokenInfo> tokenInfo) =>
      TokenArray._(List<TokenInfo>.of(tokenInfo));

  final List<TokenInfo> _tokenInfo;

  /// 1:1: `TokenArray.toLineTokens(lineContent, decoder)`: rebuilds an
  /// [EncodedLineTokens] by walking the accumulated lengths over
  /// [lineContent] (`range.substring(lineContent)` per token).
  EncodedLineTokens toLineTokens(
    String lineContent,
    LanguageIdDecoder decoder,
  ) => EncodedLineTokens.createFromTextAndMetadata(
    map(
      (OffsetRange range, TokenInfo tokenInfo) => TokenTextMetadata(
        text: range.substring(lineContent),
        metadata: tokenInfo.metadata,
      ),
    ),
    decoder,
  );

  /// 1:1: `TokenArray.forEach(cb)`: invokes [callback] with the token's
  /// offset range (in accumulated-length coordinates) and its [TokenInfo].
  void forEach(void Function(OffsetRange range, TokenInfo tokenInfo) cb) {
    int lengthSum = 0;
    for (final TokenInfo tokenInfo in _tokenInfo) {
      final OffsetRange range = OffsetRange(
        lengthSum,
        lengthSum + tokenInfo.length,
      );
      cb(range, tokenInfo);
      lengthSum += tokenInfo.length;
    }
  }

  /// 1:1: `TokenArray.map(cb)`.
  List<T> map<T>(
    T Function(OffsetRange range, TokenInfo tokenInfo) cb,
  ) {
    final List<T> result = <T>[];
    int lengthSum = 0;
    for (final TokenInfo tokenInfo in _tokenInfo) {
      final OffsetRange range = OffsetRange(
        lengthSum,
        lengthSum + tokenInfo.length,
      );
      result.add(cb(range, tokenInfo));
      lengthSum += tokenInfo.length;
    }
    return result;
  }

  /// 1:1: `TokenArray.slice(range)`: the tokens intersecting [range], clipped
  /// at both ends (`length - deltaBefore - deltaAfter`). Tokens wholly before
  /// [range] are skipped; the walk stops once a token starts at or after
  /// `range.endExclusive`; tokens that only touch the range are excluded.
  TokenArray slice(OffsetRange range) {
    final List<TokenInfo> result = <TokenInfo>[];
    int lengthSum = 0;
    for (final TokenInfo tokenInfo in _tokenInfo) {
      final int tokenStart = lengthSum;
      final int tokenEndEx = tokenStart + tokenInfo.length;
      if (tokenEndEx > range.start) {
        if (tokenStart >= range.endExclusive) {
          break;
        }

        int deltaBefore = range.start - tokenStart;
        if (deltaBefore < 0) deltaBefore = 0;
        int deltaAfter = tokenEndEx - range.endExclusive;
        if (deltaAfter < 0) deltaAfter = 0;

        result.add(
          TokenInfo(
            tokenInfo.length - deltaBefore - deltaAfter,
            tokenInfo.metadata,
          ),
        );
      }

      lengthSum += tokenInfo.length;
    }
    return TokenArray.create(result);
  }

  /// 1:1: `TokenArray.append(other)`: concatenates the two entry lists.
  TokenArray append(TokenArray other) {
    final List<TokenInfo> result = <TokenInfo>[
      ..._tokenInfo,
      ...other._tokenInfo,
    ];
    return TokenArray.create(result);
  }
}

/// 1:1: upstream `TokenArrayBuilder` (`common/tokens/lineTokens.ts:516-534`):
/// collect `(length, metadata)` entries and build a [TokenArray].
class TokenArrayBuilder {
  final List<TokenInfo> _tokens = <TokenInfo>[];

  /// 1:1: `TokenArrayBuilder.add(length, metadata)`.
  void add(int length, int metadata) {
    _tokens.add(TokenInfo(length, metadata));
  }

  /// 1:1: `TokenArrayBuilder.build()`.
  TokenArray build() => TokenArray.create(_tokens);
}

/// 1:1: `LineTokens.findIndexInTokensArray(tokens, desiredIndex)`
/// (`common/tokens/lineTokens.ts:61-84`) over the flat end-offset pairs.
///
/// * a token list of fewer than two tokens (empty or one token) has no
///   boundary to search, so token 0 is returned;
/// * binary search over `tokens[(mid << 1)]` (the end offset): when the end
///   offset equals [offset], the *next* token is returned (`mid + 1`) because
///   the wanted offset is the first character of that next token;
/// * otherwise the first token whose end offset is greater than [offset] is
///   returned, clamping at the last token; an offset past the line end stays
///   on the last token, and a negative offset stays on token 0.
int findIndexInEncodedTokens(List<int> tokens, int offset) {
  if (tokens.length <= 2) return 0;
  int low = 0;
  int high = (tokens.length ~/ 2) - 1;
  while (low < high) {
    final int mid = low + ((high - low) >> 1);
    final int endOffset = tokens[mid << 1];
    if (endOffset == offset) {
      return mid + 1;
    } else if (endOffset < offset) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low;
}
