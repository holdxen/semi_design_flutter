// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/colorPicker/browser/standaloneColorPicker/standaloneColorPickerActions.ts
// (85 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../../base/common/key_codes.dart' show KeyCode;
import '../../../../../nls.dart' show localize, localize2;
import '../../../../../platform/actions/common/actions.dart' show MenuId;
import '../../../../../platform/commands/common/commands.dart'
    show ICommandMetadata;
import '../../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;
import '../../../../browser/editor_extensions.dart'
    show
        EditorAction,
        EditorAction2,
        IActionOptions,
        ICommandKeybindingsOptions,
        ServicesAccessor;
import '../../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../colorPicker/browser/standaloneColorPicker/standalone_color_picker_controller.dart'
    show StandaloneColorPickerController;

/// 1:1: `ShowOrFocusStandaloneColorPicker`.
class ShowOrFocusStandaloneColorPicker extends EditorAction2 {
  ShowOrFocusStandaloneColorPicker()
      : super(<String, Object?>{
          'id': 'editor.action.showOrFocusStandaloneColorPicker',
          'title': <String, Object?>{
            ..._localizedToMap(localize2('showOrFocusStandaloneColorPicker',
                'Show or Focus Standalone Color Picker')),
            'mnemonicTitle': localize(
              <String, Object?>{
                'key': 'mishowOrFocusStandaloneColorPicker',
                'comment': <Object>['&& denotes a mnemonic'],
              },
              '&&Show or Focus Standalone Color Picker',
            ),
          },
          'precondition': null,
          'menu': <Object>[<String, Object?>{'id': MenuId.CommandPalette}],
          'metadata': ICommandMetadata(
            description: localize2(
                'showOrFocusStandaloneColorPickerDescription',
                'Show or focus a standalone color picker which uses the default color provider. It displays hex/rgb/hsl colors.'),
          ),
        });

  static Map<String, Object?> _localizedToMap(Object value) {
    final dynamic v = value;
    return <String, Object?>{'value': v.value, 'original': v.original};
  }

  @override
  Object? runEditorCommand(ServicesAccessor accessor, Object editor,
      [List<Object?> args = const <Object?>[]]) {
    StandaloneColorPickerController.get(editor)?.showOrFocus();
    return null;
  }
}

/// 1:1: `HideStandaloneColorPicker`.
class HideStandaloneColorPicker extends EditorAction {
  HideStandaloneColorPicker()
      : super(IActionOptions(
          id: 'editor.action.hideColorPicker',
          label: localize2(
            <String, Object?>{
              'key': 'hideColorPicker',
              'comment': <Object>['Action that hides the color picker'],
            },
            'Hide the Color Picker',
          ),
          precondition: EditorContextKeys.standaloneColorPickerVisible
              .isEqualTo(true),
          kbOpts: ICommandKeybindingsOptions(
            primary: KeyCode.Escape,
            weight: KeybindingWeight.EditorContrib,
          ),
          metadata: ICommandMetadata(
            description: localize2('hideColorPickerDescription',
                'Hide the standalone color picker.'),
          ),
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, [Object? args]) {
    StandaloneColorPickerController.get(editor)?.hide();
  }
}

/// 1:1: `InsertColorWithStandaloneColorPicker`.
class InsertColorWithStandaloneColorPicker extends EditorAction {
  InsertColorWithStandaloneColorPicker()
      : super(IActionOptions(
          id: 'editor.action.insertColorWithStandaloneColorPicker',
          label: localize2(
            <String, Object?>{
              'key': 'insertColorWithStandaloneColorPicker',
              'comment': <Object>[
                'Action that inserts color with standalone color picker'
              ],
            },
            'Insert Color with Standalone Color Picker',
          ),
          precondition: EditorContextKeys.standaloneColorPickerFocused
              .isEqualTo(true),
          kbOpts: ICommandKeybindingsOptions(
            primary: KeyCode.Enter,
            weight: KeybindingWeight.EditorContrib,
          ),
          metadata: ICommandMetadata(
            description: localize2(
                'insertColorWithStandaloneColorPickerDescription',
                'Insert hex/rgb/hsl colors with the focused standalone color picker.'),
          ),
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, [Object? args]) {
    StandaloneColorPickerController.get(editor)?.insertColor();
  }
}
