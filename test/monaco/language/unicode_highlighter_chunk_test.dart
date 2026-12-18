// Chunked / cancellable scanning and the command + locale models of
// `contrib/unicodeHighlighter` (MON-F-60 open issue).
//
// Expectations come from upstream VS Code @ bfbf12b35b9:
//   * `src/vs/editor/common/services/unicodeTextModelHighlighter.ts`
//     (`computeUnicodeHighlights`; the 1000-result cap and counters);
//   * `src/vs/editor/common/services/editorWorker.ts` /
//     `editorWebWorker.ts` (`$computeUnicodeHighlights(url, options, range)`),
//     i.e. one synchronous computation per requested range, fanned out by
//     `ViewportUnicodeHighlighter` over `getVisibleRanges()`;
//   * `src/vs/editor/contrib/unicodeHighlighter/browser/unicodeHighlighter.ts`
//     (action ids, short labels, `_updateState` banner selection,
//     `ShowExcludeOptions` rows, `codePointToHex`);
//   * `src/vs/base/common/platform.ts` (`platform.language`) and
//     `src/vs/base/common/strings.ts` (`AmbiguousCharacters.getInstance`).
//
// The port splits a whole-document scan into line chunks and can cancel it; the
// result must be identical to the single-shot scan upstream computes, which is
// what the equivalence group pins down.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter_commands.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// Minimal target backed by in-memory lines (the same shape as `Document`).
class _Lines implements UnicodeCharacterSearcherTarget {
  _Lines(String text) : lines = text.split('\n');

  final List<String> lines;

  @override
  int getLineCount() => lines.length;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];
}

const String _zwj = '\u200D'; // ZERO WIDTH JOINER (invisible)
const String _cyrillicA = '\u0430'; // AMBIGUOUS with 'a'

String _positions(UnicodeHighlightsResult result) => result.highlights
    .map(
      (UnicodeHighlight h) =>
          '${h.range.startLineNumber}:'
          '${h.range.startColumn}-${h.range.endColumn}',
    )
    .join(',');

ResolvedUnicodeHighlightOptions _trusted() =>
    const UnicodeHighlightOptions().resolve();

ResolvedUnicodeHighlightOptions _untrusted() =>
    const UnicodeHighlightOptions().resolve(workspaceTrusted: false);

void main() {
  group('chunked scan equivalence (upstream single-shot result)', () {
    // A document whose per-line content alternates between the three reasons,
    // so a chunk boundary lands in the middle of every reason.
    final String text = <String>[
      for (int i = 1; i <= 40; i++)
        switch (i % 4) {
          0 => 'plain ascii line $i',
          1 => 'a${_zwj}b $i',
          2 => '$i p${_cyrillicA}yload',
          _ => 'p${_cyrillicA}ypay $i',
        },
    ].join('\n');

    test('every chunk size produces the untouched scan result', () {
      final UnicodeHighlightsResult reference =
          UnicodeTextModelHighlighter.computeUnicodeHighlights(
            _Lines(text),
            _trusted(),
          );
      expect(reference.highlights, isNotEmpty);
      for (final int chunk in <int>[1, 2, 3, 7, 13, 40, 250]) {
        final UnicodeHighlightsResult chunked = UnicodeHighlightScanner(
          _Lines(text),
          _trusted(),
          maxLinesPerChunk: chunk,
        ).run();
        expect(
          _positions(chunked),
          _positions(reference),
          reason: 'chunk size $chunk must not change the ranges',
        );
        expect(
          <int>[
            chunked.ambiguousCharacterCount,
            chunked.invisibleCharacterCount,
            chunked.nonBasicAsciiCharacterCount,
          ],
          <int>[
            reference.ambiguousCharacterCount,
            reference.invisibleCharacterCount,
            reference.nonBasicAsciiCharacterCount,
          ],
          reason: 'counters are line-local, so chunking is invisible',
        );
        expect(chunked.hasMore, reference.hasMore);
        expect(
          chunked.highlights.map((UnicodeHighlight h) => h.character).toList(),
          reference.highlights
              .map((UnicodeHighlight h) => h.character)
              .toList(),
        );
      }
    });

    test('a range scan matches the single-shot range scan', () {
      final IRange range = Range(3, 1, 9, 99);
      for (final int chunk in <int>[1, 4]) {
        final UnicodeHighlightsResult chunked = UnicodeHighlightScanner(
          _Lines(text),
          _trusted(),
          maxLinesPerChunk: chunk,
        ).run(range: range);
        final UnicodeHighlightsResult reference =
            UnicodeTextModelHighlighter.computeUnicodeHighlights(
              _Lines(text),
              _trusted(),
              range: range,
            );
        expect(_positions(chunked), _positions(reference));
        expect(
          chunked.highlights.map((UnicodeHighlight h) => h.startOffset),
          reference.highlights.map((UnicodeHighlight h) => h.startOffset),
          reason: 'document offsets must not depend on the chunk origin',
        );
      }
    });

    test('the 1000-result cap still stops the scan across chunks', () {
      // 1001 hits spread over lines so the cap is reached mid-chunk.
      final String many = <String>[
        for (int i = 0; i < 11; i++)
          'a${_zwj * 100}'
              'x',
      ].join('\n');
      final UnicodeHighlightsResult reference =
          UnicodeTextModelHighlighter.computeUnicodeHighlights(
            _Lines(many),
            _trusted(),
          );
      expect(reference.hasMore, isTrue);
      expect(reference.highlights, hasLength(unicodeHighlightMaxResultLength));
      // Upstream increments the counter and only then checks the cap, so the
      // 1001st hit is counted but not reported.
      expect(
        reference.invisibleCharacterCount,
        unicodeHighlightMaxResultLength + 1,
      );
      for (final int chunk in <int>[1, 2, 3]) {
        final UnicodeHighlightsResult chunked = UnicodeHighlightScanner(
          _Lines(many),
          _trusted(),
          maxLinesPerChunk: chunk,
        ).run();
        expect(chunked.hasMore, isTrue, reason: 'chunk $chunk');
        expect(_positions(chunked), _positions(reference));
        expect(
          chunked.invisibleCharacterCount,
          reference.invisibleCharacterCount,
        );
      }
    });

    test('runAsync yields the same result and completes', () async {
      final UnicodeHighlightsResult reference =
          UnicodeTextModelHighlighter.computeUnicodeHighlights(
            _Lines(text),
            _untrusted(),
          );
      for (final int chunk in <int>[1, 5, 250]) {
        final UnicodeHighlightsResult async = await UnicodeHighlightScanner(
          _Lines(text),
          _untrusted(),
          maxLinesPerChunk: chunk,
        ).runAsync();
        expect(
          _positions(async),
          _positions(reference),
          reason: 'chunk $chunk',
        );
      }
    });

    test('the default chunk size is a positive, bounded line count', () {
      expect(unicodeHighlightDefaultChunkLineCount, greaterThan(0));
      expect(
        UnicodeHighlightScanner(_Lines('x'), _trusted()).maxLinesPerChunk,
        unicodeHighlightDefaultChunkLineCount,
      );
    });
  });

  group('cancellation', () {
    final String text = <String>[
      for (int i = 0; i < 200; i++) 'line $i a${_zwj}b',
    ].join('\n');

    test('an already-cancelled token scans nothing', () {
      final UnicodeHighlightCancellationToken token =
          UnicodeHighlightCancellationToken()..cancel();
      expect(
        UnicodeHighlightScanner(
          _Lines(text),
          _trusted(),
          maxLinesPerChunk: 10,
        ).run(cancel: token),
        same(UnicodeHighlightsResult.empty),
      );
    });

    test('cancelling between chunks stops the scan (run)', () {
      final UnicodeHighlightCancellationToken token =
          UnicodeHighlightCancellationToken();
      final UnicodeHighlightScanner scanner = UnicodeHighlightScanner(
        _Lines(text),
        _trusted(),
        maxLinesPerChunk: 1,
      );
      // Cancel after the scanner resolved its range: emulate the view's
      // "superseded by a newer version" by cancelling from the context
      // provider on the second line.
      final UnicodeHighlightsResult result = UnicodeHighlightScanner(
        _Lines(text),
        _trusted(),
        maxLinesPerChunk: 1,
        contextProvider: (int line, int start, int end) {
          if (line >= 2) token.cancel();
          return UnicodeHighlightContext.none;
        },
      ).run(cancel: token);
      // The chunk that observed the cancellation returned nothing; the scan
      // therefore never reports the full document.
      expect(result.highlights.length, lessThan(200));
      expect(scanner.model.getLineCount(), 200);
    });

    test(
      'runAsync aborts later chunks as soon as the token is cancelled',
      () async {
        final UnicodeHighlightCancellationToken token =
            UnicodeHighlightCancellationToken();
        final Future<UnicodeHighlightsResult> future = UnicodeHighlightScanner(
          _Lines(text),
          _trusted(),
          maxLinesPerChunk: 1,
        ).runAsync(cancel: token);
        token.cancel();
        final UnicodeHighlightsResult result = await future;
        expect(result.highlights, isEmpty);
        expect(result.hasMore, isFalse);
      },
    );
  });

  group('unicode command ids and labels (upstream source)', () {
    test('the registered action ids match unicodeHighlighter.ts', () {
      expect(MonacoUnicodeHighlightCommands.allIds, <String>[
        'editor.action.unicodeHighlight.disableHighlightingOfAmbiguousCharacters',
        'editor.action.unicodeHighlight.disableHighlightingOfInvisibleCharacters',
        'editor.action.unicodeHighlight.disableHighlightingOfNonBasicAsciiCharacters',
        'editor.action.unicodeHighlight.showExcludeOptions',
      ]);
      // Instantiated inside ShowExcludeOptions only; never registered upstream.
      expect(
        MonacoUnicodeHighlightCommands.disableHighlightingInComments,
        'editor.action.unicodeHighlight.disableHighlightingInComments',
      );
      expect(
        MonacoUnicodeHighlightCommands.disableHighlightingInStrings,
        'editor.action.unicodeHighlight.disableHighlightingInStrings',
      );
    });

    test('short labels match the upstream nls strings', () {
      expect(
        MonacoUnicodeHighlightShortLabels.disableHighlightingInComments,
        'Disable Highlight In Comments',
      );
      expect(
        MonacoUnicodeHighlightShortLabels.disableHighlightingInStrings,
        'Disable Highlight In Strings',
      );
      expect(
        MonacoUnicodeHighlightShortLabels
            .disableHighlightingOfAmbiguousCharacters,
        'Disable Ambiguous Highlight',
      );
      expect(
        MonacoUnicodeHighlightShortLabels
            .disableHighlightingOfInvisibleCharacters,
        'Disable Invisible Highlight',
      );
      expect(
        MonacoUnicodeHighlightShortLabels
            .disableHighlightingOfNonBasicAsciiCharacters,
        'Disable Non ASCII Highlight',
      );
    });

    test('codePointToHex matches upstream padding (no upper-casing)', () {
      expect(unicodeCodePointToHex(0x200B), 'U+200b');
      expect(unicodeCodePointToHex(0x61), 'U+0061');
      expect(unicodeCodePointToHex(0x1F600), 'U+1f600');
    });

    test('formatCodePointMarkdown hides invisible characters', () {
      // `formatCodePointMarkdown`: quoted inline code unless invisible.
      expect(formatUnicodeCodePointMarkdown(0x61), '`U+0061` "`a`"');
      expect(formatUnicodeCodePointMarkdown(0x200B), '`U+200b`');
      // `renderCodePointAsInlineCode(CharCode.BackTick)`.
      expect(renderUnicodeCodePointAsInlineCode(0x60), '`` ` ``');
    });

    test('exclude labels follow the upstream branch', () {
      expect(
        unicodeExcludeCharLabel(0x61),
        'Exclude U+0061 "a" from being highlighted',
      );
      expect(
        unicodeExcludeCharLabel(0x200B),
        'Exclude U+200b (invisible character) from being highlighted',
      );
      expect(
        unicodeAllowCommonCharactersInLanguageLabel('de'),
        'Allow unicode characters that are more common in the language "de".',
      );
    });
  });

  group('ShowExcludeOptions rows (upstream order)', () {
    UnicodeHighlightReason reasonOf(String character) {
      final UnicodeHighlightReason? reason =
          UnicodeTextModelHighlighter.computeUnicodeHighlightReason(
            character,
            _trusted(),
          );
      expect(reason, isNotNull);
      return reason!;
    }

    test('ambiguous: locales, exclude char, then the disable action', () {
      final List<UnicodeExcludeOption> options = unicodeShowExcludeOptions(
        UnicodeShowExcludeOptionsArgs(
          codePoint: 0x2018,
          reason: reasonOf('\u2018'),
          inComment: false,
          inString: false,
        ),
      );
      // `‘` is unambiguous in de/es/it/ko/tr/zh-hans/zh-hant.
      expect(options.take(7).map((UnicodeExcludeOption o) => o.id), <String>[
        for (int i = 0; i < 7; i++) UnicodeExcludeOption.excludeLocale,
      ]);
      expect(options[0].argument, 'de');
      expect(options[6].argument, 'zh-hant');
      expect(options[7].id, UnicodeExcludeOption.excludeCharacter);
      expect(
        options[7].label,
        'Exclude U+2018 "\u2018" from being highlighted',
      );
      expect(options[8].id, UnicodeExcludeOption.disableAmbiguousCharacters);
      expect(options[8].label, unicodeDisableAmbiguousCharactersTitle);
      expect(options, hasLength(9));
    });

    test(
      'invisible in a comment: no locale rows, comment row, one disable',
      () {
        final List<UnicodeExcludeOption> options = unicodeShowExcludeOptions(
          UnicodeShowExcludeOptionsArgs(
            codePoint: 0x200B,
            reason: const UnicodeInvisibleReason(),
            inComment: true,
            inString: true,
          ),
        );
        expect(options.map((UnicodeExcludeOption o) => o.id).toList(), <String>[
          UnicodeExcludeOption.excludeCharacter,
          // `if (inComment) ... else if (inString)`: comment wins.
          UnicodeExcludeOption.disableInComments,
          UnicodeExcludeOption.disableInvisibleCharacters,
        ]);
      },
    );

    test('non-basic ASCII in a string', () {
      final List<UnicodeExcludeOption> options = unicodeShowExcludeOptions(
        const UnicodeShowExcludeOptionsArgs(
          codePoint: 0xE9,
          reason: UnicodeNonBasicAsciiReason(),
          inComment: false,
          inString: true,
        ),
      );
      expect(options.map((UnicodeExcludeOption o) => o.id).toList(), <String>[
        UnicodeExcludeOption.excludeCharacter,
        UnicodeExcludeOption.disableInStrings,
        UnicodeExcludeOption.disableNonBasicAsciiCharacters,
      ]);
    });
  });

  group('many-characters banner selection (_updateState)', () {
    UnicodeHighlightsResult result({
      int ambiguous = 0,
      int invisible = 0,
      int nonBasic = 0,
      bool hasMore = true,
    }) => UnicodeHighlightsResult(
      highlights: const <UnicodeHighlight>[],
      ambiguousCharacterCount: ambiguous,
      invisibleCharacterCount: invisible,
      nonBasicAsciiCharacterCount: nonBasic,
      hasMore: hasMore,
    );

    test('no banner without hasMore', () {
      expect(
        UnicodeHighlighterBanner.forResult(result(hasMore: false)),
        isNull,
      );
    });

    test(
      'the largest counter chooses the message; ties fall back in order',
      () {
        final UnicodeHighlighterBanner nonBasic =
            UnicodeHighlighterBanner.forResult(
              result(ambiguous: 1, invisible: 1, nonBasic: 2),
            )!;
        expect(
          nonBasic.message,
          'This document contains many non-basic ASCII unicode characters',
        );
        expect(
          nonBasic.actionId,
          MonacoUnicodeHighlightCommands
              .disableHighlightingOfNonBasicAsciiCharacters,
        );
        expect(nonBasic.actionLabel, 'Disable Non ASCII Highlight');

        final UnicodeHighlighterBanner ambiguous =
            UnicodeHighlighterBanner.forResult(
              result(ambiguous: 3, invisible: 1, nonBasic: 1),
            )!;
        expect(
          ambiguous.message,
          'This document contains many ambiguous unicode characters',
        );
        expect(
          ambiguous.actionId,
          MonacoUnicodeHighlightCommands
              .disableHighlightingOfAmbiguousCharacters,
        );

        final UnicodeHighlighterBanner invisible =
            UnicodeHighlighterBanner.forResult(result(invisible: 3))!;
        expect(
          invisible.message,
          'This document contains many invisible unicode characters',
        );
        expect(
          invisible.actionId,
          MonacoUnicodeHighlightCommands
              .disableHighlightingOfInvisibleCharacters,
        );

        // Tie between non-basic and ambiguous: `nonBasic >= max` is tested
        // first.
        expect(
          UnicodeHighlighterBanner.forResult(result(ambiguous: 2, nonBasic: 2))!
              .actionId,
          MonacoUnicodeHighlightCommands
              .disableHighlightingOfNonBasicAsciiCharacters,
        );
        // Tie between ambiguous and invisible.
        expect(
          UnicodeHighlighterBanner.forResult(
            result(ambiguous: 2, invisible: 2),
          )!.actionId,
          MonacoUnicodeHighlightCommands
              .disableHighlightingOfAmbiguousCharacters,
        );
      },
    );
  });

  group('locale auto-detection', () {
    test('platform.language mirrors (_locale || navigator.language || "en")'
        '.toLowerCase()', () {
      expect(monacoPlatformLanguage(locale: 'zh-Hans'), 'zh-hans');
      expect(monacoPlatformLanguage(navigatorLanguage: 'PT-br'), 'pt-br');
      expect(monacoPlatformLanguage(), 'en');
      expect(
        monacoPlatformLanguage(locale: '', navigatorLanguage: 'ja'),
        'ja',
        reason: 'an empty locale falls through to the navigator language',
      );
    });

    test('_os / _vscode placeholders resolve like _updateHighlighter', () {
      expect(
        resolveUnicodeHighlightLocales(
          const <String>['_os', '_vscode'],
          localeDetection: const MonacoUnicodeLocaleDetection.withLocales(
            osLocale: 'de-DE',
            vscodeLocale: 'zh-hans',
          ),
        ),
        <String>['de-DE', 'zh-hans'],
      );
      // No OS locale known: the placeholder is dropped (the port cannot read
      // `Intl.NumberFormat().resolvedOptions().locale`).
      expect(
        resolveUnicodeHighlightLocales(
          const <String>['_os', '_vscode'],
          localeDetection: const MonacoUnicodeLocaleDetection.vscode('zh-hans'),
        ),
        <String>['zh-hans'],
      );
      // Explicit locales pass through.
      expect(
        resolveUnicodeHighlightLocales(const <String>[
          'ru',
          '_vscode',
        ], localeDetection: const MonacoUnicodeLocaleDetection.vscode('ja')),
        <String>['ru', 'ja'],
      );
    });

    test(
      'a detected locale changes the ambiguous decision like the option',
      () {
        // `pаypal` (Cyrillic а) with the default `{_os, _vscode}` locales: no
        // detection drops both placeholders, so `_default` treats `а` as
        // ambiguous.
        UnicodeHighlightsResult scan({
          List<String> locales = const <String>[],
        }) => UnicodeTextModelHighlighter.computeUnicodeHighlights(
          _Lines('p${_cyrillicA}ypal'),
          _trusted().applyOverrides(<String, Object?>{
            if (locales.isNotEmpty) 'allowedLocales': locales,
          }),
        );
        expect(scan().highlights, hasLength(1));
        // Detected OS locale `ru`: the Cyrillic а is native, not ambiguous.
        // (Sets are unordered; the placeholder order is covered by the previous
        // test with a list.)
        final List<String> detected = resolveUnicodeHighlightLocales(
          const <String>['_os', '_vscode'],
          localeDetection: const MonacoUnicodeLocaleDetection.withLocales(
            osLocale: 'ru',
            vscodeLocale: 'en',
          ),
        );
        expect(detected, <String>['ru', 'en']);
        expect(scan(locales: detected).highlights, isEmpty);
      },
    );
  });

  group('resolved options overrides (unicode commands)', () {
    test('applyOverrides patches booleans, characters and locales', () {
      final ResolvedUnicodeHighlightOptions base = _trusted();
      expect(base.nonBasicASCII, isFalse);
      final ResolvedUnicodeHighlightOptions patched = base.applyOverrides(
        <String, Object?>{
          'nonBasicASCII': true,
          'invisibleCharacters': false,
          'includeComments': true,
          'allowedCharacters': <String, Object?>{'é': true},
          'allowedLocales': <String, Object?>{'de': true},
        },
      );
      expect(patched.nonBasicASCII, isTrue);
      expect(patched.invisibleCharacters, isFalse);
      expect(patched.includeComments, isTrue);
      expect(patched.allowedCodePoints, <int>{0xE9});
      expect(patched.allowedLocales, <String>['de']);
      // Untouched fields are preserved.
      expect(patched.ambiguousCharacters, base.ambiguousCharacters);
      expect(patched.includeStrings, base.includeStrings);
      expect(patched.severity, base.severity);
    });

    test('an empty override map returns the same options', () {
      final ResolvedUnicodeHighlightOptions base = _untrusted();
      expect(
        identical(base.applyOverrides(const <String, Object?>{}), base),
        isTrue,
      );
    });

    test('unknown values are ignored (string instead of bool/map)', () {
      final ResolvedUnicodeHighlightOptions base = _trusted();
      final ResolvedUnicodeHighlightOptions patched = base.applyOverrides(
        <String, Object?>{'ambiguousCharacters': 'yes', 'allowedLocales': 3},
      );
      expect(patched.ambiguousCharacters, base.ambiguousCharacters);
      expect(patched.allowedLocales, base.allowedLocales);
    });

    test('the service honours overrides through its resolved options', () {
      final UnicodeHighlighter service = UnicodeHighlighter();
      final UnicodeHighlightsResult suppressed =
          UnicodeTextModelHighlighter.computeUnicodeHighlights(
            _Lines('a${_zwj}b'),
            service.resolvedOptions.applyOverrides(<String, Object?>{
              'invisibleCharacters': false,
            }),
          );
      expect(suppressed.highlights, isEmpty);
      expect(
        UnicodeTextModelHighlighter.computeUnicodeHighlights(
          _Lines('a${_zwj}b'),
          service.resolvedOptions,
        ).highlights,
        hasLength(1),
      );
      // `Document.highlight` keeps using the service options unchanged.
      expect(
        service.highlight(Document.create('a${_zwj}b')).highlights,
        hasLength(1),
      );
    });
  });
}
