// 1:1 replay of inlineEditsViewProducer.ts.
// Truth: tool/ts2dart/_batch629_truth.cjs -> batch629_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/base/common/observable.dart' show IObservable, IReader;
import '../lib/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_view_producer.dart'
    show
      IObservableCodeEditor,
      InlineEditsViewProducerEnvironment,
      InlineEditsViewAndDiffProducer;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch629_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Obs<T> implements IObservable<T> {
  _Obs(this.value);
  final T value;
  @override
  T get() => value;
  @override
  T read(IReader? reader) => value;
  @override
  IObservable<TNew> map<TNew>(TNew Function(T value, IReader reader) fn) =>
      _Obs<TNew>(fn(value, _Reader()));
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Reader implements IReader {
  @override
  T readObservable<T>(Object observable) => (observable as _Obs<T>).value;
}

class _ObsEditor implements IObservableCodeEditor {
  @override
  IObservable<bool> get isFocused => _Obs<bool>(true);
}

class _Editor {
  Object getModel() => Object();
}

class _Model {
  _Model(this.edit);
  final Object edit;
  IObservable<Object?> get inlineEditState => _Obs<Object?>(edit);
  IObservable<Object?> get primaryPosition => _Obs<Object?>(null);
  IObservable<Object?> get allPositions => _Obs<Object?>(<Object?>[]);
  IObservable<bool> get tabShouldJumpToInlineEdit => _Obs<bool>(true);
  IObservable<bool> get tabShouldAcceptInlineEdit => _Obs<bool>(false);
}

class _State {
  _State(this.inlineSuggestion);
  final Object inlineSuggestion;
}

class _Suggestion {
  _Suggestion(this.action);
  final Object action;
}

class _Replacement {
  _Replacement(this.newText);
  final String newText;
}

class _StringEdit {
  _StringEdit(this.replacements);
  final List<Object> replacements;
}

class _Action {
  _Action(this.stringEdit);
  final Object stringEdit;
  final String kind = 'edit';
}

class _FakeDisposable implements IDisposable {
  @override
  void dispose() {}
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('producer matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final _Model model = _Model(_State(_Suggestion(_Action(_StringEdit(<Object>[
      _Replacement('x')
    ])))));
    final InlineEditsViewProducerEnvironment env =
        InlineEditsViewProducerEnvironment(
      observableCodeEditor: (Object editor) => _ObsEditor(),
      createView: (Object view, Object editor, Object editModel, Object gutterModel,
          Object gutterData, bool collapsed) {
        events.add(<Object?>['createInstance', view]);
        events.add('view');
        return _FakeDisposable();
      },
    );
    final InlineEditsViewAndDiffProducer producer =
        InlineEditsViewAndDiffProducer(
      _Editor(),
      _Obs<Object?>(model),
      _Obs<bool>(false),
      env,
    );
    expect(events, expected['ctor']);

    expect(producer.readEditForTest(), isNotNull);
    expect(producer.readModelForTest(), isNotNull);
  });
}
