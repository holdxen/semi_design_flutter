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
//    and move the cursor without re-querying; `.trigger` re-queries immediately.
//
// The port owns no view state: the widget reads [highlights] and paints them,
// and the controller calls [handleChange] for every content/selection/options
// change. Async results that arrive after a newer request, a stop, or a
// dispose are dropped.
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
}

/// Upstream's word highlighter contribution, reduced to the state and
/// navigation commands the Dart port needs.
class WordHighlighter {
  WordHighlighter({
    required MonacoEditorController controller,
    required DocumentHighlightService Function() service,
    required void Function() onDecorationsChanged,
    this.uriScheme = 'file',
  }) : _controller = controller,
       _service = service,
       _onDecorationsChanged = onDecorationsChanged {
    _lastEnablement = _readEnablement();
    _lastMergeProviders = _readMergeProviders();
    WordHighlighterRegistry.register(this);
  }

  final MonacoEditorController _controller;
  final DocumentHighlightService Function() _service;
  final void Function() _onDecorationsChanged;

  /// URI scheme of the editor's model. Upstream keys multi-file highlights by
  /// `model.uri` and only synchronizes editors whose models belong to the same
  /// scope; the Dart port groups the registered editors by scheme instead.
  /// Defaults to `'file'`; the host may override it (for example for notebook
  /// cells) before enabling `multiFile`.
  String uriScheme;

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
    _stopAll(clearQuery: true);
  }

  /// Called when the widget loses focus, mirroring upstream `onDidBlurEditorWidget`.
  void blur() => stop();

  void dispose() {
    if (_disposed) return;
    _disposed = true;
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

  void _stopAll({required bool clearQuery}) {
    _cancelRequest();
    final bool hadHighlights = _highlights.isNotEmpty;
    final bool hadQuery = _currentWord != null || _currentWordRange != null;
    _highlights = const <DocumentHighlight>[];
    // Upstream `_removeAllDecorations`: a stop clears the decorations of every
    // editor, not only the one that triggered it.
    _clearOtherHighlighters();
    if (clearQuery) {
      _currentWord = null;
      _currentWordRange = null;
    }
    if (hadHighlights || (clearQuery && hadQuery)) {
      _onDecorationsChanged();
    }
  }

  /// The other editors a `multiFile` query should synchronize with. Mirrors
  /// upstream `getOtherModelsToHighlight`: `singleFile`/`off` return none, and
  /// `multiFile` collects the other live editors' models. The Dart port groups
  /// them by URI scheme because [Document] carries no URI.
  List<WordHighlighter> _otherHighlighters() {
    if (_enablement != 'multiFile') return const <WordHighlighter>[];
    return <WordHighlighter>[
      for (final WordHighlighter other in WordHighlighterRegistry.editors)
        if (!identical(other, this) &&
            !other._disposed &&
            other.uriScheme == uriScheme)
          other,
    ];
  }

  /// Upstream `_removeAllDecorations`: clears the occurrence decorations of the
  /// other editors without cancelling their own queries.
  void _clearOtherHighlighters() {
    for (final WordHighlighter other in List<WordHighlighter>.of(
      WordHighlighterRegistry.editors,
    )) {
      if (identical(other, this)) continue;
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
    final Selection selection = _controller.primarySelection;
    final Document model = _controller.model;
    final LanguageConfiguration? configuration =
        _controller.languageConfiguration;

    // Upstream ignores multi-line selections.
    if (selection.startLineNumber != selection.endLineNumber) {
      _stopAll(clearQuery: true);
      return _pending;
    }

    final WordAtPosition? word = getWordAtPosition(
      model,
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
      _stopAll(clearQuery: true);
      return _pending;
    }

    final Position active = selection.getPosition();
    // Same symbol: if the caret moved onto an already highlighted occurrence,
    // keep the current decorations (upstream `_run`'s early return).
    if (!force &&
        _highlights.any(
          (DocumentHighlight highlight) =>
              Range.containsPosition(highlight.range, active),
        )) {
      return _pending;
    }

    final Range wordRange = Range(
      selection.startLineNumber,
      word.startColumn,
      selection.startLineNumber,
      word.endColumn,
    );
    // New word (or forced re-query): upstream stops the previous request and
    // removes its decorations from every editor (`_stopAll`) before asking the
    // providers again.
    _cancelRequest();
    final bool hadHighlights = _highlights.isNotEmpty;
    _highlights = const <DocumentHighlight>[];
    _currentWord = word.word;
    _currentWordRange = wordRange;
    if (hadHighlights) _onDecorationsChanged();
    _clearOtherHighlighters();

    // Upstream `getOtherModelsToHighlight`: only `multiFile` synchronizes other
    // editors; `singleFile` queries the primary model alone.
    final List<MonacoEditorController> otherControllers =
        <MonacoEditorController>[
          for (final WordHighlighter other in _otherHighlighters())
            other._controller,
        ];
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    final int requestId = _requestId;
    _requestToken = tokenSource;
    final bool mergeProviders = _readMergeProviders();
    final DocumentHighlightService service = _service();
    final int delay = _readDelayMilliseconds();
    final Future<void> future = () async {
      Map<Document, List<DocumentHighlight>> results;
      try {
        if (otherControllers.isEmpty) {
          results = <Document, List<DocumentHighlight>>{
            model: await service.provideHighlights(
              controller: _controller,
              position: active,
              mergeProviders: mergeProviders,
              token: tokenSource.token,
            ),
          };
        } else {
          // Upstream `computeWithModel`: with other models the query goes
          // through the multi-document providers.
          results = await service.provideMultiModelHighlights(
            controller: _controller,
            position: active,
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
      _applyResults(results, word: word.word, wordRange: wordRange);
    }();
    _pending = future;
    return future;
  }
}
