// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/browser/glyphHoverController.ts
// (245 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/async.dart' show RunOnceScheduler;
import '../../../../base/common/key_codes.dart' show isModifierKey;
import '../../../../base/common/lifecycle.dart' show Disposable, DisposableStore;
import '../../../common/config/editor_options.dart' show EditorOption;
import './hover_utils.dart'
    show isMousePositionWithinElement, isTriggerModifierPressed, shouldShowHover;
import './glyph_hover_widget.dart' show GlyphHoverWidget;

/// 1:1: `class GlyphHoverController`.
class GlyphHoverController extends Disposable {
  GlyphHoverController(this._editor, this._instantiationService) : super() {
    _reactToEditorMouseMoveRunner = register(RunOnceScheduler(
        () => _reactToEditorMouseMove(_mouseMoveEvent), 0));
    _hookListeners();
    register((_editor as dynamic).onDidChangeConfiguration((Object e) {
      if ((e as dynamic).hasChanged(EditorOption.hover)) {
        _unhookListeners();
        _hookListeners();
      }
    }));
  }

  static const String ID = 'editor.contrib.marginHover';

  static GlyphHoverController? get(Object editor) =>
      (editor as dynamic).getContribution(ID) as GlyphHoverController?;

  final Object _editor;
  final Object _instantiationService;
  final DisposableStore _listenersStore = DisposableStore();

  dynamic _glyphWidget;
  Object? _mouseMoveEvent;
  late final RunOnceScheduler _reactToEditorMouseMoveRunner;
  late final Map<String, Object?> _hoverSettings;
  final Map<String, Object?> _hoverState = <String, Object?>{'mouseDown': false};
  bool shouldKeepOpenOnEditorMouseMoveOrLeave = false;

  void _hookListeners() {
    final dynamic hoverOpts =
        (_editor as dynamic).getOption(EditorOption.hover);
    _hoverSettings = <String, Object?>{
      'enabled': hoverOpts.enabled,
      'sticky': hoverOpts.sticky,
      'hidingDelay': hoverOpts.hidingDelay,
    };
    if (hoverOpts.enabled != 'off') {
      _listenersStore.add((_editor as dynamic)
          .onMouseDown((Object e) => _onEditorMouseDown(e)));
      _listenersStore
          .add((_editor as dynamic).onMouseUp((Object e) => _onEditorMouseUp()));
    }
    _listenersStore.add((_editor as dynamic)
        .onMouseMove((Object e) => _onEditorMouseMove(e)));
    _listenersStore.add((_editor as dynamic)
        .onKeyDown((Object e) => _onKeyDown(e)));
    _listenersStore.add((_editor as dynamic)
        .onMouseLeave((Object e) => _onEditorMouseLeave(e)));
    _listenersStore.add((_editor as dynamic).onDidChangeModel(() {
      _cancelScheduler();
      hideGlyphHover();
    }));
    _listenersStore.add((_editor as dynamic)
        .onDidChangeModelContent(() => _cancelScheduler()));
    _listenersStore.add((_editor as dynamic)
        .onDidScrollChange((Object e) => _onEditorScrollChanged(e)));
  }

  void _unhookListeners() => _listenersStore.clear();

  void _cancelScheduler() {
    _mouseMoveEvent = null;
    _reactToEditorMouseMoveRunner.cancel();
  }

  void _onEditorScrollChanged(Object event) {
    final dynamic e = event;
    if (e.scrollTopChanged == true || e.scrollLeftChanged == true) {
      hideGlyphHover();
    }
  }

  void _onEditorMouseDown(Object mouseEvent) {
    _hoverState['mouseDown'] = true;
    if (_isMouseOnGlyphHoverWidget(mouseEvent)) return;
    hideGlyphHover();
  }

  bool _isMouseOnGlyphHoverWidget(Object mouseEvent) {
    final Object? node = _glyphWidget?.getDomNode();
    if (node != null) {
      final dynamic e = mouseEvent;
      return isMousePositionWithinElement(
          node, e.event.posx as num, e.event.posy as num);
    }
    return false;
  }

  void _onEditorMouseUp() => _hoverState['mouseDown'] = false;

  void _onEditorMouseLeave(Object mouseEvent) {
    if (shouldKeepOpenOnEditorMouseMoveOrLeave) return;
    _cancelScheduler();
    if (_isMouseOnGlyphHoverWidget(mouseEvent)) return;
    hideGlyphHover();
  }

  bool _shouldNotRecomputeCurrentHoverWidget(Object mouseEvent) =>
      _hoverSettings['sticky'] == true &&
      _isMouseOnGlyphHoverWidget(mouseEvent);

  void _onEditorMouseMove(Object mouseEvent) {
    if (shouldKeepOpenOnEditorMouseMoveOrLeave) return;
    _mouseMoveEvent = mouseEvent;
    if (_shouldNotRecomputeCurrentHoverWidget(mouseEvent)) {
      _reactToEditorMouseMoveRunner.cancel();
      return;
    }
    _reactToEditorMouseMove(mouseEvent);
  }

  void _reactToEditorMouseMove(Object? mouseEvent) {
    if (mouseEvent == null) return;
    final dynamic multiCursorModifier =
        (_editor as dynamic).getOption(EditorOption.multiCursorModifier);
    if (!shouldShowHover(
        _hoverSettings['enabled'] as String,
        multiCursorModifier as String,
        mouseEvent as dynamic)) {
      hideGlyphHover();
      return;
    }
    if (_tryShowHoverWidget(mouseEvent)) return;
    hideGlyphHover();
  }

  bool _tryShowHoverWidget(Object mouseEvent) =>
      (_getOrCreateGlyphWidget() as dynamic).showsOrWillShow(mouseEvent) as bool;

  void _onKeyDown(Object event) {
    if (!(_editor as dynamic).hasModel()) return;
    final dynamic e = event;
    if (_hoverSettings['enabled'] == 'onKeyboardModifier' &&
        isTriggerModifierPressed(
            ((_editor as dynamic).getOption(EditorOption.multiCursorModifier) as String),
            e as dynamic) &&
        _mouseMoveEvent != null) {
      _tryShowHoverWidget(_mouseMoveEvent!);
      return;
    }
    if (isModifierKey(e.keyCode as int)) return;
    hideGlyphHover();
  }

  void hideGlyphHover() {
    (_glyphWidget as dynamic)?.hide();
  }

  dynamic _getOrCreateGlyphWidget() {
    if (_glyphWidget == null) {
      _glyphWidget = (_instantiationService as dynamic)
          .createInstance(GlyphHoverWidget, _editor);
    }
    return _glyphWidget;
  }

  @override
  void dispose() {
    super.dispose();
    _unhookListeners();
    _listenersStore.dispose();
    (_glyphWidget as dynamic)?.dispose();
  }
}
