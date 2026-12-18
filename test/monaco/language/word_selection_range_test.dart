// Port of the word-selection cases in
// `src/vs/editor/contrib/smartSelect/test/browser/smartSelect.test.ts`
// (`bfbf12b35b9`): `assertRanges(new WordSelectionRangeProvider(), 'value|', ...)`.
//
// The upstream "mockJSMode" language configuration is reproduced through
// `WordSelectionRangeProvider(wordPattern: mockJSWordPattern)` (upstream's
// provider reads the word through `model.getWordAtPosition`, which uses the
// language's `wordPattern`); the expected ranges are copied verbatim from the
// source test (`Range.toString()` has the same `[l,c -> l,c]` shape in this
// port).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// `mockJSMode`'s `wordPattern` from the upstream test setup.
const String mockJSWordPattern =
    r'''(-?\d*\.\d\w*)|([^\`\~\!\@\#\$\%\^\&\*\(\)\=\+\[\{\]\}\\\;\:\'\"\,\.\<\>\/\?\s]+)''';

CancellationToken _token() => (CancellationTokenSource()..token).token;

WordSelectionRangeProvider _wordProvider({bool selectSubwords = true}) =>
    WordSelectionRangeProvider(
      selectSubwords: selectSubwords,
      wordPattern: mockJSWordPattern,
    );

/// Upstream `assertRanges(provider, value, ...expected)`: the caret is the
/// first `|` of [value], which is removed; every provider range must equal the
/// expected one.
Future<void> _assertRanges(
  SelectionRangeProvider provider,
  String value,
  List<String> expected,
) async {
  final int index = value.indexOf('|');
  final String text = value.replaceRange(index, index + 1, '');
  final Document model = Document.create(text);
  final Position position = model.getPositionAt(index);
  final List<List<SelectionRange>>? all = await provider.provideSelectionRanges(
    model,
    <Position>[position],
    _token(),
  );
  final List<String> actual = <String>[
    for (final SelectionRange range in all![0])
      Range.lift(range.range)!.toString(),
  ];
  expect(actual, expected);
  model.dispose();
}

void main() {
  group('WordSelectionRangeProvider', () {
    test('in-word ranges', () async {
      await _assertRanges(_wordProvider(), 'f|ooBar', <String>[
        '[1,1 -> 1,4]', // foo
        '[1,1 -> 1,7]', // fooBar
        '[1,1 -> 1,7]', // doc
      ]);
      await _assertRanges(_wordProvider(), 'f|oo_Ba', <String>[
        '[1,1 -> 1,4]',
        '[1,1 -> 1,7]',
        '[1,1 -> 1,7]',
      ]);
      await _assertRanges(_wordProvider(), 'f|oo-Ba', <String>[
        '[1,1 -> 1,4]',
        '[1,1 -> 1,7]',
        '[1,1 -> 1,7]',
      ]);
    });

    test('in-word ranges with selectSubwords=false', () async {
      await _assertRanges(
        _wordProvider(selectSubwords: false),
        'f|ooBar',
        <String>['[1,1 -> 1,7]', '[1,1 -> 1,7]'],
      );
      await _assertRanges(
        _wordProvider(selectSubwords: false),
        'f|oo_Ba',
        <String>['[1,1 -> 1,7]', '[1,1 -> 1,7]'],
      );
      await _assertRanges(
        _wordProvider(selectSubwords: false),
        'f|oo-Ba',
        <String>['[1,1 -> 1,7]', '[1,1 -> 1,7]'],
      );
    });

    test('Default selection should select current word/hump first in '
        'camelCase #67493', () async {
      await _assertRanges(_wordProvider(), 'Abs|tractSmartSelect', <String>[
        '[1,1 -> 1,9]',
        '[1,1 -> 1,20]',
        '[1,1 -> 1,20]',
      ]);
      await _assertRanges(_wordProvider(), 'AbstractSma|rtSelect', <String>[
        '[1,9 -> 1,14]',
        '[1,1 -> 1,20]',
        '[1,1 -> 1,20]',
      ]);
      await _assertRanges(_wordProvider(), 'Abstrac-Sma|rt-elect', <String>[
        '[1,9 -> 1,14]',
        '[1,1 -> 1,20]',
        '[1,1 -> 1,20]',
      ]);
      await _assertRanges(_wordProvider(), 'Abstrac_Sma|rt_elect', <String>[
        '[1,9 -> 1,14]',
        '[1,1 -> 1,20]',
        '[1,1 -> 1,20]',
      ]);
      await _assertRanges(_wordProvider(), 'Abstrac_Sma|rt-elect', <String>[
        '[1,9 -> 1,14]',
        '[1,1 -> 1,20]',
        '[1,1 -> 1,20]',
      ]);
      await _assertRanges(_wordProvider(), 'Abstrac_Sma|rtSelect', <String>[
        '[1,9 -> 1,14]',
        '[1,1 -> 1,20]',
        '[1,1 -> 1,20]',
      ]);
    });

    test('Expand selection in words with underscores is inconsistent '
        '#90589', () async {
      await _assertRanges(_wordProvider(), 'Hel|lo_World', <String>[
        '[1,1 -> 1,6]',
        '[1,1 -> 1,12]',
        '[1,1 -> 1,12]',
      ]);
      await _assertRanges(_wordProvider(), 'Hello_Wo|rld', <String>[
        '[1,7 -> 1,12]',
        '[1,1 -> 1,12]',
        '[1,1 -> 1,12]',
      ]);
      await _assertRanges(_wordProvider(), 'Hello|_World', <String>[
        '[1,1 -> 1,6]',
        '[1,1 -> 1,12]',
        '[1,1 -> 1,12]',
      ]);
      await _assertRanges(_wordProvider(), 'Hello_|World', <String>[
        '[1,7 -> 1,12]',
        '[1,1 -> 1,12]',
        '[1,1 -> 1,12]',
      ]);
      await _assertRanges(_wordProvider(), 'Hello|-World', <String>[
        '[1,1 -> 1,6]',
        '[1,1 -> 1,12]',
        '[1,1 -> 1,12]',
      ]);
      await _assertRanges(_wordProvider(), 'Hello-|World', <String>[
        '[1,7 -> 1,12]',
        '[1,1 -> 1,12]',
        '[1,1 -> 1,12]',
      ]);
      await _assertRanges(_wordProvider(), 'Hello|World', <String>[
        '[1,6 -> 1,11]',
        '[1,1 -> 1,11]',
        '[1,1 -> 1,11]',
      ]);
    });

    test('whitespace-only lines add their whole line', () async {
      // Upstream `_addWhitespaceLine`: first/last non-whitespace columns are
      // both 0, so the line itself is offered before the document range.
      await _assertRanges(_wordProvider(), ' \t| ', <String>[
        '[1,1 -> 1,4]',
        '[1,1 -> 1,4]',
      ]);
    });

    test(
      'no word under punctuation contributes the document range only',
      () async {
        await _assertRanges(_wordProvider(), 'a.| b', <String>['[1,1 -> 1,5]']);
      },
    );
  });
}
