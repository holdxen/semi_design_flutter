// 1:1 replay of editor/contrib/placeholder_text/browser/placeholderTextContribution.ts.
// Truth: tool/ts2dart/_batch572_truth.cjs -> batch572_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import '../lib/src/monaco/editor/contrib/placeholder_text/browser/placeholder_text_contribution.dart'
    show
        IObservableCodeEditor,
        IObservableValue,
        IPlaceholderElement,
        PlaceholderTextContribution,
        PlaceholderTextContributionEnvironment;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch572_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Value<T> implements IObservableValue<T> {
  _Value(this.value);
  final T value;
  @override
  T read() => value;
}

class _Element implements IPlaceholderElement {
  _Element(this.selector, this.events);
  final String selector;
  final List<Object?> events;
  @override
  final Map<String, Object?> style = <String, Object?>{};
  String _text = '';
  @override
  String get innerText => _text;
  @override
  set innerText(String value) {
    _text = value;
    events.add('text:$value');
  }
}

class _ObsEditor implements IObservableCodeEditor {
  _ObsEditor(this.placeholder, this.empty, this.events);
  final String placeholder;
  final bool empty;
  final List<Object?> events;
  @override
  IObservableValue<Object?> getOption(Object id) {
    if (id == EditorOption.placeholder) return _Value<Object?>(placeholder);
    if (id == EditorOption.fontFamily) return _Value<Object?>('mono');
    if (id == EditorOption.fontSize) return _Value<Object?>(14);
    return _Value<Object?>(20);
  }

  @override
  IObservableValue<bool> get valueIsEmpty => _Value<bool>(empty);
  @override
  IObservableValue<Map<String, Object?>> get layoutInfo => _Value<Map<String, Object?>>(
      <String, Object?>{'contentLeft': 50, 'contentWidth': 300, 'verticalScrollbarWidth': 10});
  @override
  void createOverlayWidget(Map<String, Object?> options) {
    events.add('overlay:${(options['domNode'] as _Element).selector}:${options['allowEditorOverflow']}');
  }
}

class _Editor {
  int getTopForLineNumber(int line) => 7;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('constants match real TS truth', () {
    expect(PlaceholderTextContribution.ID, (expected['constants'] as List<Object?>)[0]);
  });

  for (final MapEntry<String, Object?> entry in expected.entries) {
    if (entry.key == 'constants') continue;
    test('$entry.key matches real TS truth', () {
      final List<Object?> events = <Object?>[];
      final _Editor editor = _Editor();
      late IObservableCodeEditor obs;
      final PlaceholderTextContributionEnvironment env =
          PlaceholderTextContributionEnvironment(
        createElement: (String selector) {
          events.add('h:$selector');
          return _Element(selector, events);
        },
        observableCodeEditor: (Object e) => obs,
      );
      obs = _ObsEditor(entry.key == 'noPlaceholder' ? '' : 'Type here', true, events);
      PlaceholderTextContribution(editor, env);
      expect(events, entry.value, reason: entry.key);
    });
  }
}
