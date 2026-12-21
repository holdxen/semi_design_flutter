// Upstream-derived tests for the per-language `editor.maxTokenizationLineLength`
// override (MON-F-59).
//
// Upstream reference (VS Code `bfbf12b35b9`):
//   * `standalone/common/monarch/monarchLexer.ts:429-437`: `MonarchTokenizer`
//     reads the setting with the tokenizer's language as override identifier,
//     in the constructor and again on every configuration change:
//
//       this._maxTokenizationLineLength = this._configurationService
//         .getValue<number>('editor.maxTokenizationLineLength', {
//           overrideIdentifier: this._languageId
//         });
//       this._register(this._configurationService
//         .onDidChangeConfiguration(e => {
//           if (e.affectsConfiguration('editor.maxTokenizationLineLength')) {
//             this._maxTokenizationLineLength = this._configurationService
//               .getValue<number>('editor.maxTokenizationLineLength', {
//                 overrideIdentifier: this._languageId
//               });
//           }
//         }));
//
//   * `workbench/services/textMate/browser/textMateTokenizationFeatureImpl.ts:305-309`
//     passes `languageId` into `observableConfigValue`; `:530-538` implements it
//     as `getValue<T>(key, { overrideIdentifier: languageId })` plus an
//     `affectsConfiguration(key, { overrideIdentifier: languageId })` listener.
//   * `editorConfigurationSchema.ts:94-98`: default 20_000; the setting is an
//     integer, so `"[typescript]": { "editor.maxTokenizationLineLength": n }`
//     is a valid language-specific configuration.
//   * `monarchLexer.ts:480/489`: a line with `line.length >= max` returns
//     `nullTokenize` / `nullTokenizeEncoded` (one whole-line `Other` token,
//     incoming state unchanged).
//
// The port has no configuration service, so the resolved per-language value is
// supplied directly on `LanguageTokenizationRegistry`
// (`setMaxTokenizationLineLengthOverride`); every registry tokenize path and
// registry-bound consumer resolves it through
// `maxTokenizationLineLengthFor(languageId)`. The event notification mirrors
// the port's existing global-threshold design (the upstream configuration
// listener only updates the captured number).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';

List<(int, int, String)> _triples(List<TokenizedToken> tokens) => tokens
    .map((TokenizedToken t) => (t.startIndex, t.endIndex, t.type))
    .toList();

class _PlainState extends TokenizerState {
  const _PlainState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _PlainState;

  @override
  bool operator ==(Object other) => other is _PlainState;

  @override
  int get hashCode => 0;
}

/// Whole-line tokenizer: a non-empty line is one `keyword` token, empty lines
/// are `text`. A skipped (too-long) line is one whole-line `text` token, so
/// `'keyword'` vs `'text'` tells "tokenized" from "null-tokenized".
class _WholeLineTokenizer extends TokenizationSupport {
  const _WholeLineTokenizer();

  @override
  String get languageId => 'all';

  @override
  String get tokenPostfix => 'all';

  @override
  TokenizerState get initialState => const _PlainState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        TokenizedToken(
          startIndex: 0,
          endIndex: line.length,
          type: line.isEmpty ? 'text' : 'keyword',
          scope: line.isEmpty ? '' : 'keyword.all',
          language: line.isEmpty ? '' : 'all',
        ),
      ],
      endState: state,
    );
  }
}

class _CommentState extends TokenizerState {
  const _CommentState(this.inComment);

  final bool inComment;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _CommentState && other.inComment == inComment;

  @override
  bool operator ==(Object other) =>
      other is _CommentState && other.inComment == inComment;

  @override
  int get hashCode => inComment.hashCode;

  @override
  String toString() => '_CommentState($inComment)';
}

/// Block-comment tokenizer (`/* ... */`) so a skipped line's incoming state can
/// be observed on the line after it.
class _CommentTokenizer extends StatefulTokenizationSupport<_CommentState> {
  const _CommentTokenizer();

  @override
  String get languageId => 'comments';

  @override
  String get tokenPostfix => 'cm';

  @override
  _CommentState get initialState => const _CommentState(false);

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    _CommentState state,
  ) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: tokenPostfix,
    );
    if (state.inComment) {
      builder.add(0, line.length, 'comment');
      return TokenizationLineResult(
        tokens: builder.build(),
        endState: _CommentState(!line.contains('*/')),
      );
    }
    if (line.startsWith('/*')) {
      builder.add(0, line.length, 'comment');
      return TokenizationLineResult(
        tokens: builder.build(),
        endState: _CommentState(!line.contains('*/')),
      );
    }
    return TokenizationLineResult(tokens: builder.build(), endState: state);
  }
}

final List<CharacterPair> _scriptBrackets = <CharacterPair>[
  CharacterPair('\${', '}'),
  CharacterPair('{', '}'),
  CharacterPair('[', ']'),
  CharacterPair('(', ')'),
];

CancellationToken _token() => (CancellationTokenSource()..token).token;

Future<List<String>> _selectionRanges({
  required LanguageTokenizationRegistry registry,
  required String value,
  String languageId = 'typescript',
}) async {
  final int index = value.indexOf('|');
  final String text = value.replaceRange(index, index + 1, '');
  final Document model = Document.create(text);
  final Position position = model.getPositionAt(index);
  final List<List<SelectionRange>>? all = await BracketSelectionRangeProvider(
    brackets: _scriptBrackets,
    tokenizationRegistry: registry,
    languageId: languageId,
  ).provideSelectionRanges(model, <Position>[position], _token());
  final List<String> actual = <String>[
    for (final SelectionRange range in all![0])
      Range.lift(range.range)!.toString(),
  ];
  model.dispose();
  return actual;
}

void main() {
  group('per-language editor.maxTokenizationLineLength override', () {
    test('starts unset: every language inherits the registry-wide value', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      expect(registry.maxTokenizationLineLength, 20000);
      expect(registry.maxTokenizationLineLengthFor('typescript'), 20000);
      expect(
        registry.maxTokenizationLineLengthOverrideFor('typescript'),
        isNull,
      );
      expect(registry.maxTokenizationLineLengthFor('unregistered'), 20000);

      registry.maxTokenizationLineLength = 4;
      expect(registry.maxTokenizationLineLengthFor('typescript'), 4);
    });

    test(
      'an override wins for its language only; others keep the global value',
      () {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry()
              ..register('alpha', const _WholeLineTokenizer())
              ..register('beta', const _WholeLineTokenizer())
              ..maxTokenizationLineLength = 4;
        const String line = 'abcdefgh'; // length 8

        // Without an override both languages skip the line (8 >= 4).
        expect(
          _triples(registry.safeTokenizeLine(line, languageId: 'alpha').tokens),
          <(int, int, String)>[(0, 8, 'text')],
        );
        expect(
          _triples(registry.safeTokenizeLine(line, languageId: 'beta').tokens),
          <(int, int, String)>[(0, 8, 'text')],
        );

        // `"[alpha]": { "editor.maxTokenizationLineLength": 100 }`
        registry.setMaxTokenizationLineLengthOverride('alpha', 100);
        expect(registry.maxTokenizationLineLengthFor('alpha'), 100);
        expect(registry.maxTokenizationLineLengthFor('beta'), 4);
        expect(registry.maxTokenizationLineLengthFor('unknown'), 4);
        expect(registry.maxTokenizationLineLengthOverrideFor('alpha'), 100);
        expect(registry.maxTokenizationLineLengthOverrideFor('beta'), isNull);

        // alpha now tokenizes the 8-char line; beta still skips it.
        expect(
          _triples(registry.safeTokenizeLine(line, languageId: 'alpha').tokens),
          <(int, int, String)>[(0, 8, 'keyword')],
        );
        expect(
          _triples(registry.tokenizeLine(line, languageId: 'alpha')!.tokens),
          <(int, int, String)>[(0, 8, 'keyword')],
        );
        expect(
          _triples(registry.safeTokenizeLine(line, languageId: 'beta').tokens),
          <(int, int, String)>[(0, 8, 'text')],
        );
        expect(
          _triples(registry.tokenizeLine(line, languageId: 'beta')!.tokens),
          <(int, int, String)>[(0, 8, 'text')],
        );

        // Document paths resolve the override too.
        expect(
          _triples(
            registry
                .safeTokenize(line, languageId: 'alpha')
                .lines
                .single
                .tokens,
          ),
          <(int, int, String)>[(0, 8, 'keyword')],
        );
        expect(
          _triples(registry.tokenize(line, languageId: 'alpha')!.flatTokens),
          <(int, int, String)>[(0, 8, 'keyword')],
        );
        expect(
          _triples(
            registry.safeTokenize(line, languageId: 'beta').lines.single.tokens,
          ),
          <(int, int, String)>[(0, 8, 'text')],
        );
        expect(
          _triples(registry.tokenize(line, languageId: 'beta')!.flatTokens),
          <(int, int, String)>[(0, 8, 'text')],
        );

        // A later global change (the editor construction option) does not
        // clear the language's override: alpha keeps 100, beta now inherits
        // the new global 200 and tokenizes the line.
        registry.maxTokenizationLineLength = 200;
        expect(registry.maxTokenizationLineLengthFor('alpha'), 100);
        expect(registry.maxTokenizationLineLengthFor('beta'), 200);
        expect(
          _triples(registry.safeTokenizeLine(line, languageId: 'alpha').tokens),
          <(int, int, String)>[(0, 8, 'keyword')],
        );
        expect(
          _triples(registry.safeTokenizeLine(line, languageId: 'beta').tokens),
          <(int, int, String)>[(0, 8, 'keyword')],
        );
      },
    );

    test(
      'overrides are keyed by the registered language id (alias included)',
      () {
        // `jsonc` and `json` share one raw support but are distinct registry
        // languages; upstream's MonarchTokenizer stores the language id it was
        // registered with and reads the override for that id.
        const TokenizationSupport support = _WholeLineTokenizer();
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry()
              ..register('json', support)
              ..register('jsonc', support)
              ..maxTokenizationLineLength = 4
              ..setMaxTokenizationLineLengthOverride('jsonc', 100);
        const String line = 'abcdefgh';

        expect(
          _triples(registry.safeTokenizeLine(line, languageId: 'json').tokens),
          <(int, int, String)>[(0, 8, 'text')],
        );
        expect(
          _triples(registry.safeTokenizeLine(line, languageId: 'jsonc').tokens),
          <(int, int, String)>[(0, 8, 'keyword')],
        );
      },
    );

    test('removing the override falls back to the global value', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('alpha', const _WholeLineTokenizer())
            ..maxTokenizationLineLength = 4
            ..setMaxTokenizationLineLengthOverride('alpha', 100);
      const String line = 'abcdefgh';

      expect(registry.maxTokenizationLineLengthFor('alpha'), 100);
      expect(
        _triples(registry.safeTokenizeLine(line, languageId: 'alpha').tokens),
        <(int, int, String)>[(0, 8, 'keyword')],
      );

      registry.setMaxTokenizationLineLengthOverride('alpha', null);
      expect(registry.maxTokenizationLineLengthOverrideFor('alpha'), isNull);
      expect(registry.maxTokenizationLineLengthFor('alpha'), 4);
      expect(
        _triples(registry.safeTokenizeLine(line, languageId: 'alpha').tokens),
        <(int, int, String)>[(0, 8, 'text')],
      );
    });

    test(
      'an override configured before registration applies on registration',
      () {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry()..maxTokenizationLineLength = 4;
        // No tokenizer exists yet for the language: no listener is notified
        // (there is nothing to re-tokenize), but the value is recorded.
        final List<TokenizationSupportChangedEvent> events =
            <TokenizationSupportChangedEvent>[];
        registry.addChangeListener(events.add);
        registry.setMaxTokenizationLineLengthOverride('alpha', 100);
        expect(events, isEmpty);
        expect(registry.maxTokenizationLineLengthFor('alpha'), 100);

        // Registering the language reads the already-configured override.
        registry.register('alpha', const _WholeLineTokenizer());
        expect(events, hasLength(1));
        expect(events.single.changedLanguages, <String>['alpha']);
        expect(
          _triples(
            registry.safeTokenizeLine('abcdefgh', languageId: 'alpha').tokens,
          ),
          <(int, int, String)>[(0, 8, 'keyword')],
        );
      },
    );

    test(
      'changing the override notifies only that language, only on change',
      () {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry()
              ..register('alpha', const _WholeLineTokenizer())
              ..register('beta', const _WholeLineTokenizer());
        final List<TokenizationSupportChangedEvent> events =
            <TokenizationSupportChangedEvent>[];
        registry.addChangeListener(events.add);

        registry.setMaxTokenizationLineLengthOverride('alpha', 100);
        expect(events, hasLength(1));
        expect(events.last.changedLanguages, <String>['alpha']);
        expect(events.last.changedColorMap, isFalse);

        // Repeating the same value is a no-op, like the global setter.
        registry.setMaxTokenizationLineLengthOverride('alpha', 100);
        expect(events, hasLength(1));

        registry.setMaxTokenizationLineLengthOverride('alpha', 101);
        expect(events, hasLength(2));
        expect(events.last.changedLanguages, <String>['alpha']);

        // Removing an override that does not exist is a no-op.
        registry.setMaxTokenizationLineLengthOverride('beta', null);
        expect(events, hasLength(2));

        registry.setMaxTokenizationLineLengthOverride('alpha', null);
        expect(events, hasLength(3));
        expect(events.last.changedLanguages, <String>['alpha']);
        registry.setMaxTokenizationLineLengthOverride('alpha', null);
        expect(events, hasLength(3));

        // Changing the language's override does not name other languages.
        expect(
          events.every(
            (TokenizationSupportChangedEvent e) =>
                e.changedLanguages.length == 1 &&
                e.changedLanguages.single == 'alpha',
          ),
          isTrue,
        );

        // Changing the global value still names every registered language (the
        // port's existing cache-drop contract; upstream re-reads it for every
        // tokenizer on the configuration change).
        registry.maxTokenizationLineLength = 8;
        expect(events, hasLength(4));
        expect(events.last.changedLanguages, <String>['alpha', 'beta']);
      },
    );

    test('an empty language id is rejected, like register', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      expect(
        () => registry.setMaxTokenizationLineLengthOverride('', 100),
        throwsArgumentError,
      );
      expect(
        () => registry.setMaxTokenizationLineLengthOverride('', null),
        throwsArgumentError,
      );
    });

    test(
      'a skipped line keeps the incoming state under the resolved limit',
      () {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry()
              ..register('comments', const _CommentTokenizer())
              ..register('commentsGlobal', const _CommentTokenizer())
              ..maxTokenizationLineLength = 8
              ..setMaxTokenizationLineLengthOverride('comments', 100);

        // comments: override 100 tokenizes the 8-char line as a comment; the
        // comment is closed on line 3, which therefore is comment too.
        final TokenizedDocument withOverride = registry.safeTokenize(
          '/*\nabcdefgh\n*/',
          languageId: 'comments',
        );
        expect(_triples(withOverride.lines[1].tokens), <(int, int, String)>[
          (0, 8, 'comment'),
        ]);
        expect(withOverride.lines[1].endState, const _CommentState(true));
        expect(_triples(withOverride.lines[2].tokens), <(int, int, String)>[
          (0, 2, 'comment'),
        ]);
        expect(withOverride.lines[2].endState, const _CommentState(false));

        // commentsGlobal: no override, so global 8 skips line 2 (8 >= 8) and
        // returns its incoming state unchanged; line 3 still starts inside the
        // comment opened on line 1.
        final TokenizedDocument global = registry.safeTokenize(
          '/*\nabcdefgh\n*/',
          languageId: 'commentsGlobal',
        );
        expect(_triples(global.lines[1].tokens), <(int, int, String)>[
          (0, 8, 'text'),
        ]);
        expect(global.lines[1].endState, const _CommentState(true));
        expect(_triples(global.lines[2].tokens), <(int, int, String)>[
          (0, 2, 'comment'),
        ]);
      },
    );

    test(
      'Monaco.tokenizeResult resolves the override through its registry',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        monaco.registerTokenizer('alpha', const _WholeLineTokenizer());
        monaco.maxTokenizationLineLength = 4;
        monaco.tokenizers.setMaxTokenizationLineLengthOverride('alpha', 100);

        final MonacoTokenizationResult result = monaco.tokenizeResult(
          'abcdefgh\nabcdefgh',
          languageId: 'alpha',
        );
        expect(result.source, MonacoTokenizationSource.languageTokenizer);
        expect(result.tokens.map((MonacoToken t) => t.type).toList(), <String>[
          'keyword',
          'keyword',
        ]);
        expect(monaco.tokenizers.maxTokenizationLineLength, 4);
      },
    );
  });

  group('registry-bound consumers resolve the per-language override', () {
    test('the model tokenization part honors and follows the override', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('all', const _WholeLineTokenizer())
            ..register('other', const _WholeLineTokenizer())
            ..maxTokenizationLineLength = 4
            ..setMaxTokenizationLineLengthOverride('all', 100);
      final TextModel model = TextModel.createFromString(
        'abcdefgh',
        languageId: 'all',
      )..attach();
      addTearDown(model.dispose);
      final List<ModelTokensChangedEvent> events = <ModelTokensChangedEvent>[];
      model.tokenization.addTokenChangeListener(events.add);

      model.tokenization.bindTokenizationRegistry(registry);
      expect(events, hasLength(1), reason: 'binding resets and announces once');
      expect(
        model.getLineTokens(1).tokens.single.type,
        'keyword',
        reason: 'override 100 tokenizes the 8-char line',
      );
      final int eventsAfterFirstRead = events.length;

      // A change for another language is not for this model: no reset/event.
      registry.setMaxTokenizationLineLengthOverride('other', 100);
      expect(events, hasLength(eventsAfterFirstRead));
      expect(model.getLineTokens(1).tokens.single.type, 'keyword');

      // Removing this model's override fires only its language: the bound
      // token store drops its cache and falls back to the global 4.
      registry.setMaxTokenizationLineLengthOverride('all', null);
      expect(events, hasLength(eventsAfterFirstRead + 1));
      final ModelTokensChangedEvent reset = events.last;
      expect(reset.ranges, hasLength(1));
      final Range fullRange = reset.ranges.single;
      expect(fullRange.startLineNumber, 1);
      expect(fullRange.startColumn, 1);
      expect(fullRange.endLineNumber, model.getLineCount());
      expect(fullRange.endColumn, model.getLineMaxColumn(model.getLineCount()));
      expect(model.getLineTokens(1).tokens.single.type, 'text');

      // Setting the override again re-tokenizes this language with the override.
      registry.setMaxTokenizationLineLengthOverride('all', 100);
      expect(events, hasLength(eventsAfterFirstRead + 2));
      expect(model.getLineTokens(1).tokens.single.type, 'keyword');

      // The global value still applies to the other language and not to the
      // overridden one.
      expect(registry.maxTokenizationLineLengthFor('all'), 100);
      expect(registry.maxTokenizationLineLengthFor('other'), 100);
      registry.setMaxTokenizationLineLengthOverride('other', null);
      expect(registry.maxTokenizationLineLengthFor('other'), 4);
    });

    test('bracket selection range scan honors the override for its language', () async {
      // The line `/* [ ] */` is 9 chars. With limit 9 it is null-tokenized and
      // the brackets are searchable; with limit 10 it is one comment token and
      // the brackets are skipped (`bracket_selection_range_test.dart` pins the
      // same boundaries for the global value).
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('typescript', const TypeScriptTokenizer())
            ..maxTokenizationLineLength = 9;
      const String value = '/* [| ] */';
      expect(await _selectionRanges(registry: registry, value: value), <String>[
        '[1,5 -> 1,6]',
        '[1,4 -> 1,7]',
      ]);

      registry.setMaxTokenizationLineLengthOverride('typescript', 10);
      expect(await _selectionRanges(registry: registry, value: value), isEmpty);

      registry.setMaxTokenizationLineLengthOverride('typescript', null);
      expect(await _selectionRanges(registry: registry, value: value), <String>[
        '[1,5 -> 1,6]',
        '[1,4 -> 1,7]',
      ]);

      // A different language id does not inherit the typescript override.
      registry
        ..register('javascript', const TypeScriptTokenizer())
        ..setMaxTokenizationLineLengthOverride('typescript', 10);
      expect(await _selectionRanges(registry: registry, value: value), isEmpty);
      expect(
        await _selectionRanges(
          registry: registry,
          value: value,
          languageId: 'javascript',
        ),
        <String>['[1,5 -> 1,6]', '[1,4 -> 1,7]'],
      );
    });
  });
}
