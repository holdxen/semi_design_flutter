// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/drop_or_paste_into/browser/copyPasteContribution.ts
// (128 lines). Translated 1:1. Do not refactor.
//
// Adaptations: registries and controller are injected as narrow carriers.
// ---------------------------------------------------------------------------

import '../../../../base/common/hierarchical_kind.dart' show HierarchicalKind;
import '../../../browser/editor_extensions.dart'
    show EditorContributionInstantiation;

/// 1:1: `pasteAsCommandId`.
const String pasteAsCommandId = 'editor.action.pasteAs';

/// 1:1: registration seam.
class CopyPasteContributionEnvironment {
  CopyPasteContributionEnvironment({
    required this.registerContribution,
    required this.registerFeature,
    required this.registerCommand,
    required this.registerAction,
    required this.getController,
  });
  final void Function(String id, int instantiation) registerContribution;
  final void Function(String name) registerFeature;
  final void Function(String id, int primary, int weight,
      Object? Function(Object editor) handler) registerCommand;
  final void Function(String id, Object? Function(Object editor, Object? args) run)
      registerAction;
  final Object? Function(Object editor) getController;
}

/// 1:1: side-effect registrations.
void registerCopyPasteContribution(CopyPasteContributionEnvironment env) {
  env.registerContribution(
      'copyPasteController', EditorContributionInstantiation.Eager);
  env.registerFeature('DefaultPasteProvidersFeature');

  env.registerCommand('editor.changePasteType', 2048 | 89, 100, (Object editor) {
    final Object? controller = env.getController(editor);
    if (controller != null) (controller as dynamic).changePasteType();
    return null;
  });
  env.registerCommand('editor.hidePasteWidget', 9, 100, (Object editor) {
    final Object? controller = env.getController(editor);
    if (controller != null) (controller as dynamic).clearWidgets();
    return null;
  });

  env.registerAction(pasteAsCommandId, (Object editor, Object? args) {
    Object? preference;
    if (args != null) {
      final Map<String, Object?> a = args as Map<String, Object?>;
      if (a.containsKey('kind')) {
        preference = <String, Object?>{
          'only': HierarchicalKind(a['kind'] as String),
        };
      } else if (a.containsKey('preferences')) {
        preference = <String, Object?>{
          'preferences': (a['preferences'] as List<Object?>)
              .map((Object? k) => HierarchicalKind(k as String))
              .toList(),
        };
      }
    }
    final Object? controller = env.getController(editor);
    if (controller != null) {
      return (controller as dynamic).pasteAs(preference);
    }
    return null;
  });
  env.registerAction('editor.action.pasteAsText', (Object editor, Object? args) {
    final Object? controller = env.getController(editor);
    if (controller != null) {
      return (controller as dynamic)
          .pasteAs(<String, Object?>{'providerId': 'text'});
    }
    return null;
  });
}
