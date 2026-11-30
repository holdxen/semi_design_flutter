// 1:1 replay of editor/contrib/sticky_scroll/browser/stickyScrollActions.ts.
// Truth: tool/ts2dart/_batch613_truth.cjs -> batch613_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServiceIdentifier, ServicesAccessor;
import '../lib/src/monaco/editor/contrib/sticky_scroll/browser/sticky_scroll_actions.dart'
    show
      FocusStickyScroll,
      GoToStickyScrollLine,
      SelectEditor,
      SelectNextStickyScrollLine,
      SelectPreviousStickyScrollLine,
      StickyScrollActionsEnvironment,
      ToggleStickyScroll;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch613_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Accessor implements ServicesAccessor {
  @override
  Object? get(ServiceIdentifier id) => null;
}

class _Controller {
  _Controller(this.events);
  final List<Object?> events;
  bool isFocused() => true;
  void focus() => events.add('focus');
  void focusNext() => events.add('next');
  void focusPrevious() => events.add('prev');
  void goToFocused() => events.add('goto');
  void selectEditor() => events.add('selectEditor');
}

class _Editor {
  _Editor(this.events);
  final List<Object?> events;
  late final _Controller controller = _Controller(events);
  void focus() => events.add('editorFocus');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('action descriptions match real TS truth', () {
    final StickyScrollActionsEnvironment env = StickyScrollActionsEnvironment(
      getValue: (_) => false,
      updateValue: (_, __) {},
      getController: (_) => null,
    );
    final List<List<Object?>> actual = <List<Object?>>[
      for (final dynamic raw in (expected['descriptions'] as List<dynamic>))
        <Object?>[raw[0], raw[1], raw[2]],
    ];
    final Map<String, String> ids = <String, String>{
      'ToggleStickyScroll': ToggleStickyScroll(env).description.id,
      'FocusStickyScroll': FocusStickyScroll(env).description.id,
      'SelectNextStickyScrollLine': SelectNextStickyScrollLine(env).description.id,
      'SelectPreviousStickyScrollLine': SelectPreviousStickyScrollLine(env).description.id,
      'GoToStickyScrollLine': GoToStickyScrollLine(env).description.id,
      'SelectEditor': SelectEditor(env).description.id,
    };
    final Map<String, String> titles = <String, String>{
      'ToggleStickyScroll': ToggleStickyScroll(env).description.title,
      'FocusStickyScroll': FocusStickyScroll(env).description.title,
      'SelectNextStickyScrollLine': SelectNextStickyScrollLine(env).description.title,
      'SelectPreviousStickyScrollLine': SelectPreviousStickyScrollLine(env).description.title,
      'GoToStickyScrollLine': GoToStickyScrollLine(env).description.title,
      'SelectEditor': SelectEditor(env).description.title,
    };
    expect(actual, expected['descriptions']);
    expect(ids.values.toList(), actual.map((Object? r) => (r as List)[1]).toList());
    expect(titles.values.toList(), actual.map((Object? r) => (r as List)[2]).toList());
  });

  test('action runs match real TS truth', () async {
    final List<Object?> events = <Object?>[];
    final _Editor editor = _Editor(events);
    final StickyScrollActionsEnvironment env = StickyScrollActionsEnvironment(
      getValue: (_) => false,
      updateValue: (String key, Object value) =>
          events.add(<Object?>['update', key, value]),
      getController: (_) => editor.controller,
    );
    final Map<String, Future<void> Function(_Accessor, _Editor)> actions =
        <String, Future<void> Function(_Accessor, _Editor)>{
      'ToggleStickyScroll': (a, e) => ToggleStickyScroll(env).runEditorCommand(a, e),
      'FocusStickyScroll': (a, e) => FocusStickyScroll(env).runEditorCommand(a, e),
      'SelectNextStickyScrollLine': (a, e) => SelectNextStickyScrollLine(env).runEditorCommand(a, e),
      'SelectPreviousStickyScrollLine': (a, e) => SelectPreviousStickyScrollLine(env).runEditorCommand(a, e),
      'GoToStickyScrollLine': (a, e) => GoToStickyScrollLine(env).runEditorCommand(a, e),
      'SelectEditor': (a, e) => SelectEditor(env).runEditorCommand(a, e),
    };
    for (final MapEntry<String, Future<void> Function(_Accessor, _Editor)> entry in actions.entries) {
      events.clear();
      await entry.value(_Accessor(), editor);
      expect(events, expected['run:${entry.key}'], reason: entry.key);
    }
  });
}
