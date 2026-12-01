// A read-only code viewer built on the engine.
//
// Scope of this file, deliberately: **display only**. No IME, no keyboard, no
// editing. Decoration *backgrounds* are supported (the diff editor feeds them
// in); decoration APIs that need editing hooks arrive with the input phase.
//
// What it adds on top of `MonacoEditorView`:
//   * a line-number gutter (Monaco's `LineNumbersOverlay`), which the layer stack
//     does not cover because it lives in the margin, not the content;
//   * `text` + `languageId` as the public surface, so a caller never touches a
//     `Document`;
//   * optional line count capping, so a caller cannot accidentally hand it a
//     multi-megabyte string without noticing.
//
// Reference: `ViewLines` (content) + `Margin`/`LineNumbersOverlay` (gutter).

import 'package:flutter/gestures.dart' show PointerSignalEvent;
import 'package:flutter/services.dart'
    show HardwareKeyboard, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import 'lib_text_metrics.dart';
import 'editor_line_metrics.dart';
import 'editor_decoration.dart';
import 'editor_scroll_state.dart';
import 'bracket_pair_colorizer.dart';
import 'layers/background_layer.dart';
import 'monaco_editor_view.dart';
import 'syntax_highlighter.dart';
import '../textbuffer/folding_model.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'text_model.dart';
import 'view_model.dart';
import '../textbuffer/document.dart';

/// A read-only, scrollable code viewer.
///
/// Usage:
/// ```dart
/// const SemiCodeView(
///   text: 'void main() {\n  print("hi");\n}',
///   languageId: 'dart',
/// )
/// ```
class SemiCodeView extends StatefulWidget {
  const SemiCodeView({
    super.key,
    required this.text,
    this.languageId = 'plaintext',
    this.fontSize = 13,
    this.lineHeight,
    this.fontFamily,
    this.showLineNumbers = true,
    this.showIndentGuides = true,
    this.showCurrentLine = true,
    this.showScrollbars = true,
    this.scrollBeyondLastLine = true,
    this.bracketPairColorization = false,
    this.decorations = const <EditorDecoration>[],
    this.theme = SemiCodeTheme.vs,
    this.lineNumberPadding = 12,
    this.minGutterWidth = 40,
    this.scrollState,
    this.semanticLabel,
    this.mouseStyle = EditorMouseStyle.text,
    this.highlighter,
    this.folds = const <FoldingRegion>[],
    this.foldingModel,
    this.wrapColumn = 0,
    this.showCaret = true,
    this.initialCaret,
    this.onCaretChanged,
    this.onSelectionChanged,
  });

  /// The document text. Rendered verbatim; no re-indentation.
  final String text;

  /// Shown in the semantics label and reserved for tokenization.
  final String languageId;

  /// Font size in logical pixels.
  final double fontSize;

  /// `editor.lineHeight`: `0`/null selects the platform golden ratio.
  final double? lineHeight;

  /// `editor.fontFamily`; defaults to the platform monospace family.
  final String? fontFamily;

  final bool showLineNumbers;
  final bool showIndentGuides;
  final bool showCurrentLine;

  /// Whether the editor draws overlay scrollbars on its right and bottom edges.
  final bool showScrollbars;

  /// 1:1: `editor.scrollBeyondLastLine`。允许滚动超过最后一行，把文本滚到视口之外，
  /// 末行可到达顶部并在下方留白（Monaco 默认开启）。
  final bool scrollBeyondLastLine;

  /// 1:1: `editor.bracketPairColorization.enabled`。按嵌套深度给括号对着色
  /// （rainbow brackets）。默认关闭；示例页可开启。
  final bool bracketPairColorization;

  /// Decoration backgrounds painted under the glyphs (diff highlights, etc.).
  final List<EditorDecoration> decorations;

  final SemiCodeTheme theme;

  /// Space between the gutter and the code.
  final double lineNumberPadding;

  /// Gutter width floor, so 1-digit files do not look cramped.
  ///
  /// 1:1: `editor.lineNumbersMinChars`'s effect.
  final double minGutterWidth;

  /// External scroll state, for hosts that need to observe or drive scrolling.
  final EditorScrollState? scrollState;

  /// Accessibility label; defaults to `'${lineCount} lines of $languageId'`.
  final String? semanticLabel;

  /// Pointer style over the content.
  ///
  /// 1:1: `editor.mouseStyle`. Defaults to the I-beam a text field uses, which is
  /// what Monaco shows over its content.
  final EditorMouseStyle mouseStyle;

  /// Optional syntax highlighter.
  ///
  /// This widget does not build one: doing so needs a grammar, a theme and a regex
  /// engine, and a viewer that pulls in ~6k lines of tokenizer to render a log file
  /// would be the wrong default. A caller who wants highlighting creates a
  /// `SyntaxHighlighter` (see `textmate_code_theme.dart`) and passes it here.
  ///
  /// Ownership stays with the caller: the same highlighter may serve several views.
  /// When the text changes, the view invalidates it from the first line — an edit
  /// anywhere can change tokenization below it.
  final SyntaxHighlighter? highlighter;

  /// Collapsed fold regions, in **model** coordinates.
  ///
  /// A collapsed region keeps its first line visible and hides the rest, the way
  /// Monaco's folding does. Empty by default, so a caller pays nothing for the feature
  /// until it is used.
  ///
  /// These are static: a caller who edits the document should pass [foldingModel]
  /// instead, because a plain line range does not follow an insertion above it.
  final List<FoldingRegion> folds;

  /// A tracked folding model, which is the right choice when the document is editable.
  ///
  /// Takes precedence over [folds]: its regions are tracked decorations, so they move
  /// with the text instead of pointing at whatever line happens to be there now. The view
  /// re-reads it on every build, so collapsing a fold through the model is picked up
  /// without any explicit notification.
  final FoldingModel? foldingModel;

  /// Whether the viewer draws a caret.
  ///
  /// Monaco always draws one, focused or not, on a read-only editor; this defaults to
  /// true for the same reason. Hidden when [showCaret] is false, which is what a
  /// "plain text display" use wants.
  final bool showCaret;

  /// Initial caret position. Defaults to `(1, 1)`.
  final Position? initialCaret;

  /// Called when the user clicks to move the caret.
  ///
  /// The position is in **model** coordinates even when folding or wrapping is active, so
  /// a host can store it without knowing about the projection.
  final ValueChanged<Position>? onCaretChanged;

  /// Called when the selection changes: Shift+arrow, or a drag across text.
  ///
  /// The range is normalised and in model coordinates. Null means the selection collapsed.
  /// A host implements copy by reading this and calling `document.getValueInRange`.
  final ValueChanged<Range?>? onSelectionChanged;

  /// Wrap column in characters; `0` disables wrapping.
  ///
  /// Monaco derives this from the viewport width and the measured character width; a
  /// viewer is better served by an explicit value because its width is the caller's
  /// decision, not the document's.
  final int wrapColumn;

  @override
  State<SemiCodeView> createState() => _SemiCodeViewState();
}

class _SemiCodeViewState extends State<SemiCodeView> {
  late Document _document;
  late EditorLineMetrics _metrics;
  late TextStyle _textStyle;

  /// The caret, in model coordinates.
  late Position _caret;

  /// The selection handed to the view on the first build only.
  ///
  /// A separate field from [_caret] precisely so that moving the caret does not re-seed the
  /// view's selection. `null` after the first frame would also work, but keeping the initial
  /// value makes a hot reload of the host page behave the same as a fresh mount.
  Range? _seedSelection;

  /// The projection into view lines.
  ///
  /// Always created, even with no folds and no wrap: the identity projection is O(lines)
  /// and it keeps one code path. The viewport still has a cheaper model-space path for
  /// callers that pass no `SemiCodeView`.
  late ViewModel _viewModel;

  EditorScrollState? _ownedScroll;
  EditorScrollState get _scroll =>
      widget.scrollState ?? (_ownedScroll ??= EditorScrollState());

  /// 括号着色器；仅在 `bracketPairColorization` 开启时非空。
  BracketColorizer? _bracketColorizer;

  void _syncBracketColorizer() {
    if (widget.bracketPairColorization) {
      _bracketColorizer ??= BracketColorizer();
    } else {
      _bracketColorizer = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _caret = widget.initialCaret ?? const Position(1, 1);
    _seedSelection = Range(_caret.lineNumber, _caret.column,
        _caret.lineNumber, _caret.column);
    _syncBracketColorizer();
    _rebuildDocument();
  }

  @override
  void didUpdateWidget(SemiCodeView oldWidget) {
    super.didUpdateWidget(oldWidget);

    final bool textChanged = oldWidget.text != widget.text;
    final bool styleChanged = oldWidget.fontSize != widget.fontSize ||
        oldWidget.lineHeight != widget.lineHeight ||
        oldWidget.fontFamily != widget.fontFamily;

    if (textChanged) {
      // Dispose order matters: the view model listens to the document.
      _viewModel.dispose();
      _document.dispose();
      _rebuildDocument();
      // The document changed wholesale, so no cached line state is trustworthy.
      widget.highlighter?.invalidateAll();
      _bracketColorizer?.invalidateAll();
      // The view was seeded from the *old* document's coordinates. Re-seed it from the
      // clamped caret so a shrunken document does not leave the caret on a line that no
      // longer exists — the document-size check in `_clampCaret` is not enough on its own,
      // because the view keeps its own copy of the selection.
      _seedSelection = Range(_caret.lineNumber, _caret.column,
          _caret.lineNumber, _caret.column);
    } else if (styleChanged) {
      _measureMetrics();
    }

    if (oldWidget.initialCaret != widget.initialCaret &&
        widget.initialCaret != null) {
      _caret = widget.initialCaret!;
      _clampCaret();
      // An externally moved caret *does* re-seed: the host asked for it.
      _seedSelection = Range(_caret.lineNumber, _caret.column,
          _caret.lineNumber, _caret.column);
    }

    final bool projectionChanged = !_sameFolds(oldWidget.folds, widget.folds) ||
        oldWidget.wrapColumn != widget.wrapColumn ||
        !identical(oldWidget.foldingModel, widget.foldingModel);
    if (projectionChanged) _applyProjectionSettings();
    if (!identical(oldWidget.foldingModel, widget.foldingModel)) {
      _lastCollapsed = const <FoldingRegion>[];
    }

    if (!identical(oldWidget.scrollState, widget.scrollState)) {
      _ownedScroll?.dispose();
      _ownedScroll = null;
    }

    // The flag can be toggled at runtime; create or drop the colorizer accordingly.
    if (oldWidget.bracketPairColorization != widget.bracketPairColorization) {
      _syncBracketColorizer();
    }
  }

  @override
  void dispose() {
    _viewModel.dispose();
    _document.dispose();
    _ownedScroll?.dispose();
    super.dispose();
  }

  static bool _sameFolds(List<FoldingRegion> a, List<FoldingRegion> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _rebuildDocument() {
    _document = Document.create(widget.text);
    _measureMetrics();
    _rebuildViewModel();
    _clampCaret();
  }

  /// Keeps the caret inside the document after the text changed.
  ///
  /// A caret left at a line that no longer exists would be drawn off-screen and would
  /// report a position the model rejects, so it is clamped rather than trusted.
  void _clampCaret() {
    final int lineCount = _document.getLineCount();
    final int line = _caret.lineNumber.clamp(1, lineCount);
    final int column =
        _caret.column.clamp(1, _document.getLineMaxColumn(line));
    _caret = Position(line, column);
  }

  /// (Re)creates the view model for the current document.
  ///
  /// The previous one holds a content listener on the document it wrapped, so it must
  /// be disposed before its document — otherwise a stale listener fires on a disposed
  /// buffer.
  void _rebuildViewModel() {
    _viewModel = ViewModel(TextModel.wrap(_document));
    _applyProjectionSettings();
  }


  /// Pushes folding and wrapping settings into the view model.
  void _applyProjectionSettings() {
    // A tracked model wins over the static list: it is the only source that stays
    // correct across edits.
    final FoldingModel? model = widget.foldingModel;
    final Iterable<FoldingRegion> collapsed;
    if (model != null) {
      collapsed = model.collapsedRegions();
    } else {
      // The static list is documented as "collapsed regions", so its entries are taken
      // as collapsed regardless of the flag. That keeps `folds:` usable without the
      // caller having to write `isCollapsed: true` on every entry — and `FoldingRegion`
      // defaults the flag to false, so requiring it would be a trap.
      collapsed = <FoldingRegion>[
        for (final FoldingRegion r in widget.folds)
          FoldingRegion(
            startLine: r.startLine,
            endLine: r.endLine,
            isCollapsed: true,
          ),
      ];
    }
    _viewModel
      ..setCollapsedRegions(collapsed)
      ..setWrapColumn(widget.wrapColumn);
  }

  /// Moves the caret, reporting the model position to the host.
  void _onCaretMoved(Position position) {
    final int line = position.lineNumber.clamp(1, _document.getLineCount());
    final int column =
        position.column.clamp(1, _document.getLineMaxColumn(line));
    final Position next = Position(line, column);
    if (next == _caret) return;
    setState(() => _caret = next);
    widget.onCaretChanged?.call(next);
  }

  /// Re-reads the folding source, if any, and rebuilds the projection when it changed.
  ///
  /// Called on each build because a `FoldingModel` has no change notification for
  /// collapsed-state flips: they are view state it stores itself. Comparing the
  /// projection settings is cheap and keeps the widget from needing a subscription.
  void _syncFolding() {
    final FoldingModel? model = widget.foldingModel;
    if (model == null) return;
    final List<FoldingRegion> collapsed = model.collapsedRegions();
    if (_lastCollapsed.length == collapsed.length &&
        _sameFolds(_lastCollapsed, collapsed)) {
      return;
    }
    _lastCollapsed = collapsed;
    _applyProjectionSettings();
  }

  List<FoldingRegion> _lastCollapsed = const <FoldingRegion>[];

  void _measureMetrics() {
    // One font description, used for both rendering and measurement.
    //
    // These used to be written out twice and they disagreed: the rows rendered with
    // `fontFamily ?? 'monospace'` plus a monospace fallback list, while the measurement was
    // handed the raw `fontFamily` (often null) and no fallback — so it measured the ambient
    // proportional font. `charWidth` then described a different typeface than the glyphs, and
    // every `charWidth * column` the layers computed drifted from what was drawn: selection
    // rectangles came out short on the right and shifted on some words.
    final String family = widget.fontFamily ?? _defaultMonospaceFamily;
    final List<String>? fallback = widget.fontFamily == null
        ? _defaultMonospaceFallback
        : null;

    _textStyle = TextStyle(
      fontFamily: family,
      fontFamilyFallback: fallback,
      fontSize: widget.fontSize,
      height: 1.0,
      color: widget.theme.colors.foreground,
    );

    // The host must measure because only Flutter knows the font. A `TextPainter`
    // on a representative string is what Monaco's font-measurement pass does.
    final double charWidth = measureCharWidth(
      fontSize: widget.fontSize,
      fontFamily: family,
      fontFamilyFallback: fallback,
    );

    _metrics = EditorLineMetrics.resolve(
      fontSize: widget.fontSize,
      lineHeight: widget.lineHeight,
      measuredCharWidth: charWidth,
    );
  }

  /// 1:1: `EDITOR_FONT_DEFAULTS.fontFamily` — a monospace family is the point.
  static const String _defaultMonospaceFamily = 'monospace';

  /// Fallbacks in preference order, matching Monaco's default stack.
  static const List<String> _defaultMonospaceFallback =
      <String>['Menlo', 'Consolas', 'Courier New', 'monospace'];

  /// 1:1: `LineNumbersOverlay`'s digits-based width.
  ///
  /// `max(digits, lineNumbersMinChars) * maxDigitWidth + padding`.
  double _gutterWidth() {
    final int digits = _document.getLineCount().toString().length;
    // Same font description as the rows: the gutter is sized from digit advances, and a
    // mismatch would misalign the numbers against the text.
    final double perDigit = measureDigitWidth(
      fontSize: widget.fontSize,
      fontFamily: widget.fontFamily ?? _defaultMonospaceFamily,
      fontFamilyFallback:
          widget.fontFamily == null ? _defaultMonospaceFallback : null,
    );
    final double width = digits * perDigit + widget.lineNumberPadding * 2;
    return width < widget.minGutterWidth ? widget.minGutterWidth : width;
  }

  @override
  Widget build(BuildContext context) {
    // A tracked folding model can change without notifying (collapsed flags are its own
    // view state), so it is re-read here rather than subscribed to.
    _syncFolding();

    final double gutterWidth = _gutterWidth();

    return Semantics(
      label: widget.semanticLabel ??
          '${_document.getLineCount()} lines of ${widget.languageId}',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (widget.showLineNumbers)
            _LineNumberGutter(
              document: _document,
              metrics: _metrics,
              scroll: _scroll,
              width: gutterWidth,
              padding: widget.lineNumberPadding,
              colors: widget.theme.colors,
              textStyle: _textStyle,
            ),
          Expanded(
            child: MonacoEditorView(
              document: _document,
              metrics: _metrics,
              textStyle: _textStyle,
              colors: widget.theme.colors,
              scrollState: _scroll,
              showCurrentLine: widget.showCurrentLine,
              showIndentGuides: widget.showIndentGuides,
              showScrollbars: widget.showScrollbars,
              scrollBeyondLastLine: widget.scrollBeyondLastLine,
              // Read-only: taking focus would register the platform text-input
              // client and offer a keyboard for a document nobody can edit.
              focusable: true,
              mouseStyle: widget.mouseStyle,
              highlighter: widget.highlighter,
              bracketColorizer: _bracketColorizer,
              bracketColorPalette:
                  bracketPaletteFor(widget.theme.colors.background),
              decorations: widget.decorations,
              viewModel: _viewModel,
              // The viewer has no text input, so the caret must be drawn without
              // focus; blinking without focus would read as "this editor is active".
              showCaretWhenUnfocused: widget.showCaret,
              // The seed is only consulted on the first build (and when the host passes a
              // new `initialCaret`); the view owns the selection afterwards. Passing the
              // live caret here every frame would overwrite a drag on the next rebuild.
              selection: widget.showCaret ? _seedSelection : null,
              onCaretMoved: widget.showCaret ? _onCaretMoved : null,
              onSelectionChanged: widget.onSelectionChanged,
            ),
          ),
        ],
      ),
    );
  }
}

/// The line-number gutter.
///
/// Kept as its own widget because it scrolls with the content but is not part of
/// it: it repaints when the scroll offset changes and nothing else.
class _LineNumberGutter extends StatelessWidget {
  const _LineNumberGutter({
    required this.document,
    required this.metrics,
    required this.scroll,
    required this.width,
    required this.padding,
    required this.colors,
    required this.textStyle,
  });

  final Document document;
  final EditorLineMetrics metrics;
  final EditorScrollState scroll;
  final double width;
  final double padding;
  final EditorLayerColors colors;
  final TextStyle textStyle;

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
        child: Listener(
          onPointerSignal: (PointerSignalEvent event) {
            final Set<LogicalKeyboardKey> pressed =
                HardwareKeyboard.instance.logicalKeysPressed;
            final bool shift = pressed.contains(LogicalKeyboardKey.shiftLeft) ||
                pressed.contains(LogicalKeyboardKey.shiftRight);
            registerWheelScroll(event, scroll, shiftPressed: shift);
          },
          child: ListenableBuilder(
            // 行号区是 `MonacoEditorView` 的兄弟节点，滚动的 `setState` 只重建 view 自身，
            // 不会带着 gutter 一起重建 —— 所以这里必须自己监听 `scroll`，否则行号会一直
            // 停在首屏（滚动时文字走了，行号却不动）。
            listenable: scroll,
            builder: (BuildContext context, Widget? child) {
              return CustomPaint(
                key: const ValueKey<String>('editor-line-number-gutter'),
                painter: _GutterPainter(
                  document: document,
                  metrics: metrics,
                  scrollTop: scroll.scrollTop,
                  padding: padding,
                  color: colors.foreground.withValues(alpha: 0.55),
                  textStyle: textStyle.copyWith(
                      color: colors.foreground.withValues(alpha: 0.55)),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _GutterPainter extends CustomPainter {
  _GutterPainter({
    required this.document,
    required this.metrics,
    required this.scrollTop,
    required this.padding,
    required this.color,
    required this.textStyle,
  });

  final Document document;
  final EditorLineMetrics metrics;
  final double scrollTop;
  final double padding;
  final Color color;
  final TextStyle textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final ({int startLineNumber, int endLineNumber}) range =
        metrics.visibleRowRange(
      scrollTop: scrollTop,
      viewportHeight: size.height,
      totalLines: document.getLineCount(),
    );

    for (int line = range.startLineNumber; line <= range.endLineNumber; line++) {
      final String label = '$line';
      final TextPainter painter = TextPainter(
        text: TextSpan(text: label, style: textStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();

      final double top = metrics.rowTop(line) - scrollTop +
          (metrics.lineHeight - painter.height) / 2;
      // Right-align: Monaco's line numbers sit against the content edge.
      painter.paint(canvas, Offset(size.width - padding - painter.width, top));
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(_GutterPainter old) =>
      old.scrollTop != scrollTop ||
      old.document.getVersionId() != document.getVersionId() ||
      old.metrics.lineHeight != metrics.lineHeight ||
      old.color != color;
}

/// A code-view palette.
///
/// 1:1: the few theme colours the read-only viewer needs, resolved once so the
/// render path never touches a theme registry.
class SemiCodeTheme {
  const SemiCodeTheme({
    required this.colors,
  });

  /// Derives a palette from a TextMate theme's own background and foreground.
  ///
  /// The secondary colours (selection, current line, indent guides) are tints of the
  /// foreground over the background, which is what Monaco's generated themes do when a
  /// theme omits them. Polarity comes from the background's luminance, so a light
  /// grammar theme produces light chrome.
  factory SemiCodeTheme.fromColors(int background, int foreground) {
    final Color bg = Color(background);
    final Color fg = Color(foreground);
    final bool isDark = bg.computeLuminance() < 0.5;

    final Color selection =
        isDark ? const Color(0xFF264F78) : const Color(0xFFADD6FF);

    return SemiCodeTheme(
      colors: EditorLayerColors(
        background: bg,
        foreground: fg,
        selection: selection.withValues(alpha: 0.6),
        // 1:1: `editor.inactiveSelectionBackground` is the selection colour at
        // half opacity (`transparent(editorSelectionBackground, 0.5)`).
        inactiveSelection: selection.withValues(alpha: 0.3),
        currentLine:
            isDark ? const Color(0xFF282828) : const Color(0xFFF3F3F3),
        indentGuide: fg.withValues(alpha: isDark ? 0.16 : 0.20),
        indentGuideActive: fg.withValues(alpha: isDark ? 0.34 : 0.40),
      ),
    );
  }

  final EditorLayerColors colors;

  /// 1:1: `vs` — VSCode / Monaco's default light theme.
  ///
  /// Colours are the ones `src/vs/editor/standalone/common/themes.ts` sets,
  /// combined with the `vs` base defaults: `editor.background` `#FFFFFE`,
  /// `editor.selectionBackground` `#ADD6FF` and `editor.lineHighlightBackground`
  /// `#F3F3F3`. Selections paint *under* the glyphs, so the background is opaque.
  static const SemiCodeTheme vs = SemiCodeTheme(
    colors: EditorLayerColors(
      background: Color(0xFFFFFFFE),
      foreground: Color(0xFF000000),
      selection: Color(0xFFADD6FF),
      inactiveSelection: Color(0xFFE5EBF1),
      currentLine: Color(0xFFF3F3F3),
      indentGuide: Color(0xFFD3D3D3),
      indentGuideActive: Color(0xFF939393),
    ),
  );

  /// 1:1: `vs-dark` — Monaco's default dark theme.
  static const SemiCodeTheme vsDark = SemiCodeTheme(
    colors: EditorLayerColors(
      background: Color(0xFF1E1E1E),
      foreground: Color(0xFFD4D4D4),
      selection: Color(0xFF264F78),
      inactiveSelection: Color(0xFF3A3D41),
      currentLine: Color(0xFF282828),
      indentGuide: Color(0xFF404040),
      indentGuideActive: Color(0xFF707070),
    ),
  );

  /// Backwards-compatible alias for [vs].
  static const SemiCodeTheme light = vs;

  /// Backwards-compatible alias for [vsDark].
  static const SemiCodeTheme dark = vsDark;

  /// The built-in theme matching a [Brightness].
  static SemiCodeTheme of(Brightness brightness) =>
      brightness == Brightness.dark ? vsDark : vs;
}
