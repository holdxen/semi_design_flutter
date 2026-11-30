// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/folding/browser/foldingDecorations.ts
// @bfbf12b
// Translated 1:1 from TypeScript. Do not refactor.
//
// Platform adaptations (no algorithm/control-flow change):
//   - `ModelDecorationOptions.register({...})` returns an opaque options
//     instance in source. Carried by [FoldingDecorationOptions] value class
//     with exactly the fields the source object literals pass. The 12 static
//     registrations become 12 static final instances, preserving identity
//     (the source compares decoration options by reference in tests).
//   - `ICodeEditor` / `IModelDecorationOptions` / `IModelDecorationsChangeAccessor`
//     are erased interfaces (common/model.ts + browser/editorBrowser.ts);
//     declared as minimal local contracts (established repo convention).
//   - `showFoldingControls: 'always' | 'never' | 'mouseover'` -> class static
//     const strings with the same literal values.
//   - Theme color/icon registrations (registerColor/registerIcon) ported 1:1
//     using the existing colorUtils/iconRegistry APIs.
// ---------------------------------------------------------------------------

import '../../../../base/common/codicons.dart' show Codicon;
import '../../../../base/common/themables.dart' show ThemeIcon;
import '../../../../nls.dart' show localize;
import '../../../../platform/theme/common/color_registry.dart'
    show editorSelectionBackground, registerColor;
import '../../../../platform/theme/common/color_utils.dart'
    show ColorDefaults, transparent;
import '../../../../platform/theme/common/colors/base_colors.dart'
    show iconForeground;
import '../../../../platform/theme/common/icon_registry.dart' show registerIcon;
import '../../../../platform/theme/common/theme_service.dart'
    show themeColorFromId;
import '../../../common/model.dart'
    show MinimapPosition, TrackedRangeStickiness;
import './folding_model.dart'
    show
        IDecorationProvider,
        IModelDecorationOptions,
        IModelDecorationsChangeAccessor;

// ---------------------------------------------------------------------------
// Local minimal contracts (erased interfaces in source)
// ---------------------------------------------------------------------------

/// Minimal `ICodeEditor` surface used here.
abstract class ICodeEditorForFoldingDecorations {
  T? changeDecorations<T>(
      T? Function(IModelDecorationsChangeAccessor accessor) callback);
  void removeDecorations(List<String> decorationIds);
}

/// 1:1: carrier of `ModelDecorationOptions.register({...})` object literals.
class FoldingDecorationOptions implements IModelDecorationOptions {
  FoldingDecorationOptions({
    this.description,
    this.stickiness,
    this.afterContentClassName,
    this.isWholeLine,
    this.linesDecorationsTooltip,
    this.firstLineDecorationClassName,
    this.className,
    this.minimap,
    this.inlineClassName,
  });

  final String? description;
  final int? stickiness;
  final String? afterContentClassName;
  final bool? isWholeLine;
  final String? linesDecorationsTooltip;
  final String? firstLineDecorationClassName;
  final String? className;
  final Map<String, Object?>? minimap;
  final String? inlineClassName;
}

// ---------------------------------------------------------------------------
// Theme color + icon registrations (1:1)
// ---------------------------------------------------------------------------

/// 1:1: `const foldBackground = registerColor('editor.foldBackground', {...}, ...)`
final String foldBackground = registerColor(
  'editor.foldBackground',
  ColorDefaults(
    light: transparent(editorSelectionBackground, 0.3),
    dark: transparent(editorSelectionBackground, 0.3),
    hcDark: null,
    hcLight: null,
  ),
  localize(
      'foldBackgroundBackground',
      'Background color behind folded ranges. The color must not be opaque so as not to hide underlying decorations.'),
  true,
);

/// 1:1: `registerColor('editor.foldPlaceholderForeground', {...}, ...)`
final String foldPlaceholderForeground = registerColor(
  'editor.foldPlaceholderForeground',
  ColorDefaults(
    light: '#808080',
    dark: '#808080',
    hcDark: null,
    hcLight: null,
  ),
  localize('collapsedTextColor',
      'Color of the collapsed text after the first line of a folded range.'),
);

/// 1:1: `registerColor('editorGutter.foldingControlForeground', iconForeground, ...)`
final String foldingControlForeground = registerColor(
  'editorGutter.foldingControlForeground',
  iconForeground,
  localize('editorGutter.foldingControlForeground',
      'Color of the folding control in the editor gutter.'),
);

/// 1:1: `export const foldingExpandedIcon = registerIcon(...)`
final ThemeIcon foldingExpandedIcon = registerIcon(
  'folding-expanded',
  Codicon['chevronDown']!,
  localize('foldingExpandedIcon',
      'Icon for expanded ranges in the editor glyph margin.'),
);

/// 1:1: `export const foldingCollapsedIcon = registerIcon(...)`
final ThemeIcon foldingCollapsedIcon = registerIcon(
  'folding-collapsed',
  Codicon['chevronRight']!,
  localize('foldingCollapsedIcon',
      'Icon for collapsed ranges in the editor glyph margin.'),
);

/// 1:1: `export const foldingManualCollapsedIcon = registerIcon(...)`
final ThemeIcon foldingManualCollapsedIcon = registerIcon(
  'folding-manual-collapsed',
  foldingCollapsedIcon,
  localize('foldingManualCollapedIcon',
      'Icon for manually collapsed ranges in the editor glyph margin.'),
);

/// 1:1: `export const foldingManualExpandedIcon = registerIcon(...)`
final ThemeIcon foldingManualExpandedIcon = registerIcon(
  'folding-manual-expanded',
  foldingExpandedIcon,
  localize('foldingManualExpandedIcon',
      'Icon for manually expanded ranges in the editor glyph margin.'),
);

/// 1:1: `const foldedBackgroundMinimap = { color: themeColorFromId(foldBackground), position: MinimapPosition.Inline }`
final Map<String, Object?> foldedBackgroundMinimap = <String, Object?>{
  'color': themeColorFromId(foldBackground),
  'position': MinimapPosition.Inline,
};

/// 1:1: `const collapsed = localize('linesCollapsed', "Click to expand the range.")`
final String collapsed =
    localize('linesCollapsed', 'Click to expand the range.');

/// 1:1: `const expanded = localize('linesExpanded', "Click to collapse the range.")`
final String expanded =
    localize('linesExpanded', 'Click to collapse the range.');

// ---------------------------------------------------------------------------
// 1:1: `export class FoldingDecorationProvider implements IDecorationProvider`
// ---------------------------------------------------------------------------

class FoldingDecorationProvider implements IDecorationProvider {
  FoldingDecorationProvider(this.editor);

  final Object editor;

  /// showFoldingControls: 'always' | 'never' | 'mouseover' = 'mouseover'
  String showFoldingControls = 'mouseover';

  /// showFoldingHighlights: boolean = true
  bool showFoldingHighlights = true;

  // 1:1: `private static readonly COLLAPSED_VISUAL_DECORATION = ModelDecorationOptions.register({...})`
  static final FoldingDecorationOptions collapsedVisualDecoration =
      FoldingDecorationOptions(
    description: 'folding-collapsed-visual-decoration',
    stickiness: TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges,
    afterContentClassName: 'inline-folded',
    isWholeLine: true,
    linesDecorationsTooltip: collapsed,
    firstLineDecorationClassName: ThemeIcon.asClassName(foldingCollapsedIcon),
  );

  // 1:1: `COLLAPSED_HIGHLIGHTED_VISUAL_DECORATION`
  static final FoldingDecorationOptions collapsedHighlightedVisualDecoration =
      FoldingDecorationOptions(
    description: 'folding-collapsed-highlighted-visual-decoration',
    stickiness: TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges,
    afterContentClassName: 'inline-folded',
    className: 'folded-background',
    minimap: foldedBackgroundMinimap,
    isWholeLine: true,
    linesDecorationsTooltip: collapsed,
    firstLineDecorationClassName: ThemeIcon.asClassName(foldingCollapsedIcon),
  );

  // 1:1: `MANUALLY_COLLAPSED_VISUAL_DECORATION`
  static final FoldingDecorationOptions manuallyCollapsedVisualDecoration =
      FoldingDecorationOptions(
    description: 'folding-manually-collapsed-visual-decoration',
    stickiness: TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges,
    afterContentClassName: 'inline-folded',
    isWholeLine: true,
    linesDecorationsTooltip: collapsed,
    firstLineDecorationClassName:
        ThemeIcon.asClassName(foldingManualCollapsedIcon),
  );

  // 1:1: `MANUALLY_COLLAPSED_HIGHLIGHTED_VISUAL_DECORATION`
  static final FoldingDecorationOptions
      manuallyCollapsedHighlightedVisualDecoration = FoldingDecorationOptions(
    description: 'folding-manually-collapsed-highlighted-visual-decoration',
    stickiness: TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges,
    afterContentClassName: 'inline-folded',
    className: 'folded-background',
    minimap: foldedBackgroundMinimap,
    isWholeLine: true,
    linesDecorationsTooltip: collapsed,
    firstLineDecorationClassName:
        ThemeIcon.asClassName(foldingManualCollapsedIcon),
  );

  // 1:1: `NO_CONTROLS_COLLAPSED_RANGE_DECORATION`
  static final FoldingDecorationOptions noControlsCollapsedRangeDecoration =
      FoldingDecorationOptions(
    description: 'folding-no-controls-range-decoration',
    stickiness: TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges,
    afterContentClassName: 'inline-folded',
    isWholeLine: true,
    linesDecorationsTooltip: collapsed,
  );

  // 1:1: `NO_CONTROLS_COLLAPSED_HIGHLIGHTED_RANGE_DECORATION`
  static final FoldingDecorationOptions
      noControlsCollapsedHighlightedRangeDecoration = FoldingDecorationOptions(
    description: 'folding-no-controls-range-decoration',
    stickiness: TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges,
    afterContentClassName: 'inline-folded',
    className: 'folded-background',
    minimap: foldedBackgroundMinimap,
    isWholeLine: true,
    linesDecorationsTooltip: collapsed,
  );

  // 1:1: `EXPANDED_VISUAL_DECORATION`
  static final FoldingDecorationOptions expandedVisualDecoration =
      FoldingDecorationOptions(
    description: 'folding-expanded-visual-decoration',
    stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
    isWholeLine: true,
    firstLineDecorationClassName:
        'alwaysShowFoldIcons ' + ThemeIcon.asClassName(foldingExpandedIcon),
    linesDecorationsTooltip: expanded,
  );

  // 1:1: `EXPANDED_AUTO_HIDE_VISUAL_DECORATION`
  static final FoldingDecorationOptions expandedAutoHideVisualDecoration =
      FoldingDecorationOptions(
    description: 'folding-expanded-auto-hide-visual-decoration',
    stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
    isWholeLine: true,
    firstLineDecorationClassName: ThemeIcon.asClassName(foldingExpandedIcon),
    linesDecorationsTooltip: expanded,
  );

  // 1:1: `MANUALLY_EXPANDED_VISUAL_DECORATION`
  static final FoldingDecorationOptions manuallyExpandedVisualDecoration =
      FoldingDecorationOptions(
    description: 'folding-manually-expanded-visual-decoration',
    stickiness: TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges,
    isWholeLine: true,
    firstLineDecorationClassName:
        'alwaysShowFoldIcons ' + ThemeIcon.asClassName(foldingManualExpandedIcon),
    linesDecorationsTooltip: expanded,
  );

  // 1:1: `MANUALLY_EXPANDED_AUTO_HIDE_VISUAL_DECORATION`
  static final FoldingDecorationOptions
      manuallyExpandedAutoHideVisualDecoration = FoldingDecorationOptions(
    description: 'folding-manually-expanded-auto-hide-visual-decoration',
    stickiness: TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges,
    isWholeLine: true,
    firstLineDecorationClassName:
        ThemeIcon.asClassName(foldingManualExpandedIcon),
    linesDecorationsTooltip: expanded,
  );

  // 1:1: `NO_CONTROLS_EXPANDED_RANGE_DECORATION`
  static final FoldingDecorationOptions noControlsExpandedRangeDecoration =
      FoldingDecorationOptions(
    description: 'folding-no-controls-range-decoration',
    stickiness: TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges,
    isWholeLine: true,
  );

  // 1:1: `HIDDEN_RANGE_DECORATION`
  static final FoldingDecorationOptions hiddenRangeDecoration =
      FoldingDecorationOptions(
    description: 'folding-hidden-range-decoration',
    stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
  );

  @override
  IModelDecorationOptions getDecorationOption(
      bool isCollapsed, bool isHidden, bool isManual) {
    if (isHidden) {
      // is inside another collapsed region
      return hiddenRangeDecoration;
    }
    if (showFoldingControls == 'never') {
      if (isCollapsed) {
        return showFoldingHighlights
            ? noControlsCollapsedHighlightedRangeDecoration
            : noControlsCollapsedRangeDecoration;
      }
      return noControlsExpandedRangeDecoration;
    }
    if (isCollapsed) {
      return isManual
          ? (showFoldingHighlights
              ? manuallyCollapsedHighlightedVisualDecoration
              : manuallyCollapsedVisualDecoration)
          : (showFoldingHighlights
              ? collapsedHighlightedVisualDecoration
              : collapsedVisualDecoration);
    } else if (showFoldingControls == 'mouseover') {
      return isManual
          ? manuallyExpandedAutoHideVisualDecoration
          : expandedAutoHideVisualDecoration;
    } else {
      return isManual
          ? manuallyExpandedVisualDecoration
          : expandedVisualDecoration;
    }
  }

  @override
  T? changeDecorations<T>(
      T? Function(IModelDecorationsChangeAccessor accessor) callback) {
    return (editor as dynamic).changeDecorations<T>(callback);
  }

  @override
  void removeDecorations(List<String> decorationIds) {
    (editor as dynamic).removeDecorations(decorationIds);
  }
}
