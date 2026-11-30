// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/widget/multi_diff_editor/
// multiDiffEditorOptions.ts @bfbf12b (59 lines). Translated 1:1.
//
// Adaptations:
//   - Erased interfaces are local carriers; `MultiDiffEditorVariant` /
//     `DiffEditorVariant` are Dart type aliases for `String`.
// ---------------------------------------------------------------------------

export '../../../common/multi_diff_editor.dart' show multiDiffEditorVariants;

import '../../../common/config/editor_options.dart' show IDiffEditorOptions;

/// 1:1: `export type MultiDiffEditorVariant` / `DiffEditorVariant`.
typedef MultiDiffEditorVariant = String;
typedef DiffEditorVariant = String;

/// 1:1: `interface IMultiDiffEditorWidgetOptions`
class IMultiDiffEditorWidgetOptions {
  IMultiDiffEditorWidgetOptions({
    required this.variant,
    this.diffEditorOptions,
  });

  /// Selects the layout and density treatment for the multi-diff editor.
  final MultiDiffEditorVariant variant;
  final IDiffEditorOptions? diffEditorOptions;
}

/// 1:1: `interface IMultiDiffEditorVariantConfiguration`
class IMultiDiffEditorVariantConfiguration {
  IMultiDiffEditorVariantConfiguration({
    this.diffEditorVariant,
    required this.classNames,
    required this.horizontalInsets,
    required this.headerHeight,
    required this.contentBottomPadding,
    required this.headerClickToCollapse,
    this.diffEditorOptions,
  });

  final DiffEditorVariant? diffEditorVariant;
  final List<String> classNames;
  final ({int left, int right}) horizontalInsets;
  final int headerHeight;
  final int contentBottomPadding;
  final bool headerClickToCollapse;
  final IDiffEditorOptions? diffEditorOptions;
}

/// 1:1: `export function getMultiDiffEditorVariantConfiguration`
IMultiDiffEditorVariantConfiguration getMultiDiffEditorVariantConfiguration(
    MultiDiffEditorVariant variant) {
  switch (variant) {
    case 'noCardsNonCompact':
      return IMultiDiffEditorVariantConfiguration(
        classNames: <String>['multiDiffEditor-standard'],
        horizontalInsets: (left: 9, right: 9),
        headerHeight: 40,
        contentBottomPadding: 0,
        headerClickToCollapse: false,
      );
    case 'noCards':
      return IMultiDiffEditorVariantConfiguration(
        classNames: <String>['multiDiffEditor-compact'],
        horizontalInsets: (left: 0, right: 0),
        headerHeight: 32,
        contentBottomPadding: 8,
        headerClickToCollapse: true,
        diffEditorOptions: IDiffEditorOptions()
          ..hideOriginalLineNumbers = true,
      );
    case 'cards':
      return IMultiDiffEditorVariantConfiguration(
        diffEditorVariant: 'compact',
        classNames: <String>[
          'multiDiffEditor-compact',
          'multiDiffEditor-card'
        ],
        horizontalInsets: (left: 9, right: 9),
        headerHeight: 40,
        contentBottomPadding: 0,
        headerClickToCollapse: true,
        diffEditorOptions: IDiffEditorOptions()
          ..hideOriginalLineNumbers = true,
      );
    default:
      // Source has no default branch (exhaustive switch over the union);
      // Dart requires a return, so mirror the first case's shape via a
      // StateError for out-of-domain variants.
      throw StateError('Unknown multi-diff editor variant: $variant');
  }
}
