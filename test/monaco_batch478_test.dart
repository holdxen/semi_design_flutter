// 1:1 replay of wordContextKey.ts behavior.
// Truth: tool/ts2dart/_batch478_truth.cjs -> batch478_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import '../lib/src/monaco/editor/contrib/suggest/browser/word_context_key.dart'
    show WordContextKey;
import '../lib/src/monaco/platform/contextkey/common/contextkey.dart'
    show IContextKey, IContextKeyServiceType;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch478_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

class _Key implements IContextKey<bool> {
  _Key(this.states);
  final List<String> states;

  @override
  void set(bool value) => states.add('set:$value');
  @override
  void reset() => states.add('reset');
  @override
  bool? get_() => null;
}

class _Service implements IContextKeyServiceType {
  _Service(this.states);
  final List<String> states;

  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.memberName == Symbol('createKey')) {
      return _Key(states);
    }
    return super.noSuchMethod(inv);
  }
}

class _ConfigEvent {
  _ConfigEvent(this.hasChanged);
  final bool Function(Object) hasChanged;
}

class _Pos {
  _Pos(this.lineNumber, this.column);
  final int lineNumber;
  final int column;
}

class _Word {
  _Word(this.endColumn);
  final int endColumn;
}

class _FakeEditor {
  _FakeEditor({
    required this.enabled,
    required this.word,
    required this.multiLine,
    required this.states,
  });

  final bool enabled;
  final Object? word;
  final bool multiLine;
  final List<String> states;
  void Function(Object)? selListener;

  Object getOption(Object key) => enabled ? 'on' : 'off';

  IDisposable onDidChangeConfiguration(void Function(Object) listener) =>
      const _NoopDisposable();

  bool hasModel() => true;

  Object getModel() => this;

  Object? getWordAtPosition(Object pos) => word;

  Object getSelection() => this;

  Object getStartPosition() => _Pos(1, 1);

  Object getEndPosition() => _Pos(multiLine ? 2 : 1, 1);

  IDisposable onDidChangeCursorSelection(void Function(Object) listener) {
    selListener = listener;
    return _SelectionDisposable(states);
  }
}

class _SelectionDisposable implements IDisposable {
  _SelectionDisposable(this.states);
  final List<String> states;
  @override
  void dispose() => states.add('selDispose');
}

Map<String, Object?> _scenario(bool enabled, Object? word, bool multiLine) {
  final List<String> states = <String>[];
  final editor = _FakeEditor(
      enabled: enabled, word: word, multiLine: multiLine, states: states);
  final inst = WordContextKey(editor, _Service(states));
  final List<Object?> afterCtor = states.toList();
  editor.selListener?.call(Object());
  inst.dispose();
  return <String, Object?>{'afterCtor': afterCtor, 'final': states};
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  test('WordContextKey matches the real TS results', () {
    final Map<String, Object?> actual = <String, Object?>{
      'disabled': _scenario(false, null, false),
      'enabledNoWord': _scenario(true, null, false),
      'enabledAtEnd':
          _scenario(true, _Word(1), false),
      'enabledMultiLine':
          _scenario(true, _Word(1), true),
    };
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
