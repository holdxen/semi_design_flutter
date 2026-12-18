// Port of the bracket-selection cases in
// `src/vs/editor/contrib/smartSelect/test/browser/smartSelect.test.ts`
// (`bfbf12b35b9`): `assertRanges(new BracketSelectionRangeProvider(), 'value|', ...)`.
//
// The upstream "mockJSMode" language configuration declares the bracket pairs
// `()`, `{}`, `[]`; the provider receives them through its `brackets` argument
// (upstream reads them from `model.bracketPairs`/the language configuration).
// Expected ranges come from the source test verbatim.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart'
    show CharacterPair;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// `mockJSMode`'s `brackets` from the upstream test setup.
const List<CharacterPair> mockJSBrackets = <CharacterPair>[
  CharacterPair('(', ')'),
  CharacterPair('{', '}'),
  CharacterPair('[', ']'),
];

CancellationToken _token() => (CancellationTokenSource()..token).token;

/// Upstream `assertRanges(provider, value, ...expected)`.
Future<void> _assertRanges(String value, List<String> expected) async {
  final int index = value.indexOf('|');
  final String text = value.replaceRange(index, index + 1, '');
  final Document model = Document.create(text);
  final Position position = model.getPositionAt(index);
  final List<List<SelectionRange>>? all = await BracketSelectionRangeProvider(
    brackets: mockJSBrackets,
  ).provideSelectionRanges(model, <Position>[position], _token());
  final List<String> actual = <String>[
    for (final SelectionRange range in all![0])
      Range.lift(range.range)!.toString(),
  ];
  expect(actual, expected);
  model.dispose();
}

void main() {
  group('BracketSelectionRangeProvider', () {
    test('bracket selection', () async {
      await _assertRanges('(|)', <String>['[1,2 -> 1,2]', '[1,1 -> 1,3]']);

      await _assertRanges('[[[](|)]]', <String>[
        '[1,6 -> 1,6]', '[1,5 -> 1,7]', // ()
        '[1,3 -> 1,7]', '[1,2 -> 1,8]', // [[]()]
        '[1,2 -> 1,8]', '[1,1 -> 1,9]', // [[[]()]]
      ]);

      await _assertRanges('[a[](|)a]', <String>[
        '[1,6 -> 1,6]',
        '[1,5 -> 1,7]',
        '[1,2 -> 1,8]',
        '[1,1 -> 1,9]',
      ]);

      // no bracket
      await _assertRanges('fofof|fofo', <String>[]);

      // empty
      await _assertRanges('[[[]()]]|', <String>[]);
      await _assertRanges('|[[[]()]]', <String>[]);

      // edge
      await _assertRanges('[|[[]()]]', <String>[
        '[1,2 -> 1,8]',
        '[1,1 -> 1,9]',
      ]);
      await _assertRanges('[[[]()]|]', <String>[
        '[1,2 -> 1,8]',
        '[1,1 -> 1,9]',
      ]);

      await _assertRanges('aaa(aaa)bbb(b|b)ccc(ccc)', <String>[
        '[1,13 -> 1,15]',
        '[1,12 -> 1,16]',
      ]);
      await _assertRanges('(aaa(aaa)bbb(b|b)ccc(ccc))', <String>[
        '[1,14 -> 1,16]',
        '[1,13 -> 1,17]',
        '[1,2 -> 1,25]',
        '[1,1 -> 1,26]',
      ]);
    });

    test('bracket with leading/trailing', () async {
      await _assertRanges('for(a of b){\n  foo(|);\n}', <String>[
        '[2,7 -> 2,7]',
        '[2,6 -> 2,8]',
        '[1,13 -> 3,1]',
        '[1,12 -> 3,2]',
        '[1,1 -> 3,2]',
        '[1,1 -> 3,2]',
      ]);

      await _assertRanges('for(a of b)\n{\n  foo(|);\n}', <String>[
        '[3,7 -> 3,7]',
        '[3,6 -> 3,8]',
        '[2,2 -> 4,1]',
        '[2,1 -> 4,2]',
        '[1,1 -> 4,2]',
        '[1,1 -> 4,2]',
      ]);
    });
  });
}
