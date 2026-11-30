// 1:1 replay of editor/contrib/inline_completions/browser/inlineCompletionsAccessibleView.ts.
// Truth: tool/ts2dart/_batch575_truth.cjs -> batch575_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServiceIdentifier, ServicesAccessor;
import '../lib/src/monaco/editor/contrib/inline_completions/browser/inline_completions_accessible_view.dart'
    show
        AccessibleViewProviderId,
        AccessibleViewType,
        InlineCompletionsAccessibleView,
        InlineCompletionsAccessibleViewContentProvider;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch575_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Accessor implements ServicesAccessor {
  _Accessor(this.service);
  final Object service;
  @override
  Object? get(ServiceIdentifier id) => service;
}

class _Service {
  _Service(this.editor);
  final Object? editor;
  Object? getActiveCodeEditor() => editor;
  Object? getFocusedCodeEditor() => null;
}

class _TextModel {
  String getValueInRange(Range range) => '';
  int getLineLength(int lineNumber) => 3;
  int getLineCount() => 1;
  String getLineContent(int lineNumber) => 'abc';
  List<String> getLines() => <String>['abc'];
}

class _GhostText {
  _GhostText(this.lineNumber, this.text);
  final int lineNumber;
  final String text;
  String renderForScreenReader(String line) => text;
}

class _State {
  _State(this.kind,
      [this.primaryGhostText, this.edits = const <Object?>[]]);
  final String kind;
  final _GhostText? primaryGhostText;
  final List<Object?> edits;
  Object get() => this;
}

class _Model {
  _Model(this.state, this.events);
  _State? state;
  final List<Object?> events;
  final _TextModel textModel = _TextModel();
  Object stateGet() => state!;
  Future<void> next() async => events.add('next');
  Future<void> previous() async => events.add('previous');
  void stop() => events.add('stop');
}

class _Editor {
  _Editor(this.model, this.events);
  final _Model model;
  final List<Object?> events;
  Object get controller => _Controller(model);
  Object? getModel() => <String, Object?>{'getLanguageId': () => 'ts'};
  void focus() => events.add('focus');
}

class _Controller {
  _Controller(this.model);
  final _Model model;
  Object get modelGet => model;
}

class _ControllerModel {
  _ControllerModel(this.model);
  final _Model model;
  Object get() => model;
  Object get state => _Getter(model.stateGet);
}

class _Getter {
  _Getter(this.fn);
  final Object Function() fn;
  Object get() => fn();
}

Object _typedModel(_Model model) => _FullModel(model);

class _FullModel {
  _FullModel(this.model);
  final _Model model;
  Object get state => _Getter(model.stateGet);
  Object get textModel => model.textModel;
  Future<void> next() => model.next();
  Future<void> previous() => model.previous();
  void stop() => model.stop();
}

Object _typedEditor(_Model model, List<Object?> events) => _FullEditor(model, events);

class _FullEditor {
  _FullEditor(this.model, this.events);
  final _Model model;
  final List<Object?> events;
  Object get controller => _ControllerFacade(model);
  Object? getModel() => _Lang();
  void focus() => events.add('focus');
}

class _Lang {
  String getLanguageId() => 'ts';
}

class _ControllerFacade {
  _ControllerFacade(this._m);
  final _Model _m;
  Object get model => _ControllerModel(_m);
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final InlineCompletionsAccessibleView view =
      InlineCompletionsAccessibleView();

  test('metadata matches real TS truth', () {
    final List<Object?> meta = (expected['meta'] as List<dynamic>).cast<Object?>();
    expect(<Object?>[view.type, view.priority, view.name],
        meta.sublist(0, 3));
    expect(view.when, isNotNull);
  });

  test('no editor returns null', () {
    expect(view.getProvider(_Accessor(_Service(null))), isNull);
    expect(expected['noEditor'], isFalse);
  });

  test('no state returns null', () {
    final List<Object?> events = <Object?>[];
    final _Model model = _Model(null, events);
    expect(view.getProvider(_Accessor(_Service(_typedEditor(model, events)))),
        isNull);
    expect(expected['noState'], isFalse);
  });

  for (final String name in <String>['ghost', 'edit']) {
    test('$name content matches real TS truth', () async {
      final List<Object?> events = <Object?>[];
      final _Model model = _Model(
        name == 'ghost'
            ? _State('ghostText', _GhostText(1, 'XY'))
            : _State('edit'),
        events,
      );
      final Object editor = _typedEditor(model, events);
      final InlineCompletionsAccessibleViewContentProvider provider =
          view.getProvider(_Accessor(_Service(editor)))
              as InlineCompletionsAccessibleViewContentProvider;
      if (name == 'ghost') {
        expect(provider.provideContent(), expected['ghost']);
        expect(provider.id, AccessibleViewProviderId.InlineCompletions);
        expect(provider.verbositySettingKey,
            'accessibility.verbosity.inlineCompletions');
        expect(provider.options['language'], 'ts');
        expect(provider.options['type'], AccessibleViewType.View);
      } else {
        expect(provider.provideContent(), expected['edit']);
        events.clear();
        provider.provideNextContent();
        provider.providePreviousContent();
        await Future<void>.delayed(Duration.zero);
        expect(events, expected['nextPrev']);
        events.clear();
        provider.onClose();
        expect(events, expected['close']);
      }
    });
  }
}
