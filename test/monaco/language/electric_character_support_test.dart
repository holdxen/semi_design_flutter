// Upstream-derived tests for `__electricCharacterSupport` (Part A) and for
// the `RichEditBrackets` / `BracketElectricCharacterSupport` model that the
// electric-character typing interceptor reads (Part B support layer).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/languages/languageConfiguration.ts:101-107`
//     (`__electricCharacterSupport?: { docComment?: IDocComment }`) and
//     `:194-203` (`IDocComment { open; close? }`).
//   * `src/vs/editor/common/languages/supports/characterPair.ts:14-46` —
//     `CharacterPairSupport` building `_autoClosingPairs` from
//     `autoClosingPairs` else `brackets`, then pushing the doc-comment pair
//     with `close: docComment.close || ''` (`:27-31`), and
//     `_surroundingPairs = config.surroundingPairs || this._autoClosingPairs`
//     (`:44`).
//   * `src/vs/editor/common/languages/languageConfigurationRegistry.ts:
//     242-273` — `combineLanguageConfigurations` incl. the
//     `__electricCharacterSupport` merge (`:268`), and `:405-419` —
//     `ResolvedLanguageConfiguration.brackets` / `.electricCharacter`.
//   * `src/vs/editor/common/languages/supports/electricCharacter.ts` — the
//     whole file (`getElectricCharacters`, `onElectricCharacter`).
//   * `src/vs/editor/test/common/modes/supports/electricCharacter.test.ts`
//     — the `getElectricCharacters ... dedups` and `matchOpenBracket` cases
//     mirrored below (tokens built as upstream's `createFakeScopedLineTokens`
//     does: one token per `TokenText` entry).
//   * `src/vs/workbench/contrib/codeEditor/common/
//     languageConfigurationExtensionPoint.ts:445` (the JSON *file* handler
//     drops the key) vs.
//     `src/vs/editor/standalone/browser/standaloneLanguages.ts:103-110`
//     (`setLanguageConfiguration` registers the typed configuration as-is,
//     priority 100) — the port's Map parsing adapts the latter.
//
// The port's configuration data classes carry identity equality (the file's
// convention), so pair/field values are asserted through their fields.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/electric_character.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';

/// One token of a line, mirroring upstream's test `TokenText`
/// (`modesTestUtils.ts`): a single `[start, end)` run of [type].
TokenizedToken _token(int start, int end, {String type = 'other'}) =>
    TokenizedToken(
      startIndex: start,
      endIndex: end,
      type: type,
      language: '',
    );

/// `(open, close)` projections — the config classes compare by identity.
List<(String, String)> _pairs(Iterable<CharacterPair> pairs) =>
    <(String, String)>[
      for (final CharacterPair pair in pairs) (pair.open, pair.close),
    ];

RichEditBrackets _brackets() => RichEditBrackets(
      'test',
      const <CharacterPair>[
        CharacterPair('{', '}'),
        CharacterPair('(', ')'),
      ],
    );

void main() {
  group('BracketElectricCharacterSupport (electricCharacter.test.ts)', () {
    test('getElectricCharacters uses all sources and dedups', () {
      final BracketElectricCharacterSupport support =
          BracketElectricCharacterSupport(_brackets());
      expect(support.getElectricCharacters(), <String>['}', ')']);
    });

    test('matchOpenBracket', () {
      final BracketElectricCharacterSupport support =
          BracketElectricCharacterSupport(_brackets());

      // upstream: testDoesNothing(sup, [{text:'\t{'}], '\t', 1)
      expect(
        support.onElectricCharacter(
          character: '\t',
          lineContent: '\t{',
          tokens: <TokenizedToken>[_token(0, 2)],
          column: 1,
        ),
        isNull,
      );
      // upstream: ..., '\t', 2
      expect(
        support.onElectricCharacter(
          character: '\t',
          lineContent: '\t{',
          tokens: <TokenizedToken>[_token(0, 2)],
          column: 2,
        ),
        isNull,
      );
      // upstream: testDoesNothing(sup, [{text:'\t\t'}], '{', 3) — the found
      // bracket opens a pair, so there is nothing to re-indent against.
      expect(
        support.onElectricCharacter(
          character: '{',
          lineContent: '\t\t',
          tokens: <TokenizedToken>[_token(0, 2)],
          column: 3,
        ),
        isNull,
      );

      // upstream: testDoesNothing(sup, [{text:'\t}'}], '\t', 1 / 2)
      expect(
        support.onElectricCharacter(
          character: '\t',
          lineContent: '\t}',
          tokens: <TokenizedToken>[_token(0, 2)],
          column: 1,
        ),
        isNull,
      );
      expect(
        support.onElectricCharacter(
          character: '\t',
          lineContent: '\t}',
          tokens: <TokenizedToken>[_token(0, 2)],
          column: 2,
        ),
        isNull,
      );

      // upstream: testMatchBracket(sup, [{text:'\t\t'}], '}', 3, '}')
      final ElectricCharacterAction? action = support.onElectricCharacter(
        character: '}',
        lineContent: '\t\t',
        tokens: <TokenizedToken>[_token(0, 2)],
        column: 3,
      );
      expect(action?.matchOpenBracket, '}');
    });

    test('comment/string/regex tokens never produce an electric action', () {
      final BracketElectricCharacterSupport support =
          BracketElectricCharacterSupport(_brackets());
      for (final String type in <String>['comment', 'string', 'regex']) {
        expect(
          support.onElectricCharacter(
            character: '}',
            lineContent: '\t\t',
            tokens: <TokenizedToken>[_token(0, 2, type: type)],
            column: 3,
          ),
          isNull,
          reason: 'a $type token must ignore brackets',
        );
      }
      // The same line with an `Other` token does act, so the gate is what
      // suppresses the action above.
      expect(
        support.onElectricCharacter(
          character: '}',
          lineContent: '\t\t',
          tokens: <TokenizedToken>[_token(0, 2)],
          column: 3,
        )?.matchOpenBracket,
        '}',
      );
    });

    test('other text on the line before the bracket suppresses the action', () {
      final BracketElectricCharacterSupport support =
          BracketElectricCharacterSupport(_brackets());
      // `a}` — upstream `onElectricCharacter`'s `/^\s*$/` check
      // (`electricCharacter.ts:57-61`).
      expect(
        support.onElectricCharacter(
          character: '}',
          lineContent: 'a',
          tokens: <TokenizedToken>[_token(0, 1)],
          column: 2,
        ),
        isNull,
      );
      // A multi-character close reports its full text lower-cased and needs
      // a whitespace-only prefix: `  en` + `d` acts, `x en` + `d` does not.
      final BracketElectricCharacterSupport wordSupport =
          BracketElectricCharacterSupport(
        RichEditBrackets(
          'test',
          const <CharacterPair>[CharacterPair('begin', 'end')],
        ),
      );
      expect(
        wordSupport.onElectricCharacter(
          character: 'd',
          lineContent: '  en',
          tokens: <TokenizedToken>[_token(0, 4)],
          column: 5,
        )?.matchOpenBracket,
        'end',
      );
      expect(
        wordSupport.onElectricCharacter(
          character: 'd',
          lineContent: 'x en',
          tokens: <TokenizedToken>[_token(0, 4)],
          column: 5,
        ),
        isNull,
      );
    });

    test('a language without brackets has no electric characters', () {
      final BracketElectricCharacterSupport empty =
          BracketElectricCharacterSupport(RichEditBrackets('test', const []));
      expect(empty.getElectricCharacters(), isEmpty);
      expect(
        empty.onElectricCharacter(
          character: '}',
          lineContent: '  ',
          tokens: <TokenizedToken>[_token(0, 2)],
          column: 3,
        ),
        isNull,
      );

      // Upstream's `ResolvedLanguageConfiguration.brackets` is null when the
      // configuration does not declare `brackets`; the support built from
      // that null is a no-op everywhere.
      final BracketElectricCharacterSupport none =
          BracketElectricCharacterSupport(null);
      expect(none.getElectricCharacters(), isEmpty);
      expect(
        none.onElectricCharacter(
          character: '}',
          lineContent: '  ',
          tokens: <TokenizedToken>[_token(0, 2)],
          column: 3,
        ),
        isNull,
      );
    });
  });

  group('__electricCharacterSupport feeds autoClosingPairs (characterPair.ts)', () {
    test('the docComment pair is appended after the configured pairs', () {
      const LanguageConfiguration configuration = LanguageConfiguration(
        brackets: <CharacterPair>[CharacterPair('{', '}')],
        electricCharacterSupport: ElectricCharacterSupport(
          docComment: DocComment(open: '/**', close: ' */'),
        ),
      );
      expect(
        _pairs(configuration.effectiveAutoClosingPairs),
        <(String, String)>[('{', '}'), ('/**', ' */')],
      );
      // The surrounding-pairs fallback reads the same effective list
      // (`characterPair.ts:44`), so the legacy pair is surround-able too.
      expect(configuration.effectiveSurroundingPairs.last.close, ' */');
    });

    test('`close || \'\'`: a missing close becomes the empty string', () {
      const LanguageConfiguration configuration = LanguageConfiguration(
        electricCharacterSupport: ElectricCharacterSupport(
          docComment: DocComment(open: '/**'),
        ),
      );
      // No `brackets` and no `autoClosingPairs`: the pushed docComment pair
      // is the whole effective list (`characterPair.ts:26` pushes into the
      // empty array).
      expect(configuration.brackets, isEmpty);
      expect(configuration.autoClosingPairs, isEmpty);
      expect(
        _pairs(configuration.effectiveAutoClosingPairs),
        <(String, String)>[('/**', '')],
      );
    });

    test('an explicit surroundingPairs list is kept as-is', () {
      const LanguageConfiguration configuration = LanguageConfiguration(
        electricCharacterSupport: ElectricCharacterSupport(
          docComment: DocComment(open: '/**', close: ' */'),
        ),
        surroundingPairs: <CharacterPair>[CharacterPair('<', '>')],
      );
      expect(
        _pairs(configuration.effectiveSurroundingPairs),
        <(String, String)>[('<', '>')],
      );
    });

    test('without the field the effective list is unchanged (default absent)', () {
      const LanguageConfiguration configured = LanguageConfiguration(
        autoClosingPairs: <CharacterPair>[CharacterPair('(', ')')],
      );
      expect(configured.electricCharacterSupport, isNull);
      expect(
        configured.effectiveAutoClosingPairs,
        same(configured.autoClosingPairs),
      );

      const LanguageConfiguration fromBrackets = LanguageConfiguration(
        brackets: <CharacterPair>[CharacterPair('{', '}')],
      );
      expect(fromBrackets.effectiveAutoClosingPairs, fromBrackets.brackets);

      const LanguageConfiguration empty = LanguageConfiguration();
      expect(empty.effectiveAutoClosingPairs, isEmpty);
      expect(empty.effectiveSurroundingPairs, isEmpty);
    });
  });

  group('compose merge (languageConfigurationRegistry.ts:268)', () {
    test('a higher registration without the field keeps the lower one', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register(
              'electric-merge-1',
              const LanguageConfiguration(
                brackets: <CharacterPair>[CharacterPair('{', '}')],
                electricCharacterSupport: ElectricCharacterSupport(
                  docComment: DocComment(open: '/**', close: ' */'),
                ),
              ),
            )
            ..register(
              'electric-merge-1',
              const LanguageConfiguration(
                comments: CommentRule(lineComment: '//'),
              ),
              10,
            );
      final LanguageConfiguration composed = registry.get('electric-merge-1')!;
      expect(composed.electricCharacterSupport?.docComment?.open, '/**');
      expect(composed.electricCharacterSupport?.docComment?.close, ' */');
      expect(composed.comments?.lineComment, '//');
      // The docComment pair survives the composition.
      expect(
        _pairs(composed.effectiveAutoClosingPairs),
        <(String, String)>[('{', '}'), ('/**', ' */')],
      );
    });

    test('a higher registration that declares it replaces it wholesale', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register(
              'electric-merge-2',
              const LanguageConfiguration(
                electricCharacterSupport: ElectricCharacterSupport(
                  docComment: DocComment(open: '/**', close: ' */'),
                ),
              ),
            )
            ..register(
              'electric-merge-2',
              const LanguageConfiguration(
                electricCharacterSupport: ElectricCharacterSupport(
                  docComment: DocComment(open: '/!*', close: ' !*'),
                ),
              ),
              10,
            );
      final DocComment? docComment =
          registry.get('electric-merge-2')?.electricCharacterSupport?.docComment;
      expect(docComment?.open, '/!*');
      expect(docComment?.close, ' !*');
    });

    test('a single registration is returned as-is (identity)', () {
      const LanguageConfiguration configuration = LanguageConfiguration(
        electricCharacterSupport: ElectricCharacterSupport(
          docComment: DocComment(open: '/**'),
        ),
      );
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register('electric-merge-3', configuration);
      expect(registry.get('electric-merge-3'), same(configuration));
    });
  });

  group('standalone setLanguageConfiguration JSON round-trip', () {
    late Monaco monaco;
    late List<MonacoSubscription> cleanup;

    setUp(() {
      monaco = Monaco();
      cleanup = <MonacoSubscription>[];
    });

    tearDown(() {
      for (final MonacoSubscription subscription in cleanup.reversed) {
        subscription.dispose();
      }
      monaco.dispose();
    });

    test('fromJson parses __electricCharacterSupport.docComment', () {
      final MonacoLanguageConfiguration parsed =
          MonacoLanguageConfiguration.fromJson(<String, Object?>{
            '__electricCharacterSupport': <String, Object?>{
              'docComment': <String, Object?>{
                'open': '/**',
                'close': ' */',
              },
            },
          });
      expect(parsed.electricCharacterSupport?.docComment?.open, '/**');
      expect(parsed.electricCharacterSupport?.docComment?.close, ' */');

      // A config without the key keeps `null`, and a `docComment` object
      // without members keeps a null `docComment` (the `close || ''`
      // fallback belongs to `effectiveAutoClosingPairs`).
      expect(
        MonacoLanguageConfiguration.fromJson(
          <String, Object?>{},
        ).electricCharacterSupport,
        isNull,
      );
      expect(
        MonacoLanguageConfiguration.fromJson(<String, Object?>{
          '__electricCharacterSupport': <String, Object?>{},
        }).electricCharacterSupport?.docComment,
        isNull,
      );

      // Malformed values throw a FormatException naming the path, like the
      // rest of `fromJson` (`IDocComment.open` is required).
      expect(
        () => MonacoLanguageConfiguration.fromJson(<String, Object?>{
          '__electricCharacterSupport': <String, Object?>{
            'docComment': <String, Object?>{'close': ' */'},
          },
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test('toLanguageConfiguration carries the field into the registry', () {
      const MonacoLanguageConfiguration standalone =
          MonacoLanguageConfiguration(
            brackets: <CharacterPair>[CharacterPair('{', '}')],
            electricCharacterSupport: ElectricCharacterSupport(
              docComment: DocComment(open: '/**', close: ' */'),
            ),
          );
      final LanguageConfiguration port = standalone.toLanguageConfiguration();
      expect(port.electricCharacterSupport?.docComment?.open, '/**');
      expect(port.effectiveAutoClosingPairs.last.close, ' */');
    });

    test(
      'a host config supplied to setLanguageConfiguration feeds the '
      'controller autoClosingPairs',
      () {
        final MonacoSubscription language = monaco.languages.register(
          MonacoLanguageMetadata(id: 'wave180-electric'),
        );
        cleanup.add(language);
        monaco.languages.setLanguageConfiguration(
          'wave180-electric',
          <String, Object?>{
            'brackets': <Object?>[
              <Object?>['{', '}'],
            ],
            '__electricCharacterSupport': <String, Object?>{
              'docComment': <String, Object?>{'open': '/**', 'close': ' */'},
            },
          },
        );
        final MonacoEditorController controller = monaco.createEditor(
          text: '',
          languageId: 'wave180-electric',
        );
        addTearDown(controller.dispose);
        expect(
          controller.autoClosingPairs
              .map((CharacterPair pair) => (pair.open, pair.close)),
          contains(('/**', ' */')),
        );
        // The electric characters still come from `brackets` only — the
        // docComment pair is an auto-closing pair, not a bracket
        // (`electricCharacter.ts:22-27`).
        expect(controller.cursorConfiguration.electricChars, <String>{'}'});
      },
    );
  });
}
