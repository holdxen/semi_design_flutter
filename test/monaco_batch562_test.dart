// 1:1 replay of editor/contrib/color_picker/browser/standalone_color_picker/standaloneColorPickerActions.ts.
// Truth: tool/ts2dart/_batch562_truth.cjs -> batch562_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/editor_extensions.dart'
    show ICommandKeybindingsOptions;
import '../lib/src/monaco/editor/contrib/color_picker/browser/standalone_color_picker/standalone_color_picker_actions.dart'
    show
        HideStandaloneColorPicker,
        InsertColorWithStandaloneColorPicker,
        ShowOrFocusStandaloneColorPicker;
import '../lib/src/monaco/platform/contextkey/common/contextkey.dart'
    show IContextKey;
import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServiceIdentifier, ServicesAccessor;
import '../lib/src/monaco/editor/contrib/color_picker/browser/standalone_color_picker/standalone_color_picker_controller.dart'
    show StandaloneColorPickerController;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch562_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Accessor implements ServicesAccessor {
  @override
  Object? get(ServiceIdentifier id) => null;
}

class _Key implements IContextKey<bool> {
  @override
  void set(bool value) {}
  @override
  void reset() {}
  @override
  bool? get_() => false;
}

class _Controller extends StandaloneColorPickerController {
  _Controller(this.events)
      : super(const <String, Object>{}, const <String, Object>{},
            const <String, Object>{}, _Key(), _Key());
  final List<Object?> events;
  @override
  void showOrFocus() => events.add('showOrFocus');
  @override
  void hide() => events.add('hide');
  @override
  void insertColor() => events.add('insertColor');
}

class _Editor {
  _Editor(this.controller);
  final _Controller controller;
  Object getContribution(String id) => controller;
}

Map<String, Object?> _norm(Map<String, Object?> opts) => <String, Object?>{
      'id': opts['id'],
      if (opts['label'] != null)
        'label': opts['label'] is String
            ? opts['label']
            : (opts['label'] as dynamic).value,
      if (opts['title'] != null) 'title': (opts['title'] as Map)['value'],
      if (opts['kbOpts'] != null)
        'primary': (opts['kbOpts'] as ICommandKeybindingsOptions).primary,
      if (opts['kbOpts'] != null)
        'weight': (opts['kbOpts'] as ICommandKeybindingsOptions).weight,
      'precondition': opts['precondition'] != null,
      if (opts['metadata'] != null)
        'description': (opts['metadata'] as dynamic).description.value,
      if (opts['menu'] != null)
        'menu': (opts['menu'] as List<Object?>)
            .map((Object? m) {
              return 'commandPalette';
            })
            .toList(),
    };

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('options match real TS truth', () {
    final ShowOrFocusStandaloneColorPicker show =
        ShowOrFocusStandaloneColorPicker();
    expect(_norm(show.desc as Map<String, Object?>), expected['showOpts']);

    final HideStandaloneColorPicker hide = HideStandaloneColorPicker();
    final dynamic hideOptions = hide.options;
    expect(_norm(<String, Object?>{
      'id': hideOptions.id,
      'label': hide.label,
      'kbOpts': hideOptions.kbOpts,
      'precondition': hideOptions.precondition,
      'metadata': hideOptions.metadata,
    }), expected['hideOpts']);

    final InsertColorWithStandaloneColorPicker insert =
        InsertColorWithStandaloneColorPicker();
    final dynamic insertOptions = insert.options;
    expect(_norm(<String, Object?>{
      'id': insertOptions.id,
      'label': insert.label,
      'kbOpts': insertOptions.kbOpts,
      'precondition': insertOptions.precondition,
      'metadata': insertOptions.metadata,
    }), expected['insertOpts']);
  });

  test('run methods match real TS truth', () {
    final List<Object?> events = <Object?>[];
    final _Editor editor = _Editor(_Controller(events));
    final _Accessor accessor = _Accessor();
    ShowOrFocusStandaloneColorPicker().runEditorCommand(accessor, editor);
    HideStandaloneColorPicker().run(accessor, editor);
    InsertColorWithStandaloneColorPicker().run(accessor, editor);
    expect(events, expected['runs']);
  });
}
