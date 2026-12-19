// Upstream-derived behaviour tests for the `editor.quickSuggestions` token
// categories (`SuggestModel._doTriggerQuickSuggest`,
// `src/vs/editor/contrib/suggest/browser/suggestModel.ts:389-455`):
//
// ```ts
// const config = this._editor.getOption(EditorOption.quickSuggestions);
// if (QuickSuggestionsOptions.isAllOff(config)) { return; }        // :416-420
// let waitForInlineCompletions = false;
// if (!QuickSuggestionsOptions.isAllOn(config)) {                  // :423
//   // Check the type of the token that triggered this
//   model.tokenization.tokenizeIfCheap(pos.lineNumber);
//   const lineTokens = model.tokenization.getLineTokens(pos.lineNumber);
//   const tokenType = lineTokens.getStandardTokenType(
//     lineTokens.findTokenIndexAtOffset(Math.max(pos.column - 1 - 1, 0)));
//   const value = QuickSuggestionsOptions.valueFor(config, tokenType);
//   if (value === 'off' || value === 'inline') { return; }         // :430
//   ...
// }
// ```
//
// * `valueFor` (`suggest.ts:464-470`) picks `comments` for a Comment token,
//   `strings` for a String token and `other` for everything else.
// * The standard type of a Monarch token is `toStandardTokenType`
//   (`common/languages/supports/tokenization.ts:249-264`), which matches the
//   whole words `comment`, `string`, `regex` or `regexp` anywhere in the token
//   type — not a prefix.
// * `LineTokens.findIndexInTokensArray` (`common/tokens/lineTokens.ts:61-84`)
//   returns the first token whose end offset is at or after the probe.
// * Every check runs when the `quickSuggestionsDelay` timer fires, so the
//   option and the token are the ones current at that moment.
// * The upstream default is `{other: 'offWhenInlineCompletions', comments:
//   'off', strings: 'off'}` (`editorOptions.ts`, `EditorQuickSuggestions`), so
//   a word typed inside a comment or a string must not open quick suggest
//   unless that category says otherwise.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// `// ...` to the end of the line is a comment typed [commentType]; a line's
/// `'...` (terminated or not) is a string typed [stringType].
class _CategoryTokenizer extends StatefulTokenizationSupport<TokenizerState> {
  const _CategoryTokenizer(
    this.languageId, {
    this.commentType = 'comment',
    this.stringType = 'string',
  });

  @override
  final String languageId;

  final String commentType;
  final String stringType;

  @override
  String get tokenPostfix => 'ct';

  @override
  TokenizerState get initialState => const _CategoryState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    TokenizerState state,
  ) {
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
        builder.add(quoteAt, line.length, stringType);
      } else {
        builder.add(0, line.length, 'text');
      }
    }
    return TokenizationLineResult(tokens: builder.build(), endState: state);
  }
}

class _CategoryState extends TokenizerState {
  const _CategoryState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _CategoryState;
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

Finder get _ghost =>
    find.byKey(const ValueKey<String>('monaco-inline-completion'));

const Duration _settle = Duration(milliseconds: 40);

/// Mounts an editor on [text] whose quick suggest waits [delay] ms, answers
/// through [_HelloProvider] and tokenizes [languageId] with [commentType] /
/// [stringType].
///
/// With [useGlobalFacade] the widget gets no facade (`monaco: null`), so the
/// tokenization comes from `Monaco.instance`; otherwise a fresh facade with
/// the category tokenizer is passed.
Future<MonacoEditorController> _mount(
  WidgetTester tester, {
  required String languageId,
  String text = '',
  String commentType = 'comment',
  String stringType = 'string',
  Object? quickSuggestions,
  int delay = 10,
  bool useGlobalFacade = false,
}) async {
  final MonacoEditorOptions options = quickSuggestions == null
      ? MonacoEditorOptions(quickSuggestionsDelay: delay)
      : MonacoEditorOptions(
          quickSuggestionsDelay: delay,
          quickSuggestions: quickSuggestions,
        );
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    options: options,
  );
  addTearDown(controller.dispose);
  Monaco? facade;
  if (!useGlobalFacade) {
    facade = Monaco()
      ..tokenizers.register(
        languageId,
        _CategoryTokenizer(
          languageId,
          commentType: commentType,
          stringType: stringType,
        ),
      );
    addTearDown(facade.dispose);
  }
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  final CompletionService service = CompletionService()
    ..registry.register(
      selector: LanguageSelector.language(languageId),
      provider: const _HelloProvider(),
    );
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        completionService: service,
        monaco: facade,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return controller;
}

/// Types [typed] at the end of [text] and lets the quick suggest settle.
Future<void> _type(WidgetTester tester, String text, String typed) async {
  _input(tester, '$text$typed');
  await tester.pump();
  await tester.pump(_settle);
  await tester.pump();
}

const MonacoQuickSuggestionsOptions _commentsOn = MonacoQuickSuggestionsOptions(
  other: MonacoQuickSuggestionsValue.offWhenInlineCompletions,
  comments: MonacoQuickSuggestionsValue.on,
  strings: MonacoQuickSuggestionsValue.off,
);

void main() {
  group('default quickSuggestions (comments/strings off)', () {
    testWidgets('a word typed inside a comment does not open quick suggest', (
      WidgetTester tester,
    ) async {
      await _mount(tester, languageId: 'ct', text: '// hel');
      await _type(tester, '// hel', 'l');

      // `valueFor(config, Comment)` is `comments: 'off'` -> return.
      expect(_suggestWidget, findsNothing);
      expect(_ghost, findsNothing);
    });

    testWidgets('a word typed inside a string does not open quick suggest', (
      WidgetTester tester,
    ) async {
      await _mount(tester, languageId: 'ct', text: "x = 'hel");
      await _type(tester, "x = 'hel", 'l');

      // `valueFor(config, String)` is `strings: 'off'` -> return.
      expect(_suggestWidget, findsNothing);
      expect(_ghost, findsNothing);
    });

    testWidgets('a word typed in plain code still opens quick suggest', (
      WidgetTester tester,
    ) async {
      await _mount(tester, languageId: 'ct', text: 'x = hel');
      await _type(tester, 'x = hel', 'l');

      // `valueFor(config, Other)` is `other: 'offWhenInlineCompletions'`;
      // without an inline provider that triggers the widget.
      expect(_suggestWidget, findsOneWidget);
    });
  });

  group('enabled categories', () {
    testWidgets("comments: 'on' opens quick suggest inside a comment", (
      WidgetTester tester,
    ) async {
      await _mount(
        tester,
        languageId: 'ct',
        text: '// hel',
        quickSuggestions: _commentsOn,
      );
      await _type(tester, '// hel', 'l');

      expect(_suggestWidget, findsOneWidget);
    });

    testWidgets(
      "the 'on' shorthand (all categories on) never consults the token",
      (WidgetTester tester) async {
        await _mount(
          tester,
          languageId: 'ct',
          text: '// hel',
          commentType: 'punctuation.definition.comment',
          quickSuggestions: 'on',
        );
        await _type(tester, '// hel', 'l');

        // `!isAllOn(config)` is false, so the token check is skipped.
        expect(_suggestWidget, findsOneWidget);
      },
    );

    testWidgets("strings: 'on' opens quick suggest inside a string", (
      WidgetTester tester,
    ) async {
      await _mount(
        tester,
        languageId: 'ct',
        text: "x = 'hel",
        quickSuggestions: const MonacoQuickSuggestionsOptions(
          other: MonacoQuickSuggestionsValue.off,
          comments: MonacoQuickSuggestionsValue.off,
          strings: MonacoQuickSuggestionsValue.on,
        ),
      );
      await _type(tester, "x = 'hel", 'l');

      expect(_suggestWidget, findsOneWidget);
    });

    testWidgets(
      "comments: 'inline' shows a comment word as ghost text, not the widget",
      (WidgetTester tester) async {
        await _mount(
          tester,
          languageId: 'ct',
          text: '// hel',
          quickSuggestions: const MonacoQuickSuggestionsOptions(
            other: MonacoQuickSuggestionsValue.off,
            comments: MonacoQuickSuggestionsValue.inline,
            strings: MonacoQuickSuggestionsValue.off,
          ),
        );
        await _type(tester, '// hel', 'l');

        // `SuggestInlineCompletions.provideInlineCompletions`
        // (`suggestInlineCompletions.ts:144-154`) applies the same token check
        // and only produces ghost text for a category set to `'inline'`.
        expect(_suggestWidget, findsNothing);
        expect(_ghost, findsOneWidget);
      },
    );

    testWidgets(
      'enabling a category during the delay lets the pending trigger fire',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _mount(
          tester,
          languageId: 'ct',
          text: '// hel',
          delay: 60,
        );
        _input(tester, '// hell');
        await tester.pump();
        // The option changes after the trigger was scheduled but before the
        // timer fires: the callback reads the option "now" (`:416-434`).
        controller.options = controller.options.copyWith(
          quickSuggestions: _commentsOn,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pump();

        expect(_suggestWidget, findsOneWidget);
      },
    );

    testWidgets(
      'disabling a category during the delay cancels the pending trigger',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _mount(
          tester,
          languageId: 'ct',
          text: '// hel',
          quickSuggestions: 'on',
          delay: 60,
        );
        _input(tester, '// hell');
        await tester.pump();
        controller.options = controller.options.copyWith(
          quickSuggestions: const MonacoQuickSuggestionsOptions(
            other: MonacoQuickSuggestionsValue.on,
            comments: MonacoQuickSuggestionsValue.off,
            strings: MonacoQuickSuggestionsValue.on,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pump();

        expect(_suggestWidget, findsNothing);
      },
    );

    testWidgets(
      "quickSuggestions: 'off' during the delay cancels the pending trigger",
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _mount(
          tester,
          languageId: 'ct',
          text: 'x = hel',
          delay: 60,
        );
        _input(tester, 'x = hell');
        await tester.pump();
        // "validate enabled now" (`:416-420`).
        controller.options = controller.options.copyWith(
          quickSuggestions: 'off',
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pump();

        expect(_suggestWidget, findsNothing);
      },
    );
  });

  group('standard token type rule', () {
    testWidgets('matches the word `comment` anywhere in the token type', (
      WidgetTester tester,
    ) async {
      await _mount(
        tester,
        languageId: 'ct-prefixed',
        text: '// hel',
        commentType: 'punctuation.definition.comment',
      );
      await _type(tester, '// hel', 'l');

      // `\b(comment|string|regex|regexp)\b` on
      // `punctuation.definition.comment` -> Comment -> `comments: 'off'`.
      expect(_suggestWidget, findsNothing);
    });

    testWidgets('does not match a longer word that merely starts like one', (
      WidgetTester tester,
    ) async {
      await _mount(
        tester,
        languageId: 'ct-nomatch',
        text: '// hel',
        commentType: 'commentary',
      );
      await _type(tester, '// hel', 'l');

      // No word boundary after `comment` in `commentary` -> Other.
      expect(_suggestWidget, findsOneWidget);
    });
  });

  testWidgets(
    'a host that passes no facade gets the categories from Monaco.instance',
    (WidgetTester tester) async {
      // `SemiCodeEditor` resolves a missing `monaco` to `Monaco.instance`,
      // whose registry carries the built-in tokenizers; the JavaScript one
      // types `// ...` as a comment.
      await _mount(
        tester,
        languageId: 'javascript',
        text: '// hel',
        useGlobalFacade: true,
      );
      await _type(tester, '// hel', 'l');

      expect(_suggestWidget, findsNothing);
    },
  );
}
