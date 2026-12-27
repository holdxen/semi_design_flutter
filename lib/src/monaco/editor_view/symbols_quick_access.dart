// Symbols quick access ("Go to Symbol in Workspace", prefix `#`).
//
// Port of VS Code (commit bfbf12b35b9):
//  * `src/vs/workbench/contrib/search/browser/symbolsQuickAccess.ts`
//    (`SymbolsQuickAccessProvider`: `PREFIX`, `TYPING_SEARCH_DELAY`,
//    `TREAT_AS_GLOBAL_SYMBOL_TYPES`, `defaultFilterValue`, `getSymbolPicks`,
//    `doGetSymbolPicks` and `openSymbol`);
//  * `src/vs/workbench/contrib/search/browser/searchQuickAccess.contribution.ts`
//    (registration: prefix `#`, placeholder "Type the name of a symbol to
//    open.", context key `inWorkspaceSymbolsPicker`, help entry "Go to Symbol
//    in Workspace" / command `workbench.action.showAllSymbols`);
//  * `src/vs/platform/quickinput/browser/pickerQuickAccess.ts` (the
//    `PickerQuickAccessProvider` contract this provider relies on:
//    `canAcceptInBackground`, the no-results pick when the trimmed filter is
//    non-empty, `TriggerAction.CLOSE_PICKER` for the row's side button, and
//    the `accept` / `attach` / `trigger` per-item callbacks);
//  * `src/vs/base/common/fuzzyScorer.ts` (`prepareQuery` / `pieceToQuery` and
//    the two-part query split: the first whitespace piece scores the symbol
//    label, all remaining pieces score the container label; a full-query
//    label match consumes the query and skips the container query).
//
// The port has no workbench quick-input service, editor service, group
// service or opener service, and `SemiCodeEditor` owns the quick-access
// overlay (`commands/quick_access.dart` only holds provider descriptors).
// This file therefore ports the provider as a pure model/controller:
//  * [SymbolsQuickAccessProvider] turns workspace-symbol results into
//    [SymbolsQuickAccessPick]s (label/description/highlights/strikethrough/
//    icon/side button/score/sorting) and turns an accept or side-button
//    trigger into a host-executable [SymbolsQuickAccessOpenRequest]
//    (to-side/pinned/preserve-focus/collapsed-start-selection, or "open this
//    http(s) uri with the opener service");
//  * [SymbolsQuickAccessController] is the picker state a host can render
//    (visible/filter/busy/picks/activePick): filtering cancels the previous
//    query, ignores stale results and applies the no-results pick.
// The host wiring lives in `semi_code_editor.dart`: the `#` provider
// descriptor (`commands/quick_access.dart` `symbolsQuickAccessProvider`:
// prefix `#`, description "转到工作区中的符号…", command
// `workbench.action.showAllSymbols`, context key `inWorkspaceSymbolsPicker`)
// in the registry the mounted editor resolves through, the
// `workbench.action.showAllSymbols` command (`CtrlCmd+T`, palette row, `?`
// help row, typed `#query`), the quick-access overlay prefilled with
// `defaultFilterValue`, the text after `#` fed to
// [SymbolsQuickAccessController.setFilter], [SymbolsQuickAccessPick] rows
// (label/description/highlights/strikethrough/icon/buttons) and the returned
// [SymbolsQuickAccessOpenRequest] executed through the host's
// `onOpenLocation` / `onOpenLocationToSide` / `onOpenLink` hooks (it
// replaced the port's older ad-hoc `Ctrl+T` workspace query bar).
//
// Documented deviations / approximations:
//  * Fuzzy scores use the port's `quickOutlineMatchScore` (DP subsequence
//    scorer, same engine as the `@` goto-symbol picker) instead of
//    upstream's exact `fuzzyScore` weights; scores are only comparable for
//    ordering, like the rest of the port. An empty normalized pattern yields
//    NO_SCORE (so a filter made only of stripped characters, e.g. `*`, has no
//    picks), matching upstream `scoreFuzzy2` -> `fuzzyScore('') === undefined`.
//    Highlight matches are the greedy subsequence ranges of the normalized
//    pattern (contiguous positions merged), not the DP alignment.
//  * `prepareQuery`'s platform path-separator normalization is not modelled
//    (matching never depends on separators here); quotes, wildcards (`*`),
//    the ellipsis and whitespace are stripped from the normalized form, and
//    a trailing `#` (when not the only character) is removed, exactly like
//    upstream `normalizeQuery`.
//  * The typing search delay is a `Future.delayed` timer guarded by a
//    generation counter: a trigger superseded before its timer fires resolves
//    to no picks instead of upstream's shared Delayer future (the controller
//    ignores stale results either way). `options.delayMs: 0` runs immediately.
//  * `getWorkspaceSymbols` upstream asks the global `WorkspaceSymbolProvider
//    Registry.all()` (no selectors). The port's [WorkspaceSymbolService] is a
//    language-scoped `LanguageFeatureRegistry`, so the provider takes a
//    [SymbolsQuickAccessWorkspaceQuery] callback;
//    [SymbolsQuickAccessProvider.fromService] is the convenience for the
//    active editor and asks **every** registered provider through
//    `service.provideAllWorkspaceSymbols(query:, token:)` (the upstream
//    query; wave160 closed the earlier language-scoped deviation). The active
//    editor only supplies `defaultFilterValue`.
//  * `labelService.getUriLabel(uri, {relative: true})` is a host callback
//    ([SymbolsQuickAccessUriLabel]); the default is the port's `uriPath(uri)`
//    (no workspace-root-relative shortening).
//  * `IChatWidgetService` has no port counterpart: an `attach` with Shift
//    therefore falls back to the accept/open behaviour, exactly like upstream
//    when there is no last-focused chat widget.
//  * Workbench settings are read from `MonacoEditorOptions.extraOptions`
//    (`workbench.editor.enablePreview`, `enablePreviewFromQuickOpen`,
//    `openSideBySideDirection`); `editorGroupService.supportsSplitting`
//    becomes [SymbolsQuickAccessConfiguration.supportsSplitting] (default
//    true, so the side button is present; the host can disable it).
//    Everything about the editor group itself (opening the editor, focusing
//    it, the opener service, side-by-side direction layout) is the host's
//    job when it executes [SymbolsQuickAccessOpenRequest].

import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../commands/quick_access.dart' show localeCompare;
import '../controller/monaco_editor_controller.dart';
import '../find/find_start.dart' show getSelectionSearchString;
import '../language/document_symbol.dart'
    show documentSymbolTagDeprecated, symbolKindIconName;
import '../language/fuzzy_match.dart' show quickOutlineMatchScore;
import '../language/language_features.dart';
import '../language/references_model.dart' show uriPath;
import '../language/workspace_symbol.dart';
import '../textbuffer/range.dart';

/// `SymbolsQuickAccessProvider.PREFIX` (`symbolsQuickAccess.ts:44`).
const String symbolsQuickAccessPrefix = '#';

/// `SymbolsQuickAccessProvider.TYPING_SEARCH_DELAY` (`symbolsQuickAccess.ts:46`).
const int symbolsQuickAccessTypingSearchDelayMs = 200;

/// `symbolsQuickAccessPlaceholder` (`searchQuickAccess.contribution.ts:50`).
const String symbolsQuickAccessPlaceholder =
    'Type the name of a symbol to open.';

/// `symbolsQuickAccess` help entry description
/// (`searchQuickAccess.contribution.ts:52`).
const String symbolsQuickAccessHelpDescription = 'Go to Symbol in Workspace';

/// `workbench.action.showAllSymbols` (`searchQuickAccess.contribution.ts:52`).
const String symbolsQuickAccessCommandId = 'workbench.action.showAllSymbols';

/// `inWorkspaceSymbolsPicker` (`searchQuickAccess.contribution.ts:51`).
const String symbolsQuickAccessContextKey = 'inWorkspaceSymbolsPicker';

/// `noSymbolResults` (`symbolsQuickAccess.ts:68`).
const String symbolsQuickAccessNoResultsLabel = 'No matching workspace symbols';

/// zh-cn NLS text of `noSymbolResults`, rendered by the port's overlay (the
/// English literal above stays the upstream reference the model tests assert).
const String symbolsQuickAccessNoResultsLabelZh = '没有匹配的工作区符号';

/// `SymbolsQuickAccessProvider.TREAT_AS_GLOBAL_SYMBOL_TYPES`
/// (`symbolsQuickAccess.ts:48-56`): `Class`, `Enum`, `File`, `Interface`,
/// `Namespace`, `Package`, `Module`. The port stores kinds as lower-case LSP
/// names; [SymbolsQuickAccessProvider.treatsAsGlobal] compares normalized
/// keys (`enum-member` / `enumMember` etc. are not in the set).
const Set<String> symbolsQuickAccessGlobalSymbolKinds = <String>{
  'class',
  'enum',
  'file',
  'interface',
  'namespace',
  'package',
  'module',
};

/// Upstream `openSideBySideDirection` values (`workbench/common/editor.ts`).
const String symbolsQuickAccessSideBySideRight = 'right';
const String symbolsQuickAccessSideBySideDown = 'down';

/// Workbench editor settings `SymbolsQuickAccessProvider.configuration`
/// reads (`symbolsQuickAccess.ts:84-91`): `workbench.editor.enablePreview`,
/// `workbench.editor.enablePreviewFromQuickOpen` and
/// `workbench.editor.openSideBySideDirection`, plus the host's
/// `editorGroupService.supportsSplitting`.
///
/// Defaults are upstream's: `enablePreview: true`,
/// `enablePreviewFromQuickOpen: false` (`workbench.contribution.ts:354,359`),
/// `openSideBySideDirection: 'right'` (`:380`). [openEditorPinned] is
/// upstream's `!enablePreviewFromQuickOpen || !enablePreview` — with the
/// defaults a quick-open pick is pinned to the editor group.
class SymbolsQuickAccessConfiguration {
  const SymbolsQuickAccessConfiguration({
    this.enablePreview = true,
    this.enablePreviewFromQuickOpen = false,
    this.openSideBySideDirection = symbolsQuickAccessSideBySideRight,
    this.supportsSplitting = true,
  });

  /// Reads the three `workbench.editor.*` keys from `MonacoEditorOptions
  /// .extraOptions`. A missing or non-boolean `enablePreview` stays true, a
  /// missing or non-boolean `enablePreviewFromQuickOpen` stays false, and a
  /// missing/unknown side-by-side direction stays `right` (upstream enum).
  factory SymbolsQuickAccessConfiguration.fromExtraOptions(
    Map<String, Object?> extraOptions, {
    bool supportsSplitting = true,
  }) {
    final Object? enablePreview =
        extraOptions['workbench.editor.enablePreview'];
    final Object? enablePreviewFromQuickOpen =
        extraOptions['workbench.editor.enablePreviewFromQuickOpen'];
    final Object? direction =
        extraOptions['workbench.editor.openSideBySideDirection'];
    return SymbolsQuickAccessConfiguration(
      enablePreview: enablePreview is bool ? enablePreview : true,
      enablePreviewFromQuickOpen: enablePreviewFromQuickOpen is bool
          ? enablePreviewFromQuickOpen
          : false,
      openSideBySideDirection: direction == symbolsQuickAccessSideBySideDown
          ? symbolsQuickAccessSideBySideDown
          : symbolsQuickAccessSideBySideRight,
      supportsSplitting: supportsSplitting,
    );
  }

  final bool enablePreview;
  final bool enablePreviewFromQuickOpen;
  final String openSideBySideDirection;

  /// `editorGroupService.supportsSplitting` (`symbolsQuickAccess.ts:196`):
  /// whether the row side button and `side` accept paths are available.
  final bool supportsSplitting;

  /// `this.configuration.openEditorPinned` (`symbolsQuickAccess.ts:90`).
  bool get openEditorPinned => !enablePreviewFromQuickOpen || !enablePreview;

  @override
  bool operator ==(Object other) =>
      other is SymbolsQuickAccessConfiguration &&
      other.enablePreview == enablePreview &&
      other.enablePreviewFromQuickOpen == enablePreviewFromQuickOpen &&
      other.openSideBySideDirection == openSideBySideDirection &&
      other.supportsSplitting == supportsSplitting;

  @override
  int get hashCode => Object.hash(
    enablePreview,
    enablePreviewFromQuickOpen,
    openSideBySideDirection,
    supportsSplitting,
  );
}

/// `IKeyMods` (`platform/quickinput/common/quickInput.ts`): the modifier keys
/// held when a pick is accepted / formatted in the picker.
class SymbolsQuickAccessKeyMods {
  const SymbolsQuickAccessKeyMods({
    this.ctrlCmd = false,
    this.alt = false,
    this.shift = false,
  });

  final bool ctrlCmd;
  final bool alt;
  final bool shift;

  bool get isModified => ctrlCmd || alt || shift;

  @override
  bool operator ==(Object other) =>
      other is SymbolsQuickAccessKeyMods &&
      other.ctrlCmd == ctrlCmd &&
      other.alt == alt &&
      other.shift == shift;

  @override
  int get hashCode => Object.hash(ctrlCmd, alt, shift);

  @override
  String toString() =>
      'SymbolsQuickAccessKeyMods(ctrlCmd: $ctrlCmd, alt: $alt, shift: $shift)';
}

/// `IMatch` (`base/common/filters.ts`): a highlighted range inside a label /
/// description. [end] is exclusive.
class SymbolsQuickAccessMatch {
  const SymbolsQuickAccessMatch(this.start, this.end);

  final int start;
  final int end;

  @override
  bool operator ==(Object other) =>
      other is SymbolsQuickAccessMatch &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => '[$start, $end)';
}

/// The `highlights` of a symbol pick (`ISymbolQuickPickItem.highlights`):
/// label matches from the symbol query and description matches from the
/// container query. Null when the symbol is deprecated (upstream sets
/// `highlights: deprecated ? undefined : {...}`).
class SymbolsQuickAccessHighlights {
  const SymbolsQuickAccessHighlights({this.label, this.description});

  /// Matches inside [SymbolsQuickAccessPick.label] (null when a full-query
  /// match consumed the query or no symbol query was scored).
  final List<SymbolsQuickAccessMatch>? label;

  /// Matches inside [SymbolsQuickAccessPick.description] (null when the
  /// container query was skipped or not scored).
  final List<SymbolsQuickAccessMatch>? description;
}

/// `IQuickInputButton` (`platform/quickinput/common/quickInput.ts`): the row's
/// open-to-side button (`symbolsQuickAccess.ts:196-203`).
class SymbolsQuickAccessButton {
  const SymbolsQuickAccessButton({
    required this.iconId,
    required this.iconClass,
    required this.tooltip,
  });

  /// Codicon id (`split-horizontal` / `split-vertical`).
  final String iconId;

  /// `ThemeIcon.asClassName(icon)`: `codicon codicon-split-horizontal`.
  final String iconClass;

  /// `Open to the Side` / `Open to the Bottom` (`symbolsQuickAccess.ts:200-201`).
  final String tooltip;
}

/// One row returned by the provider: upstream `ISymbolQuickPickItem`
/// (`{ symbol, resource, score, iconClass, label, ariaLabel, highlights,
/// description, strikethrough, buttons, trigger, accept, attach }`) projected
/// to data the host renders.
///
/// The no-results row (`PickerQuickAccessProvider.options.noResultsPick`) is
/// modelled as a pick with `symbol == null` / `provider == null`
/// (`isNoResults`): its [label] is [symbolsQuickAccessNoResultsLabel] and it
/// has no accept/trigger behaviour.
class SymbolsQuickAccessPick {
  const SymbolsQuickAccessPick({
    required this.symbol,
    required this.provider,
    required this.label,
    this.resource,
    this.score,
    this.iconId,
    this.iconClass,
    this.ariaLabel,
    this.highlights,
    this.description,
    this.strikethrough = false,
    this.buttons,
  }) : isNoResults = false;

  /// `noResultsPick: { label: localize('noSymbolResults', ...) }`.
  const SymbolsQuickAccessPick.noResults({
    this.label = symbolsQuickAccessNoResultsLabel,
  }) : symbol = null,
       provider = null,
       resource = null,
       score = null,
       iconId = null,
       iconClass = null,
       ariaLabel = null,
       highlights = null,
       description = null,
       strikethrough = false,
       buttons = null,
       isNoResults = true;

  /// The workspace symbol (upstream `symbol`); null for the no-results row.
  final WorkspaceSymbol? symbol;

  /// The provider that produced [symbol] (upstream `provider`, needed for
  /// `resolveWorkspaceSymbol` on accept); null for the no-results row.
  final WorkspaceSymbolProvider? provider;

  /// `resource: symbol.location.uri` (`IQuickPickItemWithResource`).
  final String? resource;

  /// `score: symbolScore` (null when no query scored the label).
  final num? score;

  /// `SymbolKinds.toIcon(symbol.kind).id` (fallback `symbol-property` for an
  /// unknown kind, mirroring `SymbolKinds.toIcon`'s fallback).
  final String? iconId;

  /// `ThemeIcon.asClassName(SymbolKinds.toIcon(symbol.kind))`.
  final String? iconClass;

  /// The row label; `symbol.name` for symbol picks.
  final String label;

  /// `ariaLabel: symbolLabel` for symbol picks.
  final String? ariaLabel;

  /// `highlights` (label/description matches); null for deprecated symbols
  /// and for the no-results row.
  final SymbolsQuickAccessHighlights? highlights;

  /// `description: containerLabel` — `containerName • relativePath` when the
  /// symbol has a container name, else the relative path; null when the
  /// location has no uri or the no-results row.
  final String? description;

  /// `strikethrough: deprecated`: true when [symbol] carries
  /// [documentSymbolTagDeprecated].
  final bool strikethrough;

  /// The row's buttons; null when the host cannot split
  /// (`supportsSplitting == false`) or for the no-results row.
  final List<SymbolsQuickAccessButton>? buttons;

  /// Whether this is the `PickerQuickAccessProvider` no-results pick.
  final bool isNoResults;
}

/// What the host does after a pick-button `trigger`
/// (`TriggerAction` in `pickerQuickAccess.ts`). `SymbolsQuickAccessProvider`
/// only ever returns [closePicker] for its side button; the full enum is
/// kept so a host can map it directly.
enum SymbolsQuickAccessTriggerAction {
  noAction,
  closePicker,
  refreshPicker,
  removeItem,
}

/// The outcome of clicking a pick's button: the
/// [SymbolsQuickAccessTriggerAction] the picker should apply (the side
/// button's `trigger` returns `TriggerAction.CLOSE_PICKER`) plus the host
/// request the trigger opened.
class SymbolsQuickAccessTriggerResult {
  const SymbolsQuickAccessTriggerResult({required this.action, this.request});

  final SymbolsQuickAccessTriggerAction action;
  final SymbolsQuickAccessOpenRequest? request;
}

/// What the host should do to open a symbol picked from the `#` picker.
///
/// Upstream `SymbolsQuickAccessProvider.openSymbol` (`symbolsQuickAccess.ts:
/// 250-286`) has three outcomes, modelled here instead of calling the editor
/// / opener services:
///  * `uri` is `http`/`https` → [openWithOpener] (`openerService.open(uri,
///    { fromUserGesture: true, allowContributedOpeners: true })`);
///  * otherwise the editor is opened with `resource: uri`,
///    `options.preserveFocus`, `options.pinned`, `options.selection` and
///    either `SIDE_GROUP` ([toSide]) or `ACTIVE_GROUP`;
///  * [symbol] is the resolved symbol when the producing provider implements
///    `resolveWorkspaceSymbol` (upstream `resolveWorkspaceSymbol(...) ||
///    symbol`).
class SymbolsQuickAccessOpenRequest {
  const SymbolsQuickAccessOpenRequest({
    required this.symbol,
    required this.uri,
    required this.openWithOpener,
    required this.toSide,
    required this.pinned,
    required this.preserveFocus,
    required this.selection,
    required this.sideDirection,
  });

  /// The symbol to open (resolved when the provider supports resolve).
  final WorkspaceSymbol symbol;

  /// `symbolToOpen.location.uri`.
  final String? uri;

  /// Upstream's `Schemas.http || Schemas.https` opener branch.
  final bool openWithOpener;

  /// Open in `SIDE_GROUP`: `supportsSplitting && (keyMods.alt ||
  /// (openEditorPinned && keyMods.ctrlCmd) || forceOpenSideBySide)`.
  final bool toSide;

  /// `options.pinned: keyMods.ctrlCmd || forcePinned || openEditorPinned`.
  final bool pinned;

  /// `options.preserveFocus` (accept in background).
  final bool preserveFocus;

  /// `options.selection: Range.collapseToStart(symbolToOpen.location.range)`,
  /// or null when the symbol has no range (uri-only LSP location) or opens
  /// with the opener service.
  final Range? selection;

  /// The configured `workbench.editor.openSideBySideDirection` (`right` /
  /// `down`), for a host that lays out the side group.
  final String sideDirection;
}

/// `getWorkspaceSymbols` as a host callback (see the file header): returns
/// the symbol items (symbol + producing provider) for a query. May throw —
/// upstream `getWorkspaceSymbols` isolates provider failures, so a host using
/// [WorkspaceSymbolService.provideWorkspaceSymbols] already gets that.
typedef SymbolsQuickAccessWorkspaceQuery =
    Future<List<WorkspaceSymbolItem>> Function(
      String query,
      CancellationToken token,
    );

/// `ILabelService.getUriLabel(uri, {relative: true})` as a host callback.
typedef SymbolsQuickAccessUriLabel = String Function(String uri);

/// Default relative label: the uri path (`uriPath`). Upstream's label service
/// makes it relative to the workspace root; the port has no workspace root.
String symbolsQuickAccessDefaultUriLabel(String uri) => uriPath(uri);

/// `getSelectionSearchString(editor) ?? undefined` — the provider's
/// `defaultFilterValue` (`symbolsQuickAccess.ts:59-68`): the focused editor's
/// current selection (single line, below `SEARCH_STRING_MAX_LENGTH`), or the
/// word at a collapsed caret. Returns null when there is no editor or nothing
/// should seed the picker.
String? symbolsQuickAccessDefaultFilterValue(MonacoEditorController? editor) {
  if (editor == null) return null;
  return getSelectionSearchString(editor);
}

/// `options: { skipLocal?: boolean; skipSorting?: boolean; delay?: number }`
/// of `SymbolsQuickAccessProvider.getSymbolPicks` (`symbolsQuickAccess.ts:100`).
class SymbolsQuickAccessQueryOptions {
  const SymbolsQuickAccessQueryOptions({
    this.skipLocal = false,
    this.skipSorting = false,
    this.delayMs,
  });

  /// Skip symbols that have a container and are not in
  /// [symbolsQuickAccessGlobalSymbolKinds] (`symbolsQuickAccess.ts:136-140`).
  final bool skipLocal;

  /// Do not sort the picks (`compareSymbols`); provider order is kept.
  final bool skipSorting;

  /// Overrides the provider's [SymbolsQuickAccessProvider.typingSearchDelayMs]
  /// (`drive with 0` for a synchronous test; upstream passes `options?.delay`
  /// to `delayer.trigger`).
  final int? delayMs;
}

/// A prepared query piece (`IPreparedQueryPiece`): the original filter text,
/// its normalized form (quotes/wildcards/ellipsis/whitespace stripped, a
/// trailing `#` dropped when not the only character) and the lower-cased
/// normalized form.
class _PreparedQueryPiece {
  const _PreparedQueryPiece({
    required this.original,
    required this.normalized,
    required this.normalizedLowercase,
  });

  final String original;
  final String normalized;
  final String normalizedLowercase;
}

/// A prepared query (`IPreparedQuery`): [values] is non-null only when the
/// original contained a space and at least two pieces survived normalization.
class _PreparedQuery extends _PreparedQueryPiece {
  const _PreparedQuery({
    required super.original,
    required super.normalized,
    required super.normalizedLowercase,
    this.values,
  });

  final List<_PreparedQueryPiece>? values;
}

String _normalizeQuery(String original) {
  // `pathNormalized.replace(/[\*\u2026\s"]/g, '').replace(/(?<=.)#$/, '')`.
  String normalized = original.replaceAll(RegExp(r'[\*\u2026\s"]'), '');
  if (normalized.length > 1 && normalized.endsWith('#')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  return normalized;
}

_PreparedQueryPiece _prepareQueryPiece(String original) => _PreparedQueryPiece(
  original: original,
  normalized: _normalizeQuery(original),
  normalizedLowercase: _normalizeQuery(original).toLowerCase(),
);

/// `prepareQuery(original)` (`fuzzyScorer.ts:878-904`): whitespace of any kind
/// (not just the single space used for splitting) is stripped from
/// `normalized`; `values` is built from `original.split(' ')` pieces whose
/// normalized form is non-empty.
_PreparedQuery _prepareQuery(String original) {
  final String normalized = _normalizeQuery(original);
  final List<String> originalSplit = original.split(' ');
  List<_PreparedQueryPiece>? values;
  if (originalSplit.length > 1) {
    for (final String piece in originalSplit) {
      final _PreparedQueryPiece prepared = _prepareQueryPiece(piece);
      if (prepared.normalized.isNotEmpty) {
        (values ??= <_PreparedQueryPiece>[]).add(prepared);
      }
    }
  }
  return _PreparedQuery(
    original: original,
    normalized: normalized,
    normalizedLowercase: normalized.toLowerCase(),
    values: values,
  );
}

/// `pieceToQuery(piece)` (`fuzzyScorer.ts:943-951`) = `prepareQuery(piece
/// .original)`: the normalized form of an already-prepared piece is
/// re-derived from its original text (their normalized forms agree).
_PreparedQuery _pieceToQuery(_PreparedQueryPiece piece) =>
    _prepareQuery(piece.original);

/// `pieceToQuery(pieces)` (`fuzzyScorer.ts:943-951`): the pieces' originals
/// joined with a single space and prepared again.
_PreparedQuery _piecesToQuery(List<_PreparedQueryPiece> pieces) =>
    _prepareQuery(pieces.map((_PreparedQueryPiece p) => p.original).join(' '));

/// `scoreFuzzy2(target, queryPiece)`: returns the score or null (`NO_SCORE2`)
/// when the target does not match. The port's `quickOutlineMatchScore` is the
/// approximate engine; an empty normalized pattern is NO_SCORE, like upstream
/// `fuzzyScore('') === undefined` (`filters.ts:700-702`).
num? _scoreFuzzy2(String normalizedPattern, String target) {
  if (normalizedPattern.isEmpty) return null;
  return quickOutlineMatchScore(normalizedPattern, target);
}

/// Greedy subsequence highlight ranges for [normalizedPattern] in [candidate]
/// (case-insensitive, contiguous positions merged). Returns null when the
/// pattern does not match; [] for an empty pattern.
List<SymbolsQuickAccessMatch>? _matchesFor(
  String normalizedPattern,
  String candidate,
) {
  if (normalizedPattern.isEmpty) return const <SymbolsQuickAccessMatch>[];
  final String pattern = normalizedPattern.toLowerCase();
  final String target = candidate.toLowerCase();
  final List<int> positions = <int>[];
  int patternIndex = 0;
  for (int i = 0; i < target.length && patternIndex < pattern.length; i++) {
    if (target.codeUnitAt(i) == pattern.codeUnitAt(patternIndex)) {
      positions.add(i);
      patternIndex++;
    }
  }
  if (patternIndex < pattern.length) return null;
  final List<SymbolsQuickAccessMatch> matches = <SymbolsQuickAccessMatch>[];
  for (final int position in positions) {
    if (matches.isNotEmpty && matches.last.end == position) {
      matches[matches.length - 1] = SymbolsQuickAccessMatch(
        matches.last.start,
        position + 1,
      );
    } else {
      matches.add(SymbolsQuickAccessMatch(position, position + 1));
    }
  }
  return matches;
}

String _kindKey(String? kind) {
  if (kind == null) return '';
  return kind.trim().replaceAll('-', '').replaceAll('_', '').toLowerCase();
}

String? _schemeOf(String uri) {
  for (int i = 0; i < uri.length; i++) {
    final int code = uri.codeUnitAt(i);
    if (code == 0x3A /* ':' */ ) return i == 0 ? null : uri.substring(0, i);
    if (code == 0x2F /* '/' */ ) return null;
  }
  return null;
}

/// `SymbolsQuickAccessProvider.compareSymbols` (`symbolsQuickAccess.ts:288-313`):
/// score (descending when both have one), then lower-cased name
/// (`localeCompare`), then the kind icon id (`SymbolKinds.toIcon(kind).id`,
/// lower-cased compare). Equal names with intersecting ranges and equal icon
/// ids compare 0.
int compareSymbolsQuickAccessPicks(
  SymbolsQuickAccessPick symbolA,
  SymbolsQuickAccessPick symbolB,
) {
  final num? scoreA = symbolA.score;
  final num? scoreB = symbolB.score;
  if (scoreA != null && scoreB != null) {
    if (scoreA > scoreB) return -1;
    if (scoreA < scoreB) return 1;
  }
  final WorkspaceSymbol? a = symbolA.symbol;
  final WorkspaceSymbol? b = symbolB.symbol;
  if (a != null && b != null) {
    final int nameCompare = localeCompare(
      a.name.toLowerCase(),
      b.name.toLowerCase(),
    );
    if (nameCompare != 0) return nameCompare;
  }
  if (a != null && b != null) {
    final String iconA = symbolA.iconId ?? 'symbol-property';
    final String iconB = symbolB.iconId ?? 'symbol-property';
    return localeCompare(iconA, iconB);
  }
  return 0;
}

/// The `#` workspace-symbol picker provider: upstream
/// `SymbolsQuickAccessProvider` (`symbolsQuickAccess.ts`).
///
/// Use [getPicks] for the current typed filter (the text after `#`, already
/// trimmed by the picker; upstream `PickerQuickAccessProvider.provide` trims
/// `picker.value.substring(prefix.length)`), [acceptPick] for accepting a row,
/// [triggerPickButton] for the row's side button, and
/// [applyNoResultsPick] for the `PickerQuickAccessProvider.applyPicks`
/// no-results rule. [SymbolsQuickAccessController] wraps those for a host
/// that renders the picker list.
class SymbolsQuickAccessProvider {
  SymbolsQuickAccessProvider({
    required this.queryWorkspaceSymbols,
    this.configuration = const SymbolsQuickAccessConfiguration(),
    SymbolsQuickAccessUriLabel? uriLabel,
    this.typingSearchDelayMs = symbolsQuickAccessTypingSearchDelayMs,
    this.defaultFilterValueProvider,
  }) : uriLabel = uriLabel ?? symbolsQuickAccessDefaultUriLabel;

  /// Convenience for the port's [WorkspaceSymbolService]: the query is
  /// upstream's `getWorkspaceSymbols` — every registered provider, whatever
  /// language it was registered for (`service.provideAllWorkspaceSymbols`) —
  /// and each [WorkspaceSymbolItem] carries its cached provider wrapper (so
  /// `resolveWorkspaceSymbol` works on accept). [controller] is the active
  /// editor [defaultFilterValue] reads; it does not scope the query.
  factory SymbolsQuickAccessProvider.fromService({
    required WorkspaceSymbolService service,
    required MonacoEditorController controller,
    SymbolsQuickAccessConfiguration configuration =
        const SymbolsQuickAccessConfiguration(),
    SymbolsQuickAccessUriLabel? uriLabel,
    int typingSearchDelayMs = symbolsQuickAccessTypingSearchDelayMs,
    String? Function()? defaultFilterValue,
  }) => SymbolsQuickAccessProvider(
    queryWorkspaceSymbols: (String query, CancellationToken token) =>
        service.provideAllWorkspaceSymbols(query: query, token: token),
    configuration: configuration,
    uriLabel: uriLabel,
    typingSearchDelayMs: typingSearchDelayMs,
    defaultFilterValueProvider:
        defaultFilterValue ??
        () => symbolsQuickAccessDefaultFilterValue(controller),
  );

  static const String prefix = symbolsQuickAccessPrefix;
  static const int typingSearchDelay = symbolsQuickAccessTypingSearchDelayMs;
  static const String noResultsLabel = symbolsQuickAccessNoResultsLabel;
  static const String placeholder = symbolsQuickAccessPlaceholder;
  static const String helpDescription = symbolsQuickAccessHelpDescription;
  static const String commandId = symbolsQuickAccessCommandId;
  static const String contextKey = symbolsQuickAccessContextKey;

  /// `PickerQuickAccessProvider` option `canAcceptInBackground: true`
  /// (`symbolsQuickAccess.ts:60-68`): accepting with Ctrl/Cmd+Enter keeps the
  /// picker open and opens the target without stealing focus
  /// ([SymbolsQuickAccessProvider.acceptPick] `inBackground`).
  static const bool canAcceptInBackground = true;

  /// `PickerQuickAccessProvider` option `noResultsPick`
  /// (`symbolsQuickAccess.ts:66-68`).
  static const SymbolsQuickAccessPick noResultsPick =
      SymbolsQuickAccessPick.noResults();

  final SymbolsQuickAccessWorkspaceQuery queryWorkspaceSymbols;
  final SymbolsQuickAccessConfiguration configuration;
  final SymbolsQuickAccessUriLabel uriLabel;

  /// The host's `defaultFilterValue` source (focused editor → selection /
  /// word at caret); null when the host supplied none.
  final String? Function()? defaultFilterValueProvider;

  /// `SymbolsQuickAccessProvider`'s `TYPING_SEARCH_DELAY` (`200` ms).
  final int typingSearchDelayMs;

  /// `defaultFilterValue` (`symbolsQuickAccess.ts:59-68`): the focused
  /// editor's selection / word at the caret (port: [getSelectionSearchString]
  /// of the active editor supplied at construction; null when there is none
  /// or the host passed no provider).
  String? get defaultFilterValue => defaultFilterValueProvider?.call();

  int _generation = 0;

  /// `TREAT_AS_GLOBAL_SYMBOL_TYPES.has(kind)`: whether [kind] is one of the
  /// project-wide symbol kinds that stay in a `skipLocal` query.
  static bool treatsAsGlobal(String? kind) =>
      symbolsQuickAccessGlobalSymbolKinds.contains(_kindKey(kind));

  /// `getSymbolPicks(filter, options, token)`: waits the typing delay, then
  /// runs `doGetSymbolPicks(prepareQuery(filter), options, token)`.
  ///
  /// [filter] is the picker value after the `#` prefix, trimmed (upstream
  /// `PickerQuickAccessProvider`: `picker.value.substring(prefix.length)
  /// .trim()`); [options] carries `skipLocal` / `skipSorting` / `delayMs`.
  /// [token] can be cancelled by a newer keystroke; a cancelled request
  /// resolves to no picks. A trigger superseded before its delay elapses
  /// resolves to no picks (see the file header).
  Future<List<SymbolsQuickAccessPick>> getPicks(
    String filter, {
    SymbolsQuickAccessQueryOptions options =
        const SymbolsQuickAccessQueryOptions(),
    CancellationToken? token,
  }) async {
    final int generation = ++_generation;
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final int delayMs = options.delayMs ?? typingSearchDelayMs;
    if (delayMs > 0) {
      await Future<void>.delayed(Duration(milliseconds: delayMs));
      if (generation != _generation) return const <SymbolsQuickAccessPick>[];
    }
    if (effectiveToken.isCancelled) return const <SymbolsQuickAccessPick>[];
    final List<SymbolsQuickAccessPick> picks = await _doGetSymbolPicks(
      _prepareQuery(filter),
      options,
      effectiveToken,
    );
    if (effectiveToken.isCancelled) return const <SymbolsQuickAccessPick>[];
    return picks;
  }

  /// `doGetSymbolPicks(query, options, token)` (`symbolsQuickAccess.ts:119-235`).
  Future<List<SymbolsQuickAccessPick>> _doGetSymbolPicks(
    _PreparedQuery query,
    SymbolsQuickAccessQueryOptions? options,
    CancellationToken token,
  ) async {
    // Split between symbol and container query.
    _PreparedQuery symbolQuery;
    _PreparedQuery? containerQuery;
    if (query.values != null && query.values!.length > 1) {
      // symbol: only match on first part
      symbolQuery = _pieceToQuery(query.values!.first);
      // container: match on all but first parts
      containerQuery = _piecesToQuery(query.values!.skip(1).toList());
    } else {
      symbolQuery = query;
    }

    // Run the workspace symbol query (upstream: `getWorkspaceSymbols(
    // symbolQuery.original, token)`).
    final List<WorkspaceSymbolItem> workspaceSymbols =
        await queryWorkspaceSymbols(symbolQuery.original, token);
    if (token.isCancelled) return const <SymbolsQuickAccessPick>[];

    final List<SymbolsQuickAccessPick> symbolPicks = <SymbolsQuickAccessPick>[];
    final String openSideBySideDirection =
        configuration.openSideBySideDirection;

    for (final WorkspaceSymbolItem item in workspaceSymbols) {
      final WorkspaceSymbol symbol = item.symbol;
      final WorkspaceSymbolProvider provider = item.provider;
      final String? containerName = symbol.containerName;

      // Depending on the workspace symbols filter setting, skip over symbols
      // that:
      //  - do not have a container
      //  - and are not treated explicitly as global symbols (e.g. classes)
      if ((options?.skipLocal ?? false) &&
          !treatsAsGlobal(symbol.kind) &&
          containerName != null &&
          containerName.isNotEmpty) {
        continue;
      }

      final String symbolLabel = symbol.name;

      // Score by symbol label if searching.
      num? symbolScore;
      List<SymbolsQuickAccessMatch>? symbolMatches;
      bool skipContainerQuery = false;
      if (symbolQuery.original.isNotEmpty) {
        // First: try to score on the entire query, it is possible that the
        // symbol matches perfectly (e.g. searching for "change log" can be a
        // match on a markdown symbol "change log"). In that case we want to
        // skip the container query altogether.
        if (!identical(symbolQuery, query)) {
          final List<SymbolsQuickAccessMatch>? matches = _matchesFor(
            query.normalizedLowercase,
            symbolLabel,
          );
          final num? score = _scoreFuzzy2(query.normalized, symbolLabel);
          if (score != null) {
            symbolScore = score;
            symbolMatches = matches;
            skipContainerQuery = true; // since we consumed the query, skip any container matching
          }
        }

        // Otherwise: score on the symbol query and match on the container later.
        if (symbolScore == null) {
          final num? score = _scoreFuzzy2(symbolQuery.normalized, symbolLabel);
          if (score == null) continue;
          symbolScore = score;
          symbolMatches = _matchesFor(
            symbolQuery.normalizedLowercase,
            symbolLabel,
          );
        }
      }

      final String? symbolUri = symbol.location.uri;
      String? containerLabel;
      // Upstream `if (symbolUri)`: null and the empty string both skip the
      // container label.
      if (symbolUri != null && symbolUri.isNotEmpty) {
        final String containerPath = uriLabel(symbolUri);
        containerLabel = containerName != null && containerName.isNotEmpty
            ? '$containerName • $containerPath'
            : containerPath;
      }

      // Score by container if specified and searching.
      num? containerScore;
      List<SymbolsQuickAccessMatch>? containerMatches;
      if (!skipContainerQuery &&
          containerQuery != null &&
          containerQuery.original.isNotEmpty) {
        if (containerLabel != null) {
          containerScore = _scoreFuzzy2(
            containerQuery.normalized,
            containerLabel,
          );
          if (containerScore != null) {
            containerMatches = _matchesFor(
              containerQuery.normalizedLowercase,
              containerLabel,
            );
          }
        }
        if (containerScore == null) continue;
        if (symbolScore != null) {
          symbolScore += containerScore; // boost symbolScore by containerScore
        }
      }

      final bool deprecated = symbol.isDeprecated;
      final String iconId =
          symbolKindIconName(symbol.kind) ?? 'symbol-property';
      symbolPicks.add(
        SymbolsQuickAccessPick(
          symbol: symbol,
          provider: provider,
          resource: symbolUri,
          score: symbolScore,
          iconId: iconId,
          iconClass: 'codicon codicon-$iconId',
          label: symbolLabel,
          ariaLabel: symbolLabel,
          highlights: deprecated
              ? null
              : SymbolsQuickAccessHighlights(
                  label: symbolMatches,
                  description: containerMatches,
                ),
          description: containerLabel,
          strikethrough: deprecated,
          buttons: configuration.supportsSplitting
              ? <SymbolsQuickAccessButton>[
                  openSideBySideDirection == symbolsQuickAccessSideBySideRight
                      ? const SymbolsQuickAccessButton(
                          iconId: 'split-horizontal',
                          iconClass: 'codicon codicon-split-horizontal',
                          tooltip: 'Open to the Side',
                        )
                      : const SymbolsQuickAccessButton(
                          iconId: 'split-vertical',
                          iconClass: 'codicon codicon-split-vertical',
                          tooltip: 'Open to the Bottom',
                        ),
                ]
              : null,
        ),
      );
    }

    // Sort picks (unless disabled).
    if (!(options?.skipSorting ?? false)) {
      final List<int> order =
          List<int>.generate(symbolPicks.length, (int i) => i)..sort((
            int a,
            int b,
          ) {
            final int result = compareSymbolsQuickAccessPicks(
              symbolPicks[a],
              symbolPicks[b],
            );
            // Upstream `Array.prototype.sort` is stable; Dart's `List.sort` is
            // not, so keep the provider order for equal-comparing picks.
            return result != 0 ? result : a.compareTo(b);
          });
      final List<SymbolsQuickAccessPick> sorted = <SymbolsQuickAccessPick>[
        for (final int index in order) symbolPicks[index],
      ];
      return sorted;
    }
    return symbolPicks;
  }

  /// `PickerQuickAccessProvider.applyPicks`'s no-results rule: when the pick
  /// list is empty and the (trimmed) filter is non-empty — or the host hides
  /// the input (`hideInput`) — show the single [SymbolsQuickAccessPick
  /// .noResults] row. An empty filter with no picks stays empty (the picker
  /// shows nothing until the user types, upstream #172613).
  List<SymbolsQuickAccessPick> applyNoResultsPick(
    List<SymbolsQuickAccessPick> picks,
    String filter, {
    bool hideInput = false,
  }) {
    if (picks.isNotEmpty) return picks;
    if (filter.isNotEmpty || hideInput) {
      return <SymbolsQuickAccessPick>[noResultsPick];
    }
    return picks;
  }

  /// `PickerQuickAccessProvider.onDidAccept` → the pick's `accept`:
  /// `openSymbol(provider, symbol, token, { keyMods, preserveFocus:
  /// event.inBackground, forcePinned: event.inBackground })`.
  ///
  /// Returns the open request for the host to execute, or null for the
  /// no-results row / a cancelled resolve. Also backs an `attach` with Shift
  /// (the port has no chat widget; see the file header).
  Future<SymbolsQuickAccessOpenRequest?> acceptPick(
    SymbolsQuickAccessPick pick, {
    SymbolsQuickAccessKeyMods keyMods = const SymbolsQuickAccessKeyMods(),
    bool inBackground = false,
    CancellationToken? token,
  }) async {
    final WorkspaceSymbol? symbol = pick.symbol;
    final WorkspaceSymbolProvider? provider = pick.provider;
    if (symbol == null || provider == null) return null;
    return _openSymbol(
      provider,
      symbol,
      keyMods: keyMods,
      token: token,
      preserveFocus: inBackground,
      forcePinned: inBackground,
    );
  }

  /// `PickerQuickAccessProvider.onDidTriggerItemButton` → the pick's
  /// `trigger(buttonIndex, keyMods)`: calls `openSymbol(provider, symbol,
  /// token, { keyMods, forceOpenSideBySide: true })` and returns
  /// `TriggerAction.CLOSE_PICKER`. A button on the no-results row, an
  /// out-of-range index, or a pick without buttons does nothing
  /// (`NO_ACTION`, no request).
  Future<SymbolsQuickAccessTriggerResult> triggerPickButton(
    SymbolsQuickAccessPick pick,
    int buttonIndex, {
    SymbolsQuickAccessKeyMods keyMods = const SymbolsQuickAccessKeyMods(),
    CancellationToken? token,
  }) async {
    final List<SymbolsQuickAccessButton>? buttons = pick.buttons;
    final WorkspaceSymbol? symbol = pick.symbol;
    final WorkspaceSymbolProvider? provider = pick.provider;
    if (buttons == null ||
        symbol == null ||
        provider == null ||
        buttonIndex < 0 ||
        buttonIndex >= buttons.length) {
      return const SymbolsQuickAccessTriggerResult(
        action: SymbolsQuickAccessTriggerAction.noAction,
      );
    }
    final SymbolsQuickAccessOpenRequest? request = await _openSymbol(
      provider,
      symbol,
      keyMods: keyMods,
      token: token,
      forceOpenSideBySide: true,
    );
    return SymbolsQuickAccessTriggerResult(
      action: SymbolsQuickAccessTriggerAction.closePicker,
      request: request,
    );
  }

  /// `openSymbol(provider, symbol, token, options)` (`symbolsQuickAccess.ts:
  /// 250-286`) with the workbench services replaced by a
  /// [SymbolsQuickAccessOpenRequest].
  Future<SymbolsQuickAccessOpenRequest?> _openSymbol(
    WorkspaceSymbolProvider provider,
    WorkspaceSymbol symbol, {
    required SymbolsQuickAccessKeyMods keyMods,
    CancellationToken? token,
    bool forceOpenSideBySide = false,
    bool preserveFocus = false,
    bool forcePinned = false,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;

    // Resolve actual symbol to open for providers that can resolve.
    WorkspaceSymbol symbolToOpen = symbol;
    if (workspaceSymbolProviderCanResolve(provider)) {
      final WorkspaceSymbol? resolved =
          await (provider as WorkspaceSymbolResolveProvider)
              .resolveWorkspaceSymbol(symbol, effectiveToken);
      symbolToOpen = resolved ?? symbol;
      if (effectiveToken.isCancelled) return null;
    }

    final String? uri = symbolToOpen.location.uri;

    // Open HTTP(s) links with the opener service.
    final String? scheme = uri == null ? null : _schemeOf(uri);
    if (scheme == 'http' || scheme == 'https') {
      return SymbolsQuickAccessOpenRequest(
        symbol: symbolToOpen,
        uri: uri,
        openWithOpener: true,
        toSide: false,
        pinned: false,
        preserveFocus: preserveFocus,
        selection: null,
        sideDirection: configuration.openSideBySideDirection,
      );
    }

    // Otherwise open as editor.
    final bool openToSide =
        configuration.supportsSplitting &&
        (keyMods.alt ||
            (configuration.openEditorPinned && keyMods.ctrlCmd) ||
            forceOpenSideBySide);
    final bool pinned =
        keyMods.ctrlCmd || forcePinned || configuration.openEditorPinned;
    final Range? selection = symbolToOpen.hasRange
        ? Range.collapseToStart(symbolToOpen.location.range)
        : null;
    return SymbolsQuickAccessOpenRequest(
      symbol: symbolToOpen,
      uri: uri,
      openWithOpener: false,
      toSide: openToSide,
      pinned: pinned,
      preserveFocus: preserveFocus,
      selection: selection,
      sideDirection: configuration.openSideBySideDirection,
    );
  }
}

/// The picker state behind a `#` quick-access overlay: upstream
/// `PickerQuickAccessProvider.provide`'s `updatePickerItems` (value change →
/// cancel the previous picks query, busy while it runs, apply the picks /
/// no-results row) plus the accept and item-button-trigger paths.
///
/// This is the model half of the UI picker; the host (SemiCodeEditor's
/// quick-access overlay) renders the rows and executes the open requests:
/// it calls [show] when `#` is typed / the command runs, [setFilter] on every
/// text change with the text after `#`, renders [picks] and [activePick],
/// calls [acceptPick] / [triggerPickButton] on gestures, and [hide] on
/// Escape / prefix change.
class SymbolsQuickAccessController extends ChangeNotifier {
  SymbolsQuickAccessController({required this.provider});

  final SymbolsQuickAccessProvider provider;

  bool _visible = false;
  bool _busy = false;
  String _filter = '';
  List<SymbolsQuickAccessPick> _picks = const <SymbolsQuickAccessPick>[];
  SymbolsQuickAccessPick? _activePick;
  int _request = 0;
  CancellationTokenSource? _cancellation;
  bool _disposed = false;

  /// Whether the picker is shown.
  bool get visible => _visible;

  /// Upstream `picker.busy`: true while the delayed query runs.
  bool get busy => _busy;

  /// The filter text (the picker value after the `#` prefix, trimmed by the
  /// caller or here before querying).
  String get filter => _filter;

  /// The rows to render: the provider's picks, or the single no-results row
  /// when the non-empty filter matched nothing.
  List<SymbolsQuickAccessPick> get picks => _picks;

  /// The active row (upstream picker auto-selects the first item after
  /// `picker.items = ...`); null for an empty picker.
  SymbolsQuickAccessPick? get activePick => _activePick;

  String get prefix => SymbolsQuickAccessProvider.prefix;

  /// Shows the picker with [filter] (defaults to the provider's
  /// `defaultFilterValue`, i.e. the selection / word at the caret) and starts
  /// its query.
  void show({String? filter}) {
    _visible = true;
    final String next = filter ?? provider.defaultFilterValue ?? '';
    _filter = next;
    _picks = const <SymbolsQuickAccessPick>[];
    _activePick = null;
    _notify();
    unawaited(setFilter(next));
  }

  /// Handles a typed filter: resets the picks, cancels the previous query
  /// (upstream `picksCts?.dispose(true)`) and asks the provider for new picks.
  /// A stale response (a newer filter or [hide] happened meanwhile) is
  /// ignored. The filter is trimmed before querying, like
  /// `PickerQuickAccessProvider` (`picksFilter = picker.value.substring(prefix
  /// .length).trim()`).
  Future<void> setFilter(
    String filter, {
    SymbolsQuickAccessQueryOptions options =
        const SymbolsQuickAccessQueryOptions(),
  }) async {
    final String trimmed = filter.trim();
    _filter = trimmed;
    _cancellation?.cancel();
    final CancellationTokenSource cancellation = CancellationTokenSource();
    _cancellation = cancellation;
    final int request = ++_request;
    _busy = true;
    _picks = const <SymbolsQuickAccessPick>[];
    _activePick = null;
    _notify();

    List<SymbolsQuickAccessPick> result;
    try {
      result = await provider.getPicks(
        trimmed,
        options: options,
        token: cancellation.token,
      );
    } catch (_) {
      // A provider failure upstream surfaces through the picker's busy state
      // and yields no picks; keep the overlay usable.
      result = const <SymbolsQuickAccessPick>[];
    }
    if (!_visible || request != _request) return;
    _busy = false;
    _picks = provider.applyNoResultsPick(result, trimmed);
    _activePick = _picks.isEmpty ? null : _picks.first;
    _notify();
  }

  /// `notifyListeners()` that tolerates an accept / trigger completing after
  /// the host disposed the picker: the side button's trigger closes the
  /// picker while its `openSymbol` is still resolving (upstream returns
  /// `TriggerAction.CLOSE_PICKER` without awaiting it), and the host drops
  /// the disposed controller right away.
  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  /// Moves the active row to [pick] (one of [picks]).
  void setActivePick(SymbolsQuickAccessPick? pick) {
    if (identical(pick, _activePick)) return;
    if (pick != null &&
        !_picks.any((SymbolsQuickAccessPick p) => identical(p, pick))) {
      return;
    }
    _activePick = pick;
    _notify();
  }

  /// Hides the picker and cancels any in-flight query (upstream `picker.hide()
  /// ` / provider disposal).
  void hide() {
    if (!_visible && !_busy && _picks.isEmpty && _activePick == null) return;
    _visible = false;
    _busy = false;
    _filter = '';
    _picks = const <SymbolsQuickAccessPick>[];
    _activePick = null;
    _request++;
    _cancellation?.cancel();
    _cancellation = null;
    _notify();
  }

  /// Re-runs the current filter (upstream `TriggerAction.REFRESH_PICKER` /
  /// provider change).
  Future<void> refresh() => setFilter(_filter);

  /// Accepts [pick]: hides the picker unless the accept is in the background
  /// (`PickerQuickAccessProvider`: `if (!event.inBackground) picker.hide();`)
  /// and then runs the pick's accept. The no-results row has no `accept`
  /// callback upstream, so accepting it does nothing and leaves the picker
  /// open. Returns the host request from the accept.
  Future<SymbolsQuickAccessOpenRequest?> acceptPick(
    SymbolsQuickAccessPick pick, {
    SymbolsQuickAccessKeyMods keyMods = const SymbolsQuickAccessKeyMods(),
    bool inBackground = false,
  }) async {
    if (pick.isNoResults) return null;
    if (!inBackground && _visible) hide();
    return provider.acceptPick(
      pick,
      keyMods: keyMods,
      inBackground: inBackground,
    );
  }

  /// Triggers the row button [buttonIndex]: runs the trigger and applies its
  /// [SymbolsQuickAccessTriggerAction] (the side button closes the picker).
  Future<SymbolsQuickAccessOpenRequest?> triggerPickButton(
    SymbolsQuickAccessPick pick,
    int buttonIndex, {
    SymbolsQuickAccessKeyMods keyMods = const SymbolsQuickAccessKeyMods(),
  }) async {
    final SymbolsQuickAccessTriggerResult result = await provider
        .triggerPickButton(pick, buttonIndex, keyMods: keyMods);
    if (result.action == SymbolsQuickAccessTriggerAction.closePicker) {
      if (_visible) hide();
    } else if (result.action == SymbolsQuickAccessTriggerAction.removeItem) {
      _picks = List<SymbolsQuickAccessPick>.of(_picks)
        ..removeWhere((SymbolsQuickAccessPick p) => identical(p, pick));
      if (identical(_activePick, pick)) {
        _activePick = _picks.isEmpty ? null : _picks.first;
      }
      _notify();
    }
    return result.request;
  }

  @override
  void dispose() {
    _disposed = true;
    _cancellation?.cancel();
    _cancellation = null;
    super.dispose();
  }
}
