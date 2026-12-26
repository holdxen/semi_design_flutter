// Upstream-derived tests for `{pattern, flags}` regex objects in
// `monaco.languages.setLanguageConfiguration` (wave158, F-55/F-20 residual).
//
// Reference: VS Code HEAD `bfbf12b35b9` (1.148.0).
//   * `src/vs/workbench/contrib/codeEditor/common/languageConfigurationExtensionPoint.ts:455-477`:
//     `_parseRegex` accepts `string` (`new RegExp(value, '')`) and
//     `{pattern, flags}` (`new RegExp(value.pattern, value.flags)`) for
//     `wordPattern`, `indentationRules.*`, `onEnterRules.*`,
//     `autoClosingPairs[].beforeText` and `folding.markers`.
//   * `src/vs/editor/common/languages/languageConfiguration.ts:48-220`,
//     `monaco.d.ts:7038-7240`: the typed `LanguageConfiguration` carries
//     `RegExp`s, so the flags are part of the registered configuration.
//   * `extHostLanguageFeatures.ts:3026-3065,3098-3109`: `_serializeRegExp`
//     sends `source` + `flags` to the main thread for every field.
//   * Bundled fixtures: `extensions/vb/language-configuration.json` (`flags: "i"`
//     on indentation and on-enter rules);
//     `extensions/markdown-basics/language-configuration.json` (`wordPattern`
//     `flags: "ug"`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/reindent_operations.dart';
import 'package:semi_design_flutter/src/monaco/language/auto_closing.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// `extensions/markdown-basics/language-configuration.json:99-102` and
/// `extensions/prompt-basics/language-configuration.json:99-102`.
const String _unicodeWordPattern =
    r'(\p{Alphabetic}|\p{Number}|\p{Nonspacing_Mark})(((\p{Alphabetic}|\p{Number}|\p{Nonspacing_Mark})|[_])?(\p{Alphabetic}|\p{Number}|\p{Nonspacing_Mark}))*';

/// `extensions/vb/language-configuration.json:26-39`, abridged.
const String _vbDecreasePattern =
    r'^\s*(End\s+(If|Sub|Function|Class|Module|Enum|Structure|Interface|Namespace|With|Select|Try|While|For|Property|Get|Set|SyncLock|Using|AddHandler|RaiseEvent|RemoveHandler|Event|Operator)|Else|ElseIf|Case|Catch|Finally|Loop|Next|Wend|Until)\b';
const String _vbIncreasePattern = r'^\s*If\b.*\bThen\s*$';
const String _vbOnEnterBeforePattern =
    r'^\s*((End\s+(If|Sub|Function|Class|Module|Enum|Structure|Interface|Namespace|With|Select|Try|While|For|Property|Get|Set|SyncLock|Using|AddHandler|RaiseEvent|RemoveHandler|Event|Operator))|Loop|Next|Wend|Until)\b.*$';

void main() {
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

  MonacoSubscription configure(String languageId, Object configuration) {
    final MonacoSubscription subscription = monaco.languages
        .setLanguageConfiguration(languageId, configuration);
    cleanup.add(subscription);
    return subscription;
  }

  MonacoSubscription registerLanguage(String languageId) {
    final MonacoSubscription subscription = monaco.languages.register(
      MonacoLanguageMetadata(id: languageId),
    );
    cleanup.add(subscription);
    return subscription;
  }

  group('MonacoLanguageConfiguration.fromJson regex flags', () {
    final Map<String, Object?> json = <String, Object?>{
      'wordPattern': <String, Object?>{
        'pattern': _unicodeWordPattern,
        'flags': 'ug',
      },
      'indentationRules': <String, Object?>{
        'increaseIndentPattern': <String, Object?>{
          'pattern': _vbIncreasePattern,
          'flags': 'i',
        },
        'decreaseIndentPattern': <String, Object?>{
          'pattern': _vbDecreasePattern,
          'flags': 'i',
        },
        'indentNextLinePattern': <String, Object?>{
          'pattern': r'^.*=>$',
          'flags': 's',
        },
        'unIndentedLinePattern': <String, Object?>{
          'pattern': r'^\s*\*',
          'flags': 'm',
        },
      },
      'onEnterRules': <Object?>[
        <String, Object?>{
          'beforeText': <String, Object?>{
            'pattern': _vbOnEnterBeforePattern,
            'flags': 'i',
          },
          'afterText': <String, Object?>{'pattern': r'^.*\*/$', 'flags': 's'},
          'previousLineText': <String, Object?>{
            'pattern': r'^class ',
            'flags': 'im',
          },
          'action': <String, Object?>{'indent': 'indentOutdent'},
        },
      ],
      'autoClosingPairs': <Object?>[
        <String, Object?>{
          'open': '/**',
          'close': ' */',
          'beforeText': <String, Object?>{'pattern': r'^\s*$', 'flags': 'm'},
        },
      ],
    };

    test('preserves {pattern, flags} for every regex field', () {
      final MonacoLanguageConfiguration parsed =
          MonacoLanguageConfiguration.fromJson(json);

      expect(parsed.wordPattern, _unicodeWordPattern);
      expect(parsed.wordPatternFlags, 'ug');

      expect(
        parsed.indentationRules!.increaseIndentPattern,
        _vbIncreasePattern,
      );
      expect(parsed.indentationRules!.increaseIndentFlags, 'i');
      expect(
        parsed.indentationRules!.decreaseIndentPattern,
        _vbDecreasePattern,
      );
      expect(parsed.indentationRules!.decreaseIndentFlags, 'i');
      expect(parsed.indentationRules!.indentNextLinePattern, r'^.*=>$');
      expect(parsed.indentationRules!.indentNextLineFlags, 's');
      expect(parsed.indentationRules!.unIndentedLinePattern, r'^\s*\*');
      expect(parsed.indentationRules!.unIndentedLineFlags, 'm');

      final MonacoOnEnterRule rule = parsed.onEnterRules!.single;
      expect(rule.beforeText, _vbOnEnterBeforePattern);
      expect(rule.beforeTextFlags, 'i');
      expect(rule.afterText, r'^.*\*/$');
      expect(rule.afterTextFlags, 's');
      expect(rule.previousLineText, r'^class ');
      expect(rule.previousLineTextFlags, 'im');

      expect(parsed.autoClosingPairs!.single.beforeText, r'^\s*$');
      expect(parsed.autoClosingPairs!.single.beforeTextFlags, 'm');
      // `notIn` and the pair itself are unrelated to the regex flags.
      expect(parsed.autoClosingPairs!.single.open, '/**');
      expect(parsed.autoClosingPairs!.single.notIn, isNull);
    });

    test('toLanguageConfiguration carries the flags into the port model', () {
      final MonacoLanguageConfiguration parsed =
          MonacoLanguageConfiguration.fromJson(json);
      final LanguageConfiguration port = parsed.toLanguageConfiguration();

      expect(port.wordPattern, _unicodeWordPattern);
      expect(port.wordPatternFlags, 'ug');

      expect(port.indentationRules!.increaseIndentFlags, 'i');
      expect(port.indentationRules!.decreaseIndentFlags, 'i');
      expect(port.indentationRules!.indentNextLineFlags, 's');
      expect(port.indentationRules!.unIndentedLineFlags, 'm');

      // The port's `OnEnterRule` names are reversed relative to upstream:
      // `afterPattern` holds upstream `beforeText` (and its flags),
      // `beforePattern` holds upstream `afterText` (and its flags).
      final OnEnterRule rule = port.onEnterRules.single;
      expect(rule.afterPattern, _vbOnEnterBeforePattern);
      expect(rule.afterPatternFlags, 'i');
      expect(rule.beforePattern, r'^.*\*/$');
      expect(rule.beforePatternFlags, 's');
      expect(rule.previousLineText, r'^class ');
      expect(rule.previousLineFlags, 'im');

      expect(port.autoClosingPairs.single.beforeText, r'^\s*$');
      expect(port.autoClosingPairs.single.beforeTextFlags, 'm');
    });

    test(
      'plain-string regex values default to empty flags (backward compat)',
      () {
        final MonacoLanguageConfiguration parsed =
            MonacoLanguageConfiguration.fromJson(<String, Object?>{
              'wordPattern': r'\w+',
              'indentationRules': <String, Object?>{
                'increaseIndentPattern': r'^begin$',
                'decreaseIndentPattern': r'^end$',
              },
              'onEnterRules': <Object?>[
                <String, Object?>{
                  'beforeText': r'^\s*//',
                  'afterText': r'^$',
                  'previousLineText': r'^class ',
                  'action': <String, Object?>{'indent': 'none'},
                },
              ],
              'autoClosingPairs': <Object?>[
                <String, Object?>{
                  'open': '[',
                  'close': ']',
                  'beforeText': r'^foo',
                },
              ],
              'folding': <String, Object?>{
                'markers': <String, Object?>{
                  'start': '^#region',
                  'end': '^#endregion',
                },
              },
            });

        expect(parsed.wordPattern, r'\w+');
        expect(parsed.wordPatternFlags, '');
        expect(parsed.indentationRules!.increaseIndentFlags, '');
        expect(parsed.indentationRules!.decreaseIndentFlags, '');
        expect(parsed.indentationRules!.indentNextLineFlags, '');
        expect(parsed.indentationRules!.unIndentedLineFlags, '');
        expect(parsed.onEnterRules!.single.beforeTextFlags, '');
        expect(parsed.onEnterRules!.single.afterTextFlags, '');
        expect(parsed.onEnterRules!.single.previousLineTextFlags, '');
        expect(parsed.autoClosingPairs!.single.beforeTextFlags, '');
        expect(parsed.folding!.markers!.startFlags, '');
        expect(parsed.folding!.markers!.endFlags, '');

        // Constructor defaults match the plain-string parse.
        const MonacoOnEnterRule direct = MonacoOnEnterRule(
          beforeText: 'a',
          action: MonacoEnterAction(indentAction: MonacoIndentAction.none),
        );
        expect(direct.beforeTextFlags, '');
        expect(direct.afterTextFlags, '');
        expect(direct.previousLineTextFlags, '');
        const MonacoLanguageConfiguration directConfig =
            MonacoLanguageConfiguration(wordPattern: 'w');
        expect(directConfig.wordPatternFlags, '');

        // Upstream configs also write `{pattern: "..."}` without `flags`
        // (`extensions/typescript-basics/language-configuration.json`); a
        // missing `flags` key means the non-stateful default (`''`).
        final MonacoLanguageConfiguration flaglessObjects =
            MonacoLanguageConfiguration.fromJson(<String, Object?>{
              'wordPattern': <String, Object?>{'pattern': r'\w+'},
              'indentationRules': <String, Object?>{
                'increaseIndentPattern': <String, Object?>{'pattern': 'a'},
                'decreaseIndentPattern': 'b',
              },
              'onEnterRules': <Object?>[
                <String, Object?>{
                  'beforeText': <String, Object?>{'pattern': 'c'},
                  'action': <String, Object?>{'indent': 'none'},
                },
              ],
              'autoClosingPairs': <Object?>[
                <String, Object?>{
                  'open': '[',
                  'close': ']',
                  'beforeText': <String, Object?>{'pattern': 'f'},
                },
              ],
            });
        expect(flaglessObjects.wordPattern, r'\w+');
        expect(flaglessObjects.wordPatternFlags, '');
        expect(flaglessObjects.indentationRules!.increaseIndentFlags, '');
        expect(flaglessObjects.onEnterRules!.single.beforeTextFlags, '');
        expect(flaglessObjects.autoClosingPairs!.single.beforeTextFlags, '');
      },
    );

    test('a non-string flags value throws a path-named FormatException', () {
      void expectBadFlags(Map<String, Object?> config, String path) {
        expect(
          () => MonacoLanguageConfiguration.fromJson(config),
          throwsA(
            isA<FormatException>().having(
              (FormatException error) => error.message,
              'message',
              contains('$path.flags'),
            ),
          ),
        );
      }

      expectBadFlags(<String, Object?>{
        'wordPattern': <String, Object?>{'pattern': 'a', 'flags': 7},
      }, 'wordPattern');
      expectBadFlags(<String, Object?>{
        'indentationRules': <String, Object?>{
          'increaseIndentPattern': <String, Object?>{
            'pattern': 'a',
            'flags': 7,
          },
          'decreaseIndentPattern': 'b',
        },
      }, 'indentationRules.increaseIndentPattern');
      expectBadFlags(<String, Object?>{
        'onEnterRules': <Object?>[
          <String, Object?>{
            'beforeText': <String, Object?>{'pattern': 'a', 'flags': 7},
            'action': <String, Object?>{'indent': 'none'},
          },
        ],
      }, 'onEnterRules[0].beforeText');
      expectBadFlags(<String, Object?>{
        'autoClosingPairs': <Object?>[
          <String, Object?>{
            'open': '[',
            'close': ']',
            'beforeText': <String, Object?>{'pattern': 'a', 'flags': 7},
          },
        ],
      }, 'autoClosingPairs[0].beforeText');
    });
  });

  group('registered JSON flags drive editing consumers', () {
    const String id = 'wave158-json-flags';
    final Map<String, Object?> json = <String, Object?>{
      'wordPattern': <String, Object?>{'pattern': r'[a-z]+', 'flags': 'i'},
      'indentationRules': <String, Object?>{
        'increaseIndentPattern': <String, Object?>{
          'pattern': _vbIncreasePattern,
          'flags': 'i',
        },
        'decreaseIndentPattern': <String, Object?>{
          'pattern': _vbDecreasePattern,
          'flags': 'i',
        },
      },
      'onEnterRules': <Object?>[
        <String, Object?>{
          'beforeText': <String, Object?>{
            'pattern': _vbOnEnterBeforePattern,
            'flags': 'i',
          },
          'action': <String, Object?>{'indent': 'indent'},
        },
      ],
      'autoClosingPairs': <Object?>[
        <String, Object?>{
          'open': '[',
          'close': ']',
          'beforeText': <String, Object?>{'pattern': r'^foo\b', 'flags': 'i'},
        },
      ],
    };

    setUp(() {
      registerLanguage(id);
      configure(id, json);
    });

    test('stored configuration keeps all flags through registration', () {
      final LanguageConfiguration stored = defaultLanguageConfigurations.get(
        id,
      )!;
      expect(stored.wordPattern, r'[a-z]+');
      expect(stored.wordPatternFlags, 'i');
      expect(stored.indentationRules!.increaseIndentFlags, 'i');
      expect(stored.indentationRules!.decreaseIndentFlags, 'i');
      expect(stored.onEnterRules.single.afterPatternFlags, 'i');
      expect(stored.autoClosingPairs.single.beforeTextFlags, 'i');
    });

    test('indentation and auto-closing helpers read the registered flags', () {
      final LanguageConfiguration stored = defaultLanguageConfigurations.get(
        id,
      )!;

      // VB-style `decreaseIndentPattern` with `flags: "i"`.
      final IndentRulesSupport rules = IndentRulesSupport(
        stored.indentationRules!,
      );
      expect(rules.shouldDecrease('END IF'), isTrue);
      expect(rules.shouldIncrease('IF x THEN'), isTrue);

      // Before-text with `flags: "i"` matches the upper-case tag prefix.
      expect(matchesBeforeText(stored.autoClosingPairs.single, 'FOO['), isTrue);
    });

    test('word highlighting resolves the word with the JSON flags', () async {
      final MonacoEditorController controller = monaco.createEditor(
        text: 'abc ABC',
        languageId: id,
      );
      addTearDown(controller.dispose);
      // Caret inside `ABC`: without `i` the `[a-z]+` word pattern resolves no
      // word and no highlights are produced.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 5)),
      ]);
      await controller.wordHighlighter.settled;
      expect(controller.cursorConfiguration.wordPatternFlags, 'i');
      expect(
        controller.wordHighlights.map((highlight) => highlight.range),
        <Range>[Range(1, 5, 1, 8)],
      );
    });

    test('onEnterRules flags apply while pressing Enter', () {
      final MonacoEditorController controller = monaco.createEditor(
        text: 'END IF',
        languageId: id,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 7)),
      ]);
      controller.executeCommand('editor.action.insertNewline');
      // The `i`-flagged `End If` rule runs; a case-sensitive pattern would
      // miss upper-case `END IF` and only keep the current indentation.
      expect(controller.value, 'END IF\n    ');
    });

    test('indentationRules flags apply for autoIndent: full', () {
      final MonacoEditorController controller = monaco.createEditor(
        text: 'IF x THEN',
        languageId: id,
        options: MonacoEditorOptions(autoIndent: MonacoAutoIndent.full),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 10)),
      ]);
      controller.executeCommand('editor.action.insertNewline');
      // `IF x THEN` matches the `i`-flagged `increaseIndentPattern`.
      expect(controller.value, 'IF x THEN\n    ');
    });

    test('findAutoClosingPairOpen honours beforeText flags', () {
      final MonacoEditorController controller = monaco.createEditor(
        text: 'FOO',
        languageId: id,
      );
      addTearDown(controller.dispose);
      expect(controller.findAutoClosingPairOpen(3, '['), isNotNull);
    });
  });
}
