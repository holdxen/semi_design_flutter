// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/standalone/browser/i_pad_show_keyboard/iPadShowKeyboard.ts
// (103 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/browser/dom.dart' as dom
    show DomElement, EventType, addDisposableListener, document;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../base/common/platform.dart' show isIOS;
import '../../../browser/editor_browser.dart'
    show OverlayWidgetPositionPreference;
import '../../../browser/editor_extensions.dart'
    show EditorContributionInstantiation, registerEditorContribution;
import '../../../common/config/editor_options.dart' show EditorOption;

/// 1:1: `export class IPadShowKeyboard`.
class IPadShowKeyboard extends Disposable {
  IPadShowKeyboard(this.editor) : super() {
    widget = null;
    if (isIOS) {
      register((editor as dynamic).onDidChangeConfiguration(() => update()));
      update();
    }
  }

  static const String ID = 'editor.contrib.iPadShowKeyboard';

  final Object editor;
  ShowKeyboardWidget? widget;

  void update() {
    final bool shouldHaveWidget = !(editor as dynamic)
        .getOption(EditorOption.readOnly);

    if (widget == null && shouldHaveWidget) {
      widget = register(ShowKeyboardWidget(editor));
    } else if (widget != null && !shouldHaveWidget) {
      widget!.dispose();
      widget = null;
    }
  }

  @override
  void dispose() {
    // The widget is owned by the DisposableStore, so disposing the store
    // already disposes it; an explicit second dispose would remove the
    // overlay widget twice.
    super.dispose();
    widget = null;
  }
}

/// 1:1: `class ShowKeyboardWidget extends Disposable implements IOverlayWidget`.
class ShowKeyboardWidget extends Disposable {
  ShowKeyboardWidget(this.editor) : super() {
    _domNode = dom.document.createElement('textarea');
    _domNode.className = 'iPadShowKeyboard';

    register(dom.addDisposableListener(
        _domNode, 'touchstart', (Object e) {
      (editor as dynamic).focus();
    }));
    register(dom.addDisposableListener(_domNode, dom.EventType.FOCUS, (Object e) {
      (editor as dynamic).focus();
    }));

    (editor as dynamic).addOverlayWidget(this);
  }

  static const String ID = 'editor.contrib.ShowKeyboardWidget';

  final Object editor;
  late final dom.DomElement _domNode;

  @override
  void dispose() {
    (editor as dynamic).removeOverlayWidget(this);
    super.dispose();
  }

  String getId() => ID;

  dom.DomElement getDomNode() => _domNode;

  Object getPosition() => <String, Object?>{
        'preference': OverlayWidgetPositionPreference.BOTTOM_RIGHT_CORNER,
      };
}

/// 1:1: module-level registration.
void registerIPadShowKeyboard() {
  registerEditorContribution(IPadShowKeyboard.ID, IPadShowKeyboard,
      EditorContributionInstantiation.Eventually);
}
