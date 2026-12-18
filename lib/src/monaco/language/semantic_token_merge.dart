// Merging semantic tokens over TextMate (grammar) tokens.
//
// 1:1 reference: VS Code `bfbf12b35b9`
//  * `src/vs/editor/common/tokens/sparseTokensStore.ts`
//    (`SparseTokensStore.addSparseTokens`) — the per-character merge that lets a
//    semantic token override only the properties it sets (`SEMANTIC_USE_*`) and
//    keep the grammar token's foreground/font style for the rest;
//  * `src/vs/editor/common/model/tokens/tokenizationTextModelPart.ts`
//    (`getLineTokens` = `_semanticTokens.addSparseTokens(lineNumber,
//    syntacticTokens)`).
//
// The merge rule, stated as upstream implements it: for every semantic token on
// the line, build `bMask` from the `SEMANTIC_USE_*` bits it set; the grammar
// token's properties are then `(aMetadata & ~bMask) | (bMetadata & bMask)`.
// A property the semantic token did not set therefore survives from the grammar
// token, which is exactly "semantic tokens override TextMate tokens".
//
// The port has no encoded 32-bit `LineTokens`; the grammar side is a
// [SyntaxSpan] list (offsets + ARGB foreground/background + font-style mask) and
// the semantic side is [SemanticTokenLineSpan] (the same coordinate space, with
// the resolved style plus its packed `SEMANTIC_USE_*` bits). The algorithm below
// is upstream's, and the produced [SyntaxSpan] list is what the renderer paints.

import '../editor_view/syntax_highlighter.dart' show SyntaxSpan;
import 'semantic_token_styling.dart';

/// 1:1: `SparseTokensStore.addSparseTokens(lineNumber, aTokens)`.
///
/// [grammarSpans] are the TextMate spans of one line (offsets are code-unit
/// indices into [lineText], half-open, sorted, non-overlapping);
/// [semanticSpans] are the line's semantic tokens in the same coordinate space.
///
/// Returns the merged span list covering the line, or [grammarSpans] unchanged
/// when there is nothing to merge (upstream: empty line, no semantic pieces, or
/// no semantic token for this line).
///
/// Upstream clamps the semantic range to the line length and never emits a token
/// whose end offset is not strictly greater than the previous one (`emitToken`
/// early-returns on `endOffset <= lastEndOffset`), which is what keeps
/// overlapping/stale semantic data from duplicating characters. Both behaviours
/// are preserved.
List<SyntaxSpan> mergeSemanticTokens(
  List<SyntaxSpan> grammarSpans,
  List<SemanticTokenLineSpan> semanticSpans,
  String lineText,
) {
  if (lineText.isEmpty) return grammarSpans;
  if (semanticSpans.isEmpty) return grammarSpans;

  final int textLength = lineText.length;
  // Flat `(end, foreground, background, fontStyle)` quadruples, exactly like
  // upstream's `result: number[]`.
  final List<int> result = <int>[];
  int lastEndOffset = 0;

  void emitToken(int endOffset, int foreground, int? background, int fontStyle) {
    if (endOffset <= lastEndOffset) return;
    lastEndOffset = endOffset;
    result
      ..add(endOffset)
      ..add(foreground)
      ..add(background ?? -1)
      ..add(fontStyle);
  }

  int grammarIndex = 0;
  final int grammarLength = grammarSpans.length;
  final int semanticLength = semanticSpans.length;

  for (int semanticIndex = 0;
      semanticIndex < semanticLength;
      semanticIndex++) {
    final SemanticTokenLineSpan semantic = semanticSpans[semanticIndex];
    // `bTokens is not validated yet, but aTokens is`: clamp to the line so the
    // merged offsets stay inside the grammar token stream.
    final int startCharacter =
        semantic.startCharacter < 0 ? 0 : semantic.startCharacter;
    final int endCharacter = semantic.endCharacter > textLength
        ? textLength
        : semantic.endCharacter;
    if (endCharacter <= startCharacter) continue;

    final int metadata = semantic.metadata;
    final SemanticTokenStyle style = semantic.style;
    final bool useItalic = (metadata & SemanticTokenMetadata.useItalic) != 0;
    final bool useBold = (metadata & SemanticTokenMetadata.useBold) != 0;
    final bool useUnderline = (metadata & SemanticTokenMetadata.useUnderline) != 0;
    final bool useStrikethrough =
        (metadata & SemanticTokenMetadata.useStrikethrough) != 0;
    final bool useForeground =
        (metadata & SemanticTokenMetadata.useForeground) != 0;
    final bool useBackground =
        (metadata & SemanticTokenMetadata.useBackground) != 0;

    int fontStyleMask = 0;
    if (useItalic) fontStyleMask |= 1;
    if (useBold) fontStyleMask |= 2;
    if (useUnderline) fontStyleMask |= 4;
    if (useStrikethrough) fontStyleMask |= 8;

    final int semanticFontStyleValue = _fontStyleBits(style);
    int mergeFontStyle(int grammarFontStyle) =>
        (grammarFontStyle & ~fontStyleMask) |
        (semanticFontStyleValue & fontStyleMask);

    final int? semanticForeground = style.foreground;
    final int? semanticBackground = style.background;

    // Push the grammar spans that end at or before this semantic token.
    while (grammarIndex < grammarLength &&
        grammarSpans[grammarIndex].end <= startCharacter) {
      final SyntaxSpan span = grammarSpans[grammarIndex];
      emitToken(span.end, span.foreground, span.background, span.fontStyle);
      grammarIndex++;
    }

    // A grammar span straddling `startCharacter` keeps its style up to the
    // semantic token's start (`aTokens.getStartOffset(aIndex) < bStartCharacter`).
    if (grammarIndex < grammarLength &&
        grammarSpans[grammarIndex].start < startCharacter) {
      final SyntaxSpan span = grammarSpans[grammarIndex];
      emitToken(startCharacter, span.foreground, span.background, span.fontStyle);
    }

    // The grammar span covering `startCharacter` is what the semantic token
    // merges against; upstream keeps the last one it walked for the tail case.
    int? lastGrammarForeground;
    int? lastGrammarBackground;
    int lastGrammarFontStyle = 0;

    // Every grammar span fully inside the semantic token is merged.
    while (grammarIndex < grammarLength &&
        grammarSpans[grammarIndex].end <= endCharacter) {
      final SyntaxSpan span = grammarSpans[grammarIndex];
      lastGrammarForeground = span.foreground;
      lastGrammarBackground = span.background;
      lastGrammarFontStyle = span.fontStyle;
      emitToken(
        span.end,
        useForeground ? (semanticForeground ?? span.foreground) : span.foreground,
        useBackground ? (semanticBackground ?? span.background) : span.background,
        mergeFontStyle(span.fontStyle),
      );
      grammarIndex++;
    }

    if (grammarIndex < grammarLength) {
      // A grammar span starts inside the semantic token: the semantic style
      // applies up to the semantic token's end, then the grammar span resumes.
      final SyntaxSpan span = grammarSpans[grammarIndex];
      lastGrammarForeground = span.foreground;
      lastGrammarBackground = span.background;
      lastGrammarFontStyle = span.fontStyle;
      emitToken(
        endCharacter,
        useForeground ? (semanticForeground ?? span.foreground) : span.foreground,
        useBackground ? (semanticBackground ?? span.background) : span.background,
        mergeFontStyle(span.fontStyle),
      );
      if (span.end == endCharacter) grammarIndex++;
    } else {
      // The semantic token runs past the last grammar span: extend the last
      // grammar style over it (upstream's `aMergeIndex` branch).
      final int baseForeground = lastGrammarForeground ?? _defaultForeground;
      emitToken(
        endCharacter,
        useForeground ? (semanticForeground ?? baseForeground) : baseForeground,
        useBackground ? (semanticBackground ?? lastGrammarBackground) : lastGrammarBackground,
        mergeFontStyle(lastGrammarFontStyle),
      );
    }
  }

  // Remaining grammar spans.
  while (grammarIndex < grammarLength) {
    final SyntaxSpan span = grammarSpans[grammarIndex];
    emitToken(span.end, span.foreground, span.background, span.fontStyle);
    grammarIndex++;
  }

  if (result.isEmpty) return grammarSpans;

  final List<SyntaxSpan> merged = <SyntaxSpan>[];
  int start = 0;
  for (int i = 0; i < result.length; i += 4) {
    final int end = result[i];
    if (end <= start) continue;
    final int background = result[i + 2];
    merged.add(
      SyntaxSpan(
        start: start,
        end: end,
        foreground: result[i + 1],
        background: background < 0 ? null : background,
        fontStyle: result[i + 3],
      ),
    );
    start = end;
  }
  return merged;
}

/// 1:1: the `FontStyle` bits of a resolved style, as the 4-bit mask
/// `SyntaxSpan.fontStyle` uses (`1` italic, `2` bold, `4` underline,
/// `8` strikethrough).
int _fontStyleBits(SemanticTokenStyle style) {
  int fontStyle = 0;
  if (style.italic ?? false) fontStyle |= 1;
  if (style.bold ?? false) fontStyle |= 2;
  if (style.underline ?? false) fontStyle |= 4;
  if (style.strikethrough ?? false) fontStyle |= 8;
  return fontStyle;
}

/// Fallback foreground for a semantic token that extends past every grammar span
/// (upstream merges against the *last* grammar token, so this only applies to a
/// line whose grammar spans are entirely empty, which callers guard against).
const int _defaultForeground = 0xFF000000;
