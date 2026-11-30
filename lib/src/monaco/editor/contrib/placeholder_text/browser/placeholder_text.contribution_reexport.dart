// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/placeholder_text/browser/placeholderText.contribution.ts
// (17 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../nls.dart' show localize;
import '../../../browser/editor_extensions.dart'
    show EditorContributionInstantiation;

/// 1:1: registration seam.
class PlaceholderTextContributionEnvironment {
  PlaceholderTextContributionEnvironment({
    required this.registerContribution,
    required this.registerColor,
  });
  final void Function(String id, int instantiation, bool wrapped)
      registerContribution;
  final void Function(String id, Object defaults, String description)
      registerColor;
}

/// 1:1: side-effect registrations.
void registerPlaceholderTextContribution(
    PlaceholderTextContributionEnvironment env) {
  env.registerContribution('editor.contrib.placeholderText',
      EditorContributionInstantiation.Eager, true);
  env.registerColor(
    'editor.placeholder.foreground',
    'ghostTextForeground',
    localize('placeholderForeground',
        'Foreground color of the placeholder text in the editor.'),
  );
}
