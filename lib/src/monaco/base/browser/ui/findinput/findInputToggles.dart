// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/findinput/findInputToggles.ts
// (102 lines). Translated 1:1. Do not refactor.
//
// Adaptations: DOM/keyboard/toggle layers are injectable narrow carriers.
// ---------------------------------------------------------------------------

import '../../../../base/common/codicons.dart' show Codicon;
import '../../../../base/common/keyCodes.dart' show KeyCode;
import '../../../../nls.dart' show localize;

/// 1:1: `IKeyboardEvent` subset used here.
abstract class IKeyboardEventForToggles {
  bool equals(int keyCode);
}

/// 1:1: DOM node subset used here.
abstract class IToggleDomNode {
  void focus();
  void blur();
}

/// 1:1: environment for DOM helpers.
class FindInputTogglesEnvironment {
  FindInputTogglesEnvironment({required this.stopPropagation});
  final void Function(IKeyboardEventForToggles event, bool stopImmediate)
      stopPropagation;
}

/// Arrow-Key support to navigate between the toggles of a find input.
void navigateToggles(
  IKeyboardEventForToggles event,
  Object domNode,
  List<IToggleDomNode> Function() getToggleDomNodes,
  void Function() focusInput,
  FindInputTogglesEnvironment env,
) {
  if (event.equals(KeyCode.LeftArrow) ||
      event.equals(KeyCode.RightArrow) ||
      event.equals(KeyCode.Escape)) {
    final List<IToggleDomNode> nodes = getToggleDomNodes();
    final Object? active = (domNode as dynamic).ownerDocument.activeElement;
    final int index = active is IToggleDomNode ? nodes.indexOf(active) : -1;
    if (index >= 0) {
      int newIndex = -1;
      if (event.equals(KeyCode.RightArrow)) {
        newIndex = (index + 1) % nodes.length;
      } else if (event.equals(KeyCode.LeftArrow)) {
        newIndex = index == 0 ? nodes.length - 1 : index - 1;
      }

      if (event.equals(KeyCode.Escape)) {
        nodes[index].blur();
        focusInput();
      } else if (newIndex >= 0) {
        nodes[newIndex].focus();
      }
      env.stopPropagation(event, true);
    }
  }
}

/// 1:1: `IFindInputToggleOpts`.
class IFindInputToggleOpts {
  IFindInputToggleOpts({
    required this.appendTitle,
    required this.isChecked,
    this.inputActiveOptionBorder,
    this.inputActiveOptionForeground,
    this.inputActiveOptionBackground,
    this.hoverLifecycleOptions,
  });
  final String appendTitle;
  final bool isChecked;
  final String? inputActiveOptionBorder;
  final String? inputActiveOptionForeground;
  final String? inputActiveOptionBackground;
  final Object? hoverLifecycleOptions;
}

/// 1:1: `Toggle` subset used here.
class FindInputToggle {
  FindInputToggle(Object icon, String title, IFindInputToggleOpts opts) {
    this.icon = icon;
    this.title = title;
    this.isChecked = opts.isChecked;
    this.inputActiveOptionBorder = opts.inputActiveOptionBorder;
    this.inputActiveOptionForeground = opts.inputActiveOptionForeground;
    this.inputActiveOptionBackground = opts.inputActiveOptionBackground;
    this.hoverLifecycleOptions = opts.hoverLifecycleOptions;
  }
  late final Object icon;
  late final String title;
  late final bool isChecked;
  late final String? inputActiveOptionBorder;
  late final String? inputActiveOptionForeground;
  late final String? inputActiveOptionBackground;
  late final Object? hoverLifecycleOptions;
}

final String _caseSensitiveLabel =
    localize('caseDescription', 'Match Case');
final String _wholeWordsLabel =
    localize('wordsDescription', 'Match Whole Word');
final String _regexLabel =
    localize('regexDescription', 'Use Regular Expression');

class CaseSensitiveToggle extends FindInputToggle {
  CaseSensitiveToggle(IFindInputToggleOpts opts)
      : super(Codicon['caseSensitive']!, _caseSensitiveLabel + opts.appendTitle, opts);
}

class WholeWordsToggle extends FindInputToggle {
  WholeWordsToggle(IFindInputToggleOpts opts)
      : super(Codicon['wholeWord']!, _wholeWordsLabel + opts.appendTitle, opts);
}

class RegexToggle extends FindInputToggle {
  RegexToggle(IFindInputToggleOpts opts)
      : super(Codicon['regex']!, _regexLabel + opts.appendTitle, opts);
}
