// Linked-editing session (`contrib/linkedEditing/browser/linkedEditing.ts`).
//
// Port of upstream `LinkedEditingContribution`:
//
//  * when `linkedEditing` or `renameOnType` is enabled, a cursor/selection
//    change queries the [LinkedEditingRangeService] for the primary cursor;
//  * the first provider result whose ranges contain the cursor becomes the
//    session: the containing range is moved to index 0 (the *reference* range)
//    and every range is tracked in the model as a decoration with
//    `AlwaysGrowsWhenTypingAtEdges` stickiness, exactly like upstream's
//    `linked-editing-decoration`;
//  * typing inside the reference range schedules a mirror sync: each other
//    range is updated to the new reference value using the common prefix/suffix
//    diff, `wordPattern` (provider first, then language configuration) rejects
//    values that are not a full word;
//  * the language configuration's word definition is cached
//    (`_languageWordPattern`, upstream `linkedEditing.ts:76`) and refreshed
//    through the model's `onDidChangeLanguageConfiguration` subscription
//    (`:140-144`) while the feature is enabled; `_currentWordPattern` is only
//    replaced when a provider result arrives (`:335`) — a configuration change
//    alone does not replace the pattern of the active session;
//  * content edits outside the reference range, cursor moves out of it,
//    multi-cursor selections, a language/option/service change, read-only mode,
//    `Escape` (`cancelLinkedEditingInput`) and disposal all end the session;
//  * the `editor.action.linkedEditing` command force-starts a one-shot session.
//    Like upstream's `updateRanges(true)` this works with the option disabled,
//    and like upstream the contribution installs no cursor/content listeners
//    while disabled: the ranges are highlighted once, are not mirrored, and
//    stay until the command runs again, `Escape` cancels, or a model/option/
//    service change reinitializes the contribution;
//  * provider registry changes refresh an enabled session (`onDidChange`).
//
// Deliberate differences from JS:
//  * mirror edits are applied through the controller (one undo group with the
//    triggering edit) rather than `editor.executeEdits('linkedEditing', ...)`;
//  * `updateRanges` / `settled` replace `currentUpdateTriggerPromise` and
//    `currentSyncTriggerPromise`; there is no visible `Delayer` debounce
//    (events trigger a microtask; `setDebounceDuration` exists for parity);
//  * read-only editors never start a session (upstream's contribution does not
//    check `readOnly` itself; the action's `writable` precondition is the only
//    guard there). Keeping read-only editors session-free matches the
//    observable behavior requirement that linked editing ends in read-only mode.
import 'dart:async';

import '../language/document_highlight.dart' show defaultWordPattern;
import '../language/language_configuration.dart';
import '../language/language_features.dart'
    show CancellationTokenSource, LanguageFeatureRegistry, MonacoDisposable;
import '../language/linked_editing.dart';
import '../textbuffer/decorations.dart' show DecorationSpec;
import '../textbuffer/document.dart';
import '../textbuffer/interval_tree.dart'
    show DecorationOptionsLike, TrackedRangeStickiness;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'monaco_editor_controller.dart';

/// One mirror edit produced by the sync pass. Columns follow the usual
/// end-exclusive [Range] convention.
class LinkedEditingMirrorEdit {
  const LinkedEditingMirrorEdit(this.range, this.text);

  final Range range;
  final String text;
}

/// Applies a batch of mirror edits to the model while leaving the controller's
/// cursor tracking and undo grouping to the controller implementation.
typedef LinkedEditingEditApplier =
    Future<void> Function(List<LinkedEditingMirrorEdit> edits);

/// Upstream's `LinkedEditingContribution`, reduced to the state and operations
/// the Dart controller/widget need.
class LinkedEditingSession {
  LinkedEditingSession({
    required MonacoEditorController controller,
    required LinkedEditingRangeService Function() service,
    required LinkedEditingEditApplier applyEdits,
    required void Function() onDecorationsChanged,
    Duration debounceDuration = Duration.zero,
  }) : _controller = controller,
       _service = service,
       _applyEdits = applyEdits,
       _onDecorationsChanged = onDecorationsChanged,
       _debounceDuration = debounceDuration {
    _lastEnabled = _readEnabled();
  }

  final MonacoEditorController _controller;
  final LinkedEditingRangeService Function() _service;
  final LinkedEditingEditApplier _applyEdits;
  final void Function() _onDecorationsChanged;

  Duration _debounceDuration;

  /// Decoration ids in session order: index 0 is the reference range.
  List<String> _decorationIds = const <String>[];

  RegExp? _currentWordPattern;

  /// Upstream `_languageWordPattern` (`linkedEditing.ts:76`): the language
  /// configuration's resolved word definition, cached and refreshed by the
  /// enabled-only `onDidChangeLanguageConfiguration` subscription
  /// (`:140-144`, `Event.runAndSubscribe`). Like upstream it starts out null
  /// and is only assigned by that subscription, so a one-shot session started
  /// through `editor.action.linkedEditing` before the option was ever enabled
  /// has no language word pattern.
  RegExp? _languageWordPattern;

  /// Whether the language-configuration listener is currently installed;
  /// mirrors the `model.onDidChangeLanguageConfiguration` entry in upstream's
  /// `_localToDispose` (`linkedEditing.ts:132-144`).
  bool _languageConfigurationListening = false;

  bool _lastEnabled = false;

  /// True while the session is applying mirror edits, so the resulting model
  /// content change schedules a range refresh instead of another sync.
  bool _ignoreChangeEvent = false;

  bool _disposed = false;

  /// Bumped whenever decorations are (re)set or cleared; a pending sync that
  /// captured an older token is dropped.
  int _syncToken = 0;
  int _syncScheduleId = 0;
  int _updateScheduleId = 0;

  int _requestId = 0;
  CancellationTokenSource? _requestCts;
  Position? _requestPosition;
  int? _requestModelVersion;

  LanguageFeatureRegistry<LinkedEditingRangeProvider>? _subscribedRegistry;
  MonacoDisposable? _registrySubscription;

  Future<void> _pendingUpdate = Future<void>.value();
  Future<void> _pendingSync = Future<void>.value();

  // ---------------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------------

  /// Mirrors upstream's `LinkedEditingInputVisible` context key.
  bool get isActive => ranges.isNotEmpty;

  /// The current linked ranges with the reference range first.
  List<Range> get ranges {
    final List<Range> result = <Range>[];
    for (final String id in _decorationIds) {
      final Range? range = _controller.model.getDecorationRange(id);
      if (range != null) result.add(range);
    }
    return List<Range>.unmodifiable(result);
  }

  /// The range the cursor is currently editing, or null when no session is
  /// active.
  Range? get referenceRange {
    final List<Range> current = ranges;
    return current.isEmpty ? null : current.first;
  }

  /// The word pattern the session validates the reference value against.
  ///
  /// Upstream `_currentWordPattern` (`linkedEditing.ts:77`): provider
  /// `wordPattern` first, then the language cache; replaced only when a
  /// provider result arrives (`:335`), never directly by a configuration
  /// change.
  RegExp? get wordPattern => _currentWordPattern;

  /// The cached language-configuration word definition (upstream
  /// `_languageWordPattern`), refreshed on a language-configuration change
  /// while the feature is enabled. Exposed for tests/tools; [wordPattern] is
  /// the pattern the sync pass actually validates against.
  RegExp? get languageWordPattern => _languageWordPattern;

  /// True when the active ranges come from `editor.action.linkedEditing` while
  /// the `linkedEditing`/`renameOnType` option is off. While disabled the
  /// contribution installs no cursor/content listeners (upstream), so such a
  /// session is a one-shot highlight that only `start`, `cancel` or a
  /// reinitialization changes.
  bool get isForced => _decorationIds.isNotEmpty && !_enabled;

  /// Snapshot of the reference range and mirrors, exposed for tests/tools.
  List<Range> get currentRanges => ranges;

  /// Completes when the latest scheduled update/sync chain (including any
  /// follow-up refresh scheduled by mirror edits) has settled.
  Future<void> get settled async {
    Future<void> update = _pendingUpdate;
    Future<void> sync = _pendingSync;
    for (int i = 0; i < 32; i++) {
      await update;
      await sync;
      final Future<void> nextUpdate = _pendingUpdate;
      final Future<void> nextSync = _pendingSync;
      if (identical(nextUpdate, update) && identical(nextSync, sync)) return;
      update = nextUpdate;
      sync = nextSync;
    }
  }

  /// Test hook mirroring upstream `setDebounceDuration(timeInMS)`. Zero (the
  /// default) schedules event-driven updates on the next microtask.
  void setDebounceDuration(int milliseconds) {
    _debounceDuration = Duration(milliseconds: milliseconds < 0 ? 0 : milliseconds);
  }

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  /// Schedules the initial query when the option is enabled. Called by the
  /// controller constructor after all fields are wired.
  void initialize() {
    if (_disposed) return;
    _syncRegistrySubscription();
    _lastEnabled = _readEnabled();
    if (_lastEnabled) {
      // Upstream constructor ends with `reinitialize(true)`; its enabled
      // branch installs the `Event.runAndSubscribe(model.onDidChangeLanguage
      // Configuration, ...)` subscription, which immediately fills
      // `_languageWordPattern` (`linkedEditing.ts:140-144`).
      _subscribeLanguageConfiguration();
      _refreshLanguageWordPattern();
      _scheduleUpdate();
    }
  }

  /// Reinitializes after an option, language or service change: clears the
  /// current session and re-queries when enabled (upstream `reinitialize`).
  void reinitialize() {
    if (_disposed) return;
    _syncRegistrySubscription();
    // Upstream `_localToDispose.clear()` (`linkedEditing.ts:132`) drops the
    // language-configuration subscription; the cached pattern itself is not
    // reset (it is only assigned inside the enabled subscription callback).
    _unsubscribeLanguageConfiguration();
    _lastEnabled = _readEnabled();
    // Invalidate any scheduled update from before the reinitialization.
    _updateScheduleId++;
    _cancelRequest();
    // Forget the previous query coordinates so the re-query after an option /
    // language / service change runs even at the same cursor position and
    // model version.
    _requestPosition = null;
    _requestModelVersion = null;
    _clearDecorations(notify: true);
    if (_lastEnabled) {
      _subscribeLanguageConfiguration();
      _refreshLanguageWordPattern();
      _scheduleUpdate();
    }
  }

  /// Called by the controller for every emitted change.
  void handleChange(MonacoEditorChange change) {
    if (_disposed) return;
    if (change.options) {
      final bool enabled = _readEnabled();
      if (enabled == _lastEnabled) return;
      reinitialize();
      return;
    }
    if (change.language) {
      // A language/document switch ends the current session and may start a
      // new one for the new language's providers.
      reinitialize();
      return;
    }
    // Content changes carry the concrete change list and go through
    // [handleDocumentContent]. Ignore the selection flag that accompanies
    // them so a typing edit does not race the sync with a separate query.
    if (change.content) return;
    if (change.selection && _enabled) {
      _scheduleUpdate();
    }
  }

  /// Called by the controller from its document content listener with the
  /// concrete edits. Runs at a point where decoration ranges have already been
  /// shifted by the model, mirroring upstream `onDidChangeModelContent`.
  void handleDocumentContent(DocumentContentChangedEvent event) {
    if (_disposed || !_enabled) {
      // Upstream only registers `onDidChangeModelContent` when the feature is
      // enabled. A force-started session with the option off is a one-shot
      // highlight: typing does not mirror and moving the cursor does not
      // clear it.
      return;
    }
    if (_ignoreChangeEvent) {
      // Our own mirror edit: upstream still refreshes ranges from the content
      // event (`_ignoreChangeEvent` falls through to `triggerRangeUpdate`).
      _scheduleUpdate();
      return;
    }
    if (_decorationIds.isNotEmpty) {
      final Range? reference = referenceRange;
      if (reference != null &&
          event.changes.isNotEmpty &&
          event.changes.every(
            (DocumentContentChange change) =>
                Range.intersectRanges(reference, change.range) != null,
          )) {
        _requestModelVersion = _controller.model.getVersionId();
        _scheduleSync(_syncToken);
        return;
      }
    }
    _scheduleUpdate();
  }

  /// `editor.action.linkedEditing`: force-start (or refresh) a session.
  Future<void> start() {
    if (_disposed) return Future<void>.value();
    // The explicit command supersedes a pending debounced cursor/content
    // update: upstream calls `updateRanges(true)` right away.
    _updateScheduleId++;
    return updateRanges(force: true);
  }

  /// `cancelLinkedEditingInput` / Escape: ends the session immediately.
  void cancel() {
    if (_disposed) return;
    // Stop any pending scheduled update so it cannot reopen the session.
    _updateScheduleId++;
    _cancelRequest();
    _clearDecorations(notify: true);
    _requestPosition = null;
    _requestModelVersion = null;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _unsubscribeLanguageConfiguration();
    _registrySubscription?.call();
    _registrySubscription = null;
    _subscribedRegistry = null;
    _cancelRequest();
    _updateScheduleId++;
    _syncScheduleId++;
    _clearDecorations(notify: false);
  }

  // ---------------------------------------------------------------------------
  // Range query (`updateRanges`)
  // ---------------------------------------------------------------------------

  /// Queries the providers at the primary cursor. Completes when the request
  /// has been applied or discarded.
  Future<void> updateRanges({bool force = false}) {
    if (_disposed) return Future<void>.value();
    final Future<void> future = _runUpdate(force: force);
    _pendingUpdate = future;
    return future;
  }

  Future<void> _runUpdate({required bool force}) async {
    if (_disposed) return;
    final Document model = _controller.model;
    final Position position = _controller.primarySelection.getPosition();
    final int modelVersionId = model.getVersionId();

    // Upstream: `if (!this._enabled && !force || selections.length > 1)`.
    if ((!_enabled && !force) || _controller.selections.length > 1) {
      _cancelRequest();
      _clearDecorations(notify: true);
      _requestPosition = null;
      _requestModelVersion = null;
      return;
    }

    if (!force &&
        _requestPosition != null &&
        _requestModelVersion == modelVersionId) {
      if (Position.equals(_requestPosition, position)) return;
      final Range? current = referenceRange;
      if (current != null && Range.containsPosition(current, position)) {
        return;
      }
    }

    if (_requestPosition == null ||
        !Position.equals(_requestPosition, position)) {
      final Range? current = referenceRange;
      if (current == null || !Range.containsPosition(current, position)) {
        // Upstream clears the old ranges while computing the new ones.
        _cancelRequest();
        _clearDecorations(notify: true);
      }
    }

    _cancelRequest();
    final CancellationTokenSource cts = CancellationTokenSource();
    final int requestId = ++_requestId;
    _requestCts = cts;
    _requestPosition = position;
    _requestModelVersion = modelVersionId;

    LinkedEditingRanges? response;
    try {
      response = await _service().provideRanges(
        controller: _controller,
        position: position,
        token: cts.token,
      );
    } catch (_) {
      response = null;
    }
    if (_disposed ||
        requestId != _requestId ||
        cts.token.isCancelled ||
        !identical(_requestCts, cts)) {
      return;
    }
    _requestCts = null;
    if (modelVersionId != _controller.model.getVersionId()) {
      // A newer edit/query owns the state now; its own handler refreshes.
      return;
    }

    final List<Range> selected = <Range>[
      ...?response?.ranges,
    ];
    // Upstream `linkedEditing.ts:335`: `response?.wordPattern ||
    // this._languageWordPattern`. The language fallback is the cached value
    // refreshed by the configuration-change subscription, not a live read.
    _currentWordPattern =
        response?.wordPattern ??
        compileLinkedEditingWordPattern(response?.wordPatternSource) ??
        _languageWordPattern;

    bool foundReferenceRange = false;
    for (int i = 0; i < selected.length; i++) {
      if (Range.containsPosition(selected[i], position)) {
        foundReferenceRange = true;
        if (i != 0) {
          final Range reference = selected.removeAt(i);
          selected.insert(0, reference);
        }
        break;
      }
    }
    if (!foundReferenceRange) {
      // "Cannot do linked editing if the ranges are not where the cursor is."
      _clearDecorations(notify: true);
      return;
    }
    _setDecorations(selected);
  }

  void _setDecorations(List<Range> selected) {
    final List<Range> previous = ranges;
    final List<DecorationSpec> specs = <DecorationSpec>[
      for (final Range range in selected)
        DecorationSpec(
          range: range,
          options: const DecorationOptionsLike(
            className: 'linked-editing-decoration',
            // Upstream: `TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges`.
            stickiness: TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges,
          ),
        ),
    ];
    final List<String> ids;
    try {
      ids = _controller.model.deltaDecorations(_decorationIds, specs);
    } catch (_) {
      // A provider returned an invalid/out-of-document range; drop the session
      // rather than leaving the model half-decorated.
      _clearDecorations(notify: true);
      return;
    }
    _decorationIds = List<String>.unmodifiable(ids);
    // A completed query supersedes any mirror sync scheduled against the old
    // decorations (upstream `_syncRangesToken++`).
    _syncToken++;
    _syncScheduleId++;
    if (!_sameRanges(previous, selected)) {
      _onDecorationsChanged();
    }
  }

  // ---------------------------------------------------------------------------
  // Mirror sync (`_syncRanges`)
  // ---------------------------------------------------------------------------

  void _scheduleSync(int token) {
    if (_disposed) return;
    final int id = ++_syncScheduleId;
    final Future<void> future = Future<void>.microtask(() async {
      if (_disposed || id != _syncScheduleId) return;
      await _runSync(token);
    });
    _pendingSync = future;
  }

  Future<void> _runSync(int token) async {
    if (_disposed || token != _syncToken || _decorationIds.isEmpty) return;
    final Document model = _controller.model;
    final List<Range> current = ranges;
    if (current.isEmpty) {
      _scheduleUpdate();
      return;
    }
    final Range referenceRange = current.first;
    if (referenceRange.startLineNumber != referenceRange.endLineNumber) {
      _breakSession();
      _scheduleUpdate();
      return;
    }

    final String referenceValue = model.getValueInRange(referenceRange);
    if (!linkedEditingWordPatternMatches(_currentWordPattern, referenceValue)) {
      _breakSession();
      _scheduleUpdate();
      return;
    }

    final List<LinkedEditingMirrorEdit> edits = <LinkedEditingMirrorEdit>[];
    for (int i = 1; i < current.length; i++) {
      final Range mirrorRange = current[i];
      if (mirrorRange.startLineNumber != mirrorRange.endLineNumber) {
        edits.add(LinkedEditingMirrorEdit(mirrorRange, referenceValue));
        continue;
      }
      String oldValue = model.getValueInRange(mirrorRange);
      String newValue = referenceValue;
      int rangeStartColumn = mirrorRange.startColumn;
      int rangeEndColumn = mirrorRange.endColumn;

      final int commonPrefix = _commonPrefixLength(oldValue, newValue);
      rangeStartColumn += commonPrefix;
      oldValue = oldValue.substring(commonPrefix);
      newValue = newValue.substring(commonPrefix);

      final int commonSuffix = _commonSuffixLength(oldValue, newValue);
      rangeEndColumn -= commonSuffix;
      oldValue = oldValue.substring(0, oldValue.length - commonSuffix);
      newValue = newValue.substring(0, newValue.length - commonSuffix);

      if (rangeStartColumn != rangeEndColumn || newValue.isNotEmpty) {
        edits.add(
          LinkedEditingMirrorEdit(
            Range(
              mirrorRange.startLineNumber,
              rangeStartColumn,
              mirrorRange.endLineNumber,
              rangeEndColumn,
            ),
            newValue,
          ),
        );
      }
    }

    if (edits.isNotEmpty) {
      if (_controller.readOnly) {
        _breakSession();
        _scheduleUpdate();
        return;
      }
      _ignoreChangeEvent = true;
      try {
        await _applyEdits(edits);
      } catch (_) {
        _breakSession();
      } finally {
        _ignoreChangeEvent = false;
      }
    }
    // Mirror edits emit a content change which schedules an update; a no-op
    // sync (for example typing a separator at the edge of the reference) still
    // needs the follow-up query so a cursor that moved out of the range clears
    // the session.
    if (!_disposed) _scheduleUpdate();
  }

  /// Ends the active session without clearing the request coordinates: the
  /// follow-up query (or the next cursor move) may legitimately start a new
  /// session, matching upstream's `clearRanges`.
  void _breakSession() {
    _clearDecorations(notify: true);
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  bool get _enabled => _lastEnabled;

  void _syncRegistrySubscription() {
    final LanguageFeatureRegistry<LinkedEditingRangeProvider> registry =
        _service().registry;
    if (identical(registry, _subscribedRegistry)) return;
    _registrySubscription?.call();
    _subscribedRegistry = registry;
    _registrySubscription = registry.onDidChange(_handleRegistryChanged);
  }

  void _handleRegistryChanged() {
    if (_disposed) return;
    // Upstream calls `reinitialize(false)` from `providers.onDidChange`; while
    // the feature is disabled that leaves a force-started one-shot highlight
    // alone. With the feature enabled, re-run the query at the cursor.
    if (!_enabled) return;
    reinitialize();
  }

  bool _readEnabled() {
    if (_controller.readOnly) return false;
    final Object? linked = _controller.options.optionValue('linkedEditing');
    final Object? renameOnType = _controller.options.optionValue('renameOnType');
    return linked == true || renameOnType == true;
  }

  /// Installs the enabled-only `onDidChangeLanguageConfiguration` listener
  /// (`linkedEditing.ts:140-144`), which is part of upstream's
  /// `_localToDispose` store and therefore only alive while the feature is
  /// enabled. The controller's listener is the port of
  /// `model.onDidChangeLanguageConfiguration`: it already filters by
  /// `e.affects(languageId)`.
  void _subscribeLanguageConfiguration() {
    if (_languageConfigurationListening) return;
    _controller.addLanguageConfigurationChangeListener(
      _handleLanguageConfigurationChanged,
    );
    _languageConfigurationListening = true;
  }

  void _unsubscribeLanguageConfiguration() {
    if (!_languageConfigurationListening) return;
    _controller.removeLanguageConfigurationChangeListener(
      _handleLanguageConfigurationChanged,
    );
    _languageConfigurationListening = false;
  }

  /// Upstream's model `onDidChangeLanguageConfiguration` callback
  /// (`linkedEditing.ts:140-144`): refresh `_languageWordPattern` only. The
  /// active session's `_currentWordPattern` keeps its value until the next
  /// provider result replaces it (`:335`).
  void _handleLanguageConfigurationChanged() {
    if (_disposed || !_enabled) return;
    _refreshLanguageWordPattern();
  }

  void _refreshLanguageWordPattern() {
    _languageWordPattern = _readLanguageWordPattern();
  }

  RegExp? _readLanguageWordPattern() {
    final LanguageConfiguration? configuration =
        _controller.languageConfiguration;
    final String? pattern = configuration?.wordPattern;
    // `ensureValidWordDefinition` keeps every flag of a global wordPattern and
    // rebuilds a non-global one with `g` + `i`/`m`/`u` only; invalid flags
    // behave like an absent configured pattern (upstream `_parseRegex` drops
    // the regex and the default word definition applies).
    final String? flags = wordPatternRegexFlags(
      configuration?.wordPatternFlags ?? '',
    );
    // Upstream `ResolvedLanguageConfiguration`
    // (`languageConfigurationRegistry.ts:382`): `wordDefinition =
    // underlyingConfig.wordPattern || DEFAULT_WORD_REGEXP`; `getWordDefinition`
    // (`:399`) returns that validated definition. A language without an
    // explicit pattern — or with no configuration registered at all —
    // therefore validates against the default word definition, not against
    // "no restriction".
    if (pattern == null || pattern.isEmpty || flags == null) {
      return compileLinkedEditingWordPattern(defaultWordPattern) ??
          RegExp(defaultWordPattern);
    }
    return compileLinkedEditingWordPattern(pattern, flags: flags);
  }

  void _scheduleUpdate() {
    if (_disposed) return;
    final int id = ++_updateScheduleId;
    Future<void> run() async {
      if (_disposed || id != _updateScheduleId) return;
      await _runUpdate(force: false);
    }

    final Future<void> future = _debounceDuration == Duration.zero
        ? Future<void>.microtask(run)
        : Future<void>.delayed(_debounceDuration, run);
    _pendingUpdate = future;
  }

  void _cancelRequest() {
    _requestId++;
    _requestCts?.cancel();
    _requestCts = null;
  }

  void _clearDecorations({required bool notify}) {
    _syncToken++;
    _syncScheduleId++;
    final bool hadSession = _decorationIds.isNotEmpty;
    if (hadSession) {
      try {
        _controller.model.deltaDecorations(
          _decorationIds,
          const <DecorationSpec>[],
        );
      } catch (_) {
        // The document may already be disposed during teardown.
      }
      _decorationIds = const <String>[];
    }
    if (hadSession && notify) _onDecorationsChanged();
  }

  static bool _sameRanges(List<Range> a, List<Range> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!Range.equalsRange(a[i], b[i])) return false;
    }
    return true;
  }
}

int _commonPrefixLength(String a, String b) {
  final int len = a.length < b.length ? a.length : b.length;
  int i = 0;
  for (; i < len; i++) {
    if (a.codeUnitAt(i) != b.codeUnitAt(i)) return i;
  }
  return len;
}

int _commonSuffixLength(String a, String b) {
  final int len = a.length < b.length ? a.length : b.length;
  int i = 0;
  final int aLast = a.length - 1;
  final int bLast = b.length - 1;
  for (; i < len; i++) {
    if (a.codeUnitAt(aLast - i) != b.codeUnitAt(bLast - i)) return i;
  }
  return len;
}
