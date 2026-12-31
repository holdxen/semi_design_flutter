// Wave132: input-bridge auto-closing parity with the controller's cached
// `CursorConfiguration` snapshot.
//
// The single-cursor widget typing path used to read the language
// configuration lazily and only matched single-character opening tokens
// (`pair.open != inserted`). This suite covers the upstream-derived behavior
// now shared with the controller multi-cursor path:
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:215-315` —
//     `AutoClosingOpenCharTypeOperation.getAutoClosingPair`: quote / bracket /
//     comment classification via `blockCommentStartToken`,
//     `shouldAutoCloseBefore`, balance, word-character quote guard.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:366-402` —
//     `_findAutoClosingPairOpen`: longest opening token ending in the typed
//     character with `beforeText` tested against the line prefix + typed char.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:430-487` —
//     `SurroundSelectionOperation` (`surroundingPairs` / `autoSurround`).
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:1048-1088` —
//     `isAutoClosingOvertype`.
//   * `src/vs/editor/common/cursor/cursorDeleteOperations.ts:69-160` —
//     `isAutoClosingPairDelete` (single-character pairs only).
//
// HTML's real configuration (`extensions/html/language-configuration.json`)
// contributes `{ "open": "<!--", "close": "-->", "notIn": ["comment",
// "string"] }` and `blockComment: ["<!--", "-->"]`; the fixtures below mirror
// the pair and comment rule. The `notIn` token gate is exercised with the
// scope-derived token type approximation used by the wave130 controller tests.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart'
    show Monaco;
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

Future<void> _pumpEditor(
  WidgetTester tester,
  MonacoEditorController controller,
  FocusNode focus, {
  Monaco? monaco,
}) async {
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(controller: controller, focusNode: focus, monaco: monaco),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
}

void _input(
  WidgetTester tester,
  String text, {
  int? caret,
  TextRange? composing,
}) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
      composing: composing ?? TextRange.empty,
    ),
  );
}

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

/// The subset of `extensions/html/language-configuration.json` relevant to
/// auto-closing: the block comment token and the `<!--` / `-->` pair.
const LanguageConfiguration _htmlCommentConfiguration = LanguageConfiguration(
  comments: CommentRule(
    blockComment: BlockCommentConfig(start: '<!--', end: '-->'),
  ),
  autoClosingPairs: <CharacterPair>[
    CharacterPair('<!--', '-->', notIn: <String>['comment', 'string']),
  ],
);

LanguageConfigurationRegistry _htmlRegistry() =>
    LanguageConfigurationRegistry()
      ..register('html', _htmlCommentConfiguration);

/// Scope tokenizer matching the wave130 `notIn` tests: a line starting with
/// `//` is a comment token, a line starting with `"` a string token, and
/// everything else is `Other`.
class _ScopeTokenizer extends StatefulTokenizationSupport<TokenizerState> {
  const _ScopeTokenizer();

  @override
  String get languageId => 'notinlang';

  @override
  String get tokenPostfix => 'ni';

  @override
  TokenizerState get initialState => const _PlainTokenizerState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    TokenizerState state,
  ) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: 'ni',
    );
    if (line.startsWith('//')) {
      builder.add(0, line.length, 'comment');
    } else if (line.startsWith('"')) {
      builder.add(0, line.length, 'string');
    }
    return TokenizationLineResult(tokens: builder.build(), endState: state);
  }
}

class _PlainTokenizerState extends TokenizerState {
  const _PlainTokenizerState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _PlainTokenizerState;
}

void main() {
  group('HTML comment pair via single-cursor typing', () {
    testWidgets('typing `<!--` auto-closes with `-->` and keeps the caret '
        'between open and close', (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        languageId: 'html',
        languageConfigurations: _htmlRegistry(),
        options: MonacoEditorOptions(detectIndentation: false),
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await _pumpEditor(tester, controller, focus);

      _input(tester, '<', caret: 1);
      await tester.pump();
      expect(controller.value, '<');
      expect(controller.primarySelection, caret(1, 2));

      _input(tester, '<!', caret: 2);
      await tester.pump();
      expect(controller.value, '<!');

      _input(tester, '<!-', caret: 3);
      await tester.pump();
      expect(controller.value, '<!-');

      // The final `-` completes the multi-character opening token: the typed
      // character is already in the platform text and only the closing `-->`
      // is inserted after it (upstream `TypeWithAutoClosingCommand` with
      // `insertOpenCharacter: false`).
      _input(tester, '<!--', caret: 4);
      await tester.pump();
      expect(controller.value, '<!---->');
      expect(controller.primarySelection, caret(1, 5));

      // The platform editing state is synced back to the auto-closed document.
      final Map<String, dynamic>? editingState =
          tester.testTextInput.editingState;
      expect(editingState?['text'], '<!---->');
      expect(editingState?['selectionBase'], 4);
      expect(editingState?['selectionExtent'], 4);
    });

    testWidgets('the existing close token is reused instead of duplicated', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '<!--->',
        languageId: 'html',
        languageConfigurations: _htmlRegistry(),
        options: MonacoEditorOptions(detectIndentation: false),
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      controller.setSelections(<Selection>[caret(1, 4)]);
      await _pumpEditor(tester, controller, focus);

      // Caret after `<!-` with a `-->` already following; typing the last `-`
      // only completes the opener.
      _input(tester, '<!---->', caret: 4);
      await tester.pump();
      expect(controller.value, '<!---->');
      expect(controller.primarySelection, caret(1, 5));
    });

    testWidgets('composition end completing `<!--` still auto-closes', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '<!-',
        languageId: 'html',
        languageConfigurations: _htmlRegistry(),
        options: MonacoEditorOptions(detectIndentation: false),
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      controller.setSelections(<Selection>[caret(1, 4)]);
      await _pumpEditor(tester, controller, focus);

      // Deferred composition stages the final `-` in the input layer.
      _input(
        tester,
        '<!--',
        caret: 4,
        composing: const TextRange(start: 3, end: 4),
      );
      await tester.pump();
      expect(controller.value, '<!-');

      // Composition end inserts a single character (`-`), which completes the
      // multi-character opening token and inserts the close (`compositionEnd`
      // only auto-closes single-character outcomes upstream).
      _input(tester, '<!--', caret: 4);
      await tester.pump();
      expect(controller.value, '<!---->');
      expect(controller.primarySelection, caret(1, 5));
    });

    testWidgets('a multi-character keyboard edit runs the pair lookup per '
        'character (`cursor.ts:569-578`)', (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        languageId: 'html',
        languageConfigurations: _htmlRegistry(),
        options: MonacoEditorOptions(detectIndentation: false),
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await _pumpEditor(tester, controller, focus);

      // wave187: `Cursor.type` splits keyboard text per character before the
      // interceptor chain (`cursor.ts:567-578`), so `'<!--'` arrives as four
      // keystrokes and the last `-` completes the opener — the same result
      // as the stepwise typing above (`'<!---->'`, caret between, via
      // `typeAndAutoCloseWithUndoStop`, `cursorTypeEditOperations.ts:
      // 185-200`). Before wave187 this edit was applied as one insert and
      // never reached the pair lookup; the verbatim behaviour remains for
      // non-keyboard callers (`captureOvertyping: false`, pinned in
      // `keyboard_multi_char_split_test.dart`) and for composition commits.
      _input(tester, '<!--', caret: 4);
      await tester.pump();
      expect(controller.value, '<!---->');
      expect(controller.primarySelection, caret(1, 5));
    });

    testWidgets('autoClosingComments never disables the HTML comment pair', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        languageId: 'html',
        languageConfigurations: _htmlRegistry(),
        options: MonacoEditorOptions(
          detectIndentation: false,
          extraOptions: const <String, Object?>{'autoClosingComments': 'never'},
        ),
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await _pumpEditor(tester, controller, focus);

      _input(tester, '<', caret: 1);
      await tester.pump();
      _input(tester, '<!', caret: 2);
      await tester.pump();
      _input(tester, '<!-', caret: 3);
      await tester.pump();
      _input(tester, '<!--', caret: 4);
      await tester.pump();
      expect(controller.value, '<!--');
      expect(controller.primarySelection, caret(1, 5));
    });

    testWidgets('the comment pair follows autoClosingComments, not '
        'autoClosingBrackets', (WidgetTester tester) async {
      // `autoClosingBrackets: never` must leave the comment pair enabled:
      // `getAutoClosingPair` classifies `<!--` via `blockCommentStartToken`
      // and reads `autoClosingComments` instead.
      final MonacoEditorController bracketsNever = MonacoEditorController(
        text: '',
        languageId: 'html',
        languageConfigurations: _htmlRegistry(),
        options: MonacoEditorOptions(
          detectIndentation: false,
          autoClosingBrackets: MonacoAutoClosingBehavior.never,
        ),
      );
      final FocusNode bracketsFocus = FocusNode();
      addTearDown(bracketsNever.dispose);
      addTearDown(bracketsFocus.dispose);
      await _pumpEditor(tester, bracketsNever, bracketsFocus);

      _input(tester, '<', caret: 1);
      await tester.pump();
      _input(tester, '<!', caret: 2);
      await tester.pump();
      _input(tester, '<!-', caret: 3);
      await tester.pump();
      _input(tester, '<!--', caret: 4);
      await tester.pump();
      expect(bracketsNever.value, '<!---->');
      expect(bracketsNever.primarySelection, caret(1, 5));

      // `autoClosingComments: always` ignores the following character, while
      // the default `languageDefined` predicate declines before `x`.
      final MonacoEditorController commentsAlways = MonacoEditorController(
        text: '<!-x',
        languageId: 'html',
        languageConfigurations: _htmlRegistry(),
        options: MonacoEditorOptions(
          detectIndentation: false,
          extraOptions: const <String, Object?>{
            'autoClosingComments': 'always',
          },
        ),
      );
      final FocusNode alwaysFocus = FocusNode();
      addTearDown(commentsAlways.dispose);
      addTearDown(alwaysFocus.dispose);
      commentsAlways.setSelections(<Selection>[caret(1, 4)]);
      await _pumpEditor(tester, commentsAlways, alwaysFocus);

      _input(tester, '<!--x', caret: 4);
      await tester.pump();
      expect(commentsAlways.value, '<!---->x');
      expect(commentsAlways.primarySelection, caret(1, 5));

      final MonacoEditorController commentsLanguageDefined =
          MonacoEditorController(
            text: '<!-x',
            languageId: 'html',
            languageConfigurations: _htmlRegistry(),
            options: MonacoEditorOptions(detectIndentation: false),
          );
      final FocusNode languageFocus = FocusNode();
      addTearDown(commentsLanguageDefined.dispose);
      addTearDown(languageFocus.dispose);
      commentsLanguageDefined.setSelections(<Selection>[caret(1, 4)]);
      await _pumpEditor(tester, commentsLanguageDefined, languageFocus);

      _input(tester, '<!--x', caret: 4);
      await tester.pump();
      expect(commentsLanguageDefined.value, '<!--x');
      expect(commentsLanguageDefined.primarySelection, caret(1, 5));
    });

    testWidgets('backspace between the auto-closed comment pair deletes only '
        'the typed character', (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        languageId: 'html',
        languageConfigurations: _htmlRegistry(),
        options: MonacoEditorOptions(detectIndentation: false),
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await _pumpEditor(tester, controller, focus);

      _input(tester, '<', caret: 1);
      await tester.pump();
      _input(tester, '<!', caret: 2);
      await tester.pump();
      _input(tester, '<!-', caret: 3);
      await tester.pump();
      _input(tester, '<!--', caret: 4);
      await tester.pump();
      expect(controller.value, '<!---->');

      // Backspace at the caret (offset 4) removes the last `-` of `<!--`; the
      // pair delete only handles single-character pairs, like upstream
      // `isAutoClosingPairDelete` (`candidate.open === character`).
      _input(tester, '<!--->', caret: 3);
      await tester.pump();
      expect(controller.value, '<!--->');
      expect(controller.primarySelection, caret(1, 4));
    });
  });

  testWidgets('beforeText gates a closing pair on the line prefix', (
    WidgetTester tester,
  ) async {
    const LanguageConfiguration configuration = LanguageConfiguration(
      autoClosingPairs: <CharacterPair>[
        CharacterPair('(', ')', beforeText: r'^foo\('),
      ],
    );
    final LanguageConfigurationRegistry registry =
        LanguageConfigurationRegistry()..register('beforetext', configuration);
    final MonacoEditorController matching = MonacoEditorController(
      text: 'fo',
      languageId: 'beforetext',
      languageConfigurations: registry,
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode matchingFocus = FocusNode();
    addTearDown(matching.dispose);
    addTearDown(matchingFocus.dispose);
    matching.setSelections(<Selection>[caret(1, 3)]);
    await _pumpEditor(tester, matching, matchingFocus);

    _input(tester, 'foo', caret: 3);
    await tester.pump();
    expect(matching.value, 'foo');
    _input(tester, 'foo(', caret: 4);
    await tester.pump();
    expect(matching.value, 'foo()');
    expect(matching.primarySelection, caret(1, 5));

    final MonacoEditorController other = MonacoEditorController(
      text: 'bar',
      languageId: 'beforetext',
      languageConfigurations: registry,
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode otherFocus = FocusNode();
    addTearDown(other.dispose);
    addTearDown(otherFocus.dispose);
    other.setSelections(<Selection>[caret(1, 4)]);
    await _pumpEditor(tester, other, otherFocus);

    _input(tester, 'bar(', caret: 4);
    await tester.pump();
    expect(other.value, 'bar(');
    expect(other.primarySelection, caret(1, 5));
  });

  testWidgets('notIn blocks auto-closing inside a comment token', (
    WidgetTester tester,
  ) async {
    final LanguageConfigurationRegistry registry =
        LanguageConfigurationRegistry()..register(
          'notinlang',
          const LanguageConfiguration(
            autoClosingPairs: <CharacterPair>[
              CharacterPair('(', ')', notIn: <String>['comment']),
            ],
          ),
        );
    final MonacoEditorController comment = MonacoEditorController(
      text: '// ',
      languageId: 'notinlang',
      languageConfigurations: registry,
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);
    monaco.tokenizers.register('notinlang', const _ScopeTokenizer());
    final FocusNode commentFocus = FocusNode();
    addTearDown(comment.dispose);
    addTearDown(commentFocus.dispose);
    comment.setSelections(<Selection>[caret(1, 4)]);
    await _pumpEditor(tester, comment, commentFocus, monaco: monaco);

    _input(tester, '// (', caret: 4);
    await tester.pump();
    expect(comment.value, '// (');
    expect(comment.primarySelection, caret(1, 5));

    final MonacoEditorController plain = MonacoEditorController(
      text: 'ab ',
      languageId: 'notinlang',
      languageConfigurations: registry,
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode plainFocus = FocusNode();
    addTearDown(plain.dispose);
    addTearDown(plainFocus.dispose);
    plain.setSelections(<Selection>[caret(1, 4)]);
    await _pumpEditor(tester, plain, plainFocus, monaco: monaco);

    _input(tester, 'ab (', caret: 4);
    await tester.pump();
    expect(plain.value, 'ab ()');
    expect(plain.primarySelection, caret(1, 5));
  });

  testWidgets('bracket balance is honored for bridge auto-closing', (
    WidgetTester tester,
  ) async {
    // An unmatched `)` after the caret declines the new `(` pair, even though
    // a space follows the caret (`shouldAutoCloseBefore` would allow it).
    final MonacoEditorController unmatched = MonacoEditorController(
      text: 'a ) b',
      languageId: 'dart',
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode unmatchedFocus = FocusNode();
    addTearDown(unmatched.dispose);
    addTearDown(unmatchedFocus.dispose);
    unmatched.setSelections(<Selection>[caret(1, 2)]);
    await _pumpEditor(tester, unmatched, unmatchedFocus);

    _input(tester, 'a( ) b', caret: 2);
    await tester.pump();
    expect(unmatched.value, 'a( ) b');
    expect(unmatched.primarySelection, caret(1, 3));

    // Balanced text after the caret lets the pair close.
    final MonacoEditorController balanced = MonacoEditorController(
      text: 'a  b',
      languageId: 'dart',
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode balancedFocus = FocusNode();
    addTearDown(balanced.dispose);
    addTearDown(balancedFocus.dispose);
    balanced.setSelections(<Selection>[caret(1, 2)]);
    await _pumpEditor(tester, balanced, balancedFocus);

    _input(tester, 'a(  b', caret: 2);
    await tester.pump();
    expect(balanced.value, 'a()  b');
    expect(balanced.primarySelection, caret(1, 3));
  });

  testWidgets('single-cursor bridge matches the multi-cursor controller on '
      'multiple lines', (WidgetTester tester) async {
    // Single cursor, typed one line after the other through the bridge.
    final MonacoEditorController single = MonacoEditorController(
      text: '<!-\n<!-',
      languageId: 'html',
      languageConfigurations: _htmlRegistry(),
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode singleFocus = FocusNode();
    addTearDown(single.dispose);
    addTearDown(singleFocus.dispose);
    single.setSelections(<Selection>[caret(1, 4)]);
    await _pumpEditor(tester, single, singleFocus);

    _input(tester, '<!--\n<!-', caret: 4);
    await tester.pump();
    expect(single.value, '<!---->\n<!-');
    expect(single.primarySelection, caret(1, 5));

    single.setSelections(<Selection>[caret(2, 4)]);
    _input(tester, '<!---->\n<!--', caret: 12);
    await tester.pump();
    expect(single.value, '<!---->\n<!---->');
    expect(single.primarySelection, caret(2, 5));

    // Two cursors: the controller closes the comment pair at both positions;
    // the bridge then syncs the platform editing state back to the result.
    final MonacoEditorController multi = MonacoEditorController(
      text: '<!-\n<!-',
      languageId: 'html',
      languageConfigurations: _htmlRegistry(),
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode multiFocus = FocusNode();
    addTearDown(multi.dispose);
    addTearDown(multiFocus.dispose);
    multi.setSelections(<Selection>[caret(1, 4), caret(2, 4)]);
    await _pumpEditor(tester, multi, multiFocus);

    _input(tester, '<!--\n<!-', caret: 4);
    await tester.pump();
    expect(multi.value, '<!---->\n<!---->');
    expect(multi.selections, <Selection>[caret(1, 5), caret(2, 5)]);
    expect(tester.testTextInput.editingState?['text'], '<!---->\n<!---->');
    expect(tester.testTextInput.editingState?['selectionBase'], 4);

    // A direct controller multi-cursor edit produces the same document and
    // selections for the two lines as the sequential single-cursor typing.
    final MonacoEditorController direct = MonacoEditorController(
      text: '<!-\n<!-',
      languageId: 'html',
      languageConfigurations: _htmlRegistry(),
      options: MonacoEditorOptions(detectIndentation: false),
    );
    addTearDown(direct.dispose);
    direct.setSelections(<Selection>[caret(1, 4), caret(2, 4)]);
    direct.applyTextInput(
      '<!--\n<!-',
      selectionAnchorOffset: 4,
      selectionExtentOffset: 4,
    );
    expect(direct.value, single.value);
    expect(direct.selections, <Selection>[caret(1, 5), caret(2, 5)]);
  });

  testWidgets('multi-cursor single-character auto-closing via the bridge '
      'stays in sync', (WidgetTester tester) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb',
      languageId: 'dart',
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[caret(1, 2), caret(2, 2)]);
    await _pumpEditor(tester, controller, focus);

    _input(tester, 'a(\nb', caret: 2);
    await tester.pump();
    expect(controller.value, 'a()\nb()');
    expect(controller.selections, <Selection>[caret(1, 3), caret(2, 3)]);
    expect(tester.testTextInput.editingState?['text'], 'a()\nb()');
  });

  testWidgets('autoClosingBrackets and autoClosingQuotes options apply to '
      'single-cursor typing', (WidgetTester tester) async {
    final MonacoEditorController bracketsNever = MonacoEditorController(
      text: '',
      languageId: 'dart',
      options: MonacoEditorOptions(
        detectIndentation: false,
        autoClosingBrackets: MonacoAutoClosingBehavior.never,
      ),
    );
    final FocusNode bracketsFocus = FocusNode();
    addTearDown(bracketsNever.dispose);
    addTearDown(bracketsFocus.dispose);
    await _pumpEditor(tester, bracketsNever, bracketsFocus);

    _input(tester, '(', caret: 1);
    await tester.pump();
    expect(bracketsNever.value, '(');
    expect(bracketsNever.primarySelection, caret(1, 2));

    // Quotes keep their own `languageDefined` strategy.
    bracketsNever.value = '';
    bracketsNever.setSelections(<Selection>[caret(1, 1)]);
    _input(tester, "'", caret: 1);
    await tester.pump();
    expect(bracketsNever.value, "''");
    expect(bracketsNever.primarySelection, caret(1, 2));

    final MonacoEditorController quotesNever = MonacoEditorController(
      text: '',
      languageId: 'dart',
      options: MonacoEditorOptions(
        detectIndentation: false,
        autoClosingQuotes: MonacoAutoClosingBehavior.never,
      ),
    );
    final FocusNode quotesFocus = FocusNode();
    addTearDown(quotesNever.dispose);
    addTearDown(quotesFocus.dispose);
    await _pumpEditor(tester, quotesNever, quotesFocus);

    _input(tester, '(', caret: 1);
    await tester.pump();
    expect(quotesNever.value, '()');

    quotesNever.value = '';
    quotesNever.setSelections(<Selection>[caret(1, 1)]);
    _input(tester, "'", caret: 1);
    await tester.pump();
    expect(quotesNever.value, "'");
    expect(quotesNever.primarySelection, caret(1, 2));
  });

  testWidgets('the quote word-character guard uses the cached '
      'wordSeparators option', (WidgetTester tester) async {
    // Default separators: `o` is a word character, so `foo'` does not close.
    final MonacoEditorController defaultSeparators = MonacoEditorController(
      text: 'foo',
      languageId: 'dart',
      options: MonacoEditorOptions(detectIndentation: false),
    );
    final FocusNode defaultFocus = FocusNode();
    addTearDown(defaultSeparators.dispose);
    addTearDown(defaultFocus.dispose);
    defaultSeparators.setSelections(<Selection>[caret(1, 4)]);
    await _pumpEditor(tester, defaultSeparators, defaultFocus);

    _input(tester, "foo'", caret: 4);
    await tester.pump();
    expect(defaultSeparators.value, "foo'");
    expect(defaultSeparators.primarySelection, caret(1, 5));

    // `o` as a separator: the guard lets the quote pair close.
    final MonacoEditorController oIsSeparator = MonacoEditorController(
      text: 'foo',
      languageId: 'dart',
      options: MonacoEditorOptions(
        detectIndentation: false,
        wordSeparators: 'o',
      ),
    );
    final FocusNode separatorFocus = FocusNode();
    addTearDown(oIsSeparator.dispose);
    addTearDown(separatorFocus.dispose);
    oIsSeparator.setSelections(<Selection>[caret(1, 4)]);
    await _pumpEditor(tester, oIsSeparator, separatorFocus);

    _input(tester, "foo'", caret: 4);
    await tester.pump();
    expect(oIsSeparator.value, "foo''");
    expect(oIsSeparator.primarySelection, caret(1, 5));
  });

  testWidgets('autoClosingDelete strategies apply to bridge backspace', (
    WidgetTester tester,
  ) async {
    // `never`: the auto-inserted pair stays on a single-character backspace.
    final MonacoEditorController never = MonacoEditorController(
      text: '',
      languageId: 'dart',
      options: MonacoEditorOptions(
        detectIndentation: false,
        extraOptions: const <String, Object?>{'autoClosingDelete': 'never'},
      ),
    );
    final FocusNode neverFocus = FocusNode();
    addTearDown(never.dispose);
    addTearDown(neverFocus.dispose);
    await _pumpEditor(tester, never, neverFocus);

    _input(tester, '(', caret: 1);
    await tester.pump();
    expect(never.value, '()');
    _input(tester, ')', caret: 0);
    await tester.pump();
    expect(never.value, ')');
    expect(never.primarySelection, caret(1, 1));

    // `always`: even a user-typed pair deletes together when backspaced
    // between the two characters.
    final MonacoEditorController always = MonacoEditorController(
      text: '()',
      languageId: 'dart',
      options: MonacoEditorOptions(
        detectIndentation: false,
        extraOptions: const <String, Object?>{'autoClosingDelete': 'always'},
      ),
    );
    final FocusNode alwaysFocus = FocusNode();
    addTearDown(always.dispose);
    addTearDown(alwaysFocus.dispose);
    always.setSelections(<Selection>[caret(1, 2)]);
    await _pumpEditor(tester, always, alwaysFocus);

    _input(tester, ')', caret: 0);
    await tester.pump();
    expect(always.value, '');
    expect(always.primarySelection, caret(1, 1));
  });
}
