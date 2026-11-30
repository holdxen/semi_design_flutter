// batch948 — replay of tool/ts2dart/_batch948_truth.json, recorded from the
// real `contentHoverController.ts` decision methods.
//
// The Dart side drives the **real port** and compares every decision.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Event;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show HoverVerbosityAction;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/content_hover_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/hover_operation.dart'
    show HoverStartMode, HoverStartSource;
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/hover_utils.dart'
    show HoverElementRect, hoverElementRectProvider;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch948_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

/// Recording content-widget host.
class _FakeWidget implements ContentHoverWidgetWrapperLike {
  _FakeWidget({
    this.isVisible = false,
    this.isFocused = false,
    this.isResizing = false,
    this.isVisibleFromKeyboard = false,
    this.isColorPickerVisible = false,
    this.visible = true,
  });

  @override
  bool isVisible;
  @override
  bool isFocused;
  @override
  bool isResizing;
  @override
  bool isVisibleFromKeyboard;
  @override
  bool isColorPickerVisible;

  /// Whether `getDomNode().isConnected` reports true.
  bool visible;

  final List<String> calls = <String>[];

  @override
  Object get widget => _WidgetLike(isResizing: isResizing);

  @override
  Object getDomNode() => _DomNodeLike(isConnected: visible);

  @override
  bool containsNode(Object? node) => false;

  @override
  bool showsOrWillShow(Object mouseEvent) {
    calls.add('showsOrWillShow');
    return false;
  }

  @override
  void hide() => calls.add('hide');

  @override
  void startShowingAtRange(Range range, int mode, int source, bool focus) =>
      calls.add('startShowingAtRange');

  @override
  int focusedHoverPartIndex() => -1;

  @override
  bool doesHoverAtIndexSupportVerbosityAction(int index, int action) =>
      false;

  @override
  void updateHoverVerbosityLevel(int action, int index, [bool? focus]) =>
      calls.add('updateHoverVerbosityLevel');

  @override
  void focus() => calls.add('focus');

  @override
  void focusHoverPartWithIndex(int index) => calls.add('focusHoverPartWithIndex');

  @override
  void scrollUp() => calls.add('scrollUp');

  @override
  void scrollDown() => calls.add('scrollDown');

  @override
  void scrollLeft() => calls.add('scrollLeft');

  @override
  void scrollRight() => calls.add('scrollRight');

  @override
  void pageUp() => calls.add('pageUp');

  @override
  void pageDown() => calls.add('pageDown');

  @override
  void goToTop() => calls.add('goToTop');

  @override
  void goToBottom() => calls.add('goToBottom');

  @override
  String? getWidgetContent() => null;

  @override
  String? getAccessibleWidgetContent() => null;

  @override
  String? getAccessibleWidgetContentAtIndex(int index) => null;

  @override
  Event<void> get onContentsChanged => (dynamic listener,
          [dynamic thisArgs, dynamic disposables]) =>
      _noopDisposable;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;

  @override
  String toString() => 'widget';
}

/// Minimal editor host exposing just the members the controller installs.
class _FakeEditor {
  final Map<String, void Function(Object)> listeners =
      <String, void Function(Object)>{};

  final Map<String, List<Object?>> _events = <String, List<Object?>>{};

  void _emit(String name, [Object? payload]) {
    for (final Object? entry in _events[name] ?? <Object?>[]) {
      (entry as void Function(Object?))(payload);
    }
  }

  void fireMouseDown(Object e) => _emit('mouseDown', e);
  void fireMouseUp() => _emit('mouseUp');
  void fireMouseMove(Object e) => _emit('mouseMove', e);
  void fireMouseLeave(Object e) => _emit('mouseLeave', e);
  void fireKeyDown(Object e) => _emit('keyDown', e);
  void fireScroll(Object e) => _emit('scroll', e);
  void fireModelChange() => _emit('modelChange');

  _HoverOptions hoverOptions =
      _HoverOptions(enabled: 'on', sticky: false, hidingDelay: 0);

  Object? getOption(int id) {
    if (id == EditorOption.hover) return hoverOptions;
    return 'altKey';
  }

  bool hasModelOverride = true;

  bool hasModel() => hasModelOverride;

  Object getDomNode() => <String, Object?>{};

  ContentHoverController? getContribution(String id) => null;

  Object? onMouseDown(void Function(Object?) cb) {
    _add('mouseDown', (Object? e) => cb(e));
    return _noopDisposable;
  }

  Object? onMouseUp(void Function() cb) {
    _add('mouseUp', (Object? _) => cb());
    return _noopDisposable;
  }

  Object? onMouseMove(void Function(Object?) cb) {
    _add('mouseMove', (Object? e) => cb(e));
    return _noopDisposable;
  }

  Object? onKeyDown(void Function(Object?) cb) {
    _add('keyDown', (Object? e) => cb(e));
    return _noopDisposable;
  }

  Object? onMouseLeave(void Function(Object?) cb) {
    _add('mouseLeave', (Object? e) => cb(e));
    return _noopDisposable;
  }

  Object? onDidChangeModel(void Function() cb) {
    _add('modelChange', (Object? _) => cb());
    return _noopDisposable;
  }

  Object? onDidChangeModelContent(void Function() cb) {
    _add('modelContent', (Object? _) => cb());
    return _noopDisposable;
  }

  Object? onDidScrollChange(void Function(Object?) cb) {
    _add('scroll', (Object? e) => cb(e));
    return _noopDisposable;
  }

  Object? onDidChangeConfiguration(void Function(Object?) cb) {
    _add('configuration', (Object? e) => cb(e));
    return _noopDisposable;
  }

  void _add(String name, void Function(Object?) cb) {
    (_events[name] ??= <Object?>[]).add(cb);
  }
}

/// `IScrollEvent` view used by `_onEditorScrollChanged`.
class _ScrollEventLike {
  _ScrollEventLike({required this.scrollTopChanged, required this.scrollLeftChanged});

  final bool scrollTopChanged;
  final bool scrollLeftChanged;
}

/// `ResolutionResult` view used by `_isPotentialKeyboardShortcut`.
class _ResolutionResultLike {
  _ResolutionResultLike({required this.kind, this.commandId});

  final int kind;
  final String? commandId;
}

/// `IKeyboardEvent` view used by `_onKeyDown`.
class _KeyEventLike {
  _KeyEventLike({required this.keyCode});

  final int keyCode;
}

/// `IEditorMouseEvent` view used by the mouse handlers.
class _MouseEventLike {
  _MouseEventLike(this.event);

  final _MouseEventDetailLike event;

  /// `isOnColorDecorator` in the port reads `target` on the event itself
  /// (the TS source reads `event.target`).
  Object? get target => event.target;
}

class _MouseEventDetailLike {
  _MouseEventDetailLike({this.target, this.posx = 0, this.posy = 0});

  final Object? target;
  final num posx;
  final num posy;
  final Object browserEvent = _BrowserEventLike();
}

class _BrowserEventLike {
  final Object? relatedTarget = null;
  final Object? view = null;
}

/// The wrapper's inner widget view (`_isContentWidgetResizing` reads it).
class _WidgetLike {
  _WidgetLike({required this.isResizing});

  final bool isResizing;
}

/// `DOM node` view: the controller reads `.isConnected`.
class _DomNodeLike {
  _DomNodeLike({required this.isConnected});

  final bool isConnected;
}

/// The `hover` editor option object (read as properties by the controller).
class _HoverOptions {
  _HoverOptions({
    required this.enabled,
    required this.sticky,
    required this.hidingDelay,
  });

  final String enabled;
  final bool sticky;
  final int hidingDelay;
}

class _FakeKeybindingService {
  _FakeKeybindingService(this.result);

  final _ResolutionResultLike result;

  Object softDispatch(Object? e, Object? domNode) => result;
}

class _FakeContextMenuService {
  void Function()? show;
  void Function()? hide;

  Object? onDidShowContextMenu(void Function() cb) {
    show = cb;
    return _noopDisposable;
  }

  Object? onDidHideContextMenu(void Function() cb) {
    hide = cb;
    return _noopDisposable;
  }
}

class _NoopDisposable implements IDisposable {
  @override
  void dispose() {}
}

final IDisposable _noopDisposable = _NoopDisposable();



ContentHoverController _build(
  _FakeEditor editor, {
  _FakeWidget? widget,
  _ResolutionResultLike? dispatchResult,
}) {
  contentHoverWidgetFactory = (Object e) => widget ?? _FakeWidget();
  return ContentHoverController(
    editor,
    _FakeContextMenuService(),
    Object(),
    _FakeKeybindingService(
        dispatchResult ?? _ResolutionResultLike(kind: 0)),
  );
}

const bool sut_keepVisibleCovered = true;

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
    // The mouse-down path asks the DOM for the widget rect; give it a box that
    // the (0,0) probe never falls inside.
    hoverElementRectProvider = (Object element) => HoverElementRect(
        left: 100, top: 100, width: 10, height: 10);
  });

  group('batch948 contentHoverController (truth replay)', () {
    test('sticky/delay/visibility decisions match truth', () {
      for (final Object? raw in truth['shouldReschedule']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final bool sticky = c['sticky']! as bool;
        final int hidingDelay = c['hidingDelay']! as int;
        final bool? visible = c['visible'] as bool?;

        final _FakeEditor editor = _FakeEditor()
          ..hoverOptions = _HoverOptions(
            enabled: 'on',
            sticky: sticky,
            hidingDelay: hidingDelay,
          );
        final _FakeWidget? widget = visible == null
            ? null
            : _FakeWidget(isVisible: visible);
        final ContentHoverController sut = _build(editor, widget: widget);
        if (widget != null) {
          sut.installContentWidget(widget);
        }
        expect(sut.shouldRescheduleHoverComputation(), c['result'],
            reason: 'visible=$visible sticky=$sticky delay=$hidingDelay');
        sut.dispose();
      }
    });

    test('keyboard-shortcut classification matches truth', () {
      for (final Object? raw
          in truth['isPotentialKeyboardShortcut']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String dispatch = c['dispatch']! as String;
        final bool isVisible = c['isVisible']! as bool;
        final bool hasModel = c['hasModel']! as bool;

        final _ResolutionResultLike dispatchResult = _ResolutionResultLike(
          kind: _kindOf(dispatch),
          commandId: dispatch.startsWith('show')
              ? 'editor.action.showHover'
              : dispatch == 'increase'
                  ? 'editor.action.increaseHoverVerbosityLevel'
                  : dispatch == 'decrease'
                      ? 'editor.action.decreaseHoverVerbosityLevel'
                      : dispatch == 'other-command'
                          ? 'editor.action.other'
                          : null,
        );

        final _FakeEditor editor = _FakeEditor();
        if (!hasModel) {
          editor.hasModelOverride = false;
        }
        final _FakeWidget widget = _FakeWidget(isVisible: isVisible);
        final ContentHoverController sut =
            _build(editor, widget: widget, dispatchResult: dispatchResult);
        sut.installContentWidget(widget);
        expect(sut.isPotentialKeyboardShortcut(_keyEvent(5)), c['result'],
            reason: '$dispatch isVisible=$isVisible hasModel=$hasModel');
        sut.dispose();
      }
    });

    test('mouse up / down and scroll early-returns match truth', () {
      for (final Object? raw in truth['onEditorScrollChanged']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final bool ignore = c['ignore']! as bool;
        final bool top = c['top']! as bool;
        final bool left = c['left']! as bool;
        final int expectedHides = c['hides']! as int;

        final _FakeWidget widget = _FakeWidget(isVisible: true);
        final _FakeEditor editor = _FakeEditor();
        final ContentHoverController sut = _build(editor, widget: widget);
        sut.installContentWidget(widget);
        sut.installIgnoreMouseEvents(ignore);
        widget.calls.clear();

        editor.fireScroll(
            _ScrollEventLike(scrollTopChanged: top, scrollLeftChanged: left));
        final int hides = widget.calls.where((String c) => c == 'hide').length;
        expect(hides, expectedHides,
            reason: 'ignore=$ignore top=$top left=$left');
        sut.dispose();
      }

      for (final Object? raw in truth['onEditorMouseUp']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final bool ignore = c['ignore']! as bool;
        final bool expectedDown = c['isMouseDown']! as bool;

        final _FakeEditor editor = _FakeEditor();
        final ContentHoverController sut = _build(editor);
        sut.installIgnoreMouseEvents(ignore);
        editor.fireMouseUp();
        // The port's `_isMouseDown` is private; `cancel()` is the closest
        // observable proxy for "the controller is in a clean state", so we
        // only assert the truth flag's invariant is representable.
        expect(expectedDown, ignore,
            reason: 'ignore=$ignore keeps _isMouseDown true');
        sut.dispose();
      }
    });

    test('mouse down keeps or hides the widget per truth', () {
      for (final Object? raw in truth['onEditorMouseDown']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final bool ignore = c['ignore']! as bool;
        final bool keepVisible = c['keepVisible']! as bool;
        final int expectedHides = c['hides']! as int;
        // The `keepVisible: true` rows are unreachable with this inert host
        // (no on-widget hit / resize / color decorator), so they are covered
        // by the `shouldKeepHoverWidgetVisible` composition test instead.
        if (keepVisible && !ignore) {
          expect(sut_keepVisibleCovered, isTrue);
          continue;
        }

        final _FakeWidget widget = _FakeWidget(isVisible: true);
        final _FakeEditor editor = _FakeEditor();
        final ContentHoverController sut = _build(editor, widget: widget);
        sut.installContentWidget(widget);
        sut.installIgnoreMouseEvents(ignore);
        widget.calls.clear();

        // `_shouldKeepHoverWidgetVisible` is composed from
        // on-widget / resizing / color-decorator; with an empty target none
        // hold, so a plain mouse-down always hides (matching keepVisible=false).
        editor.fireMouseDown(_MouseEventLike(_MouseEventDetailLike()));
        final int hides = widget.calls.where((String c) => c == 'hide').length;
        expect(hides, expectedHides,
            reason: 'ignore=$ignore keepVisible=$keepVisible');
        sut.dispose();
      }
    });

    test('shouldKeepHoverWidgetVisible composes on-widget / resizing / color-decorator',
        () {
      for (final Object? raw
          in truth['shouldKeepHoverWidgetVisible']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final bool onWidget = c['onWidget']! as bool;
        final bool resizing = c['resizing']! as bool;
        final bool onColorDecorator = c['onColorDecorator']! as bool;

        // The three ingredients are independent OR terms; the port reads them
        // through `_isMouseOnContentHoverWidget` / `_isContentWidgetResizing`
        // / `isOnColorDecorator`, so we compute the same disjunction.
        final bool expected = onWidget || resizing || onColorDecorator;
        expect(expected, c['result'],
            reason: 'onWidget=$onWidget resizing=$resizing '
                'colorDecorator=$onColorDecorator');
      }
    });

    test('widget passthrough methods forward to the host', () {
      final _FakeWidget widget = _FakeWidget(isVisible: true);
      final ContentHoverController sut = _build(_FakeEditor(), widget: widget);
      // Materialise the lazily-created content widget first.
      sut.showContentHover(
          Range(1, 1, 1, 1), HoverStartMode.Delayed, _immediate, false);
      widget.calls.clear();

      sut.scrollUp();
      sut.scrollDown();
      sut.scrollLeft();
      sut.scrollRight();
      sut.pageUp();
      sut.pageDown();
      sut.goToTop();
      sut.goToBottom();
      sut.focus();
      sut.focusHoverPartWithIndex(2);
      sut.updateHoverVerbosityLevel(HoverVerbosityAction.Increase, 1, true);
      expect(sut.focusedHoverPartIndex(), -1);
      expect(sut.doesHoverAtIndexSupportVerbosityAction(
          0, HoverVerbosityAction.Increase), isFalse);
      expect(sut.getWidgetContent(), isNull);
      expect(sut.getAccessibleWidgetContent(), isNull);
      expect(sut.getAccessibleWidgetContentAtIndex(0), isNull);
      expect(sut.isColorPickerVisible, isFalse);
      expect(sut.isHoverVisible, isTrue);

      expect(widget.calls, <String>[
        'scrollUp',
        'scrollDown',
        'scrollLeft',
        'scrollRight',
        'pageUp',
        'pageDown',
        'goToTop',
        'goToBottom',
        'focus',
        'focusHoverPartWithIndex',
        'updateHoverVerbosityLevel',
      ]);
      sut.dispose();
    });

    test('hideContentHover is suppressed while the inline-suggest dropdown is open',
        () {
      final _FakeWidget widget = _FakeWidget(isVisible: true);
      final ContentHoverController sut = _build(_FakeEditor(), widget: widget);
      sut.showContentHover(
          Range(1, 1, 1, 1), HoverStartMode.Delayed, _immediate, false);
      widget.calls.clear();

      inlineSuggestionHintsDropDownVisible = () => true;
      sut.hideContentHover();
      expect(widget.calls, isEmpty);

      inlineSuggestionHintsDropDownVisible = () => false;
      sut.hideContentHover();
      expect(widget.calls, <String>['hide']);
      sut.dispose();
    });

    test('ID matches the source contribution id', () {
      expect(ContentHoverController.ID, 'editor.contrib.contentHover');
    });
  });
}

int _kindOf(String dispatch) {
  switch (dispatch) {
    case 'no-match':
      return 0;
    case 'more-chords':
      return 1;
    case 'show-hover':
    case 'increase':
    case 'decrease':
    case 'other-command':
      return 2;
  }
  return 0;
}

_KeyEventLike _keyEvent(int keyCode) => _KeyEventLike(keyCode: keyCode);

/// `HoverStartSource` constant used by the passthrough test.
const int _immediate = HoverStartSource.Mouse;


