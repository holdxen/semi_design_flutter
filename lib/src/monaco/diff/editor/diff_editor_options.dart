// Diff editor options and width-based layout state.
//
// 1:1 reference: `src/vs/editor/browser/widget/diffEditor/diffEditorOptions.ts`
// (`DiffEditorOptions` + `validateDiffEditorOptions`) and
// `src/vs/editor/common/config/diffEditor.ts` (`diffEditorDefaultOptions`).
//
// `DiffEditorOptions` is the Dart value object for the diff-specific options
// (`IDiffEditorOptions`): defaults, clamping and the `experimental` /
// `hideUnchangedRegions` sub-objects follow the upstream defaults. The options
// that live on the inner editors in upstream (`readOnly`, `wordWrap`, ...) stay
// in `MonacoEditorOptions`; `Monaco.createDiffEditor` combines both.
//
// `DiffEditorLayoutController` owns the derived, mutable state that upstream
// keeps in `DiffEditorOptions`: the measured width, `couldShowInlineViewBecauseOfSize`,
// `renderSideBySideInAutomaticMode`, the effective `renderSideBySide` and the
// `temporaryInlineMode` memory. Widgets and `MonacoDiffEditor` can share one
// controller so `resetWidthBasedLayout()` applies to both.
//
// `DiffEditorOptionsHandle` publishes the options *value* itself, the way upstream
// shares one observable `DiffEditorOptions` between `DiffEditorWidget` and its
// features (`diffEditorWidget.ts` `updateOptions(changedOptions)` only forwards
// to `this._options.updateOptions(changedOptions)`, and the features read the
// observables they need — the widget is not rebuilt).

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../range_mapping.dart' show DetailedLineRangeMapping;
import 'diff_true_inline.dart' show allowsTrueInlineDiffRendering;

/// Upstream `diffEditor.diffWordWrap`: `'off' | 'on' | 'inherit'`.
///
/// `inherit` (the default) keeps the inner editors' `editor.wordWrap`; `off`
/// and `on` override it for both diff panes.
enum DiffWordWrap { off, on, inherit }

/// Upstream `diffEditor.diffAlgorithm` (`IDiffEditorBaseOptions.diffAlgorithm`,
/// `common/config/diffEditor.ts`): the lines-diff computer used for the editor
/// diff.
///
/// 1:1 with `validateDiffEditorOptions` (`diffEditorOptions.ts`):
///
/// ```ts
/// diffAlgorithm: validateStringSetOption(options.diffAlgorithm,
///   defaults.diffAlgorithm, ['legacy', 'advanced', 'advanced-external',
///   'advanced-wasm'], { 'smart': 'legacy', 'experimental': 'advanced' })
/// ```
///
/// so `smart` / `experimental` are renamed aliases and any other value falls
/// back to the default `advanced` (`diffEditorDefaultOptions.diffAlgorithm`).
///
/// The name → computer mapping is `resolveLinesDiffComputer`
/// (`common/services/editorWebWorker.ts`) over `linesDiffComputers`
/// (`common/diff/linesDiffComputers.ts`):
///
/// | option | upstream computer |
/// |---|---|
/// | `legacy` | `linesDiffComputers.getLegacy()` (`LegacyLinesDiffComputer`) |
/// | `advanced` | `linesDiffComputers.getDefault()` (`DefaultLinesDiffComputer`) |
/// | `advanced-external` | `linesDiffComputers.getAdvancedExternal()` (worker) |
/// | `advanced-wasm` | `linesDiffComputers.getAdvancedWasm()` (WASM) |
///
/// `advanced-external` / `advanced-wasm` need the editor web worker / WASM
/// module, which the Dart port does not have; it falls back to the `advanced`
/// computer for both (documented deviation, see
/// `LinesDiffComputers.getAdvancedExternal`).
enum DiffAlgorithm {
  legacy,
  advanced,
  advancedExternal,
  advancedWasm;

  /// The upstream option string (`diffEditor.diffAlgorithm`).
  String get upstreamName => switch (this) {
    DiffAlgorithm.legacy => 'legacy',
    DiffAlgorithm.advanced => 'advanced',
    DiffAlgorithm.advancedExternal => 'advanced-external',
    DiffAlgorithm.advancedWasm => 'advanced-wasm',
  };

  /// 1:1 with `stringSet` (`common/config/editorOptions.ts`) and the
  /// `validateDiffEditorOptions` call that feeds it: renamed aliases first,
  /// then the allowed set, else the upstream default (`advanced`).
  ///
  /// `null` (option not set) is also the default.
  static DiffAlgorithm parse(String? value) {
    switch (value) {
      // `renamedValues` in `validateDiffEditorOptions`.
      case 'smart':
        return DiffAlgorithm.legacy;
      case 'experimental':
        return DiffAlgorithm.advanced;
      case 'legacy':
        return DiffAlgorithm.legacy;
      case 'advanced':
        return DiffAlgorithm.advanced;
      case 'advanced-external':
        return DiffAlgorithm.advancedExternal;
      case 'advanced-wasm':
        return DiffAlgorithm.advancedWasm;
      default:
        return DiffAlgorithm.advanced;
    }
  }
}

/// Navigation tip appended to the diff editor's aria/semantic labels when
/// `diffEditor.accessibilityVerbose` is on.
///
/// 1:1: upstream `DiffEditorEditors._updateAriaLabel` appends
/// `' use {0} to open the accessibility help.'` with the keybinding of
/// `editor.action.accessibilityHelp` (default Alt+F1). The port does not bind
/// an accessibility-help action yet, so the literal default key label is used.
const String diffAccessibilityNavigationTip =
    ' use Alt+F1 to open the accessibility help.';

/// Upstream `diffEditor.experimental` options.
class DiffExperimentalOptions {
  DiffExperimentalOptions({
    bool? showMoves,
    bool? showEmptyDecorations,
    bool? useTrueInlineView,
  }) : showMoves = showMoves ?? false,
       showEmptyDecorations = showEmptyDecorations ?? true,
       useTrueInlineView = useTrueInlineView ?? false;

  /// `diffEditor.experimental.showMoves` (default `false`).
  final bool showMoves;

  /// `diffEditor.experimental.showEmptyDecorations` (default `true`).
  final bool showEmptyDecorations;

  /// `diffEditor.experimental.useTrueInlineView` (default `false`).
  ///
  /// Upstream consumes it through `DiffEditorOptions.trueInlineDiffRenderingEnabled`
  /// and `useTrueInlineDiffRendering = !renderSideBySide && trueInlineDiffRenderingEnabled`
  /// (`diffEditorOptions.ts`), then:
  ///
  ///   * `components/diffEditorDecorations.ts` emits a `deleted-text`
  ///     decoration with `before: { content: deletedText, inlineClassName:
  ///     'inline-deleted-text' }` on the modified range instead of a separate
  ///     deleted view zone;
  ///   * `components/diffEditorViewZones/diffEditorViewZones.ts` skips the
  ///     ordinary inline delete view zone for a mapping that
  ///     `allowsTrueInlineDiffRendering` (every inner change single-line on both
  ///     sides, or deleting nothing at `(1, 1)`);
  ///   * `diffEditorOptions.ts` `isSimpleDiff` additionally accepts such
  ///     mappings, which feeds compact mode.
  ///
  /// The port wires it through the same two gates
  /// ([DiffEditorOptions.trueInlineDiffRenderingEnabled] /
  /// [DiffEditorOptions.useTrueInlineDiffRendering]) and the shared
  /// [allowsTrueInlineDiffRendering] predicate. Its inline layout is a synthetic
  /// display document ([DiffModel.renderUnified] in `diff_view_model.dart`), so
  /// the upstream `before` content decoration becomes an inline deleted-text
  /// chunk injected into the modified display row. Two upstream decoration
  /// details are not paintable with the port's primitives and are documented
  /// there: `text-decoration: line-through` (the port paints the
  /// `diffEditor.removedTextBackground` fill only) and a real `before` content
  /// slot (`EditorDecoration` has no before/after inline content).
  final bool useTrueInlineView;

  DiffExperimentalOptions copyWith({
    bool? showMoves,
    bool? showEmptyDecorations,
    bool? useTrueInlineView,
  }) => DiffExperimentalOptions(
    showMoves: showMoves ?? this.showMoves,
    showEmptyDecorations: showEmptyDecorations ?? this.showEmptyDecorations,
    useTrueInlineView: useTrueInlineView ?? this.useTrueInlineView,
  );

  @override
  bool operator ==(Object other) =>
      other is DiffExperimentalOptions &&
      other.showMoves == showMoves &&
      other.showEmptyDecorations == showEmptyDecorations &&
      other.useTrueInlineView == useTrueInlineView;

  @override
  int get hashCode =>
      Object.hash(showMoves, showEmptyDecorations, useTrueInlineView);

  @override
  String toString() =>
      'DiffExperimentalOptions(showMoves: $showMoves, '
      'showEmptyDecorations: $showEmptyDecorations, '
      'useTrueInlineView: $useTrueInlineView)';
}

/// Upstream `diffEditor.hideUnchangedRegions` options.
///
/// `enabled` defaults to `false`, `contextLineCount` to `3`, `minimumLineCount`
/// to `3` and `revealLineCount` to `20`; the counts are clamped to `>= 0` like
/// upstream's `clampedInt(..., 0, MAX_SAFE_SMALL_INTEGER)`.
///
/// 1:1 with `diffEditorOptions.ts` / `diffEditorViewModel.ts` reactivity:
///
///   * `contextLineCount` / `minimumLineCount` are read by the **compute
///     autorun**: `diffEditorViewModel.ts` reads them with the comment "So that
///     they get recomputed when these settings change", then
///     `updateUnchangedRegions(...)` re-derives the `UnchangedRegion`s and
///     commits a new diff state. A change therefore recomputes the unchanged
///     regions (and the diff) — not just the view zones;
///   * `enabled` / `revealLineCount` are consumed by
///     `features/hideUnchangedRegionsFeature.ts` (the view zones / the
///     top-bottom band strips' reveal step), i.e. render-only.
class DiffHideUnchangedRegionsOptions {
  DiffHideUnchangedRegionsOptions({
    bool? enabled,
    int? contextLineCount,
    int? minimumLineCount,
    int? revealLineCount,
  }) : enabled = enabled ?? false,
       contextLineCount = _clampedInt(contextLineCount, 3),
       minimumLineCount = _clampedInt(minimumLineCount, 3),
       revealLineCount = _clampedInt(revealLineCount, 20);

  final bool enabled;
  final int contextLineCount;
  final int minimumLineCount;
  final int revealLineCount;

  DiffHideUnchangedRegionsOptions copyWith({
    bool? enabled,
    int? contextLineCount,
    int? minimumLineCount,
    int? revealLineCount,
  }) => DiffHideUnchangedRegionsOptions(
    enabled: enabled ?? this.enabled,
    contextLineCount: contextLineCount ?? this.contextLineCount,
    minimumLineCount: minimumLineCount ?? this.minimumLineCount,
    revealLineCount: revealLineCount ?? this.revealLineCount,
  );

  @override
  bool operator ==(Object other) =>
      other is DiffHideUnchangedRegionsOptions &&
      other.enabled == enabled &&
      other.contextLineCount == contextLineCount &&
      other.minimumLineCount == minimumLineCount &&
      other.revealLineCount == revealLineCount;

  @override
  int get hashCode =>
      Object.hash(enabled, contextLineCount, minimumLineCount, revealLineCount);

  @override
  String toString() =>
      'DiffHideUnchangedRegionsOptions(enabled: $enabled, '
      'contextLineCount: $contextLineCount, '
      'minimumLineCount: $minimumLineCount, '
      'revealLineCount: $revealLineCount)';
}

const Object _unset = Object();

/// Upstream diff editor default option values.
const int _maxSafeSmallInteger = 0x7fffffff;

/// Clamps like upstream `clampedInt(value, defaultValue, 0, MAX_SAFE_SMALL_INTEGER)`.
int _clampedInt(int? value, int defaultValue) {
  if (value == null) return defaultValue;
  if (value < 0) return 0;
  if (value > _maxSafeSmallInteger) return _maxSafeSmallInteger;
  return value;
}

/// Clamps like upstream `clampedFloat(value, 0.5, 0.1, 0.9)`; `NaN` falls back
/// to the default.
double _clampedRatio(double? value) {
  if (value == null || value.isNaN) return 0.5;
  if (value < 0.1) return 0.1;
  if (value > 0.9) return 0.9;
  return value;
}

/// Diff-specific options for a diff editor.
///
/// Defaults, validation and field names follow upstream
/// `diffEditorDefaultOptions` / `validateDiffEditorOptions`:
///
/// | option | default |
/// |---|---|
/// | `enableSplitViewResizing` | `true` |
/// | `splitViewDefaultRatio` | `0.5` (clamped `0.1..0.9`) |
/// | `renderSideBySide` | `true` |
/// | `renderMarginRevertIcon` | `true` |
/// | `renderGutterMenu` | `true` |
/// | `maxComputationTime` | `5000` ms |
/// | `maxFileSize` | `50` MB |
/// | `ignoreTrimWhitespace` | `true` |
/// | `renderIndicators` | `true` |
/// | `originalEditable` | `false` |
/// | `diffCodeLens` | `false` |
/// | `renderOverviewRuler` | `true` |
/// | `diffWordWrap` | `inherit` |
/// | `diffAlgorithm` | `advanced` |
/// | `accessibilityVerbose` | `false` |
/// | `experimental.showMoves` | `false` |
/// | `experimental.showEmptyDecorations` | `true` |
/// | `experimental.useTrueInlineView` | `false` |
/// | `hideUnchangedRegions.enabled` | `false` |
/// | `hideUnchangedRegions.contextLineCount` | `3` |
/// | `hideUnchangedRegions.minimumLineCount` | `3` |
/// | `hideUnchangedRegions.revealLineCount` | `20` |
/// | `isInEmbeddedEditor` | `false` |
/// | `onlyShowAccessibleDiffViewer` | `false` |
/// | `renderSideBySideInlineBreakpoint` | `900` |
/// | `useInlineViewWhenSpaceIsLimited` | `true` |
/// | `compactMode` | `false` |
/// | `hideOriginalLineNumbers` | `false` |
///
/// Two construction options are carried here as well so a single object can be
/// passed to `Monaco.createDiffEditor`: `originalAriaLabel` /
/// `modifiedAriaLabel` (`IDiffEditorConstructionOptions`) and
/// `automaticLayout` (`editor.automaticLayout`, upstream default `false`).
/// The Flutter port lays widgets out from their constraints (`LayoutBuilder`)
/// and has no separate size observer, so `automaticLayout` is recorded for API
/// parity but does not change layout behaviour.
class DiffEditorOptions {
  DiffEditorOptions({
    bool? enableSplitViewResizing,
    double? splitViewDefaultRatio,
    bool? renderSideBySide,
    bool? renderMarginRevertIcon,
    bool? renderGutterMenu,
    int? maxComputationTime,
    int? maxFileSize,
    bool? ignoreTrimWhitespace,
    bool? renderIndicators,
    bool? originalEditable,
    bool? diffCodeLens,
    bool? renderOverviewRuler,
    DiffWordWrap? diffWordWrap,
    DiffAlgorithm? diffAlgorithm,
    bool? accessibilityVerbose,
    DiffExperimentalOptions? experimental,
    DiffHideUnchangedRegionsOptions? hideUnchangedRegions,
    bool? isInEmbeddedEditor,
    bool? onlyShowAccessibleDiffViewer,
    int? renderSideBySideInlineBreakpoint,
    bool? useInlineViewWhenSpaceIsLimited,
    bool? compactMode,
    bool? hideOriginalLineNumbers,
    bool? automaticLayout,
    this.originalAriaLabel,
    this.modifiedAriaLabel,
  }) : enableSplitViewResizing = enableSplitViewResizing ?? true,
       splitViewDefaultRatio = _clampedRatio(splitViewDefaultRatio),
       renderSideBySide = renderSideBySide ?? true,
       renderMarginRevertIcon = renderMarginRevertIcon ?? true,
       renderGutterMenu = renderGutterMenu ?? true,
       maxComputationTime = _clampedInt(maxComputationTime, 5000),
       maxFileSize = _clampedInt(maxFileSize, 50),
       ignoreTrimWhitespace = ignoreTrimWhitespace ?? true,
       renderIndicators = renderIndicators ?? true,
       originalEditable = originalEditable ?? false,
       diffCodeLens = diffCodeLens ?? false,
       renderOverviewRuler = renderOverviewRuler ?? true,
       diffWordWrap = diffWordWrap ?? DiffWordWrap.inherit,
       diffAlgorithm = diffAlgorithm ?? DiffAlgorithm.advanced,
       accessibilityVerbose = accessibilityVerbose ?? false,
       experimental = experimental ?? DiffExperimentalOptions(),
       hideUnchangedRegions =
           hideUnchangedRegions ?? DiffHideUnchangedRegionsOptions(),
       isInEmbeddedEditor = isInEmbeddedEditor ?? false,
       onlyShowAccessibleDiffViewer = onlyShowAccessibleDiffViewer ?? false,
       renderSideBySideInlineBreakpoint = _clampedInt(
         renderSideBySideInlineBreakpoint,
         900,
       ),
       useInlineViewWhenSpaceIsLimited =
           useInlineViewWhenSpaceIsLimited ?? true,
       compactMode = compactMode ?? false,
       hideOriginalLineNumbers = hideOriginalLineNumbers ?? false,
       automaticLayout = automaticLayout ?? false;

  final bool enableSplitViewResizing;

  /// `diffEditor.splitViewDefaultRatio`, clamped to `0.1..0.9`.
  final double splitViewDefaultRatio;

  /// `diffEditor.renderSideBySide` (default `true`).
  final bool renderSideBySide;

  /// `diffEditor.renderMarginRevertIcon` (default `true`).
  ///
  /// Feeds `shouldRenderOldRevertArrows`; the widget renders one glyph-margin
  /// revert arrow per hunk while that derived flag is on (see
  /// `SemiDiffEditor.renderMarginRevertIcon`).
  final bool renderMarginRevertIcon;

  /// `diffEditor.renderGutterMenu` (default `true`).
  ///
  /// Upstream `features/gutterFeature.ts`: while on, the diff editor reserves a
  /// 35 px split gutter between the panes for a per-hunk / selection action
  /// toolbar (`MenuId.DiffEditorHunkToolbar` / `DiffEditorSelectionToolbar`)
  /// and only creates the old revert-arrow feature when it is off
  /// (`shouldRenderOldRevertArrows`). The port renders the same split-gutter
  /// `Revert` toolbar (it has no workbench menu service, so Revert is the
  /// built-in action).
  final bool renderGutterMenu;

  /// `diffEditor.maxComputationTime` in milliseconds (default `5000`).
  final int maxComputationTime;

  /// `diffEditor.maxFileSize` in MB (default `50`).
  final int maxFileSize;

  /// `diffEditor.ignoreTrimWhitespace` (default `true`).
  final bool ignoreTrimWhitespace;

  /// `diffEditor.renderIndicators` (default `true`).
  final bool renderIndicators;

  /// `diffEditor.originalEditable` (default `false`).
  ///
  /// When true the original editor is writable; the modified editor follows
  /// the inner editors' `readOnly` option. Upstream:
  /// `result.readOnly = !originalEditable` for the original side.
  final bool originalEditable;

  /// `diffEditor.diffCodeLens` (default `false`).
  final bool diffCodeLens;

  /// `diffEditor.renderOverviewRuler` (default `true`).
  final bool renderOverviewRuler;

  /// `diffEditor.diffWordWrap` (default `inherit`).
  final DiffWordWrap diffWordWrap;

  /// `diffEditor.diffAlgorithm` (default `advanced`).
  ///
  /// Selects the lines-diff computer; see [DiffAlgorithm] for the upstream
  /// validation (renamed `smart` / `experimental` aliases, invalid values fall
  /// back to `advanced`) and the computer mapping.
  final DiffAlgorithm diffAlgorithm;

  /// `diffEditor.accessibilityVerbose` (default `false`).
  final bool accessibilityVerbose;

  final DiffExperimentalOptions experimental;
  final DiffHideUnchangedRegionsOptions hideUnchangedRegions;

  /// `diffEditor.isInEmbeddedEditor` (default `false`).
  final bool isInEmbeddedEditor;

  /// `diffEditor.onlyShowAccessibleDiffViewer` (default `false`).
  final bool onlyShowAccessibleDiffViewer;

  /// 1:1: `DiffEditorOptions.shouldRenderOldRevertArrows`
  /// (`diffEditorOptions.ts`):
  ///
  /// ```ts
  /// renderMarginRevertIcon && renderSideBySide && !readOnly && !renderGutterMenu
  /// ```
  ///
  /// The two layout/editor terms are passed in because the port keeps
  /// `renderSideBySide` on [DiffEditorLayoutController] and `readOnly` on the
  /// inner editors, like upstream.
  bool shouldRenderOldRevertArrows({
    required bool renderSideBySide,
    required bool readOnly,
  }) =>
      renderMarginRevertIcon &&
      renderSideBySide &&
      !readOnly &&
      !renderGutterMenu;

  /// 1:1: `DiffEditorOptions.trueInlineDiffRenderingEnabled`
  /// (`diffEditorOptions.ts`): `experimental.useTrueInlineView`.
  bool get trueInlineDiffRenderingEnabled => experimental.useTrueInlineView;

  /// 1:1: `DiffEditorOptions.useTrueInlineDiffRendering`:
  /// `!renderSideBySide && trueInlineDiffRenderingEnabled`.
  ///
  /// The effective layout is passed in because the port keeps it on
  /// [DiffEditorLayoutController], like upstream keeps it in the same options
  /// object.
  bool useTrueInlineDiffRendering({required bool renderSideBySide}) =>
      !renderSideBySide && trueInlineDiffRenderingEnabled;

  /// `diffEditor.renderSideBySideInlineBreakpoint` (default `900`).
  final int renderSideBySideInlineBreakpoint;

  /// `diffEditor.useInlineViewWhenSpaceIsLimited` (default `true`).
  final bool useInlineViewWhenSpaceIsLimited;

  /// `diffEditor.compactMode` (default `false`).
  ///
  /// In compact mode a simple diff (only insertions/deletions) renders inline
  /// regardless of width, original line numbers are hidden in the inline view
  /// and only the inner unchanged regions collapse, to a compact overlay.
  final bool compactMode;

  /// `diffEditor.hideOriginalLineNumbers` (default `false`).
  ///
  /// Hides the original line numbers in the inline view; in compact mode this
  /// is implied (`inlineViewHideOriginalLineNumbers = hideOriginalLineNumbers ||
  /// compactMode`).
  final bool hideOriginalLineNumbers;

  /// `editor.automaticLayout` (upstream default `false`).
  ///
  /// Recorded for parity; the Flutter port always follows its layout
  /// constraints, so this value does not disable resizing.
  final bool automaticLayout;

  /// `IDiffEditorConstructionOptions.originalAriaLabel`.
  final String? originalAriaLabel;

  /// `IDiffEditorConstructionOptions.modifiedAriaLabel`.
  final String? modifiedAriaLabel;

  bool get hideUnchangedRegionsEnabled => hideUnchangedRegions.enabled;

  /// Whether the inline view hides the original line numbers.
  ///
  /// 1:1: `inlineViewHideOriginalLineNumbers = hideOriginalLineNumbers ||
  /// compactMode`.
  bool get inlineViewHideOriginalLineNumbers =>
      hideOriginalLineNumbers || compactMode;

  DiffEditorOptions copyWith({
    bool? enableSplitViewResizing,
    double? splitViewDefaultRatio,
    bool? renderSideBySide,
    bool? renderMarginRevertIcon,
    bool? renderGutterMenu,
    int? maxComputationTime,
    int? maxFileSize,
    bool? ignoreTrimWhitespace,
    bool? renderIndicators,
    bool? originalEditable,
    bool? diffCodeLens,
    bool? renderOverviewRuler,
    DiffWordWrap? diffWordWrap,
    DiffAlgorithm? diffAlgorithm,
    bool? accessibilityVerbose,
    DiffExperimentalOptions? experimental,
    DiffHideUnchangedRegionsOptions? hideUnchangedRegions,
    bool? isInEmbeddedEditor,
    bool? onlyShowAccessibleDiffViewer,
    int? renderSideBySideInlineBreakpoint,
    bool? useInlineViewWhenSpaceIsLimited,
    bool? compactMode,
    bool? hideOriginalLineNumbers,
    bool? automaticLayout,
    Object? originalAriaLabel = _unset,
    Object? modifiedAriaLabel = _unset,
  }) => DiffEditorOptions(
    enableSplitViewResizing:
        enableSplitViewResizing ?? this.enableSplitViewResizing,
    splitViewDefaultRatio: splitViewDefaultRatio ?? this.splitViewDefaultRatio,
    renderSideBySide: renderSideBySide ?? this.renderSideBySide,
    renderMarginRevertIcon:
        renderMarginRevertIcon ?? this.renderMarginRevertIcon,
    renderGutterMenu: renderGutterMenu ?? this.renderGutterMenu,
    maxComputationTime: maxComputationTime ?? this.maxComputationTime,
    maxFileSize: maxFileSize ?? this.maxFileSize,
    ignoreTrimWhitespace: ignoreTrimWhitespace ?? this.ignoreTrimWhitespace,
    renderIndicators: renderIndicators ?? this.renderIndicators,
    originalEditable: originalEditable ?? this.originalEditable,
    diffCodeLens: diffCodeLens ?? this.diffCodeLens,
    renderOverviewRuler: renderOverviewRuler ?? this.renderOverviewRuler,
    diffWordWrap: diffWordWrap ?? this.diffWordWrap,
    diffAlgorithm: diffAlgorithm ?? this.diffAlgorithm,
    accessibilityVerbose: accessibilityVerbose ?? this.accessibilityVerbose,
    experimental: experimental ?? this.experimental,
    hideUnchangedRegions: hideUnchangedRegions ?? this.hideUnchangedRegions,
    isInEmbeddedEditor: isInEmbeddedEditor ?? this.isInEmbeddedEditor,
    onlyShowAccessibleDiffViewer:
        onlyShowAccessibleDiffViewer ?? this.onlyShowAccessibleDiffViewer,
    renderSideBySideInlineBreakpoint:
        renderSideBySideInlineBreakpoint ??
        this.renderSideBySideInlineBreakpoint,
    useInlineViewWhenSpaceIsLimited:
        useInlineViewWhenSpaceIsLimited ?? this.useInlineViewWhenSpaceIsLimited,
    compactMode: compactMode ?? this.compactMode,
    hideOriginalLineNumbers:
        hideOriginalLineNumbers ?? this.hideOriginalLineNumbers,
    automaticLayout: automaticLayout ?? this.automaticLayout,
    originalAriaLabel: identical(originalAriaLabel, _unset)
        ? this.originalAriaLabel
        : originalAriaLabel as String?,
    modifiedAriaLabel: identical(modifiedAriaLabel, _unset)
        ? this.modifiedAriaLabel
        : modifiedAriaLabel as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is DiffEditorOptions &&
      other.enableSplitViewResizing == enableSplitViewResizing &&
      other.splitViewDefaultRatio == splitViewDefaultRatio &&
      other.renderSideBySide == renderSideBySide &&
      other.renderMarginRevertIcon == renderMarginRevertIcon &&
      other.renderGutterMenu == renderGutterMenu &&
      other.maxComputationTime == maxComputationTime &&
      other.maxFileSize == maxFileSize &&
      other.ignoreTrimWhitespace == ignoreTrimWhitespace &&
      other.renderIndicators == renderIndicators &&
      other.originalEditable == originalEditable &&
      other.diffCodeLens == diffCodeLens &&
      other.renderOverviewRuler == renderOverviewRuler &&
      other.diffWordWrap == diffWordWrap &&
      other.diffAlgorithm == diffAlgorithm &&
      other.accessibilityVerbose == accessibilityVerbose &&
      other.experimental == experimental &&
      other.hideUnchangedRegions == hideUnchangedRegions &&
      other.isInEmbeddedEditor == isInEmbeddedEditor &&
      other.onlyShowAccessibleDiffViewer == onlyShowAccessibleDiffViewer &&
      other.renderSideBySideInlineBreakpoint ==
          renderSideBySideInlineBreakpoint &&
      other.useInlineViewWhenSpaceIsLimited ==
          useInlineViewWhenSpaceIsLimited &&
      other.compactMode == compactMode &&
      other.hideOriginalLineNumbers == hideOriginalLineNumbers &&
      other.automaticLayout == automaticLayout &&
      other.originalAriaLabel == originalAriaLabel &&
      other.modifiedAriaLabel == modifiedAriaLabel;

  @override
  int get hashCode => Object.hashAll(<Object?>[
    enableSplitViewResizing,
    splitViewDefaultRatio,
    renderSideBySide,
    renderMarginRevertIcon,
    renderGutterMenu,
    maxComputationTime,
    maxFileSize,
    ignoreTrimWhitespace,
    renderIndicators,
    originalEditable,
    diffCodeLens,
    renderOverviewRuler,
    diffWordWrap,
    diffAlgorithm,
    accessibilityVerbose,
    experimental,
    hideUnchangedRegions,
    isInEmbeddedEditor,
    onlyShowAccessibleDiffViewer,
    renderSideBySideInlineBreakpoint,
    useInlineViewWhenSpaceIsLimited,
    compactMode,
    hideOriginalLineNumbers,
    automaticLayout,
    originalAriaLabel,
    modifiedAriaLabel,
  ]);

  @override
  String toString() =>
      'DiffEditorOptions(renderSideBySide: $renderSideBySide, '
      'ignoreTrimWhitespace: $ignoreTrimWhitespace, '
      'originalEditable: $originalEditable, '
      'diffWordWrap: $diffWordWrap, '
      'diffAlgorithm: ${diffAlgorithm.upstreamName}, '
      'compactMode: $compactMode, '
      'hideOriginalLineNumbers: $hideOriginalLineNumbers, '
      'hideUnchangedRegions: $hideUnchangedRegions, '
      'renderSideBySideInlineBreakpoint: $renderSideBySideInlineBreakpoint, '
      'useInlineViewWhenSpaceIsLimited: $useInlineViewWhenSpaceIsLimited)';
}

/// Whether a mapping can be rendered inline without losing information.
///
/// 1:1: upstream `isSimpleDiff` — every mapping must be a pure insertion
/// (`original` is empty) or a pure deletion (`modified` is empty), or — when
/// `supportsTrueDiffRendering` (`trueInlineDiffRenderingEnabled`) —
/// a mapping [allowsTrueInlineDiffRendering] can render as inline deleted text.
///
/// ```ts
/// return diff.mappings.every(m => isInsertion(m.lineRangeMapping) || isDeletion(m.lineRangeMapping)
///     || (supportsTrueDiffRendering && allowsTrueInlineDiffRendering(m.lineRangeMapping)));
/// ```
bool isSimpleDiffMapping(
  DetailedLineRangeMapping mapping, {
  bool supportsTrueDiffRendering = false,
}) =>
    mapping.original.isEmpty ||
    mapping.modified.isEmpty ||
    (supportsTrueDiffRendering && allowsTrueInlineDiffRendering(mapping));

/// Whether every mapping of a diff is simple ([isSimpleDiffMapping]).
bool isSimpleLineDiff(
  Iterable<DetailedLineRangeMapping> changes, {
  bool supportsTrueDiffRendering = false,
}) => changes.every(
  (DetailedLineRangeMapping mapping) => isSimpleDiffMapping(
    mapping,
    supportsTrueDiffRendering: supportsTrueDiffRendering,
  ),
);

/// Mutable width-based layout state derived from [DiffEditorOptions].
///
/// Mirrors upstream `DiffEditorOptions`' observables:
///
///   * `couldShowInlineViewBecauseOfSize` — `renderSideBySide` option on and
///     `width <= renderSideBySideInlineBreakpoint`;
///   * `renderSideBySideInAutomaticMode` — what automatic layout would choose:
///     side-by-side when `width > breakpoint` (or a screen reader is active);
///     compact mode with a simple diff always prefers the inline view;
///   * `renderSideBySide` — the effective layout, honouring the width-based
///     inline fallback, compact mode and the `temporaryInlineMode` memory;
///   * `temporaryInlineMode` — `_widthBasedLayout === 'inline'`: a smooth
///     (pointer-driven / repeated window resize) crossing from `<= breakpoint`
///     to `> breakpoint` keeps the inline layout until
///     [resetWidthBasedLayout], an option update that changes the breakpoint /
///     `renderSideBySide` / `useInlineViewWhenSpaceIsLimited`, or a width at or
///     below the breakpoint.
///
/// Upstream `setWidth(width, smoothResizeStartWidth)`: the widget passes the
/// width at which the current smooth resize began; a one-shot programmatic
/// width change passes no start width and therefore never enters the temporary
/// layout (matching a non-smooth resize upstream).
class DiffEditorLayoutController extends ChangeNotifier {
  DiffEditorLayoutController({
    bool? renderSideBySide,
    bool? useInlineViewWhenSpaceIsLimited,
    int? renderSideBySideInlineBreakpoint,
    bool? compactMode,
    bool? screenReaderMode,
  }) : _renderSideBySideOption = renderSideBySide ?? true,
       _useInlineViewWhenSpaceIsLimited =
           useInlineViewWhenSpaceIsLimited ?? true,
       _breakpoint = renderSideBySideInlineBreakpoint ?? 900,
       _compactMode = compactMode ?? false,
       _screenReaderMode = screenReaderMode ?? false;

  bool _renderSideBySideOption;
  bool _useInlineViewWhenSpaceIsLimited;
  int _breakpoint;
  bool _compactMode;
  bool _screenReaderMode;
  bool _simpleDiff = false;
  bool _temporaryInlineMode = false;
  double _width = 0;

  /// Current measured width of the diff editor.
  double get width => _width;

  /// Upstream `diffEditor.renderSideBySide` option (not the effective layout).
  bool get renderSideBySideOption => _renderSideBySideOption;

  bool get useInlineViewWhenSpaceIsLimited => _useInlineViewWhenSpaceIsLimited;

  int get renderSideBySideInlineBreakpoint => _breakpoint;

  bool get compactMode => _compactMode;

  bool get screenReaderMode => _screenReaderMode;

  /// Whether the current diff is simple (see [isSimpleLineDiff]).
  bool get simpleDiff => _simpleDiff;

  /// Upstream `temporaryInlineMode`: `true` while a smooth resize has pinned
  /// the inline layout above the breakpoint.
  bool get temporaryInlineMode => _temporaryInlineMode;

  /// Upstream `couldShowInlineViewBecauseOfSize`.
  bool get couldShowInlineViewBecauseOfSize =>
      _renderSideBySideOption && _width <= _breakpoint;

  /// Upstream `shouldRenderInlineViewInSmartMode`: compact mode with a simple
  /// diff.
  bool get shouldRenderInlineViewInSmartMode => _compactMode && _simpleDiff;

  /// Upstream `renderSideBySideInAutomaticMode`.
  bool get renderSideBySideInAutomaticMode {
    if (_compactMode && _simpleDiff) return false;
    return _width > _breakpoint || _screenReaderMode;
  }

  /// Effective layout: `true` renders side by side, `false` the inline view.
  ///
  /// 1:1: `options.renderSideBySide && widthBasedLayout === 'auto' &&
  /// !(useInlineViewWhenSpaceIsLimited && couldShowInlineViewBecauseOfSize &&
  /// !screenReaderMode)`, with compact mode + simple diff forcing inline.
  bool get renderSideBySide {
    if (_compactMode && _simpleDiff) return false;
    return _renderSideBySideOption &&
        !_temporaryInlineMode &&
        !(_useInlineViewWhenSpaceIsLimited &&
            couldShowInlineViewBecauseOfSize &&
            !_screenReaderMode);
  }

  ({bool sideBySide, bool automatic, bool temporaryInline}) get _effective => (
    sideBySide: renderSideBySide,
    automatic: renderSideBySideInAutomaticMode,
    temporaryInline: temporaryInlineMode,
  );

  /// Updates the layout-relevant options.
  ///
  /// Mirrors upstream `DiffEditorOptions.updateOptions`: changing
  /// `renderSideBySide`, `useInlineViewWhenSpaceIsLimited` or
  /// `renderSideBySideInlineBreakpoint` resets a temporary inline layout back
  /// to automatic.
  void configureLayout({
    required bool renderSideBySide,
    required bool useInlineViewWhenSpaceIsLimited,
    required int renderSideBySideInlineBreakpoint,
    required bool compactMode,
    bool notify = true,
  }) {
    final ({bool sideBySide, bool automatic, bool temporaryInline}) before =
        _effective;
    final bool resetTemporary =
        renderSideBySide != _renderSideBySideOption ||
        useInlineViewWhenSpaceIsLimited != _useInlineViewWhenSpaceIsLimited ||
        renderSideBySideInlineBreakpoint != _breakpoint;
    _renderSideBySideOption = renderSideBySide;
    _useInlineViewWhenSpaceIsLimited = useInlineViewWhenSpaceIsLimited;
    _breakpoint = renderSideBySideInlineBreakpoint;
    _compactMode = compactMode;
    if (resetTemporary) _temporaryInlineMode = false;
    if (notify && before != _effective) notifyListeners();
  }

  /// Applies the layout-relevant fields of [options].
  void updateOptions(DiffEditorOptions options, {bool notify = true}) {
    configureLayout(
      renderSideBySide: options.renderSideBySide,
      useInlineViewWhenSpaceIsLimited: options.useInlineViewWhenSpaceIsLimited,
      renderSideBySideInlineBreakpoint:
          options.renderSideBySideInlineBreakpoint,
      compactMode: options.compactMode,
      notify: notify,
    );
  }

  /// Records whether the current diff is simple; drives compact mode.
  void setSimpleDiff(bool value, {bool notify = true}) {
    if (value == _simpleDiff) return;
    final ({bool sideBySide, bool automatic, bool temporaryInline}) before =
        _effective;
    _simpleDiff = value;
    if (notify && before != _effective) notifyListeners();
  }

  /// Screen-reader mode (`IAccessibilityService.isScreenReaderOptimized`).
  ///
  /// Upstream disables both the automatic and the temporary inline fallback
  /// while a screen reader is active.
  void setScreenReaderMode(bool value, {bool notify = true}) {
    if (value == _screenReaderMode) return;
    final ({bool sideBySide, bool automatic, bool temporaryInline}) before =
        _effective;
    _screenReaderMode = value;
    if (notify && before != _effective) notifyListeners();
  }

  /// Reports a measured width.
  ///
  /// [smoothResizeStartWidth] is the width at which the ongoing smooth resize
  /// began (upstream `DiffEditorOptions.setWidth`); pass `null` for a one-shot
  /// layout change.
  void setWidth(
    double width, {
    double? smoothResizeStartWidth,
    bool notify = true,
  }) {
    final ({bool sideBySide, bool automatic, bool temporaryInline}) before =
        _effective;
    _width = width;
    if (width <= _breakpoint) {
      _temporaryInlineMode = false;
    } else if (smoothResizeStartWidth != null &&
        !_temporaryInlineMode &&
        _renderSideBySideOption &&
        _useInlineViewWhenSpaceIsLimited &&
        smoothResizeStartWidth <= _breakpoint &&
        width > _breakpoint &&
        !_screenReaderMode &&
        !(_compactMode && _simpleDiff)) {
      _temporaryInlineMode = true;
    }
    if (notify && before != _effective) notifyListeners();
  }

  /// Upstream `resetWidthBasedLayout()`: drop the temporary inline layout and
  /// return to automatic width-based rendering.
  void resetWidthBasedLayout({bool notify = true}) {
    if (!_temporaryInlineMode) return;
    final ({bool sideBySide, bool automatic, bool temporaryInline}) before =
        _effective;
    _temporaryInlineMode = false;
    if (notify && before != _effective) notifyListeners();
  }
}

/// The shared, observable [DiffEditorOptions] object of a diff editor.
///
/// 1:1 with upstream `DiffEditorWidget._options` (`DiffEditorOptions`,
/// `diffEditorOptions.ts`): the widget and every feature read the *same* options
/// observables, and `diffEditorWidget.ts`
///
/// ```ts
/// override updateOptions(changedOptions: IDiffEditorOptions): void {
/// 	this._options.updateOptions(changedOptions);
/// }
/// ```
///
/// only forwards to that object — the DOM widget itself is never rebuilt.
///
/// The port's facade owns the options ([MonacoDiffEditor.diffOptions]) and
/// publishes them as this handle; a mounted `SemiDiffEditor` accepts it
/// (`diffOptionsHandle:`) and re-applies the options the diff computation
/// depends on in place, so `MonacoDiffEditor.updateOptions(diffOptions: ...)`
/// reaches the widget without the host rebuilding it.
///
/// The attached `SemiDiffEditor` consumes the options by class:
///
///   * **computation** — `ignoreTrimWhitespace`, `maxComputationTime`,
///     `diffAlgorithm`, `experimental.showMoves`, plus
///     `hideUnchangedRegions.contextLineCount` / `minimumLineCount` (upstream's
///     compute autorun reads those two on purpose, see
///     [DiffHideUnchangedRegionsOptions]): a change recomputes and commits a
///     new diff state;
///   * **render** — `hideUnchangedRegions.enabled` / `revealLineCount`,
///     `experimental.showEmptyDecorations`, `renderIndicators`,
///     `renderMarginRevertIcon`, `renderGutterMenu`, `accessibilityVerbose`,
///     `onlyShowAccessibleDiffViewer`, `diffWordWrap`, `enableSplitViewResizing`
///     and `splitViewDefaultRatio`: a change re-renders in place, exactly like
///     the upstream features re-reading their observables;
///   * **inline view** — `hideOriginalLineNumbers` and `compactMode`
///     (`inlineViewHideOriginalLineNumbers = hideOriginalLineNumbers ||
///     compactMode`): a change re-renders the inline deleted-code margin and
///     the collapsed unchanged-region bands in place. When `compactMode` is
///     pushed here the widget also reconfigures its attached
///     [DiffEditorLayoutController] with it;
///   * **layout** — `renderSideBySide`, `useInlineViewWhenSpaceIsLimited` and
///     `renderSideBySideInlineBreakpoint` are applied through
///     [DiffEditorLayoutController] (the facade updates both the controller and
///     this handle in `MonacoDiffEditor.updateOptions`, so one source of truth
///     remains); the widget never applies them from this handle.
class DiffEditorOptionsHandle extends ChangeNotifier {
  DiffEditorOptionsHandle({DiffEditorOptions? options})
    : _options = options ?? DiffEditorOptions();

  /// The current options (`this._options.read(reader)` upstream).
  DiffEditorOptions get value => _options;
  DiffEditorOptions _options;

  /// Replaces the observable options; returns whether the value changed
  /// (upstream `updateOptions` notifies only the observables that changed).
  bool update(DiffEditorOptions options, {bool notify = true}) {
    if (options == _options) return false;
    _options = options;
    if (notify) notifyListeners();
    return true;
  }

  @override
  String toString() => 'DiffEditorOptionsHandle($value)';
}
