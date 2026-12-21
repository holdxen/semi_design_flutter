// Upstream-derived widget tests for the `quickSuggestions` token category path
// (`SuggestModel._doTriggerQuickSuggest`, `suggestModel.ts:405-434`):
//
// ```ts
// model.tokenization.tokenizeIfCheap(pos.lineNumber);
// const lineTokens = model.tokenization.getLineTokens(pos.lineNumber);
// const tokenType = lineTokens.getStandardTokenType(
//   lineTokens.findTokenIndexAtOffset(Math.max(pos.column - 1 - 1, 0)));
// const value = QuickSuggestionsOptions.valueFor(config, tokenType);
// ```
//
// and `LineContext.shouldAutoTrigger` (`suggestModel.ts:67-74`), which calls
// `tokenizeIfCheap` before the word checks.
//
// The widget now prefers the projection model's bound `TextModelTokenization`
// (`_viewModel.model.tokenization`, bound to `_monaco.tokenizers` in
// `_rebuildViewModel`): `tokenizeIfCheap` only tokenizes a cheap line (the
// accurate line or the short first invalid line, upstream
// `isCheapToTokenize`), then the read returns cached line tokens or the default
// whole-line `Other` stream. No full-document synchronous tokenization happens
// on the token-category path; only the fallback (no bound model tokenization)
// still uses the registry's document `safeTokenize`.
//
// Counting tokenizers make "reused line cache / only the caret line was
// tokenized / not tokenized at all" observable together with the widget
// eligibility result.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _CategoryState extends TokenizerState {
  const _CategoryState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _CategoryState;
}

/// `// ...` to the end of the line is a comment typed [commentType]; a line's
/// `'...` (terminated or not) is a string typed [stringType]. A line with
/// neither is one `text` token (`Other`). Counts `tokenizeLine` calls and
/// records the tokenized line contents.
class _CountingCategoryTokenizer
    extends StatefulTokenizationSupport<TokenizerState> {
  _CountingCategoryTokenizer(this.languageId, {this.commentType = 'comment'});

  @override
  final String languageId;

  final String commentType;

  int calls = 0;
  final List<String> tokenizedLines = <String>[];

  @override
  String get tokenPostfix => 'ct';

  @override
  TokenizerState get initialState => const _CategoryState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    TokenizerState state,
  ) {
    calls++;
    tokenizedLines.add(line);
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: tokenPostfix,
    );
    if (line.isNotEmpty) {
      final int commentAt = line.indexOf('//');
      final int quoteAt = line.indexOf("'");
      if (commentAt >= 0 && (quoteAt < 0 || commentAt < quoteAt)) {
        builder.add(0, commentAt, 'text');
        builder.add(commentAt, line.length, commentType);
      } else if (quoteAt >= 0) {
        builder.add(0, quoteAt, 'text');
        builder.add(quoteAt, line.length, 'string');
      } else {
        builder.add(0, line.length, 'text');
      }
    }
    return TokenizationLineResult(tokens: builder.build(), endState: state);
  }
}

/// Always answers `hello` for the word being typed.
class _HelloProvider implements CompletionProvider {
  const _HelloProvider();

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    final WordAtPosition? word = getWordAtPosition(model, position);
    return CompletionList(
      items: <CompletionItem>[
        CompletionItem(
          label: 'hello',
          range: word == null
              ? null
              : Range(
                  position.lineNumber,
                  word.startColumn,
                  position.lineNumber,
                  word.endColumn,
                ),
        ),
      ],
    );
  }
}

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

void _input(WidgetTester tester, String text) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
      composing: TextRange.empty,
    ),
  );
}

Finder get _suggestWidget =>
    find.byKey(const ValueKey<String>('monaco-suggest'));

const Duration _settle = Duration(milliseconds: 40);

/// Types [typed] at the end of [text] and lets quick suggest settle.
Future<void> _type(WidgetTester tester, String text, String typed) async {
  _input(tester, '$text$typed');
  await tester.pump();
  await tester.pump(_settle);
  await tester.pump();
}

class _Harness {
  _Harness({
    required this.controller,
    required this.monaco,
    required this.tokenizer,
    required this.state,
    required this.focus,
    required this.service,
  });

  final MonacoEditorController controller;
  final Monaco monaco;
  final _CountingCategoryTokenizer tokenizer;
  final SemiCodeEditorStateOf state;
  final FocusNode focus;
  final CompletionService service;
}

Future<_Harness> _mount(
  WidgetTester tester, {
  required String languageId,
  required String text,
  required _CountingCategoryTokenizer tokenizer,
  Object? quickSuggestions,
  int delay = 10,
  List<String> extraCompletionLanguages = const <String>[],
}) async {
  final MonacoEditorOptions options = quickSuggestions == null
      ? MonacoEditorOptions(quickSuggestionsDelay: delay)
      : MonacoEditorOptions(
          quickSuggestionsDelay: delay,
          quickSuggestions: quickSuggestions,
        );
  final Monaco monaco = Monaco();
  addTearDown(monaco.dispose);
  monaco.tokenizers.register(languageId, tokenizer);
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    options: options,
  );
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  final CompletionService service = CompletionService()
    ..registry.register(
      selector: LanguageSelector.language(languageId),
      provider: const _HelloProvider(),
    );
  for (final String language in extraCompletionLanguages) {
    service.registry.register(
      selector: LanguageSelector.language(language),
      provider: const _HelloProvider(),
    );
  }
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        completionService: service,
        monaco: monaco,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
    find.byType(SemiCodeEditor),
  );
  return _Harness(
    controller: controller,
    monaco: monaco,
    tokenizer: tokenizer,
    state: state,
    focus: focus,
    service: service,
  );
}

void main() {
  group('bound model tokenization (tokenizeIfCheap + cached line tokens)', () {
    testWidgets(
      'a comment on a cached multiline prefix reuses lines and tokenizes only the caret line',
      (WidgetTester tester) async {
        final _CountingCategoryTokenizer tokenizer = _CountingCategoryTokenizer(
          'ct',
        );
        const String before = 'a = 1;\nb = 2;\nc = 3;\n// hel';
        final _Harness harness = await _mount(
          tester,
          languageId: 'ct',
          text: before,
          tokenizer: tokenizer,
        );
        final TextModelTokenization tokenization =
            harness.state.textModelForTest.tokenization;

        // Warm the prefix the upstream background tokenizer would have
        // reached before the user types: lines 1..3 are accurate, line 4 is the
        // short first invalid line (`isCheapToTokenize(4) == true`).
        tokenization.forceTokenization(3);
        expect(tokenizer.calls, 3);
        expect(tokenizer.tokenizedLines, <String>[
          'a = 1;',
          'b = 2;',
          'c = 3;',
        ]);
        expect(tokenization.hasAccurateTokensForLine(3), isTrue);
        expect(tokenization.isCheapToTokenize(4), isTrue);

        await _type(tester, before, 'l');

        // Comment -> `comments: 'off'` -> no widget.
        expect(_suggestWidget, findsNothing);
        // Only line 4 was tokenized; the cached lines 1..3 were reused.
        expect(tokenizer.calls, 4);
        expect(tokenizer.tokenizedLines.last, '// hell');
        expect(tokenization.hasAccurateTokensForLine(4), isTrue);
        final ModelLineTokens line4 = tokenization
            .getLineTokensWithoutTokenizing(4);
        expect(
          line4.tokens.any((TokenizedToken t) => t.type.contains('comment')),
          isTrue,
        );
      },
    );

    testWidgets(
      'a string on a cached multiline prefix reuses lines and keeps strings off',
      (WidgetTester tester) async {
        final _CountingCategoryTokenizer tokenizer = _CountingCategoryTokenizer(
          'ct',
        );
        const String before = "a = 1;\nb = 2;\nx = 'hel";
        final _Harness harness = await _mount(
          tester,
          languageId: 'ct',
          text: before,
          tokenizer: tokenizer,
        );
        final TextModelTokenization tokenization =
            harness.state.textModelForTest.tokenization;
        tokenization.forceTokenization(2);
        expect(tokenizer.calls, 2);
        expect(tokenization.isCheapToTokenize(3), isTrue);

        await _type(tester, before, 'l');

        // String -> `strings: 'off'` -> no widget.
        expect(_suggestWidget, findsNothing);
        expect(tokenizer.calls, 3);
        expect(tokenizer.tokenizedLines.last, "x = 'hell");
        final ModelLineTokens line3 = tokenization
            .getLineTokensWithoutTokenizing(3);
        expect(
          line3.tokens.any((TokenizedToken t) => t.type.contains('string')),
          isTrue,
        );
      },
    );

    testWidgets(
      'a non-cheap line is not tokenized; the default Other stream keeps quick suggestions eligible',
      (WidgetTester tester) async {
        final _CountingCategoryTokenizer tokenizer = _CountingCategoryTokenizer(
          'ct',
        );
        const String before = 'a = 1;\nb = 2;\n// hel';
        final _Harness harness = await _mount(
          tester,
          languageId: 'ct',
          text: before,
          tokenizer: tokenizer,
        );
        final TextModelTokenization tokenization =
            harness.state.textModelForTest.tokenization;
        expect(tokenizer.calls, 0);

        await _type(tester, before, 'l');

        // Nothing warmed the prefix: line 3's start state is line 2's end
        // state, which is not known, so line 3 is not cheap (upstream
        // `isCheapToTokenize(3) == false`). `tokenizeIfCheap` leaves the store
        // untouched; the read is upstream `ContiguousTokensStore.getTokens`'
        // default whole-line Other token. `other: 'offWhenInlineCompletions'`
        // without an inline provider therefore opens the widget.
        expect(tokenizer.calls, 0);
        expect(tokenization.hasAccurateTokensForLine(3), isFalse);
        expect(tokenization.isCheapToTokenize(3), isFalse);
        final ModelLineTokens line3 = tokenization
            .getLineTokensWithoutTokenizing(3);
        expect(line3.tokens, hasLength(1));
        expect(line3.tokens.single.startIndex, 0);
        expect(line3.tokens.single.endIndex, '// hell'.length);
        expect(line3.tokens.single.type, 'text');
        expect(_suggestWidget, findsOneWidget);
      },
    );
  });

  group('fallback and invalidation', () {
    testWidgets(
      'an unbound model tokenization falls back to the registry safeTokenize document path',
      (WidgetTester tester) async {
        final _CountingCategoryTokenizer tokenizer = _CountingCategoryTokenizer(
          'ct',
        );
        const String before = 'a = 1;\nb = 2;\nc = 3;\n// hel';
        final _Harness harness = await _mount(
          tester,
          languageId: 'ct',
          text: before,
          tokenizer: tokenizer,
        );
        final TextModelTokenization tokenization =
            harness.state.textModelForTest.tokenization;
        expect(tokenizer.calls, 0);
        tokenization.unbindTokenizationRegistry();
        expect(tokenization.tokenizationRegistry, isNull);

        await _type(tester, before, 'l');

        // No bound model tokenization -> registry `safeTokenize` tokenizes the
        // whole document and still classifies the comment; the widget stays
        // hidden because `comments: 'off'`.
        expect(_suggestWidget, findsNothing);
        expect(tokenizer.calls, 4);
        expect(tokenizer.tokenizedLines, <String>[
          'a = 1;',
          'b = 2;',
          'c = 3;',
          '// hell',
        ]);
        // The fallback did not populate the model store.
        expect(tokenization.hasAccurateTokensForLine(4), isFalse);
      },
    );

    testWidgets(
      'switching the language clears the cache and adopts the new tokenizer',
      (WidgetTester tester) async {
        final _CountingCategoryTokenizer tokenizerA =
            _CountingCategoryTokenizer('cta');
        final _CountingCategoryTokenizer tokenizerB =
            _CountingCategoryTokenizer('ctb', commentType: 'keyword');
        final _Harness harness = await _mount(
          tester,
          languageId: 'cta',
          text: '// hel',
          tokenizer: tokenizerA,
          extraCompletionLanguages: const <String>['ctb'],
        );
        final TextModelTokenization tokenization =
            harness.state.textModelForTest.tokenization;

        await _type(tester, '// hel', 'l');
        // `// hell` is a comment -> comments off -> no widget.
        expect(_suggestWidget, findsNothing);
        expect(tokenizerA.calls, 1);

        harness.monaco.tokenizers.register('ctb', tokenizerB);
        harness.controller.languageId = 'ctb';
        await tester.pump();

        // `TextModel.setLanguage` resets tokens; the bound tokenization then
        // adopts the new language's support.
        expect(harness.state.textModelForTest.languageId, 'ctb');
        expect(
          tokenization.tokenizationRegistry,
          same(harness.monaco.tokenizers),
        );
        expect(tokenization.tokenizationSupport, same(tokenizerB));
        expect(tokenization.hasAccurateTokensForLine(1), isFalse);
        expect(tokenization.isCheapToTokenize(1), isTrue);

        await _type(tester, '// hell', 'o');

        // `keyword` is Other -> widget opens; the old language tokenizer is not
        // consulted again.
        expect(_suggestWidget, findsOneWidget);
        expect(tokenizerB.calls, 1);
        expect(tokenizerA.calls, 1);
      },
    );

    testWidgets(
      'replacing the tokenization support drops the cached tokens and reclassifies',
      (WidgetTester tester) async {
        final _CountingCategoryTokenizer tokenizerA =
            _CountingCategoryTokenizer('ct');
        final _Harness harness = await _mount(
          tester,
          languageId: 'ct',
          text: '// hel',
          tokenizer: tokenizerA,
        );
        final TextModelTokenization tokenization =
            harness.state.textModelForTest.tokenization;

        await _type(tester, '// hel', 'l');
        expect(_suggestWidget, findsNothing);
        expect(tokenizerA.calls, 1);

        // Registry support replacement -> `todo_resetTokenization`.
        final _CountingCategoryTokenizer tokenizerB =
            _CountingCategoryTokenizer('ct', commentType: 'keyword');
        harness.monaco.tokenizers.register('ct', tokenizerB);
        expect(tokenization.tokenizationSupport, same(tokenizerB));
        expect(tokenization.hasAccurateTokensForLine(1), isFalse);
        expect(tokenization.isCheapToTokenize(1), isTrue);

        await _type(tester, '// hell', 'o');
        expect(_suggestWidget, findsOneWidget);
        expect(tokenizerB.calls, 1);
        expect(tokenizerA.calls, 1);
      },
    );

    testWidgets(
      'a colour-map change flushes cached tokens; the next cheap trigger retokenizes the line',
      (WidgetTester tester) async {
        final _CountingCategoryTokenizer tokenizer = _CountingCategoryTokenizer(
          'ct',
        );
        final _Harness harness = await _mount(
          tester,
          languageId: 'ct',
          text: '// hel',
          tokenizer: tokenizer,
        );
        final TextModelTokenization tokenization =
            harness.state.textModelForTest.tokenization;

        await _type(tester, '// hel', 'l');
        expect(_suggestWidget, findsNothing);
        expect(tokenizer.calls, 1);
        expect(tokenization.hasAccurateTokensForLine(1), isTrue);

        // `setColorMap` announces every registered language; the bound part
        // flushes its cache (same-path reset as a support change).
        harness.monaco.tokenizers.setColorMap(<String?>[
          null,
          '#ffffff',
          '#000000',
        ]);
        expect(tokenization.hasAccurateTokensForLine(1), isFalse);
        expect(tokenization.isCheapToTokenize(1), isTrue);

        await _type(tester, '// hell', 'l');
        expect(_suggestWidget, findsNothing);
        expect(tokenizer.calls, 2);
        expect(tokenizer.tokenizedLines.last, '// helll');
      },
    );

    testWidgets(
      'swapping the Monaco facade rebinds the model tokenization to the new registry',
      (WidgetTester tester) async {
        final _CountingCategoryTokenizer tokenizerA =
            _CountingCategoryTokenizer('ct');
        final _Harness harness = await _mount(
          tester,
          languageId: 'ct',
          text: '// hel',
          tokenizer: tokenizerA,
        );
        final SemiCodeEditorStateOf state = harness.state;

        await _type(tester, '// hel', 'l');
        expect(_suggestWidget, findsNothing);
        expect(tokenizerA.calls, 1);

        final Monaco other = Monaco();
        addTearDown(other.dispose);
        final _CountingCategoryTokenizer tokenizerB =
            _CountingCategoryTokenizer('ct', commentType: 'keyword');
        other.tokenizers.register('ct', tokenizerB);
        await tester.pumpWidget(
          _host(
            SemiCodeEditor(
              controller: harness.controller,
              focusNode: harness.focus,
              completionService: harness.service,
              monaco: other,
            ),
          ),
        );
        await tester.pump();

        // Same widget state, new facade: the projection tokenization is bound
        // to the new facade's registry (`didUpdateWidget` rebind), not the old
        // one.
        final SemiCodeEditorStateOf newState = tester
            .state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));
        expect(identical(newState, state), isTrue);
        expect(
          newState.textModelForTest.tokenization.tokenizationRegistry,
          same(other.tokenizers),
        );
        expect(
          newState.textModelForTest.tokenization.tokenizationSupport,
          same(tokenizerB),
        );
        expect(
          newState.textModelForTest.tokenization.hasAccurateTokensForLine(1),
          isFalse,
        );

        await _type(tester, '// hell', 'o');
        expect(_suggestWidget, findsOneWidget);
        expect(tokenizerB.calls, 1);
        expect(tokenizerA.calls, 1);
      },
    );
  });
}
