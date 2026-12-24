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
  // upstream's `result: number[]`, plus the grammar span each segment came
  // from. The template is not part of upstream's numeric metadata: it carries
  // the port's CSS-facing `SyntaxSpan` styling (font/padding box/radii) that a
  // token-style merge must not drop, because semantic tokens only override
  // foreground/background/font-style.
  final List<int> result = <int>[];
  final List<SyntaxSpan?> templates = <SyntaxSpan?>[];
  int lastEndOffset = 0;

  void emitToken(
    int endOffset,
    int foreground,
    int? background,
    int fontStyle,
    SyntaxSpan? template,
  ) {
    if (endOffset <= lastEndOffset) return;
    lastEndOffset = endOffset;
    result
      ..add(endOffset)
      ..add(foreground)
      ..add(background ?? -1)
      ..add(fontStyle);
    templates.add(template);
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

    // 1:1: `TokenMetadata.getFontStyle(bMetadata)` — the 4 packed bits at
    // `FONT_STYLE_OFFSET`, already in `SyntaxSpan`'s 1/2/4/8 mask. Upstream
    // merges `bMetadata` itself, so the packed bits are the source of truth.
    final int semanticFontStyleValue =
        (metadata & SemanticTokenMetadata.fontStyleMask) >>
            SemanticTokenMetadata.fontStyleOffset;
    int mergeFontStyle(int grammarFontStyle) =>
        (grammarFontStyle & ~fontStyleMask) |
        (semanticFontStyleValue & fontStyleMask);

    final int? semanticForeground = style.foreground;
    final int? semanticBackground = style.background;

    // Push the grammar spans that end at or before this semantic token.
    while (grammarIndex < grammarLength &&
        grammarSpans[grammarIndex].end <= startCharacter) {
      final SyntaxSpan span = grammarSpans[grammarIndex];
      emitToken(
        span.end,
        span.foreground,
        span.background,
        span.fontStyle,
        span,
      );
      grammarIndex++;
    }

    // A grammar span straddling `startCharacter` keeps its style up to the
    // semantic token's start (`aTokens.getStartOffset(aIndex) < bStartCharacter`).
    if (grammarIndex < grammarLength &&
        grammarSpans[grammarIndex].start < startCharacter) {
      final SyntaxSpan span = grammarSpans[grammarIndex];
      emitToken(
        startCharacter,
        span.foreground,
        span.background,
        span.fontStyle,
        span,
      );
    }

    // The grammar span covering `startCharacter` is what the semantic token
    // merges against; upstream keeps the last one it walked for the tail case.
    int? lastGrammarForeground;
    int? lastGrammarBackground;
    int lastGrammarFontStyle = 0;
    SyntaxSpan? lastGrammarSpan;

    // Every grammar span fully inside the semantic token is merged.
    while (grammarIndex < grammarLength &&
        grammarSpans[grammarIndex].end <= endCharacter) {
      final SyntaxSpan span = grammarSpans[grammarIndex];
      lastGrammarForeground = span.foreground;
      lastGrammarBackground = span.background;
      lastGrammarFontStyle = span.fontStyle;
      lastGrammarSpan = span;
      emitToken(
        span.end,
        useForeground ? (semanticForeground ?? span.foreground) : span.foreground,
        useBackground ? (semanticBackground ?? span.background) : span.background,
        mergeFontStyle(span.fontStyle),
        span,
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
      lastGrammarSpan = span;
      emitToken(
        endCharacter,
        useForeground ? (semanticForeground ?? span.foreground) : span.foreground,
        useBackground ? (semanticBackground ?? span.background) : span.background,
        mergeFontStyle(span.fontStyle),
        span,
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
        lastGrammarSpan,
      );
    }
  }

  // Remaining grammar spans.
  while (grammarIndex < grammarLength) {
    final SyntaxSpan span = grammarSpans[grammarIndex];
    emitToken(
      span.end,
      span.foreground,
      span.background,
      span.fontStyle,
      span,
    );
    grammarIndex++;
  }

  if (result.isEmpty) return grammarSpans;

  final List<SyntaxSpan> merged = <SyntaxSpan>[];
  int start = 0;
  for (int i = 0; i < result.length; i += 4) {
    final int end = result[i];
    if (end <= start) continue;
    final SyntaxSpan? template = templates[i ~/ 4];
    final int foreground = result[i + 1];
    final int background = result[i + 2];
    final int fontStyle = result[i + 3];
    merged.add(
      template == null
          ? SyntaxSpan(
              start: start,
              end: end,
              foreground: foreground,
              background: background < 0 ? null : background,
              fontStyle: fontStyle,
            )
          : template
                .withTokenStyle(
                  foreground: foreground,
                  background: background < 0 ? null : background,
                  fontStyle: fontStyle,
                )
                .withOffsets(start, end),
    );
    start = end;
  }
  return merged;
}

/// Fallback foreground for a semantic token that extends past every grammar span
/// (upstream merges against the *last* grammar token, so this only applies to a
/// line whose grammar spans are entirely empty, which callers guard against).
const int _defaultForeground = 0xFF000000;
