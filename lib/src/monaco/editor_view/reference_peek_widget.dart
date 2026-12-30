// References peek view: the Flutter rendering half of
// `contrib/gotoSymbol/browser/peek/{referencesWidget.ts,referencesTree.ts}`.
//
// Upstream shape reproduced here:
//  * `ReferenceWidget extends PeekViewWidget` — a head with a primary heading
//    (the revealed reference's file basename), a secondary heading (its
//    directory) and a meta heading (`"{title} ({count})"`, hidden when the
//    model is empty), plus a close action; the body is a horizontal split of
//    the results tree and an embedded preview editor;
//  * `referencesTree.ts` — the tree has two renderers: a `FileReferences` node
//    (`basename` label + relative `dirname` description + count badge whose
//    title format is `"{0} references"` / `"{0} reference"`) and a
//    `OneReference` leaf (the `FilePreview.preview(range)` line with the
//    reference highlighted, falling back to `basename:line:column` when the
//    preview could not be resolved); rows are 23px tall
//    (`Delegate.getHeight()`);
//  * `ReferencesController` — `referenceSearchVisible` is set while the widget
//    is open, the initial selection is `nearestReference(model.uri, position)`,
//    `goToNextOrPreviousReference` walks `nextOrPreviousReference`, and the
//    model is passed to the tree as `groups.length === 1 ? groups[0] : model`
//    (a single-file result therefore renders its references at the root,
//    without a file node);
//  * `LayoutData` — the split ratio (0.7) and the peek height in lines (18).
//  * `LayoutData` is modelled by [ReferencePeekLayoutData] with upstream's
//    `fromJSON` (`ratio || 0.7`, `heightInLines || 18`), the horizontal split
//    sash (preview view `minimumSize: 200`, tree view `minimumSize: 100`) and
//    the `ZoneWidget` bottom height sash (round toward zero, bounds `(5, 35)`);
//  * `ReferencesDragAndDrop` is modelled by [ReferencePeekDragAndDrop]:
//    `getDragURI` (a `FileReferences` drags its uri, a `OneReference` drags
//    `withSelection(uri, range)`), `getDragLabel` (basenames joined `", "`)
//    and `onDragStart` (`ResourceURLs` JSON + `text/plain` newline list);
//  * `ReferencesController._peekMode` (passed to `toggleWidget`) is
//    [ReferencePeekController.peekMode]. A `goto` event (`Enter` or a
//    double-click) is `_gotoReference(element, pinned: true)` in peek mode
//    (jump and keep the peek, re-anchored via `onGotoReference`) and
//    `openReference(element, false, true)` otherwise (close and open pinned
//    via `onRevealReference`/`onOpenReference`); a single click is `'show'`
//    (preview only), a Ctrl/Cmd/Alt click or Ctrl+Enter is `'side'`;
//  * the results-tree context keys are modelled by
//    `referencePeekContextKeys` / [ReferencePeekController.contextKeys]:
//    `referenceSearchVisible`, `listFocus` (`listFocus && !inputFocus &&
//    !treestickyScrollFocused`), `treeElementCanCollapse` and
//    `treeElementCanExpand` (from the focused file node);
//  * the results tree is keyboard navigable like the upstream
//    `WorkbenchAsyncDataTree` (`keyboardSupport: true` in standalone):
//    ArrowUp/Down move the focused row (focus follows selection via
//    `selectionNavigation: true`, revealing a focused reference),
//    ArrowLeft/Right collapse/expand, Space toggles a file node or selects a
//    reference, Enter opens a focused reference (never a file node; upstream's
//    `revealReference` `when` clause excludes collapsible nodes).
//  * `SymbolNavigationService` (`contrib/gotoSymbol/browser/symbolNavigation.ts`)
//    publishes the `hasSymbols` context key while a "goto" result with several
//    locations waits for `editor.gotoNextSymbolFromResult`. The key is part of
//    [referencePeekContextKeys] (default false); the service itself lives in
//    `language/symbol_navigation.dart`. There is no `symbolNavigation`
//    context key upstream;
//  * `ReferencesController.toggleWidget` shows the widget with
//    `_widget.setTitle("Loading...")` before `modelPromise` resolves. That
//    pending state is [ReferencePeekController.loading] (see
//    [referencePeekLoadingTitle]); [ReferencePeekController.complete] applies
//    the resolved model, mirroring `modelPromise.then` → `setModel` /
//    `setMetaTitle` / `setSelection`;
//  * `editor.stablePeek` (`editorConfigurationSchema.ts:89-93`: "Keep peek
//    editors open even when double-clicking their content or when hitting
//    `Escape`"): `ReferencesController.toggleWidget`'s `'open'` branch only
//    closes the widget when `event.source !== 'editor' || !stablePeek`, and the
//    `closeReferenceSearch` bindings carry `!config.editor.stablePeek`.
//    [referencePeekOpenClosesPeek] is the `'open'` rule and
//    [ReferencePeekWidget.stablePeek] makes the widget-local Escape follow the
//    option;
//  * `LayoutData` persistence: `ReferencesController.toggleWidget` reads
//    `storageService.get('peekViewLayout', PROFILE, '{}')` through
//    `LayoutData.fromJSON` and stores `JSON.stringify(widget.layoutData)` on
//    close. [referencePeekLayoutStorageKey] /
//    [referencePeekLayoutDataFromStorage] / [referencePeekLayoutDataToStorage]
//    are that storage contract for a host that supplies the key-value storage;
//  * `ReferencesController._gotoReference`'s foreign-editor branch
//    (`:268-286`): when `openCodeEditor` returns a different editor, the
//    current controller is closed and the other editor's controller gets
//    `toggleWidget(range, resolved(model.clone()), peekMode)`.
//    [ReferencePeekController.migrationTarget] / [ReferencePeekMigration] are
//    that hand-off (cloned model, target anchor, same peek mode).
//
// Deviations (documented, not silent):
//  * upstream shows the peek as a *zone widget* that pushes the following
//    lines down; this port paints it as an overlay below the anchor line (the
//    same approach `goto_error_widget.dart` takes) so it does not need to
//    mutate the view layout. `referencePeekPlacement` reproduces the "below the
//    anchor line, clamped into the viewport" part only;
//  * the preview is rendered as the reference row's label (the `FilePreview`
//    value with the match highlighted) instead of embedding a second
//    `CodeEditorWidget`; the label is tokenized with a caller-supplied
//    `SyntaxHighlighter` (`previewHighlighter` + `previewLanguageId`, see
//    [ReferencePeekWidget.previewHighlighter]), mirroring upstream's preview
//    editor, which tokenizes the target `ITextModel` with the theme's colour
//    table (`ReferencesWidget._preview.setModel(model.textEditorModel)`).
//    Without a highlighter, or for a preview whose target language differs from
//    the grammar, the label stays plain text. The widget still reports the
//    previewed reference through `onPreviewReference` so the host can drive a
//    real embedded editor if it has one;
//  * the tree is a `ListView.builder` over the flattened rows (the port has no
//    async data tree); the host passes the already-resolved `FilePreview`s
//    through `FileReferences.setPreview` (or `FileReferences.resolve`).
//  * there is no embedded preview editor pane, so the horizontal split between
//    the preview and the tree is modelled (ratio, widths, sash drag) but only
//    the tree is painted; the bottom height sash is rendered because the
//    overlay height follows `LayoutData.heightInLines`.
//
// The widget depends only on `ReferencesModel` and callbacks — never on
// `SemiCodeEditor` — so the host wires it as follows:
//
// ```dart
// final ReferencesModel model = ReferencesModel(links, 'References');
// // Resolve previews once per resource (upstream `FileReferences.resolve`).
// for (final FileReferences group in model.groups) {
//   await group.resolve(resolveDocument);
// }
// final ReferencePeekController peek = ReferencePeekController(model: model)
//   ..select(model.nearestReference(uri, position));
// // While `peek.isOpen` the host must publish `referenceSearchVisible` (see
// // `referencePeekContextKeys`) so the F4 / Shift+F4 / Escape bindings resolve.
// Stack(children: <Widget>[
//   editor,
//   if (peek.isOpen)
//     ReferencePeekOverlay(
//       controller: peek,
//       theme: theme,
//       previewHighlighter: tm.highlighter,
//       previewLanguageId: 'dart',
//       geometry: ReferencePeekGeometry(
//         anchorRowTop: top,
//         anchorLineHeight: lineHeight,
//         viewportWidth: width,
//         viewportHeight: height,
//       ),
//       onClose: () => peek.close(),
//       onOpenReference: (OneReference ref) { /* setSelection + reveal */ },
//       onPreviewReference: (OneReference ref) { /* embedded editor */ },
//     ),
// ]);
// ```
//
// Host parameters the widget needs (all already provided by the snippet above):
//  * `ReferencesModel` with previews attached (`FileReferences.setPreview` or
//    `FileReferences.resolve`), because `OneReference.ariaMessage` and the leaf
//    labels read them;
//  * `SemiCodeTheme` for the upstream `peekView*` color ids;
//  * optional `previewHighlighter` + `previewLanguageId` for the syntax-coloured
//    preview label (`SemiCodeEditor` passes its own `widget.highlighter` and
//    current language, so the preview uses the editor's token colours);
//  * `ReferencePeekGeometry` (anchor row top, line height, viewport size) when
//    the overlay placement is used;
//  * callbacks `onClose` (`closeReferenceSearch`), `onOpenReference`
//    (`ReferencesController.openReference`), `onRevealReference`
//    (`revealReference`), `onOpenReferenceToSide` (`openReferenceToSide`),
//    `onPreviewReference` (`ReferenceWidget.setSelection` → embedded editor).
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../components/semi_gesture_detector.dart';
import '../codicon/codicon_widget.dart';
import '../commands/keybinding.dart' show MonacoOperatingSystem;
import '../input/flutter_keymap.dart' show currentMonacoOperatingSystem;
import '../language/navigation.dart' show referenceSearchVisibleContextKey;
import '../language/references_model.dart';
import '../language/symbol_navigation.dart' show hasSymbolsContextKey;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'drop_into_editor.dart';
import 'semi_code_view.dart' show SemiCodeTheme;
import 'syntax_highlighter.dart';

/// `Delegate.getHeight()` (`referencesTree.ts`): every row is 23px tall.
const double referencePeekRowHeight = 23;

/// `LayoutData.heightInLines` default (`referencesWidget.ts`).
const int referencePeekDefaultHeightInLines = 18;

/// `LayoutData.ratio` default (`referencesWidget.ts`): the preview pane gets
/// 70% of the width, the tree the remaining 30%.
const double referencePeekDefaultRatio = 0.7;

/// The horizontal split's minimum view widths (`referencesWidget.ts`
/// `_fillBody`): the preview view has `minimumSize: 200`, the tree view
/// `minimumSize: 100`.
const double referencePeekPreviewMinWidth = 200;
const double referencePeekTreeMinWidth = 100;

/// `ZoneWidget._getResizeBounds()` (`zoneWidget.ts`): the height sash only
/// accepts new heights strictly inside `(minLines, maxLines)` = `(5, 35)`.
const int referencePeekMinHeightInLines = 5;
const int referencePeekMaxHeightInLines = 35;

/// `ReferencesController.toggleWidget`'s initial widget title while the model
/// promise is pending: `nls.localize('labelLoading', "Loading...")`
/// (`peek/referencesController.ts:102`).
const String referencePeekLoadingTitle = 'Loading...';

/// `editor.stablePeek`'s default (`editorConfigurationSchema.ts:89-93`):
/// "Keep peek editors open even when double-clicking their content or when
/// hitting `Escape`."
const bool referencePeekDefaultStablePeek = false;

/// The `IStorageService` key `ReferencesController` stores `LayoutData` under
/// (`peek/referencesController.ts:98,111`: `const storageKey =
/// 'peekViewLayout';`).
const String referencePeekLayoutStorageKey = 'peekViewLayout';

/// Upstream `LayoutData` (`referencesWidget.ts`): the persisted peek layout.
///
/// `ReferencesController` stores it under the `peekViewLayout` storage key
/// (`JSON.stringify(this._widget.layoutData)` on close,
/// `LayoutData.fromJSON(...)` on open).
class ReferencePeekLayoutData {
  ReferencePeekLayoutData({
    this.ratio = referencePeekDefaultRatio,
    this.heightInLines = referencePeekDefaultHeightInLines,
  });

  /// `LayoutData.ratio`: the preview pane's share of the widget width
  /// (`_splitView.getViewSize(0) / width`, updated on every sash change).
  double ratio;

  /// `LayoutData.heightInLines`: the peek view zone height in lines (updated
  /// from the height sash, `ZoneWidget`).
  int heightInLines;

  /// Upstream `LayoutData.fromJSON(raw)`: a parse failure, a missing / zero /
  /// non-numeric field (`ratio || 0.7`, `heightInLines || 18`) falls back to
  /// the default; negative numbers are truthy in JS and are kept.
  static ReferencePeekLayoutData fromJson(String raw) {
    double ratio = referencePeekDefaultRatio;
    int heightInLines = referencePeekDefaultHeightInLines;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        final Object? rawRatio = decoded['ratio'];
        if (rawRatio is num && rawRatio != 0) ratio = rawRatio.toDouble();
        final Object? rawHeight = decoded['heightInLines'];
        if (rawHeight is num && rawHeight != 0) {
          heightInLines = rawHeight.toInt();
        }
      }
    } catch (_) {
      // `LayoutData.fromJSON` swallows a malformed payload and uses defaults.
    }
    return ReferencePeekLayoutData(ratio: ratio, heightInLines: heightInLines);
  }

  /// Upstream `JSON.stringify(this._widget.layoutData)`.
  String toJson() => jsonEncode(<String, Object?>{
    'ratio': ratio,
    'heightInLines': heightInLines,
  });

  ReferencePeekLayoutData copyWith({double? ratio, int? heightInLines}) =>
      ReferencePeekLayoutData(
        ratio: ratio ?? this.ratio,
        heightInLines: heightInLines ?? this.heightInLines,
      );

  @override
  bool operator ==(Object other) =>
      other is ReferencePeekLayoutData &&
      other.ratio == ratio &&
      other.heightInLines == heightInLines;

  @override
  int get hashCode => Object.hash(ratio, heightInLines);

  @override
  String toString() =>
      'ReferencePeekLayoutData(ratio: $ratio, heightInLines: $heightInLines)';
}

/// `LayoutData.fromJSON(this._storageService.get(storageKey, PROFILE, '{}'))`
/// (`peek/referencesController.ts:99-100`).
///
/// [stored] is the raw string the host read under
/// [referencePeekLayoutStorageKey]; a missing value is upstream's `'{}'`
/// default and falls back to the [ReferencePeekLayoutData] defaults.
ReferencePeekLayoutData referencePeekLayoutDataFromStorage(String? stored) =>
    ReferencePeekLayoutData.fromJson(stored ?? '{}');

/// `this._storageService.store(storageKey, JSON.stringify(this._widget
/// .layoutData), PROFILE, MACHINE)` (`peek/referencesController.ts:110-111`),
/// run in the widget's `onDidClose` handler.
String referencePeekLayoutDataToStorage(ReferencePeekLayoutData layoutData) =>
    layoutData.toJson();

/// `_onNewModel`'s empty message (`referencesWidget.ts`).
const String referencePeekNoResultsMessage = 'No results';

/// `_previewNotAvailableMessage` (`referencesWidget.ts`).
const String referencePeekMissingPreviewMessage = 'no preview available';

/// `AccessibilityProvider.getWidgetAriaLabel()` (`referencesTree.ts`).
const String referencePeekTreeAriaLabel = 'References';

/// `_revealReference`'s title for in-memory resources
/// (`peekView.alternateTitle`, `referencesWidget.ts`).
const String referencePeekInMemoryTitle = 'References';

/// `Schemas.inMemory` (`base/common/network.ts`).
const String _inMemoryScheme = 'inmemory';

/// Upstream `{0} references` / `{0} reference` count-badge title
/// (`referencesTree.ts` `FileReferencesTemplate.set`).
String referencePeekBadgeTitle(int count) =>
    count > 1 ? '$count references' : '$count reference';

/// `ReferenceWidget.setMetaTitle("{0} ({1})", model.title,
/// model.references.length)`; upstream hides the meta heading for an empty
/// model (`setMetaTitle('')`).
String referencePeekMetaTitle(ReferencesModel model) =>
    model.isEmpty ? '' : '${model.title} (${model.references.length})';

/// Upstream `OneReferenceTemplate.set`'s fallback label:
/// `` `${basename(uri)}:${range.startLineNumber + 1}:${range.startColumn + 1}` ``.
///
/// The `+ 1` is upstream's own (the ranges are already 1-based); it is
/// reproduced verbatim so the port's labels stay byte-identical.
String referencePeekFallbackLabel(OneReference reference) =>
    '${uriBasename(reference.uri)}:'
    '${reference.range.startLineNumber + 1}:'
    '${reference.range.startColumn + 1}';

/// The resolved preview line for [reference], or null when the resource was
/// not resolved (`FileReferences.getPreview`).
ReferencePreview? referencePeekPreview(OneReference reference) =>
    reference.parent.getPreview(reference)?.preview(reference.range);

/// Upstream `OneReferenceTemplate.set`'s label: the preview value, or the
/// `basename:line:column` fallback when the preview is missing or empty.
String referencePeekReferenceLabel(OneReference reference) {
  final ReferencePreview? preview = referencePeekPreview(reference);
  if (preview == null || preview.value.isEmpty) {
    return referencePeekFallbackLabel(reference);
  }
  return preview.value;
}

/// Resolves the language a reference preview's target document is in.
///
/// Upstream's preview editor shows the target document's model
/// (`ReferencesWidget._revealReference` resolves `reference.uri` and calls
/// `_preview.setModel(model.textEditorModel)`), so the grammar/tokenization
/// comes from the *target* model's language — not from the requesting editor
/// when the two differ. The port's [FilePreview.model] is a text-buffer
/// [Document], which carries no language id, so the target language travels on
/// [FilePreview.languageId] / [ReferencePreview.languageId] when the host
/// supplies it to `FileReferences.resolve(resolveLanguage: ...)`; a host that
/// keeps the language elsewhere can still return it from this resolver.
/// Otherwise the current editor language is used
/// ([ReferencePeekWidget.previewLanguageId]).
///
/// Precedence when tokenizing: a non-empty [ReferencePreview.languageId] from
/// the resolved preview (the target model's own language, upstream's source of
/// truth) wins over this resolver, which wins over the current editor
/// language. An empty target language is treated as unknown and falls through
/// to the next candidate.
typedef ReferencePeekPreviewLanguageResolver = String Function(
  OneReference reference,
);

/// The language a reference preview is tokenized with.
///
/// [targetLanguage] is the target document's language when the host knows it;
/// otherwise [currentLanguage] (the editor's language) is the fallback. An
/// explicit `plaintext` or unknown target language stays as-is and renders
/// plain text.
String referencePeekPreviewLanguageId({
  String? targetLanguage,
  String? currentLanguage,
}) {
  if (targetLanguage != null && targetLanguage.isNotEmpty) {
    return targetLanguage;
  }
  return currentLanguage ?? '';
}

/// Whether a preview with [languageId] can be coloured by a highlighter whose
/// grammar is declared for [highlighterLanguageId].
///
/// A `SyntaxHighlighter` is bound to one compiled grammar, so it can only
/// colour previews of that language. `plaintext` (and an empty/unknown id) has
/// no grammar and falls back to the plain label. A null
/// [highlighterLanguageId] means the caller did not declare one: the
/// highlighter is then used for any non-plaintext language.
bool referencePeekPreviewCanHighlight({
  required String languageId,
  required String? highlighterLanguageId,
}) {
  if (languageId.isEmpty || languageId == 'plaintext') return false;
  if (highlighterLanguageId == null) return true;
  return languageId == highlighterLanguageId;
}

/// Upstream `OneReference.range`'s collapsed start — what
/// `ReferencesController._gotoReference` selects
/// (`Range.lift(ref.range).collapseToStart()`).
Position referencePeekRevealPosition(OneReference reference) => Position(
  reference.range.startLineNumber,
  reference.range.startColumn,
);

/// Upstream `_revealReference`'s primary heading: the resource basename, or
/// [referencePeekInMemoryTitle] for in-memory resources.
String referencePeekPrimaryHeading(OneReference reference) =>
    _schemeOf(reference.uri) == _inMemoryScheme
    ? referencePeekInMemoryTitle
    : uriBasename(reference.uri);

/// Upstream `_revealReference`'s secondary heading: `dirname(uri)` (empty for
/// in-memory resources, where upstream only sets the primary heading).
String referencePeekSecondaryHeading(OneReference reference) =>
    _schemeOf(reference.uri) == _inMemoryScheme
    ? ''
    : _uriDirname(reference.uri);

/// Upstream `_onTitleClick`'s selection kind: `side` when a modifier is held,
/// `open` otherwise.
String referencePeekTitleClickKind({
  required bool ctrl,
  required bool meta,
  required bool alt,
}) => (ctrl || meta || alt) ? 'side' : 'open';

/// `ReferencesController.toggleWidget`'s early return: when the widget is
/// already open at [currentAnchor] and the requested [range] contains that
/// position, upstream closes the widget and does **not** reopen it (the peek
/// acts as a toggle).
bool referencePeekTogglesClosed({
  required Range? currentAnchor,
  required Range range,
}) =>
    currentAnchor != null &&
    range.containsPositionIn(
      Position(currentAnchor.startLineNumber, currentAnchor.startColumn),
    );

/// Context key names the references tree publishes:
///  * `listFocus` — `RawWorkbenchListFocusContextKey`
///    (`platform/list/browser/listService.ts`);
///  * `treeElementCanCollapse` / `treeElementCanExpand` —
///    `WorkbenchTreeElementCanCollapse` / `WorkbenchTreeElementCanExpand`,
///    set from the focused tree node (`node.collapsible && !node.collapsed`
///    / `node.collapsible && node.collapsed`).
const String referencePeekListFocusContextKey = 'listFocus';
const String referencePeekTreeElementCanCollapseContextKey =
    'treeElementCanCollapse';
const String referencePeekTreeElementCanExpandContextKey =
    'treeElementCanExpand';

/// Context keys `ReferencesController` publishes while the peek is visible.
///
/// `referenceSearchVisible` is set in `toggleWidget` and reset in
/// `closeWidget`/`dispose`; the F4 / Shift+F4 / Escape bindings are gated on
/// it (see `language/navigation.dart`).
///
/// The `revealReference` and `openReferenceToSide` bindings additionally use
/// upstream `WorkbenchListFocusContextKey` — `listFocus && !inputFocus &&
/// !treestickyScrollFocused` — and require `!treeElementCanCollapse &&
/// !treeElementCanExpand`, so Enter is disabled while a collapsible file node
/// has focus. [listFocus] is the *raw* `listFocus` key (the results list has
/// focus); [inputFocused] and [stickyScrollFocused] are the other two terms of
/// that composite. [canCollapse] / [canExpand] are the focused tree node's
/// `treeElementCanCollapse` / `treeElementCanExpand` values.
///
/// [hasSymbols] is `SymbolNavigationService`'s `ctxHasSymbols` context key
/// (`symbolNavigation.ts:32`), default false. It is not published by
/// `ReferencesController` upstream; it is folded into this map because the
/// port's `SemiCodeEditor` publishes every view-owned gotoSymbol key from one
/// `onContextKeysChanged` map. The symbol-navigation service itself is in
/// `language/symbol_navigation.dart` — a host that owns both should merge the
/// service's keys after this map (or pass its live value as [hasSymbols]) so
/// an active symbol walk is not reported as false while a peek is open.
Map<String, Object?> referencePeekContextKeys({
  required bool visible,
  bool listFocus = false,
  bool inputFocused = false,
  bool stickyScrollFocused = false,
  bool canCollapse = false,
  bool canExpand = false,
  bool hasSymbols = false,
}) => <String, Object?>{
  referenceSearchVisibleContextKey: visible,
  referencePeekListFocusContextKey:
      listFocus && !inputFocused && !stickyScrollFocused,
  referencePeekTreeElementCanCollapseContextKey: canCollapse,
  referencePeekTreeElementCanExpandContextKey: canExpand,
  hasSymbolsContextKey: hasSymbols,
};

/// Context keys `SymbolNavigationService` publishes (`symbolNavigation.ts`):
/// `hasSymbols` is true while a "goto" result with several locations waits for
/// keyboard confirmation, and gates `editor.gotoNextSymbolFromResult` and its
/// `.cancel` companion.
Map<String, Object?> referenceSymbolNavigationContextKeys({
  required bool hasSymbols,
}) => <String, Object?>{hasSymbolsContextKey: hasSymbols};

/// The upstream `scheme` of a uri string (`URI.scheme`), or null.
String? _schemeOf(String uri) {
  for (int i = 0; i < uri.length; i++) {
    final int code = uri.codeUnitAt(i);
    if (code == 0x3A /* ':' */ ) return i == 0 ? null : uri.substring(0, i);
    if (code == 0x2F /* '/' */ ) return null;
  }
  return null;
}

/// Upstream `dirname(uri)`: the resource path without its last segment.
String _uriDirname(String uri) {
  final String path = uriPath(uri);
  final int slash = path.lastIndexOf('/');
  if (slash < 0) return '';
  if (slash == 0) return '/';
  return path.substring(0, slash);
}

/// One rendered row of the results tree.
///
/// Upstream's tree yields `FileReferences` nodes (expandable) and
/// `OneReference` leaves; this port flattens the expanded tree into rows so the
/// widget can render it with a plain list while keeping the same information.
class ReferencePeekRow {
  const ReferencePeekRow.file(this.group) : reference = null;

  const ReferencePeekRow.reference(this.reference) : group = null;

  /// Non-null for a `FileReferences` row.
  final FileReferences? group;

  /// Non-null for a `OneReference` row.
  final OneReference? reference;

  bool get isFile => group != null;

  /// Stable identity for keys and the selection: upstream
  /// `IdentityProvider.getId` returns `element.id` for a reference and the
  /// resource for a file group.
  String get id => group?.uri ?? reference!.id;
}

/// `DataSource.getChildren` for the whole model, honouring the collapsed set.
///
/// Upstream passes `groups.length === 1 ? groups[0] : model` to the tree, so a
/// single-file result has no file node; that behaviour is reproduced here.
List<ReferencePeekRow> referencePeekRows(
  ReferencesModel model, {
  Set<String> collapsedGroups = const <String>{},
}) {
  if (model.isEmpty) return const <ReferencePeekRow>[];
  if (model.groups.length == 1) {
    return <ReferencePeekRow>[
      for (final OneReference reference in model.groups.single.children)
        ReferencePeekRow.reference(reference),
    ];
  }
  final List<ReferencePeekRow> rows = <ReferencePeekRow>[];
  for (final FileReferences group in model.groups) {
    rows.add(ReferencePeekRow.file(group));
    if (collapsedGroups.contains(group.uri)) continue;
    for (final OneReference reference in group.children) {
      rows.add(ReferencePeekRow.reference(reference));
    }
  }
  return rows;
}

/// Upstream `SelectionEvent.kind` (`referencesWidget.ts`): what a tree / title
/// / editor selection asks the controller to do.
enum ReferencePeekSelectionKind {
  /// `'show'`: a single click — reveal the reference in the peek only.
  show,

  /// `'goto'`: Enter or a double-click (pinned open) — `ReferenceWidget
  /// .revealReference` or the tree's `onDidOpen` with `pinned: true`.
  goto,

  /// `'side'`: Ctrl/Cmd/Alt click, the title modifier click or
  /// `openReferenceToSide` — open beside while the peek stays open.
  side,

  /// `'open'`: the title click without a modifier or the preview editor's
  /// double-click.
  open,
}

/// Upstream `SelectionEvent.source`.
enum ReferencePeekSelectionSource { editor, tree, title }

/// `ReferencesController.toggleWidget`'s `onDidSelectReference` `'open'`
/// branch (`peek/referencesController.ts:123-131`):
///
/// ```ts
/// case 'open':
///   if (event.source !== 'editor' ||
///       !this._configurationService.getValue('editor.stablePeek')) {
///     this.openReference(element, false, false);
///   }
///   break;
/// ```
///
/// With `editor.stablePeek` on, an `'open'` selection whose source is the
/// editor (a double-click inside the embedded preview editor) keeps the peek
/// open; `'open'` selections from the tree or the title still close it
/// (`openReference(element, false, false)`).
bool referencePeekOpenClosesPeek({
  required ReferencePeekSelectionSource source,
  required bool stablePeek,
}) => source != ReferencePeekSelectionSource.editor || !stablePeek;

/// What `ReferencesController` does for a `kind: 'goto'` event:
///  * peek mode (`_peekMode === true`) → `_gotoReference(element, pinned:
///    true)`: jump to the reference in the editor and keep the peek,
///    re-anchored at the new selection range (`_widget.show(range)` +
///    `focusOnReferenceTree`);
///  * default (`findReferences` / `goToReferences`, `_peekMode === false`) →
///    `openReference(element, false, true)`: close the peek and open the
///    reference pinned in the editor.
enum ReferencePeekGotoAction { gotoAndKeepPeek, openAndClosePeek }

/// `ReferencesController` state the widget renders and the host drives.
///
/// Mirrors the fields upstream keeps on the controller: the model, the widget
/// anchor range, `_peekMode`, the currently revealed reference, the focused
/// tree row and the tree's collapse state. Navigation goes through
/// `ReferencesModel.nextOrPreviousReference` exactly like
/// `goToNextOrPreviousReference`; the focused row follows the upstream
/// `WorkbenchAsyncDataTree` keyboard behavior (`keyboardSupport: true` in
/// standalone Monaco).
class ReferencePeekController extends ChangeNotifier {
  ReferencePeekController({
    required ReferencesModel model,
    Range? anchor,
    OneReference? selected,
    Set<String>? collapsedGroups,
    bool isOpen = true,
    bool peekMode = false,
    ReferencePeekLayoutData? layoutData,
  }) : _isLoading = false,
       _collapsedGroups = <String>{...?collapsedGroups},
       _layoutData = layoutData ?? ReferencePeekLayoutData() {
    _model = model;
    _anchor = anchor;
    _selected = selected;
    _isOpen = isOpen;
    _peekMode = peekMode;
    _focusedRowId = selected?.id;
    // `setSelection` reveals the reference's parent file node.
    if (selected != null) _collapsedGroups.remove(selected.parent.uri);
  }

  /// `ReferencesController.toggleWidget`'s pending-model state.
  ///
  /// Upstream shows the widget *before* the model resolves:
  /// `_widget.setTitle(nls.localize('labelLoading', "Loading..."));
  /// _widget.show(range);` (`peek/referencesController.ts:102-103`) and only
  /// `modelPromise.then(...)` calls `setModel(model)` / `setMetaTitle` /
  /// `setSelection`. This constructor is that initial state: the peek is open
  /// (`referenceSearchVisible` is set synchronously in `toggleWidget`),
  /// [isLoading] is true and the head shows [referencePeekLoadingTitle] with
  /// the tree and preview hidden (`_onNewModel` has not run). The resolved
  /// model is applied with [complete]; a controller closed while loading
  /// ignores it (upstream `requestId !== _requestIdPool || !_widget`).
  ReferencePeekController.loading({
    Range? anchor,
    bool peekMode = false,
    ReferencePeekLayoutData? layoutData,
  }) : _isLoading = true,
       _collapsedGroups = <String>{},
       _layoutData = layoutData ?? ReferencePeekLayoutData() {
    _model = ReferencesModel(const <ReferenceLocation>[], 'References');
    _anchor = anchor;
    _selected = null;
    _isOpen = true;
    _peekMode = peekMode;
    _focusedRowId = null;
  }

  /// The result model (`modelPromise` result). A placeholder empty model until
  /// [complete] while [isLoading].
  late ReferencesModel _model;

  /// Whether the model promise is still pending
  /// ([ReferencePeekController.loading]).
  bool _isLoading;

  Range? _anchor;
  OneReference? _selected;
  final Set<String> _collapsedGroups;
  late bool _isOpen;

  /// `ReferencesController._peekMode` (`toggleWidget(range, model, peekMode)`).
  late bool _peekMode;

  /// `WorkbenchAsyncDataTree.getFocus()[0]` (`IdentityProvider.getId`).
  String? _focusedRowId;

  /// The persisted `LayoutData`.
  final ReferencePeekLayoutData _layoutData;

  /// The result model; see [ReferencePeekController.loading] / [complete].
  ReferencesModel get model => _model;

  /// Whether `modelPromise` is still pending: the head shows
  /// [referencePeekLoadingTitle] and no tree / message is rendered.
  bool get isLoading => _isLoading;

  /// The range the peek was opened at (`ReferenceWidget.position`).
  Range? get anchor => _anchor;

  /// The reference whose preview is revealed (`_revealedReference`).
  OneReference? get selected => _selected;

  /// Whether the widget is open (`ReferencesController._widget != null`).
  bool get isOpen => _isOpen;

  /// `ReferencesController._peekMode`: `true` for the "peek in editor" paths
  /// (`editor.gotoLocation.openInPeek`, Peek Definition), `false` for
  /// `findReferences`. [gotoAction] honours it.
  bool get peekMode => _peekMode;

  /// `ReferencesController`'s reaction to `onDidSelectReference(kind: 'goto')`.
  ReferencePeekGotoAction get gotoAction => _peekMode
      ? ReferencePeekGotoAction.gotoAndKeepPeek
      : ReferencePeekGotoAction.openAndClosePeek;

  /// The persisted `LayoutData` (`ratio`, `heightInLines`).
  ReferencePeekLayoutData get layoutData => _layoutData;

  bool get isEmpty => model.isEmpty;

  /// `setMetaTitle` value.
  String get metaTitle => referencePeekMetaTitle(model);

  /// `ReferencesModel.ariaMessage`.
  String get ariaMessage =>
      _isLoading ? referencePeekLoadingTitle : model.ariaMessage;

  /// The flattened tree rows for the current collapse state.
  List<ReferencePeekRow> get rows =>
      referencePeekRows(model, collapsedGroups: _collapsedGroups);

  /// The focused tree row (`listService.lastFocusedList.getFocus()[0]`).
  ///
  /// Focus is separate from the revealed reference ([selected]): an arrow key
  /// can focus a `FileReferences` node while the previously revealed
  /// reference stays in the preview. `null` when no row is focused or the
  /// focused row is hidden inside a collapsed group.
  ReferencePeekRow? get focusedRow {
    final String? id = _focusedRowId;
    if (id == null) return null;
    for (final ReferencePeekRow row in rows) {
      if (row.id == id) return row;
    }
    return null;
  }

  /// The focused `OneReference`, or [selected] when no row has focus yet.
  ///
  /// `null` while a `FileReferences` node has focus: upstream's
  /// `revealReference` / `openReferenceToSide` bindings read `getFocus()[0]`
  /// and only act when it is a `OneReference` (and their `when` clause also
  /// excludes collapsible nodes).
  OneReference? get focusedReference {
    final ReferencePeekRow? row = focusedRow;
    if (row != null) return row.reference;
    if (_focusedRowId != null) return null;
    return _selected;
  }

  /// `ReferenceWidget._getFocusedReference()` (the title-click target): the
  /// focused reference, or the first child of a focused `FileReferences` node.
  /// Falls back to [selected] when no row has focus yet.
  OneReference? get titleClickReference {
    final ReferencePeekRow? row = focusedRow;
    if (row == null) return _selected;
    final OneReference? reference = row.reference;
    if (reference != null) return reference;
    final FileReferences group = row.group!;
    return group.children.isEmpty ? null : group.children.first;
  }

  /// `WorkbenchTreeElementCanCollapse`: the focused node is a collapsible
  /// `FileReferences` node that is expanded.
  bool get treeElementCanCollapse {
    final ReferencePeekRow? row = focusedRow;
    return row != null &&
        row.isFile &&
        row.group!.children.isNotEmpty &&
        !isCollapsed(row.group!);
  }

  /// `WorkbenchTreeElementCanExpand`: the focused node is a collapsible
  /// `FileReferences` node that is collapsed.
  bool get treeElementCanExpand {
    final ReferencePeekRow? row = focusedRow;
    return row != null &&
        row.isFile &&
        row.group!.children.isNotEmpty &&
        isCollapsed(row.group!);
  }

  /// Context keys for the current peek/tree state; [listFocus] is the raw
  /// `listFocus` key (the results tree owns keyboard focus). See
  /// [referencePeekContextKeys].
  Map<String, Object?> contextKeys({
    required bool listFocus,
    bool hasSymbols = false,
  }) =>
      referencePeekContextKeys(
        visible: _isOpen,
        listFocus: listFocus,
        canCollapse: treeElementCanCollapse,
        canExpand: treeElementCanExpand,
        hasSymbols: hasSymbols,
      );

  /// Whether [group] is collapsed in the results tree.
  bool isCollapsed(FileReferences group) =>
      _collapsedGroups.contains(group.uri);

  /// Whether [row] is the tree's selected/focused row. When no row has focus
  /// yet the revealed [selected] reference is highlighted.
  bool isRowSelected(ReferencePeekRow row) {
    final ReferencePeekRow? focused = focusedRow;
    if (focused != null) return focused.id == row.id;
    return row.reference != null && identical(row.reference, _selected);
  }

  /// Whether [group]'s file row has focus.
  bool isGroupFocused(FileReferences group) => focusedRow?.group == group;

  /// Whether [reference]'s leaf row is highlighted.
  bool isReferenceHighlighted(OneReference reference) {
    final ReferencePeekRow? focused = focusedRow;
    if (focused != null) return identical(focused.reference, reference);
    return identical(_selected, reference);
  }

  /// Toggles one file node (`TreeElementCollapseState` on a `FileReferences`).
  /// A click on a file row also focuses that row.
  void toggleGroup(FileReferences group) {
    if (model.groups.length == 1) return; // single-file results have no node
    if (!_collapsedGroups.remove(group.uri)) _collapsedGroups.add(group.uri);
    _focusedRowId = group.uri;
    notifyListeners();
  }

  /// `ReferenceWidget.setSelection`: reveals [reference] and selects/focuses
  /// it in the tree. Selecting a reference inside a collapsed file expands its
  /// parent group (`_revealReference` → `this._tree.expand(reference.parent)`).
  void select(OneReference? reference) {
    if (reference == null) {
      if (_selected == null && _focusedRowId == null) return;
      _selected = null;
      _focusedRowId = null;
      notifyListeners();
      return;
    }
    final bool selectedChanged = !identical(_selected, reference);
    final bool focusChanged = _focusedRowId != reference.id;
    final bool expanded = _expandGroup(reference.parent);
    if (!selectedChanged && !focusChanged && !expanded) return;
    _selected = reference;
    _focusedRowId = reference.id;
    notifyListeners();
  }

  bool _expandGroup(FileReferences group) {
    if (model.groups.length == 1) return false;
    return _collapsedGroups.remove(group.uri);
  }

  ReferencePeekRow _focusRow(ReferencePeekRow row) {
    _focusedRowId = row.id;
    final OneReference? reference = row.reference;
    if (reference != null) _selected = reference;
    notifyListeners();
    return row;
  }

  /// `list.focusDown` / `list.focusUp` with `selectionNavigation: true`: move
  /// the focused row one step over the visible rows without wrapping. Landing
  /// on a reference selects/reveals it; landing on a file node keeps the
  /// previously revealed reference in the preview.
  ReferencePeekRow? moveFocusRow({required bool next}) {
    final List<ReferencePeekRow> current = rows;
    if (current.isEmpty) return null;
    final String? id = _focusedRowId;
    final int index = id == null
        ? -1
        : current.indexWhere((ReferencePeekRow row) => row.id == id);
    final int target;
    if (index < 0) {
      target = next ? 0 : current.length - 1;
    } else {
      target = next ? index + 1 : index - 1;
      if (target < 0 || target >= current.length) return focusedRow;
    }
    return _focusRow(current[target]);
  }

  /// `list.collapse` (LeftArrow): collapse the focused file node; when it is
  /// already collapsed, focus its parent (a top-level file node has no
  /// rendered parent in this flattened tree). On a reference, collapse does
  /// nothing and focus moves to its visible parent file row when the model has
  /// more than one group.
  ReferencePeekRow? collapseFocusedRow() {
    final ReferencePeekRow? row = focusedRow;
    if (row == null) return null;
    final FileReferences group = row.group ?? row.reference!.parent;
    if (row.isFile) {
      if (isCollapsed(group) || model.groups.length == 1) return row;
      _collapsedGroups.add(group.uri);
      notifyListeners();
      return focusedRow ?? row;
    }
    if (model.groups.length > 1 && _focusedRowId != group.uri) {
      _focusedRowId = group.uri;
      notifyListeners();
      return focusedRow;
    }
    return row;
  }

  /// `list.expand` (RightArrow): expand the focused file node; when it is
  /// already expanded, focus its first child row (a reference, which then
  /// becomes the revealed reference). A reference has no children.
  ReferencePeekRow? expandFocusedRow() {
    final ReferencePeekRow? row = focusedRow;
    if (row == null) return null;
    if (!row.isFile) return row;
    final FileReferences group = row.group!;
    if (isCollapsed(group)) {
      _collapsedGroups.remove(group.uri);
      notifyListeners();
      return focusedRow ?? row;
    }
    final List<ReferencePeekRow> current = rows;
    final int index = current.indexWhere(
      (ReferencePeekRow r) => r.id == row.id,
    );
    if (index >= 0 && index + 1 < current.length) {
      final ReferencePeekRow child = current[index + 1];
      if (!child.isFile) return _focusRow(child);
    }
    return row;
  }

  /// `list.toggleExpand` (Space): toggle the focused file node; on a reference
  /// (not collapsible) upstream falls back to `selectElement`, which selects
  /// the focused reference and reveals it in the preview.
  ReferencePeekRow? toggleExpandFocusedRow() {
    final ReferencePeekRow? row = focusedRow;
    if (row == null) return null;
    if (row.isFile) {
      toggleGroup(row.group!);
      return focusedRow ?? row;
    }
    return _focusRow(row);
  }

  /// `_revealReference`'s anchor update (`_widget.show(range)`).
  void setAnchor(Range? range) {
    if (_anchor == range) return;
    _anchor = range;
    notifyListeners();
  }

  /// `ReferencesController.goToNextOrPreviousReference(fwd)`.
  ///
  /// Walks `ReferencesModel.nextOrPreviousReference` from the current
  /// selection; without a selection upstream falls back to the model's first
  /// reference (the "best" selection is set when the widget opens).
  OneReference? nextOrPrevious({required bool next}) {
    final OneReference? current = _selected ?? model.firstReference();
    if (current == null) return null;
    final OneReference target = model.nextOrPreviousReference(current, next);
    select(target);
    return target;
  }

  /// `ReferencesController.toggleWidget`'s best-selection step:
  /// `model.nearestReference(uri, position)`.
  OneReference? nearestFor(String uri, Position position) =>
      model.nearestReference(uri, position);

  /// `_splitView.onDidSashChange`: update `layoutData.ratio` after dragging the
  /// horizontal split sash by [deltaX] pixels in a widget [width] wide.
  void dragHorizontalSash({required double deltaX, required double width}) {
    final double next = referencePeekRatioForSash(
      width: width,
      startRatio: _layoutData.ratio,
      deltaX: deltaX,
    );
    if (next == _layoutData.ratio) return;
    _layoutData.ratio = next;
    notifyListeners();
  }

  /// `ZoneWidget`'s height sash: compute the new `heightInLines` from the total
  /// [deltaY] since the drag started at [startHeightInLines] and apply it.
  void dragVerticalSash({
    required int startHeightInLines,
    required double deltaY,
    required double lineHeight,
  }) {
    final int next = referencePeekHeightInLinesForSash(
      startHeightInLines: startHeightInLines,
      deltaY: deltaY,
      lineHeight: lineHeight,
    );
    if (next == _layoutData.heightInLines) return;
    _layoutData.heightInLines = next;
    notifyListeners();
  }

  /// `_peekMode = peekMode` (`toggleWidget`).
  void setPeekMode(bool value) {
    if (_peekMode == value) return;
    _peekMode = value;
    notifyListeners();
  }

  /// `ReferencesController.closeWidget`: resets the visible state and stops
  /// notifying. The host clears `referenceSearchVisible` in the same step.
  void close() {
    if (!_isOpen) return;
    _isOpen = false;
    notifyListeners();
  }

  /// `modelPromise.then(model => { ... this._model = model; return
  /// this._widget.setModel(model).then(() => { setMetaTitle; setSelection;
  /// }) })` (`peek/referencesController.ts:155-196`).
  ///
  /// Applies the resolved [model] to a [ReferencePeekController.loading]
  /// controller and reveals/selects [selected] (upstream
  /// `model.nearestReference(uri, position)`; its collapsed file group is
  /// expanded like `setSelection`). Returns false and leaves the state
  /// untouched when the peek was closed while loading or when this controller
  /// was not created by [ReferencePeekController.loading] — the host cancels
  /// its pending request on close, which is upstream's `requestId !==
  /// this._requestIdPool || !this._widget` check.
  bool complete(ReferencesModel model, {OneReference? selected}) {
    if (!_isOpen || !_isLoading) return false;
    _model = model;
    _isLoading = false;
    _selected = selected;
    _focusedRowId = selected?.id;
    if (selected != null) _collapsedGroups.remove(selected.parent.uri);
    notifyListeners();
    return true;
  }

  /// `ReferencesController._gotoReference`'s foreign-editor branch
  /// (`peek/referencesController.ts:268-286`):
  ///
  /// ```ts
  /// const other = ReferencesController.get(openedEditor);
  /// const model = this._model!.clone();
  /// this.closeWidget();
  /// openedEditor.focus();
  /// other?.toggleWidget(range, createCancelablePromise(_ =>
  ///   Promise.resolve(model)), this._peekMode ?? false);
  /// ```
  ///
  /// [range] is the target reference's collapsed start
  /// (`Range.collapseToStart(reference.range)`). Returns null while the model
  /// is still loading (there is nothing to clone yet). The host closes this
  /// controller, opens the other editor and hands the returned
  /// [ReferencePeekMigration] to that editor's new controller
  /// (`ReferencePeekMigration.toController`).
  ReferencePeekMigration? migrationTarget(Range range) {
    if (_isLoading) return null;
    return ReferencePeekMigration(
      model: _model.clone(),
      anchor: range,
      peekMode: _peekMode,
    );
  }

  /// Re-opens a closed controller (the host opens a fresh peek per request;
  /// kept for symmetry with `toggleWidget`).
  void reopen({Range? anchor, OneReference? selected, bool? peekMode}) {
    _isOpen = true;
    if (anchor != null) _anchor = anchor;
    if (selected != null) {
      _selected = selected;
      _focusedRowId = selected.id;
      _collapsedGroups.remove(selected.parent.uri);
    }
    if (peekMode != null) _peekMode = peekMode;
    notifyListeners();
  }
}

/// `ReferencesController._gotoReference`'s foreign-editor hand-off
/// (`referencesController.ts:277-285`).
///
/// When `openCodeEditor` returns a different editor, upstream clones the
/// model, closes the source controller, focuses the target editor and calls
/// `other?.toggleWidget(range, createCancelablePromise(_ =>
/// Promise.resolve(model)), this._peekMode ?? false)` on the target editor's
/// controller. The port has no controller attached to an editor, so the host
/// closes the current controller, opens the target editor and builds its peek
/// from this value.
class ReferencePeekMigration {
  const ReferencePeekMigration({
    required this.model,
    required this.anchor,
    required this.peekMode,
  });

  /// The cloned `ReferencesModel` handed to the other controller
  /// (`model.clone()`, `referencesController.ts:279`).
  final ReferencesModel model;

  /// The target anchor (`_widget.show(range)` with
  /// `Range.lift(ref.range).collapseToStart()`).
  final Range anchor;

  /// The same `_peekMode` as the source controller.
  final bool peekMode;

  /// The target editor's `toggleWidget` equivalent: a fresh open controller
  /// over the cloned model. [layoutData] lets the host pass the persisted
  /// `LayoutData` it loaded for the target editor; [selected] is the target
  /// editor's `model.nearestReference(uri, position)` (upstream
  /// `toggleWidget`'s best selection).
  ReferencePeekController toController({
    ReferencePeekLayoutData? layoutData,
    OneReference? selected,
  }) => ReferencePeekController(
    model: model,
    anchor: anchor,
    selected: selected,
    peekMode: peekMode,
    layoutData: layoutData,
  );
}

/// The peek colors, resolved from the upstream `peekView*` theme ids.
class ReferencePeekColors {
  const ReferencePeekColors({
    required this.frame,
    required this.head,
    required this.primaryHeading,
    required this.secondaryHeading,
    required this.resultsBackground,
    required this.fileForeground,
    required this.lineForeground,
    required this.selectionBackground,
    required this.selectionForeground,
    required this.matchHighlight,
    required this.previewBackground,
  });

  /// `_applyTheme` (`referencesWidget.ts`): frame + arrow use
  /// `peekView.border`, the head `peekViewTitle.background`, the headings
  /// `peekViewTitleLabel.foreground` / `peekViewTitleDescription.foreground`.
  factory ReferencePeekColors.of(SemiCodeTheme theme) {
    final Color primary = theme.color(
      'peekViewTitleLabel.foreground',
      fallback: theme.colors.foreground,
    );
    final Color frame = theme.color(
      'peekView.border',
      fallback: primary.withValues(alpha: 0.4),
    );
    final Color resultsBackground = theme.color(
      'peekViewResult.background',
      fallback: theme.colors.background,
    );
    return ReferencePeekColors(
      frame: frame,
      head: theme.color(
        'peekViewTitle.background',
        fallback: resultsBackground,
      ),
      primaryHeading: primary,
      secondaryHeading: theme.color(
        'peekViewTitleDescription.foreground',
        fallback: primary.withValues(alpha: 0.75),
      ),
      resultsBackground: resultsBackground,
      fileForeground: theme.color(
        'peekViewResult.fileForeground',
        fallback: theme.colors.foreground,
      ),
      lineForeground: theme.color(
        'peekViewResult.lineForeground',
        fallback: theme.colors.foreground.withValues(alpha: 0.8),
      ),
      selectionBackground: theme.color(
        'peekViewResult.selectionBackground',
        fallback: theme.colors.selection,
      ),
      selectionForeground: theme.color(
        'peekViewResult.selectionForeground',
        fallback: theme.colors.foreground,
      ),
      matchHighlight: theme.color(
        'peekViewResult.matchHighlightBackground',
        fallback: theme.colors.selection,
      ),
      previewBackground: theme.color(
        'peekViewEditor.background',
        fallback: resultsBackground,
      ),
    );
  }

  final Color frame;
  final Color head;
  final Color primaryHeading;
  final Color secondaryHeading;
  final Color resultsBackground;
  final Color fileForeground;
  final Color lineForeground;
  final Color selectionBackground;
  final Color selectionForeground;
  final Color matchHighlight;
  final Color previewBackground;
}

/// Placement inputs for [ReferencePeekOverlay].
///
/// The host owns the editor layout, so it passes the already-resolved numbers
/// (viewport coordinates) instead of the widget reaching into the view.
class ReferencePeekGeometry {
  const ReferencePeekGeometry({
    required this.anchorRowTop,
    required this.anchorLineHeight,
    required this.viewportWidth,
    required this.viewportHeight,
  });

  /// Top of the anchor line in viewport coordinates (`lineTop - scrollTop`).
  final double anchorRowTop;

  /// Height of one editor line (the peek head is `ceil(lineHeight * 1.2)`,
  /// `PeekViewWidget._doLayout`).
  final double anchorLineHeight;

  final double viewportWidth;
  final double viewportHeight;
}

/// Result of [referencePeekPlacement].
class ReferencePeekPlacement {
  const ReferencePeekPlacement({
    required this.top,
    required this.left,
    required this.width,
    required this.height,
  });

  final double top;
  final double left;
  final double width;
  final double height;
}

/// Overlay placement for the peek: below the anchor line (upstream inserts the
/// zone widget after the line), clamped into the viewport.
///
/// The height follows `LayoutData.heightInLines` × line height, capped by the
/// remaining viewport space like the zone widget's `computeRequiredHeight`
/// clamp.
ReferencePeekPlacement referencePeekPlacement({
  required ReferencePeekGeometry geometry,
  int heightInLines = referencePeekDefaultHeightInLines,
}) {
  final double head = (geometry.anchorLineHeight * 1.2).ceilToDouble();
  final double desired =
      head + referencePeekRowHeight * math.max(1, heightInLines);
  final double below = geometry.anchorRowTop + geometry.anchorLineHeight;
  final double available = math.max(
    head + referencePeekRowHeight,
    geometry.viewportHeight - below,
  );
  final double height = math.min(desired, available);
  return ReferencePeekPlacement(
    top: below,
    left: 0,
    width: geometry.viewportWidth,
    height: height,
  );
}

/// Clamps a desired preview pane width to the horizontal split's minimums.
///
/// `_splitView.resizeView(0, width * ratio)` keeps the preview view at least
/// 200px and the tree view at least 100px. When the widget is narrower than
/// both minimums the split cannot honour them; the width is then clamped to
/// the available width instead.
double _clampedPreviewWidth(double width, double desired) {
  if (width <= 0) return 0;
  if (width >= referencePeekPreviewMinWidth + referencePeekTreeMinWidth) {
    return desired
        .clamp(referencePeekPreviewMinWidth, width - referencePeekTreeMinWidth)
        .toDouble();
  }
  return desired.clamp(0, width).toDouble();
}

/// The preview pane width for [width] and `LayoutData.ratio`
/// (`_doLayoutBody`: `_splitView.resizeView(0, widthInPixel *
/// layoutData.ratio)`), clamped by the split view's `minimumSize` (preview
/// 200, tree 100).
double referencePeekPreviewWidth({
  required double width,
  double ratio = referencePeekDefaultRatio,
}) => _clampedPreviewWidth(width, width * ratio);

/// The results tree pane width for [width] and `LayoutData.ratio`.
double referencePeekTreeWidth({
  required double width,
  double ratio = referencePeekDefaultRatio,
}) => width - referencePeekPreviewWidth(width: width, ratio: ratio);

/// The `LayoutData.ratio` after dragging the horizontal split sash by [deltaX]
/// pixels (`_splitView.onDidSashChange`: `layoutData.ratio =
/// getViewSize(0) / width`). The preview pane keeps its `minimumSize` 200 and
/// the tree its 100 when [width] can fit both.
double referencePeekRatioForSash({
  required double width,
  required double startRatio,
  required double deltaX,
}) {
  if (width <= 0) return startRatio;
  return _clampedPreviewWidth(width, width * startRatio + deltaX) / width;
}

/// The `LayoutData.heightInLines` after dragging the peek's bottom resize sash
/// (`ZoneWidget`): the pixel delta is divided by the line height and rounded
/// toward zero (`lineDelta < 0 ? Math.ceil(lineDelta) : Math.floor(lineDelta)`);
/// the new height is applied only when it is strictly inside
/// `(minLines, maxLines)` = `(5, 35)`, otherwise the previous height stays.
int referencePeekHeightInLinesForSash({
  required int startHeightInLines,
  required double deltaY,
  required double lineHeight,
}) {
  if (lineHeight <= 0) return startHeightInLines;
  final double lineDelta = deltaY / lineHeight;
  final int rounded = lineDelta < 0 ? lineDelta.ceil() : lineDelta.floor();
  final int next = startHeightInLines + rounded;
  if (next > referencePeekMinHeightInLines &&
      next < referencePeekMaxHeightInLines) {
    return next;
  }
  return startHeightInLines;
}

/// `DataTransfers.RESOURCES` (`base/browser/dnd.ts`): the resources MIME type
/// `ReferencesDragAndDrop.onDragStart` writes.
const String referencePeekDragResourcesMimeType = 'ResourceURLs';

/// `DataTransfers.TEXT` (`MimeTypes.text`): `text/plain`.
const String referencePeekDragTextMimeType = 'text/plain';

/// The `DataTransfer` payload built by `ReferencesDragAndDrop.onDragStart`:
/// [resourcesJson] is the JSON array written to `ResourceURLs` and [text] the
/// newline-joined list written to `text/plain`.
class ReferencePeekDragData {
  const ReferencePeekDragData(this.resources);

  final List<String> resources;

  String get resourcesJson => jsonEncode(resources);

  String get text => resources.join('\n');
}

/// Upstream `ReferencesDragAndDrop` (`referencesWidget.ts`): the references
/// tree's drag-and-drop contribution.
///
/// Dragging a `FileReferences` node drags its resource uri; dragging a
/// `OneReference` drags `withSelection(uri, range)` — the uri fragment becomes
/// `startLine,startColumn-endLine,endColumn`, percent-encoded by
/// `URI.toString()` (`URI.with({ fragment })`). `getDragLabel` joins the
/// basename of every dragged element's uri with `", "` and returns `undefined`
/// for an empty selection. `onDragStart` writes:
///  * `DataTransfers.RESOURCES` (`'ResourceURLs'`): JSON of the non-empty drag
///    uris;
///  * `DataTransfers.TEXT` (`'text/plain'`): those uris joined by `'\n'`.
///
/// The port has no workbench drag manager, so this models the upstream
/// payload builders and keeps `onDragOver(): false` / `drop(): void` as the
/// upstream no-ops (the references tree accepts no drops).
class ReferencePeekDragAndDrop {
  const ReferencePeekDragAndDrop();

  /// Upstream `getDragURI(element)`: `null` for anything but a
  /// [FileReferences] / [OneReference] element.
  String? getDragURI(Object element) {
    if (element is FileReferences) return element.uri;
    if (element is OneReference) {
      final Range range = element.range;
      final String selection =
          '${range.startLineNumber},${range.startColumn}-'
          '${range.endLineNumber},${range.endColumn}';
      final String base = element.uri.split('#').first;
      return '$base#${Uri.encodeComponent(selection)}';
    }
    return null;
  }

  /// Upstream `getDragLabel(elements)`: the basename of each element's uri
  /// joined by `', '`; `undefined` (`null`) for an empty selection.
  String? getDragLabel(List<Object> elements) {
    if (elements.isEmpty) return null;
    return <String>[
      for (final Object element in elements)
        uriBasename(_elementUri(element) ?? ''),
    ].join(', ');
  }

  /// Upstream `onDragStart`: `resources` is
  /// `elements.map(getDragURI).filter(Boolean)`; when non-empty, write the
  /// JSON list to `ResourceURLs` and the newline-joined list to `text/plain`.
  /// Returns `null` when no element produced a resource uri (the upstream
  /// `if (resources.length)` guard).
  ReferencePeekDragData? onDragStart(List<Object> elements) {
    final List<String> resources = <String>[];
    for (final Object element in elements) {
      final String? uri = getDragURI(element);
      if (uri != null && uri.isNotEmpty) resources.add(uri);
    }
    if (resources.isEmpty) return null;
    return ReferencePeekDragData(resources);
  }

  /// Upstream `onDragOver(): false` — the references tree accepts no drops.
  bool onDragOver() => false;

  /// Upstream `drop(): void`.
  void drop() {}

  /// Upstream `dispose()` releases no resources in this stateless model.
  void dispose() {}

  static String? _elementUri(Object element) {
    if (element is FileReferences) return element.uri;
    if (element is OneReference) return element.uri;
    return null;
  }
}

/// Maps the upstream `ReferencesDragAndDrop.onDragStart` payload onto the
/// port's drag-data convention.
///
/// Upstream writes two `DataTransfer` entries:
/// `DataTransfers.RESOURCES` (`'ResourceURLs'`) with
/// `JSON.stringify(resources)` and `DataTransfers.TEXT` (`'text/plain'`) with
/// `resources.join('\n')`. Flutter's drag system carries a single typed value,
/// and the port's convention for handing data to a drop handler is a
/// MIME-keyed [EditorDataTransfer] (what `EditorDataTransfer.tryFrom` and the
/// editor's `DragTarget<Object>` consume), so the two upstream writes become
/// the two entries keyed by [referencePeekDragResourcesMimeType] and
/// [referencePeekDragTextMimeType]. [EditorDataTransfer] normalises MIME keys
/// to lower case (MIME types are case-insensitive) and resolves lookups
/// through the same normalisation, so `entry('ResourceURLs')` still finds the
/// JSON.
///
/// Returns null when [data] is null: upstream's `if (resources.length)` guard
/// means nothing was written and the element is not draggable.
EditorDataTransfer? referencePeekDragTransfer(ReferencePeekDragData? data) {
  if (data == null) return null;
  return EditorDataTransfer(<String, Object?>{
    referencePeekDragResourcesMimeType: data.resourcesJson,
    referencePeekDragTextMimeType: data.text,
  });
}

/// The references peek panel.
///
/// Rendering only: the host supplies the model, the theme, the controller that
/// owns the selection and the callbacks. Keyboard handling matches the upstream
/// peek contributions: Escape closes (`closeReferenceSearch`), F4 / Shift+F4
/// walk the references (`goToNextReference` / `goToPreviousReference`), the
/// arrow keys move through the tree and Enter opens the focused reference
/// (`revealReference`).
class ReferencePeekWidget extends StatefulWidget {
  const ReferencePeekWidget({
    super.key,
    required this.controller,
    required this.theme,
    this.previewHighlighter,
    this.previewLanguageId,
    this.previewLanguageResolver,
    this.geometry,
    this.heightInLines,
    this.autofocus = false,
    this.hasSymbols = false,
    this.stablePeek = false,
    this.onClose,
    this.onOpenReference,
    this.onRevealReference,
    this.onGotoReference,
    this.onOpenReferenceToSide,
    this.onPreviewReference,
    this.onContextKeysChanged,
    this.focusNode,
  });

  final ReferencePeekController controller;
  final SemiCodeTheme theme;

  /// Caller-owned highlighter for the reference preview text.
  ///
  /// Upstream `ReferencesWidget` renders the preview in an embedded
  /// `CodeEditorWidget` whose model is the target document, so the preview is
  /// tokenized with the target language and the theme's token colour table.
  /// The port has no second editor: this highlighter tokenizes each
  /// `FilePreview.preview(range).value` as standalone text
  /// (`SyntaxHighlighter.spansForText`; the editor's document token cache is
  /// never touched) and the resulting spans are painted on the preview label,
  /// keeping the match highlight on top. Colour comes from the highlighter's
  /// own TextMate colour table, so passing the editor's `widget.highlighter`
  /// gives the preview the same token colours as the code.
  ///
  /// Null (the default) keeps the pre-existing plain-text label.
  final SyntaxHighlighter? previewHighlighter;

  /// The language id [previewHighlighter]'s grammar highlights.
  ///
  /// The preview's target language is read from the resolved target model
  /// when the host knows it ([ReferencePreview.languageId] from
  /// [FilePreview.languageId], else [previewLanguageResolver]) and otherwise
  /// falls back to this value; only previews of this language are tokenized.
  /// Other languages, including `plaintext`/unknown ones, keep the plain label.
  /// When null, the highlighter is applied to any preview whose resolved
  /// language is not `plaintext`/empty.
  ///
  /// A `SyntaxHighlighter` is bound to one grammar, so one editor can colour
  /// previews of its own language; cross-language previews fall back plain.
  final String? previewLanguageId;

  /// Resolves the previewed reference's target language, when the host knows it
  /// (upstream reads it from the target `ITextModel`; the port's
  /// [FilePreview.model] is a language-less buffer [Document], so the language
  /// is preferably attached to the preview itself via [FilePreview.languageId]
  /// / `FileReferences.resolve(resolveLanguage: ...)`).
  ///
  /// A resolver lets a host pass the target language for previews that carry
  /// no [ReferencePreview.languageId]; when both are absent,
  /// [previewLanguageId] (the current editor language) is used. Only previews
  /// whose target language matches [previewLanguageId] are coloured; a
  /// mismatching or unknown target language falls back to plain.
  final ReferencePeekPreviewLanguageResolver? previewLanguageResolver;

  /// When non-null the widget paints itself as a positioned overlay below the
  /// anchor line; when null it fills its parent (the host positions it).
  final ReferencePeekGeometry? geometry;

  /// Override for the peek height in lines. When null the widget follows
  /// `controller.layoutData.heightInLines`, which the bottom height sash
  /// updates (`LayoutData.heightInLines`, default 18).
  final int? heightInLines;

  /// Requests keyboard focus for the peek (upstream
  /// `focusOnReferenceTree()`).
  final bool autofocus;

  /// The `SymbolNavigationService` `hasSymbols` value this widget publishes in
  /// its context-key map (default false). `SymbolNavigationService` is a
  /// separate model (`language/symbol_navigation.dart`); the host passes its
  /// live value here (and rebuilds when it changes) so
  /// [onContextKeysChanged] reports `hasSymbols` together with the peek's own
  /// keys. Upstream's peek widget does not publish `hasSymbols`; this
  /// parameter only makes the port's single view-owned map complete.
  final bool hasSymbols;

  /// `editor.stablePeek` (`editorConfigurationSchema.ts:89-93`): "Keep peek
  /// editors open even when double-clicking their content or when hitting
  /// `Escape`."
  ///
  /// Upstream gates the `closeReferenceSearch` keybinding on
  /// `!config.editor.stablePeek` and `ReferencesController`'s `'open'` branch
  /// on `event.source !== 'editor' || !stablePeek`
  /// ([referencePeekOpenClosesPeek]). This widget owns the tree's Escape
  /// handler, so with [stablePeek] on it leaves Escape unhandled instead of
  /// calling [onClose] — the host's close binding decides (and should not
  /// fire while stable peek is enabled).
  final bool stablePeek;

  /// `closeReferenceSearch`.
  final VoidCallback? onClose;

  /// `ReferencesController.openReference` (`kind: 'goto'`).
  final void Function(OneReference reference)? onOpenReference;

  /// `revealReference` (Enter; mac secondary Cmd+DownArrow):
  /// `ReferenceWidget.revealReference` → `ReferencesController._gotoReference`.
  ///
  /// When omitted, Enter falls back to [onOpenReference] (the port's original
  /// Enter behavior).
  final void Function(OneReference reference)? onRevealReference;

  /// `_gotoReference(element, pinned: true)`: the `kind: 'goto'` reaction when
  /// the controller is in peek mode ([ReferencePeekController.peekMode]).
  ///
  /// In peek mode (upstream `editor.gotoLocation.openInPeek`, Peek Definition)
  /// Enter and a double-click jump to the reference and keep the peek open,
  /// re-anchored at the new selection range (`_widget.show(range)` +
  /// `focusOnReferenceTree`). When omitted, or when `peekMode` is false, the
  /// pre-existing [onRevealReference] / [onOpenReference] behavior stays.
  final void Function(OneReference reference)? onGotoReference;

  /// `openReferenceToSide` (Ctrl+Enter):
  /// `ReferencesController.openReference(reference, true, true)` — open the
  /// focused reference in another pane while the widget stays open.
  ///
  /// When omitted, Ctrl+Enter falls back to [onOpenReference] /
  /// [onRevealReference] (the pre-side-by-side behavior).
  final void Function(OneReference reference)? onOpenReferenceToSide;

  /// `ReferenceWidget.setSelection` → reveal in the preview editor.
  final void Function(OneReference reference)? onPreviewReference;

  /// Publishes the results-tree context keys whenever they change:
  /// `referenceSearchVisible`, `listFocus`, `treeElementCanCollapse`,
  /// `treeElementCanExpand` and `hasSymbols` (see [referencePeekContextKeys]).
  ///
  /// `listFocus` follows this widget's focus node (the tree has keyboard
  /// focus); the collapse/expand keys follow the focused row; `hasSymbols`
  /// echoes [hasSymbols] (the host's `SymbolNavigationService.hasSymbols`).
  /// The host can merge the map into its context key service so the upstream
  /// `when` clauses (`revealReference`/`openReferenceToSide`,
  /// `editor.gotoNextSymbolFromResult`) can be expressed. When the host also
  /// owns a `SymbolNavigationService`, merge its live `{hasSymbols}` map
  /// after this one (or pass the live value as [hasSymbols]) so a symbol walk
  /// that is active while the peek is open is not overwritten with false.
  final ValueChanged<Map<String, Object?>>? onContextKeysChanged;

  final FocusNode? focusNode;

  @override
  State<ReferencePeekWidget> createState() => _ReferencePeekWidgetState();
}

class _ReferencePeekWidgetState extends State<ReferencePeekWidget> {
  late final FocusNode _focusNode =
      widget.focusNode ?? FocusNode(debugLabel: 'ReferencePeekWidget');
  late final bool _ownsFocusNode = widget.focusNode == null;

  /// Most preview texts whose token spans are kept. The tree is a
  /// `ListView.builder`, so only visible rows are tokenized; this bounds the
  /// memory when a peek model has many distinct references and the user
  /// scrolls through it.
  static const int _previewSpanCacheLimit = 128;

  /// Preview text → per-line spans from `SyntaxHighlighter.spansForText`.
  ///
  /// Caching here (rather than in the highlighter) is what keeps repeated
  /// builds — selection changes, controller notifications, scroll — from
  /// re-tokenizing the same preview. The highlighter's per-document cache is
  /// untouched, because its line numbers belong to the editor's document.
  final Map<String, List<List<SyntaxSpan>>> _previewSpanCache =
      <String, List<List<SyntaxSpan>>>{};
  SyntaxHighlighter? _previewCacheHighlighter;
  int? _previewCacheRevision;
  String? _previewCacheLanguageId;
  Listenable? _previewThemeListenable;

  /// Last context-key map passed to `widget.onContextKeysChanged`, so focus
  /// and controller notifications only publish real changes.
  Map<String, Object?>? _lastPublishedContextKeys;

  /// Height-sash drag state: upstream `ZoneWidget` measures the delta from the
  /// drag start against the starting height in lines.
  int _sashDragStartHeightInLines = referencePeekDefaultHeightInLines;
  double _sashDragDeltaY = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    _attachPreviewThemeListener();
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _publishContextKeys();
    });
  }

  @override
  void didUpdateWidget(ReferencePeekWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
    if (!identical(oldWidget.previewHighlighter, widget.previewHighlighter) ||
        oldWidget.previewLanguageId != widget.previewLanguageId ||
        !identical(
          oldWidget.previewLanguageResolver,
          widget.previewLanguageResolver,
        )) {
      _previewSpanCache.clear();
      _previewCacheHighlighter = null;
      _previewCacheRevision = null;
      _previewCacheLanguageId = null;
      _attachPreviewThemeListener();
    }
    if (oldWidget.controller != widget.controller ||
        oldWidget.hasSymbols != widget.hasSymbols ||
        oldWidget.onContextKeysChanged != widget.onContextKeysChanged) {
      _lastPublishedContextKeys = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _publishContextKeys();
      });
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _detachPreviewThemeListener();
    if (_ownsFocusNode) _focusNode.dispose();
    super.dispose();
  }

  /// Follows the highlighter owner's retheme notification when it exposes one
  /// (`SyntaxHighlighter.themeListenable`, for example a `TextMateCodeTheme`
  /// that swapped its grammar/colour table in place). The cached spans are
  /// dropped and the preview repaints with the new colours.
  void _attachPreviewThemeListener() {
    final Listenable? listenable = widget.previewHighlighter?.themeListenable;
    if (identical(_previewThemeListenable, listenable)) return;
    _detachPreviewThemeListener();
    if (listenable == null) return;
    _previewThemeListenable = listenable;
    listenable.addListener(_onPreviewThemeChanged);
  }

  void _detachPreviewThemeListener() {
    final Listenable? listenable = _previewThemeListenable;
    if (listenable != null) {
      listenable.removeListener(_onPreviewThemeChanged);
    }
    _previewThemeListenable = null;
  }

  void _onPreviewThemeChanged() {
    if (!mounted) return;
    // `SyntaxHighlighter.retheme` already dropped the highlighter's document
    // cache; the preview cache lives here and must be cleared as well.
    _previewSpanCache.clear();
    _previewCacheRevision = null;
    setState(() {});
  }

  /// Tokenized spans for [preview], or null when it should stay plain text.
  ///
  /// The cache is validated against the highlighter's identity, its
  /// [SyntaxHighlighter.themeRevision] (bumped by `retheme` and by a changed
  /// `maxTokenizationLineLength`) and the preview language. A cache miss
  /// tokenizes the preview value once with `spansForText`, which also applies
  /// `maxTokenizationLineLength`: an over-long preview line comes back as one
  /// default-foreground span, exactly like the upstream null-tokenization.
  List<List<SyntaxSpan>>? _previewSpansFor(
    OneReference reference,
    ReferencePreview preview,
  ) {
    final SyntaxHighlighter? highlighter = widget.previewHighlighter;
    if (highlighter == null) return null;
    final String? previewLanguage =
        preview.languageId != null && preview.languageId!.isNotEmpty
        ? preview.languageId
        : widget.previewLanguageResolver?.call(reference);
    final String languageId = referencePeekPreviewLanguageId(
      targetLanguage: previewLanguage,
      currentLanguage: widget.previewLanguageId,
    );
    if (!referencePeekPreviewCanHighlight(
      languageId: languageId,
      highlighterLanguageId: widget.previewLanguageId,
    )) {
      return null;
    }
    if (!identical(highlighter, _previewCacheHighlighter) ||
        highlighter.themeRevision != _previewCacheRevision ||
        languageId != _previewCacheLanguageId) {
      _previewSpanCache.clear();
      _previewCacheHighlighter = highlighter;
      _previewCacheRevision = highlighter.themeRevision;
      _previewCacheLanguageId = languageId;
    }
    final List<List<SyntaxSpan>>? cached = _previewSpanCache[preview.value];
    if (cached != null) return cached;
    final List<List<SyntaxSpan>> spans = highlighter.spansForText(
      preview.value,
    );
    if (_previewSpanCache.length >= _previewSpanCacheLimit) {
      // Oldest insertion first: simple bounded LRU-ish eviction.
      _previewSpanCache.remove(_previewSpanCache.keys.first);
    }
    _previewSpanCache[preview.value] = spans;
    return spans;
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {});
    _publishContextKeys();
  }

  /// The context keys for the current peek/tree state (`referenceSearchVisible`,
  /// `listFocus`, `treeElementCanCollapse`, `treeElementCanExpand`). The
  /// widget's focus node stands for the results list's DOM focus.
  Map<String, Object?> _currentContextKeys() => widget.controller.contextKeys(
    listFocus: _focusNode.hasFocus,
    hasSymbols: widget.hasSymbols,
  );

  /// Publishes [ReferencePeekWidget.onContextKeysChanged] when the computed
  /// map differs from the last one published.
  void _publishContextKeys() {
    final ValueChanged<Map<String, Object?>>? publish =
        widget.onContextKeysChanged;
    if (publish == null) return;
    final Map<String, Object?> keys = _currentContextKeys();
    final Map<String, Object?>? previous = _lastPublishedContextKeys;
    if (previous != null && mapEquals(previous, keys)) return;
    _lastPublishedContextKeys = keys;
    publish(keys);
  }

  /// Focus follows keyboard navigation (`WorkbenchAsyncDataTree` keyboard
  /// support); `listFocus` and the collapse/expand context keys derive from it.
  void _onFocusChanged(bool hasFocus) {
    if (!mounted) return;
    setState(() {});
    _publishContextKeys();
  }

  bool _isPressed(LogicalKeyboardKey left, LogicalKeyboardKey right) {
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    return pressed.contains(left) || pressed.contains(right);
  }

  bool _isSideModifierPressed() =>
      _isPressed(
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.controlRight,
      ) ||
      _isPressed(LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaRight) ||
      _isPressed(LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altRight);

  /// `_onTitleClick` (`supportOnTitleClick: true`): clicking the title opens
  /// the focused reference (`_getFocusedReference`), or the focused file
  /// node's first child; Ctrl/Cmd/Alt makes it `kind: 'side'`
  /// (`openReference(element, true, false)`, the peek stays open).
  void _onTitleTap() {
    final OneReference? reference = widget.controller.titleClickReference;
    if (reference == null) return;
    final String kind = referencePeekTitleClickKind(
      ctrl: _isPressed(
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.controlRight,
      ),
      meta: _isPressed(
        LogicalKeyboardKey.metaLeft,
        LogicalKeyboardKey.metaRight,
      ),
      alt: _isPressed(LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altRight),
    );
    final void Function(OneReference reference)? toSide =
        widget.onOpenReferenceToSide;
    if (kind == 'side' && toSide != null) {
      toSide(reference);
      return;
    }
    widget.onOpenReference?.call(reference);
  }

  /// `onDidOpen` with `pinned: true` → `kind: 'goto'`:
  /// `_gotoReference(element, true)` in peek mode, `openReference(element,
  /// false, true)` otherwise.
  void _gotoReference(OneReference reference) {
    if (widget.controller.peekMode && widget.onGotoReference != null) {
      widget.onGotoReference!.call(reference);
      return;
    }
    widget.onOpenReference?.call(reference);
  }

  /// A single click on a reference row: `onDidOpen` with `pinned: false,
  /// sideBySide: false` → `kind: 'show'` (`_revealReference` only). With
  /// Ctrl/Cmd/Alt held, upstream sets `sideBySide: true` → `kind: 'side'`
  /// (`openReference(element, true, false)`, the peek stays open).
  void _onReferenceTap(OneReference reference) {
    widget.controller.select(reference);
    if (_isSideModifierPressed() && widget.onOpenReferenceToSide != null) {
      widget.onOpenReferenceToSide!.call(reference);
      return;
    }
    widget.onPreviewReference?.call(reference);
  }

  /// A double-click on a reference row: `onDidOpen` with `pinned: true` →
  /// `kind: 'goto'` (Enter and double-click share the same reaction), unless a
  /// side modifier is held (`sideBySide: true` → `kind: 'side'`).
  void _onReferenceDoubleTap(OneReference reference) {
    widget.controller.select(reference);
    if (_isSideModifierPressed() && widget.onOpenReferenceToSide != null) {
      widget.onOpenReferenceToSide!.call(reference);
      return;
    }
    _gotoReference(reference);
  }

  /// `list.focusDown` / `list.focusUp` (`selectionNavigation: true`): move the
  /// focused row; a newly focused reference is revealed in the preview
  /// (upstream `onSelectionFromKeyboard` → `'show'`).
  void _moveFocusedRow({required bool next}) {
    final ReferencePeekController controller = widget.controller;
    final ReferencePeekRow? previous = controller.focusedRow;
    final ReferencePeekRow? row = controller.moveFocusRow(next: next);
    final OneReference? reference = row?.reference;
    if (reference != null && !identical(previous?.reference, reference)) {
      widget.onPreviewReference?.call(reference);
    }
  }

  /// `list.expand` (`RightArrow`): expanding an already expanded file node
  /// moves focus to its first child reference, which becomes the selection
  /// (`onSelectionFromKeyboard` → `'show'`).
  void _expandFocusedRow() {
    final ReferencePeekController controller = widget.controller;
    final ReferencePeekRow? previous = controller.focusedRow;
    final ReferencePeekRow? row = controller.expandFocusedRow();
    final OneReference? reference = row?.reference;
    if (reference != null && !identical(previous?.reference, reference)) {
      widget.onPreviewReference?.call(reference);
    }
  }

  /// `list.toggleExpand` (`Space`): on a reference (not collapsible) upstream
  /// falls back to `selectElement`, which selects and reveals it.
  void _toggleFocusedRow() {
    final ReferencePeekRow? row = widget.controller.toggleExpandFocusedRow();
    final OneReference? reference = row?.reference;
    if (reference != null) widget.onPreviewReference?.call(reference);
  }

  /// `revealReference`: reveal the focused reference. Falls back to the older
  /// `onOpenReference` callback when no dedicated reveal callback is supplied.
  ///
  /// In peek mode (`controller.peekMode`) `ReferenceWidget.revealReference`
  /// reveals the preview first (`_revealReference(reference, false)`) and then
  /// fires `kind: 'goto'`, which is `_gotoReference(element, pinned: true)`:
  /// [ReferencePeekWidget.onGotoReference] keeps the peek open and re-anchors
  /// it. Without that callback, the pre-existing reveal path stays.
  void _revealSelected() {
    final ReferencePeekController controller = widget.controller;
    final OneReference? reference = controller.focusedReference;
    if (reference == null) return;
    if (!identical(controller.selected, reference)) {
      controller.select(reference);
    }
    if (controller.peekMode && widget.onGotoReference != null) {
      widget.onPreviewReference?.call(reference);
      widget.onGotoReference!.call(reference);
      return;
    }
    final void Function(OneReference reference)? reveal =
        widget.onRevealReference ?? widget.onOpenReference;
    reveal?.call(reference);
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final ReferencePeekController controller = widget.controller;
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final bool ctrl =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final bool meta =
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      // `closeReferenceSearch` (Escape / Shift+Escape).
      // Upstream's binding carries `!config.editor.stablePeek`, so while
      // stable peek is on Escape must not close the peek. Leave the key
      // unhandled so the host's keybinding layer decides, like upstream not
      // having a matching rule.
      if (widget.stablePeek) return KeyEventResult.ignored;
      widget.onClose?.call();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f4) {
      // `goToNextReference` (F4) / `goToPreviousReference` (Shift+F4).
      controller.nextOrPrevious(next: !shift);
      return KeyEventResult.handled;
    }
    // `revealReference` / `openReferenceToSide` `when`:
    // `referenceSearchVisible && WorkbenchListFocusContextKey &&
    // !treeElementCanCollapse && !treeElementCanExpand`. This key handler only
    // runs while the list has focus, so the remaining gate is the focused
    // node's collapse/expand state.
    final bool referenceFocused =
        !controller.treeElementCanCollapse && !controller.treeElementCanExpand;
    if (key == LogicalKeyboardKey.enter) {
      // `openReferenceToSide` (Ctrl+Enter; upstream `CtrlCmd+Enter` with the
      // mac override `WinCtrl+Enter`, where `WinCtrl` is Control).
      final void Function(OneReference reference)? toSide =
          widget.onOpenReferenceToSide;
      if (ctrl && toSide != null) {
        final OneReference? reference = controller.focusedReference;
        if (reference != null) {
          if (!identical(controller.selected, reference)) {
            controller.select(reference);
          }
          toSide(reference);
        }
        return KeyEventResult.handled;
      }
      if (!referenceFocused) {
        // `revealReference` is disabled while a collapsible file node has
        // focus; `list.select` only selects the file node (the tree does not
        // toggle on Enter because `expandOnlyOnTwistieClick` defaults to true).
        return KeyEventResult.handled;
      }
      // `revealReference` (Enter).
      _revealSelected();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown &&
        meta &&
        currentMonacoOperatingSystem() == MonacoOperatingSystem.mac) {
      // `revealReference`'s mac secondary chord (`KeyMod.CtrlCmd |
      // KeyCode.DownArrow` = Cmd+DownArrow).
      if (referenceFocused) _revealSelected();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown && meta) {
      // Port behavior kept by the existing widget test: the mac secondary
      // chord's meta modifier stands for `goToNextReference` outside mac.
      controller.nextOrPrevious(next: true);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      // `list.focusDown` / `list.focusUp`: move the focused tree row (not
      // `goToNextOrPreviousReference`, which is F4 / Shift+F4).
      _moveFocusedRow(next: key == LogicalKeyboardKey.arrowDown);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      // `list.collapse`.
      controller.collapseFocusedRow();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      // `list.expand`.
      _expandFocusedRow();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space) {
      // `list.toggleExpand`.
      _toggleFocusedRow();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final ReferencePeekController controller = widget.controller;
    final ReferencePeekColors colors = ReferencePeekColors.of(widget.theme);
    final Widget panel = Focus(
      focusNode: _focusNode,
      onFocusChange: _onFocusChanged,
      onKeyEvent: _handleKey,
      child: Semantics(
        container: true,
        liveRegion: true,
        label: controller.ariaMessage,
        child: _buildPanel(controller, colors),
      ),
    );
    final ReferencePeekGeometry? geometry = widget.geometry;
    if (geometry == null) return panel;
    final ReferencePeekPlacement placement = referencePeekPlacement(
      geometry: geometry,
      heightInLines:
          widget.heightInLines ?? controller.layoutData.heightInLines,
    );
    return Positioned(
      key: const ValueKey<String>('monaco-reference-peek-positioned'),
      left: placement.left,
      top: placement.top,
      width: placement.width,
      height: placement.height,
      child: panel,
    );
  }

  Widget _buildPanel(
    ReferencePeekController controller,
    ReferencePeekColors colors,
  ) {
    return Container(
      key: const ValueKey<String>('monaco-reference-peek'),
      decoration: BoxDecoration(
        color: colors.resultsBackground,
        border: Border.symmetric(
          horizontal: BorderSide(color: colors.frame),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _buildHead(controller, colors),
          Expanded(
            // `toggleWidget` shows the widget before `modelPromise` resolves
            // (`setTitle("Loading...")` + `show`); the tree/preview containers
            // stay hidden until `setModel` (`ReferencesWidget._onNewModel`),
            // so the pending body is empty, not the `No results` message.
            child: controller.isLoading
                ? const SizedBox(
                    key: ValueKey<String>('monaco-reference-peek-loading'),
                  )
                : controller.isEmpty
                ? _buildNoResults(colors)
                : _buildBody(controller, colors),
          ),
          if (widget.geometry != null)
            _buildHeightResizeSash(controller, colors),
        ],
      ),
    );
  }

  Widget _buildHead(
    ReferencePeekController controller,
    ReferencePeekColors colors,
  ) {
    // `ReferencesController.toggleWidget`: `_widget.setTitle(nls.localize(
    // 'labelLoading', "Loading..."));` before the model promise resolves.
    final bool loading = controller.isLoading;
    final OneReference? selected = controller.selected;
    final String primary = loading
        ? referencePeekLoadingTitle
        : selected == null
        ? referencePeekInMemoryTitle
        : referencePeekPrimaryHeading(selected);
    final String secondary = loading || selected == null
        ? ''
        : referencePeekSecondaryHeading(selected);
    final double headHeight = (widget.geometry?.anchorLineHeight ?? 18) * 1.2;
    return Container(
      key: const ValueKey<String>('monaco-reference-peek-head'),
      color: colors.head,
      height: headHeight.ceilToDouble(),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: SemiGestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _onTitleTap,
              child: Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      primary,
                      key: const ValueKey<String>(
                        'monaco-reference-peek-title',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.primaryHeading,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (secondary.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        secondary,
                        key: const ValueKey<String>(
                          'monaco-reference-peek-subtitle',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.secondaryHeading,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (controller.metaTitle.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                controller.metaTitle,
                key: const ValueKey<String>('monaco-reference-peek-meta'),
                style: TextStyle(
                  color: colors.secondaryHeading,
                  fontSize: 11,
                ),
              ),
            ),
          // `peekview.close` action (`_fillHead` pushes a close action).
          IconButton(
            key: const ValueKey<String>('monaco-reference-peek-close'),
            icon: CodiconIcon.byName(
              'close',
              size: 12,
              color: colors.primaryHeading,
            ),
            tooltip: 'Close (Escape)',
            splashRadius: 12,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 20, height: 20),
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }

  Widget _buildNoResults(ReferencePeekColors colors) {
    // `.messages` pane: centered, `padding: 3em 0`.
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          referencePeekNoResultsMessage,
          key: const ValueKey<String>('monaco-reference-peek-message'),
          style: TextStyle(color: colors.lineForeground, fontSize: 12),
        ),
      ),
    );
  }

  Widget _buildBody(
    ReferencePeekController controller,
    ReferencePeekColors colors,
  ) {
    // The tree occupies the split's right view (`LayoutData.ratio` is the
    // preview width); without an embedded preview the tree gets the full body.
    return Semantics(
      container: true,
      label: referencePeekTreeAriaLabel,
      child: ListView.builder(
        key: const ValueKey<String>('monaco-reference-peek-tree'),
        padding: EdgeInsets.zero,
        itemExtent: referencePeekRowHeight,
        itemCount: controller.rows.length,
        itemBuilder: (BuildContext context, int index) {
          final ReferencePeekRow row = controller.rows[index];
          return row.isFile
              ? _buildFileRow(controller, colors, row.group!)
              : _buildReferenceRow(controller, colors, row.reference!);
        },
      ),
    );
  }

  /// `ZoneWidget`'s bottom height sash (`PeekViewWidget` is created with
  /// `isResizeable: true`): dragging reports the total delta since the drag
  /// start, which `ZoneWidget` rounds toward zero and keeps strictly inside
  /// `(5, 35)` lines. The resolved height lives in `LayoutData.heightInLines`
  /// and the overlay's next placement reads it.
  Widget _buildHeightResizeSash(
    ReferencePeekController controller,
    ReferencePeekColors colors,
  ) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeUpDown,
      child: SemiGestureDetector(
        key: const ValueKey<String>('monaco-reference-peek-resize-sash'),
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (DragStartDetails details) {
          _sashDragStartHeightInLines = controller.layoutData.heightInLines;
          _sashDragDeltaY = 0;
        },
        onVerticalDragUpdate: (DragUpdateDetails details) {
          _sashDragDeltaY += details.delta.dy;
          controller.dragVerticalSash(
            startHeightInLines: _sashDragStartHeightInLines,
            deltaY: _sashDragDeltaY,
            lineHeight: widget.geometry?.anchorLineHeight ?? 18,
          );
        },
        onVerticalDragEnd: (DragEndDetails details) {
          _sashDragDeltaY = 0;
        },
        onVerticalDragCancel: () {
          _sashDragDeltaY = 0;
        },
        child: SizedBox(
          height: 6,
          child: Center(child: Container(height: 1, color: colors.frame)),
        ),
      ),
    );
  }

  /// Wraps a tree row in the `Draggable` that upstream's `dnd:` tree option
  /// adds (`referencesWidget.ts:381` → `ReferencesDragAndDrop`).
  ///
  /// Only elements with an upstream `getDragURI` target become draggable: a
  /// null payload returns [child] unchanged, so rows whose element maps to
  /// nothing (upstream `getDragURI` → `null`, e.g. the root `ReferencesModel`)
  /// keep no drag handle at all. The payload is upstream's `onDragStart` write
  /// mapped by [referencePeekDragTransfer] — `ResourceURLs` JSON plus the
  /// newline-joined `text/plain` list — handed to Flutter's drag system as one
  /// [EditorDataTransfer], the type the editor's `DragTarget<Object>` and a
  /// host drop handler consume through `EditorDataTransfer.tryFrom`.
  ///
  /// Click and keyboard behaviour stay on the inner `SemiGestureDetector`
  /// (tap / double-tap / arrow-key row walking are untouched): the drag
  /// recognizer only wins the arena once the pointer moves past the touch
  /// slop, and taps resolve before it.
  ///
  /// Flutter approximations:
  ///  * No native drag ghost or drag label (MON-F-15): [feedback] re-renders
  ///    the row in the overlay, and upstream `getDragLabel`'s `', '`-joined
  ///    basenames have no browser image to attach to.
  ///  * `affinity: Axis.horizontal`: the peek tree is a vertically scrolling
  ///    `ListView`, and Flutter documents that a null- or vertical-affinity
  ///    `Draggable` out-competes the `Scrollable` for vertical gestures.
  ///    Horizontal (or diagonal) pointer motion starts the row drag; vertical
  ///    motion keeps scrolling the tree. Upstream lists never scroll by
  ///    pointer drag, so there is no upstream behaviour for that case.
  ///  * Upstream keeps the original row in the list while dragging;
  ///    Flutter's default `childWhenDragging` does the same.
  Widget _rowDrag({
    required ValueKey<String> key,
    required List<Object> elements,
    required Widget child,
  }) {
    final EditorDataTransfer? payload = referencePeekDragTransfer(
      const ReferencePeekDragAndDrop().onDragStart(elements),
    );
    if (payload == null) return child;
    return Draggable<Object>(
      key: key,
      data: payload,
      affinity: Axis.horizontal,
      feedback: SizedBox(
        height: referencePeekRowHeight,
        width: widget.geometry?.viewportWidth,
        child: Material(type: MaterialType.transparency, child: child),
      ),
      child: child,
    );
  }

  Widget _buildFileRow(
    ReferencePeekController controller,
    ReferencePeekColors colors,
    FileReferences group,
  ) {
    final bool collapsed = controller.isCollapsed(group);
    final bool focused = controller.isGroupFocused(group);
    // `AccessibilityProvider.getAriaLabel(element)` is the row's accessible
    // name, so the rendered children are excluded from the semantics tree.
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: group.ariaMessage,
      child: _rowDrag(
        key: ValueKey<String>('monaco-reference-peek-file-drag-${group.uri}'),
        elements: <Object>[group],
        child: SemiGestureDetector(
          key: ValueKey<String>('monaco-reference-peek-file-${group.uri}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => controller.toggleGroup(group),
          child: Container(
            color: focused ? colors.selectionBackground : null,
            padding: const EdgeInsets.only(left: 4, right: 8),
            child: Row(
              children: <Widget>[
                // `IconLabel`'s expand/collapse twistie.
                CodiconIcon.byName(
                  collapsed ? 'chevron-right' : 'chevron-down',
                  size: 14,
                  color: colors.fileForeground,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    uriBasename(group.uri),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.fileForeground,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    _uriDirname(group.uri),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.lineForeground,
                      fontSize: 11,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // `CountBadge` in `.count` (`margin-right: 12px`).
                Text(
                  '${group.children.length}',
                  key: ValueKey<String>(
                    'monaco-reference-peek-count-${group.uri}',
                  ),
                  style: TextStyle(color: colors.lineForeground, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReferenceRow(
    ReferencePeekController controller,
    ReferencePeekColors colors,
    OneReference reference,
  ) {
    final bool selected = controller.isReferenceHighlighted(reference);
    final Color foreground = selected
        ? colors.selectionForeground
        : colors.lineForeground;
    final ReferencePreview? preview = referencePeekPreview(reference);
    // `AccessibilityProvider.getAriaLabel(element)` replaces the rendered
    // label for screen readers (the visible label is the preview line).
    return Semantics(
      container: true,
      selected: selected,
      excludeSemantics: true,
      label: reference.ariaMessage,
      child: _rowDrag(
        key: ValueKey<String>('monaco-reference-peek-ref-drag-${reference.id}'),
        elements: <Object>[reference],
        child: SemiGestureDetector(
          key: ValueKey<String>('monaco-reference-peek-ref-${reference.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => _onReferenceTap(reference),
          onDoubleTap: () => _onReferenceDoubleTap(reference),
          child: Container(
            color: selected ? colors.selectionBackground : null,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.centerLeft,
            child: _buildReferenceLabel(reference, preview, foreground, colors),
          ),
        ),
      ),
    );
  }

  Widget _buildReferenceLabel(
    OneReference reference,
    ReferencePreview? preview,
    Color foreground,
    ReferencePeekColors colors,
  ) {
    if (preview == null || preview.value.isEmpty) {
      // Upstream falls back to `basename:line:column` when the resource could
      // not be resolved or the preview value is empty.
      return Text(
        referencePeekFallbackLabel(reference),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: foreground, fontSize: 12),
      );
    }
    final String value = preview.value;
    final int start = preview.highlightStart.clamp(0, value.length);
    final int end = preview.highlightEnd.clamp(start, value.length);
    final List<List<SyntaxSpan>>? syntaxSpans = _previewSpansFor(
      reference,
      preview,
    );
    if (syntaxSpans != null) {
      // Tokenized preview: upstream's embedded editor paints the target
      // model's tokens with the theme's colour table, while the tree label's
      // `.referenceMatch .highlight` background stays on the matched text.
      return Text.rich(
        TextSpan(
          children: _syntaxPreviewSpans(
            value,
            syntaxSpans,
            start,
            end,
            colors.matchHighlight,
          ),
          style: TextStyle(color: foreground, fontSize: 12),
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    return Text.rich(
      TextSpan(
        children: <InlineSpan>[
          if (start > 0) TextSpan(text: value.substring(0, start)),
          // `.referenceMatch .highlight` uses
          // `peekViewResult.matchHighlightBackground`.
          TextSpan(
            text: value.substring(start, end),
            style: TextStyle(backgroundColor: colors.matchHighlight),
          ),
          if (end < value.length) TextSpan(text: value.substring(end)),
        ],
        style: TextStyle(color: foreground, fontSize: 12),
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// One styled run of the tokenized preview label, before it becomes a
/// `TextSpan`.
class _PreviewRun {
  _PreviewRun(this.text, this.style);

  String text;
  TextStyle? style;
}

/// Splits [value] into styled runs for the tokenized preview label.
///
/// [lineSpans] is the per-line output of `SyntaxHighlighter.spansForText` for
/// [value]; its offsets are line-relative. Runs are split at token boundaries
/// and at the match-highlight boundaries ([highlightStart] / [highlightEnd]
/// are offsets into [value]), so `peekViewResult.matchHighlightBackground` is
/// painted on top of the token foreground/font style without losing it. Line
/// breaks stay as unstyled runs, preserving the label's multi-line structure.
List<InlineSpan> _syntaxPreviewSpans(
  String value,
  List<List<SyntaxSpan>> lineSpans,
  int highlightStart,
  int highlightEnd,
  Color matchHighlight,
) {
  final List<_PreviewRun> runs = <_PreviewRun>[];
  final List<String> rawLines = value.split('\n');
  int lineStart = 0;
  for (int lineIndex = 0; lineIndex < rawLines.length; lineIndex++) {
    final String rawLine = rawLines[lineIndex];
    final String line = rawLine.endsWith('\r') && rawLine.isNotEmpty
        ? rawLine.substring(0, rawLine.length - 1)
        : rawLine;
    final List<SyntaxSpan> spans = lineIndex < lineSpans.length
        ? lineSpans[lineIndex]
        : const <SyntaxSpan>[];
    int cursor = 0;
    for (final SyntaxSpan span in spans) {
      final int spanStart = span.start.clamp(cursor, line.length);
      final int spanEnd = span.end.clamp(spanStart, line.length);
      if (spanStart > cursor) {
        _appendPreviewRun(
          runs,
          line.substring(cursor, spanStart),
          lineStart + cursor,
          null,
          highlightStart,
          highlightEnd,
          matchHighlight,
        );
      }
      if (spanEnd > spanStart) {
        _appendPreviewRun(
          runs,
          line.substring(spanStart, spanEnd),
          lineStart + spanStart,
          span,
          highlightStart,
          highlightEnd,
          matchHighlight,
        );
      }
      cursor = spanEnd;
    }
    if (cursor < line.length) {
      _appendPreviewRun(
        runs,
        line.substring(cursor),
        lineStart + cursor,
        null,
        highlightStart,
        highlightEnd,
        matchHighlight,
      );
    }
    if (line.length < rawLine.length) {
      // A trailing CR is part of the value but not of the tokenized line.
      _appendPreviewRun(
        runs,
        rawLine.substring(line.length),
        lineStart + line.length,
        null,
        highlightStart,
        highlightEnd,
        matchHighlight,
      );
    }
    lineStart += rawLine.length;
    if (lineIndex < rawLines.length - 1) {
      _appendPreviewRun(
        runs,
        '\n',
        lineStart,
        null,
        highlightStart,
        highlightEnd,
        matchHighlight,
      );
      lineStart++;
    }
  }
  return <InlineSpan>[
    for (final _PreviewRun run in runs)
      TextSpan(text: run.text, style: run.style),
  ];
}

/// Splits [text] (which starts at [startOffset] in the preview value) at the
/// match-highlight boundaries and appends styled runs.
void _appendPreviewRun(
  List<_PreviewRun> runs,
  String text,
  int startOffset,
  SyntaxSpan? span,
  int highlightStart,
  int highlightEnd,
  Color matchHighlight,
) {
  if (text.isEmpty) return;
  int cursor = 0;
  while (cursor < text.length) {
    final int global = startOffset + cursor;
    final bool highlighted = global >= highlightStart && global < highlightEnd;
    int next = text.length;
    if (highlighted) {
      final int boundary = highlightEnd - startOffset;
      if (boundary < next) next = boundary;
    } else if (global < highlightStart) {
      final int boundary = highlightStart - startOffset;
      if (boundary < next) next = boundary;
    }
    if (next <= cursor) next = text.length;
    _addPreviewRun(
      runs,
      text.substring(cursor, next),
      _previewRunStyle(span, highlighted, matchHighlight),
    );
    cursor = next;
  }
}

/// Style of one preview run: token foreground/font style, with the match
/// highlight background on top (a token's own background is used outside the
/// match). Null means the run inherits the label's base style.
TextStyle? _previewRunStyle(
  SyntaxSpan? span,
  bool highlighted,
  Color matchHighlight,
) {
  if (span == null && !highlighted) return null;
  final List<TextDecoration> decorations = <TextDecoration>[];
  if (span != null) {
    if (span.isUnderline) decorations.add(TextDecoration.underline);
    if (span.isStrikethrough) decorations.add(TextDecoration.lineThrough);
  }
  return TextStyle(
    color: span == null ? null : Color(span.foreground),
    backgroundColor: highlighted
        ? matchHighlight
        : (span?.background == null ? null : Color(span!.background!)),
    fontStyle: span != null && span.isItalic ? FontStyle.italic : null,
    fontWeight: span != null && span.isBold ? FontWeight.bold : null,
    decoration: decorations.isEmpty
        ? null
        : TextDecoration.combine(decorations),
  );
}

void _addPreviewRun(List<_PreviewRun> runs, String text, TextStyle? style) {
  if (text.isEmpty) return;
  if (runs.isNotEmpty && runs.last.style == style) {
    runs.last.text += text;
  } else {
    runs.add(_PreviewRun(text, style));
  }
}

/// Positions [ReferencePeekWidget] below the editor's anchor line.
///
/// Convenience wrapper for hosts that render the peek inside the editor's
/// overlay `Stack`; a host that already positions its overlays can use
/// [ReferencePeekWidget] directly with a null `geometry`.
class ReferencePeekOverlay extends StatelessWidget {
  const ReferencePeekOverlay({
    super.key,
    required this.controller,
    required this.theme,
    required this.geometry,
    this.previewHighlighter,
    this.previewLanguageId,
    this.previewLanguageResolver,
    this.heightInLines,
    this.autofocus = false,
    this.hasSymbols = false,
    this.stablePeek = false,
    this.onClose,
    this.onOpenReference,
    this.onRevealReference,
    this.onGotoReference,
    this.onOpenReferenceToSide,
    this.onPreviewReference,
    this.onContextKeysChanged,
  });

  final ReferencePeekController controller;
  final SemiCodeTheme theme;
  final ReferencePeekGeometry geometry;

  /// Tokenizes the preview labels; see [ReferencePeekWidget.previewHighlighter].
  final SyntaxHighlighter? previewHighlighter;

  /// The language [previewHighlighter]'s grammar highlights; see
  /// [ReferencePeekWidget.previewLanguageId].
  final String? previewLanguageId;

  /// Target-language resolver for previews; see
  /// [ReferencePeekWidget.previewLanguageResolver].
  final ReferencePeekPreviewLanguageResolver? previewLanguageResolver;
  final int? heightInLines;
  final bool autofocus;
  final bool hasSymbols;
  final bool stablePeek;
  final VoidCallback? onClose;
  final void Function(OneReference reference)? onOpenReference;
  final void Function(OneReference reference)? onRevealReference;
  final void Function(OneReference reference)? onGotoReference;
  final void Function(OneReference reference)? onOpenReferenceToSide;
  final void Function(OneReference reference)? onPreviewReference;
  final ValueChanged<Map<String, Object?>>? onContextKeysChanged;

  @override
  Widget build(BuildContext context) {
    return ReferencePeekWidget(
      controller: controller,
      theme: theme,
      geometry: geometry,
      previewHighlighter: previewHighlighter,
      previewLanguageId: previewLanguageId,
      previewLanguageResolver: previewLanguageResolver,
      heightInLines: heightInLines,
      autofocus: autofocus,
      hasSymbols: hasSymbols,
      stablePeek: stablePeek,
      onClose: onClose,
      onOpenReference: onOpenReference,
      onRevealReference: onRevealReference,
      onGotoReference: onGotoReference,
      onOpenReferenceToSide: onOpenReferenceToSide,
      onPreviewReference: onPreviewReference,
      onContextKeysChanged: onContextKeysChanged,
    );
  }
}
