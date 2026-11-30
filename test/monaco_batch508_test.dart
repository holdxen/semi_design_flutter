// 1:1 replay of colorPickerParts/colorPickerStrip.ts.
// Truth: tool/ts2dart/_batch508_truth.cjs -> batch508_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/dom.dart' as dom show DomElement, document;
import '../lib/src/monaco/base/common/color.dart' show Color, RGBA;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_model.dart'
    show ColorPickerModel, IColorPresentation;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_participant_utils.dart'
    show ColorPickerWidgetType;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_parts/color_picker_strip.dart'
    show HueStrip, OpacityStrip, Strip;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch508_truth.json').readAsStringSync())
        as Map<String, dynamic>);

Map<String, Object?> _snapshot(Strip strip) {
  final Map<String, Object?> result = <String, Object?>{
    'nodeClasses': strip.domNode.classList.toList(),
    'sliderTop': strip.slider.style['top'],
  };
  final String? overlay = strip.overlay.style['background'];
  if (overlay != null) result['overlay'] = overlay;
  return result;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  void check(String name, Strip Function(dom.DomElement, ColorPickerModel, String) ctor,
      Color color, String type) {
    final dom.DomElement container = dom.document.createElement('div');
    final ColorPickerModel model = ColorPickerModel(
      color,
      <IColorPresentation>[IColorPresentation('x')],
      0,
    );
    final Strip strip = ctor(container, model, type);
    final List<double> changes = <double>[];
    strip.onDidChange((double value) => changes.add(value));

    final Map<String, Object?> initial = _snapshot(strip)..['changes'] = <double>[]..['events'] = <String>[];
    expect(initial, expected['$name' + 'Init'], reason: name);

    strip.onDidChangeTop(50);
    final Map<String, Object?> after = _snapshot(strip)
      ..['changes'] = changes
      ..['events'] = <String>[];
    expect(after, expected['$name' + 'Top'],
        reason: '$name Top');
    strip.dispose();
  }

  test('ColorPickerStrip matches real TS truth', () {
    check('OpacityStriphover', OpacityStrip.new,
        Color(RGBA(255, 0, 0, 0.5)), ColorPickerWidgetType.Hover);
    check('HueStripstandalone', HueStrip.new,
        Color(RGBA(255, 0, 0, 1)), ColorPickerWidgetType.Standalone);
  });
}
