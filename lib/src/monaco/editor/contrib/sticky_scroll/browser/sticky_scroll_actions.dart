// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/sticky_scroll/browser/stickyScrollActions.ts
// (149 lines). Translated 1:1. Do not refactor.
//
// Adaptations: action metadata and collaborators are injected as carriers.
// ---------------------------------------------------------------------------

import '../../../browser/editor_extensions.dart' show ServicesAccessor;

/// 1:1: action description carrier.
class StickyScrollActionDescription {
  StickyScrollActionDescription({
    required this.id,
    required this.title,
    this.precondition,
    this.keybinding,
  });
  final String id;
  final String title;
  final Object? precondition;
  final Map<String, Object?>? keybinding;
}

/// 1:1: environment for action execution.
class StickyScrollActionsEnvironment {
  StickyScrollActionsEnvironment({
    required this.getValue,
    required this.updateValue,
    required this.getController,
  });
  final Object? Function(String key) getValue;
  final void Function(String key, Object value) updateValue;
  final Object? Function(Object editor) getController;
}

abstract class _StickyScrollAction {
  _StickyScrollAction(this.description, this._env);
  final StickyScrollActionDescription description;
  final StickyScrollActionsEnvironment _env;

  Future<void> runEditorCommand(ServicesAccessor accessor, Object editor);

  dynamic controller(Object editor) => _env.getController(editor);
}

class ToggleStickyScroll extends _StickyScrollAction {
  ToggleStickyScroll(StickyScrollActionsEnvironment env)
      : super(
          StickyScrollActionDescription(
            id: 'editor.action.toggleStickyScroll',
            title: 'Toggle Editor Sticky Scroll',
          ),
          env,
        );

  @override
  Future<void> runEditorCommand(ServicesAccessor accessor, Object editor) async {
    final bool newValue = _env.getValue('editor.stickyScroll.enabled') != true;
    final bool isFocused = controller(editor)?.isFocused() == true;
    _env.updateValue('editor.stickyScroll.enabled', newValue);
    if (isFocused) {
      (editor as dynamic).focus();
    }
  }
}

class FocusStickyScroll extends _StickyScrollAction {
  FocusStickyScroll(StickyScrollActionsEnvironment env)
      : super(
          StickyScrollActionDescription(
            id: 'editor.action.focusStickyScroll',
            title: 'Focus Editor Sticky Scroll',
          ),
          env,
        );

  @override
  Future<void> runEditorCommand(ServicesAccessor accessor, Object editor) async {
    controller(editor)?.focus();
  }
}

class SelectNextStickyScrollLine extends _StickyScrollAction {
  SelectNextStickyScrollLine(StickyScrollActionsEnvironment env)
      : super(
          StickyScrollActionDescription(
            id: 'editor.action.selectNextStickyScrollLine',
            title: 'Select the next editor sticky scroll line',
            keybinding: <String, Object?>{'primary': 18},
          ),
          env,
        );

  @override
  Future<void> runEditorCommand(ServicesAccessor accessor, Object editor) async {
    controller(editor)?.focusNext();
  }
}

class SelectPreviousStickyScrollLine extends _StickyScrollAction {
  SelectPreviousStickyScrollLine(StickyScrollActionsEnvironment env)
      : super(
          StickyScrollActionDescription(
            id: 'editor.action.selectPreviousStickyScrollLine',
            title: 'Select the previous sticky scroll line',
            keybinding: <String, Object?>{'primary': 16},
          ),
          env,
        );

  @override
  Future<void> runEditorCommand(ServicesAccessor accessor, Object editor) async {
    controller(editor)?.focusPrevious();
  }
}

class GoToStickyScrollLine extends _StickyScrollAction {
  GoToStickyScrollLine(StickyScrollActionsEnvironment env)
      : super(
          StickyScrollActionDescription(
            id: 'editor.action.goToFocusedStickyScrollLine',
            title: 'Go to the focused sticky scroll line',
            keybinding: <String, Object?>{'primary': 3},
          ),
          env,
        );

  @override
  Future<void> runEditorCommand(ServicesAccessor accessor, Object editor) async {
    controller(editor)?.goToFocused();
  }
}

class SelectEditor extends _StickyScrollAction {
  SelectEditor(StickyScrollActionsEnvironment env)
      : super(
          StickyScrollActionDescription(
            id: 'editor.action.selectEditor',
            title: 'Select Editor',
            keybinding: <String, Object?>{'primary': 9},
          ),
          env,
        );

  @override
  Future<void> runEditorCommand(ServicesAccessor accessor, Object editor) async {
    controller(editor)?.selectEditor();
  }
}
