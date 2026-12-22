// Tests for the standalone `Monaco.tokenize` / `Monaco.colorize` wiring and
// the public tokenizer registration API.
//
// These complement the upstream-derived behavior tests under
// test/monaco/behavior/tokenization_behavior_test.dart: here we assert the
// Dart-facing contract (real vs fallback source, token fields, registration /
// unregistration, colorize classes and escaping, multiline handling).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

/// Stateless state used by the fake "shout" tokenizer.
class _NoState extends TokenizerState {
  const _NoState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _NoState;

  @override
  bool operator ==(Object other) => other is _NoState;

  @override
  int get hashCode => 0;
}

/// Custom tokenizer registered in tests: every ASCII word is a `keyword`.
class _ShoutTokenizer extends StatefulTokenizationSupport<_NoState> {
  const _ShoutTokenizer();

  @override
  String get languageId => 'shout';

  @override
  String get tokenPostfix => 'shout';

  @override
  _NoState get initialState => const _NoState();

  @override
  TokenizationLineResult tokenizeLineWithState(String line, _NoState state) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: tokenPostfix,
    );
    for (final RegExpMatch match in RegExp(r'[A-Za-z]+').allMatches(line)) {
      builder.add(match.start, match.end, 'keyword');
    }
    return TokenizationLineResult(tokens: builder.build(), endState: state);
  }
}

void main() {
  group('real language tokenizers through Monaco.tokenize', () {
    late Monaco monaco;
    setUp(() => monaco = Monaco());
    tearDown(() => monaco.dispose());

    test('built-in languages are registered and report the real source', () {
      for (final String languageId in <String>[
        'json',
        'jsonc',
        'plaintext',
        'typescript',
        'javascript',
        'css',
        'html',
      ]) {
        expect(
          monaco.hasTokenizer(languageId),
          isTrue,
          reason: '$languageId must have a built-in tokenizer',
        );
        expect(monaco.tokenizers.isRegistered(languageId), isTrue);
      }
      expect(monaco.hasTokenizer('dart'), isFalse);
      expect(monaco.hasTokenizer('sql'), isFalse);

      final MonacoTokenizationResult json = monaco.tokenizeResult(
        '{"a": 1}',
        languageId: 'json',
      );
      expect(json.languageId, 'json');
      expect(json.source, MonacoTokenizationSource.languageTokenizer);
      expect(json.usedFallback, isFalse);
      expect(json.tokens.every((MonacoToken t) => !t.isFallback), isTrue);
    });

    test('JSON tokens carry canonical type, upstream scope and language', () {
      final List<MonacoToken> tokens = monaco.tokenize(
        '42',
        languageId: 'json',
      );
      expect(tokens, hasLength(1));
      final MonacoToken token = tokens.single;
      expect(token.text, '42');
      expect(token.startIndex, 0);
      expect(token.endIndex, 2);
      expect(token.type, 'number');
      expect(token.scope, 'number.json');
      expect(token.language, 'json');
      expect(token.isFallback, isFalse);

      final List<MonacoToken> object = monaco.tokenize(
        '{"a": 1, "b": true}',
        languageId: 'json',
      );
      expect(object.map((MonacoToken t) => t.type).toList(), <String>[
        'delimiter.bracket',
        'string.key',
        'delimiter.colon',
        'text',
        'number',
        'delimiter.comma',
        'text',
        'string.key',
        'delimiter.colon',
        'text',
        'keyword',
        'delimiter.bracket',
      ]);
      expect(object[0].scope, 'delimiter.bracket.json');
      expect(object[1].scope, 'string.key.json');
      expect(object[3].scope, isNull);
      expect(object[3].language, isNull);
      expect(object[3].isFallback, isFalse);
      expect(object.map((MonacoToken t) => t.text).toList(), <String>[
        '{',
        '"a"',
        ':',
        ' ',
        '1',
        ',',
        ' ',
        '"b"',
        ':',
        ' ',
        'true',
        '}',
      ]);
    });

    test('TypeScript tokens use .ts scopes and per-line offsets', () {
      final List<MonacoToken> tokens = monaco.tokenize(
        'const x = 1;\nconst y = 2;',
        languageId: 'typescript',
      );
      // No real tokenizer token spans the line break at index 12.
      for (final MonacoToken token in tokens) {
        expect(
          token.endIndex <= 12 || token.startIndex >= 13,
          isTrue,
          reason: 'token ${token.startIndex}-${token.endIndex} crosses the LF',
        );
      }
      final MonacoToken secondLineKeyword = tokens.firstWhere(
        (MonacoToken t) => t.startIndex == 13,
      );
      expect(secondLineKeyword.text, 'const');
      expect(secondLineKeyword.endIndex, 18);
      expect(secondLineKeyword.type, 'keyword');
      expect(secondLineKeyword.scope, 'keyword.ts');
      expect(secondLineKeyword.language, 'ts');
      expect(secondLineKeyword.isFallback, isFalse);
    });

    test('plaintext is a real tokenizer with no scopes, never fallback', () {
      final MonacoTokenizationResult result = monaco.tokenizeResult(
        'const x = 1;',
        languageId: 'plaintext',
      );
      expect(result.source, MonacoTokenizationSource.languageTokenizer);
      expect(result.usedFallback, isFalse);
      expect(result.tokens, hasLength(1));
      final MonacoToken token = result.tokens.single;
      expect(token.text, 'const x = 1;');
      expect(token.startIndex, 0);
      expect(token.endIndex, 12);
      expect(token.type, 'text');
      expect(token.scope, isNull);
      expect(token.language, isNull);
      expect(token.isFallback, isFalse);

      expect(monaco.tokenize('a\n\nb', languageId: 'plaintext'), hasLength(2));
    });

    test('empty and whitespace-only input', () {
      expect(monaco.tokenize('', languageId: 'typescript'), isEmpty);
      expect(monaco.tokenize('\n', languageId: 'typescript'), isEmpty);
      expect(monaco.tokenize('', languageId: 'plaintext'), isEmpty);
      final List<MonacoToken> spaces = monaco.tokenize(
        '   ',
        languageId: 'typescript',
      );
      expect(spaces.map((MonacoToken t) => t.type).toList(), <String>['text']);
      expect(spaces.single.startIndex, 0);
      expect(spaces.single.endIndex, 3);
      expect(spaces.single.scope, isNull);
    });

    test('HTML embedded tokens keep their own postfix', () {
      final List<MonacoToken> tokens = monaco.tokenize(
        '<style>.a { color: #fff; }</style>',
        languageId: 'html',
      );
      final MonacoToken cssTag = tokens.firstWhere(
        (MonacoToken t) => t.text == '.a',
      );
      expect(cssTag.type, 'tag.css');
      expect(cssTag.scope, 'tag.css');
      expect(cssTag.language, 'css');
      expect(cssTag.isFallback, isFalse);
      final MonacoToken htmlTag = tokens.firstWhere(
        (MonacoToken t) => t.text == 'style' && t.startIndex == 1,
      );
      expect(htmlTag.type, 'tag');
      expect(htmlTag.scope, 'tag.html');
      expect(htmlTag.language, 'html');
    });
  });

  // Upstream evidence for this whole group:
  // `src/vs/editor/standalone/browser/standaloneEditor.ts`
  // `getSafeTokenizationSupport(languageId)` returns the registered support,
  // else `{ getInitialState: () => NullState,
  //         tokenize: (line, hasEOL, state) => nullTokenize(languageId, state) }`,
  // and `tokenize(text, languageId)` loops over `splitLines(text)`, so every
  // line - including an empty one - gets exactly one token.
  // `src/vs/editor/common/languages/nullTokenize.ts` emits
  // `new Token(0, '', languageId)`; `LineTokens.convertToEndOffset` extends
  // it over `[0, line.length)`. The port records upstream's empty token type
  // `''` as `text` (StandardTokenType.Other), marks the token `isFallback`, and
  // reports `MonacoTokenizationSource.nullTokenization`.
  group('unregistered languages use upstream null tokenization', () {
    late Monaco monaco;
    setUp(() => monaco = Monaco());
    tearDown(() => monaco.dispose());

    test('one text token per line, covering the whole line', () {
      final MonacoTokenizationResult result = monaco.tokenizeResult(
        'var x = 1;',
        languageId: 'dart',
      );
      expect(result.languageId, 'dart');
      expect(result.source, MonacoTokenizationSource.nullTokenization);
      expect(result.usedFallback, isTrue);
      // `nullTokenize` returns `[new Token(0, '', languageId)]`, i.e. exactly
      // one token per line; `convertToEndOffset` closes it at the line end.
      expect(result.tokens, hasLength(1));
      final MonacoToken token = result.tokens.single;
      expect(token.text, 'var x = 1;');
      expect(token.startIndex, 0);
      expect(token.endIndex, 10);
      // Upstream's empty token type `''` is recorded as `text` (Other).
      expect(token.type, 'text');
      expect(token.scope, isNull);
      expect(token.language, isNull);
      expect(token.isFallback, isTrue, reason: 'null tokenization is not real');

      // `tokenize` returns the same token and keeps the marker.
      final List<MonacoToken> tokens = monaco.tokenize(
        'var x = 1;',
        languageId: 'dart',
      );
      expect(tokens, hasLength(1));
      expect(tokens.single.text, result.tokens.single.text);
      expect(tokens.single.type, 'text');
      expect(tokens.single.isFallback, isTrue);
    });

    test('empty lines still get one zero-length token (upstream splitLines)', () {
      // `splitLines('ab\n\ncd\n')` -> ['ab', '', 'cd', ''], one token each.
      final MonacoTokenizationResult result = monaco.tokenizeResult(
        'ab\n\ncd\n',
        languageId: 'dart',
      );
      expect(
        result.tokens
            .map((MonacoToken t) => (t.startIndex, t.endIndex, t.text, t.type))
            .toList(),
        <(int, int, String, String)>[
          (0, 2, 'ab', 'text'),
          (3, 3, '', 'text'),
          (4, 6, 'cd', 'text'),
          (7, 7, '', 'text'),
        ],
      );
    });

    test('state and type match upstream nullTokenize', () {
      // `getSafeTokenizationSupport` starts in `NullState` and
      // `nullTokenize` returns its input state unchanged, so every line both
      // starts and ends in it and carries one `text` (Other) token spanning the
      // line.
      final TokenizedDocument document = monaco.tokenizers.safeTokenize(
        'var x\n\n',
        languageId: 'dart',
      );
      expect(document.lines, hasLength(3));
      for (final TokenizedLine line in document.lines) {
        expect(line.endState, isA<NullTokenizeState>());
        expect(line.tokens, hasLength(1));
        expect(line.tokens.single.type, 'text');
        expect(line.tokens.single.startIndex, 0);
        expect(line.tokens.single.endIndex, line.text.length);
      }
    });

    // `allowFallback` is a port-only strict guard: upstream always uses the
    // safe null tokenization and has no option to throw instead.
    test('allowFallback: false rejects unregistered languages', () {
      expect(
        () => monaco.tokenize(
          'var x = 1;',
          languageId: 'dart',
          allowFallback: false,
        ),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message,
            'message',
            contains('dart'),
          ),
        ),
      );
      expect(
        () => monaco.tokenizeResult(
          'x',
          languageId: 'dart',
          allowFallback: false,
        ),
        throwsStateError,
      );
      expect(
        () => monaco.colorize('x', languageId: 'dart', allowFallback: false),
        throwsStateError,
      );
      // Registered languages still work with allowFallback: false.
      expect(
        monaco
            .tokenize('42', languageId: 'json', allowFallback: false)
            .map((MonacoToken t) => t.type)
            .toList(),
        <String>['number'],
      );
    });

    test('null-tokenization colorize spans use upstream _fakeColorize '
        '(default metadata -> mtk1)', () {
      // Upstream `Colorizer.colorize`: an unregistered language goes through
      // `_fakeColorize` (`colorizer.ts:111-167`), whose default metadata
      // (`FontStyle.None`, `ColorId.DefaultForeground` 1,
      // `ColorId.DefaultBackground` 2) renders as `mtk1` – verified with the
      // `monaco-editor` 0.57 Node oracle: `colorize('hello world', 'unknown')`
      // is a `mtk1` span, and the port's old `mtk-fallback` marker is not
      // upstream.
      final String html = monaco.colorize('var x = 1;', languageId: 'dart');
      expect(html, '<span class="mtk1">var x = 1;</span>');
      expect(
        monaco.colorize('var x = 1;\nconst y = 2;', languageId: 'dart'),
        '<span class="mtk1">var x = 1;</span>\n'
        '<span class="mtk1">const y = 2;</span>',
      );
      // A real tokenizer goes through the encoded metadata stream
      // (`mtk6` keyword, `mtk7` number in `vs`), never the fake path.
      expect(
        monaco.colorize('var x = 1;', languageId: 'javascript'),
        '<span class="mtk6">var</span>'
        '<span class="mtk1"> x = </span>'
        '<span class="mtk7">1</span>'
        '<span class="mtk1">;</span>',
      );
    });
  });

  group('tokenizer registration and unregistration', () {
    late Monaco monaco;
    setUp(() => monaco = Monaco());
    tearDown(() => monaco.dispose());

    test(
      'registerTokenizer wires a custom language through tokenize/colorize',
      () {
        expect(monaco.hasTokenizer('shout'), isFalse);
        monaco.registerTokenizer('shout', const _ShoutTokenizer());
        expect(monaco.hasTokenizer('shout'), isTrue);
        expect(monaco.tokenizers.supportFor('shout'), isA<_ShoutTokenizer>());

        final MonacoTokenizationResult result = monaco.tokenizeResult(
          'hi there',
          languageId: 'shout',
        );
        expect(result.source, MonacoTokenizationSource.languageTokenizer);
        expect(result.usedFallback, isFalse);
        expect(
          result.tokens
              .map((MonacoToken t) => (t.text, t.type, t.scope, t.isFallback))
              .toList(),
          <(String, String, String?, bool)>[
            ('hi', 'keyword', 'keyword.shout', false),
            (' ', 'text', null, false),
            ('there', 'keyword', 'keyword.shout', false),
          ],
        );
        expect(
          monaco.colorize('hi there', languageId: 'shout'),
          '<span class="mtk6">hi</span>'
          '<span class="mtk1"> </span>'
          '<span class="mtk6">there</span>',
        );
      },
    );

    test('unregisterTokenizer restores upstream null tokenization', () {
      monaco.registerTokenizer('shout', const _ShoutTokenizer());
      expect(monaco.unregisterTokenizer('shout'), isTrue);
      expect(monaco.unregisterTokenizer('shout'), isFalse);
      expect(monaco.hasTokenizer('shout'), isFalse);

      final MonacoTokenizationResult result = monaco.tokenizeResult(
        'hi there',
        languageId: 'shout',
      );
      // Upstream `nullTokenize` (see the group above): one `text` token
      // covering the whole line, not a regex classification.
      expect(result.source, MonacoTokenizationSource.nullTokenization);
      expect(result.tokens.single.text, 'hi there');
      expect(result.tokens.single.type, 'text');
      expect(result.tokens.single.isFallback, isTrue);
      expect(
        monaco.colorize('hi there', languageId: 'shout'),
        '<span class="mtk1">hi there</span>',
      );
    });

    test('registering a tokenizer replaces the null fallback for that id', () {
      // Before registering, `dart` is an unregistered language and therefore
      // tokenized by upstream's safe null support (`getSafeTokenizationSupport`
      // -> `nullTokenize`).
      final MonacoTokenizationResult before = monaco.tokenizeResult(
        'hi',
        languageId: 'dart',
      );
      expect(before.source, MonacoTokenizationSource.nullTokenization);
      expect(before.tokens.single.type, 'text');

      monaco.registerTokenizer('dart', const _ShoutTokenizer());
      final MonacoTokenizationResult after = monaco.tokenizeResult(
        'hi',
        languageId: 'dart',
      );
      expect(after.source, MonacoTokenizationSource.languageTokenizer);
      expect(after.tokens.single.type, 'keyword');
      expect(after.tokens.single.scope, 'keyword.shout');
      expect(after.tokens.single.isFallback, isFalse);
    });

    test('the registry itself is the registration API', () {
      monaco.tokenizers.register('shout', const _ShoutTokenizer());
      expect(monaco.hasTokenizer('shout'), isTrue);
      expect(
        monaco.tokenize('ok', languageId: 'shout').single.scope,
        'keyword.shout',
      );
      expect(monaco.tokenizers.unregister('shout'), isA<_ShoutTokenizer>());
      expect(monaco.hasTokenizer('shout'), isFalse);
    });

    test(
      'registering over a built-in replaces it; re-registering restores it',
      () {
        expect(monaco.tokenize('42', languageId: 'json').single.type, 'number');
        monaco.registerTokenizer('json', const _ShoutTokenizer());
        final List<MonacoToken> overridden = monaco.tokenize(
          'ab',
          languageId: 'json',
        );
        expect(overridden.single.type, 'keyword');
        expect(overridden.single.scope, 'keyword.shout');

        expect(monaco.unregisterTokenizer('json'), isTrue);
        final MonacoTokenizationResult fallback = monaco.tokenizeResult(
          'ab',
          languageId: 'json',
        );
        // Upstream `nullTokenize` emits `new Token(0, '', languageId)` and
        // `convertToEndOffset` extends it over `ab`; the port records upstream's
        // empty token type `''` as `text`.
        expect(fallback.source, MonacoTokenizationSource.nullTokenization);
        expect(fallback.tokens.single.type, 'text');
        expect(fallback.tokens.single.text, 'ab');
        expect(fallback.tokens.single.isFallback, isTrue);

        monaco.registerTokenizer('json', const JsonTokenizer());
        final List<MonacoToken> restored = monaco.tokenize(
          '42',
          languageId: 'json',
        );
        expect(restored.single.type, 'number');
        expect(restored.single.scope, 'number.json');
        expect(restored.single.isFallback, isFalse);
      },
    );

    test('unregistering plaintext uses upstream null tokenization', () {
      expect(
        monaco.tokenize('const x = 1;', languageId: 'plaintext').single.type,
        'text',
      );
      expect(monaco.unregisterTokenizer('plaintext'), isTrue);
      final MonacoTokenizationResult result = monaco.tokenizeResult(
        'const x = 1;',
        languageId: 'plaintext',
      );
      // Registered plaintext and upstream's null tokenizer both emit one
      // unscoped `text` token per line; only the source marker differs.
      expect(result.source, MonacoTokenizationSource.nullTokenization);
      expect(result.tokens, hasLength(1));
      expect(result.tokens.single.text, 'const x = 1;');
      expect(result.tokens.single.type, 'text');
      monaco.registerTokenizer('plaintext', const PlaintextTokenizer());
      expect(monaco.hasTokenizer('plaintext'), isTrue);
      expect(
        monaco.tokenizeResult('x', languageId: 'plaintext').usedFallback,
        isFalse,
      );
    });

    test('independent Monaco instances have independent registries', () {
      final Monaco other = Monaco();
      addTearDown(other.dispose);
      monaco.registerTokenizer('shout', const _ShoutTokenizer());
      expect(monaco.hasTokenizer('shout'), isTrue);
      expect(other.hasTokenizer('shout'), isFalse);
      // The global singleton also starts with the built-ins.
      expect(Monaco.instance.hasTokenizer('json'), isTrue);
      expect(Monaco.instance.hasTokenizer('shout'), isFalse);
    });
  });

  group('colorize output semantics', () {
    late Monaco monaco;
    setUp(() => monaco = Monaco());
    tearDown(() => monaco.dispose());

    test('JSON and TypeScript classes follow upstream metadata (mtk<fg>)', () {
      // `monaco-editor` 0.57 Node oracle (`vs`): JSON `{`/`: `/`}` are
      // `mtk1`, the property key `"a"` is `mtk20`, `true` (keyword.json) is
      // `mtk5`; TypeScript `const` is `mtk6`, ` x = ` / `;` `mtk1`, the number
      // `1` `mtk7`. The port's collapsed span text matches the oracle.
      expect(
        monaco.colorize('{"a": true}', languageId: 'json'),
        '<span class="mtk1">{</span>'
        '<span class="mtk20">&quot;a&quot;</span>'
        '<span class="mtk1">: </span>'
        '<span class="mtk5">true</span>'
        '<span class="mtk1">}</span>',
      );
      expect(
        monaco.colorize('const x = 1;', languageId: 'typescript'),
        '<span class="mtk6">const</span>'
        '<span class="mtk1"> x = </span>'
        '<span class="mtk7">1</span>'
        '<span class="mtk1">;</span>',
      );
    });

    test('HTML is escaped and uses upstream metadata tag/attribute classes', () {
      // `monaco-editor` 0.57 Node oracle (`vs`): `<`/`=`/`>`/`</` are `mtk10`,
      // the tag name `div` is `mtk14`, the attribute name `class` `mtk4`, its
      // quoted value `"x"` `mtk6`, and text `hi` `mtk1`.
      final String html = monaco.colorize(
        '<div class="x">hi</div>',
        languageId: 'html',
      );
      expect(
        html,
        '<span class="mtk10">&lt;</span>'
        '<span class="mtk14">div</span>'
        '<span class="mtk1"> </span>'
        '<span class="mtk4">class</span>'
        '<span class="mtk10">=</span>'
        '<span class="mtk6">&quot;x&quot;</span>'
        '<span class="mtk10">&gt;</span>'
        '<span class="mtk1">hi</span>'
        '<span class="mtk10">&lt;&#47;</span>'
        '<span class="mtk14">div</span>'
        '<span class="mtk10">&gt;</span>',
      );
    });

    test('plaintext escapes the whole line as one default-metadata span', () {
      expect(
        monaco.colorize('a < b & c'),
        '<span class="mtk1">a &lt; b &amp; c</span>',
      );
      expect(monaco.colorize(''), '');
      expect(monaco.colorize('\n'), '\n');
    });

    test('multi-line real tokenization keeps the line break as plain text', () {
      final String html = monaco.colorize(
        'const x = 1;\nconst y = 2;',
        languageId: 'typescript',
      );
      final List<String> lines = html.split('\n');
      expect(lines, hasLength(2));
      expect(lines[0], startsWith('<span class="mtk6">const</span>'));
      expect(lines[0], endsWith('<span class="mtk1">;</span>'));
      expect(lines[1], startsWith('<span class="mtk6">const</span>'));
      expect(lines[1], contains('<span class="mtk7">2</span>'));
    });

    test('colorizeModelLine tokenizes the model language at that line', () {
      final MonacoModel model = monaco.createModel(
        id: 'data.json',
        text: '{"a": 1}\n{"b": 2}',
        languageId: 'json',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk1">{</span>'
        '<span class="mtk20">&quot;b&quot;</span>'
        '<span class="mtk1">: </span>'
        '<span class="mtk7">2</span>'
        '<span class="mtk1">}</span>',
      );
      // Out-of-range line numbers clamp like before.
      expect(
        monaco.colorizeModelLine(model, 99),
        monaco.colorizeModelLine(model, 2),
      );
    });
  });
}
