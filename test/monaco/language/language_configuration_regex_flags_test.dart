// Upstream-derived tests for language-configuration regex flags (wave158,
// F-55/F-20 residual).
//
// Reference: VS Code HEAD `bfbf12b35b9` (1.148.0).
//   * `src/vs/editor/common/languages/languageConfiguration.ts:48-220`:
//     `wordPattern`, `IndentationRule`'s four patterns, `OnEnterRule`'s
//     `beforeText`/`afterText`/`previousLineText` and
//     `IAutoClosingPairConditional.beforeText` are `RegExp`s.
//   * `src/vs/workbench/contrib/codeEditor/common/languageConfigurationExtensionPoint.ts:455-477`:
//     `_parseRegex` accepts a string (`new RegExp(value, '')`) or
//     `{pattern, flags}` (`new RegExp(value.pattern, value.flags)`).
//   * `src/vs/workbench/api/common/extHostLanguageFeatures.ts:3026-3065,3098-3109`:
//     `_serializeRegExp` sends `source` and `flags` for every field.
//   * `src/vs/editor/common/languages/languageConfigurationRegistry.ts:242-273`:
//     `combineLanguageConfigurations` replaces each field as a whole, so a
//     higher-priority regex brings its own flags and never inherits the lower
//     pattern's flags.
//   * `src/vs/editor/common/core/wordHelper.ts:55-77`
//     (`ensureValidWordDefinition`): a global word regex keeps all flags; a
//     non-global one is rebuilt with `g` + `i`/`m`/`u` only.
//   * `src/vs/editor/common/languages/supports/onEnter.ts:71`,
//     `supports/indentRules.ts:11-20` and
//     `languageConfiguration.ts:328-333` reset `lastIndex` before `.test`
//     (a sticky `y` regex therefore has to match at index 0).
//   * Bundled fixtures: `extensions/vb/language-configuration.json` uses
//     `{pattern, flags: "i"}` for `indentationRules`/`onEnterRules`;
//     `extensions/prompt-basics/language-configuration.json` and
//     `extensions/markdown-basics/language-configuration.json` use
//     `wordPattern: {pattern: "(\p{Alphabetic}|...)", flags: "ug"}`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/move_lines_indent.dart';
import 'package:semi_design_flutter/src/monaco/controller/reindent_operations.dart';
import 'package:semi_design_flutter/src/monaco/language/auto_closing.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken, CancellationTokenSource, MonacoDisposable;
import 'package:semi_design_flutter/src/monaco/language/linked_editing.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// `extensions/prompt-basics/language-configuration.json:99-102` and
/// `extensions/markdown-basics/language-configuration.json:99-102`: the
/// Unicode-aware word definition (`\p{Alphabetic}` needs Dart's `unicode: true`
/// which the `u` flag maps to; `g` is part of the configured flags and makes
/// `ensureValidWordDefinition` keep the whole flag set).
const String _markdownWordPattern =
    r'(\p{Alphabetic}|\p{Number}|\p{Nonspacing_Mark})(((\p{Alphabetic}|\p{Number}|\p{Nonspacing_Mark})|[_])?(\p{Alphabetic}|\p{Number}|\p{Nonspacing_Mark}))*';

/// `extensions/vb/language-configuration.json:26-39` (abridged to the rules
/// exercised here): both patterns are configured with `flags: "i"`.
const String _vbDecreasePattern =
    r'^\s*(End\s+(If|Sub|Function|Class|Module|Enum|Structure|Interface|Namespace|With|Select|Try|While|For|Property|Get|Set|SyncLock|Using|AddHandler|RaiseEvent|RemoveHandler|Event|Operator)|Else|ElseIf|Case|Catch|Finally|Loop|Next|Wend|Until)\b';
const String _vbOnEnterAfterPattern =
    r'^\s*((End\s+(If|Sub|Function|Class|Module|Enum|Structure|Interface|Namespace|With|Select|Try|While|For|Property|Get|Set|SyncLock|Using|AddHandler|RaiseEvent|RemoveHandler|Event|Operator))|Loop|Next|Wend|Until)\b.*$';

MoveLinesIndentSupport _onEnterSupport(LanguageConfiguration configuration) =>
    MoveLinesIndentSupport(
      configuration: configuration,
      autoIndent: MonacoAutoIndent.full,
      tabSize: 4,
      insertSpaces: true,
      lineCount: 1,
      lineContent: (int _) => '',
    );

void main() {
  group('shared JavaScript regex flag mapping', () {
    test(
      'i/m/s/u map onto Dart regex options; g/d do not change a single test',
      () {
        // `i` — case-insensitive (VB `flags: "i"`).
        expect(
          compileLanguageRegex(r'^begin$', 'i')!.hasMatch('BEGIN'),
          isTrue,
        );
        expect(
          compileLanguageRegex(r'^begin$', '')!.hasMatch('BEGIN'),
          isFalse,
        );
        // `m` — `^`/`$` match at line boundaries.
        expect(compileLanguageRegex(r'^b', 'm')!.hasMatch('a\nb'), isTrue);
        expect(compileLanguageRegex(r'^b', '')!.hasMatch('a\nb'), isFalse);
        // `s` — `.` matches the line terminator.
        expect(compileLanguageRegex(r'a.b', 's')!.hasMatch('a\nb'), isTrue);
        expect(compileLanguageRegex(r'a.b', '')!.hasMatch('a\nb'), isFalse);
        // `u` — Unicode code points (`\p{...}` needs Unicode mode in Dart, and
        // without it the property escape is treated as a literal).
        expect(
          compileLanguageRegex(r'\p{Alphabetic}+', 'u')!.hasMatch('café'),
          isTrue,
        );
        expect(
          compileLanguageRegex(r'\p{Alphabetic}+', '')!.hasMatch('café'),
          isFalse,
        );
        expect(compileLanguageRegex(r'^.$', 'u')!.hasMatch('😀'), isTrue);
        expect(compileLanguageRegex(r'^.$', '')!.hasMatch('😀'), isFalse);
        // `v` maps to Unicode just like the folding scanner's flag mapping.
        expect(compileLanguageRegex(r'\p{L}+', 'v')!.hasMatch('café'), isTrue);
        // `g`/`d` only affect iteration state / match indices.
        expect(compileLanguageRegex(r'foo', 'g')!.hasMatch('xfoo'), isTrue);
        expect(compileLanguageRegex(r'foo', 'd')!.hasMatch('xfoo'), isTrue);
        // The same mapping is what [languageRegexHasMatch] applies to each
        // language-configuration consumer (`_matchesPattern`, onEnter,
        // indentation, beforeText).
        expect(languageRegexHasMatch(r'^b', 'a\nb', 'm'), isTrue);
        expect(languageRegexHasMatch(r'a.b', 'a\nb', 's'), isTrue);
        expect(languageRegexHasMatch(r'\p{L}+', 'café', 'u'), isTrue);
        expect(languageRegexHasMatch(r'^begin$', 'BEGIN', 'i'), isTrue);
        // Flag strings use the JS canonical `.flags` order (`dgimsuvy`).
        expect(canonicalJsRegExpFlags('ig'), 'gi');
        expect(canonicalJsRegExpFlags('yusmi'), 'imsuy');
      },
    );

    test('sticky y requires the match at index 0; allMatches follows /gy', () {
      expect(languageRegexHasMatch(r'foo', 'xfoo', 'y'), isFalse);
      expect(languageRegexHasMatch(r'foo', 'foo', 'y'), isTrue);
      // Without sticky `y`, `test` finds the match anywhere (upstream resets
      // `lastIndex` to 0 before `.test`, so `g` does not make it stateful).
      expect(languageRegexHasMatch(r'foo', 'xfoo', 'g'), isTrue);
      expect(languageRegexHasMatch(r'foo', 'xfoo', ''), isTrue);
      expect(
        languageRegexAllMatches(
          r'[a-z]+',
          'ab cd ef',
          'gy',
        ).map((RegExpMatch match) => match[0]).toList(),
        <String>['ab'],
      );
      // Non-sticky iteration is global (`g` implied by allMatches).
      expect(
        languageRegexAllMatches(
          r'[a-z]+',
          'ab cd ef',
        ).map((RegExpMatch match) => match[0]).toList(),
        <String>['ab', 'cd', 'ef'],
      );
    });

    test('invalid flags or sources degrade to no match', () {
      expect(compileLanguageRegex('a', 'q'), isNull);
      expect(compileLanguageRegex('a', 'ii'), isNull);
      expect(compileLanguageRegex('a', 'uv'), isNull);
      expect(compileLanguageRegex('(', ''), isNull);
      expect(languageRegexHasMatch('a', 'a', 'q'), isFalse);
      expect(languageRegexHasMatch('(', '('), isFalse);
      expect(languageRegexAllMatches('a', 'a', 'q'), isEmpty);
      expect(
        () => canonicalJsRegExpFlags('q'),
        throwsA(isA<FormatException>()),
      );
    });

    test('wordPatternRegexFlags follows ensureValidWordDefinition', () {
      // Non-global: upstream rebuilds with `g` + only i/m/u, dropping s/d/v/y.
      expect(wordPatternRegexFlags('i'), 'i');
      expect(wordPatternRegexFlags('si'), 'i');
      expect(wordPatternRegexFlags('mi'), 'im');
      expect(wordPatternRegexFlags('u'), 'u');
      expect(wordPatternRegexFlags('s'), '');
      expect(wordPatternRegexFlags('y'), '');
      // Global: every flag is kept (prompt/markdown `wordPattern` uses "ug").
      expect(wordPatternRegexFlags('ug'), 'gu');
      expect(wordPatternRegexFlags('gsy'), 'gsy');
      expect(wordPatternRegexFlags('sdg'), 'dgs');
      // Invalid flag strings behave like an absent configured pattern.
      expect(wordPatternRegexFlags('q'), isNull);
    });
  });

  group(
    'LanguageConfigurationRegistry composes regex flags with the regex',
    () {
      test('wordPattern + flags are replaced as one field by priority', () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry();
        final MonacoDisposable low = registry.register(
          'wave158-merge',
          const LanguageConfiguration(
            wordPattern: r'[a-z]+',
            wordPatternFlags: 'i',
            brackets: <CharacterPair>[CharacterPair('(', ')')],
          ),
        );
        addTearDown(low);

        LanguageConfiguration resolved = registry.get('wave158-merge')!;
        expect(resolved.wordPattern, r'[a-z]+');
        expect(resolved.wordPatternFlags, 'i');

        // A higher registration that does not declare wordPattern keeps the
        // lower regex together with its flags.
        final MonacoDisposable middle = registry.register(
          'wave158-merge',
          const LanguageConfiguration(brackets: <CharacterPair>[]),
          1,
        );
        addTearDown(middle);
        resolved = registry.get('wave158-merge')!;
        expect(resolved.wordPattern, r'[a-z]+');
        expect(resolved.wordPatternFlags, 'i');
        expect(resolved.brackets, isEmpty);

        // A winner declaring its own flag-less wordPattern must not inherit the
        // lower pattern's flags (`entry.wordPattern || result.wordPattern`
        // replaces the whole regex upstream).
        final MonacoDisposable high = registry.register(
          'wave158-merge',
          const LanguageConfiguration(wordPattern: r'[A-Z]+'),
          2,
        );
        addTearDown(high);
        resolved = registry.get('wave158-merge')!;
        expect(resolved.wordPattern, r'[A-Z]+');
        expect(resolved.wordPatternFlags, '');

        high();
        resolved = registry.get('wave158-merge')!;
        expect(resolved.wordPattern, r'[a-z]+');
        expect(resolved.wordPatternFlags, 'i');
      });

      test('indentationRules, onEnterRules and autoClosingPairs keep flags through composition', () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry();
        final MonacoDisposable low = registry.register(
          'wave158-merge-rules',
          const LanguageConfiguration(
            indentationRules: IndentationRules(
              increaseIndentPattern: r'^begin$',
              increaseIndentFlags: 'i',
              decreaseIndentPattern: r'^end$',
              decreaseIndentFlags: 'i',
              indentNextLinePattern: r'=>',
              indentNextLineFlags: 's',
              unIndentedLinePattern: r'^\*',
              unIndentedLineFlags: 'm',
            ),
            onEnterRules: <OnEnterRule>[
              OnEnterRule(
                afterPattern: r'^\s*//',
                afterPatternFlags: 'i',
                beforePattern: r'^end$',
                beforePatternFlags: 'i',
                previousLineText: r'^class ',
                previousLineFlags: 'i',
                action: OnEnterAction.indent,
              ),
            ],
            autoClosingPairs: <CharacterPair>[
              CharacterPair(
                '/**',
                ' */',
                beforeText: r'^\s*$',
                beforeTextFlags: 'm',
              ),
            ],
          ),
        );
        addTearDown(low);

        LanguageConfiguration resolved = registry.get('wave158-merge-rules')!;
        expect(resolved.indentationRules!.increaseIndentFlags, 'i');
        expect(resolved.indentationRules!.decreaseIndentFlags, 'i');
        expect(resolved.indentationRules!.indentNextLineFlags, 's');
        expect(resolved.indentationRules!.unIndentedLineFlags, 'm');
        expect(resolved.onEnterRules.single.afterPatternFlags, 'i');
        expect(resolved.onEnterRules.single.beforePatternFlags, 'i');
        expect(resolved.onEnterRules.single.previousLineFlags, 'i');
        expect(resolved.autoClosingPairs.single.beforeTextFlags, 'm');

        // A higher registration declaring a different indentationRules object
        // replaces the whole object, flags included.
        final MonacoDisposable high = registry.register(
          'wave158-merge-rules',
          const LanguageConfiguration(
            indentationRules: IndentationRules(
              increaseIndentPattern: r'^begin$',
              decreaseIndentPattern: r'^end$',
            ),
          ),
          1,
        );
        addTearDown(high);
        resolved = registry.get('wave158-merge-rules')!;
        expect(resolved.indentationRules!.increaseIndentFlags, '');
        expect(resolved.indentationRules!.decreaseIndentFlags, '');
        expect(resolved.indentationRules!.indentNextLinePattern, isNull);
        // Fields the higher registration did not declare still come from the
        // lower one, flags included.
        expect(resolved.onEnterRules.single.afterPatternFlags, 'i');
        expect(resolved.autoClosingPairs.single.beforeTextFlags, 'm');
      });
    },
  );

  group('wordPattern flags drive the word definition', () {
    test('getWordAtPosition resolves a case-insensitive wordPattern', () {
      final Document model = Document.create('abc ABC');
      // Without `i`, the lower-case pattern only matches `abc`; the caret at
      // column 5 (inside ABC) touches no word.
      expect(
        getWordAtPosition(model, const Position(1, 5), wordPattern: r'[a-z]+'),
        isNull,
      );
      final WordAtPosition? word = getWordAtPosition(
        model,
        const Position(1, 5),
        wordPattern: r'[a-z]+',
        wordPatternFlags: 'i',
      );
      expect(word, isNotNull);
      expect(word!.word, 'ABC');
      expect(word.startColumn, 5);
      expect(word.endColumn, 8);
    });

    test(
      'getWordAtPosition applies the Unicode wordPattern fixture (flags ug)',
      () {
        final Document model = Document.create('café crème');
        // Without the `u` flag Dart treats `\p{...}` as a literal prefix and
        // finds no word (`wordHelper.ts` / prompt-basics `flags: "ug"`).
        expect(
          getWordAtPosition(
            model,
            const Position(1, 2),
            wordPattern: _markdownWordPattern,
          ),
          isNull,
        );
        final WordAtPosition? word = getWordAtPosition(
          model,
          const Position(1, 2),
          wordPattern: _markdownWordPattern,
          wordPatternFlags: 'ug',
        );
        expect(word, isNotNull);
        expect(word!.word, 'café');
        expect(word.startColumn, 1);
        expect(word.endColumn, 5);
      },
    );

    test('sticky global wordPattern matches only from index 0', () {
      final Document model = Document.create('xabc abc');
      // `/abc/gy`: the first match starts at 0; the caret on the second `abc`
      // is outside that match because sticky iteration stops at the gap.
      expect(
        getWordAtPosition(
          model,
          const Position(1, 7),
          wordPattern: 'abc',
          wordPatternFlags: 'gy',
        ),
        isNull,
      );
      // The same pattern without `g` drops `y` in ensureValidWordDefinition
      // and matches anywhere.
      expect(
        getWordAtPosition(
          model,
          const Position(1, 7),
          wordPattern: 'abc',
          wordPatternFlags: 'y',
        )?.word,
        'abc',
      );
    });

    test('invalid wordPattern flags degrade to no word', () {
      final Document model = Document.create('abc');
      expect(
        getWordAtPosition(
          model,
          const Position(1, 2),
          wordPattern: r'[a-z]+',
          wordPatternFlags: 'q',
        ),
        isNull,
      );
    });

    test(
      'DocumentHighlightService textual fallback uses the configured flags',
      () async {
        Future<List<Range>> highlightRanges(String flags) async {
          final LanguageConfigurationRegistry registry =
              LanguageConfigurationRegistry()..register(
                'wave158-highlight',
                LanguageConfiguration(
                  wordPattern: r'[a-z]+',
                  wordPatternFlags: flags,
                ),
              );
          final MonacoEditorController controller = MonacoEditorController(
            text: 'abc ABC',
            languageId: 'wave158-highlight',
            languageConfigurations: registry,
          );
          addTearDown(controller.dispose);
          // Caret inside `ABC`: only a case-insensitive wordPattern resolves a
          // word here, and the textual provider highlights that exact word.
          controller.setSelections(<Selection>[
            Selection.collapsed(const Position(1, 5)),
          ]);
          await controller.wordHighlighter.settled;
          return <Range>[
            for (final DocumentHighlight highlight in controller.wordHighlights)
              highlight.range,
          ];
        }

        expect(await highlightRanges(''), isEmpty);
        expect(await highlightRanges('i'), <Range>[Range(1, 5, 1, 8)]);
      },
    );

    test('WordSelectionRangeProvider resolves flag-aware words', () async {
      final Document model = Document.create('ABC');
      final CancellationToken token = CancellationTokenSource().token;
      final WordSelectionRangeProvider caseSensitive =
          WordSelectionRangeProvider(wordPattern: r'[a-z]+');
      final List<List<SelectionRange>> sensitive = (await caseSensitive
          .provideSelectionRanges(model, const <Position>[
            Position(1, 2),
          ], token))!;
      // No word under the caret: only the document range.
      expect(sensitive.single.map((SelectionRange r) => r.range), <Range>[
        Range(1, 1, 1, 4),
      ]);

      final WordSelectionRangeProvider insensitive = WordSelectionRangeProvider(
        wordPattern: r'[a-z]+',
        wordPatternFlags: 'i',
      );
      final List<List<SelectionRange>> insensitiveRanges = (await insensitive
          .provideSelectionRanges(model, const <Position>[
            Position(1, 2),
          ], token))!;
      expect(
        insensitiveRanges.single.map((SelectionRange r) => r.range),
        contains(Range(1, 1, 1, 4)),
      );
    });

    test('inlineCompletionNextWordEnd applies case-insensitive and s flags', () {
      // `FOO bar` with `[a-z]+` + i: the first word starts at 0 and ends at 3.
      expect(
        inlineCompletionNextWordEnd(
          'FOO bar',
          wordPattern: r'[a-z]+',
          wordPatternFlags: 'i',
        ),
        3,
      );
      // Without `i` the first match starts at 4 (whitespace stops the step
      // before the word), which is the pre-existing flag-less behaviour.
      expect(inlineCompletionNextWordEnd('FOO bar', wordPattern: r'[a-z]+'), 4);
    });

    test('linked editing compiles configured wordPattern flags', () {
      // `i`: a lower-case word definition accepts the upper-case word.
      final RegExp? insensitive = compileLinkedEditingWordPattern(
        r'[a-z]+',
        flags: 'i',
      );
      expect(insensitive, isNotNull);
      expect(insensitive!.hasMatch('ABC'), isTrue);
      expect(linkedEditingWordPatternMatches(insensitive, 'ABC'), isTrue);
      expect(
        compileLinkedEditingWordPattern(r'[a-z]+')!.hasMatch('ABC'),
        isFalse,
      );

      // `s`: `.` matches the line terminator in the word validation.
      expect(
        linkedEditingWordPatternMatches(
          compileLinkedEditingWordPattern(r'a.b', flags: 's'),
          'a\nb',
        ),
        isTrue,
      );
      expect(
        linkedEditingWordPatternMatches(
          compileLinkedEditingWordPattern(r'a.b'),
          'a\nb',
        ),
        isFalse,
      );

      // The controller passes `LanguageConfiguration.wordPatternFlags` (plus
      // `ensureValidWordDefinition` filtering) into the cached word pattern.
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'wave158-linked',
            const LanguageConfiguration(
              wordPattern: r'[a-z]+',
              wordPatternFlags: 'i',
            ),
          );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ABC',
        languageId: 'wave158-linked',
        languageConfigurations: registry,
        options: MonacoEditorOptions(
          extraOptions: <String, Object?>{'linkedEditing': true},
        ),
      );
      addTearDown(controller.dispose);
      expect(
        controller.linkedEditing.languageWordPattern?.hasMatch('ABC'),
        isTrue,
      );
    });
  });

  group('autoClosingPairs[].beforeText flags', () {
    test('matchesBeforeText compiles beforeText with beforeTextFlags', () {
      const String pattern = r'^<(?!(?:area|base|br))[a-z]+';
      const CharacterPair caseSensitive = CharacterPair(
        '>',
        '</>',
        beforeText: pattern,
      );
      const CharacterPair insensitive = CharacterPair(
        '>',
        '</>',
        beforeText: pattern,
        beforeTextFlags: 'i',
      );
      expect(matchesBeforeText(caseSensitive, '<DIV'), isFalse);
      expect(matchesBeforeText(insensitive, '<DIV'), isTrue);
      expect(matchesBeforeText(insensitive, '<div'), isTrue);

      // Sticky `y` requires the match at index 0; `g`/`d` have no effect.
      expect(
        matchesBeforeText(
          const CharacterPair(
            '[',
            ']',
            beforeText: 'foo',
            beforeTextFlags: 'y',
          ),
          'xfoo[',
        ),
        isFalse,
      );
      expect(
        matchesBeforeText(
          const CharacterPair(
            '[',
            ']',
            beforeText: 'foo',
            beforeTextFlags: 'y',
          ),
          'foo[',
        ),
        isTrue,
      );
      expect(
        matchesBeforeText(
          const CharacterPair(
            '[',
            ']',
            beforeText: 'foo',
            beforeTextFlags: 'g',
          ),
          'xfoo[',
        ),
        isTrue,
      );
      // Invalid flags / sources degrade to "does not match".
      expect(
        matchesBeforeText(
          const CharacterPair(
            '[',
            ']',
            beforeText: 'foo',
            beforeTextFlags: 'q',
          ),
          'foo[',
        ),
        isFalse,
      );
      expect(
        matchesBeforeText(const CharacterPair('[', ']', beforeText: '('), '('),
        isFalse,
      );
    });

    test(
      'shouldAutoClosePair honours beforeText flags in the pair condition',
      () {
        const CharacterPair pair = CharacterPair(
          '[',
          ']',
          beforeText: r'^foo\b',
          beforeTextFlags: 'i',
        );
        bool check(CharacterPair candidate) => shouldAutoClosePair(
          pair: candidate,
          lineContent: 'FOO',
          caretOffsetInLine: 3,
          pairs: <CharacterPair>[candidate],
          mode: MonacoAutoClosingBehavior.languageDefined,
          shouldAutoCloseBefore: (String _) => false,
          wordSeparators: '',
          textAfterCaret: '',
          checkBracketBalance: false,
        );
        expect(check(pair), isTrue);
        expect(
          check(const CharacterPair('[', ']', beforeText: r'^foo\b')),
          isFalse,
        );
      },
    );
  });

  group('indentationRules flags', () {
    test('IndentRulesSupport reads the four flag strings (VB flags i)', () {
      const IndentationRules caseSensitive = IndentationRules(
        increaseIndentPattern: r'^\s*If\b.*\bThen\s*$',
        decreaseIndentPattern: _vbDecreasePattern,
        indentNextLinePattern: r'=>\s*$',
        unIndentedLinePattern: r'^\s*REM\b',
      );
      const IndentationRules insensitive = IndentationRules(
        increaseIndentPattern: r'^\s*If\b.*\bThen\s*$',
        increaseIndentFlags: 'i',
        decreaseIndentPattern: _vbDecreasePattern,
        decreaseIndentFlags: 'i',
        indentNextLinePattern: r'=>\s*$',
        indentNextLineFlags: 'i',
        unIndentedLinePattern: r'^\s*REM\b',
        unIndentedLineFlags: 'i',
      );

      final IndentRulesSupport sensitive = IndentRulesSupport(caseSensitive);
      final IndentRulesSupport flagged = IndentRulesSupport(insensitive);

      // `decreaseIndentPattern` from the VB fixture with `flags: "i"`.
      expect(sensitive.shouldDecrease('END IF'), isFalse);
      expect(flagged.shouldDecrease('END IF'), isTrue);
      expect(flagged.shouldDecrease('end if'), isTrue);
      expect(flagged.shouldDecrease('End If'), isTrue);
      expect(flagged.shouldDecrease('End Sub'), isTrue);
      expect(flagged.shouldDecrease('Ending'), isFalse);

      // `increaseIndentPattern` flags i, s for `indentNextLinePattern` and m
      // for `unIndentedLinePattern`.
      expect(flagged.shouldIncrease('IF x THEN'), isTrue);
      expect(sensitive.shouldIncrease('IF x THEN'), isFalse);
      expect(flagged.shouldIgnore('rem note'), isTrue);
      expect(sensitive.shouldIgnore('rem note'), isFalse);

      final IndentRulesSupport dotAll = IndentRulesSupport(
        IndentationRules(
          increaseIndentPattern: r'^$',
          decreaseIndentPattern: r'^$',
          indentNextLinePattern: r'a.b',
          indentNextLineFlags: 's',
        ),
      );
      // IndentRulesSupport matches whole lines; `s` is exercised by the
      // shared compile helper test above (`a.b` vs `a\nb`). Here the same
      // pattern still matches its single-line form.
      expect(dotAll.shouldIndentNextLine('a.b'), isTrue);
      expect(dotAll.shouldIndentNextLine('axb'), isTrue);
    });

    test('getReindentEditOperations uses indentationRules flags', () {
      final Document model = Document.create(
        'IF x THEN\n    y = 1\n    END IF',
      );
      const IndentationRules sensitive = IndentationRules(
        increaseIndentPattern: r'^\s*If\b.*\bThen\s*$',
        decreaseIndentPattern: _vbDecreasePattern,
      );
      const IndentationRules insensitive = IndentationRules(
        increaseIndentPattern: r'^\s*If\b.*\bThen\s*$',
        increaseIndentFlags: 'i',
        decreaseIndentPattern: _vbDecreasePattern,
        decreaseIndentFlags: 'i',
      );

      // Without flags neither `IF x THEN` nor `END IF` matches: no increase
      // rule fires, so the ideal indent stays at column 1 and both indented
      // body lines are reindented to column 1.
      expect(
        getReindentEditOperations(
          model,
          indentationRules: sensitive,
          tabSize: 4,
          insertSpaces: true,
        ),
        <ReindentEdit>[
          const ReindentEdit(
            lineNumber: 2,
            startColumn: 1,
            endColumn: 5,
            text: '',
          ),
          const ReindentEdit(
            lineNumber: 3,
            startColumn: 1,
            endColumn: 5,
            text: '',
          ),
        ],
      );

      // With `i` the closing line outdents to column 1.
      final List<ReindentEdit> edits = getReindentEditOperations(
        model,
        indentationRules: insensitive,
        tabSize: 4,
        insertSpaces: true,
      );
      expect(edits, <ReindentEdit>[
        const ReindentEdit(
          lineNumber: 3,
          startColumn: 1,
          endColumn: 5,
          text: '',
        ),
      ]);
    });
  });

  group('onEnterRules flags', () {
    test('beforeText (port afterPattern) matches case-insensitively', () {
      const LanguageConfiguration sensitive = LanguageConfiguration(
        onEnterRules: <OnEnterRule>[
          OnEnterRule(
            afterPattern: _vbOnEnterAfterPattern,
            beforePattern: '',
            action: OnEnterAction.none,
          ),
        ],
      );
      const LanguageConfiguration insensitive = LanguageConfiguration(
        onEnterRules: <OnEnterRule>[
          OnEnterRule(
            afterPattern: _vbOnEnterAfterPattern,
            afterPatternFlags: 'i',
            beforePattern: '',
            action: OnEnterAction.none,
          ),
        ],
      );

      // VB `onEnterRules[0]` has `beforeText: {..., flags: "i"}`.
      expect(
        _onEnterSupport(sensitive).onEnterSupport(
          previousLineText: '',
          beforeEnterText: 'END IF',
          afterEnterText: '',
        ),
        isNull,
      );
      expect(
        _onEnterSupport(insensitive)
            .onEnterSupport(
              previousLineText: '',
              beforeEnterText: 'END IF',
              afterEnterText: '',
            )
            ?.action,
        OnEnterAction.none,
      );
      expect(
        _onEnterSupport(insensitive)
            .onEnterSupport(
              previousLineText: '',
              beforeEnterText: 'end if',
              afterEnterText: '',
            )
            ?.action,
        OnEnterAction.none,
      );
    });

    test('afterText and previousLineText flags are forwarded', () {
      const LanguageConfiguration configuration = LanguageConfiguration(
        onEnterRules: <OnEnterRule>[
          OnEnterRule(
            afterPattern: '',
            beforePattern: r'^\s*Then\s*$',
            beforePatternFlags: 'i',
            action: OnEnterAction.indent,
          ),
        ],
      );
      expect(
        _onEnterSupport(configuration)
            .onEnterSupport(
              previousLineText: '',
              beforeEnterText: '',
              afterEnterText: 'THEN',
            )
            ?.action,
        OnEnterAction.indent,
      );
      expect(
        _onEnterSupport(configuration)
            .onEnterSupport(
              previousLineText: '',
              beforeEnterText: '',
              afterEnterText: 'Then',
            )
            ?.action,
        OnEnterAction.indent,
      );

      // VB `onEnterRules[1]`: `previousLineText: {..., flags: "i"}` with a
      // blank `beforeText` gate.
      const LanguageConfiguration previousLineSensitive = LanguageConfiguration(
        onEnterRules: <OnEnterRule>[
          OnEnterRule(
            afterPattern: r'^\s*$',
            beforePattern: '',
            previousLineText: r'^\s*End\s+If\b',
            action: OnEnterAction.none,
          ),
        ],
      );
      const LanguageConfiguration previousLineInsensitive =
          LanguageConfiguration(
            onEnterRules: <OnEnterRule>[
              OnEnterRule(
                afterPattern: r'^\s*$',
                beforePattern: '',
                previousLineText: r'^\s*End\s+If\b',
                previousLineFlags: 'i',
                action: OnEnterAction.none,
              ),
            ],
          );
      expect(
        _onEnterSupport(previousLineSensitive).onEnterSupport(
          previousLineText: 'END IF',
          beforeEnterText: '  ',
          afterEnterText: '',
        ),
        isNull,
      );
      expect(
        _onEnterSupport(previousLineInsensitive)
            .onEnterSupport(
              previousLineText: 'END IF',
              beforeEnterText: '  ',
              afterEnterText: '',
            )
            ?.action,
        OnEnterAction.none,
      );
    });
  });
}
