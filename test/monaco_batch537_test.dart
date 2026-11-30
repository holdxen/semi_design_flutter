// 1:1 replay of editor/contrib/suggest/browser/wordDistance.ts.
// Truth: tool/ts2dart/_batch537_truth.cjs -> batch537_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/contrib/smart_select/browser/word_selections.dart'
    show SelectionRange;
import '../lib/src/monaco/editor/contrib/suggest/browser/word_distance.dart'
    show WordDistance;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch537_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Word {
  const _Word(this.word);
  final String word;
}

class _Model {
  const _Model(this.uri);
  final String uri;
  _Word getWordUntilPosition(Position pos) => const _Word('ab');
}

class _Editor {
  _Editor({this.localityBonus = true, bool hasModel = true})
      : _hasModel = hasModel,
        position = Position(2, 2);
  final bool localityBonus;
  final bool _hasModel;
  Position position;
  final _Model model = const _Model('test:///some.path');
  Object getOption(int id) => _SuggestOptions(localityBonus);
  bool hasModel() => _hasModel;
  Object getModel() => model;
  Position getPosition() => position;
  void setPosition(Position p) => position = p;
}

class _SuggestOptions {
  const _SuggestOptions(this.localityBonus);
  final bool localityBonus;
}

class _Service {
  _Service({this.canCompute = true, this.wordRanges});
  final bool canCompute;
  final Map<String, List<Range>>? wordRanges;
  bool canComputeWordRanges(Object uri) => canCompute;
  Future<Map<String, List<Range>>?> computeWordRanges(Object uri, Object range) async =>
      wordRanges;
}

class _Suggestion {
  const _Suggestion(this.label, [this.kind = 0]);
  final Object label;
  final int kind;
}

class _Label {
  const _Label(this.label);
  final String label;
}

Range r(int sl, int sc, int el, int ec) => Range(sl, sc, el, ec);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  setUp(() {
    WordDistance.selectionRangesProvider = (Object model, Position position) async =>
        <List<SelectionRange>>[
          <SelectionRange>[
            SelectionRange(r(1, 1, 3, 4)),
            SelectionRange(r(2, 5, 2, 10)),
          ]
        ];
  });

  Future<WordDistance> create(String name, _Editor editor) async {
    _Service service;
    switch (name) {
      case 'disabled':
      case 'noModel':
      case 'noService':
        service = _Service();
        break;
      case 'noRanges':
        service = _Service();
        WordDistance.selectionRangesProvider =
            (Object model, Position position) async =>
                <List<SelectionRange>>[];
        break;
      case 'noWordRanges':
        service = _Service(wordRanges: null);
        break;
      default:
        service = _Service(wordRanges: <String, List<Range>>{
          'a': <Range>[r(1, 10, 1, 11), r(2, 1, 2, 2)],
          'aa': <Range>[r(1, 24, 1, 26)],
          'ab': <Range>[r(1, 27, 1, 29)],
        });
    }
    return WordDistance.create(
      name == 'noService' ? _Service(canCompute: false) : service,
      editor,
    );
  }

  _Suggestion? suggestion(String name) {
    switch (name) {
      case 'keyword':
        return const _Suggestion('a', 17);
      case 'missing':
        return const _Suggestion('zzz');
      case 'currentWord':
        return const _Suggestion('ab');
      case 'richLabel':
        return const _Suggestion(_Label('aa'));
      case 'moved':
      case 'a':
        return const _Suggestion('a');
      case 'aa':
        return const _Suggestion('aa');
      default:
        return null;
    }
  }

  for (final MapEntry<String, Object?> entry in expected.entries) {
    test('WordDistance ${entry.key} matches real TS truth', () async {
      final _Editor editor = _Editor(
        localityBonus: entry.key != 'disabled',
        hasModel: entry.key != 'noModel',
      );
      final WordDistance distance = await create(entry.key, editor);
      if (entry.key == 'moved') {
        editor.setPosition(Position(3, 1));
      }
      final _Suggestion? item = suggestion(entry.key);
      expect(distance.distance(Position(2, 2), item ?? const _Suggestion('a')),
          entry.value,
          reason: entry.key);
    });
  }
}
