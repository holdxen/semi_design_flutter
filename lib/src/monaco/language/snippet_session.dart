// Snippet insertion session.
//
// Port of the snippet-session behavior of VS Code
// `src/vs/editor/contrib/snippet/browser/snippetSession.ts` (`OneSnippet` +
// `SnippetSession`, checkout `bfbf12b35b9`, 1.148.0), narrowed to this editor's
// controller contract:
//
//  * `start` inserts the expanded snippet text, appends a final tab stop when
//    the snippet uses placeholders but has none (upstream insertion parses with
//    `insertFinalTabstop: true`), registers one tracked range per placeholder
//    occurrence and selects the first tab-stop group.
//  * `applyEdits` ports `SnippetSession.createEditsAndSnippetsFromEdits`
//    (`snippetSession.ts:605-680`) for `ISnippetEdit[]` (the template
//    `SnippetController2.apply` uses, e.g. for drop/paste combined edits): it
//    replaces every edit's range in one batch, keeps the gaps between ranges
//    in the merged snippet, shares placeholder indices across ranges, honours
//    per-edit `keepWhitespace` and selects the first group (or the end of each
//    inserted text when there is no placeholder). Each edit fragment resolves
//    its variables with its own resolver context (upstream builds a
//    `CompositeSnippetVariableResolver` per edit, `snippetSession.ts:636-647`)
//    and materializes already resolved variables before the fragments are
//    merged, so a later fragment cannot re-resolve them.
//    Each placeholder occurrence keeps its own insertion line's leading
//    whitespace (for a multi-edit additions-based accept, read from the
//    document after the batch's addition edits and before its main snippet
//    edits; for a multi-selection `fromSource`/`merge` insertion, read from
//    that selection's own insertion line), which `OneSnippet.move` uses to
//    re-indent multiline transform output; one merged session stands in for
//    upstream's per-selection `OneSnippet` list (`snippetSession.ts:561-565,
//    583`).
//  * Repeated indices (`$1 … $1`) are one group. Selecting it selects every
//    occurrence, so typing into the group keeps the mirrors in sync (upstream
//    "snippets, repeated tabstops").
//  * Leaving a group applies its placeholder transforms
//    (`${1/regex/format/options}`) to the current placeholder text, like
//    upstream `OneSnippet.move` (upstream "snippets, transform", #96545).
//  * `next`/`previous` navigate index groups with the final tab stop last
//    (upstream `Placeholder.compareByIndex` + `groupBy`).
//  * Choices (`${1|a,b|}`) expose their options; `chooseOption` applies one the
//    way the upstream choice completion item does (replace the active
//    placeholder range with the option text).
//  * `merge` ports `SnippetSession.merge` / `OneSnippet.merge`
//    (`snippetSession.ts:306-386, 728-765`): inserting a nested string snippet
//    at the current selections merges its placeholders into the active
//    placeholder occurrence(s) using upstream's fractional indices
//    (`activeIndex + nestedIndex / nestingLevel`), drops placeholders nested in
//    the replaced placeholder, renormalizes non-final indices to `1..n`
//    (`_renormalizePlaceholderIndices`, #279349), keeps the active group
//    ordinal and applies the new active group's transforms before selecting
//    it. Trivial nested snippets (`OneSnippet.isTrivialSnippet`) and selection
//    count mismatches insert their text without merging and place the
//    selections at the ends of the inserted edits.
//
// Placeholder ranges are tracked with the upstream decoration semantics: the
// active tab stop uses `AlwaysGrowsWhenTypingAtEdges`, the final tab stop and
// every inactive placeholder use `NeverGrowsWhenTypingAtEdges` (upstream
// `OneSnippet._decor`), and edits are mapped like `nodeAcceptEdit` from
// `textbuffer/interval_tree.dart`. Tracking is done here (rather than with
// controller tracked decorations) so that typing over a multi-cursor mirrored
// group still grows the placeholder ranges like upstream decorations do.
//
// Last-placeholder mode (`SnippetController2._updateState`,
// `snippetController2.ts:230-261`): [SnippetSession.modeState] exposes the
// session-derived context keys (`inSnippetMode`, `hasPrevTabstop`,
// `hasNextTabstop`, `inSnippetChoice`, upstream `snippetController2.ts:59-62,
// 253-256`) and returns all-false when the controller must cancel snippet
// mode: no placeholder, the final tab-stop group active
// (`isAtLastPlaceholder`, upstream `snippetSession.ts:215-217`), or the
// selections no longer inside the placeholder groups
// (`isSelectionWithinPlaceholders`, upstream `snippetSession.ts:812-884`).
// Upstream cancels as soon as the last placeholder is reached, so Tab falls
// through to indentation (`jumpToNextSnippetPlaceholder` has the
// `hasNextTabstop` precondition, `snippetController2.ts:348-357`); the session
// itself keeps the last group active. This port keeps its existing `next()`
// contract: moving onto the last group returns true and leaves it active,
// `next()` from the last group finishes the session and returns false.
//
// The controller/semi layers consume [SnippetSession.modeState]: the
// controller gates `insertSnippet` (merge), Tab and Shift+Tab on it, and
// `SemiCodeEditor` checks its own snippet session, the controller's
// `activeSnippetSession` and the drop/paste controller's
// `activeSnippetSession`, prunes them on key-down and handles Tab/Shift+Tab/
// Escape. Reaching the final placeholder disposes the session; the widget
// consumes the Tab that lands on `$0` and the next Tab indents.
//
// Selection-driven cancellation (wave166, upstream `SnippetController2`'s
// `onDidChangeCursorSelection`/`onDidChangeModel`/flush listeners,
// `snippetController2.ts:225-227,230-261`): the port's controller notifier
// re-runs `_updateState` on every emitted selection/model/content change for
// the session it owns (`MonacoEditorController._updateSnippetState`), and the
// widget re-runs the same conditions for its completion session
// (`SemiCodeEditor._updateWidgetSnippetState`) and the drop/paste session
// (`DropIntoEditorController.handleControllerChange`). All three cancel on
// the same conditions as `modeState` (no placeholder; final tab-stop group;
// selections outside the placeholder groups — with `model.pushStackElement()`
// before the cancel like `snippetController2.ts:249`).
// The two sessions that record a start point (`MonacoEditorController`'s
// `_snippetModelVersionId` and the drop/paste controller's) also cancel when
// the model's alternative version id returns to the id recorded at
// `insertSnippet`/drop-paste time (undo back to the "before" state,
// `snippetController2.ts:236-240`). The widget completion session has no
// version id (it is started by the suggest accept path, not through the
// controller's `insertSnippet`). Edits applied while a snippet insertion is in
// flight are not seen by the state update, like `_doInsert`'s
// `_snippetListener.clear()` (`snippetController2.ts:140-142`); the state is
// re-evaluated once after the insertion (`:223`). The port's controller always
// wraps a `Document`, so upstream's `hasModel` guard (`:231-234`) is the
// null-session check.
//
// Known gaps (they need editor/suggest/controller layers outside this file):
//  * The choice suggest widget is not ported: `_handleChoice` /
//    `InSnippetChoice` only surface through [SnippetSession.modeState]'s
//    `inSnippetChoice` flag, which no snippet choice completion provider
//    consumes. Overtyping capture is ported as [SnippetOvertypingCapturer]
//    (wave138): the will-type snapshot, 51200 limit, `lock`/`unlock` state and
//    per-index `getLastOvertypedInfo` mirror upstream `OvertypingCapturer`;
//    the controller owns it as `snippetOvertypingCapturer` and snapshots it
//    from `applyTextInput`. The suggestion widget calls `lock()` when a
//    suggest request triggers and `unlock()` when the session is hidden /
//    cancelled (`semi_code_editor.dart` `_requestSuggestions` / `_hideSuggest`,
//    wave139), and passes the capturer explicitly to its snippet accept
//    resolver calls (`suggestController.ts:451`); manual `insertSnippet` and
//    drop/paste do not pass it. The multiline `$SELECTION`/`$TM_SELECTED_TEXT`
//    indentation adjustment (`snippetVariables.ts:107-137`) is ported in the
//    controller's [SnippetContextVariableResolver]: the snippet parser runs
//    `adjustWhitespace` before resolving variables and passes each variable
//    occurrence's template leading whitespace ([SnippetVariableInfo]).
//  * Three session holders replace upstream's single controller session: the
//    widget completion session (`SemiCodeEditor._snippetSession`), the
//    controller `insertSnippet` session
//    (`MonacoEditorController.activeSnippetSession`) and the drop/paste
//    session (`DropIntoEditorController.activeSnippetSession`).
//    `insertSnippet` merges only into the controller-owned session; the
//    widget `_syncControllerSnippetSession` cancels widget/drop sessions when
//    a new controller session starts, so `insertSnippet` during a
//    widget-completion or drop/paste session replaces rather than merges (a
//    snippet completion during a controller/drop session likewise cancels
//    instead of merging). A new drop/paste cancels the controller and widget
//    sessions. Upstream's single controller would merge string inserts.
//  * Controller-owned snippet context keys (`inSnippetMode`, `hasPrevTabstop`,
//    `hasNextTabstop`, `inSnippetChoice`) are published to `ContextKeyService`
//    by `MonacoEditorController.applyContextKeys` from `_snippetSession`'s
//    `modeState`; widget-completion and drop/paste sessions are not published
//    through that controller method. Controller-level
//    `executeCommand('tab'/'outdent'/'editor.action.insertSnippet')` also sees
//    only the controller-owned session, so widget-completion and drop/paste
//    sessions respond only to the mounted `SemiCodeEditor` key handling.
//    The `leaveSnippet` (`cancel(true)`) and `acceptSnippet` (`finish()`)
//    commands are now registered on `MonacoEditorController` (with public
//    `leaveSnippet`/`cancelSnippet` and `acceptSnippet`/`finishSnippet`
//    methods), gated on `inSnippetMode` and operating on the controller-owned
//    session (`leaveSnippet` reduces selections to the primary cursor,
//    `acceptSnippet` steps `next()` to `$0` and keeps multi-cursor selections
//    there). `leaveSnippet` has `Escape` and `Shift+Escape` default rules at
//    weight 1130 (port `EditorContrib` 1100 + 30) with `when`:
//    `inSnippetMode && textInputFocus`; `acceptSnippet` has no default keybinding
//    (upstream `kbOpts` commented out). On a mounted `SemiCodeEditor`, its
//    hardcoded snippet branch still handles Escape/Tab for all three session
//    holders before keymap resolution (`leaveSnippet` keymap rules drive
//    `MonacoEditorView` and headless resolvers); `SemiCodeEditor` snippet Tab
//    also runs before `_handleSuggestKeyEvent` (upstream suggest accept weight
//    +90 > snippet +30).
//  * `fromSource`, `merge` and `applyEdits` resolve variables from the explicit
//    `variables` map and a host [SnippetVariableResolver] (for example
//    `MapSnippetVariableResolver` for host-injected values and
//    `SnippetTimeVariableResolver` including a host-injected
//    `CURRENT_TIMEZONE_NAME`). `applyEdits` and `merge` additionally accept a
//    [SnippetVariableResolverFactory] that is called once per edit / selection
//    with a [SnippetVariableContext] (original input index, batch count,
//    selection/range and template), matching upstream's per-edit composite
//    resolver in `createEditsAndSnippetsFromEdits` (`snippetSession.ts:636-647`
//    -> `:554-575`). That is the seam for `CURSOR_INDEX`/`CURSOR_NUMBER`,
//    `TM_SELECTED_TEXT`/`TM_LINE_NUMBER` and clipboard spread values.
//    `fromSource` accepts the same factory for a fresh insertion: `start()`
//    mirrors `createEditsAndSnippetsFromSelections` (`snippetSession.ts:505-583`)
//    with one fragment per editor selection when there is more than one;
//    without a factory an explicit `resolver` is shared by every selection,
//    and with neither the controller built-ins are derived per selection.
//    This file stays editor-agnostic: the controller's
//    `snippetVariableResolverFactory` auto-derives the selection, model/path,
//    clipboard, comment, time, workspace and random resolvers of
//    `snippetVariables.ts` from the controller and each context, while the
//    host still supplies explicit values through the map/resolver or a factory
//    of its own.
//
// Ported here: `SnippetSession.adjustWhitespace` (multi-line indentation
// normalization, upstream `snippetSession.ts:427-478`) through the static
// [SnippetSession.adjustWhitespace], `SnippetParser.parse(whitespaceAdjustment:
// ...)` (which runs it before variable resolution, like upstream) and
// `start()`, and `OneSnippet.move`'s
// re-indentation of multiline transform output (`snippetSession.ts:105-121`)
// through the line leading whitespace stored on the session at insertion and
// per placeholder occurrence (one per selection in a multi-selection
// `fromSource`/`merge` insertion, one per edit fragment in an `applyEdits`
// session), and
// `OneSnippet.move`'s stickiness for placeholders enclosing the active
// placeholder (`snippetSession.ts:169-175`), multi-selection fresh insertion
// (`start()` on `controller.selections`; per-selection whitespace adjustment,
// variable resolution and one edit batch) and the occurrence-by-occurrence
// variable snapshot replayed by [adjustSnippetWhitespace]. A direct
// `SnippetSession` built from a pre-resolved `SnippetParser.parse` result also
// inserts at every selection when there is more than one (the resolved
// template is serialized with variables materialized to text, so the
// pre-resolved values are replayed per cursor).
//
// Wave150: the controller's fresh `insertSnippet` now passes
// `resolverFactory: snippetVariableResolverFactory(...)` to `fromSource`, so
// multi-cursor `insertSnippet` resolves selection-dependent variables
// (`$CURSOR_*`, `$SELECTION`, `$TM_SELECTED_TEXT`, `$CLIPBOARD` spread) per
// cursor through the wave149 `start()` seam. Wave151 also wired the semi
// widget's snippet suggestion accept to per-selection edits (both with and
// without additionalTextEdits) using this seam. `applyTextInput` still
// captures overtyping for changed programmatic text inputs outside the
// opted-out snippet-session edits; additions-based accept remains one
// `applyEdits` batch rather than upstream's separate executeEdits + insert
// calls (pinned single-undo-element behavior).
//
// Wave153: the `applyEdits` seam no longer stores a single `''` for a
// multi-edit batch's `_snippetLineLeadingWhitespace`. Each fragment's
// insertion-line leading whitespace is read after the batch is applied (so an
// earlier edit adding indentation, e.g. an `additionalTextEdits` entry, is
// included) and assigned to that fragment's placeholder occurrences, making
// Tab-move multiline transform re-indentation in additions-based accepts match
// `createEditsAndSnippetsFromSelections` / `OneSnippet.move`. A single-edit
// batch keeps upstream `createEditsAndSnippetsFromEdits`' `''` (direct
// `SnippetController2.apply` path, unchanged). The per-edit variable context
// (caller index, batch count, LTR range) is unchanged. `Snippet`'s applyEdits
// transport serialization also writes a backfilled transform placeholder
// without its copied default children so the transform (not just its text)
// survives the merged-template re-parse; `merge`/`fromSource` behavior is
// unchanged.
//
// Wave154: `fromSource` multi-selection sessions (and `merge` on them) now
// store per-occurrence insertion-line leading whitespace. Each selection
// fragment's `lineLeadingWhitespace` (computed at the selection start, like
// `createEditsAndSnippetsFromSelections`' `SnippetSession.adjustWhitespace`
// call, `snippetSession.ts:561-565,583`) is assigned to the tab stops that
// fragment produced; `merge` nested occurrences keep inheriting the replaced
// outer occurrence's value (upstream merges into the outer `OneSnippet`, so
// the outer insertion line drives `OneSnippet.move`'s re-indentation). The
// session-level `_snippetLineLeadingWhitespace` stays the primary selection's
// value for the single-selection path and as fallback only.
// `applyEdits(..., perEditLineLeadingWhitespace: false)` selects literal
// upstream `createEditsAndSnippetsFromEdits`' `''` for every edit (the
// behavior for plain multi-edit `SnippetController2.apply(ISnippetEdit[])`
// callers); the default `true` keeps the additions-based accept extension.
// Its whitespace is computed from the document with the batch's non-main
// (addition) edits applied, so two main edits on the same line each read
// their own pre-main insertion line instead of the earlier main edit's
// inserted text. Edits remain assumed non-overlapping and range-sorted (the
// batch's merged text has always required that; upstream `TextModel.applyEdits`
// rejects overlapping operations).
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/indentation.dart' show normalizeIndentation;
import '../textbuffer/model_types.dart' show getLeadingWhitespace;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import 'formatting.dart' show MonacoTextEdit;
import 'snippet.dart';
import 'workspace_edit.dart' show SnippetEdit;

export 'workspace_edit.dart' show SnippetEdit;
export 'snippet.dart'
    show
        CompositeSnippetVariableResolver,
        MapSnippetVariableResolver,
        SnippetTimeVariableResolver,
        SnippetVariableResolver;

/// One captured overtyped selection: upstream `OvertypingCapturer`'s
/// `{ value: string; multiline: boolean }` (`suggestOvertypingCapturer.ts:15,51`).
class SnippetOvertypedInfo {
  const SnippetOvertypedInfo({required this.value, required this.multiline});

  /// The text the selection held just before a keyboard type replaced it.
  final String value;

  /// Whether that selection spanned more than one line; upstream uses it for
  /// the multiline `$SELECTION` indentation adjustment
  /// (`snippetVariables.ts:95-104,107-136`), which the controller's
  /// `SnippetContextVariableResolver` now applies before returning the value.
  final bool multiline;
}

/// Port of upstream `OvertypingCapturer`
/// (`contrib/suggest/browser/suggestOvertypingCapturer.ts:10-74`).
///
/// Upstream's SuggestController contribution owns one of these per editor and
/// listens to `editor.onWillType` (`:20-53`): when a keyboard type is about to
/// replace a non-empty selection, the selected text is saved per selection so
/// a snippet suggestion accepted afterwards can resolve
/// `$SELECTION`/`$TM_SELECTED_TEXT` from the *overtyped* text even though the
/// typing made the selection empty (`SelectionBasedVariableResolver`,
/// `snippetVariables.ts:95-106`). Note this is unrelated to
/// `editor.inputMode == 'overtype'` (the `Overtype` toggle): any keyboard type
/// that replaces a non-empty selection is captured, collapsed insertion mode
/// included. The copied properties are:
///
///  * the capture is skipped while locked (`suggestModel.onDidTrigger` locks,
///    `onDidCancel` unlocks; `:55-61`); the widget's suggest session owns
///    those calls through [lock]/[unlock];
///  * a will-type with no non-empty selection clears the previous snapshot
///    (`:36-41`);
///  * every selection is captured (multi-cursor) except that a selection
///    longer than [maxSelectionLength] aborts the capture (`:48-49`);
///  * [getLastOvertypedInfo] returns null for an out-of-range index (`:64-69`).
///
/// Port seams: the port has no `SuggestController` contribution on the
/// controller, so the controller owns the capturer, exposed as
/// `MonacoEditorController.snippetOvertypingCapturer`; the suggestion widget
/// calls [lock] when a suggest request triggers (`onDidTrigger`) and [unlock]
/// when the session is cancelled / hidden (`onDidCancel`). Only the suggestion
/// accept path passes the capturer to its snippet resolver
/// (`suggestController.ts:451`); manual `insertSnippet` and drop/paste omit
/// it. The [Document] text
/// model replaces upstream's `editor.getModel()`, and the list passed to
/// [onWillType] is the port's current selection list
/// (`editor.getSelections()`). Upstream invokes the capturer from
/// `editor.onWillType` (`codeEditorWidget.ts:1188-1198`, keyboard `_type`
/// only); the port controller calls [onWillType] from the platform text-input
/// seam before applying a changed `applyTextInput`.
class SnippetOvertypingCapturer {
  /// Upstream `OvertypingCapturer._maxSelectionLength` (`:12`).
  static const int maxSelectionLength = 51200;

  final List<SnippetOvertypedInfo> _lastOvertyped =
      <SnippetOvertypedInfo>[];
  bool _locked = false;

  /// Whether a suggest session currently suppresses captures
  /// (`suggestModel.onDidTrigger` / `onDidCancel`).
  bool get isLocked => _locked;

  /// `suggestModel.onDidTrigger` (`:55-57`).
  void lock() => _locked = true;

  /// `suggestModel.onDidCancel` (`:59-61`).
  void unlock() => _locked = false;

  /// `editor.onWillType` (`:20-53`): snapshot the selections a keyboard type
  /// is about to replace. Call this before the edit is applied; the capturer
  /// keeps its own copy of the text.
  void onWillType(Document model, List<Selection> selections) {
    if (_locked) return;

    // `if (!selections[i].isEmpty()) { willOvertype = true; break; }`.
    bool willOvertype = false;
    for (final Selection selection in selections) {
      if (selection.startLineNumber != selection.endLineNumber ||
          selection.startColumn != selection.endColumn) {
        willOvertype = true;
        break;
      }
    }
    if (!willOvertype) {
      // `:36-41`: a type that overtypes nothing clears the last snapshot.
      _lastOvertyped.clear();
      return;
    }

    // `this._lastOvertyped = []` (`:43`), then one entry per selection in
    // selection order.
    _lastOvertyped.clear();
    for (final Selection selection in selections) {
      final Range range = selection.getRange();
      // `:48-49`: a selection over the limit aborts the whole capture, leaving
      // the entries recorded for earlier selections in place (`return`).
      if (model.getValueLengthInRange(range) > maxSelectionLength) return;
      _lastOvertyped.add(
        SnippetOvertypedInfo(
          value: model.getValueInRange(range),
          multiline: selection.startLineNumber != selection.endLineNumber,
        ),
      );
    }
  }

  /// `getLastOvertypedInfo(idx)` (`:64-69`).
  SnippetOvertypedInfo? getLastOvertypedInfo(int idx) {
    if (idx >= 0 && idx < _lastOvertyped.length) return _lastOvertyped[idx];
    return null;
  }

  /// Whether any snapshot is currently retained (port inspection helper;
  /// upstream has no such API).
  bool get hasCapturedInfo => _lastOvertyped.isNotEmpty;
}

/// Per-edit / per-selection variable resolution context passed to a
/// [SnippetVariableResolverFactory].
///
/// Upstream builds one `CompositeSnippetVariableResolver` per edit
/// (`SnippetSession.createEditsAndSnippetsFromEdits`,
/// `snippetSession.ts:636-647`) and one per selection
/// (`createEditsAndSnippetsFromSelections`, `snippetSession.ts:554-575`).
/// Each composite mixes context-free resolvers (model/time/workspace/random)
/// with context-sensitive ones (clipboard/selection/comment) that receive the
/// edit's or selection's caller-supplied index and the batch size. This file
/// does not auto-derive those built-ins; the controller's
/// `snippetVariableResolverFactory` builds the upstream composite from this
/// context, and is called once for every edit (in `SnippetSession.applyEdits`)
/// or selection (in `SnippetSession.merge`).
class SnippetVariableContext {
  const SnippetVariableContext({
    required this.controller,
    required this.index,
    required this.count,
    required this.template,
    required this.selection,
  });

  /// The controller the snippet is applied to; [model] is upstream's `model`.
  final MonacoEditorController controller;

  /// Caller-supplied index (upstream `idx`): the edit's original input order
  /// in `applyEdits` or the selection's original input order in `merge`,
  /// never the range-sorted position. Used by upstream `CURSOR_INDEX`
  /// ([index]) / `CURSOR_NUMBER` (`index + 1`) and the clipboard resolver.
  final int index;

  /// Number of edits or selections in the batch (upstream
  /// `indexedSnippetEdits.length` / `indexedSelections.length`); the clipboard
  /// resolver's `spread` mode compares the clipboard line count against it.
  final int count;

  /// The template of this edit (in `applyEdits`) or the nested template of
  /// this selection (in `merge`).
  final String template;

  /// The edit range as upstream `Selection.fromRange(range, LTR)` in
  /// `applyEdits`, or the actual current selection in `merge`, so
  /// `selection.positionLineNumber` / `positionColumn` are the active end and
  /// `selection.selectionStart*` the anchor.
  final Selection selection;

  /// The document text model (upstream `model`).
  Document get model => controller.model;

  /// The normalized range of [selection] (`selection.getRange()`).
  Range get range => selection.getRange();
}

/// Builds the per-edit / per-selection resolver upstream creates in
/// `createEditsAndSnippetsFromEdits` (`snippetSession.ts:636-647`) and
/// `createEditsAndSnippetsFromSelections` (`snippetSession.ts:554-575`).
///
/// The controller's `snippetVariableResolverFactory` composes the built-in
/// resolvers of `snippetVariables.ts` (model/selection/clipboard/comment/
/// time/workspace/random) from the context; a host can also compose its own.
/// Explicit `variables` map entries always win over a resolver; a shared
/// `resolver` passed to `SnippetSession.applyEdits` / `SnippetSession.merge`
/// is consulted after this factory's resolver.
typedef SnippetVariableResolverFactory = SnippetVariableResolver Function(
  SnippetVariableContext context,
);

/// The effective resolver for one edit/selection: the factory's resolver
/// first, then the shared host resolver, like a composite whose delegates are
/// ordered per-context resolver and shared fallback.
SnippetVariableResolver? _variableResolverFor(
  SnippetVariableResolver? resolver,
  SnippetVariableResolverFactory? resolverFactory,
  SnippetVariableContext context,
) {
  if (resolverFactory == null) return resolver;
  final SnippetVariableResolver perContext = resolverFactory(context);
  if (resolver == null) return perContext;
  return CompositeSnippetVariableResolver(<SnippetVariableResolver>[
    perContext,
    resolver,
  ]);
}

/// The session-derived snippet context keys of upstream
/// `SnippetController2._updateState` (`snippetController2.ts:230-261`).
///
/// See [SnippetSession.modeState] for how the flags are derived.
class SnippetModeState {
  const SnippetModeState({
    required this.inSnippetMode,
    required this.hasPrevTabstop,
    required this.hasNextTabstop,
    required this.inSnippetChoice,
  });

  /// All-false state: the controller must cancel snippet mode and reset its
  /// context keys (upstream `SnippetController2.cancel`).
  static const SnippetModeState none = SnippetModeState(
    inSnippetMode: false,
    hasPrevTabstop: false,
    hasNextTabstop: false,
    inSnippetChoice: false,
  );

  /// `SnippetController2.InSnippetMode` (`inSnippetMode` context key).
  final bool inSnippetMode;

  /// `SnippetController2.HasPrevTabstop` (`hasPrevTabstop` context key).
  final bool hasPrevTabstop;

  /// `SnippetController2.HasNextTabstop` (`hasNextTabstop` context key).
  final bool hasNextTabstop;

  /// `SnippetController2.InSnippetChoice` (`inSnippetChoice` context key):
  /// set by upstream `_handleChoice` when `SnippetSession.activeChoice`
  /// exists, i.e. when the active group's first placeholder is a choice.
  final bool inSnippetChoice;

  @override
  bool operator ==(Object other) =>
      other is SnippetModeState &&
      other.inSnippetMode == inSnippetMode &&
      other.hasPrevTabstop == hasPrevTabstop &&
      other.hasNextTabstop == hasNextTabstop &&
      other.inSnippetChoice == inSnippetChoice;

  @override
  int get hashCode => Object.hash(
    inSnippetMode,
    hasPrevTabstop,
    hasNextTabstop,
    inSnippetChoice,
  );

  @override
  String toString() =>
      'SnippetModeState(inSnippetMode: $inSnippetMode, '
      'hasPrevTabstop: $hasPrevTabstop, hasNextTabstop: $hasNextTabstop, '
      'inSnippetChoice: $inSnippetChoice)';
}

class SnippetSession {
  // Public parameter name follows upstream `ISnippetSessionInsertOptions`;
  // the lint's private initializing formal would require an underscore
  // parameter name, and the static method below already uses the upstream
  // `adjustWhitespace` name.
  SnippetSession({
    required this.controller,
    required this.snippet,
    bool adjustWhitespace = true,
  })  :
        // ignore: prefer_initializing_formals
        _adjustWhitespace = adjustWhitespace;

  factory SnippetSession.fromSource({
    required MonacoEditorController controller,
    required String source,
    Map<String, String> variables = const <String, String>{},
    SnippetVariableResolver? resolver,
    SnippetVariableResolverFactory? resolverFactory,
    bool adjustWhitespace = true,
  }) {
    final SnippetSession session = SnippetSession(
      controller: controller,
      // Variables are resolved in [start], after the template has gone through
      // `SnippetSession.adjustWhitespace`, matching upstream's
      // `parse -> adjustWhitespace -> resolveVariables` order
      // (`snippetSession.ts:554-575`). The pre-start snippet keeps the raw
      // template structure (explicit `variables` still expanded).
      snippet: SnippetParser.parse(
        source,
        variables: variables,
      ),
      adjustWhitespace: adjustWhitespace,
    );
    session._deferredSource = source;
    session._deferredVariables = variables;
    session._deferredResolver = resolver;
    session._deferredResolverFactory = resolverFactory;
    return session;
  }

  /// Applies [edits] as one snippet session, like upstream
  /// `SnippetController2.apply(ISnippetEdit[])` (`snippetController2.ts:100-118`
  /// -> `SnippetSession.createEditsAndSnippetsFromEdits`,
  /// `snippetSession.ts:605-680`, and `SnippetSession.insert`
  /// `snippetSession.ts:700-748`).
  ///
  /// Each edit's [SnippetEdit.range] is replaced by its snippet's insertable
  /// text; text between the ranges is kept and joins the merged snippet the
  /// way upstream appends it as `Text` nodes, so placeholder offsets and
  /// groups work across all edited ranges. Repeated placeholder indices in
  /// different edits form one tab-stop group (`$1 … $1`), and a final tab stop
  /// is appended when the merged snippet uses placeholders but has none
  /// (`ensureFinalTabstop(snippet, false, true)`). The first placeholder group
  /// is selected afterwards; a snippet without any placeholder leaves one
  /// collapsed selection at the end of each inserted text (upstream
  /// `SnippetSession.insert`).
  ///
  /// [adjustWhitespace] is upstream's `ISnippetSessionInsertOptions` default
  /// (true); per edit, [SnippetEdit.keepWhitespace] overrides it:
  /// `adjustIndentation = keepWhitespace !== undefined ? !keepWhitespace :
  /// adjustWhitespace` (`snippetSession.ts:639`). The indentation reference is
  /// each range's start line, like upstream `adjustWhitespace(model,
  /// range.getStartPosition(), ...)`.
  ///
  /// Leading whitespace for `OneSnippet.move`'s multiline transform
  /// re-indentation is stored per placeholder occurrence and attributed to the
  /// fragment that produced the occurrence's tab stops. By default
  /// ([perEditLineLeadingWhitespace] `true`), a multi-edit batch reads each
  /// main fragment's insertion-line leading whitespace as
  /// `createEditsAndSnippetsFromSelections` does for an additions-based
  /// snippet suggestion accept (`snippetSession.ts:561-565,583`;
  /// `suggestController.ts:337-377,436-451`): the batch's addition edits
  /// (`additionalTextEdits`, represented here by the edits whose fragment
  /// produced no tab stops, escaped text) are treated as applied before the
  /// main snippet edits, so an addition adding indentation at the line start
  /// counts while an earlier main edit on the same line does not extend a
  /// later main edit's leading whitespace. This mirrors
  /// `createEditsAndSnippetsFromSelections` storing one `OneSnippet` per
  /// selection with its own `SnippetSession.adjustWhitespace` result and
  /// `OneSnippet.move` (`snippetSession.ts:105-121`).
  ///
  /// Literal upstream `createEditsAndSnippetsFromEdits` builds its single
  /// `OneSnippet` with `''` (`snippetSession.ts:677-679`), the behavior for a
  /// direct `SnippetController2.apply(ISnippetEdit[])` batch (drop/paste,
  /// workspace edit). A single-edit batch always keeps that `''`.
  /// [perEditLineLeadingWhitespace] `false` selects the literal `''` for every
  /// edit of a multi-edit batch too; the default `true` is the port extension
  /// for the additions-based accept shape, because this seam cannot tell a
  /// caller's main edits from its additions and the semi suggestion accept
  /// reaches it as one batch (`semi_code_editor.dart` `_acceptSuggestion`).
  /// Plain multi-edit callers (drop/paste, workspace edit, any other
  /// `SnippetController2.apply(ISnippetEdit[])` equivalent) should pass
  /// `false`.
  ///
  /// Variables in every edit's template are resolved before its fragment is
  /// serialized and merged (`createEditsAndSnippetsFromEdits` resolves
  /// variables in `newNodes` before `snippet.toString()`,
  /// `snippetSession.ts:636-657`):
  ///  * [variables] entries are explicit values and win over resolvers
  ///    (`SnippetParser.parse`).
  ///  * [resolverFactory] is called once per edit with a
  ///    [SnippetVariableContext] whose [SnippetVariableContext.index] is the
  ///    edit's caller-supplied input order and whose
  ///    [SnippetVariableContext.count] is the number of edits; it builds the
  ///    per-edit composite resolver upstream uses for clipboard/selection
  ///    variables (`CURSOR_INDEX`, `CURSOR_NUMBER`, `TM_SELECTED_TEXT`,
  ///    `TM_LINE_NUMBER`, `TM_CURRENT_WORD`, …).
  ///  * [resolver] is a shared fallback resolver consulted after the
  ///    factory's resolver.
  ///  * An already resolved variable is materialized to its resolved text
  ///    before the merged template is re-parsed, matching upstream's
  ///    `preExistingVariables` guard (`snippetSession.ts:636-647`): a later
  ///    edit cannot re-resolve it, while a placeholder default backfilled into
  ///    an earlier edit is resolved with the later edit's context, like the
  ///    clones upstream walks after `parseFragment` (`:636-657`).
  ///
  /// Returns null when [edits] is empty. Throws a [StateError] when the
  /// editor's text did not end up as the snippet edits describe (for example a
  /// read-only editor or a range the command rejected).
  static SnippetSession? applyEdits(
    MonacoEditorController controller,
    List<SnippetEdit> edits, {
    bool adjustWhitespace = true,
    Map<String, String> variables = const <String, String>{},
    SnippetVariableResolver? resolver,
    SnippetVariableResolverFactory? resolverFactory,
    bool perEditLineLeadingWhitespace = true,
  }) {
    if (edits.isEmpty) return null;
    final Document document = controller.model;
    final String oldValue = controller.value;
    final String eol = document.getEOL();

    // Upstream `createEditsAndSnippetsFromEdits` sorts the edits by range
    // start but keeps their input index for the clipboard/selection variable
    // resolvers (`idx` in `indexedSnippetEdits`, `snippetSession.ts:620-624`);
    // the tie-break keeps the input order stable for equal ranges too.
    final List<({SnippetEdit edit, int order})> ordered =
        <({SnippetEdit edit, int order})>[
          for (int i = 0; i < edits.length; i++) (edit: edits[i], order: i),
        ]..sort((
          ({SnippetEdit edit, int order}) a,
          ({SnippetEdit edit, int order}) b,
        ) {
          final int byRange = Range.compareRangesUsingStarts(
            a.edit.range,
            b.edit.range,
          );
          return byRange != 0 ? byRange : a.order.compareTo(b.order);
        });

    final List<int> starts = <int>[];
    final List<int> ends = <int>[];
    for (final ({SnippetEdit edit, int order}) entry in ordered) {
      final Range range = entry.edit.range;
      starts.add(
        document.getOffsetAt(range.startLineNumber, range.startColumn),
      );
      ends.add(document.getOffsetAt(range.endLineNumber, range.endColumn));
    }

    // Per-edit template: parse the fragment and resolve its variables with
    // this edit's composite resolver (`snippetSession.ts:636-647`), adjust its
    // whitespace for the range's start line (`SnippetSession.adjustWhitespace(
    // model, range.getStartPosition(), ...)`, `snippetSession.ts:639`), then
    // serialize the adjusted tree back to snippet syntax so all fragments can
    // be parsed as one merged template below.
    // With neither a host resolver nor a factory, derive the controller's
    // editor-state built-ins once for the batch, like upstream's per-batch
    // composite (`snippetSession.ts:589-650`: one time/random resolver,
    // per-edit selection/clipboard resolvers). Explicit variables still win.
    final SnippetVariableResolverFactory? effectiveFactory =
        resolverFactory ??
        (resolver == null ? snippetVariableResolverFactory() : null);
    final List<String> templates = <String>[];
    final List<int> fragmentStopCounts = <int>[];
    for (int i = 0; i < ordered.length; i++) {
      final SnippetEdit edit = ordered[i].edit;
      final Position startPosition = document.getPositionAt(starts[i]);
      final String line = document.getLineContent(startPosition.lineNumber);
      final String lineLeadingWhitespace = getLeadingWhitespace(
        line,
        0,
        startPosition.column - 1,
      );
      final SnippetVariableContext editContext = SnippetVariableContext(
        controller: controller,
        index: ordered[i].order,
        count: ordered.length,
        template: edit.template,
        // `Selection.fromRange(range, SelectionDirection.LTR)`:
        // `snippetSession.ts:642`.
        selection: Selection(
          edit.range.startLineNumber,
          edit.range.startColumn,
          edit.range.endLineNumber,
          edit.range.endColumn,
        ),
      );
      final bool adjustIndentation = edit.keepWhitespace != null
          ? !edit.keepWhitespace!
          : adjustWhitespace;
      // Upstream adjusts the fragment's whitespace before resolving its
      // variables (`snippetSession.ts:639-647`); pass the adjustment into the
      // parse so a multiline `$SELECTION` resolver reads the adjusted
      // template indentation (`snippetVariables.ts:107-137`). The adjustment
      // also normalizes line endings when `adjustIndentation` is false, like
      // `SnippetSession.adjustWhitespace`.
      final Snippet parsed = SnippetParser.parse(
        edit.template,
        variables: variables,
        resolver: _variableResolverFor(
          resolver,
          effectiveFactory,
          editContext,
        ),
        whitespaceAdjustment: SnippetWhitespaceAdjustment(
          lineLeadingWhitespace: lineLeadingWhitespace,
          tabSize: controller.tabSize,
          insertSpaces: controller.insertSpaces,
          eol: eol,
          adjustIndentation: adjustIndentation,
        ),
      );
      // Upstream keeps the parsed markers of every fragment in one tree, so
      // all transform regexp flags survive and resolved variables are plain
      // `Text` children that are never resolved again. The port merges
      // fragments through snippet text, where upstream `toTextmateString`
      // would only write i/g and would serialize a resolved variable as
      // `${NAME:value}`; use the applyEdits serialization that preserves every
      // flag and materializes variables to their resolved text.
      templates.add(parsed.toResolvedTemplateString());
      // Used to attribute the merged snippet's tab stops back to the fragment
      // (and therefore to that insertion line's leading whitespace) below.
      fragmentStopCounts.add(parsed.tabStops.length);
    }

    // Merge the fragments in range order like
    // `createEditsAndSnippetsFromEdits`: gaps between edits become escaped
    // text in the merged template, and the fragment's insertable text is the
    // suffix the parsed prefix gained since the previous iteration (`offset`
    // in upstream). Re-parsing the running template reproduces upstream's
    // placeholder default-value backfill across fragments (e.g. `${1:x}` in
    // one edit and `$1` in another, `snippetParser.ts:676-730`).
    final StringBuffer combined = StringBuffer();
    final List<String> fragmentTexts = <String>[];
    final List<int> fragmentStarts = List<int>.filled(ordered.length, 0);
    Snippet? merged;
    int offset = 0;
    for (int i = 0; i < ordered.length; i++) {
      if (i > 0) {
        final String gap = starts[i] > ends[i - 1]
            ? oldValue.substring(ends[i - 1], starts[i])
            : '';
        combined.write(SnippetParser.escape(gap));
        offset += gap.length;
      }
      fragmentStarts[i] = offset;
      combined.write(templates[i]);
      final bool isLast = i == ordered.length - 1;
      final Snippet parsed = SnippetParser.parse(
        combined.toString(),
        insertFinalTabstop: isLast,
      );
      if (isLast) merged = parsed;
      final int fragmentStart = offset < 0
          ? 0
          : (offset > parsed.text.length ? parsed.text.length : offset);
      fragmentTexts.add(parsed.text.substring(fragmentStart));
      offset = parsed.text.length;
    }
    final Snippet snippet = merged!;

    // The new document text from the first edited range on is the fragments
    // joined by the untouched gap text: exactly the merged snippet's text.
    // (Upstream `OneSnippet.initialize(undoEdits[0].textChange)` anchors the
    // placeholder offsets at the first edit's new position, which is the old
    // start of the first sorted range.)
    final StringBuffer expected = StringBuffer();
    int cursor = 0;
    for (int i = 0; i < ordered.length; i++) {
      final int start = starts[i] < cursor ? cursor : starts[i];
      expected.write(oldValue.substring(cursor, start));
      expected.write(fragmentTexts[i]);
      cursor = ends[i] > cursor ? ends[i] : cursor;
    }
    expected.write(
      oldValue.substring(cursor < oldValue.length ? cursor : oldValue.length),
    );
    final String expectedValue = expected.toString();

    // One batch, like upstream `editor.executeEdits(editReason, edits, ...)`:
    // the public bulk-edit command applies all fragment edits as one undo step.
    final List<MonacoTextEdit> textEdits = <MonacoTextEdit>[
      for (int i = 0; i < ordered.length; i++)
        MonacoTextEdit(
          range: Range(
            document.getPositionAt(starts[i]).lineNumber,
            document.getPositionAt(starts[i]).column,
            document.getPositionAt(ends[i]).lineNumber,
            document.getPositionAt(ends[i]).column,
          ),
          newText: fragmentTexts[i],
        ),
    ];
    controller.executeCommand('editor.action.applyTextEdits', textEdits);
    if (controller.value != expectedValue) {
      throw StateError('snippet edits were not applied by the editor');
    }

    // Upstream `createEditsAndSnippetsFromSelections` returns each selection
    // insertion line's leading whitespace from `SnippetSession.adjustWhitespace`
    // and stores it on its `OneSnippet` (`snippetSession.ts:561-565,583`);
    // `OneSnippet.move` re-indents multiline transform output with it
    // (`snippetSession.ts:105-121`). An additions-based snippet suggestion
    // accept reaches this seam as one multi-edit batch of main edits plus
    // escaped `additionalTextEdits` entries (the port's stand-in for upstream's
    // `executeEdits(additionalTextEdits)` followed by
    // `snippetController.insert`, `suggestController.ts:337-377,436-451`).
    // With [perEditLineLeadingWhitespace] the batch's non-main (addition)
    // edits are treated as applied before the main snippet edits, so each main
    // fragment reads the insertion line it would have seen upstream: indentation
    // added by an addition at the line start counts, while an earlier main edit
    // on the same line does not extend a later main edit's leading whitespace.
    //
    // A single-edit batch is the direct `SnippetController2.apply(ISnippetEdit[])`
    // path (drop/paste, workspace edit); upstream `createEditsAndSnippetsFromEdits`
    // stores `''` for it (`snippetSession.ts:677-679`) and that behavior is kept
    // here. `perEditLineLeadingWhitespace: false` keeps that `''` for a
    // multi-edit batch too (the literal upstream behavior for plain multi-edit
    // callers); the default `true` is the additions-based accept extension.
    final List<String> lineLeadingWhitespaces =
        ordered.length == 1 || !perEditLineLeadingWhitespace
        ? List<String>.filled(ordered.length, '')
        : _applyEditLineLeadingWhitespaces(
            oldValue,
            starts,
            ends,
            fragmentTexts,
            fragmentStopCounts,
          );

    final int base = starts[0];
    final SnippetSession session = SnippetSession(
      controller: controller,
      snippet: snippet,
      adjustWhitespace: adjustWhitespace,
    );
    session._started = true;
    // First insertion-line leading whitespace is the session default (used by
    // occurrences without a fragment attribution); every placeholder
    // occurrence gets the leading whitespace of the edit fragment it came from
    // (empty for a single-edit batch, like upstream).
    session._snippetLineLeadingWhitespace = lineLeadingWhitespaces.first;
    final List<SnippetTabStop> allStops = snippet.tabStops;
    final List<List<SnippetTabStop>> stopsByFragment =
        List<List<SnippetTabStop>>.generate(
          ordered.length,
          (_) => <SnippetTabStop>[],
        );
    int stopTotal = 0;
    for (final int count in fragmentStopCounts) {
      stopTotal += count;
    }
    // The merged parse runs with `insertFinalTabstop` only on the last
    // fragment (`snippetSession.ts:658`), so it may append one `$0` at the end
    // of the merged text that no fragment parse produced.
    final bool appendedFinalTabstop = stopTotal + 1 == allStops.length;
    if (stopTotal == allStops.length || appendedFinalTabstop) {
      int stopCursor = 0;
      for (int i = 0; i < ordered.length; i++) {
        final int take = fragmentStopCounts[i] +
            (appendedFinalTabstop && i == ordered.length - 1 ? 1 : 0);
        stopsByFragment[i] = allStops.sublist(stopCursor, stopCursor + take);
        stopCursor += take;
      }
    } else {
      // Defensive fallback (same as `_startFromMultipleSelections`): attribute
      // each stop by the fragment text range that contains it.
      for (final SnippetTabStop stop in allStops) {
        int target = ordered.length - 1;
        for (int i = 0; i < ordered.length; i++) {
          if (stop.start <= fragmentStarts[i] + fragmentTexts[i].length) {
            target = i;
            break;
          }
        }
        stopsByFragment[target].add(stop);
      }
    }
    final Map<SnippetTabStop, String> leadingWhitespaceByStop =
        <SnippetTabStop, String>{};
    for (int i = 0; i < ordered.length; i++) {
      for (final SnippetTabStop stop in stopsByFragment[i]) {
        leadingWhitespaceByStop[stop] = lineLeadingWhitespaces[i];
      }
    }
    session._addOccurrences(
      allStops,
      base,
      leadingWhitespaceFor: (SnippetTabStop stop) =>
          leadingWhitespaceByStop[stop],
    );
    final Set<int> indices = session._groups.keys.toSet();
    session._orderedStops
      ..clear()
      ..addAll(indices.where((int index) => index > 0).toList()..sort())
      ..addAll(indices.contains(0) ? <int>[0] : const <int>[]);
    if (session._orderedStops.isEmpty) {
      // Upstream `SnippetSession.insert`: without placeholders the selections
      // go to `undoEdits.map(edit => Selection.fromPositions(
      // edit.range.getEndPosition()))`.
      final int newLength = controller.value.length;
      final List<Selection> selections = <Selection>[];
      int delta = 0;
      for (int i = 0; i < ordered.length; i++) {
        final int end = starts[i] + delta + fragmentTexts[i].length;
        selections.add(
          Selection.collapsed(document.getPositionAt(end.clamp(0, newLength))),
        );
        delta += fragmentTexts[i].length - (ends[i] - starts[i]);
      }
      controller.setSelections(selections);
      session._finished = true;
      return session;
    }
    session._contentListener = session._handleContentChanged;
    controller.model.addContentListener(session._contentListener!);
    session._active = 0;
    session._refreshStickiness();
    session._selectCurrent();
    return session;
  }

  final MonacoEditorController controller;
  Snippet snippet;

  /// `fromSource` defers variable resolution to [start] so it runs on the
  /// whitespace-adjusted template (upstream order). These hold its inputs
  /// until then.
  String? _deferredSource;
  Map<String, String>? _deferredVariables;
  SnippetVariableResolver? _deferredResolver;

  /// Optional per-selection resolver factory for a fresh insertion, mirroring
  /// the per-selection `CompositeSnippetVariableResolver` upstream
  /// `createEditsAndSnippetsFromSelections` builds for every selection
  /// (`snippetSession.ts:554-575`). [start] calls it once per selection with
  /// that selection's `SnippetVariableContext`; when absent, the deferred
  /// [resolver] is shared by every selection (or, when that is also absent,
  /// [snippetVariableResolverForContext] derives the editor-state built-ins
  /// per selection).
  SnippetVariableResolverFactory? _deferredResolverFactory;

  /// Upstream `ISnippetSessionInsertOptions.adjustWhitespace` (default true).
  final bool _adjustWhitespace;

  final Map<int, List<_SnippetOccurrence>> _groups =
      <int, List<_SnippetOccurrence>>{};
  final List<int> _orderedStops = <int>[];
  void Function(DocumentContentChangedEvent event)? _contentListener;
  String _snippetLineLeadingWhitespace = '';
  int _active = -1;
  // Upstream `OneSnippet._nestingLevel`: multiplied by 10 for every nested
  // merge so placeholders of the nested snippet sort right after the active
  // placeholder, then reset to 1 by `_renormalizePlaceholderIndices`.
  int _nestingLevel = 1;
  bool _started = false;
  bool _finished = false;
  int _selectingPlaceholderDepth = 0;

  bool get isActive => _started && !_finished;

  /// `OneSnippet.isAtFirstPlaceholder`: no group, or the first one is active.
  bool get isAtFirstPlaceholder => _active <= 0;

  /// `OneSnippet.isAtLastPlaceholder`: the final tab-stop group is active.
  bool get isAtLastPlaceholder =>
      _orderedStops.isNotEmpty && _active == _orderedStops.length - 1;

  /// `OneSnippet.hasPlaceholder` / `SnippetSession.hasPlaceholder`: whether
  /// the session has any placeholder, including the final tab stop. Before
  /// [start] this reflects the parsed snippet; once started it reflects the
  /// live tab-stop groups and is false after [finish]/[dispose].
  bool get hasPlaceholder {
    if (_started) return _orderedStops.isNotEmpty;
    return snippet.tabStops.isNotEmpty;
  }

  /// Port of upstream `SnippetSession.isSelectionWithinPlaceholders`
  /// (`snippetSession.ts:812-884`).
  ///
  /// True only when the current selections are exactly the tracked ranges of
  /// one non-final placeholder group: the number of selections equals the
  /// number of occurrences of that group and every sorted placeholder range
  /// contains the corresponding sorted selection. Final tab-stop groups are
  /// ignored (`OneSnippet.computePossibleSelections`,
  /// `snippetSession.ts:242-275`), so selecting the final tab stop is never
  /// "within placeholders" unless the caret also falls inside another
  /// placeholder's inclusive end (upstream checks `isAtLastPlaceholder`
  /// separately for that case). Upstream keeps one `OneSnippet` per insertion
  /// selection; this session models all selections as one merged snippet, so
  /// a group's ranges are its occurrences across the merged edits. Returns
  /// false before [start] and after [finish]/[dispose].
  bool isSelectionWithinPlaceholders() {
    if (!isActive || !hasPlaceholder) return false;
    final List<Selection> selections = List<Selection>.of(
      controller.selections,
    );
    if (selections.isEmpty) return false;

    // `OneSnippet.computePossibleSelections`: one entry per non-final
    // placeholder group mapping to all of its tracked ranges. The final
    // tab-stop group is skipped like upstream's `break` on a final tab stop.
    final Map<int, List<Range>> possible = <int, List<Range>>{};
    for (final MapEntry<int, List<_SnippetOccurrence>> group
        in _groups.entries) {
      if (group.key == 0 || group.value.isEmpty) continue;
      possible[group.key] = <Range>[
        for (final _SnippetOccurrence occurrence in group.value)
          _rangeOf(occurrence.range),
      ];
    }
    if (possible.isEmpty) return false;

    // Upstream first associates the first snippet with every placeholder
    // index whose left-most range contains at least one selection; a
    // selection outside the placeholders then fails the containment test
    // below.
    final List<int> candidates = <int>[];
    for (final MapEntry<int, List<Range>> entry in possible.entries) {
      final List<Range> ranges = List<Range>.of(entry.value)
        ..sort(Range.compareRangesUsingStarts);
      for (final Selection selection in selections) {
        if (ranges.first.containsOther(selection)) {
          candidates.add(entry.key);
          break;
        }
      }
    }
    if (candidates.isEmpty) return false;

    // Walk both sorted arrays and make sure the placeholder ranges contain
    // the corresponding selections (same count, same order).
    selections.sort(Range.compareRangesUsingStarts);
    for (final int index in candidates) {
      final List<Range> ranges = List<Range>.of(possible[index]!)
        ..sort(Range.compareRangesUsingStarts);
      if (ranges.length != selections.length) continue;
      bool allContained = true;
      for (int i = 0; i < ranges.length; i++) {
        if (!ranges[i].containsOther(selections[i])) {
          allContained = false;
          break;
        }
      }
      if (allContained) return true;
    }
    return false;
  }

  /// Session-derived snippet context keys of upstream
  /// `SnippetController2._updateState` (`snippetController2.ts:230-261`).
  ///
  /// A pure getter: it does not change the session and is safe before
  /// [start], after [finish] and after [dispose] (all flags false). When any
  /// cancel condition holds — the session is not active, it has no
  /// placeholder ([hasPlaceholder]), the final tab-stop group is active
  /// ([isAtLastPlaceholder]) or the selections are no longer within a
  /// placeholder group ([isSelectionWithinPlaceholders]) — all flags are
  /// false and the controller must cancel snippet mode: dispose the session,
  /// clear the context keys and let Tab fall through to indentation. Upstream
  /// `_updateState` calls `this.cancel()` in exactly those cases.
  ///
  /// Otherwise a non-final placeholder group is active and the selection is
  /// inside the placeholder groups: `inSnippetMode` is true,
  /// `hasPrevTabstop` is `!isAtFirstPlaceholder`, `hasNextTabstop` is true
  /// (`!isAtLastPlaceholder`) and `inSnippetChoice` reflects the active
  /// group's first placeholder being a choice.
  SnippetModeState get modeState {
    if (!isActive ||
        !hasPlaceholder ||
        isAtLastPlaceholder ||
        !isSelectionWithinPlaceholders()) {
      return SnippetModeState.none;
    }
    return SnippetModeState(
      inSnippetMode: true,
      hasPrevTabstop: !isAtFirstPlaceholder,
      hasNextTabstop: !isAtLastPlaceholder,
      inSnippetChoice: activeChoices.isNotEmpty,
    );
  }

  int get activeStopIndex => _active >= 0 && _active < _orderedStops.length
      ? _orderedStops[_active]
      : -1;

  /// How many placeholder occurrences the active group selects.
  int get activePlaceholderCount =>
      activeStopIndex < 0 ? 0 : (_groups[activeStopIndex]?.length ?? 0);

  /// Whether the snippet contains any choice placeholder
  /// (`OneSnippet.hasChoice`).
  bool get hasChoice =>
      snippet.tabStops.any((SnippetTabStop stop) => stop.choices.isNotEmpty);

  /// The options of the active group's first placeholder, like upstream
  /// `OneSnippet.activeChoice` (which only looks at the group's first
  /// placeholder).
  List<String> get activeChoices {
    final List<_SnippetOccurrence>? occurrences = _groups[activeStopIndex];
    if (occurrences == null || occurrences.isEmpty) return const <String>[];
    return occurrences.first.choices;
  }

  /// The range of the active group's first placeholder, if it is a choice.
  Range? get activeChoiceRange {
    final List<_SnippetOccurrence>? occurrences = _groups[activeStopIndex];
    if (occurrences == null || occurrences.isEmpty) return null;
    if (occurrences.first.choices.isEmpty) return null;
    return _rangeOf(occurrences.first.range);
  }

  /// Port of upstream `SnippetSession.adjustWhitespace(model, position,
  /// adjustIndentation, snippet)` (`snippetSession.ts:427-478`).
  ///
  /// Normalizes the multiline text of [snippet] for insertion at [position]:
  /// text after a line break is indented with the line's leading whitespace
  /// and all leading whitespace is converted per the controller's `tabSize` /
  /// `insertSpaces` (the model's `normalizeIndentation`). Returns the adjusted
  /// snippet; [snippet] itself is not changed. See [adjustSnippetWhitespace].
  static Snippet adjustWhitespace(
    MonacoEditorController controller,
    Position position,
    bool adjustIndentation,
    Snippet snippet,
  ) {
    final String line = controller.model.getLineContent(position.lineNumber);
    final String lineLeadingWhitespace =
        getLeadingWhitespace(line, 0, position.column - 1);
    return adjustSnippetWhitespace(
      snippet,
      lineLeadingWhitespace: lineLeadingWhitespace,
      tabSize: controller.tabSize,
      insertSpaces: controller.insertSpaces,
      eol: controller.model.getEOL(),
      adjustIndentation: adjustIndentation,
    );
  }

  /// Port of the multi-selection half of upstream
  /// `SnippetSession.createEditsAndSnippetsFromSelections`
  /// (`snippetSession.ts:505-583`): each selection in the editor's current
  /// cursor state gets its own parsed, whitespace-adjusted and
  /// variable-resolved fragment (`$SELECTION`/`$TM_*`/`$CURSOR_*` then vary
  /// per cursor). The fragments are applied as one edit batch and their
  /// placeholders become occurrences of this session's single placeholder
  /// model (the same merged representation [applyEdits] uses).
  ///
  /// The per-selection resolver is [fromSource]'s `resolverFactory` when one
  /// was supplied, otherwise an explicit [resolver] shared by every
  /// selection, otherwise `snippetVariableResolverForContext` derives the
  /// editor-state built-ins for each selection. A secondary selection whose
  /// line's first non-whitespace column differs from the primary's is
  /// indentation-adjusted even when `adjustWhitespace` is false
  /// (`snippetSession.ts:516-518,561-563`). Each selection's insertion-line
  /// leading whitespace is stored on the placeholder occurrences its fragment
  /// produced (`snippetSession.ts:561-565,583`), so `OneSnippet.move`
  /// re-indents that fragment's multiline transform output with its own line.
  bool _startFromMultipleSelections(List<Selection> inputSelections) {
    final Document document = controller.model;
    final String oldValue = controller.value;
    final String? deferredSource = _deferredSource;
    final String source = deferredSource ?? snippet.toResolvedTemplateString();
    final bool sourceDeferred = deferredSource != null;
    final Map<String, String> variables = sourceDeferred
        ? (_deferredVariables ?? const <String, String>{})
        : const <String, String>{};
    final SnippetVariableResolver? sharedResolver = _deferredResolver;
    final SnippetVariableResolverFactory? resolverFactory =
        _deferredResolverFactory;

    final Selection primary = controller.primarySelection;
    final int primaryStartOffset = document.getOffsetAt(
      primary.startLineNumber,
      primary.startColumn,
    );
    final Position primaryStartPosition = document.getPositionAt(
      primaryStartOffset,
    );
    final String primaryLeadingWhitespace = getLeadingWhitespace(
      document.getLineContent(primaryStartPosition.lineNumber),
      0,
      primaryStartPosition.column - 1,
    );
    // Upstream remembers the primary selection's first non-whitespace column
    // to decide whether `adjustWhitespace: false` is overruled for a
    // secondary selection (`snippetSession.ts:516-518`).
    final int firstLineFirstNonWhitespace = document
        .getLineFirstNonWhitespaceColumn(primary.positionLineNumber);

    // Sort selections by start position but keep their caller index: it is
    // upstream `indexedSelections`' `idx`, used for `$CURSOR_INDEX`/the
    // variable context and for the resulting selection order.
    final List<({Selection selection, int start, int end, int order})> ordered =
        <({Selection selection, int start, int end, int order})>[
          for (int i = 0; i < inputSelections.length; i++)
            (
              selection: inputSelections[i],
              start: document.getOffsetAt(
                inputSelections[i].startLineNumber,
                inputSelections[i].startColumn,
              ),
              end: document.getOffsetAt(
                inputSelections[i].endLineNumber,
                inputSelections[i].endColumn,
              ),
              order: i,
            ),
        ]..sort((
          ({Selection selection, int start, int end, int order}) a,
          ({Selection selection, int start, int end, int order}) b,
        ) {
          final int byStart = a.start.compareTo(b.start);
          if (byStart != 0) return byStart;
          final int byEnd = a.end.compareTo(b.end);
          return byEnd != 0 ? byEnd : a.order.compareTo(b.order);
        });

    // Parse, adjust and resolve each selection's fragment. The adjustment
    // runs before variable resolution (`snippetSession.ts:561-575`), so a
    // multiline `$SELECTION` occurrence sees its own template indentation.
    // Each fragment also keeps its selection's insertion-line leading
    // whitespace (upstream `snippetLineLeadingWhitespace` from
    // `SnippetSession.adjustWhitespace`, `snippetSession.ts:561-565,583`), which
    // is assigned to the placeholder occurrences the fragment produces.
    final List<
      ({
        String template,
        int stopCount,
        int order,
        int start,
        int end,
        String lineLeadingWhitespace,
      })
    >
    fragments =
        <
          ({
            String template,
            int stopCount,
            int order,
            int start,
            int end,
            String lineLeadingWhitespace,
          })
        >[];
    // With neither a host resolver nor a factory, derive the controller's
    // editor-state built-ins through one batch factory: upstream builds one
    // `TimeBasedVariableResolver` / `RandomBasedVariableResolver` for the
    // whole insertion and a selection/clipboard resolver per selection
    // (`snippetSession.ts:554-575`).
    final SnippetVariableResolverFactory? derivedFactory =
        sourceDeferred && resolverFactory == null && sharedResolver == null
        ? snippetVariableResolverFactory()
        : null;
    for (int i = 0; i < ordered.length; i++) {
      final ({Selection selection, int start, int end, int order}) entry =
          ordered[i];
      final Position startPosition = document.getPositionAt(entry.start);
      final String lineLeadingWhitespace = getLeadingWhitespace(
        document.getLineContent(startPosition.lineNumber),
        0,
        startPosition.column - 1,
      );
      final bool adjustIndentation =
          _adjustWhitespace ||
          (entry.order > 0 &&
              firstLineFirstNonWhitespace !=
                  document.getLineFirstNonWhitespaceColumn(
                    entry.selection.positionLineNumber,
                  ));
      final SnippetVariableContext context = SnippetVariableContext(
        controller: controller,
        index: entry.order,
        count: ordered.length,
        template: source,
        selection: entry.selection,
      );
      final SnippetVariableResolver? resolver;
      if (!sourceDeferred) {
        // The pre-resolved [snippet] is serialized with every variable
        // materialized to text; there is nothing left to resolve.
        resolver = null;
      } else if (resolverFactory != null) {
        resolver = _variableResolverFor(
          sharedResolver,
          resolverFactory,
          context,
        );
      } else if (sharedResolver != null) {
        resolver = sharedResolver;
      } else {
        resolver = derivedFactory!(context);
      }
      final Snippet parsed = SnippetParser.parse(
        source,
        variables: variables,
        resolver: resolver,
        insertFinalTabstop: true,
        whitespaceAdjustment: SnippetWhitespaceAdjustment(
          lineLeadingWhitespace: lineLeadingWhitespace,
          tabSize: controller.tabSize,
          insertSpaces: controller.insertSpaces,
          eol: document.getEOL(),
          adjustIndentation: adjustIndentation,
        ),
      );
      fragments.add((
        template: parsed.toResolvedTemplateString(),
        stopCount: parsed.tabStops.length,
        order: entry.order,
        start: entry.start,
        end: entry.end,
        lineLeadingWhitespace: lineLeadingWhitespace,
      ));
    }

    // Merge the fragments in range order with the untouched gaps between
    // them, like `createEditsAndSnippetsFromEdits` (and this file's
    // [applyEdits]); a reparse of the running template keeps all placeholder
    // indices and transforms in one marker tree.
    final StringBuffer combined = StringBuffer();
    final List<String> fragmentTexts = List<String>.filled(ordered.length, '');
    final List<int> mergedStarts = List<int>.filled(ordered.length, 0);
    final List<int> newStarts = List<int>.filled(ordered.length, 0);
    int offset = 0;
    int delta = 0;
    Snippet? mergedSnippet;
    for (int i = 0; i < ordered.length; i++) {
      if (i > 0) {
        final String gap = ordered[i].start > ordered[i - 1].end
            ? oldValue.substring(ordered[i - 1].end, ordered[i].start)
            : '';
        combined.write(SnippetParser.escape(gap));
        offset += gap.length;
      }
      mergedStarts[i] = offset;
      newStarts[i] = ordered[i].start + delta;
      combined.write(fragments[i].template);
      final bool isLast = i == ordered.length - 1;
      final Snippet parsed = SnippetParser.parse(
        combined.toString(),
        insertFinalTabstop: isLast,
      );
      if (isLast) mergedSnippet = parsed;
      final int fragmentStart = offset < 0
          ? 0
          : (offset > parsed.text.length ? parsed.text.length : offset);
      fragmentTexts[i] = parsed.text.substring(fragmentStart);
      offset = parsed.text.length;
      delta += fragmentTexts[i].length - (ordered[i].end - ordered[i].start);
    }
    snippet = mergedSnippet!;
    _deferredSource = null;
    _deferredVariables = null;
    _deferredResolver = null;
    _deferredResolverFactory = null;

    final List<MonacoTextEdit> textEdits = <MonacoTextEdit>[
      for (int i = 0; i < ordered.length; i++)
        MonacoTextEdit(
          range: Range(
            document.getPositionAt(ordered[i].start).lineNumber,
            document.getPositionAt(ordered[i].start).column,
            document.getPositionAt(ordered[i].end).lineNumber,
            document.getPositionAt(ordered[i].end).column,
          ),
          newText: fragmentTexts[i],
        ),
    ];
    // One edit batch, like upstream `editor.executeEdits(...)` in
    // `SnippetSession.insert` (`snippetSession.ts:700-720`). The captures are
    // disabled because this is a snippet insertion, not keyboard `_type`.
    final bool applied = controller.applyInlineCompletionEdits(textEdits);
    _snippetLineLeadingWhitespace = primaryLeadingWhitespace;
    if (!applied) {
      _finished = true;
      return true;
    }

    // Assign the merged snippet's tab stops back to their originating
    // fragments; occurrences are appended in caller-selection order so
    // [snippetSession] selections keep the primary cursor first, like
    // upstream `OneSnippet` array order.
    final List<SnippetTabStop> allStops = snippet.tabStops;
    final List<List<SnippetTabStop>> stopsByFragment =
        List<List<SnippetTabStop>>.generate(
          ordered.length,
          (_) => <SnippetTabStop>[],
        );
    int stopTotal = 0;
    for (final fragment in fragments) {
      stopTotal += fragment.stopCount;
    }
    if (stopTotal == allStops.length) {
      int cursor = 0;
      for (int i = 0; i < fragments.length; i++) {
        stopsByFragment[i] = allStops.sublist(
          cursor,
          cursor + fragments[i].stopCount,
        );
        cursor += fragments[i].stopCount;
      }
    } else {
      // Defensive fallback: attribute each stop by its offset inside the
      // merged text's fragment ranges.
      for (final SnippetTabStop stop in allStops) {
        int target = fragments.length - 1;
        for (int i = 0; i < fragments.length; i++) {
          if (stop.start <= mergedStarts[i] + fragmentTexts[i].length) {
            target = i;
            break;
          }
        }
        stopsByFragment[target].add(stop);
      }
    }
    final List<int> callerOrder = List<int>.generate(
      ordered.length,
      (int i) => i,
    )..sort((int a, int b) => fragments[a].order.compareTo(fragments[b].order));
    final int base = ordered.first.start;
    for (final int i in callerOrder) {
      for (final _SnippetOccurrence occurrence in _makeOccurrences(
        stopsByFragment[i],
        base,
        // Each selection's `OneSnippet` has its own insertion-line leading
        // whitespace (`snippetSession.ts:561-565,583`); in the merged session
        // the occurrences that fragment produced carry that value so
        // `OneSnippet.move` re-indents its multiline transform output with
        // this selection's line, not the primary's.
        leadingWhitespaceFor: (_) => fragments[i].lineLeadingWhitespace,
      )) {
        _groups
            .putIfAbsent(occurrence.index, () => <_SnippetOccurrence>[])
            .add(occurrence);
      }
    }
    final Set<int> indices = _groups.keys.toSet();
    _orderedStops
      ..clear()
      ..addAll(indices.where((int index) => index > 0).toList()..sort())
      ..addAll(indices.contains(0) ? <int>[0] : const <int>[]);
    _nestingLevel = 1;

    if (_orderedStops.isEmpty) {
      // Upstream `SnippetSession.insert`: without placeholders the resulting
      // selections are the ends of every inserted edit, in caller order.
      final List<Selection> resulting = <Selection>[
        for (final int i in callerOrder)
          _selectionFromOffsets(
            controller,
            newStarts[i] + fragmentTexts[i].length,
            newStarts[i] + fragmentTexts[i].length,
          ),
      ];
      controller.setSelections(resulting);
      _finished = true;
      return true;
    }
    _contentListener = _handleContentChanged;
    controller.model.addContentListener(_contentListener!);
    _active = 0;
    _refreshStickiness();
    _selectCurrent();
    return true;
  }

  /// Inserts the snippet at the current selection(s) and starts the session.
  bool start() {
    if (_started) return true;
    _started = true;

    // Upstream `createEditsAndSnippetsFromSelections` inserts the template at
    // every editor selection (with one `OneSnippet` per selection); a
    // secondary selection whose line leading whitespace differs from the
    // primary's is indentation-adjusted even when `adjustWhitespace` is false
    // (`snippetSession.ts:510-575`). This session models all selections as
    // one merged snippet (like [applyEdits]) when there is more than one.
    final List<Selection> inputSelections = controller.selections;
    if (inputSelections.length > 1 &&
        (_deferredSource != null || snippet.textmateString != null)) {
      return _startFromMultipleSelections(inputSelections);
    }

    final Selection primary = controller.primarySelection;
    final int anchor = controller.model.getOffsetAt(
      primary.startLineNumber,
      primary.startColumn,
    );
    final int extent = controller.model.getOffsetAt(
      primary.endLineNumber,
      primary.endColumn,
    );
    final int selectionStart = anchor <= extent ? anchor : extent;
    final int selectionEnd = anchor <= extent ? extent : anchor;
    final Position insertionPosition = controller.model.getPositionAt(
      selectionStart,
    );

    // Upstream `SnippetSession.adjustWhitespace` returns the insertion line's
    // leading whitespace and `OneSnippet` stores it as
    // `_snippetLineLeadingWhitespace` (`snippetSession.ts:427-478, 46, 583`).
    // It is derived from the line content no matter whether the snippet's own
    // text is adjusted; `OneSnippet.move` later uses it to re-indent multiline
    // transform output (`snippetSession.ts:105-118`).
    final String insertionLine = controller.model.getLineContent(
      insertionPosition.lineNumber,
    );
    _snippetLineLeadingWhitespace = getLeadingWhitespace(
      insertionLine,
      0,
      insertionPosition.column - 1,
    );

    // Upstream parses, then calls `adjustWhitespace` before resolving
    // variables and before the insertion edit
    // (`snippetSession.ts:554-575,700-748`). `fromSource` defers variable
    // resolution to here so the resolver sees the whitespace-adjusted
    // template: pass the adjustment into `SnippetParser.parse`, which applies
    // it before `resolveVariables`. A `SnippetSession` built directly with an
    // already-resolved [Snippet] keeps the old replay from the retained marker
    // tree. `adjustWhitespace` false still calls upstream `adjustWhitespace`
    // with `adjustIndentation: false`: only the indentation rules are
    // skipped, line endings are still normalized to the model EOL
    // (`snippetSession.ts:427-478,700-705`).
    final String? deferredSource = _deferredSource;
    if (deferredSource != null) {
      final SnippetVariableContext startContext = SnippetVariableContext(
        controller: controller,
        index: 0,
        count: 1,
        template: deferredSource,
        selection: primary,
      );
      final SnippetVariableResolver? resolverForStart =
          _deferredResolverFactory != null
          ? _variableResolverFor(
              _deferredResolver,
              _deferredResolverFactory,
              startContext,
            )
          : (_deferredResolver ??
                snippetVariableResolverForContext(startContext));
      snippet = SnippetParser.parse(
        deferredSource,
        variables: _deferredVariables ?? const <String, String>{},
        resolver: resolverForStart,
        whitespaceAdjustment: SnippetWhitespaceAdjustment(
          lineLeadingWhitespace: _snippetLineLeadingWhitespace,
          tabSize: controller.tabSize,
          insertSpaces: controller.insertSpaces,
          eol: controller.model.getEOL(),
          adjustIndentation: _adjustWhitespace,
        ),
      );
      _deferredSource = null;
      _deferredVariables = null;
      _deferredResolver = null;
      _deferredResolverFactory = null;
    } else {
      snippet = SnippetSession.adjustWhitespace(
        controller,
        insertionPosition,
        _adjustWhitespace,
        snippet,
      );
    }

    // Upstream insertion parses the template with `insertFinalTabstop: true`,
    // so a snippet that uses placeholders always ends in a final tab stop.
    final List<SnippetTabStop> stops = snippet.tabStops.toList();
    if (stops.isNotEmpty &&
        !stops.any((SnippetTabStop stop) => stop.index == 0)) {
      stops.add(
        SnippetTabStop(
          index: 0,
          start: snippet.text.length,
          end: snippet.text.length,
        ),
      );
    }

    final String value = controller.value;
    final String next =
        value.substring(0, selectionStart) +
        snippet.text +
        value.substring(selectionEnd);
    final int caretAfter = selectionStart + snippet.text.length;
    controller.applyTextInput(
      next,
      selectionAnchorOffset: caretAfter,
      selectionExtentOffset: caretAfter,
      closeUndoGroup: true,
      // The snippet edit is programmatic, not a keyboard `_type`: upstream
      // `snippetController.insert` never fires `onWillType`, so it must not
      // snapshot or clear the overtyping capturer.
      captureOvertyping: false,
    );

    final Set<int> indices = <int>{};
    for (final SnippetTabStop stop in stops) {
      indices.add(stop.index);
    }
    _addOccurrences(stops, selectionStart);

    _orderedStops
      ..clear()
      ..addAll(indices.where((int index) => index > 0).toList()..sort())
      ..addAll(indices.contains(0) ? <int>[0] : const <int>[]);

    if (_orderedStops.isEmpty) {
      _finished = true;
      return true;
    }
    // Placeholder tracking starts after the insertion edit.
    _contentListener = _handleContentChanged;
    controller.model.addContentListener(_contentListener!);
    _active = 0;
    _refreshStickiness();
    _selectCurrent();
    return true;
  }

  /// Moves to the next tab-stop group. Returns false when the last group was
  /// already active; the session is finished in that case. Upstream
  /// `OneSnippet.move(true)` leaves the selection on the last group instead
  /// (`snippetSession.ts:124-140`), and `SnippetController2` cancels snippet
  /// mode as soon as it arrives there (`snippetController2.ts:248-251`).
  bool next() {
    if (!isActive) return false;
    _selectingPlaceholderDepth++;
    try {
      _applyTransforms();
      if (_active + 1 >= _orderedStops.length) {
        finish();
        return false;
      }
      _active++;
      _refreshStickiness();
      _selectCurrent();
      return true;
    } finally {
      _selectingPlaceholderDepth--;
    }
  }

  /// Moves back to the previous tab-stop group.
  bool previous() {
    if (!isActive || _active <= 0) return false;
    _selectingPlaceholderDepth++;
    try {
      _applyTransforms();
      _active--;
      _refreshStickiness();
      _selectCurrent();
      return true;
    } finally {
      _selectingPlaceholderDepth--;
    }
  }

  /// Port of upstream `SnippetSession.merge` (`snippetSession.ts:728-765`) and
  /// `OneSnippet.merge` (`snippetSession.ts:306-386`) for a string template:
  /// inserts a nested snippet while the session is active and, unless the
  /// nested snippet is trivial, merges its placeholders into the active
  /// placeholder occurrence(s).
  ///
  /// [template] is parsed with `insertFinalTabstop: true` and
  /// `enforceFinalTabstop: true` and adjusted with [adjustWhitespace] at each
  /// selection start and resolved against [variables], the optional host
  /// [resolver] and the optional [resolverFactory], like upstream
  /// `createEditsAndSnippetsFromSelections` called by `merge`. The factory is
  /// called once per selection with a [SnippetVariableContext] whose
  /// [SnippetVariableContext.index] is the selection's caller-supplied input
  /// order and whose [SnippetVariableContext.count] is the number of
  /// selections, so `CURSOR_INDEX`/`CURSOR_NUMBER` and
  /// `TM_SELECTED_TEXT`/`TM_LINE_NUMBER`/clipboard-spread values vary per
  /// selection like upstream's per-selection composite resolver
  /// (`snippetSession.ts:554-575,728-765`). The text is
  /// replaced at the current selections (which normally are the active
  /// placeholder's occurrences; typing inside a placeholder leaves a collapsed
  /// caret there, exactly like upstream, so the nested snippet is inserted at
  /// that caret).
  ///
  /// When merged, every nested placeholder index becomes
  /// `activeIndex + nestedIndex / nestingLevel` (the nested final tab stop
  /// `activeIndex + (lastNestedIndex + 1) / nestingLevel`), the active
  /// placeholder is replaced by the nested content, all non-final indices are
  /// renormalized to `1..n` in sorted order (`_renormalizePlaceholderIndices`,
  /// #279349), and the active group ordinal is kept like upstream's
  /// `_placeholderGroupsIdx` followed by `_move(undefined)`. The new active
  /// group's transforms are applied and its occurrences selected.
  ///
  /// A trivial nested snippet (no placeholder, or only a right-most final tab
  /// stop) or a mismatch between the number of selections and active
  /// placeholder occurrences (for example duplicate cursors collapsed by the
  /// editor) inserts the text without merging and puts the selections at the
  /// ends of the inserted texts, matching upstream `snippetSession.ts:744-763`.
  ///
  /// Returns false when the session is not active or the editor is read-only;
  /// otherwise true.
  bool merge(
    String template, {
    Map<String, String> variables = const <String, String>{},
    SnippetVariableResolver? resolver,
    SnippetVariableResolverFactory? resolverFactory,
    bool adjustWhitespace = true,
  }) {
    if (!isActive || controller.readOnly) return false;
    _selectingPlaceholderDepth++;
    try {
      return _mergeBody(
        template,
        variables: variables,
        resolver: resolver,
        resolverFactory: resolverFactory,
        adjustWhitespace: adjustWhitespace,
      );
    } finally {
      _selectingPlaceholderDepth--;
    }
  }

  bool _mergeBody(
    String template, {
    required Map<String, String> variables,
    SnippetVariableResolver? resolver,
    SnippetVariableResolverFactory? resolverFactory,
    required bool adjustWhitespace,
  }) {
    final int activeIndex = activeStopIndex;
    final List<_SnippetOccurrence> activeOccurrences =
        _groups[activeIndex] ?? const <_SnippetOccurrence>[];
    if (activeIndex < 0 || activeOccurrences.isEmpty) return false;

    // Current selections sorted by start position, keeping the input order for
    // the resulting selection order (upstream `indexedSelections`).
    final List<({Selection selection, int start, int end, int order})>
        selections =
        <({Selection selection, int start, int end, int order})>[
          for (int i = 0; i < controller.selections.length; i++)
            (
              selection: controller.selections[i],
              start: controller.model.getOffsetAt(
                controller.selections[i].startLineNumber,
                controller.selections[i].startColumn,
              ),
              end: controller.model.getOffsetAt(
                controller.selections[i].endLineNumber,
                controller.selections[i].endColumn,
              ),
              order: i,
            ),
        ]..sort((
          ({Selection selection, int start, int end, int order}) a,
          ({Selection selection, int start, int end, int order}) b,
        ) {
          final int byStart = a.start.compareTo(b.start);
          if (byStart != 0) return byStart;
          final int byEnd = a.end.compareTo(b.end);
          return byEnd != 0 ? byEnd : a.order.compareTo(b.order);
        });
    if (selections.isEmpty) return false;

    // With neither a host resolver nor a factory, derive the controller's
    // editor-state built-ins through one batch factory (upstream composes the
    // same built-ins for every `merge` selection, `snippetSession.ts:735-741`
    // -> `:554-575`). Explicit variables still win over every resolver.
    final SnippetVariableResolverFactory? effectiveFactory =
        resolverFactory ??
        (resolver == null ? snippetVariableResolverFactory() : null);

    // Upstream parses each selection's fragment with `insertFinalTabstop` and
    // `enforceFinalTabstop` true, adjusts whitespace at the selection start and
    // resolves variables before the edits are executed.
    // `createEditsAndSnippetsFromSelections` also applies its secondary-cursor
    // indentation rule here: `adjustWhitespace` false still adjusts a
    // non-primary selection whose line's first non-whitespace column differs
    // from the primary's (`snippetSession.ts:516-518,561-563`, called from
    // `merge` at `:735-741`).
    final int firstLineFirstNonWhitespace = controller.model
        .getLineFirstNonWhitespaceColumn(
          controller.primarySelection.positionLineNumber,
        );
    final List<
      ({int start, int end, int order, int base, Snippet snippet})
    > nested =
        <({int start, int end, int order, int base, Snippet snippet})>[];
    // The position an edit's inserted text starts at in the resulting document
    // (upstream `textChange.newPosition`): earlier edits in the batch shift it.
    int cumulativeDelta = 0;
    for (final ({Selection selection, int start, int end, int order}) entry
        in selections) {
      final Position startPosition = controller.model.getPositionAt(
        entry.start,
      );
      final String line = controller.model.getLineContent(
        startPosition.lineNumber,
      );
      final String lineLeadingWhitespace = getLeadingWhitespace(
        line,
        0,
        startPosition.column - 1,
      );
      final SnippetVariableContext selectionContext = SnippetVariableContext(
        controller: controller,
        index: entry.order,
        count: selections.length,
        template: template,
        selection: entry.selection,
      );
      // As in `applyEdits`, the whitespace adjustment runs before variable
      // resolution (`snippetSession.ts:554-575`) so a multiline `$SELECTION`
      // reads the adjusted template indentation.
      final Snippet parsed = SnippetParser.parse(
        template,
        variables: variables,
        resolver: _variableResolverFor(
          resolver,
          effectiveFactory,
          selectionContext,
        ),
        insertFinalTabstop: true,
        enforceFinalTabstop: true,
        whitespaceAdjustment: SnippetWhitespaceAdjustment(
          lineLeadingWhitespace: lineLeadingWhitespace,
          tabSize: controller.tabSize,
          insertSpaces: controller.insertSpaces,
          eol: controller.model.getEOL(),
          // `adjustWhitespace: false` still normalizes line endings; upstream
          // calls `SnippetSession.adjustWhitespace` with
          // `adjustIndentation: false` (`snippetSession.ts:427-478,561-565`).
          adjustIndentation:
              adjustWhitespace ||
              (entry.order > 0 &&
                  firstLineFirstNonWhitespace !=
                      controller.model.getLineFirstNonWhitespaceColumn(
                        entry.selection.positionLineNumber,
                      )),
        ),
      );
      final int base = entry.start + cumulativeDelta;
      cumulativeDelta += parsed.text.length - (entry.end - entry.start);
      nested.add((
        start: entry.start,
        end: entry.end,
        order: entry.order,
        base: base,
        snippet: parsed,
      ));
    }

    // Upstream executes the nested insertion as one edit batch and initializes
    // every nested `OneSnippet` with the new position of its edit.
    final List<MonacoTextEdit> edits = <MonacoTextEdit>[
      for (final ({
        int start,
        int end,
        int order,
        int base,
        Snippet snippet,
      }) entry
          in nested)
        MonacoTextEdit(
          range: Range(
            controller.model.getPositionAt(entry.start).lineNumber,
            controller.model.getPositionAt(entry.start).column,
            controller.model.getPositionAt(entry.end).lineNumber,
            controller.model.getPositionAt(entry.end).column,
          ),
          newText: entry.snippet.text,
        ),
    ];
    controller.executeCommand('editor.action.applyTextEdits', edits);

    // `isTrivialSnippet` is taken from the first nested snippet (upstream
    // `snippets[0]`); `canMergeSnippets` compares the number of selection
    // snippets with the number of active placeholder occurrences.
    final bool isTrivialSnippet = nested.first.snippet.isTrivialSnippet;
    final bool canMerge = nested.length == activeOccurrences.length;
    if (isTrivialSnippet || !canMerge) {
      // Upstream returns the ends of the undo edits. Tracked placeholder ranges
      // were already mapped through the insertion by the content listener.
      final int newLength = controller.value.length;
      final List<Selection> selectionsAtEnds = <Selection>[
        for (int i = 0; i < selections.length; i++)
          () {
            final ({
              int start,
              int end,
              int order,
              int base,
              Snippet snippet,
            }) entry =
                nested.firstWhere(
              (
                ({
                  int start,
                  int end,
                  int order,
                  int base,
                  Snippet snippet,
                }) candidate,
              ) =>
                  candidate.order == i,
              orElse: () => nested.first,
            );
            return Selection.collapsed(
              controller.model.getPositionAt(
                (entry.base + entry.snippet.text.length).clamp(0, newLength),
              ),
            );
          }(),
      ];
      controller.setSelections(selectionsAtEnds);
      return true;
    }

    // --- `OneSnippet.merge` ------------------------------------------------
    _nestingLevel *= 10;
    // Upstream replaces the active placeholder node in the marker tree, so any
    // placeholders nested inside it disappear together with it. Those are the
    // occurrences enclosed by an active occurrence (and their own descendants,
    // which list the same ancestors).
    final Set<_SnippetOccurrence> removed = activeOccurrences.toSet();
    bool isInsideRemoved(_SnippetOccurrence occurrence) {
      if (removed.contains(occurrence)) return true;
      for (final _SnippetOccurrence ancestor in occurrence.enclosing) {
        if (removed.contains(ancestor)) return true;
      }
      return false;
    }

    final List<({double index, _SnippetOccurrence occurrence})> records =
        <({double index, _SnippetOccurrence occurrence})>[];
    for (final MapEntry<int, List<_SnippetOccurrence>> group
        in _groups.entries) {
      if (group.key == activeIndex) continue;
      for (final _SnippetOccurrence occurrence in group.value) {
        if (isInsideRemoved(occurrence)) continue;
        records.add((index: group.key.toDouble(), occurrence: occurrence));
      }
    }
    final List<_SnippetOccurrence> activeByStart =
        List<_SnippetOccurrence>.of(activeOccurrences)
          ..sort((_SnippetOccurrence a, _SnippetOccurrence b) {
            final int byStart = a.range.start.compareTo(b.range.start);
            return byStart != 0
                ? byStart
                : a.range.end.compareTo(b.range.end);
          });
    for (int i = 0; i < nested.length; i++) {
      final ({
        int start,
        int end,
        int order,
        int base,
        Snippet snippet,
      }) entry =
          nested[i];
      final _SnippetOccurrence replaced = activeByStart[i];
      final int lastIndex = _lastPlaceholderIndex(entry.snippet.tabStops);
      final List<_SnippetOccurrence> local = _makeOccurrences(
        entry.snippet.tabStops,
        entry.base,
        enclosing: replaced.enclosing,
        // Upstream `OneSnippet.merge` inserts into the outer `OneSnippet`
        // (`snippetSession.ts:306-386`), whose `_snippetLineLeadingWhitespace`
        // we track on the replaced occurrence, so nested placeholders re-indent
        // transform output with the enclosing insertion line.
        leadingWhitespaceFor: (_) => replaced.lineLeadingWhitespace,
      );
      for (final _SnippetOccurrence occurrence in local) {
        final double nestedIndex = occurrence.index == 0
            ? activeIndex + (lastIndex + 1) / _nestingLevel
            : activeIndex + occurrence.index / _nestingLevel;
        records.add((index: nestedIndex, occurrence: occurrence));
      }
    }

    // `_renormalizePlaceholderIndices`: map every distinct non-final index to a
    // small integer in sorted order; final tab stops (index 0) stay 0.
    final Set<double> uniqueIndices = <double>{
      for (final ({double index, _SnippetOccurrence occurrence}) record
          in records)
        if (record.index != 0) record.index,
    };
    final List<double> sortedIndices = uniqueIndices.toList()..sort();
    final Map<double, int> remap = <double, int>{
      for (int i = 0; i < sortedIndices.length; i++) sortedIndices[i]: i + 1,
    };
    final Map<int, List<_SnippetOccurrence>> groups =
        <int, List<_SnippetOccurrence>>{};
    for (final ({double index, _SnippetOccurrence occurrence}) record
        in records) {
      final int newIndex = record.index == 0 ? 0 : remap[record.index]!;
      groups
          .putIfAbsent(newIndex, () => <_SnippetOccurrence>[])
          .add(record.occurrence);
    }
    _groups
      ..clear()
      ..addAll(groups);
    final List<int> ordered = groups.keys
        .where((int index) => index != 0)
        .toList()
      ..sort();
    if (groups.containsKey(0)) ordered.add(0);
    _orderedStops
      ..clear()
      ..addAll(ordered);
    if (_active >= _orderedStops.length) {
      _active = _orderedStops.length - 1;
    }
    _nestingLevel = 1;

    // Upstream `_move(undefined)`: apply the (new) active group's transforms,
    // update decoration stickiness and select the active group.
    _refreshStickiness();
    _applyTransforms();
    _selectCurrent();
    return true;
  }

  /// Applies [value] to the active choice placeholder, like accepting the
  /// matching choice completion item upstream (replace the range with the
  /// option text). Returns false when the value is not one of the options.
  bool chooseOption(String value) {
    if (!isActive) return false;
    _selectingPlaceholderDepth++;
    try {
      return _chooseOptionBody(value);
    } finally {
      _selectingPlaceholderDepth--;
    }
  }

  bool _chooseOptionBody(String value) {
    final List<_SnippetOccurrence>? occurrences = _groups[activeStopIndex];
    if (occurrences == null || occurrences.isEmpty) return false;
    final _SnippetOccurrence occurrence = occurrences.first;
    if (!occurrence.choices.contains(value)) return false;
    final _SnippetRange range = occurrence.range;
    if (range.start < 0 ||
        range.end > controller.value.length ||
        range.start > range.end) {
      return false;
    }
    final int start = range.start;
    final int end = range.end;
    // Collapse the selection onto the placeholder first: the controller mirrors
    // platform edits to every cursor, and this is a session edit, not typing.
    controller.setSelections(<Selection>[
      _selectionFromOffsets(controller, start, start),
    ]);
    final String next = controller.value.replaceRange(start, end, value);
    controller.applyTextInput(
      next,
      selectionAnchorOffset: start + value.length,
      selectionExtentOffset: start + value.length,
      closeUndoGroup: true,
      // A choice pick is a session edit, not keyboard typing.
      captureOvertyping: false,
    );
    _selectCurrent();
    return true;
  }

  /// Applies the transforms of the active placeholder group to the current
  /// placeholder text (upstream `OneSnippet.move`).
  void _applyTransforms() {
    final List<_SnippetOccurrence>? occurrences = _groups[activeStopIndex];
    if (occurrences == null) return;
    final String value = controller.value;
    final List<_SnippetEdit> edits = <_SnippetEdit>[];
    for (final _SnippetOccurrence occurrence in occurrences) {
      final SnippetTransform? transform = occurrence.transform;
      if (transform == null) continue;
      final _SnippetRange range = occurrence.range;
      if (range.start < 0 ||
          range.end > value.length ||
          range.start > range.end) {
        continue;
      }
      final String current = value.substring(range.start, range.end);
      final String resolved = transform.resolve(current);
      final List<String> lines = resolved.split(_lineBreakRegExp);
      // Upstream `OneSnippet.move` fixes the indentation of every line after
      // the first: `model.normalizeIndentation(this._snippetLineLeadingWhitespace
      // + transformedValueLines[i])`, then joins with `model.getEOL()`
      // (`snippetSession.ts:113-118`). It does not run `adjustWhitespace` again.
      // In a multi-insertion session the port keeps one leading whitespace per
      // placeholder occurrence (the fragment that inserted it), so a cursor on
      // a differently indented line re-indents its own transform output.
      final String lineLeadingWhitespace =
          occurrence.lineLeadingWhitespace ?? _snippetLineLeadingWhitespace;
      for (int i = 1; i < lines.length; i++) {
        lines[i] = normalizeIndentation(
          lineLeadingWhitespace + lines[i],
          controller.tabSize,
          controller.insertSpaces,
        );
      }
      final String text = lines.join(controller.model.getEOL());
      if (text == current) continue;
      edits.add(_SnippetEdit(start: range.start, end: range.end, text: text));
    }
    // Apply right-to-left so the offsets of earlier edits stay valid.
    edits.sort(
      (_SnippetEdit a, _SnippetEdit b) => b.start.compareTo(a.start),
    );
    for (int i = 0; i < edits.length; i++) {
      final _SnippetEdit edit = edits[i];
      final String value = controller.value;
      final int start = edit.start.clamp(0, value.length);
      final int end = edit.end.clamp(start, value.length);
      // Collapse the selection so this edit is not mirrored to other cursors.
      controller.setSelections(<Selection>[
        _selectionFromOffsets(controller, start, start),
      ]);
      final String next = value.replaceRange(start, end, edit.text);
      final int caret = start + edit.text.length;
      controller.applyTextInput(
        next,
        selectionAnchorOffset: caret,
        selectionExtentOffset: caret,
        closeUndoGroup: i == edits.length - 1,
        // Transform re-indentation is a session edit, not keyboard typing.
        captureOvertyping: false,
      );
    }
  }

  /// Upstream decoration stickiness: all occurrences of the active group grow
  /// when typing at their edges, except the final tab stop; everything else
  /// never grows (`OneSnippet._decor.active` / `.activeFinal` / `.inactive*`).
  /// Like upstream `OneSnippet.move`, placeholders enclosing an active
  /// placeholder are also switched to the active (growing) decoration
  /// (`snippetSession.ts:169-175`), so typing at the edge of such an enclosing
  /// placeholder grows its range too.
  void _refreshStickiness() {
    final int index = activeStopIndex;
    final Set<_SnippetOccurrence> active = <_SnippetOccurrence>{};
    final List<_SnippetOccurrence>? occurrences = _groups[index];
    if (index >= 0 && occurrences != null) {
      for (final _SnippetOccurrence occurrence in occurrences) {
        active.add(occurrence);
        active.addAll(occurrence.enclosing);
      }
    }
    final bool activeIsFinal = index == 0;
    for (final List<_SnippetOccurrence> group in _groups.values) {
      for (final _SnippetOccurrence occurrence in group) {
        occurrence.range.alwaysGrows =
            active.contains(occurrence) && !activeIsFinal;
      }
    }
  }

  void _selectCurrent() {
    final int index = activeStopIndex;
    if (index < 0) return;
    final List<_SnippetOccurrence>? occurrences = _groups[index];
    if (occurrences == null || occurrences.isEmpty) return;
    final List<Selection> selections = <Selection>[
      for (final _SnippetOccurrence occurrence in occurrences)
        _selectionFromOffsets(
          controller,
          occurrence.range.start,
          occurrence.range.end,
        ),
    ];
    _selectingPlaceholderDepth++;
    try {
      controller.setSelections(selections);
    } finally {
      _selectingPlaceholderDepth--;
    }
  }

  /// Whether the session is currently moving the editor selection to a
  /// placeholder group itself ([next], [previous], [merge], [chooseOption]).
  ///
  /// The controller's selection-change re-evaluation (port of upstream
  /// `SnippetController2._updateState`, `snippetController2.ts:230-261`) and
  /// the widget/drop holders skip [modeState]'s cancel conditions while this
  /// is true: the port keeps `next()`'s contract that arriving at the final
  /// group leaves it active (see the file header), and the controller's Tab
  /// handler cancels that session itself (`_insertTab`/`_changeLineIndent`).
  /// An external selection change (mouse, arrow key, command, programmatic
  /// `setSelections`) runs the state update and cancels immediately, like
  /// upstream `onDidChangeCursorSelection` (`snippetController2.ts:227`).
  bool get isSelectingPlaceholder => _selectingPlaceholderDepth > 0;

  /// Builds occurrences for [stops] at [base] (absolute text offsets), wiring
  /// each occurrence's [SnippetTabStop.enclosingStops] to the occurrences
  /// created for its ancestors plus [enclosing] (used when the stops come from
  /// a nested snippet merged into a replaced placeholder: its placeholders also
  /// inherit the replaced placeholder's enclosing placeholders, like upstream
  /// `Marker.replace` reparenting the nested children).
  List<_SnippetOccurrence> _makeOccurrences(
    List<SnippetTabStop> stops,
    int base, {
    List<_SnippetOccurrence> enclosing = const <_SnippetOccurrence>[],
    String? Function(SnippetTabStop stop)? leadingWhitespaceFor,
  }) {
    final List<_SnippetOccurrence> created = <_SnippetOccurrence>[];
    final Map<SnippetTabStop, _SnippetOccurrence> byStop =
        <SnippetTabStop, _SnippetOccurrence>{};
    for (final SnippetTabStop stop in stops) {
      final _SnippetOccurrence occurrence = _SnippetOccurrence(
        index: stop.index,
        range: _SnippetRange(start: base + stop.start, end: base + stop.end),
        transform: stop.transform,
        choices: stop.choices,
        lineLeadingWhitespace: leadingWhitespaceFor?.call(stop),
      );
      for (final SnippetTabStop ancestor in stop.enclosingStops) {
        final _SnippetOccurrence? parent = byStop[ancestor];
        if (parent != null) occurrence.enclosing.add(parent);
      }
      occurrence.enclosing.addAll(enclosing);
      byStop[stop] = occurrence;
      created.add(occurrence);
    }
    return created;
  }

  /// Adds occurrences for [stops] at [base] to [_groups].
  List<_SnippetOccurrence> _addOccurrences(
    List<SnippetTabStop> stops,
    int base, {
    String? Function(SnippetTabStop stop)? leadingWhitespaceFor,
  }) {
    final List<_SnippetOccurrence> created = _makeOccurrences(
      stops,
      base,
      leadingWhitespaceFor: leadingWhitespaceFor,
    );
    for (final _SnippetOccurrence occurrence in created) {
      _groups.putIfAbsent(occurrence.index, () => <_SnippetOccurrence>[]).add(
        occurrence,
      );
    }
    return created;
  }

  /// Maps every tracked placeholder range through one content-change batch,
  /// with the upstream decoration stickiness (see `nodeAcceptEdit`).
  void _handleContentChanged(DocumentContentChangedEvent event) {
    if (event.changes.isEmpty) return;
    final List<DocumentContentChange> changes =
        List<DocumentContentChange>.of(event.changes)
          ..sort(
            (DocumentContentChange a, DocumentContentChange b) =>
                a.rangeOffset.compareTo(b.rangeOffset),
          );
    int delta = 0;
    for (final DocumentContentChange change in changes) {
      final int start = change.rangeOffset + delta;
      final int end = start + change.rangeLength;
      final int textLength = change.text.length;
      for (final List<_SnippetOccurrence> occurrences in _groups.values) {
        for (final _SnippetOccurrence occurrence in occurrences) {
          _acceptEdit(occurrence.range, start, end, textLength);
        }
      }
      delta += textLength - change.rangeLength;
    }
  }

  /// Port of upstream `nodeAcceptEdit` for a plain offset range.
  void _acceptEdit(_SnippetRange range, int start, int end, int textLength) {
    const int markerDefined = 0;
    const int forceStay = 2;

    final bool startStickToPreviousCharacter = range.alwaysGrows;
    final bool endStickToPreviousCharacter = !range.alwaysGrows;

    final int deletingCount = end - start;
    final int insertingCount = textLength;
    final int commonLength = deletingCount > insertingCount
        ? insertingCount
        : deletingCount;

    final int nodeStart = range.start;
    final int nodeEnd = range.end;

    bool startDone = false;
    bool endDone = false;

    // Handle start of range.
    final int moveSemantics = deletingCount > 0 ? forceStay : markerDefined;
    if (_adjustMarker(
      nodeStart,
      startStickToPreviousCharacter,
      start,
      moveSemantics,
    )) {
      startDone = true;
    }
    if (_adjustMarker(
      nodeEnd,
      endStickToPreviousCharacter,
      start,
      moveSemantics,
    )) {
      endDone = true;
    }

    if (commonLength > 0) {
      final int commonSemantics =
          deletingCount > insertingCount ? forceStay : markerDefined;
      if (!startDone &&
          _adjustMarker(
            nodeStart,
            startStickToPreviousCharacter,
            start + commonLength,
            commonSemantics,
          )) {
        startDone = true;
      }
      if (!endDone &&
          _adjustMarker(
            nodeEnd,
            endStickToPreviousCharacter,
            start + commonLength,
            commonSemantics,
          )) {
        endDone = true;
      }
    }

    if (!startDone &&
        _adjustMarker(
          nodeStart,
          startStickToPreviousCharacter,
          end,
          markerDefined,
        )) {
      range.start = start + insertingCount;
      startDone = true;
    }
    if (!endDone &&
        _adjustMarker(
          nodeEnd,
          endStickToPreviousCharacter,
          end,
          markerDefined,
        )) {
      range.end = start + insertingCount;
      endDone = true;
    }

    final int deltaColumn = insertingCount - deletingCount;
    if (!startDone) {
      final int value = nodeStart + deltaColumn;
      range.start = value < 0 ? 0 : value;
    }
    if (!endDone) {
      final int value = nodeEnd + deltaColumn;
      range.end = value < 0 ? 0 : value;
    }

    if (range.start > range.end) {
      range.end = range.start;
    }
  }

  bool _adjustMarker(
    int markerOffset,
    bool stickToPreviousCharacter,
    int checkOffset,
    int moveSemantics,
  ) {
    if (markerOffset < checkOffset) return true;
    if (markerOffset > checkOffset) return false;
    if (moveSemantics == 1) return false; // forceMove
    if (moveSemantics == 2) return true; // forceStay
    return stickToPreviousCharacter;
  }

  Range _rangeOf(_SnippetRange range) => _rangeFromOffsets(
        controller,
        range.start,
        range.end,
      );

  /// Ends the session and stops tracking placeholder ranges.
  void finish() {
    if (_finished) return;
    _finished = true;
    final void Function(DocumentContentChangedEvent event)? listener =
        _contentListener;
    if (listener != null) {
      controller.model.removeContentListener(listener);
      _contentListener = null;
    }
    _groups.clear();
    _orderedStops.clear();
    _active = -1;
  }

  void dispose() => finish();
}

class _SnippetOccurrence {
  _SnippetOccurrence({
    required this.index,
    required this.range,
    required this.transform,
    required this.choices,
    this.lineLeadingWhitespace,
  });

  /// The placeholder index as parsed (before any merge renumbering); the
  /// session groups occurrences by the keys of [_groups] instead.
  final int index;
  final _SnippetRange range;
  final SnippetTransform? transform;
  final List<String> choices;

  /// `OneSnippet._snippetLineLeadingWhitespace` for the insertion this
  /// occurrence came from (`snippetSession.ts:43-47,561-565,583`). `null`
  /// falls back to the session's primary insertion line (the single-selection
  /// `start()` path). Upstream has one `OneSnippet` per selection; the port
  /// merges selections into one session, so a multi-selection
  /// `fromSource`/`merge` insertion stores each selection fragment's own
  /// insertion-line whitespace here (and `applyEdits` stores each edit
  /// fragment's), and `OneSnippet.move`'s transform re-indentation
  /// (`snippetSession.ts:105-121`) picks this per-occurrence value.
  final String? lineLeadingWhitespace;

  /// Placeholders enclosing this occurrence (`OneSnippet.move` switches their
  /// decorations to the active, growing options too).
  final List<_SnippetOccurrence> enclosing = <_SnippetOccurrence>[];
}

class _SnippetRange {
  _SnippetRange({required this.start, required this.end});

  int start;
  int end;

  /// Upstream decoration stickiness (`AlwaysGrowsWhenTypingAtEdges` when true,
  /// otherwise `NeverGrowsWhenTypingAtEdges`).
  bool alwaysGrows = false;
}

class _SnippetEdit {
  const _SnippetEdit({
    required this.start,
    required this.end,
    required this.text,
  });

  final int start;
  final int end;
  final String text;
}

final RegExp _lineBreakRegExp = RegExp(r'\r\n|\r|\n');

/// Upstream `TextmateSnippet.placeholderInfo.last`: the first placeholder in
/// walk order with the greatest index (strict `<` comparison).
int _lastPlaceholderIndex(List<SnippetTabStop> stops) {
  if (stops.isEmpty) return 0;
  int last = stops.first.index;
  for (final SnippetTabStop stop in stops) {
    if (last < stop.index) last = stop.index;
  }
  return last;
}

// Kept as functions (rather than importing Range at every call site) so the
// session can convert offsets without exposing intermediate positions.
Range _rangeFromOffsets(MonacoEditorController controller, int start, int end) {
  final a = controller.model.getPositionAt(start);
  final b = controller.model.getPositionAt(end);
  return Range(a.lineNumber, a.column, b.lineNumber, b.column);
}

Selection _selectionFromOffsets(
  MonacoEditorController controller,
  int start,
  int end,
) {
  final a = controller.model.getPositionAt(start);
  final b = controller.model.getPositionAt(end);
  return Selection(a.lineNumber, a.column, b.lineNumber, b.column);
}

/// Leading whitespace of each edit's insertion line for a multi-edit
/// [SnippetSession.applyEdits] batch, computed the way an additions-based
/// snippet suggestion accept sees it.
///
/// Upstream executes the suggestion's `additionalTextEdits` first and then
/// calls `snippetController.insert` (`suggestController.ts:337-377,436-451`),
/// whose `createEditsAndSnippetsFromSelections` reads every selection's
/// `snippetLineLeadingWhitespace` from that post-addition, pre-main-snippet
/// document (`snippetSession.ts:561-565,583`). The port reaches this seam as
/// one batch and cannot tell a caller's main edits from its additions, so
/// [stopCounts] identifies the main fragments: a fragment that produced tab
/// stops is a main snippet edit; edits whose fragments produced none (escaped
/// `additionalTextEdits` text) are treated as the pre-insert additions and
/// are applied to build the document whose insertion-line whitespace is
/// returned. An earlier main edit on the same line therefore does not extend
/// a later main edit's leading whitespace (upstream computes every selection's
/// whitespace before the main edits run), while indentation added at the line
/// start by an addition still counts.
///
/// [starts]/[ends] are old-document offsets and [fragmentTexts] the inserted
/// text per edit, in range order, with [stopCounts] the number of tab stops
/// each fragment produced. Edits are assumed range-sorted and non-overlapping
/// like the merged-text construction in
/// [SnippetSession.applyEdits] above (`TextModel.applyEdits` rejects
/// overlapping operations upstream).
List<String> _applyEditLineLeadingWhitespaces(
  String oldValue,
  List<int> starts,
  List<int> ends,
  List<String> fragmentTexts,
  List<int> stopCounts,
) {
  final List<bool> isMainEdit = <bool>[
    for (final int count in stopCounts) count > 0,
  ];
  // The document after the batch's additions, before its main snippet edits.
  final StringBuffer additions = StringBuffer();
  int cursor = 0;
  for (int i = 0; i < starts.length; i++) {
    if (isMainEdit[i]) continue;
    final int start = starts[i] < cursor ? cursor : starts[i];
    final int safeStart = start > oldValue.length ? oldValue.length : start;
    additions.write(oldValue.substring(cursor, safeStart));
    additions.write(fragmentTexts[i]);
    final int end = ends[i] > safeStart ? ends[i] : safeStart;
    cursor = end > oldValue.length ? oldValue.length : end;
  }
  additions.write(oldValue.substring(cursor));
  final String additionsValue = additions.toString();

  final List<String> result = List<String>.filled(starts.length, '');
  int additionsDelta = 0;
  for (int i = 0; i < starts.length; i++) {
    final int offset = (starts[i] + additionsDelta)
        .clamp(0, additionsValue.length);
    result[i] = _lineLeadingWhitespaceAt(additionsValue, offset);
    if (!isMainEdit[i]) {
      additionsDelta += fragmentTexts[i].length - (ends[i] - starts[i]);
    }
  }
  return result;
}

/// Leading whitespace of the line containing [offset] in [text], capped at
/// [offset] — the value `getLeadingWhitespace(line, 0, column - 1)` returns
/// for the corresponding position.
String _lineLeadingWhitespaceAt(String text, int offset) {
  final int target = offset.clamp(0, text.length);
  final int lineStart = target <= 0
      ? 0
      : text.lastIndexOf('\n', target - 1) + 1;
  int end = lineStart;
  while (end < target && end < text.length) {
    final int code = text.codeUnitAt(end);
    if (code != 0x20 && code != 0x09) break;
    end++;
  }
  return text.substring(lineStart, end);
}
