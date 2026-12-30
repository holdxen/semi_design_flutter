// 1:1 port of upstream `EditorLayoutInfo` / `EditorMinimapLayoutInfo` /
// `OverviewRulerPosition` and `EditorLayoutInfoComputer.computeLayout`
// (`src/vs/editor/common/config/editorOptions.ts:2556-2680,2747-3170`;
// `ICodeEditor.getLayoutInfo()` `editorBrowser.ts:1102`,
// `codeEditorWidget.ts:1472-1476`).
//
// Pure geometry: no Flutter import, so it can be unit-tested against the
// upstream `editorLayoutProvider.test.ts` expectations. The editable
// `SemiCodeEditor` computes its layout from live metrics/options through
// `EditorLayoutInfoComputer.computeLayout` (see `SemiCodeEditorStateOf.
// getLayoutInfo` / `SemiCodeEditorHandle.getLayoutInfo`).
//
// Port adaptations documented at the call site:
//  * `pixelRatio` is a parameter (upstream device pixel ratio); the editable
//    widget passes `1` (logical pixels) like the rest of the port.
//  * `minimapWidthOverride` lets the host supply the strip width it actually
//    reserved (the port's `SemiCodeEditor._minimapWidth` applies the upstream
//    `editorOptions.ts:2991-2992` equation verbatim since wave181 — the old
//    40px floor is gone); when null the upstream width formula is used verbatim.
//  * upstream's `ComputeOptionsMemory` fit/fill feedback loop is not modelled:
//    every call is a fresh computation (`memory: null` in `computeLayout`),
//    which is the same result for a first evaluation. The live port minimap
//    renderer still runs its own `computeMinimapLayout` in `editor_minimap.dart`.

/// Upstream `RenderMinimap` (`editorOptions.ts:2575-2579`).
enum RenderMinimap {
  none(0),
  text(1),
  blocks(2);

  const RenderMinimap(this.value);

  /// Numeric value upstream stores in the option (`None=0, Text=1, Blocks=2`).
  final int value;
}

/// Upstream `OverviewRulerPosition` (`editorOptions.ts:2556-2573`).
class OverviewRulerPosition {
  const OverviewRulerPosition({
    required this.width,
    required this.height,
    required this.top,
    required this.right,
  });

  /// Width of the overview ruler.
  final double width;

  /// Height of the overview ruler.
  final double height;

  /// Top position for the overview ruler.
  final double top;

  /// Right position for the overview ruler.
  final double right;

  @override
  bool operator ==(Object other) =>
      other is OverviewRulerPosition &&
      other.width == width &&
      other.height == height &&
      other.top == top &&
      other.right == right;

  @override
  int get hashCode => Object.hash(width, height, top, right);

  @override
  String toString() =>
      'OverviewRulerPosition(width: $width, height: $height, top: $top, '
      'right: $right)';
}

/// Upstream `EditorMinimapLayoutInfo` (`editorOptions.ts:2668-2683`).
class EditorMinimapLayoutInfo {
  const EditorMinimapLayoutInfo({
    required this.renderMinimap,
    required this.minimapLeft,
    required this.minimapWidth,
    required this.minimapHeightIsEditorHeight,
    required this.minimapIsSampling,
    required this.minimapScale,
    required this.minimapLineHeight,
    required this.minimapCanvasInnerWidth,
    required this.minimapCanvasInnerHeight,
    required this.minimapCanvasOuterWidth,
    required this.minimapCanvasOuterHeight,
  });

  final RenderMinimap renderMinimap;
  final double minimapLeft;
  final double minimapWidth;
  final bool minimapHeightIsEditorHeight;
  final bool minimapIsSampling;
  final double minimapScale;
  final double minimapLineHeight;
  final double minimapCanvasInnerWidth;
  final double minimapCanvasInnerHeight;
  final double minimapCanvasOuterWidth;
  final double minimapCanvasOuterHeight;

  @override
  bool operator ==(Object other) =>
      other is EditorMinimapLayoutInfo &&
      other.renderMinimap == renderMinimap &&
      other.minimapLeft == minimapLeft &&
      other.minimapWidth == minimapWidth &&
      other.minimapHeightIsEditorHeight == minimapHeightIsEditorHeight &&
      other.minimapIsSampling == minimapIsSampling &&
      other.minimapScale == minimapScale &&
      other.minimapLineHeight == minimapLineHeight &&
      other.minimapCanvasInnerWidth == minimapCanvasInnerWidth &&
      other.minimapCanvasInnerHeight == minimapCanvasInnerHeight &&
      other.minimapCanvasOuterWidth == minimapCanvasOuterWidth &&
      other.minimapCanvasOuterHeight == minimapCanvasOuterHeight;

  @override
  int get hashCode => Object.hash(
    renderMinimap,
    minimapLeft,
    minimapWidth,
    minimapHeightIsEditorHeight,
    minimapIsSampling,
    minimapScale,
    minimapLineHeight,
    minimapCanvasInnerWidth,
    minimapCanvasInnerHeight,
    minimapCanvasOuterWidth,
    minimapCanvasOuterHeight,
  );

  @override
  String toString() =>
      'EditorMinimapLayoutInfo(renderMinimap: $renderMinimap, '
      'minimapLeft: $minimapLeft, minimapWidth: $minimapWidth, '
      'minimapHeightIsEditorHeight: $minimapHeightIsEditorHeight, '
      'minimapIsSampling: $minimapIsSampling, minimapScale: $minimapScale, '
      'minimapLineHeight: $minimapLineHeight, '
      'minimapCanvasInnerWidth: $minimapCanvasInnerWidth, '
      'minimapCanvasInnerHeight: $minimapCanvasInnerHeight, '
      'minimapCanvasOuterWidth: $minimapCanvasOuterWidth, '
      'minimapCanvasOuterHeight: $minimapCanvasOuterHeight)';
}

/// Upstream `EditorLayoutInfo` (`editorOptions.ts:2584-2664`).
class EditorLayoutInfo {
  const EditorLayoutInfo({
    required this.width,
    required this.height,
    required this.glyphMarginLeft,
    required this.glyphMarginWidth,
    required this.glyphMarginDecorationLaneCount,
    required this.lineNumbersLeft,
    required this.lineNumbersWidth,
    required this.decorationsLeft,
    required this.decorationsWidth,
    required this.contentLeft,
    required this.contentWidth,
    required this.minimap,
    required this.viewportColumn,
    required this.isWordWrapMinified,
    required this.isViewportWrapping,
    required this.wrappingColumn,
    required this.verticalScrollbarWidth,
    required this.horizontalScrollbarHeight,
    required this.overviewRuler,
  });

  /// Full editor width.
  final double width;

  /// Full editor height.
  final double height;

  /// Left position for the glyph margin.
  final double glyphMarginLeft;

  /// The width of the glyph margin.
  final double glyphMarginWidth;

  /// The number of decoration lanes to render in the glyph margin.
  final int glyphMarginDecorationLaneCount;

  /// Left position for the line numbers.
  final double lineNumbersLeft;

  /// The width of the line numbers.
  final double lineNumbersWidth;

  /// Left position for the line decorations.
  final double decorationsLeft;

  /// The width of the line decorations.
  final double decorationsWidth;

  /// Left position for the content (actual text).
  final double contentLeft;

  /// The width of the content (actual text).
  final double contentWidth;

  /// Layout information for the minimap.
  final EditorMinimapLayoutInfo minimap;

  /// The number of columns (of typical characters) fitting on a viewport line.
  final double viewportColumn;
  final bool isWordWrapMinified;
  final bool isViewportWrapping;
  final double wrappingColumn;

  /// The width of the vertical scrollbar.
  final double verticalScrollbarWidth;

  /// The height of the horizontal scrollbar.
  final double horizontalScrollbarHeight;

  /// The position of the overview ruler.
  final OverviewRulerPosition overviewRuler;

  /// Upstream `EditorLayoutInfoComputer`'s initial computed option value
  /// (`editorOptions.ts:2749-2784`), used by a detached `SemiCodeEditorHandle`
  /// before any editor is mounted (upstream still returns the computed option
  /// without a model, from a zero-size environment).
  static const EditorLayoutInfo empty = EditorLayoutInfo(
    width: 0,
    height: 0,
    glyphMarginLeft: 0,
    glyphMarginWidth: 0,
    glyphMarginDecorationLaneCount: 0,
    lineNumbersLeft: 0,
    lineNumbersWidth: 0,
    decorationsLeft: 0,
    decorationsWidth: 0,
    contentLeft: 0,
    contentWidth: 0,
    minimap: EditorMinimapLayoutInfo(
      renderMinimap: RenderMinimap.none,
      minimapLeft: 0,
      minimapWidth: 0,
      minimapHeightIsEditorHeight: false,
      minimapIsSampling: false,
      minimapScale: 1,
      minimapLineHeight: 1,
      minimapCanvasInnerWidth: 0,
      minimapCanvasInnerHeight: 0,
      minimapCanvasOuterWidth: 0,
      minimapCanvasOuterHeight: 0,
    ),
    viewportColumn: 0,
    isWordWrapMinified: false,
    isViewportWrapping: false,
    wrappingColumn: -1,
    verticalScrollbarWidth: 0,
    horizontalScrollbarHeight: 0,
    overviewRuler: OverviewRulerPosition(width: 0, height: 0, top: 0, right: 0),
  );

  @override
  bool operator ==(Object other) =>
      other is EditorLayoutInfo &&
      other.width == width &&
      other.height == height &&
      other.glyphMarginLeft == glyphMarginLeft &&
      other.glyphMarginWidth == glyphMarginWidth &&
      other.glyphMarginDecorationLaneCount == glyphMarginDecorationLaneCount &&
      other.lineNumbersLeft == lineNumbersLeft &&
      other.lineNumbersWidth == lineNumbersWidth &&
      other.decorationsLeft == decorationsLeft &&
      other.decorationsWidth == decorationsWidth &&
      other.contentLeft == contentLeft &&
      other.contentWidth == contentWidth &&
      other.minimap == minimap &&
      other.viewportColumn == viewportColumn &&
      other.isWordWrapMinified == isWordWrapMinified &&
      other.isViewportWrapping == isViewportWrapping &&
      other.wrappingColumn == wrappingColumn &&
      other.verticalScrollbarWidth == verticalScrollbarWidth &&
      other.horizontalScrollbarHeight == horizontalScrollbarHeight &&
      other.overviewRuler == overviewRuler;

  @override
  int get hashCode => Object.hashAll(<Object?>[
    width,
    height,
    glyphMarginLeft,
    glyphMarginWidth,
    glyphMarginDecorationLaneCount,
    lineNumbersLeft,
    lineNumbersWidth,
    decorationsLeft,
    decorationsWidth,
    contentLeft,
    contentWidth,
    minimap,
    viewportColumn,
    isWordWrapMinified,
    isViewportWrapping,
    wrappingColumn,
    verticalScrollbarWidth,
    horizontalScrollbarHeight,
    overviewRuler,
  ]);

  @override
  String toString() =>
      'EditorLayoutInfo(width: $width, height: $height, '
      'glyphMarginLeft: $glyphMarginLeft, glyphMarginWidth: $glyphMarginWidth, '
      'glyphMarginDecorationLaneCount: $glyphMarginDecorationLaneCount, '
      'lineNumbersLeft: $lineNumbersLeft, lineNumbersWidth: $lineNumbersWidth, '
      'decorationsLeft: $decorationsLeft, decorationsWidth: $decorationsWidth, '
      'contentLeft: $contentLeft, contentWidth: $contentWidth, '
      'minimap: $minimap, viewportColumn: $viewportColumn, '
      'isWordWrapMinified: $isWordWrapMinified, '
      'isViewportWrapping: $isViewportWrapping, '
      'wrappingColumn: $wrappingColumn, '
      'verticalScrollbarWidth: $verticalScrollbarWidth, '
      'horizontalScrollbarHeight: $horizontalScrollbarHeight, '
      'overviewRuler: $overviewRuler)';
}

/// The inputs of `EditorLayoutInfoComputer.computeLayout`
/// (`editorOptions.ts:2761-2824,3008-3049`): the environmental options
/// (`EditorLayoutInfoComputerEnv`) plus the `IEditorLayoutComputerInput`
/// pieces the computation reads from the computed editor options.
///
/// String-valued options carry the raw upstream enum strings
/// (`minimapSize`: `proportional|fill|fit`, `minimapSide`: `left|right`,
/// `wordWrap`: `off|on|wordWrapColumn|bounded`, `wordWrapOverride1/2`:
/// `inherit|off|on|wordWrapColumn|bounded`).
class EditorLayoutInfoInput {
  const EditorLayoutInfoInput({
    this.outerWidth = 0,
    this.outerHeight = 0,
    this.lineHeight = 0,
    this.lineNumbersDigitCount = 0,
    this.typicalHalfwidthCharacterWidth = 0,
    this.maxDigitWidth = 0,
    this.pixelRatio = 1,
    this.viewLineCount = 0,
    this.glyphMarginDecorationLaneCount = 1,
    this.isDominatedByLongLines = false,
    this.glyphMargin = true,
    this.lineNumbersEnabled = true,
    this.lineNumbersMinChars = 5,
    this.lineDecorationsWidth = 10,
    this.folding = true,
    this.showFoldingDecoration = true,
    this.minimapEnabled = true,
    this.minimapSize = 'proportional',
    this.minimapSide = 'right',
    this.minimapRenderCharacters = true,
    this.minimapMaxColumn = 120,
    this.minimapScale = 1,
    this.verticalScrollbarSize = 14,
    this.horizontalScrollbarSize = 12,
    this.verticalHasArrows = false,
    this.arrowSize = 11,
    this.scrollBeyondLastLine = true,
    this.paddingTop = 0,
    this.paddingBottom = 0,
    this.wordWrap = 'off',
    this.wordWrapColumn = 80,
    this.wordWrapOverride1 = 'inherit',
    this.wordWrapOverride2 = 'inherit',
    this.wordWrapIndicator = false,
    this.accessibilitySupportEnabled = false,
    this.minimapWidthOverride,
  });

  // --- EditorLayoutInfoComputerEnv -----------------------------------------
  final double outerWidth;
  final double outerHeight;
  final double lineHeight;
  final int lineNumbersDigitCount;
  final double typicalHalfwidthCharacterWidth;
  final double maxDigitWidth;
  final double pixelRatio;
  final double viewLineCount;
  final int glyphMarginDecorationLaneCount;
  final bool isDominatedByLongLines;

  // --- IEditorLayoutComputerInput ------------------------------------------
  final bool glyphMargin;
  final bool lineNumbersEnabled;
  final int lineNumbersMinChars;

  /// Base `editor.lineDecorationsWidth` in pixels (before folding controls).
  final double lineDecorationsWidth;
  final bool folding;
  final bool showFoldingDecoration;
  final bool minimapEnabled;
  final String minimapSize;
  final String minimapSide;
  final bool minimapRenderCharacters;
  final int minimapMaxColumn;
  final int minimapScale;

  // --- InternalEditorScrollbarOptions (read fields only) --------------------
  final double verticalScrollbarSize;
  final double horizontalScrollbarSize;
  final bool verticalHasArrows;
  final double arrowSize;

  final bool scrollBeyondLastLine;
  final double paddingTop;
  final double paddingBottom;
  final String wordWrap;
  final int wordWrapColumn;
  final String wordWrapOverride1;
  final String wordWrapOverride2;
  final bool wordWrapIndicator;
  final bool accessibilitySupportEnabled;

  /// Port integration: strip width reserved by the host (`SemiCodeEditor`).
  /// Null keeps upstream's computed width.
  final double? minimapWidthOverride;

  /// Returns a copy with the given inputs replaced.
  EditorLayoutInfoInput copyWith({
    double? outerWidth,
    double? outerHeight,
    double? lineHeight,
    int? lineNumbersDigitCount,
    double? typicalHalfwidthCharacterWidth,
    double? maxDigitWidth,
    double? pixelRatio,
    double? viewLineCount,
    int? glyphMarginDecorationLaneCount,
    bool? isDominatedByLongLines,
    bool? glyphMargin,
    bool? lineNumbersEnabled,
    int? lineNumbersMinChars,
    double? lineDecorationsWidth,
    bool? folding,
    bool? showFoldingDecoration,
    bool? minimapEnabled,
    String? minimapSize,
    String? minimapSide,
    bool? minimapRenderCharacters,
    int? minimapMaxColumn,
    int? minimapScale,
    double? verticalScrollbarSize,
    double? horizontalScrollbarSize,
    bool? verticalHasArrows,
    double? arrowSize,
    bool? scrollBeyondLastLine,
    double? paddingTop,
    double? paddingBottom,
    String? wordWrap,
    int? wordWrapColumn,
    String? wordWrapOverride1,
    String? wordWrapOverride2,
    bool? wordWrapIndicator,
    bool? accessibilitySupportEnabled,
    double? minimapWidthOverride,
  }) => EditorLayoutInfoInput(
    outerWidth: outerWidth ?? this.outerWidth,
    outerHeight: outerHeight ?? this.outerHeight,
    lineHeight: lineHeight ?? this.lineHeight,
    lineNumbersDigitCount: lineNumbersDigitCount ?? this.lineNumbersDigitCount,
    typicalHalfwidthCharacterWidth:
        typicalHalfwidthCharacterWidth ?? this.typicalHalfwidthCharacterWidth,
    maxDigitWidth: maxDigitWidth ?? this.maxDigitWidth,
    pixelRatio: pixelRatio ?? this.pixelRatio,
    viewLineCount: viewLineCount ?? this.viewLineCount,
    glyphMarginDecorationLaneCount:
        glyphMarginDecorationLaneCount ?? this.glyphMarginDecorationLaneCount,
    isDominatedByLongLines:
        isDominatedByLongLines ?? this.isDominatedByLongLines,
    glyphMargin: glyphMargin ?? this.glyphMargin,
    lineNumbersEnabled: lineNumbersEnabled ?? this.lineNumbersEnabled,
    lineNumbersMinChars: lineNumbersMinChars ?? this.lineNumbersMinChars,
    lineDecorationsWidth: lineDecorationsWidth ?? this.lineDecorationsWidth,
    folding: folding ?? this.folding,
    showFoldingDecoration: showFoldingDecoration ?? this.showFoldingDecoration,
    minimapEnabled: minimapEnabled ?? this.minimapEnabled,
    minimapSize: minimapSize ?? this.minimapSize,
    minimapSide: minimapSide ?? this.minimapSide,
    minimapRenderCharacters:
        minimapRenderCharacters ?? this.minimapRenderCharacters,
    minimapMaxColumn: minimapMaxColumn ?? this.minimapMaxColumn,
    minimapScale: minimapScale ?? this.minimapScale,
    verticalScrollbarSize: verticalScrollbarSize ?? this.verticalScrollbarSize,
    horizontalScrollbarSize:
        horizontalScrollbarSize ?? this.horizontalScrollbarSize,
    verticalHasArrows: verticalHasArrows ?? this.verticalHasArrows,
    arrowSize: arrowSize ?? this.arrowSize,
    scrollBeyondLastLine: scrollBeyondLastLine ?? this.scrollBeyondLastLine,
    paddingTop: paddingTop ?? this.paddingTop,
    paddingBottom: paddingBottom ?? this.paddingBottom,
    wordWrap: wordWrap ?? this.wordWrap,
    wordWrapColumn: wordWrapColumn ?? this.wordWrapColumn,
    wordWrapOverride1: wordWrapOverride1 ?? this.wordWrapOverride1,
    wordWrapOverride2: wordWrapOverride2 ?? this.wordWrapOverride2,
    wordWrapIndicator: wordWrapIndicator ?? this.wordWrapIndicator,
    accessibilitySupportEnabled:
        accessibilitySupportEnabled ?? this.accessibilitySupportEnabled,
    minimapWidthOverride: minimapWidthOverride ?? this.minimapWidthOverride,
  );
}

/// 1:1 port of upstream `EditorLayoutInfoComputer`
/// (`editorOptions.ts:2747-3170`).
class EditorLayoutInfoComputer {
  const EditorLayoutInfoComputer._();

  static const double _minimapGutterWidth = 8;

  /// Dart counterpart of JS `Math.floor` that keeps `Infinity` instead of
  /// throwing (upstream divides by `typicalHalfwidthCharacterWidth` and
  /// `desiredRatio`, which can be zero).
  static double _jsFloor(double value) =>
      value.isFinite ? value.floorToDouble() : value;

  static double _jsCeil(double value) =>
      value.isFinite ? value.ceilToDouble() : value;

  /// `Math.round` for the positive quantities used here.
  static double _jsRound(double value) =>
      value.isFinite ? (value + 0.5).floorToDouble() : value;

  /// Upstream `TextModel.isDominatedByLongLines` (`textModel.ts:649-668`,
  /// `LONG_LINE_BOUNDARY = 10000` at `:126`): `longLineCharCount` sums the
  /// lengths of lines with `lineLength >= 10000`, `smallLineCharCount` the
  /// rest; a model is dominated when `longLineCharCount > smallLineCharCount`
  /// and is not `isTooLargeForTokenization` (`:652-656`; thresholds
  /// `20 * 1024 * 1024` chars / `300000` lines at `:189-190` under
  /// `largeFileOptimizations`, decided at model construction `:338-348`).
  static bool isDominatedByLongLines(
    Iterable<int> lineLengths, {
    bool tooLargeForTokenization = false,
  }) {
    if (tooLargeForTokenization) return false;
    int smallLineCharCount = 0;
    int longLineCharCount = 0;
    for (final int lineLength in lineLengths) {
      if (lineLength >= 10000) {
        longLineCharCount += lineLength;
      } else {
        smallLineCharCount += lineLength;
      }
    }
    return longLineCharCount > smallLineCharCount;
  }

  /// Upstream `computeContainedMinimapLineCount` (`editorOptions.ts:2805-2824`).
  static ({
    double typicalViewportLineCount,
    double extraLinesBeforeFirstLine,
    double extraLinesBeyondLastLine,
    double desiredRatio,
    double minimapLineCount,
  })
  computeContainedMinimapLineCount({
    required double viewLineCount,
    required bool scrollBeyondLastLine,
    required double paddingTop,
    required double paddingBottom,
    required double height,
    required double lineHeight,
    required double pixelRatio,
  }) {
    final double typicalViewportLineCount = height / lineHeight;
    final double extraLinesBeforeFirstLine = _jsFloor(paddingTop / lineHeight);
    double extraLinesBeyondLastLine = _jsFloor(paddingBottom / lineHeight);
    if (scrollBeyondLastLine) {
      extraLinesBeyondLastLine =
          extraLinesBeyondLastLine > typicalViewportLineCount - 1
          ? extraLinesBeyondLastLine
          : typicalViewportLineCount - 1;
    }
    final double desiredRatio =
        (extraLinesBeforeFirstLine + viewLineCount + extraLinesBeyondLastLine) /
        (pixelRatio * height);
    final double minimapLineCount = _jsFloor(viewLineCount / desiredRatio);
    return (
      typicalViewportLineCount: typicalViewportLineCount,
      extraLinesBeforeFirstLine: extraLinesBeforeFirstLine,
      extraLinesBeyondLastLine: extraLinesBeyondLastLine,
      desiredRatio: desiredRatio,
      minimapLineCount: minimapLineCount,
    );
  }

  /// Upstream `_computeMinimapScale` (`editorOptions.ts:2830-2838`).
  static double _computeMinimapScale(
    double configuredScale,
    double pixelRatio,
  ) {
    if (pixelRatio >= 2) {
      return _jsRound(configuredScale * 2);
    }
    final double grown = _jsFloor(configuredScale * pixelRatio + 0.125);
    return configuredScale > grown ? configuredScale : grown;
  }

  static EditorMinimapLayoutInfo _computeMinimapLayout({
    required double outerWidth,
    required double outerHeight,
    required double lineHeight,
    required double typicalHalfwidthCharacterWidth,
    required double pixelRatio,
    required bool scrollBeyondLastLine,
    required double paddingTop,
    required double paddingBottom,
    required bool minimapEnabled,
    required String minimapSize,
    required String minimapSide,
    required bool minimapRenderCharacters,
    required int minimapMaxColumn,
    required int configuredMinimapScale,
    required double verticalScrollbarWidth,
    required double viewLineCount,
    required double remainingWidth,
    required bool isViewportWrapping,
    required double? minimapWidthOverride,
  }) {
    if (!minimapEnabled) {
      return EditorMinimapLayoutInfo(
        renderMinimap: RenderMinimap.none,
        minimapLeft: 0,
        minimapWidth: 0,
        minimapHeightIsEditorHeight: false,
        minimapIsSampling: false,
        minimapScale: 1,
        minimapLineHeight: 1,
        minimapCanvasInnerWidth: 0,
        minimapCanvasInnerHeight: _jsFloor(pixelRatio * outerHeight),
        minimapCanvasOuterWidth: 0,
        minimapCanvasOuterHeight: outerHeight,
      );
    }

    final int baseCharHeight = minimapRenderCharacters ? 2 : 3;
    double minimapCanvasInnerHeight = _jsFloor(pixelRatio * outerHeight);
    final double minimapCanvasOuterHeight =
        minimapCanvasInnerHeight / pixelRatio;
    bool minimapHeightIsEditorHeight = false;
    bool minimapIsSampling = false;
    double minimapScale = _computeMinimapScale(
      configuredMinimapScale.toDouble(),
      pixelRatio,
    );
    double minimapLineHeight = baseCharHeight * minimapScale;
    double minimapCharWidth = minimapScale / pixelRatio;
    double minimapWidthMultiplier = 1;

    if (minimapSize == 'fill' || minimapSize == 'fit') {
      final contained = computeContainedMinimapLineCount(
        viewLineCount: viewLineCount,
        scrollBeyondLastLine: scrollBeyondLastLine,
        paddingTop: paddingTop,
        paddingBottom: paddingBottom,
        height: outerHeight,
        lineHeight: lineHeight,
        pixelRatio: pixelRatio,
      );
      final double ratio = viewLineCount / contained.minimapLineCount;

      if (ratio > 1) {
        minimapHeightIsEditorHeight = true;
        minimapIsSampling = true;
        minimapScale = 1;
        minimapLineHeight = 1;
        minimapCharWidth = minimapScale / pixelRatio;
      } else {
        bool fitBecomesFill = false;
        double maxMinimapScale = minimapScale + 1;

        if (minimapSize == 'fit') {
          final double effectiveMinimapHeight = _jsCeil(
            (contained.extraLinesBeforeFirstLine +
                    viewLineCount +
                    contained.extraLinesBeyondLastLine) *
                minimapLineHeight,
          );
          // `memory` is always null here; the upstream memory-based
          // `fitBecomesFill` fast path only matters for repeated evaluations.
          fitBecomesFill = effectiveMinimapHeight > minimapCanvasInnerHeight;
        }

        if (minimapSize == 'fill' || fitBecomesFill) {
          minimapHeightIsEditorHeight = true;
          final double configuredScale = minimapScale;
          final double oneOverRatio = 1 / contained.desiredRatio;
          final double fitted = oneOverRatio.isFinite
              ? _jsFloor(oneOverRatio)
              : oneOverRatio;
          minimapLineHeight =
              lineHeight * pixelRatio < (fitted < 1 ? 1 : fitted)
              ? lineHeight * pixelRatio
              : (fitted < 1 ? 1 : fitted);
          final double scaleFromLineHeight = _jsFloor(
            minimapLineHeight / baseCharHeight,
          );
          minimapScale =
              maxMinimapScale <
                  (scaleFromLineHeight < 1 ? 1 : scaleFromLineHeight)
              ? maxMinimapScale
              : (scaleFromLineHeight < 1 ? 1 : scaleFromLineHeight);
          if (minimapScale > configuredScale) {
            minimapWidthMultiplier = (minimapScale / configuredScale) < 2
                ? minimapScale / configuredScale
                : 2;
          }
          minimapCharWidth = minimapScale / pixelRatio / minimapWidthMultiplier;
          final double maxLines =
              contained.typicalViewportLineCount >
                  contained.extraLinesBeforeFirstLine +
                      viewLineCount +
                      contained.extraLinesBeyondLastLine
              ? contained.typicalViewportLineCount
              : contained.extraLinesBeforeFirstLine +
                    viewLineCount +
                    contained.extraLinesBeyondLastLine;
          minimapCanvasInnerHeight = _jsCeil(maxLines * minimapLineHeight);
        }
      }
    }

    // Width formula (`editorOptions.ts:2987-2992`):
    // minimapMaxWidth = floor(maxColumn * minimapCharWidth)
    // minimapWidth = min(minimapMaxWidth, max(0, floor(((remainingWidth -
    //   verticalScrollbarWidth - 2) * minimapCharWidth) /
    //   (typicalHalfwidthCharacterWidth + minimapCharWidth))) +
    //   MINIMAP_GUTTER_WIDTH)
    final double minimapMaxWidth = _jsFloor(
      minimapMaxColumn * minimapCharWidth,
    );
    final double denominator =
        typicalHalfwidthCharacterWidth + minimapCharWidth;
    final double widthFit = _jsFloor(
      ((remainingWidth - verticalScrollbarWidth - 2) * minimapCharWidth) /
          denominator,
    );
    double minimapWidth = (widthFit < 0 ? 0 : widthFit) + _minimapGutterWidth;
    if (minimapMaxWidth < minimapWidth) minimapWidth = minimapMaxWidth;
    if (minimapWidthOverride != null) minimapWidth = minimapWidthOverride;

    double minimapCanvasInnerWidth = _jsFloor(pixelRatio * minimapWidth);
    final double minimapCanvasOuterWidth = minimapCanvasInnerWidth / pixelRatio;
    minimapCanvasInnerWidth = _jsFloor(
      minimapCanvasInnerWidth * minimapWidthMultiplier,
    );

    final RenderMinimap renderMinimap = minimapRenderCharacters
        ? RenderMinimap.text
        : RenderMinimap.blocks;
    final double minimapLeft = minimapSide == 'left'
        ? 0
        : outerWidth - minimapWidth - verticalScrollbarWidth;

    return EditorMinimapLayoutInfo(
      renderMinimap: renderMinimap,
      minimapLeft: minimapLeft,
      minimapWidth: minimapWidth,
      minimapHeightIsEditorHeight: minimapHeightIsEditorHeight,
      minimapIsSampling: minimapIsSampling,
      minimapScale: minimapScale,
      minimapLineHeight: minimapLineHeight,
      minimapCanvasInnerWidth: minimapCanvasInnerWidth,
      minimapCanvasInnerHeight: minimapCanvasInnerHeight,
      minimapCanvasOuterWidth: minimapCanvasOuterWidth,
      minimapCanvasOuterHeight: minimapCanvasOuterHeight,
    );
  }

  /// Upstream `EditorLayoutInfoComputer.computeLayout`
  /// (`editorOptions.ts:3008-3170`).
  static EditorLayoutInfo computeLayout(EditorLayoutInfoInput input) {
    final double outerWidth = input.outerWidth.truncateToDouble();
    final double outerHeight = input.outerHeight.truncateToDouble();
    final double lineHeight = input.lineHeight.truncateToDouble();
    final int lineNumbersDigitCount = input.lineNumbersDigitCount | 0;
    final double typicalHalfwidthCharacterWidth =
        input.typicalHalfwidthCharacterWidth;
    final double maxDigitWidth = input.maxDigitWidth;
    final double pixelRatio = input.pixelRatio;
    final double viewLineCount = input.viewLineCount;

    // `editorOptions.ts:3026-3028`:
    // wordWrapOverride2 = options.get(wordWrapOverride2)
    // wordWrapOverride1 = wordWrapOverride2 === 'inherit'
    //   ? options.get(wordWrapOverride1) : wordWrapOverride2
    // wordWrap = wordWrapOverride1 === 'inherit'
    //   ? options.get(wordWrap) : wordWrapOverride1
    final String wordWrapOverride2 = input.wordWrapOverride2;
    final String wordWrapOverride1 = wordWrapOverride2 == 'inherit'
        ? input.wordWrapOverride1
        : wordWrapOverride2;
    final String wordWrap = wordWrapOverride1 == 'inherit'
        ? input.wordWrap
        : wordWrapOverride1;
    final int wordWrapColumn = input.wordWrapColumn;
    final bool wordWrapIndicator = input.wordWrapIndicator;
    final bool isDominatedByLongLines = input.isDominatedByLongLines;

    final bool showGlyphMargin = input.glyphMargin;
    final bool showLineNumbers = input.lineNumbersEnabled;
    final int lineNumbersMinChars = input.lineNumbersMinChars;
    final bool scrollBeyondLastLine = input.scrollBeyondLastLine;
    final double paddingTop = input.paddingTop;
    final double paddingBottom = input.paddingBottom;

    final double verticalScrollbarWidth = input.verticalScrollbarSize;
    final bool verticalScrollbarHasArrows = input.verticalHasArrows;
    final double scrollbarArrowSize = input.arrowSize;
    final double horizontalScrollbarHeight = input.horizontalScrollbarSize;

    final bool folding = input.folding;
    final bool showFoldingDecoration = input.showFoldingDecoration;

    double lineDecorationsWidth = input.lineDecorationsWidth;
    if (folding && showFoldingDecoration) {
      lineDecorationsWidth += 16;
    }

    double lineNumbersWidth = 0;
    if (showLineNumbers) {
      final double digitCount = lineNumbersDigitCount > lineNumbersMinChars
          ? lineNumbersDigitCount.toDouble()
          : lineNumbersMinChars.toDouble();
      lineNumbersWidth = _jsRound(digitCount * maxDigitWidth);
    }

    double glyphMarginWidth = 0;
    if (showGlyphMargin) {
      glyphMarginWidth = lineHeight * input.glyphMarginDecorationLaneCount;
    }

    double glyphMarginLeft = 0;
    double lineNumbersLeft = glyphMarginLeft + glyphMarginWidth;
    double decorationsLeft = lineNumbersLeft + lineNumbersWidth;
    double contentLeft = decorationsLeft + lineDecorationsWidth;

    final double remainingWidth =
        outerWidth - glyphMarginWidth - lineNumbersWidth - lineDecorationsWidth;

    bool isWordWrapMinified = false;
    bool isViewportWrapping = false;
    double wrappingColumn = -1;

    if (input.accessibilitySupportEnabled &&
        wordWrapOverride1 == 'inherit' &&
        isDominatedByLongLines) {
      // Force viewport width wrapping if model is dominated by long lines.
      isWordWrapMinified = true;
      isViewportWrapping = true;
    } else if (wordWrap == 'on' || wordWrap == 'bounded') {
      isViewportWrapping = true;
    } else if (wordWrap == 'wordWrapColumn') {
      wrappingColumn = wordWrapColumn.toDouble();
    }

    final EditorMinimapLayoutInfo minimapLayout = _computeMinimapLayout(
      outerWidth: outerWidth,
      outerHeight: outerHeight,
      lineHeight: lineHeight,
      typicalHalfwidthCharacterWidth: typicalHalfwidthCharacterWidth,
      pixelRatio: pixelRatio,
      scrollBeyondLastLine: scrollBeyondLastLine,
      paddingTop: paddingTop,
      paddingBottom: paddingBottom,
      minimapEnabled: input.minimapEnabled,
      minimapSize: input.minimapSize,
      minimapSide: input.minimapSide,
      minimapRenderCharacters: input.minimapRenderCharacters,
      minimapMaxColumn: input.minimapMaxColumn,
      configuredMinimapScale: input.minimapScale,
      verticalScrollbarWidth: verticalScrollbarWidth,
      viewLineCount: viewLineCount,
      remainingWidth: remainingWidth,
      isViewportWrapping: isViewportWrapping,
      minimapWidthOverride: input.minimapWidthOverride,
    );

    if (minimapLayout.renderMinimap != RenderMinimap.none &&
        minimapLayout.minimapLeft == 0) {
      // The minimap is rendered to the left, so move everything to the right.
      glyphMarginLeft += minimapLayout.minimapWidth;
      lineNumbersLeft += minimapLayout.minimapWidth;
      decorationsLeft += minimapLayout.minimapWidth;
      contentLeft += minimapLayout.minimapWidth;
    }
    final double contentWidth = remainingWidth - minimapLayout.minimapWidth;

    // (leaving 2px for the cursor to have space after the last character)
    final double viewportColumn =
        _jsFloor(
              (contentWidth - verticalScrollbarWidth - 2) /
                  typicalHalfwidthCharacterWidth,
            ) <
            1
        ? 1
        : _jsFloor(
            (contentWidth - verticalScrollbarWidth - 2) /
                typicalHalfwidthCharacterWidth,
          );

    final double verticalArrowSize = verticalScrollbarHasArrows
        ? scrollbarArrowSize
        : 0;

    if (isViewportWrapping) {
      // Compute the actual wrapping column.
      wrappingColumn = viewportColumn - (wordWrapIndicator ? 1 : 0) < 1
          ? 1
          : viewportColumn - (wordWrapIndicator ? 1 : 0);
      if (wordWrap == 'bounded') {
        wrappingColumn = wrappingColumn < wordWrapColumn
            ? wrappingColumn
            : wordWrapColumn.toDouble();
      }
    }

    return EditorLayoutInfo(
      width: outerWidth,
      height: outerHeight,
      glyphMarginLeft: glyphMarginLeft,
      glyphMarginWidth: glyphMarginWidth,
      glyphMarginDecorationLaneCount: input.glyphMarginDecorationLaneCount,
      lineNumbersLeft: lineNumbersLeft,
      lineNumbersWidth: lineNumbersWidth,
      decorationsLeft: decorationsLeft,
      decorationsWidth: lineDecorationsWidth,
      contentLeft: contentLeft,
      contentWidth: contentWidth,
      minimap: minimapLayout,
      viewportColumn: viewportColumn,
      isWordWrapMinified: isWordWrapMinified,
      isViewportWrapping: isViewportWrapping,
      wrappingColumn: wrappingColumn,
      verticalScrollbarWidth: verticalScrollbarWidth,
      horizontalScrollbarHeight: horizontalScrollbarHeight,
      overviewRuler: OverviewRulerPosition(
        top: verticalArrowSize,
        width: verticalScrollbarWidth,
        height: outerHeight - 2 * verticalArrowSize,
        right: 0,
      ),
    );
  }
}
