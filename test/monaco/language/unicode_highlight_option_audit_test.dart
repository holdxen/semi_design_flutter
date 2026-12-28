// wave169 upstream-derived audit tests for the `editor.unicodeHighlight` option.
//
// Upstream references (VS Code @ bfbf12b35b9):
//   * `src/vs/editor/common/config/editorOptions.ts:4459-4590`:
//     `unicodeHighlightConfigKeys`, `UnicodeHighlight` defaults, schema,
//     `applyUpdate` (atomic `allowedCharacters` / `allowedLocales`) and
//     `validate` / `validateBooleanMap` (only `value === true` keys survive).
//   * `src/vs/editor/common/services/unicodeTextModelHighlighter.ts:14-100`:
//     1000-result cap (`hasMore` set on the 1001st match after bumping its
//     reason counter, then `break forLoop`).
//   * `src/vs/editor/contrib/unicodeHighlighter/browser/unicodeHighlighter.ts`:
//     `_updateState` banner rule (`:87-133`), `every(option === false)` disable
//     guard (`:147-156`), `resolveOptions` (`:203-213`), hover participant
//     (`:415-510`), registered `registerAction2` actions (`:624-712`, `:830-833`)
//     and `excludeCharFromBeingHighlighted` / `excludeLocaleFromBeingHighlighted`
//     map patches (`:789-824`).
//   * `src/vs/base/common/strings.ts:1256-1336`: `AmbiguousCharacters` locale
//     bucket filtering (`!l.startsWith('_') && Object.hasOwn(data, l)`),
//     `_default` fallback, multi-bucket intersection and `_common` merge.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/options_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter_commands.dart';

UnicodeHighlightsResult _scan(
  String text,
  UnicodeHighlightOptions options, {
  bool workspaceTrusted = true,
  String? osLocale,
  String? vscodeLocale,
}) {
  final ResolvedUnicodeHighlightOptions resolved = options.resolve(
    workspaceTrusted: workspaceTrusted,
    osLocale: osLocale,
    vscodeLocale: vscodeLocale,
  );
  final List<String> lines = text.split('\n');
  return UnicodeTextModelHighlighter.computeUnicodeHighlights(
    _ListTarget(lines),
    resolved,
  );
}

final class _ListTarget implements UnicodeCharacterSearcherTarget {
  _ListTarget(this.lines);
  final List<String> lines;

  @override
  int getLineCount() => lines.length;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];
}

void main() {
  group('unicodeHighlight registry default and schema parity', () {
    test('registry and controller defaults equal upstream UnicodeHighlight defaults', () {
      const Map<String, Object?> expected = <String, Object?>{
        'nonBasicASCII': 'inUntrustedWorkspace',
        'invisibleCharacters': true,
        'ambiguousCharacters': true,
        'includeComments': 'inUntrustedWorkspace',
        'includeStrings': true,
        'allowedCharacters': <String, Object?>{},
        'allowedLocales': <String, Object?>{'_os': true, '_vscode': true},
      };
      final MonacoOptionSpec spec = monacoOptionSpecByKey['unicodeHighlight']!;
      expect(spec.status, MonacoOptionStatus.implemented);
      expect(spec.defaultValue, expected);
      expect(
        MonacoEditorOptions.defaults.optionValue('unicodeHighlight'),
        expected,
      );
    });

    test('primitiveSet and boolean subkey validation falls back per upstream', () {
      // `editorOptions.ts:4563-4576` — nonBasicASCII/includeComments accept
      // [true, false, 'inUntrustedWorkspace']; invisible/ambiguous accept bool.
      final UnicodeHighlightOptions bad = UnicodeHighlightOptions.fromConfig(
        const <String, Object?>{
          'nonBasicASCII': 'true',
          'includeComments': 1,
          'includeStrings': null,
          'invisibleCharacters': 'false',
          'ambiguousCharacters': 0,
        },
      );
      expect(bad.nonBasicASCII, UnicodeHighlightToggle.inUntrustedWorkspace);
      expect(bad.includeComments, UnicodeHighlightToggle.inUntrustedWorkspace);
      expect(bad.includeStrings, UnicodeHighlightToggle.enabled);
      expect(bad.invisibleCharacters, isTrue);
      expect(bad.ambiguousCharacters, isTrue);

      final UnicodeHighlightOptions explicit =
          UnicodeHighlightOptions.fromConfig(const <String, Object?>{
            'nonBasicASCII': false,
            'invisibleCharacters': false,
            'ambiguousCharacters': true,
            'includeComments': true,
            'includeStrings': 'inUntrustedWorkspace',
          });
      expect(explicit.resolve(workspaceTrusted: true).includeStrings, isFalse);
      expect(explicit.resolve(workspaceTrusted: false).includeStrings, isTrue);
    });

    test('feature is disabled iff all three highlight kinds resolve to false', () {
      // `unicodeHighlighter.ts:147-156`: includeComments/includeStrings do not
      // keep the contribution alive when the three kinds are all off.
      const UnicodeHighlightOptions off = UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.disabled,
        ambiguousCharacters: false,
        invisibleCharacters: false,
        includeComments: UnicodeHighlightToggle.enabled,
        includeStrings: UnicodeHighlightToggle.enabled,
      );
      final ResolvedUnicodeHighlightOptions resolved = off.resolve(
        workspaceTrusted: false,
      );
      expect(resolved.includeComments, isTrue);
      expect(resolved.includeStrings, isTrue);
      expect(resolved.isEnabled, isFalse);
      expect(resolved.isDisabled, isTrue);
    });
  });

  group('validateBooleanMap (value === true) parity', () {
    test(
      'fromConfig keeps only boolean true values and rejects true-like values',
      () {
        final UnicodeHighlightOptions options =
            UnicodeHighlightOptions.fromConfig(const <String, Object?>{
              'nonBasicASCII': true,
              'allowedCharacters': <Object?, Object?>{
                'é': true,
                'а': false,
                'ß': 1,
                'ø': 'true',
                'α': null,
                42: true,
              },
              'allowedLocales': <Object?, Object?>{
                'ru': true,
                'de': false,
                'ja': 1,
                '_os': 'true',
              },
            });
        expect(options.allowedCharacters, <String>{'é'});
        expect(options.allowedLocales, <String>{'ru'});
        final ResolvedUnicodeHighlightOptions resolved = options.resolve(
          osLocale: 'fr',
        );
        expect(resolved.allowedCodePoints, <int>{0xE9});
        // `_os` had value 'true' (not bool true) so it was dropped and NOT
        // resolved to the osLocale 'fr'.
        expect(resolved.allowedLocales, <String>['ru']);

        final UnicodeHighlightsResult scan = _scan('aéа', options);
        expect(
          scan.highlights.map((UnicodeHighlight h) => h.codePoint).toList(),
          <int>[0x0430],
          reason: 'é is exempt (true); а has false so it is still highlighted',
        );
      },
    );

    test('fromConfig map defaults match validateBooleanMap defaultValue fallbacks', () {
      // `validateBooleanMap(input.allowedCharacters, {})` and
      // `validateBooleanMap(input.allowedLocales, {_os: true, _vscode: true})`.
      final UnicodeHighlightOptions nonMap = UnicodeHighlightOptions.fromConfig(
        const <String, Object?>{
          'allowedCharacters': 'not-a-map',
          'allowedLocales': <Object?>[true],
        },
      );
      expect(nonMap.allowedCharacters, isEmpty);
      expect(nonMap.allowedLocales, <String>{'_os', '_vscode'});

      final UnicodeHighlightOptions allFalse =
          UnicodeHighlightOptions.fromConfig(const <String, Object?>{
            'allowedCharacters': <String, Object?>{'é': false},
            'allowedLocales': <String, Object?>{'_os': false, '_vscode': false},
          });
      expect(allFalse.allowedCharacters, isEmpty);
      expect(allFalse.allowedLocales, isEmpty);
    });

    test('applyOverrides filters map values by strict true and replaces atomically', () {
      final ResolvedUnicodeHighlightOptions base =
          const UnicodeHighlightOptions().resolve();
      final ResolvedUnicodeHighlightOptions patched = base.applyOverrides(
        <String, Object?>{
          'allowedCharacters': <String, Object?>{'é': true, 'а': false},
          'allowedLocales': <String, Object?>{
            'ru': true,
            '_os': false,
            'de': 'true',
          },
        },
      );
      expect(patched.allowedCodePoints, <int>{0xE9});
      expect(patched.allowedLocales, <String>['ru']);

      // Upstream applyUpdate treats allowedCharacters/allowedLocales
      // atomically (`editorOptions.ts:4541-4554`), and a subsequent override
      // map replaces rather than unions the previous set.
      final ResolvedUnicodeHighlightOptions second = patched.applyOverrides(
        <String, Object?>{
          'allowedCharacters': <String, Object?>{'ß': true},
          'allowedLocales': <String, Object?>{'ja': true},
        },
      );
      expect(second.allowedCodePoints, <int>{0xDF});
      expect(second.allowedLocales, <String>['ja']);
    });
  });

  group('1000-result cap and banner selection (upstream _updateState)', () {
    test('1000 highlights have hasMore=false; 1001 sets hasMore and bumps its counter', () {
      const UnicodeHighlightOptions options = UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.disabled,
      );
      final UnicodeHighlightsResult exact = _scan('\u200B' * 1000, options);
      expect(exact.hasMore, isFalse);
      expect(exact.highlights, hasLength(1000));
      expect(exact.invisibleCharacterCount, 1000);
      expect(UnicodeHighlighterBanner.forResult(exact), isNull);

      final UnicodeHighlightsResult over = _scan('\u200B' * 1001, options);
      expect(over.hasMore, isTrue);
      // `unicodeTextModelHighlighter.ts:82-88`: ranges still holds 1000; the
      // contribution (`unicodeHighlighter.ts:267`) drops them when hasMore.
      expect(over.highlights, hasLength(1000));
      expect(over.invisibleCharacterCount, 1001);
      final UnicodeHighlighterBanner banner =
          UnicodeHighlighterBanner.forResult(over)!;
      expect(
        banner.message,
        'This document contains many invisible unicode characters',
      );
      expect(
        banner.actionId,
        MonacoUnicodeHighlightCommands.disableHighlightingOfInvisibleCharacters,
      );
      expect(banner.actionLabel, 'Disable Invisible Highlight');
    });

    test(
      'forResult resolves >= ties in nonBasic, ambiguous, invisible order',
      () {
        UnicodeHighlightsResult result({
          required int ambiguous,
          required int nonBasic,
          required int invisible,
        }) => UnicodeHighlightsResult(
          highlights: const <UnicodeHighlight>[],
          ambiguousCharacterCount: ambiguous,
          nonBasicAsciiCharacterCount: nonBasic,
          invisibleCharacterCount: invisible,
          hasMore: true,
        );

        // All three tie -> non-basic ASCII branch first (`:97`).
        final UnicodeHighlighterBanner tieAll =
            UnicodeHighlighterBanner.forResult(
              result(ambiguous: 5, nonBasic: 5, invisible: 5),
            )!;
        expect(tieAll.message, contains('non-basic ASCII'));
        expect(
          tieAll.actionId,
          MonacoUnicodeHighlightCommands
              .disableHighlightingOfNonBasicAsciiCharacters,
        );
        expect(tieAll.actionLabel, 'Disable Non ASCII Highlight');

        // nonBasic == max with ambiguous lower -> non-basic still wins tie.
        final UnicodeHighlighterBanner tieNonBasic =
            UnicodeHighlighterBanner.forResult(
              result(ambiguous: 2, nonBasic: 4, invisible: 4),
            )!;
        expect(tieNonBasic.actionLabel, 'Disable Non ASCII Highlight');

        // Ambiguous and invisible tie above nonBasic -> ambiguous branch (`:102`).
        final UnicodeHighlighterBanner tieAmbiguous =
            UnicodeHighlighterBanner.forResult(
              result(ambiguous: 6, nonBasic: 3, invisible: 6),
            )!;
        expect(
          tieAmbiguous.message,
          'This document contains many ambiguous unicode characters',
        );
        expect(
          tieAmbiguous.actionId,
          MonacoUnicodeHighlightCommands
              .disableHighlightingOfAmbiguousCharacters,
        );
        expect(tieAmbiguous.actionLabel, 'Disable Ambiguous Highlight');

        // hasMore=false hides even when counts are large.
        const UnicodeHighlightsResult notOverflow = UnicodeHighlightsResult(
          highlights: <UnicodeHighlight>[],
          ambiguousCharacterCount: 50,
          nonBasicAsciiCharacterCount: 60,
          invisibleCharacterCount: 70,
          hasMore: false,
        );
        expect(UnicodeHighlighterBanner.forResult(notOverflow), isNull);
      },
    );
  });

  group('commands and exclude patch model', () {
    test(
      'allIds and config keys match the four registerAction2 entries upstream',
      () {
        expect(MonacoUnicodeHighlightCommands.allIds, <String>[
          'editor.action.unicodeHighlight.disableHighlightingOfAmbiguousCharacters',
          'editor.action.unicodeHighlight.disableHighlightingOfInvisibleCharacters',
          'editor.action.unicodeHighlight.disableHighlightingOfNonBasicAsciiCharacters',
          'editor.action.unicodeHighlight.showExcludeOptions',
        ]);
        // Comments/strings ids exist as constants but are intentionally NOT in
        // allIds (upstream never calls registerAction2 for them, `:830-833`).
        expect(
          MonacoUnicodeHighlightCommands.allIds,
          isNot(
            contains(
              MonacoUnicodeHighlightCommands.disableHighlightingInComments,
            ),
          ),
        );
        expect(
          MonacoUnicodeHighlightCommands.allIds,
          isNot(
            contains(
              MonacoUnicodeHighlightCommands.disableHighlightingInStrings,
            ),
          ),
        );

        expect(
          MonacoUnicodeHighlightConfigKeys.nonBasicASCII,
          'editor.unicodeHighlight.nonBasicASCII',
        );
        expect(
          MonacoUnicodeHighlightConfigKeys.ambiguousCharacters,
          'editor.unicodeHighlight.ambiguousCharacters',
        );
        expect(
          MonacoUnicodeHighlightConfigKeys.invisibleCharacters,
          'editor.unicodeHighlight.invisibleCharacters',
        );
        expect(
          MonacoUnicodeHighlightConfigKeys.includeComments,
          'editor.unicodeHighlight.includeComments',
        );
        expect(
          MonacoUnicodeHighlightConfigKeys.includeStrings,
          'editor.unicodeHighlight.includeStrings',
        );
        expect(
          MonacoUnicodeHighlightConfigKeys.allowedCharacters,
          'editor.unicodeHighlight.allowedCharacters',
        );
        expect(
          MonacoUnicodeHighlightConfigKeys.allowedLocales,
          'editor.unicodeHighlight.allowedLocales',
        );
      },
    );

    test('exclude rows carry exact map-patch arguments and if/else-if comment precedence', () {
      // Astral character (U+1D400 MATHEMATICAL BOLD CAPITAL A, confusable): its
      // exclude argument is the full surrogate-pair string.
      const int cp = 0x1D400;
      final UnicodeAmbiguousReason reason = UnicodeAmbiguousReason(
        confusableWith: 'A',
        notAmbiguousInLocales: const <String>['el'],
      );
      final List<UnicodeExcludeOption> rows = unicodeShowExcludeOptions(
        const UnicodeShowExcludeOptionsArgs(
          codePoint: cp,
          reason: UnicodeAmbiguousReason(
            confusableWith: 'A',
            notAmbiguousInLocales: <String>['el'],
          ),
          // Both true: upstream `if (inComment) ... else if (inString)`
          // (`unicodeHighlighter.ts:753-759`) chooses only the comment row.
          inComment: true,
          inString: true,
        ),
      );
      expect(reason.kind, UnicodeHighlightReasonKind.ambiguous);
      expect(rows.map((UnicodeExcludeOption r) => r.id), <String>[
        UnicodeExcludeOption.excludeLocale,
        UnicodeExcludeOption.excludeCharacter,
        UnicodeExcludeOption.disableInComments,
        UnicodeExcludeOption.disableAmbiguousCharacters,
      ]);
      expect(rows[0].argument, 'el');
      expect(rows[1].argument, String.fromCharCode(cp));
      expect(rows[1].argument!.runes.first, cp);
      expect(rows[1].label, unicodeExcludeCharLabel(cp));

      final List<UnicodeExcludeOption> stringRows = unicodeShowExcludeOptions(
        const UnicodeShowExcludeOptionsArgs(
          codePoint: 0x200B,
          reason: UnicodeInvisibleReason(),
          inComment: false,
          inString: true,
        ),
      );
      expect(stringRows.map((UnicodeExcludeOption r) => r.id), <String>[
        UnicodeExcludeOption.excludeCharacter,
        UnicodeExcludeOption.disableInStrings,
        UnicodeExcludeOption.disableInvisibleCharacters,
      ]);
      expect(stringRows[0].argument, '\u200B');
    });
  });

  group('locale placeholder resolution and upstream bucket matching', () {
    test('_os and _vscode substitute detection values verbatim/lowercased by chain', () {
      const MonacoUnicodeLocaleDetection detection =
          MonacoUnicodeLocaleDetection.withLocales(
            osLocale: 'ru-RU',
            vscodeLocale: 'zh-cn',
          );
      expect(
        resolveUnicodeHighlightLocales(<String>[
          '_os',
          '_vscode',
          'ja',
          '',
        ], localeDetection: detection),
        <String>['ru-RU', 'zh-cn', 'ja'],
      );

      const UnicodeHighlightOptions options = UnicodeHighlightOptions(
        allowedLocales: <String>{'_os', '_vscode'},
      );
      final ResolvedUnicodeHighlightOptions resolved = options.resolve(
        osLocale: 'ru',
        vscodeLocale: 'de',
      );
      expect(resolved.allowedLocales, <String>['ru', 'de']);
    });

    test('Object.hasOwn case-sensitive bucket lookup and _default fallback', () {
      // Upstream `strings.ts:1310-1314` filters exact data keys. U+2019 (’)
      // is in `_default` (confusable) but native (absent) in `ja` and `pt-BR`.
      final UnicodeHighlightOptions byOs = const UnicodeHighlightOptions(
        allowedLocales: <String>{'_os'},
      );

      UnicodeHighlightsResult scanForOs(String osLocale) =>
          _scan("a’b", byOs, osLocale: osLocale);

      expect(scanForOs('ja').highlights, isEmpty);
      expect(scanForOs('pt-BR').highlights, isEmpty);
      // Region tags and wrong-case tags are NOT bucket keys -> `_default`.
      expect(scanForOs('en-US').highlights, hasLength(1));
      expect(scanForOs('zh-CN').highlights, hasLength(1));
      expect(scanForOs('pt-br').highlights, hasLength(1));

      // U+2013 (–) is native in `zh-hans` (`8211,45` absent there) but still
      // ambiguous with '-' in `zh-hant`.
      expect(
        UnicodeAmbiguousCharacters.getInstance(<String>['zh-hans'])
            .isAmbiguous(0x2013),
        isFalse,
      );
      expect(
        UnicodeAmbiguousCharacters.getInstance(<String>['zh-hant'])
            .isAmbiguous(0x2013),
        isTrue,
      );
      final UnicodeHighlightOptions zh = byOs;
      expect(_scan("a–b", zh, osLocale: 'zh-hans').highlights, isEmpty);
      expect(_scan("a–b", zh, osLocale: 'zh-hant').highlights, hasLength(1));

      // `_default` buckets starting with '_' in allowedLocales never match
      // directly as a bucket (`!l.startsWith('_')`).
      expect(
        UnicodeAmbiguousCharacters.getInstance(<String>['_default'])
            .isAmbiguous(0x2019),
        isTrue,
      );
      expect(
        UnicodeAmbiguousCharacters.getInstance(<String>['ja'])
            .isAmbiguous(0x2019),
        isFalse,
      );
    });
  });
}
