// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/theme/browser/defaultStyles.ts (259 lines).
// Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../theme/common/colorRegistry.dart' as cr;
import '../../theme/common/colorUtils.dart' as cu;

/// Injectable CSS variable resolvers (replay sets them to identity).
String Function(String) defaultStylesAsCssVariable = cu.asCssVariable;
String Function(String, String) defaultStylesAsCssVariableWithDefault =
    cu.asCssVariableWithDefault;

String _css(String id) => defaultStylesAsCssVariable(id);
String _cssDefault(String id, String def) =>
    defaultStylesAsCssVariableWithDefault(id, def);

/// 1:1: `overrideStyles`.
Map<String, Object?> overrideStyles(
    Map<String, Object?> override, Map<String, Object?> styles) {
  final Map<String, Object?> result = Map<String, Object?>.from(styles);
  for (final String key in override.keys) {
    final Object? value = override[key];
    result[key] = value != null ? _css(value as String) : null;
  }
  return result;
}

final Map<String, Object?> defaultKeybindingLabelStyles = <String, Object?>{
  'keybindingLabelBackground': _css(cr.keybindingLabelBackground),
  'keybindingLabelForeground': _css(cr.keybindingLabelForeground),
  'keybindingLabelBorder': _css(cr.keybindingLabelBorder),
  'keybindingLabelBottomBorder': _css(cr.keybindingLabelBottomBorder),
  'keybindingLabelShadow': _css(cr.widgetShadow),
};

final Map<String, Object?> defaultButtonStyles = <String, Object?>{
  'buttonForeground': _css(cr.buttonForeground),
  'buttonSeparator': _css(cr.buttonSeparator),
  'buttonBackground': _css(cr.buttonBackground),
  'buttonHoverBackground': _css(cr.buttonHoverBackground),
  'buttonSecondaryForeground': _css(cr.buttonSecondaryForeground),
  'buttonSecondaryBackground': _css(cr.buttonSecondaryBackground),
  'buttonSecondaryHoverBackground': _css(cr.buttonSecondaryHoverBackground),
  'buttonSecondaryBorder': _css(cr.buttonSecondaryBorder),
  'buttonBorder': _css(cr.buttonBorder),
};

final Map<String, Object?> defaultProgressBarStyles = <String, Object?>{
  'progressBarBackground': _css(cr.progressBarBackground),
};

final Map<String, Object?> defaultToggleStyles = <String, Object?>{
  'inputActiveOptionBorder': _css(cr.inputActiveOptionBorder),
  'inputActiveOptionForeground': _css(cr.inputActiveOptionForeground),
  'inputActiveOptionBackground': _css(cr.inputActiveOptionBackground),
};

final Map<String, Object?> defaultRadioStyles = <String, Object?>{
  'activeForeground': _css(cr.radioActiveForeground),
  'activeBackground': _css(cr.radioActiveBackground),
  'activeBorder': _css(cr.radioActiveBorder),
  'inactiveForeground': _css(cr.radioInactiveForeground),
  'inactiveBackground': _css(cr.radioInactiveBackground),
  'inactiveBorder': _css(cr.radioInactiveBorder),
  'inactiveHoverBackground': _css(cr.radioInactiveHoverBackground),
};

final Map<String, Object?> defaultCheckboxStyles = <String, Object?>{
  'checkboxBackground': _css(cr.checkboxBackground),
  'checkboxBorder': _css(cr.checkboxBorder),
  'checkboxForeground': _css(cr.checkboxForeground),
  'checkboxDisabledBackground': _css(cr.checkboxDisabledBackground),
  'checkboxDisabledForeground': _css(cr.checkboxDisabledForeground),
};

final Map<String, Object?> defaultDialogStyles = <String, Object?>{
  'dialogBackground': _css(cr.editorWidgetBackground),
  'dialogForeground': _css(cr.editorWidgetForeground),
  'dialogShadow': _css(cr.widgetShadow),
  'dialogBorder': _css(cr.widgetBorder),
  'errorIconForeground': _css(cr.problemsErrorIconForeground),
  'warningIconForeground': _css(cr.problemsWarningIconForeground),
  'infoIconForeground': _css(cr.problemsInfoIconForeground),
  'textLinkForeground': _css(cr.textLinkForeground),
};

final Map<String, Object?> defaultInputBoxStyles = <String, Object?>{
  'inputBackground': _css(cr.inputBackground),
  'inputForeground': _css(cr.inputForeground),
  'inputBorder': _css(cr.inputBorder),
  'inputValidationInfoBorder': _css(cr.inputValidationInfoBorder),
  'inputValidationInfoBackground': _css(cr.inputValidationInfoBackground),
  'inputValidationInfoForeground': _css(cr.inputValidationInfoForeground),
  'inputValidationWarningBorder': _css(cr.inputValidationWarningBorder),
  'inputValidationWarningBackground': _css(cr.inputValidationWarningBackground),
  'inputValidationWarningForeground': _css(cr.inputValidationWarningForeground),
  'inputValidationErrorBorder': _css(cr.inputValidationErrorBorder),
  'inputValidationErrorBackground': _css(cr.inputValidationErrorBackground),
  'inputValidationErrorForeground': _css(cr.inputValidationErrorForeground),
};

final Map<String, Object?> defaultFindWidgetStyles = <String, Object?>{
  'listFilterWidgetBackground': _css(cr.listFilterWidgetBackground),
  'listFilterWidgetOutline': _css(cr.listFilterWidgetOutline),
  'listFilterWidgetNoMatchesOutline': _css(cr.listFilterWidgetNoMatchesOutline),
  'listFilterWidgetShadow': _css(cr.listFilterWidgetShadow),
  'inputBoxStyles': Map<String, Object?>.from(defaultInputBoxStyles),
  'toggleStyles': Map<String, Object?>.from(defaultToggleStyles),
};

final Map<String, Object?> defaultCountBadgeStyles = <String, Object?>{
  'badgeBackground': _css(cr.badgeBackground),
  'badgeForeground': _css(cr.badgeForeground),
  'badgeBorder': _css(cr.contrastBorder),
};

final Map<String, Object?> defaultBreadcrumbsWidgetStyles = <String, Object?>{
  'breadcrumbsBackground': _css(cr.breadcrumbsBackground),
  'breadcrumbsForeground': _css(cr.breadcrumbsForeground),
  'breadcrumbsHoverForeground': _css(cr.breadcrumbsFocusForeground),
  'breadcrumbsFocusForeground': _css(cr.breadcrumbsFocusForeground),
  'breadcrumbsFocusAndSelectionForeground': _css(cr.breadcrumbsActiveSelectionForeground),
};

final Map<String, Object?> defaultListStyles = <String, Object?>{
  'listBackground': null,
  'listInactiveFocusForeground': null,
  'listFocusBackground': _css(cr.listFocusBackground),
  'listFocusForeground': _css(cr.listFocusForeground),
  'listFocusOutline': _css(cr.listFocusOutline),
  'listActiveSelectionBackground': _css(cr.listActiveSelectionBackground),
  'listActiveSelectionForeground': _css(cr.listActiveSelectionForeground),
  'listActiveSelectionIconForeground': _css(cr.listActiveSelectionIconForeground),
  'listFocusAndSelectionOutline': _css(cr.listFocusAndSelectionOutline),
  'listFocusAndSelectionBackground': _css(cr.listActiveSelectionBackground),
  'listFocusAndSelectionForeground': _css(cr.listActiveSelectionForeground),
  'listInactiveSelectionBackground': _css(cr.listInactiveSelectionBackground),
  'listInactiveSelectionIconForeground': _css(cr.listInactiveSelectionIconForeground),
  'listInactiveSelectionForeground': _css(cr.listInactiveSelectionForeground),
  'listInactiveFocusBackground': _css(cr.listInactiveFocusBackground),
  'listInactiveFocusOutline': _css(cr.listInactiveFocusOutline),
  'listHoverBackground': _css(cr.listHoverBackground),
  'listHoverForeground': _css(cr.listHoverForeground),
  'listDropOverBackground': _css(cr.listDropOverBackground),
  'listDropBetweenBackground': _css(cr.listDropBetweenBackground),
  'listSelectionOutline': _css(cr.activeContrastBorder),
  'listHoverOutline': _css(cr.activeContrastBorder),
  'treeIndentGuidesStroke': _css(cr.treeIndentGuidesStroke),
  'treeInactiveIndentGuidesStroke': _css(cr.treeInactiveIndentGuidesStroke),
  'treeStickyScrollBackground': null,
  'treeStickyScrollBorder': null,
  'treeStickyScrollShadow': _css(cr.scrollbarShadow),
  'tableColumnsBorder': _css(cr.tableColumnsBorder),
  'tableOddRowsBackgroundColor': _css(cr.tableOddRowsBackgroundColor),
};

final Map<String, Object?> defaultSelectBoxStyles = <String, Object?>{
  'selectBackground': _css(cr.selectBackground),
  'selectListBackground': _css(cr.selectListBackground),
  'selectForeground': _css(cr.selectForeground),
  'decoratorRightForeground': _css(cr.pickerGroupForeground),
  'selectBorder': _css(cr.selectBorder),
  'focusBorder': _css(cr.focusBorder),
  'listFocusBackground': _css(cr.quickInputListFocusBackground),
  'listInactiveSelectionIconForeground': _css(cr.quickInputListFocusIconForeground),
  'listFocusForeground': _css(cr.quickInputListFocusForeground),
  'listFocusOutline': _cssDefault(cr.activeContrastBorder, 'Color'),
  'listHoverBackground': _css(cr.listHoverBackground),
  'listHoverForeground': _css(cr.listHoverForeground),
  'listHoverOutline': _css(cr.activeContrastBorder),
  'selectListBorder': _css(cr.editorWidgetBorder),
  'listBackground': null,
  'listActiveSelectionBackground': null,
  'listActiveSelectionForeground': null,
  'listActiveSelectionIconForeground': null,
  'listFocusAndSelectionBackground': null,
  'listDropOverBackground': null,
  'listDropBetweenBackground': null,
  'listInactiveSelectionBackground': null,
  'listInactiveSelectionForeground': null,
  'listInactiveFocusBackground': null,
  'listInactiveFocusOutline': null,
  'listSelectionOutline': null,
  'listFocusAndSelectionForeground': null,
  'listFocusAndSelectionOutline': null,
  'listInactiveFocusForeground': null,
  'tableColumnsBorder': null,
  'tableOddRowsBackgroundColor': null,
  'treeIndentGuidesStroke': null,
  'treeInactiveIndentGuidesStroke': null,
  'treeStickyScrollBackground': null,
  'treeStickyScrollBorder': null,
  'treeStickyScrollShadow': null,
};

final Map<String, Object?> defaultMenuStyles = <String, Object?>{
  'shadowColor': _css(cr.widgetShadow),
  'borderColor': _cssDefault(cr.menuBorder, cr.editorWidgetBorder),
  'foregroundColor': _css(cr.menuForeground),
  'backgroundColor': _css(cr.menuBackground),
  'selectionForegroundColor': _css(cr.listHoverForeground),
  'selectionBackgroundColor': _css(cr.listHoverBackground),
  'selectionBorderColor': _css(cr.menuSelectionBorder),
  'separatorColor': _css(cr.menuSeparatorBackground),
  'scrollbarShadow': _css(cr.scrollbarShadow),
  'scrollbarSliderBackground': _css(cr.scrollbarSliderBackground),
  'scrollbarSliderHoverBackground': _css(cr.scrollbarSliderHoverBackground),
  'scrollbarSliderActiveBackground': _css(cr.scrollbarSliderActiveBackground),
};

Map<String, Object?> getKeybindingLabelStyles(Map<String, Object?> override) =>
    overrideStyles(override, defaultKeybindingLabelStyles);

Map<String, Object?> getButtonStyles(Map<String, Object?> override) =>
    overrideStyles(override, defaultButtonStyles);

Map<String, Object?> getProgressBarStyles(Map<String, Object?> override) =>
    overrideStyles(override, defaultProgressBarStyles);

Map<String, Object?> getToggleStyles(Map<String, Object?> override) =>
    overrideStyles(override, defaultToggleStyles);

Map<String, Object?> getDialogStyle(Map<String, Object?> override) =>
    overrideStyles(override, defaultDialogStyles);

Map<String, Object?> getInputBoxStyle(Map<String, Object?> override) =>
    overrideStyles(override, defaultInputBoxStyles);

Map<String, Object?> getCountBadgeStyle(Map<String, Object?> override) =>
    overrideStyles(override, defaultCountBadgeStyles);

Map<String, Object?> getBreadcrumbsWidgetStyles(Map<String, Object?> override) =>
    overrideStyles(override, defaultBreadcrumbsWidgetStyles);

Map<String, Object?> getListStyles(Map<String, Object?> override) =>
    overrideStyles(override, defaultListStyles);

Map<String, Object?> getSelectBoxStyles(Map<String, Object?> override) =>
    overrideStyles(override, defaultSelectBoxStyles);

Map<String, Object?> getMenuStyles(Map<String, Object?> override) =>
    overrideStyles(override, defaultMenuStyles);
