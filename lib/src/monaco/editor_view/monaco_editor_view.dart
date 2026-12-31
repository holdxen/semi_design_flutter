// The assembled editor view: virtualised text rows plus the overlay layers.
//
// This is the piece that finally makes the two halves one widget:
//   * `EditorViewport` renders the *rows* (real `RenderBox`es, so they shape and
//     cache independently);
//   * `EditorLayerStack` paints the *overlays* (selection, indent guides, current
//     line, caret) on top of them.
//
// 1:1 reference: `View` composes `ViewLines` with `contentViewOverlays` and
// `ViewCursors` in that order (see `view.ts`). The split here is the same; what
// differs is that the rows are Flutter render objects rather than DOM elements.
//
// Order (bottom to top):
//   1. EditorViewport   — background is painted by the background layer instead
//   2. layer stack      — background → selections → indent guides → cursors
//
// The text layer of the stack is *not* used: the rows already paint the text, so
// including `EditorViewLinesLayer` would draw every glyph twice.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FlutterView;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, listEquals, ValueListenable;
import 'package:flutter/gestures.dart'
    show
        GestureBinding,
        PointerDeviceKind,
        PointerEnterEvent,
        PointerHoverEvent,
        PointerScrollEvent,
        PointerSignalEvent,
        kMiddleMouseButton,
        kPrimaryButton,
        kSecondaryButton;
import 'package:flutter/services.dart'
    show
        HardwareKeyboard,
        KeyDownEvent,
        KeyRepeatEvent,
        LogicalKeyboardKey,
        SystemMouseCursors;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter/widgets.dart';

import '../textbuffer/document.dart';
import '../textbuffer/line_injected_text.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/strings.dart' show nextCharLength;
import '../textbuffer/selection.dart';
import '../textbuffer/word_character_classifier.dart' show usualWordSeparators;
import '../cursor_columns.dart' show mouseTargetMouseColumn;
import '../controller/monaco_editor_controller.dart';
import '../controller/column_selection.dart';
import '../controller/goto_line.dart' show visibleColumnFromColumn;
import '../controller/editor_options.dart'
    show MonacoEditorOptions, MonacoMultiCursorModifier, MonacoRenderWhitespace;
import '../commands/context_key_service.dart';
import '../commands/default_keybindings.dart';
import '../commands/keybinding.dart';
import '../controller/tab_focus_mode.dart';
import '../input/flutter_keymap.dart';
import '../input/tab_key_bridge.dart';
import '../language/inlay_hint.dart' show RenderedInlayHintLabelPart;
import 'editor_cursor_style.dart';
import 'editor_decoration.dart';
import 'caret_animation.dart';
import 'cursor_movement.dart';
import 'selection_controller.dart';
import 'editor_layer.dart';
import 'editor_layer_stack.dart';
import 'editor_line.dart';
import 'editor_line_metrics.dart';
import 'click_link_trigger_modifier.dart';
import 'editor_inlay_hint.dart';
import 'inlay_hints_layer.dart'
    show InlayHintCssProperties, injectedTextCellsForRun;
import 'editor_line_horizontal_geometry.dart';
import 'editor_scroll_state.dart';
import 'editor_scrollbar.dart';
import 'bracket_pair_colorizer.dart';
import 'content_widgets.dart';
import 'display_text.dart';
import 'drop_into_editor.dart';
import 'drag_and_drop.dart';
import 'line_heights.dart';
import 'long_lines_helper.dart';
import 'middle_scroll.dart';
import 'syntax_highlighter.dart';
import 'view_layout.dart';
import 'view_model.dart';
import 'view_zones.dart';
import 'editor_viewport.dart';
import 'layers/background_layer.dart';
import 'layers/indent_guides_layer.dart';
import 'layers/content_decorations_layer.dart';
import 'layers/selections_layer.dart';

/// 1:1: `EditorOption.mouseStyle` — the pointer shown over the content.
enum EditorMouseStyle {
  /// An I-beam, as over a text field. Monaco's default.
  text,

  /// The platform arrow.
  pointer,

  /// The copy cursor (`cursor: copy`), used when a modifier would duplicate.
  copy,
}

/// A complete, scrollable editor view.
/// 1:1: `ViewLines.HORIZONTAL_EXTRA_PX` (`viewLines.ts:101`): the extra pixels
/// added to the left of the horizontal reveal box ("no-one wants to type near
/// the edge of the viewport").
const double kHorizontalExtraPx = 30;

/// Pure horizontal reveal computation, 1:1 with upstream `ViewLines`:
/// `_computeScrollLeftToReveal` (`viewLines.ts:784-838`) plus
/// `_computeMinimumScrolling` (`:839-870`).
///
/// The reveal box is the visible range of the target (`boxStartX..boxEndX`,
/// already rounded to whole pixels upstream). With the default non-minimal
/// reveal (`horizontalRevealRequest.minimalReveal` is false for the API /
/// cursor paths mirrored here):
///
/// ```ts
/// boxStartX = Math.max(0, boxStartX - ViewLines.HORIZONTAL_EXTRA_PX);
/// boxEndX += this._revealHorizontalRightPadding;
/// ```
///
/// The viewport end is `scrollLeft + viewportWidth - layoutInfo.verticalScrollbarWidth`
/// (`viewLines.ts:789`): the scrollbar width is the `scrollbar.verticalScrollbarSize`
/// option (`editorOptions.ts:3042`), not whether an overlay bar is drawn.
///
/// Returns the new `scrollLeft`, or `null` when the request does not scroll
/// horizontally (multi-line selection: upstream `_computeScrollLeftToReveal`
/// returns `null` for a selection spanning lines).
double? computeScrollLeftToReveal({
  required double scrollLeft,
  required double viewportWidth,
  required double boxStartX,
  required double boxEndX,
  bool multiLine = false,
  double revealHorizontalRightPadding = 15,
  double verticalScrollbarWidth = 0,
}) {
  if (multiLine) return null;
  // `Math.round(visibleRange.left)` / `Math.round(left + width)` upstream: the
  // visible range box is whole pixels before padding and comparisons.
  double start = boxStartX.roundToDouble();
  double end = boxEndX.roundToDouble();
  start = math.max(0, start - kHorizontalExtraPx);
  end += revealHorizontalRightPadding;
  final double viewportStartX = scrollLeft;
  final double viewportEndX = math.max(
    viewportStartX,
    viewportStartX + viewportWidth - verticalScrollbarWidth,
  );
  final double viewportLength = (viewportEndX - viewportStartX).roundToDouble();
  final double boxLength = (end - start).roundToDouble();
  if (boxLength < viewportLength) {
    // The box would fit in the viewport.
    if (start < viewportStartX) return start;
    if (end > viewportEndX) return math.max(0, end - viewportLength);
    return scrollLeft;
  }
  // The box would not fit in the viewport: reveal the beginning of the box.
  return start;
}

/// The shared `mouseWheelZoom` wheel-gesture accumulator (MON-F-59).
///
/// Upstream keeps exactly one of these: the `_setupMouseWheelZoomListener`
/// closure in `src/vs/editor/browser/controller/mouseHandler.ts:149-188`
/// closes over `prevMouseWheelTime`, `gestureStartZoomLevel` and
/// `gestureAccumulatedDelta` (`:144-147`) while registering a **single**
/// `mousewheel` listener on `viewHelper.viewDomNode` (`:188`), gated on
/// `EditorOption.mouseWheelZoom` (`:152`). Because that node is the whole
/// editor, a gesture that starts over the content and continues over the
/// gutter, the minimap strip or the scrollbar bar keeps accumulating in the
/// same closure (a gap of more than 50 ms between two wheel events resets it,
/// `:171-175`).
///
/// The port hands each region its own `Listener` instead: the strip and the
/// gutter are siblings of `MonacoEditorView` (a `Stack` stops hit-testing at
/// the first child that is hit), so a signal landing there never enters the
/// view's `State`. The gesture state therefore cannot live inside one widget —
/// one instance per editor is created by `SemiCodeEditor` and handed to the
/// view ([MonacoEditorView.zoomGesture]), the strip's wheel handler and
/// `EditorLineNumberGutter`. The view falls back to a private instance when a
/// host mounts it standalone without one.
class EditorWheelZoomGesture {
  double _accumulator = 0;
  DateTime? _lastWheelTime;

  /// The zoom half of a region's wheel handler, 1:1 with the first branch of
  /// `MonacoEditorView._handlePointerSignal` and upstream's `onMouseWheel`
  /// (`mouseHandler.ts:149-186`).
  ///
  /// Claims [event] for zoom when [zoomStep] is non-null (i.e.
  /// `editor.mouseWheelZoom` is on) and the platform's zoom modifiers are
  /// held (`hasMouseWheelZoomModifiers`, `mouseHandler.ts:190-197`), registering
  /// with the pointer-signal resolver the way upstream's handler calls
  /// `preventDefault`/`stopPropagation` (`:164-165`/`:183-184`) so the page around
  /// the editor does not scroll while zooming. Returns `true` when the caller
  /// must skip its scroll half — the zoom listener runs before the scroll
  /// gates, exactly as upstream's capture listener (`:188`) runs before the
  /// scrollable element's.
  ///
  /// Otherwise any partial gesture is dropped (the view's pre-scroll reset),
  /// because a wheel that did not zoom starts a fresh gesture.
  bool handleWheelSignal(
    PointerSignalEvent event, {
    required ValueChanged<double>? zoomStep,
  }) {
    if (zoomStep != null &&
        event is PointerScrollEvent &&
        _zoomModifiersPressed()) {
      GestureBinding.instance.pointerSignalResolver.register(event, (
        PointerSignalEvent resolved,
      ) {
        if (resolved is! PointerScrollEvent) return;
        apply(resolved.scrollDelta.dy, zoomStep);
      });
      return true;
    }
    reset();
    return false;
  }

  /// `hasMouseWheelZoomModifiers` (`mouseHandler.ts:190-197`), 1:1 including
  /// its platform branch:
  ///
  /// * macOS (`platform.isMacintosh`, darwin only — `base/common/platform.ts:
  ///   78,104,148`): Cmd **or** Ctrl — "cmd + two fingers scroll (`metaKey`)
  ///   and also the two fingers pinch gesture (`ctrKey`)" — never Shift/Alt;
  /// * every other platform: Ctrl only **and not while Cmd is held**
  ///   (`ctrlKey && !metaKey`), never Shift/Alt.
  ///
  /// The platform reads `defaultTargetPlatform == TargetPlatform.macOS` —
  /// the repo's `platform.isMacintosh` convention (e.g. `:3288`, `:3309`,
  /// `click_link_trigger_modifier.dart:33-37`) — so tests can pin the branch
  /// through `debugDefaultTargetPlatformOverride`.
  bool _zoomModifiersPressed() {
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    bool held(LogicalKeyboardKey left, LogicalKeyboardKey right) =>
        pressed.contains(left) || pressed.contains(right);
    final bool ctrl = held(
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.controlRight,
    );
    final bool meta = held(
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.metaRight,
    );
    final bool shift = held(
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.shiftRight,
    );
    final bool alt = held(
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.altRight,
    );
    final bool isMacintosh = defaultTargetPlatform == TargetPlatform.macOS;
    return isMacintosh
        ? ((meta || ctrl) && !shift && !alt)
        : (ctrl && !meta && !shift && !alt);
  }

  /// Drops any partial gesture — the reset `MonacoEditorView
  /// ._handlePointerSignal` runs between its zoom branch and its scroll
  /// gates, so a wheel that did not zoom starts a fresh gesture.
  void reset() {
    _accumulator = 0;
    _lastWheelTime = null;
  }

  /// Accumulates one wheel delta toward a zoom step, calling [zoomStep] with
  /// a signed step (+1 zooms in).
  ///
  /// A physical wheel notch arrives as one large delta and zooms one step; a
  /// trackpad sends many small deltas that are accumulated until they reach a
  /// full step (`mouseHandler.ts:168-184`: one gesture, 50 ms window).
  void apply(double dy, ValueChanged<double> zoomStep) {
    if (dy == 0) return;
    final DateTime now = DateTime.now();
    final DateTime? last = _lastWheelTime;
    if (last == null ||
        now.difference(last) > const Duration(milliseconds: 50)) {
      _accumulator = 0;
    }
    _lastWheelTime = now;
    // A physical wheel notch arrives as one large delta: zoom one step.
    if (dy.abs() >= 80) {
      _accumulator = 0;
      zoomStep(dy > 0 ? -1 : 1);
      return;
    }
    // Trackpads send many small deltas; accumulate them before zooming.
    _accumulator += dy;
    const double threshold = 40;
    while (_accumulator.abs() >= threshold) {
      final bool down = _accumulator > 0;
      _accumulator += down ? -threshold : threshold;
      zoomStep(down ? -1 : 1);
    }
  }
}

class MonacoEditorView extends StatefulWidget {
  const MonacoEditorView({
    super.key,
    required this.document,
    this.controller,
    required this.metrics,
    required this.textStyle,
    required this.colors,
    this.scrollState,
    this.applyScrollMetrics = true,
    this.selection,
    this.selections,
    this.cursorStyle = EditorCursorStyle.line,
    this.cursorBlinking = EditorCursorBlinking.blink,
    this.cursorWidth = 2,
    this.showCurrentLine = true,
    this.renderLineHighlightOnlyWhenFocus = false,
    this.unfoldOnClickAfterEndOfLine = false,
    this.showIndentGuides = true,
    this.tabSize = 4,
    this.scrollbarHoverListenable,
    this.showScrollbars = true,
    this.minimapRightInset = 0,
    this.verticalScrollbarVisibility = ScrollbarVisibility.auto,
    this.horizontalScrollbarVisibility = ScrollbarVisibility.auto,
    this.verticalScrollbarSize = _verticalScrollbarThickness,
    this.verticalSliderSize,
    this.horizontalScrollbarSize = _horizontalScrollbarThickness,
    this.horizontalSliderSize,
    this.verticalHasArrows = false,
    this.horizontalHasArrows = false,
    this.arrowSize = 11,
    this.handleMouseWheel = true,
    this.alwaysConsumeMouseWheel = true,
    this.scrollByPage = false,
    this.scrollBeyondLastLine = true,
    this.scrollBeyondLastColumn = 4,
    this.revealHorizontalRightPadding = 15,
    this.ignoreHorizontalScrollbarInContentHeight = false,
    this.bracketColorizer,
    this.bracketColorPalette = const <int>[],
    this.decorations = const <EditorDecoration>[],
    this.scrollBy = const Offset(0, 60),
    this.mouseWheelScrollSensitivity = 1,
    this.fastScrollSensitivity = 5,
    this.scrollPredominantAxis = true,
    this.overscanRows = 1,
    this.focusable = true,
    this.keyboardEnabled = true,
    this.focusNode,
    this.autofocus = false,
    this.showCaretWhenUnfocused = false,
    this.mouseStyle = EditorMouseStyle.text,
    this.dragAndDropTargetColor = const Color(0xFF000000),
    this.highlighter,
    this.viewModel,
    this.lineHeights,
    this.viewZoneController,
    this.onCaretMoved,
    this.onSelectionChanged,
    this.onContentWidthChanged,
    this.onContextMenu,
    this.onScrollbarContextMenu,
    this.onUnfoldFoldHeadClick,
    this.rulerMarkers = const <EditorRulerMarker>[],
    this.renderWhitespace = MonacoRenderWhitespace.none,
    this.whitespaceColor,
    this.onZoomChange,
    this.zoomGesture,
    this.onHoverPosition,
    this.onPreviewKeyEvent,
    this.onMoveFocus,
    this.onLinkActivated,
    this.onHoverInlayHint,
    this.onInlayHintClick,
    this.onInlayHintDoubleClick,
    this.transformSpans,
    this.inlayHints = const <EditorInlayHint>[],
    this.injectedTextColors,
    this.injectedTextCssProperties,
    this.multiCursorModifier = MonacoMultiCursorModifier.altKey,
    this.extraKeybindings = const <KeybindingRule>[],
    this.onMiddleScrollDirectionChanged,
    this.dropIntoEditor,
    this.dropIntoEditorEnabled = true,
    this.contentWidgetRegistry,
    this.allowOverflow = true,
    this.styleOverflowSuffix = true,
  });

  final Document document;

  /// Optional controller. When supplied it becomes the source of truth for
  /// selections (and later content/input); key presses are resolved through the
  /// keybinding table and dispatched as commands on this controller.
  ///
  /// The legacy path (no controller) keeps the view's own selection handling so
  /// existing read-only hosts and tests do not change behaviour.
  final MonacoEditorController? controller;
  final EditorLineMetrics metrics;
  final TextStyle textStyle;
  final EditorLayerColors colors;

  /// External scroll state; one is created when omitted (and disposed with the
  /// widget in that case).
  final EditorScrollState? scrollState;

  /// Whether this view writes its content/viewport dimensions into the shared
  /// [scrollState].
  ///
  /// The side-by-side diff layout shares one [EditorScrollState] between the
  /// original and modified panes. If both wrote their own `contentWidth` /
  /// `viewportWidth`, the shared extent became whichever pane happened to
  /// build last: in a full addition the (tiny) original pane could overwrite
  /// the modified pane's wide content, making the horizontal scrollbar
  /// disappear mid-drag. The modified pane owns the shared dimensions (as
  /// upstream, where the modified editor drives the diff scroll).
  final bool applyScrollMetrics;

  /// Initial selection, taken once when the widget is created.
  ///
  /// Not a binding: after the first frame the view owns its selection, because a selection
  /// changes from input (drag, Shift+arrow) and a parent rebuild must not erase it. A host
  /// that needs the live value reads it from [onSelectionChanged].
  ///
  /// (An earlier version treated this as a binding and read it on every paint, which made
  /// every Shift+arrow render as a collapsed caret: the parent rebuilt with the old range
  /// and overwrote the new one.)
  final Range? selection;

  /// All selections; defaults to `[selection]`.
  final List<Range>? selections;

  final EditorCursorStyle cursorStyle;
  final EditorCursorBlinking cursorBlinking;
  final double cursorWidth;

  final bool showCurrentLine;

  /// 1:1: `editor.renderLineHighlightOnlyWhenFocus` (default `false`).
  ///
  /// `AbstractLineHighlightOverlay._shouldRenderInContent`
  /// (`currentLineHighlight.ts:191-198`): gated on `!onlyWhenFocus || _focused`.
  /// When false (upstream default) an unfocused editor still paints the
  /// current-line highlight, with `editor.inactiveLineHighlightBackground`
  /// (`currentLineHighlight.ts:247-251`); when true the layer is skipped while
  /// unfocused.
  final bool renderLineHighlightOnlyWhenFocus;
  /// 1:1: `editor.unfoldOnClickAfterEndOfLine`.
  ///
  /// A left press in the empty content at or after the end of a **collapsed**
  /// fold's head line unfolds that region. Upstream
  /// `FoldingController.onEditorMouseDown` accepts `MouseTargetType.CONTENT_TEXT`
  /// when `range.startColumn === model.getLineMaxColumn(lineNumber)` and
  /// `CONTENT_EMPTY` when the hit is on a line (not `isAfterLines`); the
  /// mouseup handler then toggles only a collapsed region that starts there.
  /// Off by default, like upstream.
  final bool unfoldOnClickAfterEndOfLine;
  final bool showIndentGuides;
  final int tabSize;

  /// Whether overlay scrollbars are drawn on the right and bottom edges.
  ///
  /// They appear only on an axis whose content actually overflows. A host that draws its
  /// own scrollbars sets this false. This only governs drawing: the content
  /// width still reserves [verticalScrollbarSize] like upstream
  /// `ViewLayout._computeContentWidth` (`viewLayout.ts:332`), which always adds
  /// `layoutInfo.verticalScrollbarWidth` = `scrollbar.verticalScrollbarSize`
  /// (`editorOptions.ts:3042`) — so the diff panes' inner views keep the
  /// upstream inner editors' reservation.
  final bool showScrollbars;

  /// How much of this view's box on the right belongs to the minimap strip's
  /// slot instead of to `layoutInfo.contentWidth`.
  ///
  /// Upstream's scrollable element — the node this view stands in for — is
  /// laid out at `layoutInfo.contentLeft` with
  /// `width = contentWidth + minimapWidth` when `minimap.side` is `right`,
  /// and with `width = contentWidth` when it is `left`
  /// (`EditorScrollbar._setLayout`, `editorScrollbar.ts:104-117`), so its
  /// right edge is always the **editor's** right edge while
  /// `contentWidth = remainingWidth - minimapWidth` (`editorOptions.ts:3071`)
  /// stops `minimapWidth` short of it. The host lays this view's box out the
  /// same way (the box ends at the editor edge), so every *logical* width —
  /// the scroll viewport, the content widgets' clamp and max width — has to
  /// subtract the slot again to stay on `layoutInfo.contentWidth`.
  ///
  /// The value is the strip's width with `side: right`, `0` with
  /// `side: left` (that slot sits in front of the gutter, outside this box)
  /// and `0` with the minimap off. The strip itself is the host's absolute
  /// sibling and paints over the slot, exactly like upstream's node
  /// (`minimap.ts:1537-1539`); the vertical bar keeps the last
  /// `verticalScrollbarSize` px of the box (`verticalScrollbar.ts:76-81`),
  /// i.e. outside both the text viewport and the strip.
  final double minimapRightInset;

  /// Whether the pointer is inside the *whole* editor, when that is larger
  /// than this view's box.
  ///
  /// Upstream's `listenOnDomNode` for the scrollbar is the editor view DOM
  /// node, which also contains the line-number gutter / glyph margin; in the
  /// port those are siblings on `SemiCodeEditor` / `SemiCodeView`. The host
  /// passes an bool notifier for its whole surface so hovering the gutter
  /// reveals the auto scrollbars like upstream. This view's own content-area
  /// hover is tracked independently.
  final ValueListenable<bool>? scrollbarHoverListenable;

  /// 1:1: `editor.scrollbar.vertical` (`ScrollbarVisibility`):
  /// * `auto` — visible only while the pointer is over the editor or after a
  ///   scroll, fading out 500ms after the pointer leaves / the scroll ends;
  /// * `visible` — always shown while the content overflows;
  /// * `hidden` — never shown (`isNeeded` still governs the other two).
  final ScrollbarVisibility verticalScrollbarVisibility;

  /// 1:1: `editor.scrollbar.horizontal` (`ScrollbarVisibility`).
  final ScrollbarVisibility horizontalScrollbarVisibility;

  /// 1:1: `editor.scrollbar.verticalScrollbarSize` (default 14): the
  /// cross-axis size of the vertical scrollbar track.
  final double verticalScrollbarSize;

  /// 1:1: `editor.scrollbar.verticalSliderSize`; defaults to
  /// [verticalScrollbarSize].
  final double? verticalSliderSize;

  /// 1:1: `editor.scrollbar.horizontalScrollbarSize` (default 12).
  final double horizontalScrollbarSize;

  /// 1:1: `editor.scrollbar.horizontalSliderSize`; defaults to
  /// [horizontalScrollbarSize].
  final double? horizontalSliderSize;

  /// 1:1: `editor.scrollbar.verticalHasArrows` / `horizontalHasArrows`: render
  /// the two end arrow buttons and reserve [arrowSize] at each track end.
  final bool verticalHasArrows;
  final bool horizontalHasArrows;

  /// 1:1: `editor.scrollbar.arrowSize` (default 11).
  final double arrowSize;

  /// 1:1: `editor.scrollbar.handleMouseWheel` (default true): when false the
  /// editor does not listen to wheel events.
  final bool handleMouseWheel;

  /// 1:1: `editor.scrollbar.alwaysConsumeMouseWheel` (default true). When
  /// false a wheel event that would not change the scroll offset is not
  /// claimed, so an enclosing scrollable can consume it
  /// (`ScrollableElement._onMouseWheel`'s `consumeMouseWheel = didScroll`).
  final bool alwaysConsumeMouseWheel;

  /// 1:1: `editor.scrollbar.scrollByPage`. A track press scrolls one page
  /// (the viewport extent) in the pressed direction instead of centring the
  /// thumb under the pointer.
  final bool scrollByPage;

  /// 1:1: `editor.scrollBeyondLastLine`.
  ///
  /// When true and the content is taller than the viewport, the scroll extent gets an extra
  /// page, so the last line can be scrolled up to the top of the viewport and the text can
  /// leave the view instead of stopping with the last line pinned to the bottom. This is the
  /// blank space Monaco lets you scroll into past the end of a file.
  final bool scrollBeyondLastLine;

  /// 1:1: `editor.scrollBeyondLastColumn`.
  final int scrollBeyondLastColumn;

  /// 1:1: `editor.revealHorizontalRightPadding` (default 15, range `0..1000`).
  ///
  /// Right-hand padding of the horizontal reveal box; see
  /// [computeScrollLeftToReveal] (`viewLines.ts:784-870`). The diff editor
  /// sets 45 on its modified / unified pane
  /// (`diffEditorEditors.ts:174`: `15 + ENTIRE_DIFF_OVERVIEW_WIDTH(30)`).
  final int revealHorizontalRightPadding;

  /// 1:1: `editor.scrollbar.ignoreHorizontalScrollbarInContentHeight`.
  ///
  /// When false (the upstream default), a visible horizontal scrollbar adds its
  /// height to the scrollable content height when [scrollBeyondLastLine] is
  /// off, so the last line can be scrolled clear of the bar. Upstream
  /// `ViewLayout._getContentHeight` only applies this to the non-scroll-beyond
  /// branch; setting this true opts out of the extra height.
  final bool ignoreHorizontalScrollbarInContentHeight;

  /// 可选的括号着色器；非空且 [bracketColorPalette] 非空时启用括号对着色。
  final BracketColorizer? bracketColorizer;

  /// 括号着色的 ARGB 调色板。
  final List<int> bracketColorPalette;

  /// Pixels scrolled per wheel notch.
  final Offset scrollBy;

  final double mouseWheelScrollSensitivity;
  final double fastScrollSensitivity;
  final bool scrollPredominantAxis;

  final int overscanRows;

  /// Whether the view takes focus on tap.
  ///
  /// A read-only viewer sets this true: focus is what makes the caret visible and lets
  /// the keyboard scroll, and neither of those registers a text-input client. What would
  /// is an `EditableText` in the tree, and there is none.
  final bool focusable;

  /// Whether keyboard commands are dispatched. A viewer that hides its caret or
  /// deliberately ignores keys passes false; the controller path otherwise
  /// treats every focusable controller-backed view as keyboard-driven.
  final bool keyboardEnabled;

  /// Optional focus node for the editor. When omitted the view creates and
  /// disposes its own.
  final FocusNode? focusNode;

  /// Whether the editor requests focus when first mounted; only meaningful
  /// when it is focusable.
  final bool autofocus;

  /// Whether the caret is drawn when the view does not have focus.
  ///
  /// Monaco hides the caret on blur. A viewer that is never focused (embedded in a
  /// document, say) can set this so its caret is visible anyway.
  final bool showCaretWhenUnfocused;

  /// The pointer shown over the content.
  ///
  /// 1:1: `mouseStyle` defaults to `'text'`, which is the I-beam a text field
  /// uses — the same affordance a browser gives a `contenteditable` region.
  final EditorMouseStyle mouseStyle;

  /// Colour of the drag-and-drop target border (upstream CSS class `dnd-target`).
  ///
  /// Upstream keys it off the theme base (`dnd.css`): `vs` / `hc-light` black,
  /// `vs-dark` `#AEAFAD`, `hc-black` white — see
  /// [dragAndDropTargetBorderColor].
  final Color dragAndDropTargetColor;

  /// Optional syntax source; rows render in [textStyle] without one.
  final SyntaxHighlighter? highlighter;

  /// Decoration backgrounds painted under the glyphs.
  ///
  /// Diff highlights and the diagonal alignment fill use this; an ordinary code
  /// viewer leaves it empty.
  final List<EditorDecoration> decorations;

  /// Optional projection into view lines, which makes folding and wrapping visible.
  ///
  /// When supplied, [document]'s line count no longer drives the scroll extent — the
  /// view model's does.
  final ViewModel? viewModel;

  /// Optional custom line heights (WP3 P2).
  ///
  /// Model-space decorations are resolved against [viewModel] by `ViewLayout` on
  /// every frame (folding and wrapping are already applied). Row heights, content
  /// height, scroll/reveal, layer geometry and hit testing all read the resulting
  /// layout, so a tall line shifts every row after it and clicks land on the
  /// correct visual row.
  ///
  /// [LineHeightsManager] is a value holder rather than a `Listenable` (the layout
  /// compares its revision); after calling `apply`/`add`/`remove` on it, rebuild
  /// the host (or call `setState` on the stateful parent) as with any other
  /// decoration change. Projection changes (folding, wrapping, line count) are
  /// picked up automatically when [viewModel] rebuilds. Decorations are anchored
  /// in model space, so without a [viewModel] only heights the manager already
  /// resolved for an identity projection are honoured.
  final LineHeightsManager? lineHeights;

  /// Optional view zones (WP3 P3): inter-line whitespace with optional widgets.
  ///
  /// Zones are resolved by `ViewLayout` (model anchors mapped through
  /// [viewModel] when present), occupy their height in the scrollable content,
  /// and their builders are rendered by `EditorViewport` at the resolved top.
  /// [ViewZoneController] is a `ChangeNotifier`: adding, updating or removing a
  /// zone rebuilds the editor and updates the scroll extent without the host
  /// having to call `setState`.
  ///
  /// Pointer hits inside a zone follow [ViewZoneHitPolicy]: `capture` consumes
  /// the click (no caret move), `nearestLine` maps it to the line the zone is
  /// anchored after, `passthrough` to the next line.
  final ViewZoneController? viewZoneController;

  /// Called when a tap or drag lands on the content, with the position in **model**
  /// coordinates.
  ///
  /// Null makes the view non-interactive for caret placement, which is what a pure
  /// display wants. The conversion goes through the view model when one is supplied, so a
  /// click on a folded body reports the fold's head line rather than a hidden one.
  final ValueChanged<Position>? onCaretMoved;

  /// Called when the *selection* changes — a drag, Shift+arrow, or a click that clears one.
  ///
  /// Separated from [onCaretMoved] because the two answer different questions: a host that
  /// shows a caret readout only wants the caret, while a host that implements copy needs
  /// the range. The range is normalised, so a backwards selection reports the same range as
  /// the equivalent forwards one.
  final ValueChanged<Range?>? onSelectionChanged;

  /// Called (post-frame) when the measured content width grows.
  ///
  /// The editor measures rows during layout and applies the new width one frame
  /// later, and that metric change does not move the scroll offset, so the
  /// scroll state emits no notification. An owner that draws its own scrollbars
  /// (the diff pane does) needs this signal to show the horizontal bar as soon
  /// as the content becomes wider than the viewport.
  final ValueChanged<double>? onContentWidthChanged;

  /// Called on a secondary (right) mouse button press with the pointer position
  /// in the view's local coordinates. The host decides what menu to show.
  final ValueChanged<Offset>? onContextMenu;

  /// Called on a secondary (right) mouse button press over the vertical or
  /// horizontal scrollbar, with the pointer position in the view's content
  /// coordinates. Upstream classifies those presses as
  /// `MouseTargetType.SCROLLBAR` (`mouseTarget.ts` `_hitTestScrollbar`), and the
  /// scrollbar branch of `ContextMenuController._onContextMenu` derives the
  /// target position from the vertical offset alone.
  final ValueChanged<Offset>? onScrollbarContextMenu;

  /// Called with the collapsed fold head's start line when a press matched
  /// [unfoldOnClickAfterEndOfLine]. The host owns the folding regions, so the
  /// view only reports the request.
  final ValueChanged<int>? onUnfoldFoldHeadClick;

  /// Lightweight overview-ruler markers drawn on the vertical scrollbar.
  final List<EditorRulerMarker> rulerMarkers;

  /// `editor.renderWhitespace` mode.
  final MonacoRenderWhitespace renderWhitespace;

  /// `editorWhitespace.foreground`, used for visible whitespace glyphs.
  final Color? whitespaceColor;

  /// Called with a signed zoom step when Ctrl/Cmd + wheel is used.
  final ValueChanged<double>? onZoomChange;

  /// Shared `mouseWheelZoom` gesture state (see [EditorWheelZoomGesture]).
  ///
  /// Upstream accumulates the whole editor's zoom gesture in one closure on
  /// the view node (`mouseHandler.ts:144-147`), so a gesture that crosses the
  /// content, the gutter and the minimap strip keeps accumulating. The host
  /// that builds those sibling regions passes the same instance to each of
  /// them and to this view; without one the view keeps a private accumulator
  /// (it is mounted standalone by hosts and tests that have no strip/gutter).
  final EditorWheelZoomGesture? zoomGesture;

  /// Reports the model position under a mouse hover, or null on exit.
  final ValueChanged<Position?>? onHoverPosition;


  /// Optional first-chance key handler (for host widgets like the suggest
  /// popup). Returning handled prevents editor commands from running.
  final KeyEventResult Function(KeyEvent event)? onPreviewKeyEvent;

  /// Moves Flutter focus when Tab focus mode is on (`editorTabMovesFocus`) or
  /// the model is read-only, so Tab/Shift+Tab are not trapped by the editor.
  ///
  /// Upstream lets the browser/workbench move focus when no `tab`/`outdent`
  /// command matches. In Flutter that traversal belongs to the host tree; when
  /// omitted the view uses the enclosing `FocusTraversalGroup` policy
  /// (`FocusNode.nextFocus`/`previousFocus`). Return true when focus moved so
  /// the key is consumed; returning false lets the event continue to Flutter's
  /// own traversal.
  final MonacoTabFocusMover? onMoveFocus;

  /// Called on a trigger-modified click (`ClickLinkGesture`'s
  /// `hasTriggerModifier`: strict per-platform trigger, `altKey` → Meta on
  /// macOS / Ctrl elsewhere, `ctrlCmd` → Alt); return true when a link handled
  /// the click.
  ///
  /// 1:1: `LinkDetector.onEditorMouseUp` (`links.ts:210-219`). The side-by-side
  /// modifier (`mouseEvent.hasSideBySideModifier`, `clickLinkGesture.ts:48`)
  /// is read by the host/semi at the same pointer-down from the live keyboard
  /// state; the view only gates on the trigger modifier, so a side-only press
  /// never activates a link.
  ///
  /// [isLeftClick] is `ClickLinkMouseEvent.isLeftClick` of the mouse-up event
  /// (`clickLinkGesture.ts:28,45`): the host's Go-to-Definition fallback
  /// (`goToDefinitionAtPosition.ts:285-291` `isEnabled`) requires a left
  /// click, so a middle click with `mouseMiddleClickAction: 'openLink'`
  /// opens a document link but must not fall through to definition.
  final bool Function(Position position, {bool isLeftClick})? onLinkActivated;

  /// Reports the inlay-hint label part under a mouse hover, or null on exit.
  ///
  /// 1:1: `InlayHintsController._getInlayHintLabelPart` / the
  /// `ClickLinkGesture.onMouseMoveOrRelevantKeyDown` half of
  /// `_installLinkGesture`. The record is the model line and the
  /// **projection-space** offset inside the injected run
  /// (`InlayHintsInjectionLayer.hitTest`'s `outputOffset`), so the host resolves
  /// the part through the layer that owns the decorations.
  final ValueChanged<({int lineNumber, int outputOffset})?>? onHoverInlayHint;

  /// Called on a trigger-modified click on an inlay-hint label part; return
  /// true when a part handled the click.
  ///
  /// 1:1: `ClickLinkGesture.onExecute` → `goToDefinitionWithLocation` /
  /// `_invokeCommand` (`inlayHintsController.ts:332-347`). The payload uses the
  /// same record as [onHoverInlayHint]. The side-by-side modifier
  /// (`inlayHintsLocations.ts:104`: `openToSide = event.hasSideBySideModifier`)
  /// is read by the host/semi at the same pointer-down; the view gate only
  /// requires the trigger modifier, so side-only never activates a part.
  final bool Function(int lineNumber, int outputOffset)? onInlayHintClick;

  /// Called when a double click lands on an inlay-hint label part; return
  /// true when a part handled it (the double-click no longer selects a word).
  ///
  /// 1:1: `_installDblClickGesture` (`onMouseUp` with `event.detail === 2`).
  final bool Function(int lineNumber, int outputOffset)? onInlayHintDoubleClick;

  /// Reports the middle-drag scroll direction (`n`/`s`/`w`/`e`, combined) while
  /// a middle-button scroll session is active; empty when it ends or while the
  /// pointer is inside the 5px dead zone.
  ///
  /// 1:1: upstream writes the same string to the editor's
  /// `data-scroll-direction` attribute and styles the scroll dot from it.
  final ValueChanged<String>? onMiddleScrollDirectionChanged;

  /// Optional last-step span transform (e.g. semantic token colours).
  final List<SyntaxSpan> Function(
    int modelLine,
    String text,
    List<SyntaxSpan> spans,
  )?
  transformSpans;

  /// Inlay hints injected into row text, in model coordinates.
  final List<EditorInlayHint> inlayHints;

  /// Optional colours of one model-injected hint run, resolved by the host.
  ///
  /// Inlay hints are injected text now (`InlayHintsInjectionLayer`), so the
  /// view paints them from the model's runs; upstream takes their colours from
  /// `DynamicCssRules` class names, which Dart does not have, so the host answers
  /// `editorInlayHint*Foreground` / `editorInlayHint*Background` per run.
  final ({Color? foreground, Color? background}) Function(LineInjectedText run)?
  injectedTextColors;

  /// Optional resolved CSS properties of one model-injected inlay-hint run.
  ///
  /// The host answers `(LineInjectedText run) =>
  /// inlayLayer.cssPropertiesForRun(run)` — upstream's inline
  /// `CssProperties` (`fontSize`, `fontFamily` + fallback, active-link
  /// `textDecoration` / `cursor`, `editor.inlayHints.padding` box + radius).
  /// Forwarded to [EditorViewport] so the row renderer styles the injected
  /// label parts; null keeps the base row style.
  final InlayHintCssProperties? Function(LineInjectedText run)?
  injectedTextCssProperties;

  /// Modifier used for Alt/Ctrl+click multi-cursor actions.
  final MonacoMultiCursorModifier multiCursorModifier;

  /// Host keybinding rules; merged with platform defaults (higher weight wins).
  final List<KeybindingRule> extraKeybindings;

  /// Optional drop/paste-into controller (`contrib/dropOrPasteInto`).
  ///
  /// When omitted the view lazily creates its own [DropIntoEditorController]
  /// with the upstream default providers (plain text, absolute URI path, and
  /// relative path when a workspace root is configured). Pass a controller to
  /// register providers with priorities or to call [DropIntoEditorController.pasteInto].
  ///
  /// A host-supplied controller is not disposed by the view; a view-owned one
  /// is disposed with the view.
  final DropIntoEditorController? dropIntoEditor;

  /// Whether dragging text/URI payloads onto the editor applies a drop edit.
  ///
  /// Read-only controllers and controller-less (viewer) editors never accept a
  /// drop, regardless of this flag. The drop indicator and Escape cleanup are
  /// also disabled when this is false.
  final bool dropIntoEditorEnabled;

  /// Host content widgets (`IContentWidget` upstream) rendered in this view.
  ///
  /// 1:1: `CodeEditorWidget._contentWidgets` + `ViewContentWidgets`. The
  /// registry is a [ChangeNotifier]: adding, moving, replacing or removing a
  /// widget rebuilds the view without the host calling `setState`. The view
  /// never disposes a host-supplied registry (the host owns it).
  ///
  /// Anchors are resolved by [ContentWidgetViewportGeometry]: model positions
  /// are validated and projected through [viewModel], converted to viewport
  /// pixels from the current [ViewLayout] and scrolled offsets, and placed with
  /// upstream's two-pass ABOVE / BELOW / EXACT preference choice. Widgets with
  /// `allowEditorOverflow` (and [allowOverflow]) render in the non-clipped layer
  /// above the editor body; the rest are clipped to the viewport.
  final ContentWidgetRegistry? contentWidgetRegistry;

  /// 1:1: `EditorOption.allowOverflow` (default `true`).
  ///
  /// The effective flag of a widget is `widget.allowEditorOverflow &&
  /// allowOverflow`, exactly as `ViewContentWidgets.Widget` computes it
  /// (`(this._actual.allowEditorOverflow || false) && allowOverflow`). Turn it
  /// off to keep every content widget inside the editor's bounds.
  final bool allowOverflow;

  /// Whether the `Show more` suffix is painted as an upstream `.mtkoverflow`
  /// box (`viewLines.css:34-46`: button background/foreground, 1px
  /// `contrastBorder`, radius 2, padding 4, hover background + underline) from
  /// [colors]. The editable `SemiCodeEditor` overlays its own interactive
  /// button (`_InlineShowMoreButton`) and passes false so the inline suffix
  /// stays a foreground-only span beneath that overlay.
  final bool styleOverflowSuffix;

  /// Upstream scrollbar layout defaults (`scrollbar.verticalScrollbarSize`
  /// 14, `scrollbar.horizontalScrollbarSize` 12).
  static const double _verticalScrollbarThickness =
      kDefaultVerticalScrollbarSize;
  static const double _horizontalScrollbarThickness =
      kDefaultHorizontalScrollbarSize;

  @override
  MonacoEditorViewStateOf createState() => _MonacoEditorViewState();
}

/// Public typed facade of [MonacoEditorView]'s state.
///
/// The concrete state class is private; hosts can obtain this facade with a
/// `GlobalKey<MonacoEditorViewStateOf>` and tests with
/// `tester.state<MonacoEditorViewStateOf>(find.byType(MonacoEditorView))`.
abstract class MonacoEditorViewStateOf extends State<MonacoEditorView> {
  /// The vertical layout used on the last build (tests / diagnostics).
  ViewLayout? get debugLayout;

  /// 1:1 `ICodeEditor.getOffsetForColumn` (`editorBrowser.ts:1221-1226`,
  /// `codeEditorWidget.ts:1687-1692`, `view.ts:683-695`).
  ///
  /// Returns the horizontal offset in CSS pixels of [column] on model line
  /// [lineNumber] relative to the beginning of the rendered VIEW line's content
  /// (unscrolled content coordinates). It excludes the gutter
  /// (`glyphMarginWidth + lineNumbersWidth + decorationsWidth`) and does NOT
  /// subtract `scrollLeft`; to convert to an editor-local DOM x offset use
  /// upstream `codeEditorWidget.ts:1678`:
  /// `offset + glyphMarginWidth + lineNumbersWidth + decorationsWidth - scrollLeft`.
  ///
  /// [lineNumber] and [column] are clamped via `model.validatePosition` before
  /// converting model position to view position (so under word wrap an EOL
  /// position maps to the last wrapped segment and its x is relative to that
  /// segment's start). Returns `-1` when view geometry is unavailable or the
  /// resolved view line is outside the currently rendered viewport range, or
  /// when the resulting position is unresolvable (`viewLines.ts:482-486`).
  ///
  /// Only meaningful for lines currently rendered in the viewport (`viewLines.ts`
  /// / `editorBrowser.ts:1222-1224` "Use this method with caution").
  double getOffsetForColumn(int lineNumber, int column);

  /// 1:1 `ICodeEditor.getWidthOfLine` (`editorBrowser.ts:1228`,
  /// `codeEditorWidget.ts:1694-1699`, `view.ts:697-705`). Upstream's public name
  /// `getWidthOfLine` delegates to internal `view.getLineWidth`.
  ///
  /// Converts the model end-of-line position to a view position first, so under
  /// word wrap this returns the pixel width of the LAST view line (wrapped
  /// segment) containing the model line's EOL — not the sum of segments and not
  /// the full logical line width (`viewLines.getLineWidth(viewLine)`).
  ///
  /// Returns `-1` when view geometry is unavailable or that view line is outside
  /// the currently rendered viewport range `[rendStartLineNumber,
  /// rendEndLineNumber]` (`viewLines.ts:400-405`). For rendered lines the width
  /// is the shaped row content width (`RenderEditorLine.size.width`), with a
  /// monospace visual-column estimate only if a rendered row has no render
  /// object; result is rounded like upstream `viewLine.getWidth`.
  double getWidthOfLine(int lineNumber);
}

class _MonacoEditorViewState extends MonacoEditorViewStateOf
    with TickerProviderStateMixin {
  EditorScrollState? _ownedScroll;
  EditorScrollState get _scroll =>
      widget.scrollState ?? (_ownedScroll ??= EditorScrollState());

  FocusNode? _ownedFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownedFocus ??= FocusNode());

  // --- Scrollbar reveal state (`ScrollableElement`'s `_mouseIsOver` /
  // `_isDragging` / `_revealOnScroll`; `ScrollbarVisibilityController`).

  /// Whether the pointer is inside the scrollable (editor content) area.
  bool _scrollbarPointerInside = false;

  /// Combined pointer-over state: this view's content area or the host's
  /// whole-editor notifier (gutter / glyph margin included, see
  /// [MonacoEditorView.scrollbarHoverListenable]).
  bool get _scrollbarPointerIsInside =>
      _scrollbarPointerInside ||
      (widget.scrollbarHoverListenable?.value ?? false);

  /// Whether a scrollbar thumb drag is in flight.
  bool _scrollbarDragging = false;

  /// `_rawShouldBeVisible` of upstream's visibility controller: the scrollbars
  /// were revealed by a pointer enter or a scroll.
  bool _scrollbarsRevealed = false;

  /// Upstream's `HIDE_TIMEOUT` (500ms) after a scroll-reveal with the pointer
  /// outside the editor.
  Timer? _scrollbarHideTimer;

  /// 1:1: `ScrollbarVisibilityController._applyVisibilitySetting`. `isNeeded`
  /// (content overflow) is applied separately, at the call site.
  bool _scrollbarShouldBeVisible(ScrollbarVisibility visibility) {
    switch (visibility) {
      case ScrollbarVisibility.hidden:
        return false;
      case ScrollbarVisibility.visible:
        return true;
      case ScrollbarVisibility.auto:
        return _scrollbarsRevealed;
    }
  }

  /// 1:1: `ScrollableElement._onMouseOver`.
  void _onScrollbarAreaEnter() {
    if (_scrollbarPointerInside) return;
    _scrollbarPointerInside = true;
    _revealScrollbars();
  }

  /// 1:1: DOM `mouseover` fires on every pointer move over the editor (it
  /// bubbles from child elements), not only when the pointer first enters the
  /// region. Upstream's `_onMouseOver` therefore re-reveals on any movement;
  /// without this an auto-hidden scrollbar stayed hidden while the pointer
  /// moved inside the editor (it only came back after leaving the editor and
  /// entering it again).
  void _onScrollbarAreaHover() {
    _scrollbarPointerInside = true;
    _revealScrollbars();
  }

  /// 1:1: `ScrollableElement._onMouseLeave`.
  void _onScrollbarAreaLeave() {
    if (!_scrollbarPointerInside) return;
    _scrollbarPointerInside = false;
    _hideScrollbars();
  }

  /// 1:1: `ScrollableElement._reveal` (also called by `_onDidScroll` when
  /// `_revealOnScroll` is on, which upstream enables by default).
  void _revealScrollbars() {
    _scrollbarHideTimer?.cancel();
    if (!_scrollbarsRevealed && mounted) {
      setState(() => _scrollbarsRevealed = true);
    } else {
      _scrollbarsRevealed = true;
    }
    _scheduleScrollbarHide();
  }

  /// The host's whole-editor hover flag changed (e.g. pointer entered the
  /// line-number gutter, which is outside this view's box).
  void _onScrollbarHoverListenableChanged() {
    if (_scrollbarPointerIsInside) {
      _revealScrollbars();
    } else {
      _hideScrollbars();
    }
  }

  void _scheduleScrollbarHide() {
    if (_scrollbarPointerIsInside || _scrollbarDragging) return;
    _scrollbarHideTimer?.cancel();
    _scrollbarHideTimer = Timer(
      const Duration(milliseconds: 500),
      _hideScrollbars,
    );
  }

  /// 1:1: `ScrollableElement._hide`.
  void _hideScrollbars() {
    _scrollbarHideTimer?.cancel();
    if (_scrollbarPointerIsInside || _scrollbarDragging) return;
    if (_scrollbarsRevealed && mounted) {
      setState(() => _scrollbarsRevealed = false);
    }
  }

  /// 1:1: `_onDragStart` / `_onDragEnd`.
  void _onScrollbarInteractionChanged(bool dragging) {
    _scrollbarDragging = dragging;
    if (dragging) {
      _revealScrollbars();
    } else {
      _hideScrollbars();
    }
  }

  /// The vertical goal column for up/down, per 1:1: `CursorState`'s column memory.
  final CursorColumnMemory _columnMemory = CursorColumnMemory();

  /// Row render objects, by row number, for exact glyph geometry.
  final Map<int, RenderEditorLine> _rowRenderObjects =
      <int, RenderEditorLine>{};

  /// Whether the font can be assumed strictly monospaced.
  ///
  /// `charWidth * column` is exact only for a monospace font. When a host names a
  /// proportional family the rectangles must come from the shaped text instead, so the
  /// exact path is enabled as soon as any row reports a width that disagrees with the
  /// assumption.
  bool _needsExactColumns = false;

  void _onRowRenderObject(int rowNumber, RenderEditorLine? renderObject) {
    if (renderObject == null) {
      _rowRenderObjects.remove(rowNumber);
      return;
    }
    _rowRenderObjects[rowNumber] = renderObject;
  }

  List<EditorInlayHint> _inlayHintsForLine(int modelLine) {
    if (widget.inlayHints.isEmpty) return const <EditorInlayHint>[];
    return <EditorInlayHint>[
      for (final EditorInlayHint hint in widget.inlayHints)
        if (hint.line == modelLine) hint,
    ];
  }

  /// 1:1: `TextModel.getLineInjectedText(lineNumber)` for this view's document.
  ///
  /// Inlay hints are real model injections now (`InlayHintsInjectionLayer`),
  /// so the mouse/selection column mapping must ask the model exactly as the
  /// row renderer does; the legacy [EditorInlayHint] overlay stays additive for
  /// hosts that keep their hints outside the model.
  List<LineInjectedText> _injectedRunsForLine(int modelLine) {
    final int line = modelLine.clamp(1, widget.document.getLineCount());
    final int startOffset = widget.document.getOffsetAt(line, 1);
    return LineInjectedText.fromDecorations(
          widget.document.getInjectedTextInInterval(
            startOffset,
            startOffset + widget.document.getLineLength(line),
          ),
        )
        .where((LineInjectedText text) => text.lineNumber == line)
        .toList(growable: false);
  }

  /// The character-grid width of one injected run, with this view's font
  /// metrics (`injectedTextCellsForRun`).
  ///
  /// Uses the host's real `' '` measurement (`TextPainter`, upstream's canvas
  /// `measureText`) so the caret / hit-testing columns agree with the rows the
  /// viewport shapes; the fixed char width is only the fallback.
  int _injectedCellsForRun(LineInjectedText run) => injectedTextCellsForRun(
    run,
    fontSize: widget.textStyle.fontSize ?? 0,
    charWidth: widget.metrics.charWidth,
    measureText: _measureSpaceWidth,
  );

  TextStyle? _spaceWidthStyle;
  double? _spaceWidth;

  /// Measures `' '` in the row's base text style through a one-line
  /// `TextPainter`, cached per style.
  double _measureSpaceWidth(String text) {
    final TextStyle style = widget.textStyle;
    if (text == ' ' && _spaceWidthStyle == style && _spaceWidth != null) {
      return _spaceWidth!;
    }
    final double width = measureTextWithStyle(style, text);
    if (text == ' ') {
      _spaceWidthStyle = style;
      _spaceWidth = width.isFinite ? width : null;
    }
    return width;
  }

  /// 1:1: `ModelLineProjectionData.translateToOutputPosition` — the rendered
  /// columns the injected text (and the legacy overlay) add through [column].
  ///
  /// The `right` affinity mirrors the old overlay rule `hint.column <= column`:
  /// a run anchored exactly at the queried model offset counts. Width-only runs
  /// (`paddingLeft` / `paddingRight`) contribute the cells the row renderer
  /// materialises for them, so the caret/selection geometry and the shaped row
  /// agree.
  int _inlayWidthThrough(int modelLine, int column) {
    final int inputOffset = (column - 1).clamp(0, 1 << 30);
    int width = 0;
    for (final EditorInlayHint hint in _inlayHintsForLine(modelLine)) {
      if (hint.column <= column) width += hint.displayText.length;
    }
    final List<LineInjectedText> runs = _injectedRunsForLine(modelLine);
    if (runs.isNotEmpty) {
      width +=
          InjectedTextProjection(runs).translateToOutputOffset(
            inputOffset,
            affinity: InjectedTextPositionAffinity.right,
          ) -
          inputOffset;
      for (final LineInjectedText run in runs) {
        if (run.column - 1 > inputOffset) break;
        if (run.options.content.isEmpty) width += _injectedCellsForRun(run);
      }
    }
    return width;
  }

  /// The 1-based model column for a visual column in a row whose hints are
  /// injected (first row of a model line only).
  ///
  /// Tab expansion still runs on the raw text while injected text shifts the
  /// rendered offsets, so each model offset's display column is
  /// `indent + visual column + injected width through it` — the same rule the
  /// overlay path used, now fed by the model's [InjectedTextProjection].
  int _inlayModelColumnForDisplay({
    required int modelLine,
    required String raw,
    required int indent,
    required int displayColumn,
  }) {
    for (int column = 1; column <= raw.length + 1; column++) {
      final int inputOffset = (column - 1).clamp(0, raw.length);
      final int before =
          indent + visualColumnForRawIndex(raw, inputOffset, widget.tabSize);
      final int through = before + _inlayWidthThrough(modelLine, column);
      if (displayColumn <= through) return column;
    }
    return raw.length + 1;
  }

  /// The model line and projection-space offset of the inlay-hint label part
  /// under a local pointer position, or null when there is none.
  ///
  /// 1:1: `InlayHintsController._getInlayHintLabelPart`: the pointer must be on
  /// `CONTENT_TEXT` (the first row of a model line, where injections live) and
  /// inside an injected run whose `attachedData` is a
  /// [RenderedInlayHintLabelPart]. Padding whitespace runs carry the shared
  /// sentinel instead and are deliberately not actionable.
  ///
  /// The returned offset is in **projection space** — the coordinate
  /// `ModelLineProjectionData.getInjectedTextAtOffset` /
  /// `InlayHintsInjectionLayer.hitTest` use, where a width-only padding run
  /// occupies no offset. The row-space offset from [_displayOffsetAt] expands
  /// tabs and materialises padding cells, so each run's start is translated
  /// through the same accumulators the row renderer uses
  /// (`EditorViewport._applyInjectedRuns`).
  ({int lineNumber, int outputOffset})? _inlayHintLocationAt(
    Offset localPosition,
  ) {
    final ViewModel? viewModel = widget.viewModel;
    final int totalRows =
        viewModel?.viewLineCount ?? widget.document.getLineCount();
    if (totalRows <= 0) return null;
    final ViewLayout layout = _currentLayout();
    final double contentY = localPosition.dy + layout.scrollTop;
    final int? hitRow = _rowForContentY(layout, contentY, totalRows);
    if (hitRow == null) return null;
    final int row = hitRow;
    final ViewLine? viewLine = viewModel?.getLine(row);
    // Injections belong to a model line's first row (wrapped continuations
    // start mid-line), the rule `EditorViewport._injectedRunsForRow` states.
    if (viewLine != null && viewLine.startColumn != 1) return null;
    final String rawText =
        viewLine?.content ?? widget.document.getLineContent(row);
    final int modelLine = viewLine?.modelLineNumber ?? row;
    final List<LineInjectedText> runs = _injectedRunsForLine(modelLine);
    if (runs.isEmpty) return null;
    final int indent = viewLine?.indent ?? 0;
    final int hintWidth = _inlayWidthThrough(modelLine, rawText.length + 1);
    final int displayLength =
        indent +
        hintWidth +
        visualColumnForRawIndex(rawText, rawText.length, widget.tabSize);
    final double contentX = localPosition.dx + _scroll.scrollLeft;
    final int displayColumn = _displayOffsetAt(row, contentX, displayLength);
    // Accumulators: `rowStart` is the rendered offset where the run begins;
    // `projectionStart` the equivalent input-with-injections offset.
    int rowStart = 0;
    int projectionStart = 0;
    for (final LineInjectedText run in runs) {
      final int rawIndex = (run.column - 1).clamp(0, rawText.length);
      final int pos =
          indent +
          visualColumnForRawIndex(rawText, rawIndex, widget.tabSize) +
          rowStart;
      final int contentLength = run.options.content.length;
      final int cells = contentLength > 0
          ? contentLength
          : _injectedCellsForRun(run);
      if (cells > 0 && displayColumn >= pos && displayColumn < pos + cells) {
        final Object? attached = run.options.attachedData;
        if (attached is! RenderedInlayHintLabelPart) return null;
        // One offset inside the run: `getInjectedTextAtOffset` treats a run's
        // right edge (`<= end`) as part of it, so `start` alone would report
        // the previous run when the two touch.
        return (
          lineNumber: modelLine,
          outputOffset: projectionStart + rawIndex + 1,
        );
      }
      rowStart += cells;
      projectionStart += contentLength;
    }
    return null;
  }

  /// 1:1: the model's rendered line for [modelLine]
  /// (`LineInjectedText.applyInjectedText`).
  ///
  /// Handed to `EditorViewport` so its rows render the injected hints as real
  /// text; a same-length answer means the line has no injections.
  String _injectedDisplayText(int modelLine) {
    final int line = modelLine.clamp(1, widget.document.getLineCount());
    return LineInjectedText.applyInjectedText(
      widget.document.getLineContent(line),
      _injectedRunsForLine(line),
    );
  }

  /// Exact glyph offset for a column.
  ///
  /// Rows are created and destroyed as the viewport scrolls, so a row that is not currently
  /// built has no render object. Those fall back to the monospace estimate, which is the
  /// best available answer and is exact whenever the font really is monospaced.
  double _columnOffsetFor(int lineNumber, int column) {
    final RenderEditorLine? row = _rowRenderObjects[lineNumber];
    final ViewModel? viewModel = widget.viewModel;
    String raw;
    int indent = 0;
    int modelLine = lineNumber;
    int startColumn = 1;
    if (viewModel != null) {
      final int line = lineNumber.clamp(1, viewModel.viewLineCount);
      final ViewLine viewLine = viewModel.getLine(line);
      raw = viewLine.content;
      indent = viewLine.indent;
      modelLine = viewLine.modelLineNumber;
      startColumn = viewLine.startColumn;
    } else {
      raw = widget.document.getLineContent(
        lineNumber.clamp(1, widget.document.getLineCount()),
      );
    }
    int visual =
        visualColumnForRawIndex(
          raw,
          (column - 1).clamp(0, raw.length),
          widget.tabSize,
        ) +
        indent;
    if (startColumn == 1) {
      visual += _inlayWidthThrough(modelLine, startColumn + column - 1);
    }
    if (row == null) return visual * widget.metrics.charWidth;
    return row.localOffsetOfColumn(visual + 1);
  }

  /// Display-text offset nearest to a content-space x coordinate.
  ///
  /// The row painter includes wrapped indentation, expanded tabs, and injected
  /// inlay text, so its shaped caret positions are the source of truth whenever
  /// that row is materialised. The fixed-cell fallback is retained for rows
  /// outside the virtualised window.
  int _displayOffsetAt(int rowNumber, double contentX, int displayLength) {
    final RenderEditorLine? row = _rowRenderObjects[rowNumber];
    if (row != null) {
      return (row.columnAtLocalOffset(contentX) - 1).clamp(0, displayLength);
    }
    return (contentX / widget.metrics.charWidth).floor().clamp(
      0,
      displayLength,
    );
  }

  /// Equivalent of upstream `_modelData.hasRealView` (`codeEditorWidget.ts:1688`)
  /// for a non-null `document` view: the view has completed at least one layout
  /// with a non-empty viewport height.
  bool get _hasRealViewGeometry =>
      _lastLayout != null && _scroll.viewportHeight > 0;

  @override
  double getOffsetForColumn(int lineNumber, int column) {
    if (!_hasRealViewGeometry) return -1;
    final Document document = widget.document;
    final ViewModel? viewModel = widget.viewModel;
    final Position modelPosition = EditorLineHorizontalGeometry.validateModelPosition(
      document: document,
      model: viewModel?.model,
      lineNumber: lineNumber,
      column: column,
    );
    final Position viewPosition =
        viewModel?.modelToViewPosition(modelPosition) ?? modelPosition;
    final int viewLineCount =
        viewModel?.viewLineCount ?? document.getLineCount();
    if (viewPosition.lineNumber < 1 ||
        viewPosition.lineNumber > viewLineCount) {
      return -1;
    }
    final ViewLayout layout = _currentLayout();
    final String rawViewLineText = viewModel != null
        ? viewModel.getLine(viewPosition.lineNumber).content
        : document.getLineContent(viewPosition.lineNumber);
    return EditorLineHorizontalGeometry.offsetInRenderedViewLine(
      viewPosition: viewPosition,
      viewLineCount: viewLineCount,
      rendStartLineNumber: layout.firstVisibleLine,
      rendEndLineNumber: layout.lastVisibleLine,
      rawViewLineText: rawViewLineText,
      stopRenderingLineAfter: _stopRenderingLineAfter,
      columnOffset: _columnOffsetFor,
      renderedLineWidth: _renderedLineWidthForViewLine,
    );
  }

  @override
  double getWidthOfLine(int lineNumber) {
    if (!_hasRealViewGeometry) return -1;
    final Document document = widget.document;
    final ViewModel? viewModel = widget.viewModel;
    final Position eolModelPosition =
        EditorLineHorizontalGeometry.endOfLineModelPosition(
          document: document,
          model: viewModel?.model,
          lineNumber: lineNumber,
        );
    final Position viewPosition =
        viewModel?.modelToViewPosition(eolModelPosition) ?? eolModelPosition;
    final int viewLineCount =
        viewModel?.viewLineCount ?? document.getLineCount();
    final ViewLayout layout = _currentLayout();
    return EditorLineHorizontalGeometry.widthInRenderedViewLine(
      viewLineNumber: viewPosition.lineNumber,
      viewLineCount: viewLineCount,
      rendStartLineNumber: layout.firstVisibleLine,
      rendEndLineNumber: layout.lastVisibleLine,
      renderedLineWidth: _renderedLineWidthForViewLine,
    );
  }

  /// Content-space pixel width of a rendered view line: the shaped
  /// `RenderEditorLine` width when materialised (same source as the line
  /// hit-test at `:2076`), falling back to the monospace visual-column estimate
  /// when a line inside the visible range has no render object.
  double _renderedLineWidthForViewLine(int viewLineNumber) {
    final RenderEditorLine? row = _rowRenderObjects[viewLineNumber];
    if (row != null && row.hasSize) return row.size.width;
    final ViewModel? viewModel = widget.viewModel;
    final ViewLine? viewLine =
        viewModel != null &&
            viewLineNumber >= 1 &&
            viewLineNumber <= viewModel.viewLineCount
        ? viewModel.getLine(viewLineNumber)
        : null;
    final int lineCount = widget.document.getLineCount();
    final int safeLine = viewLineNumber.clamp(1, lineCount < 1 ? 1 : lineCount);
    final String rowText =
        viewLine?.content ?? widget.document.getLineContent(safeLine);
    return EditorLineHorizontalGeometry.estimateViewLineWidth(
      rawViewLineText: rowText,
      indent: viewLine?.indent ?? 0,
      modelLine: viewLine?.modelLineNumber ?? safeLine,
      startColumn: viewLine?.startColumn ?? 1,
      tabSize: widget.tabSize,
      charWidth: widget.metrics.charWidth,
      inlayWidthThrough: _inlayWidthThrough,
      stopRenderingLineAfter: _stopRenderingLineAfter,
    );
  }

  /// Layers painted below the glyphs this frame.
  List<EditorLayer> _underlayLayers = const <EditorLayer>[];

  /// Layers painted above the glyphs this frame.
  List<EditorLayer> _overlayLayers = const <EditorLayer>[];

  /// The selection: anchor plus caret.
  ///
  /// The widget owns it because it is the thing the keyboard and pointer both manipulate.
  /// A host that needs to read the selection without waiting for a callback can pass one in
  /// through [SemiCodeView.selectionController]; this default is used otherwise.
  late final SelectionController _selection = SelectionController();

  /// Built-in keymap for the current platform; only the controller path uses it.
  late KeybindingResolver _keybindingResolver = _buildKeybindingResolver();

  KeybindingResolver _buildKeybindingResolver() =>
      KeybindingResolver(<KeybindingRule>[
        ...defaultMonacoKeybindings(os: currentMonacoOperatingSystem()),
        ...widget.extraKeybindings,
      ]);

  /// Viewport height from the last layout, for page moves.
  double _lastViewportHeight = 0;

  /// Viewport width from the last layout, for edge auto-scroll while selecting.
  double _lastViewportWidth = 0;

  /// The vertical layout built on the last frame (tests / diagnostics).
  ViewLayout? _lastLayout;

  /// Whether the last built layout rendered every view line, i.e.
  /// `layout.firstVisibleLine == 1` and `layout.lastVisibleLine >= rowCount`.
  ///
  /// 1:1: `ViewLines._updateLineWidths`: when `rendStartLineNumber === 1 &&
  /// rendEndLineNumber === viewModel.getLineCount()` the rendered rows cover
  /// the whole document, so the tracked maximum row width is discarded and
  /// recomputed from the current rows (it may shrink). Otherwise the maximum
  /// only grows until a flush.
  bool _lastLayoutAllLinesVisible = false;

  /// Hit regions of the content widgets drawn this frame, in the view's local
  /// (viewport) coordinates, with the widget's `suppressMouseDown` flag.
  ///
  /// 1:1: `MouseHandler._onMouseDown` classifies a DOM hit inside a content
  /// widget as `MouseTargetType.CONTENT_WIDGET`: the press never starts caret
  /// or selection handling, and a widget with `suppressMouseDown` additionally
  /// focuses the editor and prevents the default. The Flutter hit test cannot
  /// tell the editor's `Listener` that the target is a widget — the widget is
  /// a descendant in the same hit path — so the slots publish their laid-out
  /// rects here and the pointer-down handler consults them.
  final Map<String, ({Rect rect, bool suppressMouseDown})>
  _contentWidgetHitRegions = <String, ({Rect rect, bool suppressMouseDown})>{};

  /// The vertical layout used on the last build (tests / diagnostics).
  @override
  ViewLayout? get debugLayout => _lastLayout;

  /// Builds the vertical layout for a set of viewport inputs.
  ///
  /// This is the single place the view turns (view model, metrics, custom line
  /// heights, view zones) into pixels. With a [ViewModel] the layout resolves
  /// model-space anchors and decorations through the projection
  /// (`ViewLayout.compute`), so folding and wrapping compose with zones and
  /// per-line heights; without one it uses the identity projection
  /// (`ViewLayout.forRowCount`). With neither zones nor custom heights both
  /// paths are the O(1) fixed-height fast path.
  ViewLayout _buildLayout({
    required int rowCount,
    required double scrollTop,
    required double viewportHeight,
  }) {
    final ViewModel? viewModel = widget.viewModel;
    if (viewModel != null) {
      return ViewLayout.compute(
        metrics: widget.metrics,
        viewModel: viewModel,
        scrollTop: scrollTop,
        viewportHeight: viewportHeight,
        overscanRows: widget.overscanRows,
        lineHeights: widget.lineHeights,
        viewZoneController: widget.viewZoneController,
      );
    }
    return ViewLayout.forRowCount(
      metrics: widget.metrics,
      viewLineCount: rowCount,
      scrollTop: scrollTop,
      viewportHeight: viewportHeight,
      overscanRows: widget.overscanRows,
      lineHeights: widget.lineHeights,
      viewZoneController: widget.viewZoneController,
    );
  }

  /// The vertical layout for the current state.
  ///
  /// Every vertical query in this view — caret reveal, hit testing, content
  /// height, layer geometry, paging — goes through `ViewLayout`; this helper
  /// builds one at the live scroll/row count so pointer events and controller
  /// notifications never read a stale snapshot from the last frame.
  ViewLayout _currentLayout({double? scrollTop, double? viewportHeight}) {
    return _buildLayout(
      rowCount:
          widget.viewModel?.viewLineCount ?? widget.document.getLineCount(),
      scrollTop: scrollTop ?? _scroll.scrollTop,
      viewportHeight: viewportHeight ?? _scroll.viewportHeight,
    );
  }

  /// Rebuilds when the zone controller changes: zones alter both the content
  /// height and which builders are mounted, regardless of who submitted them.
  void _onViewZonesChanged() {
    if (mounted) setState(() {});
  }

  /// Rebuilds when the content-widget registry changes: the overlay re-reads
  /// the entries (add / replace / layout / move / remove) on the next frame.
  void _onContentWidgetsChanged() {
    if (mounted) setState(() {});
  }

  ({Rect rect, bool suppressMouseDown})? _contentWidgetHitAt(
    Offset localPosition,
  ) {
    for (final ({Rect rect, bool suppressMouseDown}) region
        in _contentWidgetHitRegions.values) {
      if (region.rect.contains(localPosition)) return region;
    }
    return null;
  }

  /// Drives caret repaints.
  ///
  /// The caret's opacity is a function of wall-clock time (`CaretAnimation.frameAt`), so
  /// something has to ask for a new frame; without this the caret paints once and then
  /// sits still. The ticker is started only when a caret is actually shown, so a viewer
  /// with `showCaret: false` costs nothing.
  late final Ticker _blinkTicker;

  /// Drives edge auto-scroll while a selection drag is outside the viewport.
  ///
  /// A pan keeps reporting `localPosition` even after the pointer leaves the widget, so
  /// holding the mouse below (or above / beside) the content should keep scrolling to
  /// extend the selection — Monaco's `autoscroll`. Without this the caret stuck at the edge
  /// and nothing scrolled.
  late final Ticker _autoScrollTicker;

  /// Drives per-frame scrolling while the middle mouse button is held down.
  ///
  /// 1:1: `MiddleScrollController`'s `AnimationFrameScheduler` loop.
  late final Ticker _middleScrollTicker;

  /// Elapsed time of the previous middle-scroll tick, for the frame factor.
  Duration _middleScrollLastElapsed = Duration.zero;

  /// Whether the middle-scroll ticker has produced its first tick.
  bool _middleScrollHasTicked = false;

  /// The latest pointer position during a selection drag, in viewport coordinates.
  Offset? _dragPosition;

  /// Whether a selection drag (pan) is in progress.
  bool _isDragging = false;

  /// Alt+drag column (box) selection anchor and state.
  Position? _columnDragStart;
  bool _isColumnDragging = false;
  int? _middlePointer;

  /// 1:1 port of the `ClickLinkGesture` state machine
  /// (`clickLinkGesture.ts:122-235`): `_onEditorMouseDown` captures
  /// `_hasTriggerKeyOnMouseDown` / `_lineNumberOnMouseDown`, `_onEditorMouseUp`
  /// executes on a mouse up on the same line. Upstream fires `onExecute` on
  /// mouse up, not on mouse down.
  late final ClickLinkGestureState _linkGesture;

  /// Button flags recorded on the pointer down for the synthetic mouse-up
  /// event (`ClickLinkMouseEvent` reads `leftButton`/`middleButton`/
  /// `rightButton`; Flutter's `PointerUpEvent.buttons` is 0).
  int? _linkPointerId;
  bool _linkPointerLeft = false;
  bool _linkPointerMiddle = false;
  bool _linkPointerRight = false;

  /// A trigger-modified left press whose link callbacks must run on mouse up
  /// (`_onEditorMouseUp`); the generated tap is deferred until the up when no
  /// link handled the click, so an executed link never moves the caret
  /// (existing port behavior) while a non-link press keeps its tap semantics.
  bool _pendingLinkClick = false;

  /// Last scroll offsets for `_resetHandler` on scroll change
  /// (`clickLinkGesture.ts:175-179`).
  double _linkGestureLastScrollTop = 0;
  double _linkGestureLastScrollLeft = 0;

  /// Middle-button drag scroll session (only when `scrollOnMiddleClick` is on).
  MiddleScrollSession? _middleScrollSession;

  /// Last reported `data-scroll-direction` value.
  String _middleScrollDirection = '';

  /// First chord of a pending multi-chord binding (e.g. `Ctrl+K`).
  EditorKeyChord? _pendingChord;

  /// The `mouseWheelZoom` accumulator this view writes into: the host's
  /// shared instance when [MonacoEditorView.zoomGesture] gives one, otherwise
  /// a private one — the gesture must be reachable from the strip and the
  /// gutter too, which are siblings of this widget.
  final EditorWheelZoomGesture _ownZoomGesture = EditorWheelZoomGesture();

  EditorWheelZoomGesture get _zoomGesture =>
      widget.zoomGesture ?? _ownZoomGesture;

  PointerDeviceKind? _activePointerKind;
  bool _isTouchScrolling = false;
  Offset? _touchLastPosition;
  bool _pendingTextDrag = false;
  bool _isDraggingText = false;
  Range? _textDragSource;
  bool _pendingTouchTap = false;

  // Drop into editor (`contrib/dropOrPasteInto`).
  //
  // The view owns the drag affordance (a `DragTarget` around the content plus
  // a drop-position indicator); provider registration, resolution and the
  // actual edit application live in `DropIntoEditorController`.
  DropIntoEditorController? _ownedDropController;
  Position? _dropIndicatorPosition;
  bool _dropSuppressed = false;

  /// Latest global pointer position seen while a pointer is moving with a
  /// button down, used to locate the drop point.
  ///
  /// Flutter's `DragTargetDetails.offset` is the drag feedback's top-left
  /// (`pointer - dragStartPoint`), not the pointer itself, so with the default
  /// `childDragAnchorStrategy` it is shifted by where the drag was grabbed.
  /// Tracking the pointer through the global pointer route gives the actual
  /// cursor position, which is what upstream's `clientX/clientY` drop point is.
  /// `DragTargetDetails.offset` remains the fallback for direct/synthetic
  /// callbacks that did not come from a pointer gesture.
  Offset? _dropPointerGlobal;
  int? _dropPointerId;

  /// Pointer position minus `DragTargetDetails.offset` for the current drag,
  /// learned on the first callback (the pointer was just tracked by the mouse
  /// tracker). Adding it to later `details.offset` values recovers the exact
  /// pointer position even though `details.offset` is anchor-shifted.
  Offset? _dropAnchorOffset;

  /// Whether [_dropPointerGlobal] was observed for the *current* event (the
  /// mouse tracker runs before the drag recogniser, unlike the global route).
  bool _dropPointerFresh = false;

  /// The drop position shown while a selection is being dragged, i.e. the port
  /// of upstream's `.dnd-target` decoration (`DragAndDropController.showAt`).
  ///
  /// Null while the pointer is over the dragged selection itself, where
  /// `_onEditorMouseDrag` calls `_removeDecoration`.
  Position? _dragAndDropTargetPosition;

  /// `mouseStyle` override for the drag in flight: `copy` while the trigger
  /// modifier is held, `default` otherwise (`dnd.ts` `_onEditorMouseDrag`),
  /// restored to the widget's style on drop/cancel.
  EditorMouseStyle? _dragMouseStyle;

  /// The registry entry that lets another editor drop a selection dragged out
  /// of this one (port extension; upstream cancels that drag).
  late final TextDropSurface _dropSurface = TextDropSurface(
    tryDrop: _tryDropTextFromOtherEditor,
  );

  @override
  void initState() {
    super.initState();
    // `ClickLinkGesture` constructor: `_opts = createOptions(...)`
    // (`clickLinkGesture.ts:146`) initializes without firing cancel.
    _linkGesture = ClickLinkGestureState(
      options: _currentClickLinkOptions(),
    );
    _linkGestureLastScrollTop = _scroll.scrollTop;
    _linkGestureLastScrollLeft = _scroll.scrollLeft;
    TextDropRegistry.register(_dropSurface);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onGlobalPointerEvent);
    _scroll.addListener(_onScrollChanged);
    // Upstream's focus change is a view event (`ViewFocusChangedEvent`,
    // `viewModelImpl.ts:246-251`) that DynamicViewOverlay parts observe — the
    // current-line highlight repaints with the active/inactive colour
    // (`currentLineHighlight.ts:116-123,237-251`) and the caret hides on blur.
    // The layer stack reads `context.focused` at build time, so a focus change
    // must schedule a build.
    _focus.addListener(_onFocusChangedForLayers);
    widget.document.addContentListener(_onDocumentContentChanged);
    widget.scrollbarHoverListenable?.addListener(
      _onScrollbarHoverListenableChanged,
    );
    widget.viewZoneController?.addListener(_onViewZonesChanged);
    final ContentWidgetRegistry? contentWidgetRegistry =
        widget.contentWidgetRegistry;
    if (contentWidgetRegistry != null && !contentWidgetRegistry.isDisposed) {
      contentWidgetRegistry.addListener(_onContentWidgetsChanged);
    }
    _blinkTicker = createTicker(_onBlinkTick);
    _autoScrollTicker = createTicker(_onAutoScrollTick);
    _middleScrollTicker = createTicker(_onMiddleScrollTick);
    _syncBlinkTicker();
    if (widget.controller != null) {
      widget.controller!.addListener(_onControllerChanged);
      _attachCursorHistoryScroll();
      _syncSelectionFromController();
    } else {
      _seedSelectionFromWidget();
    }
  }

  /// `CursorUndoRedoController` records/restores the viewport scroll offset
  /// with each cursor history entry; the view owns the scroll state.
  void _attachCursorHistoryScroll() {
    widget.controller?.attachCursorHistoryScroll(
      readTop: () => _scroll.scrollTop,
      readLeft: () => _scroll.scrollLeft,
      restore: (double scrollTop, double scrollLeft) =>
          _scroll.setScrollPosition(top: scrollTop, left: scrollLeft),
    );
  }

  /// Mirrors the controller's primary selection into the view's local
  /// anchor/caret pair. Returns whether the local state changed.
  bool _syncSelectionFromController() {
    final MonacoEditorController? controller = widget.controller;
    if (controller == null) return false;
    final Selection primary = controller.primarySelection;
    return _selection.set(
      SelectionState(
        anchor: primary.getStartPosition(),
        caret: primary.getPosition(),
      ),
    );
  }

  void _onControllerChanged(MonacoEditorChange change) {
    if (!mounted) return;
    if (change.options) _syncLinkGestureOptions();
    if (change.model || change.content) _resetLinkGesture();
    if (change.selection) {
      final Selection? primary = widget.controller?.primarySelection;
      if (primary != null && primary.startColumn != primary.endColumn) {
        // `_onDidChangeCursorSelection` (`clickLinkGesture.ts:182-186`):
        // reset when the selection is non-empty.
        _resetLinkGesture();
      }
    }
    if (_middleScrollSession != null && !_scrollOnMiddleClickEnabled) {
      // Upstream's autorun disposes the session when the option turns off.
      _endMiddleScrollSession(notify: false);
    }
    bool selectionChanged = false;
    if (change.selection || change.content) {
      selectionChanged = _syncSelectionFromController();
    }
    if (selectionChanged) {
      restartCaretBlink();
      widget.onCaretMoved?.call(_selection.caret);
      widget.onSelectionChanged?.call(_selection.selectionRange);
      if (!_isDragging) _revealCaret();
    }
    setState(() {});
  }

  /// Repaints the layer stack when the focus node changes.
  ///
  /// `context.focused` is read while building the stack (`_focus.hasFocus`);
  /// without a listener a focus change would only be picked up by the next
  /// unrelated build. Upstream emits `ViewFocusChangedEvent` on every
  /// `setHasFocus` (`viewModelImpl.ts:246-251`), and the current-line
  /// highlight's `onFocusChanged` repaints when
  /// `renderLineHighlightOnlyWhenFocus` is on (`currentLineHighlight.ts:116-123`).
  void _onFocusChangedForLayers() {
    if (mounted) setState(() {});
  }

  /// Scrolls the minimum amount needed to keep the active caret in view.
  ///
  /// Monaco calls `revealAll` after cursor commands and input. The view owns
  /// the scroll state, so the reveal happens here after a controller selection
  /// change rather than inside the controller.
  void _revealCaret() {
    final Position caret = _selection.caret;
    final Position viewPosition =
        widget.viewModel?.modelToViewPosition(caret) ?? caret;
    // Vertical reveal comes from the layout's own minimal-scroll rule. When the
    // viewport has not been laid out yet (height 0), only scrolling up to the
    // line top makes sense; `scrollOffsetToReveal` would otherwise treat the
    // whole line as off-screen below and scroll the caret to the top edge.
    final ViewLayout layout = _currentLayout();
    double? nextTop;
    if (layout.viewportHeight > 0) {
      nextTop = layout.scrollOffsetToReveal(viewPosition.lineNumber);
    } else {
      final double top = layout.lineTop(viewPosition.lineNumber);
      if (top < layout.scrollTop) nextTop = top;
    }

    // Horizontal reveal: upstream `ViewLines._computeScrollLeftToReveal` for
    // the caret's character box (`viewLines.ts:784-870`, `HORIZONTAL_EXTRA_PX`
    // `:101`, `revealHorizontalRightPadding` `:821-823`). The port estimates the
    // box x from the character grid (`(column - 1) * charWidth`); a wrapped /
    // tabbed line keeps the same grid estimate (no proportional-text shaping).
    // The selection's own range is the reveal box (multi-line selections
    // return null upstream and do not scroll horizontally).
    final double charWidth = layout.metrics.charWidth;
    final SelectionState selection = _selection.selection;
    final bool multiLine =
        selection.start.lineNumber != selection.end.lineNumber;
    // `ViewLines._visibleRangesForLineRange(line, startColumn, endColumn)`:
    // the box spans the selection's visible characters on the caret's line. A
    // collapsed caret covers the single character at the caret column.
    final int boxStartColumn = multiLine
        ? viewPosition.column
        : math.max(1, math.min(selection.start.column, selection.end.column));
    final int boxEndColumn = multiLine
        ? viewPosition.column + 1
        : math.max(selection.start.column, selection.end.column);
    final double boxStartX = (boxStartColumn - 1) * charWidth;
    final double boxEndX =
        boxEndColumn > boxStartColumn
            ? (boxEndColumn - 1) * charWidth
            : boxStartColumn * charWidth;
    final double viewportWidth = _scroll.viewportWidth;
    final double? nextLeft =
        viewportWidth > 0 && charWidth > 0
            ? computeScrollLeftToReveal(
                scrollLeft: _scroll.scrollLeft,
                viewportWidth: viewportWidth,
                boxStartX: boxStartX,
                boxEndX: boxEndX,
                multiLine: multiLine,
                revealHorizontalRightPadding:
                    widget.revealHorizontalRightPadding.toDouble(),
                // `ViewLines._computeScrollLeftToReveal` (`viewLines.ts:789`)
                // always subtracts `layoutInfo.verticalScrollbarWidth`
                // (`scrollbar.verticalScrollbarSize`), independent of whether
                // the bar is drawn; `showScrollbars: false` only hides the
                // port's own overlay bars.
                verticalScrollbarWidth: widget.verticalScrollbarSize,
              )
            : null;
    if (nextTop != null || nextLeft != null) {
      _scroll.setScrollPosition(top: nextTop, left: nextLeft);
    }
  }

  /// Reports a locally produced selection (click, drag, select-all) to the
  /// controller and the host callbacks.
  ///
  /// The controller write is what makes it the single source of truth; the
  /// synchronous controller notification updates the local selection too, so
  /// the callback path is not duplicated when the states already agree.
  void _publishSelection() {
    final MonacoEditorController? controller = widget.controller;
    if (controller != null && widget.keyboardEnabled) {
      controller.setSelections(<Selection>[
        Selection(
          _selection.selection.anchor.lineNumber,
          _selection.selection.anchor.column,
          _selection.selection.caret.lineNumber,
          _selection.selection.caret.column,
        ),
      ]);
    }
    widget.onCaretMoved?.call(_selection.caret);
    widget.onSelectionChanged?.call(_selection.selectionRange);
  }

  /// Takes the widget's incoming selection as the starting state.
  ///
  /// A collapsed `Range` becomes a bare caret; a real range becomes a forward selection.
  /// This runs once because the widget owns the selection afterwards — an editor's
  /// selection changes from input, not from its parent.
  void _seedSelectionFromWidget() {
    final Range? given = widget.selection;
    if (given == null) return;
    _selection.set(
      SelectionState(
        anchor: Position(given.startLineNumber, given.startColumn),
        caret: Position(given.endLineNumber, given.endColumn),
      ),
    );
  }

  void _onBlinkTick(Duration _) {
    // Only the caret layers repaint, which is why `EditorLayerStack` exposes
    // `caretOnly`; repainting the text rows for a blink would be wasteful.
    if (mounted) setState(() {});
  }

  /// Starts or stops the ticker to match whether a caret can be on screen.
  ///
  /// A caret needs either permission to draw unfocused, or the ability to take focus.
  /// Anything else means no caret, so no ticks.
  void _syncBlinkTicker() {
    final bool wantCaret = widget.showCaretWhenUnfocused || widget.focusable;
    if (wantCaret && !_blinkTicker.isActive) {
      _blinkTicker.start();
    } else if (!wantCaret && _blinkTicker.isActive) {
      _blinkTicker.stop();
    }
  }

  @override
  void didUpdateWidget(MonacoEditorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.focusNode, widget.focusNode)) {
      // `_focus` resolves to the new node (or a lazily created owned one);
      // move the layer-repaint listener with it.
      (oldWidget.focusNode ?? _ownedFocus)?.removeListener(
        _onFocusChangedForLayers,
      );
      _focus.addListener(_onFocusChangedForLayers);
    }
    if (!identical(oldWidget.document, widget.document)) {
      oldWidget.document.removeContentListener(_onDocumentContentChanged);
      widget.document.addContentListener(_onDocumentContentChanged);
      _measuredContentWidth = 0;
      _resetLinkGesture();
    }
    if (oldWidget.multiCursorModifier != widget.multiCursorModifier) {
      _syncLinkGestureOptions();
    }
    // 1:1: `ViewLines.onConfigurationChanged` — upstream clears `_maxLineWidth`
    // when the layout / wrapping configuration changes, so a width change from
    // e.g. a zoom-level or tab-size change can shrink the tracked maximum again.
    // (Without this the growth-only tracking would stay stuck at the old font's
    // width.)
    if (oldWidget.metrics != widget.metrics ||
        oldWidget.textStyle != widget.textStyle ||
        oldWidget.tabSize != widget.tabSize ||
        !identical(oldWidget.viewModel, widget.viewModel) ||
        !_sameWidthInlayHints(oldWidget.inlayHints, widget.inlayHints)) {
      _measuredContentWidth = 0;
    }
    if (!identical(
      oldWidget.scrollbarHoverListenable,
      widget.scrollbarHoverListenable,
    )) {
      oldWidget.scrollbarHoverListenable?.removeListener(
        _onScrollbarHoverListenableChanged,
      );
      widget.scrollbarHoverListenable?.addListener(
        _onScrollbarHoverListenableChanged,
      );
      _onScrollbarHoverListenableChanged();
    }
    if (!listEquals(oldWidget.extraKeybindings, widget.extraKeybindings)) {
      _keybindingResolver = _buildKeybindingResolver();
      _pendingChord = null;
    }
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller?.removeListener(_onControllerChanged);
      oldWidget.controller?.attachCursorHistoryScroll();
      widget.controller?.addListener(_onControllerChanged);
      _attachCursorHistoryScroll();
      _syncSelectionFromController();
      if (_middleScrollSession != null && !_scrollOnMiddleClickEnabled) {
        _endMiddleScrollSession(notify: false);
      }
    }
    if (!identical(oldWidget.controller, widget.controller) ||
        !identical(oldWidget.dropIntoEditor, widget.dropIntoEditor) ||
        oldWidget.dropIntoEditorEnabled != widget.dropIntoEditorEnabled) {
      // A drop operation belongs to the old controller/document/configuration;
      // cancel it and drop any visible indicator. This also runs during the
      // build that follows, so no extra setState is needed here.
      _existingDropController?.cancelPending();
      _dropIndicatorPosition = null;
      _dropSuppressed = false;
      if (!identical(oldWidget.dropIntoEditor, widget.dropIntoEditor) &&
          _ownedDropController != null) {
        _ownedDropController!.dispose();
        _ownedDropController = null;
      }
    }
    if (!identical(oldWidget.scrollState, widget.scrollState)) {
      (oldWidget.scrollState ?? _ownedScroll)?.removeListener(_onScrollChanged);
      _scroll.addListener(_onScrollChanged);
    }
    if (!identical(oldWidget.viewZoneController, widget.viewZoneController)) {
      oldWidget.viewZoneController?.removeListener(_onViewZonesChanged);
      widget.viewZoneController?.addListener(_onViewZonesChanged);
    }
    if (!identical(
      oldWidget.contentWidgetRegistry,
      widget.contentWidgetRegistry,
    )) {
      oldWidget.contentWidgetRegistry?.removeListener(_onContentWidgetsChanged);
      final ContentWidgetRegistry? contentWidgetRegistry =
          widget.contentWidgetRegistry;
      if (contentWidgetRegistry != null && !contentWidgetRegistry.isDisposed) {
        contentWidgetRegistry.addListener(_onContentWidgetsChanged);
      }
    }
    _syncBlinkTicker();

    // Re-seed only when the incoming selection actually *changed value*.
    //
    // `identical` was wrong here: a parent that rebuilds constructs a fresh `Range` every
    // time, so `identical` was always false and every rebuild re-seeded the selection from
    // whatever the parent last passed — which overwrote the selection the user was
    // currently dragging. A value comparison ignores a rebuild that carries the same range.
    final Range? oldRange = oldWidget.selection;
    final Range? newRange = widget.selection;
    final bool selectionValueChanged = oldRange == null
        ? newRange != null
        : newRange == null ||
              oldRange.startLineNumber != newRange.startLineNumber ||
              oldRange.startColumn != newRange.startColumn ||
              oldRange.endLineNumber != newRange.endLineNumber ||
              oldRange.endColumn != newRange.endColumn;
    if (selectionValueChanged && newRange != null) {
      _seedSelectionFromWidget();
    }
  }

  @override
  void dispose() {
    (widget.focusNode ?? _ownedFocus)?.removeListener(_onFocusChangedForLayers);
    widget.document.removeContentListener(_onDocumentContentChanged);
    widget.scrollbarHoverListenable?.removeListener(
      _onScrollbarHoverListenableChanged,
    );
    _scrollbarHideTimer?.cancel();
    _scrollbarHideTimer = null;
    widget.controller?.removeListener(_onControllerChanged);
    widget.controller?.attachCursorHistoryScroll();
    widget.viewZoneController?.removeListener(_onViewZonesChanged);
    widget.contentWidgetRegistry?.removeListener(_onContentWidgetsChanged);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      _onGlobalPointerEvent,
    );
    _blinkTicker.dispose();
    _autoScrollTicker.dispose();
    _middleScrollTicker.dispose();
    _middleScrollSession = null;
    _existingDropController?.cancelPending();
    _ownedDropController?.dispose();
    _ownedDropController = null;
    _scroll.removeListener(_onScrollChanged);
    TextDropRegistry.unregister(_dropSurface);
    _ownedScroll?.dispose();
    _ownedFocus?.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Edge auto-scroll during a selection drag
  // ---------------------------------------------------------------------------

  /// Scroll delta for one frame, or 0 while the pointer is inside the editor.
  ///
  /// 1:1-ish `TopBottomDragScrollingOperation`: auto-scroll only starts when the
  /// pointer is outside the viewport, and the speed is tiered by how many line
  /// heights past the edge it is.
  double _autoScrollDelta(double position, double extent) {
    if (extent <= 0) return 0;
    final double defaultHeight = _currentLayout().defaultLineHeight;
    final double lineHeight = defaultHeight <= 0 ? 16 : defaultHeight;
    double outsideDistance;
    double direction;
    if (position < 0) {
      outsideDistance = -position;
      direction = -1;
    } else if (position > extent) {
      outsideDistance = position - extent;
      direction = 1;
    } else {
      return 0;
    }
    final double viewportLines = extent / lineHeight;
    final double outsideLines = outsideDistance / lineHeight;
    double linesPerSecond;
    if (outsideLines <= 1.5) {
      linesPerSecond = math.max(30, viewportLines * (1 + outsideLines));
    } else if (outsideLines <= 3) {
      linesPerSecond = math.max(60, viewportLines * (2 + outsideLines));
    } else {
      linesPerSecond = math.max(200, viewportLines * (7 + outsideLines));
    }
    final double pixelsPerFrame = linesPerSecond * lineHeight * (16 / 1000);
    return direction * pixelsPerFrame;
  }

  /// Starts or stops the auto-scroll ticker based on the current drag position.
  void _updateAutoScroll() {
    final Offset? position = _dragPosition;
    if (!_isDragging || position == null) {
      _stopAutoScroll();
      return;
    }
    final bool wants =
        _autoScrollDelta(position.dx, _lastViewportWidth) != 0 ||
        _autoScrollDelta(position.dy, _lastViewportHeight) != 0;
    if (wants) {
      if (!_autoScrollTicker.isActive) _autoScrollTicker.start();
    } else {
      _stopAutoScroll();
    }
  }

  void _stopAutoScroll() {
    if (_autoScrollTicker.isActive) _autoScrollTicker.stop();
  }

  void _endDrag() {
    _isDragging = false;
    _dragPosition = null;
    _stopAutoScroll();
  }

  void _onAutoScrollTick(Duration _) {
    final Offset? position = _dragPosition;
    if (!_isDragging || position == null) {
      _stopAutoScroll();
      return;
    }
    final double dx = _autoScrollDelta(position.dx, _lastViewportWidth);
    final double dy = _autoScrollDelta(position.dy, _lastViewportHeight);
    if (dx == 0 && dy == 0) {
      _stopAutoScroll();
      return;
    }
    final double oldTop = _scroll.scrollTop;
    final double oldLeft = _scroll.scrollLeft;
    _scroll.scrollBy(dx: dx, dy: dy);
    // Re-report against the new offset so the selection keeps growing past the edge even
    // when the pointer itself is standing still.
    _reportCaretAt(position, extend: true);
    // At the document end there is nothing left to scroll; stop rather than spin frames.
    if (_scroll.scrollTop == oldTop && _scroll.scrollLeft == oldLeft) {
      _stopAutoScroll();
    }
  }

  // ---------------------------------------------------------------------------
  // Middle-button drag scrolling (contrib/middleScroll)
  // ---------------------------------------------------------------------------

  /// Whether `editor.scrollOnMiddleClick` is enabled for this view.
  ///
  /// Stored as an explicit-exception option on the controller; a controller-less
  /// viewer keeps the upstream default (`false`).
  bool get _scrollOnMiddleClickEnabled => middleScrollEnabled(
    widget.controller?.options.optionValue('scrollOnMiddleClick'),
  );

  /// Effective `editor.stopRenderingLineAfter`.
  ///
  /// Mirrors `EditorOption.stopRenderingLineAfter`: supplied by the controller
  /// when present, defaulting to 10000 for standalone viewers.
  int get _stopRenderingLineAfter {
    final Object? value = widget.controller?.options.optionValue(
      'stopRenderingLineAfter',
    );
    return value is int ? value : kDefaultStopRenderingLineAfter;
  }

  void _startMiddleScrollSession(PointerDownEvent event) {
    _middleScrollSession = MiddleScrollSession(
      pointer: event.pointer,
      initialPosition: event.localPosition,
    );
    _middlePointer = event.pointer;
    _middleScrollLastElapsed = Duration.zero;
    _middleScrollHasTicked = false;
    _middleScrollDirection = '';
    _middleScrollTicker.start();
    if (widget.focusable) _focus.requestFocus();
    if (mounted) setState(() {});
  }

  void _stopMiddleScrollTicker() {
    if (_middleScrollTicker.isActive) _middleScrollTicker.stop();
  }

  /// Ends the session, removes the scroll dot and reports an empty direction.
  ///
  /// `notify: false` is for callers that already rebuild (controller change,
  /// `didUpdateWidget`).
  void _endMiddleScrollSession({bool notify = true}) {
    if (_middleScrollSession == null) return;
    _middleScrollSession = null;
    _middlePointer = null;
    _stopMiddleScrollTicker();
    final bool directionChanged = _middleScrollDirection.isNotEmpty;
    _middleScrollDirection = '';
    if (directionChanged) widget.onMiddleScrollDirectionChanged?.call('');
    if (notify && mounted) setState(() {});
  }

  void _reportMiddleScrollDirection() {
    final MiddleScrollSession? session = _middleScrollSession;
    final String direction = session == null ? '' : session.direction;
    if (direction == _middleScrollDirection) return;
    _middleScrollDirection = direction;
    widget.onMiddleScrollDirectionChanged?.call(direction);
  }

  /// 1:1: the controller's animation-frame loop.
  ///
  /// `scrollDelta = mouseDeltaAfterThreshold * frameDurationMs / 32`. The first
  /// Flutter tick reports zero elapsed time, so it uses the nominal 16ms frame
  /// (upstream's first animation frame arrives one frame after the press).
  void _onMiddleScrollTick(Duration elapsed) {
    final MiddleScrollSession? session = _middleScrollSession;
    if (session == null || !session.pointerDown) {
      _stopMiddleScrollTicker();
      return;
    }
    if (!_scrollOnMiddleClickEnabled) {
      _endMiddleScrollSession();
      return;
    }
    final Duration frameDuration;
    if (!_middleScrollHasTicked) {
      _middleScrollHasTicked = true;
      frameDuration = elapsed > Duration.zero
          ? elapsed
          : kMiddleScrollFirstFrame;
    } else {
      final Duration sinceLast = elapsed - _middleScrollLastElapsed;
      frameDuration = sinceLast > Duration.zero
          ? sinceLast
          : kMiddleScrollFirstFrame;
    }
    _middleScrollLastElapsed = elapsed;
    final Offset scrollDelta = middleScrollFrameDelta(
      session.deltaAfterThreshold,
      frameDuration,
    );
    if (scrollDelta != Offset.zero) {
      _scroll.scrollBy(dx: scrollDelta.dx, dy: scrollDelta.dy);
      session.didScroll = true;
    }
    _reportMiddleScrollDirection();
  }

  // ---------------------------------------------------------------------------
  // Long lines helper (contrib/longLinesHelper)
  // ---------------------------------------------------------------------------

  /// `.mtkoverflow` style resolved from the palette's button entries with the
  /// CSS undefined-variable fallbacks (`viewLines.css:34-46`):
  /// `button.background` → editor background, `button.foreground` → editor
  /// foreground, `contrastBorder` → `currentColor` (button foreground),
  /// `button.hoverBackground` → base background.
  OverflowingLineStyle get _overflowingLineStyle {
    final EditorLayerColors colors = widget.colors;
    final Color background = colors.buttonBackground ?? colors.background;
    final Color foreground = colors.buttonForeground ?? colors.foreground;
    return OverflowingLineStyle(
      background: background,
      foreground: foreground,
      border: colors.buttonBorder ?? foreground,
      hoverBackground: colors.buttonHoverBackground ?? background,
    );
  }

  /// Last local pointer position over the content while a mouse hover is in
  /// flight, for recomputing the hovered `Show more` suffix on scroll/option
  /// changes.
  Offset? _overflowHoverLocalPosition;

  /// Cached view row whose `Show more` suffix is hovered.
  int? _overflowHoverRow;

  /// The view row whose `.mtkoverflow` box is under [localPosition], or null.
  ///
  /// Mirrors `EditorViewport`'s suffix placement: only the last view row of a
  /// truncated model line carries the suffix; the hover target is the whole
  /// padded box (`.mtkoverflow { padding: 4px; border-width: 1px }`), like
  /// CSS' hit box for the inline span.
  int? _overflowHoverRowAt(Offset? localPosition) {
    if (!widget.styleOverflowSuffix || localPosition == null) return null;
    final int limit = _stopRenderingLineAfter;
    if (limit < 0) return null;
    final ViewModel? viewModel = widget.viewModel;
    final int totalRows =
        viewModel?.viewLineCount ?? widget.document.getLineCount();
    if (totalRows <= 0) return null;
    final ViewLayout layout = _currentLayout();
    final double contentY = localPosition.dy + layout.scrollTop;
    final ({
      int? viewLine,
      ResolvedViewZone? zone,
      bool inPadding,
      double top,
      double height,
    })
    hit = layout.locateContentY(contentY);
    if (hit.zone != null || hit.viewLine == null) return null;
    final int row = hit.viewLine!;
    final ViewLine? viewLine = viewModel?.getLine(row);
    final String raw = viewLine?.content ?? widget.document.getLineContent(row);
    final RenderedLineTruncation? truncation = truncateLineForRendering(
      raw,
      limit,
    );
    if (truncation == null) return null;
    final int modelLine = viewLine?.modelLineNumber ?? row;
    // A wrapped model line draws the suffix on its last row only.
    final bool isLastRowOfModelLine =
        viewModel == null ||
        row >= viewModel.viewLineCount ||
        viewModel.getLine(row + 1).modelLineNumber != modelLine;
    if (!isLastRowOfModelLine) return null;
    final double contentX = localPosition.dx + _scroll.scrollLeft;
    const double boxInset =
        kOverflowingLinePadding + kOverflowingLineBorderWidth;
    double left;
    double right;
    final RenderEditorLine? rowObject = _rowRenderObjects[row];
    if (rowObject != null && rowObject.hasSize) {
      // The shaped row's column mapping includes the suffix span's CSS
      // padding/border placeholders, so it is the exact box geometry.
      final String rowText = rowObject.line.text;
      final int suffixStart = rowText.length - truncation.suffix.length;
      left = rowObject.localOffsetOfColumn(suffixStart + 1) - boxInset;
      right = rowObject.localOffsetOfColumn(rowText.length + 1);
    } else {
      final int indent = viewLine?.indent ?? 0;
      final int hintWidth = (viewLine?.startColumn ?? 1) == 1
          ? _inlayWidthThrough(modelLine, raw.length + 1)
          : 0;
      final int prefixColumns =
          indent +
          hintWidth +
          visualColumnForRawIndex(raw, truncation.limit, widget.tabSize);
      // The box spans the prefix edge to the suffix end plus its trailing
      // padding/border; the leading padding/border pushes the glyphs right.
      left = prefixColumns * widget.metrics.charWidth;
      right =
          (prefixColumns + truncation.suffix.length) *
              widget.metrics.charWidth +
          2 * boxInset;
    }
    return contentX >= left && contentX < right ? row : null;
  }

  /// Tracks whether the pointer is over a truncated line's `Show more` suffix
  /// (`viewLines.css:44-46` hover background; the port underlines it too).
  void _updateOverflowHover(Offset? localPosition) {
    _overflowHoverLocalPosition = localPosition;
    final int? next = _overflowHoverRowAt(localPosition);
    if (next != _overflowHoverRow && mounted) {
      setState(() => _overflowHoverRow = next);
    }
  }

  /// 1:1: `LongLinesHelper`'s mousedown handler.
  ///
  /// On a line truncated by `stopRenderingLineAfter`, a press whose model column
  /// is at or past the truncation point sets the option to `-1`. Only a press
  /// inside the rendered line counts as `CONTENT_TEXT` upstream: a press past
  /// the rendered width (including the `Show more` suffix) targets
  /// `CONTENT_EMPTY` and does not expand.
  ///
  /// Returns true when the option was changed.
  bool _handleLongLinesHelperClick(Offset localPosition) {
    final MonacoEditorController? controller = widget.controller;
    if (controller == null) return false;
    final int limit = _stopRenderingLineAfter;
    if (limit < 0) return false;

    final ViewLayout layout = _currentLayout();
    final double contentY = localPosition.dy + layout.scrollTop;
    final ({
      int? viewLine,
      ResolvedViewZone? zone,
      bool inPadding,
      double top,
      double height,
    })
    hit = layout.locateContentY(contentY);
    // CONTENT_EMPTY for padding/zone; no row under the pointer.
    if (hit.zone != null || hit.viewLine == null) return false;
    final int row = hit.viewLine!;
    final Position? target = _modelPositionAt(localPosition);
    if (target == null ||
        !shouldExpandLineAfterClick(
          stopRenderingLineAfter: limit,
          column: target.column,
        )) {
      return false;
    }

    // `MouseTargetType.CONTENT_TEXT` only: a press to the right of the rendered
    // line (after the `Show more` suffix) is CONTENT_EMPTY upstream.
    final double contentX = localPosition.dx + _scroll.scrollLeft;
    if (contentX < 0) return false;
    double lineWidth;
    final RenderEditorLine? rowObject = _rowRenderObjects[row];
    if (rowObject != null && rowObject.hasSize) {
      lineWidth = rowObject.size.width;
    } else {
      // The row is normally materialised because the press is inside it; for a
      // row outside the window fall back to the monospace column estimate.
      final ViewLine? viewLine = widget.viewModel?.getLine(row);
      final String rowText =
          viewLine?.content ?? widget.document.getLineContent(row);
      final int indent = viewLine?.indent ?? 0;
      final int modelLine = viewLine?.modelLineNumber ?? row;
      final int hintWidth = (viewLine?.startColumn ?? 1) == 1
          ? _inlayWidthThrough(modelLine, rowText.length + 1)
          : 0;
      final RenderedLineTruncation? truncation = truncateLineForRendering(
        rowText,
        limit,
      );
      final int displayColumns =
          indent +
          hintWidth +
          (truncation == null
              ? visualColumnForRawIndex(rowText, rowText.length, widget.tabSize)
              : visualColumnForRawIndex(
                      rowText,
                      truncation.limit,
                      widget.tabSize,
                    ) +
                    truncation.suffix.length);
      lineWidth = displayColumns * widget.metrics.charWidth;
    }
    if (contentX >= lineWidth) return false;

    controller.options = controller.options.copyWith(
      extraOptions: <String, Object?>{
        ...controller.options.extraOptions,
        'stopRenderingLineAfter': -1,
      },
    );
    if (mounted) setState(() {});
    return true;
  }

  void _onScrollChanged() {
    if (!mounted) return;
    if (_scroll.scrollTop != _linkGestureLastScrollTop ||
        _scroll.scrollLeft != _linkGestureLastScrollLeft) {
      _linkGestureLastScrollTop = _scroll.scrollTop;
      _linkGestureLastScrollLeft = _scroll.scrollLeft;
      // `onDidScrollChange` -> `_resetHandler` when scrollTop/Left changed
      // (`clickLinkGesture.ts:175-179`).
      _resetLinkGesture();
    }
    // 1:1: `ScrollableElement._onDidScroll` — every scroll (wheel, keyboard,
    // programmatic, clamping) reveals the scrollbars when `_revealOnScroll` is
    // on (upstream default).
    _revealScrollbars();
    setState(() {});
  }

  /// The widest row seen so far, in content coordinates.
  ///
  /// 1:1: upstream `ViewLines._ensureMaxLineWidth` — the viewport measures what
  /// it materialises, and the tracked maximum only grows while scrolling. Lines
  /// scrolled out of view are not measured, so overwriting the maximum on every
  /// report would shrink the horizontal extent (and clamp `scrollLeft`) as soon
  /// as the long row scrolls away. Upstream resets it in three places: on
  /// `ViewFlushedEvent` (`_onDocumentContentChanged` below, for a whole-model
  /// flush), on configuration changes that alter the layout/font/wrapping
  /// (`didUpdateWidget`), and on every render whose rendered range covers all
  /// lines (build recomputes the tracked maximum from the current rows, and
  /// `_onContentWidthMeasured` accepts a smaller report in that state).
  /// Ordinary content edits in a long document do not reset it.
  double _measuredContentWidth = 0;

  /// Width-relevant content comparison for inlay hints. [EditorInlayHint] has
  /// no `==` and hosts build the list anew on every rebuild, so a plain
  /// `listEquals` would reset the tracked width on every rebuild.
  bool _sameWidthInlayHints(List<EditorInlayHint> a, List<EditorInlayHint> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      final EditorInlayHint x = a[i];
      final EditorInlayHint y = b[i];
      if (x.line != y.line ||
          x.column != y.column ||
          x.label != y.label ||
          x.paddingLeft != y.paddingLeft ||
          x.paddingRight != y.paddingRight) {
        return false;
      }
    }
    return true;
  }

  void _onContentWidthMeasured(double width) {
    // 1:1: `ViewLines._updateLineWidths` resets the tracked maximum when the
    // rendered rows cover the whole document, so an all-lines-visible report
    // may shrink it. Otherwise only growth is kept: the widest row may be
    // scrolled out of view, and overwriting the maximum with the visible rows
    // would shrink the horizontal extent (and clamp `scrollLeft`).
    final bool mayShrink = _lastLayoutAllLinesVisible;
    if (width <= _measuredContentWidth + 0.5 &&
        !(mayShrink && width < _measuredContentWidth - 0.5)) {
      return;
    }
    _measuredContentWidth = width;
    if (mounted) setState(() {});
    widget.onContentWidthChanged?.call(width);
  }

  /// 1:1: `ViewLines.onFlushed` (`viewLines.ts:255-258`): upstream clears
  /// `_maxLineWidth` on a `ViewFlushedEvent`, emitted for a whole-model flush
  /// (`RawContentChangedType.Flush`, e.g. `TextModel.setValue`) and for
  /// configuration changes that rewrap. Ordinary content edits (`LineChanged`,
  /// `LinesInserted`, `LinesDeleted`) do **not** clear it: the maximum stays
  /// until the next flush or an all-lines-visible render (tracked in
  /// [_lastLayoutAllLinesVisible]).
  void _onDocumentContentChanged(DocumentContentChangedEvent event) {
    if (event.isFlush) {
      _measuredContentWidth = 0;
    }
    // `onDidChangeModelContent` -> `_resetHandler`
    // (`clickLinkGesture.ts:174`).
    _resetLinkGesture();
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------------------
  // Drop into editor (`contrib/dropOrPasteInto`)
  // ---------------------------------------------------------------------------

  /// The drop controller this view uses: host-supplied, or a lazily created
  /// default one with the upstream default providers (plain text, absolute
  /// URI path, relative path when a workspace root was configured).
  DropIntoEditorController get _dropController =>
      widget.dropIntoEditor ??
      (_ownedDropController ??= DropIntoEditorController());

  /// Existing controller only; Escape must not construct a default controller
  /// just to discover there is nothing to cancel.
  DropIntoEditorController? get _existingDropController =>
      widget.dropIntoEditor ?? _ownedDropController;

  bool get _canAcceptDrop =>
      widget.dropIntoEditorEnabled &&
      widget.controller != null &&
      !widget.controller!.readOnly;

  /// The model position under a drag's global pointer position, or null when
  /// the pointer is outside the editor.
  ///
  /// The global-to-local conversion uses the view's layout box (the
  /// `LayoutBuilder`), which shares its origin with the content stack; model
  /// mapping then goes through the same `_modelPositionAt` as clicks, so
  /// scrolling, folding/wrapping and view zones are all honoured.
  Position? _dropPositionForGlobal(Offset globalPosition) {
    final RenderObject? renderObject = context.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.hasSize ||
        !renderObject.attached) {
      return null;
    }
    final Offset local = renderObject.globalToLocal(globalPosition);
    if (local.dx < 0 ||
        local.dy < 0 ||
        local.dx > renderObject.size.width ||
        local.dy > renderObject.size.height) {
      return null;
    }
    return _modelPositionAt(local);
  }

  /// Whether [localPosition] is inside this view's painted box.
  ///
  /// A pan keeps delivering positions after the pointer leaves the widget, and
  /// `_modelPositionAt` clamps such positions onto the last row, so outside
  /// points have to be recognised explicitly (upstream `mouseHandler` treats
  /// them as `OUTSIDE_EDITOR`: the drag turns into auto-scrolling, not a drop).
  bool _localInView(Offset localPosition) {
    final RenderObject? renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return true;
    return localPosition.dx >= 0 &&
        localPosition.dy >= 0 &&
        localPosition.dx <= renderObject.size.width &&
        localPosition.dy <= renderObject.size.height;
  }

  void _setDropIndicator(Position? position) {
    if (_dropIndicatorPosition == position) return;
    if (!mounted) return;
    setState(() => _dropIndicatorPosition = position);
  }

  void _clearDropIndicator() {
    if (_dropIndicatorPosition == null) return;
    _dropIndicatorPosition = null;
    if (mounted) setState(() {});
  }

  /// Shows or removes the drag-and-drop target (upstream `.dnd-target`).
  ///
  /// 1:1-ish `DragAndDropController.showAt`/`_removeDecoration`: upstream adds a
  /// zero-length decoration at the target position; the port paints an overlay
  /// in view coordinates instead (same reason as [_buildDropIndicator]), so
  /// only the indicator state changes here.
  void _setDragAndDropTarget(Position? position) {
    if (_dragAndDropTargetPosition == position) return;
    if (!mounted) return;
    setState(() => _dragAndDropTargetPosition = position);
  }

  /// 1:1: `DragAndDropController._onEditorMouseDrag`'s decoration update.
  ///
  /// The decoration follows the pointer except while the pointer is inside the
  /// dragged selection, where upstream removes it (dropping there is a no-op
  /// unless the trigger modifier duplicates the text beside the selection).
  void _updateDragAndDropTarget(Offset localPosition) {
    if (!_localInView(localPosition)) {
      _setDragAndDropTarget(null);
      return;
    }
    final Position? target = _modelPositionAt(localPosition);
    final Range? source = _textDragSource;
    if (target == null ||
        (source != null && _positionInRange(source, target))) {
      _setDragAndDropTarget(null);
      return;
    }
    _setDragAndDropTarget(target);
  }

  /// Tracks pressed-pointer movement globally so the drop point is the real
  /// pointer position rather than the drag feedback's top-left (see
  /// [_dropPointerGlobal]).
  ///
  /// The global route runs *after* the drag recogniser for the same event (the
  /// binding is last in the hit-test path), so this is the fallback for drags
  /// where no mouse-tracker callback fires (touch): the position is one move
  /// behind, which is still the right drop point by the time the pointer is
  /// released. Clearing on pointer-up is deferred to a microtask so the drop
  /// callback (which ran earlier in the same dispatch) still sees that final
  /// position. A synthetic `DragTarget` callback invoked without a pointer
  /// gesture falls back to `DragTargetDetails.offset`.
  void _onGlobalPointerEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      _dropPointerGlobal = event.position;
      _dropPointerId = event.pointer;
      return;
    }
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      final int pointer = event.pointer;
      scheduleMicrotask(() {
        if (_dropPointerId == pointer) {
          _dropPointerGlobal = null;
          _dropPointerId = null;
          _dropAnchorOffset = null;
          _dropPointerFresh = false;
        }
      });
    }
  }

  /// The pointer's global position for a drop callback, falling back to the
  /// details' offset when no pointer gesture is in flight.
  Offset _dropGlobalPosition(DragTargetDetails<Object> details) {
    final Offset? tracked = _dropPointerGlobal;
    if (tracked != null && _dropPointerFresh) {
      // Both values describe the same pointer event: learn the drag anchor.
      _dropPointerFresh = false;
      _dropAnchorOffset = tracked - details.offset;
      return tracked;
    }
    final Offset? anchor = _dropAnchorOffset;
    if (anchor != null) return details.offset + anchor;
    return tracked ?? details.offset;
  }

  /// Whether an ancestor widget is a `DragTarget<String>` that already owns
  /// plain-string drags.
  ///
  /// `SemiCodeEditor` wraps this view in its own `DragTarget<String>` and
  /// inserts dropped text at the caret through `editor.action.dropText`. A
  /// nested `DragTarget` is the inner-most target Flutter asks first, so this
  /// view would steal that drag and move the insertion point to the pointer.
  /// Plain-string drops therefore defer to that host target; richer payloads
  /// (`EditorDataTransfer`, `Uri`, MIME maps) are rejected by a
  /// `DragTarget<String>` by type and still reach this view.
  bool _ancestorDragTargetHandlesStrings() {
    bool found = false;
    context.visitAncestorElements((Element element) {
      if (element.widget is DragTarget<String>) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  bool _shouldDeferToHostDropTarget(Object? data) =>
      data is String && _ancestorDragTargetHandlesStrings();

  /// Whether the drag is acceptable: enabled, controller-backed, writable, and
  /// carrying data the transfer understands. A read-only editor never shows an
  /// indicator and never runs providers (upstream disables drop into read-only).
  bool _onDropWillAccept(DragTargetDetails<Object> details) {
    if (_dropSuppressed) return false;
    if (!_canAcceptDrop) {
      // A drop over a read-only editor is an edit attempt: upstream
      // `copyPasteController` disables the drop provider, and a text drag
      // that still reaches `executeEdits` raises `onDidAttemptReadOnlyEdit`.
      // Report it so the read-only message overlay appears.
      final MonacoEditorController? controller = widget.controller;
      if (controller != null &&
          controller.readOnly &&
          widget.dropIntoEditorEnabled) {
        final EditorDataTransfer? transfer = EditorDataTransfer.tryFrom(
          details.data,
        );
        if (transfer != null && transfer.isNotEmpty) {
          controller.reportReadOnlyEditAttempt();
        }
      }
      return false;
    }
    if (_shouldDeferToHostDropTarget(details.data)) return false;
    final EditorDataTransfer? transfer = EditorDataTransfer.tryFrom(
      details.data,
    );
    if (transfer == null || transfer.isEmpty) return false;
    final Position? position = _dropPositionForGlobal(
      _dropGlobalPosition(details),
    );
    // Accept the drag even when the first tracked position is still outside
    // the content: with a touch drag the global pointer route is one event
    // behind (there is no mouse-tracker callback), so the indicator appears on
    // the next move and the drop uses the last tracked position. Rejecting here
    // would leave the target in Flutter's rejected set and the drop would never
    // fire. `_onDropAccept` still refuses to edit when the final position maps
    // outside the content.
    if (position == null) {
      _clearDropIndicator();
    } else {
      _setDropIndicator(position);
    }
    return true;
  }

  /// Tracks the pointer while it moves inside the editor so the indicator
  /// follows the drop target (upstream `onDragOver` -> `showDropIndicatorAt`).
  void _onDropMove(DragTargetDetails<Object> details) {
    if (_dropSuppressed || !_canAcceptDrop) return;
    if (_shouldDeferToHostDropTarget(details.data)) return;
    final EditorDataTransfer? transfer = EditorDataTransfer.tryFrom(
      details.data,
    );
    if (transfer == null || transfer.isEmpty) return;
    _setDropIndicator(_dropPositionForGlobal(_dropGlobalPosition(details)));
  }

  /// Drag left the editor (upstream `onDragLeave` -> `removeDropIndicator`).
  void _onDropLeave(Object? data) {
    _dropSuppressed = false;
    _dropAnchorOffset = null;
    _dropPointerFresh = false;
    _clearDropIndicator();
  }

  /// The pointer was released over the editor.
  ///
  /// The indicator is removed first (upstream `onDrop` does the same), then
  /// the controller resolves providers asynchronously and applies the chosen
  /// edit. An Escape pressed during the drag suppressed the drop, so releasing
  /// the pointer inserts nothing.
  void _onDropAccept(DragTargetDetails<Object> details) {
    final bool suppressed = _dropSuppressed;
    _dropSuppressed = false;
    final Position? position = _dropPositionForGlobal(
      _dropGlobalPosition(details),
    );
    _dropAnchorOffset = null;
    _dropPointerFresh = false;
    final EditorDataTransfer? transfer = EditorDataTransfer.tryFrom(
      details.data,
    );
    _clearDropIndicator();
    if (suppressed ||
        position == null ||
        transfer == null ||
        transfer.isEmpty) {
      return;
    }
    if (!_canAcceptDrop) return;
    unawaited(_performDropIntoEditor(transfer, position));
  }

  Future<void> _performDropIntoEditor(
    EditorDataTransfer transfer,
    Position position,
  ) async {
    final MonacoEditorController? controller = widget.controller;
    if (controller == null || controller.readOnly) return;
    // Upstream `onDropIntoEditor` focuses the editor before applying.
    if (widget.focusable) _focus.requestFocus();
    try {
      await _dropController.dropAt(
        controller: controller,
        position: position,
        dataTransfer: transfer,
      );
    } catch (_) {
      // Providers are isolated by the controller; swallow only unexpected
      // failures so a custom controller cannot tear down the view.
    }
  }

  /// Escape: cancel a resolving drop and/or remove the drop indicator.
  ///
  /// 1:1-ish `editor.hideDropWidget` (Escape while the drop widget is visible):
  /// the visible indicator goes away and a pending resolution is cancelled. In
  /// addition, Escape during the drag itself suppresses the drop, so releasing
  /// the pointer over the editor cannot still insert text (a browser drag is
  /// cancelled by Escape before `drop` ever fires).
  bool _dismissDropIntoEditor() {
    final bool hadIndicator = _dropIndicatorPosition != null;
    final bool busy = _existingDropController?.isBusy ?? false;
    if (!hadIndicator && !busy) return false;
    _existingDropController?.cancelPending();
    _dropIndicatorPosition = null;
    if (hadIndicator) _dropSuppressed = true;
    if (mounted) setState(() {});
    return true;
  }

  /// Accepts in-app drags (`Draggable`/`LongPressDraggable`) over the editor.
  ///
  /// `DragTarget<Object>` accepts every payload type so a host can drag a
  /// plain `String`, a `Uri`, a MIME map, or an `EditorDataTransfer`.
  Widget _wrapWithDropTarget(Widget child) {
    if (!widget.dropIntoEditorEnabled) return child;
    return DragTarget<Object>(
      onWillAcceptWithDetails: _onDropWillAccept,
      onMove: _onDropMove,
      onLeave: _onDropLeave,
      onAcceptWithDetails: _onDropAccept,
      hitTestBehavior: HitTestBehavior.translucent,
      builder: (
        BuildContext context,
        List<Object?> candidateData,
        List<Object?> rejectedData,
      ) => child,
    );
  }

  /// The 2px caret-like bar drawn at the current drop target position.
  ///
  /// Upstream paints a `dnd-target` decoration at the model position; the
  /// Flutter view cannot add a model decoration from here, so the same spot is
  /// painted as an overlay in view coordinates (mapped through the
  /// `ViewModel` when present, using the same `ViewLayout`/row metrics as the
  /// real caret).
  Widget _buildDropIndicator(ViewLayout layout) {
    final Position modelPosition = _dropIndicatorPosition!;
    final Position viewPosition =
        widget.viewModel?.modelToViewPosition(modelPosition) ?? modelPosition;
    final int line = viewPosition.lineNumber.clamp(
      1,
      math.max(1, layout.viewLineCount),
    );
    final double top = layout.lineTop(line) - _scroll.scrollTop;
    final double height = layout.lineHeightFor(line);
    final double viewportWidth = _lastViewportWidth > 0
        ? _lastViewportWidth
        : widget.metrics.charWidth;
    final double rawLeft =
        _columnOffsetFor(line, viewPosition.column) - _scroll.scrollLeft;
    final double left = rawLeft.clamp(0.0, math.max(0.0, viewportWidth - 2));
    final Color color = widget.colors.cursor ?? widget.colors.foreground;
    return Positioned(
      left: math.max(0.0, left - 1),
      top: top,
      width: 2,
      height: height,
      child: IgnorePointer(
        child: ColoredBox(
          key: const ValueKey<String>('drop-target-indicator'),
          color: color,
        ),
      ),
    );
  }

  /// `.dnd-target`: the 2px dotted vertical border painted at the position a
  /// dragged selection would drop at.
  ///
  /// Same view-coordinate mapping as [_buildDropIndicator]; the style comes
  /// from [DragAndDropTargetPainter] because upstream's decoration is the CSS
  /// class `dnd-target` (`dnd.css`), not a caret.
  Widget _buildDragAndDropTarget(ViewLayout layout) {
    final Position modelPosition = _dragAndDropTargetPosition!;
    final Position viewPosition =
        widget.viewModel?.modelToViewPosition(modelPosition) ?? modelPosition;
    final int line = viewPosition.lineNumber.clamp(
      1,
      math.max(1, layout.viewLineCount),
    );
    final double top = layout.lineTop(line) - _scroll.scrollTop;
    final double height = layout.lineHeightFor(line);
    final double viewportWidth = _lastViewportWidth > 0
        ? _lastViewportWidth
        : widget.metrics.charWidth;
    final double rawLeft =
        _columnOffsetFor(line, viewPosition.column) - _scroll.scrollLeft;
    final double left = rawLeft.clamp(0.0, math.max(0.0, viewportWidth - 2));
    return Positioned(
      left: math.max(0.0, left - 1),
      top: top,
      width: 2,
      height: height,
      child: IgnorePointer(
        child: CustomPaint(
          key: const ValueKey<String>('dnd-target-indicator'),
          painter: DragAndDropTargetPainter(
            color: widget.dragAndDropTargetColor,
          ),
        ),
      ),
    );
  }

  /// Maps a key event to a caret move.
  ///
  /// The mapping is a table rather than a switch on the key so that "which modifier goes
  /// with which key" is one readable block. Only the caret is moved here: no text is
  /// changed, which is why this works on a read-only viewer.
  ///
  /// 1:1: `cursorMoveCommands.ts`'s default keybindings, minus the ones that need a
  /// selection anchor (`Shift` variants do extend a selection in VS Code; here they move,
  /// because this view does not own an anchor yet).
  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    // 1:1: `MiddleScrollController`'s `editor.onKeyDown` clears the running
    // session; the key itself still reaches the normal keybinding path.
    if (_middleScrollSession != null) _endMiddleScrollSession();
    final KeyEventResult intercepted =
        widget.onPreviewKeyEvent?.call(event) ?? KeyEventResult.ignored;
    if (intercepted != KeyEventResult.ignored) return intercepted;
    // 1:1-ish `editor.hideDropWidget`: Escape clears the drop indicator and
    // cancels a resolving drop. Checked before `keyboardEnabled` because the
    // indicator is owned by the view and must be dismissible even when model
    // keyboard commands are turned off.
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        _dismissDropIntoEditor()) {
      return KeyEventResult.handled;
    }
    if (!widget.keyboardEnabled) return KeyEventResult.ignored;
    final MonacoEditorController? controller = widget.controller;
    if (controller != null) {
      final EditorKeyChord? chord = chordForKeyboardEvent(event);
      if (chord != null) {
        final ContextKeyService context = _keyContext(controller);
        final EditorKeyChord? pending = _pendingChord;
        if (pending != null) {
          _pendingChord = null;
          final String? chained = _keybindingResolver.resolveSequence(
            <EditorKeyChord>[pending, chord],
            context,
          );
          if (chained != null && _runResolvedCommand(chained, controller)) {
            return KeyEventResult.handled;
          }
        }
        if (_keybindingResolver.startsSequence(chord, context)) {
          _pendingChord = chord;
          return KeyEventResult.handled;
        }
        final String? command = _keybindingResolver.resolve(chord, context);
        if (command != null && _runResolvedCommand(command, controller)) {
          return KeyEventResult.handled;
        }
      }
      // Tab / Shift+Tab routing (`MonacoTabKeyBridge`): when the keymap did
      // not handle Tab — tab focus mode is on, the model is read-only, or a
      // host override declined it — move Flutter focus instead of trapping
      // Tab in the editor. Ctrl/Alt/Meta chords are never treated as Tab.
      if (event.logicalKey == LogicalKeyboardKey.tab) {
        final Set<LogicalKeyboardKey> pressed =
            HardwareKeyboard.instance.logicalKeysPressed;
        final bool shift =
            pressed.contains(LogicalKeyboardKey.shiftLeft) ||
            pressed.contains(LogicalKeyboardKey.shiftRight);
        // Shift+Tab is the outdent/focus-previous case; other modifiers make
        // the chord a host binding (Ctrl+Tab, Alt+Tab) that must pass through.
        final bool plainTab =
            !pressed.contains(LogicalKeyboardKey.controlLeft) &&
            !pressed.contains(LogicalKeyboardKey.controlRight) &&
            !pressed.contains(LogicalKeyboardKey.metaLeft) &&
            !pressed.contains(LogicalKeyboardKey.metaRight) &&
            !pressed.contains(LogicalKeyboardKey.altLeft) &&
            !pressed.contains(LogicalKeyboardKey.altRight);
        if (plainTab) {
          final MonacoTabKeyBridge bridge = MonacoTabKeyBridge(
            controller: controller,
            resolver: _keybindingResolver,
            os: currentMonacoOperatingSystem(),
            onMoveFocus: _moveFocus,
          );
          if (bridge.handleTabKey(
            shift: shift,
            editorHasFocus: _focus.hasFocus,
          )) {
            return KeyEventResult.handled;
          }
        }
      }
    }
    final ValueChanged<Position>? callback = widget.onCaretMoved;
    if (callback == null) return KeyEventResult.ignored;

    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final bool control =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    // `meta` matters on macOS, where Ctrl+Left is word-left on Windows but Cmd+Left is
    // line-start. Both are accepted so the editor behaves the same on either platform.
    final bool meta =
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);

    // 1:1: Cmd/Ctrl+A → `selectAll` (the default keybinding in
    // `coreCommands.ts`). A fourth click reaches the same handler.
    if ((control || meta) && event.logicalKey == LogicalKeyboardKey.keyA) {
      _selectAll();
      return KeyEventResult.handled;
    }

    final CursorMove? move = _moveForKey(
      event.logicalKey,
      shift: shift,
      control: control,
      meta: meta,
    );
    if (move == null) return KeyEventResult.ignored;

    // The caret, not the range's start: a backwards selection's caret is the range's
    // *end*, and reading `startLineNumber` would make Shift+Left jump to the other side.
    final Position current = _selection.caret;

    final int viewportLines = _currentLayout(
      viewportHeight: _lastViewportHeight,
    ).lineCountForViewportHeight(_lastViewportHeight);

    final Position next = moveCursor(
      widget.document,
      current,
      move: move,
      memory: _columnMemory,
      viewportLines: viewportLines,
    );

    if (next == current) {
      // Still consume the key: an arrow at the document edge must not fall through to an
      // ancestor that might scroll the page.
      return KeyEventResult.handled;
    }
    // Shift keeps the anchor, which is what turns a move into a selection.
    _selection.moveTo(next, extend: shift);
    restartCaretBlink();
    _publishSelection();
    return KeyEventResult.handled;
  }

  ContextKeyService _keyContext(MonacoEditorController controller) {
    final ContextKeyService context = ContextKeyService(<String, Object?>{
      'editorTextFocus': _focus.hasFocus,
      'textInputFocus': _focus.hasFocus,
      'editorFocus': _focus.hasFocus,
    });
    // Controller-owned keys (read-only/writable, selections, tab focus mode,
    // language and feature context keys) come from the single source of truth.
    // Focus keys stay owned by the view because the controller cannot see
    // Flutter focus.
    controller.applyContextKeys(context);
    return context;
  }

  /// Moves Flutter focus for Tab/Shift+Tab when the editor does not consume
  /// the key. Uses the enclosing [FocusTraversalGroup] policy; hosts can
  /// override this through [MonacoEditorView.onMoveFocus].
  bool _moveFocus({required bool forward}) {
    final MonacoTabFocusMover? override = widget.onMoveFocus;
    if (override != null) return override(forward: forward);
    final FocusTraversalPolicy? policy = FocusTraversalGroup.maybeOfNode(
      _focus,
    );
    if (policy == null) return false;
    return forward ? policy.next(_focus) : policy.previous(_focus);
  }

  bool _runResolvedCommand(String command, MonacoEditorController controller) {
    if (_handleScrollCommand(command)) return true;
    final int viewportLines = _currentLayout(
      viewportHeight: _lastViewportHeight,
    ).lineCountForViewportHeight(_lastViewportHeight);
    final bool ran = controller.executeCommand(command, <String, Object>{
      'viewportLines': viewportLines,
    });
    if (ran) _announceCommand(command);
    return ran;
  }

  /// ARIA announcement for commands whose upstream action calls `alert()`
  /// (`toggleTabFocusMode`) or otherwise needs a live-region message.
  void _announceCommand(String commandId) {
    if (commandId != 'editor.action.toggleTabFocusMode') return;
    final String message = MonacoTabFocus.announcementFor(
      MonacoTabFocus.instance.tabFocusMode,
    );
    if (message.isEmpty) return;
    final FlutterView? view = View.maybeOf(context);
    if (view == null) return;
    final TextDirection direction =
        Directionality.maybeOf(context) ?? TextDirection.ltr;
    unawaited(SemanticsService.sendAnnouncement(view, message, direction));
  }

  bool _handleScrollCommand(String command) {
    final ViewLayout layout = _currentLayout();
    final double lineHeight = layout.defaultLineHeight;
    final double page = (layout.viewportHeight - lineHeight).clamp(
      lineHeight,
      double.infinity,
    );
    switch (command) {
      case 'scrollLineUp':
        _scroll.scrollBy(dy: -lineHeight);
        return true;
      case 'scrollLineDown':
        _scroll.scrollBy(dy: lineHeight);
        return true;
      case 'scrollPageUp':
        _scroll.scrollBy(dy: -page);
        return true;
      case 'scrollPageDown':
        _scroll.scrollBy(dy: page);
        return true;
    }
    return false;
  }

  /// The move a key combination expresses, or null.
  static CursorMove? _moveForKey(
    LogicalKeyboardKey key, {
    required bool shift,
    required bool control,
    required bool meta,
  }) {
    final bool wordModifier = control || meta;

    if (key == LogicalKeyboardKey.arrowLeft) {
      if (wordModifier) {
        return shift ? CursorMove.wordLeftSelect : CursorMove.wordLeft;
      }
      return CursorMove.left;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (wordModifier) {
        return shift ? CursorMove.wordRightSelect : CursorMove.wordRight;
      }
      return CursorMove.right;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      return meta ? CursorMove.documentStart : CursorMove.up;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      return meta ? CursorMove.documentEnd : CursorMove.down;
    }
    if (key == LogicalKeyboardKey.home) {
      // 1:1: Ctrl/Cmd+Home is the document start; plain Home is the line's first
      // non-whitespace column, and pressing it again goes to column 1.
      return wordModifier
          ? CursorMove.documentStart
          : CursorMove.lineStartNonWhitespace;
    }
    if (key == LogicalKeyboardKey.end) {
      return wordModifier ? CursorMove.documentEnd : CursorMove.lineEnd;
    }
    if (key == LogicalKeyboardKey.pageUp) return CursorMove.pageUp;
    if (key == LogicalKeyboardKey.pageDown) return CursorMove.pageDown;
    return null;
  }

  // ---------------------------------------------------------------------------
  // Click counting
  //
  // Flutter's `onDoubleTap`/`onTripleTap` cannot be used here. `onDoubleTap` is only called
  // after the double-tap timeout resolves, and it *and* `onTapDown` both fire for two
  // clicks; a triple click fires two double-tap candidates. Counting inside `onTapDown` is
  // what Monaco does (its `clickCount` in `mouseHandler`) and it gives the right result on
  // the first press rather than a frame later.
  // ---------------------------------------------------------------------------

  /// Where the pointer went down, for a drag to anchor on.
  ///
  /// `onPanStart` fires only after the pointer has moved past the touch slop, so without
  /// this a drag's anchor is a few pixels — one character cell — away from where the user
  /// pressed.
  Offset? _pressPosition;

  /// How many taps make a sequence, and what the last one targeted.
  int _clickCount = 0;
  DateTime _lastClickTime = DateTime.fromMillisecondsSinceEpoch(0);

  /// The *character* the last click landed on, not its pixel position.
  ///
  /// Comparing pixels was wrong. A 13px character cell meant a 6px slop covered almost the
  /// whole cell, so two clicks on adjacent characters chained into a double click and the
  /// second one selected a word instead of placing the caret. The target that matters is the
  /// cell, so that is what is compared.
  Position? _lastClickTarget;

  /// 1:1: the platform double-click interval.
  static const Duration _multiClickInterval = Duration(milliseconds: 400);

  bool _altPressed() {
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    return pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
  }

  bool _multiCursorPressed() {
    if (widget.multiCursorModifier == MonacoMultiCursorModifier.altKey) {
      return _altPressed();
    }
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool mac = defaultTargetPlatform == TargetPlatform.macOS;
    if (mac) {
      return pressed.contains(LogicalKeyboardKey.metaLeft) ||
          pressed.contains(LogicalKeyboardKey.metaRight);
    }
    return pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
  }

  String get _wordSeparators =>
      widget.controller?.options.wordSeparators ?? usualWordSeparators;

  bool _shiftPressed() {
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    return pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
  }

  /// 1:1: `dnd.ts` `hasTriggerModifier` — Alt copies on macOS, Ctrl elsewhere.
  bool _dragAndDropTriggerPressed() {
    if (defaultTargetPlatform == TargetPlatform.macOS) return _altPressed();
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    return pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
  }

  /// 1:1: `dnd.ts` `_onEditorMouseDrag`'s `mouseStyle` update: `'copy'` while
  /// the trigger modifier is held, `'default'` (the plain arrow) otherwise.
  EditorMouseStyle _dragMouseStyleForModifiers() =>
      _dragAndDropTriggerPressed()
      ? EditorMouseStyle.copy
      : EditorMouseStyle.pointer;

  bool _positionInRange(Range range, Position position) {
    final int offset = widget.document.getOffsetAt(
      position.lineNumber,
      position.column,
    );
    final int start = widget.document.getOffsetAt(
      range.startLineNumber,
      range.startColumn,
    );
    final int end = widget.document.getOffsetAt(
      range.endLineNumber,
      range.endColumn,
    );
    return offset >= start && offset <= end;
  }

  /// 1:1: `mouseHandler.ts` `MouseHandler.start`'s drag-and-drop gate.
  ///
  /// Upstream arms a text drag (instead of a selection drag) only when the
  /// press is a single click on a non-empty primary selection that contains
  /// the pressed position, with all of the following true:
  ///
  ///  * `editor.readOnly` is off — a read-only editor may not move text;
  ///  * `editor.dragAndDrop` is on (`contrib/dnd/browser/dnd.ts`);
  ///  * `editor.columnSelection` is off (box selection owns the drag);
  ///  * Alt is not held ("we don't support multiple mouse");
  ///  * `e.detail < 2`, i.e. the press does not continue a multi-click
  ///    sequence — only a single click on a selection can start a drag.
  ///
  /// The `detail` test is emulated against the view's click state, which is
  /// recorded on pointer-up by `_handleTapDown`: a press that would become the
  /// second (or later) click of the same character within
  /// [_multiClickInterval] keeps selecting (word/line) instead of dragging.
  bool _canStartTextDrag(
    MonacoEditorController controller,
    Position target,
  ) {
    final MonacoEditorOptions options = controller.options;
    if (controller.readOnly ||
        !options.dragAndDrop ||
        options.columnSelection ||
        _altPressed()) {
      return false;
    }
    final bool sameTarget =
        _lastClickTarget != null && target == _lastClickTarget;
    final bool inTime =
        DateTime.now().difference(_lastClickTime) <= _multiClickInterval;
    if (sameTarget && inTime && _clickCount >= 1) return false;
    final Selection primary = controller.primarySelection;
    final bool nonEmpty =
        primary.startLineNumber != primary.endLineNumber ||
        primary.startColumn != primary.endColumn;
    if (!nonEmpty) return false;
    return _positionInRange(primary.getRange(), target);
  }

  /// `ClickLinkGesture.createOptions` for the current editor options
  /// (`clickLinkGesture.ts:146,101-113`): trigger key/modifier and side
  /// modifier from `multiCursorModifier`, plus `mouseMiddleClickAction`.
  ClickLinkOptions _currentClickLinkOptions() => clickLinkOptionsFor(
    multiCursorModifier: widget.multiCursorModifier,
    isMacintosh: defaultTargetPlatform == TargetPlatform.macOS,
    mouseMiddleClickAction:
        widget.controller?.options.mouseMiddleClickAction.key ?? 'default',
  );

  /// `onDidChangeConfiguration` listener of `ClickLinkGesture`
  /// (`clickLinkGesture.ts:152-164`): when the constructed options differ,
  /// reset the gesture state and cancel pending link execution.
  void _syncLinkGestureOptions() {
    if (_linkGesture.setOptions(_currentClickLinkOptions())) {
      _pendingLinkClick = false;
    }
  }

  /// `_resetHandler` (`clickLinkGesture.ts:231-235`).
  void _resetLinkGesture() {
    _linkGesture.reset();
    _pendingLinkClick = false;
  }

  /// 1:1 `_onEditorMouseUp` (`clickLinkGesture.ts:203-209`) wired to the
  /// port's pointer-up handling and the link callbacks.
  ///
  /// Upstream `onExecute` fires on mouse up; the port previously invoked
  /// `onLinkActivated` / `onInlayHintClick` on pointer down. The callbacks
  /// keep their existing parameter shapes; the returned event decides whether
  /// a callback runs at all:
  ///  * inlay hints: every execution (`onExecute` handler does not re-check
  ///    `hasTriggerModifier`, `inlayHintsController.ts:354-366`);
  ///  * document links: only when the mouse-up event is trigger-modified or
  ///    is a middle click with `mouseMiddleClickAction == 'openLink'`
  ///    (`links.ts:210-219` -> `isEnabled` `:292-301`).
  ///
  /// Returns true when a link callback handled the click.
  bool _handleLinkGestureMouseUp(PointerUpEvent event) {
    if (_linkPointerId != event.pointer) return false;
    final bool left = _linkPointerLeft;
    final bool middle = _linkPointerMiddle;
    final bool right = _linkPointerRight;
    _linkPointerId = null;
    _linkPointerLeft = false;
    _linkPointerMiddle = false;
    _linkPointerRight = false;
    final ClickLinkOptions options = _linkGesture.options;
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final Position? upPosition = _modelPositionAt(event.localPosition);
    final ClickLinkMouseEvent upEvent = ClickLinkMouseEvent.fromMouse(
      options: options,
      leftButton: left,
      middleButton: middle,
      rightButton: right,
      triggerModifierPressed: options.triggerModifierPressed(pressed),
      sideBySideModifierPressed: options.sideBySideModifierPressed(pressed),
      lineNumber: upPosition?.lineNumber ?? 0,
    );
    final ClickLinkMouseEvent? executed = _linkGesture.onMouseUp(upEvent);
    if (executed == null) return false;
    // Upstream `LinkDetector.isEnabled` / `_getInlayHintLabelPart` require
    // `MouseTargetType.CONTENT_TEXT` (`links.ts:292-301`,
    // `inlayHintsController.ts:410-420`); a content widget target is not text.
    if (_contentWidgetHitAt(event.localPosition) != null) return false;
    bool handled = false;
    if (widget.onInlayHintClick != null) {
      final ({int lineNumber, int outputOffset})? part = _inlayHintLocationAt(
        event.localPosition,
      );
      if (part != null &&
          widget.onInlayHintClick!(part.lineNumber, part.outputOffset)) {
        handled = true;
      }
    }
    if (!handled &&
        widget.onLinkActivated != null &&
        (executed.hasTriggerModifier ||
            (executed.isMiddleClick &&
                executed.mouseMiddleClickAction == 'openLink'))) {
      final Position? target = _modelPositionAt(event.localPosition);
      if (target != null &&
          widget.onLinkActivated!(target, isLeftClick: executed.isLeftClick)) {
        handled = true;
      }
    }
    return handled;
  }

  /// Last local pointer position while a mouse hover is over the content.
  ///
  /// Used to recompute the inlay-hint CSS cursor when the host updates the
  /// layer (trigger modifier pressed, active part changed) without the pointer
  /// moving: the next build re-evaluates the hovered run's `cursor`.
  Offset? _inlayHoverLocalPosition;

  /// The inlay-hint CSS cursor currently in effect for the hovered run
  /// (`'pointer'` on a trigger-active link, `'default'` for text edits).
  MouseCursor? _inlayHoverCursor;

  /// The mouse cursor a hovered inlay-hint run asks for through its resolved
  /// `CssProperties.cursor` (`inlayHintsController.ts`: `cursor: 'pointer'`
  /// when an active link has the trigger modifier, `cursor: 'default'` for a
  /// hint with `textEdits`). Null lets the editor's own mouse style apply.
  MouseCursor? _inlayCursorForLocation(
    ({int lineNumber, int outputOffset})? hit,
  ) {
    if (hit == null || widget.injectedTextCssProperties == null) return null;
    final List<LineInjectedText> runs = _injectedRunsForLine(hit.lineNumber);
    if (runs.isEmpty) return null;
    final InjectedTextProjection projection = InjectedTextProjection(runs);
    final InjectedTextAtOffset? at = projection.getInjectedTextAtOffset(
      hit.outputOffset,
    );
    if (at == null) return null;
    final LineInjectedText run = projection.injectedTexts[at.injectedTextIndex];
    final InlayHintCssProperties? css = widget.injectedTextCssProperties!.call(
      run,
    );
    return switch (css?.cursor) {
      'pointer' => SystemMouseCursors.click,
      'default' => SystemMouseCursors.basic,
      _ => null,
    };
  }

  /// Recomputes the hover CSS cursor from the hovered location; only calls
  /// `setState` when the cursor actually changes.
  void _updateInlayHover(
    Offset? localPosition,
    ({int lineNumber, int outputOffset})? hit,
  ) {
    _inlayHoverLocalPosition = localPosition;
    final MouseCursor? next = _inlayCursorForLocation(hit);
    if (next != _inlayHoverCursor) {
      setState(() => _inlayHoverCursor = next);
    }
  }

  /// Re-resolves the effective hover cursor on every build so a host that
  /// re-decorates the layer (e.g. the trigger modifier being pressed while the
  /// pointer rests on a label) updates `cursor: pointer` without a mouse move.
  MouseCursor? get _effectiveInlayHoverCursor {
    if (widget.injectedTextCssProperties == null) return null;
    final Offset? local = _inlayHoverLocalPosition;
    if (local == null) return null;
    return _inlayCursorForLocation(_inlayHintLocationAt(local));
  }

  /// 1:1: `_installDblClickGesture` — a double click on a label part is
  /// consumed even when the hint has no `textEdits` (`preventDefault` runs as
  /// soon as the part is found).
  bool _consumeInlayHintDoubleClick(Offset localPosition) {
    final bool Function(int lineNumber, int outputOffset)? handler =
        widget.onInlayHintDoubleClick;
    if (handler == null) return false;
    final ({int lineNumber, int outputOffset})? part = _inlayHintLocationAt(
      localPosition,
    );
    if (part == null) return false;
    return handler(part.lineNumber, part.outputOffset);
  }

  /// Visible column under [localPosition], matching upstream
  /// `MouseTargetFactory._getMouseColumn` (`mouseTarget.ts:466-472,859-872`):
  /// inside a line, the position's visible column; past the line end, the
  /// character cell under the mouse (typical half-width character width).
  ///
  /// The 0-based value returned here folds in upstream's two unit shifts:
  /// `_getMouseColumn` reports a *1-based* column (`mouseTarget.ts:866-872`)
  /// and `CoreNavigationCommands.ColumnSelect` converts it with `- 1`
  /// (`coreCommands.ts:470-471`). The port's `metrics.charWidth` measures
  /// the same `'n'` sample upstream uses for `typicalHalfwidthCharacterWidth`
  /// (`lib_text_metrics.dart:16-17` vs `fontMeasurements.ts:183`), and this
  /// view's `localPosition` is already content-relative (its box starts at
  /// upstream's `layoutInfo.contentLeft`, so upstream's `- contentLeft`
  /// correction has nothing to remove).
  int _mouseVisibleColumnAt(Offset localPosition, Position position) {
    final String lineText = widget.document.getLineContent(position.lineNumber);
    if (position.column <
        widget.document.getLineMaxColumn(position.lineNumber)) {
      // `mouseTarget.ts:467-470`: a position before the line's max column
      // reports that position's visible column (upstream adds `+ 1` for its
      // 1-based mouseColumn; the consumer's `- 1` cancels it).
      return visibleColumnFromColumn(
        lineText,
        position.column,
        widget.tabSize,
      );
    }
    // `mouseTarget.ts:413,866-872`: past the line end the raw per-cell
    // mouseColumn for the content offset, minus the consumer's `- 1`.
    final double contentX = localPosition.dx + _scroll.scrollLeft;
    final double charWidth = widget.metrics.charWidth;
    // Port-only guard: upstream's measurement pass clamps
    // `typicalHalfwidthCharacterWidth` to a usable minimum
    // (`fontMeasurements.ts:145-157`), so its divisor is never 0; a view
    // that has not measured yet has no geometry to map.
    if (charWidth <= 0) return 0;
    return mouseTargetMouseColumn(contentX, charWidth) - 1;
  }

  /// 1:1: mouse column selection (`coreCommands.ts` `ColumnSelect` /
  /// `viewController.ts:331-341`): the anchor is fixed at the press position
  /// and the active end follows the mouse's *visible* column. Upstream
  /// `ColumnSelection.columnSelect` (`cursorColumnSelection.ts:12-77`) then
  /// converts both visible columns per line and applies the LTR/RTL skip
  /// rules, with the line-end fallback.
  void _updateColumnSelection(Position current, Offset localPosition) {
    final MonacoEditorController? controller = widget.controller;
    final Position? start = _columnDragStart;
    if (controller == null || start == null) return;
    final int fromVisibleColumn = visibleColumnFromColumn(
      widget.document.getLineContent(start.lineNumber),
      start.column,
      widget.tabSize,
    );
    final int toVisibleColumn = _mouseVisibleColumnAt(localPosition, current);
    final ColumnSelectResult result = columnSelect(
      model: DocumentColumnSelectModel(widget.document),
      fromLineNumber: start.lineNumber,
      fromVisibleColumn: fromVisibleColumn,
      toLineNumber: current.lineNumber,
      toVisibleColumn: toVisibleColumn,
      tabSize: widget.tabSize,
    );
    final List<Selection> selections = columnSelectSelectionsByLine(result);
    if (selections.isNotEmpty) {
      controller.setSelections(selections);
      // Upstream's mouse column-select ends in
      // `CoreNavigationCommands.ColumnSelect.runCoreEditorCommand`
      // (`viewController.ts:331-341` → `coreCommands.ts:411-435`):
      // `setCursorStates` runs first (it clears the stored data,
      // `cursor.ts:134`) and then `setCursorColumnSelectData({ isReal: true,
      // from/to line/visual-column })` records the rectangle (`:426-433`).
      // `clipboardUtils.ts:49` reads it back as `isBlock` at copy time, so a
      // drag-rectangle copy pastes as a block — without this write only the
      // keyboard `cursorColumnSelect*` commands (which store the same shape
      // in `_columnSelect`) produced a rectangular copy.
      controller.setColumnSelectData(
        ColumnSelectData(
          isReal: true,
          fromViewLineNumber: result.fromLineNumber,
          fromViewVisualColumn: result.fromVisualColumn,
          toViewLineNumber: result.toLineNumber,
          toViewVisualColumn: result.toVisualColumn,
        ),
      );
    }
  }

  /// Handles a press, promoting it to a word or line selection on repeat clicks.
  void _handleTapDown(Offset localPosition) {
    final DateTime now = DateTime.now();
    final Position? target = _modelPositionAt(localPosition);
    final bool altPressed = _multiCursorPressed();
    final bool sameTarget = target != null && target == _lastClickTarget;
    final bool inTime = now.difference(_lastClickTime) <= _multiClickInterval;

    // 1:1: `MouseDownState.trySetCount` — a sequence continues only when it
    // retargets the same character in time. Four or more clicks mean "select all"
    // (`ViewController.onMouseDown` dispatches `mouseDownCount >= 4` to
    // `_selectAll`), so the counter must keep growing instead of wrapping.
    _clickCount = sameTarget && inTime ? _clickCount + 1 : 1;
    _lastClickTarget = target;
    _lastClickTime = now;

    // Alt/Option+click is Monaco's multi-cursor modifier:
    // single click toggles a cursor, double/triple click update the last cursor.
    if (altPressed && widget.controller != null && target != null) {
      final MonacoEditorController controller = widget.controller!;
      if (controller.readOnly) return;
      if (_clickCount >= 4) {
        _selectAll();
        return;
      }
      if (_clickCount == 3) {
        _replaceLastCursorWithRange(
          controller,
          lineRangeAt(widget.document, target),
        );
        return;
      }
      if (_clickCount == 2) {
        final PositionRange? range = wordRangeAt(
          widget.document,
          target,
          wordSeparators: _wordSeparators,
        );
        if (range != null) {
          _replaceLastCursorWithRange(controller, range);
        }
        return;
      }
      final List<Selection> selections = controller.selections;
      if (selections.length > 1) {
        final int targetOffset = widget.document.getOffsetAt(
          target.lineNumber,
          target.column,
        );
        for (final Selection selection in selections) {
          final ({int start, int end}) offsets = _offsetsOf(selection);
          if (targetOffset >= offsets.start && targetOffset <= offsets.end) {
            controller.setSelections(
              selections
                  .where((Selection s) => !identical(s, selection))
                  .toList(),
            );
            return;
          }
        }
      }
      controller.setSelections(<Selection>[
        ...selections,
        Selection.collapsed(target),
      ]);
      return;
    }

    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);

    switch (_clickCount) {
      case >= 4:
        _selectAll();
      case 3:
        if (target != null) _selectLineAt(target);
      case 2:
        // 1:1: `_installDblClickGesture` runs before the word selection, so a
        // double click that lands on a label part never selects the word.
        if (_consumeInlayHintDoubleClick(localPosition)) return;
        if (target != null) _selectWordAt(target);
      default:
        // A plain click collapses the selection; Shift+click keeps the anchor and
        // extends to the click point, which is Monaco's `inSelectionMode`.
        _reportCaretAt(localPosition, extend: shift);
    }
  }

  ({int start, int end}) _offsetsOf(Selection selection) {
    final int start = widget.document.getOffsetAt(
      selection.startLineNumber,
      selection.startColumn,
    );
    final int end = widget.document.getOffsetAt(
      selection.endLineNumber,
      selection.endColumn,
    );
    return (start: start, end: end);
  }

  void _replaceLastCursorWithRange(
    MonacoEditorController controller,
    PositionRange range,
  ) {
    final Selection selection = Selection(
      range.start.lineNumber,
      range.start.column,
      range.end.lineNumber,
      range.end.column,
    );
    final List<Selection> current = controller.selections;
    final List<Selection> next = List<Selection>.of(current);
    if (next.isEmpty) {
      next.add(selection);
    } else {
      next[next.length - 1] = selection;
    }
    controller.setSelections(next);
  }

  /// Applies a selection dragged out of *another* editor at [globalPosition].
  ///
  /// 1:1-ish `DragAndDropCommand.getEditOperations` with `copy`: the target
  /// only inserts the dragged text and selects it (`computeCursorState`). A
  /// move's deletion of the source is the source editor's own undo step
  /// (`_dropDraggedText`). Upstream has no cross-editor drag — its
  /// `contrib/dnd` is per editor and a drop outside is discarded — so that
  /// split is a documented port deviation.
  bool _tryDropTextFromOtherEditor(
    TextDragPayload payload,
    Offset globalPosition,
  ) {
    final MonacoEditorController? controller = widget.controller;
    if (controller == null || controller.readOnly) return false;
    if (identical(controller, payload.controller)) return false;
    final RenderObject? renderObject = context.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.hasSize ||
        !renderObject.attached) {
      return false;
    }
    final Offset local = renderObject.globalToLocal(globalPosition);
    if (local.dx < 0 ||
        local.dy < 0 ||
        local.dx > renderObject.size.width ||
        local.dy > renderObject.size.height) {
      return false;
    }
    final Position? target = _modelPositionAt(local);
    if (target == null) return false;
    final String value = widget.document.getValue();
    final int insert = widget.document
        .getOffsetAt(target.lineNumber, target.column)
        .clamp(0, value.length);
    final String next =
        value.substring(0, insert) + payload.text + value.substring(insert);
    controller.applyTextInput(
      next,
      selectionAnchorOffset: insert,
      selectionExtentOffset: insert + payload.text.length,
      closeUndoGroup: true,
      // Drop insertion is programmatic, not keyboard `_type`.
      captureOvertyping: false,
    );
    return true;
  }

  void _dropDraggedText(Offset localPosition, {Offset? globalPosition}) {
    final MonacoEditorController? controller = widget.controller;
    final Range? source = _textDragSource;
    _isDraggingText = false;
    _pendingTextDrag = false;
    _textDragSource = null;
    _pressPosition = null;
    // The drop ends the drag affordance: `_onEditorMouseDrop` clears the
    // decoration and restores `mouseStyle: 'text'`.
    _dragAndDropTargetPosition = null;
    _dragMouseStyle = null;
    if (mounted) setState(() {});
    if (controller == null || source == null) return;
    final String value = widget.document.getValue();
    final int start = widget.document.getOffsetAt(
      source.startLineNumber,
      source.startColumn,
    );
    final int end = widget.document.getOffsetAt(
      source.endLineNumber,
      source.endColumn,
    );
    if (end <= start) return;
    final String selected = value.substring(start, end);
    final bool copy = _dragAndDropTriggerPressed();
    // Port extension: a pointer-up outside this editor offers the selection to
    // another registered editor. Upstream `contrib/dnd` is per-editor and
    // cancels the drag there; with two editors the port splits the edit by
    // editor instead (target inserts, then a move deletes here), so each
    // editor records its own undo step.
    if (!_localInView(localPosition)) {
      if (globalPosition == null) return;
      final bool dropped = TextDropRegistry.dropAt(
        globalPosition,
        TextDragPayload(controller: controller, range: source, text: selected),
      );
      if (!dropped) return;
      if (copy) return;
      final String without = value.substring(0, start) + value.substring(end);
      final int caret = start.clamp(0, without.length);
      controller.applyTextInput(
        without,
        selectionAnchorOffset: caret,
        selectionExtentOffset: caret,
        closeUndoGroup: true,
        captureOvertyping: false,
      );
      return;
    }
    final Position? target = _modelPositionAt(localPosition);
    if (target == null) return;
    final int targetOffset = widget.document.getOffsetAt(
      target.lineNumber,
      target.column,
    );
    // 1:1: `dnd.ts` `_onEditorMouseDrop` only executes `DragAndDropCommand`
    // when the target is outside the dragged selection, or — with the trigger
    // modifier — directly beside it ("we allow users to paste content beside
    // the selection"). A plain drop inside the selection is a no-op.
    final bool inside = targetOffset >= start && targetOffset <= end;
    final bool besideSelection = targetOffset == start || targetOffset == end;
    if (inside && !(copy && besideSelection)) return;
    final String without = value.substring(0, start) + value.substring(end);
    int insert;
    String next;
    if (copy) {
      // `DragAndDropCommand.getEditOperations` with `copy`: insert at the
      // target and keep the source selection in place.
      insert = targetOffset.clamp(0, value.length);
      next = value.substring(0, insert) + selected + value.substring(insert);
    } else {
      // Move: delete the selection, then insert at the target. Positions after
      // the deletion shift left by the selection length.
      insert = (targetOffset <= start
              ? targetOffset
              : targetOffset - selected.length)
          .clamp(0, without.length);
      next = without.substring(0, insert) + selected + without.substring(insert);
    }
    // `computeCursorState` (`targetSelection`): the new selection spans the
    // inserted text, so a drop leaves the moved/copied block selected.
    controller.applyTextInput(
      next,
      selectionAnchorOffset: insert,
      selectionExtentOffset: insert + selected.length,
      closeUndoGroup: true,
      captureOvertyping: false,
    );
  }

  /// Selects the whole document.
  ///
  /// 1:1: `ViewController._selectAll` — reached by a fourth click or Cmd/Ctrl+A.
  void _selectAll() {
    if (!_selection.selectAll(widget.document)) return;
    restartCaretBlink();
    _publishSelection();
  }

  /// Double-click: select the word at [position].
  void _selectWordAt(Position position) {
    final PositionRange? range = wordRangeAt(
      widget.document,
      position,
      wordSeparators: _wordSeparators,
    );
    if (range == null) return;
    _applyRange(range);
  }

  /// Triple-click: select the whole line, including its line break.
  void _selectLineAt(Position position) {
    _applyRange(lineRangeAt(widget.document, position));
  }

  /// Puts the selection on [range] with the caret at its end, and reports it.
  ///
  /// The caret goes to the *end* so that typing would replace the selection, matching
  /// Monaco. A reversed selection is not produced by a double click, so the anchor is the
  /// start.
  ///
  /// No `setState` here, deliberately: the view repaints because the host rebuilds in
  /// response to [MonacoEditorView.onCaretMoved], exactly as it does for a single click.
  /// Repainting locally as well would make a double click cost two frames and would hide a
  /// host that forgot to listen.
  void _applyRange(PositionRange range) {
    _selection.set(SelectionState(anchor: range.start, caret: range.end));
    _publishSelection();
  }

  /// The model position under a local offset, or null when the pointer is off-content.
  ///
  /// Shared by the click handlers; `_reportCaretAt` does the same conversion but also
  /// mutates the selection, which the word/line paths do not want.
  Position? _modelPositionAt(Offset localPosition) {
    final ViewModel? viewModel = widget.viewModel;
    final int totalRows =
        viewModel?.viewLineCount ?? widget.document.getLineCount();
    if (totalRows <= 0) return null;

    // Content-y hit testing goes through ViewLayout, the same authority that
    // positions the rows. Padding and view zones are therefore handled in one
    // place; lines beyond the document still clamp to the last row, matching
    // the pre-ViewLayout behaviour for the scroll-beyond area.
    final ViewLayout layout = _currentLayout();
    final double contentY = localPosition.dy + layout.scrollTop;
    final int? hitRow = _rowForContentY(layout, contentY, totalRows);
    // A `capture` zone consumed the hit: the caller must not move the caret.
    if (hitRow == null) return null;
    final int row = hitRow;
    final String rowText =
        viewModel?.getLine(row).content ?? widget.document.getLineContent(row);

    final double contentX = localPosition.dx + _scroll.scrollLeft;
    // The rendered row includes indentation, tab expansion, and injected hints;
    // remove those display-only prefixes when mapping the shaped offset back.
    final ViewLine? viewLine = viewModel?.getLine(row);
    final int indent = viewLine?.indent ?? 0;
    final int modelLine = viewLine?.modelLineNumber ?? row;
    final int hintWidth = (viewLine?.startColumn ?? 1) == 1
        ? _inlayWidthThrough(modelLine, rowText.length + 1)
        : 0;
    final int displayLength =
        indent +
        hintWidth +
        visualColumnForRawIndex(rowText, rowText.length, widget.tabSize);
    final int displayColumn = _displayOffsetAt(row, contentX, displayLength);
    int column =
        rawIndexForVisualColumn(
          rowText,
          (displayColumn - indent).clamp(0, displayLength),
          widget.tabSize,
        ) +
        1;
    if (hintWidth != 0) {
      column = _inlayModelColumnForDisplay(
        modelLine: modelLine,
        raw: rowText,
        indent: indent,
        displayColumn: displayColumn,
      );
    }

    if (viewModel == null) return Position(row, column);
    return viewModel.viewToModelPosition(Position(row, column));
  }

  /// The view row a content-space y should activate, or null when the hit is
  /// captured by a view zone.
  ///
  /// `ViewLayout.locateContentY` distinguishes a y inside a zone from one inside
  /// a line; this method turns the zone's [ViewZoneHitPolicy] into the row the
  /// caret should land on (or null for [ViewZoneHitPolicy.capture]).
  ///
  /// * `capture`: null — the zone owns the click (CodeLens, diff spacers).
  /// * `nearestLine`: the line the zone is anchored after, or line 1 for a zone
  ///   before the first line. This matches the legacy `lineNumberAtContentY`.
  /// * `passthrough`: the next view line after the zone (the line below it),
  ///   clamped to the document for a trailing zone.
  int? _rowForContentY(ViewLayout layout, double contentY, int totalRows) {
    final ResolvedViewZone? zone = layout.locateContentY(contentY).zone;
    if (zone == null) {
      return layout.lineNumberAtContentY(contentY).clamp(1, totalRows);
    }
    switch (zone.hitPolicy) {
      case ViewZoneHitPolicy.capture:
        return null;
      case ViewZoneHitPolicy.nearestLine:
        return layout.lineNumberAtContentY(contentY).clamp(1, totalRows);
      case ViewZoneHitPolicy.passthrough:
        final int next = zone.afterViewLine + 1;
        if (next < 1) return 1;
        if (next > totalRows) return totalRows;
        return next;
    }
  }

  /// Whether [target] sits in the empty content at or after the end of a
  /// collapsed fold's head line.
  ///
  /// 1:1: `FoldingController.onEditorMouseDown` / `onEditorMouseUp`
  /// (`contrib/folding/browser/folding.ts`): a left press on `CONTENT_TEXT`
  /// whose column is the line's max column, or on `CONTENT_EMPTY` inside a
  /// line, records that line; the release toggles it only when the folding
  /// region starts there and is collapsed. Modifier variants (alt/shift/middle)
  /// only change *which* regions toggle and stay out of the port's scope.
  bool _isUnfoldAfterEndOfLineClick(Position target) {
    final ViewModel? viewModel = widget.viewModel;
    if (viewModel == null) return false;
    for (final FoldingRegion region in viewModel.collapsedRegions) {
      if (region.startLine != target.lineNumber) continue;
      return target.column >=
          widget.document.getLineMaxColumn(target.lineNumber);
    }
    return false;
  }

  /// Converts a local tap position to a model position and reports it.
  ///
  /// The row container positions rows from the scroll offset, so the hit test has to
  /// undo both scroll axes to land in content coordinates.
  ///
  /// With [extend] the selection's anchor is kept, which is what makes a drag paint a
  /// growing rectangle. Without it the selection collapses onto the point, which is a
  /// click.
  void _reportCaretAt(Offset localPosition, {bool extend = false}) {
    if (widget.controller == null &&
        widget.onCaretMoved == null &&
        widget.onSelectionChanged == null) {
      return;
    }

    final Position? modelPosition = _modelPositionAt(localPosition);
    if (modelPosition == null) return;

    final bool moved = _selection.moveTo(modelPosition, extend: extend);
    // A caret that just arrived should be solid, not mid-fade — CSS restarts the animation
    // when the class is re-applied, which is what a caret move is.
    if (moved) restartCaretBlink();
    _publishSelection();
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final bool alt =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    // The zoom half (upstream `mouseHandler.ts:149-188`): claims the event
    // for `mouseWheelZoom` before any scroll gate, and otherwise drops the
    // partial gesture. The gesture state is shared with the minimap strip and
    // the gutter, which are siblings of this widget (see
    // [EditorWheelZoomGesture]).
    if (_zoomGesture.handleWheelSignal(event, zoomStep: widget.onZoomChange)) {
      return;
    }
    if (!widget.handleMouseWheel) return;
    if (event is PointerScrollEvent &&
        !widget.alwaysConsumeMouseWheel &&
        !_wheelWouldScroll(event, shift: shift, alt: alt)) {
      // Upstream `consumeMouseWheel = didScroll`: when the wheel changes
      // nothing, do not preventDefault/stopPropagation, so an enclosing
      // scrollable can take the event. Not registering with the resolver
      // leaves it to the outer listener.
      return;
    }
    registerWheelScroll(
      event,
      _scroll,
      shiftPressed: shift,
      altPressed: alt,
      sensitivity: widget.mouseWheelScrollSensitivity,
      fastSensitivity: widget.fastScrollSensitivity,
      predominantAxis: widget.scrollPredominantAxis,
      stepX: widget.scrollBy.dx,
      stepY: widget.scrollBy.dy,
    );
  }

  /// Would the wheel event change the scroll offset? Mirrors
  /// `applyWheelScroll`'s delta transformation without mutating the state
  /// (upstream computes `didScroll` by comparing the future scroll position).
  bool _wheelWouldScroll(
    PointerScrollEvent event, {
    required bool shift,
    required bool alt,
  }) {
    return wheelWouldScroll(
      _scroll,
      event,
      shiftPressed: shift,
      altPressed: alt,
      sensitivity: widget.mouseWheelScrollSensitivity,
      fastSensitivity: widget.fastScrollSensitivity,
      predominantAxis: widget.scrollPredominantAxis,
    );
  }

  /// The ranges the layers paint.
  ///
  /// `widget.selections` is an explicit override for a host that paints its own ranges (a
  /// multi-cursor host, say); otherwise this is the live selection, expressed as one range
  /// that is collapsed when nothing is selected.
  ///
  /// A collapsed range is what makes the caret layer draw (`isEmptyRange` is its test) and
  /// the selection layer skip (`!isEmptyRange` is its test), so both read the same value and
  /// cannot disagree.
  List<Range> get _selections {
    final MonacoEditorController? controller = widget.controller;
    if (controller != null) {
      final List<Range> fromController = <Range>[
        for (final Selection selection in controller.selections)
          selection.getRange(),
      ];
      if (fromController.isNotEmpty) return fromController;
    }
    final List<Range>? given = widget.selections;
    if (given != null && given.isNotEmpty) return given;
    return <Range>[_primarySelection];
  }

  /// Active-end positions matching [_selections]. Controls and the legacy
  /// selection controller both know which end is active; a normalized Range
  /// does not, so the caret layer needs these separately.
  List<Position> get _caretPositions {
    final ViewModel? viewModel = widget.viewModel;
    Position toView(Position position) =>
        viewModel?.modelToViewPosition(position) ?? position;
    final MonacoEditorController? controller = widget.controller;
    if (controller != null) {
      final List<Position> fromController = <Position>[
        for (final Selection selection in controller.selections)
          toView(selection.getPosition()),
      ];
      if (fromController.isNotEmpty) return fromController;
    }
    final List<Range>? given = widget.selections;
    if (given != null && given.isNotEmpty) {
      return <Position>[
        for (final Range range in given)
          toView(Position(range.endLineNumber, range.endColumn)),
      ];
    }
    return <Position>[toView(_selection.caret)];
  }

  Range get _primarySelection {
    final MonacoEditorController? controller = widget.controller;
    if (controller != null) return controller.primarySelection.getRange();
    final List<Range>? given = widget.selections;
    if (given != null && given.isNotEmpty) return given.first;
    return _selection.selectionRange ??
        Range(
          _selection.caret.lineNumber,
          _selection.caret.column,
          _selection.caret.lineNumber,
          _selection.caret.column,
        );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final double width = c.maxWidth.isFinite ? c.maxWidth : 0;
        final double height = c.maxHeight.isFinite ? c.maxHeight : 0;
        // Upstream's scrollable element reaches the editor's right edge
        // (`editorScrollbar.ts:104-117`) while `layoutInfo.contentWidth`
        // (`editorOptions.ts:3071`) stops at the strip's left edge; the box
        // the host gives this view is the former, so the logical widths the
        // scroll math and the content widgets consume are the latter.
        final double layoutContentWidth = width - widget.minimapRightInset;
        // 1:1: `ViewLines.onConfigurationChanged` (`viewLines.ts:217-219`)
        // clears `_maxLineWidth` when `layoutInfo` changed. The port's
        // layout-affecting props are compared in `didUpdateWidget`; the
        // viewport box size only arrives here through the `LayoutBuilder`.
        final bool viewportSizeChanged =
            (width != _lastViewportWidth || height != _lastViewportHeight) &&
            (_lastViewportWidth > 0 || _lastViewportHeight > 0);
        _lastViewportHeight = height;
        _lastViewportWidth = width;
        if (viewportSizeChanged) {
          _measuredContentWidth = 0;
        }
        // Model-injected hints widen the row past its column count exactly like
        // the overlay hints did, so the geometry must come from the shaped row.
        if (widget.inlayHints.isNotEmpty ||
            widget.document.getInjectedTextDecorations().isNotEmpty) {
          _needsExactColumns = true;
        }

        // In view space the row count differs from the model line count (folds remove
        // rows, wrapping adds them), and the scroll extent must follow the rows or the
        // content would scroll past its end or stop short.
        final int rowCount =
            widget.viewModel?.viewLineCount ?? widget.document.getLineCount();
        // One vertical authority for the frame: content height, row window, row
        // offsets, hit testing and reveal all come from this `ViewLayout`. If the
        // scroll clamp below moves `scrollTop`, the layout is rebuilt once with the
        // clamped offset so every consumer sees the same band.
        ViewLayout layout = _buildLayout(
          rowCount: rowCount,
          scrollTop: _scroll.scrollTop,
          viewportHeight: height,
        );
        final double contentHeight = layout.contentHeight;
        // Prefer the actual shaped width of materialised rows. This enables the
        // exact column path and keeps the horizontal scroll extent in step with
        // proportional fonts; rows that are not built yet still contribute the
        // viewport's widest-row estimate.
        double shapedContentWidth = 0;
        for (final MapEntry<int, RenderEditorLine> entry
            in _rowRenderObjects.entries) {
          final RenderEditorLine row = entry.value;
          final int length = row.line.text.length;
          if (length == 0) continue;
          final double shaped = row.localOffsetOfColumn(length + 1);
          if (shaped > shapedContentWidth) shapedContentWidth = shaped;
          if ((shaped - length * widget.metrics.charWidth).abs() > 0.5) {
            _needsExactColumns = true;
          }
          final ViewModel? viewModel = widget.viewModel;
          if (viewModel != null &&
              entry.key >= 1 &&
              entry.key <= viewModel.viewLineCount) {
            final ViewLine viewLine = viewModel.getLine(entry.key);
            if (viewLine.indent > 0 || viewLine.content.contains('\t')) {
              _needsExactColumns = true;
            }
          } else if (entry.key >= 1 &&
              entry.key <= widget.document.getLineCount() &&
              widget.document.getLineContent(entry.key).contains('\t')) {
            _needsExactColumns = true;
          }
        }
        // 1:1: `ViewLines._updateLineWidths` (`viewLines.ts:564-567`) resets
        // the tracked maximum when the rendered range covers every line and
        // recomputes it from the current rows; otherwise
        // `ViewLines._ensureMaxLineWidth` only grows it. Both paths store the
        // actual measured width of the rendered rows, not a character-grid
        // estimate. The viewport's report is grid-estimated, so fold the exact
        // shaped width of the materialised rows into the tracked maximum too.
        // While not all lines are visible, skip absorbing shaped widths on a
        // freshly reset frame (`_measuredContentWidth == 0`):
        // `_rowRenderObjects` still holds the previous configuration's rows
        // until this frame lays out, and absorbing them would keep the old
        // (wider) configuration alive.
        final bool allLinesVisible =
            rowCount > 0 &&
            layout.firstVisibleLine <= 1 &&
            layout.lastVisibleLine >= rowCount;
        if (allLinesVisible) {
          _measuredContentWidth = shapedContentWidth;
        } else if (_measuredContentWidth > 0 &&
            shapedContentWidth > _measuredContentWidth) {
          _measuredContentWidth = shapedContentWidth;
        }
        // 1:1: ViewLayout's content width: widest row + the columns allowed past
        // the last character + the vertical scrollbar width.
        //
        // The reservation is `layoutInfo.verticalScrollbarWidth` =
        // `scrollbar.verticalScrollbarSize` (`editorOptions.ts:3042`, set into
        // the layout at `:3152`); `ViewLayout._computeContentWidth`
        // (`viewLayout.ts:313-333`) adds it regardless of whether the scrollbar
        // is drawn (`auto`/`visible`/`hidden`), and the scrollable viewport is
        // `width - verticalScrollbarWidth` (the vertical bar's visible size is
        // always `verticalScrollbarSize`, `verticalScrollbar.ts:86`, `:111`).
        // `showScrollbars: false` only hides the port's own overlay bars (the
        // diff panes draw their own over the inner view), so it must NOT drop
        // the reservation — otherwise the inner diff view's horizontal extent
        // is 14px narrower than upstream's `getContentWidth()`.
        final double widestRow = math.max(
          math.max(_measuredContentWidth, shapedContentWidth),
          // Zones can demand more horizontal room than any row (`minWidthInPx`);
          // fold that into the scroll extent even before the viewport reports it.
          layout.minZoneWidth,
        );
        final double contentWidth =
            widestRow +
            widget.scrollBeyondLastColumn * widget.metrics.charWidth +
            widget.verticalScrollbarSize;
        // 1:1: `ViewLayout._getContentHeight` / `_getHorizontalScrollbarHeight`.
        //
        // * `scrollBeyondLastLine`: add `viewportHeight - lineHeight -
        //   padding.bottom` so the last line can stop at the top of the viewport.
        // * otherwise a needed horizontal scrollbar adds its own height to the
        //   content height (unless `ignoreHorizontalScrollbarInContentHeight`),
        //   so the last line can be scrolled clear of the bar instead of being
        //   covered by it.
        final double scrollHeight;
        if (widget.scrollBeyondLastLine) {
          scrollHeight =
              contentHeight +
              math.max(
                0.0,
                height - layout.defaultLineHeight - layout.paddingBottom,
              );
        } else if (!widget.ignoreHorizontalScrollbarInContentHeight &&
            widget.showScrollbars &&
            widget.horizontalScrollbarVisibility !=
                ScrollbarVisibility.hidden &&
            contentWidth > width) {
          scrollHeight = contentHeight + widget.horizontalScrollbarSize;
        } else {
          scrollHeight = contentHeight;
        }
        // The modified pane owns the dimensions of a shared (diff) scroll
        // state; see [MonacoEditorView.applyScrollMetrics].
        final double previousContentWidth = _scroll.contentWidth;
        final double previousContentHeight = _scroll.contentHeight;
        final double previousViewportWidth = _scroll.viewportWidth;
        final double previousViewportHeight = _scroll.viewportHeight;
        final bool clamped =
            widget.applyScrollMetrics &&
            _scroll.applyMetrics(
              contentWidth: contentWidth,
              contentHeight: scrollHeight,
              viewportWidth: layoutContentWidth,
              viewportHeight: height,
            );
        // Dimensions changing without an offset change does not notify
        // `ChangeNotifier` listeners; a second pane sharing this state (diff)
        // still needs to rebuild its scrollbar layer against the new extents.
        final bool metricsChanged =
            widget.applyScrollMetrics &&
            (previousContentWidth != _scroll.contentWidth ||
                previousContentHeight != _scroll.contentHeight ||
                previousViewportWidth != _scroll.viewportWidth ||
                previousViewportHeight != _scroll.viewportHeight);
        if (clamped) {
          layout = _buildLayout(
            rowCount: rowCount,
            scrollTop: _scroll.scrollTop,
            viewportHeight: height,
          );
        }
        if (clamped || metricsChanged) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (clamped) _scroll.notifyAfterClamp();
            if (metricsChanged) _scroll.notifyDimensionsChanged();
          });
        }
        _lastLayout = layout;
        _lastLayoutAllLinesVisible = allLinesVisible;

        // Layers read the same `ViewLayout` as the rows: `lineTop` includes
        // padding, custom row heights and view zones, and `lineHeightFor` gives
        // the resolved height of a line. `lineHeight` stays the default height
        // for the fast path (and for rows the layer does not ask about).
        final EditorLayerGeometry geometry = EditorLayerGeometry(
          viewport: Size(width, height),
          scrollTop: layout.scrollTop,
          scrollLeft: _scroll.scrollLeft,
          lineHeight: layout.defaultLineHeight,
          charWidth: layout.metrics.charWidth,
          contentLeft: 0,
          paddingTop: layout.paddingTop,
          firstVisibleLine: layout.firstVisibleLine,
          lastVisibleLine: layout.lastVisibleLine,
          columnOffset: _needsExactColumns ? _columnOffsetFor : null,
          layout: layout,
        );

        final List<EditorLayer> allLayers = <EditorLayer>[
          if (widget.showCurrentLine)
            EditorCurrentLineLayer(
              color: widget.colors.currentLine,
              inactiveColor: widget.colors.inactiveLineHighlight,
              renderOnFocus: widget.renderLineHighlightOnlyWhenFocus,
              borderColor: widget.colors.effectiveCurrentLineBorder,
              borderWidth: widget.colors.currentLineBorderWidth,
            ),
          EditorSelectionsLayer(
            color: widget.colors.selection,
            inactiveColor: widget.colors.inactiveSelection,
          ),
          if (widget.showIndentGuides)
            EditorIndentGuidesLayer(
              guideColor: widget.colors.indentGuide,
              activeGuideColor: widget.colors.indentGuideActive,
              tabSize: widget.tabSize,
            ),
          if (widget.decorations.isNotEmpty)
            EditorContentDecorationsLayer(decorations: widget.decorations),
          _CaretLayer(
            color: widget.colors.cursor ?? widget.colors.foreground,
            cursorBackground: widget.colors.cursorBackground,
            textStyle: widget.textStyle,
            style: widget.cursorStyle,
            blinking: widget.cursorBlinking,
            caretWidth: widget.cursorWidth,
            alwaysVisible: widget.showCaretWhenUnfocused,
          ),
        ];

        // Split at `viewLines`: before it paints under the glyphs, from it on paints over.
        _underlayLayers = <EditorLayer>[
          for (final EditorLayer layer in allLayers)
            if (layer.kind.index < EditorLayerKind.viewLines.index) layer,
        ];
        _overlayLayers = <EditorLayer>[
          for (final EditorLayer layer in allLayers)
            if (layer.kind.index >= EditorLayerKind.viewLines.index) layer,
        ];

        // Host content widgets (`ViewContentWidgets`): one slot per registry
        // entry. Anchors are resolved against this frame's `layout`; the
        // per-widget size is only known during layout, so each slot reads its
        // own `CustomSingleChildLayout` delegate for the ABOVE/BELOW/EXACT
        // placement (`ContentWidgetViewportGeometry.place`).
        //
        // Non-overflowing widgets join the clipped content stack; overflowing
        // ones go to the non-clipped layer that wraps the editor body, so they
        // may paint outside the editor box like `overflowingContentWidgetsDomNode`.
        //
        // `MonacoEditorView` has no gutter of its own (the host lays the gutter
        // out as a sibling in front of this box), so its overlay origin is the
        // content origin: `contentLeft` is 0 here. The geometry still models
        // upstream's `layoutInfo.contentLeft` for a host that renders the
        // overflow layer in editor-root coordinates (including the gutter).
        final ContentWidgetViewportGeometry contentGeometry =
            ContentWidgetViewportGeometry(
              layout: layout,
              document: widget.document,
              viewModel: widget.viewModel,
              scrollLeft: _scroll.scrollLeft,
              viewportWidth: layoutContentWidth,
              viewportHeight: height,
              columnOffset: _columnOffsetFor,
              // `FontInfo.typicalFullwidthCharacterWidth`: the port's metrics
              // expose a single advance; monospace uses it for both.
              typicalFullwidthCharacterWidth: widget.metrics.charWidth,
            );
        final List<Widget> clippedContentWidgets = <Widget>[];
        final List<Widget> overflowingContentWidgets = <Widget>[];
        // Rebuilt from the slots' layout below (the delegate reports each
        // widget's final rect during layout).
        _contentWidgetHitRegions.clear();
        final ContentWidgetRegistry? contentWidgetRegistry =
            widget.contentWidgetRegistry;
        if (contentWidgetRegistry != null &&
            !contentWidgetRegistry.isDisposed) {
          for (final ContentWidgetData data in contentWidgetRegistry.entries) {
            final EditorContentWidget contentWidget = data.widget;
            final bool overflowing =
                contentWidget.allowEditorOverflow && widget.allowOverflow;
            final Widget slot = _ContentWidgetSlot(
              key: ValueKey<String>('content-widget-${contentWidget.id}'),
              contentWidget: contentWidget,
              position: data.position,
              geometry: contentGeometry,
              allowEditorOverflow: overflowing,
              maxWidth: overflowing ? double.infinity : layoutContentWidth,
              onLayoutRect: (Rect? rect) {
                if (rect == null) {
                  _contentWidgetHitRegions.remove(contentWidget.id);
                } else {
                  _contentWidgetHitRegions[contentWidget.id] = (
                    rect: rect,
                    suppressMouseDown: contentWidget.suppressMouseDown,
                  );
                }
              },
            );
            if (overflowing) {
              overflowingContentWidgets.add(slot);
            } else {
              clippedContentWidgets.add(slot);
            }
          }
        }

        // `.mtkoverflow { cursor: pointer }` (`viewLines.css:42`) while the
        // pointer is over a truncated row's `Show more` suffix. Recomputed
        // each build so scrolling/option changes re-evaluate the hovered box;
        // the state field is only written when the hovered row changes so a
        // build that re-derives a stale row does not loop.
        final int? overflowHoverRow = widget.styleOverflowSuffix
            ? _overflowHoverRowAt(_overflowHoverLocalPosition)
            : null;
        _overflowHoverRow = overflowHoverRow;

        final Widget content = Listener(
          onPointerSignal: _handlePointerSignal,
          onPointerDown: (PointerDownEvent event) {
            // `_onEditorMouseDown` (`clickLinkGesture.ts:194-201`) captures
            // the trigger modifier at mousedown: a press without it does not
            // execute even if the trigger is held before mouse up. Widget tests
            // drive clicks through Flutter's touch pointer (`tester.tapAt`), so
            // the gesture listens to every pointer kind like the view's other
            // mouse handlers.
            final ClickLinkOptions linkOptions = _currentClickLinkOptions();
            final Set<LogicalKeyboardKey> pressed =
                HardwareKeyboard.instance.logicalKeysPressed;
            final Position? downPosition = _modelPositionAt(
              event.localPosition,
            );
            _linkPointerId = event.pointer;
            _linkPointerLeft = (event.buttons & kPrimaryButton) != 0;
            _linkPointerMiddle = (event.buttons & kMiddleMouseButton) != 0;
            _linkPointerRight = (event.buttons & kSecondaryButton) != 0;
            _linkGesture.onMouseDown(
              ClickLinkMouseEvent.fromMouse(
                options: linkOptions,
                leftButton: _linkPointerLeft,
                middleButton: _linkPointerMiddle,
                rightButton: _linkPointerRight,
                triggerModifierPressed: linkOptions.triggerModifierPressed(
                  pressed,
                ),
                sideBySideModifierPressed: linkOptions
                    .sideBySideModifierPressed(pressed),
                lineNumber: downPosition?.lineNumber ?? 0,
              ),
            );
            _pendingLinkClick = false;
            // 1:1: `MouseHandler._onMouseDown`:
            //   targetIsContent = CONTENT_TEXT || CONTENT_EMPTY
            //   targetIsWidget = CONTENT_WIDGET
            // Only content starts `_mouseDownOperation` (caret/selection).
            // A widget press just emits the mouse down; when the widget has
            // `suppressMouseDown`, the editor also takes focus and prevents the
            // browser default. Right-clicks keep going through the context-menu
            // path below.
            final ({Rect rect, bool suppressMouseDown})? overContentWidget =
                _contentWidgetHitAt(event.localPosition);
            if (overContentWidget != null &&
                (event.buttons & kSecondaryButton) == 0) {
              if (overContentWidget.suppressMouseDown && widget.focusable) {
                _focus.requestFocus();
              }
              return;
            }
            // A lingering middle-scroll session (released before it scrolled)
            // is cleared by the next press, like upstream's scrollingSession
            // observable; the press itself still goes through normal handling.
            final bool hadMiddleScrollSession = _middleScrollSession != null;
            if (hadMiddleScrollSession) _endMiddleScrollSession();
            // `LongLinesHelper` listens to every mousedown on content text,
            // before the button-specific handling below.
            _handleLongLinesHelperClick(event.localPosition);
            if ((event.buttons & kSecondaryButton) != 0) {
              widget.onContextMenu?.call(event.localPosition);
              return;
            }
            if ((event.buttons & kMiddleMouseButton) != 0) {
              if (_scrollOnMiddleClickEnabled) {
                // With `scrollOnMiddleClick` the middle button scrolls instead
                // of column-selecting or pasting. A press that dismissed a
                // lingering session does not start a new one (upstream returns
                // from the mousedown handler after clearing the session).
                if (hadMiddleScrollSession) return;
                _startMiddleScrollSession(event);
                return;
              }
              _middlePointer = event.pointer;
              _pressPosition = event.localPosition;
              if (widget.focusable) _focus.requestFocus();
              final Position? target = _modelPositionAt(event.localPosition);
              if (widget.controller != null && target != null) {
                _columnDragStart = target;
                _isColumnDragging = true;
                _updateColumnSelection(target, event.localPosition);
              }
              return;
            }
            _activePointerKind = event.kind;
            _pressPosition = event.localPosition;
            if (widget.focusable) _focus.requestFocus();
            // `editor.unfoldOnClickAfterEndOfLine`: upstream records the fold
            // head on mousedown (the caret is placed anyway) and toggles the
            // region on mouseup. The port resolves the same click here: caret
            // placement is unchanged and the host, which owns the folding
            // regions, unfolds that one collapsed region.
            if (widget.unfoldOnClickAfterEndOfLine &&
                widget.onUnfoldFoldHeadClick != null) {
              // `MouseTargetType.CONTENT_EMPTY` below the last line
              // (`data.isAfterLines`) returns early upstream, so the
              // scroll-beyond area never unfolds a fold that ends the document.
              final ViewLayout layout = _currentLayout();
              final int totalRows =
                  widget.viewModel?.viewLineCount ??
                  widget.document.getLineCount();
              final double contentY = event.localPosition.dy + layout.scrollTop;
              final bool afterLastLine =
                  totalRows > 0 && contentY >= layout.lineBottom(totalRows);
              if (!afterLastLine) {
                final Position? unfoldTarget = _modelPositionAt(
                  event.localPosition,
                );
                if (unfoldTarget != null &&
                    _isUnfoldAfterEndOfLineClick(unfoldTarget)) {
                  _handleTapDown(event.localPosition);
                  widget.onUnfoldFoldHeadClick!(unfoldTarget.lineNumber);
                  return;
                }
              }
            }
            // 1:1: `ClickLinkGesture.onExecute` fires on mouse up
            // (`clickLinkGesture.ts:203-209`), not here; a press whose
            // mousedown captured the trigger defers the click so the mouse-up
            // decision runs first (`links.ts:210-219`,
            // `inlayHintsController.ts:354-366`) and a handled link never moves
            // the caret. A press without the trigger keeps its normal
            // mousedown handling.
            if ((widget.onInlayHintClick != null ||
                    widget.onLinkActivated != null) &&
                _linkGesture.hasTriggerKeyOnMouseDown) {
              _pendingLinkClick = true;
              return;
            }
            // Touch drags scroll the content; a touch tap still positions the
            // caret, resolved on pointer-up when no pan started.
            if (event.kind == PointerDeviceKind.touch) {
              _pendingTouchTap = true;
              return;
            }
            // Pressing inside an existing selection starts a text drag; a
            // click without movement is resolved on pointer-up.
            final MonacoEditorController? controller = widget.controller;
            final Position? target = _modelPositionAt(event.localPosition);
            if (controller != null &&
                target != null &&
                !_multiCursorPressed() &&
                !_shiftPressed() &&
                _canStartTextDrag(controller, target)) {
              _pendingTextDrag = true;
              _textDragSource = controller.primarySelection.getRange();
              return;
            }
            _handleTapDown(event.localPosition);
          },
          onPointerUp: (PointerUpEvent event) {
            // `_onEditorMouseUp` (`clickLinkGesture.ts:203-209`) — execute
            // on mouse up only if the same line and the mousedown trigger was
            // captured (or a middle click with `openLink`). Runs before every
            // button-specific early return below so middle clicks reach it.
            final bool linkHandled = _handleLinkGestureMouseUp(event);
            if (linkHandled) {
              _pendingLinkClick = false;
              _pendingTouchTap = false;
              _pendingTextDrag = false;
              final MiddleScrollSession? linkSession = _middleScrollSession;
              if (linkSession != null && linkSession.pointer == event.pointer) {
                linkSession.pointerDown = false;
                _middlePointer = null;
                _stopMiddleScrollTicker();
                if (linkSession.didScroll) _endMiddleScrollSession();
              }
              if (_middlePointer == event.pointer) {
                // A middle click with `openLink`/`ctrlLeftClick` executed a
                // link; end the middle column-drag state the press started
                // (`MouseHandler._onMouseUp` still ends its operation).
                _middlePointer = null;
                _isColumnDragging = false;
                _columnDragStart = null;
              }
              return;
            }
            final MiddleScrollSession? session = _middleScrollSession;
            if (session != null && session.pointer == event.pointer) {
              session.pointerDown = false;
              _middlePointer = null;
              _stopMiddleScrollTicker();
              // 1:1: releasing only ends the session if it scrolled. Without
              // scrolling the session lingers (dot visible) until the next
              // press or keydown, so a stray middle click cannot turn into a
              // drag on the next press.
              if (session.didScroll) _endMiddleScrollSession();
              return;
            }
            if (_middlePointer == event.pointer) {
              _middlePointer = null;
              _isColumnDragging = false;
              _columnDragStart = null;
              return;
            }
            if (_pendingLinkClick) {
              _pendingLinkClick = false;
              // The trigger was captured at mousedown but no link handled the
              // click; fall through to the default tap semantics (legacy
              // port behavior for e.g. the definition fallback).
              _handleTapDown(_pressPosition ?? event.localPosition);
            }
            if (_pendingTouchTap && !_isTouchScrolling) {
              _pendingTouchTap = false;
              _handleTapDown(_pressPosition ?? event.localPosition);
            }
            if (_pendingTextDrag && !_isDraggingText) {
              _pendingTextDrag = false;
              _handleTapDown(_pressPosition ?? event.localPosition);
            }
          },
          onPointerMove: (PointerMoveEvent event) {
            final MiddleScrollSession? session = _middleScrollSession;
            if (session != null && session.pointer == event.pointer) {
              if (session.pointerDown) {
                session.mousePosition = event.localPosition;
                // Upstream updates `data-scroll-direction` on mousemove via the
                // derived observable, before the next frame scrolls.
                _reportMiddleScrollDirection();
              }
              return;
            }
            if (_middlePointer == event.pointer && _isColumnDragging) {
              final Position? position = _modelPositionAt(event.localPosition);
              if (position != null) {
                _updateColumnSelection(position, event.localPosition);
              }
            }
          },
          onPointerCancel: (PointerCancelEvent event) {
            final MiddleScrollSession? session = _middleScrollSession;
            if (session != null && session.pointer == event.pointer) {
              // No mouseup will follow a cancelled pointer; drop the session.
              _endMiddleScrollSession();
              return;
            }
            if (_middlePointer == event.pointer) {
              _middlePointer = null;
              _isColumnDragging = false;
              _columnDragStart = null;
            }
            if (_linkPointerId == event.pointer) {
              _linkPointerId = null;
              _resetLinkGesture();
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            // The pan recogniser's own press callback.
            //
            // `onTapDown` and `onPanStart` compete for the same pointer, and when the pan wins
            // the tap gesture is cancelled — so a drag could not rely on `onTapDown` having run.
            // `onPanDown` fires inside the pan recogniser, so the press point is always known
            // here. Without it the anchor landed at the post-slop position, one character cell
            // past where the user pressed.
            //
            // Overwrite, never `??=`: a plain click that ended in `onTapDown` leaves
            // `_pressPosition` behind, and the next fast drag does not fire `onTapDown` at all
            // (the tap recogniser is rejected before its 100ms deadline). Keeping the stale
            // value anchored that drag at the *previous* click.
            onPanDown: (DragDownDetails details) {
              _pressPosition = details.localPosition;
            },
            onPanStart: (DragStartDetails details) {
              // `onMouseDrag` -> `_resetHandler` (`clickLinkGesture.ts:170`):
              // a gesture that turned into a drag/selection never executes a
              // link on mouse up. A plain click with sub-slop jitter keeps the
              // captured trigger (upstream only resets on selection changes).
              _resetLinkGesture();
              if (_activePointerKind == PointerDeviceKind.touch) {
                _pendingTouchTap = false;
                _isTouchScrolling = true;
                _touchLastPosition = details.localPosition;
                return;
              }
              if (_pendingTextDrag) {
                _pendingTextDrag = false;
                _isDraggingText = true;
                // `_onEditorMouseDrag`: show the target and switch the cursor
                // as soon as the pointer leaves the selection.
                _updateDragAndDropTarget(details.localPosition);
                _dragMouseStyle = _dragMouseStyleForModifiers();
                if (mounted) setState(() {});
                return;
              }
              if (widget.focusable) _focus.requestFocus();
              if (widget.controller != null &&
                  (_multiCursorPressed() ||
                      widget.controller!.options.columnSelection)) {
                final Position? start = _modelPositionAt(
                  _pressPosition ?? details.localPosition,
                );
                if (start != null) {
                  _isColumnDragging = true;
                  _columnDragStart = start;
                  _updateColumnSelection(
                    _modelPositionAt(details.localPosition) ?? start,
                    details.localPosition,
                  );
                  return;
                }
              }
              // Anchor at the press point, then extend to where the pan actually began, so the
              // first swept cell is already part of the selection.
              _isDragging = true;
              _dragPosition = details.localPosition;
              _reportCaretAt(
                _pressPosition ?? details.localPosition,
                extend: false,
              );
              _reportCaretAt(details.localPosition, extend: true);
              _updateAutoScroll();
            },
            onPanEnd: (DragEndDetails details) {
              if (_isTouchScrolling) {
                _isTouchScrolling = false;
                _touchLastPosition = null;
                return;
              }
              if (_isDraggingText) {
                _dropDraggedText(
                  details.localPosition,
                  globalPosition: details.globalPosition,
                );
                return;
              }
              if (_isColumnDragging) {
                _isColumnDragging = false;
                _columnDragStart = null;
                _pressPosition = null;
                return;
              }
              _pressPosition = null;
              _endDrag();
            },
            onPanCancel: () {
              if (_isTouchScrolling) {
                _isTouchScrolling = false;
                _touchLastPosition = null;
                return;
              }
              if (_isDraggingText || _pendingTextDrag) {
                _isDraggingText = false;
                _pendingTextDrag = false;
                _textDragSource = null;
                _pressPosition = null;
                // `_onEditorMouseDropCanceled`: drop the target decoration and
                // restore the text cursor.
                _dragAndDropTargetPosition = null;
                _dragMouseStyle = null;
                if (mounted) setState(() {});
                return;
              }
              if (_isColumnDragging) {
                _isColumnDragging = false;
                _columnDragStart = null;
                _pressPosition = null;
                return;
              }
              _pressPosition = null;
              _endDrag();
            },
            onPanUpdate: (DragUpdateDetails details) {
              if (_isTouchScrolling) {
                final Offset last = _touchLastPosition ?? details.localPosition;
                final Offset delta = details.localPosition - last;
                _touchLastPosition = details.localPosition;
                _scroll.scrollBy(dx: -delta.dx, dy: -delta.dy);
                return;
              }
              if (_isDraggingText) {
                // `_onEditorMouseDrag`: follow the pointer with the target
                // decoration and keep the cursor in sync with the modifier.
                _updateDragAndDropTarget(details.localPosition);
                final EditorMouseStyle style = _dragMouseStyleForModifiers();
                if (style != _dragMouseStyle) {
                  _dragMouseStyle = style;
                  if (mounted) setState(() {});
                }
                return;
              }
              if (_isColumnDragging) {
                final Position? position = _modelPositionAt(
                  details.localPosition,
                );
                if (position != null) {
                  _updateColumnSelection(position, details.localPosition);
                }
                return;
              }
              // …and every subsequent move extends it. A position past the viewport keeps
              // scrolling (see `_updateAutoScroll`), which is what makes a selection drag
              // able to reach lines that are off-screen.
              _dragPosition = details.localPosition;
              _reportCaretAt(details.localPosition, extend: true);
              _updateAutoScroll();
            },
            // Everything the editor paints is clipped to its own box.
            //
            // The rows already clip themselves (`EditorViewport`), but the overlay stacks
            // are plain `Positioned.fill` children: a `Stack` only clips layout overflow,
            // not a `CustomPaint` that draws outside its bounds. With horizontal scrolling a
            // selection at column 1 starts at `-scrollLeft`, so without this it painted over
            // the line-number gutter (which is a sibling to the left, not part of this box).
            child: ClipRect(
              child: Stack(
                children: <Widget>[
                  // The editor surface, at the very bottom. Everything else composites over
                  // it: the underlays need something opaque below them, and the glyphs need
                  // something opaque below *them* — but only one such layer, or it would hide
                  // whatever was painted in between.
                  Positioned.fill(
                    child: ColoredBox(color: widget.colors.background),
                  ),
                  // The overlay stack is split at `viewLines` and the rows sit between the
                  // halves. Monaco's order (`view.ts`) is
                  //     background -> selections -> indentGuides -> ViewLines -> ViewCursors
                  // — some overlays paint *under* the text and the rest *over* it. An earlier
                  // version put the whole stack above the rows, so the current-line highlight
                  // (an opaque colour) covered the caret's line and hid its text entirely.
                  Positioned.fill(
                    child: IgnorePointer(
                      child: EditorLayerStackView(
                        // A named key so tests and diagnostics can tell the two stacks
                        // apart: they carry identical selection state, but different layers.
                        key: const ValueKey<String>('editor-underlays'),
                        layers: _underlayLayers,
                        geometry: geometry,
                        document: widget.document,
                        selection: _primarySelection,
                        selections: _selections,
                        caretPositions: _caretPositions,
                        viewModel: widget.viewModel,
                        focused: _focus.hasFocus,
                      ),
                    ),
                  ),
                  // The rows, deliberately *without* a background of their own.
                  //
                  // The surface is painted first, behind everything (see the `ColoredBox`
                  // above the underlay stack). Giving the row layer its own opaque
                  // `ColoredBox` — as an earlier version did — put it between the underlays
                  // and the glyphs, so it erased the selection rectangles and the current-line
                  // strip: they were painted, then covered. Selection "did not work" because it
                  // was invisible, not because it was never computed.
                  Positioned.fill(
                    child: EditorViewport(
                      document: widget.document,
                      metrics: widget.metrics,
                      textStyle: widget.textStyle,
                      // `.mtkoverflow` foreground: upstream uses `button.foreground`;
                      // `EditorLayerColors` carries no button entry, so the read-only
                      // view falls back to the editor foreground (documented
                      // deviation; the interactive view resolves the real key).
                      overflowForeground:
                          widget.colors.buttonForeground?.value ??
                          widget.colors.foreground.value,
                      overflowStyle: widget.styleOverflowSuffix
                          ? _overflowingLineStyle
                          : null,
                      hoveredOverflowRow: overflowHoverRow,
                      layout: layout,
                      scrollOffset: Offset(
                        _scroll.scrollLeft,
                        _scroll.scrollTop,
                      ),
                      overscanRows: widget.overscanRows,
                      highlighter: widget.highlighter,
                      horizontalScrollOffset: _scroll.scrollLeft,
                      onContentWidthMeasured: _onContentWidthMeasured,
                      viewModel: widget.viewModel,
                      onRowRenderObject: _onRowRenderObject,
                      bracketColorizer: widget.bracketColorizer,
                      bracketColorPalette: widget.bracketColorPalette,
                      renderWhitespace: widget.renderWhitespace,
                      whitespaceColor: widget.whitespaceColor,
                      tabSize: widget.tabSize,
                      selections: _selections,
                      transformSpans: widget.transformSpans,
                      inlayHints: widget.inlayHints,
                      injectedDisplayText: _injectedDisplayText,
                      injectedTextColors: widget.injectedTextColors,
                      injectedTextCssProperties:
                          widget.injectedTextCssProperties,
                      lineHeights: widget.lineHeights,
                      viewZoneController: widget.viewZoneController,
                      stopRenderingLineAfter: _stopRenderingLineAfter,
                    ),
                  ),
                  // Overlays that belong above the glyphs — the caret.
                  if (_overlayLayers.isNotEmpty)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: EditorLayerStackView(
                          key: const ValueKey<String>('editor-overlays'),
                          layers: _overlayLayers,
                          geometry: geometry,
                          document: widget.document,
                          selection: _primarySelection,
                          selections: _selections,
                          caretPositions: _caretPositions,
                          viewModel: widget.viewModel,
                          focused: _focus.hasFocus,
                        ),
                      ),
                    ),
                  // Drop position indicator: a caret-like bar at the model
                  // position the pointer would drop into. Painted above the
                  // text and caret, like upstream's `dnd-target` decoration.
                  if (_dropIndicatorPosition != null)
                    _buildDropIndicator(layout),
                  // `.dnd-target`: the 2px dotted border upstream paints at the
                  // position a dragged selection would drop at.
                  if (_dragAndDropTargetPosition != null)
                    _buildDragAndDropTarget(layout),
                  // 1:1: `scroll-editor-on-middle-click-dot` — marks the press
                  // point while a middle-button scroll session is active.
                  if (_middleScrollSession != null)
                    Positioned(
                      left: _middleScrollSession!.initialPosition.dx - 2.5,
                      top: _middleScrollSession!.initialPosition.dy - 2.5,
                      child: IgnorePointer(
                        child: Container(
                          key: const ValueKey<String>('middle-scroll-dot'),
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: widget.colors.foreground.withValues(
                              alpha: 0.5,
                            ),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: widget.colors.background,
                              width: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Content widgets that stay inside the editor box
                  // (`ViewContentWidgets.domNode`, appended to `linesContent`).
                  // They sit above the text, caret and drop indicators, and
                  // are clipped by the surrounding `ClipRect` like the DOM
                  // node is clipped by `overflow-guard`.
                  ...clippedContentWidgets,
                ],
              ),
            ),
          ),
        );

        // 1:1: the editor root carries `cursor: text` by default (Monaco adds a
        // `mouse-default` / `mouse-copy` class for the other two styles).
        // A hovered inlay-hint run can request a CSS cursor (`pointer` on a
        // trigger-active link, `default` for text edits); it overrides the
        // editor's text cursor, like the inline `style="cursor: ..."` upstream.
        final MouseCursor? inlayHoverCursor = _effectiveInlayHoverCursor;
        final bool overflowHovered = overflowHoverRow != null;
        final Widget pointed = MouseRegion(
          cursor: _middleScrollSession != null
              ? SystemMouseCursors.allScroll
              : overflowHovered
              ? SystemMouseCursors.click
              : inlayHoverCursor ??
                    // `dnd.ts` swaps `mouseStyle` for `copy`/`default` during
                    // the drag itself, so the drag override wins while set.
                    _cursorFor(_dragMouseStyle ?? widget.mouseStyle),
          // Mouse tracker callbacks run before the drag gesture recogniser for
          // the same move event, so they give the drop path the *current*
          // pointer position (the global pointer route only runs after the
          // recogniser and is therefore one move behind). This keeps the drop
          // indicator exactly under the cursor while a mouse drag is in flight;
          // see also [_onGlobalPointerEvent] for non-mouse drags.
          onEnter: (PointerEnterEvent event) {
            if (event.buttons != 0) {
              _dropPointerGlobal = event.position;
              _dropPointerId = event.pointer;
              _dropPointerFresh = true;
            }
          },
          onHover: (PointerHoverEvent event) {
            if (event.buttons != 0) {
              _dropPointerGlobal = event.position;
              _dropPointerId = event.pointer;
              _dropPointerFresh = true;
            }
            // `_onEditorMouseMove` (`clickLinkGesture.ts:188-192`): the
            // trigger keydown re-evaluates the last mouse position.
            final ClickLinkOptions hoverLinkOptions =
                _currentClickLinkOptions();
            final Set<LogicalKeyboardKey> hoverPressed =
                HardwareKeyboard.instance.logicalKeysPressed;
            final Position? hoverPosition = _modelPositionAt(
              event.localPosition,
            );
            _linkGesture.onMouseMove(
              ClickLinkMouseEvent.fromMouse(
                options: hoverLinkOptions,
                leftButton: false,
                middleButton: false,
                rightButton: false,
                triggerModifierPressed: hoverLinkOptions.triggerModifierPressed(
                  hoverPressed,
                ),
                sideBySideModifierPressed: hoverLinkOptions
                    .sideBySideModifierPressed(hoverPressed),
                lineNumber: hoverPosition?.lineNumber ?? 0,
              ),
            );
            final ({int lineNumber, int outputOffset})? inlayHit =
                _inlayHintLocationAt(event.localPosition);
            widget.onHoverInlayHint?.call(inlayHit);
            _updateInlayHover(event.localPosition, inlayHit);
            _updateOverflowHover(event.localPosition);
            widget.onHoverPosition?.call(_modelPositionAt(event.localPosition));
          },
          onExit: (_) {
            widget.onHoverInlayHint?.call(null);
            _updateInlayHover(null, null);
            _updateOverflowHover(null);
            widget.onHoverPosition?.call(null);
          },
          child: content,
        );

        // Drag and drop: the `DragTarget` receives in-app drags over the content
        // surface and drives the drop review/apply path. It sits below the
        // scrollbars so a drag on a scrollbar thumb does not count as a drop.
        final Widget withDropTarget = _wrapWithDropTarget(pointed);

        // Scrollbars sit above the text surface but outside its gesture detector, so a
        // drag on a thumb moves the viewport rather than starting a text selection.
        final Widget withScrollbars = widget.showScrollbars
            ? _wrapWithScrollbars(withDropTarget, boxWidth: width)
            : withDropTarget;

        // A Focus node is attached whenever the widget can take focus, which includes a
        // read-only viewer: it needs focus for the caret to be visible and for the
        // keyboard to scroll it. What it must *not* do is register a text-input client,
        // and that comes from `EditableText`, which this tree has none of.
        //
        // Content widgets with `allowEditorOverflow` (`overflowingContentWidgetsDomNode`)
        // live outside the clipped body so they may paint beyond the editor's bounds.
        // They stay inside the Focus subtree so traversal can reach an interactive
        // overflowing widget. The outer Stack is unclipped (`Clip.none`); the
        // editor body itself keeps its own `ClipRect`.
        final Widget withOverflowWidgets = overflowingContentWidgets.isEmpty
            ? withScrollbars
            : Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  Positioned.fill(child: withScrollbars),
                  ...overflowingContentWidgets,
                ],
              );
        return widget.focusable
            ? Focus(
                focusNode: _focus,
                autofocus: widget.autofocus,
                onKeyEvent: _handleKeyEvent,
                child: withOverflowWidgets,
              )
            : withOverflowWidgets;
      },
    );
  }

  /// Overlays vertical / horizontal scrollbars on [child].
  ///
  /// A bar is only added on an axis whose content actually overflows. Each bar drives the
  /// shared [EditorScrollState] directly, so it stays in sync with the wheel, the keyboard
  /// and programmatic scrolling.
  ///
  /// [boxWidth] is this view's box width — the scrollable element's width
  /// (`editorScrollbar.ts:104-117`), which is `contentWidth + minimapWidth`
  /// with the strip on the right — and is what the vertical bar's
  /// context-menu press reports its x in.
  Widget _wrapWithScrollbars(Widget child, {required double boxWidth}) {
    final double verticalThickness = widget.verticalScrollbarSize;
    final double horizontalThickness = widget.horizontalScrollbarSize;
    final bool needsVertical = _scroll.canScrollVertically;
    final bool needsHorizontal = _scroll.canScrollHorizontally;
    final bool verticalVisible = _scrollbarShouldBeVisible(
      widget.verticalScrollbarVisibility,
    );
    final bool horizontalVisible = _scrollbarShouldBeVisible(
      widget.horizontalScrollbarVisibility,
    );
    // Adapt to the editor palette: a light theme gets a dark thumb, a dark theme a light
    // one. Matching `foreground` keeps the bars legible against the code background.
    final Color thumb =
        widget.colors.scrollbarSlider ??
        widget.colors.foreground.withValues(alpha: 0.32);
    final Color thumbHover =
        widget.colors.scrollbarSliderHover ??
        widget.colors.foreground.withValues(alpha: 0.62);
    final Color thumbActive = widget.colors.scrollbarSliderActive ?? thumbHover;
    // 1:1: the end arrows are `ScrollbarArrow` `.scra` codicons and, unlike the
    // slider (`scrollbarSlider.*`), have no colour rule of their own: they
    // inherit `.monaco-editor { color: var(--vscode-editor-foreground) }`
    // (`codeEditor/editor.css`), which is this palette's [foreground]. There is
    // no `editor.scrollbar` arrow-colour option or dedicated theme key upstream.
    final Color arrow = widget.colors.foreground;
    // Upstream `mouseTarget.ts` maps a scrollbar press to the line under the
    // pointer's *vertical* offset (`getLineNumberAtVerticalOffset`), so both
    // bars report a content-space y: the vertical bar spans the viewport from
    // the top, the horizontal one only its bottom strip.
    final ValueChanged<Offset>? onScrollbarContextMenu =
        widget.onScrollbarContextMenu;

    return MouseRegion(
      // 1:1: the editor's `listenOnDomNode` mouseover/mouseleave listeners in
      // `ScrollableElement` drive the auto-reveal / hide of both scrollbars.
      onEnter: (_) => _onScrollbarAreaEnter(),
      onExit: (_) => _onScrollbarAreaLeave(),
      onHover: (_) => _onScrollbarAreaHover(),
      child: Listener(
        // Catch the wheel even when the pointer is over a bar (the bar absorbs the hit test,
        // so the content's own listener below it would not fire).
        onPointerSignal: _handlePointerSignal,
        child: Stack(
          children: <Widget>[
            Positioned.fill(child: child),
            if (needsVertical)
              Positioned(
                top: 0,
                // Vertical always spans the full height; when both bars are
                // shown the horizontal one yields its right end to it, so the
                // bottom-right corner belongs to the vertical bar.
                bottom: 0,
                right: 0,
                width: verticalThickness,
                child: EditorScrollbar(
                  key: const ValueKey<String>('editor-vertical-scrollbar'),
                  axis: Axis.vertical,
                  scrollOffset: _scroll.scrollTop,
                  maxScrollOffset: _scroll.maxScrollTop,
                  thumbFraction: _scroll.contentHeight <= 0
                      ? 1
                      : _scroll.viewportHeight / _scroll.contentHeight,
                  visible: verticalVisible,
                  thumbColor: thumb,
                  thumbHoverColor: thumbHover,
                  thumbActiveColor: thumbActive,
                  arrowColor: arrow,
                  trackColor: widget.colors.scrollbarBackground,
                  thickness: verticalThickness,
                  sliderThickness: widget.verticalSliderSize,
                  hasArrows: widget.verticalHasArrows,
                  arrowSize: widget.arrowSize,
                  arrowScrollStep: 50 * widget.mouseWheelScrollSensitivity,
                  scrollByPage: widget.scrollByPage,
                  pageSize: _scroll.viewportHeight,
                  onScrollTo: (double target) =>
                      _scroll.setScrollPosition(top: target),
                  onInteractionChanged: _onScrollbarInteractionChanged,
                  onContextMenu: onScrollbarContextMenu == null
                      ? null
                      : (Offset local) => onScrollbarContextMenu(
                          Offset(
                            boxWidth - verticalThickness,
                            local.dy,
                          ),
                        ),
                  markers: widget.rulerMarkers,
                ),
              ),
            if (needsHorizontal)
              Positioned(
                left: 0,
                // Upstream `HorizontalScrollbar` sets its
                // `oppositeScrollbarSize` from the vertical scrollbar *setting*
                // (0 only when the vertical scrollbar is Hidden), not from
                // whether content currently overflows vertically: the horizontal
                // track always yields the right-hand stripe to the vertical bar.
                right: widget.verticalScrollbarVisibility ==
                        ScrollbarVisibility.hidden
                    ? 0
                    : verticalThickness,
                bottom: 0,
                height: horizontalThickness,
                child: EditorScrollbar(
                  key: const ValueKey<String>('editor-horizontal-scrollbar'),
                  axis: Axis.horizontal,
                  scrollOffset: _scroll.scrollLeft,
                  maxScrollOffset: _scroll.maxScrollLeft,
                  thumbFraction: _scroll.contentWidth <= 0
                      ? 1
                      : _scroll.viewportWidth / _scroll.contentWidth,
                  visible: horizontalVisible,
                  thumbColor: thumb,
                  thumbHoverColor: thumbHover,
                  thumbActiveColor: thumbActive,
                  arrowColor: arrow,
                  trackColor: widget.colors.scrollbarBackground,
                  thickness: horizontalThickness,
                  sliderThickness: widget.horizontalSliderSize,
                  hasArrows: widget.horizontalHasArrows,
                  arrowSize: widget.arrowSize,
                  arrowScrollStep: 50 * widget.mouseWheelScrollSensitivity,
                  scrollByPage: widget.scrollByPage,
                  pageSize: _scroll.viewportWidth,
                  onScrollTo: (double target) =>
                      _scroll.setScrollPosition(left: target),
                  onInteractionChanged: _onScrollbarInteractionChanged,
                  onContextMenu: onScrollbarContextMenu == null
                      ? null
                      : (Offset local) => onScrollbarContextMenu(
                          Offset(
                            local.dx,
                            _scroll.viewportHeight -
                                horizontalThickness +
                                local.dy,
                          ),
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Content-widget overlay slots (`ViewContentWidgets.Widget`)
// ---------------------------------------------------------------------------

/// One content-widget slot. Mirrors the DOM widget's lifecycle: the child is
/// kept mounted (offstage) while its anchor is outside the viewport, the
/// measured size drives `ABOVE`/`BELOW`/`EXACT` placement, and `afterRender` is
/// invoked once per layout with the selected preference and coordinate
/// (`null, null` when no placement was produced).
class _ContentWidgetSlot extends StatefulWidget {
  const _ContentWidgetSlot({
    super.key,
    required this.contentWidget,
    required this.position,
    required this.geometry,
    required this.allowEditorOverflow,
    required this.maxWidth,
    required this.onLayoutRect,
  });

  final EditorContentWidget contentWidget;
  final EditorContentWidgetPosition? position;
  final ContentWidgetViewportGeometry geometry;
  final bool allowEditorOverflow;
  final double maxWidth;

  /// Reports the widget's laid-out rect in viewport coordinates (or `null`
  /// when it has no placement), so the view's pointer-down handler can treat
  /// the press as `MouseTargetType.CONTENT_WIDGET` / honour `suppressMouseDown`.
  final ValueChanged<Rect?> onLayoutRect;

  @override
  State<_ContentWidgetSlot> createState() => _ContentWidgetSlotState();
}

class _ContentWidgetSlotState extends State<_ContentWidgetSlot> {
  ContentWidgetPlacement? _pendingPlacement;
  bool _hasPendingPlacement = false;
  bool _afterRenderScheduled = false;

  void _reportPlacement(ContentWidgetPlacement? placement, Size measuredSize) {
    widget.onLayoutRect(
      placement == null
          ? null
          : Rect.fromLTWH(
              placement.left,
              placement.top,
              measuredSize.width,
              measuredSize.height,
            ),
    );
    _pendingPlacement = placement;
    _hasPendingPlacement = true;
    _scheduleAfterRender();
  }

  void _scheduleAfterRender() {
    if (_afterRenderScheduled) return;
    _afterRenderScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _afterRenderScheduled = false;
      if (!mounted || !_hasPendingPlacement) return;
      _hasPendingPlacement = false;
      final ContentWidgetPlacement? placement = _pendingPlacement;
      widget.contentWidget.afterRender(
        placement?.preference,
        placement?.coordinate,
      );
    });
  }

  Size? _beforeRender() {
    try {
      return widget.contentWidget.beforeRender();
    } catch (_) {
      // Upstream's `safeInvoke` ignores a throwing `beforeRender` and falls
      // back to measuring the DOM node.
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final EditorContentWidget contentWidget = widget.contentWidget;
    final EditorContentWidgetPosition? position = widget.position;
    final bool anchored =
        position != null &&
        position.preference.isNotEmpty &&
        widget.geometry.primaryAnchor(position) != null;
    // `useDisplayNone`: upstream keeps `display: none`; the widget still takes
    // part in `prepareRender` (and gets `afterRender`), but has no visual
    // representation. Offstage mirrors that: state stays, nothing is painted
    // or hit-tested.
    final bool visible = anchored && !contentWidget.useDisplayNone;
    final Size? preferredSize = anchored ? _beforeRender() : null;

    // A content widget's DOM node is the event target for its whole box, even
    // when its children are not interactive (`MouseTargetType.CONTENT_WIDGET`).
    // An opaque Listener makes the Flutter hit test match that: a press on a
    // bare SizedBox inside a content widget does not fall through to the text
    // and start caret/selection handling in the content Listener.
    final Widget child = Listener(
      behavior: HitTestBehavior.opaque,
      child: contentWidget.build(context),
    );

    return Positioned.fill(
      child: CustomSingleChildLayout(
        delegate: _ContentWidgetLayoutDelegate(
          geometry: widget.geometry,
          position: position,
          allowEditorOverflow: widget.allowEditorOverflow,
          anchored: anchored,
          preferredSize: preferredSize,
          maxWidth: widget.maxWidth,
          onPlaced: _reportPlacement,
        ),
        child: Visibility(visible: visible, maintainState: true, child: child),
      ),
    );
  }
}

/// `ViewContentWidgets.Widget._prepareRenderWidget`'s layout step, expressed as
/// a [SingleChildLayoutDelegate] because a Flutter content widget is measured
/// during layout instead of being read back from the DOM after a
/// `display:block`.
class _ContentWidgetLayoutDelegate extends SingleChildLayoutDelegate {
  const _ContentWidgetLayoutDelegate({
    required this.geometry,
    required this.position,
    required this.allowEditorOverflow,
    required this.anchored,
    required this.preferredSize,
    required this.maxWidth,
    required this.onPlaced,
  });

  final ContentWidgetViewportGeometry geometry;
  final EditorContentWidgetPosition? position;
  final bool allowEditorOverflow;
  final bool anchored;
  final Size? preferredSize;

  /// `ViewContentWidgets.Widget._getMaxWidth`: `contentWidth` for an in-editor
  /// widget, the page/window width for an overflowing one. The Flutter host has
  /// no page width, so overflow is unbounded here.
  final double maxWidth;

  final void Function(ContentWidgetPlacement? placement, Size measuredSize)
  onPlaced;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: maxWidth);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    if (!anchored || position == null) {
      onPlaced(null, Size.zero);
      return Offset.zero;
    }
    final Size measured = preferredSize ?? childSize;
    final ContentWidgetPlacement? placement = geometry.place(
      position: position,
      widgetSize: measured,
      allowEditorOverflow: allowEditorOverflow,
    );
    onPlaced(placement, measured);
    if (placement == null) return Offset.zero;
    return Offset(placement.left, placement.top);
  }

  // A new frame's geometry/position must be recomputed even when the delegate
  // type is unchanged; upstream runs `prepareRender`/`render` on every frame.
  @override
  bool shouldRelayout(covariant _ContentWidgetLayoutDelegate oldDelegate) =>
      true;
}

/// Maps [EditorMouseStyle] onto Flutter's system cursors.
///
/// 1:1: `cursor: text | default | copy` in `editor.css`.
MouseCursor _cursorFor(EditorMouseStyle style) {
  switch (style) {
    case EditorMouseStyle.text:
      return SystemMouseCursors.text;
    case EditorMouseStyle.pointer:
      return SystemMouseCursors.basic;
    case EditorMouseStyle.copy:
      return SystemMouseCursors.copy;
  }
}

/// Paints an [EditorLayerStack] as a widget.
class EditorLayerStackView extends StatefulWidget {
  const EditorLayerStackView({
    super.key,
    required this.layers,
    required this.geometry,
    required this.document,
    required this.selection,
    required this.selections,
    required this.caretPositions,
    this.viewModel,
    required this.focused,
  });

  final List<EditorLayer> layers;
  final EditorLayerGeometry geometry;
  final Document document;
  final Range selection;
  final List<Range> selections;
  final List<Position> caretPositions;
  final ViewModel? viewModel;
  final bool focused;

  @override
  State<EditorLayerStackView> createState() => _EditorLayerStackViewState();
}

class _EditorLayerStackViewState extends State<EditorLayerStackView> {
  late EditorLayerStack _stack = EditorLayerStack(widget.layers);

  @override
  void didUpdateWidget(EditorLayerStackView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameLayers(oldWidget.layers, widget.layers)) {
      _stack = EditorLayerStack(widget.layers);
    }
  }

  static bool _sameLayers(List<EditorLayer> a, List<EditorLayer> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _LayerStackPainter(
        stack: _stack,
        geometry: widget.geometry,
        document: widget.document,
        selection: widget.selection,
        selections: widget.selections,
        caretPositions: widget.caretPositions,
        viewModel: widget.viewModel,
        focused: widget.focused,
      ),
    );
  }
}

class _LayerStackPainter extends CustomPainter {
  _LayerStackPainter({
    required this.stack,
    required this.geometry,
    required this.document,
    required this.selection,
    required this.selections,
    required this.caretPositions,
    this.viewModel,
    required this.focused,
  });

  final EditorLayerStack stack;
  final EditorLayerGeometry geometry;
  final Document document;
  final Range selection;
  final List<Range> selections;
  final List<Position> caretPositions;
  final ViewModel? viewModel;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    stack.paint(
      EditorLayerContext(
        canvas: canvas,
        document: document,
        geometry: geometry,
        selection: selection,
        selections: selections,
        caretPositions: caretPositions,
        viewModel: viewModel,
        focused: focused,
      ),
    );
  }

  @override
  bool shouldRepaint(_LayerStackPainter oldDelegate) =>
      !identical(oldDelegate.stack, stack) ||
      oldDelegate.geometry != geometry ||
      oldDelegate.focused != focused ||
      oldDelegate.selection != selection ||
      oldDelegate.selections != selections ||
      !_samePositions(oldDelegate.caretPositions, caretPositions) ||
      !identical(oldDelegate.viewModel, viewModel) ||
      oldDelegate.document.getVersionId() != document.getVersionId();
}

bool _samePositions(List<Position> a, List<Position> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// A thin adapter so the caret layer can be built from the same enum the render
/// object uses.
class _CaretLayer extends EditorLayer {
  const _CaretLayer({
    required this.color,
    required this.cursorBackground,
    required this.textStyle,
    required this.style,
    required this.blinking,
    required this.caretWidth,
    this.alwaysVisible = false,
  });

  final Color color;
  final Color? cursorBackground;
  final TextStyle textStyle;
  final EditorCursorStyle style;
  final EditorCursorBlinking blinking;
  final double caretWidth;

  /// Draw the caret even without focus. See [MonacoEditorView.showCaretWhenUnfocused].
  final bool alwaysVisible;

  @override
  EditorLayerKind get kind => EditorLayerKind.viewCursors;

  @override
  String get debugName => 'caret';

  @override
  bool get repaintsOnCaretOnly => true;

  @override
  void paint(EditorLayerContext context) {
    if (!context.focused && !alwaysVisible) return;

    // A caret that is drawn without focus (`alwaysVisible`) still blinks.
    //
    // `frameAt` treats "not focused" as "invisible", which is right for an editor that lost
    // focus but wrong for a viewer that never had it: passing `context.focused` here made the
    // frame's opacity 0, `isInvisible` true, and the loop skip every selection — so the
    // viewer drew no caret at all. (Earlier the same call site was fixed to not *return*
    // early, which was only half the bug.)
    final bool blinkAsFocused = context.focused || alwaysVisible;

    final EditorLayerGeometry g = context.geometry;
    final List<Position> carets = context.caretPositions.isNotEmpty
        ? context.caretPositions
        : <Position>[
            for (final Range selection in context.selections)
              Position(selection.endLineNumber, selection.endColumn),
          ];
    for (final Position caret in carets) {
      final int line = caret.lineNumber;
      if (!g.isLineVisible(line)) continue;

      // Wrap into the animation's span. `frameAt` treats `elapsed >= total` as "the
      // animation has finished, show it solid", which is right for a CSS animation that runs
      // once and wrong for a caret: after ten seconds the caret stopped blinking and stayed
      // lit. Wrapping keeps the cycle going indefinitely.
      final Duration elapsed = DateTime.now().difference(_blinkEpoch);
      final Duration phase = Duration(
        microseconds:
            elapsed.inMicroseconds % CaretAnimationTiming.total.inMicroseconds,
      );
      final CaretFrame frame = CaretAnimation.frameAt(
        phase,
        blinking: blinking,
        focused: blinkAsFocused,
      );
      if (frame.isInvisible) continue;

      // Same reasoning as the selection layer: exact offsets when available.
      final double left = g.columnLeft(caret.column, lineNumber: line);
      final double top = g.lineTop(line);
      final double rowHeight = g.lineHeightFor(line);
      final Paint paint = Paint()
        ..color = color.withValues(alpha: color.a * frame.opacity)
        ..style = PaintingStyle.fill;

      switch (style) {
        case EditorCursorStyle.line:
          context.canvas.drawRect(
            Rect.fromLTWH(
              left,
              top,
              caretWidth < 1 ? 2 : caretWidth,
              rowHeight,
            ),
            paint,
          );
        case EditorCursorStyle.lineThin:
          context.canvas.drawRect(
            Rect.fromLTWH(left, top, 1, rowHeight),
            paint,
          );
        case EditorCursorStyle.block:
          final Rect block = Rect.fromLTWH(left, top, g.charWidth, rowHeight);
          context.canvas.drawRect(block, paint);
          _paintBlockGlyph(context, caret, block, frame.opacity);
        case EditorCursorStyle.blockOutline:
          // An outline, not a fill: the character stays visible.
          final Paint outline = Paint()
            ..color = color.withValues(alpha: color.a * frame.opacity)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1;
          context.canvas.drawRect(
            Rect.fromLTWH(left, top, g.charWidth, rowHeight).deflate(0.5),
            outline,
          );
        case EditorCursorStyle.underline:
          context.canvas.drawRect(
            Rect.fromLTWH(left, top + rowHeight - 2, g.charWidth, 2),
            paint,
          );
        case EditorCursorStyle.underlineThin:
          context.canvas.drawRect(
            Rect.fromLTWH(left, top + rowHeight - 1, g.charWidth, 1),
            paint,
          );
      }
    }
  }

  void _paintBlockGlyph(
    EditorLayerContext context,
    Position caret,
    Rect block,
    double opacity,
  ) {
    final String line = context.viewModel != null
        ? context.viewModel!.getLine(caret.lineNumber).content
        : context.document.getLineContent(
            caret.lineNumber.clamp(1, context.document.getLineCount()),
          );
    final int offset = (caret.column - 1).clamp(0, line.length);
    if (offset >= line.length || line[offset] == '\t') return;
    final String glyph = line.substring(
      offset,
      offset + nextCharLength(line, offset),
    );
    final Color glyphColor = cursorGlyphColor(
      color,
      background: cursorBackground,
    );
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: glyph,
        style: textStyle.copyWith(
          color: glyphColor.withValues(alpha: glyphColor.a * opacity),
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    painter.paint(
      context.canvas,
      Offset(block.left, block.top + (block.height - painter.height) / 2),
    );
    painter.dispose();
  }
}

/// When the current blink sequence started.
///
/// Mutable and reset by [restartCaretBlink]. The CSS original starts its animation when the
/// class is applied and *stops after 20 half-cycles*; reproducing that literally means a
/// caret stops blinking ten seconds after the editor appears, which is not what anyone wants
/// from an editor. So the animation is restarted whenever the caret moves — the same moments
/// CSS restarts it (focus, typing, moving) — and the phase is wrapped against
/// `CaretAnimationTiming.total` below so it never runs off the end.
DateTime _blinkEpoch = DateTime.now();

/// Restarts the blink from the visible phase.
///
/// Called when the caret moves: a caret that is mid-fade should be solid again as soon as it
/// arrives somewhere new, which is also Monaco's behaviour.
void restartCaretBlink() => _blinkEpoch = DateTime.now();

/// Convenience: a default light/dark palette.
abstract final class EditorLayerPalettes {
  static const EditorLayerColors light = EditorLayerColors(
    background: Color(0xFFFFFFFE),
    foreground: Color(0xFF000000),
    selection: Color(0xFFADD6FF),
    inactiveSelection: Color(0xFFE5EBF1),
    currentLine: Color(0xFFF3F3F3),
    indentGuide: Color(0xFFD3D3D3),
    indentGuideActive: Color(0xFF939393),
  );

  static const EditorLayerColors dark = EditorLayerColors(
    background: Color(0xFF1E1E1E),
    foreground: Color(0xFFD4D4D4),
    selection: Color(0xFF264F78),
    inactiveSelection: Color(0xFF3A3D41),
    currentLine: Color(0xFF282828),
    indentGuide: Color(0xFF404040),
    indentGuideActive: Color(0xFF707070),
  );
}
