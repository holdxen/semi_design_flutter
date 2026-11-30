// 1:1 replay of smartSelect.ts.
// Truth: tool/ts2dart/_batch489_truth.cjs -> batch489_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/cancellation.dart'
    show CancellationToken;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show IRange, Range;
import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/editor/common/core/word_helper.dart'
    show IWordAtPosition;
import '../lib/src/monaco/editor/common/language_feature_registry.dart'
    show LanguageFeatureRegistry;
import '../lib/src/monaco/editor/contrib/smart_select/browser/bracket_selections.dart'
    show IBracketPairs, IFoundBracket;
import '../lib/src/monaco/editor/contrib/smart_select/browser/smart_select.dart'
    show SelectionRangesOptions, SmartSelectController, provideSelectionRanges;
import '../lib/src/monaco/editor/contrib/smart_select/browser/word_selections.dart'
    show IWordSelectionModel, SelectionRange;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch489_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

List<int> _r(IRange range) => <int>[
      range.startLineNumber,
      range.startColumn,
      range.endLineNumber,
      range.endColumn,
    ];

class _BracketPairs implements IBracketPairs {
  @override
  IFoundBracket? findNextBracket(Position pos) => null;

  @override
  IFoundBracket? findPrevBracket(Position pos) => null;
}

class _Model implements IWordSelectionModel {
  _Model(this.lines);

  final List<String> lines;
  final Map<int, IWordAtPosition> _words = <int, IWordAtPosition>{};

  void indexWords() {
    for (int i = 0; i < lines.length; i++) {
      final RegExpMatch? m = RegExp(r'\S+').firstMatch(lines[i]);
      if (m != null) {
        _words[i + 1] = IWordAtPosition(
          word: m.group(0)!,
          startColumn: m.start + 1,
          endColumn: m.end + 1,
        );
      }
    }
  }

  @override
  IRange getFullModelRange() =>
      Range(1, 1, lines.length, lines.last.length + 1);

  @override
  IWordAtPosition? getWordAtPosition(Position pos) {
    final IWordAtPosition? w = _words[pos.lineNumber];
    if (w == null || pos.column < w.startColumn || pos.column > w.endColumn) {
      return null;
    }
    return w;
  }

  int getLineCount() => lines.length;
  String getLineContent(int lineNumber) => lines[lineNumber - 1];

  @override
  int getLineLength(int lineNumber) => lines[lineNumber - 1].length;

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      lines[lineNumber - 1].replaceFirst(RegExp(r'\s*'), '').isEmpty
          ? 0
          : lines[lineNumber - 1].indexOf(RegExp(r'\S')) + 1;

  @override
  int getLineLastNonWhitespaceColumn(int lineNumber) =>
      lines[lineNumber - 1].replaceFirst(RegExp(r'\s+$'), '').length;

  @override
  int getLineMaxColumn(int lineNumber) => lines[lineNumber - 1].length + 1;

  IBracketPairs get bracketPairs => _BracketPairs();
}

_Model _model(List<String> lines) => _Model(lines)..indexWords();

class _Provider {
  _Provider(this.ranges);

  final List<List<SelectionRange>>? ranges;
  bool reject = false;

  Object provideSelectionRanges(
      Object model, List<Position> positions, CancellationToken token) {
    if (reject) {
      return Future<List<List<SelectionRange>>>.error(StateError('boom'));
    }
    return ranges ?? <List<SelectionRange>>[];
  }
}

class _Registry extends LanguageFeatureRegistry<Object> {
  _Registry(this.providers);

  final List<Object> providers;

  @override
  List<Object> all(Object? model, [bool recursive = false]) => providers;
}

List<List<List<int>>> _rangesToJson(List<List<Range>> ranges) =>
    ranges.map((List<Range> rs) => rs.map(_r).toList()).toList();

final SelectionRangesOptions noTrivia = SelectionRangesOptions(
  selectLeadingAndTrailingWhitespace: false,
  selectSubwords: true,
);
final SelectionRangesOptions withTrivia = SelectionRangesOptions(
  selectLeadingAndTrailingWhitespace: true,
  selectSubwords: false,
);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      (raw as List<dynamic>)[0] as String: raw[1],
  };
  test('provideSelectionRanges matches real TS truth', () async {
    {
      final _Provider provider = _Provider(<List<SelectionRange>>[
        <SelectionRange>[
          SelectionRange(Range(1, 5, 1, 8)),
          SelectionRange(Range(1, 1, 1, 12)),
        ],
      ]);
      final List<List<Range>> ranges = await provideSelectionRanges(
        _Registry(<Object>[provider]),
        _model(<String>['  hello world  ']),
        <Position>[Position(1, 6)],
        noTrivia,
        CancellationToken.none,
      );
      expect(_rangesToJson(ranges), expected['sortedAndWrapped']);
    }
    {
      final _Provider provider = _Provider(<List<SelectionRange>>[
        <SelectionRange>[
          SelectionRange(Range(1, 5, 2, 4)),
          SelectionRange(Range(1, 4, 2, 6)),
        ],
      ]);
      final List<List<Range>> ranges = await provideSelectionRanges(
        _Registry(<Object>[provider]),
        _model(<String>['  hello', '  world  ']),
        <Position>[Position(1, 6)],
        withTrivia,
        CancellationToken.none,
      );
      expect(_rangesToJson(ranges), expected['trivia']);
    }
    {
      final _Provider provider = _Provider(null)..reject = true;
      final List<List<Range>> ranges = await provideSelectionRanges(
        _Registry(<Object>[provider]),
        _model(<String>['abc']),
        <Position>[Position(1, 2)],
        noTrivia,
        CancellationToken.none,
      );
      expect(_rangesToJson(ranges), expected['throwingProvider']);
    }
    {
      final List<List<Range>> ranges = await provideSelectionRanges(
        _Registry(<Object>[]),
        _model(<String>['fooBar baz']),
        <Position>[Position(1, 3)],
        noTrivia,
        CancellationToken.none,
      );
      expect(_rangesToJson(ranges), expected['noProviders']);
    }
  });

  test('SmartSelectController matches real TS truth', () async {
    final List<String> calls = <String>[];
    final _Model model = _model(<String>['fooBar baz', 'second line']);
    final _Provider provider = _Provider(<List<SelectionRange>>[
      <SelectionRange>[
        SelectionRange(Range(1, 1, 1, 7)),
        SelectionRange(Range(1, 1, 2, 11)),
      ],
    ]);
    final Object editor = _FakeEditor(model, calls);
    final SmartSelectController controller = SmartSelectController(
        editor, _LangFeatures(_Registry(<Object>[provider])));

    await controller.run(true);
    expect(calls, expected['controllerFirst']);
    await controller.run(true);
    expect(calls, expected['controllerSecond']);
    await controller.run(false);
    expect(calls, expected['controllerShrink']);
    controller.dispose();
    expect(calls, expected['controllerDispose']);
  });
}

class _LangFeatures {
  _LangFeatures(this.selectionRangeProvider);

  final Object selectionRangeProvider;
}

class _FakeEditor {
  _FakeEditor(this.model, this.calls);

  final _Model model;
  final List<String> calls;
  final Selection initial = Selection(1, 2, 1, 4);

  bool hasModel() => true;
  Object getModel() => model;
  List<Selection> getSelections() => <Selection>[initial];
  Object getOption(Object option) => noTrivia;
  Object? getContribution(String id) => null;

  Object onDidChangeCursorPosition(void Function() listener) {
    return _Disposable(() => calls.add('disposeListener'));
  }

  void setSelections(List<Selection> selections) {
    calls.add('set:' +
        selections
            .map((Selection s) =>
                '${s.startLineNumber},${s.startColumn},${s.endLineNumber},${s.endColumn}')
            .join('|'));
  }
}

class _Disposable implements IDisposable {
  _Disposable(this.onDispose);
  final void Function() onDispose;
  @override
  void dispose() => onDispose();
}
