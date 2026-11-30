// ---------------------------------------------------------------------------
// Port of
// vscode/src/vs/editor/browser/controller/edit_context/native/screenReaderSupport.ts
// @bfbf12b (194 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - DOM / view context / services / screen-reader content implementations
//     are `dynamic` carriers reached through injectable hooks.
// ---------------------------------------------------------------------------

import '../../../../common/core/selection.dart' show Selection;

/// 1:1: `FastDomNode<HTMLElement>` carrier.
class ScreenReaderSupportFastDomNode {
  ScreenReaderSupportFastDomNode(this.domNode);

  final Object domNode;

  void setTop(Object value) => (domNode as dynamic).style['top'] = value;
  void setLeft(Object value) => (domNode as dynamic).style['left'] = value;
  void setWidth(Object value) => (domNode as dynamic).style['width'] = value;
  void setHeight(Object value) => (domNode as dynamic).style['height'] = value;
  void setLineHeight(Object value) =>
      (domNode as dynamic).style['lineHeight'] = value;

  void setAttribute(String key, Object value) =>
      (domNode as dynamic).setAttribute(key, '$value');
  void removeAttribute(String key) => (domNode as dynamic).removeAttribute(key);
}

/// 1:1: `MutableDisposable<IScreenReaderContent>` carrier.
class ScreenReaderSupportMutableDisposable {
  Object? value;
}

/// 1:1: `ariaLabelForScreenReaderContent(options, keybindingService)`.
String Function(Object options, Object keybindingService)
    screenReaderSupportAriaLabel = (Object options, Object keybindingService) => '';

/// 1:1: `applyFontInfo(domNode, fontInfo)`.
void Function(Object domNode, Object fontInfo) screenReaderSupportApplyFontInfo =
    (Object domNode, Object fontInfo) {};

/// 1:1: `RichScreenReaderContent` / `SimpleScreenReaderContent` factory.
Object Function(
  bool renderRichContent,
  Object domNode,
  Object context,
  Object viewController,
  Object accessibilityService,
) screenReaderSupportCreateContent = (
  bool renderRichContent,
  Object domNode,
  Object context,
  Object viewController,
  Object accessibilityService,
) =>
    Object();

Object? _option(Object options, String key) {
  if (options is Map) {
    final Object? getter = options['get'];
    if (getter is Function) return getter(key);
    return options[key];
  }
  return (options as dynamic).get(key);
}

void _contentCall(Object? content, String method, [List<Object?> args = const <Object?>[]]) {
  if (content == null) return;
  if (content is Map) {
    final Object? fn = content[method];
    if (fn is Function) Function.apply(fn, args);
    return;
  }
  Function.apply((content as dynamic).noSuchMethod, <Object?>[
    Invocation.method(Symbol(method), args),
  ]);
}

/// 1:1: `export class ScreenReaderSupport extends Disposable`.
class ScreenReaderSupport {
  ScreenReaderSupport(
    this._domNode,
    this._context,
    this._viewController,
    this._keybindingService,
    this._accessibilityService,
  ) {
    _state = ScreenReaderSupportMutableDisposable();
    _instantiateScreenReaderContent();
    _updateConfigurationSettings();
    _updateDomAttributes();
  }

  final ScreenReaderSupportFastDomNode _domNode;
  final Object _context;
  final Object _viewController;
  final Object _keybindingService;
  final Object _accessibilityService;

  int _contentLeft = 1;
  int _contentWidth = 1;
  int _contentHeight = 1;
  int _divWidth = 1;
  Object? _fontInfo;
  bool? _renderRichContent;
  Selection _primarySelection = Selection(1, 1, 1, 1);
  Object? _primaryCursorVisibleRange;
  late final ScreenReaderSupportMutableDisposable _state;

  Object? get state => _state.value;
  Selection get primarySelection => _primarySelection;

  Object get _options {
    final Object configuration = (_context as dynamic).configuration;
    if (configuration is Map) return configuration['options'] as Object;
    return (configuration as dynamic).options as Object;
  }

  void onWillPaste() => _contentCall(_state.value, 'onWillPaste');
  void onWillCut() => _contentCall(_state.value, 'onWillCut');

  /// 1:1: `handleFocusChange(newFocusValue)`.
  void handleFocusChange(bool newFocusValue) {
    _contentCall(_state.value, 'onFocusChange', <Object?>[newFocusValue]);
    writeScreenReaderContent();
  }

  /// 1:1: `onConfigurationChanged(e)`.
  void onConfigurationChanged(Object e) {
    _instantiateScreenReaderContent();
    _updateConfigurationSettings();
    _updateDomAttributes();
    bool hasChanged = false;
    if (e is Map) {
      final Object? fn = e['hasChanged'];
      if (fn is Function) hasChanged = fn('accessibilitySupport') as bool;
    } else {
      hasChanged = (e as dynamic).hasChanged('accessibilitySupport') as bool;
    }
    if (hasChanged) writeScreenReaderContent();
  }

  void _instantiateScreenReaderContent() {
    final bool renderRichContent =
        _option(_options, 'renderRichScreenReaderContent') as bool;
    if (_renderRichContent != renderRichContent) {
      _renderRichContent = renderRichContent;
      _state.value = screenReaderSupportCreateContent(
        renderRichContent,
        _domNode,
        _context,
        _viewController,
        _accessibilityService,
      );
    }
  }

  void _updateConfigurationSettings() {
    final Object options = _options;
    final Object layoutInfo = _option(options, 'layoutInfo') as Object;
    final int wrappingColumn = _read(layoutInfo, 'wrappingColumn') as int;
    _contentLeft = _read(layoutInfo, 'contentLeft') as int;
    _contentWidth = _read(layoutInfo, 'contentWidth') as int;
    _contentHeight = _read(layoutInfo, 'height') as int;
    _fontInfo = _option(options, 'fontInfo');
    final int charWidth =
        _read(_fontInfo!, 'typicalHalfwidthCharacterWidth') as int;
    _divWidth = (wrappingColumn * charWidth).round();
    _contentCall(_state.value, 'onConfigurationChanged', <Object?>[options]);
  }

  Object? _read(Object value, String key) => value is Map ? value[key] : (value as dynamic).noSuchMethod(Invocation.getter(Symbol(key)));

  void _updateDomAttributes() {
    final Object options = _options;
    _domNode.setAttribute('role', 'textbox');
    _domNode.setAttribute(
        'aria-required', _option(options, 'ariaRequired') == true ? 'true' : 'false');
    _domNode.setAttribute('aria-multiline', 'true');
    _domNode.setAttribute(
        'aria-autocomplete', _option(options, 'readOnly') == true ? 'none' : 'both');
    _domNode.setAttribute('aria-roledescription', 'editor');
    _domNode.setAttribute(
        'aria-label', screenReaderSupportAriaLabel(options, _keybindingService));

    final int tabSize = ((_context as dynamic).viewModel.model.getOptions() as Map)['tabSize'] as int;
    final int spaceWidth = _read(_fontInfo!, 'spaceWidth') as int;
    (_domNode.domNode as dynamic).style['tabSize'] = '${tabSize * spaceWidth}px';

    final Object? wordWrapOverride2 = _option(options, 'wordWrapOverride2');
    final Object? wordWrapOverride1 = wordWrapOverride2 == 'inherit'
        ? _option(options, 'wordWrapOverride1')
        : wordWrapOverride2;
    final Object? wordWrap = wordWrapOverride1 == 'inherit'
        ? _option(options, 'wordWrap')
        : wordWrapOverride1;
    (_domNode.domNode as dynamic).style['textWrap'] =
        wordWrap == 'off' ? 'nowrap' : 'wrap';
  }

  /// 1:1: `onCursorStateChanged(e)`.
  void onCursorStateChanged(Object e) {
    final List<Object?> selections = e is Map
        ? e['selections'] as List<Object?>
        : (e as dynamic).selections as List<Object?>;
    _primarySelection = selections.isNotEmpty
        ? selections[0] as Selection
        : Selection(1, 1, 1, 1);
  }

  /// 1:1: `prepareRender(ctx)`.
  void prepareRender(Object ctx) {
    writeScreenReaderContent();
    _primaryCursorVisibleRange = ctx is Map
        ? (ctx['visibleRangeForPosition'] as Function)(_primarySelection.getPosition())
        : (ctx as dynamic).visibleRangeForPosition(_primarySelection.getPosition());
  }

  /// 1:1: `render(ctx)`.
  void render(Object ctx) {
    if (_primaryCursorVisibleRange == null) {
      _renderAtTopLeft();
      return;
    }
    final Object viewLayout = (_context as dynamic).viewLayout;
    final int editorScrollLeft = (viewLayout as dynamic).getCurrentScrollLeft() as int;
    final int left = _contentLeft +
        (_read(_primaryCursorVisibleRange!, 'left') as int) -
        editorScrollLeft;
    if (left < _contentLeft || left > _contentLeft + _contentWidth) {
      _renderAtTopLeft();
      return;
    }
    final int editorScrollTop = (viewLayout as dynamic).getCurrentScrollTop() as int;
    final int positionLineNumber = _primarySelection.positionLineNumber;
    final int stateOffset = (viewLayout as dynamic)
        .getVerticalOffsetForLineNumber(positionLineNumber) as int;
    final int top = stateOffset - editorScrollTop;
    if (top < 0 || top > _contentHeight) {
      _renderAtTopLeft();
      return;
    }
    final int lineHeight = (viewLayout as dynamic)
        .getLineHeightForLineNumber(positionLineNumber) as int;
    _doRender(top, _contentLeft, _divWidth, lineHeight);
    _contentCall(_state.value, 'updateScrollTop', <Object?>[_primarySelection]);
  }

  void _renderAtTopLeft() => _doRender(0, 0, _contentWidth, 1);

  void _doRender(int top, int left, int width, int height) {
    screenReaderSupportApplyFontInfo(_domNode, _fontInfo!);
    _domNode
      ..setTop(top)
      ..setLeft(left)
      ..setWidth(width)
      ..setHeight(height)
      ..setLineHeight(height);
  }

  /// 1:1: `setAriaOptions(options)`.
  void setAriaOptions(Object options) {
    final Object? activeDescendant = _read(options, 'activeDescendant');
    if (activeDescendant != null) {
      _domNode.setAttribute('aria-haspopup', 'true');
      _domNode.setAttribute('aria-autocomplete', 'list');
      _domNode.setAttribute('aria-activedescendant', activeDescendant);
    } else {
      _domNode.setAttribute('aria-haspopup', 'false');
      _domNode.setAttribute('aria-autocomplete', 'both');
      _domNode.removeAttribute('aria-activedescendant');
    }
    final Object? role = _read(options, 'role');
    if (role != null) _domNode.setAttribute('role', role);
  }

  void writeScreenReaderContent() =>
      _contentCall(_state.value, 'updateScreenReaderContent', <Object?>[_primarySelection]);
}
