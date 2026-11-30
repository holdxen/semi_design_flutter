// 1:1 replay of colorPickerParts/colorPickerBody.ts.
// Truth: tool/ts2dart/_batch511_truth.cjs -> batch511_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/dom.dart' as dom
    show DomElement, document;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/base/common/color.dart' show Color;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_model.dart'
    show ColorPickerModel, IColorPresentation;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_participant_utils.dart'
    show ColorPickerWidgetType;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_parts/color_picker_body.dart'
    show ColorPickerBody;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_parts/color_picker_saturation_box.dart'
    show
        ISaturationCanvas,
        ISaturationContext,
        ISaturationGradient,
        ISaturationNode,
        ISaturationPointerMonitor,
        SaturationBoxDomEnvironment;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch512_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Noop implements IDisposable {
  const _Noop();
  @override
  void dispose() {}
}

class _Node implements ISaturationNode {
  _Node(this.element);
  final dom.DomElement element;
  @override
  String get className => element.className;
  @override
  set className(String value) => element.className = value;
  @override
  Map<String, String> get style => element.style;
  @override
  int get offsetWidth => 200;
  @override
  int get offsetHeight => 200;
  @override
  List<ISaturationNode> get children => <ISaturationNode>[];
  @override
  ISaturationNode appendChild(ISaturationNode child) => child;
  @override
  IDisposable addListener(String type, void Function(Object event) listener) =>
      const _Noop();
}

class _Gradient implements ISaturationGradient {
  @override
  void addColorStop(double offset, String color) {}
}

class _Context implements ISaturationContext {
  @override
  ISaturationGradient createLinearGradient(int x0, int y0, int x1, int y1) =>
      _Gradient();
  @override
  void rect(int x, int y, int width, int height) {}
  @override
  set fillStyle(Object value) {}
  @override
  void fill() {}
}

class _Canvas extends _Node implements ISaturationCanvas {
  _Canvas() : super(dom.document.createElement('canvas'));
  @override
  int width = 200;
  @override
  int height = 200;
  @override
  ISaturationContext getContext(String kind) => _Context();
}

class _Monitor implements ISaturationPointerMonitor {
  @override
  bool isMonitoring() => false;
  @override
  void startMonitoring(ISaturationNode initialElement, int pointerId, int buttons,
      void Function(Object event) cb, [void Function(Object? event)? stop]) {}
  @override
  void stopMonitoring(bool invokeStopCallback) {}
}

SaturationBoxDomEnvironment _environment() => SaturationBoxDomEnvironment(
      createNode: (String description) =>
          _Node(dom.document.createElement('div')),
      createCanvas: () => _Canvas(),
      getDomNodePagePosition: (ISaturationNode node) =>
          (left: 0.0, top: 0.0),
      getOwnerDocument: (ISaturationNode node) => node,
    );

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('ColorPickerBody matches real TS truth', () {
    final ColorPickerModel model = ColorPickerModel(
      Color.red,
      <IColorPresentation>[IColorPresentation('x')],
      0,
    );
    final dom.DomElement container = dom.document.createElement('div');
    final ColorPickerBody body = ColorPickerBody(
      container,
      model,
      1,
      ColorPickerWidgetType.Hover,
      _environment(),
      _Monitor(),
    );
    final Map<String, Object?> initial =
        (expected['initial'] as Map<String, Object?>);
    expect('.' + body.domNode.className, initial['domNode']);
    expect(body.enterButton, isNull, reason: 'insert');

    body.onDidSaturationValueChange(<String, double>{'s': 0.5, 'v': 0.75});
    expect(model.color.toString(),
        (expected['saturation'] as Map<String, Object?>)['color'],
        reason: 'saturation');
    body.onDidHueChange(0.25);
    expect(model.color.toString(),
        (expected['hue'] as Map<String, Object?>)['color'],
        reason: 'hue');

    body.layout();
    body.dispose();

    final ColorPickerBody standalone = ColorPickerBody(
      dom.document.createElement('div'),
      model,
      1,
      ColorPickerWidgetType.Standalone,
      _environment(),
      _Monitor(),
    );
    expect(standalone.enterButton != null,
        (expected['standalone'] as Map<String, Object?>)['insert'],
        reason: 'standalone');
    standalone.dispose();
  });
}
