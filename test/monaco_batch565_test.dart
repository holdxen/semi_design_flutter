// 1:1 replay of editor/contrib/color_picker/browser/hover_color_picker/hoverColorPickerContribution.ts.
// Truth: tool/ts2dart/_batch565_truth.cjs -> batch565_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/editor/contrib/color_picker/browser/hover_color_picker/hover_color_picker_contribution.dart'
    as contribution;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch565_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Range {
  _Range(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn);
  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;
}

class _Target {
  _Target(this.range);
  final _Range? range;
}

class _Mouse {
  _Mouse(this.target, this.onDecorator);
  final _Target target;
  final bool onDecorator;
}

class _Hover {
  _Hover(this.events, {this.visible = false});
  final List<Object?> events;
  final bool visible;
  bool get isColorPickerVisible => visible;
  void showContentHover(Object range, int mode, int source, bool focus) {
    final dynamic r = range;
    events.add(<Object?>[
      'show',
      r.startLineNumber,
      r.startColumn,
      r.endLineNumber,
      r.endColumn,
      mode,
      source,
      focus,
    ]);
  }
}

class _Editor {
  _Editor(this.events, this.option, this.controller);
  final List<Object?> events;
  final String option;
  final Object? controller;
  final Emitter<Object> down = Emitter<Object>();
  Object get onMouseDown => down.event;
  Object getOption(int id) => option;
  Object? getContribution(String id) => controller;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('constants match real TS truth', () {
    expect(<Object?>[
      contribution.HoverColorPickerContribution.ID,
      contribution.HoverColorPickerContribution.RECOMPUTE_TIME
    ], expected['constants']);
  });

  final Map<String, _Editor Function(List<Object?>)> builders =
      <String, _Editor Function(List<Object?>)>{
    'disabled': (List<Object?> e) => _Editor(e, 'hover', _Hover(e)),
    'notDecorator': (List<Object?> e) => _Editor(e, 'click', _Hover(e)),
    'noController': (List<Object?> e) => _Editor(e, 'click', null),
    'visible': (List<Object?> e) =>
        _Editor(e, 'click', _Hover(e, visible: true)),
    'noRange': (List<Object?> e) =>
        _Editor(e, 'clickAndHover', _Hover(e)),
    'valid': (List<Object?> e) => _Editor(e, 'click', _Hover(e)),
  };

  for (final String name in builders.keys) {
    test('$name matches real TS truth', () {
      final List<Object?> events = <Object?>[];
      final _Editor editor = builders[name]!(events);
      final bool onDecorator = name != 'notDecorator';
      _Mouse mouse = _Mouse(
          _Target(name == 'noRange' ? null : _Range(2, 3, 2, 5)), onDecorator);
      contribution.isOnColorDecoratorForContribution = (Object e) =>
          (e as _Mouse).onDecorator;
      final contribution.HoverColorPickerContribution c =
          contribution.HoverColorPickerContribution(editor);
      (editor.down as dynamic).fire(mouse);
      expect(events, expected[name], reason: name);
      c.dispose();
    });
  }
}
