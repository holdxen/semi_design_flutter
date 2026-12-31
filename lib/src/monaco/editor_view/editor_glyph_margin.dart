// Glyph margin: a narrow column left of the line numbers that shows markers
// (breakpoints, diagnostics, etc.) aligned to model lines.
import 'package:flutter/gestures.dart'
    show PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/services.dart'
    show HardwareKeyboard, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../textbuffer/document.dart';
import 'editor_line_metrics.dart';
import 'editor_scroll_state.dart';
import 'layers/background_layer.dart' show EditorLayerColors;
import 'line_heights.dart';
import 'view_layout.dart';
import 'view_model.dart';
import 'view_zones.dart';

class EditorGlyphMarker {
  const EditorGlyphMarker({
    required this.lineNumber,
    required this.color,
    this.symbol,
  });

  /// Model line number (1-based).
  final int lineNumber;
  final Color color;

  /// Optional glyph label; currently unused by the default painter, reserved
  /// for custom painters that want to draw a character.
  final String? symbol;
}

class EditorGlyphMargin extends StatelessWidget {
  const EditorGlyphMargin({
    super.key,
    required this.document,
    required this.metrics,
    required this.scroll,
    required this.colors,
    required this.markers,
    this.width = 16,
    this.viewModel,
    this.lineHeights,
    this.viewZoneController,
    this.layout,
    this.wheelSensitivity = 1,
    this.fastScrollSensitivity = 5,
    this.scrollPredominantAxis = true,
    this.handleMouseWheel = true,
    this.alwaysConsumeMouseWheel = true,
    this.onZoomWheelSignal,
  });

  final Document document;
  final EditorLineMetrics metrics;
  final EditorScrollState scroll;
  final EditorLayerColors colors;
  final List<EditorGlyphMarker> markers;
  final double width;
  final ViewModel? viewModel;

  /// Optional custom row heights (WP3 P2).
  ///
  /// When supplied, markers are positioned with the same `ViewLayout` the rows
  /// use (`lineTop` / `lineHeightFor`) so a taller decorated line keeps its
  /// marker centred and every marker below it moves down by the added height.
  final LineHeightsManager? lineHeights;

  /// Optional view zones (WP3 P3).
  ///
  /// CodeLens rows are per-line zones anchored before their model line; without
  /// this the glyph margin ignores those gaps and its markers drift upward
  /// (the `glyphMargin + CodeLens` misalignment). The controller is also merged
  /// into the rebuild listenable so a zone set update repaints the margin.
  final ViewZoneController? viewZoneController;

  /// An already-resolved layout for the current frame.
  ///
  /// Callers that build a `ViewLayout` for the editor view (for example
  /// `SemiCodeEditor._viewLayout`) can hand the same snapshot over so the gutter
  /// and the margin cannot disagree. When null, the painter resolves one from
  /// [viewModel] / [lineHeights] / [viewZoneController] on demand.
  final ViewLayout? layout;

  /// `editor.mouseWheelScrollSensitivity` for a wheel over the band (upstream
  /// feeds the one view-node listener with it, `editorScrollbar.ts:59`).
  final double wheelSensitivity;

  /// `editor.fastScrollSensitivity` (Alt+wheel multiplier,
  /// `editorScrollbar.ts:60`).
  final double fastScrollSensitivity;

  /// `editor.scrollPredominantAxis` (`editorScrollbar.ts:61`).
  final bool scrollPredominantAxis;

  /// `editor.scrollbar.handleMouseWheel` (upstream default `true`): when
  /// false the glyph margin leaves the wheel alone.
  ///
  /// Upstream has no glyph-margin-specific wheel listener: the band is part
  /// of the view node's content, so its wheel reaches the one listener the
  /// scrollable element attaches to the whole node
  /// (`editorScrollbar.ts:45` `listenOnDomNode`, `:58` `handleMouseWheel`),
  /// which gates content, gutter, strip and bar alike.
  final bool handleMouseWheel;

  /// `editor.scrollbar.alwaysConsumeMouseWheel` (upstream default `true`):
  /// when false, a wheel that would change nothing is not claimed, so an
  /// enclosing scrollable may take it (`scrollableElement.ts:571-577`
  /// `consumeMouseWheel = didScroll`).
  final bool alwaysConsumeMouseWheel;

  /// The `mouseWheelZoom` claim for a wheel over the glyph margin, supplied
  /// by the host (non-null ⇔ `editor.mouseWheelZoom`); returns true when the
  /// signal was consumed for zoom and the scroll half must be skipped.
  ///
  /// Upstream zooms from the same view node the band belongs to
  /// (`mouseHandler.ts:149-188`, capture listener at `:188`, gated at `:152`),
  /// independently of `handleMouseWheel` — so the claim runs before the scroll
  /// gates, exactly like `MonacoEditorView._handlePointerSignal`, the
  /// minimap strip's handler and `EditorLineNumberGutter`. Optional: a host
  /// that builds its own margin keeps the pre-wave188 behaviour (no wheel
  /// handling at all) until it passes one.
  final bool Function(PointerSignalEvent event)? onZoomWheelSignal;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      // The glyph margin accepts the wheel too: upstream it sits inside the
      // view node's content band, so a wheel over it reaches both halves of
      // the node's handling — the `mouseWheelZoom` capture listener first
      // (`mouseHandler.ts:149-188`) and then the `editor.scrollbar.*` gates
      // (`editorScrollbar.ts:58-63` → `scrollableElement.ts:471,487-488,
      // 571-577`). Before wave188 this band had no `Listener` at all: a wheel
      // over it fell through to the enclosing page — neither scroll nor zoom.
      // Registration goes through the resolver so the wheel scrolls the
      // editor rather than the page it is embedded in.
      child: Listener(
        onPointerSignal: (PointerSignalEvent event) {
          if (onZoomWheelSignal?.call(event) ?? false) return;
          if (event is! PointerScrollEvent) return;
          final Set<LogicalKeyboardKey> pressed =
              HardwareKeyboard.instance.logicalKeysPressed;
          final bool shift =
              pressed.contains(LogicalKeyboardKey.shiftLeft) ||
              pressed.contains(LogicalKeyboardKey.shiftRight);
          final bool alt =
              pressed.contains(LogicalKeyboardKey.altLeft) ||
              pressed.contains(LogicalKeyboardKey.altRight);
          if (!handleMouseWheel) return;
          if (!alwaysConsumeMouseWheel &&
              !wheelWouldScroll(
                scroll,
                event,
                shiftPressed: shift,
                altPressed: alt,
                sensitivity: wheelSensitivity,
                fastSensitivity: fastScrollSensitivity,
                predominantAxis: scrollPredominantAxis,
              )) {
            // `consumeMouseWheel = didScroll` (`scrollableElement.ts:
            // 571-577`): a wheel that changes nothing is not registered, so
            // whatever encloses the editor may take it.
            return;
          }
          registerWheelScroll(
            event,
            scroll,
            shiftPressed: shift,
            altPressed: alt,
            sensitivity: wheelSensitivity,
            fastSensitivity: fastScrollSensitivity,
            predominantAxis: scrollPredominantAxis,
          );
        },
        child: ColoredBox(
          color: colors.background,
          child: ListenableBuilder(
            listenable: viewZoneController == null
                ? scroll
                : Listenable.merge(<Listenable>[scroll, viewZoneController!]),
            builder: (BuildContext context, Widget? child) {
              return CustomPaint(
                key: const ValueKey<String>('monaco-glyph-margin'),
                painter: _GlyphMarginPainter(
                  document: document,
                  metrics: metrics,
                  scrollTop: scroll.scrollTop,
                  markers: markers,
                  color: colors.foreground,
                  width: width,
                  viewModel: viewModel,
                  lineHeights: lineHeights,
                  viewZoneController: viewZoneController,
                  layout: layout,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _GlyphMarginPainter extends CustomPainter {
  _GlyphMarginPainter({
    required this.document,
    required this.metrics,
    required this.scrollTop,
    required this.markers,
    required this.color,
    required this.width,
    this.viewModel,
    this.lineHeights,
    this.viewZoneController,
    this.layout,
  }) : lineHeightsRevision = lineHeights?.revision,
       zonesRevision = viewZoneController?.revision;

  final Document document;
  final EditorLineMetrics metrics;
  final double scrollTop;
  final List<EditorGlyphMarker> markers;
  final Color color;
  final double width;
  final ViewModel? viewModel;
  final LineHeightsManager? lineHeights;
  final ViewZoneController? viewZoneController;
  final ViewLayout? layout;

  /// Revisions captured at construction so an in-place revision bump (same
  /// manager/controller identity) still repaints the margin.
  final int? lineHeightsRevision;
  final int? zonesRevision;

  /// Builds the layout used by [paint], or null on the fixed-height fast path.
  ViewLayout? _resolveLayout(double viewportHeight) {
    final ViewLayout? provided = layout;
    if (provided != null) return provided;
    if (viewModel == null &&
        lineHeights == null &&
        viewZoneController == null) {
      return null;
    }
    final double height = viewportHeight > 0 ? viewportHeight : 1;
    final ViewModel? vm = viewModel;
    return vm != null
        ? ViewLayout.compute(
            metrics: metrics,
            viewModel: vm,
            scrollTop: scrollTop,
            viewportHeight: height,
            lineHeights: lineHeights,
            viewZoneController: viewZoneController,
          )
        : ViewLayout.forRowCount(
            metrics: metrics,
            viewLineCount: document.getLineCount(),
            scrollTop: scrollTop,
            viewportHeight: height,
            lineHeights: lineHeights,
            viewZoneController: viewZoneController,
          );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final ViewLayout? resolved = _resolveLayout(size.height);
    for (final EditorGlyphMarker marker in markers) {
      if (marker.lineNumber < 1 ||
          marker.lineNumber > document.getLineCount()) {
        continue;
      }
      final int viewLine =
          viewModel?.modelToViewLine(marker.lineNumber) ?? marker.lineNumber;
      final double rowTop =
          (resolved != null
              ? resolved.lineTop(viewLine)
              : metrics.rowTop(viewLine)) -
          scrollTop;
      final double rowHeight =
          resolved?.lineHeightFor(viewLine) ?? metrics.lineHeight;
      final double centerY = rowTop + rowHeight / 2;
      if (centerY < -8 || centerY > size.height + 8) continue;
      final double radius = (rowHeight * 0.18).clamp(2.5, 5.0);
      canvas.drawCircle(
        Offset(width / 2, centerY),
        radius,
        Paint()..color = marker.color,
      );
    }
  }

  @override
  bool shouldRepaint(_GlyphMarginPainter oldDelegate) =>
      oldDelegate.document.getVersionId() != document.getVersionId() ||
      oldDelegate.scrollTop != scrollTop ||
      oldDelegate.metrics.lineHeight != metrics.lineHeight ||
      oldDelegate.metrics.paddingTop != metrics.paddingTop ||
      oldDelegate.metrics.paddingBottom != metrics.paddingBottom ||
      oldDelegate.color != color ||
      oldDelegate.width != width ||
      !identical(oldDelegate.viewModel, viewModel) ||
      oldDelegate.lineHeights != lineHeights ||
      oldDelegate.lineHeightsRevision != lineHeightsRevision ||
      oldDelegate.viewZoneController != viewZoneController ||
      oldDelegate.zonesRevision != zonesRevision ||
      oldDelegate.layout != layout ||
      !_sameMarkers(oldDelegate.markers, markers);
}

bool _sameMarkers(List<EditorGlyphMarker> a, List<EditorGlyphMarker> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i].lineNumber != b[i].lineNumber || a[i].color != b[i].color) {
      return false;
    }
  }
  return true;
}
