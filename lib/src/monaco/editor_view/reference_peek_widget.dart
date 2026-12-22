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
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../codicon/codicon_widget.dart';
import '../commands/keybinding.dart' show MonacoOperatingSystem;
import '../input/flutter_keymap.dart' show currentMonacoOperatingSystem;
import '../language/navigation.dart' show referenceSearchVisibleContextKey;
import '../language/references_model.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'semi_code_view.dart' show SemiCodeTheme;
import 'syntax_highlighter.dart';

/// `Delegate.getHeight()` (`referencesTree.ts`): every row is 23px tall.
const double referencePeekRowHeight = 23;

/// `LayoutData.heightInLines` default (`referencesWidget.ts`).
const int referencePeekDefaultHeightInLines = 18;

/// `LayoutData.ratio` default (`referencesWidget.ts`): the preview pane gets
/// 70% of the width, the tree the remaining 30%.
const double referencePeekDefaultRatio = 0.7;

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
/// [Document], which carries no language id, so the host supplies the target
/// language when it knows it; otherwise the current editor language is used
/// ([ReferencePeekWidget.previewLanguageId]).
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

/// Context keys `ReferencesController` publishes while the peek is visible.
///
/// `referenceSearchVisible` is set in `toggleWidget` and reset in
/// `closeWidget`/`dispose`; the F4 / Shift+F4 / Escape bindings are gated on
/// it (see `language/navigation.dart`).
Map<String, Object?> referencePeekContextKeys({required bool visible}) =>
    <String, Object?>{referenceSearchVisibleContextKey: visible};

/// Context keys `SymbolNavigationService` publishes (`symbolNavigation.ts`):
/// `hasSymbols` is true while a "goto" result with several locations waits for
/// keyboard confirmation, and gates `editor.gotoNextSymbolFromResult` and its
/// `.cancel` companion.
Map<String, Object?> referenceSymbolNavigationContextKeys({
  required bool hasSymbols,
}) => <String, Object?>{'hasSymbols': hasSymbols};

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

/// `ReferencesController` state the widget renders and the host drives.
///
/// Mirrors the fields upstream keeps on the controller: the model, the widget
/// anchor range, the currently revealed reference and the tree's collapse
/// state. Navigation goes through `ReferencesModel.nextOrPreviousReference`
/// exactly like `goToNextOrPreviousReference`.
class ReferencePeekController extends ChangeNotifier {
  ReferencePeekController({
    required this.model,
    Range? anchor,
    OneReference? selected,
    Set<String>? collapsedGroups,
    bool isOpen = true,
  }) : _collapsedGroups = <String>{...?collapsedGroups} {
    _anchor = anchor;
    _selected = selected;
    _isOpen = isOpen;
  }

  final ReferencesModel model;

  Range? _anchor;
  OneReference? _selected;
  final Set<String> _collapsedGroups;
  late bool _isOpen;

  /// The range the peek was opened at (`ReferenceWidget.position`).
  Range? get anchor => _anchor;

  /// The reference whose preview is revealed (`_revealedReference`).
  OneReference? get selected => _selected;

  /// Whether the widget is open (`ReferencesController._widget != null`).
  bool get isOpen => _isOpen;

  bool get isEmpty => model.isEmpty;

  /// `setMetaTitle` value.
  String get metaTitle => referencePeekMetaTitle(model);

  /// `ReferencesModel.ariaMessage`.
  String get ariaMessage => model.ariaMessage;

  /// The flattened tree rows for the current collapse state.
  List<ReferencePeekRow> get rows =>
      referencePeekRows(model, collapsedGroups: _collapsedGroups);

  /// Whether [group] is collapsed in the results tree.
  bool isCollapsed(FileReferences group) => _collapsedGroups.contains(group.uri);

  /// Toggles one file node (`TreeElementCollapseState` on a `FileReferences`).
  void toggleGroup(FileReferences group) {
    if (model.groups.length == 1) return; // single-file results have no node
    if (!_collapsedGroups.remove(group.uri)) _collapsedGroups.add(group.uri);
    notifyListeners();
  }

  /// `ReferenceWidget.setSelection`: reveals [reference] and selects it in the
  /// tree.
  void select(OneReference? reference) {
    if (identical(_selected, reference)) return;
    _selected = reference;
    notifyListeners();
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

  /// `ReferencesController.closeWidget`: resets the visible state and stops
  /// notifying. The host clears `referenceSearchVisible` in the same step.
  void close() {
    if (!_isOpen) return;
    _isOpen = false;
    notifyListeners();
  }

  /// Re-opens a closed controller (the host opens a fresh peek per request;
  /// kept for symmetry with `toggleWidget`).
  void reopen({Range? anchor, OneReference? selected}) {
    _isOpen = true;
    if (anchor != null) _anchor = anchor;
    if (selected != null) _selected = selected;
    notifyListeners();
  }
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
    this.heightInLines = referencePeekDefaultHeightInLines,
    this.autofocus = false,
    this.onClose,
    this.onOpenReference,
    this.onRevealReference,
    this.onOpenReferenceToSide,
    this.onPreviewReference,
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
  /// when the host knows it ([previewLanguageResolver]) and otherwise falls
  /// back to this value; only previews of this language are tokenized. Other
  /// languages, including `plaintext`/unknown ones, keep the plain label. When
  /// null, the highlighter is applied to any preview whose resolved language is
  /// not `plaintext`/empty.
  ///
  /// A `SyntaxHighlighter` is bound to one grammar, so one editor can colour
  /// previews of its own language; cross-language previews fall back plain.
  final String? previewLanguageId;

  /// Resolves the previewed reference's target language, when the host knows it
  /// (upstream reads it from the target `ITextModel`; the port's
  /// [FilePreview.model] is a language-less buffer [Document]).
  ///
  /// When omitted, [previewLanguageId] (the current editor language) is used
  /// for every preview. A resolver lets a host pass the target language so
  /// only previews whose target language matches [previewLanguageId] are
  /// coloured; a mismatching or unknown target language falls back to plain.
  final ReferencePeekPreviewLanguageResolver? previewLanguageResolver;

  /// When non-null the widget paints itself as a positioned overlay below the
  /// anchor line; when null it fills its parent (the host positions it).
  final ReferencePeekGeometry? geometry;

  final int heightInLines;

  /// Requests keyboard focus for the peek (upstream
  /// `focusOnReferenceTree()`).
  final bool autofocus;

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

  /// `openReferenceToSide` (Ctrl+Enter):
  /// `ReferencesController.openReference(reference, true, true)` — open the
  /// focused reference in another pane while the widget stays open.
  ///
  /// When omitted, Ctrl+Enter falls back to [onOpenReference] /
  /// [onRevealReference] (the pre-side-by-side behavior).
  final void Function(OneReference reference)? onOpenReferenceToSide;

  /// `ReferenceWidget.setSelection` → reveal in the preview editor.
  final void Function(OneReference reference)? onPreviewReference;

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
    final String languageId = referencePeekPreviewLanguageId(
      targetLanguage: widget.previewLanguageResolver?.call(reference),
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
    if (mounted) setState(() {});
  }

  /// `revealReference`: reveal the focused reference. Falls back to the older
  /// `onOpenReference` callback when no dedicated reveal callback is supplied.
  void _revealSelected() {
    final OneReference? reference = widget.controller.selected;
    if (reference == null) return;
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
      widget.onClose?.call();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f4) {
      // `goToNextReference` (F4) / `goToPreviousReference` (Shift+F4).
      controller.nextOrPrevious(next: !shift);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter) {
      // `openReferenceToSide` (Ctrl+Enter; upstream `CtrlCmd+Enter` with the
      // mac override `WinCtrl+Enter`, where `WinCtrl` is Control).
      final void Function(OneReference reference)? toSide =
          widget.onOpenReferenceToSide;
      if (ctrl && toSide != null) {
        final OneReference? reference = controller.selected;
        if (reference != null) toSide(reference);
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
      _revealSelected();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.arrowUp) {
      controller.nextOrPrevious(next: key == LogicalKeyboardKey.arrowDown);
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
      heightInLines: widget.heightInLines,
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
            child: controller.isEmpty
                ? _buildNoResults(colors)
                : _buildBody(controller, colors),
          ),
        ],
      ),
    );
  }

  Widget _buildHead(
    ReferencePeekController controller,
    ReferencePeekColors colors,
  ) {
    final OneReference? selected = controller.selected;
    final String primary = selected == null
        ? referencePeekInMemoryTitle
        : referencePeekPrimaryHeading(selected);
    final String secondary = selected == null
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

  Widget _buildFileRow(
    ReferencePeekController controller,
    ReferencePeekColors colors,
    FileReferences group,
  ) {
    final bool collapsed = controller.isCollapsed(group);
    // `AccessibilityProvider.getAriaLabel(element)` is the row's accessible
    // name, so the rendered children are excluded from the semantics tree.
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: group.ariaMessage,
      child: GestureDetector(
        key: ValueKey<String>('monaco-reference-peek-file-${group.uri}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => controller.toggleGroup(group),
        child: Padding(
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
    );
  }

  Widget _buildReferenceRow(
    ReferencePeekController controller,
    ReferencePeekColors colors,
    OneReference reference,
  ) {
    final bool selected = identical(controller.selected, reference);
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
      child: GestureDetector(
        key: ValueKey<String>('monaco-reference-peek-ref-${reference.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          controller.select(reference);
          widget.onPreviewReference?.call(reference);
        },
        onDoubleTap: () => widget.onOpenReference?.call(reference),
        child: Container(
          color: selected ? colors.selectionBackground : null,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.centerLeft,
          child: _buildReferenceLabel(
            reference,
            preview,
            foreground,
            colors,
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
    this.heightInLines = referencePeekDefaultHeightInLines,
    this.autofocus = false,
    this.onClose,
    this.onOpenReference,
    this.onRevealReference,
    this.onOpenReferenceToSide,
    this.onPreviewReference,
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
  final int heightInLines;
  final bool autofocus;
  final VoidCallback? onClose;
  final void Function(OneReference reference)? onOpenReference;
  final void Function(OneReference reference)? onRevealReference;
  final void Function(OneReference reference)? onOpenReferenceToSide;
  final void Function(OneReference reference)? onPreviewReference;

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
      onClose: onClose,
      onOpenReference: onOpenReference,
      onRevealReference: onRevealReference,
      onOpenReferenceToSide: onOpenReferenceToSide,
      onPreviewReference: onPreviewReference,
    );
  }
}
