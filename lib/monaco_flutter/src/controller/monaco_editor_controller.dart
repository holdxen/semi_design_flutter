import 'package:flutter/foundation.dart' show ChangeNotifier, VoidCallback;

import '../engine/engine_binding.dart';
import '../engine/text_model_engine_binding.dart';
import '../find/search_match.dart';
import '../host/i_monaco_host.dart';
import '../input/clipboard.dart';
import '../render/decorations.dart';
import '../render/overlays.dart';
import '../render/tokens.dart';
import 'editor_command.dart';
import 'monaco_editor_options.dart';
import 'monaco_theme.dart';
import '../theme/monaco_theme_bridge.dart';

/// 1-based position inside the editor.
class MonacoPosition {
  const MonacoPosition(this.lineNumber, this.column);

  final int lineNumber;
  final int column;

  @override
  bool operator ==(Object other) =>
      other is MonacoPosition &&
      other.lineNumber == lineNumber &&
      other.column == column;

  @override
  int get hashCode => Object.hash(lineNumber, column);

  @override
  String toString() => 'MonacoPosition($lineNumber, $column)';
}

/// A selection between [anchor] and [active] (both 1-based).
class MonacoSelection {
  const MonacoSelection(this.anchor, this.active);

  final MonacoPosition anchor;
  final MonacoPosition active;

  bool get isEmpty => anchor == active;

  static MonacoSelection caret(MonacoPosition position) =>
      MonacoSelection(position, position);

  @override
  bool operator ==(Object other) =>
      other is MonacoSelection && other.anchor == anchor && other.active == active;

  @override
  int get hashCode => Object.hash(anchor, active);
}

/// Owns editor state and drives the (M0 in-memory) engine binding.
///
/// The controller is render-agnostic: it exposes plain Dart state and notifies
/// listeners. The Flutter widget listens and repaints.
class MonacoEditorController extends ChangeNotifier {
  MonacoEditorController({
    String text = '',
    this._languageId = 'plaintext',
    this._options = const MonacoEditorOptions(),
    MonacoTheme? theme,
    EngineBinding? binding,
  })  : _theme = theme ?? MonacoThemeBridge.light(),
        _binding = binding ?? TextModelEngineBinding(text) {
    if (binding != null) {
      _binding.setText(text);
    }
    _selection = MonacoSelection.caret(const MonacoPosition(1, 1));
  }

  final EngineBinding _binding;
  String _languageId;
  MonacoEditorOptions _options;
  MonacoTheme _theme;
  late MonacoSelection _selection;
  final List<MonacoSelection> _extraSelections = <MonacoSelection>[];
  IMonacoHost? _host;
  int _version = 0;
  final List<_EditSnapshot> _undoStack = <_EditSnapshot>[];
  final List<_EditSnapshot> _redoStack = <_EditSnapshot>[];
  bool _coalescing = false;
  static const int _maxUndo = 100;

  /// Monotonically increasing counter bumped on every content edit.
  ///
  /// Rendering caches (e.g. [LineLayoutCache]) compare against this to know
  /// when to invalidate laid-out line painters.
  int get version => _version;

  bool get readOnly => _options.readOnly;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  final EditorCommandRegistry _commands = EditorCommandRegistry.standard();

  /// The command registry backing [executeCommand]; register custom commands
  /// here (e.g. `controller.commands.register(...)`).
  EditorCommandRegistry get commands => _commands;

  /// Executes the registered command [id]. Returns false if unknown/disabled.
  bool executeCommand(
    String id, {
    EditorClipboard clipboard = const PlatformEditorClipboard(),
    VoidCallback? onChanged,
  }) {
    return _commands.execute(
      id,
      EditorCommandContext(
        controller: this,
        clipboard: clipboard,
        onChanged: onChanged,
      ),
    );
  }

  // --- Search highlights & find widget visibility -------------------------

  List<SearchMatch> _searchMatches = const <SearchMatch>[];
  int _currentSearchMatch = -1;
  bool _findVisible = false;

  List<SearchMatch> get searchMatches => _searchMatches;
  int get currentSearchMatch => _currentSearchMatch;
  bool get findVisible => _findVisible;

  void setSearchHighlights(List<SearchMatch> matches, {int current = -1}) {
    _searchMatches = matches;
    _currentSearchMatch = current;
    notifyListeners();
  }

  void clearSearchHighlights() {
    if (_searchMatches.isEmpty && _currentSearchMatch == -1) return;
    _searchMatches = const <SearchMatch>[];
    _currentSearchMatch = -1;
    notifyListeners();
  }

  void setFindVisible(bool visible) {
    if (visible == _findVisible) return;
    _findVisible = visible;
    notifyListeners();
  }

  void toggleFind() => setFindVisible(!_findVisible);

  // --- Decorations --------------------------------------------------------

  List<MonacoDecoration> _decorations = const <MonacoDecoration>[];
  List<MonacoDecoration> get decorations => _decorations;

  /// Replaces the current decoration set (backgrounds / overview markers).
  void setDecorations(List<MonacoDecoration> decorations) {
    _decorations = decorations;
    notifyListeners();
  }

  // --- Syntax highlighting & ghost text -----------------------------------

  SyntaxHighlighter? _highlighter;
  SyntaxHighlighter? get highlighter => _highlighter;

  void setHighlighter(SyntaxHighlighter? highlighter) {
    if (identical(highlighter, _highlighter)) return;
    _highlighter = highlighter;
    notifyListeners();
  }

  String? _ghostText;
  String? get ghostText => _ghostText;

  void setGhostText(String? text) {
    if (text == _ghostText) return;
    _ghostText = text;
    notifyListeners();
  }

  // --- Overlays: inlay hints / hover / suggest ----------------------------

  List<InlayHint> _inlayHints = const <InlayHint>[];
  List<InlayHint> get inlayHints => _inlayHints;

  void setInlayHints(List<InlayHint> hints) {
    _inlayHints = hints;
    notifyListeners();
  }

  HoverInfo? _hoverInfo;
  HoverInfo? get hoverInfo => _hoverInfo;

  void setHover(HoverInfo? info) {
    _hoverInfo = info;
    notifyListeners();
  }

  SuggestState? _suggestState;
  SuggestState? get suggestState => _suggestState;

  void showSuggestions(List<SuggestItem> items,
      {required int line, required int column}) {
    if (items.isEmpty) {
      _suggestState = null;
    } else {
      _suggestState =
          SuggestState(items: items, line: line, column: column);
    }
    notifyListeners();
  }

  void hideSuggestions() {
    if (_suggestState == null) return;
    _suggestState = null;
    notifyListeners();
  }

  void selectNextSuggest() {
    final SuggestState? s = _suggestState;
    if (s == null || s.isEmpty) return;
    _suggestState = s.copyWith(selectedIndex: (s.selectedIndex + 1) % s.items.length);
    notifyListeners();
  }

  void selectPrevSuggest() {
    final SuggestState? s = _suggestState;
    if (s == null || s.isEmpty) return;
    _suggestState = s.copyWith(
        selectedIndex: (s.selectedIndex - 1 + s.items.length) % s.items.length);
    notifyListeners();
  }

  void selectSuggestIndex(int index) {
    final SuggestState? s = _suggestState;
    if (s == null || s.isEmpty) return;
    _suggestState = s.copyWith(selectedIndex: index.clamp(0, s.items.length - 1));
    notifyListeners();
  }

  void acceptSuggest() {
    final SuggestState? s = _suggestState;
    if (s == null || s.isEmpty) return;
    final SuggestItem item = s.selected;
    _suggestState = null;
    insertText(item.insertText);
  }

  // --- Peek view ----------------------------------------------------------

  PeekState? _peek;
  PeekState? get peek => _peek;

  /// Shows the peek widget for [state] (no-op when it has no locations).
  void showPeek(PeekState state) {
    _peek = state.isEmpty ? null : state;
    notifyListeners();
  }

  void hidePeek() {
    if (_peek == null) return;
    _peek = null;
    notifyListeners();
  }

  void peekNext() {
    final PeekState? p = _peek;
    if (p == null || p.count <= 1) return;
    _peek = p.copyWith(index: (p.index + 1) % p.count);
    notifyListeners();
  }

  void peekPrevious() {
    final PeekState? p = _peek;
    if (p == null || p.count <= 1) return;
    _peek = p.copyWith(index: (p.index - 1 + p.count) % p.count);
    notifyListeners();
  }

  // --- Folding ------------------------------------------------------------

  List<FoldingRegion> _foldingRegions = const <FoldingRegion>[];
  final Set<int> _collapsedStarts = <int>{};
  int _foldVersion = 0;
  List<int>? _visibleCache;
  int _visibleCacheVersion = -1;
  int _visibleCacheFold = -1;

  List<FoldingRegion> get foldingRegions => _foldingRegions;
  Set<int> get collapsedFoldStarts => Set<int>.unmodifiable(_collapsedStarts);

  void setFoldingRegions(List<FoldingRegion> regions) {
    _foldingRegions = regions;
    final Set<int> valid = regions.map((FoldingRegion r) => r.startLine).toSet();
    _collapsedStarts.retainWhere(valid.contains);
    _foldVersion++;
    notifyListeners();
  }

  bool isFoldStart(int lineNumber) =>
      _foldingRegions.any((FoldingRegion r) => r.startLine == lineNumber);

  FoldingRegion? foldAt(int lineNumber) {
    for (final FoldingRegion r in _foldingRegions) {
      if (r.startLine == lineNumber) return r;
    }
    return null;
  }

  bool isFolded(int startLine) => _collapsedStarts.contains(startLine);

  void toggleFold(int startLine) {
    if (!isFoldStart(startLine)) return;
    if (!_collapsedStarts.remove(startLine)) {
      _collapsedStarts.add(startLine);
    }
    _foldVersion++;
    notifyListeners();
  }

  void collapse(int startLine) {
    if (!isFoldStart(startLine) || _collapsedStarts.contains(startLine)) return;
    _collapsedStarts.add(startLine);
    _foldVersion++;
    notifyListeners();
  }

  void expand(int startLine) {
    if (_collapsedStarts.remove(startLine)) {
      _foldVersion++;
      notifyListeners();
    }
  }

  void expandAll() {
    if (_collapsedStarts.isEmpty) return;
    _collapsedStarts.clear();
    _foldVersion++;
    notifyListeners();
  }

  /// Document lines currently visible (folded regions hidden), cached per
  /// content version + fold version.
  List<int> get visibleLines {
    final List<int>? cached = _visibleCache;
    if (cached != null &&
        _visibleCacheVersion == _version &&
        _visibleCacheFold == _foldVersion) {
      return cached;
    }

    final List<int> out;
    if (_collapsedStarts.isEmpty || _foldingRegions.isEmpty) {
      out = List<int>.generate(lineCount, (int i) => i + 1);
    } else {
      final Map<int, FoldingRegion> byStart = <int, FoldingRegion>{
        for (final FoldingRegion r in _foldingRegions) r.startLine: r,
      };
      final List<int> lines = <int>[];
      int line = 1;
      while (line <= lineCount) {
        lines.add(line);
        final FoldingRegion? r = byStart[line];
        if (r != null && _collapsedStarts.contains(line) && r.endLine > line) {
          line = r.endLine + 1;
        } else {
          line++;
        }
      }
      out = lines;
    }

    _visibleCache = out;
    _visibleCacheVersion = _version;
    _visibleCacheFold = _foldVersion;
    return out;
  }

  int get visibleLineCount => visibleLines.length;

  EngineBinding get engine => _binding;
  String get languageId => _languageId;
  MonacoEditorOptions get options => _options;
  MonacoTheme get theme => _theme;
  MonacoSelection get selection => _selection;

  /// All selections, with the primary selection last.
  List<MonacoSelection> get selections =>
      <MonacoSelection>[..._extraSelections, _selection];

  bool get hasMultipleSelections => _extraSelections.isNotEmpty;
  int get selectionCount => _extraSelections.length + 1;

  IMonacoHost? get host => _host;

  String get text => _binding.text;
  int get lineCount => _binding.lineCount;
  String lineAt(int lineNumber) => _binding.lineAt(lineNumber);
  int lineLength(int lineNumber) => _binding.lineLength(lineNumber);

  /// Widest line length, used for content sizing (cached per content version).
  int get widestLineLength {
    if (_widestCacheVersion == _version) return _widestCache;
    int widest = 1;
    for (int i = 1; i <= lineCount; i++) {
      final int len = lineLength(i);
      if (len > widest) widest = len;
    }
    _widestCache = widest;
    _widestCacheVersion = _version;
    return widest;
  }

  int _widestCacheVersion = -1;
  int _widestCache = 1;

  void attachHost(IMonacoHost? host) {
    _host = host;
  }

  void setText(String text) {
    if (text == _binding.text) return;
    _binding.setText(text);
    _version++;
    _undoStack.clear();
    _redoStack.clear();
    _coalescing = false;
    _selection = _clampSelection(_selection);
    notifyListeners();
  }

  void setSelection(MonacoSelection selection) {
    final MonacoSelection clamped = _clampSelection(selection);
    final bool hadExtras = _extraSelections.isNotEmpty;
    if (clamped == _selection && !hadExtras) return;
    _extraSelections.clear();
    _selection = clamped;
    notifyListeners();
  }

  void setCursor(MonacoPosition position) {
    setSelection(MonacoSelection.caret(position));
  }

  void setOptions(MonacoEditorOptions options) {
    if (identical(options, _options)) return;
    _options = options;
    notifyListeners();
  }

  void setTheme(MonacoTheme theme) {
    _theme = theme;
    notifyListeners();
  }

  void setLanguageId(String languageId) {
    _languageId = languageId;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Offset <-> position conversion
  // ---------------------------------------------------------------------------

  /// UTF-16 offset of [position] within the document.
  int offsetAt(MonacoPosition position) {
    final MonacoPosition p = _clampPosition(position);
    int offset = 0;
    for (int i = 1; i < p.lineNumber; i++) {
      offset += _binding.lineLength(i) + 1; // +1 for '\n'
    }
    return offset + (p.column - 1);
  }

  /// 1-based position at UTF-16 [offset].
  MonacoPosition positionAt(int offset) => _positionInText(_binding.text, offset);

  /// Offset range covered by the selection, always `start <= end`.
  ({int start, int end}) get selectionOffsets {
    final int a = offsetAt(_selection.anchor);
    final int b = offsetAt(_selection.active);
    return (start: a < b ? a : b, end: a < b ? b : a);
  }

  String get selectedText {
    final ({int start, int end}) r = selectionOffsets;
    return _binding.text.substring(r.start, r.end);
  }

  static MonacoPosition _positionInText(String text, int offset) {
    final int clamped = offset < 0 ? 0 : offset;
    int remaining = clamped;
    int lineStart = 0;
    for (int i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A /* \n */) {
        final int len = i - lineStart;
        if (remaining <= len) return MonacoPosition(_lineOf(text, lineStart), remaining + 1);
        remaining -= len + 1;
        lineStart = i + 1;
      }
    }
    final int len = text.length - lineStart;
    final int line = _lineOf(text, lineStart);
    return MonacoPosition(line, (remaining <= len ? remaining : len) + 1);
  }

  static int _lineOf(String text, int lineStart) {
    int line = 1;
    for (int i = 0; i < lineStart; i++) {
      if (text.codeUnitAt(i) == 0x0A) line++;
    }
    return line;
  }

  static bool _isHighSurrogate(int c) => c >= 0xD800 && c <= 0xDBFF;
  static bool _isLowSurrogate(int c) => c >= 0xDC00 && c <= 0xDFFF;

  // ---------------------------------------------------------------------------
  // Editing
  // ---------------------------------------------------------------------------

  /// Inserts [text] at every selection (replacing non-empty selections).
  void insertText(String text) {
    if (readOnly || text.isEmpty) return;
    if (_extraSelections.isNotEmpty) {
      _applyMultiInsert(text);
      return;
    }
    final ({int start, int end}) r = selectionOffsets;
    _applyEdit(r.start, r.end, text);
  }

  /// Replaces the current selection with [text] (alias of [insertText]).
  void replaceSelection(String text) => insertText(text);

  /// Replaces the offset range `[start, end)` with [replacement].
  ///
  /// With multiple cursors, pure insertions/deletions are applied at every
  /// cursor; other replacements fall back to the primary selection.
  void replaceRange(int start, int end, String replacement,
      {MonacoSelection? selection}) {
    if (readOnly) return;
    if (_extraSelections.isNotEmpty) {
      if (replacement.isNotEmpty && start == end) {
        _applyMultiInsert(replacement);
        return;
      }
      if (replacement.isEmpty && end == start + 1) {
        _applyMultiDeleteBackward();
        return;
      }
      _extraSelections.clear();
    }
    _applyEdit(start, end, replacement, selection: selection);
  }

  void deleteBackward() {
    if (readOnly) return;
    if (_extraSelections.isNotEmpty) {
      _applyMultiDeleteBackward();
      return;
    }
    final ({int start, int end}) r = selectionOffsets;
    if (r.start != r.end) {
      _applyEdit(r.start, r.end, '');
      return;
    }
    if (r.start <= 0) return;
    final String text = _binding.text;
    int start = r.start - 1;
    // Keep surrogate pairs intact.
    if (start > 0 &&
        _isHighSurrogate(text.codeUnitAt(start - 1)) &&
        _isLowSurrogate(text.codeUnitAt(start))) {
      start--;
    }
    _applyEdit(start, r.start, '');
  }

  void deleteForward() {
    if (readOnly) return;
    if (_extraSelections.isNotEmpty) {
      _applyMultiDeleteForward();
      return;
    }
    final ({int start, int end}) r = selectionOffsets;
    if (r.start != r.end) {
      _applyEdit(r.start, r.end, '');
      return;
    }
    final String text = _binding.text;
    if (r.end >= text.length) return;
    int end = r.end + 1;
    if (end < text.length &&
        _isHighSurrogate(text.codeUnitAt(r.end)) &&
        _isLowSurrogate(text.codeUnitAt(end))) {
      end++;
    }
    _applyEdit(r.start, end, '');
  }

  ({int start, int end}) _offsetsOf(MonacoSelection sel) {
    final int a = offsetAt(sel.anchor);
    final int b = offsetAt(sel.active);
    return (start: a < b ? a : b, end: a < b ? b : a);
  }

  void _applyMultiInsert(String text) {
    final List<MonacoSelection> sels = selections;
    _applyEdits(
      <_MultiEdit>[
        for (final MonacoSelection s in sels)
          _MultiEdit(_offsetsOf(s).start, _offsetsOf(s).end, text),
      ],
      sels,
    );
  }

  void _applyMultiDeleteBackward() {
    final List<MonacoSelection> sels = selections;
    final String doc = _binding.text;
    final List<_MultiEdit> edits = <_MultiEdit>[];
    for (final MonacoSelection s in sels) {
      final ({int start, int end}) r = _offsetsOf(s);
      if (r.start != r.end) {
        edits.add(_MultiEdit(r.start, r.end, ''));
      } else if (r.start > 0) {
        int st = r.start - 1;
        if (st > 0 &&
            _isHighSurrogate(doc.codeUnitAt(st - 1)) &&
            _isLowSurrogate(doc.codeUnitAt(st))) {
          st--;
        }
        edits.add(_MultiEdit(st, r.start, ''));
      }
    }
    if (edits.isNotEmpty) _applyEdits(edits, sels);
  }

  void _applyMultiDeleteForward() {
    final List<MonacoSelection> sels = selections;
    final String doc = _binding.text;
    final List<_MultiEdit> edits = <_MultiEdit>[];
    for (final MonacoSelection s in sels) {
      final ({int start, int end}) r = _offsetsOf(s);
      if (r.start != r.end) {
        edits.add(_MultiEdit(r.start, r.end, ''));
      } else if (r.end < doc.length) {
        int en = r.end + 1;
        if (en < doc.length &&
            _isHighSurrogate(doc.codeUnitAt(r.end)) &&
            _isLowSurrogate(doc.codeUnitAt(en))) {
          en++;
        }
        edits.add(_MultiEdit(r.start, en, ''));
      }
    }
    if (edits.isNotEmpty) _applyEdits(edits, sels);
  }

  /// Applies one edit per selection (sorted so offsets stay valid), then
  /// replaces the selection set with carets at the new positions.
  void _applyEdits(List<_MultiEdit> edits, List<MonacoSelection> sels) {
    if (readOnly || edits.isEmpty) return;
    if (!_coalescing) _pushUndo();

    final MonacoSelection primarySel = _selection;
    final List<({_MultiEdit e, MonacoSelection sel})> pairs =
        <({_MultiEdit e, MonacoSelection sel})>[
      for (int i = 0; i < edits.length; i++) (e: edits[i], sel: sels[i]),
    ]..sort((a, b) => a.e.start.compareTo(b.e.start));

    final String doc = _binding.text;
    final StringBuffer sb = StringBuffer();
    int cursor = 0;
    final List<int> newCarets = <int>[];
    final List<_MultiEdit> applied = <_MultiEdit>[];
    for (final ({_MultiEdit e, MonacoSelection sel}) p in pairs) {
      if (p.e.start < cursor) {
        newCarets.add(cursor);
        continue;
      }
      sb.write(doc.substring(cursor, p.e.start));
      sb.write(p.e.replacement);
      cursor = p.e.end;
      newCarets.add(p.e.start + p.e.replacement.length);
      applied.add(p.e);
    }
    sb.write(doc.substring(cursor));
    final String newText = sb.toString();

    // Incremental bindings apply ranges bottom-up so earlier offsets stay
    // valid; the in-memory binding just rebuilds via `replaceRange`.
    for (final _MultiEdit e in applied.reversed) {
      _binding.replaceRange(e.start, e.end, e.replacement);
    }
    _version++;

    final List<MonacoSelection> newSels = <MonacoSelection>[];
    int primaryIndex = 0;
    for (int i = 0; i < pairs.length; i++) {
      newSels.add(MonacoSelection.caret(_positionInText(newText, newCarets[i])));
      if (identical(pairs[i].sel, primarySel)) primaryIndex = i;
    }
    _selection = _clampSelection(newSels[primaryIndex]);
    _extraSelections
      ..clear()
      ..addAll(<MonacoSelection>[
        for (int i = 0; i < newSels.length; i++)
          if (i != primaryIndex) newSels[i],
      ]);
    notifyListeners();
  }

  void _applyEdit(int start, int end, String replacement,
      {MonacoSelection? selection}) {
    if (readOnly) return;
    final String text = _binding.text;
    int s = start.clamp(0, text.length);
    int e = end.clamp(0, text.length);
    if (s > e) {
      final int t = s;
      s = e;
      e = t;
    }
    if (s == e && replacement.isEmpty) return;

    if (!_coalescing) _pushUndo();
    final String newText = text.replaceRange(s, e, replacement);
    _binding.replaceRange(s, e, replacement);
    _version++;
    _selection = _clampSelection(
      selection ??
          MonacoSelection.caret(_positionInText(newText, s + replacement.length)),
    );
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Undo / redo
  // ---------------------------------------------------------------------------

  /// Begins an IME composition: the first edit records one undo entry, and
  /// subsequent composing edits are coalesced into it.
  void beginComposition() {
    if (readOnly || _coalescing) return;
    _pushUndo();
    _coalescing = true;
  }

  /// Ends an IME composition so subsequent edits record separate undo entries.
  void endComposition() {
    _coalescing = false;
  }

  void _pushUndo() {
    _undoStack.add(_EditSnapshot(_binding.text, selections));
    if (_undoStack.length > _maxUndo) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void undo() {
    if (readOnly || _undoStack.isEmpty) return;
    _redoStack.add(_EditSnapshot(_binding.text, selections));
    final _EditSnapshot s = _undoStack.removeLast();
    _restore(s);
  }

  void redo() {
    if (readOnly || _redoStack.isEmpty) return;
    _undoStack.add(_EditSnapshot(_binding.text, selections));
    final _EditSnapshot s = _redoStack.removeLast();
    _restore(s);
  }

  void _restore(_EditSnapshot s) {
    _coalescing = false;
    _binding.setText(s.text);
    _version++;
    final List<MonacoSelection> sels = s.selections;
    if (sels.isEmpty) {
      _selection = _clampSelection(const MonacoSelection(
        MonacoPosition(1, 1),
        MonacoPosition(1, 1),
      ));
      _extraSelections.clear();
    } else {
      _selection = _clampSelection(sels.last);
      _extraSelections
        ..clear()
        ..addAll(sels
            .sublist(0, sels.length - 1)
            .map((MonacoSelection s) => _clampSelection(s)));
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Cursor movement (used by keyboard adapter)
  // ---------------------------------------------------------------------------

  /// Moves the cursor by [deltaLine] / [deltaColumn].
  ///
  /// When [extend] is true the selection is extended (anchor kept).
  void moveCursor(int deltaLine, int deltaColumn, {bool extend = false}) {
    _extraSelections.clear();
    final MonacoPosition active = _selection.active;
    final int line =
        (active.lineNumber + deltaLine).clamp(1, lineCount < 1 ? 1 : lineCount);
    final int column = deltaColumn == 0
        ? active.column
        : active.column + deltaColumn;
    final MonacoPosition newActive = _clampPosition(MonacoPosition(line, column));
    _selection = _clampSelection(extend
        ? MonacoSelection(_selection.anchor, newActive)
        : MonacoSelection.caret(newActive));
    notifyListeners();
  }

  void selectAll() {
    _extraSelections.clear();
    final int last = lineCount < 1 ? 1 : lineCount;
    _selection = MonacoSelection(
      const MonacoPosition(1, 1),
      MonacoPosition(last, lineLength(last) + 1),
    );
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Multiple cursors
  // ---------------------------------------------------------------------------

  /// Adds a secondary caret at [position] (no-op if it duplicates an existing
  /// caret).
  void addCursorAt(MonacoPosition position) {
    final MonacoSelection sel = MonacoSelection.caret(_clampPosition(position));
    if (sel == _selection || _extraSelections.contains(sel)) return;
    _extraSelections.add(sel);
    notifyListeners();
  }

  /// Adds a secondary caret one line above the primary caret.
  void addCursorAbove() => _addRelativeCursor(-1);

  /// Adds a secondary caret one line below the primary caret.
  void addCursorBelow() => _addRelativeCursor(1);

  void _addRelativeCursor(int deltaLine) {
    final MonacoPosition a = _selection.active;
    final int line =
        (a.lineNumber + deltaLine).clamp(1, lineCount < 1 ? 1 : lineCount);
    addCursorAt(MonacoPosition(line, a.column));
  }

  /// Adds an explicit secondary selection.
  void addSelection(MonacoSelection selection) {
    final MonacoSelection s = _clampSelection(selection);
    if (!_extraSelections.contains(s)) _extraSelections.add(s);
    notifyListeners();
  }

  /// Clears all secondary cursors/selections, keeping the primary one.
  void clearSecondarySelections() {
    if (_extraSelections.isEmpty) return;
    _extraSelections.clear();
    notifyListeners();
  }

  MonacoSelection _clampSelection(MonacoSelection selection) {
    return MonacoSelection(
      _clampPosition(selection.anchor),
      _clampPosition(selection.active),
    );
  }

  MonacoPosition _clampPosition(MonacoPosition position) {
    final int line = position.lineNumber.clamp(1, lineCount < 1 ? 1 : lineCount);
    final int maxColumn = lineLength(line) + 1;
    final int column = position.column.clamp(1, maxColumn < 1 ? 1 : maxColumn);
    return MonacoPosition(line, column);
  }

  @override
  void dispose() {
    _binding.dispose();
    super.dispose();
  }
}

/// Immutable snapshot for the in-memory undo stack.
class _EditSnapshot {
  const _EditSnapshot(this.text, this.selections);

  final String text;
  final List<MonacoSelection> selections;
}

/// One range replacement used for multi-cursor edits.
class _MultiEdit {
  const _MultiEdit(this.start, this.end, this.replacement);

  final int start;
  final int end;
  final String replacement;
}

/// A foldable range `[startLine, endLine]` (1-based, inclusive).
class FoldingRegion {
  const FoldingRegion({
    required this.startLine,
    required this.endLine,
    this.collapsed = false,
  });

  final int startLine;
  final int endLine;
  final bool collapsed;

  FoldingRegion copyWith({bool? collapsed}) => FoldingRegion(
        startLine: startLine,
        endLine: endLine,
        collapsed: collapsed ?? this.collapsed,
      );
}
