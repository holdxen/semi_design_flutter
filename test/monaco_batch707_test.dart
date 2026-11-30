// 1:1 replay of defaultStyles.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/platform/theme/browser/default_styles.dart'
    as ds;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch707_truth.json').readAsStringSync())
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

void main() {
  final Map<String, List<Object?>> expected = _cases();
  setUp(() {
    ds.defaultStylesAsCssVariable = (String id) => id;
    ds.defaultStylesAsCssVariableWithDefault =
        (String id, String def) => '$id,$def';
  });

  void expectMaps(List<Map<String, Object?>> actual, List<Object?> truth) {
    final List<Object?> decoded = actual
        .map((Map<String, Object?> m) => <Object?>[
              'json',
              jsonEncode(<String, Object?>{
                for (final MapEntry<String, Object?> e in m.entries)
                  if (e.value != null) e.key: e.value,
              }),
            ])
        .toList();
    expect(decoded, equals(truth));
  }

  test('defaults', () {
    expectMaps(
      <Map<String, Object?>>[
        ds.defaultKeybindingLabelStyles,
        ds.defaultButtonStyles,
        ds.defaultProgressBarStyles,
        ds.defaultToggleStyles,
        ds.defaultRadioStyles,
        ds.defaultCheckboxStyles,
        ds.defaultDialogStyles,
        ds.defaultInputBoxStyles,
        ds.defaultFindWidgetStyles,
        ds.defaultCountBadgeStyles,
        ds.defaultBreadcrumbsWidgetStyles,
        ds.defaultListStyles,
        ds.defaultSelectBoxStyles,
        ds.defaultMenuStyles,
      ],
      expected['defaults']!,
    );
  });

  test('overrides', () {
    expectMaps(
      <Map<String, Object?>>[
        ds.getKeybindingLabelStyles(<String, Object?>{'buttonForeground': 'custom'}),
        ds.getButtonStyles(<String, Object?>{'buttonForeground': 'custom'}),
        ds.getProgressBarStyles(<String, Object?>{'inputBackground': 'custom'}),
        ds.getToggleStyles(
            <String, Object?>{'inputActiveOptionBackground': 'custom'}),
        ds.getDialogStyle(<String, Object?>{'inputBackground': 'custom'}),
        ds.getInputBoxStyle(<String, Object?>{'inputBackground': 'custom'}),
        ds.getCountBadgeStyle(<String, Object?>{'badgeBackground': 'custom'}),
        ds.getBreadcrumbsWidgetStyles(
            <String, Object?>{'breadcrumbs.background': 'custom'}),
        ds.getListStyles(<String, Object?>{'list.focusBackground': 'custom'}),
        ds.getSelectBoxStyles(<String, Object?>{'selectBackground': 'custom'}),
        ds.getMenuStyles(<String, Object?>{'menu.background': 'custom'}),
      ],
      expected['overrides']!,
    );
  });

  test('undefined override keeps default', () {
    expectMaps(
      <Map<String, Object?>>[
        ds.getButtonStyles(<String, Object?>{'buttonForeground': null}),
      ],
      expected['undefined override keeps default']!,
    );
  });
}
