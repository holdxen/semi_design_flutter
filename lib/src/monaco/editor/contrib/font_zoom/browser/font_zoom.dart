// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/font_zoom/browser/fontZoom.ts @bfbf12b
// Translated 1:1. EditorAction/registration from the local
// editorExtensionsContracts.dart carrier (editorExtensions.ts pending).
// ---------------------------------------------------------------------------

import '../../../browser/editor_extensions_contracts.dart'
    show EditorAction, IEditorActionOptions, registerEditorAction;
import '../../../common/config/editor_zoom.dart' show EditorZoom;
import '../../../../nls.dart' show localize2;

abstract class _Editor {}

/// 1:1: `class EditorFontZoomIn extends EditorAction`
class EditorFontZoomIn extends EditorAction {
  EditorFontZoomIn()
      : _options = IEditorActionOptions(
          id: 'editor.action.fontZoomIn',
          label: localize2('EditorFontZoomIn.label', 'Increase Editor Font Size'),
          precondition: null,
        );

  final IEditorActionOptions _options;
  @override
  String get id => _options.id;
  @override
  Object get label => _options.label;
  @override
  Object? get precondition => _options.precondition;

  @override
  void run(Object accessor, Object editor, [Object? args]) {
    EditorZoom.setZoomLevel(EditorZoom.getZoomLevel() + 1);
  }
}

/// 1:1: `class EditorFontZoomOut extends EditorAction`
class EditorFontZoomOut extends EditorAction {
  EditorFontZoomOut()
      : _options = IEditorActionOptions(
          id: 'editor.action.fontZoomOut',
          label: localize2('EditorFontZoomOut.label', 'Decrease Editor Font Size'),
          precondition: null,
        );

  final IEditorActionOptions _options;
  @override
  String get id => _options.id;
  @override
  Object get label => _options.label;
  @override
  Object? get precondition => _options.precondition;

  @override
  void run(Object accessor, Object editor, [Object? args]) {
    EditorZoom.setZoomLevel(EditorZoom.getZoomLevel() - 1);
  }
}

/// 1:1: `class EditorFontZoomReset extends EditorAction`
class EditorFontZoomReset extends EditorAction {
  EditorFontZoomReset()
      : _options = IEditorActionOptions(
          id: 'editor.action.fontZoomReset',
          label: localize2('EditorFontZoomReset.label', 'Reset Editor Font Size'),
          precondition: null,
        );

  final IEditorActionOptions _options;
  @override
  String get id => _options.id;
  @override
  Object get label => _options.label;
  @override
  Object? get precondition => _options.precondition;

  @override
  void run(Object accessor, Object editor, [Object? args]) {
    EditorZoom.setZoomLevel(0);
  }
}

/// 1:1: three `registerEditorAction(...)` calls
void registerFontZoomActions() {
  registerEditorAction(EditorFontZoomIn);
  registerEditorAction(EditorFontZoomOut);
  registerEditorAction(EditorFontZoomReset);
}
