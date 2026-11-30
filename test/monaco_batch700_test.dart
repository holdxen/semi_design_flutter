// 1:1 replay of selectBoxNative.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/select_box/select_box.dart'
    show
        ISelectBoxOptions,
        ISelectBoxStyles,
        ISelectData,
        ISelectOptionItem;
import 'package:semi_design_flutter/src/monaco/base/browser/ui/select_box/select_box_native.dart'
    as native;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch700_truth.json').readAsStringSync())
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

class _Styles implements ISelectBoxStyles {
  const _Styles();
  @override
  String? get selectBackground => '#111';
  @override
  String? get selectListBackground => null;
  @override
  String? get selectForeground => '#222';
  @override
  String? get decoratorRightForeground => null;
  @override
  String? get selectBorder => '#333';
  @override
  String? get selectListBorder => null;
  @override
  String? get focusBorder => null;
}

class _NewStyles implements ISelectBoxStyles {
  const _NewStyles();
  @override
  String? get selectBackground => '#aaa';
  @override
  String? get selectListBackground => null;
  @override
  String? get selectForeground => '#bbb';
  @override
  String? get decoratorRightForeground => null;
  @override
  String? get selectBorder => '#ccc';
  @override
  String? get selectListBorder => null;
  @override
  String? get focusBorder => null;
}

class _EventTarget {
  _EventTarget(this.value, this.selectedIndex);
  final String value;
  final int selectedIndex;
}

class _ChangeEvent {
  _ChangeEvent(this.target);
  final _EventTarget target;
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  final List<native.NativeSelectElement> created =
      <native.NativeSelectElement>[];
  setUp(() {
    created.clear();
    native.selectBoxNativeCreateElement = (String tag) {
      final native.NativeSelectElement e = native.NativeSelectElement(tag);
      created.add(e);
      return e;
    };
    native.selectBoxNativeAddListener = (node, type, handler) {
      (node.listeners[type] ??= <void Function(dynamic)>[]).add(handler);
    };
  });

  final List<ISelectOptionItem> options = <ISelectOptionItem>[
    const ISelectOptionItem(text: 'a'),
    const ISelectOptionItem(text: 'b'),
    const ISelectOptionItem(text: 'c', isDisabled: true),
    const ISelectOptionItem(text: '─', isSeparator: true),
  ];
  const _Styles styles = _Styles();

  test('constructor', () {
    native.SelectBoxNative(options, 1, styles,
        const ISelectBoxOptions(ariaLabel: 'L', ariaDescription: 'D'));
    final native.NativeSelectElement e = created.single;
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          e.tag,
          e.className,
          e.attributes['aria-label'],
          e.attributes['aria-description'],
          e.options.length,
          e.options.map((native.NativeOptionElement o) =>
              '${o.value}:${o.disabled}').join(','),
        ])],
        <Object?>['val', e.selectedIndex.toString()],
        <Object?>['val', e.title],
      ],
      equals(expected['constructor']),
    );
  });

  test('setOptions dedup', () {
    final native.SelectBoxNative box =
        native.SelectBoxNative(options, 1, styles);
    final native.NativeSelectElement e = created.single;
    final int before = e.options.length;
    box.setOptions(options);
    final List<Object?> actual = <Object?>[
      <Object?>['vals', jsonEncode(<Object?>[before, e.options.length])],
    ];
    box.setOptions(<ISelectOptionItem>[
      const ISelectOptionItem(text: 'x'),
      const ISelectOptionItem(text: 'y'),
    ], 1);
    actual.add(<Object?>['vals', jsonEncode(<Object?>[
      e.options.length,
      e.options.map((native.NativeOptionElement o) => o.value).join(','),
      e.selectedIndex,
    ])]);
    expect(actual, equals(expected['setOptions dedup']));
  });

  test('select clamping', () {
    final native.SelectBoxNative box =
        native.SelectBoxNative(options, 0, styles);
    final native.NativeSelectElement e = created.single;
    final List<Object?> actual = <Object?>[];
    for (final int i in <int>[-5, 3, 99, 1]) {
      box.select(i);
      actual.add(<Object?>['val', '${e.selectedIndex}:${e.title}']);
    }
    expect(actual, equals(expected['select clamping']));
  });

  test('methods and styles', () {
    final native.SelectBoxNative box =
        native.SelectBoxNative(options, 0, styles);
    final native.NativeSelectElement e = created.first;
    box.setAriaLabel('new');
    box.focus();
    box.blur();
    box.setFocusable(true);
    box.setEnabled(false);
    final native.NativeSelectElement container =
        native.NativeSelectElement('div');
    created.add(container);
    box.render(container);
    final List<Object?> actual = <Object?>[
      <Object?>['vals', jsonEncode(<Object?>[
        e.attributes['aria-label'],
        e.focusCount,
        e.blurCount,
        e.tabIndex,
        e.disabled,
        e.style['backgroundColor'],
        e.style['color'],
        e.style['borderColor'],
      ])],
    ];
    box.style(const _NewStyles());
    actual.add(<Object?>['vals', jsonEncode(<Object?>[
      e.style['backgroundColor'],
      e.style['color'],
      e.style['borderColor'],
    ])]);
    expect(actual, equals(expected['methods and styles']));
  });

  test('change event', () {
    final native.SelectBoxNative box =
        native.SelectBoxNative(options, 0, styles);
    final native.NativeSelectElement e = created.single;
    ISelectData? fired;
    box.onDidSelect((ISelectData data) => fired = data);
    e.listeners['change']!.first(_ChangeEvent(_EventTarget('b', 1)));
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          fired!.index,
          fired!.selected,
          e.title,
        ])],
      ],
      equals(expected['change event']),
    );
  });
}
