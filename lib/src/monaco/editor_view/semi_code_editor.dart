// The editable editor widget. M1 provides the controller-backed skeleton:
// selection, navigation commands, programmatic edits and undo/redo work;
// text input/IME/clipboard arrive in M2 and plug into the same controller.
//
// Public API follows docs/monaco_editor_api.md §3. Ownership rules:
//  * an external controller is never disposed by this widget;
//  * focusNode / scrollState are created and disposed only when omitted;
//  * the syntax highlighter is always owned by the caller.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart'
    show
        InkWell,
        InputBorder,
        InputDecoration,
        Material,
        TextField,
        UnderlineInputBorder;
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyRepeatEvent, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../commands/keybinding.dart';
import '../controller/cursor_movement.dart';
import '../controller/editor_options.dart';
import '../controller/monaco_editor_controller.dart';
import '../find/find_controller.dart';
import '../input/flutter_keymap.dart';
import '../language/code_action.dart';
import '../language/code_lens.dart';
import '../language/color.dart';
import '../language/completion.dart';
import '../language/document_link.dart';
import '../language/document_symbol.dart';
import '../language/formatting.dart' show MonacoTextEdit;
import '../language/hover.dart';
import '../language/fuzzy_match.dart';
import '../language/inlay_hint.dart';
import '../language/inline_completion.dart';
import '../language/marker_service.dart';
import '../language/navigation.dart';
import '../language/rename.dart';
import '../language/workspace_symbol.dart';
import '../language/semantic_tokens.dart';
import '../language/signature_help.dart';
import '../language/snippet.dart';
import '../language/snippet_session.dart';
import '../standalone/monaco.dart' show Monaco;
import '../input/flutter_clipboard.dart';
import '../input/text_input_bridge.dart';
import '../textbuffer/document.dart';
import '../textbuffer/piece_tree_types.dart' show FindMatch;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import 'bracket_pair_colorizer.dart';
import 'bracket_matcher.dart';
import 'display_text.dart';
import 'editor_decoration.dart';
import 'editor_cursor_style.dart';
import 'editor_glyph_margin.dart';
import 'editor_gutter.dart';
import 'editor_inlay_hint.dart';
import 'editor_scrollbar.dart' show EditorRulerMarker;
import 'editor_line_metrics.dart';
import 'monaco_content_widget.dart';
import 'monaco_builtin_themes.dart' show MonacoThemes;
import 'monaco_markdown.dart';
import 'monaco_overlay_widget.dart';
import 'editor_minimap.dart';
import 'editor_scroll_state.dart';
import 'font_family.dart';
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
    this.theme,
    this.highlighter,
    this.focusNode,
    this.autofocus = false,
    this.scrollState,
    this.semanticLabel,
    this.onChanged,
    this.onSelectionChanged,
    this.onSelectionsChanged,
    this.onFocusChanged,
    this.glyphMarkers = const <EditorGlyphMarker>[],
    this.contentWidgets = const <MonacoContentWidget>[],
    this.overlayWidgets = const <MonacoOverlayWidget>[],
    this.markers,
    this.monaco,
    this.hoverService,
    this.completionService,
    this.signatureHelpService,
    this.documentSymbolService,
    this.definitionService,
    this.referenceService,
    this.codeActionService,
    this.renameService,
    this.onOpenLocation,
    this.workspaceSymbolService,
    this.inlineCompletionService,
    this.documentLinkService,
    this.onOpenLink,
    this.inlayHintService,
    this.documentColorService,
    this.codeLensService,
    this.onCodeLensCommand,
    this.semanticTokensService,
    this.extraKeybindings = const <KeybindingRule>[],
    this.decorations = const <EditorDecoration>[],
    this.collapsedRegions = const <FoldingRegion>[],
    this.foldingRegions = const <FoldingRegion>[],
    this.revealLine,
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

  final SemiCodeTheme? theme;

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

  /// Markers drawn in the glyph margin when `options.glyphMargin` is true.
  final List<EditorGlyphMarker> glyphMarkers;

  /// Host-supplied widgets anchored at model positions (M6).
  final List<MonacoContentWidget> contentWidgets;

  /// Host-supplied widgets fixed to the viewport (M6).
  final List<MonacoOverlayWidget> overlayWidgets;

  /// Optional marker service; its markers are drawn as underlines and overview
  /// marks for this editor's model (M7).
  final MarkerService? markers;

  /// Standalone facade supplying global commands, keybindings and markers.
  /// An explicit [markers] service takes priority over its marker service.
  final Monaco? monaco;

  /// Optional hover service; results are shown in a small overlay (M7).
  final HoverService? hoverService;

  /// Optional completion service; a basic suggest list is shown while typing (M8).
  final CompletionService? completionService;

  /// Optional signature-help service; a basic signature overlay is shown (M8).
  final SignatureHelpService? signatureHelpService;

  /// Optional document-symbol service; Ctrl/Cmd+Shift+O opens a symbol picker (M9).
  final DocumentSymbolService? documentSymbolService;

  /// Optional definition service; F12 opens a definition picker (M9).
  final DefinitionService? definitionService;

  /// Optional reference service; Shift+F12 opens a reference picker (M9).
  final ReferenceService? referenceService;

  /// Optional code-action service; Ctrl/Cmd+. opens a code-action picker (M9).
  final CodeActionService? codeActionService;

  /// Optional rename service; F2 opens a rename input (M9).
  final RenameService? renameService;

  /// Called for a definition/reference location that carries another URI; the
  /// host is responsible for opening it (M9).
  final ValueChanged<MonacoLocation>? onOpenLocation;

  /// Optional workspace-symbol service; Ctrl/Cmd+T opens a picker (M9).
  final WorkspaceSymbolService? workspaceSymbolService;

  /// Optional inline-completion service; ghost text is shown at the caret (M10).
  final InlineCompletionService? inlineCompletionService;

  /// Optional document-link service; links are drawn as underlines (M10).
  final DocumentLinkService? documentLinkService;

  /// Called when a link is Ctrl/Cmd+clicked (M10).
  final ValueChanged<String>? onOpenLink;

  /// Optional inlay-hint service; hints are drawn inline (M10).
  final InlayHintService? inlayHintService;

  /// Optional document-color service; colors are drawn as underlines (M10).
  final DocumentColorService? documentColorService;

  /// Optional code-lens service; lenses are drawn at line starts (M10).
  final CodeLensService? codeLensService;

  /// Called when a code lens is clicked; the host resolves the command id.
  final ValueChanged<MonacoCommand>? onCodeLensCommand;

  /// Optional semantic-token service; tokens are drawn as coloured underlines (M10).
  final SemanticTokensService? semanticTokensService;

  /// Extra keybinding rules merged with the platform defaults.
  final List<KeybindingRule> extraKeybindings;

  /// Optional host decorations merged with built-in markers/find/links.
  final List<EditorDecoration> decorations;

  /// Host-provided collapsed fold regions (e.g. editable diff hiding unchanged lines).
  final List<FoldingRegion> collapsedRegions;

  /// All foldable regions (collapsed or expanded) for gutter fold controls.
  /// When empty, [collapsedRegions] is used as the region list.
  final List<FoldingRegion> foldingRegions;

  /// Model line the editor should scroll minimally into view when it changes.
  ///
  /// Used by the editable diff's hunk navigation; hosts normally drive scrolling
  /// through the controller selection instead.
  final int? revealLine;

  @override
  State<SemiCodeEditor> createState() => _SemiCodeEditorState();
}

class _SemiCodeEditorState extends State<SemiCodeEditor> {
  Monaco get _monaco => widget.monaco ?? Monaco.instance;
  MarkerService get _markerService => widget.markers ?? _monaco.markers;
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
  FindController? _findController;
  final TextEditingController _findSearchController = TextEditingController();
  final TextEditingController _findReplaceController = TextEditingController();
  final FocusNode _findFocus = FocusNode();
  final FocusNode _replaceFocus = FocusNode();
  bool _findVisible = false;
  bool _findReplaceVisible = false;
  bool _findMatchCase = false;
  bool _findWholeWord = false;
  bool _findRegex = false;
  bool _findInSelection = false;
  List<Range> _findSelectionSeeds = const <Range>[];
  final List<String> _findHistory = <String>[];
  int _findHistoryIndex = -1;
  final List<String> _replaceHistory = <String>[];
  int _replaceHistoryIndex = -1;
  Offset? _contextMenuPosition;
  int _contextMenuIndex = 0;
  Timer? _hoverTimer;
  Timer? _hoverHideTimer;
  Position? _hoverPosition;
  MonacoHover? _hover;
  bool _hoverPointerOver = false;
  int _hoverRequest = 0;
  int _hoveredLinkIndex = -1;
  Timer? _suggestTimer;
  CompletionList? _suggestList;
  int _suggestIndex = 0;
  bool _suggestVisible = false;
  int _suggestRequest = 0;
  String _suggestBaseValue = '';
  bool _acceptingSuggest = false;
  final ScrollController _suggestScrollController = ScrollController();
  bool _suppressSuggest = false;
  Timer? _signatureTimer;
  SignatureHelp? _signatureHelp;
  Position? _signaturePosition;
  int _signatureRequest = 0;
  SnippetSession? _snippetSession;
  bool _symbolPickerVisible = false;
  List<({DocumentSymbol symbol, String? container})> _symbolEntries =
      const <({DocumentSymbol symbol, String? container})>[];
  final TextEditingController _symbolFilterController = TextEditingController();
  final FocusNode _symbolFilterFocus = FocusNode();
  int _symbolIndex = 0;
  int _symbolRequest = 0;
  bool _locationPickerVisible = false;
  List<MonacoLocation> _locations = const <MonacoLocation>[];
  String _locationEmptyMessage = '未找到结果';
  int _locationIndex = 0;
  int _locationRequest = 0;
  String _locationPickerTitle = '定义';
  bool _codeActionPickerVisible = false;
  List<CodeAction> _codeActions = const <CodeAction>[];
  int _codeActionIndex = 0;
  int _codeActionRequest = 0;
  bool _renameVisible = false;
  final TextEditingController _renameController = TextEditingController();
  final FocusNode _renameFocus = FocusNode();
  int _renameRequest = 0;
  String? _renameError;
  String? _renamePreview;
  String _renameOriginalName = '';
  Position? _renamePosition;
  Timer? _renamePreviewTimer;
  int _renamePreviewRequest = 0;
  bool _workspaceQueryVisible = false;
  final TextEditingController _workspaceQueryController =
      TextEditingController();
  final FocusNode _workspaceQueryFocus = FocusNode();
  int _workspaceQueryRequest = 0;
  List<WorkspaceSymbol> _workspaceSymbols = const <WorkspaceSymbol>[];
  int _workspaceSymbolIndex = 0;
  Timer? _inlineTimer;
  MonacoInlineCompletion? _inlineCompletion;
  int _inlineRequest = 0;
  bool _suppressInline = false;
  String _inlineBaseValue = '';
  Timer? _linkTimer;
  List<MonacoDocumentLink> _documentLinks = const <MonacoDocumentLink>[];
  int _linkRequest = 0;
  Timer? _inlayTimer;
  List<MonacoInlayHint> _inlayHints = const <MonacoInlayHint>[];
  int _inlayRequest = 0;
  Timer? _colorTimer;
  List<MonacoColorInformation> _documentColors =
      const <MonacoColorInformation>[];
  int _colorRequest = 0;
  Timer? _lensTimer;
  List<MonacoCodeLens> _codeLenses = const <MonacoCodeLens>[];
  int _lensRequest = 0;
  Timer? _semanticTimer;
  List<SemanticToken> _semanticTokens = const <SemanticToken>[];
  int _semanticRequest = 0;
  bool _gotoLineVisible = false;
  final TextEditingController _gotoLineController = TextEditingController();
  final FocusNode _gotoLineFocus = FocusNode();

  List<Selection> _lastSelections = const <Selection>[];
  Selection? _lastPrimary;
  bool _hadFocus = false;
  List<FoldingRegion> _foldingRegions = const <FoldingRegion>[];

  /// lineDecorationsWidth (10) + folding controls (16).
  static const double _lineNumberPadding = 26;
  static const int _lineNumbersMinChars = 5;
  static const double _minGutterWidth = 40;

  MonacoEditorOptions get _options => _controller.options;

  SemiCodeTheme get _theme =>
      widget.theme ?? MonacoThemes.currentTheme.semiTheme;

  Color get _widgetBackground => _theme.color(
    'editorWidget.background',
    fallback: _theme.colors.background,
  );

  Color get _menuBackground =>
      _theme.color('menu.background', fallback: _widgetBackground);

  Color get _selectedWidgetBackground => _theme.color(
    'list.activeSelectionBackground',
    fallback: _theme.colors.selection,
  );

  Color get _widgetBorder => _theme.color(
    'editorWidget.border',
    fallback: _theme.colors.foreground.withValues(alpha: 0.2),
  );

  Color get _suggestBackground => _theme.color(
    'editorSuggestWidget.background',
    fallback: _widgetBackground,
  );

  Color get _suggestBorder =>
      _theme.color('editorSuggestWidget.border', fallback: _widgetBorder);

  Color get _suggestSelectedBackground => _theme.color(
    'editorSuggestWidget.selectedBackground',
    fallback: _selectedWidgetBackground,
  );

  Color get _suggestSelectedForeground => _theme.color(
    'editorSuggestWidget.selectedForeground',
    fallback: _theme.colors.foreground,
  );

  Color get _hoverBackground =>
      _theme.color('editorHoverWidget.background', fallback: _widgetBackground);

  Color get _hoverBorder =>
      _theme.color('editorHoverWidget.border', fallback: _widgetBorder);

  Color get _hoverForeground => _theme.color(
    'editorHoverWidget.foreground',
    fallback: _theme.colors.foreground,
  );

  Color get _menuBorder => _theme.color('menu.border', fallback: _widgetBorder);

  Color get _menuSelectedBackground => _theme.color(
    'menu.selectionBackground',
    fallback: _selectedWidgetBackground,
  );

  Color get _menuSelectedForeground => _theme.color(
    'menu.selectionForeground',
    fallback: _theme.colors.foreground,
  );

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _ownedController = MonacoEditorController(
        text: widget.text ?? '',
        languageId: widget.languageId,
        options: widget.options ?? MonacoEditorOptions(),
        clipboard: const FlutterMonacoClipboard(),
      );
    }
    _lastSelections = _controller.selections;
    _lastPrimary = _controller.primarySelection;
    _suggestBaseValue = _controller.value;
    _controller.addListener(_onControllerChanged);
    _monaco.attachEditor(_controller);
    _monaco.keybindingRevision.addListener(_onGlobalKeybindingsChanged);
    MonacoThemes.current.addListener(_onGlobalThemeChanged);
    _focus.addListener(_onFocusChanged);
    _scroll.addListener(_onScrollForHover);
    _hadFocus = _focus.hasFocus;
    _foldingRegions = widget.foldingRegions.isNotEmpty
        ? widget.foldingRegions
        : widget.collapsedRegions;
    _measureMetrics();
    _syncBracketColorizer();
    _rebuildViewModel();
    _createInputBridge();
    _createFindController();
    _markerService.addListener(_onMarkersChanged);
    _renameFocus.onKeyEvent = (FocusNode node, KeyEvent event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        _closeRename();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
    _workspaceQueryFocus.onKeyEvent = (FocusNode node, KeyEvent event) {
      if (event is KeyDownEvent) {
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _closeWorkspaceQuery();
          return KeyEventResult.handled;
        }
        if (_workspaceSymbols.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.arrowDown) {
          setState(() {
            _workspaceSymbolIndex =
                (_workspaceSymbolIndex + 1) % _workspaceSymbols.length;
          });
          return KeyEventResult.handled;
        }
        if (_workspaceSymbols.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.arrowUp) {
          setState(() {
            _workspaceSymbolIndex =
                (_workspaceSymbolIndex - 1 + _workspaceSymbols.length) %
                _workspaceSymbols.length;
          });
          return KeyEventResult.handled;
        }
        if (_workspaceSymbols.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.enter) {
          _acceptWorkspaceSymbol(
            _workspaceSymbols[_workspaceSymbolIndex.clamp(
              0,
              _workspaceSymbols.length - 1,
            )],
          );
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    };
    _symbolFilterFocus.onKeyEvent = (FocusNode node, KeyEvent event) {
      if (event is KeyDownEvent) {
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _hideSymbolPicker();
          _focus.requestFocus();
          return KeyEventResult.handled;
        }
        final List<({DocumentSymbol symbol, String? container})> visible =
            _visibleSymbols();
        if (visible.isEmpty) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          setState(() {
            _symbolIndex = (_symbolIndex + 1) % visible.length;
          });
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          setState(() {
            _symbolIndex = (_symbolIndex - 1 + visible.length) % visible.length;
          });
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter) {
          _acceptSymbol(
            visible[_symbolIndex.clamp(0, visible.length - 1)].symbol,
          );
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    };
    _scheduleDocumentLinks();
    _scheduleInlayHints();
    _scheduleDocumentColors();
    _scheduleCodeLenses();
    _scheduleSemanticTokens();
  }

  @override
  void didUpdateWidget(SemiCodeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool controllerChanged = !identical(
      oldWidget.controller,
      widget.controller,
    );
    final bool monacoChanged = !identical(oldWidget.monaco, widget.monaco);
    final Monaco oldMonaco = oldWidget.monaco ?? Monaco.instance;
    final MonacoEditorController? previousController =
        oldWidget.controller ?? _ownedController;
    if (controllerChanged) {
      _findController?.dispose();
      _findController = null;
      (oldWidget.controller ?? _ownedController)?.removeListener(
        _onControllerChanged,
      );
      (oldWidget.controller ?? _ownedController)?.attachViewModel(null);
      if (previousController != null) {
        oldMonaco.detachEditor(previousController);
      }
      if (oldWidget.controller == null && widget.controller != null) {
        // Moving from an owned controller to an external one: release ours.
        _ownedController?.dispose();
        _ownedController = null;
      } else if (oldWidget.controller != null && widget.controller == null) {
        // Moving from an external controller to an owned one.
        _ownedController = MonacoEditorController(
          text: widget.text ?? '',
          languageId: widget.languageId,
          options: widget.options ?? MonacoEditorOptions(),
          clipboard: const FlutterMonacoClipboard(),
        );
      }
      _controller.addListener(_onControllerChanged);
      _monaco.attachEditor(_controller);
      _lastSelections = _controller.selections;
      _lastPrimary = _controller.primarySelection;
      _viewModel.dispose();
      _rebuildViewModel();
    }

    if (monacoChanged && !controllerChanged && previousController != null) {
      oldMonaco.detachEditor(previousController);
      _monaco.attachEditor(previousController);
    }
    if (monacoChanged) {
      oldMonaco.keybindingRevision.removeListener(_onGlobalKeybindingsChanged);
      _monaco.keybindingRevision.addListener(_onGlobalKeybindingsChanged);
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
        owned.options = widget.options ?? MonacoEditorOptions();
      }
    }

    final MonacoEditorOptions previous = oldWidget.controller == null
        ? (oldWidget.options ?? MonacoEditorOptions())
        : oldWidget.controller!.options;
    if (previous != _options || oldWidget.theme != _theme) {
      _measureMetrics();
      _syncBracketColorizer();
      _applyWrap();
      _createInputBridge();
      if (previous.folding != _options.folding) {
        _viewModel.setCollapsedRegions(
          _options.folding
              ? _foldingRegions.where(
                  (FoldingRegion region) => region.isCollapsed,
                )
              : const <FoldingRegion>[],
        );
      }
    }
    if (controllerChanged) {
      _measureMetrics();
      _syncBracketColorizer();
      _applyWrap();
    }
    if (controllerChanged ||
        !identical(oldWidget.focusNode, widget.focusNode)) {
      _createInputBridge();
    }
    if (controllerChanged) {
      _createFindController();
    }
    final MarkerService oldMarkerService =
        oldWidget.markers ?? (oldWidget.monaco ?? Monaco.instance).markers;
    if (!identical(oldMarkerService, _markerService)) {
      oldMarkerService.removeListener(_onMarkersChanged);
      _markerService.addListener(_onMarkersChanged);
      setState(() {});
    }
    final bool foldingChanged = !_sameFoldingRegions(
      oldWidget.foldingRegions,
      widget.foldingRegions,
    );
    final bool collapsedChanged = !_sameFoldingRegions(
      oldWidget.collapsedRegions,
      widget.collapsedRegions,
    );
    if (foldingChanged && widget.foldingRegions.isNotEmpty) {
      _foldingRegions = widget.foldingRegions;
    } else if (collapsedChanged) {
      if (widget.foldingRegions.isEmpty) {
        _foldingRegions = widget.collapsedRegions;
      } else {
        final Set<int> collapsedStarts = <int>{
          for (final FoldingRegion region in widget.collapsedRegions)
            if (region.isCollapsed) region.startLine,
        };
        _foldingRegions = <FoldingRegion>[
          for (final FoldingRegion region in _foldingRegions)
            FoldingRegion(
              startLine: region.startLine,
              endLine: region.endLine,
              isCollapsed: collapsedStarts.contains(region.startLine),
            ),
        ];
      }
    }
    if (foldingChanged || collapsedChanged) {
      _viewModel.setCollapsedRegions(
        _foldingRegions.where((FoldingRegion region) => region.isCollapsed),
      );
      setState(() {});
    }
    if (widget.revealLine != null &&
        widget.revealLine != oldWidget.revealLine) {
      final int viewLine = _viewModel
          .modelToViewLine(widget.revealLine!, 1)
          .clamp(1, math.max(1, _viewModel.viewLineCount));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scroll.revealLineMinimal(viewLine, _metrics);
      });
    }
  }

  bool _sameFoldingRegions(List<FoldingRegion> a, List<FoldingRegion> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _onMarkersChanged() {
    if (mounted) setState(() {});
  }

  void _createFindController() {
    _findController = FindController(
      _controller,
      options: FindOptions(
        searchString: _findSearchController.text,
        replaceString: _findReplaceController.text,
        matchCase: _findMatchCase,
        wholeWord: _findWholeWord,
        regex: _findRegex,
      ),
      loop: _options.find.loop,
    )..addListener(_onFindChanged);
  }

  void _createInputBridge() {
    _inputBridge?.dispose();
    _inputBridge = null;
    if (_options.domReadOnly) return;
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
    _hoverTimer?.cancel();
    _hoverHideTimer?.cancel();
    _scroll.removeListener(_onScrollForHover);
    _suggestTimer?.cancel();
    _suggestScrollController.dispose();
    _signatureTimer?.cancel();
    _snippetSession?.dispose();
    _markerService.removeListener(_onMarkersChanged);
    _inputBridge?.dispose();
    _findController?.dispose();
    _findSearchController.dispose();
    _findReplaceController.dispose();
    _findFocus.dispose();
    _replaceFocus.dispose();
    _gotoLineController.dispose();
    _gotoLineFocus.dispose();
    _renameController.dispose();
    _renameFocus.dispose();
    _renamePreviewTimer?.cancel();
    _workspaceQueryController.dispose();
    _workspaceQueryFocus.dispose();
    _symbolFilterController.dispose();
    _symbolFilterFocus.dispose();
    _inlineTimer?.cancel();
    _linkTimer?.cancel();
    _inlayTimer?.cancel();
    _colorTimer?.cancel();
    _lensTimer?.cancel();
    _semanticTimer?.cancel();
    _controller.removeListener(_onControllerChanged);
    _monaco.detachEditor(_controller);
    _monaco.keybindingRevision.removeListener(_onGlobalKeybindingsChanged);
    MonacoThemes.current.removeListener(_onGlobalThemeChanged);
    _focus.removeListener(_onFocusChanged);
    _controller.attachViewModel(null);
    _viewModel.dispose();
    _ownedController?.dispose();
    _ownedFocus?.dispose();
    _ownedScroll?.dispose();
    super.dispose();
  }

  EditorCursorStyle _editorCursorStyle(MonacoCursorStyle style) {
    switch (style) {
      case MonacoCursorStyle.line:
        return EditorCursorStyle.line;
      case MonacoCursorStyle.block:
        return EditorCursorStyle.block;
      case MonacoCursorStyle.underline:
        return EditorCursorStyle.underline;
      case MonacoCursorStyle.lineThin:
        return EditorCursorStyle.lineThin;
      case MonacoCursorStyle.blockOutline:
        return EditorCursorStyle.blockOutline;
      case MonacoCursorStyle.underlineThin:
        return EditorCursorStyle.underlineThin;
    }
  }

  EditorCursorBlinking _editorCursorBlinking(MonacoCursorBlinking blinking) {
    switch (blinking) {
      case MonacoCursorBlinking.hidden:
        return EditorCursorBlinking.hidden;
      case MonacoCursorBlinking.blink:
        return EditorCursorBlinking.blink;
      case MonacoCursorBlinking.smooth:
        return EditorCursorBlinking.smooth;
      case MonacoCursorBlinking.phase:
        return EditorCursorBlinking.phase;
      case MonacoCursorBlinking.expand:
        return EditorCursorBlinking.expand;
      case MonacoCursorBlinking.solid:
        return EditorCursorBlinking.solid;
    }
  }

  void _measureMetrics() {
    final MonacoEditorOptions options = _options;
    final double zoomMultiplier = 1 + options.zoomLevel * 0.1;
    final double effectiveFontSize = options.fontSize * zoomMultiplier;
    final ({String family, List<String> fallback}) resolved =
        resolveMonacoFontFamily(options.fontFamily);
    final String family = resolved.family;
    final List<String>? fallback = resolved.fallback.isEmpty
        ? null
        : resolved.fallback;
    final double charWidth = measureCharWidth(
      fontSize: effectiveFontSize,
      fontFamily: family,
      fontFamilyFallback: fallback,
      letterSpacing: options.letterSpacing,
    );
    _metrics = EditorLineMetrics.resolve(
      fontSize: options.fontSize,
      lineHeight: options.lineHeight == 0 ? null : options.lineHeight,
      measuredCharWidth: charWidth,
      letterSpacing: options.letterSpacing,
      zoomLevelMultiplier: zoomMultiplier,
      paddingTop: options.paddingTop,
      paddingBottom: options.paddingBottom,
    );
    _textStyle = TextStyle(
      fontFamily: family,
      fontFamilyFallback: fallback,
      fontSize: effectiveFontSize,
      // CSS line-height semantics: the line box is `lineHeight`, and the font
      // content area is centred inside it by half-leading.
      height: _metrics.lineHeight / effectiveFontSize,
      letterSpacing: options.letterSpacing,
      color: _theme.colors.foreground,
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
    _viewModel.setCollapsedRegions(
      _foldingRegions.where((FoldingRegion region) => region.isCollapsed),
    );
    _applyWrap();
    _controller.attachViewModel(_viewModel);
  }

  void _applyWrap() {
    _viewModel.setTabSize(_controller.tabSize);
    _viewModel.setWrappingIndent(_options.wrappingIndent);
    _viewModel.setWrapColumn(
      _options.wordWrap == MonacoWordWrap.off ? 0 : _options.wordWrapColumn,
    );
  }

  void _toggleFold(FoldingRegion region) {
    final List<FoldingRegion> next = <FoldingRegion>[
      for (final FoldingRegion fold in _foldingRegions)
        if (fold.startLine == region.startLine &&
            fold.endLine == region.endLine)
          FoldingRegion(
            startLine: fold.startLine,
            endLine: fold.endLine,
            isCollapsed: !fold.isCollapsed,
          )
        else
          fold,
    ];
    setState(() => _foldingRegions = next);
    _viewModel.setCollapsedRegions(
      next.where((FoldingRegion fold) => fold.isCollapsed),
    );
  }

  Widget _buildFoldControls({
    required double glyphWidth,
    required double gutterWidth,
  }) {
    if (!_options.folding ||
        _options.showFoldingControls == MonacoShowFoldingControls.never) {
      return const SizedBox.shrink();
    }
    final int limit = _options.foldingMaximumRegions <= 0
        ? 0
        : _options.foldingMaximumRegions;
    final List<FoldingRegion> folds = _foldingRegions
        .where((FoldingRegion region) => region.isFoldable)
        .take(limit)
        .toList();
    if (folds.isEmpty) return const SizedBox.shrink();
    return Positioned.fill(
      child: ListenableBuilder(
        listenable: _scroll,
        builder: (BuildContext context, Widget? child) {
          final int viewCount = _viewModel.viewLineCount;
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: <Widget>[
              for (final FoldingRegion fold in folds)
                () {
                  final int viewLine = _viewModel.modelToViewLine(
                    fold.startLine,
                    1,
                  );
                  if (viewLine < 1 || viewLine > viewCount) {
                    return const SizedBox.shrink();
                  }
                  final double top =
                      _metrics.rowTop(viewLine) - _scroll.scrollTop;
                  if (top < -_metrics.lineHeight ||
                      top > _scroll.viewportHeight) {
                    return const SizedBox.shrink();
                  }
                  return Positioned(
                    left: glyphWidth + gutterWidth - 16,
                    top: top,
                    width: 16,
                    height: _metrics.lineHeight,
                    child: GestureDetector(
                      key: ValueKey<String>(
                        'monaco-fold-toggle-${fold.startLine}',
                      ),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _toggleFold(fold),
                      child: Center(
                        child: Text(
                          fold.isCollapsed ? '▸' : '▾',
                          style: TextStyle(
                            color: _theme.colors.foreground.withValues(
                              alpha: 0.55,
                            ),
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                  );
                }(),
            ],
          );
        },
      ),
    );
  }

  /// `wordWrap: on` wraps at the viewport width and `bounded` takes the
  /// smaller of the viewport and `wordWrapColumn` (Monaco's
  /// `isViewportWrapping` / `wrappingColumn` split).
  void _syncViewportWrapWidth(double width) {
    final MonacoEditorOptions options = _options;
    if (options.wordWrap != MonacoWordWrap.on &&
        options.wordWrap != MonacoWordWrap.bounded) {
      return;
    }
    if (width <= 0 || _metrics.charWidth <= 0) return;
    final int fit = math.max(1, (width / _metrics.charWidth).floor());
    final int target = options.wordWrap == MonacoWordWrap.bounded
        ? math.min(fit, options.wordWrapColumn)
        : fit;
    if (target == _viewModel.wrapColumn) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _viewModel.setWrapColumn(target);
      setState(() {});
    });
  }

  void _onFocusChanged() {
    if (_focus.hasFocus == _hadFocus) return;
    _hadFocus = _focus.hasFocus;
    if (!_hadFocus && mounted) {
      // 1:1: the editor hides suggest / signature help / inline completion /
      // rename / hover / context menu when it loses text focus.
      _hideSuggest();
      _hideSignatureHelp();
      _hideInlineCompletion();
      // Rename owns its own text field and intentionally takes focus away
      // from the editor. Wait until the focus manager has resolved that move;
      // only close the widget if focus really left both the editor and rename
      // input (for example, the user clicked elsewhere).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !_focus.hasFocus &&
            !_renameFocus.hasFocus &&
            _renameVisible) {
          _closeRenameInternal(restoreFocus: false);
        }
      });
      _hideHover();
      _closeContextMenu();
    }
    widget.onFocusChanged?.call(_hadFocus);
  }

  void _handleGutterLineTap(int lineNumber, {bool extend = false}) {
    final int lineCount = _controller.model.getLineCount();
    final int line = lineNumber.clamp(1, lineCount);
    final Position start = Position(line, 1);
    final Position end = line < lineCount
        ? Position(line + 1, 1)
        : Position(line, _controller.model.getLineMaxColumn(line));
    if (extend) {
      final Selection primary = _controller.primarySelection;
      final Position anchor = primary.getStartPosition();
      _controller.setSelections(<Selection>[
        Selection(anchor.lineNumber, anchor.column, end.lineNumber, end.column),
      ]);
    } else {
      _controller.setSelections(<Selection>[
        Selection(start.lineNumber, start.column, end.lineNumber, end.column),
      ]);
    }
  }

  void _onGlobalThemeChanged() {
    if (widget.theme != null || !mounted) return;
    _measureMetrics();
    setState(() {});
  }

  void _onGlobalKeybindingsChanged() {
    if (mounted) setState(() {});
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
      final bool selectionsChanged = !Selection.selectionsArrEqual(
        _lastSelections,
        selections,
      );
      _lastSelections = selections;
      _lastPrimary = primary;
      if (primaryChanged) widget.onSelectionChanged?.call(primary);
      if (selectionsChanged) widget.onSelectionsChanged?.call(selections);
      if (change.selection &&
          !change.content &&
          _findVisible &&
          _findInSelection) {
        _syncFindScopeFromSelections();
      }
    }
    if (change.content) {
      final String previous = _suggestBaseValue;
      final String current = _controller.value;
      _suggestBaseValue = current;
      if (!_suppressSuggest) {
        final String inserted = _insertedText(previous, current);
        bool accepted = false;
        if (_suggestVisible &&
            _suggestList != null &&
            !_acceptingSuggest &&
            change.userInitiated) {
          accepted = _maybeAcceptOnCommitCharacter(inserted);
        }
        if (!accepted) {
          _scheduleSuggest(
            inserted: inserted,
            userInitiated: change.userInitiated,
          );
        }
        if (change.userInitiated) _scheduleSignatureHelp();
      }
    } else if (change.selection && !change.content) {
      _hideSuggest();
      _hideSignatureHelp();
    }
    if (change.content && !_suppressInline) {
      if (!_consumeInlineGhostOnTyping()) {
        _hideInlineCompletion();
        _scheduleInlineCompletion();
      }
    } else if (change.selection && !change.content) {
      _hideInlineCompletion();
    }
    if (change.content) {
      _scheduleDocumentLinks();
      _scheduleInlayHints();
      _scheduleDocumentColors();
      _scheduleCodeLenses();
      _scheduleSemanticTokens();
    }
    if (change.content ||
        change.options ||
        change.language ||
        change.selection) {
      setState(() {});
    }
  }

  List<EditorDecoration> _decorations() {
    final List<EditorDecoration> decorations = <EditorDecoration>[
      ...widget.decorations,
    ];
    final TextRange? composing = _inputBridge?.composingRange;
    if (composing != null &&
        composing.isValid &&
        !composing.isCollapsed &&
        !(_inputBridge?.isDeferredComposition ?? false)) {
      final String text = _controller.value;
      final int length = text.length;
      final Position start = _controller.model.getPositionAt(
        composing.start.clamp(0, length),
      );
      final Position end = _controller.model.getPositionAt(
        composing.end.clamp(0, length),
      );
      decorations.add(
        EditorDecoration.inline(
          range: Range(
            start.lineNumber,
            start.column,
            end.lineNumber,
            end.column,
          ),
          color: _theme.colors.selection.withValues(alpha: 0.5),
        ),
      );
    }
    final ({Position open, Position close})? bracket = findMatchingBrackets(
      _controller.model,
      _controller.primarySelection.getPosition(),
    );
    if (bracket != null &&
        _options.matchBrackets != MonacoMatchBrackets.never) {
      final Color matchBackground = _theme.color(
        'editorBracketMatch.background',
        fallback: const Color(0x1A006400),
      );
      final Color matchBorder = _theme.color(
        'editorBracketMatch.border',
        fallback: const Color(0xFFB9B9B9),
      );
      for (final Position bracketPosition in <Position>[
        bracket.open,
        bracket.close,
      ]) {
        decorations.add(
          EditorDecoration.bracketMatch(
            range: Range(
              bracketPosition.lineNumber,
              bracketPosition.column,
              bracketPosition.lineNumber,
              bracketPosition.column + 1,
            ),
            color: matchBackground,
            borderColor: matchBorder,
          ),
        );
      }
    }
    for (final MarkerData marker in _markerService.markersFor(
      _controller.model,
    )) {
      decorations.add(
        EditorDecoration.underline(
          range: marker.range,
          color: _markerColor(marker.severity),
        ),
      );
    }
    if (_options.colorDecorators) {
      for (final MonacoColorInformation info in _documentColors) {
        decorations.add(
          EditorDecoration.underline(
            range: info.range,
            color: Color(info.color.argb),
          ),
        );
      }
    }
    for (int i = 0; i < _documentLinks.length && _options.links; i++) {
      final MonacoDocumentLink link = _documentLinks[i];
      final Color linkColor = _theme.color(
        'editorLink.activeForeground',
        fallback: const Color(0xFF4DA3FF),
      );
      decorations.add(
        EditorDecoration.underline(range: link.range, color: linkColor),
      );
      if (i == _hoveredLinkIndex) {
        decorations.add(
          EditorDecoration.inline(
            range: link.range,
            color: linkColor.withValues(alpha: 0.14),
          ),
        );
      }
    }
    final FindController? find = _findController;
    if (_findVisible && find != null && find.matches.isNotEmpty) {
      final int current = find.currentIndex;
      const int limit = 1000;
      for (int i = 0; i < find.matches.length && i < limit; i++) {
        final FindMatch match = find.matches[i];
        if (match.range.startLineNumber == match.range.endLineNumber &&
            match.range.startColumn == match.range.endColumn) {
          continue;
        }
        final bool isCurrent = i == current;
        final int? background =
            _theme.themeColors[isCurrent
                ? 'editor.findMatchBackground'
                : 'editor.findMatchHighlightBackground'];
        final int? border =
            _theme.themeColors[isCurrent
                ? 'editor.findMatchBorder'
                : 'editor.findMatchHighlightBorder'] ??
            _theme.themeColors['editor.findMatchBorder'];
        if (background == null && border != null) {
          // High-contrast themes only define the border (`editor.findMatchBorder`).
          decorations.add(
            EditorDecoration.bracketMatch(
              range: match.range,
              color: const Color(0x00000000),
              borderColor: Color(border),
            ),
          );
        } else if (background != null && border != null) {
          decorations.add(
            EditorDecoration.bracketMatch(
              range: match.range,
              color: Color(background),
              borderColor: Color(border),
            ),
          );
        } else {
          decorations.add(
            EditorDecoration.inline(
              range: match.range,
              color: Color(background ?? (isCurrent ? 0x99FFB74D : 0x55FFD54F)),
            ),
          );
        }
      }
    }
    return decorations;
  }

  Color _markerColor(MarkerSeverity severity) {
    switch (severity) {
      case MarkerSeverity.error:
        return _theme.color(
          'editorError.foreground',
          fallback: const Color(0xFFE51400),
        );
      case MarkerSeverity.warning:
        return _theme.color(
          'editorWarning.foreground',
          fallback: const Color(0xFFBF8803),
        );
      case MarkerSeverity.info:
        return _theme.color(
          'editorInfo.foreground',
          fallback: const Color(0xFF1A85FF),
        );
      case MarkerSeverity.hint:
        return _theme.color(
          'editorHint.foreground',
          fallback: const Color(0xFF6A9955),
        );
    }
  }

  /// Overview-ruler marker colors (`editorOverviewRuler.*Foreground`), which
  /// are distinct from the inline diagnostic colors used by [_markerColor].
  Color _overviewMarkerColor(MarkerSeverity severity) {
    switch (severity) {
      case MarkerSeverity.error:
        return _theme.color(
          'editorOverviewRuler.errorForeground',
          fallback: const Color(0xB2FF1212),
        );
      case MarkerSeverity.warning:
        return _theme.color(
          'editorOverviewRuler.warningForeground',
          fallback: const Color(0xFFBF8803),
        );
      case MarkerSeverity.info:
        return _theme.color(
          'editorOverviewRuler.infoForeground',
          fallback: const Color(0xFF0063D3),
        );
      case MarkerSeverity.hint:
        return _theme.color(
          'editorOverviewRuler.infoForeground',
          fallback: const Color(0xFF0063D3),
        );
    }
  }

  List<EditorRulerMarker> _rulerMarkers() {
    final List<EditorRulerMarker> result = <EditorRulerMarker>[];
    final int lineCount = _controller.model.getLineCount();
    if (lineCount <= 0) return result;
    double fractionForLine(int modelLine) {
      final int viewLine = _viewModel
          .modelToViewLine(modelLine, 1)
          .clamp(1, math.max(1, _viewModel.viewLineCount));
      final double contentHeight = _scroll.contentHeight > 0
          ? _scroll.contentHeight
          : _metrics.contentHeight(_viewModel.viewLineCount);
      if (contentHeight <= 0) return 0;
      return ((_metrics.rowTop(viewLine) + _metrics.lineHeight / 2) /
              contentHeight)
          .clamp(0.0, 1.0);
    }

    for (final MarkerData marker in _markerService.markersFor(
      _controller.model,
    )) {
      result.add(
        EditorRulerMarker(
          fraction: fractionForLine(marker.range.startLineNumber),
          color: _overviewMarkerColor(marker.severity),
        ),
      );
    }
    final FindController? find = _findController;
    if (_findVisible && find != null && find.matches.isNotEmpty) {
      final int current = find.currentIndex;
      for (int i = 0; i < find.matches.length && i < 1000; i++) {
        final int line = find.matches[i].range.startLineNumber;
        result.add(
          EditorRulerMarker(
            fraction: fractionForLine(line),
            color: i == current
                ? _theme.color(
                    'editorOverviewRuler.findMatchForeground',
                    fallback: const Color(0xCCFFB74D),
                  )
                : _theme.color(
                    'editorOverviewRuler.findMatchForeground',
                    fallback: const Color(0x88FFD54F),
                  ),
          ),
        );
      }
    }
    return result;
  }

  void _onFindChanged() {
    if (!mounted || !_findVisible) return;
    final FindMatch? match = _findController?.currentMatch;
    if (match != null) _revealMatch(match);
    setState(() {});
  }

  void _revealMatch(FindMatch match) {
    final int viewLine = _viewModel.modelToViewLine(
      match.range.startLineNumber,
      match.range.startColumn,
    );
    _scroll.revealLineMinimal(viewLine, _metrics);
  }

  void _syncFindScopeFromSelections() {
    final List<Range> ranges = <Range>[
      for (final Selection selection in _controller.selections)
        if (!selection.getRange().isEmptyRange()) selection.getRange(),
    ];
    if (ranges.isEmpty) return;
    final FindMatch? current = _findController?.currentMatch;
    if (ranges.length == 1 &&
        current != null &&
        current.range == ranges.first) {
      return;
    }
    _findController?.setSearchScopes(ranges);
  }

  void _openFind({bool focusReplace = false}) {
    final bool wasVisible = _findVisible;
    String seed = '';
    final Selection selection = _controller.primarySelection;
    final List<Range> selectionRanges = <Range>[
      for (final Selection s in _controller.selections)
        if (!s.getRange().isEmptyRange()) s.getRange(),
    ];
    final int start = _controller.model.getOffsetAt(
      selection.startLineNumber,
      selection.startColumn,
    );
    final int end = _controller.model.getOffsetAt(
      selection.endLineNumber,
      selection.endColumn,
    );
    final MonacoSeedSearchStringFromSelection seedMode =
        _options.find.seedSearchStringFromSelection;
    if (seedMode != MonacoSeedSearchStringFromSelection.never &&
        start != end &&
        (seedMode == MonacoSeedSearchStringFromSelection.always ||
            _controller.selections.length == 1)) {
      final String selected = _controller.value.substring(start, end);
      if (!selected.contains('\n')) seed = selected;
    }
    if (seed.isEmpty &&
        seedMode == MonacoSeedSearchStringFromSelection.always &&
        start == end) {
      final Position caret = selection.getPosition();
      PositionRange? word = wordRangeAt(
        _controller.model,
        caret,
        wordSeparators: _options.wordSeparators,
      );
      if (word == null && caret.column > 1) {
        word = wordRangeAt(
          _controller.model,
          Position(caret.lineNumber, caret.column - 1),
          wordSeparators: _options.wordSeparators,
        );
      }
      if (word != null) {
        final String candidate = _controller.model.getValueInRange(
          Range(
            word.start.lineNumber,
            word.start.column,
            word.end.lineNumber,
            word.end.column,
          ),
        );
        if (!candidate.contains('\n')) seed = candidate;
      }
    }
    setState(() {
      _findVisible = true;
      _findReplaceVisible = focusReplace || (wasVisible && _findReplaceVisible);
      _findSelectionSeeds = selectionRanges;
      if (seed.isNotEmpty) {
        _findSearchController.value = TextEditingValue(
          text: seed,
          selection: TextSelection(baseOffset: 0, extentOffset: seed.length),
        );
      }
    });
    _applyFindOptions(selectFirst: seed.isNotEmpty);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      (focusReplace ? _replaceFocus : _findFocus).requestFocus();
    });
  }

  void _toggleFindInSelection() {
    if (_findInSelection) {
      setState(() {
        _findInSelection = false;
      });
      _findController?.setSearchScopes(null);
      _applyFindOptions(selectFirst: true);
      return;
    }
    List<Range> ranges = <Range>[
      for (final Selection selection in _controller.selections)
        if (!selection.getRange().isEmptyRange()) selection.getRange(),
    ];
    final FindMatch? match = _findController?.currentMatch;
    if (_findSelectionSeeds.isNotEmpty &&
        ranges.length == 1 &&
        match != null &&
        match.range == ranges.first) {
      ranges = List<Range>.of(_findSelectionSeeds);
    }
    if (ranges.isEmpty) return;
    setState(() {
      _findInSelection = true;
    });
    _findController?.setSearchScopes(ranges);
    _applyFindOptions(selectFirst: true);
  }

  void _closeFind() {
    if (!_findVisible) return;
    setState(() {
      _findVisible = false;
      _findReplaceVisible = false;
      _findInSelection = false;
      _findSelectionSeeds = const <Range>[];
    });
    _findController?.setSearchScopes(null);
    _findFocus.unfocus();
    _focus.requestFocus();
  }

  void _applyFindOptions({required bool selectFirst}) {
    final FindController? find = _findController;
    if (find == null) return;
    find.loop = _options.find.loop;
    find.updateOptions(
      FindOptions(
        searchString: _findSearchController.text,
        replaceString: _findReplaceController.text,
        matchCase: _findMatchCase,
        wholeWord: _findWholeWord,
        regex: _findRegex,
      ),
    );
    if (selectFirst && _findVisible && _findSearchController.text.isNotEmpty) {
      find.findNext();
    }
  }

  void _findNext() {
    _rememberFind();
    _applyFindOptions(selectFirst: false);
    _findController?.findNext();
  }

  void _findPrevious() {
    _rememberFind();
    _applyFindOptions(selectFirst: false);
    _findController?.findPrevious();
  }

  void _replaceCurrent() {
    _rememberFind();
    _rememberReplace();
    final FindController? find = _findController;
    if (find == null) return;
    find.setReplaceString(_findReplaceController.text);
    if (find.currentIndex < 0) find.findNext();
    find.replace();
  }

  void _replaceAll() {
    _rememberFind();
    _rememberReplace();
    final FindController? find = _findController;
    if (find == null) return;
    find.setReplaceString(_findReplaceController.text);
    find.replaceAll();
  }

  void _rememberFind() {
    final String text = _findSearchController.text;
    if (text.isEmpty) return;
    if (_findHistory.isEmpty || _findHistory.last != text) {
      _findHistory.add(text);
      if (_findHistory.length > 20) _findHistory.removeAt(0);
    }
    _findHistoryIndex = _findHistory.length - 1;
  }

  void _rememberReplace() {
    final String text = _findReplaceController.text;
    if (text.isEmpty) return;
    if (_replaceHistory.isEmpty || _replaceHistory.last != text) {
      _replaceHistory.add(text);
      if (_replaceHistory.length > 20) _replaceHistory.removeAt(0);
    }
    _replaceHistoryIndex = _replaceHistory.length - 1;
  }

  void _cycleReplaceHistory() {
    if (_replaceHistory.isEmpty) return;
    int next;
    if (_replaceHistoryIndex < 0) {
      next = _replaceHistory.length - 1;
    } else {
      next =
          (_replaceHistoryIndex - 1 + _replaceHistory.length) %
          _replaceHistory.length;
    }
    _replaceHistoryIndex = next;
    final String value = _replaceHistory[next];
    _findReplaceController.value = TextEditingValue(
      text: value,
      selection: TextSelection(baseOffset: 0, extentOffset: value.length),
    );
    _findController?.setReplaceString(value);
  }

  void _selectAllMatches() {
    final FindController? find = _findController;
    if (find == null || find.matches.isEmpty) return;
    _controller.setSelections(<Selection>[
      for (final FindMatch match in find.matches)
        Selection(
          match.range.startLineNumber,
          match.range.startColumn,
          match.range.endLineNumber,
          match.range.endColumn,
        ),
    ]);
  }

  void _cycleFindHistory() {
    if (_findHistory.isEmpty) return;
    int next;
    if (_findHistoryIndex < 0) {
      next = _findHistory.length - 1;
      if (_findHistory[next] == _findSearchController.text &&
          _findHistory.length > 1) {
        next--;
      }
    } else {
      next =
          (_findHistoryIndex - 1 + _findHistory.length) % _findHistory.length;
    }
    _findHistoryIndex = next;
    final String text = _findHistory[next];
    _findSearchController.value = TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    _applyFindOptions(selectFirst: true);
  }

  void _onSearchSubmitted(String _) {
    _rememberFind();
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final bool alt =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    if (alt) {
      _selectAllMatches();
      return;
    }
    if (shift) {
      _findPrevious();
    } else {
      _findNext();
    }
  }

  void _onReplaceSubmitted(String _) {
    _rememberReplace();
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool alt =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    final bool ctrl =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final bool meta =
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
    if (alt && (ctrl || meta)) {
      _replaceAll();
      return;
    }
    _replaceCurrent();
  }

  Position? _modelPositionAtLocal(Offset local) {
    if (_metrics.charWidth <= 0) return null;
    final int totalRows = _viewModel.viewLineCount;
    if (totalRows <= 0) return null;
    final int row = _metrics
        .rowAtContentY(_scroll.scrollTop + local.dy)
        .clamp(1, totalRows);
    final ViewLine line = _viewModel.getLine(row);
    final int tabSize = _controller.tabSize;
    final int maxDisplay =
        line.indent +
        visualColumnForRawIndex(line.content, line.content.length, tabSize);
    final int display = ((local.dx + _scroll.scrollLeft) / _metrics.charWidth)
        .floor()
        .clamp(0, maxDisplay);
    final int rawIndex = rawIndexForVisualColumn(
      line.content,
      (display - line.indent).clamp(0, maxDisplay),
      tabSize,
    );
    return _viewModel.viewToModelPosition(Position(row, rawIndex + 1));
  }

  bool _positionInSelections(Position position) {
    final int offset = _controller.model.getOffsetAt(
      position.lineNumber,
      position.column,
    );
    for (final Selection selection in _controller.selections) {
      final int start = _controller.model.getOffsetAt(
        selection.startLineNumber,
        selection.startColumn,
      );
      final int end = _controller.model.getOffsetAt(
        selection.endLineNumber,
        selection.endColumn,
      );
      if (offset >= start && offset <= end) return true;
    }
    return false;
  }

  bool _positionInRange(Range range, Position position) {
    final int offset = _controller.model.getOffsetAt(
      position.lineNumber,
      position.column,
    );
    final int start = _controller.model.getOffsetAt(
      range.startLineNumber,
      range.startColumn,
    );
    final int end = _controller.model.getOffsetAt(
      range.endLineNumber,
      range.endColumn,
    );
    return offset >= start && offset <= end;
  }

  void _showContextMenu(Offset position) {
    final Position? target = _modelPositionAtLocal(position);
    if (target != null && !_positionInSelections(target)) {
      _controller.setSelections(<Selection>[Selection.collapsed(target)]);
    }
    setState(() {
      _contextMenuPosition = position;
      _contextMenuIndex = 0;
    });
  }

  void _openContextMenuAtCaret() {
    final Position caret = _controller.primarySelection.getPosition();
    final Position viewPosition = _viewModel.modelToViewPosition(caret);
    final double left =
        (viewPosition.column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    final double top =
        _metrics.rowTop(viewPosition.lineNumber) - _scroll.scrollTop;
    _showContextMenu(
      Offset(left.clamp(0, double.infinity), top.clamp(0, double.infinity)),
    );
  }

  void _closeContextMenu() {
    if (_contextMenuPosition == null) return;
    setState(() {
      _contextMenuPosition = null;
      _contextMenuIndex = 0;
    });
  }

  List<({String label, String? shortcut, bool enabled, VoidCallback onTap})>
  _contextMenuItems() {
    final bool readOnly = _controller.readOnly;
    return <
      ({String label, String? shortcut, bool enabled, VoidCallback onTap})
    >[
      (
        label: '撤销',
        shortcut: 'Ctrl+Z',
        enabled: _controller.canUndo,
        onTap: () => _controller.executeCommand('undo'),
      ),
      (
        label: '重做',
        shortcut: 'Ctrl+Shift+Z',
        enabled: _controller.canRedo,
        onTap: () => _controller.executeCommand('redo'),
      ),
      (
        label: '剪切',
        shortcut: 'Ctrl+X',
        enabled: !readOnly,
        onTap: () =>
            _controller.executeCommand('editor.action.clipboardCutAction'),
      ),
      (
        label: '复制',
        shortcut: 'Ctrl+C',
        enabled: true,
        onTap: () =>
            _controller.executeCommand('editor.action.clipboardCopyAction'),
      ),
      (
        label: '粘贴',
        shortcut: 'Ctrl+V',
        enabled: !readOnly,
        onTap: () =>
            _controller.executeCommand('editor.action.clipboardPasteAction'),
      ),
      (
        label: '全选',
        shortcut: 'Ctrl+A',
        enabled: true,
        onTap: () => _controller.executeCommand('editor.action.selectAll'),
      ),
      if (widget.definitionService != null)
        (
          label: '转到定义',
          shortcut: 'F12',
          enabled: true,
          onTap: () => unawaited(_openDefinitionPicker()),
        ),
      if (widget.renameService != null)
        (
          label: '重命名符号',
          shortcut: 'F2',
          enabled: !readOnly,
          onTap: _openRename,
        ),
    ];
  }

  Widget _contextMenuItem(
    ({String label, String? shortcut, bool enabled, VoidCallback onTap}) item,
    int index,
  ) {
    final Color fg = _theme.colors.foreground;
    final bool active = index == _contextMenuIndex;
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    return Semantics(
      button: true,
      excludeSemantics: true,
      enabled: item.enabled,
      label: item.label,
      child: InkWell(
        canRequestFocus: item.enabled,
        focusColor: focusColor.withValues(alpha: 0.25),
        hoverColor: fg.withValues(alpha: 0.08),
        onTap: item.enabled
            ? () {
                item.onTap();
                _closeContextMenu();
              }
            : null,
        child: Container(
          height: 28,
          color: active ? _menuSelectedBackground : null,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  item.label,
                  style: TextStyle(
                    color: active
                        ? _menuSelectedForeground.withValues(
                            alpha: item.enabled ? 1 : 0.32,
                          )
                        : fg.withValues(alpha: item.enabled ? 0.88 : 0.32),
                    fontSize: 12,
                  ),
                ),
              ),
              if (item.shortcut != null)
                Text(
                  item.shortcut!,
                  style: TextStyle(
                    color: fg.withValues(alpha: item.enabled ? 0.45 : 0.2),
                    fontSize: 11,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContextMenu() {
    final List<
      ({String label, String? shortcut, bool enabled, VoidCallback onTap})
    >
    items = _contextMenuItems();
    return Material(
      color: _menuBackground,
      elevation: 4,
      child: Container(
        key: const ValueKey<String>('monaco-context-menu'),
        width: 196,
        decoration: BoxDecoration(
          border: Border.all(color: _menuBorder),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (int i = 0; i < items.length; i++) ...<Widget>[
              if (i == 2 || i == 5)
                Container(
                  height: 1,
                  color: _theme.colors.foreground.withValues(alpha: 0.12),
                ),
              _contextMenuItem(items[i], i),
            ],
          ],
        ),
      ),
    );
  }

  Widget _positionedContextMenu() {
    final Offset? position = _contextMenuPosition;
    if (position == null) return const SizedBox.shrink();
    final double menuHeight = _contextMenuItems().length * 28.0 + 10;
    final double viewportWidth = _scroll.viewportWidth;
    final double viewportHeight = _scroll.viewportHeight;
    final double left = position.dx.clamp(0, math.max(0, viewportWidth - 196));
    final double top = position.dy.clamp(
      0,
      math.max(0, viewportHeight - menuHeight),
    );
    return Positioned(left: left, top: top, child: _buildContextMenu());
  }

  Future<void> _openRename() async {
    final RenameService? service = widget.renameService;
    if (service == null) return;
    final int request = ++_renameRequest;
    final Selection selection = _controller.primarySelection;
    final Position position = selection.getPosition();
    RenamePrepareResult? prepared;
    try {
      prepared = await service.prepareRename(
        controller: _controller,
        position: position,
      );
    } catch (_) {
      prepared = null;
    }
    if (!mounted || request != _renameRequest) return;
    String prefill = '';
    String? error = prepared?.rejectReason;
    if (error == null) {
      final Range? preparedRange = prepared?.range;
      if (prepared?.placeholder != null && prepared!.placeholder!.isNotEmpty) {
        prefill = prepared.placeholder!;
      } else if (preparedRange != null) {
        prefill = _controller.model.getValueInRange(preparedRange);
      } else {
        final Range selectionRange = selection.getRange();
        if (!selectionRange.isEmptyRange()) {
          prefill = _controller.model.getValueInRange(selectionRange);
        } else {
          PositionRange? word = wordRangeAt(_controller.model, position);
          final String wordText = word == null
              ? ''
              : _controller.model.getValueInRange(
                  Range(
                    word.start.lineNumber,
                    word.start.column,
                    word.end.lineNumber,
                    word.end.column,
                  ),
                );
          if ((word == null || wordText.trim().isEmpty) &&
              position.column > 1) {
            word = wordRangeAt(
              _controller.model,
              Position(position.lineNumber, position.column - 1),
            );
          }
          if (word != null) {
            prefill = _controller.model.getValueInRange(
              Range(
                word.start.lineNumber,
                word.start.column,
                word.end.lineNumber,
                word.end.column,
              ),
            );
          }
        }
      }
    }
    _renamePreviewTimer?.cancel();
    setState(() {
      _renameVisible = true;
      _renameError = error;
      _renamePreview = null;
      _renameOriginalName = prefill;
      _renamePosition = position;
      _renameController.value = TextEditingValue(
        text: prefill,
        selection: TextSelection(baseOffset: 0, extentOffset: prefill.length),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _renameFocus.requestFocus();
      _renameController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _renameController.text.length,
      );
    });
  }

  void _closeRename() => _closeRenameInternal(restoreFocus: true);

  void _closeRenameInternal({required bool restoreFocus}) {
    _renamePreviewTimer?.cancel();
    _renamePreviewRequest++;
    _renameRequest++;
    if (!_renameVisible) return;
    setState(() {
      _renameVisible = false;
      _renameError = null;
      _renamePreview = null;
      _renameOriginalName = '';
      _renamePosition = null;
    });
    _renameFocus.unfocus();
    if (restoreFocus) _focus.requestFocus();
  }

  void _scheduleRenamePreview(String value) {
    _renamePreviewTimer?.cancel();
    final String name = value.trim();
    if (name.isEmpty || name == _renameOriginalName) {
      setState(() => _renamePreview = null);
      return;
    }
    _renamePreviewTimer = Timer(const Duration(milliseconds: 150), () async {
      final RenameService? service = widget.renameService;
      final Position? position = _renamePosition;
      if (service == null || position == null) return;
      final int request = ++_renamePreviewRequest;
      final List<MonacoTextEdit>? edits = await service.provideRename(
        controller: _controller,
        position: position,
        newName: name,
      );
      if (!mounted ||
          request != _renamePreviewRequest ||
          _renameController.text.trim() != name) {
        return;
      }
      setState(() {
        _renamePreview = edits == null || edits.isEmpty
            ? '无可用重命名'
            : '将修改 ${edits.length} 处';
        if (edits != null && edits.isNotEmpty) _renameError = null;
      });
    });
  }

  Future<void> _submitRename(String newName) async {
    final RenameService? service = widget.renameService;
    final String name = newName.trim();
    if (service == null) {
      _closeRename();
      return;
    }
    if (name.isEmpty) {
      setState(() => _renameError = '名称不能为空');
      return;
    }
    if (name == _renameOriginalName) {
      setState(() => _renameError = '新名称与原名称相同');
      return;
    }
    final int request = ++_renameRequest;
    final Position position =
        _renamePosition ?? _controller.primarySelection.getPosition();
    final List<MonacoTextEdit>? edits = await service.provideRename(
      controller: _controller,
      position: position,
      newName: name,
    );
    if (!mounted || request != _renameRequest) return;
    if (edits == null || edits.isEmpty) {
      setState(() => _renameError = '无法重命名');
      return;
    }
    _controller.executeCommand('editor.action.applyTextEdits', edits);
    _closeRename();
  }

  Widget _buildRenameBar() {
    final Color fg = _theme.colors.foreground;
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '重命名',
      child: Material(
        color: _widgetBackground,
        elevation: 3,
        child: Container(
          width: 300,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            border: Border.all(color: _widgetBorder),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    '重命名',
                    style: TextStyle(
                      color: fg.withValues(alpha: 0.65),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('monaco-rename-input'),
                      controller: _renameController,
                      focusNode: _renameFocus,
                      style: TextStyle(color: fg, fontSize: 12),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: UnderlineInputBorder(
                          borderSide: BorderSide(
                            color: fg.withValues(alpha: 0.15),
                          ),
                        ),
                        focusedBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: focusColor, width: 1.5),
                        ),
                        hintText: '新名称',
                        hintStyle: TextStyle(
                          color: fg.withValues(alpha: 0.4),
                          fontSize: 12,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 5,
                        ),
                      ),
                      onChanged: _scheduleRenamePreview,
                      onSubmitted: _submitRename,
                    ),
                  ),
                ],
              ),
              if (_renameError != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      _renameError!,
                      key: const ValueKey<String>('monaco-rename-error'),
                      style: TextStyle(
                        color: _theme.color(
                          'editorError.foreground',
                          fallback: const Color(0xFFE51400),
                        ),
                        fontSize: 11,
                      ),
                    ),
                  ),
                )
              else if (_renamePreview != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      _renamePreview!,
                      key: const ValueKey<String>('monaco-rename-preview'),
                      style: TextStyle(
                        color: fg.withValues(alpha: 0.6),
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _openGotoLine() {
    setState(() {
      _gotoLineVisible = true;
      final int line = _controller.primarySelection.getPosition().lineNumber;
      _gotoLineController.value = TextEditingValue(
        text: '$line',
        selection: TextSelection(baseOffset: 0, extentOffset: '$line'.length),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _gotoLineFocus.requestFocus();
      _gotoLineController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _gotoLineController.text.length,
      );
    });
  }

  void _closeGotoLine() {
    if (!_gotoLineVisible) return;
    setState(() => _gotoLineVisible = false);
    _gotoLineFocus.unfocus();
    _focus.requestFocus();
  }

  void _submitGotoLine(String text) {
    final int? requested = int.tryParse(text.trim());
    if (requested == null) {
      _closeGotoLine();
      return;
    }
    final int line = requested.clamp(1, _controller.model.getLineCount());
    _controller.setSelections(<Selection>[
      Selection.collapsed(Position(line, 1)),
    ]);
    final int viewLine = _viewModel.modelToViewLine(line, 1);
    _scroll.revealLineMinimal(viewLine, _metrics);
    _closeGotoLine();
  }

  Widget _buildGotoLineBar() {
    final Color fg = _theme.colors.foreground;
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '转到行',
      child: Material(
        color: _widgetBackground,
        elevation: 3,
        child: Container(
          width: 240,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            border: Border.all(color: _widgetBorder),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            children: <Widget>[
              Text(
                '转到行',
                style: TextStyle(
                  color: fg.withValues(alpha: 0.65),
                  fontSize: 12,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('monaco-goto-line'),
                  controller: _gotoLineController,
                  focusNode: _gotoLineFocus,
                  style: TextStyle(color: fg, fontSize: 12),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    enabledBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: fg.withValues(alpha: 0.15)),
                    ),
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: focusColor, width: 1.5),
                    ),
                    hintText: '行号',
                    hintStyle: TextStyle(
                      color: fg.withValues(alpha: 0.4),
                      fontSize: 12,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 5,
                    ),
                  ),
                  onSubmitted: _submitGotoLine,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  KeyEventResult _handleFindKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool ctrl =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final bool meta =
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final bool alt =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    final bool mac =
        currentMonacoOperatingSystem() == MonacoOperatingSystem.mac;
    final bool primary = mac ? meta : ctrl;
    if (primary && event.logicalKey == LogicalKeyboardKey.keyF && !alt) {
      _openFind();
      return KeyEventResult.handled;
    }
    // Replace: Ctrl+H on Windows/Linux, Cmd+Alt+F on macOS.
    if ((!mac && ctrl && !alt && event.logicalKey == LogicalKeyboardKey.keyH) ||
        (mac && meta && alt && event.logicalKey == LogicalKeyboardKey.keyF)) {
      _openFind(focusReplace: true);
      return KeyEventResult.handled;
    }
    // Go to line: Ctrl+G on every platform (Cmd+G is Find Next on macOS).
    if (ctrl && !alt && event.logicalKey == LogicalKeyboardKey.keyG) {
      _openGotoLine();
      return KeyEventResult.handled;
    }
    if (mac && meta && event.logicalKey == LogicalKeyboardKey.keyG) {
      if (shift) {
        _findPrevious();
      } else {
        _findNext();
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.f3) {
      if (!_findVisible) {
        _openFind();
      } else if (shift) {
        _findPrevious();
      } else {
        _findNext();
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_contextMenuPosition != null) {
        _closeContextMenu();
        return KeyEventResult.handled;
      }
      if (_gotoLineVisible) {
        _closeGotoLine();
        return KeyEventResult.handled;
      }
      if (_findVisible) {
        _closeFind();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  Widget _findButton(
    String label,
    VoidCallback onTap, {
    Key? key,
    bool active = false,
    String? semanticLabel,
  }) {
    final Color fg = _theme.colors.foreground;
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: semanticLabel ?? label,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(3),
        focusColor: focusColor.withValues(alpha: 0.25),
        hoverColor: fg.withValues(alpha: 0.08),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: active ? _selectedWidgetBackground : null,
            borderRadius: BorderRadius.circular(3),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: fg.withValues(alpha: active ? 0.95 : 0.72),
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFindBar() {
    final FindController? find = _findController;
    final int total = find?.matchCount ?? 0;
    final int current = find?.currentIndex ?? -1;
    final String count = _findSearchController.text.isEmpty
        ? ''
        : (total == 0 ? '无结果' : '${current < 0 ? 0 : current + 1}/$total');
    final bool noResult = _findSearchController.text.isNotEmpty && total == 0;
    final Color fg = _theme.colors.foreground;
    final TextStyle fieldStyle = TextStyle(color: fg, fontSize: 12);
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    final InputDecoration decoration = InputDecoration(
      isDense: true,
      border: InputBorder.none,
      enabledBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: fg.withValues(alpha: 0.15)),
      ),
      focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: focusColor, width: 1.5),
      ),
      hintText: '查找',
      hintStyle: TextStyle(color: fg.withValues(alpha: 0.4), fontSize: 12),
      contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '查找',
      child: Material(
        color: _widgetBackground,
        elevation: 2,
        child: Container(
          width: 419,
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
          decoration: BoxDecoration(
            border: Border.all(color: _widgetBorder),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('monaco-find-search'),
                      controller: _findSearchController,
                      focusNode: _findFocus,
                      style: fieldStyle,
                      decoration: decoration,
                      onChanged: (_) {
                        _findHistoryIndex = -1;
                        _applyFindOptions(
                          selectFirst: _options.find.findOnType,
                        );
                      },
                      onSubmitted: _onSearchSubmitted,
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: Text(
                      count,
                      key: const ValueKey<String>('monaco-find-count'),
                      style: TextStyle(
                        color: noResult
                            ? _theme.color(
                                'editorError.foreground',
                                fallback: const Color(0xFFE51400),
                              )
                            : fg.withValues(alpha: 0.6),
                        fontSize: 11,
                      ),
                    ),
                  ),
                  _findButton(
                    _findReplaceVisible ? '▾' : '▸',
                    () => setState(
                      () => _findReplaceVisible = !_findReplaceVisible,
                    ),
                    key: const ValueKey<String>('monaco-find-toggle-replace'),
                    semanticLabel: _findReplaceVisible ? '折叠替换' : '展开替换',
                  ),
                  _findButton('↑', _findPrevious, semanticLabel: '上一个匹配'),
                  _findButton('↓', _findNext, semanticLabel: '下一个匹配'),
                  _findButton('历史', _cycleFindHistory, semanticLabel: '查找历史'),
                  _findButton(
                    '选区',
                    _toggleFindInSelection,
                    active: _findInSelection,
                    semanticLabel: '在选区中查找',
                  ),
                  _findButton(
                    'Aa',
                    () {
                      setState(() => _findMatchCase = !_findMatchCase);
                      _applyFindOptions(selectFirst: true);
                    },
                    active: _findMatchCase,
                    semanticLabel: '区分大小写',
                  ),
                  _findButton(
                    '全词',
                    () {
                      setState(() => _findWholeWord = !_findWholeWord);
                      _applyFindOptions(selectFirst: true);
                    },
                    active: _findWholeWord,
                    semanticLabel: '全词匹配',
                  ),
                  _findButton(
                    '.*',
                    () {
                      setState(() => _findRegex = !_findRegex);
                      _applyFindOptions(selectFirst: true);
                    },
                    active: _findRegex,
                    semanticLabel: '使用正则表达式',
                  ),
                  _findButton('×', _closeFind, semanticLabel: '关闭查找'),
                ],
              ),
              if (_findReplaceVisible) ...<Widget>[
                const SizedBox(height: 4),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('monaco-find-replace'),
                        controller: _findReplaceController,
                        focusNode: _replaceFocus,
                        style: fieldStyle,
                        decoration: decoration.copyWith(hintText: '替换'),
                        onChanged: (String value) =>
                            _findController?.setReplaceString(value),
                        onSubmitted: _onReplaceSubmitted,
                      ),
                    ),
                    _findButton('替换', _replaceCurrent, semanticLabel: '替换当前'),
                    _findButton('全部', _replaceAll, semanticLabel: '全部替换'),
                    _findButton(
                      '替换历史',
                      _cycleReplaceHistory,
                      semanticLabel: '替换历史',
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openCodeActionPicker() async {
    final CodeActionService? service = widget.codeActionService;
    if (service == null) return;
    _suggestRequest++;
    _hideSuggest();
    _hideSignatureHelp();
    final int request = ++_codeActionRequest;
    final Selection selection = _controller.primarySelection;
    final List<CodeAction> actions = await service.provideCodeActions(
      controller: _controller,
      range: Range(
        selection.startLineNumber,
        selection.startColumn,
        selection.endLineNumber,
        selection.endColumn,
      ),
    );
    if (!mounted || request != _codeActionRequest) return;
    final List<CodeAction> sorted = List<CodeAction>.of(actions)
      ..sort((CodeAction a, CodeAction b) {
        final int kind = (a.kind ?? '').compareTo(b.kind ?? '');
        if (kind != 0) return kind;
        if (a.isPreferred != b.isPreferred) return a.isPreferred ? -1 : 1;
        return a.title.compareTo(b.title);
      });
    int firstEnabled = 0;
    for (int i = 0; i < sorted.length; i++) {
      if (sorted[i].disabled == null) {
        firstEnabled = i;
        break;
      }
    }
    setState(() {
      _codeActions = sorted;
      _codeActionIndex = firstEnabled;
      _codeActionPickerVisible = true;
    });
  }

  void _hideCodeActionPicker() {
    if (!_codeActionPickerVisible) return;
    _codeActionRequest++;
    if (!mounted) return;
    setState(() => _codeActionPickerVisible = false);
  }

  void _runCodeAction(CodeAction action) {
    if (action.disabled != null) return;
    if (action.edit.isNotEmpty) {
      _controller.executeCommand('editor.action.applyTextEdits', action.edit);
    }
    if (action.command != null && action.command!.isNotEmpty) {
      _controller.executeCommand(action.command!);
    }
    _hideCodeActionPicker();
    _focus.requestFocus();
  }

  void _moveCodeAction(int step) {
    if (_codeActions.isEmpty) return;
    int next = _codeActionIndex;
    for (int i = 0; i < _codeActions.length; i++) {
      next = (next + step + _codeActions.length) % _codeActions.length;
      if (_codeActions[next].disabled == null) break;
    }
    setState(() => _codeActionIndex = next);
  }

  Widget _buildCodeActionPickerOverlay() {
    if (!_codeActionPickerVisible) {
      return const SizedBox.shrink();
    }
    final Color fg = _theme.colors.foreground;
    return Positioned(
      top: 8,
      left: 0,
      right: 0,
      child: Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: _widgetBackground,
          elevation: 4,
          child: Container(
            key: const ValueKey<String>('monaco-code-action-picker'),
            width: 340,
            decoration: BoxDecoration(
              border: Border.all(color: _widgetBorder),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (_codeActions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 5, 10, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'No code actions available',
                        key: const ValueKey<String>('monaco-code-action-empty'),
                        style: TextStyle(
                          color: fg.withValues(alpha: 0.55),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _codeActions.length,
                      itemBuilder: (BuildContext context, int i) {
                        final CodeAction action = _codeActions[i];
                        final bool disabled = action.disabled != null;
                        final bool showGroup =
                            i == 0 ||
                            (_codeActions[i - 1].kind ?? '其他') !=
                                (action.kind ?? '其他');
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (showGroup)
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.fromLTRB(
                                  10,
                                  4,
                                  10,
                                  2,
                                ),
                                child: Text(
                                  action.kind ?? '其他',
                                  style: TextStyle(
                                    color: fg.withValues(alpha: 0.45),
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                            Semantics(
                              button: true,
                              excludeSemantics: true,
                              enabled: !disabled,
                              selected: !disabled && i == _codeActionIndex,
                              label: action.title,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: disabled
                                    ? null
                                    : () => _runCodeAction(action),
                                child: Container(
                                  color: !disabled && i == _codeActionIndex
                                      ? _selectedWidgetBackground
                                      : null,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      if (action.isPreferred)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 4,
                                          ),
                                          child: Text(
                                            '★',
                                            style: TextStyle(
                                              color: fg.withValues(alpha: 0.6),
                                              fontSize: 11,
                                            ),
                                          ),
                                        ),
                                      Expanded(
                                        child: Text(
                                          action.title,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: fg.withValues(
                                              alpha: disabled ? 0.35 : 1,
                                            ),
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                      if (action.disabled != null)
                                        Flexible(
                                          child: Text(
                                            action.disabled!,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: fg.withValues(alpha: 0.4),
                                              fontSize: 11,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openWorkspaceQuery() {
    if (widget.workspaceSymbolService == null) return;
    final String selected = _selectedText();
    setState(() {
      _workspaceQueryVisible = true;
      _workspaceSymbols = const <WorkspaceSymbol>[];
      _workspaceSymbolIndex = 0;
      _workspaceQueryController.value = TextEditingValue(
        text: selected,
        selection: TextSelection(baseOffset: 0, extentOffset: selected.length),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _workspaceQueryFocus.requestFocus();
      _workspaceQueryController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _workspaceQueryController.text.length,
      );
    });
  }

  String _selectedText() {
    final int start = _controller.model.getOffsetAt(
      _controller.primarySelection.startLineNumber,
      _controller.primarySelection.startColumn,
    );
    final int end = _controller.model.getOffsetAt(
      _controller.primarySelection.endLineNumber,
      _controller.primarySelection.endColumn,
    );
    return start <= end ? _controller.value.substring(start, end) : '';
  }

  void _closeWorkspaceQuery() {
    if (!_workspaceQueryVisible) return;
    _workspaceQueryRequest++;
    setState(() {
      _workspaceQueryVisible = false;
      _workspaceSymbols = const <WorkspaceSymbol>[];
      _workspaceSymbolIndex = 0;
    });
    _workspaceQueryFocus.unfocus();
    _focus.requestFocus();
  }

  Future<void> _queryWorkspaceSymbols(String query) async {
    final WorkspaceSymbolService? service = widget.workspaceSymbolService;
    if (service == null) {
      return;
    }
    final int request = ++_workspaceQueryRequest;
    final List<WorkspaceSymbol> symbols = await service.provideSymbols(
      controller: _controller,
      query: query,
    );
    if (!mounted || request != _workspaceQueryRequest) return;
    setState(() {
      _workspaceSymbols = symbols;
      _workspaceSymbolIndex = 0;
    });
  }

  Future<void> _submitWorkspaceQuery(String query) async {
    if (_workspaceSymbols.isNotEmpty) {
      _acceptWorkspaceSymbol(
        _workspaceSymbols[_workspaceSymbolIndex.clamp(
          0,
          _workspaceSymbols.length - 1,
        )],
      );
      return;
    }
    await _queryWorkspaceSymbols(query);
  }

  void _acceptWorkspaceSymbol(WorkspaceSymbol symbol) {
    _closeWorkspaceQuery();
    _acceptLocation(symbol.location);
  }

  Widget _buildWorkspaceQueryBar() {
    final Color fg = _theme.colors.foreground;
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    final List<WorkspaceSymbol> results = _workspaceSymbols;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '工作区符号',
      child: Material(
        color: _widgetBackground,
        elevation: 3,
        child: Container(
          width: 360,
          decoration: BoxDecoration(
            border: Border.all(color: _widgetBorder),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Row(
                  children: <Widget>[
                    Text(
                      '工作区符号',
                      style: TextStyle(
                        color: fg.withValues(alpha: 0.65),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('monaco-workspace-query'),
                        controller: _workspaceQueryController,
                        focusNode: _workspaceQueryFocus,
                        style: TextStyle(color: fg, fontSize: 12),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          enabledBorder: UnderlineInputBorder(
                            borderSide: BorderSide(
                              color: fg.withValues(alpha: 0.15),
                            ),
                          ),
                          focusedBorder: UnderlineInputBorder(
                            borderSide: BorderSide(
                              color: focusColor,
                              width: 1.5,
                            ),
                          ),
                          hintText: '查询',
                          hintStyle: TextStyle(
                            color: fg.withValues(alpha: 0.4),
                            fontSize: 12,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 5,
                          ),
                        ),
                        onChanged: _queryWorkspaceSymbols,
                        onSubmitted: _submitWorkspaceQuery,
                      ),
                    ),
                  ],
                ),
              ),
              if (results.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '未找到符号',
                      key: const ValueKey<String>('monaco-workspace-empty'),
                      style: TextStyle(
                        color: fg.withValues(alpha: 0.5),
                        fontSize: 12,
                      ),
                    ),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: Container(
                    key: const ValueKey<String>('monaco-location-picker'),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: fg.withValues(alpha: 0.12)),
                      ),
                    ),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: results.length,
                      itemBuilder: (BuildContext context, int i) {
                        final WorkspaceSymbol symbol = results[i];
                        final String detail = <String>[
                          if (symbol.containerName != null &&
                              symbol.containerName!.isNotEmpty)
                            symbol.containerName!,
                          if (symbol.kind != null && symbol.kind!.isNotEmpty)
                            symbol.kind!,
                        ].join(' · ');
                        return Semantics(
                          button: true,
                          excludeSemantics: true,
                          selected: i == _workspaceSymbolIndex,
                          label: detail.isEmpty
                              ? symbol.name
                              : '${symbol.name} $detail',
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _acceptWorkspaceSymbol(symbol),
                            child: Container(
                              color: i == _workspaceSymbolIndex
                                  ? _selectedWidgetBackground
                                  : null,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      symbol.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: fg, fontSize: 12),
                                    ),
                                  ),
                                  if (detail.isNotEmpty)
                                    Text(
                                      detail,
                                      style: TextStyle(
                                        color: fg.withValues(alpha: 0.55),
                                        fontSize: 11,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openDefinitionPicker({Position? position}) async {
    final DefinitionService? service = widget.definitionService;
    if (service == null) return;
    _suggestRequest++;
    _hideSuggest();
    _hideSignatureHelp();
    final int request = ++_locationRequest;
    final List<MonacoLocation> locations = await service.findDefinitions(
      controller: _controller,
      position: position ?? _controller.primarySelection.getPosition(),
    );
    if (!mounted || request != _locationRequest) return;
    if (locations.length == 1) {
      _acceptLocation(locations.first);
      return;
    }
    setState(() {
      _locations = locations;
      _locationIndex = 0;
      _locationPickerTitle = '定义';
      _locationEmptyMessage = '未找到定义';
      _locationPickerVisible = true;
    });
  }

  Future<void> _openReferencePicker() async {
    final ReferenceService? service = widget.referenceService;
    if (service == null) return;
    _suggestRequest++;
    _hideSuggest();
    _hideSignatureHelp();
    final int request = ++_locationRequest;
    final List<MonacoLocation> locations = await service.findReferences(
      controller: _controller,
      position: _controller.primarySelection.getPosition(),
    );
    if (!mounted || request != _locationRequest) return;
    if (locations.length == 1) {
      _acceptLocation(locations.first);
      return;
    }
    setState(() {
      _locations = locations;
      _locationIndex = 0;
      _locationPickerTitle = '引用';
      _locationEmptyMessage = '未找到引用';
      _locationPickerVisible = true;
    });
  }

  void _hideLocationPicker() {
    if (!_locationPickerVisible) return;
    _locationRequest++;
    if (!mounted) return;
    setState(() => _locationPickerVisible = false);
  }

  void _acceptLocation(MonacoLocation location) {
    if (location.uri != null) {
      widget.onOpenLocation?.call(location);
    } else {
      final Range range = location.range;
      _controller.setSelections(<Selection>[
        Selection(
          range.startLineNumber,
          range.startColumn,
          range.endLineNumber,
          range.endColumn,
        ),
      ]);
      final int viewLine = _viewModel.modelToViewLine(
        range.startLineNumber,
        range.startColumn,
      );
      _scroll.revealLineMinimal(viewLine, _metrics);
    }
    _hideLocationPicker();
    _focus.requestFocus();
  }

  Widget _buildLocationPickerOverlay() {
    if (!_locationPickerVisible) {
      return const SizedBox.shrink();
    }
    final Color fg = _theme.colors.foreground;
    return Positioned(
      top: 8,
      left: 0,
      right: 0,
      child: Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: _widgetBackground,
          elevation: 4,
          child: Container(
            key: const ValueKey<String>('monaco-location-picker'),
            width: 360,
            decoration: BoxDecoration(
              border: Border.all(color: _widgetBorder),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(10, 5, 10, 4),
                  child: Text(
                    _locationPickerTitle,
                    style: TextStyle(
                      color: fg.withValues(alpha: 0.6),
                      fontSize: 11,
                    ),
                  ),
                ),
                if (_locations.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _locationEmptyMessage,
                        key: const ValueKey<String>('monaco-location-empty'),
                        style: TextStyle(
                          color: fg.withValues(alpha: 0.5),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _locations.length,
                      itemBuilder: (BuildContext context, int i) {
                        final String label = _locations[i].uri == null
                            ? '第 ${_locations[i].range.startLineNumber} 行，'
                                  '第 ${_locations[i].range.startColumn} 列'
                            : '${_locations[i].uri}:${_locations[i].range.startLineNumber}';
                        return Semantics(
                          button: true,
                          excludeSemantics: true,
                          selected: i == _locationIndex,
                          label: label,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _acceptLocation(_locations[i]),
                            child: Container(
                              color: i == _locationIndex
                                  ? _selectedWidgetBackground
                                  : null,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Text(
                                label,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: fg, fontSize: 12),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openSymbolPicker() async {
    final DocumentSymbolService? service = widget.documentSymbolService;
    if (service == null) return;
    _suggestRequest++;
    _hideSuggest();
    _hideSignatureHelp();
    final int request = ++_symbolRequest;
    final List<DocumentSymbol> symbols = await service.provideSymbols(
      controller: _controller,
    );
    if (!mounted || request != _symbolRequest) return;
    final List<({DocumentSymbol symbol, String? container})> flattened =
        _flattenSymbols(symbols);
    setState(() {
      _symbolEntries = flattened;
      _symbolFilterController.value = const TextEditingValue();
      _symbolIndex = 0;
      _symbolPickerVisible = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _symbolPickerVisible) {
        _symbolFilterFocus.requestFocus();
      }
    });
  }

  List<({DocumentSymbol symbol, String? container})> _flattenSymbols(
    List<DocumentSymbol> symbols, [
    String? container,
  ]) {
    final List<({DocumentSymbol symbol, String? container})> result =
        <({DocumentSymbol symbol, String? container})>[];
    for (final DocumentSymbol symbol in symbols) {
      result.add((symbol: symbol, container: container));
      if (symbol.children.isNotEmpty) {
        result.addAll(
          _flattenSymbols(
            symbol.children,
            container == null || container.isEmpty
                ? symbol.name
                : '$container.${symbol.name}',
          ),
        );
      }
    }
    return result;
  }

  List<({DocumentSymbol symbol, String? container})> _visibleSymbols() {
    final String query = _symbolFilterController.text.toLowerCase();
    if (query.isEmpty) return _symbolEntries;
    return <({DocumentSymbol symbol, String? container})>[
      for (final ({DocumentSymbol symbol, String? container}) entry
          in _symbolEntries)
        if (entry.symbol.name.toLowerCase().contains(query) ||
            (entry.container?.toLowerCase().contains(query) ?? false))
          entry,
    ];
  }

  void _hideSymbolPicker() {
    if (!_symbolPickerVisible) return;
    _symbolRequest++;
    if (!mounted) return;
    setState(() => _symbolPickerVisible = false);
    _symbolFilterFocus.unfocus();
  }

  void _acceptSymbol(DocumentSymbol symbol) {
    final Range range = symbol.selectionRange;
    _controller.setSelections(<Selection>[
      Selection(
        range.startLineNumber,
        range.startColumn,
        range.endLineNumber,
        range.endColumn,
      ),
    ]);
    final int viewLine = _viewModel.modelToViewLine(
      range.startLineNumber,
      range.startColumn,
    );
    _scroll.revealLineMinimal(viewLine, _metrics);
    _hideSymbolPicker();
    _focus.requestFocus();
  }

  Widget _buildSymbolPickerOverlay() {
    if (!_symbolPickerVisible) {
      return const SizedBox.shrink();
    }
    final Color fg = _theme.colors.foreground;
    final List<({DocumentSymbol symbol, String? container})> visible =
        _visibleSymbols();
    return Positioned(
      top: 8,
      left: 0,
      right: 0,
      child: Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: _widgetBackground,
          elevation: 4,
          child: Container(
            key: const ValueKey<String>('monaco-symbol-picker'),
            width: 360,
            decoration: BoxDecoration(
              border: Border.all(color: _widgetBorder),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: ListenableBuilder(
                    listenable: _symbolFilterFocus,
                    builder: (BuildContext context, Widget? child) {
                      final Color focusColor = _theme.color(
                        'focusBorder',
                        fallback: const Color(0xFF007ACC),
                      );
                      return Container(
                        height: 24,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: _symbolFilterFocus.hasFocus
                                  ? focusColor
                                  : fg.withValues(alpha: 0.15),
                              width: _symbolFilterFocus.hasFocus ? 1.5 : 1,
                            ),
                          ),
                        ),
                        child: Stack(
                          alignment: Alignment.centerLeft,
                          children: <Widget>[
                            if (_symbolFilterController.text.isEmpty)
                              IgnorePointer(
                                child: Text(
                                  '筛选符号',
                                  style: TextStyle(
                                    color: fg.withValues(alpha: 0.4),
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            EditableText(
                              key: const ValueKey<String>(
                                'monaco-symbol-filter',
                              ),
                              controller: _symbolFilterController,
                              focusNode: _symbolFilterFocus,
                              style: TextStyle(color: fg, fontSize: 12),
                              cursorColor: fg,
                              backgroundCursorColor: fg,
                              onChanged: (_) {
                                setState(() => _symbolIndex = 0);
                              },
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                if (visible.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '无匹配符号',
                        key: const ValueKey<String>('monaco-symbol-empty'),
                        style: TextStyle(
                          color: fg.withValues(alpha: 0.5),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: visible.length,
                      itemBuilder: (BuildContext context, int i) {
                        final DocumentSymbol symbol = visible[i].symbol;
                        final String? container = visible[i].container;
                        final String symbolLabel = container == null
                            ? symbol.name
                            : '$container › ${symbol.name}';
                        return Semantics(
                          button: true,
                          excludeSemantics: true,
                          selected: i == _symbolIndex,
                          label: symbolLabel,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _acceptSymbol(symbol),
                            child: Container(
                              color: i == _symbolIndex
                                  ? _selectedWidgetBackground
                                  : null,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      symbolLabel,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: fg, fontSize: 12),
                                    ),
                                  ),
                                  if (symbol.kind != null)
                                    Text(
                                      symbol.kind!,
                                      style: TextStyle(
                                        color: fg.withValues(alpha: 0.55),
                                        fontSize: 11,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _scheduleSignatureHelp() {
    _signatureTimer?.cancel();
    if (widget.signatureHelpService == null ||
        _controller.readOnly ||
        !_options.parameterHints.enabled) {
      return;
    }
    _signatureTimer = Timer(const Duration(milliseconds: 100), () {
      _requestSignatureHelp();
    });
  }

  Future<void> _requestSignatureHelp() async {
    final SignatureHelpService? service = widget.signatureHelpService;
    if (service == null ||
        _controller.readOnly ||
        !_options.parameterHints.enabled) {
      return;
    }
    final int request = ++_signatureRequest;
    final Position position = _controller.primarySelection.getPosition();
    final SignatureHelp? result = await service.provideSignatureHelp(
      controller: _controller,
      position: position,
    );
    if (!mounted || request != _signatureRequest) return;
    if (result == null || result.signatures.isEmpty) {
      _hideSignatureHelp();
      return;
    }
    setState(() {
      _signatureHelp = result;
      _signaturePosition = position;
    });
  }

  void _hideSignatureHelp() {
    _signatureTimer?.cancel();
    if (_signatureHelp == null) return;
    if (!mounted) return;
    setState(() {
      _signatureHelp = null;
      _signaturePosition = null;
    });
  }

  InlineSpan _signatureLabelSpan(
    SignatureInformation signature,
    int activeParameter,
    Color fg,
  ) {
    final String label = signature.label;
    final List<ParameterInformation> parameters = signature.parameters;
    if (parameters.isEmpty) return TextSpan(text: label);
    final List<({int start, int end})> ranges = <({int start, int end})>[];
    int cursor = 0;
    for (final ParameterInformation parameter in parameters) {
      final int index = label.indexOf(parameter.label, cursor);
      if (index < 0) {
        ranges.add((start: -1, end: -1));
        continue;
      }
      ranges.add((start: index, end: index + parameter.label.length));
      cursor = index + parameter.label.length;
    }
    if (activeParameter < 0 || activeParameter >= ranges.length) {
      return TextSpan(text: label);
    }
    final ({int start, int end}) active = ranges[activeParameter];
    if (active.start < 0) return TextSpan(text: label);
    return TextSpan(
      children: <InlineSpan>[
        if (active.start > 0) TextSpan(text: label.substring(0, active.start)),
        TextSpan(
          text: label.substring(active.start, active.end),
          style: TextStyle(color: fg, fontWeight: FontWeight.bold),
        ),
        if (active.end < label.length)
          TextSpan(text: label.substring(active.end)),
      ],
    );
  }

  Widget _buildSignatureHelpOverlay() {
    final SignatureHelp? help = _signatureHelp;
    final Position? position = _signaturePosition;
    if (help == null || position == null || help.signatures.isEmpty) {
      return const SizedBox.shrink();
    }
    final SignatureInformation signature = help
        .signatures[help.activeSignature.clamp(0, help.signatures.length - 1)];
    final ParameterInformation? activeParameter = signature.parameters.isEmpty
        ? null
        : signature.parameters[help.activeParameter.clamp(
            0,
            signature.parameters.length - 1,
          )];
    final int viewLine = _viewModel.modelToViewLine(
      position.lineNumber,
      position.column,
    );
    final double left =
        (position.column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    final double top =
        _metrics.rowTop(viewLine) -
        _scroll.scrollTop -
        _metrics.lineHeight -
        44;
    final Color fg = _theme.colors.foreground;
    return Positioned(
      left: left < 0 ? 0 : left,
      top: top < 0 ? 0 : top,
      child: IgnorePointer(
        child: Material(
          color: _widgetBackground,
          elevation: 3,
          child: Container(
            key: const ValueKey<String>('monaco-signature-help'),
            constraints: const BoxConstraints(maxWidth: 340),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              border: Border.all(color: _widgetBorder),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Flexible(
                      child: Text.rich(
                        _signatureLabelSpan(
                          signature,
                          help.activeParameter,
                          fg,
                        ),
                        style: TextStyle(color: fg, fontSize: 12),
                      ),
                    ),
                    if (help.signatures.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          '${help.activeSignature + 1}/${help.signatures.length}',
                          style: TextStyle(
                            color: fg.withValues(alpha: 0.55),
                            fontSize: 11,
                          ),
                        ),
                      ),
                  ],
                ),
                if (signature.documentation != null &&
                    signature.documentation!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text.rich(
                      parseMonacoMarkdown(
                        signature.documentation!,
                        baseStyle: TextStyle(
                          color: fg.withValues(alpha: 0.7),
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                if (activeParameter?.documentation != null &&
                    activeParameter!.documentation!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text.rich(
                      parseMonacoMarkdown(
                        activeParameter.documentation!,
                        baseStyle: TextStyle(
                          color: fg.withValues(alpha: 0.75),
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  KeyEventResult _handlePreviewKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent) {
      if (_contextMenuPosition != null) {
        final List<
          ({String label, String? shortcut, bool enabled, VoidCallback onTap})
        >
        items = _contextMenuItems();
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _closeContextMenu();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
            event.logicalKey == LogicalKeyboardKey.arrowUp) {
          final int step = event.logicalKey == LogicalKeyboardKey.arrowDown
              ? 1
              : -1;
          int next = _contextMenuIndex;
          for (int i = 0; i < items.length; i++) {
            next = (next + step + items.length) % items.length;
            if (items[next].enabled) break;
          }
          setState(() => _contextMenuIndex = next);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter) {
          if (_contextMenuIndex >= 0 &&
              _contextMenuIndex < items.length &&
              items[_contextMenuIndex].enabled) {
            items[_contextMenuIndex].onTap();
          }
          _closeContextMenu();
          return KeyEventResult.handled;
        }
      }
      final Set<LogicalKeyboardKey> menuPressed =
          HardwareKeyboard.instance.logicalKeysPressed;
      final bool menuShift =
          menuPressed.contains(LogicalKeyboardKey.shiftLeft) ||
          menuPressed.contains(LogicalKeyboardKey.shiftRight);
      if ((event.logicalKey == LogicalKeyboardKey.f10 && menuShift) ||
          event.logicalKey == LogicalKeyboardKey.contextMenu) {
        _openContextMenuAtCaret();
        return KeyEventResult.handled;
      }
      if (_workspaceQueryVisible) {
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _closeWorkspaceQuery();
          return KeyEventResult.handled;
        }
        if (_workspaceSymbols.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.arrowDown) {
          setState(() {
            _workspaceSymbolIndex =
                (_workspaceSymbolIndex + 1) % _workspaceSymbols.length;
          });
          return KeyEventResult.handled;
        }
        if (_workspaceSymbols.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.arrowUp) {
          setState(() {
            _workspaceSymbolIndex =
                (_workspaceSymbolIndex - 1 + _workspaceSymbols.length) %
                _workspaceSymbols.length;
          });
          return KeyEventResult.handled;
        }
        if (_workspaceSymbols.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.enter) {
          _acceptWorkspaceSymbol(
            _workspaceSymbols[_workspaceSymbolIndex.clamp(
              0,
              _workspaceSymbols.length - 1,
            )],
          );
          return KeyEventResult.handled;
        }
      }
    }
    final SnippetSession? snippet = _snippetSession;
    if (snippet != null && snippet.isActive && event is KeyDownEvent) {
      final Set<LogicalKeyboardKey> pressed =
          HardwareKeyboard.instance.logicalKeysPressed;
      final bool shift =
          pressed.contains(LogicalKeyboardKey.shiftLeft) ||
          pressed.contains(LogicalKeyboardKey.shiftRight);
      final bool alt =
          pressed.contains(LogicalKeyboardKey.altLeft) ||
          pressed.contains(LogicalKeyboardKey.altRight);
      final bool ctrl =
          pressed.contains(LogicalKeyboardKey.controlLeft) ||
          pressed.contains(LogicalKeyboardKey.controlRight);
      final bool meta =
          pressed.contains(LogicalKeyboardKey.metaLeft) ||
          pressed.contains(LogicalKeyboardKey.metaRight);
      if (event.logicalKey == LogicalKeyboardKey.tab &&
          !alt &&
          !ctrl &&
          !meta) {
        if (shift) {
          snippet.previous();
        } else {
          snippet.next();
        }
        if (!snippet.isActive) {
          snippet.dispose();
          _snippetSession = null;
        }
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        snippet.dispose();
        _snippetSession = null;
        return KeyEventResult.handled;
      }
    }
    if (event is KeyDownEvent) {
      final Set<LogicalKeyboardKey> pressed =
          HardwareKeyboard.instance.logicalKeysPressed;
      final bool ctrl =
          pressed.contains(LogicalKeyboardKey.controlLeft) ||
          pressed.contains(LogicalKeyboardKey.controlRight);
      final bool meta =
          pressed.contains(LogicalKeyboardKey.metaLeft) ||
          pressed.contains(LogicalKeyboardKey.metaRight);
      final bool shift =
          pressed.contains(LogicalKeyboardKey.shiftLeft) ||
          pressed.contains(LogicalKeyboardKey.shiftRight);
      if ((ctrl || meta) &&
          shift &&
          event.logicalKey == LogicalKeyboardKey.keyO &&
          widget.documentSymbolService != null) {
        _openSymbolPicker();
        return KeyEventResult.handled;
      }
      if (_symbolPickerVisible) {
        final List<({DocumentSymbol symbol, String? container})> visible =
            _visibleSymbols();
        if (visible.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.arrowDown &&
            !shift) {
          setState(() {
            _symbolIndex = (_symbolIndex + 1) % visible.length;
          });
          return KeyEventResult.handled;
        }
        if (visible.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.arrowUp &&
            !shift) {
          setState(() {
            _symbolIndex = (_symbolIndex - 1 + visible.length) % visible.length;
          });
          return KeyEventResult.handled;
        }
        if (visible.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.enter &&
            !shift) {
          _acceptSymbol(
            visible[_symbolIndex.clamp(0, visible.length - 1)].symbol,
          );
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _hideSymbolPicker();
          return KeyEventResult.handled;
        }
      }
      if (event.logicalKey == LogicalKeyboardKey.f12 &&
          !ctrl &&
          !meta &&
          !shift &&
          widget.definitionService != null) {
        _openDefinitionPicker();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.f12 &&
          shift &&
          !ctrl &&
          !meta &&
          widget.referenceService != null) {
        _openReferencePicker();
        return KeyEventResult.handled;
      }
      if ((ctrl || meta) &&
          !shift &&
          event.logicalKey == LogicalKeyboardKey.period &&
          widget.codeActionService != null) {
        _openCodeActionPicker();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.f2 &&
          !ctrl &&
          !meta &&
          !shift &&
          widget.renameService != null) {
        _openRename();
        return KeyEventResult.handled;
      }
      if ((ctrl || meta) &&
          !shift &&
          event.logicalKey == LogicalKeyboardKey.keyT &&
          widget.workspaceSymbolService != null) {
        _openWorkspaceQuery();
        return KeyEventResult.handled;
      }
      if (_codeActionPickerVisible) {
        if (event.logicalKey == LogicalKeyboardKey.arrowDown && !shift) {
          _moveCodeAction(1);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp && !shift) {
          _moveCodeAction(-1);
          return KeyEventResult.handled;
        }
        if (_codeActions.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.enter &&
            !shift) {
          _runCodeAction(_codeActions[_codeActionIndex]);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _hideCodeActionPicker();
          return KeyEventResult.handled;
        }
      }
      if (_locationPickerVisible) {
        if (event.logicalKey == LogicalKeyboardKey.arrowDown && !shift) {
          setState(() {
            _locationIndex = (_locationIndex + 1) % _locations.length;
          });
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp && !shift) {
          setState(() {
            _locationIndex =
                (_locationIndex - 1 + _locations.length) % _locations.length;
          });
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter && !shift) {
          _acceptLocation(_locations[_locationIndex]);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _hideLocationPicker();
          return KeyEventResult.handled;
        }
      }
    }
    if (_inlineCompletion != null && event is KeyDownEvent) {
      final Set<LogicalKeyboardKey> pressed =
          HardwareKeyboard.instance.logicalKeysPressed;
      final bool ctrl =
          pressed.contains(LogicalKeyboardKey.controlLeft) ||
          pressed.contains(LogicalKeyboardKey.controlRight);
      final bool meta =
          pressed.contains(LogicalKeyboardKey.metaLeft) ||
          pressed.contains(LogicalKeyboardKey.metaRight);
      final bool alt =
          pressed.contains(LogicalKeyboardKey.altLeft) ||
          pressed.contains(LogicalKeyboardKey.altRight);
      final bool shift =
          pressed.contains(LogicalKeyboardKey.shiftLeft) ||
          pressed.contains(LogicalKeyboardKey.shiftRight);
      if (event.logicalKey == LogicalKeyboardKey.tab &&
          !ctrl &&
          !meta &&
          !alt &&
          !shift) {
        _acceptInlineCompletion();
        return KeyEventResult.handled;
      }
      if ((ctrl || meta) &&
          !alt &&
          !shift &&
          event.logicalKey == LogicalKeyboardKey.arrowRight) {
        _acceptInlineCompletionPartial();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        _hideInlineCompletion();
        return KeyEventResult.handled;
      }
    }
    if (event is KeyDownEvent && widget.signatureHelpService != null) {
      final Set<LogicalKeyboardKey> pressed =
          HardwareKeyboard.instance.logicalKeysPressed;
      final bool ctrl =
          pressed.contains(LogicalKeyboardKey.controlLeft) ||
          pressed.contains(LogicalKeyboardKey.controlRight);
      final bool meta =
          pressed.contains(LogicalKeyboardKey.metaLeft) ||
          pressed.contains(LogicalKeyboardKey.metaRight);
      final bool alt =
          pressed.contains(LogicalKeyboardKey.altLeft) ||
          pressed.contains(LogicalKeyboardKey.altRight);
      final bool shift =
          pressed.contains(LogicalKeyboardKey.shiftLeft) ||
          pressed.contains(LogicalKeyboardKey.shiftRight);
      if ((ctrl || meta) &&
          shift &&
          !alt &&
          event.logicalKey == LogicalKeyboardKey.space) {
        _requestSignatureHelp();
        return KeyEventResult.handled;
      }
      final SignatureHelp? help = _signatureHelp;
      if (help != null &&
          !ctrl &&
          !meta &&
          !alt &&
          !shift &&
          _options.parameterHints.cycle &&
          help.signatures.length > 1 &&
          (event.logicalKey == LogicalKeyboardKey.arrowUp ||
              event.logicalKey == LogicalKeyboardKey.arrowDown)) {
        final int step = event.logicalKey == LogicalKeyboardKey.arrowDown
            ? 1
            : -1;
        final int next =
            (help.activeSignature + step + help.signatures.length) %
            help.signatures.length;
        setState(() {
          _signatureHelp = SignatureHelp(
            signatures: help.signatures,
            activeSignature: next,
            activeParameter: help.activeParameter,
          );
        });
        return KeyEventResult.handled;
      }
    }
    if (widget.completionService != null) {
      final KeyEventResult result = _handleSuggestKeyEvent(event);
      if (result != KeyEventResult.ignored) return result;
    }
    if (widget.signatureHelpService != null &&
        _signatureHelp != null &&
        event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _hideSignatureHelp();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool _handleLinkActivated(Position position) {
    for (final MonacoDocumentLink link in _documentLinks) {
      final Range range = link.range;
      final bool afterStart =
          position.lineNumber > range.startLineNumber ||
          (position.lineNumber == range.startLineNumber &&
              position.column >= range.startColumn);
      final bool beforeEnd =
          position.lineNumber < range.endLineNumber ||
          (position.lineNumber == range.endLineNumber &&
              position.column <= range.endColumn);
      if (afterStart && beforeEnd && link.target != null) {
        widget.onOpenLink?.call(link.target!);
        return true;
      }
    }
    if (widget.definitionService != null) {
      unawaited(_openDefinitionPicker(position: position));
      return true;
    }
    return false;
  }

  void _scheduleSemanticTokens() {
    _semanticTimer?.cancel();
    if (widget.semanticTokensService == null) return;
    _semanticTimer = Timer(const Duration(milliseconds: 150), () {
      _refreshSemanticTokens();
    });
  }

  Future<void> _refreshSemanticTokens() async {
    final SemanticTokensService? service = widget.semanticTokensService;
    if (service == null) return;
    final int request = ++_semanticRequest;
    final int version = _controller.model.getVersionId();
    final SemanticTokens? tokens = await service.provideTokens(
      controller: _controller,
    );
    if (!mounted || request != _semanticRequest) return;
    if (_controller.model.getVersionId() != version) return;
    if (!mounted) return;
    setState(() {
      _semanticTokens = tokens?.data ?? const <SemanticToken>[];
    });
  }

  List<SyntaxSpan> _transformSpans(
    int modelLine,
    String text,
    List<SyntaxSpan> baseSpans,
  ) {
    if (_semanticTokens.isEmpty) return baseSpans;
    final int line = modelLine - 1;
    final List<SemanticToken> lineTokens = <SemanticToken>[
      for (final SemanticToken token in _semanticTokens)
        if (token.line == line && token.length > 0) token,
    ];
    if (lineTokens.isEmpty) return baseSpans;
    final int length = text.length;
    final List<SyntaxSpan?> cells = List<SyntaxSpan?>.filled(length, null);
    for (final SyntaxSpan span in baseSpans) {
      final int start = span.start.clamp(0, length);
      final int end = span.end.clamp(0, length);
      for (int i = start; i < end; i++) {
        cells[i] = span;
      }
    }
    for (final SemanticToken token in lineTokens) {
      final int start = token.character.clamp(0, length);
      final int end = (token.character + token.length).clamp(0, length);
      final Color? color = _semanticTokenColor(token);
      if (color == null) continue;
      for (int i = start; i < end; i++) {
        final SyntaxSpan? base = cells[i];
        cells[i] = SyntaxSpan(
          start: i,
          end: i + 1,
          foreground: color.toARGB32(),
          background: base?.background,
          fontStyle: base?.fontStyle ?? 0,
        );
      }
    }
    final List<SyntaxSpan> result = <SyntaxSpan>[];
    int i = 0;
    while (i < length) {
      final SyntaxSpan? cell = cells[i];
      if (cell == null) {
        i++;
        continue;
      }
      int j = i + 1;
      while (j < length) {
        final SyntaxSpan? next = cells[j];
        if (next == null ||
            next.foreground != cell.foreground ||
            next.background != cell.background ||
            next.fontStyle != cell.fontStyle) {
          break;
        }
        j++;
      }
      result.add(
        SyntaxSpan(
          start: i,
          end: j,
          foreground: cell.foreground,
          background: cell.background,
          fontStyle: cell.fontStyle,
        ),
      );
      i = j;
    }
    return result;
  }

  /// Semantic-token color lookup. Selectors follow Monaco's shape:
  /// `type.modifier`, `type`, `*.modifier`, `*` (most specific first).
  /// Font styles (`bold`/`italic`/`underline`/`strikethrough`) are not part of
  /// the color map yet; see the Phase 2 backlog (C3).
  Color? _semanticTokenColor(SemanticToken token) {
    final Map<String, int> colors = _theme.semanticTokenColors;
    for (final String modifier in token.tokenModifiers) {
      final int? specific = colors['${token.tokenType}.$modifier'];
      if (specific != null) return Color(specific);
    }
    final int? type = colors[token.tokenType];
    if (type != null) return Color(type);
    for (final String modifier in token.tokenModifiers) {
      final int? wildcard = colors['*.$modifier'];
      if (wildcard != null) return Color(wildcard);
    }
    final int? all = colors['*'];
    return all == null ? null : Color(all);
  }

  void _scheduleCodeLenses() {
    _lensTimer?.cancel();
    _semanticTimer?.cancel();
    if (widget.codeLensService == null || !_options.codeLens) {
      if (_codeLenses.isNotEmpty && mounted) {
        setState(() => _codeLenses = const <MonacoCodeLens>[]);
      }
      return;
    }
    _lensTimer = Timer(const Duration(milliseconds: 150), () {
      _refreshCodeLenses();
    });
  }

  Future<void> _refreshCodeLenses() async {
    final CodeLensService? service = widget.codeLensService;
    if (service == null || !_options.codeLens) return;
    final int request = ++_lensRequest;
    final int version = _controller.model.getVersionId();
    final List<MonacoCodeLens> lenses = await service.provideCodeLenses(
      controller: _controller,
    );
    final List<MonacoCodeLens> resolved = await service.resolveCodeLenses(
      controller: _controller,
      lenses: lenses,
    );
    if (!mounted || request != _lensRequest) return;
    if (_controller.model.getVersionId() != version) return;
    if (!mounted) return;
    setState(() => _codeLenses = resolved);
  }

  Widget _buildCodeLensBand() {
    final Color fg = _theme.colors.foreground;
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    final List<({int index, MonacoCodeLens lens})> entries =
        <({int index, MonacoCodeLens lens})>[
          for (int i = 0; i < _codeLenses.length; i++)
            if (_codeLenses[i].command != null)
              (index: i, lens: _codeLenses[i]),
        ];
    if (entries.isEmpty) return const SizedBox.shrink();
    return Material(
      color: _widgetBackground,
      elevation: 0,
      child: Container(
        height: 22,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: fg.withValues(alpha: 0.08))),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              for (final ({int index, MonacoCodeLens lens}) entry in entries)
                Semantics(
                  button: true,
                  excludeSemantics: true,
                  label: entry.lens.command!.title,
                  child: InkWell(
                    key: ValueKey<String>('monaco-code-lens-${entry.index}'),
                    onTap: () =>
                        widget.onCodeLensCommand?.call(entry.lens.command!),
                    focusColor: focusColor.withValues(alpha: 0.25),
                    hoverColor: fg.withValues(alpha: 0.08),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Center(
                        child: Text(
                          entry.lens.command!.title,
                          style: TextStyle(
                            color: _theme.color(
                              'editorCodeLens.foreground',
                              fallback: fg.withValues(alpha: 0.7),
                            ),
                            fontSize: 11,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _scheduleDocumentColors() {
    _colorTimer?.cancel();
    _lensTimer?.cancel();
    _semanticTimer?.cancel();
    if (widget.documentColorService == null || !_options.colorDecorators) {
      if (_documentColors.isNotEmpty && mounted) {
        setState(() => _documentColors = const <MonacoColorInformation>[]);
      }
      return;
    }
    _colorTimer = Timer(const Duration(milliseconds: 100), () {
      _refreshDocumentColors();
    });
  }

  Future<void> _refreshDocumentColors() async {
    final DocumentColorService? service = widget.documentColorService;
    if (service == null || !_options.colorDecorators) return;
    final int request = ++_colorRequest;
    final int version = _controller.model.getVersionId();
    final List<MonacoColorInformation> colors = await service.provideColors(
      controller: _controller,
    );
    if (!mounted || request != _colorRequest) return;
    if (_controller.model.getVersionId() != version) return;
    if (!mounted) return;
    setState(() => _documentColors = colors);
  }

  void _scheduleInlayHints() {
    _inlayTimer?.cancel();
    _colorTimer?.cancel();
    _lensTimer?.cancel();
    _semanticTimer?.cancel();
    if (widget.inlayHintService == null || !_options.inlayHints.enabled) {
      if (_inlayHints.isNotEmpty && mounted) {
        setState(() => _inlayHints = const <MonacoInlayHint>[]);
      }
      return;
    }
    _inlayTimer = Timer(const Duration(milliseconds: 150), () {
      _refreshInlayHints();
    });
  }

  Future<void> _refreshInlayHints() async {
    final InlayHintService? service = widget.inlayHintService;
    if (service == null || !_options.inlayHints.enabled) return;
    final int request = ++_inlayRequest;
    final int version = _controller.model.getVersionId();
    final int lineCount = _controller.model.getLineCount();
    final List<MonacoInlayHint> hints = await service.provideHints(
      controller: _controller,
      range: Range(
        1,
        1,
        lineCount,
        _controller.model.getLineMaxColumn(lineCount),
      ),
    );
    if (!mounted || request != _inlayRequest) return;
    if (_controller.model.getVersionId() != version) return;
    if (!mounted) return;
    setState(() => _inlayHints = hints);
  }

  List<EditorInlayHint> _editorInlayHints() {
    if (_inlayHints.isEmpty || !_options.inlayHints.enabled) {
      return const <EditorInlayHint>[];
    }
    final Color fg = _theme.colors.foreground;
    return <EditorInlayHint>[
      for (final MonacoInlayHint hint in _inlayHints)
        EditorInlayHint(
          line: hint.position.lineNumber,
          column: hint.position.column,
          label: hint.label,
          paddingLeft: hint.paddingLeft || _options.inlayHints.padding,
          paddingRight: hint.paddingRight || _options.inlayHints.padding,
          color: _theme.color(switch (hint.kind) {
            InlayHintKind.type => 'editorInlayHint.typeForeground',
            InlayHintKind.parameter => 'editorInlayHint.parameterForeground',
            InlayHintKind.other => 'editorInlayHint.foreground',
          }, fallback: fg.withValues(alpha: 0.65)),
          background: _theme.color(switch (hint.kind) {
            InlayHintKind.type => 'editorInlayHint.typeBackground',
            InlayHintKind.parameter => 'editorInlayHint.parameterBackground',
            InlayHintKind.other => 'editorInlayHint.background',
          }, fallback: const Color(0x1AC4C4C4)),
        ),
    ];
  }

  void _scheduleDocumentLinks() {
    _linkTimer?.cancel();
    _inlayTimer?.cancel();
    _colorTimer?.cancel();
    _lensTimer?.cancel();
    _semanticTimer?.cancel();
    if (widget.documentLinkService == null || !_options.links) {
      if (_documentLinks.isNotEmpty && mounted) {
        setState(() => _documentLinks = const <MonacoDocumentLink>[]);
      }
      return;
    }
    _linkTimer = Timer(const Duration(milliseconds: 100), () {
      _refreshDocumentLinks();
    });
  }

  Future<void> _refreshDocumentLinks() async {
    final DocumentLinkService? service = widget.documentLinkService;
    if (service == null || !_options.links) return;
    final int request = ++_linkRequest;
    final int version = _controller.model.getVersionId();
    final List<MonacoDocumentLink> links = await service.provideLinks(
      controller: _controller,
    );
    if (!mounted || request != _linkRequest) return;
    if (_controller.model.getVersionId() != version) return;
    if (!mounted) return;
    setState(() => _documentLinks = links);
  }

  void _scheduleInlineCompletion() {
    _inlineTimer?.cancel();
    _linkTimer?.cancel();
    _inlayTimer?.cancel();
    _colorTimer?.cancel();
    _lensTimer?.cancel();
    _semanticTimer?.cancel();
    if (widget.inlineCompletionService == null || _controller.readOnly) return;
    final Selection selection = _controller.primarySelection;
    if (selection.startLineNumber != selection.endLineNumber ||
        selection.startColumn != selection.endColumn) {
      return;
    }
    _inlineTimer = Timer(const Duration(milliseconds: 150), () {
      _requestInlineCompletion();
    });
  }

  Future<void> _requestInlineCompletion() async {
    final InlineCompletionService? service = widget.inlineCompletionService;
    if (service == null || _controller.readOnly) return;
    final Selection selection = _controller.primarySelection;
    if (selection.startLineNumber != selection.endLineNumber ||
        selection.startColumn != selection.endColumn) {
      return;
    }
    final int request = ++_inlineRequest;
    final Position position = _controller.primarySelection.getPosition();
    final List<MonacoInlineCompletion> items = await service.provideCompletions(
      controller: _controller,
      position: position,
    );
    if (!mounted || request != _inlineRequest) return;
    if (items.isEmpty ||
        _controller.primarySelection.getPosition() != position ||
        _suggestVisible ||
        _signatureHelp != null ||
        _locationPickerVisible ||
        _symbolPickerVisible) {
      return;
    }
    setState(() {
      _inlineCompletion = items.first;
      _inlineBaseValue = _controller.value;
    });
  }

  void _hideInlineCompletion() {
    _inlineTimer?.cancel();
    _linkTimer?.cancel();
    _inlayTimer?.cancel();
    _colorTimer?.cancel();
    _lensTimer?.cancel();
    _semanticTimer?.cancel();
    if (_inlineCompletion == null) return;
    if (!mounted) return;
    setState(() => _inlineCompletion = null);
  }

  bool _consumeInlineGhostOnTyping() {
    final MonacoInlineCompletion? item = _inlineCompletion;
    if (item == null) return false;
    final String oldValue = _inlineBaseValue;
    final String current = _controller.value;
    if (oldValue == current) return false;
    int prefix = 0;
    while (prefix < oldValue.length &&
        prefix < current.length &&
        oldValue.codeUnitAt(prefix) == current.codeUnitAt(prefix)) {
      prefix++;
    }
    int suffix = 0;
    while (suffix < oldValue.length - prefix &&
        suffix < current.length - prefix &&
        oldValue.codeUnitAt(oldValue.length - 1 - suffix) ==
            current.codeUnitAt(current.length - 1 - suffix)) {
      suffix++;
    }
    final String inserted = current.substring(prefix, current.length - suffix);
    final String removed = oldValue.substring(prefix, oldValue.length - suffix);
    if (inserted.isEmpty || removed.isNotEmpty) return false;
    final String filter = item.filterText ?? item.insertText;
    if (!filter.startsWith(inserted)) return false;
    final String remaining = item.insertText.startsWith(inserted)
        ? item.insertText.substring(inserted.length)
        : item.insertText;
    Range? shiftedRange;
    if (item.range != null) {
      final int start = _controller.model.getOffsetAt(
        item.range!.startLineNumber,
        item.range!.startColumn,
      );
      final int end = _controller.model.getOffsetAt(
        item.range!.endLineNumber,
        item.range!.endColumn,
      );
      final Position newStart = _controller.model.getPositionAt(
        (start + inserted.length).clamp(0, current.length),
      );
      final Position newEnd = _controller.model.getPositionAt(
        (end + inserted.length).clamp(0, current.length),
      );
      shiftedRange = Range(
        newStart.lineNumber,
        newStart.column,
        newEnd.lineNumber,
        newEnd.column,
      );
    }
    _inlineBaseValue = current;
    _inlineCompletion = remaining.isEmpty
        ? null
        : MonacoInlineCompletion(
            insertText: remaining,
            range: shiftedRange,
            filterText: item.filterText,
          );
    return true;
  }

  ({int start, int end}) _inlineRangeOffsets(MonacoInlineCompletion item) {
    final Position caret = _controller.primarySelection.getPosition();
    final int caretOffset = _controller.model.getOffsetAt(
      caret.lineNumber,
      caret.column,
    );
    final Range? range = item.range;
    if (range == null) return (start: caretOffset, end: caretOffset);
    final int length = _controller.value.length;
    final int start = _controller.model
        .getOffsetAt(range.startLineNumber, range.startColumn)
        .clamp(0, length);
    final int end = _controller.model
        .getOffsetAt(range.endLineNumber, range.endColumn)
        .clamp(start, length);
    return (start: start, end: end);
  }

  void _acceptInlineCompletion() {
    final MonacoInlineCompletion? item = _inlineCompletion;
    if (item == null) return;
    final ({int start, int end}) offsets = _inlineRangeOffsets(item);
    final String next =
        _controller.value.substring(0, offsets.start) +
        item.insertText +
        _controller.value.substring(offsets.end);
    final int caretOffset = offsets.start + item.insertText.length;
    _suppressInline = true;
    try {
      _controller.applyTextInput(
        next,
        selectionAnchorOffset: caretOffset,
        selectionExtentOffset: caretOffset,
        closeUndoGroup: true,
      );
    } finally {
      _suppressInline = false;
    }
    _hideInlineCompletion();
  }

  void _acceptInlineCompletionPartial() {
    final MonacoInlineCompletion? item = _inlineCompletion;
    if (item == null) return;
    final String text = item.insertText;
    final RegExpMatch? match = RegExp(r'^\s*\w+').firstMatch(text);
    final String chunk = match?.group(0) ?? text.substring(0, 1);
    if (chunk.isEmpty || chunk.length >= text.length) {
      _acceptInlineCompletion();
      return;
    }
    final ({int start, int end}) offsets = _inlineRangeOffsets(item);
    final int offset = offsets.start;
    final int rangeEnd = offsets.end;
    final String next =
        _controller.value.substring(0, offset) +
        chunk +
        _controller.value.substring(rangeEnd);
    final int caretOffset = offset + chunk.length;
    _suppressInline = true;
    try {
      _controller.applyTextInput(
        next,
        selectionAnchorOffset: caretOffset,
        selectionExtentOffset: caretOffset,
        closeUndoGroup: true,
      );
    } finally {
      _suppressInline = false;
    }
    Range? shiftedRange;
    if (item.range != null) {
      final Position startPos = _controller.model.getPositionAt(caretOffset);
      final int endOffset = (rangeEnd + chunk.length).clamp(
        0,
        _controller.value.length,
      );
      final Position endPos = _controller.model.getPositionAt(endOffset);
      shiftedRange = Range(
        startPos.lineNumber,
        startPos.column,
        endPos.lineNumber,
        endPos.column,
      );
    }
    setState(() {
      _inlineCompletion = MonacoInlineCompletion(
        insertText: text.substring(chunk.length),
        range: shiftedRange,
        filterText: item.filterText,
      );
      _inlineBaseValue = _controller.value;
    });
  }

  Widget _buildInlineCompletionOverlay() {
    final MonacoInlineCompletion? item = _inlineCompletion;
    if (item == null || item.insertText.isEmpty) {
      return const SizedBox.shrink();
    }
    final Position caret = _controller.primarySelection.getPosition();
    final int caretOffset = _controller.model.getOffsetAt(
      caret.lineNumber,
      caret.column,
    );
    final ({int start, int end}) offsets = _inlineRangeOffsets(item);
    final int displayOffset = item.range == null
        ? caretOffset
        : math.min(caretOffset, offsets.start);
    final int hideEnd = item.range == null
        ? displayOffset
        : math.max(offsets.end, caretOffset);
    final double hideWidth =
        math.max(0, hideEnd - displayOffset) * _metrics.charWidth;
    final Position displayPosition = _controller.model.getPositionAt(
      displayOffset.clamp(0, _controller.value.length),
    );
    final Position viewPosition = _viewModel.modelToViewPosition(
      displayPosition,
    );
    final double left =
        (viewPosition.column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    final double top =
        _metrics.rowTop(viewPosition.lineNumber) - _scroll.scrollTop;
    final Color fg = _theme.colors.foreground;
    return Positioned(
      left: left < 0 ? 0 : left,
      top: top < 0 ? 0 : top,
      child: IgnorePointer(
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            if (hideWidth > 0)
              Positioned(
                left: 0,
                top: 0,
                width: hideWidth,
                height: _metrics.lineHeight,
                child: ColoredBox(color: _theme.colors.background),
              ),
            Text(
              item.insertText,
              key: const ValueKey<String>('monaco-inline-completion'),
              style: _textStyle.copyWith(
                color: _theme.color(
                  'editorGhostText.foreground',
                  fallback: fg.withValues(alpha: 0.45),
                ),
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _scheduleSuggest({String? inserted, bool userInitiated = true}) {
    _suggestTimer?.cancel();
    if (widget.completionService == null ||
        _controller.readOnly ||
        (_snippetSession?.isActive ?? false)) {
      return;
    }
    if (!_options.quickSuggestions || !userInitiated) return;
    if (inserted != null && inserted.isNotEmpty) {
      final String ch = inserted.substring(inserted.length - 1);
      if (!_isSuggestTriggerChar(ch)) return;
    }
    final int delay = _options.quickSuggestionsDelay.clamp(0, 5000);
    _suggestTimer = Timer(Duration(milliseconds: delay), () {
      _requestSuggestions();
    });
  }

  bool _isSuggestTriggerChar(String ch) {
    if (RegExp(r'[A-Za-z0-9_$]').hasMatch(ch)) return true;
    if (!_options.suggestOnTriggerCharacters) return false;
    final Iterable<CompletionProvider>? providers = widget
        .completionService
        ?.registry
        .providersFor(_controller.languageId);
    if (providers == null) return false;
    for (final CompletionProvider provider in providers) {
      if (provider is CompletionTriggerCharacterProvider) {
        final CompletionTriggerCharacterProvider trigger =
            provider as CompletionTriggerCharacterProvider;
        if (trigger.triggerCharacters.contains(ch)) return true;
      }
    }
    return false;
  }

  String _insertedText(String previous, String current) {
    int prefix = 0;
    while (prefix < previous.length &&
        prefix < current.length &&
        previous.codeUnitAt(prefix) == current.codeUnitAt(prefix)) {
      prefix++;
    }
    int suffix = 0;
    while (suffix < previous.length - prefix &&
        suffix < current.length - prefix &&
        previous.codeUnitAt(previous.length - 1 - suffix) ==
            current.codeUnitAt(current.length - 1 - suffix)) {
      suffix++;
    }
    if (prefix >= current.length - suffix) return '';
    return current.substring(prefix, current.length - suffix);
  }

  bool _maybeAcceptOnCommitCharacter(String inserted) {
    if (!_options.acceptSuggestionOnCommitCharacter) return false;
    if (inserted.length != 1) return false;
    final CompletionList? list = _suggestList;
    if (list == null || list.items.isEmpty) return false;
    final CompletionItem item =
        list.items[_suggestIndex.clamp(0, list.items.length - 1)];
    if (!item.commitCharacters.contains(inserted)) return false;
    _acceptSuggestion(item, commitChar: inserted, consumeTypedCommit: true);
    return true;
  }

  String _completionPrefix(Position caret) {
    final String line = _controller.model.getLineContent(caret.lineNumber);
    int index = (caret.column - 1).clamp(0, line.length);
    final int end = index;
    while (index > 0) {
      final int c = line.codeUnitAt(index - 1);
      final bool isWord =
          (c >= 0x30 && c <= 0x39) ||
          (c >= 0x41 && c <= 0x5A) ||
          (c >= 0x61 && c <= 0x7A) ||
          c == 0x5F ||
          c == 0x24;
      if (!isWord) break;
      index--;
    }
    return line.substring(index, end);
  }

  Future<void> _requestSuggestions() async {
    final CompletionService? service = widget.completionService;
    if (service == null || _controller.readOnly) return;
    final int request = ++_suggestRequest;
    final Position position = _controller.primarySelection.getPosition();
    final CompletionList? result = await service.provideCompletions(
      controller: _controller,
      position: position,
    );
    if (!mounted || request != _suggestRequest) return;
    if (result == null ||
        result.items.isEmpty ||
        _controller.primarySelection.getPosition() != position) {
      _hideSuggest();
      return;
    }
    final String prefix = _completionPrefix(position);
    final List<({CompletionItem item, int score})> scored =
        <({CompletionItem item, int score})>[];
    for (final CompletionItem item in result.items) {
      final int? score = fuzzyMatchScore(prefix, item.filterText ?? item.label);
      if (score == null) continue;
      scored.add((item: item, score: score));
    }
    if (scored.isEmpty) {
      _hideSuggest();
      return;
    }
    // 1:1: suggestions are fuzzy-filtered and ordered by score, then by
    // sortText/label, like Monaco's `CompletionModel`.
    scored.sort((
      ({CompletionItem item, int score}) a,
      ({CompletionItem item, int score}) b,
    ) {
      final int byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final String aKey = a.item.sortText ?? a.item.label;
      final String bKey = b.item.sortText ?? b.item.label;
      return aKey.compareTo(bKey);
    });
    final List<CompletionItem> filtered = <CompletionItem>[
      for (final ({CompletionItem item, int score}) entry in scored) entry.item,
    ];
    setState(() {
      _suggestList = CompletionList(
        items: filtered,
        isIncomplete: result.isIncomplete,
      );
      _suggestIndex = 0;
      _suggestVisible = true;
      _suggestBaseValue = _controller.value;
    });
  }

  void _hideSuggest() {
    _suggestTimer?.cancel();
    if (!_suggestVisible && _suggestList == null) return;
    if (!mounted) return;
    setState(() {
      _suggestVisible = false;
      _suggestList = null;
      _suggestIndex = 0;
    });
  }

  void _acceptSuggestion(
    CompletionItem item, {
    String? commitChar,
    bool consumeTypedCommit = false,
  }) {
    if (_acceptingSuggest) return;
    _acceptingSuggest = true;
    try {
      final String baseInsert = item.insertText ?? item.label;
      final String insert = commitChar == null
          ? baseInsert
          : '$baseInsert$commitChar';
      final Position caret = _controller.primarySelection.getPosition();
      final int caretOffset = _controller.model.getOffsetAt(
        caret.lineNumber,
        caret.column,
      );
      int startOffset;
      int endOffset;
      final Range? range = item.range;
      if (range != null) {
        startOffset = _controller.model.getOffsetAt(
          range.startLineNumber,
          range.startColumn,
        );
        endOffset = consumeTypedCommit
            ? caretOffset
            : _controller.model.getOffsetAt(
                range.endLineNumber,
                range.endColumn,
              );
      } else {
        final int wordEnd = consumeTypedCommit
            ? math.max(0, caretOffset - (commitChar?.length ?? 0))
            : caretOffset;
        final Position wordEndPos = _controller.model.getPositionAt(wordEnd);
        PositionRange? word;
        if (consumeTypedCommit) {
          // Look at the character before the typed commit character, not the
          // commit character itself (which is punctuation and would select
          // only itself).
          if (wordEndPos.column > 1) {
            word = wordRangeAt(
              _controller.model,
              Position(wordEndPos.lineNumber, wordEndPos.column - 1),
            );
          }
        } else {
          word = wordRangeAt(_controller.model, wordEndPos);
          if (word == null && wordEndPos.column > 1) {
            word = wordRangeAt(
              _controller.model,
              Position(wordEndPos.lineNumber, wordEndPos.column - 1),
            );
          }
        }
        startOffset = word != null
            ? _controller.model.getOffsetAt(
                word.start.lineNumber,
                word.start.column,
              )
            : wordEnd;
        endOffset = consumeTypedCommit
            ? caretOffset
            : (word != null
                  ? _controller.model.getOffsetAt(
                      word.end.lineNumber,
                      word.end.column,
                    )
                  : startOffset);
      }
      final int length = _controller.value.length;
      startOffset = startOffset.clamp(0, length);
      endOffset = endOffset.clamp(startOffset, length);
      if (item.kind == CompletionItemKind.snippet) {
        _hideSuggest();
        _controller.setSelections(<Selection>[
          Selection(
            _controller.model.getPositionAt(startOffset).lineNumber,
            _controller.model.getPositionAt(startOffset).column,
            _controller.model.getPositionAt(endOffset).lineNumber,
            _controller.model.getPositionAt(endOffset).column,
          ),
        ]);
        _snippetSession?.dispose();
        _snippetSession = SnippetSession(
          controller: _controller,
          snippet: SnippetParser.parse(insert),
        );
        _suppressSuggest = true;
        try {
          _snippetSession!.start();
        } finally {
          _suppressSuggest = false;
        }
        return;
      }
      final String value = _controller.value;
      final String next =
          value.substring(0, startOffset) + insert + value.substring(endOffset);
      final int caretAfter = startOffset + insert.length;
      _suppressSuggest = true;
      try {
        _controller.applyTextInput(
          next,
          selectionAnchorOffset: caretAfter,
          selectionExtentOffset: caretAfter,
          closeUndoGroup: true,
        );
      } finally {
        _suppressSuggest = false;
      }
      _hideSuggest();
    } finally {
      _acceptingSuggest = false;
    }
  }

  KeyEventResult _handleSuggestKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool ctrl =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final bool meta =
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    if ((ctrl || meta) && event.logicalKey == LogicalKeyboardKey.space) {
      if (shift) return KeyEventResult.ignored;
      _requestSuggestions();
      return KeyEventResult.handled;
    }
    final CompletionList? list = _suggestList;
    if (!_suggestVisible || list == null || list.items.isEmpty) {
      return KeyEventResult.ignored;
    }
    final bool hasModifier =
        ctrl ||
        meta ||
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight) ||
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final int itemCount = list.items.length;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown && !hasModifier) {
      setState(() {
        _suggestIndex = (_suggestIndex + 1) % itemCount;
      });
      _ensureSuggestVisible();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp && !hasModifier) {
      setState(() {
        _suggestIndex = (_suggestIndex - 1 + itemCount) % itemCount;
      });
      _ensureSuggestVisible();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter && !hasModifier) {
      final CompletionItem item =
          list.items[_suggestIndex.clamp(0, itemCount - 1)];
      final MonacoAcceptSuggestionOnEnter policy =
          _options.acceptSuggestionOnEnter;
      final bool accepts =
          policy == MonacoAcceptSuggestionOnEnter.on ||
          (policy == MonacoAcceptSuggestionOnEnter.smart &&
              item.kind != CompletionItemKind.snippet &&
              !(item.insertText ?? '').contains('\n'));
      if (accepts) {
        _acceptSuggestion(item);
        return KeyEventResult.handled;
      }
      _suggestRequest++;
      _hideSuggest();
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.tab && !hasModifier) {
      _acceptSuggestion(list.items[_suggestIndex]);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _suggestRequest++;
      _hideSuggest();
      return KeyEventResult.handled;
    }
    // Any other key invalidates the current list; the editor processes it and
    // the next content change may request fresh suggestions.
    _suggestRequest++;
    _hideSuggest();
    return KeyEventResult.ignored;
  }

  String _completionKindGlyph(CompletionItemKind kind) {
    switch (kind) {
      case CompletionItemKind.method:
        return 'M';
      case CompletionItemKind.function:
        return 'ƒ';
      case CompletionItemKind.constructor:
        return 'C';
      case CompletionItemKind.field:
        return 'F';
      case CompletionItemKind.variable:
        return 'V';
      case CompletionItemKind.class_:
        return 'C';
      case CompletionItemKind.interface:
        return 'I';
      case CompletionItemKind.module:
        return 'P';
      case CompletionItemKind.property:
        return 'P';
      case CompletionItemKind.value:
        return 'V';
      case CompletionItemKind.enum_:
        return 'E';
      case CompletionItemKind.keyword:
        return 'K';
      case CompletionItemKind.snippet:
        return 'S';
      case CompletionItemKind.file:
        return 'F';
      case CompletionItemKind.reference:
        return 'R';
      case CompletionItemKind.folder:
        return 'D';
      case CompletionItemKind.enumMember:
        return 'E';
      case CompletionItemKind.constant:
        return 'C';
      case CompletionItemKind.struct:
        return 'S';
      case CompletionItemKind.event:
        return 'E';
      case CompletionItemKind.operator:
        return 'O';
      case CompletionItemKind.typeParameter:
        return 'T';
      case CompletionItemKind.text:
        return 'T';
    }
  }

  void _ensureSuggestVisible() {
    void apply() {
      if (!mounted || !_suggestScrollController.hasClients) return;
      const double itemExtent = 26;
      final double target = _suggestIndex * itemExtent;
      final ScrollPosition position = _suggestScrollController.position;
      final double viewport = position.viewportDimension;
      if (target < position.pixels) {
        _suggestScrollController.jumpTo(target);
      } else if (target + itemExtent > position.pixels + viewport) {
        _suggestScrollController.jumpTo(target + itemExtent - viewport);
      }
    }

    if (_suggestScrollController.hasClients) {
      apply();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      apply();
    });
  }

  Widget _buildSuggestOverlay() {
    final CompletionList? list = _suggestList;
    if (!_suggestVisible || list == null || list.items.isEmpty) {
      return const SizedBox.shrink();
    }
    final Position caret = _controller.primarySelection.getPosition();
    final int viewLine = _viewModel.modelToViewLine(
      caret.lineNumber,
      caret.column,
    );
    final double rowTop = _metrics.rowTop(viewLine) - _scroll.scrollTop;
    final double belowTop = rowTop + _metrics.lineHeight + 2;
    const double itemExtent = 26;
    final List<CompletionItem> items = list.items;
    final int selectedIndex = _suggestIndex.clamp(0, items.length - 1);
    final CompletionItem selected = items[selectedIndex];
    final double listHeight = math.min(items.length, 8) * itemExtent;
    final double viewportWidth = _scroll.viewportWidth;
    final double viewportHeight = _scroll.viewportHeight;
    final bool placeAbove =
        belowTop + listHeight > viewportHeight && rowTop - listHeight - 2 >= 0;
    final double top = placeAbove ? rowTop - listHeight - 2 : belowTop;
    double contentWidth = 0;
    for (final CompletionItem item in items) {
      final double width =
          (item.label.length + (item.detail?.length ?? 0) + 6) * 7.0 + 46;
      if (width > contentWidth) contentWidth = width;
    }
    final double mainWidth = contentWidth.clamp(240.0, 420.0);
    final bool hasDetails =
        (selected.documentation?.isNotEmpty ?? false) ||
        (selected.detail?.isNotEmpty ?? false);
    final double detailsWidth = hasDetails ? 220 : 0;
    final double totalWidth = mainWidth + detailsWidth + 2;
    final double left =
        ((caret.column - 1) * _metrics.charWidth - _scroll.scrollLeft).clamp(
          0.0,
          math.max(0.0, viewportWidth - totalWidth - 8),
        );
    final double clampedTop = top.clamp(
      0.0,
      math.max(0.0, viewportHeight - listHeight - 2),
    );
    final Color fg = _theme.colors.foreground;
    return Positioned(
      left: left,
      top: clampedTop,
      child: Material(
        color: _suggestBackground,
        elevation: 3,
        child: Container(
          key: const ValueKey<String>('monaco-suggest'),
          width: totalWidth,
          decoration: BoxDecoration(
            border: Border.all(color: _suggestBorder),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: mainWidth,
                height: listHeight,
                child: ListView.builder(
                  controller: _suggestScrollController,
                  itemExtent: itemExtent,
                  itemCount: items.length,
                  itemBuilder: (BuildContext context, int i) {
                    final CompletionItem item = items[i];
                    return Semantics(
                      button: true,
                      excludeSemantics: true,
                      selected: i == selectedIndex,
                      label: item.detail == null
                          ? item.label
                          : '${item.label} ${item.detail}',
                      child: GestureDetector(
                        key: ValueKey<String>('monaco-suggest-item-$i'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _acceptSuggestion(item),
                        child: Container(
                          color: i == selectedIndex
                              ? _suggestSelectedBackground
                              : null,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            children: <Widget>[
                              if (_options.suggest.showIcons)
                                SizedBox(
                                  width: 16,
                                  child: Text(
                                    _completionKindGlyph(items[i].kind),
                                    style: TextStyle(
                                      color: fg.withValues(alpha: 0.6),
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              Expanded(
                                child: Text(
                                  items[i].label,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: i == selectedIndex
                                        ? _suggestSelectedForeground
                                        : fg,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              if (items[i].detail != null &&
                                  _options.suggest.showInlineDetails)
                                Text(
                                  items[i].detail!,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: fg.withValues(alpha: 0.55),
                                    fontSize: 11,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (hasDetails)
                Container(
                  key: const ValueKey<String>('monaco-suggest-details'),
                  width: detailsWidth,
                  height: listHeight,
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: fg.withValues(alpha: 0.12)),
                    ),
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (selected.detail != null &&
                            selected.detail!.isNotEmpty)
                          Text(
                            selected.detail!,
                            style: TextStyle(
                              color: fg.withValues(alpha: 0.85),
                              fontSize: 12,
                            ),
                          ),
                        if (selected.documentation != null &&
                            selected.documentation!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text.rich(
                              parseMonacoMarkdown(
                                selected.documentation!,
                                baseStyle: TextStyle(
                                  color: fg.withValues(alpha: 0.7),
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _onHoverPosition(Position? position) {
    _hoverTimer?.cancel();
    _hoverHideTimer?.cancel();
    _suggestTimer?.cancel();
    if (position == null) {
      _hoverPosition = null;
      if (_hoveredLinkIndex != -1) {
        setState(() => _hoveredLinkIndex = -1);
      }
      _scheduleHoverHide();
      return;
    }
    int linkIndex = -1;
    for (int i = 0; i < _documentLinks.length; i++) {
      if (_positionInRange(_documentLinks[i].range, position)) {
        linkIndex = i;
        break;
      }
    }
    if (linkIndex != _hoveredLinkIndex) {
      setState(() => _hoveredLinkIndex = linkIndex);
    }
    _hoverPointerOver = false;
    _hoverPosition = position;
    _hoverTimer = Timer(const Duration(milliseconds: 300), () {
      _requestHover(position);
    });
  }

  void _scheduleHoverHide() {
    if (_hover == null) return;
    _hoverHideTimer?.cancel();
    _hoverHideTimer = Timer(const Duration(milliseconds: 150), () {
      if (_hoverPointerOver) return;
      _hideHover();
    });
  }

  void _hideHover() {
    _hoverTimer?.cancel();
    _hoverHideTimer?.cancel();
    _hoverPointerOver = false;
    _hoverPosition = null;
    if (_hover != null && mounted) {
      setState(() => _hover = null);
    }
  }

  void _onScrollForHover() {
    if (_hover != null) _hideHover();
  }

  Future<void> _requestHover(Position position) async {
    final HoverService? service = widget.hoverService;
    if (service == null) return;
    final int request = ++_hoverRequest;
    final MonacoHover? result = await service.provideHover(
      controller: _controller,
      position: position,
    );
    if (!mounted || request != _hoverRequest || _hoverPosition != position) {
      return;
    }
    setState(() => _hover = result);
  }

  Widget _buildHoverOverlay() {
    final MonacoHover? hover = _hover;
    final Position? position = _hoverPosition;
    if (hover == null || hover.contents.isEmpty || position == null) {
      return const SizedBox.shrink();
    }
    final int viewLine = _viewModel.modelToViewLine(
      position.lineNumber,
      position.column,
    );
    final double left =
        (position.column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    final double rowTop = _metrics.rowTop(viewLine) - _scroll.scrollTop;
    final double top = rowTop + _metrics.lineHeight + 2;
    final int lines = hover.contents.split('\n').length;
    final double estimatedHeight = 28 + (lines * 18).clamp(0, 240).toDouble();
    final double viewportWidth = _scroll.viewportWidth;
    final double viewportHeight = _scroll.viewportHeight;
    final double maxWidth = 320;
    final bool placeAbove =
        top + estimatedHeight > viewportHeight &&
        rowTop - estimatedHeight - 2 >= 0;
    final double resolvedTop = placeAbove ? rowTop - estimatedHeight - 2 : top;
    final double maxLeft = math.max(0, viewportWidth - maxWidth - 8);
    final double resolvedLeft = left.clamp(0, maxLeft);
    final double clampedTop = resolvedTop.clamp(
      0,
      math.max(0, viewportHeight - math.min(estimatedHeight, viewportHeight)),
    );
    final Color hoverFg = _hoverForeground;
    return Positioned(
      left: resolvedLeft,
      top: clampedTop,
      child: MouseRegion(
        onEnter: (_) {
          _hoverPointerOver = true;
          _hoverHideTimer?.cancel();
        },
        onExit: (_) {
          _hoverPointerOver = false;
          _scheduleHoverHide();
        },
        child: Listener(
          onPointerDown: (_) => _hideHover(),
          child: Material(
            color: _hoverBackground,
            elevation: 3,
            child: Container(
              key: const ValueKey<String>('monaco-hover'),
              constraints: BoxConstraints(maxWidth: maxWidth),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                border: Border.all(color: _hoverBorder),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text.rich(
                parseMonacoMarkdown(
                  hover.contents,
                  baseStyle: TextStyle(color: hoverFg, fontSize: 12),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLinkTooltipOverlay() {
    if (_hoveredLinkIndex < 0 || _hoveredLinkIndex >= _documentLinks.length) {
      return const SizedBox.shrink();
    }
    final MonacoDocumentLink link = _documentLinks[_hoveredLinkIndex];
    final String? tooltip = link.tooltip;
    if (tooltip == null || tooltip.isEmpty) return const SizedBox.shrink();
    final int viewLine = _viewModel.modelToViewLine(
      link.range.startLineNumber,
      link.range.startColumn,
    );
    final double rowTop = _metrics.rowTop(viewLine) - _scroll.scrollTop;
    final double left =
        ((link.range.startColumn - 1) * _metrics.charWidth - _scroll.scrollLeft)
            .clamp(0.0, math.max(0.0, _scroll.viewportWidth - 260));
    final double below = rowTop + _metrics.lineHeight + 2;
    final bool above = below + 40 > _scroll.viewportHeight && rowTop - 42 >= 0;
    final double top = (above ? rowTop - 42 : below).clamp(
      0.0,
      math.max(0.0, _scroll.viewportHeight - 40),
    );
    final Color fg = _theme.colors.foreground;
    return Positioned(
      left: left,
      top: top,
      child: Material(
        color: _widgetBackground,
        elevation: 3,
        child: Container(
          key: const ValueKey<String>('monaco-link-tooltip'),
          constraints: const BoxConstraints(maxWidth: 260),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            border: Border.all(color: _widgetBorder),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(tooltip, style: TextStyle(color: fg, fontSize: 12)),
        ),
      ),
    );
  }

  Widget _buildColorSwatchesOverlay() {
    if (_documentColors.isEmpty) return const SizedBox.shrink();
    final Color border = _theme.colors.foreground.withValues(alpha: 0.35);
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: <Widget>[
        for (int i = 0; i < _documentColors.length; i++)
          () {
            final MonacoColorInformation info = _documentColors[i];
            final int viewLine = _viewModel.modelToViewLine(
              info.range.startLineNumber,
              info.range.startColumn,
            );
            final double top =
                _metrics.rowTop(viewLine) -
                _scroll.scrollTop +
                (_metrics.lineHeight - 10) / 2;
            final double left =
                (info.range.startColumn - 1) * _metrics.charWidth -
                _scroll.scrollLeft;
            if (top < 0 ||
                top + 10 > _scroll.viewportHeight ||
                left < 0 ||
                left + 10 > _scroll.viewportWidth) {
              return const SizedBox.shrink();
            }
            return Positioned(
              left: left,
              top: top,
              child: IgnorePointer(
                child: Container(
                  key: ValueKey<String>('monaco-color-swatch-$i'),
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: Color(info.color.argb),
                    border: Border.all(color: border),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            );
          }(),
      ],
    );
  }

  Widget _buildContentWidget(MonacoContentWidget widget) {
    final int viewLine = _viewModel.modelToViewLine(
      widget.position.lineNumber,
      widget.position.column,
    );
    final double top = _metrics.rowTop(viewLine) - _scroll.scrollTop;
    final double left =
        (widget.position.column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    return Positioned(
      left: (left < 0 ? 0 : left) + widget.offset.dx,
      top: top + widget.offset.dy,
      child: KeyedSubtree(
        key: ValueKey<String>(widget.id),
        child: Builder(builder: widget.builder),
      ),
    );
  }

  int _lineIndent(String content, int tabSize) {
    int width = 0;
    for (int i = 0; i < content.length; i++) {
      final int c = content.codeUnitAt(i);
      if (c == 0x20) {
        width++;
      } else if (c == 0x09) {
        width += tabSize - (width % tabSize);
      } else {
        break;
      }
    }
    return width;
  }

  List<({int line, String content})> _stickyLines() {
    final Document doc = _controller.model;
    final int lineCount = doc.getLineCount();
    if (lineCount <= 1) return const <({int line, String content})>[];
    int viewRow = _metrics.rowAtContentY(_scroll.scrollTop);
    final int viewCount = _viewModel.viewLineCount;
    if (viewCount <= 0) return const <({int line, String content})>[];
    if (viewRow < 1) viewRow = 1;
    if (viewRow > viewCount) viewRow = viewCount;
    final int topLine = _viewModel.getLine(viewRow).modelLineNumber;
    final int tabSize = _controller.tabSize;
    int targetIndent = _lineIndent(doc.getLineContent(topLine), tabSize);
    final List<int> ancestors = <int>[];
    for (int line = topLine - 1; line >= 1; line--) {
      final String content = doc.getLineContent(line);
      if (content.trim().isEmpty) continue;
      final int indent = _lineIndent(content, tabSize);
      if (indent < targetIndent) {
        ancestors.add(line);
        targetIndent = indent;
        if (ancestors.length >= 5 || targetIndent == 0) break;
      }
    }
    if (ancestors.isEmpty) return const <({int line, String content})>[];
    ancestors.sort();
    return <({int line, String content})>[
      for (final int line in ancestors)
        (line: line, content: doc.getLineContent(line)),
    ];
  }

  Widget _buildStickyScroll({
    required double gutterWidth,
    required double glyphWidth,
  }) {
    final List<({int line, String content})> lines = _stickyLines();
    if (lines.isEmpty) return const SizedBox.shrink();
    final Color fg = _theme.colors.foreground;
    final Color lineNumberColor = _theme.color(
      'editorLineNumber.foreground',
      fallback: fg.withValues(alpha: 0.55),
    );
    final Document doc = _controller.model;
    final int totalLines = doc.getLineCount();
    return Container(
      key: const ValueKey<String>('monaco-sticky-scroll'),
      decoration: BoxDecoration(
        color: _theme.color(
          'editorStickyScroll.background',
          fallback: _theme.colors.background,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final ({int line, String content}) entry in lines)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                final int viewLine = _viewModel.modelToViewLine(entry.line, 1);
                _scroll.setScrollPosition(
                  top: _metrics.rowTop(viewLine) - _metrics.paddingTop,
                );
              },
              child: SizedBox(
                height: _metrics.lineHeight,
                child: Row(
                  children: <Widget>[
                    if (glyphWidth > 0) SizedBox(width: glyphWidth),
                    SizedBox(
                      width: gutterWidth - _lineNumberPadding,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          '${entry.line}',
                          maxLines: 1,
                          style: _textStyle.copyWith(color: lineNumberColor),
                        ),
                      ),
                    ),
                    SizedBox(width: _lineNumberPadding),
                    Expanded(
                      child: _stickyLineText(
                        entry.line,
                        entry.content,
                        doc,
                        totalLines,
                        fg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _stickyLineText(
    int lineNumber,
    String content,
    Document doc,
    int totalLines,
    Color fallback,
  ) {
    final List<SyntaxSpan> spans =
        widget.highlighter?.spansFor(
          lineNumber,
          (int line) => doc.getLineContent(line),
          totalLines: totalLines,
        ) ??
        const <SyntaxSpan>[];
    if (spans.isEmpty) {
      return Text(
        content,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: _textStyle.copyWith(color: fallback.withValues(alpha: 0.88)),
      );
    }
    return Text.rich(
      TextSpan(
        style: _textStyle.copyWith(color: fallback.withValues(alpha: 0.88)),
        children: <InlineSpan>[
          for (final SyntaxSpan span in spans)
            TextSpan(
              text: content.substring(
                span.start.clamp(0, content.length),
                span.end.clamp(0, content.length),
              ),
              style: TextStyle(
                color: Color(span.foreground),
                fontStyle: span.isItalic ? FontStyle.italic : FontStyle.normal,
                fontWeight: span.isBold ? FontWeight.w700 : FontWeight.w400,
                decoration: span.isUnderline
                    ? TextDecoration.underline
                    : span.isStrikethrough
                    ? TextDecoration.lineThrough
                    : TextDecoration.none,
              ),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  /// Renders the staged IME preedit without writing it into the document.
  Widget _buildPreeditOverlay() {
    final EditorInputBridge? bridge = _inputBridge;
    if (bridge == null ||
        !bridge.isDeferredComposition ||
        bridge.preeditText.isEmpty) {
      return const SizedBox.shrink();
    }
    final int offset = bridge.preeditStartOffset.clamp(
      0,
      _controller.value.length,
    );
    final Position modelPosition = _controller.model.getPositionAt(offset);
    final Position viewPosition = _viewModel.modelToViewPosition(modelPosition);
    final double top =
        _metrics.rowTop(viewPosition.lineNumber) - _scroll.scrollTop;
    final double left =
        (viewPosition.column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    return Stack(
      children: <Widget>[
        Positioned(
          left: left,
          top: top,
          child: Container(
            key: const ValueKey<String>('monaco-preedit'),
            color: _theme.colors.background,
            child: Text(
              bridge.preeditText,
              maxLines: 1,
              softWrap: false,
              style: _textStyle.copyWith(decoration: TextDecoration.underline),
            ),
          ),
        ),
      ],
    );
  }

  void _zoomBy(double steps) {
    final MonacoEditorOptions options = _controller.options;
    final int next = (options.zoomLevel + steps.round()).clamp(-5, 20);
    if (next == options.zoomLevel) return;
    _controller.options = options.copyWith(zoomLevel: next);
  }

  double _gutterWidth() {
    final MonacoEditorOptions options = _options;
    final int digits = _controller.model.getLineCount().toString().length;
    final int digitCount = digits < _lineNumbersMinChars
        ? _lineNumbersMinChars
        : digits;
    final ({String family, List<String> fallback}) resolved =
        resolveMonacoFontFamily(options.fontFamily);
    final double effectiveFontSize =
        options.fontSize * (1 + options.zoomLevel * 0.1);
    final double perDigit = measureDigitWidth(
      fontSize: effectiveFontSize,
      fontFamily: resolved.family,
      fontFamilyFallback: resolved.fallback.isEmpty ? null : resolved.fallback,
      letterSpacing: options.letterSpacing,
    );
    final double width = digitCount * perDigit + _lineNumberPadding;
    return width < _minGutterWidth ? _minGutterWidth : width;
  }

  /// 1:1: `EditorLayoutInfoComputer`'s minimap width formula:
  /// `min(minimapMaxColumn * minimapCharWidth, floor(remaining * minimapCharWidth / (charWidth + minimapCharWidth)) + MINIMAP_GUTTER_WIDTH)`.
  double _minimapWidth(
    double totalWidth,
    double gutterWidth,
    double glyphWidth,
  ) {
    const double minimapGutterWidth = 8;
    const double minimapMaxColumn = 120;
    const double minimapCharWidth = 1;
    const double verticalScrollbarWidth = 14;
    final double remaining =
        totalWidth - gutterWidth - glyphWidth - verticalScrollbarWidth - 2;
    final double maxWidth = minimapMaxColumn * minimapCharWidth;
    final double width = math.min(
      maxWidth,
      math.max(
            0,
            ((remaining * minimapCharWidth) /
                    (_metrics.charWidth + minimapCharWidth))
                .floorToDouble(),
          ) +
          minimapGutterWidth,
    );
    return width.clamp(40, maxWidth);
  }

  @override
  Widget build(BuildContext context) {
    final MonacoEditorOptions options = _options;
    final Document document = _controller.model;
    final double gutterWidth = _gutterWidth();
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double glyphWidth = options.glyphMargin ? _metrics.lineHeight : 0;
        final double minimapWidth = options.minimap
            ? _minimapWidth(constraints.maxWidth, gutterWidth, glyphWidth)
            : 0;
        return Semantics(
          label:
              widget.semanticLabel ??
              (options.ariaLabel != 'Editor content'
                  ? options.ariaLabel
                  : '${document.getLineCount()} lines of ${_controller.languageId}'),
          hint: options.readOnly && options.readOnlyMessage != null
              ? options.readOnlyMessage
              : null,
          child: Stack(
            children: <Widget>[
              Padding(
                padding: EdgeInsets.only(
                  top:
                      (_findVisible ? (_findReplaceVisible ? 80 : 40) : 0) +
                      (_codeLenses.any(
                            (MonacoCodeLens lens) => lens.command != null,
                          )
                          ? 22
                          : 0),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (options.glyphMargin)
                      EditorGlyphMargin(
                        document: document,
                        metrics: _metrics,
                        scroll: _scroll,
                        colors: _theme.colors,
                        markers: widget.glyphMarkers,
                        viewModel: _viewModel,
                        width: _metrics.lineHeight,
                      ),
                    if (options.lineNumbers)
                      EditorLineNumberGutter(
                        document: document,
                        metrics: _metrics,
                        scroll: _scroll,
                        width: gutterWidth,
                        padding: _lineNumberPadding,
                        colors: _theme.colors,
                        textStyle: _textStyle,
                        viewModel: _viewModel,
                        lineNumberColor: _theme.color(
                          'editorLineNumber.foreground',
                          fallback: _theme.colors.foreground.withValues(
                            alpha: 0.55,
                          ),
                        ),
                        activeLineNumber:
                            options.renderLineHighlight ==
                                    MonacoRenderLineHighlight.gutter ||
                                options.renderLineHighlight ==
                                    MonacoRenderLineHighlight.all
                            ? _controller.primarySelection
                                  .getPosition()
                                  .lineNumber
                            : null,
                        activeLineNumberColor: _theme.color(
                          'editorLineNumber.activeForeground',
                          fallback: _theme.colors.foreground,
                        ),
                        showLineHighlight:
                            options.renderLineHighlight ==
                                MonacoRenderLineHighlight.gutter ||
                            options.renderLineHighlight ==
                                MonacoRenderLineHighlight.all,
                        onLineTap: _handleGutterLineTap,
                        wheelSensitivity: options.mouseWheelScrollSensitivity,
                        fastScrollSensitivity: options.fastScrollSensitivity,
                        scrollPredominantAxis: options.scrollPredominantAxis,
                      ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (BuildContext context, BoxConstraints constraints) {
                          _syncViewportWrapWidth(constraints.maxWidth);
                          return Focus(
                            canRequestFocus: false,
                            skipTraversal: true,
                            onKeyEvent: _handleFindKeyEvent,
                            child: Stack(
                              children: <Widget>[
                                Positioned.fill(
                                  child: DragTarget<String>(
                                    onWillAcceptWithDetails:
                                        (DragTargetDetails<String> details) =>
                                            details.data.isNotEmpty &&
                                            !options.readOnly,
                                    onAcceptWithDetails:
                                        (DragTargetDetails<String> details) {
                                          _controller.executeCommand(
                                            'editor.action.dropText',
                                            details.data,
                                          );
                                        },
                                    builder:
                                        (
                                          BuildContext context,
                                          List<String?> candidateData,
                                          List<dynamic> rejectedData,
                                        ) {
                                          return Semantics(
                                            key: const ValueKey<String>(
                                              'monaco-editor-semantics',
                                            ),
                                            container: true,
                                            textField: true,
                                            multiline: true,
                                            readOnly:
                                                options.readOnly ||
                                                options.domReadOnly,
                                            value: _controller.value,
                                            child: MonacoEditorView(
                                              document: document,
                                              controller: _controller,
                                              metrics: _metrics,
                                              textStyle: _textStyle,
                                              colors: _theme.colors,
                                              scrollState: _scroll,
                                              showCurrentLine:
                                                  options.renderLineHighlight ==
                                                      MonacoRenderLineHighlight
                                                          .line ||
                                                  options.renderLineHighlight ==
                                                      MonacoRenderLineHighlight
                                                          .all,
                                              cursorStyle: _editorCursorStyle(
                                                options.cursorStyle,
                                              ),
                                              cursorBlinking:
                                                  _editorCursorBlinking(
                                                    options.cursorBlinking,
                                                  ),
                                              cursorWidth:
                                                  options.cursorWidth == 0
                                                  ? 2
                                                  : options.cursorWidth,
                                              showIndentGuides:
                                                  options.showIndentGuides,
                                              tabSize: _controller.tabSize,
                                              showScrollbars:
                                                  options.showScrollbars,
                                              scrollBeyondLastLine:
                                                  options.scrollBeyondLastLine,
                                              scrollBeyondLastColumn: options
                                                  .scrollBeyondLastColumn,
                                              mouseWheelScrollSensitivity: options
                                                  .mouseWheelScrollSensitivity,
                                              fastScrollSensitivity:
                                                  options.fastScrollSensitivity,
                                              scrollPredominantAxis:
                                                  options.scrollPredominantAxis,
                                              focusable: true,
                                              focusNode: _focus,
                                              autofocus: widget.autofocus,
                                              // The editable editor subscribes to controller events itself;
                                              // the view must not double-report selections to the host.
                                              highlighter: widget.highlighter,
                                              bracketColorizer:
                                                  _bracketColorizer,
                                              bracketColorPalette:
                                                  _theme.bracketPalette,
                                              viewModel: _viewModel,
                                              decorations: _decorations(),
                                              showCaretWhenUnfocused: false,
                                              onContextMenu: _showContextMenu,
                                              rulerMarkers: _rulerMarkers(),
                                              renderWhitespace:
                                                  options.renderWhitespace,
                                              whitespaceColor: _theme.color(
                                                'editorWhitespace.foreground',
                                                fallback: const Color(
                                                  0x33333333,
                                                ),
                                              ),
                                              onZoomChange:
                                                  options.mouseWheelZoom
                                                  ? _zoomBy
                                                  : null,
                                              onHoverPosition: _onHoverPosition,
                                              onLinkActivated:
                                                  widget.documentLinkService ==
                                                          null &&
                                                      widget.definitionService ==
                                                          null
                                                  ? null
                                                  : _handleLinkActivated,
                                              transformSpans:
                                                  widget.semanticTokensService ==
                                                      null
                                                  ? null
                                                  : _transformSpans,
                                              inlayHints: _editorInlayHints(),
                                              multiCursorModifier:
                                                  options.multiCursorModifier,
                                              extraKeybindings:
                                                  <KeybindingRule>[
                                                    ...widget.extraKeybindings,
                                                    ..._monaco.keybindingRules,
                                                  ],
                                              onPreviewKeyEvent:
                                                  _handlePreviewKeyEvent,
                                            ),
                                          );
                                        },
                                  ),
                                ),
                                if (widget.contentWidgets.isNotEmpty)
                                  Positioned.fill(
                                    child: ListenableBuilder(
                                      listenable: _scroll,
                                      builder:
                                          (
                                            BuildContext context,
                                            Widget? child,
                                          ) {
                                            return Stack(
                                              clipBehavior: Clip.hardEdge,
                                              children: <Widget>[
                                                for (final MonacoContentWidget
                                                    contentWidget
                                                    in widget.contentWidgets)
                                                  _buildContentWidget(
                                                    contentWidget,
                                                  ),
                                              ],
                                            );
                                          },
                                    ),
                                  ),
                                if (_documentColors.isNotEmpty)
                                  Positioned.fill(
                                    child: ListenableBuilder(
                                      listenable: _scroll,
                                      builder: (
                                        BuildContext context,
                                        Widget? child,
                                      ) => _buildColorSwatchesOverlay(),
                                    ),
                                  ),
                                if (_hoveredLinkIndex >= 0)
                                  Positioned.fill(
                                    child: Stack(
                                      children: <Widget>[
                                        _buildLinkTooltipOverlay(),
                                      ],
                                    ),
                                  ),
                                if (_hover != null)
                                  Positioned.fill(
                                    child: Stack(
                                      children: <Widget>[_buildHoverOverlay()],
                                    ),
                                  ),
                                if (_inlineCompletion != null)
                                  Positioned.fill(
                                    child: Stack(
                                      children: <Widget>[
                                        _buildInlineCompletionOverlay(),
                                      ],
                                    ),
                                  ),
                                if (_suggestVisible)
                                  Positioned.fill(
                                    child: Stack(
                                      children: <Widget>[
                                        _buildSuggestOverlay(),
                                      ],
                                    ),
                                  ),
                                if (_signatureHelp != null)
                                  Positioned.fill(
                                    child: Stack(
                                      children: <Widget>[
                                        _buildSignatureHelpOverlay(),
                                      ],
                                    ),
                                  ),
                                if (_symbolPickerVisible)
                                  Positioned.fill(
                                    child: Stack(
                                      children: <Widget>[
                                        _buildSymbolPickerOverlay(),
                                      ],
                                    ),
                                  ),
                                if (_locationPickerVisible)
                                  Positioned.fill(
                                    child: Stack(
                                      children: <Widget>[
                                        _buildLocationPickerOverlay(),
                                      ],
                                    ),
                                  ),
                                if (_codeActionPickerVisible)
                                  Positioned.fill(
                                    child: Stack(
                                      children: <Widget>[
                                        _buildCodeActionPickerOverlay(),
                                      ],
                                    ),
                                  ),
                                if (options.rulers.isNotEmpty)
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: ListenableBuilder(
                                        listenable: _scroll,
                                        builder:
                                            (
                                              BuildContext context,
                                              Widget? child,
                                            ) {
                                              return CustomPaint(
                                                key: const ValueKey<String>(
                                                  'monaco-rulers',
                                                ),
                                                painter: _RulerPainter(
                                                  rulers: options.rulers,
                                                  charWidth: _metrics.charWidth,
                                                  scrollLeft:
                                                      _scroll.scrollLeft,
                                                  scrollTop: _scroll.scrollTop,
                                                  contentHeight:
                                                      _scroll.contentHeight,
                                                  color: _theme.color(
                                                    'editorRuler.foreground',
                                                    fallback: _theme
                                                        .colors
                                                        .foreground
                                                        .withValues(
                                                          alpha: 0.14,
                                                        ),
                                                  ),
                                                ),
                                              );
                                            },
                                      ),
                                    ),
                                  ),
                                if (options.placeholder != null &&
                                    options.placeholder!.isNotEmpty &&
                                    _controller.value.isEmpty)
                                  Positioned(
                                    left: 8,
                                    top: 6,
                                    child: IgnorePointer(
                                      child: Text(
                                        options.placeholder!,
                                        style: _textStyle.copyWith(
                                          color: _theme.color(
                                            'editor.placeholder.foreground',
                                            fallback: _theme.colors.foreground
                                                .withValues(alpha: 0.4),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                for (final MonacoOverlayWidget overlay
                                    in widget.overlayWidgets)
                                  Positioned.fill(
                                    child: Transform.translate(
                                      offset: overlay.offset,
                                      child: Align(
                                        alignment: overlay.alignment,
                                        child: KeyedSubtree(
                                          key: ValueKey<String>(overlay.id),
                                          child: Builder(
                                            builder: overlay.builder,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                if ((_inputBridge?.isDeferredComposition ??
                                        false) &&
                                    (_inputBridge?.preeditText.isNotEmpty ??
                                        false))
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: ListenableBuilder(
                                        listenable: _scroll,
                                        builder: (
                                          BuildContext context,
                                          Widget? child,
                                        ) => _buildPreeditOverlay(),
                                      ),
                                    ),
                                  ),
                                if (_findVisible)
                                  Positioned(
                                    top: 0,
                                    right: 8,
                                    child: _buildFindBar(),
                                  ),
                                if (_gotoLineVisible)
                                  Positioned(
                                    top: 8,
                                    left: 0,
                                    right: 0,
                                    child: Align(
                                      alignment: Alignment.topCenter,
                                      child: _buildGotoLineBar(),
                                    ),
                                  ),
                                if (_renameVisible)
                                  Positioned(
                                    top: 8,
                                    left: 0,
                                    right: 0,
                                    child: Align(
                                      alignment: Alignment.topCenter,
                                      child: _buildRenameBar(),
                                    ),
                                  ),
                                if (_workspaceQueryVisible)
                                  Positioned(
                                    top: 8,
                                    left: 0,
                                    right: 0,
                                    child: Align(
                                      alignment: Alignment.topCenter,
                                      child: _buildWorkspaceQueryBar(),
                                    ),
                                  ),
                                if (_contextMenuPosition != null)
                                  Positioned.fill(
                                    child: GestureDetector(
                                      key: const ValueKey<String>(
                                        'monaco-context-menu-barrier',
                                      ),
                                      behavior: HitTestBehavior.opaque,
                                      onTap: _closeContextMenu,
                                      onSecondaryTap: _closeContextMenu,
                                    ),
                                  ),
                                _positionedContextMenu(),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    if (options.minimap)
                      EditorMinimap(
                        document: document,
                        scroll: _scroll,
                        colors: _theme.colors,
                        width: minimapWidth,
                        lineHeight: _metrics.lineHeight,
                      ),
                  ],
                ),
              ),
              if (_codeLenses.any(
                (MonacoCodeLens lens) => lens.command != null,
              ))
                Positioned(
                  top: _findVisible ? (_findReplaceVisible ? 80 : 40) : 0,
                  left: 0,
                  right: 0,
                  child: _buildCodeLensBand(),
                ),
              _buildFoldControls(
                glyphWidth: glyphWidth,
                gutterWidth: gutterWidth,
              ),
              if (options.stickyScroll)
                Positioned(
                  top: 0,
                  left: 0,
                  right: minimapWidth,
                  // Sticky lines are interactive (click jumps to the line, like
                  // Monaco's sticky scroll widget); do not wrap in IgnorePointer.
                  child: ListenableBuilder(
                    listenable: _scroll,
                    builder: (BuildContext context, Widget? child) =>
                        _buildStickyScroll(
                          gutterWidth: gutterWidth,
                          glyphWidth: glyphWidth,
                        ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _RulerPainter extends CustomPainter {
  const _RulerPainter({
    required this.rulers,
    required this.charWidth,
    required this.scrollLeft,
    required this.scrollTop,
    required this.contentHeight,
    required this.color,
  });

  final List<int> rulers;
  final double charWidth;
  final double scrollLeft;
  final double scrollTop;
  final double contentHeight;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (charWidth <= 0) return;
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    final double top = math.max(0, -scrollTop);
    final double bottom = math.min(size.height, contentHeight - scrollTop);
    if (bottom <= top) return;
    for (final int column in rulers) {
      final double x = column * charWidth - scrollLeft;
      if (x < 0 || x > size.width) continue;
      canvas.drawLine(Offset(x, top), Offset(x, bottom), paint);
    }
  }

  @override
  bool shouldRepaint(_RulerPainter oldDelegate) =>
      oldDelegate.charWidth != charWidth ||
      oldDelegate.scrollLeft != scrollLeft ||
      oldDelegate.scrollTop != scrollTop ||
      oldDelegate.contentHeight != contentHeight ||
      oldDelegate.color != color ||
      oldDelegate.rulers != rulers;
}
