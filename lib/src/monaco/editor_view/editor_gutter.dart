// The line-number gutter shared by the read-only viewer and the editor.
//
// Extracted from semi_code_view.dart so both widgets draw the same gutter
// against the same scroll state and metrics. The widget key
// `editor-line-number-gutter` is kept for existing diagnostics and tests.

import 'package:flutter/gestures.dart'
    show PointerScrollEvent, PointerSignalEvent, kPrimaryButton;
import 'package:flutter/services.dart'
    show HardwareKeyboard, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../controller/editor_options.dart'
    show LineNumberRenderFn, MonacoLineNumbers, MonacoRenderFinalNewline;
import '../textbuffer/decorations.dart' show ModelDecoration;
import '../textbuffer/document.dart';
import '../textbuffer/range.dart' show Range;
import 'editor_line_metrics.dart';
import 'editor_scroll_state.dart';
import 'layers/background_layer.dart';
import 'line_heights.dart';
import 'view_layout.dart';
import 'view_model.dart';
import 'view_zones.dart';

/// Upstream `LineNumbersOverlay._getLineRenderLineNumber`.
///
/// Returns the label for [modelLineNumber] under the given mode, or `''` when
/// the mode hides that line (`off`, and the gaps of `interval`).
///
/// [renderFinalNewline] is upstream `LineNumbersOverlay._renderFinalNewline`:
/// in `prepareRender` (`lineNumbers.ts:186-194`), when a rendered line is the
/// final model line and its length is 0, `'off'` clears its label in every
/// mode; `'dimmed'` keeps the label and adds the `dimmed-line-number` class
/// (handled by the painter's colour, not the label). [finalLineIsEmpty] is
/// `viewModel.getLineLength(lineCount) === 0` — note that an empty document
/// also has a zero-length final line, so its line 1 is treated the same way.
///
/// `MonacoLineNumbers.custom` is upstream `RenderLineNumbersType.Custom`:
/// `_getLineRenderLineNumber` calls `_renderCustomLineNumbers(modelLineNumber)`
/// and returns its string verbatim (no formatting), before the mode branches
/// (`lineNumbers.ts:107-145`). When the mode is `custom` but no function was
/// supplied the upstream branch falls through to `String(modelLineNumber)`.
String lineNumberLabel({
  required MonacoLineNumbers mode,
  required int modelLineNumber,
  required int cursorModelLineNumber,
  required int finalModelLineNumber,
  MonacoRenderFinalNewline renderFinalNewline = MonacoRenderFinalNewline.on,
  bool finalLineIsEmpty = false,
  LineNumberRenderFn? renderFn,
}) {
  final String label;
  switch (mode) {
    case MonacoLineNumbers.off:
      return '';
    case MonacoLineNumbers.on:
      label = '$modelLineNumber';
    case MonacoLineNumbers.relative:
      final int distance = (cursorModelLineNumber - modelLineNumber).abs();
      // Upstream renders the real line number (not `0`) on the cursor line.
      label = distance == 0 ? '$modelLineNumber' : '$distance';
    case MonacoLineNumbers.interval:
      // Upstream always shows the cursor line, every 10th line, and the last
      // document line even when it is not a multiple of 10.
      if (cursorModelLineNumber == modelLineNumber) {
        label = '$modelLineNumber';
      } else if (modelLineNumber % 10 == 0) {
        label = '$modelLineNumber';
      } else if (modelLineNumber == finalModelLineNumber) {
        label = '$modelLineNumber';
      } else {
        label = '';
      }
    case MonacoLineNumbers.custom:
      // `if (this._renderCustomLineNumbers) { return this._renderCustomLineNumbers(modelLineNumber); }`
      // Upstream falls through to `String(modelLineNumber)` when no function
      // was supplied.
      label = renderFn != null ? renderFn(modelLineNumber) : '$modelLineNumber';
  }
  if (label.isEmpty) return label;
  // `lineNumbers.ts:186-194`:
  //   if (lineNumber === lineCount && viewModel.getLineLength(lineNumber) === 0) {
  //     if (this._renderFinalNewline === 'off') { renderLineNumber = ''; }
  //   }
  // Checked after the mode's own label, before the active-line class.
  if (modelLineNumber == finalModelLineNumber &&
      finalLineIsEmpty &&
      renderFinalNewline == MonacoRenderFinalNewline.off) {
    return '';
  }
  return label;
}

/// Upstream `lineNumbers.ts:220-229` theming rule for `.dimmed-line-number`:
/// `editorLineNumber.dimmedForeground`, else `editorLineNumber.foreground`
/// with `transparent(0.4)` (alpha × 0.4), else null (no rule → the plain
/// line-number colour).
Color? dimmedLineNumberColor({
  required Color? dimmedForeground,
  required Color? lineNumberForeground,
}) {
  if (dimmedForeground != null) return dimmedForeground;
  if (lineNumberForeground == null) return null;
  return lineNumberForeground.withValues(alpha: lineNumberForeground.a * 0.4);
}

/// Upstream `LineNumbersOverlay.prepareRender` (`lineNumbers.ts:155-158`): the
/// decorations that carry a truthy `lineNumberClassName`
/// (`!!d.options.lineNumberClassName`), sorted by
/// `Range.compareRangesUsingEnds` (end position first, then start).
List<ModelDecoration> sortedLineNumberDecorations(
  Iterable<ModelDecoration> decorations,
) {
  // Keep equal ranges in input order: JS `Array.prototype.sort` is stable and
  // Dart's is not. The model's decoration walk order is the upstream order.
  final List<(ModelDecoration, int)> indexed = <(ModelDecoration, int)>[
    for (final (int index, ModelDecoration decoration) in decorations.indexed)
      if (decoration.options.lineNumberClassName != null &&
          decoration.options.lineNumberClassName!.isNotEmpty)
        (decoration, index),
  ];
  indexed.sort(((ModelDecoration, int) a, (ModelDecoration, int) b) {
    final int byEnds = Range.compareRangesUsingEnds(a.$1.range, b.$1.range);
    return byEnds != 0 ? byEnds : a.$2 - b.$2;
  });
  return <ModelDecoration>[for (final (ModelDecoration, int) entry in indexed) entry.$1];
}

/// Whether two decoration lists paint the same line-number classes: same
/// decorations (id) carrying the same class strings. A tracked range shifting
/// with an edit keeps its id and class and is repainted through the document
/// version check instead.
bool _sameLineNumberDecorations(
  List<ModelDecoration> a,
  List<ModelDecoration> b,
) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i].id != b[i].id ||
        a[i].options.lineNumberClassName != b[i].options.lineNumberClassName) {
      return false;
    }
  }
  return true;
}

/// Upstream `lineNumbers.ts:170-179` per-line `extraClassNames`: walking the
/// end-sorted decoration list, every decoration whose range still covers the
/// line (`range.startLineNumber <= lineNumber`, after passing decorations whose
/// `range.endLineNumber < lineNumber`) contributes `' ' + lineNumberClassName`.
/// The result is the raw class string of each such decoration in that sorted
/// order (one decoration may carry several CSS class tokens, e.g.
/// `'coverage-deco-gutter coverage-deco-miss'`).
List<String> lineNumberClassNamesForLine(
  Iterable<ModelDecoration> sortedDecorations,
  int modelLineNumber,
) {
  final List<String> names = <String>[];
  for (final ModelDecoration decoration in sortedDecorations) {
    final Range range = decoration.range;
    if (range.startLineNumber <= modelLineNumber &&
        range.endLineNumber >= modelLineNumber) {
      names.add(decoration.options.lineNumberClassName!);
    }
  }
  return names;
}

/// The line-number gutter.
///
/// Kept as its own widget because it scrolls with the content but is not part of
/// it: it repaints when the scroll offset changes and nothing else.
class EditorLineNumberGutter extends StatelessWidget {
  const EditorLineNumberGutter({
    super.key,
    required this.document,
    required this.metrics,
    required this.scroll,
    required this.width,
    required this.padding,
    required this.colors,
    required this.textStyle,
    this.viewModel,
    this.lineHeights,
    this.viewZoneController,
    this.lineNumberColor,
    this.activeLineNumber,
    this.activeLineNumberColor,
    this.relativeCurrentLineColor,
    this.showLineHighlight = false,
    this.focused = true,
    this.inactiveLineHighlightColor,
    this.lineNumbersMode = MonacoLineNumbers.on,
    this.lineNumberRenderFn,
    this.lineNumberDecorations = const <ModelDecoration>[],
    this.renderFinalNewline = MonacoRenderFinalNewline.on,
    this.dimmedLineNumberColor,
    this.cursorLine,
    this.onLineTap,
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
  final double width;
  final double padding;
  final EditorLayerColors colors;
  final TextStyle textStyle;
  final ViewModel? viewModel;

  /// Optional custom row heights (WP3 P2). When given, line numbers are placed
  /// with `ViewLayout.lineTop` / `lineHeightFor` (and [viewZoneController]'s
  /// zones shift them too) instead of the fixed-height arithmetic.
  final LineHeightsManager? lineHeights;

  /// Optional view zones (WP3 P3). Zones change row offsets, so the gutter
  /// listens to the controller and re-derives its layout when zones change.
  final ViewZoneController? viewZoneController;
  final Color? lineNumberColor;

  /// Upstream `LineNumbersOverlay._activeModelLineNumber`
  /// (`lineNumbers.ts:73-86`): the primary cursor's model line, independent of
  /// `renderLineHighlight`. `prepareRender` adds the `active-line-number`
  /// class to this line in every rendered mode (`lineNumbers.ts:195-197`), so
  /// its label is painted with [activeLineNumberColor] in `on`, `interval` and
  /// `relative` alike (`lineNumbers.css:31-33`). `off` renders nothing
  /// (`lineNumbers.ts:148-151`).
  final int? activeLineNumber;
  final Color? activeLineNumberColor;

  /// Fallback `editorLineNumber.activeForeground` for the cursor line in
  /// `relative` mode when [activeLineNumber] is not supplied (upstream wraps
  /// that line's real number in `.relative-current-line-number` inside the
  /// active `.line-numbers` div, `lineNumbers.ts:124-126,195-197`). Null falls
  /// back to the normal line-number color.
  final Color? relativeCurrentLineColor;

  /// `renderLineHighlight: gutter | all` — paint the active line's margin
  /// background and border behind the line number. Unlike the line-number
  /// color this is independent of the active-line class and follows
  /// `currentLineHighlight.ts:184-189` (`_shouldRenderInMargin`).
  final bool showLineHighlight;

  /// 1:1: editor focus state for the margin highlight fill
  /// (`currentLineHighlight.ts:237-251`): `.monaco-editor.focused
  /// .margin-view-overlays .current-line-margin` uses
  /// `editor.lineHighlightBackground`; the unfocused rule uses
  /// `editor.inactiveLineHighlightBackground` (default = the active colour).
  /// `showLineHighlight` is the caller-gated `_shouldRenderInMargin()`
  /// (`currentLineHighlight.ts:184-189`), which already folds
  /// `renderLineHighlightOnlyWhenFocus` into the decision.
  final bool focused;

  /// 1:1: `editor.inactiveLineHighlightBackground`; null falls back to
  /// [EditorLayerColors.currentLine] (`editorColorRegistry.ts:15`).
  final Color? inactiveLineHighlightColor;

  /// `editor.lineNumbers`; `relative`/`interval` need [cursorLine].
  final MonacoLineNumbers lineNumbersMode;

  /// Upstream `lineNumbers.renderFn`: the `(lineNumber) => string` function
  /// used by `RenderLineNumbersType.Custom` (`lineNumbers.ts:109-112`).
  final LineNumberRenderFn? lineNumberRenderFn;

  /// Model decorations whose `lineNumberClassName` is painted as extra
  /// classes on the line-number span (`lineNumbers.ts:157-179`). Filtering and
  /// sorting happen inside the painter; the port has no CSS, so the resulting
  /// class names are exposed as metadata via
  /// [EditorGutterPainter.lineNumberClassNamesForModelLine].
  final List<ModelDecoration> lineNumberDecorations;

  /// `editor.renderFinalNewline` (`on`/`off`/`dimmed`): how the last line is
  /// rendered when the file ends with a newline
  /// (`lineNumbers.ts:186-194`). `off` hides that line's number, `dimmed`
  /// paints it with [dimmedLineNumberColor].
  final MonacoRenderFinalNewline renderFinalNewline;

  /// `.dimmed-line-number` colour: `editorLineNumber.dimmedForeground`, or
  /// `editorLineNumber.foreground` at 40% alpha (`lineNumbers.ts:220-229`);
  /// null falls back to the normal line-number colour.
  final Color? dimmedLineNumberColor;

  /// Model line of the primary cursor; upstream `_lastCursorModelPosition`
  /// (relative mode measures from it; interval mode always shows it).
  final int? cursorLine;

  final void Function(int lineNumber, {bool extend})? onLineTap;
  final double wheelSensitivity;
  final double fastScrollSensitivity;
  final bool scrollPredominantAxis;

  /// `editor.scrollbar.handleMouseWheel` (upstream default `true`): when
  /// false the gutter leaves the wheel alone.
  ///
  /// Upstream has no gutter-specific wheel listener: the gutter wheel reaches
  /// the one listener the scrollable element attaches to the whole view node
  /// (`editorScrollbar.ts:45` `listenOnDomNode`, `:58` `handleMouseWheel`), so
  /// this gate applies to content, gutter, strip and bar alike.
  final bool handleMouseWheel;

  /// `editor.scrollbar.alwaysConsumeMouseWheel` (upstream default `true`):
  /// when false, a wheel that would change nothing is not claimed, so an
  /// enclosing scrollable may take it (`scrollableElement.ts:572-577`
  /// `consumeMouseWheel = didScroll`).
  final bool alwaysConsumeMouseWheel;

  /// The `mouseWheelZoom` claim for a wheel over the gutter, supplied by the
  /// host (non-null ⇔ `editor.mouseWheelZoom`); returns true when the signal
  /// was consumed for zoom and the scroll half must be skipped.
  ///
  /// Upstream zooms from the same view node the gutter wheel reaches
  /// (`mouseHandler.ts:149-188`, capture listener at `:188`, gated at `:152`),
  /// independently of `handleMouseWheel` — so the claim runs before the scroll
  /// gates, exactly like `MonacoEditorView._handlePointerSignal` and the
  /// minimap strip's handler. Optional: a host that builds its own gutter
  /// (the read-only `SemiCodeView`) keeps the pre-wave187 behaviour until it
  /// passes one.
  final bool Function(PointerSignalEvent event)? onZoomWheelSignal;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: ColoredBox(
        color: colors.background,
        // The gutter accepts the wheel too. It sits to the left of the text and is a natural
        // place to scroll from, but it is a separate widget from `MonacoEditorView`, so
        // without this a wheel over the line numbers did nothing at all. Registration goes
        // through the resolver so the wheel scrolls the editor rather than the page it is
        // embedded in.
        //
        // Upstream has no separate gutter listener: this one handler stands in for
        // both halves of the view node's wheel handling — `mouseWheelZoom` first
        // (`mouseHandler.ts:149-188`) and then the `editor.scrollbar.*` gates
        // (`editorScrollbar.ts:58-63` → `scrollableElement.ts:487-488,572-577`),
        // so the gutter behaves exactly like the content, the strip and the bar.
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
              // 572-577`): a wheel that changes nothing is not registered,
              // so whatever encloses the editor may take it.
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
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (PointerDownEvent event) {
              if ((event.buttons & kPrimaryButton) != 0) {
                _reportLineTap(event.localPosition, false);
              }
            },
            onPointerMove: (PointerMoveEvent event) {
              if ((event.buttons & kPrimaryButton) != 0) {
                _reportLineTap(event.localPosition, true);
              }
            },
            child: ListenableBuilder(
              // 行号区是 `MonacoEditorView` 的兄弟节点，滚动的 `setState` 只重建 view 自身，
              // 不会带着 gutter 一起重建 —— 所以这里必须自己监听 `scroll`，否则行号会一直
              // 停在首屏（滚动时文字走了，行号却不动）。
              // Zone changes also move rows, so the controller is merged in when
              // present (custom line-height changes rebuild the host as usual).
              listenable: viewZoneController == null
                  ? scroll
                  : Listenable.merge(<Listenable>[scroll, viewZoneController!]),
              builder: (BuildContext context, Widget? child) {
                final Color numberColor =
                    lineNumberColor ??
                    colors.foreground.withValues(alpha: 0.55);
                return CustomPaint(
                  key: const ValueKey<String>('editor-line-number-gutter'),
                  painter: EditorGutterPainter(
                    document: document,
                    metrics: metrics,
                    scrollTop: scroll.scrollTop,
                    padding: padding,
                    color: numberColor,
                    textStyle: textStyle.copyWith(color: numberColor),
                    viewModel: viewModel,
                    lineHeights: lineHeights,
                    viewZoneController: viewZoneController,
                    activeLineNumber: activeLineNumber,
                    activeColor: activeLineNumberColor ?? numberColor,
                    relativeCurrentLineColor:
                        relativeCurrentLineColor ?? numberColor,
                    showLineHighlight: showLineHighlight,
                    focused: focused,
                    inactiveLineHighlightColor: inactiveLineHighlightColor,
                    lineNumbersMode: lineNumbersMode,
                    lineNumberRenderFn: lineNumberRenderFn,
                    lineNumberDecorations: lineNumberDecorations,
                    renderFinalNewline: renderFinalNewline,
                    dimmedLineNumberColor: dimmedLineNumberColor,
                    cursorLine: cursorLine,
                    highlightColor: colors.currentLine,
                    highlightBorder: colors.effectiveCurrentLineBorder,
                    highlightBorderWidth: colors.currentLineBorderWidth,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  void _reportLineTap(Offset localPosition, bool extend) {
    final void Function(int lineNumber, {bool extend})? callback = onLineTap;
    if (callback == null) return;
    final int totalRows = viewModel?.viewLineCount ?? document.getLineCount();
    if (totalRows <= 0) return;
    final double contentY = scroll.scrollTop + localPosition.dy;
    final ViewLayout? layout = resolveLayout(scroll.viewportHeight);
    final int row =
        (layout != null
                ? layout.lineNumberAtContentY(contentY)
                : metrics.rowAtContentY(contentY))
            .clamp(1, totalRows);
    final int line = viewModel == null
        ? row
        : viewModel!.getLine(row).modelLineNumber;
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    callback(line, extend: extend || shift);
  }

  /// The zone/custom-height-aware layout for the current state, or null when
  /// neither custom heights nor zones are in use (fixed-height fast path).
  ///
  /// Built at the current scroll offset and the given viewport height so hit
  /// testing (row under the pointer) and painting disagree about nothing.
  ViewLayout? resolveLayout(double viewportHeight) {
    if (lineHeights == null && viewZoneController == null) return null;
    final ViewModel? vm = viewModel;
    return vm != null
        ? ViewLayout.compute(
            metrics: metrics,
            viewModel: vm,
            scrollTop: scroll.scrollTop,
            viewportHeight: viewportHeight,
            lineHeights: lineHeights,
            viewZoneController: viewZoneController,
          )
        : ViewLayout.forRowCount(
            metrics: metrics,
            viewLineCount: document.getLineCount(),
            scrollTop: scroll.scrollTop,
            viewportHeight: viewportHeight,
            lineHeights: lineHeights,
            viewZoneController: viewZoneController,
          );
  }
}

class EditorGutterPainter extends CustomPainter {
  EditorGutterPainter({
    required this.document,
    required this.metrics,
    required this.scrollTop,
    required this.padding,
    required this.color,
    required this.textStyle,
    this.viewModel,
    this.lineHeights,
    this.viewZoneController,
    this.activeLineNumber,
    required this.activeColor,
    this.relativeCurrentLineColor,
    this.showLineHighlight = false,
    this.focused = true,
    this.inactiveLineHighlightColor,
    this.lineNumbersMode = MonacoLineNumbers.on,
    this.lineNumberRenderFn,
    this.lineNumberDecorations = const <ModelDecoration>[],
    this.renderFinalNewline = MonacoRenderFinalNewline.on,
    this.dimmedLineNumberColor,
    this.cursorLine,
    required this.highlightColor,
    this.highlightBorder,
    this.highlightBorderWidth = 2,
  }) : lineHeightsRevision = lineHeights?.revision,
       zonesRevision = viewZoneController?.revision;

  final Document document;
  final EditorLineMetrics metrics;
  final double scrollTop;
  final double padding;
  final Color color;
  final TextStyle textStyle;
  final ViewModel? viewModel;
  final LineHeightsManager? lineHeights;
  final ViewZoneController? viewZoneController;

  /// Revisions captured at construction so an in-place revision bump (same
  /// manager/controller identity) still repaints the painter.
  final int? lineHeightsRevision;
  final int? zonesRevision;

  /// Upstream `LineNumbersOverlay._activeModelLineNumber`
  /// (`lineNumbers.ts:73-86`): the primary cursor's model line. The active
  /// line-number colour follows it in every rendered mode, independent of
  /// `renderLineHighlight` (`currentLineHighlight.ts:184-189` only controls
  /// the margin background, not the `active-line-number` class).
  final int? activeLineNumber;
  final Color activeColor;

  /// Color of the cursor line in `relative` mode; null uses [textStyle]'s.
  final Color? relativeCurrentLineColor;
  final bool showLineHighlight;

  /// 1:1: editor focus state for the margin highlight fill
  /// (`currentLineHighlight.ts:237-251`): focused uses [highlightColor]
  /// (`editor.lineHighlightBackground`), unfocused uses
  /// [inactiveLineHighlightColor] falling back to [highlightColor]
  /// (`editor.inactiveLineHighlightBackground`, default = active).
  final bool focused;

  /// 1:1: `editor.inactiveLineHighlightBackground`; null falls back to
  /// [highlightColor].
  final Color? inactiveLineHighlightColor;

  /// `editor.lineNumbers`; governs which model lines paint a label.
  final MonacoLineNumbers lineNumbersMode;

  /// Upstream `lineNumbers.renderFn` for `RenderLineNumbersType.Custom`
  /// (`lineNumbers.ts:109-112`): `labelForModelLine` calls it for the model
  /// line and paints its string verbatim; `null` falls back to the absolute
  /// model line number (upstream's `String(modelLineNumber)` fallthrough).
  final LineNumberRenderFn? lineNumberRenderFn;

  /// Decorations whose `lineNumberClassName` is carried on the line-number
  /// span (`lineNumbers.ts:157-179`). No CSS in Flutter: the class tokens are
  /// exposed via [lineNumberClassNamesForModelLine] /
  /// [lineNumberClassNameSuffixForModelLine] for hosts/tests, while the
  /// active-line and dimmed-final-line classes remain colour rules
  /// ([colorForModelLine], [isDimmedFinalLine]).
  final List<ModelDecoration> lineNumberDecorations;

  /// `editor.renderFinalNewline` (`on`/`off`/`dimmed`): hides the final line's
  /// number when it is empty and the mode is `off`, or paints it with the
  /// dimmed colour when the mode is `dimmed` (`lineNumbers.ts:186-194`).
  final MonacoRenderFinalNewline renderFinalNewline;

  /// `.dimmed-line-number` colour (`editorLineNumber.dimmedForeground`, or
  /// `editorLineNumber.foreground` at 40% alpha, `lineNumbers.ts:220-229`);
  /// null keeps the normal line-number colour.
  final Color? dimmedLineNumberColor;

  /// Model line of the primary cursor; relative/interval read it.
  final int? cursorLine;

  final Color highlightColor;

  /// `editor.lineHighlightBorder` border on `.current-line-exact-margin`
  /// (`currentLineHighlight.ts:253-261`); callers passing resolved theme
  /// colours supply `EditorLayerColors.effectiveCurrentLineBorder`, which
  /// folds in the `!lineHighlight || isTransparent() || defines(border)` rule.
  final Color? highlightBorder;

  /// Stroke width for [highlightBorder] (`2px`, or `1px` under high contrast).
  final double highlightBorderWidth;

  /// Whether the final model line is empty — upstream
  /// `viewModel.getLineLength(lineCount) === 0`, i.e. the file ends with a
  /// newline (`lineNumbers.ts:186`). An empty document (lineCount 1, line 1
  /// empty) also satisfies it, like upstream; the document's final line cannot
  /// be past the end here, but a caller-supplied line count can be, so the
  /// length lookup is guarded.
  bool get _finalLineIsEmpty {
    final int lineCount = document.getLineCount();
    if (lineCount < 1) return false;
    return document.getLineLength(lineCount) == 0;
  }

  /// The label painted for [modelLineNumber] under the current mode/state.
  ///
  /// Mirrors upstream `_getLineRenderLineNumber` plus the `renderFinalNewline`
  /// override in `prepareRender` (`lineNumbers.ts:186-194`); exposed so tests
  /// can assert the rendered labels without scraping the canvas.
  String labelForModelLine(int modelLineNumber) => lineNumberLabel(
    mode: lineNumbersMode,
    modelLineNumber: modelLineNumber,
    cursorModelLineNumber: cursorLine ?? 1,
    finalModelLineNumber: document.getLineCount(),
    renderFinalNewline: renderFinalNewline,
    finalLineIsEmpty: _finalLineIsEmpty,
    renderFn: lineNumberRenderFn,
  );

  /// The `lineNumberClassName` values that upstream would append to the
  /// line-number div of [modelLineNumber] (`lineNumbers.ts:157-179`), in
  /// `Range.compareRangesUsingEnds` order. Decorations are first filtered to
  /// those with a non-empty class name ([sortedLineNumberDecorations]).
  List<String> lineNumberClassNamesForModelLine(int modelLineNumber) =>
      lineNumberClassNamesForLine(
        sortedLineNumberDecorations(lineNumberDecorations),
        modelLineNumber,
      );

  /// Upstream's `extraClassNames` decoration contribution for
  /// [modelLineNumber]: each class string prefixed with a space, in sorted
  /// order (`lineNumbers.ts:177`: `extraClassNames += ' ' + className`).
  String lineNumberClassNameSuffixForModelLine(int modelLineNumber) =>
      lineNumberClassNamesForModelLine(
        modelLineNumber,
      ).map((String name) => ' $name').join();

  /// Whether [modelLineNumber] carries `dimmed-line-number`
  /// (`lineNumbers.ts:191-193`: `lineNumber === lineCount &&
  /// getLineLength(lineNumber) === 0 && _renderFinalNewline === 'dimmed'`).
  bool isDimmedFinalLine(int modelLineNumber) =>
      renderFinalNewline == MonacoRenderFinalNewline.dimmed &&
      modelLineNumber == document.getLineCount() &&
      _finalLineIsEmpty;

  /// The model line whose number carries the active colour: the primary
  /// cursor's line appended as `.active-line-number` by `prepareRender`
  /// (`lineNumbers.ts:195-197`), falling back to [cursorLine] in `relative`
  /// mode when the caller only supplies the cursor line. Upstream
  /// `_activeModelLineNumber` is updated on every cursor move
  /// (`lineNumbers.ts:78-80`), not gated on `renderLineHighlight`.
  int? get _activeModelLineNumber => activeLineNumber ?? cursorLine;

  /// The color painted for [modelLineNumber] under the current mode/state.
  ///
  /// Upstream `.monaco-editor .line-numbers.active-line-number` uses
  /// `editorLineNumber.activeForeground` in every mode (`lineNumbers.css:31-33`):
  /// `prepareRender` adds that class to the cursor line for `on`, `interval`
  /// and `relative` (`lineNumbers.ts:195-197`), after `off` returns early
  /// (`lineNumbers.ts:148-151`). In `relative` mode the active cursor line is
  /// the one showing the real line number (`lineNumbers.ts:124-126`), while its
  /// neighbours keep `editorLineNumber.foreground`.
  ///
  /// The dimmed final line's rule `.monaco-editor .line-numbers.dimmed-line-number`
  /// (`lineNumbers.ts:224-226`) is emitted by the theming participant after the
  /// static `.line-numbers.active-line-number` rule (`lineNumbers.css:30-33`)
  /// with equal specificity, so it wins even when the cursor sits on the
  /// terminal line (`prepareRender` adds both classes, `lineNumbers.ts:191-197`).
  Color colorForModelLine(int modelLineNumber) {
    if (isDimmedFinalLine(modelLineNumber)) {
      return dimmedLineNumberColor ?? _baseColorForModelLine(modelLineNumber);
    }
    return _baseColorForModelLine(modelLineNumber);
  }

  /// The colour without the `dimmed-line-number` override: the active colour on
  /// the cursor line, `relativeCurrentLineColor` in `relative`, else the
  /// normal line-number colour.
  Color _baseColorForModelLine(int modelLineNumber) {
    final int? active = _activeModelLineNumber;
    if (active != null && modelLineNumber == active) {
      return activeColor;
    }
    if (lineNumbersMode == MonacoLineNumbers.relative &&
        cursorLine != null &&
        modelLineNumber == cursorLine) {
      return relativeCurrentLineColor ?? textStyle.color ?? color;
    }
    return textStyle.color ?? color;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final ViewModel? vm = viewModel;
    final int finalModelLineNumber = document.getLineCount();
    final ViewLayout? layout = _resolveLayout(size.height);
    final ({int startLineNumber, int endLineNumber}) range =
        layout?.visibleRowRange ??
        metrics.visibleRowRange(
          scrollTop: scrollTop,
          viewportHeight: size.height,
          totalLines: vm?.viewLineCount ?? document.getLineCount(),
        );

    for (int row = range.startLineNumber; row <= range.endLineNumber; row++) {
      int line = row;
      final double rowTop =
          (layout != null ? layout.lineTop(row) : metrics.rowTop(row)) -
          scrollTop;
      final double rowHeight = layout?.lineHeightFor(row) ?? metrics.lineHeight;
      if (vm != null) {
        final int modelLine = vm.getLine(row).modelLineNumber;
        if (showLineHighlight && modelLine == _activeModelLineNumber) {
          _paintHighlight(canvas, size, rowTop, rowHeight);
        }
        // Wrapped continuation rows do not repeat the line number.
        if (row > 1 && vm.getLine(row - 1).modelLineNumber == modelLine) {
          continue;
        }
        line = modelLine;
      } else if (showLineHighlight && _activeModelLineNumber == line) {
        _paintHighlight(canvas, size, rowTop, rowHeight);
      }
      final String label = lineNumberLabel(
        mode: lineNumbersMode,
        modelLineNumber: line,
        cursorModelLineNumber: cursorLine ?? 1,
        finalModelLineNumber: finalModelLineNumber,
        renderFinalNewline: renderFinalNewline,
        finalLineIsEmpty: _finalLineIsEmpty,
        renderFn: lineNumberRenderFn,
      );
      // `off` and the hidden rows of `interval` paint no text; the line
      // highlight above still shows for the active line.
      if (label.isEmpty) continue;
      final TextPainter painter = TextPainter(
        text: TextSpan(
          text: label,
          style: textStyle.copyWith(color: colorForModelLine(line)),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();

      final double top = rowTop + (rowHeight - painter.height) / 2;
      // Right-align: Monaco's line numbers sit against the content edge.
      painter.paint(canvas, Offset(size.width - padding - painter.width, top));
      painter.dispose();
    }
  }

  /// Builds the layout used by [paint], or null on the fixed-height fast path.
  ViewLayout? _resolveLayout(double viewportHeight) {
    if (lineHeights == null && viewZoneController == null) return null;
    final ViewModel? vm = viewModel;
    return vm != null
        ? ViewLayout.compute(
            metrics: metrics,
            viewModel: vm,
            scrollTop: scrollTop,
            viewportHeight: viewportHeight,
            lineHeights: lineHeights,
            viewZoneController: viewZoneController,
          )
        : ViewLayout.forRowCount(
            metrics: metrics,
            viewLineCount: document.getLineCount(),
            scrollTop: scrollTop,
            viewportHeight: viewportHeight,
            lineHeights: lineHeights,
            viewZoneController: viewZoneController,
          );
  }

  void _paintHighlight(Canvas canvas, Size size, double top, double height) {
    final Rect rect = Rect.fromLTWH(0, top, size.width, height);
    // 1:1: `currentLineHighlight.ts:237-251` — `.monaco-editor.focused
    // .margin-view-overlays .current-line-margin { background-color:
    // <editor.lineHighlightBackground> }`, `.monaco-editor
    // .margin-view-overlays .current-line-margin { background-color:
    // <editor.inactiveLineHighlightBackground> }` (default = the active one).
    final Color fill = focused
        ? highlightColor
        : (inactiveLineHighlightColor ?? highlightColor);
    if (fill.a > 0) {
      canvas.drawRect(rect, Paint()..color = fill);
    }
    final Color? border = highlightBorder;
    if (border != null && border.a > 0) {
      canvas.drawRect(
        rect.deflate(highlightBorderWidth / 2),
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke
          ..strokeWidth = highlightBorderWidth,
      );
    }
  }

  @override
  bool shouldRepaint(EditorGutterPainter old) =>
      old.scrollTop != scrollTop ||
      old.document.getVersionId() != document.getVersionId() ||
      old.metrics.lineHeight != metrics.lineHeight ||
      old.color != color ||
      old.activeLineNumber != activeLineNumber ||
      old.activeColor != activeColor ||
      old.relativeCurrentLineColor != relativeCurrentLineColor ||
      old.showLineHighlight != showLineHighlight ||
      old.focused != focused ||
      old.inactiveLineHighlightColor != inactiveLineHighlightColor ||
      old.lineNumbersMode != lineNumbersMode ||
      !identical(old.lineNumberRenderFn, lineNumberRenderFn) ||
      !_sameLineNumberDecorations(
        old.lineNumberDecorations,
        lineNumberDecorations,
      ) ||
      old.renderFinalNewline != renderFinalNewline ||
      old.dimmedLineNumberColor != dimmedLineNumberColor ||
      old.cursorLine != cursorLine ||
      old.highlightColor != highlightColor ||
      old.highlightBorder != highlightBorder ||
      old.highlightBorderWidth != highlightBorderWidth ||
      old.lineHeights != lineHeights ||
      old.lineHeightsRevision != lineHeightsRevision ||
      old.viewZoneController != viewZoneController ||
      old.zonesRevision != zonesRevision ||
      !identical(old.viewModel, viewModel);
}
