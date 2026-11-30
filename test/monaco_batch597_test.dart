// 1:1 replay of editor/contrib/color_picker/browser/hover_color_picker/hoverColorPicker.ts.
// Truth: tool/ts2dart/_batch597_truth.cjs -> batch597_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/color_picker/browser/hover_color_picker/hover_color_picker.dart'
    show colorDecorationInjectedTextMarker, isOnColorDecorator;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch597_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Event {
  _Event(this.target);
  final Object? target;
}

class _Target {
  _Target(this.type, this.detail);
  final int type;
  final Object? detail;
}

class _Detail {
  _Detail(this.injectedText);
  final Object? injectedText;
}

class _Injected {
  _Injected(this.options);
  final Object options;
}

class _Options {
  _Options(this.attachedData);
  final Object attachedData;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final Object other = Object();
  final Map<String, _Event> events = <String, _Event>{
    'noTarget': _Event(null),
    'wrongType': _Event(_Target(1,
        _Detail(_Injected(_Options(colorDecorationInjectedTextMarker))))),
    'noInjected': _Event(_Target(6, _Detail(null))),
    'otherMarker': _Event(_Target(6, _Detail(_Injected(_Options(other))))),
    'hit': _Event(_Target(
        6, _Detail(_Injected(_Options(colorDecorationInjectedTextMarker))))),
  };
  for (final MapEntry<String, _Event> entry in events.entries) {
    test('isOnColorDecorator ${entry.key} matches real TS truth', () {
      expect(isOnColorDecorator(entry.value), expected[entry.key]);
    });
  }
}
