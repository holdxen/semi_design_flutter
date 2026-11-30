// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/inlineEdits/theme.ts
// (231 lines). Translated 1:1. Do not refactor.
//
// Adaptations: color identifiers are strings; registration data is replayed
// from the real TS module. The observable color getters map a tab action to the
// registered identifier (the theme service resolves it at render time).

import '../../../../../../base/common/observable.dart'
    show IObservable, IReader, constObservable;
import '../../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart' show InlineEditTabAction;

class InlineEditThemeRegistration {
  InlineEditThemeRegistration(this.id, this.defaults, this.description, this.needTransparency);
  final String id;
  final Object? defaults;
  final String description;
  final bool? needTransparency;
}

final List<InlineEditThemeRegistration> inlineEditThemeRegistrations = <InlineEditThemeRegistration>[
  InlineEditThemeRegistration("inlineEdit.originalBackground", "transparent(diffRemoved,0.2)", "Background color for the original text in inline edits.", true),
  InlineEditThemeRegistration("inlineEdit.modifiedBackground", "transparent(diffInserted,0.3)", "Background color for the modified text in inline edits.", true),
  InlineEditThemeRegistration("inlineEdit.originalChangedLineBackground", "transparent(diffRemoved,0.8)", "Background color for the changed lines in the original text of inline edits.", true),
  InlineEditThemeRegistration("inlineEdit.originalChangedTextBackground", "transparent(diffRemoved,0.8)", "Overlay color for the changed text in the original text of inline edits.", true),
  InlineEditThemeRegistration("inlineEdit.modifiedChangedLineBackground", {"light": "transparent(diffInsertedLine,0.7)", "dark": "transparent(diffInsertedLine,0.7)", "hcDark": "diffInsertedLine", "hcLight": "diffInsertedLine"}, "Background color for the changed lines in the modified text of inline edits.", true),
  InlineEditThemeRegistration("inlineEdit.modifiedChangedTextBackground", "transparent(diffInserted,0.7)", "Overlay color for the changed text in the modified text of inline edits.", true),
  InlineEditThemeRegistration("inlineEdit.gutterIndicator.primaryForeground", "buttonForeground", "Foreground color for the primary inline edit gutter indicator.", null),
  InlineEditThemeRegistration("inlineEdit.gutterIndicator.primaryBorder", "buttonBackground", "Border color for the primary inline edit gutter indicator.", null),
  InlineEditThemeRegistration("inlineEdit.gutterIndicator.primaryBackground", {"light": "transparent(inlineEdit.gutterIndicator.primaryBorder,0.5)", "dark": "transparent(inlineEdit.gutterIndicator.primaryBorder,0.4)", "hcDark": "transparent(inlineEdit.gutterIndicator.primaryBorder,0.4)", "hcLight": "transparent(inlineEdit.gutterIndicator.primaryBorder,0.5)"}, "Background color for the primary inline edit gutter indicator.", null),
  InlineEditThemeRegistration("inlineEdit.gutterIndicator.secondaryForeground", "editorHoverForeground", "Foreground color for the secondary inline edit gutter indicator.", null),
  InlineEditThemeRegistration("inlineEdit.gutterIndicator.secondaryBorder", "editorHoverBorder", "Border color for the secondary inline edit gutter indicator.", null),
  InlineEditThemeRegistration("inlineEdit.gutterIndicator.secondaryBackground", "editorHoverBackground", "Background color for the secondary inline edit gutter indicator.", null),
  InlineEditThemeRegistration("inlineEdit.gutterIndicator.successfulForeground", "buttonForeground", "Foreground color for the successful inline edit gutter indicator.", null),
  InlineEditThemeRegistration("inlineEdit.gutterIndicator.successfulBorder", "buttonBackground", "Border color for the successful inline edit gutter indicator.", null),
  InlineEditThemeRegistration("inlineEdit.gutterIndicator.successfulBackground", "inlineEdit.gutterIndicator.successfulBorder", "Background color for the successful inline edit gutter indicator.", null),
  InlineEditThemeRegistration("inlineEdit.gutterIndicator.background", {"hcDark": "transparent(tab.inactiveBackground,0.5)", "hcLight": "transparent(tab.inactiveBackground,0.5)", "dark": "transparent(tab.inactiveBackground,0.5)", "light": "#5f5f5f18"}, "Background color for the inline edit gutter indicator.", null),
  InlineEditThemeRegistration("inlineEdit.originalBorder", {"light": "diffRemoved", "dark": "diffRemoved", "hcDark": "diffRemoved", "hcLight": "diffRemoved"}, "Border color for the original text in inline edits.", null),
  InlineEditThemeRegistration("inlineEdit.modifiedBorder", {"light": "darken(diffInserted,0.6)", "dark": "diffInserted", "hcDark": "diffInserted", "hcLight": "diffInserted"}, "Border color for the modified text in inline edits.", null),
  InlineEditThemeRegistration("inlineEdit.tabWillAcceptModifiedBorder", {"light": "darken(inlineEdit.modifiedBorder,0)", "dark": "darken(inlineEdit.modifiedBorder,0)", "hcDark": "darken(inlineEdit.modifiedBorder,0)", "hcLight": "darken(inlineEdit.modifiedBorder,0)"}, "Modified border color for the inline edits widget when tab will accept it.", null),
  InlineEditThemeRegistration("inlineEdit.tabWillAcceptOriginalBorder", {"light": "darken(inlineEdit.originalBorder,0)", "dark": "darken(inlineEdit.originalBorder,0)", "hcDark": "darken(inlineEdit.originalBorder,0)", "hcLight": "darken(inlineEdit.originalBorder,0)"}, "Original border color for the inline edits widget over the original text when tab will accept it.", null),
];
const int INLINE_EDITS_BORDER_RADIUS = 3; // also used in CSS file
Object? getEditorBackgroundColor(Object? theme, [Object? arg]) => null;
/// 1:1: `getEditorBlendedColor(colorIdentifier, themeService)`.
/// The port carries colors as identifier strings, so the resolved "blended
/// color" is the identifier itself (resolved by the host theme at render time).
IObservable<String> getEditorBlendedColor(String colorIdentifier,
        [Object? themeService]) =>
    constObservable<String>(colorIdentifier);
IObservable<String> getModifiedBorderColor(
        IObservable<Object?> tabAction) =>
    tabAction.map((Object? a, IReader reader) =>
        a == InlineEditTabAction.Accept
            ? 'inlineEdit.tabWillAcceptModifiedBorder'
            : 'inlineEdit.modifiedBorder');
IObservable<String> getOriginalBorderColor(
        IObservable<Object?> tabAction) =>
    tabAction.map((Object? a, IReader reader) =>
        a == InlineEditTabAction.Accept
            ? 'inlineEdit.tabWillAcceptOriginalBorder'
            : 'inlineEdit.originalBorder');
const String inlineEditIndicatorBackground =
    'inlineEdit.gutterIndicator.background';
const String inlineEditIndicatorPrimaryBackground = 'inlineEdit.gutterIndicator.primaryBackground';
const String inlineEditIndicatorPrimaryBorder = 'inlineEdit.gutterIndicator.primaryBorder';
const String inlineEditIndicatorPrimaryForeground = 'inlineEdit.gutterIndicator.primaryForeground';
const String inlineEditIndicatorSecondaryBackground =
    'inlineEdit.gutterIndicator.secondaryBackground';
const String inlineEditIndicatorSecondaryBorder =
    'inlineEdit.gutterIndicator.secondaryBorder';
const String inlineEditIndicatorSecondaryForeground =
    'inlineEdit.gutterIndicator.secondaryForeground';
const String inlineEditIndicatorSuccessfulBackground =
    'inlineEdit.gutterIndicator.successfulBackground';
const String inlineEditIndicatorSuccessfulBorder =
    'inlineEdit.gutterIndicator.successfulBorder';
const String inlineEditIndicatorSuccessfulForeground =
    'inlineEdit.gutterIndicator.successfulForeground';
const String modifiedBackgroundColor = 'inlineEdit.modifiedChangedTextBackground';
const String modifiedChangedLineBackgroundColor = 'inlineEdit.modifiedChangedLineBackground';
const String modifiedChangedTextOverlayColor =
    'inlineEdit.modifiedChangedTextBackground';
Object? observeColor(Object? theme, [Object? arg]) => null;
const String originalBackgroundColor = 'inlineEdit.originalBackground';
Object? originalChangedLineBackgroundColor(Object? theme, [Object? arg]) => null;
const String originalChangedTextOverlayColor =
    'inlineEdit.originalChangedTextBackground';
