// 1:1 replay of editor/contrib/suggest/browser/suggestAlternatives.ts.
// Truth: tool/ts2dart/_batch541_truth.cjs -> batch541_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/platform/contextkey/common/contextkey.dart'
    show IContextKey;
import '../lib/src/monaco/editor/contrib/suggest/browser/suggest_alternatives.dart'
    show ISelectedSuggestion, SuggestAlternatives;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch541_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Key implements IContextKey<bool> {
  _Key(this.events) {
    events.add('bind:hasOtherSuggestions:false');
  }
  final List<Object?> events;
  @override
  void set(bool value) => events.add('ck:$value');
  @override
  void reset() => events.add('ck:reset');
  @override
  bool? get_() => null;
}

class _ContextKeyService {
  _ContextKeyService(this.events);
  final List<Object?> events;
  IContextKey<bool> createKey(String key, bool defaultValue) {
    events.add('bind:$key:$defaultValue');
    return _Key(events);
  }
}

class _Completion {
  _Completion(this.label, this.additionalTextEdits);
  final String label;
  final Object? additionalTextEdits;
}

class _Item {
  _Item(this.completion);
  final _Completion completion;
}

class _Model {
  _Model(this.items);
  final List<_Item> items;
}

class _Editor {
  final Emitter<Object> cursor = Emitter<Object>();
  Object get onDidChangeCursorPosition => cursor.event;
}

ISelectedSuggestion _selection(_Model model, int index) => ISelectedSuggestion(
      model: model,
      index: index,
      item: model.items[index],
    );

_Model _model(List<bool> additional) => _Model(<_Item>[
      for (int i = 0; i < additional.length; i++)
        _Item(_Completion(
          'i$i',
          additional[i] ? const <Object>[] : null,
        ))
    ]);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  for (final MapEntry<String, Object?> entry in expected.entries) {
    test('SuggestAlternatives ${entry.key} matches real TS truth', () {
      final List<Object?> events = <Object?>[];
      final _Editor editor = _Editor();
      final SuggestAlternatives alternatives = SuggestAlternatives(
        editor,
        _ContextKeyService(events),
        _Key(events),
      );
      final _Model model = _model(
        switch (entry.key) {
          'empty' => const <bool>[],
          'noAlt' => const <bool>[true, true],
          'ignoreCursor' => const <bool>[false, true, false],
          'dispose' => const <bool>[false, false],
          _ => const <bool>[false, false, false],
        },
      );

      if (entry.key != 'dispose') {
        alternatives.set(
          entry.key == 'empty'
              ? ISelectedSuggestion(
                  model: model, index: 0, item: const <String, Object>{})
              : _selection(model, 0),
          (ISelectedSuggestion selected) {
            events.add('accept:${selected.index}');
            if (entry.key == 'ignoreCursor') {
              (editor.cursor as dynamic).fire(const <String, Object?>{});
            }
          },
        );
      }
      switch (entry.key) {
        case 'next':
          alternatives.next();
          break;
        case 'prev':
          alternatives.next();
          alternatives.prev();
          break;
        case 'cursor':
          alternatives.next();
          alternatives.prev();
          (editor.cursor as dynamic).fire(const <String, Object?>{});
          break;
        case 'ignoreCursor':
          alternatives.next();
          break;
      }
      if (entry.key == 'dispose') {
        alternatives.dispose();
      }
      expect(events, entry.value, reason: entry.key);
      if (entry.key != 'dispose') {
        alternatives.dispose();
      }
    });
  }
}
