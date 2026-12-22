// `_reindentLineTokensProvider` (wave134, MON-F-51 residual): the indentation
// consumers (`AutoIndentOnPaste`, `reindentlines`, move-lines) must read
// `ITextModel.tokenization` line tokens like upstream
// (`contrib/indentation/browser/indentation.ts:404-460`; `autoIndent.ts`
// `tokenization.getLineTokens`), not tokenize the whole document through
// `LanguageTokenizationRegistry.safeTokenize`.
//
// This test pins two properties:
//   * The headless registry fallback walks the tokenizer state lazily only
//     through the largest requested line; later lines are never tokenized.
//   * With a bound `TextModel.tokenization` (`attachViewModel`), the provider
//     uses `forceTokenization` + `getLineTokensWithoutTokenizing` (the model
//     token store read) and never calls `registry.safeTokenize` /
//     `safeTokenizeLine`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

Selection _caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

class _CallState extends TokenizerState {
  const _CallState();
  @override
  TokenizerState clone() => this;
  @override
  bool equals(TokenizerState other) => other is _CallState;
}

/// Records every `tokenizeLine` call's line text; emits a single whole-line
/// `Other` token so indentation rules read raw line content.
class _CountingTokenizer extends StatefulTokenizationSupport<TokenizerState> {
  final List<String> calls = <String>[];

  @override
  String get languageId => 'counting-lang';

  @override
  String get tokenPostfix => 'c';

  @override
  TokenizerState get initialState => const _CallState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    TokenizerState state,
  ) {
    calls.add(line);
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        TokenizedToken(
          startIndex: 0,
          endIndex: line.length,
          type: 'text',
          scope: 'text',
        ),
      ],
      endState: state,
    );
  }
}

/// Counts the document-wide / per-line registry safe-tokenization helpers.
class _CountingRegistry extends LanguageTokenizationRegistry {
  int safeTokenizeCalls = 0;
  int safeTokenizeLineCalls = 0;

  @override
  TokenizedDocument safeTokenize(String text, {required String languageId}) {
    safeTokenizeCalls++;
    return super.safeTokenize(text, languageId: languageId);
  }

  @override
  TokenizationLineResult safeTokenizeLine(
    String line, {
    required String languageId,
    TokenizerState? state,
  }) {
    safeTokenizeLineCalls++;
    return super.safeTokenizeLine(line, languageId: languageId, state: state);
  }
}

/// Throws for every line: `safeTokenizeLine` must catch and fall back to
/// `nullTokenize` for that line (`textModelTokens.ts` safe tokenization).
class _ThrowingTokenizer extends StatefulTokenizationSupport<TokenizerState> {
  int calls = 0;

  @override
  String get languageId => 'counting-lang';

  @override
  String get tokenPostfix => 'c';

  @override
  TokenizerState get initialState => const _CallState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    TokenizerState state,
  ) {
    calls++;
    throw StateError('boom');
  }
}

const LanguageConfiguration _indentConfig = LanguageConfiguration(
  indentationRules: IndentationRules(
    increaseIndentPattern: r'\{$',
    decreaseIndentPattern: r'^\}',
  ),
);

MonacoEditorController _controller({
  required LanguageTokenizationRegistry registry,
  required MemoryMonacoClipboard clipboard,
  bool autoIndentOnPasteWithinString = true,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'if (a) {\nAAA\nBBB\nCCC\nDDD',
    languageId: 'counting-lang',
    languageConfigurations: LanguageConfigurationRegistry()
      ..register('counting-lang', _indentConfig),
    options: MonacoEditorOptions(
      detectIndentation: false,
      tabSize: 4,
      insertSpaces: true,
      autoIndent: MonacoAutoIndent.full,
      extraOptions: <String, Object?>{
        'autoIndentOnPaste': true,
        'autoIndentOnPasteWithinString': autoIndentOnPasteWithinString,
      },
    ),
    clipboard: clipboard,
  );
  addTearDown(controller.dispose);
  controller.tokenizationRegistry = registry;
  return controller;
}

Future<void> _pasteAtLine2(MonacoEditorController controller) async {
  controller.setSelections(<Selection>[_caret(2, 1)]);
  expect(
    controller.executeCommand('editor.action.clipboardPasteAction'),
    isTrue,
  );
  await _settle();
}

void main() {
  group('headless registry fallback', () {
    test(
      'tokenizes lazily only through the lines the trigger asks for',
      () async {
        final _CountingTokenizer tokenizer = _CountingTokenizer();
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry()
              ..register('counting-lang', tokenizer);
        final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard(
          'bar();\nbaz();',
        );
        final MonacoEditorController controller = _controller(
          registry: registry,
          clipboard: clipboard,
        );
        await _pasteAtLine2(controller);

        // The paste triggers AutoIndentOnPaste at line 2; the indentation walk
        // reads line 1 (preceding line) and the first pasted line, never the
        // untouched tail of the document.
        expect(controller.value, contains('    bar();'));
        expect(controller.value, contains('    baz();AAA'));
        expect(tokenizer.calls, isNotEmpty);
        expect(
          tokenizer.calls.any(
            (String line) =>
                line.contains('BBB') ||
                line.contains('CCC') ||
                line.contains('DDD'),
          ),
          isFalse,
          reason:
              'untouched tail lines must not be tokenized: ${tokenizer.calls}',
        );
        // The old full-document `safeTokenize` would have tokenized every line.
        expect(tokenizer.calls.length, lessThan(6));
      },
    );

    test('the same line is tokenized once per provider (memoized prefix)', () async {
      final _CountingTokenizer tokenizer = _CountingTokenizer();
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('counting-lang', tokenizer);
      // Single-line paste at line 2 with `autoIndentOnPasteWithinString: false`
      // takes the `isStartOrEndInString(range)` path: the provider is asked for
      // line 2 twice (start and end of the range) before the indentation walk
      // asks for lines 1 and 2 again. A memoized provider tokenizes each of
      // the two lines exactly once; the untouched lines 3..5 are never touched.
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard('bar();');
      final MonacoEditorController controller = _controller(
        registry: registry,
        clipboard: clipboard,
        autoIndentOnPasteWithinString: false,
      );
      await _pasteAtLine2(controller);
      expect(controller.value, 'if (a) {\n    bar();AAA\nBBB\nCCC\nDDD');
      expect(tokenizer.calls, <String>['if (a) {', 'bar();AAA']);
    });

    test('a throwing tokenizer falls back to nullTokenize per line', () async {
      final _ThrowingTokenizer tokenizer = _ThrowingTokenizer();
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('counting-lang', tokenizer);
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard(
        'bar();\nbaz();',
      );
      final MonacoEditorController controller = _controller(
        registry: registry,
        clipboard: clipboard,
      );
      await _pasteAtLine2(controller);
      // All tokens are `Other` (the per-line null tokenization fallback), so
      // the paste reindents exactly like the no-tokenizer case and the
      // exception never escapes the command.
      expect(controller.value, contains('    bar();'));
      expect(controller.value, contains('    baz();AAA'));
      expect(tokenizer.calls, greaterThan(0));
    });
  });

  group('bound model tokenization', () {
    test('uses the model token store, not registry.safeTokenize', () async {
      final _CountingTokenizer tokenizer = _CountingTokenizer();
      final _CountingRegistry registry = _CountingRegistry()
        ..register('counting-lang', tokenizer);
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard(
        'bar();\nbaz();',
      );
      final MonacoEditorController controller = _controller(
        registry: registry,
        clipboard: clipboard,
      );
      // The same wiring as `SemiCodeEditor._rebuildViewModel`
      // (see `auto_closing_token_type_test._attachBoundModel`).
      final TextModel model = TextModel.wrap(controller.model);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(viewModel.dispose);
      model.tokenization.bindTokenizationRegistry(registry);
      controller.attachViewModel(viewModel);
      expect(model.tokenization.tokenizationSupport, isNotNull);

      await _pasteAtLine2(controller);

      expect(controller.value, contains('    bar();'));
      expect(controller.value, contains('    baz();AAA'));
      // The indentation consumers took the model path:
      // `forceTokenization(line)` + `getLineTokensWithoutTokenizing(line)`.
      expect(registry.safeTokenizeCalls, 0);
      expect(registry.safeTokenizeLineCalls, 0);
      expect(tokenizer.calls, isNotEmpty);
      // The reindent edit rewrites line 2, invalidating the cache from there;
      // line 1 was forced and read through the model store before that edit.
      expect(
        model.tokenization.hasAccurateTokensForLine(1),
        isTrue,
        reason: 'forceTokenization(1) should have cached the requested prefix',
      );
      expect(
        tokenizer.calls.any(
          (String line) => line.contains('CCC') || line.contains('DDD'),
        ),
        isFalse,
        reason: 'later lines stay untouched: ${tokenizer.calls}',
      );
    });
  });
}
