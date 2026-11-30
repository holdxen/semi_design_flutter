// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/standalone/browser/toggle_high_contrast/toggleHighContrast.ts
// (42 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../platform/theme/common/theme.dart' show isDark, isHighContrast;
import '../../../browser/editor_extensions.dart'
    show EditorAction, IActionOptions, ServicesAccessor, registerEditorAction;
import '../../../common/standalone_strings.dart' show ToggleHighContrastNLS;
import '../../common/standalone_theme.dart' show IStandaloneThemeService;
import '../standalone_theme_service.dart'
    show
        HC_BLACK_THEME_NAME,
        HC_LIGHT_THEME_NAME,
        VS_DARK_THEME_NAME,
        VS_LIGHT_THEME_NAME;

class ToggleHighContrast extends EditorAction {
  ToggleHighContrast()
      : super(IActionOptions(
          id: 'editor.action.toggleHighContrast',
          precondition: null,
          label: ToggleHighContrastNLS.toggleHighContrast,
          alias: 'Toggle High Contrast Theme',
        )) {
    _originalThemeName = null;
  }

  String? _originalThemeName;

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final Object standaloneThemeService =
        accessor.get(IStandaloneThemeService) as Object;
    final Object currentTheme =
        (standaloneThemeService as dynamic).getColorTheme() as Object;
    final Object type = (currentTheme as dynamic).type;
    if (isHighContrast(type as dynamic)) {
      (standaloneThemeService as dynamic).setTheme(_originalThemeName ??
          (isDark(type as dynamic) ? VS_DARK_THEME_NAME : VS_LIGHT_THEME_NAME));
      _originalThemeName = null;
    } else {
      (standaloneThemeService as dynamic).setTheme(
          isDark(type as dynamic) ? HC_BLACK_THEME_NAME : HC_LIGHT_THEME_NAME);
      _originalThemeName = (currentTheme as dynamic).themeName as String;
    }
  }
}

/// 1:1: module-level registration.
void registerToggleHighContrast() {
  registerEditorAction(() => ToggleHighContrast());
}
