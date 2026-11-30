// 1:1 port of
// vscode/src/vs/editor/browser/widget/codeEditor/embeddedCodeEditorWidget.ts
//
// Adaptations:
//   - TS interfaces erased in this port (`ICodeEditor`, `ServicesAccessor`, ...)
//     are represented by the existing narrow carriers; their members are read
//     through `dynamic` so a fake can preserve the exact call shape.
//   - `objects.mixin` is the same-version body from base/common/objects.dart.

import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../base/common/objects.dart' show mixin;
import '../../services/code_editor_service.dart' show ICodeEditorService;
import '../../../../platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;
import '../codeEditor/code_editor_widget.dart'
    show CodeEditorWidget, ICodeEditorWidgetOptions;

Map<String, Object?> _parentRawOptions(Object parentEditor) =>
    (parentEditor as dynamic).getRawOptions() as Map<String, Object?>;

Object? _parentOverflowWidgetsDomNode(Object parentEditor) =>
    (parentEditor as dynamic).getOverflowWidgetsDomNode();

/// 1:1: `export class EmbeddedCodeEditorWidget extends CodeEditorWidget`.
class EmbeddedCodeEditorWidget extends CodeEditorWidget {
  EmbeddedCodeEditorWidget(
    Object domElement,
    Map<String, Object?> options,
    ICodeEditorWidgetOptions codeEditorWidgetOptions,
    Object parentEditor, {
    required Object instantiationService,
    required Object codeEditorService,
    required Object commandService,
    required Object contextKeyService,
    required Object themeService,
    required Object notificationService,
    required Object accessibilityService,
    required Object languageConfigurationService,
    required Object languageFeaturesService,
    required Object userInteractionService,
  }) : super(
          domElement,
          <String, Object?>{
            ..._parentRawOptions(parentEditor),
            'overflowWidgetsDomNode': _parentOverflowWidgetsDomNode(parentEditor),
          },
          codeEditorWidgetOptions,
          instantiationService: instantiationService,
          codeEditorService: codeEditorService,
          commandService: commandService,
          contextKeyService: contextKeyService,
          themeService: themeService,
          notificationService: notificationService,
          accessibilityService: accessibilityService,
          languageConfigurationService: languageConfigurationService,
          languageFeaturesService: languageFeaturesService,
          userInteractionService: userInteractionService,
        ) {
    _parentEditor = parentEditor;
    _overwriteOptions = Map<String, Object?>.from(options);

    super.updateOptions(_overwriteOptions);

    _parentConfigurationListener =
        (parentEditor as dynamic).onDidChangeConfiguration(
      (dynamic e) => _onParentConfigurationChanged(e),
    );
    register(_parentConfigurationListener);
  }

  late final Object _parentEditor;
  late final Map<String, Object?> _overwriteOptions;
  late final IDisposable _parentConfigurationListener;

  /// 1:1: `getParentEditor(): ICodeEditor`.
  Object getParentEditor() => _parentEditor;

  /// 1:1: `_onParentConfigurationChanged(e: ConfigurationChangedEvent): void`.
  void _onParentConfigurationChanged(Object? e) {
    super.updateOptions(_parentRawOptions(_parentEditor));
    super.updateOptions(_overwriteOptions);
  }

  /// 1:1: `override updateOptions(newOptions: IEditorOptions): void`.
  @override
  void updateOptions(Map<String, Object?>? newOptions) {
    mixin(_overwriteOptions, newOptions, true);
    super.updateOptions(_overwriteOptions);
  }
}

/// 1:1: `export function getOuterEditor(accessor: ServicesAccessor)`.
Object? getOuterEditor(ServicesAccessor accessor) {
  final Object? editorService = accessor.get(ICodeEditorService);
  final Object? editor = editorService == null
      ? null
      : (editorService as dynamic).getFocusedCodeEditor();
  if (editor is EmbeddedCodeEditorWidget) {
    return editor.getParentEditor();
  }
  return editor;
}
