// Inline suggestion hints toolbar model (`MON-F-32` residual).
//
// Upstream references (VS Code HEAD `bfbf12b35b9`, 1.148.0,
// `src/vs/editor/contrib/inlineCompletions/browser/`):
//
//   * `hintsWidget/inlineCompletionsHintsWidget.ts:40-116`
//     `InlineCompletionsHintsWidget`: the outer "always" toolbar.
//     - `alwaysShowToolbar` is `EditorOption.inlineSuggest).showToolbar ===
//       'always'` (read on every `onDidChangeConfiguration`).
//     - `position` (`:55-71`): null unless `alwaysShowToolbar`, a primary ghost
//       text exists and `ghostText.parts.length !== 0`; otherwise it anchors at
//       `(ghostText.lineNumber, min(parts[0].column, sessionPosition.column))`,
//       keeping the remembered `sessionPosition` column while the ghost text
//       stays on the same line and resetting it when the line changes.
//     - `:73-114`: while the model exists and `alwaysShowToolbar`, an
//       `InlineSuggestionHintsContentWidget` is created once a position has
//       ever been non-null (`hadPosition` cache at `:108-113`), and stays
//       alive while `hadPosition` is true. Its autorun (`:95-104`) calls
//       `model.triggerExplicitly()` whenever the position is non-null and
//       `model.lastTriggerKind !== InlineCompletionTriggerKind.Explicit`.
//   * `hintsWidget/hoverParticipant.ts:79-145`
//     `InlineCompletionsHoverParticipant`: the `onHover` toolbar.
//     - `computeSync` (`:79-90`): only when `showToolbar === 'onHover'` and
//       `controller.shouldShowHoverAt(range)` (the hover range contains one of
//       the ghost text part positions, `controller:447-453`).
//     - `renderHoverParts` (`:95-143`): renders
//       `InlineSuggestionHintsContentWidget` with `withBorder = false` inside
//       the hover and calls `model.triggerExplicitly()` for every rendered
//       hover (unconditional on `lastTriggerKind`).
//   * `hintsWidget/inlineCompletionsHintsWidget.ts:121-324`
//     `InlineSuggestionHintsContentWidget`: warning node + toolbar.
//     - `:139-149` `createCommandAction`: icon command actions
//       (`showPreviousInlineSuggestionActionId`, `showNextInlineSuggestionActionId`)
//       whose tooltip is `keybindingService.appendKeybinding(label,
//       commandId, context)` → `"<label> (<keybinding>)"` (or the label).
//     - `:209-211` prepended primary actions: previous (Codicon chevronLeft),
//       `inlineSuggestionHints.availableSuggestionCount` (label only,
//       disabled, never runs), next (Codicon chevronRight).
//     - `:230-251` `CustomizedMenuWorkbenchToolBar` for
//       `MenuId.InlineSuggestionToolbar` with `menuOptions.renderShortTitle`,
//       `toolbarOptions.primaryGroup = g => g.startsWith('primary')`.
//       The menu items (`controller/commands.ts`):
//         - `editor.action.inlineSuggest.commit` "Accept" (group primary,
//           order 2);
//         - `editor.action.inlineSuggest.acceptNextWord` "Accept Word"
//           (group primary, order 2);
//         - `editor.action.inlineSuggest.acceptNextLine` "Accept Line"
//           (group secondary, order 2);
//         - `editor.action.inlineSuggest.toggleAlwaysShowToolbar`
//           "Always Show Toolbar" (group secondary, order 10, toggled when
//           `config.editor.inlineSuggest.showToolbar == 'always'`).
//       `MenuInfo.compareMenuItems` (`platform/actions/common/menuService.ts:
//       349-395`) sorts groups lexically ("primary" before "secondary"),
//       then by `order`, then by command title ("Accept" before "Accept
//       Word"). `getActionBarActions` puts the primary group inline and the
//       secondary group in the more-actions dropdown, preceded by the
//       prepended primary actions.
//     - `:212-215` legacy `MenuId.InlineCompletionsActions` menu entries are
//       appended to the secondary actions (the TODO says it is deprecated;
//       the menu has no remaining contributors upstream).
//     - `:283-308` provider `InlineCompletionCommand`s (`model.activeCommands`)
//       are mapped to extra actions `{id, enabled: true, tooltip: tooltip ||
//       '', label: title, run: executeCommand(id, ...arguments)}` and
//       appended after the legacy menu actions; a `Separator` is unshifted
//       when the list is non-empty.
//     - `:217-221` + `:263-281` the x/y counter and button enablement are two
//       100 ms `RunOnceScheduler`s:
//         - `suggestionCount !== undefined` cancels the label clear and sets
//           `label = "${currentSuggestionIdx + 1}/${suggestionCount}"`;
//           otherwise the label is cleared after 100 ms.
//         - `suggestionCount !== undefined && suggestionCount > 1` cancels
//           the disable timer and enables previous/next immediately;
//           otherwise both are disabled after 100 ms.
//     - `:253-255` the toolbar dropdown visibility is mirrored into the static
//       `InlineSuggestionHintsContentWidget.dropDownVisible`, read by
//       `InlineCompletionsController`'s blur handler (`:281-283`) so an open
//       dropdown keeps the suggestion alive.
//     - `:183-208` the warning message node: `maxWidth 400`, `margin 4`,
//       `display: block` when a warning exists else `none`; a string message
//       is rendered as text, an `IMarkdownString` via `renderMarkdown`.
//   * `model/inlineCompletionsModel.ts:581-587` `inlineCompletionsCount` is
//     `lastTriggerKind === Explicit ? inlineCompletionItems.length : undefined`
//     (`lastTriggerKind` = `source.inlineCompletions?.request.context.triggerKind`,
//     `:129`), which is why an automatic ghost has no count/buttons.
//   * `hintsWidget/inlineCompletionsHintsWidget.css` theme colours are
//     `editorHoverWidget.{foreground,background,border}` (withBorder); hover
//     (`withBorder = false`) inherits the editor hover container; links use
//     `foreground`; disabled labels use `disabledForeground`; the dropdown is
//     a context menu (`menu.*` colours).
//
// The port has no inline edits (NES) state yet, so `showCollapsed` is modelled
// faithfully as the upstream derivation over its inputs
// (`InlineCompletionsModel.showCollapsed`, `model/inlineCompletionsModel.ts:
// 774-786`, and `InlineSuggestionsView._showInlineEditCollapsed`, `view/
// inlineSuggestionsView.ts:47-51`) in [InlineCompletionsShowCollapsed]; the
// port's ghost-text state is never collapsed.
//
// The rendering half lives in `inline_completions_hints_widget.dart`.
//
// Host wiring — done in wave145 (2026-12-24; `SemiCodeEditor`), covered by
// `test/monaco/editor_view/inline_completions_hints_wiring_test.dart` (19):
//   1. Owned per state: `_SemiCodeEditorState` creates one
//      `InlineCompletionsHintsModel` with `_options.inlineSuggest.showToolbar`
//      and the `_executeInlineHintsCommand` / `_onInlineHintsTriggerExplicitly`
//      / `_inlineHintsKeybindingLabel` / `_relayoutInlineHints` callbacks
//      (`semi_code_editor.dart:2057-2087`, created `:4749-4758`), and disposes
//      it together with its `ContentWidgetRegistry` (`:5836-5843`).
//   2. State sync: `_syncInlineHintsModel` (`:18038-18095`) runs after every
//      write of `_inlineCompletion`, `_inlineCompletionItems`,
//      `_inlineCompletionIndex` or `_inlineCompletionListExplicit` (request
//      answer, cycling, typing consumption, partial accept, hide). It builds
//      the anchor from `_inlineGhostDisplayOffset`, `lastTriggerKind` from
//      `_inlineCompletionListExplicit` / `_inlineCompletion`, `itemCount` and
//      `selectedIndex`; `updateShowToolbar` is also called on live option
//      changes (`:7049`). An `onTriggerExplicitly` raised during the sync is
//      coalesced and only fires while an anchor exists (`:18089-18094`).
//   3. Hover: `_updateInlineHintsHover` (`:18127-18137`) reports
//      `controller.shouldShowHoverAt(range)` (plus the toolbar MouseRegion
//      keep-alive, `_inlineHintsPointerOver`) through `updateHover`; the
//      borderless hover form is a registered content widget while
//      `hoverToolbarVisible` (`:18101-18148`, `:27931-28000`).
//   4. Always toolbar: `_InlineHintsContentWidget` (`:27931-28000`) is an
//      `EditorContentWidget` in `_contentWidgetRegistry` while
//      `alwaysToolbarActive`, at `model.position` with preferences
//      `[ABOVE, BELOW]`, `allowEditorOverflow: true`, `suppressMouseDown:
//      false`, re-laid out on model notifications (`:18160-18242`), with
//      `InlineCompletionsHintsColors.fromTheme(_theme)` resolved per editor.
//   5. Blur gating: the keep-on-blur condition includes
//      `_inlineHintsModel?.dropDownVisible` (`:6739-6743`), so an open
//      more-actions dropdown keeps the suggestion alive.
//
// Remaining / approximations:
//   6. showCollapsed: no effect on ghost text (`showCollapsed` is false);
//      once inline-edit (NES) state exists, build `InlineCompletionsShowCollapsed`
//      from `_inlineEditsShowCollapsed`, model version ids, jumpedToId,
//      semanticId and the accept flow and use `showCollapsed` /
//      `isCollapsedInView(indicatorIsHoverVisible: ...)`. `inlineSuggest.edits`
//      is still untyped: the toggle writes the dotted `extraOptions` key
//      (`:18244-18290`).
//   7. Provider gaps (wave152 closed the language-layer half): the provider
//      types now live in `language/inline_completion.dart`:
//      `MonacoInlineCompletion.warning`, `InlineCompletionList.commands` and
//      the `InlineCompletionWarning` / `InlineCompletionCommand` /
//      `InlineCompletionMarkdownString` types (re-exported here);
//      `InlineCompletionService.provideCompletionsList` keeps the list
//      wrapper; `inlineCompletionItemIsVisible` /
//      `inlineCompletionVisibleItems` port `inlineCompletionIsVisible`
//      (`model/inlineCompletionIsVisible.ts`) and
//      `_inlineSuggestionItems`'s visible filter; and
//      `InlineCompletionUpdateRequest.satisfies` /
//      `inlineCompletionRequestSatisfies` port `UpdateRequest.satisfies`
//      (`inlineCompletionsSource.ts:577-584`). The model accepts the values
//      through [InlineCompletionsHintsModel.updateSelectionDetails] (warning
//      from the selected candidate, commands from its source list) and
//      [InlineCompletionsHintsModel.updateCompletions] (visible candidate
//      count). Wave153 wired the host: `_requestInlineCompletion` builds the
//      `InlineCompletionUpdateRequest`, joins a satisfying in-flight request,
//      returns early when the cached list satisfies, uses
//      `provideCompletionsList` + `inlineCompletionVisibleItems`, stores the
//      visible items / list commands / last request, and passes warning +
//      list commands through `updateSelectionDetails`; derived typing /
//      partial-accept remainders copy `warning` (quick suggestions clear
//      commands). Covered by `inline_completions_semi_wiring_test.dart` (11).
//   8. Other known approximations: request-time visibility filtering only
//      (cursor-move re-evaluation / hydration is unported); the hover toolbar
//      is anchored through the content-widget registry instead of a hover part
//      and `PositionAffinity` only models left/right; `dropDownVisible` is per
//      model rather than one static shared by all editors; hover state only
//      recomputes on mouse/key events (not scroll without mouse move); hover
//      placement approximates the upstream content-hover widget; typed
//      `inlineSuggest.edits` sub-options / Action2 toggled menu metadata, NES
//      inline-edit/rename-symbol state, and forward-stability/Hydrated/
//      snippetInfo/additionalTextEdits remain
//      unported (list-level suppressSuggestions ported in wave169).

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../commands/command_catalog.dart' show MonacoViewCommands;
import '../controller/editor_options.dart'
    show MonacoInlineSuggestShowToolbar;
import '../language/inline_completion.dart'
    show
        InlineCompletionCommand,
        InlineCompletionTriggerKind,
        InlineCompletionWarning,
        MonacoInlineCompletion;

// The provider-facing types live in the language layer next to
// `MonacoInlineCompletion` / `InlineCompletionList`; re-exported here so
// existing hosts/tests that import only this file keep working.
export '../language/inline_completion.dart'
    show
        InlineCompletionCommand,
        InlineCompletionMarkdownString,
        InlineCompletionWarning;

/// Ids upstream creates locally in `inlineCompletionsHintsWidget.ts` /
/// `base/browser/ui/toolbar/toolbar.ts`.
abstract final class InlineSuggestHintIds {
  /// `availableSuggestionCountAction` (`inlineCompletionsHintsWidget.ts:210`).
  static const String availableSuggestionCount =
      'inlineSuggestionHints.availableSuggestionCount';

  /// `ToggleMenuAction.ID` (`base/browser/ui/toolbar/toolbar.ts:826`).
  static const String toggleMoreActions = 'toolbar.toggle.more';

  /// `registerIcon('inline-suggestion-hints-previous', Codicon.chevronLeft)`
  /// (`inlineCompletionsHintsWidget.ts:119`); the derived icon name maps to
  /// the base `chevron-left` codicon in this port.
  static const String previousIcon = 'inline-suggestion-hints-previous';

  /// `registerIcon('inline-suggestion-hints-next', Codicon.chevronRight)`
  /// (`:118`); base codicon `chevron-right`.
  static const String nextIcon = 'inline-suggestion-hints-next';
}

/// Command execution callback for the toolbar, the port's stand-in for
/// `ICommandService.executeCommand(commandId, ...args)`.
typedef InlineSuggestHintsCommandHandler =
    FutureOr<void> Function(String commandId, List<Object?> arguments);

/// Keybinding display lookup for a command id, the port's stand-in for
/// `IKeybindingService.lookupKeybinding(commandId)` / `appendKeybinding`.
///
/// Hosts can derive it from `monacoCommandKeybindingLabel` in
/// `commands/keybinding_label.dart`; returning null/empty means "no binding".
typedef InlineSuggestHintsKeybindingLookup = String? Function(String commandId);

/// A line/column anchor for the always-visible toolbar.
///
/// Upstream `InlineCompletionsHintsWidget.position` reads
/// `primaryGhostText.lineNumber` and `primaryGhostText.parts[0].column`; the
/// port's ghost text is a single part, so [InlineGhostTextHintAnchor] carries
/// those two values directly. A null anchor means "no ghost text / no parts".
@immutable
class InlineGhostTextHintAnchor {
  const InlineGhostTextHintAnchor({
    required this.lineNumber,
    required this.firstColumn,
  });

  final int lineNumber;

  /// `ghostText.parts[0].column` (1-based).
  final int firstColumn;

  @override
  bool operator ==(Object other) =>
      other is InlineGhostTextHintAnchor &&
      other.lineNumber == lineNumber &&
      other.firstColumn == firstColumn;

  @override
  int get hashCode => Object.hash(lineNumber, firstColumn);

  @override
  String toString() => 'InlineGhostTextHintAnchor($lineNumber,$firstColumn)';
}

/// The position `InlineCompletionsHintsWidget.position` derives (1-based
/// line/column).
@immutable
class InlineHintPosition {
  const InlineHintPosition(this.lineNumber, this.column);

  final int lineNumber;
  final int column;

  @override
  bool operator ==(Object other) =>
      other is InlineHintPosition &&
      other.lineNumber == lineNumber &&
      other.column == column;

  @override
  int get hashCode => Object.hash(lineNumber, column);

  @override
  String toString() => 'InlineHintPosition($lineNumber,$column)';
}

/// How one toolbar entry is rendered. Mirrors the distinct action shapes the
/// upstream content widget creates.
enum InlineSuggestHintActionKind {
  /// `createCommandAction`: icon-only button
  /// (`ThemeIcon.asClassName(inlineSuggestionHintsPreviousIcon/NextIcon)`);
  /// its tooltip is the label with the keybinding appended.
  icon,

  /// `availableSuggestionCountAction`: label only, disabled, class
  /// `availableSuggestionCount` (`min-width: 19px`, centred), tooltip NOOP.
  count,

  /// `MenuItemAction` rendered by `StatusBarViewItem`: label text, keybinding
  /// label appended when a binding exists; tooltip NOOP.
  menu,

  /// Extra `IAction` from `InlineCompletionCommand` or the legacy
  /// `InlineCompletionsActions` menu; rendered in the more-actions dropdown.
  extra,

  /// `Separator` between the menu's secondary actions and extra actions.
  separator,
}

/// One action entry built from the current model state.
@immutable
class InlineSuggestHintAction {
  const InlineSuggestHintAction({
    required this.kind,
    required this.id,
    required this.label,
    this.codicon,
    this.enabled = true,
    this.checked,
    this.tooltip,
    this.keybindingLabel,
    this.arguments = const <Object?>[],
  }) : isSeparator = false;

  const InlineSuggestHintAction.separator()
    : kind = InlineSuggestHintActionKind.separator,
      id = '',
      label = '',
      codicon = null,
      enabled = false,
      checked = null,
      tooltip = null,
      keybindingLabel = null,
      arguments = const <Object?>[],
      isSeparator = true;

  final InlineSuggestHintActionKind kind;
  final String id;
  final String label;

  /// Codicon name for [InlineSuggestHintActionKind.icon] actions.
  final String? codicon;

  final bool enabled;

  /// `MenuItemAction.checked` (`item.toggled` → `contextKeyMatchesRules`);
  /// null when the action has no `toggled` condition. The hints toolbar's
  /// action bar does not enable `highlightToggledItems`, so this only drives
  /// `aria-pressed` upstream; the dropdown paints a check for it (context
  /// menu behaviour).
  final bool? checked;

  /// Tooltip text when the upstream widget has one: icon actions
  /// (`appendKeybinding`) and extra commands (`command.tooltip || ''`).
  /// Menu items and the count action override `updateTooltip` to NOOP.
  final String? tooltip;

  /// Keybinding display label for menu actions (`StatusBarViewItem`), also
  /// used to build icon action tooltips.
  final String? keybindingLabel;

  final List<Object?> arguments;

  final bool isSeparator;

  @override
  String toString() => isSeparator
      ? 'InlineSuggestHintAction.separator()'
      : 'InlineSuggestHintAction($kind, $id, "$label")';
}

/// Pure derivation of `InlineCompletionsModel.showCollapsed`
/// (`model/inlineCompletionsModel.ts:774-786`).
///
/// ```ts
/// public readonly showCollapsed = derived<boolean>(this, reader => {
///     const state = this.state.read(reader);
///     if (!state || state.kind !== 'inlineEdit') {
///         return false;
///     }
///     if (state.inlineSuggestion.hint || state.inlineSuggestion.action?.kind === 'jumpTo') {
///         return false;
///     }
///     const isCurrentModelVersion = state.inlineSuggestion.updatedEditModelVersion === this._textModelVersionId.read(reader);
///     return (this._inlineEditsShowCollapsedEnabled.read(reader) || !isCurrentModelVersion)
///         && this._jumpedToId.read(reader) !== state.inlineSuggestion.semanticId
///         && !this._inAcceptFlow.read(reader);
/// });
/// ```
///
/// `state.kind` is either `'ghostText'` or `'inlineEdit'`; the port's only
/// state is the ghost text, so [showCollapsed] is always false for it (even
/// when `editor.inlineSuggest.edits.showCollapsed` is true).
@immutable
class InlineCompletionsShowCollapsed {
  const InlineCompletionsShowCollapsed({
    this.stateKind = InlineCompletionsStateKind.ghostText,
    this.hasHint = false,
    this.actionKind = InlineCompletionsActionKind.none,
    this.updatedEditModelVersion,
    this.textModelVersionId,
    this.showCollapsedEnabled = false,
    this.jumpedToId,
    this.semanticId,
    this.inAcceptFlow = false,
  });

  /// `state.kind`.
  final InlineCompletionsStateKind stateKind;

  /// `state.inlineSuggestion.hint` truthiness.
  final bool hasHint;

  /// `state.inlineSuggestion.action?.kind`.
  final InlineCompletionsActionKind actionKind;

  /// `state.inlineSuggestion.updatedEditModelVersion`.
  final int? updatedEditModelVersion;

  /// `this._textModelVersionId`.
  final int? textModelVersionId;

  /// `editor.inlineSuggest.edits.showCollapsed`
  /// (`this._inlineEditsShowCollapsedEnabled`).
  final bool showCollapsedEnabled;

  /// `this._jumpedToId` (a `semanticId` or null).
  final String? jumpedToId;

  /// `state.inlineSuggestion.semanticId`.
  final String? semanticId;

  /// `this._inAcceptFlow`.
  final bool inAcceptFlow;

  bool get isCurrentModelVersion =>
      updatedEditModelVersion == textModelVersionId;

  bool get showCollapsed {
    if (stateKind != InlineCompletionsStateKind.inlineEdit) return false;
    if (hasHint || actionKind == InlineCompletionsActionKind.jumpTo) {
      return false;
    }
    return (showCollapsedEnabled || !isCurrentModelVersion) &&
        jumpedToId != semanticId &&
        !inAcceptFlow;
  }

  /// `InlineSuggestionsView._showInlineEditCollapsed` (`view/
  /// inlineSuggestionsView.ts:47-51`):
  ///
  /// ```ts
  /// const s = this._model.read(reader)?.showCollapsed.read(reader) ?? false;
  /// return s && !this._indicatorIsHoverVisible.read(reader)?.read(reader);
  /// ```
  ///
  /// The collapsed inline-edit view is hidden while the gutter indicator is
  /// hovered (`_indicatorIsHoverVisible` set from `_indicator.isHoverVisible`).
  bool isCollapsedInView({required bool indicatorIsHoverVisible}) =>
      showCollapsed && !indicatorIsHoverVisible;
}

/// `state.kind` (`InlineCompletionsModel.state`).
enum InlineCompletionsStateKind { ghostText, inlineEdit }

/// `state.inlineSuggestion.action?.kind` subset read by `showCollapsed`.
enum InlineCompletionsActionKind { none, edit, jumpTo }

/// Model of the inline suggestion hints toolbar for the port.
///
/// It combines the two upstream reactive pieces that feed the toolbar:
///
///   * the outer `InlineCompletionsHintsWidget` show/position/trigger state
///     (`always` content widget, `hadPosition` cache, session position,
///     `triggerExplicitly` on show), and
///   * the `InlineSuggestionHintsContentWidget` state (warning, x/y counter
///     with its 100 ms `RunOnceScheduler` timers, previous/next enablement,
///     secondary actions / extra provider commands, dropdown visibility,
///     command execution, keybinding display).
///
/// Hosts drive it with [updateShowToolbar], [updateGhostText],
/// [updateHover], [updateCompletions], [updateWarning],
/// [updateExtraCommands] and [updateLegacyMenuActions]; the Flutter widget
/// `InlineCompletionsHintsWidget` listens to it. `onExecuteCommand` is the
/// host command service; the model never interprets built-in commands except
/// [toggleAlwaysShowToolbar], which is the convenience implementation of
/// `ToggleAlwaysShowInlineSuggestionToolbar.run` (`controller/commands.ts:
/// 389-394`) and must be called from the host's command handler for
/// `editor.action.inlineSuggest.toggleAlwaysShowToolbar`.
///
/// Deviations (stated explicitly):
///   * upstream's `_dropDownVisible` is a static shared by every content
///     widget; this model keeps one flag per model, which is equivalent for a
///     single editor's blur handler (`InlineCompletionsController:281-283`);
///     a host with several editors should OR the models' [dropDownVisible];
///   * upstream `triggerExplicitly()` starts an async provider request whose
///     resolution updates `lastTriggerKind`; here [onTriggerExplicitly] is the
///     host kick and the host reports the result through
///     [updateCompletions]. A synchronous [updateCompletions] from inside the
///     callback is supported and does not re-trigger;
///   * the warning node is present in the DOM with `display: none` when there
///     is no warning; the Flutter widget omits it instead;
///   * `InlineCompletionWarning.icon`, `InlineCompletionCommand.icon` and the
///     legacy `InlineCompletionsActions` menu are data-only (the port has no
///     menu/theme icon service); the host supplies legacy actions explicitly;
///   * built-in menu actions are model-enabled unconditionally: the
///     `InlineSuggestionToolbar` items' preconditions (`writable &&
///     inlineSuggestionVisible`, `or(inlineSuggestionVisible,
///     inlineEditVisible)`, or none for the toolbar toggle) hold whenever a
///     ghost-text toolbar is shown, and the port has no context-key menu
///     service that could disable them individually.
class InlineCompletionsHintsModel extends ChangeNotifier {
  InlineCompletionsHintsModel({
    MonacoInlineSuggestShowToolbar showToolbar =
        MonacoInlineSuggestShowToolbar.onHover,
    this.onExecuteCommand,
    this.onTriggerExplicitly,
    this.keybindingLabelFor,
    this.onRelayout,
    this.countLabelClearDelay = const Duration(milliseconds: 100),
    this.buttonDisableDelay = const Duration(milliseconds: 100),
  }) {
    _showToolbar = showToolbar;
    // The content widget's count autorun runs immediately at construction
    // (`inlineCompletionsHintsWidget.ts:263-281`): with no explicit trigger
    // yet, the count is undefined, so both `RunOnceScheduler`s are scheduled.
    _applyCounts();
    onRelayout?.call();
  }

  /// `ICommandService.executeCommand` stand-in. `arguments` is the command's
  /// `arguments` list (empty for built-in toolbar commands).
  final InlineSuggestHintsCommandHandler? onExecuteCommand;

  /// `model.triggerExplicitly()` stand-in, called by the outer widget's
  /// autorun for the `always` toolbar and by `renderHoverParts` for `onHover`.
  final void Function()? onTriggerExplicitly;

  /// `IKeybindingService.lookupKeybinding` / `appendKeybinding` stand-in.
  final InlineSuggestHintsKeybindingLookup? keybindingLabelFor;

  /// `_relayout` callback of `InlineSuggestionHintsContentWidget`: called
  /// once at construction and whenever the warning changes (the upstream
  /// warning autorun calls `this._relayout()` after rendering the node; the
  /// outer always widget passes a no-op, the hover passes
  /// `context.onContentsChanged`).
  final void Function()? onRelayout;

  /// `RunOnceScheduler(..., 100)` label clear delay.
  final Duration countLabelClearDelay;

  /// `RunOnceScheduler(..., 100)` button disable delay.
  final Duration buttonDisableDelay;

  MonacoInlineSuggestShowToolbar _showToolbar =
      MonacoInlineSuggestShowToolbar.onHover;
  InlineGhostTextHintAnchor? _ghostTextAnchor;
  InlineHintPosition? _position;
  InlineHintPosition? _sessionPosition;
  bool _hoveringGhostText = false;
  bool _hadPosition = false;

  InlineCompletionTriggerKind? _lastTriggerKind;
  int _suggestionItemCount = 0;
  int _selectedSuggestionIndex = 0;

  InlineCompletionWarning? _warning;
  List<InlineCompletionCommand> _extraCommands =
      const <InlineCompletionCommand>[];
  List<InlineSuggestHintAction> _legacyMenuActions =
      const <InlineSuggestHintAction>[];
  bool _dropDownVisible = false;

  String _availableSuggestionCountLabel = '';
  bool _previousActionEnabled = true;
  bool _nextActionEnabled = true;
  Timer? _clearLabelTimer;
  Timer? _disableButtonsTimer;

  // `InlineCompletionsHintsWidget.position` autorun bookkeeping: it re-runs
  // when `position` or `lastTriggerKind` changes (not for count/index).
  InlineHintPosition? _lastAutoTriggerPosition;
  InlineCompletionTriggerKind? _lastAutoTriggerKind;
  bool _hoverToolbarVisibleLast = false;
  bool _requestingExplicitTrigger = false;
  bool _disposed = false;

  static const int _maxSafeInteger = 9007199254740991;

  // --- configuration / visibility state ---------------------------------

  /// `editor.inlineSuggest.showToolbar` (`always` / `onHover` / `never`).
  MonacoInlineSuggestShowToolbar get showToolbar => _showToolbar;

  /// `this.alwaysShowToolbar` (`showToolbar === 'always'`).
  bool get alwaysShowToolbar =>
      _showToolbar == MonacoInlineSuggestShowToolbar.always;

  /// The current ghost text anchor (`null` when no ghost text / no parts).
  InlineGhostTextHintAnchor? get ghostTextAnchor => _ghostTextAnchor;

  /// `InlineCompletionsHintsWidget.position`: non-null only in `always` mode
  /// with a ghost text anchor.
  InlineHintPosition? get position => _position;

  /// `hadPosition` ("has ever been non-null since the content widget was
  /// created"); the always content widget stays mounted while this holds.
  bool get hadPosition => _hadPosition;

  /// Whether the `always` content widget object exists upstream
  /// (`model && alwaysShowToolbar && hadPosition`).
  bool get alwaysToolbarActive => alwaysShowToolbar && _hadPosition;

  /// Whether the `always` content widget is positioned / visible:
  /// `model && alwaysShowToolbar && position !== null`.
  bool get alwaysToolbarVisible => alwaysShowToolbar && _position != null;

  /// The `onHover` toolbar is being shown: `showToolbar === 'onHover'`,
  /// the host reports the pointer is over ghost text (`shouldShowHoverAt`)
  /// and there is a ghost text anchor.
  bool get hoverToolbarVisible =>
      _showToolbar == MonacoInlineSuggestShowToolbar.onHover &&
      _hoveringGhostText &&
      _ghostTextAnchor != null;

  /// Whether a toolbar is rendered at all by the standalone widget.
  bool get toolbarVisible => alwaysToolbarVisible || hoverToolbarVisible;

  /// `withBorder`: the `always` content widget passes `true`, the hover
  /// participant passes `false` (`hoverParticipant.ts:117`).
  bool get withBorder => alwaysShowToolbar;

  /// Whether the host reported a hover over the ghost text
  /// (`shouldShowHoverAt`).
  bool get hoveringGhostText => _hoveringGhostText;

  // --- suggestion / trigger state --------------------------------------

  /// `model.lastTriggerKind` (`source.inlineCompletions?.request.context.
  /// triggerKind`); null while no request/inline completion state exists.
  InlineCompletionTriggerKind? get lastTriggerKind => _lastTriggerKind;

  /// `model.selectedInlineCompletionIndex` (0-based).
  int get selectedSuggestionIndex => _selectedSuggestionIndex;

  /// `model.inlineCompletionItems.length` — the *visible* inline completions
  /// (`_inlineSuggestionItems` filters `completion.isVisible(...)` at
  /// `inlineCompletionsModel.ts:528-546` before `_inlineCompletionItems`).
  /// The host must pass the number of candidates it is actually cycling
  /// through, i.e. `inlineCompletionVisibleItems(items, model, cursor).length`
  /// from `language/inline_completion.dart` (which filters with
  /// `inlineCompletionIsVisible`, `model/inlineCompletionIsVisible.ts`).
  int get suggestionItemCount => _suggestionItemCount;

  /// `model.inlineCompletionsCount` (`inlineCompletionsModel.ts:581-587`):
  /// `lastTriggerKind === Explicit ? items.length : undefined`. An automatic
  /// ghost therefore has no counter.
  int? get suggestionCount =>
      _lastTriggerKind == InlineCompletionTriggerKind.explicit
      ? _suggestionItemCount
      : null;

  // --- warning / commands / dropdown -----------------------------------

  /// `model.warning` (`state.inlineSuggestion.warning`).
  InlineCompletionWarning? get warning => _warning;

  /// `model.activeCommands` (`selectedInlineCompletion.source.
  /// inlineSuggestions.commands`), mapped to secondary extra actions.
  List<InlineCompletionCommand> get extraCommands =>
      List<InlineCompletionCommand>.unmodifiable(_extraCommands);

  /// Host-supplied `MenuId.InlineCompletionsActions` menu entries, appended
  /// after [extraCommands] in the secondary actions.
  List<InlineSuggestHintAction> get legacyMenuActions =>
      List<InlineSuggestHintAction>.unmodifiable(_legacyMenuActions);

  /// `InlineSuggestionHintsContentWidget.dropDownVisible` equivalent.
  bool get dropDownVisible => _dropDownVisible;

  /// A label is always set when the count is defined:
  /// `"${currentSuggestionIdx + 1}/${suggestionCount}"`.
  String get availableSuggestionCountLabel => _availableSuggestionCountLabel;

  /// `previousAction.enabled` / `nextAction.enabled` (both always equal).
  bool get previousActionEnabled => _previousActionEnabled;
  bool get nextActionEnabled => _nextActionEnabled;

  // --- actions ----------------------------------------------------------

  /// `String?` → trimmed display label, treating empty as "no binding".
  String? _lookupKeybinding(String commandId) {
    final String? label = keybindingLabelFor?.call(commandId);
    return label == null || label.isEmpty ? null : label;
  }

  InlineSuggestHintAction _iconCommandAction({
    required String commandId,
    required String label,
    required String codicon,
    required bool enabled,
  }) {
    final String? keybinding = _lookupKeybinding(commandId);
    return InlineSuggestHintAction(
      kind: InlineSuggestHintActionKind.icon,
      id: commandId,
      label: label,
      codicon: codicon,
      enabled: enabled,
      tooltip: keybinding == null ? label : '$label ($keybinding)',
      keybindingLabel: keybinding,
    );
  }

  InlineSuggestHintAction _menuCommandAction({
    required String commandId,
    required String label,
    bool? checked,
  }) => InlineSuggestHintAction(
    kind: InlineSuggestHintActionKind.menu,
    id: commandId,
    label: label,
    checked: checked,
    // `StatusBarViewItem.updateTooltip` is a NOOP: menu items have no tooltip.
    keybindingLabel: _lookupKeybinding(commandId),
  );

  /// Primary (inline) actions, in upstream order:
  ///
  ///   previous, count, next (prepended by `setPrependedPrimaryActions`),
  ///   then the `MenuId.InlineSuggestionToolbar` primary group sorted by
  ///   `MenuInfo.compareMenuItems`: order 2 ties sort by title, so "Accept"
  ///   (title "Accept") precedes "Accept Word".
  List<InlineSuggestHintAction> get primaryActions => <InlineSuggestHintAction>[
    _iconCommandAction(
      commandId: MonacoViewCommands.inlineSuggestShowPrevious,
      label: 'Previous',
      codicon: 'chevron-left',
      enabled: _previousActionEnabled,
    ),
    InlineSuggestHintAction(
      kind: InlineSuggestHintActionKind.count,
      id: InlineSuggestHintIds.availableSuggestionCount,
      label: _availableSuggestionCountLabel,
      enabled: false,
    ),
    _iconCommandAction(
      commandId: MonacoViewCommands.inlineSuggestShowNext,
      label: 'Next',
      codicon: 'chevron-right',
      enabled: _nextActionEnabled,
    ),
    _menuCommandAction(
      commandId: MonacoViewCommands.inlineSuggestAccept,
      label: 'Accept',
    ),
    _menuCommandAction(
      commandId: MonacoViewCommands.inlineSuggestAcceptNextWord,
      label: 'Accept Word',
    ),
  ];

  /// Secondary (more-actions dropdown) entries, in upstream order:
  /// "Accept Line" (secondary, order 2), "Always Show Toolbar" (secondary,
  /// order 10), then — only when non-empty — a separator followed by
  /// provider extra commands and legacy `InlineCompletionsActions` actions.
  List<InlineSuggestHintAction> get secondaryActions {
    final List<InlineSuggestHintAction> actions = <InlineSuggestHintAction>[
      _menuCommandAction(
        commandId: MonacoViewCommands.inlineSuggestAcceptNextLine,
        label: 'Accept Line',
      ),
      _menuCommandAction(
        commandId: MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
        label: 'Always Show Toolbar',
        checked: alwaysShowToolbar,
      ),
    ];

    final List<InlineSuggestHintAction> extras = <InlineSuggestHintAction>[
      for (final InlineCompletionCommand command in _extraCommands)
        InlineSuggestHintAction(
          kind: InlineSuggestHintActionKind.extra,
          id: command.id,
          label: command.title,
          tooltip: command.tooltip.isEmpty ? null : command.tooltip,
          arguments: command.arguments,
          codicon: command.icon,
        ),
      ..._legacyMenuActions,
    ];
    if (extras.isNotEmpty) {
      actions
        ..add(const InlineSuggestHintAction.separator())
        ..addAll(extras);
    }
    return actions;
  }

  /// Whether the toolbar has secondary actions (and therefore the
  /// `...` toggle menu button upstream's `ToolBar` inserts).
  bool get hasSecondaryActions => secondaryActions.isNotEmpty;

  /// The `ToggleMenuAction` (`toolbar.toggle.more`, `Codicon.toolBarMore` =
  /// `toolbar-more`, title "More Actions...").
  InlineSuggestHintAction get moreActionsAction => const InlineSuggestHintAction(
    kind: InlineSuggestHintActionKind.icon,
    id: InlineSuggestHintIds.toggleMoreActions,
    label: 'More Actions...',
    codicon: 'toolbar-more',
    tooltip: 'More Actions...',
  );

  // --- mutations --------------------------------------------------------

  void _recomputePosition() {
    final InlineGhostTextHintAnchor? anchor = _ghostTextAnchor;
    if (!alwaysShowToolbar || anchor == null) {
      _sessionPosition = null;
      _position = null;
      return;
    }
    final int firstColumn = anchor.firstColumn;
    if (_sessionPosition != null &&
        _sessionPosition!.lineNumber != anchor.lineNumber) {
      _sessionPosition = null;
    }
    final int column = math.min(
      firstColumn,
      _sessionPosition?.column ?? _maxSafeInteger,
    );
    final InlineHintPosition position = InlineHintPosition(
      anchor.lineNumber,
      column,
    );
    _sessionPosition = position;
    _position = position;
    _hadPosition = true;
  }

  void _invokeTrigger() {
    final void Function()? callback = onTriggerExplicitly;
    if (callback == null || _requestingExplicitTrigger || _disposed) return;
    _requestingExplicitTrigger = true;
    try {
      callback();
    } finally {
      _requestingExplicitTrigger = false;
    }
  }

  /// The outer widget's autorun (`inlineCompletionsHintsWidget.ts:95-104`):
  /// re-runs for `position` / `lastTriggerKind` changes and calls
  /// `triggerExplicitly()` when the position is non-null and the kind is not
  /// [InlineCompletionTriggerKind.explicit].
  void _runAlwaysTriggerAutorun() {
    final InlineHintPosition? position = _position;
    if (position == null) {
      _lastAutoTriggerPosition = null;
      return;
    }
    final bool positionChanged =
        _lastAutoTriggerPosition == null ||
        _lastAutoTriggerPosition != position;
    final bool kindChanged = _lastAutoTriggerKind != _lastTriggerKind;
    if (!positionChanged && !kindChanged) return;
    _lastAutoTriggerPosition = position;
    _lastAutoTriggerKind = _lastTriggerKind;
    if (_lastTriggerKind != InlineCompletionTriggerKind.explicit) {
      _invokeTrigger();
    }
  }

  /// Commit a state change: run the two upstream trigger autoruns (always
  /// toolbar and hover render), close a dropdown whose toolbar disappeared,
  /// then notify.
  void _commit() {
    if (_disposed) return;

    _runAlwaysTriggerAutorun();

    final bool hoverVisible = hoverToolbarVisible;
    final bool hoverBecameVisible = hoverVisible && !_hoverToolbarVisibleLast;
    _hoverToolbarVisibleLast = hoverVisible;
    if (hoverBecameVisible) {
      // `renderHoverParts` calls `model.triggerExplicitly()` for every
      // rendered hover, regardless of `lastTriggerKind`.
      _invokeTrigger();
    }

    if (!toolbarVisible && _dropDownVisible) _dropDownVisible = false;
    notifyListeners();
  }

  /// `editor.inlineSuggest.showToolbar` changes (upstream
  /// `observableFromEvent(onDidChangeConfiguration)`).
  ///
  /// Switching away from `always` resets `position` / `sessionPosition` and
  /// the `hadPosition` cache, like the `alwaysShowToolbar` branch of the
  /// position derived and the re-created `hadPosition` derived.
  void updateShowToolbar(MonacoInlineSuggestShowToolbar value) {
    if (_showToolbar == value) return;
    _showToolbar = value;
    if (value != MonacoInlineSuggestShowToolbar.always) {
      _hadPosition = false;
      _lastAutoTriggerPosition = null;
      _lastAutoTriggerKind = null;
    }
    _recomputePosition();
    _commit();
  }

  /// Updates the ghost text anchor; null when there is no ghost text or the
  /// ghost text has no parts (`primaryGhostText.parts.length === 0`).
  void updateGhostText(InlineGhostTextHintAnchor? anchor) {
    if (_ghostTextAnchor == anchor) return;
    _ghostTextAnchor = anchor;
    _recomputePosition();
    _commit();
  }

  /// Updates whether the pointer is over the ghost text
  /// (`InlineCompletionsController.shouldShowHoverAt(range)`), i.e. whether
  /// the `onHover` hover participant would render the toolbar.
  void updateHover(bool hoveringGhostText) {
    if (_hoveringGhostText == hoveringGhostText) return;
    _hoveringGhostText = hoveringGhostText;
    _commit();
  }

  /// Updates the trigger kind / candidate count / selected index:
  ///
  ///   * `lastTriggerKind` — `model.lastTriggerKind`; null resets to "no
  ///     inline completion state" (count undefined);
  ///   * `itemCount` — `inlineCompletionItems.length` (the visible
  ///     candidates — pass `inlineCompletionVisibleItems(...).length`, see
  ///     [suggestionItemCount]);
  ///   * `selectedIndex` — `selectedInlineCompletionIndex` (0-based).
  ///
  /// Runs the two 100 ms timers exactly like the counts autorun
  /// (`inlineCompletionsHintsWidget.ts:263-281`).
  void updateCompletions({
    required InlineCompletionTriggerKind? lastTriggerKind,
    required int itemCount,
    required int selectedIndex,
  }) {
    final int safeIndex = selectedIndex < 0 ? 0 : selectedIndex;
    if (_lastTriggerKind == lastTriggerKind &&
        _suggestionItemCount == itemCount &&
        _selectedSuggestionIndex == safeIndex) {
      return;
    }
    _lastTriggerKind = lastTriggerKind;
    _suggestionItemCount = itemCount < 0 ? 0 : itemCount;
    _selectedSuggestionIndex = safeIndex;
    _applyCounts();
    _commit();
  }

  /// The counts autorun:
  ///
  /// ```ts
  /// const suggestionCount = this._suggestionCount.read(reader);
  /// const currentSuggestionIdx = this._currentSuggestionIdx.read(reader);
  /// if (suggestionCount !== undefined) {
  ///     this.clearAvailableSuggestionCountLabelDebounced.cancel();
  ///     this.availableSuggestionCountAction.label = `${currentSuggestionIdx + 1}/${suggestionCount}`;
  /// } else {
  ///     this.clearAvailableSuggestionCountLabelDebounced.schedule();
  /// }
  /// if (suggestionCount !== undefined && suggestionCount > 1) {
  ///     this.disableButtonsDebounced.cancel();
  ///     this.previousAction.enabled = this.nextAction.enabled = true;
  /// } else {
  ///     this.disableButtonsDebounced.schedule();
  /// }
  /// ```
  void _applyCounts() {
    _clearLabelTimer?.cancel();
    _clearLabelTimer = null;
    _disableButtonsTimer?.cancel();
    _disableButtonsTimer = null;

    final int? count = suggestionCount;
    if (count != null) {
      _availableSuggestionCountLabel = '${_selectedSuggestionIndex + 1}/$count';
    } else {
      _clearLabelTimer = Timer(countLabelClearDelay, () {
        _clearLabelTimer = null;
        if (_disposed) return;
        if (_availableSuggestionCountLabel.isEmpty) return;
        _availableSuggestionCountLabel = '';
        notifyListeners();
      });
    }

    if (count != null && count > 1) {
      _previousActionEnabled = true;
      _nextActionEnabled = true;
    } else {
      _disableButtonsTimer = Timer(buttonDisableDelay, () {
        _disableButtonsTimer = null;
        if (_disposed) return;
        if (!_previousActionEnabled && !_nextActionEnabled) return;
        _previousActionEnabled = false;
        _nextActionEnabled = false;
        notifyListeners();
      });
    }
  }

  /// `model.warning` changes. Calls [onRelayout] after the change (upstream
  /// warning autorun).
  void updateWarning(InlineCompletionWarning? warning) {
    if (_warning == warning) return;
    _warning = warning;
    notifyListeners();
    onRelayout?.call();
  }

  /// `model.activeCommands` changes (`InlineCompletionCommand[]`).
  void updateExtraCommands(List<InlineCompletionCommand> commands) {
    if (listEquals(_extraCommands, commands)) return;
    _extraCommands = List<InlineCompletionCommand>.unmodifiable(commands);
    _commit();
  }

  /// Feeds the two provider-derived toolbar values for one selected
  /// completion in a single host sync:
  ///
  /// ```ts
  /// public readonly warning = derived(this, reader => {
  ///     return this.inlineCompletionState.read(reader)?.inlineSuggestion?.warning;
  /// });
  /// public readonly activeCommands = derivedOpts({ owner: this, equalsFn: arrayEqualsC() },
  ///     r => this.selectedInlineCompletion.read(r)?.source.inlineSuggestions.commands ?? []
  /// );
  /// ```
  ///
  /// [item] is the selected [MonacoInlineCompletion]; its [MonacoInlineCompletion.warning]
  /// becomes [warning]. [listCommands] is the source list's
  /// [InlineCompletionList.commands] — upstream reads `commands` from the
  /// *list*, not from the item — and becomes [extraCommands]. A null [item]
  /// clears both (`selectedInlineCompletion?.source... ?? []` and
  /// `inlineSuggestion?.warning` → undefined). `onRelayout` fires when the
  /// warning changes (via [updateWarning]).
  void updateSelectionDetails({
    required MonacoInlineCompletion? item,
    List<InlineCompletionCommand> listCommands =
        const <InlineCompletionCommand>[],
  }) {
    updateWarning(item?.warning);
    updateExtraCommands(
      item == null
          ? const <InlineCompletionCommand>[]
          : List<InlineCompletionCommand>.unmodifiable(listCommands),
    );
  }

  /// Replaces the legacy `MenuId.InlineCompletionsActions` actions (host
  /// supplied; none upstream today).
  void updateLegacyMenuActions(List<InlineSuggestHintAction> actions) {
    if (listEquals(_legacyMenuActions, actions)) return;
    _legacyMenuActions = List<InlineSuggestHintAction>.unmodifiable(actions);
    _commit();
  }

  /// Mirrors the toolbar's `onDidChangeDropdownVisibility` into
  /// [dropDownVisible] (upstream writes the static
  /// `InlineSuggestionHintsContentWidget._dropDownVisible`).
  void setDropDownVisible(bool visible) {
    if (_dropDownVisible == visible) return;
    _dropDownVisible = visible;
    notifyListeners();
  }

  /// `ToggleAlwaysShowInlineSuggestionToolbar.run`
  /// (`controller/commands.ts:389-394`):
  ///
  /// ```ts
  /// const currentValue = configService.getValue<'always' | 'onHover'>('editor.inlineSuggest.showToolbar');
  /// const newValue = currentValue === 'always' ? 'onHover' : 'always';
  /// configService.updateValue('editor.inlineSuggest.showToolbar', newValue);
  /// ```
  ///
  /// Convenience for the host's command handler; using `'never'` also flips
  /// to `'always'` upstream (only `'always'` maps back to `'onHover'`).
  void toggleAlwaysShowToolbar() {
    updateShowToolbar(
      _showToolbar == MonacoInlineSuggestShowToolbar.always
          ? MonacoInlineSuggestShowToolbar.onHover
          : MonacoInlineSuggestShowToolbar.always,
    );
  }

  /// Executes [commandId] through [onExecuteCommand].
  void runCommand(String commandId, [List<Object?> arguments = const <Object?>[]]) {
    final InlineSuggestHintsCommandHandler? handler = onExecuteCommand;
    if (handler == null) return;
    final FutureOr<void> result = handler(commandId, arguments);
    if (result is Future<void>) unawaited(result);
  }

  /// Runs [action] (tapping a toolbar or dropdown entry): disabled actions
  /// and separators are ignored; an open dropdown closes first (upstream
  /// context menus close on run). Then executes the action id with its
  /// arguments through [onExecuteCommand].
  void runAction(InlineSuggestHintAction action) {
    if (action.isSeparator || !action.enabled) return;
    if (_dropDownVisible) {
      _dropDownVisible = false;
      notifyListeners();
    }
    runCommand(action.id, action.arguments);
  }

  @override
  void dispose() {
    _disposed = true;
    _clearLabelTimer?.cancel();
    _clearLabelTimer = null;
    _disableButtonsTimer?.cancel();
    _disableButtonsTimer = null;
    super.dispose();
  }
}
