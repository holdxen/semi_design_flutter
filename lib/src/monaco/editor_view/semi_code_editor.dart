// The editable editor widget. M1 provides the controller-backed skeleton:
// selection, navigation commands, programmatic edits and undo/redo work;
// text input/IME/clipboard arrive in M2 and plug into the same controller.
//
// Public API follows docs/monaco_editor_api.md §3. Ownership rules:
//  * an external controller is never disposed by this widget;
//  * focusNode / scrollState are created and disposed only when omitted;
//  * the syntax highlighter is always owned by the caller.
import 'package:flutter/widgets.dart';

import '../controller/editor_options.dart';
import '../controller/monaco_editor_controller.dart';
import '../input/flutter_clipboard.dart';
import '../input/text_input_bridge.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import 'bracket_pair_colorizer.dart';
import 'editor_decoration.dart';
import 'editor_gutter.dart';
import 'editor_line_metrics.dart';
import 'editor_scroll_state.dart';
import 'lib_text_metrics.dart';
import 'monaco_editor_view.dart';
import 'semi_code_view.dart' show SemiCodeTheme;
import 'syntax_highlighter.dart';
import 'text_model.dart';
import 'view_model.dart';

class SemiCodeEditor extends StatefulWidget {
  const SemiCodeEditor({
    super.key,
    this.controller,
    this.text,
    this.languageId = 'plaintext',
    this.options,
    this.theme = SemiCodeTheme.vs,
    this.highlighter,
    this.focusNode,
    this.autofocus = false,
    this.scrollState,
    this.semanticLabel,
    this.onChanged,
    this.onSelectionChanged,
    this.onSelectionsChanged,
    this.onFocusChanged,
  }) : assert(
          controller == null || (text == null && options == null),
          'Pass either a controller or text/options to SemiCodeEditor, not both.',
        );

  /// External controller. When omitted the widget owns one built from [text],
  /// [languageId] and [options].
  final MonacoEditorController? controller;

  /// Initial/updated text for the internally owned controller.
  final String? text;

  final String languageId;

  /// Initial/updated options for the internally owned controller. With an
  /// external controller, edit `controller.options` instead.
  final MonacoEditorOptions? options;

  final SemiCodeTheme theme;

  /// Caller-owned syntax highlighter.
  final SyntaxHighlighter? highlighter;

  final FocusNode? focusNode;
  final bool autofocus;
  final EditorScrollState? scrollState;
  final String? semanticLabel;

  /// Called only for user-initiated edits (commands), not programmatic
  /// `controller.value` updates.
  final ValueChanged<String>? onChanged;

  /// Called when the primary selection changes.
  final ValueChanged<Selection>? onSelectionChanged;

  /// Called when any cursor in the selection collection changes.
  final ValueChanged<List<Selection>>? onSelectionsChanged;

  final ValueChanged<bool>? onFocusChanged;

  @override
  State<SemiCodeEditor> createState() => _SemiCodeEditorState();
}

class _SemiCodeEditorState extends State<SemiCodeEditor> {
  MonacoEditorController? _ownedController;
  MonacoEditorController get _controller =>
      widget.controller ?? _ownedController!;

  EditorScrollState? _ownedScroll;
  EditorScrollState get _scroll =>
      widget.scrollState ?? (_ownedScroll ??= EditorScrollState());

  FocusNode? _ownedFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownedFocus ??= FocusNode());

  late EditorLineMetrics _metrics;
  late TextStyle _textStyle;
  late ViewModel _viewModel;
  BracketColorizer? _bracketColorizer;
  EditorInputBridge? _inputBridge;

  List<Selection> _lastSelections = const <Selection>[];
  Selection? _lastPrimary;
  bool _hadFocus = false;

  static const String _defaultMonospaceFamily = 'monospace';
  static const List<String> _defaultMonospaceFallback =
      <String>['Menlo', 'Consolas', 'Courier New', 'monospace'];
  static const double _lineNumberPadding = 12;
  static const double _minGutterWidth = 40;

  MonacoEditorOptions get _options => _controller.options;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _ownedController = MonacoEditorController(
        text: widget.text ?? '',
        languageId: widget.languageId,
        options: widget.options ?? const MonacoEditorOptions(),
        clipboard: const FlutterMonacoClipboard(),
      );
    }
    _lastSelections = _controller.selections;
    _lastPrimary = _controller.primarySelection;
    _controller.addListener(_onControllerChanged);
    _focus.addListener(_onFocusChanged);
    _hadFocus = _focus.hasFocus;
    _measureMetrics();
    _syncBracketColorizer();
    _rebuildViewModel();
    _createInputBridge();
  }

  @override
  void didUpdateWidget(SemiCodeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool controllerChanged =
        !identical(oldWidget.controller, widget.controller);
    if (controllerChanged) {
      (oldWidget.controller ?? _ownedController)
          ?.removeListener(_onControllerChanged);
      if (oldWidget.controller == null && widget.controller != null) {
        // Moving from an owned controller to an external one: release ours.
        _ownedController?.dispose();
        _ownedController = null;
      } else if (oldWidget.controller != null && widget.controller == null) {
        // Moving from an external controller to an owned one.
        _ownedController = MonacoEditorController(
          text: widget.text ?? '',
          languageId: widget.languageId,
          options: widget.options ?? const MonacoEditorOptions(),
          clipboard: const FlutterMonacoClipboard(),
        );
      }
      _controller.addListener(_onControllerChanged);
      _lastSelections = _controller.selections;
      _lastPrimary = _controller.primarySelection;
      _viewModel.dispose();
      _rebuildViewModel();
    }

    if (!identical(oldWidget.focusNode, widget.focusNode)) {
      (oldWidget.focusNode ?? _ownedFocus)?.removeListener(_onFocusChanged);
      _focus.addListener(_onFocusChanged);
      _hadFocus = _focus.hasFocus;
    }
    if (!identical(oldWidget.scrollState, widget.scrollState)) {
      _ownedScroll?.dispose();
      _ownedScroll = null;
    }

    if (widget.controller == null) {
      final MonacoEditorController owned = _ownedController!;
      if (oldWidget.text != widget.text) {
        owned.value = widget.text ?? '';
      }
      if (oldWidget.languageId != widget.languageId) {
        owned.languageId = widget.languageId;
      }
      if (oldWidget.options != widget.options) {
        owned.options = widget.options ?? const MonacoEditorOptions();
      }
    }

    final MonacoEditorOptions previous = oldWidget.controller == null
        ? (oldWidget.options ?? const MonacoEditorOptions())
        : oldWidget.controller!.options;
    if (previous != _options || oldWidget.theme != widget.theme) {
      _measureMetrics();
      _syncBracketColorizer();
      _applyWrap();
    }
    if (controllerChanged) {
      _measureMetrics();
      _syncBracketColorizer();
      _applyWrap();
    }
    if (controllerChanged || !identical(oldWidget.focusNode, widget.focusNode)) {
      _createInputBridge();
    }
  }

  void _createInputBridge() {
    _inputBridge?.dispose();
    _inputBridge = EditorInputBridge(
      controller: _controller,
      focusNode: _focus,
      onCompositionChanged: () {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    _inputBridge?.dispose();
    _controller.removeListener(_onControllerChanged);
    _focus.removeListener(_onFocusChanged);
    _viewModel.dispose();
    _ownedController?.dispose();
    _ownedFocus?.dispose();
    _ownedScroll?.dispose();
    super.dispose();
  }

  void _measureMetrics() {
    final MonacoEditorOptions options = _options;
    final String family = options.fontFamily ?? _defaultMonospaceFamily;
    final List<String>? fallback =
        options.fontFamily == null ? _defaultMonospaceFallback : null;
    _textStyle = TextStyle(
      fontFamily: family,
      fontFamilyFallback: fallback,
      fontSize: options.fontSize,
      height: 1.0,
      letterSpacing: options.letterSpacing,
      color: widget.theme.colors.foreground,
    );
    final double charWidth = measureCharWidth(
      fontSize: options.fontSize,
      fontFamily: family,
      fontFamilyFallback: fallback,
    );
    _metrics = EditorLineMetrics.resolve(
      fontSize: options.fontSize,
      lineHeight: options.lineHeight == 0 ? null : options.lineHeight,
      measuredCharWidth: charWidth,
      letterSpacing: options.letterSpacing,
    );
  }

  void _syncBracketColorizer() {
    if (_options.bracketPairColorization) {
      _bracketColorizer ??= BracketColorizer();
    } else {
      _bracketColorizer = null;
    }
  }

  void _rebuildViewModel() {
    _viewModel = ViewModel(TextModel.wrap(_controller.model));
    _applyWrap();
  }

  void _applyWrap() {
    _viewModel.setWrapColumn(
      _options.wordWrap == MonacoWordWrap.off ? 0 : _options.wordWrapColumn,
    );
  }

  void _onFocusChanged() {
    if (_focus.hasFocus == _hadFocus) return;
    _hadFocus = _focus.hasFocus;
    widget.onFocusChanged?.call(_hadFocus);
  }

  void _onControllerChanged(MonacoEditorChange change) {
    if (!mounted) return;
    if (change.options) {
      _measureMetrics();
      _syncBracketColorizer();
      _applyWrap();
    }
    if (change.content && change.userInitiated) {
      widget.onChanged?.call(_controller.value);
    }
    if (change.selection || change.content) {
      final List<Selection> selections = _controller.selections;
      final Selection primary = _controller.primarySelection;
      final bool primaryChanged =
          _lastPrimary == null || !primary.equalsSelection(_lastPrimary!);
      final bool selectionsChanged =
          !Selection.selectionsArrEqual(_lastSelections, selections);
      _lastSelections = selections;
      _lastPrimary = primary;
      if (primaryChanged) widget.onSelectionChanged?.call(primary);
      if (selectionsChanged) widget.onSelectionsChanged?.call(selections);
    }
    if (change.content ||
        change.options ||
        change.language ||
        change.selection) {
      setState(() {});
    }
  }

  List<EditorDecoration> _composingDecorations() {
    final TextRange? composing = _inputBridge?.composingRange;
    if (composing == null || !composing.isValid || composing.isCollapsed) {
      return const <EditorDecoration>[];
    }
    final String text = _controller.value;
    final int length = text.length;
    final Position start =
        _controller.model.getPositionAt(composing.start.clamp(0, length));
    final Position end =
        _controller.model.getPositionAt(composing.end.clamp(0, length));
    return <EditorDecoration>[
      EditorDecoration.inline(
        range: Range(start.lineNumber, start.column, end.lineNumber, end.column),
        color: widget.theme.colors.selection.withValues(alpha: 0.5),
      ),
    ];
  }

  double _gutterWidth() {
    final MonacoEditorOptions options = _options;
    final int digits = _controller.model.getLineCount().toString().length;
    final double perDigit = measureDigitWidth(
      fontSize: options.fontSize,
      fontFamily: options.fontFamily ?? _defaultMonospaceFamily,
      fontFamilyFallback:
          options.fontFamily == null ? _defaultMonospaceFallback : null,
    );
    final double width = digits * perDigit + _lineNumberPadding * 2;
    return width < _minGutterWidth ? _minGutterWidth : width;
  }

  @override
  Widget build(BuildContext context) {
    final MonacoEditorOptions options = _options;
    final Document document = _controller.model;
    final double gutterWidth = _gutterWidth();
    return Semantics(
      label: widget.semanticLabel ??
          '${document.getLineCount()} lines of ${_controller.languageId}',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (options.lineNumbers)
            EditorLineNumberGutter(
              document: document,
              metrics: _metrics,
              scroll: _scroll,
              width: gutterWidth,
              padding: _lineNumberPadding,
              colors: widget.theme.colors,
              textStyle: _textStyle,
            ),
          Expanded(
            child: MonacoEditorView(
              document: document,
              controller: _controller,
              metrics: _metrics,
              textStyle: _textStyle,
              colors: widget.theme.colors,
              scrollState: _scroll,
              showCurrentLine: options.showCurrentLine,
              showIndentGuides: options.showIndentGuides,
              showScrollbars: options.showScrollbars,
              scrollBeyondLastLine: options.scrollBeyondLastLine,
              focusable: true,
              focusNode: _focus,
              autofocus: widget.autofocus,
              // The editable editor subscribes to controller events itself;
              // the view must not double-report selections to the host.
              highlighter: widget.highlighter,
              bracketColorizer: _bracketColorizer,
              bracketColorPalette:
                  bracketPaletteFor(widget.theme.colors.background),
              viewModel: _viewModel,
              decorations: _composingDecorations(),
              showCaretWhenUnfocused: false,
            ),
          ),
        ],
      ),
    );
  }
}
