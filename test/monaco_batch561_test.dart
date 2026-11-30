// 1:1 replay of editor/contrib/color_picker/browser/standalone_color_picker/standaloneColorPickerController.ts.
// Truth: tool/ts2dart/_batch561_truth.cjs -> batch561_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/platform/contextkey/common/contextkey.dart'
    show IContextKey;
import '../lib/src/monaco/editor/contrib/color_picker/browser/standalone_color_picker/standalone_color_picker_controller.dart'
    show
        StandaloneColorPickerController,
        StandaloneColorPickerWidget;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch561_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Key implements IContextKey<bool> {
  _Key(this.name, this.value, this.events);
  final String name;
  bool value;
  final List<Object?> events;
  @override
  void set(bool v) {
    value = v;
    events.add('$name:$v');
  }

  @override
  void reset() => set(false);
  @override
  bool? get_() => value;
}

class _Widget implements StandaloneColorPickerWidget {
  _Widget(this.events);
  final List<Object?> events;
  @override
  void focus() => events.add('widgetFocus');
  @override
  void hide() => events.add('widgetHide');
  @override
  void updateEditor() => events.add('updateEditor');
}

class _Editor {
  _Editor(this.events, {bool hasModel = true}) : _hasModel = hasModel;
  final List<Object?> events;
  final bool _hasModel;
  bool hasModel() => _hasModel;
  StandaloneColorPickerController? controller;
  Object? getContribution(String id) => id == StandaloneColorPickerController.ID
      ? controller
      : null;
  void focus() => events.add('editorFocus');
}

class _Inst {
  _Inst(this.events);
  final List<Object?> events;
  Object createInstance(Object type, Object editor, Object visible, Object focused) {
    events.add('createWidget');
    return _Widget(events);
  }
}

({StandaloneColorPickerController controller, _Key visible, _Key focused}) _mk(
  List<Object?> events,
  bool visible,
  bool focused, {
  bool hasModel = true,
}) {
  final _Key v = _Key('visible', visible, events);
  final _Key f = _Key('focused', focused, events);
  final _Editor editor = _Editor(events, hasModel: hasModel);
  final StandaloneColorPickerController controller =
      StandaloneColorPickerController(editor, const <String, Object>{},
          _Inst(events), v, f);
  editor.controller = controller;
  return (controller: controller, visible: v, focused: f);
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('noModel matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final c = _mk(events, false, false, hasModel: false);
    c.controller.showOrFocus();
    expect(events, expected['noModel']);
  });

  test('create matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final c = _mk(events, false, false);
    c.controller.showOrFocus();
    expect(events, expected['create']);
  });

  test('focusExisting matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final c = _mk(events, false, false);
    c.controller.showOrFocus();
    c.visible.set(true);
    events.clear();
    c.controller.showOrFocus();
    expect(events, expected['focusExisting']);
  });

  test('nothing matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final c = _mk(events, true, true);
    c.controller.showOrFocus();
    expect(events, expected['nothing']);
  });

  test('hide matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final c = _mk(events, true, true);
    // Recreate widget so hide has something to hide.
    c.visible.set(false);
    c.controller.showOrFocus();
    c.visible.set(true);
    events.clear();
    c.controller.hide();
    expect(events, expected['hide']);
  });

  test('insert matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final c = _mk(events, false, false);
    c.controller.showOrFocus();
    events.clear();
    c.controller.insertColor();
    expect(events, expected['insert']);
  });

  test('get matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final _Editor editor = _Editor(events);
    final StandaloneColorPickerController controller =
        StandaloneColorPickerController(editor, const <String, Object>{},
            _Inst(events), _Key('visible', true, events),
            _Key('focused', true, events));
    editor.controller = controller;
    expect(identical(StandaloneColorPickerController.get(editor), controller),
        expected['get']);
  });
}
