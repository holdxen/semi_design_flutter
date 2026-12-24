// Symbol navigation: the keyboard-only walk over a "goto" result that has
// several locations.
//
// 1:1 port of VS Code `src/vs/editor/contrib/gotoSymbol/browser/symbolNavigation.ts`
// (commit bfbf12b35b9) and of its call site in
// `src/vs/editor/contrib/gotoSymbol/browser/goToCommands.ts:177-199`
// (`SymbolNavigationAction._onResult`):
//  * `ctxHasSymbols` (`RawContextKey('hasSymbols')`) is true while a
//    `goto`-mode multi-location result waits for `F12`
//    (`editor.gotoNextSymbolFromResult`, precondition `hasSymbols`);
//  * `put(anchor)` takes the result model from `anchor.parent.parent`
//    (`OneReference` → `FileReferences` → `ReferencesModel`). A model with at
//    most one reference resets the service instead (`references.length <= 1`);
//    otherwise `_currentModel` / `_currentIdx` are stored, `hasSymbols` is set
//    and the status message is shown;
//  * `revealNext(source)` advances `_currentIdx` modulo the reference count,
//    re-shows the status message and opens the reference with its selection
//    collapsed to the start of the range and
//    `TextEditorSelectionRevealType.NearTopIfOutsideViewport`. While that open
//    is in flight, editor change events are ignored (`_ignoreEditorChange` is
//    cleared in `finally`, so a failing open still releases it);
//  * the editor-state listener (`EditorState` + the `onDidChange` listener
//    registered by `put`): when the active editor's cursor position or model
//    content changes and the active model's resource / position is not one of
//    the model's references, `reset()` runs. The scan is upstream's: walk the
//    references while their uri equals the active model's uri and accept a
//    position contained by any of those reference ranges; a different uri
//    after the first match ends the scan;
//  * `reset()` clears `hasSymbols`, closes the status message (`_currentMessage
//    ?.close()`) and drops the model / index; the
//    `editor.gotoNextSymbolFromResult.cancel` handler calls it.
//
// What upstream does **not** have (checked at bfbf12b35b9):
//  * `SymbolNavigationService` has only `put` / `revealNext` / `reset`; there
//    is no `revealPrevious` and no `gotoPreviousSymbolFromResult` command.
//    Previous/next over the references is the peek's
//    `goToNextOrPreviousReference` (`goToNextReference` F4 / F12,
//    `goToPreviousReference` Shift+F4 / Shift+F12), already modelled by
//    `ReferencePeekController.nextOrPrevious` in
//    `editor_view/reference_peek_widget.dart`;
//  * `hasSymbols` is the only context key this service publishes (there is no
//    `symbolNavigation` context key). `editor.stablePeek` is not part of the
//    service either: it is read by `ReferencesController.toggleWidget`'s
//    `onDidSelectReference` and by the `closeReferenceSearch` bindings (see
//    `referencePeekStablePeek` / `ReferencePeekWidget.stablePeek` in
//    `editor_view/reference_peek_widget.dart`);
//  * the `Loading...` title is `ReferencesController.toggleWidget`'s
//    `_widget.setTitle(nls.localize('labelLoading', "Loading..."))`
//    (`peek/referencesController.ts:102`), modelled by
//    `ReferencePeekController.loading` (`editor_view/reference_peek_widget.dart`).
//
// Dart / port differences (documented per member):
//  * `ICodeEditorService.openCodeEditor` → the [SymbolNavigationOpenReference]
//    callback; the host opens the editor selecting the collapsed start of
//    `reference.range` with `NearTopIfOutsideViewport` (same collapse as
//    `_gotoReference`);
//  * `INotificationService.status(message)` → [onStatusMessageChanged] plus
//    [statusMessage]; closing the previous message is reported as `null`
//    (the port has no `IStatusHandle`);
//  * `IKeybindingService.lookupKeybinding('editor.gotoNextSymbolFromResult')`
//    → the [SymbolNavigationKeybindingLabel] callback. Upstream includes the
//    label in the message only when the keybinding exists (`kb ? ... : ...`),
//    so a `null` label gives the bare `Symbol {0} of {1}` form;
//  * `IContextKeyService` → [onContextKeysChanged] with the `{hasSymbols}`
//    map and the [contextKeys] getter; the callback fires only when the value
//    actually changes (hosts seed `hasSymbols: false` in their key context);
//  * `EditorState` iterates `ICodeEditorService.listCodeEditors()` and listens
//    to every editor's `onDidChangeCursorPosition` / `onDidChangeModelContent`.
//    The port has no global editor service: the host forwards the **active**
//    editor's cursor/content changes to [handleEditorChange] (the service is a
//    singleton upstream, so a host either owns one instance for all editors or
//    forwards the active editor to the owning instance);
//  * the port keeps no disposable `EditorState`; [handleEditorChange] is a
//    no-op once [hasSymbols] is false, which is what disposing the upstream
//    listener achieves;
//  * `isEqual(reference.uri, model.uri)` is plain string equality here, like
//    the rest of the port's reference model (URIs are strings, not `URI`);
//  * upstream `reset()` does not dispose the `ReferencesModel` (and upstream
//    `ReferencesModel.dispose()` only clears `groups`, keeping `references`
//    readable after `_onResult`'s `model.dispose(); symbolNavService.put(next)`).
//    This port's `ReferencesModel.dispose()` also clears `references`, so the
//    host must transfer the model to this service **without** disposing it
//    while [hasSymbols]; release it on reset/close itself;
//  * a model with one reference resets (upstream `if (refModel.references.length
//    <= 1) { this.reset(); return; }`), even when another model was active.
import '../textbuffer/position.dart';
import 'references_model.dart';

/// `ctxHasSymbols` (`symbolNavigation.ts:32`): the RawContextKey name.
///
/// Gates `editor.gotoNextSymbolFromResult` (precondition) and
/// `editor.gotoNextSymbolFromResult.cancel` (`when`).
const String hasSymbolsContextKey = 'hasSymbols';

/// `editor.gotoNextSymbolFromResult`, the command whose keybinding label is
/// read by `_showMessage` (`symbolNavigation.ts:143`).
const String symbolNavigationNextCommandId = 'editor.gotoNextSymbolFromResult';

/// `editor.gotoNextSymbolFromResult.cancel` (`symbolNavigation.ts:172`).
const String symbolNavigationCancelCommandId =
    'editor.gotoNextSymbolFromResult.cancel';

/// `_editorService.openCodeEditor({ resource, options: { selection:
/// Range.collapseToStart(reference.range), selectionRevealType:
/// NearTopIfOutsideViewport } }, source)`.
///
/// The host selects the collapsed start of [OneReference.range] and reveals it
/// near the top if it is outside the viewport. Errors propagate to the caller
/// of [SymbolNavigationService.revealNext].
typedef SymbolNavigationOpenReference = Future<void> Function(
  OneReference reference,
);

/// Publishes `{hasSymbols: bool}` to the host's context keys
/// (`_ctxHasSymbols.set(true)` / `.reset()`).
typedef SymbolNavigationContextKeysChanged = void Function(
  Map<String, Object?> keys,
);

/// `INotificationService.status(message)` / `_currentMessage?.close()`.
///
/// `null` means the previous status message was closed (the service was
/// reset). Non-null is the exact `_showMessage` text.
typedef SymbolNavigationStatusChanged = void Function(String? message);

/// `IKeybindingService.lookupKeybinding(commandId)?.getLabel()`.
typedef SymbolNavigationKeybindingLabel = String? Function(String commandId);

/// `SymbolNavigationService` (`symbolNavigation.ts:39-150`).
///
/// Owns the "goto" result being walked by `editor.gotoNextSymbolFromResult`
/// and the `hasSymbols` context key. See the file header for the upstream
/// mapping and the port differences.
class SymbolNavigationService {
  SymbolNavigationService({
    required this.openReference,
    this.onContextKeysChanged,
    this.onStatusMessageChanged,
    this.keybindingLabel,
  });

  /// Opens a reference in the editor; see [SymbolNavigationOpenReference].
  final SymbolNavigationOpenReference openReference;

  /// Receives `{hasSymbols: bool}` when the key changes.
  final SymbolNavigationContextKeysChanged? onContextKeysChanged;

  /// Receives the status message (null when it is closed).
  final SymbolNavigationStatusChanged? onStatusMessageChanged;

  /// Looks up the `editor.gotoNextSymbolFromResult` keybinding label.
  final SymbolNavigationKeybindingLabel? keybindingLabel;

  /// `_currentModel`.
  ReferencesModel? _currentModel;

  /// `_currentIdx` (`-1` while reset).
  int _currentIdx = -1;

  /// `_currentMessage` (the open status handle's last text).
  String? _currentMessage;

  /// `_ignoreEditorChange`: true while `revealNext`'s `openCodeEditor` runs.
  bool _ignoreEditorChange = false;

  /// The last `hasSymbols` value handed to [onContextKeysChanged]; `null`
  /// before the first publication.
  bool? _publishedHasSymbols;

  /// `_ctxHasSymbols`: whether a multi-location "goto" result is waiting for
  /// `editor.gotoNextSymbolFromResult`.
  bool get hasSymbols => _currentModel != null;

  /// `_currentModel`, the model passed to [put] (null after [reset]).
  ReferencesModel? get currentModel => _currentModel;

  /// `_currentModel.references` (empty after [reset]).
  List<OneReference> get locations =>
      _currentModel?.references ?? const <OneReference>[];

  /// `_currentIdx`: index into [locations] of the reference [revealNext] last
  /// opened (`-1` after [reset]).
  int get currentIndex => _currentIdx;

  /// `_currentModel.references[_currentIdx]`; null while reset.
  OneReference? get currentReference {
    final ReferencesModel? model = _currentModel;
    if (model == null) return null;
    if (_currentIdx < 0 || _currentIdx >= model.references.length) return null;
    return model.references[_currentIdx];
  }

  /// `_currentMessage`: the active status message, or null when none is shown.
  String? get statusMessage => _currentMessage;

  /// `_ignoreEditorChange`: whether editor change events are ignored because
  /// [revealNext] is opening a reference.
  bool get ignoreEditorChange => _ignoreEditorChange;

  /// The context-key map this service publishes.
  Map<String, Object?> get contextKeys => <String, Object?>{
    hasSymbolsContextKey: hasSymbols,
  };

  /// `_showMessage` with no active model: closes the previous status.
  void _closeMessage() {
    if (_currentMessage == null) return;
    _currentMessage = null;
    onStatusMessageChanged?.call(null);
  }

  /// `_showMessage` (`symbolNavigation.ts:139-149`):
  /// `Symbol {0} of {1}, {2} for next` when the
  /// `editor.gotoNextSymbolFromResult` keybinding exists, otherwise
  /// `Symbol {0} of {1}`.
  ///
  /// `_currentIdx + 1` means [put] reports the anchor as `Symbol 1 of N` even
  /// before the first [revealNext] (the initial `put` call follows
  /// `_showMessage`).
  void _showMessage() {
    final ReferencesModel? model = _currentModel;
    if (model == null) {
      _closeMessage();
      return;
    }
    final String? label = keybindingLabel?.call(symbolNavigationNextCommandId);
    final String message = label != null
        ? 'Symbol ${_currentIdx + 1} of ${model.references.length}, '
              '$label for next'
        : 'Symbol ${_currentIdx + 1} of ${model.references.length}';
    _currentMessage = message;
    onStatusMessageChanged?.call(message);
  }

  /// Publishes `{hasSymbols}` when it changed (`_ctxHasSymbols.set(true)` /
  /// `.reset()`).
  void _publishContextKeys() {
    final bool value = hasSymbols;
    if (_publishedHasSymbols == value) return;
    _publishedHasSymbols = value;
    onContextKeysChanged?.call(<String, Object?>{hasSymbolsContextKey: value});
  }

  /// `SymbolNavigationService.reset()`:
  /// `_ctxHasSymbols.reset(); _currentState?.dispose(); _currentMessage?.close();
  /// _currentModel = undefined; _currentIdx = -1;`.
  ///
  /// A no-op state-wise when no model is active; the context callback only
  /// fires when `hasSymbols` was true (or has never been published).
  void reset() {
    _currentModel = null;
    _currentIdx = -1;
    _publishContextKeys();
    _closeMessage();
  }

  /// `editor.gotoNextSymbolFromResult.cancel`'s handler: `reset()`.
  void cancel() => reset();

  /// `SymbolNavigationService.put(anchor)`:
  ///
  /// ```ts
  /// put(anchor: OneReference): void {
  ///   const refModel = anchor.parent.parent;
  ///   if (refModel.references.length <= 1) { this.reset(); return; }
  ///   this._currentModel = refModel;
  ///   this._currentIdx = refModel.references.indexOf(anchor);
  ///   this._ctxHasSymbols.set(true);
  ///   this._showMessage();
  ///   // EditorState listener ...
  /// }
  /// ```
  ///
  /// `anchor.parent.parent` is the owning [ReferencesModel]. The host must keep
  /// that model alive while [hasSymbols] (see the file header); the service
  /// never disposes it.
  void put(OneReference anchor) {
    final ReferencesModel refModel = anchor.parent.parent;
    if (refModel.references.length <= 1) {
      reset();
      return;
    }
    _currentModel = refModel;
    _currentIdx = refModel.references.indexOf(anchor);
    _publishContextKeys();
    _showMessage();
  }

  /// `SymbolNavigationService.revealNext(source)`:
  ///
  /// ```ts
  /// revealNext(source: ICodeEditor): Promise<any> {
  ///   if (!this._currentModel) return Promise.resolve();
  ///   this._currentIdx += 1;
  ///   this._currentIdx %= this._currentModel.references.length;
  ///   const reference = this._currentModel.references[this._currentIdx];
  ///   this._showMessage();
  ///   this._ignoreEditorChange = true;
  ///   return this._editorService.openCodeEditor({ ... }, source)
  ///     .finally(() => { this._ignoreEditorChange = false; });
  /// }
  /// ```
  ///
  /// With no active model this completes immediately without calling the host.
  /// The status message is re-shown on every step (also when the text is
  /// unchanged, like upstream creating a fresh status handle); errors from the
  /// open callback propagate after `_ignoreEditorChange` is cleared.
  Future<void> revealNext() async {
    final ReferencesModel? model = _currentModel;
    if (model == null) return;
    _currentIdx = (_currentIdx + 1) % model.references.length;
    final OneReference reference = model.references[_currentIdx];
    _showMessage();
    _ignoreEditorChange = true;
    try {
      await openReference(reference);
    } finally {
      _ignoreEditorChange = false;
    }
  }

  /// The `EditorState` + `put` editor-change listener (`symbolNavigation.ts:70-97`):
  ///
  /// ```ts
  /// const editor = this._editorService.getActiveCodeEditor();
  /// if (!editor) return;
  /// const model = editor.getModel();
  /// const position = editor.getPosition();
  /// if (!model || !position) return;
  /// let seenUri = false, seenPosition = false;
  /// for (const reference of refModel.references) {
  ///   if (isEqual(reference.uri, model.uri)) {
  ///     seenUri = true;
  ///     seenPosition = seenPosition || Range.containsPosition(reference.range, position);
  ///   } else if (seenUri) break;
  /// }
  /// if (!seenUri || !seenPosition) this.reset();
  /// ```
  ///
  /// The host calls this whenever the **active** editor's cursor position or
  /// model content changed (upstream `EditorState.onDidChange`). [uri] is the
  /// active editor's model uri and [position] its cursor; a null uri or
  /// position keeps the navigation (upstream returns early). URIs compare as
  /// plain strings (the port's reference model uses string resources). No-op
  /// while [ignoreEditorChange] (a [revealNext] open is in flight) or while
  /// [hasSymbols] is false.
  ///
  /// Returns [hasSymbols] after processing: false when the navigation was
  /// reset (or already inactive), true when it is still active.
  bool handleEditorChange({String? uri, Position? position}) {
    final ReferencesModel? model = _currentModel;
    if (model == null) return false;
    if (_ignoreEditorChange) return true;
    if (uri == null || position == null) return true;
    bool seenUri = false;
    bool seenPosition = false;
    for (final OneReference reference in model.references) {
      if (reference.uri == uri) {
        seenUri = true;
        seenPosition =
            seenPosition || reference.range.containsPositionIn(position);
      } else if (seenUri) {
        break;
      }
    }
    if (!seenUri || !seenPosition) {
      reset();
      return false;
    }
    return true;
  }
}
