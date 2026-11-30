// batch941 — replay of tool/ts2dart/_batch941_truth.json, recorded from the
// real `suggestModel.ts` `LineContext.shouldAutoTrigger`,
// `canShowQuickSuggest` and `canShowSuggestOnTriggerCharacters`.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/contrib/suggest/browser/suggest_model.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch941_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _FakeWord {
  _FakeWord(this.word, this.startColumn, this.endColumn);

  final String word;
  final int startColumn;
  final int endColumn;
}

class _FakeAutoEditor {
  _FakeAutoEditor({
    this.hasModelValue = true,
    this.line = 'const foo = 1;',
    this.position = const <int>[1, 8],
    this.word,
  });

  final bool hasModelValue;
  final String line;
  final List<int> position;
  final _FakeWord? word;

  bool hasModel() => hasModelValue;

  Object getModel() => _FakeAutoModel(line, word);

  Position getPosition() => Position(position[0], position[1]);
}

class _FakeAutoModel {
  _FakeAutoModel(this._line, this._word);

  final String _line;
  final _FakeWord? _word;

  String getLineContent(int lineNumber) => _line;

  Object get tokenization => _FakeTokenization();

  Object? getWordAtPosition(Position position) => _word;
}

class _FakeTokenization {
  void tokenizeIfCheap(int lineNumber) {}
}

class _FakeCtx {
  _FakeCtx(this._values);

  final Map<String, Object?> _values;

  Object? getContextKeyValue(String key) => _values[key];
}

class _FakeOptionEditor {
  _FakeOptionEditor(this._suppress);

  final bool _suppress;

  Object getOption(Object option) => <String, Object?>{'suppressSuggestions': _suppress};
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch941 suggestModel (truth replay)', () {
    test('shouldAutoTrigger matches truth', () {
      final Map<String, _FakeAutoEditor> editors = <String, _FakeAutoEditor>{
        'no-model': _FakeAutoEditor(hasModelValue: false),
        'no-word': _FakeAutoEditor(),
        'word-ends-at-cursor': _FakeAutoEditor(
            word: _FakeWord('foo', 7, 10), position: <int>[1, 10]),
        'single-char-before-word': _FakeAutoEditor(
            word: _FakeWord('foo', 7, 10), position: <int>[1, 7]),
        'middle-of-word': _FakeAutoEditor(
            word: _FakeWord('foo', 7, 10), position: <int>[1, 8]),
        'numeric-word': _FakeAutoEditor(
            word: _FakeWord('123', 1, 4), position: <int>[1, 4]),
        'numeric-word-partial': _FakeAutoEditor(
            word: _FakeWord('1.5', 1, 4), position: <int>[1, 4]),
        'identifier-ok': _FakeAutoEditor(
            word: _FakeWord('abc', 1, 4), position: <int>[1, 4]),
      };
      for (final Object? raw in truth['autoTrigger']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        expect(LineContext.shouldAutoTrigger(editors[name]!), c['value'],
            reason: name);
      }
    });

    test('canShowQuickSuggest / canShowSuggestOnTriggerCharacters match truth', () {
      final Map<String, (Map<String, Object?>, bool)> cases =
          <String, (Map<String, Object?>, bool)>{
        'no-inline-suggestion': (<String, Object?>{}, true),
        'inline-visible-suppressed': (
          <String, Object?>{
            'inlineSuggestionVisible': true,
            'inlineSuggestionSuppressSuggestions': true,
          },
          false,
        ),
        'inline-visible-not-suppressed': (
          <String, Object?>{
            'inlineSuggestionVisible': true,
            'inlineSuggestionSuppressSuggestions': false,
          },
          true,
        ),
        'inline-visible-falls-back-to-option': (
          <String, Object?>{'inlineSuggestionVisible': true},
          true,
        ),
        'inline-visible-option-off': (
          <String, Object?>{'inlineSuggestionVisible': true},
          false,
        ),
      };

      for (final Object? raw in truth['quickSuggest']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final (Map<String, Object?>, bool) entry = cases[name]!;
        final _FakeOptionEditor editor = _FakeOptionEditor(entry.$2);
        final _FakeCtx ctx = _FakeCtx(entry.$1);

        expect(canShowQuickSuggest(editor, ctx, null), c['quick'],
            reason: '$name.quick');
        expect(canShowSuggestOnTriggerCharacters(editor, ctx, null),
            c['triggerChars'],
            reason: '$name.triggerChars');
      }
    });

    test('LineContext construction matches the source slicing', () {
      // `getLineContent(...).substr(0, column - 1)` + `getWordUntilPosition`.
      final LineContext ctx = LineContext.fromModel(
        _LineModel('const foo = 1;', _FakeWord('fo', 7, 9)),
        Position(1, 9),
        const SuggestTriggerOptions(auto: true),
      );
      expect(ctx.lineNumber, 1);
      expect(ctx.column, 9);
      expect(ctx.leadingLineContent, 'const fo');
      expect(ctx.leadingWord.word, 'fo');
      expect(ctx.leadingWord.startColumn, 7);
      expect(ctx.triggerOptions.auto, isTrue);
    });

    test('State constants match the source enum', () {
      expect(SuggestModelState.idle, 0);
      expect(SuggestModelState.manual, 1);
      expect(SuggestModelState.auto, 2);
    });
  });
}

class _LineModel {
  _LineModel(this._line, this._word);

  final String _line;
  final _FakeWord _word;

  String getLineContent(int lineNumber) => _line;

  Object? getWordUntilPosition(Position position) => _word;
}
