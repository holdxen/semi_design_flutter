// 1:1 replay of replaceInput.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/findinput/replace_input.dart'
    as ri;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch708_truth.json').readAsStringSync())
        as Map<String, Object?>;

Map<String, List<Object?>> _cases() {
  final Map<String, List<Object?>> out = <String, List<Object?>>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> pair = raw as List<Object?>;
    out[pair[0] as String] =
        ((pair[1] as Map<String, Object?>)['asserts'] as List<Object?>)
            .cast<Object?>();
  }
  return out;
}

class _D implements IDisposable {
  @override
  void dispose() {}
}

class _Input implements ri.ReplaceInputBox {
  _Input(this.calls) : inputElement = ri.ReplaceInputElement('input');
  final List<Object?> calls;
  @override
  final ri.ReplaceInputElement inputElement;
  @override
  Map<String, Object?> options = <String, Object?>{};
  @override
  String value = '';
  @override
  void focus() => calls.add('input.focus');
  @override
  void enable() => calls.add('input.enable');
  @override
  void disable() => calls.add('input.disable');
  @override
  void select() => calls.add('input.select');
  @override
  void addToHistory() => calls.add('input.addToHistory');
  @override
  void validate() => calls.add('input.validate');
  @override
  void showMessage(Map<String, Object?> m) =>
      calls.add('input.showMessage,${jsonEncode(m)}');
  @override
  void hideMessage() => calls.add('input.hideMessage');
  @override
  set paddingRight(num value) {}
  @override
  void dispose() {}
}

class _Toggle implements ri.ReplaceInputToggle {
  _Toggle(this.options, this.calls) : domNode = ri.ReplaceInputElement('toggle');
  @override
  final Map<String, Object?> options;
  final List<Object?> calls;
  @override
  final ri.ReplaceInputElement domNode;
  @override
  bool checked = false;
  final List<void Function(bool)> changeHandlers = <void Function(bool)>[];
  final List<void Function(Object)> keyHandlers = <void Function(Object)>[];
  @override
  IDisposable onChange(void Function(bool viaKeyboard) handler) {
    changeHandlers.add(handler);
    return _D();
  }
  @override
  IDisposable onKeyDown(void Function(Object e) handler) {
    keyHandlers.add(handler);
    return _D();
  }
  @override
  num width() => 42;
  @override
  void enable() => calls.add('toggle.enable');
  @override
  void disable() => calls.add('toggle.disable');
  @override
  void focus() => calls.add('toggle.focus');
  @override
  void dispose() {}
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<Object?> calls;
  setUp(() {
    calls = <Object?>[];
    ri.replaceInputCreateElement = (String tag) => ri.ReplaceInputElement(tag);
    ri.replaceInputAddListener = (node, type, handler) {
      (node.listeners[type] ??= <void Function(dynamic)>[]).add(handler);
    };
    ri.createReplaceInputBox = (domNode, provider, options) {
      final _Input box = _Input(calls);
      box.options = options;
      return box;
    };
    ri.createReplaceInputToggle = (options) => _Toggle(options, calls);
    ri.replaceInputNavigateToggles =
        (event, node, indexes, focus) {};
  });

  ri.ReplaceInput mk([bool showOptionButtons = true,
    Map<String, Object?> options = const <String, Object?>{}]) =>
      ri.ReplaceInput(
        ri.ReplaceInputElement('parent'),
        null,
        showOptionButtons,
        <String, Object?>{
          'label': 'label',
          'inputBoxStyles': <String, Object?>{},
          'toggleStyles': <String, Object?>{},
          ...options,
        },
      );

  List<Object?> strings() => calls.map((Object? c) => c.toString()).toList();

  test('constructor', () {
    final ri.ReplaceInput r = mk();
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          r.domNode.tag,
          r.domNode.classNames.join(','),
          r.inputBox.options['ariaLabel'],
          r.inputBox.options['placeholder'],
          r.cachedOptionsWidth,
          r.domNode.children.single.className,
          r.domNode.children.single.style['display'],
        ].map((Object? v) => v.toString()).toList())],
        <Object?>['val', r.domNode.children.length.toString()],
      ],
      equals(expected['constructor']),
    );
  });

  test('option buttons hidden', () {
    final ri.ReplaceInput r = mk(false);
    expect(
      <Object?>[
        <Object?>['val', r.cachedOptionsWidth.toString()],
        <Object?>['val', r.domNode.children.single.style['display']],
      ],
      equals(expected['option buttons hidden']),
    );
  });

  test('preserve case toggle', () {
    final ri.ReplaceInput r = mk();
    final _Toggle t = r.preserveCase as _Toggle;
    t.changeHandlers.first(true);
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['preserve case toggle']![0]),
    );
    calls.clear();
    t.changeHandlers.first(false);
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['preserve case toggle']![1]),
    );
    calls.clear();
    r.setFocusInputOnOptionClick(false);
    t.changeHandlers.first(false);
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['preserve case toggle']![2]),
    );
  });

  test('enable disable and value', () {
    final ri.ReplaceInput r = mk();
    r.setEnabled(true);
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['enable disable and value']![0]),
    );
    calls.clear();
    r.setEnabled(false);
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['enable disable and value']![1]),
    );
    calls.clear();
    r.setValue('abc');
    expect(
      <Object?>['val', r.getValue()],
      equals(expected['enable disable and value']![2]),
    );
    r.select();
    r.focus();
    r.onSearchSubmit();
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['enable disable and value']![3]),
    );
  });

  test('preserve case access and highlight', () {
    final ri.ReplaceInput r = mk();
    r.setPreserveCase(true);
    expect(
      <Object?>['val', r.getPreserveCase().toString()],
      equals(expected['preserve case access and highlight']![0]),
    );
    r.focusOnPreserve();
    r.highlightFindOptions();
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['preserve case access and highlight']![1]),
    );
    expect(
      <Object?>['val', r.domNode.classNames
          .where((String c) => c.startsWith('highlight-')).join(',')],
      equals(expected['preserve case access and highlight']![2]),
    );
    r.highlightFindOptions();
    expect(
      <Object?>['val', r.domNode.classNames
          .where((String c) => c.startsWith('highlight-')).join(',')],
      equals(expected['preserve case access and highlight']![3]),
    );
  });

  test('messages width and clear', () {
    final ri.ReplaceInput r = mk();
    r.validate();
    r.showMessage(<String, Object?>{'type': 0, 'content': 'x'});
    r.clearMessage();
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['messages width and clear']![0]),
    );
    calls.clear();
    r.width = 320;
    expect(
      <Object?>['val', r.domNode.style['width']],
      equals(expected['messages width and clear']![1]),
    );
    calls.clear();
    r.clear();
    expect(
      <Object?>['vals', jsonEncode(strings())],
      equals(expected['messages width and clear']![2]),
    );
  });

  test('event forwarding', () {
    final ri.ReplaceInput r = mk();
    final ri.ReplaceInputElement input = r.inputBox.inputElement;
    input.listeners['keydown']!.first(<String, Object?>{'keyCode': 1});
    input.listeners['keyup']!.first(<String, Object?>{'keyCode': 2});
    input.listeners['input']!.first(<String, Object?>{});
    input.listeners['mousedown']!.first(<String, Object?>{});
    int keydowns = 0, keyups = 0, inputs = 0, mousedowns = 0, preserves = 0;
    r.onKeyDown((Object e) => keydowns++);
    r.onKeyUp((Object e) => keyups++);
    r.onInput((Object? e) => inputs++);
    r.onMouseDown((Object e) => mousedowns++);
    r.onPreserveCaseKeyDown((Object e) => preserves++);
    (r.preserveCase as _Toggle).keyHandlers.first(<String, Object?>{'keyCode': 3});
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          keydowns, keyups, inputs, mousedowns, preserves,
        ].map((Object? v) => v.toString()).toList())],
      ],
      equals(expected['event forwarding']),
    );
  });
}
