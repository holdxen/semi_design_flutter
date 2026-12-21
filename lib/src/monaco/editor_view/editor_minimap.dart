// A lightweight minimap for the editor.
//
// The full Monaco minimap renders glyphs on a canvas; this first Flutter
// version draws one thin bar per sampled model line plus a viewport slider.
// It is intentionally a view over (document, scrollState) so it works with both
// the read-only viewer and the editable editor.
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, listEquals, TargetPlatform;
import 'package:flutter/gestures.dart' show kPrimaryButton, PointerDeviceKind;
import 'package:flutter/widgets.dart';

import '../textbuffer/document.dart';
import 'editor_line_metrics.dart';
import 'editor_scroll_state.dart';
import 'layers/background_layer.dart' show EditorLayerColors;
import 'line_heights.dart';
import 'section_headers.dart';
import 'view_layout.dart';
import 'view_model.dart';
import 'view_zones.dart';

/// Height of one model line in the minimap.
const double kMinimapLineHeight = 2;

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
/// Limit: this is still a 2px-per-default-row bar map, not Monaco's scaled
/// glyph minimap. In dynamic mode a tall row's bar stays a single sampled bar
/// whose height scales with the row; it does not render wrapped/glyph content.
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
    ) = widget;
    return SizedBox(
      width: width,
      child: ColoredBox(
        color: colors.background,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double height = constraints.maxHeight;
            return ListenableBuilder(
              listenable: viewZoneController == null
                  ? scroll
                  : Listenable.merge(<Listenable>[scroll, viewZoneController!]),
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
                final (
                  rect: slider,
                  editorPixelsPerPixel: ratio,
                ) = _minimapSlider(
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
                        event.buttons != kPrimaryButton)
                      return;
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
                      if (touch)
                        _scrollToTouch(event.localPosition.dy, slider, ratio);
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
                      if (ratio > 0)
                        _scrollToTouch(event.localPosition.dy, slider, ratio);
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
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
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
  }) : lineHeightsRevision = lineHeights?.revision,
       zonesRevision = viewZoneController?.revision;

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

    // 1:1: `minimapLineHeight` — a 2px line, not the document stretched to
    // fill the whole minimap height. The minimap window follows the editor's
    // scroll position (it is a window into the document, not the whole file).
    // Sample lines so very large documents do not paint one rect per line.
    final int step = math.max(1, (lineCount / size.height).ceil());
    final int firstLine = mapping.viewLineAtY(0);
    final int firstSample = ((firstLine - 1) ~/ step) * step + 1;
    final ViewModel? vm = mapping.viewModel;
    final Paint linePaint = Paint()
      ..color = colors.foreground.withValues(alpha: 0.38);
    for (int line = firstSample; line <= lineCount; line += step) {
      final String content = vm != null
          ? vm.getLine(line).content
          : document.getLineContent(line);
      if (content.trim().isEmpty) continue;
      // In dynamic mode the bar rises and falls with the row's real height
      // (custom line height) and the row's offset includes any zones above it.
      final double y = mapping.yForViewLine(line);
      final double rowHeight = mapping.rowHeightForViewLine(line);
      if (y + rowHeight < 0) continue;
      if (y > size.height) break;
      final double lineWidth = math.min(size.width, content.length * 1.1);
      canvas.drawRect(
        Rect.fromLTWH(2, y, lineWidth, math.max(1, rowHeight * step * 0.55)),
        linePaint,
      );
    }

    _paintSectionHeaders(canvas, size, mapping);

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

  /// 1:1-ish: `_renderSectionHeaders` + `_renderSectionLabel`.
  ///
  /// Labels are drawn over the minimap lines with a translucent background fill
  /// (`sectionHeaderFontSize * 1.5` tall), a 0.4px underline when the header has
  /// a separator, and middle-ellipsised text fitted to the label area.
  void _paintSectionHeaders(
    Canvas canvas,
    Size size,
    MinimapVerticalMapping mapping,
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
      ..color = colors.background.withValues(alpha: 0.7);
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
      !identical(oldDelegate.viewModel, viewModel) ||
      !listEquals(oldDelegate.sectionHeaders, sectionHeaders) ||
      oldDelegate.sectionHeaderFontSize != sectionHeaderFontSize ||
      oldDelegate.sectionHeaderLetterSpacing != sectionHeaderLetterSpacing;
}
