// 1:1 replay of selectBox.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/event.dart' show Event;
import 'package:semi_design_flutter/src/monaco/base/browser/ui/contextview/contextview.dart'
    show IContextViewProvider;
import 'package:semi_design_flutter/src/monaco/base/browser/ui/select_box/select_box.dart'
    as sb;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show Disposable;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch699_truth.json').readAsStringSync())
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

String _normVal(Object? v) {
  if (v == null) return '';
  if (v is Map) {
    final List<String> keys = v.keys.map((Object? k) => k.toString()).toList()
      ..sort();
    return '@obj|' + keys.map((String k) => '$k,${_normVal(v[k])}').join('|');
  }
  return v.toString();
}

class _Ctx implements IContextViewProvider {
  @override
  dynamic noSuchMethod(Invocation inv) => null;
}

class _Styles implements sb.ISelectBoxStyles {
  @override
  String? get selectBackground => '#fff';
  @override
  String? get selectListBackground => null;
  @override
  String? get selectForeground => '#000';
  @override
  String? get decoratorRightForeground => null;
  @override
  String? get selectBorder => '#ccc';
  @override
  String? get selectListBorder => null;
  @override
  String? get focusBorder => null;
}

class _Delegate implements sb.ISelectBoxDelegate {
  _Delegate(this.kind, this.calls);
  final String kind;
  final List<Object?> calls;
  @override
  Event<sb.ISelectData> get onDidSelect =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
          Disposable.none;
  @override
  void setOptions(List<sb.ISelectOptionItem> options, [int? selected]) =>
      calls.add(<Object?>['setOptions', options.length, selected]);
  @override
  void select(int index) => calls.add(<Object?>['select', index]);
  @override
  void setAriaLabel(String label) =>
      calls.add(<Object?>['setAriaLabel', label]);
  @override
  void focus() => calls.add(<Object?>['focus']);
  @override
  void blur() => calls.add(<Object?>['blur']);
  @override
  void setFocusable(bool focusable) =>
      calls.add(<Object?>['setFocusable', focusable]);
  @override
  void setEnabled(bool enabled) => calls.add(<Object?>['setEnabled', enabled]);
  @override
  void render(Object container) => calls.add(<Object?>['render', container]);
  @override
  void dispose() => calls.add(<Object?>['dispose', kind]);
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  final List<Object?> calls = <Object?>[];
  setUp(() {
    calls.clear();
    sb.selectBoxIsMacintosh = false;
    sb.createSelectBoxDelegate = (
      List<sb.ISelectOptionItem> options,
      int selected,
      IContextViewProvider ctx,
      sb.ISelectBoxStyles styles,
      sb.ISelectBoxOptions? opts,
    ) {
      final String kind = sb.selectBoxIsMacintosh && opts?.useCustomDrawn != true
          ? 'native'
          : 'list';
      calls.add(<Object?>['ctor', kind, 5]);
      return _Delegate(kind, calls);
    };
  });

  test('constants', () {
    expect(
      <Object?>[
        <Object?>['val', _normVal(<String, Object?>{
          'text': sb.SeparatorSelectOption.text,
          'isDisabled': sb.SeparatorSelectOption.isDisabled,
          'isSeparator': sb.SeparatorSelectOption.isSeparator,
        })],
        <Object?>['val', _normVal(sb.unthemedSelectBoxStyles)],
      ],
      equals(expected['constants']),
    );
  });

  test('delegate selection', () {
    final List<sb.ISelectOptionItem> options = <sb.ISelectOptionItem>[
      const sb.ISelectOptionItem(text: 'a'),
      const sb.ISelectOptionItem(text: 'b'),
    ];
    final _Styles styles = _Styles();
    final sb.SelectBox a = sb.SelectBox(options, 1, _Ctx(), styles);
    expect((calls.last as List<Object?>)[1], 'list');
    sb.selectBoxIsMacintosh = true;
    final sb.SelectBox b = sb.SelectBox(options, 0, _Ctx(), styles);
    expect((calls.last as List<Object?>)[1], 'native');
    final sb.SelectBox c = sb.SelectBox(options, 0, _Ctx(), styles,
        const sb.ISelectBoxOptions(useCustomDrawn: true));
    expect((calls.last as List<Object?>)[1], 'list');
    expect(
      <Object?>[
        <Object?>['val', 'list'],
        <Object?>['val', 'native'],
        <Object?>['val', 'list'],
      ],
      equals(expected['delegate selection']),
    );
    a.dispose();
    b.dispose();
    c.dispose();
  });

  test('delegation', () {
    final List<sb.ISelectOptionItem> options = <sb.ISelectOptionItem>[
      const sb.ISelectOptionItem(text: 'a'),
      const sb.ISelectOptionItem(text: 'b'),
    ];
    final sb.SelectBox box = sb.SelectBox(options, 0, _Ctx(), _Styles());
    box.setOptions(<sb.ISelectOptionItem>[
      const sb.ISelectOptionItem(text: 'x'),
      const sb.ISelectOptionItem(text: 'y'),
      const sb.ISelectOptionItem(text: 'z'),
    ], 2);
    box.select(1);
    box.setAriaLabel('label');
    box.focus();
    box.blur();
    box.setFocusable(true);
    box.setEnabled(false);
    box.render('container');
    final String all = jsonEncode(calls);
    box.dispose();
    final String disposed =
        jsonEncode(calls.where((Object? c) => (c as List<Object?>)[0] == 'dispose').toList());
    expect(
      <Object?>[
        <Object?>['vals', all],
        <Object?>['vals', disposed],
      ],
      equals(expected['delegation']),
    );
  });
}
