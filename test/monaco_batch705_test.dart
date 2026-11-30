// 1:1 replay of quickInputBox.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/platform/quickinput/browser/quick_input_box.dart'
    as qb;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch705_truth.json').readAsStringSync())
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

class _FindInput implements qb.QuickInputFindInput {
  _FindInput(this.calls)
      : inputElement = qb.QuickInputElement('input'),
        element = qb.QuickInputElement('inputBox');
  final List<Object?> calls;
  @override
  final qb.QuickInputElement inputElement;
  @override
  final qb.QuickInputElement element;
  @override
  Map<String, Object?> options = <String, Object?>{};
  String _value = '';
  @override
  Function get onKeyDown => () => Object();
  @override
  Function get onMouseDown => () => Object();
  @override
  @override
  IDisposable onDidChange(void Function(String) handler) => _D();
  @override
  String getValue() => _value;
  @override
  void setValue(String value) {
    _value = value;
    calls.add('setValue,$value');
  }
  @override
  void select(Object? range) {
    if (range == null) {
      calls.add('select,null');
    } else {
      final Map<String, Object?> r = range as Map<String, Object?>;
      calls.add('select,${r['start']}:${r['end']}');
    }
  }
  @override
  Object? getSelection() => null;
  @override
  bool isSelectionAtEnd() => true;
  @override
  void clearMessage() => calls.add('clearMessage');
  @override
  void showMessage(Map<String, Object?> message) =>
      calls.add('showMessage,${jsonEncode(message)}');
  @override
  void setAdditionalToggles(List<Object?>? toggles) =>
      calls.add('setAdditionalToggles,${(toggles ?? <Object?>[]).length}');
  @override
  void setActions(List<Object?>? actions, Object? actionViewItemProvider) =>
      calls.add('setActions,${(actions ?? <Object?>[]).length},'
          '${actionViewItemProvider != null}');
  @override
  void focus() => calls.add('focus');
  @override
  bool hasFocus() => true;
  @override
  void layout() => calls.add('layout');
  @override
  Object stylesForType(int type) => 'style:$type';
  @override
  void dispose() {}
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<Object?> calls;
  setUp(() {
    calls = <Object?>[];
    qb.quickInputCreateElement = (String selector) =>
        qb.QuickInputElement(selector);
    qb.quickInputAppend = (parent, child) => parent.child = child;
    qb.quickInputToggleActionViewItemProvider = (Object styles) => 'provider';
    qb.createQuickInputFindInput = (container, unknown, options) {
      final _FindInput f = _FindInput(calls);
      f.options = options;
      return f;
    };
  });

  qb.QuickInputBox mk() => qb.QuickInputBox(
      qb.QuickInputElement('parent'), <String, Object?>{}, <String, Object?>{});

  test('constructor', () {
    final qb.QuickInputBox box = mk();
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          box.container.className,
          box.findInput.options['label'],
          box.findInput.options['hideHoverOnValueChange'],
          box.findInput.options['actionViewItemProvider'],
        ].map((Object? v) => v.toString()).toList())],
      ],
      equals(expected['constructor']),
    );
  });

  test('value and selection', () {
    final qb.QuickInputBox box = mk();
    box.value = 'hello';
    box.select(<String, Object?>{'start': 1, 'end': 3});
    expect(
      <Object?>[
        <Object?>['val', box.value],
        <Object?>['val', (box.getSelection() == null).toString()],
        <Object?>['val', box.isSelectionAtEnd().toString()],
        <Object?>['vals', jsonEncode(calls.map((Object? c) => c.toString()).toList())],
      ],
      equals(expected['value and selection']),
    );
  });

  test('placeholder and password', () {
    final qb.QuickInputBox box = mk();
    box.placeholder = 'find';
    box.password = true;
    expect(
      <Object?>[
        <Object?>['val', box.placeholder],
        <Object?>['val', box.password.toString()],
      ],
      equals(expected['placeholder and password']!.sublist(0, 2)),
    );
    expect(
      <Object?>['val', box.password.toString()],
      equals(expected['placeholder and password']![1]),
    );
    box.password = false;
    expect(
      <Object?>['val', box.password.toString()],
      equals(expected['placeholder and password']![2]),
    );
  });

  test('enabled aria and list focus mode', () {
    final qb.QuickInputBox box = mk();
    box.enabled = false;
    box.ariaLabel = 'label';
    expect(
      <Object?>['val', box.ariaLabel],
      equals(expected['enabled aria and list focus mode']![0]),
    );
    box.setAttribute('data-x', '1');
    box.removeAttribute('data-x');
    box.setListFocusMode(true);
    expect(
      <Object?>['vals', jsonEncode(box.findInput.inputElement.attributes.keys
          .toList()..sort())],
      equals(expected['enabled aria and list focus mode']![1]),
    );
    calls.clear();
    box.setListFocusMode(true);
    expect(
      <Object?>['val', calls.length.toString()],
      equals(expected['enabled aria and list focus mode']![2]),
    );
    box.setListFocusMode(false);
    expect(
      <Object?>['vals', jsonEncode(box.findInput.inputElement.attributes.keys
          .toList()..sort())],
      equals(expected['enabled aria and list focus mode']![3]),
    );
  });

  test('decoration and layout', () {
    final qb.QuickInputBox box = mk();
    for (final int s in <int>[0, 1, 2, 3]) box.showDecoration(s);
    expect(
      <Object?>['vals', jsonEncode(calls.map((Object? c) => c.toString()).toList())],
      equals(expected['decoration and layout']![0]),
    );
    calls.clear();
    expect(
      <Object?>['val', box.stylesForType(1).toString()],
      equals(expected['decoration and layout']![1]),
    );
    box.setFocus();
    box.layout();
    box.setHeight(42);
    box.setHeight(null);
    expect(
      <Object?>['vals', jsonEncode(calls.map((Object? c) => c.toString()).toList())],
      equals(expected['decoration and layout']![2]),
    );
    expect(
      <Object?>['val', box.findInput.element.style['height'] ?? ''],
      equals(expected['decoration and layout']![3]),
    );
  });

  test('toggles and actions', () {
    final qb.QuickInputBox box = mk();
    box.toggles = <Object?>['a', 'b'];
    box.actions = <Object?>['x'];
    box.setActions(<Object?>['x', 'y'], 'provider');
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(calls.map((Object? c) => c.toString()).toList())],
      ],
      equals(expected['toggles and actions']),
    );
  });
}
