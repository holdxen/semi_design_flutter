// 1:1 replay of editor/contrib/suggest/browser/suggestCommitCharacters.ts.
// Truth: tool/ts2dart/_batch538_truth.cjs -> batch538_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/editor/contrib/suggest/browser/suggest_commit_characters.dart'
    show CommitCharacterController, State;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch538_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Completion {
  _Completion(this.commitCharacters);
  List<String> commitCharacters;
}

class _Item {
  _Item(this.label, this.completion);
  final String label;
  _Completion completion;
}

class _Selected {
  _Selected(this.item);
  final _Item item;
}

class _Widget {
  _Selected? focused;
  bool frozen = false;
  final Emitter<Object> show = Emitter<Object>();
  final Emitter<Object> focus = Emitter<Object>();
  final Emitter<Object> hide = Emitter<Object>();
  Object get onDidShow => show.event;
  Object get onDidFocus => focus.event;
  Object get onDidHide => hide.event;
  Object? getFocusedItem() => focused;
  bool isFrozen() => frozen;
}

class _Model {
  _Model({this.state = State.Auto});
  int state;
  final Emitter<Object> suggest = Emitter<Object>();
  final Emitter<Object> cancel = Emitter<Object>();
  Object get onDidSuggest => suggest.event;
  Object get onDidCancel => cancel.event;
}

class _Editor {
  _Editor({this.accept = true});
  final bool accept;
  final Emitter<Object> willType = Emitter<Object>();
  Object get onWillType => willType.event;
  bool getOption(int id) => accept;
}

class _EmptyCompletionModel {
  const _EmptyCompletionModel(this.items);
  final List<Object> items;
}

class _SuggestEvent {
  const _SuggestEvent(this.completionModel);
  final _EmptyCompletionModel completionModel;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  for (final MapEntry<String, Object?> entry in expected.entries) {
    test('CommitCharacterController ${entry.key} matches real TS truth', () {
      final String name = entry.key;
      final List<String> accepted = <String>[];
      final _Item item = _Item('foo', _Completion(<String>['(']));
      final _Widget widget = _Widget()..focused = _Selected(item);
      final _Model model = _Model(state: name == 'idle' ? State.Idle : State.Auto);
      final _Editor editor = _Editor(accept: name != 'optionOff');
      if (name == 'frozen') widget.frozen = true;
      if (name == 'noChars') {
        item.completion = _Completion(<String>[]);
      }

      final CommitCharacterController controller = CommitCharacterController(
        editor,
        widget,
        model,
        (Object selected) => accepted.add((selected as _Item).label),
      );

      if (name == 'focus') {
        widget.focus.fire(_Selected(item));
      } else {
        widget.show.fire(const <String, Object?>{});
      }
      switch (name) {
        case 'hide':
          widget.hide.fire(const <String, Object?>{});
          break;
        case 'emptySuggest':
          model.suggest.fire(const _SuggestEvent(_EmptyCompletionModel(<Object>[])));
          break;
        case 'cancel':
          model.cancel.fire(const <String, Object?>{});
          break;
      }
      if (name == 'wrong') {
        editor.willType.fire('x(');
        editor.willType.fire('x)');
      } else {
        editor.willType.fire('x(');
      }
      expect(accepted, entry.value, reason: name);
      controller.dispose();
    });
  }
}
