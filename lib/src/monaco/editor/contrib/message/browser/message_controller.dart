// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/message/browser/messageController.ts
// (229 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/browser/dom.dart' as dom
    show
        DomElement,
        EventType,
        addDisposableListener,
        document,
        getActiveElement,
        isAncestor;
import '../../../../base/browser/markdown_renderer.dart'
    show MarkdownRenderOptions, renderMarkdown;
import '../../../../base/browser/ui/aria/aria.dart' show alert;
import '../../../../base/common/event.dart' show eventDebounce;
import '../../../../base/common/lifecycle.dart'
    show DisposableStore, IDisposable, MutableDisposable, toDisposable;
import '../../../../platform/instantiation/common/instantiation.dart' show ServicesAccessor;
import '../../../browser/editor_extensions.dart'
    show
        EditorCommand,
        IActionOptions,
        registerEditorCommand;
import '../../../browser/editor_markdown_sanitizer.dart'
    show getEditorMarkdownSanitizerConfig;
import '../../../browser/editor_browser.dart'
    show ContentWidgetPositionPreference;
import '../../../common/core/position.dart' show IPosition;
import '../../../common/editor_common.dart' show ScrollType;
import '../../../common/core/range.dart' show Range;
import '../../../common/model.dart' show PositionAffinity;
import '../../../../platform/contextkey/common/contextkey.dart'
    show IContextKey, RawContextKey;
import '../../../../platform/markdown/browser/markdown_renderer.dart'
    show openLinkFromMarkdown;

/// 1:1: `export class MessageController`.
class MessageController {
  MessageController(Object editor, Object contextKeyService, this._openerService)
      : _editor = editor {
    _visible = MESSAGE_VISIBLE.bindTo(contextKeyService as dynamic);
  }

  static const String ID = 'editor.contrib.messageController';

  static final RawContextKey<bool> MESSAGE_VISIBLE = RawContextKey<bool>(
      'messageVisible', false);

  static dynamic get(Object editor) =>
      (editor as dynamic).getContribution(ID);

  final Object _editor;
  final Object _openerService;
  late final IContextKey<bool> _visible;
  final MutableDisposable<MessageWidget> _messageWidget =
      MutableDisposable<MessageWidget>();
  final DisposableStore _messageListeners = DisposableStore();
  bool _mouseOverMessage = false;

  void dispose() {
    _messageListeners.dispose();
    _messageWidget.dispose();
    _visible.reset();
  }

  bool isVisible() => _visible.get_() ?? false;

  void showMessage(Object message, IPosition position) {
    final bool markdown = _isMarkdownString(message);
    alert(markdown ? (message as dynamic).value as String : message as String);

    _visible.set(true);
    _messageWidget.clear();
    _messageListeners.clear();

    if (markdown) {
      final Object renderedMessage = _messageListeners.add(renderMarkdown(
            message as dynamic,
            MarkdownRenderOptions(
              sanitizerConfig: getEditorMarkdownSanitizerConfig(_editor as dynamic),
              actionHandler: (Object url, Object mdStr) {
                closeMessage();
                openLinkFromMarkdown(_openerService, url as String,
                    (mdStr as dynamic).isTrusted as bool?);
              },
            ),
          ) as dynamic) as Object;
      _messageWidget.value = MessageWidget(
          _editor, position, (renderedMessage as dynamic).element as Object);
    } else {
      _messageWidget.value = MessageWidget(_editor, position, message);
    }

    final Object blurEvent = (_editor as dynamic).onDidBlurEditorText;
    _messageListeners.add(eventDebounce<dynamic, dynamic>(
        blurEvent as dynamic, (dynamic last, dynamic event) => event, delay: 0)(() {
      if (_mouseOverMessage) return;
      final MessageWidget? widget = _messageWidget.value;
      if (widget != null &&
          dom.isAncestor(dom.getActiveElement(), widget.getDomNode() as dynamic)) {
        return;
      }
      closeMessage();
    }) as dynamic);

    _messageListeners.add((_editor as dynamic)
        .onDidChangeCursorPosition((Object e) => closeMessage()));
    _messageListeners.add((_editor as dynamic)
        .onDidDispose((Object e) => closeMessage()));
    _messageListeners.add(
        (_editor as dynamic).onDidChangeModel((Object e) => closeMessage()));

    final dom.DomElement node = _messageWidget.value!.getDomNode();
    _messageListeners.add(dom.addDisposableListener(
        node, dom.EventType.MOUSE_ENTER, (Object e) {
      _mouseOverMessage = true;
    }, true));
    _messageListeners.add(dom.addDisposableListener(
        node, dom.EventType.MOUSE_LEAVE, (Object e) {
      _mouseOverMessage = false;
    }, true));

    Range? bounds;
    _messageListeners.add((_editor as dynamic).onMouseMove((Object e) {
      final Object? targetPosition = (e as dynamic).target.position;
      if (targetPosition == null) return;
      if (bounds == null) {
        bounds = Range(position.lineNumber - 3, 1,
            (targetPosition as dynamic).lineNumber + 3, 1);
      } else if (!bounds!.containsPosition(targetPosition as dynamic)) {
        closeMessage();
      }
    }));
  }

  void closeMessage() {
    _visible.reset();
    _messageListeners.clear();
    final MessageWidget? widget = _messageWidget.clearAndLeak();
    if (widget != null) {
      _messageListeners.add(MessageWidget.fadeOut(widget));
    }
  }

  static bool _isMarkdownString(Object message) =>
      message is Map ? message.containsKey('value') : message is IMarkdownStringLike;
}

/// Minimal carrier for the erased `IMarkdownString`.
abstract class IMarkdownStringLike {
  String get value;
  bool? get isTrusted;
}

/// 1:1: `class MessageWidget`.
class MessageWidget implements IDisposable {
  MessageWidget(this._editor, this._position, Object text) {
    (_editor as dynamic).revealLinesInCenterIfOutsideViewport(
        _position.lineNumber, _position.lineNumber, ScrollType.Smooth);
    _domNode = dom.document.createElement('div');
    _domNode.classList.add('monaco-editor-overlaymessage');
    _domNode.style['marginLeft'] = '-6px';

    final dom.DomElement anchorTop = dom.document.createElement('div');
    anchorTop.classList.add('anchor');
    anchorTop.classList.add('top');
    _domNode.appendChild(anchorTop);

    final dom.DomElement message = dom.document.createElement('div');
    if (text is String) {
      message.classList.add('message');
      message.textContent = text;
    } else {
      final dom.DomElement child = text as dom.DomElement;
      child.classList.add('message');
      message.appendChild(child);
    }
    _domNode.appendChild(message);

    final dom.DomElement anchorBottom = dom.document.createElement('div');
    anchorBottom.classList.add('anchor');
    anchorBottom.classList.add('below');
    _domNode.appendChild(anchorBottom);

    (_editor as dynamic).addContentWidget(this);
    _domNode.classList.add('fadeIn');
  }

  static const String ID = 'editor.contrib.messageOverlay';

  static IDisposable fadeOut(MessageWidget messageWidget) {
    final DisposableStore store = DisposableStore();
    store.add(toDisposable(() => messageWidget.dispose()));
    store.add(dom.addDisposableListener(messageWidget.getDomNode(),
        'animationend', (Object e) => store.dispose(), true));
    return store;
  }

  final Object _editor;
  final IPosition _position;
  late final dom.DomElement _domNode;

  String getId() => ID;

  dom.DomElement getDomNode() => _domNode;

  Object getPosition() => <String, Object?>{
        'position': _position,
        'preference': <int>[
          ContentWidgetPositionPreference.ABOVE,
          ContentWidgetPositionPreference.BELOW,
        ],
        'positionAffinity': PositionAffinity.Right,
      };

  void afterRender(Object? position) {
    _domNode.classList.toggle('below',
        position == ContentWidgetPositionPreference.BELOW);
  }

  @override
  void dispose() {
    (_editor as dynamic).removeContentWidget(this);
  }
}

class _MessageCommand extends EditorCommand {
  _MessageCommand(String id, Object precondition, void Function(MessageController) handler)
      : super(IActionOptions(
          id: id,
          precondition: precondition as dynamic,
          label: '',
          kbOpts: <String, Object?>{},
        )) {
    _handler = handler;
  }

  late final void Function(MessageController) _handler;

  @override
  Object? runEditorCommand(ServicesAccessor accessor, Object editor, Object? args) {
    final MessageController? c = MessageController.get(editor);
    if (c != null) _handler(c);
    return null;
  }
}

/// 1:1: module-level registrations.
void registerMessageController() {
  registerEditorCommand(_MessageCommand(
      'leaveEditorMessage',
      MessageController.MESSAGE_VISIBLE,
      (MessageController c) => c.closeMessage()));
}
