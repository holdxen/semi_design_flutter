// 1:1 replay of editor/browser/controller/edit_context/native/nativeEditContext.ts
// (624 lines) against truth produced by tool/ts2dart/_batch743_truth.cjs
// (real TS + browser EditContext/DOM/focusTracker/screenReader fakes).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/fast_dom_node.dart'
    as fdn;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/browser/controller/edit_context/native/native_edit_context.dart'
    show NativeEditContext, NativeEditContextPlatform;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/platform/log/common/log.dart'
    as log;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch743_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) => MapEntry<String, Object?>(key as String, _norm(v)),
    );
  }
  return value;
}

class _Rect {
  const _Rect(this.left, this.top, this.width, this.height);
  final num left;
  final num top;
  final num width;
  final num height;

  List<Object?> toList() => <Object?>[left, top, width, height];
}

class _Document {
  Object? activeElement;
}

class _FakeTokenList implements fdn.DomTokenList {
  @override
  void toggle(String token, [bool? force]) {}
}

class _FakeElement implements fdn.DomElement {
  _FakeElement(this.tag, this.state);

  final String tag;
  final _State state;
  @override
  final Map<String, String> style = <String, String>{};
  final Map<String, String> attributes = <String, String>{};
  final List<_FakeElement> children = <_FakeElement>[];
  late final fdn.DomTokenList _classList = _FakeTokenList();
  Object? editContext;
  bool removed = false;
  _Document? ownerDocument = _Document();
  String _className = '';

  @override
  String get className => _className;
  @override
  set className(String value) {
    _className = value;
    state.calls.add(<Object?>['setClassName', tag, value]);
  }
  @override
  @override
  fdn.DomTokenList get classList => _classList;

  @override
  void focus() {
    state.calls.add(<Object?>['focus', tag]);
    state.activeElement = this;
  }

  void blur() => state.calls.add(<Object?>['blur', tag]);
  void remove() {
    state.calls.add(<Object?>['remove', tag]);
    removed = true;
  }

  @override
  void setAttribute(String name, String value) {
    attributes[name] = value;
    state.calls.add(<Object?>['setAttribute', tag, name, value]);
  }

  @override
  void removeAttribute(String name) => attributes.remove(name);

  @override
  void appendChild(fdn.DomElement child) {
    final _FakeElement element = child as _FakeElement;
    children.add(element);
    state.calls.add(<Object?>['appendChild', tag, element.tag]);
  }

  @override
  void removeChild(fdn.DomElement child) {
    children.remove(child);
  }

  _Rect getBoundingClientRect() => state.parent;
}

class _FakeDisposable implements IDisposable {
  const _FakeDisposable(this.state, this.label);

  final _State state;
  final String label;

  @override
  void dispose() => state.calls.add(<Object?>['dispose', label]);
}

class _FakeEditContext {
  _FakeEditContext(this.state);

  final _State state;
  String text = '';
  int selectionStart = 0;
  int selectionEnd = 0;

  void updateText(int start, int end, String value) {
    state.calls.add(<Object?>['ec.updateText', start, end, value]);
    text = text.substring(0, start) + value + text.substring(end);
  }

  void updateSelection(int start, int end) {
    state.calls.add(<Object?>['ec.updateSelection', start, end]);
    selectionStart = start;
    selectionEnd = end;
  }

  void updateControlBounds(Object bounds) =>
      state.calls.add(<Object?>['ec.updateControlBounds', (bounds as _Rect).toList()]);

  void updateSelectionBounds(Object bounds) => state.calls
      .add(<Object?>['ec.updateSelectionBounds', (bounds as _Rect).toList()]);

  void updateCharacterBounds(Object start, List<Object> bounds) => state.calls
      .add(<Object?>['ec.updateCharacterBounds', start, bounds.map((Object? b) => (b as _Rect).toList()).toList()]);
}

class _FakeFocusTracker implements IDisposable {
  _FakeFocusTracker(this.state, this.node, this.callback) {
    state.calls.add(<Object?>['focusTracker.create', node.tag]);
  }

  final _State state;
  final _FakeElement node;
  final void Function(bool) callback;
  bool isFocused = false;

  void _set(bool value) {
    if (isFocused != value) {
      isFocused = value;
      callback(value);
    }
  }

  void focus() {
    state.calls.add(<Object?>['focusTracker.focus']);
    node.focus();
    _set(true);
  }

  void refreshFocusState() {
    state.calls.add(<Object?>['focusTracker.refreshFocusState']);
    _set(identical(state.activeElement, node));
  }

  void pause() => state.calls.add(<Object?>['focusTracker.pause']);

  void resume() {
    state.calls.add(<Object?>['focusTracker.resume']);
    refreshFocusState();
  }

  @override
  void dispose() {}
}

class _FakeScreenReaderSupport implements IDisposable {
  const _FakeScreenReaderSupport(this.state);

  final _State state;

  void setAriaOptions(Object o) => state.calls.add(<Object?>['srs.setAriaOptions', o]);
  void prepareRender(Object ctx) => state.calls.add(<Object?>['srs.prepareRender']);
  void render(Object ctx) => state.calls.add(<Object?>['srs.render']);
  void onCursorStateChanged(Object e) => state.calls.add(<Object?>[
        'srs.onCursorStateChanged',
        (e as dynamic).modelSelections.map(_sel).toList(),
      ]);
  void onConfigurationChanged(Object e) =>
      state.calls.add(<Object?>['srs.onConfigurationChanged']);
  void writeScreenReaderContent() =>
      state.calls.add(<Object?>['srs.writeScreenReaderContent']);
  void onWillCut() => state.calls.add(<Object?>['srs.onWillCut']);
  void onWillPaste() => state.calls.add(<Object?>['srs.onWillPaste']);
  void handleFocusChange(bool value) =>
      state.calls.add(<Object?>['srs.handleFocusChange', value]);

  @override
  void dispose() {}
}

class _FakeLog extends log.NullLogService {
  _FakeLog(this.state);

  final _State state;

  @override
  void trace(String message, [List<Object?> args = const <Object?>[]]) {
    state.calls.add(<Object?>[
      'log.trace',
      message,
      args.isEmpty ? null : args.first,
    ]);
  }
}

class _FakeCopyEvent {
  const _FakeCopyEvent(this.state, this.isCut);

  final _State state;
  final bool isCut;

  bool get isHandled => isCut ? state.cutHandled : state.copyHandled;

  void ensureClipboardGetsEditorData() =>
      state.calls.add(<Object?>['clipboard.ensureData', isCut]);
}

class _FakePasteMetadata {
  const _FakePasteMetadata(this.id, this.isBlock, this.isFromEmptySelection,
      this.multicursorText, this.mode);

  final String? id;
  final bool isBlock;
  final bool isFromEmptySelection;
  final List<String>? multicursorText;
  final String? mode;
}

class _FakePasteEvent {
  const _FakePasteEvent(this.state);

  final _State state;

  String get text => state.pasteText;
  Object? get metadata => state.pasteMetadata;
  bool get isHandled => state.pasteHandled;
}

class _FakePasteInput {
  _FakePasteInput(this.clipboardData);

  final Object clipboardData;
  bool get prevented => _prevented;
  bool _prevented = false;
  void preventDefault() => _prevented = true;
}

class _FakeInputEvent {
  const _FakeInputEvent(this.inputType);
  final String inputType;
}

class _FakeKeyboardEvent {
  _FakeKeyboardEvent(this.state, this.keyCode);

  final _State state;
  final int keyCode;

  void stopPropagation() => state.calls.add(<Object?>['keyboard.stopPropagation']);
}

class _FakeCompositionEvent {
  const _FakeCompositionEvent(this.selectionStart, this.selectionEnd,
      this.updateRangeStart, this.updateRangeEnd, this.text);

  final int selectionStart;
  final int selectionEnd;
  final int updateRangeStart;
  final int updateRangeEnd;
  final String text;
}

class _FakeCharacterBoundsEvent {
  const _FakeCharacterBoundsEvent(this.rangeStart, this.rangeEnd);

  final int rangeStart;
  final int rangeEnd;
}

class _FakeTextFormat {
  const _FakeTextFormat(this.rangeStart, this.rangeEnd, this.underlineThickness);

  final int rangeStart;
  final int rangeEnd;
  final String underlineThickness;
}

class _FakeTextFormatsEvent {
  const _FakeTextFormatsEvent(this.formats);

  final List<Object?> formats;
  List<Object?> getTextFormats() => formats;
}

class _FakeCursorStateEvent {
  _FakeCursorStateEvent(this.modelSelections);

  final List<Object?> modelSelections;
}

class _FakeScrollEvent {
  const _FakeScrollEvent(this.scrollLeft, this.scrollTop);

  final num scrollLeft;
  final num scrollTop;
}

class _FakeContentChangeEvent {
  const _FakeContentChangeEvent(this.changes);

  final List<Object> changes;
}

class _FakeTransformer {
  const _FakeTransformer(this.text);

  final String text;

  Position getPosition(int offset) {
    int lineNumber = 1;
    int column = 1;
    for (int i = 0; i < offset && i < text.length; i++) {
      if (text.codeUnitAt(i) == 10) {
        lineNumber++;
        column = 1;
      } else {
        column++;
      }
    }
    return Position(lineNumber, column);
  }
}

class _FakeViewRange {
  _FakeViewRange(Range source)
      : startLineNumber = source.startLineNumber,
        startColumn = source.startColumn,
        endLineNumber = source.endLineNumber,
        endColumn = source.endColumn;

  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;

  Position getStartPosition() => Position(startLineNumber, startColumn);
}

class _FakeHorizontal {
  const _FakeHorizontal(this.left);
  final num left;
}

class _FakeVisibleRange {
  const _FakeVisibleRange(this.ranges);
  final List<Object> ranges;
}

class _FakeHorizontalRange {
  const _FakeHorizontalRange(this.left, this.width);
  final num left;
  final num width;
}

class _FakeLayoutInfo {
  const _FakeLayoutInfo(this.contentLeft);
  final num contentLeft;
}

class _FakeFontInfo {
  const _FakeFontInfo(this.typicalHalfwidthCharacterWidth);
  final num typicalHalfwidthCharacterWidth;
}

class _FakeOptions {
  const _FakeOptions(this.state);
  final _State state;

  Object? get(int id) {
    if (id == EditorOption.emptySelectionClipboard) return true;
    if (id == EditorOption.tabIndex) return state.tabIndex;
    if (id == EditorOption.layoutInfo) {
      return _FakeLayoutInfo(state.contentLeft);
    }
    if (id == EditorOption.fontInfo) {
      return _FakeFontInfo(state.charWidth);
    }
    return null;
  }
}

String _lineAt(_State state, int index) =>
    index >= 0 && index < state.modelLines.length ? state.modelLines[index] : '';

int _offsetAt(_State state, Position pos) {
  int offset = 0;
  for (int line = 1; line < pos.lineNumber; line++) {
    offset += _lineAt(state, line - 1).length + 1;
  }
  return offset + pos.column - 1;
}

Position _positionAt(_State state, int offset) {
  int lineNumber = 1;
  int column = 1;
  for (int i = 0; i < offset; i++) {
    final String line = _lineAt(state, lineNumber - 1);
    if (column > line.length) {
      lineNumber++;
      column = 1;
    } else {
      column++;
    }
  }
  return Position(lineNumber, column);
}

class _FakeModel {
  _FakeModel(this.state);
  final _State state;

  bool isValidRange(Selection range) => state.validRange;

  int getLineMaxColumn(int lineNumber) =>
      _lineAt(state, lineNumber - 1).length + 1;

  String getValueInRange(Range range, int eol) {
    state.calls.add(<Object?>[
      'model.getValueInRange',
      <Object?>[
        range.startLineNumber,
        range.startColumn,
        range.endLineNumber,
        range.endColumn,
      ],
      eol,
    ]);
    String out = '';
    for (int line = range.startLineNumber; line <= range.endLineNumber; line++) {
      String text = _lineAt(state, line - 1);
      if (line == range.startLineNumber) {
        text = text.substring(range.startColumn - 1);
      }
      if (line == range.endLineNumber) {
        text = text.substring(0, range.endColumn - 1);
      }
      out += text;
      if (line < range.endLineNumber) out += '\n';
    }
    return out;
  }

  int getOffsetAt(Position pos) => _offsetAt(state, pos);

  Position getPositionAt(int offset) => _positionAt(state, offset);

  List<String> deltaDecorations(List<Object> oldDecs, List<Object?> newDecs) {
    state.calls.add(<Object?>[
      'model.deltaDecorations',
      newDecs.map((Object? d) {
        final Map<String, Object?> decoration = d as Map<String, Object?>;
        final Map<String, Object?> options =
            decoration['options'] as Map<String, Object?>;
        return <Object?>[
          _sel(decoration['range']),
          options['description'],
          options['inlineClassName'],
        ];
      }).toList(),
    ]);
    return List<String>.generate(newDecs.length, (int i) => 'dec$i');
  }

  IDisposable onDidChangeContent(void Function(Object e) callback) {
    state.contentCallbacks.add(callback);
    return _FakeDisposable(state, 'onDidChangeContent');
  }
}

List<Object?> _sel(Object? value) {
  if (value == null) return const <Object?>[];
  final dynamic range = value;
  return <Object?>[
    range.startLineNumber,
    range.startColumn,
    range.endLineNumber,
    range.endColumn,
  ];
}

List<Object?> _pos(Object? value) {
  if (value == null) return const <Object?>[];
  return <Object?>[(value as dynamic).lineNumber, (value as dynamic).column];
}

class _FakeViewModel {
  _FakeViewModel(this.state);

  final _State state;
  late final _FakeModel model = _FakeModel(state);

  void setHasFocus(bool value) => state.calls.add(<Object?>['viewModel.setHasFocus', value]);
  void onCompositionStart() => state.calls.add(<Object?>['viewModel.onCompositionStart']);
  void onCompositionEnd() => state.calls.add(<Object?>['viewModel.onCompositionEnd']);

  Object get coordinatesConverter => _FakeCoordinatesConverter(state);
}

class _FakeCoordinatesConverter {
  const _FakeCoordinatesConverter(this.state);
  final _State state;

  _FakeViewRange convertModelRangeToViewRange(Object range) =>
      _FakeViewRange(range as Range);
}

class _FakeViewLayout {
  const _FakeViewLayout(this.state);
  final _State state;

  num getVerticalOffsetForLineNumber(int lineNumber) =>
      (lineNumber - 1) * state.lineHeight + 1;
  num getVerticalOffsetAfterLineNumber(int lineNumber) =>
      lineNumber * state.lineHeight + 3;
  num getLineHeightForLineNumber(int lineNumber) => state.lineHeight;
}

class _FakeContext {
  _FakeContext(this.state);

  final _State state;
  late final _FakeViewModel viewModel = _FakeViewModel(state);
  late final _FakeViewLayout viewLayout = _FakeViewLayout(state);
  late final _FakeOptions options = _FakeOptions(state);

  Object get configuration => _FakeConfiguration(state, options);

  void addEventHandler(Object handler) {}
}

class _FakeConfiguration {
  const _FakeConfiguration(this.state, this._options);
  final _State state;
  final _FakeOptions _options;
  Object get options => _options;
}

class _FakeViewController {
  const _FakeViewController(this.state);
  final _State state;

  void compositionType(String text, int prev, int next, int delta) => state.calls
      .add(<Object?>['viewController.compositionType', text, prev, next, delta]);
  void type(String text) => state.calls.add(<Object?>['viewController.type', text]);
  void cut() => state.calls.add(<Object?>['viewController.cut']);
  void paste(Object? text, Object? newLine, Object? multi, Object? mode,
          Object? isBlock) =>
      state.calls
          .add(<Object?>['viewController.paste', text, newLine, multi, mode, isBlock]);
  void compositionStart() =>
      state.calls.add(<Object?>['viewController.compositionStart']);
  void compositionEnd() =>
      state.calls.add(<Object?>['viewController.compositionEnd']);
  void emitKeyUp(Object e) =>
      state.calls.add(<Object?>['viewController.emitKeyUp', (e as _FakeKeyboardEvent).keyCode]);
  void emitKeyDown(Object e) => state.calls
      .add(<Object?>['viewController.emitKeyDown', (e as _FakeKeyboardEvent).keyCode]);
}

class _FakeVisibleRangeProvider {
  const _FakeVisibleRangeProvider(this.state);
  final _State state;

  List<Object> linesVisibleRangesForRange(Object range, bool recurse) =>
      state.visibleRanges;
}

class _State {
  _State() {
    activeElement = null;
  }

  final List<List<Object?>> calls = <List<Object?>>[];
  final Map<String, List<void Function(Object)>> listeners =
      <String, List<void Function(Object)>>{};
  final List<void Function()> imeCallbacks = <void Function()>[];
  final List<void Function(Object)> contentCallbacks =
      <void Function(Object)>[];

  List<String> modelLines = <String>['hello world', 'second line', ''];
  bool validRange = true;
  int tabIndex = 3;
  int contentLeft = 10;
  int charWidth = 8;
  int lineHeight = 19;
  _Rect parent = const _Rect(50, 100, 900, 0);
  num scrollTop = 20;
  num scrollLeft = 5;
  bool imeEnabled = true;
  Object? activeElement;
  bool copyHandled = false;
  bool cutHandled = false;
  bool pasteHandled = false;
  String pasteText = 'pasted';
  Object? pasteMetadata;
  num viewRangeLeft = 7;
  List<Object> visibleRanges = <Object>[
    _FakeVisibleRange(<Object>[_FakeHorizontalRange(3, 9)]),
  ];
  List<Object?> formats = <Object?>[];
  int windowId = 7;
  int? attachedWindowId;

  late _FakeElement domNode;
  late _FakeElement imeTextArea;
  late _FakeEditContext editContext;
  late NativeEditContext native;
  Object? registered;

  void listen(String key, void Function(Object) handler) =>
      listeners.putIfAbsent(key, () => <void Function(Object)>[]).add(handler);

  void fire(String key, Object event) {
    for (final void Function(Object) handler in listeners[key] ?? <void Function(Object)>[]) {
      handler(event);
    }
  }
}

class _Harness {
  late _State state;

  _Harness([Map<String, Object?> overrides = const <String, Object?>{}]) {
    state = _State();
    if (overrides['validRange'] is bool) {
      state.validRange = overrides['validRange'] as bool;
    }
    if (overrides['contentLeft'] is int) {
      state.contentLeft = overrides['contentLeft'] as int;
    }
    if (overrides['pasteText'] is String) {
      state.pasteText = overrides['pasteText'] as String;
    }
    if (overrides['pasteHandled'] is bool) {
      state.pasteHandled = overrides['pasteHandled'] as bool;
    }
    if (overrides['copyHandled'] is bool) {
      state.copyHandled = overrides['copyHandled'] as bool;
    }
    if (overrides['cutHandled'] is bool) {
      state.cutHandled = overrides['cutHandled'] as bool;
    }
    if (overrides['pasteMetadata'] is _FakePasteMetadata) {
      state.pasteMetadata = overrides['pasteMetadata'] as _FakePasteMetadata;
    }
    if (overrides['modelLines'] is List<String>) {
      state.modelLines = overrides['modelLines'] as List<String>;
    }
    if (overrides['formats'] is List<Object?>) {
      state.formats = overrides['formats'] as List<Object?>;
    }

    final NativeEditContextPlatform platform = NativeEditContextPlatform(
      createElement: (String tag) {
        final _FakeElement element = _FakeElement(tag, state);
        element.ownerDocument = _Document();
        if (tag == 'div') state.domNode = element;
        if (tag == 'textarea') state.imeTextArea = element;
        return element;
      },
      windowOf: (Object node) => Object(),
      windowIdOf: (Object window) => state.windowId,
      createEditContext: (Object window) {
        state.editContext = _FakeEditContext(state);
        return state.editContext;
      },
      attachEditContext: (Object node, Object editContext) {
        (node as _FakeElement).editContext = editContext;
        state.attachedWindowId = state.windowId;
      },
      createFocusTracker: (Object logger, Object node,
              void Function(bool) onFocusChange) =>
          _FakeFocusTracker(state, node as _FakeElement, onFocusChange),
      createScreenReaderSupport: (Object instantiationService, Object domNode,
              Object context, Object viewController) {
        state.calls.add(<Object?>[
          'srs.create',
          ((domNode as fdn.FastDomNode).domNode as _FakeElement).tag,
        ]);
        return _FakeScreenReaderSupport(state);
      },
      addDomListener: (Object node, String type,
          void Function(Object event) handler) {
        final String tag = (node as _FakeElement).tag;
        final String key = '${tag == 'textarea' ? 'ime' : 'dom'}:$type';
        state.listen(key, handler);
        return _FakeDisposable(state, key);
      },
      addEditContextListener: (Object target, String type,
          void Function(Object event) handler) {
        final String key = 'ec:$type';
        state.listen(key, handler);
        return _FakeDisposable(state, key);
      },
      register: (String ownerID, Object context) {
        state.calls.add(<Object?>['registry.register', ownerID]);
        state.registered = context;
        return _FakeDisposable(state, 'registry:$ownerID');
      },
      onImeChange: (void Function() callback) {
        state.imeCallbacks.add(callback);
        return _FakeDisposable(state, 'ime');
      },
      imeEnabled: () => state.imeEnabled,
      firefox: () => false,
      onSelectionChange: () =>
          state.calls.add(<Object?>['latency.onSelectionChange']),
      onBeforeInput: () => state.calls.add(<Object?>['latency.onBeforeInput']),
      onInput: () => state.calls.add(<Object?>['latency.onInput']),
      onKeyUp: () => state.calls.add(<Object?>['latency.onKeyUp']),
      onKeyDown: () => state.calls.add(<Object?>['latency.onKeyDown']),
      createCopyEvent: (Object event, bool isCut, Object context,
              Object logger, bool isFirefox) =>
          _FakeCopyEvent(state, isCut),
      createPasteEvent: (Object event) => _FakePasteEvent(state),
      createKeyboardEvent: (Object event) =>
          _FakeKeyboardEvent(state, (event as _FakeKeyboardEvent).keyCode),
      keyCodeInComposition: 9001,
      highSurrogate: (int code) => code >= 0xd800 && code <= 0xdbff,
      lowSurrogate: (int code) => code >= 0xdc00 && code <= 0xdfff,
      createDomRect: (num x, num y, num width, num height) =>
          _Rect(x, y, width, height),
      createPositionOffsetTransformer: (String text) =>
          _FakeTransformer(text),
      shadowRootOf: (Object node) => null,
    );

    final _FakeContext context = _FakeContext(state);
    final _FakeViewController viewController = _FakeViewController(state);
    final Object instantiationService = Object();
    final logService = _FakeLog(state);
    final container =
        fdn.FastDomNode<_FakeElement>(_FakeElement('overflow-guard', state));

    state.native = NativeEditContext(
      'owner-1',
      context,
      container,
      viewController,
      _FakeVisibleRangeProvider(state),
      instantiationService,
      logService,
      platform: platform,
    );
  }
}

List<Object?> _filtered(_State state, int from, List<String> types) =>
    state.calls
        .sublist(from)
        .where((List<Object?> c) => types.contains(c.first))
        .toList();

Map<String, Object?> _replay(String name) {
  switch (name) {
    case 'constructor':
      final _Harness h = _Harness();
      return <String, Object?>{
        'calls': h.state.calls.toList(),
        'className': h.state.domNode.className,
        'imeClassName': h.state.imeTextArea.className,
        'children': h.state.domNode.children.map((e) => e.tag).toList(),
        'containerChildren': h.state.calls
            .where((c) => c.first == 'appendChild')
            .map((c) => <Object?>[c[1], c[2]])
            .toList(),
        'editContextOnDom': h.state.domNode.editContext != null,
        'targetWindowId': h.state.attachedWindowId,
        'listenerTypes': h.state.listeners.keys.toList()..sort(),
        'registered': identical(h.state.registered, h.state.native),
      };
    case 'lastRenderData':
      final _Harness h = _Harness();
      final List<Object?> first = _pos(h.state.native.getLastRenderData());
      h.state.native.onCursorStateChanged(
          _FakeCursorStateEvent(<Object?>[Selection(2, 3, 4, 6)]));
      return <String, Object?>{
        'first': first,
        'after': _pos(h.state.native.getLastRenderData()),
        'calls': _filtered(h.state, 0, <String>[
          'ec.updateText',
          'ec.updateSelection',
          'srs.onCursorStateChanged',
        ]),
      };
    case 'cursorStateUpdate':
      final _Harness h = _Harness();
      final int from = h.state.calls.length;
      final bool result = h.state.native.onCursorStateChanged(
          _FakeCursorStateEvent(<Object?>[Selection(2, 3, 2, 6)]));
      return <String, Object?>{
        'result': result,
        'calls': h.state.calls
            .sublist(from)
            .where((c) => c.first != 'log.trace')
            .toList(),
        'text': h.state.editContext.text,
        'selection': <Object?>[
          h.state.editContext.selectionStart,
          h.state.editContext.selectionEnd,
        ],
      };
    case 'invalidRange':
      final _Harness h = _Harness(<String, Object?>{'validRange': false});
      final int from = h.state.calls.length;
      h.state.native.onCursorStateChanged(
          _FakeCursorStateEvent(<Object?>[Selection(2, 3, 2, 6)]));
      return <String, Object?>{
        'calls': _filtered(h.state, from, <String>[
          'ec.updateText',
          'ec.updateSelection',
        ]),
        'text': h.state.editContext.text,
      };
    case 'textupdate_single':
      final _Harness h = _Harness();
      final int from = h.state.calls.length;
      h.state.fire('ec:textupdate', const _FakeCompositionEvent(1, 1, 0, 0, 'a'));
      return <String, Object?>{'calls': _withoutLog(h.state, from)};
    case 'textupdate_surrogate':
      final _Harness h = _Harness();
      final int from = h.state.calls.length;
      h.state.fire(
          'ec:textupdate', const _FakeCompositionEvent(0, 0, 0, 0, '\uD83D'));
      h.state.fire(
          'ec:textupdate', const _FakeCompositionEvent(2, 2, 2, 2, '\uDE00'));
      return <String, Object?>{'calls': _withoutLog(h.state, from)};
    case 'textupdate_replace':
      final _Harness h = _Harness();
      h.state.native.onCursorStateChanged(
          _FakeCursorStateEvent(<Object?>[Selection(1, 1, 1, 1)]));
      h.state.editContext.text = 'hello';
      final int from = h.state.calls.length;
      h.state.fire('ec:textupdate', const _FakeCompositionEvent(2, 2, 1, 3, 'X'));
      return <String, Object?>{'calls': _withoutLog(h.state, from)};
    case 'beforeinput':
      final _Harness h = _Harness();
      final int from = h.state.calls.length;
      h.state.fire('dom:beforeinput', const _FakeInputEvent('insertParagraph'));
      h.state.fire('dom:beforeinput', const _FakeInputEvent('insertLineBreak'));
      h.state.fire('dom:beforeinput', const _FakeInputEvent('insertText'));
      return <String, Object?>{'calls': _withoutLog(h.state, from)};
    case 'composition':
      final _Harness h = _Harness();
      final int from = h.state.calls.length;
      h.state.fire('ec:compositionstart', Object());
      h.state.fire('ec:compositionend', Object());
      return <String, Object?>{
        'calls': _filtered(h.state, from, <String>[
          'model.getValueInRange',
          'viewController.compositionStart',
          'viewModel.onCompositionStart',
          'viewController.compositionEnd',
          'viewModel.onCompositionEnd',
        ]),
      };
    case 'scroll':
      final _Harness h = _Harness();
      final int from = h.state.calls.length;
      final bool result = h.state.native.onScrollChanged(
          const _FakeScrollEvent(42, 84));
      return <String, Object?>{
        'result': result,
        'scrollLeft': h.state.native.scrollLeft,
        'scrollTop': h.state.native.scrollTop,
        'calls': h.state.calls.sublist(from).toList(),
      };
    case 'renderBounds':
      final _Harness h = _Harness();
      h.state.native.onCursorStateChanged(
          _FakeCursorStateEvent(<Object?>[Selection(1, 1, 1, 1)]));
      h.state.native.onBeforeRender(Object());
      h.state.native.prepareRender(_FakeContextWithVisibleRange(h.state));
      final int from = h.state.calls.length;
      h.state.native.render(Object());
      return <String, Object?>{
        'calls': _filtered(h.state, from, <String>[
          'ec.updateSelectionBounds',
          'ec.updateControlBounds',
          'srs.render',
        ]),
      };
    case 'renderBoundsRange':
      final _Harness h = _Harness();
      h.state.native.onCursorStateChanged(
          _FakeCursorStateEvent(<Object?>[Selection(2, 3, 2, 6)]));
      h.state.native.onBeforeRender(Object());
      h.state.native.prepareRender(Object());
      final int from = h.state.calls.length;
      h.state.native.render(Object());
      return <String, Object?>{
        'calls': _filtered(h.state, from, <String>[
          'ec.updateSelectionBounds',
          'ec.updateControlBounds',
        ]),
      };
    case 'characterBounds':
      final _Harness h = _Harness();
      h.state.native.onCursorStateChanged(
          _FakeCursorStateEvent(<Object?>[Selection(1, 1, 1, 1)]));
      h.state.editContext.text = 'abcd';
      h.state.native.onBeforeRender(Object());
      final int from = h.state.calls.length;
      h.state.fire(
          'ec:characterboundsupdate', const _FakeCharacterBoundsEvent(1, 3));
      return <String, Object?>{
        'calls': _filtered(h.state, from, <String>['ec.updateCharacterBounds']),
      };
    case 'textFormat':
      final _Harness h = _Harness(<String, Object?>{
        'formats': <Object?>[
          const _FakeTextFormat(0, 1, 'thin'),
          const _FakeTextFormat(1, 2, 'THICK'),
          const _FakeTextFormat(2, 3, 'none'),
        ],
      });
      final int from = h.state.calls.length;
      h.state.fire(
          'ec:textformatupdate', _FakeTextFormatsEvent(h.state.formats));
      return <String, Object?>{
        'calls': _filtered(h.state, from, <String>['model.deltaDecorations']),
      };
    case 'configuration':
      final _Harness h = _Harness();
      h.state.tabIndex = 9;
      final int from = h.state.calls.length;
      final bool result = h.state.native.onConfigurationChanged(Object());
      return <String, Object?>{
        'result': result,
        'calls': _filtered(
            h.state, from, <String>['setAttribute', 'srs.onConfigurationChanged']),
      };
    case 'focus':
      final _Harness h = _Harness();
      h.state.activeElement = h.state.domNode;
      final int from = h.state.calls.length;
      h.state.native.focus();
      final bool focused = h.state.native.isFocused();
      h.state.native.refreshFocusState();
      return <String, Object?>{
        'focused': focused,
        'calls': _withoutLog(h.state, from),
      };
    case 'paste':
      final _Harness h = _Harness(<String, Object?>{
        'pasteText': 'xyz',
        'pasteMetadata': const _FakePasteMetadata(
            'id-1', true, true, <String>['a'], 'vim'),
      });
      h.state.native.onWillPaste((Object event) =>
          h.state.calls.add(<Object?>['fire:paste', (event as _FakePasteEvent).text]));
      final _FakePasteInput e = _FakePasteInput(Object());
      final int from = h.state.calls.length;
      h.state.fire('dom:paste', e);
      return <String, Object?>{
        'prevented': e.prevented ? 1 : 0,
        'calls': _withoutLog(h.state, from),
      };
    case 'pasteHandled':
      final _Harness h = _Harness(<String, Object?>{
        'pasteText': 'xyz',
        'pasteHandled': true,
      });
      h.state.native.onWillPaste((Object event) =>
          h.state.calls.add(<Object?>['fire:paste', (event as _FakePasteEvent).text]));
      final _FakePasteInput e = _FakePasteInput(Object());
      final int from = h.state.calls.length;
      h.state.fire('dom:paste', e);
      return <String, Object?>{
        'prevented': e.prevented ? 1 : 0,
        'calls': _withoutLog(h.state, from),
      };
    case 'copyCut':
      final _Harness h = _Harness();
      _subscribeClipboard(h.state);
      final int from = h.state.calls.length;
      h.state.fire('dom:copy', Object());
      h.state.fire('dom:cut', Object());
      return <String, Object?>{'calls': _withoutLog(h.state, from)};
    case 'copyCutHandled':
      final _Harness h = _Harness(<String, Object?>{
        'copyHandled': true,
        'cutHandled': true,
      });
      _subscribeClipboard(h.state);
      final int from = h.state.calls.length;
      h.state.fire('dom:copy', Object());
      h.state.fire('dom:cut', Object());
      return <String, Object?>{'calls': _withoutLog(h.state, from)};
    case 'keyboard':
      final _Harness h = _Harness();
      final int from = h.state.calls.length;
      h.state.fire('dom:keydown', _FakeKeyboardEvent(h.state, 9001));
      h.state.fire('dom:keyup', _FakeKeyboardEvent(h.state, 12));
      h.state.fire('ime:keydown', _FakeKeyboardEvent(h.state, 13));
      h.state.fire('ime:keyup', _FakeKeyboardEvent(h.state, 14));
      return <String, Object?>{'calls': _withoutLog(h.state, from)};
    case 'ime':
      final _Harness h = _Harness();
      h.state.activeElement = h.state.domNode;
      h.state.native.focus();
      h.state.imeEnabled = false;
      h.state.imeCallbacks.first();
      final Map<String, Object?> afterDisable = <String, Object?>{
        'focused': h.state.native.isFocused(),
        'calls': h.state.calls.sublist(h.state.calls.length - 6).toList(),
      };
      h.state.imeEnabled = true;
      h.state.activeElement = h.state.imeTextArea;
      h.state.imeCallbacks.first();
      return <String, Object?>{
        'afterDisable': afterDisable,
        'afterEnable': <String, Object?>{
          'focused': h.state.native.isFocused(),
          'calls': h.state.calls.sublist(h.state.calls.length - 7).toList(),
        },
      };
    case 'contentChange':
      final _Harness h = _Harness(<String, Object?>{
        'modelLines': <String>['hello world', 'second line', 'third line'],
      });
      h.state.native.onCursorStateChanged(
          _FakeCursorStateEvent(<Object?>[Selection(3, 1, 3, 4)]));
      final int from = h.state.calls.length;
      h.state.contentCallbacks.first(_FakeContentChangeEvent(<Object>[
        _RangeChange(Range(1, 1, 1, 2)),
      ]));
      final List<Object?> nonOverlap = h.state.calls.sublist(from).toList();
      final int from2 = h.state.calls.length;
      h.state.contentCallbacks.first(_FakeContentChangeEvent(<Object>[
        _RangeChange(Range(3, 1, 3, 2)),
      ]));
      return <String, Object?>{
        'nonOverlap': nonOverlap,
        'overlap': h.state.calls.sublist(from2).toList(),
      };
    case 'viewEvents':
      final _Harness h = _Harness();
      final Map<String, Object?> results = <String, Object?>{
        'decorations': h.state.native.onDecorationsChanged(Object()),
        'flushed': h.state.native.onFlushed(Object()),
        'linesChanged': h.state.native.onLinesChanged(Object()),
        'linesDeleted': h.state.native.onLinesDeleted(Object()),
        'linesInserted': h.state.native.onLinesInserted(Object()),
        'zonesChanged': h.state.native.onZonesChanged(Object()),
      };
      final int from = h.state.calls.length;
      h.state.native.setAriaOptions(<Object?, Object?>{'active': true});
      h.state.native.writeScreenReaderContent();
      h.state.native.handleWillPaste();
      h.state.native.handleWillCopy();
      h.state.tabIndex = 11;
      h.state.native.setEditContextOnDomNode();
      return <String, Object?>{
        'results': results,
        'calls': _withoutLog(h.state, from),
      };
    case 'windowChange':
      final _Harness h = _Harness();
      h.state.windowId = 8;
      final int from = h.state.calls.length;
      h.state.native.setEditContextOnDomNode();
      return <String, Object?>{
        'targetWindowId': h.state.attachedWindowId,
        'editContextOnDom': identical(
            h.state.domNode.editContext, h.state.editContext),
        'calls': h.state.calls.sublist(from).toList(),
      };
    case 'dispose':
      final _Harness h = _Harness();
      final int from = h.state.calls.length;
      h.state.native.dispose();
      return <String, Object?>{
        'calls': _withoutLog(h.state, from),
        'editContextCleared': h.state.domNode.editContext == null,
      };
    default:
      throw StateError('Unknown truth case: $name');
  }
}

class _RangeChange {
  const _RangeChange(this.range);
  final Range range;
}

class _FakeContextWithVisibleRange {
  const _FakeContextWithVisibleRange(this.state);
  final _State state;

  _FakeHorizontal visibleRangeForPosition(Position position) =>
      _FakeHorizontal(state.viewRangeLeft);
}

void _subscribeClipboard(_State state) {
  state.native.onWillCopy((Object event) {
    final _FakeCopyEvent e = event as _FakeCopyEvent;
    state.calls.add(<Object?>['fire:copy', <Object?>[e.isCut, e.isHandled]]);
  });
  state.native.onWillCut((Object event) {
    final _FakeCopyEvent e = event as _FakeCopyEvent;
    state.calls.add(<Object?>['fire:cut', <Object?>[e.isCut, e.isHandled]]);
  });
}

List<Object?> _withoutLog(_State state, int from) => state.calls
    .sublist(from)
    .where((List<Object?> c) => c.first != 'log.trace')
    .toList();

void main() {
  final List<Object?> cases = (_truth['cases'] as List<Object?>?) ?? <Object?>[];
  for (final Object? raw in cases) {
    final List<Object?> entry = raw as List<Object?>;
    final String name = entry[0] as String;
    final Map<String, Object?> expected =
        (entry[1] as Map).cast<String, Object?>();
    test('nativeEditContext.ts / $name', () {
      final Map<String, Object?> actual = _replay(name);
      expect(actual.keys, equals(expected.keys), reason: '$name keys');
      for (final String key in expected.keys) {
        expect(
          _norm(actual[key]),
          equals(_norm(expected[key])),
          reason: '$name.$key',
        );
      }
    });
  }
}
