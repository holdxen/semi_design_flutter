// 1:1 replay of toggleHighContrast.ts.
// Truth: tool/ts2dart/_batch495_truth.cjs -> batch495_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/standalone/browser/toggle_high_contrast/toggle_high_contrast.dart'
    show ToggleHighContrast;
import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;
import '../lib/src/monaco/platform/theme/common/theme.dart' show ColorScheme;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch495_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Theme {
  _Theme(this.type, this.themeName);

  final ColorScheme type;
  final String themeName;
}

class _ThemeService {
  _ThemeService(this.type, this.themeName);

  ColorScheme type;
  String themeName;
  final List<String> calls = <String>[];

  _Theme getColorTheme() => _Theme(type, themeName);

  void setTheme(String name) => calls.add(name);
}

class _Accessor implements ServicesAccessor {
  _Accessor(this.service);

  final Object service;

  @override
  Object? get(Object id) => service;
}

List<String> _scenario(List<List<Object>> states) {
  final ColorScheme firstType = states[0][0] as ColorScheme;
  final _ThemeService service =
      _ThemeService(firstType, states[0][1] as String);
  final ToggleHighContrast action = ToggleHighContrast();
  for (final List<Object> state in states) {
    service.type = state[0] as ColorScheme;
    action.run(_Accessor(service), Object(), null);
  }
  return service.calls;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      (raw as List<dynamic>)[0] as String: raw[1],
  };

  void check(String name, List<List<Object>> states) {
    expect(_scenario(states), expected[name], reason: name);
  }

  test('ToggleHighContrast matches real TS truth', () {
    check('darkToggle', <List<Object>>[
      <Object>[ColorScheme.dark, 'vs-dark'],
    ]);
    check('lightToggle', <List<Object>>[
      <Object>[ColorScheme.light, 'vs'],
    ]);
    check('hcDarkNoOriginal', <List<Object>>[
      <Object>[ColorScheme.highContrastDark, 'hc-black'],
    ]);
    check('hcLightNoOriginal', <List<Object>>[
      <Object>[ColorScheme.highContrastLight, 'hc-light'],
    ]);
    check('hcDarkWithOriginal', <List<Object>>[
      <Object>[ColorScheme.dark, 'custom'],
      <Object>[ColorScheme.highContrastDark, 'hc-black'],
    ]);
  });
}
