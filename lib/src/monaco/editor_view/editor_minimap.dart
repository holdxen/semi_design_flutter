// A lightweight minimap for the editor.
//
// The full Monaco minimap renders glyphs on a canvas; this Flutter version
// draws one thin run per sampled model line plus a viewport slider. With a
// `MinimapTokensColorTracker` and accurate model line tokens it paints one run
// per token in the tracker's `getColor(colorId)` colour (still solid runs, no
// glyph atlas); otherwise it keeps the single `colors.foreground` bar.
// It is intentionally a view over (document, scrollState) so it works with both
// the read-only viewer and the editable editor.
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, listEquals, TargetPlatform;
import 'package:flutter/gestures.dart' show kPrimaryButton, PointerDeviceKind;
import 'package:flutter/widgets.dart';

import '../language/tokenization/tokenization_types.dart' show TokenizedToken;
import '../textbuffer/document.dart';
import '../textmate/textmate.dart' show RawTheme;
import 'editor_line_metrics.dart';
import 'editor_scroll_state.dart';
import 'layers/background_layer.dart' show EditorLayerColors;
import 'line_heights.dart';
import 'minimap_token_colors.dart';
import 'minimap_tokens_color_tracker.dart'
    show ColorId, MinimapTokensColorTracker, Rgba8;
import 'monaco_builtin_themes.dart' show MonacoThemes;
import 'section_headers.dart';
import 'text_model.dart' show TextModel;
import 'view_layout.dart';
import 'view_model.dart';
import 'view_zones.dart';

/// Height of one model line in the minimap.
const double kMinimapLineHeight = 2;

/// Horizontal advance of one character in the minimap's bar/run map, in
/// logical pixels (the pre-existing bar width was `content.length * 1.1`).
const double kMinimapCharWidth = 1.1;

/// Opacity of the minimap's solid line/token runs (the pre-existing bar
/// opacity, `colors.foreground.withValues(alpha: 0.38)`).
const double kMinimapRunOpacity = 0.38;

/// Upstream `MinimapCharRenderer` glyph-coverage softening
/// (`browser/viewParts/minimap/minimapCharRenderer.ts:22-24`): the "normal"
/// bitmap is softened by `12/15`, the light-background ("lighter font")
/// bitmap by `50/60`; `renderChar` picks `charDataLight` when
/// `useLighterFont = tokensColorTracker.backgroundIsLight()`
/// (`minimap.ts:2178,2385`).
///
/// The port has no glyph atlas (`minimapCharSheet.ts`); token runs are solid
/// bars. The lighter bitmap's relative coverage `(50/60)/(12/15) = 25/24` is
/// applied to a token run's alpha on light backgrounds, so light backgrounds
/// get slightly stronger runs, mirroring upstream's heavier light-background
/// glyphs.
const double kMinimapLighterFontRunAlphaScale = (50 / 60) / (12 / 15);

/// `editor.minimap.sectionHeaderFontSize` default.
const double kMinimapSectionHeaderFontSize = 9;

/// `editor.minimap.sectionHeaderLetterSpacing` default.
const double kMinimapSectionHeaderLetterSpacing = 1;

/// Left inset for section header labels (upstream `MINIMAP_GUTTER_WIDTH`).
const double kMinimapSectionHeaderGutterWidth = 8;

/// Vertical fill behind a section header label, relative to the font size.
const double kMinimapSectionHeaderFillFactor = 1.5;

/// Minimap-space scroll offset matching an editor [scrollTop].
double minimapScrollOffset(double scrollTop, double lineHeight) {
  if (lineHeight <= 0) return 0;
  return (scrollTop / lineHeight) * kMinimapLineHeight;
}

/// Vertical mapping between editor content pixels and minimap pixels for one
/// frame.
///
/// Two modes:
///
///   * **Legacy fixed-height** (no dynamic inputs): one editor row is
///     [kMinimapLineHeight] minimap pixels and the window offset is
///     `scrollTop / lineHeight * kMinimapLineHeight`. This is the pre-WP3
///     behaviour and is kept bit-for-bit for callers that pass only
///     `lineHeight`.
///   * **Dynamic** (any of `lineHeights`, `viewZoneController` or `viewModel`
///     supplied): the minimap is a linear scale of the editor's *content space*,
///     `y = (contentY - scrollTop) * kMinimapLineHeight / defaultLineHeight`.
///     A custom-height row therefore takes proportionally more minimap space and
///     a view zone (CodeLens row, diff spacer, …) leaves a real gap, so the
///     minimap window keeps tracking the editor's scroll position exactly.
///
/// Limit: this is still a 2px-per-default-row run map, not Monaco's scaled
/// glyph minimap. In dynamic mode a tall row's bar stays a single sampled bar
/// whose height scales with the row. Token runs are solid rectangles (no glyph
/// atlas) clipped to each view line's model slice; wrapped rows do not render
/// indentation glyphs of their own.
class MinimapVerticalMapping {
  MinimapVerticalMapping._({
    required this.lineHeight,
    required this.scrollTop,
    required this.viewportHeight,
    required this.scale,
    required this.layout,
    required this.viewModel,
    required this.lineCount,
  });

  /// Resolves the mapping for the current frame.
  ///
  /// [metrics] supplies the editor's real `lineHeight` / padding when the caller
  /// has them; otherwise a minimal `EditorLineMetrics` is derived from
  /// [lineHeight]. [documentLineCount] is the identity row count used when there
  /// is no [viewModel].
  factory MinimapVerticalMapping.resolve({
    required double lineHeight,
    required double scrollTop,
    required double viewportHeight,
    required int documentLineCount,
    EditorLineMetrics? metrics,
    LineHeightsManager? lineHeights,
    ViewZoneController? viewZoneController,
    ViewModel? viewModel,
  }) {
    final bool dynamic =
        lineHeights != null || viewZoneController != null || viewModel != null;
    final double fallbackLineHeight = metrics != null && metrics.lineHeight > 0
        ? metrics.lineHeight
        : (lineHeight > 0 ? lineHeight : 20);
    if (!dynamic) {
      return MinimapVerticalMapping._(
        lineHeight: fallbackLineHeight,
        scrollTop: scrollTop,
        viewportHeight: viewportHeight,
        scale: fallbackLineHeight > 0
            ? kMinimapLineHeight / fallbackLineHeight
            : 0,
        layout: null,
        viewModel: null,
        lineCount: documentLineCount,
      );
    }
    final EditorLineMetrics effectiveMetrics =
        metrics ??
        EditorLineMetrics(
          fontSize: fallbackLineHeight,
          lineHeight: fallbackLineHeight,
          charWidth: 1,
          letterSpacing: 0,
        );
    final double height = viewportHeight > 0 ? viewportHeight : 1;
    final ViewLayout layout = viewModel != null
        ? ViewLayout.compute(
            metrics: effectiveMetrics,
            viewModel: viewModel,
            scrollTop: scrollTop,
            viewportHeight: height,
            overscanRows: 0,
            lineHeights: lineHeights,
            viewZoneController: viewZoneController,
          )
        : ViewLayout.forRowCount(
            metrics: effectiveMetrics,
            viewLineCount: documentLineCount,
            scrollTop: scrollTop,
            viewportHeight: height,
            overscanRows: 0,
            lineHeights: lineHeights,
            viewZoneController: viewZoneController,
          );
    final double resolvedHeight = layout.defaultLineHeight > 0
        ? layout.defaultLineHeight
        : fallbackLineHeight;
    return MinimapVerticalMapping._(
      lineHeight: resolvedHeight,
      scrollTop: scrollTop,
      viewportHeight: viewportHeight,
      scale: resolvedHeight > 0 ? kMinimapLineHeight / resolvedHeight : 0,
      layout: layout,
      viewModel: viewModel,
      lineCount: layout.viewLineCount,
    );
  }

  /// Editor default row height used by the mapping.
  final double lineHeight;

  /// Editor scroll offset the mapping was resolved at.
  final double scrollTop;

  /// Editor viewport height.
  final double viewportHeight;

  /// Minimap pixels per editor pixel.
  final double scale;

  /// Resolved dynamic layout, or null on the legacy fixed-height path.
  final ViewLayout? layout;

  /// Projection used to map model lines to view lines, when supplied.
  final ViewModel? viewModel;

  /// Number of rows the mapping covers (view lines in dynamic mode).
  final int lineCount;

  /// Whether custom line heights / view zones / a view model drive this mapping.
  bool get isDynamic => layout != null;

  /// Minimap-space offset of the editor's top edge.
  double get scrollOffset => isDynamic
      ? scrollTop * scale
      : minimapScrollOffset(scrollTop, lineHeight);

  /// Minimap-space top edge of [viewLine] (1-based).
  double yForViewLine(int viewLine) {
    final ViewLayout? resolved = layout;
    if (resolved != null) {
      return (resolved.lineTop(viewLine) - scrollTop) * scale;
    }
    return (viewLine - 1) * kMinimapLineHeight - scrollOffset;
  }

  /// Minimap-space height of [viewLine]'s bar.
  double rowHeightForViewLine(int viewLine) {
    final ViewLayout? resolved = layout;
    if (resolved != null) {
      return resolved.lineHeightFor(viewLine) * scale;
    }
    return kMinimapLineHeight;
  }

  /// Minimap-space top edge of model line [modelLine].
  ///
  /// With a [viewModel], the model line is projected to its first view line
  /// (a folded line maps to the nearest visible line above, matching the glyph
  /// margin). Without one, model line == view line.
  double yForModelLine(int modelLine) {
    final int viewLine = viewModel == null
        ? modelLine
        : viewModel!.modelToViewLine(modelLine);
    return yForViewLine(viewLine);
  }

  /// View line whose minimap row contains [localY].
  int viewLineAtY(double localY) {
    final ViewLayout? resolved = layout;
    if (resolved != null && scale > 0) {
      final double contentY = scrollTop + localY / scale;
      return resolved
          .lineNumberAtContentY(contentY)
          .clamp(1, lineCount < 1 ? 1 : lineCount);
    }
    return minimapLineAt(localY, scrollTop, lineHeight, lineCount);
  }

  /// Model line whose minimap row contains [localY].
  int modelLineAtY(double localY) {
    final int viewLine = viewLineAtY(localY);
    if (viewModel == null || viewLine < 1 || viewLine > lineCount) {
      return viewLine;
    }
    return viewModel!.getLine(viewLine).modelLineNumber;
  }

  /// Editor `scrollTop` that centres [viewLine] in the viewport.
  double scrollTopToCenterViewLine(
    int viewLine, {
    required double maxScrollTop,
  }) {
    final ViewLayout? resolved = layout;
    if (resolved != null) {
      final int clamped = viewLine.clamp(
        1,
        resolved.viewLineCount < 1 ? 1 : resolved.viewLineCount,
      );
      final double target =
          resolved.lineTop(clamped) -
          (viewportHeight - resolved.lineHeightFor(clamped)) / 2;
      return target.clamp(0.0, math.max(0.0, maxScrollTop)).toDouble();
    }
    return minimapScrollTopToCenter(
      viewLine,
      lineHeight,
      viewportHeight,
      maxScrollTop,
    );
  }

  /// Editor scroll delta produced by dragging the minimap by [minimapDelta].
  ///
  /// Because the mapping is linear in content space, one minimap pixel is
  /// `defaultLineHeight / kMinimapLineHeight` editor pixels in both modes.
  double editorDeltaForMinimapDelta(double minimapDelta) {
    final double rowHeight = layout?.defaultLineHeight ?? lineHeight;
    if (rowHeight <= 0) return 0;
    return minimapDelta * rowHeight / kMinimapLineHeight;
  }
}

/// Model line whose minimap row contains [localY].
int minimapLineAt(
  double localY,
  double scrollTop,
  double lineHeight,
  int lineCount,
) {
  final double contentY = localY + minimapScrollOffset(scrollTop, lineHeight);
  final int line = (contentY / kMinimapLineHeight).floor() + 1;
  return line.clamp(1, math.max(1, lineCount));
}

/// Editor scrollTop that puts [line] in the middle of the viewport.
double minimapScrollTopToCenter(
  int line,
  double lineHeight,
  double viewportHeight,
  double maxScrollTop,
) {
  final double target =
      (line - 1) * lineHeight - (viewportHeight - lineHeight) / 2;
  return target.clamp(0.0, math.max(0.0, maxScrollTop)).toDouble();
}

/// One section header label positioned in minimap space.
class MinimapSectionHeaderLayout {
  const MinimapSectionHeaderLayout({
    required this.header,
    required this.backgroundFillY,
    required this.hasSeparatorLine,
  });

  final SectionHeader header;

  /// Top of the label background fill, in minimap pixels from the top.
  final double backgroundFillY;

  /// Whether the label is underlined (`sectionHeaderStyle: Underlined`).
  final bool hasSeparatorLine;
}

/// Computes label positions for [headers] in the current minimap window.
///
/// Mirrors `InnerMinimap._renderSectionHeaders`:
///   * labels are ordered by start line;
///   * labels on nearby lines are stacked (`max(lineY, nextLabelY)`) so nested
///     regions stay readable;
///   * a header with neither text nor a separator is skipped;
///   * headers outside the visible window (plus one font-size of glyph room)
///     are omitted.
List<MinimapSectionHeaderLayout> layoutMinimapSectionHeaders(
  List<SectionHeader> headers, {
  required double scrollTop,
  required double lineHeight,
  required double height,
  double fontSize = kMinimapSectionHeaderFontSize,
  MinimapVerticalMapping? mapping,
}) {
  if (headers.isEmpty || height <= 0 || fontSize <= 0) {
    return const <MinimapSectionHeaderLayout>[];
  }
  final List<SectionHeader> sorted = <SectionHeader>[...headers]
    ..sort(
      (SectionHeader a, SectionHeader b) =>
          a.range.startLineNumber.compareTo(b.range.startLineNumber),
    );
  final double scrollOffset = minimapScrollOffset(scrollTop, lineHeight);
  final double backgroundFillHeight =
      fontSize * kMinimapSectionHeaderFillFactor;
  double nextLabelY = double.negativeInfinity;
  final List<MinimapSectionHeaderLayout> result =
      <MinimapSectionHeaderLayout>[];
  for (final SectionHeader header in sorted) {
    // With a dynamic mapping, header rows follow custom line heights / zones
    // (and projection) exactly like the lines around them.
    final double lineY = mapping != null
        ? mapping.yForModelLine(header.range.startLineNumber)
        : (header.range.startLineNumber - 1) * kMinimapLineHeight -
              scrollOffset;
    // Glyphs can reach out of the label background; give the label room before
    // deciding it is off-screen.
    if (lineY + backgroundFillHeight + fontSize < 0 ||
        lineY - fontSize > height) {
      continue;
    }
    final bool hasText = header.text.isNotEmpty;
    final double backgroundFillY = hasText
        ? math.max(lineY, nextLabelY)
        : lineY;
    if (hasText) nextLabelY = backgroundFillY + backgroundFillHeight;
    if (!hasText && !header.hasSeparatorLine) continue;
    result.add(
      MinimapSectionHeaderLayout(
        header: header,
        backgroundFillY: backgroundFillY,
        hasSeparatorLine: header.hasSeparatorLine,
      ),
    );
  }
  return result;
}

/// Shortens [text] to fit [maxWidth] using upstream's middle-ellipsis rule.
///
/// 1:1: `InnerMinimap._fitSectionHeader`: if the text fits (or is not wider than
/// the ellipsis itself) it is returned unchanged; otherwise the middle is
/// replaced by `…`, keeping a word boundary on the left.
String fitMinimapSectionHeaderText(
  String text, {
  required double maxWidth,
  required double Function(String text) measureWidth,
}) {
  if (text.isEmpty) return text;
  const String ellipsis = '…';
  final double width = measureWidth(text);
  final double ellipsisWidth = measureWidth(ellipsis);
  if (width <= maxWidth || width <= ellipsisWidth) return text;
  final int len = text.length;
  final double averageCharWidth = width / len;
  final int maxCharCount =
      ((maxWidth - ellipsisWidth) / averageCharWidth).floor() - 1;
  if (maxCharCount <= 0) return ellipsis;
  int halfCharCount = (maxCharCount / 2).ceil();
  while (halfCharCount > 0 && _isWhitespace(text[halfCharCount - 1])) {
    halfCharCount--;
  }
  final int tailCount = maxCharCount - halfCharCount;
  return text.substring(0, halfCharCount) +
      ellipsis +
      text.substring(len - tailCount);
}

bool _isWhitespace(String ch) => ch.trim().isEmpty;

/// Resolved minimap background colour.
///
/// 1:1: `MinimapOptions._getMinimapBackground(theme, defaultBackgroundColor)`
/// (`browser/viewParts/minimap/minimap.ts:158-164`): the theme's
/// `minimap.background` when defined, else the token-colour tracker's
/// `ColorId.DefaultBackground` (`MinimapOptions` constructor :153). The port's
/// [EditorLayerColors.minimapBackground] carries the theme colour
/// (`SemiCodeTheme.fromThemeColors` resolves `minimap.background`, which is a
/// null-default colour upstream and therefore absent from the built-in
/// `upstream_theme_colors.dart` tables). A `RGBA8.Empty` id 2 (no colour map,
/// or a map without a default-background entry) falls back to
/// [EditorLayerColors.background] — the pre-tracker behaviour.
Color _minimapBackground(
  EditorLayerColors colors,
  MinimapTokensColorTracker? tokensColorTracker,
) {
  final Color? themeColor = colors.minimapBackground;
  if (themeColor != null) return themeColor;
  if (tokensColorTracker != null) {
    final Rgba8 background = tokensColorTracker.getColor(
      ColorId.defaultBackground,
    );
    if (!background.isEmpty) return Color(background.argb);
  }
  return colors.background;
}

class EditorMinimap extends StatefulWidget {
  const EditorMinimap({
    super.key,
    required this.document,
    required this.scroll,
    required this.colors,
    this.width = 84,
    this.lineHeight = 20,
    this.metrics,
    this.lineHeights,
    this.viewZoneController,
    this.viewModel,
    this.sectionHeaders = const <SectionHeader>[],
    this.sectionHeaderFontSize = kMinimapSectionHeaderFontSize,
    this.sectionHeaderLetterSpacing = kMinimapSectionHeaderLetterSpacing,
    this.tokensColorTracker,
    this.tokenTheme,
  });

  final Document document;
  final EditorScrollState scroll;
  final EditorLayerColors colors;
  final double width;

  /// Height of one model line in the editor, used to map minimap positions
  /// back to scroll offsets.
  final double lineHeight;

  /// The editor's resolved metrics, when available.
  ///
  /// Supplies the real default row height (and padding) to the dynamic mapping;
  /// [lineHeight] remains the fallback for callers that only have a number.
  final EditorLineMetrics? metrics;

  /// Optional custom row heights (WP3 P2).
  final LineHeightsManager? lineHeights;

  /// Optional view zones (WP3 P3), e.g. per-line CodeLens rows or diff spacers.
  final ViewZoneController? viewZoneController;

  /// Optional projection; when supplied the minimap draws **view lines** so
  /// folded/wrapped documents map to the same rows the editor paints.
  final ViewModel? viewModel;

  /// Section headers to draw over the minimap lines.
  ///
  /// Compute with `findMinimapSectionHeaders` (region/mark headers resolved
  /// against the language configuration and minimap options). Rendering mirrors
  /// upstream's `_renderSectionHeaders`: labels stack when their lines are
  /// close, get a background fill and — when marked with a separator — an
  /// underline.
  final List<SectionHeader> sectionHeaders;

  /// `editor.minimap.sectionHeaderFontSize`.
  final double sectionHeaderFontSize;

  /// `editor.minimap.sectionHeaderLetterSpacing`.
  final double sectionHeaderLetterSpacing;

  /// Optional `MinimapTokensColorTracker` bound to the editor's tokenization
  /// registry (`minimap_tokens_color_tracker.dart`; upstream `Minimap`'s
  /// `this.tokensColorTracker = MinimapTokensColorTracker.getInstance()`,
  /// `minimap.ts:916,933`).
  ///
  /// When supplied:
  ///   * the minimap background is the tracker's `ColorId.DefaultBackground`
  ///     (upstream `MinimapOptions._getMinimapBackground`, `minimap.ts:158-164`),
  ///     falling back to [colors].background when the table has no colour;
  ///   * the widget listens to the tracker, so a tokenization-registry
  ///     `changedColorMap` event (`LanguageTokenizationRegistry.setColorMap`)
  ///     rebuilds it and repaints the painter with the new background;
  ///   * when a [viewModel] (and its model's tokenization support) is supplied,
  ///     sampled lines are painted as per-token runs using
  ///     `tracker.getColor(colorId)` (`minimap.ts:2358-2385`) and
  ///     `tracker.backgroundIsLight()` picks the lighter-font run alpha
  ///     (`useLighterFont`, `minimap.ts:2178`).
  ///
  /// When null the minimap keeps its previous behaviour exactly (background
  /// from [colors].background, bars from [colors].foreground). The theme
  /// `minimap.background` override, when set on [colors], still wins.
  ///
  /// Without a [viewModel] — or when the model has no tokenization support /
  /// the tracker has no colour table — the bar map keeps painting one
  /// `colors.foreground` bar per sampled line, unchanged.
  final MinimapTokensColorTracker? tokensColorTracker;

  /// The token theme (`RawTheme`, `rules[]`) used to resolve a model token's
  /// scope to a colour in [tokensColorTracker]'s table
  /// (`minimap_token_colors.dart`). Defaults to the current global theme's
  /// token rules (`MonacoThemes.currentTheme.tokenTheme`), which is the table
  /// the live editor mirrors into the tokenization registry.
  ///
  /// The port's `TokenizedToken` has no encoded foreground id, so this
  /// scope-match is how the minimap recovers the colour id that upstream's
  /// `ViewLineData.tokens.getForeground(tokenIndex)` carries.
  final RawTheme? tokenTheme;

  @override
  State<EditorMinimap> createState() => _EditorMinimapState();
}

/// Paint and hit-test the same thumb, and use its full travel for drag math.
({Rect rect, double editorPixelsPerPixel}) _minimapSlider({
  required Size size,
  required double scale,
  required double contentHeight,
  required double viewportHeight,
  required double scrollTop,
  required double maxScrollTop,
}) {
  if (maxScrollTop <= 0 || viewportHeight <= 0 || size.height <= 0) {
    return (rect: Rect.zero, editorPixelsPerPixel: 0);
  }
  final double trackHeight = math.min(size.height, contentHeight * scale);
  // Keep the viewport's visual height when the map fits. In a short minimap
  // the thumb must still leave room to move over the scrollable range.
  final double thumbHeight = math.min(
    trackHeight - 1,
    math.max(1, (viewportHeight * scale).floorToDouble()),
  );
  if (thumbHeight <= 0) return (rect: Rect.zero, editorPixelsPerPixel: 0);
  final double travel = trackHeight - thumbHeight;
  final double top = (scrollTop / maxScrollTop).clamp(0.0, 1.0) * travel;
  return (
    rect: Rect.fromLTWH(0, top, size.width, thumbHeight),
    editorPixelsPerPixel: maxScrollTop / travel,
  );
}

class _EditorMinimapState extends State<EditorMinimap> {
  ({int pointer, Offset origin, double scrollTop, double ratio, bool touch})?
  _drag;

  @override
  void didUpdateWidget(EditorMinimap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scroll != widget.scroll ||
        oldWidget.document != widget.document) {
      _drag = null;
    }
  }

  void _endDrag(PointerEvent event) {
    if (_drag?.pointer == event.pointer) _drag = null;
  }

  void _scrollToTouch(double y, Rect slider, double ratio) {
    widget.scroll.setScrollPosition(
      top: ((y - slider.height / 2) * ratio).roundToDouble(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final EditorMinimap(
      :width,
      :colors,
      :scroll,
      :document,
      :lineHeight,
      :metrics,
      :lineHeights,
      :viewZoneController,
      :viewModel,
      :sectionHeaders,
      :sectionHeaderFontSize,
      :sectionHeaderLetterSpacing,
      :tokensColorTracker,
      :tokenTheme,
    ) = widget;
    final Widget body = LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double height = constraints.maxHeight;
        return ListenableBuilder(
          // Rebuild the painter on scroll / view-zone changes and on the
          // tracker's `onDidChange` (a colour-map change must repaint with
          // the rebuilt table). The model's tokenization part mirrors upstream
          // `Minimap.onTokensChanged` / `onTokensColorsChanged`
          // (`minimap.ts:1631-1641`): once a line's token store entry becomes
          // accurate (or a token change fires), the minimap repaints so the
          // line switches from the fallback bar to token-coloured runs.
          listenable: Listenable.merge(<Listenable?>[
            scroll,
            viewZoneController,
            tokensColorTracker,
            viewModel?.model.tokenization,
          ]),
          builder: (BuildContext context, Widget? child) {
            final MinimapVerticalMapping mapping =
                MinimapVerticalMapping.resolve(
                  lineHeight: lineHeight,
                  scrollTop: scroll.scrollTop,
                  viewportHeight: scroll.viewportHeight,
                  documentLineCount: document.getLineCount(),
                  metrics: metrics,
                  lineHeights: lineHeights,
                  viewZoneController: viewZoneController,
                  viewModel: viewModel,
                );
            final Size mapSize = Size(constraints.maxWidth, height);
            final (rect: slider, editorPixelsPerPixel: ratio) = _minimapSlider(
              size: mapSize,
              scale: mapping.scale,
              contentHeight: scroll.contentHeight,
              viewportHeight: scroll.viewportHeight,
              scrollTop: scroll.scrollTop,
              maxScrollTop: scroll.maxScrollTop,
            );
            return Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (PointerDownEvent event) {
                if (height <= 0 ||
                    _drag != null ||
                    event.buttons != kPrimaryButton) {
                  return;
                }
                final bool touch = event.kind == PointerDeviceKind.touch;
                if (ratio > 0 &&
                    (touch || slider.contains(event.localPosition))) {
                  _drag = (
                    pointer: event.pointer,
                    origin: event.position,
                    scrollTop: scroll.scrollTop,
                    ratio: ratio,
                    touch: touch,
                  );
                  if (touch) {
                    _scrollToTouch(event.localPosition.dy, slider, ratio);
                  }
                  return;
                }
                // In proportional mode the background reveals a line once
                // on pointer down; it does not start a thumb drag.
                scroll.setScrollPosition(
                  top: mapping.scrollTopToCenterViewLine(
                    mapping.viewLineAtY(event.localPosition.dy),
                    maxScrollTop: scroll.maxScrollTop,
                  ),
                );
              },
              onPointerMove: (PointerMoveEvent event) {
                final drag = _drag;
                if (drag == null || drag.pointer != event.pointer) return;
                if ((event.buttons & kPrimaryButton) == 0) {
                  _endDrag(event);
                  return;
                }
                if (drag.touch) {
                  if (ratio > 0) {
                    _scrollToTouch(event.localPosition.dy, slider, ratio);
                  }
                  return;
                }
                final Offset delta = event.position - drag.origin;
                final double x = event.localPosition.dx;
                // Like upstream, Windows resets when the pointer strays
                // more than 140px from both the grab point and the map edges.
                final bool reset =
                    defaultTargetPlatform == TargetPlatform.windows &&
                    math.min(
                          delta.dx.abs(),
                          math.min(x.abs(), (x - mapSize.width).abs()),
                        ) >
                        140;
                scroll.setScrollPosition(
                  top: reset || delta.dy == 0
                      ? drag.scrollTop
                      : (drag.scrollTop + delta.dy * drag.ratio)
                            .roundToDouble(),
                );
              },
              onPointerUp: _endDrag,
              onPointerCancel: _endDrag,
              child: CustomPaint(
                key: const ValueKey<String>('monaco-minimap'),
                painter: MinimapPainter(
                  document: document,
                  colors: colors,
                  width: width,
                  height: height,
                  versionId: document.getVersionId(),
                  scrollTop: scroll.scrollTop,
                  maxScrollTop: scroll.maxScrollTop,
                  contentHeight: scroll.contentHeight,
                  viewportHeight: scroll.viewportHeight,
                  lineHeight: lineHeight,
                  metrics: metrics,
                  lineHeights: lineHeights,
                  viewZoneController: viewZoneController,
                  viewModel: viewModel,
                  sectionHeaders: sectionHeaders,
                  sectionHeaderFontSize: sectionHeaderFontSize,
                  sectionHeaderLetterSpacing: sectionHeaderLetterSpacing,
                  tokensColorTracker: tokensColorTracker,
                  tokenTheme: tokenTheme,
                ),
              ),
            );
          },
        );
      },
    );
    final MinimapTokensColorTracker? tracker = tokensColorTracker;
    if (tracker == null) {
      if (colors.minimapBackground == null) {
        // Pre-tracker behaviour, unchanged.
        return SizedBox(
          width: width,
          child: ColoredBox(color: colors.background, child: body),
        );
      }
      // A theme `minimap.background` override does not depend on a tracker
      // (upstream `_getMinimapBackground` always has one, the port's tracker
      // is optional): the theme colour wins.
      return SizedBox(
        width: width,
        child: _minimapBackgroundBox(_minimapBackground(colors, null), body),
      );
    }
    // The tracker is a Listenable whose notification is upstream
    // `MinimapTokensColorTracker.onDidChange`: a colour-map change rebuilds the
    // background box and (through the inner ListenableBuilder) the painter.
    return ListenableBuilder(
      listenable: tracker,
      builder: (BuildContext context, Widget? child) => SizedBox(
        width: width,
        child: _minimapBackgroundBox(
          _minimapBackground(colors, tracker),
          child!,
        ),
      ),
      child: body,
    );
  }

  /// Wraps [child] in the minimap's DOM-node background, matching upstream
  /// `_applyLayout` (`minimap.ts:1545-1550`): the node background is painted
  /// only when the resolved colour is **opaque**. A translucent
  /// `minimap.background` is a deliberate choice to see the editor code
  /// underneath, so only the painter's canvas fill (which supports alpha)
  /// paints it; the [ColoredBox] is omitted to avoid blending it twice.
  Widget _minimapBackgroundBox(Color background, Widget child) =>
      background.a == 1.0 ? ColoredBox(color: background, child: child) : child;
}

class MinimapPainter extends CustomPainter {
  MinimapPainter({
    required this.document,
    required this.colors,
    required this.width,
    required this.height,
    required this.versionId,
    required this.scrollTop,
    required this.maxScrollTop,
    required this.contentHeight,
    required this.viewportHeight,
    required this.lineHeight,
    this.metrics,
    this.lineHeights,
    this.viewZoneController,
    this.viewModel,
    this.sectionHeaders = const <SectionHeader>[],
    this.sectionHeaderFontSize = kMinimapSectionHeaderFontSize,
    this.sectionHeaderLetterSpacing = kMinimapSectionHeaderLetterSpacing,
    this.tokensColorTracker,
    RawTheme? tokenTheme,
  }) : tokenTheme = tokenTheme ?? MonacoThemes.currentTheme.tokenTheme,
       lineHeightsRevision = lineHeights?.revision,
       zonesRevision = viewZoneController?.revision,
       tokensRevision = tokensColorTracker?.revision;

  final Document document;
  final EditorLayerColors colors;
  final double width;
  final double height;
  final int versionId;
  final double scrollTop;
  final double maxScrollTop;
  final double contentHeight;
  final double viewportHeight;
  final double lineHeight;
  final EditorLineMetrics? metrics;

  /// Optional custom row heights (WP3 P2). Supplying it (or
  /// [viewZoneController] / [viewModel]) switches the minimap to the dynamic
  /// content-space mapping described on [MinimapVerticalMapping].
  final LineHeightsManager? lineHeights;
  final ViewZoneController? viewZoneController;
  final ViewModel? viewModel;

  /// Revisions captured at construction so an in-place revision bump (same
  /// manager/controller identity) still repaints the minimap.
  final int? lineHeightsRevision;
  final int? zonesRevision;
  final List<SectionHeader> sectionHeaders;
  final double sectionHeaderFontSize;
  final double sectionHeaderLetterSpacing;

  /// Optional token-colour tracker (see [EditorMinimap.tokensColorTracker]).
  final MinimapTokensColorTracker? tokensColorTracker;

  /// The tracker's table revision captured at construction, so an in-place
  /// colour-map rebuild (`setColorMap` -> tracker `onDidChange`) repaints even
  /// when the painter's other inputs are unchanged.
  final int? tokensRevision;

  /// The resolved token theme (see [EditorMinimap.tokenTheme]); the current
  /// global theme's rules when the caller did not supply one.
  final RawTheme tokenTheme;

  @override
  void paint(Canvas canvas, Size size) {
    final MinimapVerticalMapping mapping = MinimapVerticalMapping.resolve(
      lineHeight: lineHeight,
      scrollTop: scrollTop,
      viewportHeight: viewportHeight,
      documentLineCount: document.getLineCount(),
      metrics: metrics,
      lineHeights: lineHeights,
      viewZoneController: viewZoneController,
      viewModel: viewModel,
    );
    final int lineCount = mapping.lineCount;
    if (lineCount <= 0 || size.height <= 0) return;

    final MinimapTokensColorTracker? tracker = tokensColorTracker;
    final Color background = _minimapBackground(colors, tracker);
    if (tracker != null || colors.minimapBackground != null) {
      // Upstream fills the minimap canvas buffer with the resolved background
      // (`MinimapBuffers.getBuffer`/`_createBackgroundFillData`,
      // minimap.ts:605-646; `renderBackground`, :2189-2192), including a
      // translucent `minimap.background` when the theme sets one. The widget
      // paints an opaque background through ColoredBox as well; painting it
      // here keeps a standalone painter (and the section-header fill below) on
      // the same resolved colour. Without a tracker and without a theme
      // override the pre-existing bar-only painter is unchanged.
      canvas.drawRect(Offset.zero & size, Paint()..color = background);
    }

    // 1:1: `minimapLineHeight` — a 2px line, not the document stretched to
    // fill the whole minimap height. The minimap window follows the editor's
    // scroll position (it is a window into the document, not the whole file).
    // Sample lines so very large documents do not paint one rect per line.
    final int step = math.max(1, (lineCount / size.height).ceil());
    final int firstLine = mapping.viewLineAtY(0);
    final int firstSample = ((firstLine - 1) ~/ step) * step + 1;
    final ViewModel? vm = mapping.viewModel;
    final TextModel? model = vm?.model;
    // Per-token glyph runs need a colour tracker with a usable colour table
    // (`DefaultForeground` is id 1), a view model carrying the model's
    // tokenization, and a tokenizer support installed on that model. Without
    // all three the sampled lines keep the existing `colors.foreground` bar.
    final List<String?>? trackerColorMap = tracker?.colorMap;
    final bool canPaintTokenRuns =
        tracker != null &&
        model != null &&
        model.tokenization.tokenizationSupport != null &&
        trackerColorMap != null &&
        trackerColorMap.length > ColorId.defaultForeground;
    final MinimapTokenColorResolver? tokenColorResolver = canPaintTokenRuns
        ? MinimapTokenColorResolver.forTracker(tracker, tokenTheme: tokenTheme)
        : null;
    // Upstream `minimap.ts:2178`: `useLighterFont = tokensColorTracker
    // .backgroundIsLight()` (`>= 0.5` default-background luminance); it picks
    // the heavier `charDataLight` glyph bitmap (`minimapCharRenderer.ts:22-24,
    // 50`). The port's solid-run renderer applies the same relative coverage to
    // the run alpha (see `kMinimapLighterFontRunAlphaScale`).
    final bool useLighterFont = tracker != null && tracker.backgroundIsLight();
    final Paint linePaint = Paint()
      ..color = colors.foreground.withValues(alpha: kMinimapRunOpacity);
    for (int line = firstSample; line <= lineCount; line += step) {
      final ViewLine? viewLine = vm?.getLine(line);
      final String content = viewLine != null
          ? viewLine.content
          : document.getLineContent(line);
      if (content.trim().isEmpty) continue;
      // In dynamic mode the bar rises and falls with the row's real height
      // (custom line height) and the row's offset includes any zones above it.
      final double y = mapping.yForViewLine(line);
      final double rowHeight = mapping.rowHeightForViewLine(line);
      if (y + rowHeight < 0) continue;
      if (y > size.height) break;
      final MinimapTokenColorResolver? resolver = tokenColorResolver;
      if (resolver != null && viewLine != null && model != null) {
        // `model.tokenization.getLineTokens` is the port counterpart of
        // `ViewLineData.tokens` (`viewModelLines.ts:1243-1255`). Paint must be
        // a pure store read like upstream's (its tokenizer runs in the
        // background): the port's eager `getLineTokens` would synchronously
        // tokenize the invalid suffix up to the last sampled line and mutate
        // the token store during build, so the minimap uses the pure read half
        // (`getLineTokensWithoutTokenizing`) and only paints tokens for lines
        // whose token store entry is accurate (`hasAccurateTokensForLine`).
        // Lines that are not tokenized yet keep the fallback foreground bar.
        final int modelLine = viewLine.modelLineNumber;
        if (model.tokenization.hasAccurateTokensForLine(modelLine)) {
          final List<TokenizedToken> tokens = model.tokenization
              .getLineTokensWithoutTokenizing(modelLine)
              .tokens;
          if (tokens.isNotEmpty) {
            _paintTokenRuns(
              canvas,
              size: size,
              content: content,
              viewLine: viewLine,
              tokens: tokens,
              y: y,
              rowHeight: rowHeight,
              step: step,
              resolver: resolver,
              tracker: tracker!,
              useLighterFont: useLighterFont,
            );
            continue;
          }
        }
      }
      // Fallback: the pre-existing foreground bar.
      final double lineWidth = math.min(
        size.width,
        content.length * kMinimapCharWidth,
      );
      canvas.drawRect(
        Rect.fromLTWH(2, y, lineWidth, math.max(1, rowHeight * step * 0.55)),
        linePaint,
      );
    }

    _paintSectionHeaders(canvas, size, mapping, background);

    final Rect slider = _minimapSlider(
      size: size,
      scale: mapping.scale,
      contentHeight: contentHeight,
      viewportHeight: viewportHeight,
      scrollTop: scrollTop,
      maxScrollTop: maxScrollTop,
    ).rect;
    if (!slider.isEmpty) {
      final Paint sliderPaint = Paint()
        ..color =
            colors.minimapSlider ?? colors.foreground.withValues(alpha: 0.10);
      canvas.drawRect(slider, sliderPaint);
    }
  }

  /// Port stand-in for `InnerMinimap._renderLine`'s glyph loop
  /// (`browser/viewParts/minimap/minimap.ts:2332-2395`).
  ///
  /// For every token of the view line, colour = `tracker.getColor(
  /// resolver.colorIdForToken(token))` and the token's non-whitespace cells are
  /// painted as one run. Upstream renders each glyph in that colour:
  ///   * spaces and tabs are skipped (`minimap.ts:2362-2369`);
  ///   * the line stops at the minimap edge (`dx > maxDx` -> `return`);
  ///   * `useLighterFont` selects the heavier light-background glyph bitmap
  ///     (`kMinimapLighterFontRunAlphaScale`).
  ///
  /// The port's bar map has no glyph atlas, so a run is a solid bar at
  /// [kMinimapRunOpacity] (the existing bar opacity) with the token colour, and
  /// cells are [kMinimapCharWidth] wide from the same 2px inset the bar map has
  /// used since its first version (upstream's `MINIMAP_GUTTER_WIDTH` is 8).
  void _paintTokenRuns(
    Canvas canvas, {
    required Size size,
    required String content,
    required ViewLine viewLine,
    required List<TokenizedToken> tokens,
    required double y,
    required double rowHeight,
    required int step,
    required MinimapTokenColorResolver resolver,
    required MinimapTokensColorTracker tracker,
    required bool useLighterFont,
  }) {
    // Tokens are offsets in the model line; the view line shows the slice of
    // model columns `startColumn..endColumn` (the whole line unless wrapped).
    final int sliceStart = math.max(0, viewLine.startColumn - 1);
    final int sliceEnd = sliceStart + content.length;
    final double runHeight = math.max(1, rowHeight * step * 0.55);
    final double fontScale = useLighterFont
        ? kMinimapLighterFontRunAlphaScale
        : 1.0;
    for (final TokenizedToken token in tokens) {
      final int start = math.max(token.startIndex, sliceStart);
      final int end = math.min(token.endIndex, sliceEnd);
      if (end <= start) continue;
      int localStart = start - sliceStart;
      int localEnd = end - sliceStart;
      // Invisible cells (spaces/tabs): upstream only advances `dx`.
      while (localStart < localEnd &&
          _isMinimapBlank(content.codeUnitAt(localStart))) {
        localStart++;
      }
      while (localEnd > localStart &&
          _isMinimapBlank(content.codeUnitAt(localEnd - 1))) {
        localEnd--;
      }
      if (localEnd <= localStart) continue;
      final Rgba8 color = tracker.getColor(resolver.colorIdForToken(token));
      if (color.a == 0) continue;
      final double x = 2 + localStart * kMinimapCharWidth;
      if (x >= size.width) return;
      final double runWidth = math.min(
        size.width - x,
        (localEnd - localStart) * kMinimapCharWidth,
      );
      if (runWidth <= 0) continue;
      final double alpha = (color.a / 255) * kMinimapRunOpacity * fontScale;
      canvas.drawRect(
        Rect.fromLTWH(x, y, runWidth, runHeight),
        Paint()
          ..color = Color(color.argb).withValues(alpha: alpha.clamp(0.0, 1.0)),
      );
    }
  }

  static bool _isMinimapBlank(int charCode) =>
      charCode == 0x20 /* space */ || charCode == 0x09 /* tab */;

  /// 1:1-ish: `_renderSectionHeaders` + `_renderSectionLabel`.
  ///
  /// Labels are drawn over the minimap lines with a translucent background fill
  /// (`sectionHeaderFontSize * 1.5` tall), a 0.4px underline when the header has
  /// a separator, and middle-ellipsised text fitted to the label area.
  void _paintSectionHeaders(
    Canvas canvas,
    Size size,
    MinimapVerticalMapping mapping,
    Color background,
  ) {
    if (sectionHeaders.isEmpty || sectionHeaderFontSize <= 0) return;
    final List<MinimapSectionHeaderLayout> layouts =
        layoutMinimapSectionHeaders(
          sectionHeaders,
          scrollTop: scrollTop,
          lineHeight: lineHeight,
          height: size.height,
          fontSize: sectionHeaderFontSize,
          mapping: mapping,
        );
    if (layouts.isEmpty) return;
    final double fillHeight =
        sectionHeaderFontSize * kMinimapSectionHeaderFillFactor;
    final double labelX = math.min(
      kMinimapSectionHeaderGutterWidth,
      size.width,
    );
    final double labelMaxWidth = math.max(0, size.width - labelX);
    final TextStyle textStyle = TextStyle(
      fontSize: sectionHeaderFontSize,
      fontWeight: FontWeight.w500,
      letterSpacing: sectionHeaderLetterSpacing,
      color: colors.foreground,
    );
    final Paint backgroundPaint = Paint()
      // Upstream `rgb(backgroundColor.r g b / .7)` (minimap.ts:2011-2012).
      ..color = background.withValues(alpha: 0.7);
    final Paint separatorPaint = Paint()
      ..color = colors.foreground
      ..strokeWidth = 0.4;

    double measure(String text) {
      if (text.isEmpty) return 0;
      final TextPainter painter = TextPainter(
        text: TextSpan(text: text, style: textStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final double width = painter.width;
      painter.dispose();
      return width;
    }

    for (final MinimapSectionHeaderLayout layout in layouts) {
      final String fitted = fitMinimapSectionHeaderText(
        layout.header.text,
        maxWidth: labelMaxWidth,
        measureWidth: measure,
      );
      if (fitted.isNotEmpty) {
        canvas.drawRect(
          Rect.fromLTWH(0, layout.backgroundFillY, size.width, fillHeight),
          backgroundPaint,
        );
        final TextPainter painter = TextPainter(
          text: TextSpan(text: fitted, style: textStyle),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final double textY =
            layout.backgroundFillY + (fillHeight - painter.height) / 2;
        painter.paint(canvas, Offset(labelX, textY));
        painter.dispose();
      }
      if (layout.hasSeparatorLine) {
        final double separatorY = layout.backgroundFillY + 2;
        canvas.drawLine(
          Offset(0, separatorY),
          Offset(size.width, separatorY),
          separatorPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(MinimapPainter oldDelegate) =>
      oldDelegate.document != document ||
      oldDelegate.versionId != versionId ||
      oldDelegate.scrollTop != scrollTop ||
      oldDelegate.maxScrollTop != maxScrollTop ||
      oldDelegate.contentHeight != contentHeight ||
      oldDelegate.viewportHeight != viewportHeight ||
      oldDelegate.colors.foreground != colors.foreground ||
      oldDelegate.colors.minimapSlider != colors.minimapSlider ||
      oldDelegate.height != height ||
      oldDelegate.lineHeight != lineHeight ||
      oldDelegate.metrics?.lineHeight != metrics?.lineHeight ||
      oldDelegate.metrics?.paddingTop != metrics?.paddingTop ||
      oldDelegate.metrics?.paddingBottom != metrics?.paddingBottom ||
      oldDelegate.lineHeights != lineHeights ||
      oldDelegate.lineHeightsRevision != lineHeightsRevision ||
      oldDelegate.viewZoneController != viewZoneController ||
      oldDelegate.zonesRevision != zonesRevision ||
      oldDelegate.tokensColorTracker != tokensColorTracker ||
      oldDelegate.tokensRevision != tokensRevision ||
      !identical(oldDelegate.tokenTheme, tokenTheme) ||
      oldDelegate.colors.minimapBackground != colors.minimapBackground ||
      !identical(oldDelegate.viewModel, viewModel) ||
      !listEquals(oldDelegate.sectionHeaders, sectionHeaders) ||
      oldDelegate.sectionHeaderFontSize != sectionHeaderFontSize ||
      oldDelegate.sectionHeaderLetterSpacing != sectionHeaderLetterSpacing;
}
