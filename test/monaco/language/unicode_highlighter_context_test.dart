// Tests for comment/string handling and tokenization integration of the
// unicode highlighter (MON-F-60).
//
// Upstream computes ranges in the worker (counters include every detected
// character) and hides comment/string decorations through token metadata:
// `hideInCommentTokens: !includeComments`, `hideInStringTokens:
// !includeStrings`, implemented by `isModelDecorationInComment` /
// `isModelDecorationInString` in `viewModelDecoration.ts`.  This port applies
// the same rule through a context callback and keeps the worker's raw counters.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/languages/builtin_tokenizers.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

/// Minimal target backed by in-memory lines.
class _Lines implements UnicodeCharacterSearcherTarget {
  _Lines(String text) : lines = text.split('\n');

  final List<String> lines;

  @override
  int getLineCount() => lines.length;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];
}

/// Minimal tokenizer state for synthetic token streams.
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

UnicodeHighlighter _service({
  UnicodeHighlightOptions options = const UnicodeHighlightOptions(),
  bool workspaceTrusted = true,
}) => UnicodeHighlighter(options: options, workspaceTrusted: workspaceTrusted);

UnicodeHighlightsResult _scan(
  String text, {
  UnicodeHighlightOptions options = const UnicodeHighlightOptions(),
  bool workspaceTrusted = true,
  UnicodeHighlightContextProvider? contextProvider,
}) => _service(
  options: options,
  workspaceTrusted: workspaceTrusted,
).highlightTarget(_Lines(text), contextProvider: contextProvider);

List<String> _positions(UnicodeHighlightsResult result) => result.highlights
    .map(
      (UnicodeHighlight h) =>
          '${h.range.startLineNumber}:${h.range.startColumn}-'
          '${h.range.endColumn}',
    )
    .toList(growable: false);

List<String> _flags(UnicodeHighlightsResult result) => result.highlights
    .map(
      (UnicodeHighlight h) =>
          '${h.inComment ? 'C' : '-'}${h.inString ? 'S' : '-'}',
    )
    .toList(growable: false);

/// Line-based classifier for the three-line fixture:
/// line 1 code, line 2 comment, line 3 string.
UnicodeHighlightContext _threeLineFixture(
  int lineNumber,
  int startColumn,
  int endColumn,
) {
  if (lineNumber == 2) return const UnicodeHighlightContext(inComment: true);
  if (lineNumber == 3) return const UnicodeHighlightContext(inString: true);
  return UnicodeHighlightContext.none;
}

const UnicodeHighlightContext _commentContext = UnicodeHighlightContext(
  inComment: true,
);
const UnicodeHighlightContext _stringContext = UnicodeHighlightContext(
  inString: true,
);
UnicodeHighlightContext _alwaysComment(int line, int start, int end) =>
    _commentContext;
UnicodeHighlightContext _alwaysString(int line, int start, int end) =>
    _stringContext;

const String _threeLines = 'a\u200Bb\n// c\u200Bd\n"s\u200Bt"';

void main() {
  group('includeComments / includeStrings callback behaviour', () {
    test('trusted defaults: comments hidden, strings and code included', () {
      final UnicodeHighlightsResult result = _scan(
        _threeLines,
        contextProvider: _threeLineFixture,
      );
      // includeComments defaults to 'inUntrustedWorkspace' => false when
      // trusted; includeStrings defaults to true.
      expect(_positions(result), <String>['1:2-3', '3:3-4']);
      expect(_flags(result), <String>['--', '-S']);
      // The worker counters still include the suppressed comment character.
      expect(result.invisibleCharacterCount, 3);
      expect(result.ambiguousCharacterCount, 0);
      expect(result.totalCharacterCount, 3);
    });

    test('includeComments: enabled includes comment characters', () {
      final UnicodeHighlightsResult result = _scan(
        _threeLines,
        options: const UnicodeHighlightOptions(
          includeComments: UnicodeHighlightToggle.enabled,
        ),
        contextProvider: _threeLineFixture,
      );
      expect(_positions(result), <String>['1:2-3', '2:5-6', '3:3-4']);
      expect(_flags(result), <String>['--', 'C-', '-S']);
      expect(result.invisibleCharacterCount, 3);
    });

    test('includeStrings: disabled hides string characters', () {
      final UnicodeHighlightsResult result = _scan(
        _threeLines,
        options: const UnicodeHighlightOptions(
          includeComments: UnicodeHighlightToggle.enabled,
          includeStrings: UnicodeHighlightToggle.disabled,
        ),
        contextProvider: _threeLineFixture,
      );
      expect(_positions(result), <String>['1:2-3', '2:5-6']);
      expect(_flags(result), <String>['--', 'C-']);
      expect(result.invisibleCharacterCount, 3);
    });

    test('both disabled: only code characters are reported', () {
      final UnicodeHighlightsResult result = _scan(
        _threeLines,
        options: const UnicodeHighlightOptions(
          includeComments: UnicodeHighlightToggle.disabled,
          includeStrings: UnicodeHighlightToggle.disabled,
        ),
        contextProvider: _threeLineFixture,
      );
      expect(_positions(result), <String>['1:2-3']);
      expect(_flags(result), <String>['--']);
      expect(result.invisibleCharacterCount, 3);
    });

    test('untrusted defaults: non-basic ASCII and comments are included', () {
      final UnicodeHighlightsResult result = _scan(
        _threeLines,
        workspaceTrusted: false,
        contextProvider: _threeLineFixture,
      );
      // Untrusted resolution: nonBasicASCII=true, includeComments=true,
      // includeStrings=true.  All three ZWSPs are reported as non-basic ASCII.
      expect(_positions(result), <String>['1:2-3', '2:5-6', '3:3-4']);
      expect(_flags(result), <String>['--', 'C-', '-S']);
      expect(
        result.highlights.map((UnicodeHighlight h) => h.reason.kind).toSet(),
        <UnicodeHighlightReasonKind>{UnicodeHighlightReasonKind.nonBasicAscii},
      );
      expect(result.nonBasicAsciiCharacterCount, 3);
      expect(result.invisibleCharacterCount, 0);
    });

    test('includeStrings: inUntrustedWorkspace follows workspace trust', () {
      const UnicodeHighlightOptions options = UnicodeHighlightOptions(
        includeStrings: UnicodeHighlightToggle.inUntrustedWorkspace,
      );
      // Trusted: 'inUntrustedWorkspace' => false, so the string is hidden.
      final UnicodeHighlightsResult trusted = _scan(
        _threeLines,
        options: options,
        contextProvider: _threeLineFixture,
      );
      expect(_positions(trusted), <String>['1:2-3']);

      // Untrusted: string is included (and non-basic ASCII is on).
      final UnicodeHighlightsResult untrusted = _scan(
        _threeLines,
        options: options,
        workspaceTrusted: false,
        contextProvider: _threeLineFixture,
      );
      expect(_positions(untrusted), <String>['1:2-3', '2:5-6', '3:3-4']);
    });

    test('comment-only document: hidden by default, counter still counts', () {
      final UnicodeHighlightsResult hidden = _scan(
        '// a\u200Bb',
        contextProvider: _alwaysComment,
      );
      expect(hidden.highlights, isEmpty);
      expect(hidden.isEmpty, isTrue);
      expect(hidden.invisibleCharacterCount, 1);
      expect(hidden.totalCharacterCount, 1);

      final UnicodeHighlightsResult shown = _scan(
        '// a\u200Bb',
        options: const UnicodeHighlightOptions(
          includeComments: UnicodeHighlightToggle.enabled,
        ),
        contextProvider: _alwaysComment,
      );
      expect(_positions(shown), <String>['1:5-6']);
      expect(_flags(shown), <String>['C-']);
      expect(shown.highlights.single.inComment, isTrue);
    });

    test('string-only document: included by default', () {
      final UnicodeHighlightsResult shown = _scan(
        '"a\u200Bb"',
        contextProvider: _alwaysString,
      );
      expect(_positions(shown), <String>['1:3-4']);
      expect(_flags(shown), <String>['-S']);

      final UnicodeHighlightsResult hidden = _scan(
        '"a\u200Bb"',
        options: const UnicodeHighlightOptions(
          includeStrings: UnicodeHighlightToggle.disabled,
        ),
        contextProvider: _alwaysString,
      );
      expect(hidden.highlights, isEmpty);
      expect(hidden.invisibleCharacterCount, 1);
    });

    test('context callback receives 1-based end-exclusive columns and is '
        'only consulted for would-be highlights', () {
      final List<String> calls = <String>[];
      final UnicodeHighlightsResult result = _scan(
        'a\u200Bb plain',
        contextProvider: (int line, int start, int end) {
          calls.add('$line:$start-$end');
          return UnicodeHighlightContext.none;
        },
      );
      expect(calls, <String>['1:2-3']);
      expect(_positions(result), <String>['1:2-3']);
    });

    test('hasMore interacts with hidden comment characters', () {
      final UnicodeHighlightsResult result = _scan(
        '// ${'\u200B' * 1001}',
        contextProvider: _alwaysComment,
      );
      // Every detection is in a comment and comments are hidden by default,
      // but the worker counters and cap still reflect the raw scan.
      expect(result.highlights, isEmpty);
      expect(result.hasMore, isTrue);
      expect(result.invisibleCharacterCount, 1001);
    });
  });

  group('toStandardTokenType (upstream tokenization.ts)', () {
    test('classifies comment, string and regex scopes', () {
      const Map<String, UnicodeHighlightTokenType> cases =
          <String, UnicodeHighlightTokenType>{
            'comment': UnicodeHighlightTokenType.comment,
            'comment.line': UnicodeHighlightTokenType.comment,
            'comment.block': UnicodeHighlightTokenType.comment,
            'comment.block.json': UnicodeHighlightTokenType.comment,
            'comment.line.json': UnicodeHighlightTokenType.comment,
            'comment.doc.ts': UnicodeHighlightTokenType.comment,
            'comment.content': UnicodeHighlightTokenType.comment,
            'string': UnicodeHighlightTokenType.string,
            'string.quoted': UnicodeHighlightTokenType.string,
            'string.key.json': UnicodeHighlightTokenType.string,
            'string.value.json': UnicodeHighlightTokenType.string,
            'string.escape': UnicodeHighlightTokenType.string,
            'string.invalid': UnicodeHighlightTokenType.string,
            'regex': UnicodeHighlightTokenType.regex,
            'regexp': UnicodeHighlightTokenType.regex,
            'regex.ts': UnicodeHighlightTokenType.regex,
            'keyword': UnicodeHighlightTokenType.other,
            'keyword.ts': UnicodeHighlightTokenType.other,
            'identifier': UnicodeHighlightTokenType.other,
            'delimiter': UnicodeHighlightTokenType.other,
            'tag.css': UnicodeHighlightTokenType.other,
            'text': UnicodeHighlightTokenType.other,
            '': UnicodeHighlightTokenType.other,
          };
      cases.forEach((String tokenType, UnicodeHighlightTokenType expected) {
        expect(
          toStandardTokenType(tokenType),
          expected,
          reason: 'token type "$tokenType"',
        );
      });
    });
  });

  group('TokenizedUnicodeHighlightContext', () {
    List<TokenizedToken> syntheticTokens() => <TokenizedToken>[
      const TokenizedToken(
        startIndex: 0,
        endIndex: 4,
        type: 'comment',
        scope: 'comment.ts',
        language: 'ts',
      ),
      const TokenizedToken(startIndex: 4, endIndex: 7, type: 'text'),
      const TokenizedToken(
        startIndex: 7,
        endIndex: 12,
        type: 'string',
        scope: 'string.ts',
        language: 'ts',
      ),
      const TokenizedToken(
        startIndex: 12,
        endIndex: 14,
        type: 'regex',
        scope: 'regex.ts',
        language: 'ts',
      ),
    ];

    TokenizedUnicodeHighlightContext syntheticContext() =>
        TokenizedUnicodeHighlightContext(<TokenizedLine>[
          TokenizedLine(
            lineNumber: 1,
            startOffset: 0,
            text: '//abxyz"str"rx',
            tokens: syntheticTokens(),
            endState: const _NoState(),
          ),
        ]);

    test('maps token ranges to comment/string context', () {
      final TokenizedUnicodeHighlightContext context = syntheticContext();
      // //ab -> comment; xyz -> code; "str" -> string; rx -> regex (not hidden).
      expect(context.contextAt(1, 1, 2).inComment, isTrue);
      expect(context.contextAt(1, 3, 4).inComment, isTrue); // 'a'
      expect(context.contextAt(1, 5, 6).isCode, isTrue); // x in xyz
      expect(context.contextAt(1, 8, 9).inString, isTrue); // opening quote
      expect(context.contextAt(1, 9, 10).inString, isTrue); // s
      expect(context.contextAt(1, 13, 14).isCode, isTrue); // regex token
      // Unknown line -> code (no context).
      expect(context.contextAt(2, 1, 2).isCode, isTrue);
    });

    test('mirrors upstream testTokensInRange boundary handling', () {
      // Synthetic line "aabbcc": comment [0,2), text [2,4), string [4,6).
      final TokenizedUnicodeHighlightContext context =
          TokenizedUnicodeHighlightContext(<TokenizedLine>[
            TokenizedLine(
              lineNumber: 1,
              startOffset: 0,
              text: 'aabbcc',
              tokens: const <TokenizedToken>[
                TokenizedToken(
                  startIndex: 0,
                  endIndex: 2,
                  type: 'comment',
                  scope: 'comment.ts',
                ),
                TokenizedToken(startIndex: 2, endIndex: 4, type: 'text'),
                TokenizedToken(
                  startIndex: 4,
                  endIndex: 6,
                  type: 'string',
                  scope: 'string.ts',
                ),
              ],
              endState: const _NoState(),
            ),
          ]);

      expect(
        context.contextAt(1, 1, 2).inComment,
        isTrue,
      ); // first comment char
      // Upstream's loop includes a token starting at `endColumn - 1`; the
      // comment token ends at offset 2 while a text token starts there, so the
      // last comment character is not classified as "in comment".
      expect(context.contextAt(1, 2, 3).isCode, isTrue);
      expect(context.contextAt(1, 3, 4).isCode, isTrue); // text char
      expect(context.contextAt(1, 5, 6).inString, isTrue); // string char
      expect(context.contextAt(1, 6, 7).inString, isTrue); // last string char
    });

    test('drives includeComments/includeStrings on a target', () {
      // Line 1 is the synthetic four-token line from above; lines 2-4 are one
      // token each: comment, code and string, each with a ZWSP in the middle.
      const String line = '//abxyz"str"rx';
      final List<String> regions = <String>['a\u200Bb', 'c\u200Bd', 'e\u200Bf'];
      final List<TokenizedLine> lines = <TokenizedLine>[
        TokenizedLine(
          lineNumber: 1,
          startOffset: 0,
          text: line,
          tokens: syntheticTokens(),
          endState: const _NoState(),
        ),
        TokenizedLine(
          lineNumber: 2,
          startOffset: line.length + 1,
          text: regions[0],
          tokens: const <TokenizedToken>[
            TokenizedToken(
              startIndex: 0,
              endIndex: 3,
              type: 'comment',
              scope: 'comment.ts',
            ),
          ],
          endState: const _NoState(),
        ),
        TokenizedLine(
          lineNumber: 3,
          startOffset: line.length + 1 + regions[0].length + 1,
          text: regions[1],
          tokens: const <TokenizedToken>[
            TokenizedToken(startIndex: 0, endIndex: 3, type: 'text'),
          ],
          endState: const _NoState(),
        ),
        TokenizedLine(
          lineNumber: 4,
          startOffset:
              line.length + 1 + regions[0].length + 1 + regions[1].length + 1,
          text: regions[2],
          tokens: const <TokenizedToken>[
            TokenizedToken(
              startIndex: 0,
              endIndex: 3,
              type: 'string',
              scope: 'string.ts',
            ),
          ],
          endState: const _NoState(),
        ),
      ];
      final TokenizedUnicodeHighlightContext multi =
          TokenizedUnicodeHighlightContext(lines);

      const String text = '$line\na\u200Bb\nc\u200Bd\ne\u200Bf';
      final UnicodeHighlightsResult defaults = _scan(
        text,
        contextProvider: multi.contextAt,
      );
      // Line 2 comment hidden, line 3 code + line 4 string included.
      expect(_positions(defaults), <String>['3:2-3', '4:2-3']);
      expect(_flags(defaults), <String>['--', '-S']);

      final UnicodeHighlightsResult all = _scan(
        text,
        options: const UnicodeHighlightOptions(
          includeComments: UnicodeHighlightToggle.enabled,
        ),
        contextProvider: multi.contextAt,
      );
      expect(_positions(all), <String>['2:2-3', '3:2-3', '4:2-3']);
      expect(_flags(all), <String>['C-', '--', '-S']);
    });
  });

  group('built-in tokenizer integration (TypeScript)', () {
    const String source = 'const s = "é"; // é';
    // 0-based offsets: string é at 11, comment é at 18.
    // 1-based columns: string é at 12, comment é at 19.

    late LanguageTokenizationRegistry registry;
    late TokenizedDocument tokenized;
    late TokenizedUnicodeHighlightContext context;

    setUp(() {
      registry = LanguageTokenizationRegistry();
      registerBuiltinTokenizers(registry);
      tokenized = registry.tokenize(source, languageId: 'typescript')!;
      context = TokenizedUnicodeHighlightContext.fromDocument(tokenized);
    });

    test('context classifies the tokenizer stream like upstream', () {
      expect(tokenized.languageId, 'typescript');
      expect(context.contextAt(1, 12, 13).inString, isTrue);
      expect(context.contextAt(1, 19, 20).inComment, isTrue);
      expect(context.contextAt(1, 1, 6).isCode, isTrue); // `const`
      expect(context.contextAt(1, 10, 11).isCode, isTrue); // space before quote
      // The opening quote belongs to the string token, like upstream.
      expect(context.contextAt(1, 11, 12).inString, isTrue);
    });

    test(
      'default options: string é highlighted, comment é hidden and counted',
      () {
        const UnicodeHighlightOptions options = UnicodeHighlightOptions(
          nonBasicASCII: UnicodeHighlightToggle.enabled,
        );
        final UnicodeHighlightsResult result = _scan(
          source,
          options: options,
          contextProvider: context.contextAt,
        );
        expect(_positions(result), <String>['1:12-13']);
        expect(_flags(result), <String>['-S']);
        expect(result.highlights.single.character, 'é');
        expect(result.nonBasicAsciiCharacterCount, 2); // both é were detected
      },
    );

    test('includeComments enabled adds the comment character', () {
      const UnicodeHighlightOptions options = UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.enabled,
        includeComments: UnicodeHighlightToggle.enabled,
      );
      final UnicodeHighlightsResult result = _scan(
        source,
        options: options,
        contextProvider: context.contextAt,
      );
      expect(_positions(result), <String>['1:12-13', '1:19-20']);
      expect(_flags(result), <String>['-S', 'C-']);
      expect(result.nonBasicAsciiCharacterCount, 2);
      expect(result.highlights[0].inString, isTrue);
      expect(result.highlights[0].inComment, isFalse);
      expect(result.highlights[1].inComment, isTrue);
      expect(result.highlights[1].inString, isFalse);
    });

    test(
      'includeStrings disabled with comments enabled keeps only the comment',
      () {
        const UnicodeHighlightOptions options = UnicodeHighlightOptions(
          nonBasicASCII: UnicodeHighlightToggle.enabled,
          includeComments: UnicodeHighlightToggle.enabled,
          includeStrings: UnicodeHighlightToggle.disabled,
        );
        final UnicodeHighlightsResult result = _scan(
          source,
          options: options,
          contextProvider: context.contextAt,
        );
        expect(_positions(result), <String>['1:19-20']);
        expect(_flags(result), <String>['C-']);
        expect(result.nonBasicAsciiCharacterCount, 2);
      },
    );

    test('both disabled: nothing reported, raw counters preserved', () {
      const UnicodeHighlightOptions options = UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.enabled,
        includeComments: UnicodeHighlightToggle.disabled,
        includeStrings: UnicodeHighlightToggle.disabled,
      );
      final UnicodeHighlightsResult result = _scan(
        source,
        options: options,
        contextProvider: context.contextAt,
      );
      expect(result.highlights, isEmpty);
      expect(result.nonBasicAsciiCharacterCount, 2);
      expect(result.totalCharacterCount, 2);
    });

    test('Document integration produces document offsets', () {
      const UnicodeHighlightOptions options = UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.enabled,
        includeComments: UnicodeHighlightToggle.enabled,
      );
      final Document document = Document.create(source);
      final UnicodeHighlightsResult result = _service(options: options)
          .highlight(document, contextProvider: context.contextAt);
      expect(_positions(result), <String>['1:12-13', '1:19-20']);
      expect(
        result.highlights
            .map((UnicodeHighlight h) => '${h.startOffset}-${h.endOffset}')
            .toList(),
        <String>['11-12', '18-19'],
      );
      for (final UnicodeHighlight h in result.highlights) {
        expect(
          h.startOffset,
          document.getOffsetAt(h.range.startLineNumber, h.range.startColumn),
        );
      }
    });
  });
}
