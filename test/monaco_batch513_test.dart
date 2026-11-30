// 1:1 replay of colorPickerWidget.ts.
// Truth: tool/ts2dart/_batch513_truth.cjs -> batch513_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/dom.dart' as dom show DomElement, document;
import '../lib/src/monaco/base/common/color.dart' show Color;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_model.dart'
    show ColorPickerModel, IColorPresentation;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_widget.dart'
    show ColorPickerWidget;
import '../lib/src/monaco/platform/theme/common/theme_service.dart'
    show IThemeServiceType;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch513_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Disposable implements IDisposable {
  @override
  void dispose() {}
}

class _Header extends _Disposable {
  _Header(this.node, this.model, this.theme, this.type);
  final Object node;
  final Object model;
  final Object theme;
  final String type;
}

class _Body extends _Disposable {
  _Body(this.node, this.model, this.ratio, this.type);
  final Object node;
  final Object model;
  final double ratio;
  final String type;
  int layouts = 0;
  void layout() => layouts++;
}

class _Theme implements IThemeServiceType {
  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.memberName.toString().contains('Brand')) return null;
    return super.noSuchMethod(inv);
  }
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('ColorPickerWidget matches real TS truth', () {
    final dom.DomElement container = dom.document.createElement('div');
    final ColorPickerWidget widget = ColorPickerWidget(
      container,
      ColorPickerModel(Color.red, <IColorPresentation>[], 0),
      1,
      _Theme(),
      'hover',
      (Object node, Object model, Object theme, String type) =>
          _Header(node, model, theme, type),
      (Object node, Object model, double ratio, String type) =>
          _Body(node, model, ratio, type),
    );
    final Map<String, Object?> initial = expected['initial'] as Map<String, Object?>;
    expect(widget.getId(), initial['id'], reason: 'id');
    expect('.${widget.domNode.className}', initial['selector'], reason: 'selector');
    expect((container.childNodes.single as dynamic).className,
        (initial['containerChild'] as String).substring(1),
        reason: 'containerChild');
    expect((widget.header as dynamic).type, initial['header'], reason: 'header');
    expect(((widget.body as dynamic).node as dom.DomElement).className,
        (initial['bodyNode'] as String).substring(1),
        reason: 'bodyNode');

    widget.layout();
    expect((widget.body as dynamic).layouts, expected['layout'], reason: 'layout');
    widget.dispose();
  });
}
