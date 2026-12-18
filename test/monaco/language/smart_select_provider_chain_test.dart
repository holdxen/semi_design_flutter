// Port of the `assertGetRangesToPosition` cases in
// `src/vs/editor/contrib/smartSelect/test/browser/smartSelect.test.ts`
// (`bfbf12b35b9`).
//
// Upstream builds a `mockJSMode` text model (brackets `()`, `{}`, `[]` and the
// mockJS word pattern) and calls `provideSelectionRanges(providers, model,
// [position], { selectLeadingAndTrailingWhitespace, selectSubwords },
// CancellationToken.None)`. Here the same language configuration is registered
// on the controller, and the port's `SelectionRangeService` — which owns the
// whole provider chain, including the always-added word provider and the
// bracket provider that is only added when no language provider exists — is
// asked for one position.
//
// The expected lists are copied verbatim (outermost range first, as upstream
// writes them); the helper reverses them the same way the TS helper does.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// `mockJSMode`'s `wordPattern` from the upstream test setup.
const String mockJSWordPattern =
    r'''(-?\d*\.\d\w*)|([^\`\~\!\@\#\$\%\^\&\*\(\)\=\+\[\{\]\}\\\;\:\'\"\,\.\<\>\/\?\s]+)''';

/// `mockJSMode`'s `brackets` from the upstream test setup.
const List<CharacterPair> mockJSBrackets = <CharacterPair>[
  CharacterPair('(', ')'),
  CharacterPair('{', '}'),
  CharacterPair('[', ']'),
];

const LanguageConfiguration mockJSLanguageConfiguration = LanguageConfiguration(
  brackets: mockJSBrackets,
  wordPattern: mockJSWordPattern,
);

LanguageConfigurationRegistry _mockJSLanguages() =>
    LanguageConfigurationRegistry()
      ..register('mockJSMode', mockJSLanguageConfiguration);

/// Upstream `assertGetRangesToPosition`: one chain per requested position,
/// innermost first, compared against the reversed (outermost-first) expected
/// list.
Future<void> _assertGetRangesToPosition(
  List<String> text,
  int lineNumber,
  int column,
  List<String> outerToInner, {
  bool selectLeadingAndTrailingWhitespace = true,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text.join('\n'),
    languageId: 'mockJSMode',
    languageConfigurations: _mockJSLanguages(),
  );
  final List<List<Range>> chains = await controller.selectionRangeService
      .provideSelectionRanges(
        controller: controller,
        positions: <Position>[Position(lineNumber, column)],
        options: SelectionRangesOptions(
          selectLeadingAndTrailingWhitespace:
              selectLeadingAndTrailingWhitespace,
        ),
      );
  final List<String> actual = <String>[
    for (final Range range in chains.single) range.toString(),
  ];
  final List<String> desired = outerToInner.reversed.toList();
  expect(actual, desired, reason: '\nA: $actual VS \nE: $desired');
  controller.dispose();
}

/// A language provider returning a fixed chain, as the upstream #73850 case
/// registers a provider that ignores the model.
class _FixedRangeProvider implements SelectionRangeProvider {
  _FixedRangeProvider(this.ranges);

  final List<SelectionRange> ranges;

  @override
  Future<List<List<SelectionRange>>?> provideSelectionRanges(
    Document model,
    List<Position> positions,
    CancellationToken token,
  ) async => <List<SelectionRange>>[for (final Position _ in positions) ranges];
}

void main() {
  group('SmartSelect provideSelectionRanges', () {
    test('getRangesToPosition #1', () async {
      await _assertGetRangesToPosition(
        <String>[
          'function a(bar, foo){',
          '\tif (bar) {',
          '\t\treturn (bar + (2 * foo))',
          '\t}',
          '}',
        ],
        3,
        20,
        <String>[
          '[1,1 -> 5,2]', // all
          '[1,21 -> 5,2]', // {} outside
          '[1,22 -> 5,1]', // {} inside
          '[2,1 -> 4,3]', // block
          '[2,1 -> 4,3]',
          '[2,2 -> 4,3]',
          '[2,11 -> 4,3]',
          '[2,12 -> 4,2]',
          '[3,1 -> 3,27]', // line w/ triva
          '[3,3 -> 3,27]', // line w/o triva
          '[3,10 -> 3,27]', // () outside
          '[3,11 -> 3,26]', // () inside
          '[3,17 -> 3,26]', // () outside
          '[3,18 -> 3,25]', // () inside
        ],
      );
    });

    test('config: selectLeadingAndTrailingWhitespace', () async {
      await _assertGetRangesToPosition(
        <String>['aaa', '\tbbb', ''],
        2,
        3,
        <String>[
          '[1,1 -> 3,1]', // all
          '[2,1 -> 2,5]', // line w/ triva
          '[2,2 -> 2,5]', // bbb
        ],
      );
      await _assertGetRangesToPosition(
        <String>['aaa', '\tbbb', ''],
        2,
        3,
        <String>[
          '[1,1 -> 3,1]', // all
          '[2,2 -> 2,5]', // () inside
        ],
        selectLeadingAndTrailingWhitespace: false,
      );
    });

    test('getRangesToPosition #56886. Skip empty lines correctly.', () async {
      await _assertGetRangesToPosition(
        <String>['function a(bar, foo){', '\tif (bar) {', '', '\t}', '}'],
        3,
        1,
        <String>[
          '[1,1 -> 5,2]',
          '[1,21 -> 5,2]',
          '[1,22 -> 5,1]',
          '[2,1 -> 4,3]',
          '[2,1 -> 4,3]',
          '[2,2 -> 4,3]',
          '[2,11 -> 4,3]',
          '[2,12 -> 4,2]',
        ],
      );
    });

    test(
      'getRangesToPosition #56886. Do not skip lines with only whitespaces.',
      () async {
        await _assertGetRangesToPosition(
          <String>['function a(bar, foo){', '\tif (bar) {', ' ', '\t}', '}'],
          3,
          1,
          <String>[
            '[1,1 -> 5,2]', // all
            '[1,21 -> 5,2]', // {} outside
            '[1,22 -> 5,1]', // {} inside
            '[2,1 -> 4,3]',
            '[2,1 -> 4,3]',
            '[2,2 -> 4,3]',
            '[2,11 -> 4,3]',
            '[2,12 -> 4,2]',
            '[3,1 -> 3,2]', // block
            '[3,1 -> 3,2]', // empty line
          ],
        );
      },
    );

    test('getRangesToPosition #40658. Cursor at first position inside brackets '
        'should select line inside.', () async {
      await _assertGetRangesToPosition(
        <String>[' [ ]', ' { } ', '( ) '],
        2,
        3,
        <String>[
          '[1,1 -> 3,5]',
          '[2,1 -> 2,6]', // line w/ triava
          '[2,2 -> 2,5]', // {} inside, line w/o triva
          '[2,3 -> 2,4]', // {} inside
        ],
      );
    });

    test('getRangesToPosition #40658. Cursor in empty brackets should reveal '
        'brackets first.', () async {
      await _assertGetRangesToPosition(
        <String>[' [] ', ' { } ', '  ( ) '],
        1,
        3,
        <String>[
          '[1,1 -> 3,7]', // all
          '[1,1 -> 1,5]', // line w/ trival
          '[1,2 -> 1,4]', // [] outside, line w/o trival
          '[1,3 -> 1,3]', // [] inside
        ],
      );
    });

    test('getRangesToPosition #40658. Tokens before bracket will be revealed '
        'first.', () async {
      await _assertGetRangesToPosition(
        <String>['  [] ', ' { } ', 'selectthis( ) '],
        3,
        11,
        <String>[
          '[1,1 -> 3,15]', // all
          '[3,1 -> 3,15]', // line w/ trivia
          '[3,1 -> 3,14]', // line w/o trivia
          '[3,1 -> 3,11]', // word
        ],
      );
    });

    test("Smart select: only add line ranges if they're contained by the next "
        'range #73850', () async {
      final SelectionRangeService service = SelectionRangeService();
      service.registry.register(
        selector: const LanguageSelector.language('mockJSMode'),
        provider: _FixedRangeProvider(<SelectionRange>[
          SelectionRange(range: Range(1, 10, 1, 11)),
          SelectionRange(range: Range(1, 10, 3, 2)),
          SelectionRange(range: Range(1, 1, 3, 2)),
        ]),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'type T = {\n\tx: number\n}',
        languageId: 'mockJSMode',
        languageConfigurations: _mockJSLanguages(),
        selectionRangeService: service,
      );
      final List<List<Range>> chains = await controller.selectionRangeService
          .provideSelectionRanges(
            controller: controller,
            positions: const <Position>[Position(1, 10)],
            options: const SelectionRangesOptions(),
          );
      expect(
        <String>[for (final Range range in chains.single) range.toString()],
        <String>[
          '[1,1 -> 3,2]', // all
          '[1,10 -> 3,2]', // { ... }
          '[1,10 -> 1,11]', // {
        ].reversed.toList(),
      );
      controller.dispose();
    });
  });
}
