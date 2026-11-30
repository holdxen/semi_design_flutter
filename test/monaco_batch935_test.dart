// batch935 — replay of tool/ts2dart/_batch935_truth.json, recorded from the
// real `viewController.ts` `_hasMulticursorModifier` /
// `_hasNonMulticursorModifier` / `_validateViewColumn` /
// `_trySelectBracketContent` / `_trySelectStringContent`.
//
// The Dart side drives the **real port** and compares every field.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/browser/view/view_controller.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch935_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _FakeConfig {
  _FakeConfig(this.modifier);

  final String modifier;

  Object get options => _FakeOptions(modifier);
}

class _FakeOptions {
  _FakeOptions(this.modifier);

  final String modifier;

  Object? get(Object option) => modifier;
}

class _FakeViewModel {
  int getLineMinColumn(int lineNumber) => 5;
}

class _FakeCommandDelegate {
  final List<String> calls = <String>[];

  void paste(Object? a, Object? b, Object? c, Object? d, Object? e) =>
      calls.add('paste');
  void type(Object? a) => calls.add('type');
  void compositionType(Object? a, Object? b, Object? c, Object? d) =>
      calls.add('compositionType');
  void startComposition() => calls.add('compositionStart');
  void endComposition() => calls.add('compositionEnd');
  void cut() => calls.add('cut');
  void setSelection(Object? s) => calls.add('setSelection');
}

class _FakeBracketPairs {
  _FakeBracketPairs(this._pairs);

  final Map<String, List<Object?>> _pairs;

  List<Object?>? matchBracket(Position pos) =>
      _pairs['${pos.lineNumber}:${pos.column}'];
}

class _FakeBracketSide {
  _FakeBracketSide(this._start, this._end);

  final Position _start;
  final Position _end;

  Position getEndPosition() => _end;

  Position getStartPosition() => _start;
}

class _FakeBracketModel {
  _FakeBracketModel(Map<String, List<Object?>> pairs, {int lineMax = 20})
      : _bracketPairs = _FakeBracketPairs(pairs),
        _lineMax = lineMax;

  final _FakeBracketPairs _bracketPairs;
  final int _lineMax;

  Object get bracketPairs => _bracketPairs;

  int getLineMaxColumn(int lineNumber) => _lineMax;
}

class _FakeLineTokens {
  _FakeLineTokens(this._tokens);

  final List<({int start, int end, int type})> _tokens;

  int findTokenIndexAtOffset(int offset) {
    for (int i = 0; i < _tokens.length; i++) {
      if (offset >= _tokens[i].start && offset < _tokens[i].end) {
        return i;
      }
    }
    return 0;
  }

  int getStandardTokenType(int index) => _tokens[index].type;

  int getCount() => _tokens.length;

  int getStartOffset(int index) => _tokens[index].start;

  int getEndOffset(int index) => _tokens[index].end;
}

class _FakeTokenization {
  _FakeTokenization(this._lineTokens,
      {required this.accurate, required this.cheap});

  final _FakeLineTokens _lineTokens;
  final bool accurate;
  final bool cheap;

  bool hasAccurateTokensForLine(int lineNumber) => accurate;

  bool isCheapToTokenize(int lineNumber) => cheap;

  void forceTokenization(int lineNumber) {}

  Object getLineTokens(int lineNumber) => _lineTokens;
}

class _FakeStringModel {
  _FakeStringModel(this.line, this._tokenization);

  final String line;
  final _FakeTokenization _tokenization;

  String getLineContent(int lineNumber) => line;

  Object get tokenization => _tokenization;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch935 viewController (truth replay)', () {
    test('multicursor modifier checks match truth', () {
      final Map<String, IMouseDispatchData> datas = <String, IMouseDispatchData>{
        'alt': const IMouseDispatchData(altKey: true),
        'ctrl': const IMouseDispatchData(ctrlKey: true),
        'meta': const IMouseDispatchData(metaKey: true),
        'none': const IMouseDispatchData(),
      };

      for (final Object? raw in truth['modifiers']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String modifier = c['modifier']! as String;
        final String dataName = c['data']! as String;
        final ViewController controller =
            ViewController(configuration: _FakeConfig(modifier));
        expect(controller.hasMulticursorModifier(datas[dataName]!),
            c['multi'],
            reason: '$modifier/$dataName multi');
        expect(controller.hasNonMulticursorModifier(datas[dataName]!),
            c['nonMulti'],
            reason: '$modifier/$dataName nonMulti');
      }
    });

    test('_validateViewColumn matches truth', () {
      final ViewController controller =
          ViewController(viewModel: _FakeViewModel());
      for (final Object? raw in truth['validate']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int column = c['column']! as int;
        final Position actual = controller.validateViewColumn(Position(1, column));
        final List<Object?> expected = c['result']! as List<Object?>;
        expect(<int>[actual.lineNumber, actual.column], expected.cast<int>(),
            reason: 'column $column');
      }
    });

    test('_trySelectBracketContent matches truth', () {
      final Position openStart = Position(1, 1);
      final Position openEnd = Position(1, 6);
      final Position closeStart = Position(1, 9);
      final Position closeEnd = Position(1, 10);

      final Map<String, _FakeBracketModel> models = <String, _FakeBracketModel>{
        'after-opening-bracket': _FakeBracketModel(<String, List<Object?>>{
          '1:5': <Object?>[
            _FakeBracketSide(openStart, openEnd),
            _FakeBracketSide(closeStart, closeEnd),
          ],
        }),
        'before-closing-bracket': _FakeBracketModel(<String, List<Object?>>{
          '1:9': <Object?>[
            _FakeBracketSide(openStart, openEnd),
            _FakeBracketSide(closeStart, closeEnd),
          ],
        }),
        'no-match': _FakeBracketModel(<String, List<Object?>>{}),
      };
      final Map<String, Position> positions = <String, Position>{
        'after-opening-bracket': Position(1, 6),
        'before-closing-bracket': Position(1, 9),
        'no-match': Position(1, 6),
      };

      for (final Object? raw in truth['bracket']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final Selection? actual = ViewController.trySelectBracketContent(
            models[name]!, positions[name]!);
        final Object? expected = c['result'];
        if (expected == null) {
          expect(actual, isNull, reason: name);
        } else {
          final List<Object?> e = expected as List<Object?>;
          expect(actual, isNotNull, reason: name);
          expect(
            <int>[
              actual!.startLineNumber,
              actual.startColumn,
              actual.endLineNumber,
              actual.endColumn,
            ],
            e.cast<int>(),
            reason: name,
          );
        }
      }
    });

    test('_trySelectStringContent matches truth', () {
      final Map<String, _FakeStringModel> models = <String, _FakeStringModel>{
        'click-after-opening-quote': _FakeStringModel('const s = "abc";',
            _FakeTokenization(
                _FakeLineTokens(<({int start, int end, int type})>[
                  (start: 10, end: 15, type: 2)
                ]),
                accurate: true,
                cheap: true)),
        'click-before-closing-quote': _FakeStringModel('const s = "abc";',
            _FakeTokenization(
                _FakeLineTokens(<({int start, int end, int type})>[
                  (start: 10, end: 15, type: 2)
                ]),
                accurate: true,
                cheap: true)),
        'click-inside-not-at-edge': _FakeStringModel('const s = "abc";',
            _FakeTokenization(
                _FakeLineTokens(<({int start, int end, int type})>[
                  (start: 10, end: 15, type: 2)
                ]),
                accurate: true,
                cheap: true)),
        'not-a-string-token': _FakeStringModel('const s = abc;',
            _FakeTokenization(
                _FakeLineTokens(<({int start, int end, int type})>[
                  (start: 10, end: 13, type: 0)
                ]),
                accurate: true,
                cheap: true)),
        'rtl-content-skipped': _FakeStringModel('const s = "\u05d0\u05d1";',
            _FakeTokenization(
                _FakeLineTokens(<({int start, int end, int type})>[
                  (start: 10, end: 14, type: 2)
                ]),
                accurate: true,
                cheap: true)),
        'not-cheap-and-inaccurate': _FakeStringModel('x = "y"',
            _FakeTokenization(
                _FakeLineTokens(<({int start, int end, int type})>[
                  (start: 4, end: 7, type: 2)
                ]),
                accurate: false,
                cheap: false)),
      };
      final Map<String, Position> positions = <String, Position>{
        'click-after-opening-quote': Position(1, 12),
        'click-before-closing-quote': Position(1, 15),
        'click-inside-not-at-edge': Position(1, 13),
        'not-a-string-token': Position(1, 12),
        'rtl-content-skipped': Position(1, 12),
        'not-cheap-and-inaccurate': Position(1, 6),
      };

      for (final Object? raw in truth['string']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final Selection? actual = ViewController.trySelectStringContent(
            models[name]!, positions[name]!);
        final Object? expected = c['result'];
        if (expected == null) {
          expect(actual, isNull, reason: name);
        } else {
          final List<Object?> e = expected as List<Object?>;
          expect(actual, isNotNull, reason: name);
          expect(
            <int>[
              actual!.startLineNumber,
              actual.startColumn,
              actual.endLineNumber,
              actual.endColumn,
            ],
            e.cast<int>(),
            reason: name,
          );
        }
      }
    });

    test('dispatch delegates to the command delegate', () {
      final _FakeCommandDelegate delegate = _FakeCommandDelegate();
      final ViewController controller =
          ViewController(commandDelegate: delegate, configuration: _FakeConfig('altKey'));
      controller.type('a');
      controller.cut();
      controller.compositionStart();
      controller.compositionEnd();
      expect(delegate.calls,
          <String>['type', 'cut', 'compositionStart', 'compositionEnd']);
      expect(controller.dispatchMouseCommand(const IMouseDispatchData(altKey: true)),
          'selectWordMulticursor');
      expect(
          controller.dispatchMouseCommand(const IMouseDispatchData(ctrlKey: true)),
          'selectWord');
      expect(controller.dispatchMouseCommand(const IMouseDispatchData()),
          'setSelection');
    });
  });
}
