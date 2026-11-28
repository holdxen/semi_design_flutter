// 1:1 replay of radio.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/event.dart' show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/base/browser/ui/radio/radio.dart'
    as rd;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch715_truth.json').readAsStringSync())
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

class _Button implements rd.RadioButton {
  _Button(this.calls, this.element);
  final List<Object?> calls;
  @override
  final rd.RadioElement element;
  @override
  bool enabled = true;
  final List<void Function()> clicks = <void Function()>[];
  @override
  Event<void> get onDidClick => (dynamic handler, [dynamic a, dynamic b]) {
        clicks.add(handler as void Function());
        return _D();
      };
  @override
  void focus() => calls.add('button.focus');
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<Object?> calls;
  setUp(() {
    calls = <Object?>[];
    rd.radioCreateElement = (String cls) {
      final String clean = cls.replaceFirst('.', '');
      calls.add('\$,$clean');
      final rd.RadioElement e = rd.RadioElement(clean);
      e.classes.add(clean);
      return e;
    };
    rd.createRadioButton = (rd.RadioElement container, Map<String, Object?> opts) {
      calls.add('button,${opts['title'] ?? ''},${opts['hoverDelegate'] != null}');
      final rd.RadioElement element = rd.RadioElement('button');
      element.classes.add('button');
      container.appendChild(element);
      return _Button(calls, element);
    };
    rd.radioStopPropagation = (Object event) => calls.add('stop');
    rd.radioCreateInstantHoverDelegate = () => 'hoverDelegate';
    rd.radioAsCssVariable = (String id) => 'var($id)';
  });

  List<rd.RadioOptionItem> mkItems() => <rd.RadioOptionItem>[
        const rd.RadioOptionItem(text: 'a', tooltip: 'A', isActive: true),
        const rd.RadioOptionItem(text: 'b', disabled: true),
        const rd.RadioOptionItem(text: 'c', startsRow: true),
      ];

  List<Object?> strings() => calls.map((Object? c) => c.toString()).toList();

  test('constructor', () {
    final rd.Radio r = rd.Radio(rd.RadioOptions(items: mkItems()));
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          r.domNode.cls,
          (r.domNode.classes.toList()..sort()).join(','),
          r.domNode.attributes['role'],
          r.optionElements.length,
          calls.where((Object? c) => c.toString().startsWith('\$')).length,
        ].map((Object? v) => v.toString()).toList())],
      ],
      equals(expected['constructor']),
    );
  });

  test('segmented', () {
    final rd.Radio r = rd.Radio(
        rd.RadioOptions(items: mkItems(), className: 'segmented'));
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          r.domNode.containsClass('segmented'),
          r.domNode.containsClass('multi-row'),
          r.domNode.children.length,
        ].map((Object? v) => v.toString()).toList())],
      ],
      equals(expected['segmented']),
    );
  });

  test('setItems', () {
    final rd.Radio r = rd.Radio(rd.RadioOptions(items: mkItems()));
    calls.clear();
    r.setItems(<rd.RadioOptionItem>[
      const rd.RadioOptionItem(text: 'x'),
      const rd.RadioOptionItem(text: 'y', isActive: true),
    ]);
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(strings())],
        <Object?>['vals', jsonEncode(r.optionElements
            .map((rd.RadioElement e) => e.cls).toList())],
      ],
      equals(expected['setItems']),
    );
  });

  test('selection', () {
    final rd.Radio r = rd.Radio(rd.RadioOptions(items: mkItems()));
    final List<int> selected = <int>[], activated = <int>[];
    r.onDidSelect((int i) => selected.add(i));
    r.onDidActivate((int i) => activated.add(i));
    calls.clear();
    final rd.RadioElement first = r.optionElements.first;
    first.listeners['keydown']!.first(<String, Object?>{'keyCode': 17});
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          selected.join(','),
          activated.join(','),
          calls.where((Object? c) => c.toString() == 'stop').length,
        ].map((Object? v) => v.toString()).toList())],
      ],
      equals(expected['selection']),
    );
  });
}
