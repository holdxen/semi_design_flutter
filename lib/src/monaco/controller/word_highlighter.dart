// Word-occurrence highlighting (`contrib/wordHighlighter/browser/wordHighlighter.ts`).
//
// The editor contribution tracks the primary cursor:
//
//  * moving the cursor (or changing the selection) onto a word queries the
//    [DocumentHighlightService] for occurrences of that word and remembers the
//    returned ranges as [highlights];
//  * a caret that is not inside a word, a multi-line selection, a selection
//    that spans more than one word, or a content change clears the highlights
//    (upstream `_run` / `_stopAll`);
//  * moving the caret within an already highlighted occurrence keeps the
//    current decorations instead of firing another provider request (upstream
//    `_run`'s "is the position inside a stored decoration" early return);
//  * `editor.action.wordHighlight.next` / `.prev` cycle the sorted highlights
//    and move the cursor without re-querying; `.trigger` re-queries immediately;
//  * the focused editor publishes the shared [WordHighlighter.sharedQuery]
//    (model + selection, upstream `WordHighlighter.query`,
//    `wordHighlighter.ts:266`); a non-focused editor on the same model or a
//    notebook cell reuses that query owner's model/selection instead of
//    overwriting it;
//  * `occurrencesHighlight: 'multiFile'` and the notebook-cell / inline-diff
//    special cases collect the other models the way upstream
//    `getOtherModelsToHighlight` (`wordHighlighter.ts:615-673`) does.
//
// The port owns no view state: the widget reads [highlights] and paints them,
// and the controller calls [handleChange] for every content/selection/options
// change. Async results that arrive after a newer request, a stop, or a
// dispose are dropped.
//
// Upstream `WordHighlighter.storedDecorationIDs` (`wordHighlighter.ts:265`) is
// a static `ResourceMap<string[]>` used to remove model decorations through
// the editor service. The port paints [highlights] directly and never
// allocates decoration ids, so a static per-model decoration-id map has
// nothing to track; clearing another editor's `_highlights` is the port
// equivalent of `_removeAllDecorations` (`wordHighlighter.ts:489-521`).
import 'dart:async';

import '../language/document_highlight.dart';
import '../language/language_configuration.dart';
import '../language/language_features.dart' show CancellationTokenSource;
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import 'monaco_editor_controller.dart';

/// Minimal stand-in for upstream `ICodeEditorService.listCodeEditors()`.
///
/// Upstream's `WordHighlighter.renderDecorations` walks every editor and
/// applies the decorations for the model URIs present in a multi-file result
/// map; `_removeAllDecorations` clears the decorations of every editor. The
/// Dart port has no editor service, so live highlighters register themselves
/// here. `occurrencesHighlight: 'multiFile'` highlights the same word in the
/// other registered editors that use the same URI scheme
/// ([WordHighlighter.uriScheme]).
class WordHighlighterRegistry {
  WordHighlighterRegistry._();

  static final List<WordHighlighter> _editors = <WordHighlighter>[];

  /// The live highlighters, in registration order (upstream
  /// `listCodeEditors()`).
  static List<WordHighlighter> get editors =>
      List<WordHighlighter>.unmodifiable(_editors);

  /// Registers [highlighter]; the host equivalent of instantiating
  /// `WordHighlighterContribution` on an editor.
  static void register(WordHighlighter highlighter) {
    if (!_editors.contains(highlighter)) _editors.add(highlighter);
  }

  static void unregister(WordHighlighter highlighter) {
    _editors.remove(highlighter);
  }

  /// Reference counts of controllers that are the *modified* inner editor of a
  /// diff editor (upstream `listDiffEditors()` / `diffModel.modified`,
  /// `wordHighlighter.ts:641-651`). The port's `SemiDiffEditor` registers its
  /// modified controller while mounted; the inline-diff special case checks
  /// this (or [WordHighlighter.isInlineDiffModified]).
  static final Map<MonacoEditorController, int> _inlineDiffModified =
      <MonacoEditorController, int>{};

  static void registerInlineDiffModified(MonacoEditorController controller) {
    _inlineDiffModified[controller] =
        (_inlineDiffModified[controller] ?? 0) + 1;
  }

  static void unregisterInlineDiffModified(MonacoEditorController controller) {
    final int? count = _inlineDiffModified[controller];
    if (count == null) return;
    if (count <= 1) {
      _inlineDiffModified.remove(controller);
    } else {
      _inlineDiffModified[controller] = count - 1;
    }
  }

  /// Whether [controller] is a mounted diff editor's modified inner editor.
  static bool isInlineDiffModified(MonacoEditorController controller) =>
      _inlineDiffModified.containsKey(controller);

  /// Test hook: forgets registered diff-modified controllers.
  static void resetForTesting() {
    _inlineDiffModified.clear();
    WordHighlighter._sharedQuery = null;
  }
}

/// Mirrors upstream `IWordHighlighterQuery` (`wordHighlighter.ts:115-120`):
/// the model + selection a focused editor published in
/// `WordHighlighter.query` (`:266`, `:706-711`).
///
/// Upstream stores `modelURI` + `selection` and re-resolves the model through
/// `ITextModelService.createModelReference`; the port's [Document] is the model
/// identity (it carries no URI), so the owning controller and word information
/// are stored alongside it. A non-focused editor (notebook cell, or another
/// editor showing the same document) runs against this query instead of its
/// own cursor.
class WordHighlighterQuery {
  const WordHighlighterQuery({
    required this.model,
    required this.selection,
    required this.controller,
    required this.word,
    required this.wordRange,
    required this.modelUriScheme,
  });

  /// The query owner's model (upstream `modelInfo.modelURI`).
  final Document model;

  /// The query owner's selection (upstream `modelInfo.selection`).
  final Selection selection;

  /// The controller that owns the query; provider calls use its language
  /// configuration/model, like upstream's `computeWithModel(queryModel, ...)`.
  final MonacoEditorController controller;

  /// The word under the query selection.
  final String word;

  /// The range of [word] on the query selection's line.
  final Range wordRange;

  /// URI scheme of [model]. Upstream reads `model.uri.scheme`; the port's
  /// model has no URI, so the owner's [WordHighlighter.uriScheme] is recorded
  /// at query time.
  final String modelUriScheme;
}

/// Upstream's word highlighter contribution, reduced to the state and
/// navigation commands the Dart port needs.
class WordHighlighter {
  WordHighlighter({
    required MonacoEditorController controller,
    required DocumentHighlightService Function() service,
    required void Function() onDecorationsChanged,
    this.uriScheme = 'file',
    this.isInlineDiffModified = false,
    this.hasTextFocus = true,
  }) : _controller = controller,
       _service = service,
       _onDecorationsChanged = onDecorationsChanged {
    _lastEnablement = _readEnablement();
    _lastMergeProviders = _readMergeProviders();
    WordHighlighterRegistry.register(this);
  }

  /// `Schemas.vscodeNotebookCell` (`common/network.ts:67`) is
  /// `'vscode-notebook-cell'`; the port also accepts the camelCase spelling
  /// hosts sometimes pass (`'vscodeNotebookCell'`).
  static const String notebookCellUriScheme = 'vscode-notebook-cell';

  /// The scheme of a `documentUri` string (`'file'` for `file:///...`,
  /// `'vscode-notebook-cell'` for `vscode-notebook-cell:/...`), or `'file'`
  /// when no URI was supplied. Mirrors upstream reading `model.uri.scheme`
  /// (`common/network.ts` `Schemas`; see `navigation.dart` `uriSchemeOf`).
  static String schemeOfDocumentUri(String? documentUri) {
    if (documentUri == null || documentUri.isEmpty) return 'file';
    for (int i = 0; i < documentUri.length; i++) {
      final int code = documentUri.codeUnitAt(i);
      if (code == 0x3A /* ':' */ ) {
        return i == 0 ? 'file' : documentUri.substring(0, i);
      }
      if (code == 0x2F /* '/' */ ) return 'file';
    }
    return 'file';
  }

  static bool _isNotebookScheme(String scheme) =>
      scheme == notebookCellUriScheme || scheme == 'vscodeNotebookCell';

  static WordHighlighterQuery? _sharedQuery;

  /// Mirrors upstream's private static `WordHighlighter.query`
  /// (`wordHighlighter.ts:266`): the focused editor's published model +
  /// selection. Exposed read-only for hosts/tests; there is no public setter.
  static WordHighlighterQuery? get sharedQuery => _sharedQuery;

  /// Test hook matching upstream tests' `Reflect.set(WordHighlighter, 'query',
  /// null)` (`wordHighlighter.test.ts:224-226`): drops the shared query without
  /// touching live highlighters.
  static void resetSharedQuery() {
    _sharedQuery = null;
  }

  static void _clearSharedQuery() {
    _sharedQuery = null;
  }

  final MonacoEditorController _controller;
  final DocumentHighlightService Function() _service;
  final void Function() _onDecorationsChanged;

  /// URI scheme of the editor's model. Upstream keys multi-file highlights by
  /// `model.uri` and groups notebook cells by `model.uri.scheme`; the Dart port
  /// groups the registered editors by scheme instead because [Document] carries
  /// no URI. Defaults to `'file'`; the host may override it (for example
  /// [notebookCellUriScheme] for notebook cells) before enabling `multiFile`.
  String uriScheme;

  /// Whether this highlighter belongs to the modified side of a diff editor
  /// (`isDiffEditor(editor)` + `model === diffModel.modified` in upstream
  /// `getOtherModelsToHighlight`, `wordHighlighter.ts:634-655`). `SemiDiffEditor`
  /// registers its modified inner controller with
  /// [WordHighlighterRegistry.registerInlineDiffModified]; a headless host can
  /// also pass this flag at construction. The inline case runs before the
  /// `singleFile` check upstream, so a modified model routes through the
  /// multi-document providers even in `singleFile`.
  bool isInlineDiffModified;

  /// Stand-in for upstream `editor.hasTextFocus()` (`wordHighlighter.ts:677`).
  ///
  /// Defaults to `true`, matching `instantiateTestCodeEditor`
  /// (`testCodeEditor.ts:292-295`) and the existing headless controller tests.
  /// [blur] clears it; [focus] restores it; a host with several editors can
  /// set it to `false` for an editor that does not have text focus so its
  /// [trigger]/[refresh] reuses the shared query instead of overwriting it.
  bool hasTextFocus;

  bool get _isNotebookCell => _isNotebookScheme(uriScheme);

  List<DocumentHighlight> _highlights = const <DocumentHighlight>[];
  String? _currentWord;
  Range? _currentWordRange;

  int _requestId = 0;
  CancellationTokenSource? _requestToken;
  Future<void> _pending = Future<void>.value();
  bool _ignoreSelectionChange = false;
  bool _disposed = false;

  String _lastEnablement = 'singleFile';
  bool _lastMergeProviders = false;

  /// The occurrences currently rendered for the cursor word, in provider order.
  List<DocumentHighlight> get highlights =>
      List<DocumentHighlight>.unmodifiable(_highlights);

  /// Mirrors upstream's `hasWordHighlights` context key.
  bool get hasHighlights => _highlights.isNotEmpty;

  /// The word the current highlights belong to, or null when nothing is
  /// highlighted.
  String? get currentWord => _currentWord;

  /// The range of [currentWord] at the last query, or null.
  Range? get currentWordRange => _currentWordRange;

  /// Completes when the latest provider request (including its optional
  /// `occurrencesHighlightDelay`) has settled. Test hook; the editor itself
  /// never awaits it.
  Future<void> get settled => _pending;

  /// `editor.occurrencesHighlight` ("off" | "singleFile" | "multiFile").
  String get _enablement => _readEnablement();

  bool get _enabled => _enablement != 'off';

  String _readEnablement() {
    final Object? value = _controller.options.optionValue(
      'occurrencesHighlight',
    );
    return value is String ? value : 'singleFile';
  }

  bool _readMergeProviders() =>
      _controller.options.optionValue('occurrencesHighlightFromAllProviders') ==
      true;

  int _readDelayMilliseconds() {
    final Object? value = _controller.options.optionValue(
      'occurrencesHighlightDelay',
    );
    if (value is int && value > 0) return value;
    return 0;
  }

  /// Called by the controller for every change notification.
  ///
  /// Content edits stop all highlighting (upstream `_stopAll`); option changes
  /// react only to the occurrence options; selection changes re-query. The
  /// synchronous part runs before this returns, while the provider request
  /// settles asynchronously.
  void handleChange(MonacoEditorChange change) {
    if (_disposed) return;
    if (change.content) {
      _stopAll(clearQuery: true);
      return;
    }
    if (change.options) {
      _handleOptionsChanged();
      return;
    }
    if (change.language) {
      if (_enabled) unawaited(_run(force: true));
      return;
    }
    if (change.selection) {
      if (_ignoreSelectionChange || !_enabled) return;
      unawaited(_run(force: false));
    }
  }

  void _handleOptionsChanged() {
    final String enablement = _readEnablement();
    final bool mergeProviders = _readMergeProviders();
    final bool enabledChanged = enablement != _lastEnablement;
    final bool mergeChanged = mergeProviders != _lastMergeProviders;
    _lastEnablement = enablement;
    _lastMergeProviders = mergeProviders;
    if (!enabledChanged && !mergeChanged) return;
    if (enablement == 'off') {
      _stopAll(clearQuery: true);
      _requestToken?.cancel();
      _requestToken = null;
      return;
    }
    if (enablement == 'singleFile' && enabledChanged && !mergeChanged) {
      final WordHighlighterQuery? query = WordHighlighter._sharedQuery;
      if (query != null) {
        // Upstream `onDidChangeConfiguration` case 'singleFile'
        // (`wordHighlighter.ts:338-339`): `_stopAll(query?.modelInfo?.modelURI)`
        // keeps the query model's decorations, clears every other editor and
        // does not start a new worker request.
        _stopAll(clearQuery: false, preservedModel: query.model);
        return;
      }
      // With no shared query the port keeps its existing re-query behaviour
      // (upstream `_stopAll(undefined)` would leave nothing highlighted until
      // the next cursor move, breaking off -> singleFile re-enable).
      unawaited(_run(force: true));
      return;
    }
    // Any enabled mode or provider-merge change replaces the old decorations
    // with a fresh request (upstream `_stopAll` + `_run`).
    unawaited(_run(force: true));
  }

  /// `editor.action.wordHighlight.trigger`: re-query immediately.
  Future<void> trigger() {
    if (_disposed || !_enabled) {
      if (_disposed) return Future<void>.value();
      _stopAll(clearQuery: true);
      return _pending;
    }
    return _run(force: true);
  }

  /// Re-query from the current cursor; used when the widget regains focus or
  /// the highlight service is replaced.
  Future<void> refresh() {
    if (_disposed) return Future<void>.value();
    if (!_enabled) {
      _stopAll(clearQuery: true);
      return _pending;
    }
    return _run(force: true);
  }

  /// `editor.action.wordHighlight.next`: move to the next occurrence.
  void moveNext() => _move(1);

  /// `editor.action.wordHighlight.prev`: move to the previous occurrence.
  void moveBack() => _move(-1);

  /// Stops highlighting and drops any in-flight provider request. Unlike a
  /// content edit this also forgets the query word, so a later [trigger] or
  /// [refresh] recomputes from the current selection.
  void stop() {
    if (_disposed) return;
    _stopAll(clearQuery: true, clearSharedQuery: true);
  }

  /// Called when the widget loses focus, mirroring upstream
  /// `onDidBlurEditorWidget` (`wordHighlighter.ts:367-379`).
  ///
  /// Upstream inspects `ICodeEditorService.getFocusedCodeEditor()` to decide
  /// whether a notebook-cell switch must keep the highlighters alive; the port
  /// has no global focused-editor service, so it keeps its existing stop-all
  /// behaviour and clears the shared query it owns. The focus flag is updated
  /// for non-focused shared-query reuse.
  ///
  /// Port deviation: upstream's blur handler calls `_stopAll()`
  /// (`wordHighlighter.ts:375-377`), which does not touch the static query;
  /// the port also clears the shared query owned by this editor, matching
  /// `stop()` / `_stopSingular` (`wordHighlighter.ts:527-535`).
  void blur() {
    if (_disposed) return;
    hasTextFocus = false;
    _stopAll(clearQuery: true, clearSharedQuery: true);
  }

  /// Marks the editor as text-focused and re-runs the query (the port's
  /// `onDidFocusEditorText` / `wordHighlighter.ts:308-317`).
  Future<void> focus() {
    if (_disposed) return Future<void>.value();
    hasTextFocus = true;
    return refresh();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    // Upstream `dispose()` -> `_stopSingular()` (`wordHighlighter.ts:523-536,
    // 861-864`): a focused editor clears the shared query (including a
    // notebook-cell query when a non-notebook editor replaces it). The port
    // also clears a query this editor owns because the static query holds the
    // owner controller and there is no `createModelReference` registry to
    // resolve a disposed model again.
    final WordHighlighterQuery? shared = WordHighlighter._sharedQuery;
    if (shared != null &&
        (identical(shared.controller, _controller) || hasTextFocus)) {
      _clearSharedQuery();
    }
    // Upstream `_stopSingular` keeps the decorations a *shared* model still
    // renders in another editor; the registry simply forgets this editor.
    WordHighlighterRegistry.unregister(this);
    _cancelRequest();
    _highlights = const <DocumentHighlight>[];
    _currentWord = null;
    _currentWordRange = null;
  }

  List<DocumentHighlight> _sortedHighlights() {
    final List<DocumentHighlight> sorted =
        List<DocumentHighlight>.of(_highlights)..sort(
          (DocumentHighlight a, DocumentHighlight b) =>
              Range.compareRangesUsingStarts(a.range, b.range),
        );
    return sorted;
  }

  void _move(int step) {
    if (_disposed) return;
    final List<DocumentHighlight> sorted = _sortedHighlights();
    if (sorted.isEmpty) return;
    final Position position = _controller.primarySelection.getPosition();
    final int index = sorted.indexWhere(
      (DocumentHighlight highlight) =>
          Range.containsPosition(highlight.range, position),
    );
    final int newIndex = (index + step + sorted.length) % sorted.length;
    final Range destination = sorted[newIndex].range;
    final Selection selection = Selection.collapsed(
      destination.getStartPosition(),
    );
    _ignoreSelectionChange = true;
    try {
      // Upstream's navigation sets the cursor directly and ignores the
      // resulting position-change event; the decorations stay in place.
      _controller.setSelections(<Selection>[selection]);
      // Upstream `editor.revealRangeInCenterIfOutsideViewport(dest)`.
      _controller.onRevealWordHighlightInCenterIfOutsideViewport?.call(
        destination,
      );
      // Upstream `alert("${lineContent}, ${newIndex + 1} of
      // ${highlights.length} for '${word.word}'")`.
      final WordAtPosition? word = getWordAtPosition(
        _controller.model,
        selection.getPosition(),
        wordPattern: _controller.languageConfiguration?.wordPattern,
        wordPatternFlags:
            _controller.languageConfiguration?.wordPatternFlags ?? '',
      );
      if (word != null) {
        final String lineContent = _controller.model.getLineContent(
          destination.startLineNumber,
        );
        _controller.announceStatus(
          "$lineContent, ${newIndex + 1} of ${sorted.length} for '${word.word}'",
        );
      }
    } finally {
      _ignoreSelectionChange = false;
    }
  }

  void _cancelRequest() {
    _requestId++;
    _requestToken?.cancel();
    _requestToken = null;
  }

  void _setHighlights(
    List<DocumentHighlight> next, {
    String? word,
    Range? wordRange,
  }) {
    final bool same = _sameHighlights(_highlights, next);
    _highlights = List<DocumentHighlight>.unmodifiable(next);
    _currentWord = next.isEmpty ? null : word;
    _currentWordRange = next.isEmpty ? null : wordRange;
    if (!same) _onDecorationsChanged();
  }

  static bool _sameHighlights(
    List<DocumentHighlight> a,
    List<DocumentHighlight> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].kind != b[i].kind) return false;
      if (!Range.equalsRange(a[i].range, b[i].range)) return false;
    }
    return true;
  }

  void _stopAll({
    required bool clearQuery,
    bool clearSharedQuery = false,
    Document? preservedModel,
  }) {
    _cancelRequest();
    final bool preserveSelf =
        preservedModel != null && identical(_controller.model, preservedModel);
    final bool hadHighlights = _highlights.isNotEmpty;
    final bool hadQuery = _currentWord != null || _currentWordRange != null;
    if (!preserveSelf) {
      _highlights = const <DocumentHighlight>[];
      if (clearQuery) {
        _currentWord = null;
        _currentWordRange = null;
      }
    }
    // Upstream `_removeAllDecorations`: a stop clears the decorations of every
    // editor except [preservedModel] (`wordHighlighter.ts:339,489-521`).
    _clearOtherHighlighters(preservedModel: preservedModel);
    if (!preserveSelf && (hadHighlights || (clearQuery && hadQuery))) {
      _onDecorationsChanged();
    }
    if (clearSharedQuery &&
        identical(WordHighlighter._sharedQuery?.controller, _controller)) {
      _clearSharedQuery();
    }
  }

  /// Upstream `getOtherModelsToHighlight(model)` (`wordHighlighter.ts:615-673`):
  /// returns the controllers whose models the query should highlight besides
  /// the query model.
  ///
  /// * notebook-cell model (`vscode-notebook-cell`): only the other live
  ///   notebook-cell editors are considered, regardless of
  ///   `occurrencesHighlight` (`:620-632`);
  /// * inline-diff case (`:634-655`): a diff editor's modified model routes to
  ///   the multi-document providers even before the `singleFile` gate; the port
  ///   models upstream's `model === diffModel.modified` through
  ///   [WordHighlighter.isInlineDiffModified] / the registry registration
  ///   `SemiDiffEditor` performs on its modified inner controller. (Upstream's
  ///   `listCodeEditors()` loop also checks `isDiffEditor(editor)`, while diff
  ///   widgets are registered through `addDiffEditor`/`listDiffEditors`,
  ///   `abstractCodeEditorService.ts:89-102` — the flag models the intended
  ///   condition.)
  /// * `singleFile`/`off`: no other models (`:657-660`);
  /// * `multiFile`: every other live editor's model with a different
  ///   [Document] (`:662-672`).
  List<MonacoEditorController> _otherControllersFor(
    Document model, {
    required String modelScheme,
  }) {
    if (_isNotebookScheme(modelScheme)) {
      return <MonacoEditorController>[
        for (final WordHighlighter other in WordHighlighterRegistry.editors)
          if (!identical(other, this) &&
              !other._disposed &&
              other._isNotebookCell &&
              !identical(other._controller.model, model))
            other._controller,
      ];
    }
    final List<MonacoEditorController> inline = <MonacoEditorController>[];
    for (final WordHighlighter other in WordHighlighterRegistry.editors) {
      if (other._disposed) continue;
      if ((other.isInlineDiffModified ||
              WordHighlighterRegistry.isInlineDiffModified(
                other._controller,
              )) &&
          identical(other._controller.model, model)) {
        inline.add(other._controller);
      }
    }
    if (inline.isNotEmpty) return inline;
    if (_enablement != 'multiFile') return const <MonacoEditorController>[];
    return <MonacoEditorController>[
      for (final WordHighlighter other in WordHighlighterRegistry.editors)
        if (!identical(other, this) &&
            !other._disposed &&
            !identical(other._controller.model, model))
          other._controller,
    ];
  }

  /// Upstream `_removeAllDecorations(preservedModel)`: clears the occurrence
  /// decorations of the other editors without cancelling their own queries.
  void _clearOtherHighlighters({Document? preservedModel}) {
    for (final WordHighlighter other in List<WordHighlighter>.of(
      WordHighlighterRegistry.editors,
    )) {
      if (identical(other, this)) continue;
      if (preservedModel != null &&
          identical(other._controller.model, preservedModel)) {
        continue;
      }
      other._clearRemoteHighlights();
    }
  }

  void _clearRemoteHighlights() {
    if (_disposed) return;
    final bool hadHighlights = _highlights.isNotEmpty;
    _highlights = const <DocumentHighlight>[];
    _currentWord = null;
    _currentWordRange = null;
    if (hadHighlights) _onDecorationsChanged();
  }

  /// Upstream `renderDecorations`: applies the per-model highlight lists to
  /// every registered editor whose model is present in the result map.
  void _applyResults(
    Map<Document, List<DocumentHighlight>> results, {
    required String word,
    required Range wordRange,
  }) {
    for (final WordHighlighter highlighter in List<WordHighlighter>.of(
      WordHighlighterRegistry.editors,
    )) {
      if (highlighter._disposed) continue;
      final List<DocumentHighlight>? highlights =
          results[highlighter._controller.model];
      if (highlights == null) continue;
      highlighter._setHighlights(highlights, word: word, wordRange: wordRange);
    }
  }

  Future<void> _run({required bool force}) {
    if (_disposed) return Future<void>.value();
    final Document thisModel = _controller.model;

    if (hasTextFocus) {
      final Selection selection = _controller.primarySelection;
      final LanguageConfiguration? configuration =
          _controller.languageConfiguration;

      // Upstream ignores multi-line selections (`wordHighlighter.ts:687`).
      if (selection.startLineNumber != selection.endLineNumber) {
        _clearSharedQuery();
        _stopAll(clearQuery: true);
        return _pending;
      }

      final WordAtPosition? word = getWordAtPosition(
        thisModel,
        Position(selection.startLineNumber, selection.startColumn),
        wordPattern: configuration?.wordPattern,
        wordPatternFlags: configuration?.wordPatternFlags ?? '',
      );
      // The selection must be inside the word (or surround one word at most).
      final bool valid =
          word != null &&
          word.startColumn <= selection.startColumn &&
          word.endColumn >= selection.endColumn;
      if (!valid) {
        _clearSharedQuery();
        _stopAll(clearQuery: true);
        return _pending;
      }

      // Upstream clears a notebook-cell query when a focused non-notebook
      // editor takes over (`_stopSingular`, `wordHighlighter.ts:527-535`).
      final WordHighlighterQuery? previousQuery = WordHighlighter._sharedQuery;
      if (previousQuery != null &&
          _isNotebookScheme(previousQuery.modelUriScheme) &&
          !_isNotebookCell) {
        _clearSharedQuery();
      }

      final Range wordRange = Range(
        selection.startLineNumber,
        word.startColumn,
        selection.startLineNumber,
        word.endColumn,
      );
      // Upstream `wordHighlighter.ts:706-711`: a focused editor publishes the
      // shared query (model + selection) other editors / notebook cells reuse.
      WordHighlighter._sharedQuery = WordHighlighterQuery(
        model: thisModel,
        selection: selection,
        controller: _controller,
        word: word.word,
        wordRange: wordRange,
        modelUriScheme: uriScheme,
      );
    } else if (WordHighlighter._sharedQuery == null) {
      // Upstream `wordHighlighter.ts:677-682`: a non-focused editor (for
      // example a new notebook cell scrolled into view) with no previous query
      // has nothing to highlight.
      _stopAll(clearQuery: true);
      return _pending;
    }

    final WordHighlighterQuery query = WordHighlighter._sharedQuery!;
    if (identical(thisModel, query.model)) {
      // Upstream `wordHighlighter.ts:717`: only the model that initiated the
      // query triggers new worker requests.
      final Position active = query.selection.getPosition();
      // Same symbol: if the caret moved onto an already highlighted occurrence,
      // keep the current decorations (upstream `_run`'s early return).
      if (!force &&
          _highlights.any(
            (DocumentHighlight highlight) =>
                Range.containsPosition(highlight.range, active),
          )) {
        return _pending;
      }

      _cancelRequest();
      final bool hadHighlights = _highlights.isNotEmpty;
      _highlights = const <DocumentHighlight>[];
      _currentWord = query.word;
      _currentWordRange = query.wordRange;
      if (hadHighlights) _onDecorationsChanged();
      _clearOtherHighlighters();

      final List<MonacoEditorController> otherControllers =
          _otherControllersFor(query.model, modelScheme: query.modelUriScheme);
      return _startRequest(
        query: query,
        otherControllers: otherControllers,
        service: _service(),
      );
    }

    if (_isNotebookCell) {
      // Upstream `wordHighlighter.ts:763-788`: a notebook cell that is not the
      // query model resolves the query owner's model/selection and highlights
      // itself through the multi-document providers.
      _cancelRequest();
      return _startRequest(
        query: query,
        otherControllers: <MonacoEditorController>[_controller],
        service: _service(),
      );
    }

    // A non-focused editor on a different plain model does nothing; a focused
    // editor always overwrites the shared query above (`wordHighlighter.ts:717`
    // else branch).
    return _pending;
  }

  Future<void> _startRequest({
    required WordHighlighterQuery query,
    required List<MonacoEditorController> otherControllers,
    required DocumentHighlightService service,
  }) {
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    final int requestId = _requestId;
    _requestToken = tokenSource;
    final bool mergeProviders = _readMergeProviders();
    final int delay = _readDelayMilliseconds();
    final Future<void> future = () async {
      Map<Document, List<DocumentHighlight>> results;
      try {
        if (otherControllers.isEmpty) {
          results = <Document, List<DocumentHighlight>>{
            query.model: await service.provideHighlights(
              controller: query.controller,
              position: query.selection.getPosition(),
              mergeProviders: mergeProviders,
              token: tokenSource.token,
            ),
          };
        } else {
          // Upstream `computeWithModel`: with other models the query goes
          // through the multi-document providers.
          results = await service.provideMultiModelHighlights(
            controller: query.controller,
            position: query.selection.getPosition(),
            otherControllers: otherControllers,
            token: tokenSource.token,
          );
        }
      } catch (_) {
        results = <Document, List<DocumentHighlight>>{};
      }
      if (_disposed ||
          requestId != _requestId ||
          tokenSource.token.isCancelled) {
        return;
      }
      if (delay > 0) {
        await Future<void>.delayed(Duration(milliseconds: delay));
        if (_disposed ||
            requestId != _requestId ||
            tokenSource.token.isCancelled) {
          return;
        }
      }
      _applyResults(results, word: query.word, wordRange: query.wordRange);
    }();
    _pending = future;
    return future;
  }
}
