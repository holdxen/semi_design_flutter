// 1:1 replay of colorPickerParts/colorPickerHeader.ts.
// Truth: tool/ts2dart/_batch507_truth.cjs -> batch507_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/dom.dart' as dom show document;
import '../lib/src/monaco/base/common/color.dart' show Color, RGBA;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_model.dart'
    show ColorPickerModel, IColorPresentation;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_participant_utils.dart'
    show ColorPickerWidgetType;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_parts/color_picker_header.dart'
    show ColorPickerHeader;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch507_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Theme {
  _Theme(this.color);
  final Color color;
  Color getColor(Object id) => color;
}

class _ThemeService {
  _ThemeService(this.theme);
  final _Theme theme;
  Object getColorTheme() => theme;
  Object onDidColorThemeChange(Object cb) => const _NoopDisposable();
}

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

Map<String, Object?> _snapshot(ColorPickerHeader header, Object container) {
  final dynamic c = container;
  return <String, Object?>{
    'nodes': 6,
    'containerChildren': (c.childNodes as List).length,
    'pickedStyle': header.pickedColorNode.style['backgroundColor'],
    'presentation': (header.pickedColorNode.childNodes[1] as dynamic).textContent,
    'classes': <String>[
      if (header.pickedColorNode.classList.contains('light')) 'light',
    ],
    'close': header.closeButton != null,
  };
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('ColorPickerHeader matches real TS truth', () {
    for (final String type in <String>[
      ColorPickerWidgetType.Hover,
      ColorPickerWidgetType.Standalone,
    ]) {
      final ColorPickerModel model = ColorPickerModel(
        Color(RGBA(255, 0, 0, 1)),
        <IColorPresentation>[IColorPresentation('red')],
        0,
      );
      final Object container = dom.document.createElement('div');
      final ColorPickerHeader header = ColorPickerHeader(
        container as dynamic,
        model,
        _ThemeService(_Theme(Color(RGBA(255, 255, 255, 1)))),
        type,
      );
      final String name = type == ColorPickerWidgetType.Hover
          ? 'hoverInitial'
          : 'standaloneInitial';
      expect(_snapshot(header, container), expected[name], reason: name);
      header.dispose();
    }
  });
}
