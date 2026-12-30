// Upstream-derived tests for `monaco.languages.setLanguageConfiguration`
// (wave126, MON-CORE-01).
//
// Reference: VS Code HEAD `bfbf12b35b9` (1.148.0).
//   * `src/vs/editor/standalone/browser/standaloneLanguages.ts:103-113`:
//       const languageService = StandaloneServices.get(ILanguageService);
//       if (!languageService.isRegisteredLanguageId(languageId)) {
//         throw new Error(`Cannot set configuration for unknown language ${languageId}`);
//       }
//       const languageConfigurationService = StandaloneServices.get(ILanguageConfigurationService);
//       return languageConfigurationService.register(languageId, configuration, 100);
//     Unknown ids throw before registering; the registration is disposed through
//     the returned IDisposable and uses the fixed priority 100.
//   * `src/vs/editor/monaco.d.ts:6688` `languages.setLanguageConfiguration(...):
//     IDisposable`; `:7007-7240` `LineCommentConfig`, `CommentRule`,
//     `LanguageConfiguration`, `IndentationRule`, `FoldingRules`, `OnEnterRule`,
//     `IAutoClosingPair(NotIn/beforeText)`, `IndentAction`, `EnterAction`.
//   * `src/vs/editor/common/languages/languageConfiguration.ts:16-271`:
//     the same value shapes; `lineComment` may be a string or
//     `{comment, noIndent}`; `autoClosingPairs` entries are
//     `IAutoClosingPairConditional` (`open`, `close`, `notIn?`, `beforeText?`);
//     `onEnterRules[].action` is `EnterAction`.
//   * `src/vs/editor/common/languages/languageConfigurationRegistry.ts:35-47,
//     59-121,296-349`: `LanguageConfigurationService.register` delegates to
//     `LanguageConfigurationRegistry.register(..., priority)`; higher priority
//     wins, equal priorities let the later registration win, composition is
//     per field with `entry.field || result.field`, and disposal fires the
//     change event again.
//   * `src/vs/workbench/contrib/codeEditor/common/languageConfigurationExtensionPoint.ts:167-510`:
//     the JSON (`language-configuration.json`) shape: legacy `[open, close]`
//     pairs, `{open, close}` conditional pairs, `action.indent` strings,
//     `{pattern, flags}` regex objects, `folding.markers`, `autoCloseBefore`,
//     `colorizedBracketPairs`, and `__electricCharacterSupport` (which the
//     JSON *file* handler drops, `languageConfigurationExtensionPoint.ts:
//     445`, while the typed `setLanguageConfiguration` keeps it).
//
// Upstream `setLanguageConfiguration` receives a typed `LanguageConfiguration`
// (regexes are `RegExp`, action is `EnterAction`). The port's regexes are
// source strings and its controller model has historically reversed
// `OnEnterRule.afterPattern`/`beforePattern` names, so the standalone API
// introduces `MonacoLanguageConfiguration` (upstream field names) with
// `fromJson` for the JSON-config shape and `toLanguageConfiguration` for the
// port-internal model. The registration goes into the same
// `LanguageConfigurationRegistry` controllers use (`defaultLanguageConfigurations`
// by default), at upstream's fixed priority 100, so a live controller,
// linked editing and smart select observe it through their normal paths.
//
// Port coverage pinned below (documented on the adapter): `lineComment.noIndent`,
// `colorizedBracketPairs` (wave178) and `__electricCharacterSupport` (wave180)
// are parsed and modelled.
// Regex `{pattern, flags}` objects are preserved for every regex field (wave158;
// see `language_configuration_regex_flags_test.dart`), and the auto-closing
// helpers consume `autoCloseBefore` / `autoClosingPairs[].notIn`/`beforeText`.

import 'dart:convert' show jsonDecode;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/linked_editing.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// A JSON `language-configuration.json` shape close to VS Code's bundled
/// `extensions/dart/language-configuration.json` plus the fields that config
/// does not carry (indentation rules, onEnterRules, folding, wordPattern,
/// regex objects, plus `colorizedBracketPairs` and the deprecated
/// `__electricCharacterSupport` (both parsed).
const String _dartLikeJson = r'''
{
  "comments": {
    "lineComment": {"comment": "//", "noIndent": true},
    "blockComment": ["/*", "*/"]
  },
  "brackets": [["{", "}"], ["[", "]"], ["(", ")"]],
  "autoClosingPairs": [
    {"open": "{", "close": "}"},
    {"open": "'", "close": "'", "notIn": ["string", "comment"]},
    {"open": "/**", "close": " */", "notIn": ["string"], "beforeText": "^\\s*$"}
  ],
  "surroundingPairs": [["{", "}"], ["<", ">"]],
  "wordPattern": {"pattern": "[a-zA-Z_][a-zA-Z0-9_]*", "flags": ""},
  "indentationRules": {
    "increaseIndentPattern": "^.*\\{$",
    "decreaseIndentPattern": "^\\s*\\}",
    "indentNextLinePattern": {"pattern": "=>$"},
    "unIndentedLinePattern": "^\\s*\\*"
  },
  "onEnterRules": [
    {
      "beforeText": "^\\s*/\\*\\*$",
      "afterText": "^(?!\\s*$)",
      "previousLineText": "^class ",
      "action": {"indent": "indentOutdent", "appendText": " * ", "removeText": 1}
    },
    {
      "beforeText": "^\\s*//",
      "action": {"indent": "none", "appendText": "// "}
    }
  ],
  "folding": {"offSide": true, "markers": {"start": "^#region", "end": "^#endregion"}},
  "autoCloseBefore": ";:.,=}])> ",
  "colorizedBracketPairs": [["(", ")"]],
  "__electricCharacterSupport": {"docComment": {"open": "/**"}}
}
''';

List<String> _opens(List<CharacterPair> pairs) =>
    pairs.map((CharacterPair pair) => pair.open).toList();

List<String> _closes(List<CharacterPair> pairs) =>
    pairs.map((CharacterPair pair) => pair.close).toList();

/// One hard-coded linked-editing provider (no response wordPattern, so the
/// session must read the word pattern from the language configuration).
class _RangeProvider implements LinkedEditingRangeProvider {
  _RangeProvider(this.ranges);

  final List<Range> ranges;

  @override
  Future<LinkedEditingRanges?> provideLinkedEditingRanges(
    Document model,
    Position position,
    CancellationToken token,
  ) async => LinkedEditingRanges(ranges: ranges);
}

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

  void track(void Function() dispose) {
    cleanup.add(MonacoSubscription(dispose));
  }

  group('monaco.languages.setLanguageConfiguration contract', () {
    test('unknown language ids throw StateError with the upstream message', () {
      expect(
        () => monaco.languages.setLanguageConfiguration(
          'wave126-unknown',
          const MonacoLanguageConfiguration(),
        ),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message,
            'message',
            'Cannot set configuration for unknown language wave126-unknown',
          ),
        ),
      );
      expect(defaultLanguageConfigurations.get('wave126-unknown'), isNull);
      expect(
        defaultLanguageConfigurations.languageIds,
        isNot(contains('wave126-unknown')),
      );

      // The empty id is not registered either, so it fails the same check
      // upstream (`isRegisteredLanguageId('')` is false).
      expect(
        () => monaco.languages.setLanguageConfiguration(
          '',
          const MonacoLanguageConfiguration(),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('the languages registry writes to the shared default registry', () {
      expect(
        monaco.languages.languageConfigurations,
        same(defaultLanguageConfigurations),
      );
      // Controllers created without an explicit registry expose the same
      // object, which is the wiring that makes registrations observable.
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      expect(
        controller.languageConfigurationRegistry,
        same(monaco.languages.languageConfigurations),
      );
    });

    test('a dynamic language must be registered before configuring it', () {
      const String id = 'wave126-dynamic';
      expect(
        () => monaco.languages.setLanguageConfiguration(
          id,
          const MonacoLanguageConfiguration(wordPattern: 'x+'),
        ),
        throwsStateError,
      );
      expect(defaultLanguageConfigurations.get(id), isNull);

      final MonacoSubscription registration = registerLanguage(id);
      final MonacoSubscription config = configure(
        id,
        const MonacoLanguageConfiguration(wordPattern: 'x+'),
      );
      expect(defaultLanguageConfigurations.get(id)?.wordPattern, 'x+');

      // Removing the metadata contribution does not remove the configuration
      // registration (upstream: ModesRegistry and the configuration service are
      // independent; only the disposable removes it).
      registration.dispose();
      expect(monaco.languages.isRegisteredLanguageId(id), isFalse);
      expect(defaultLanguageConfigurations.get(id)?.wordPattern, 'x+');
      config.dispose();
      expect(defaultLanguageConfigurations.get(id), isNull);
    });

    test('uses upstream fixed priority 100 in the wave125 composition', () {
      // `css` is registered metadata but has no default configuration in the
      // port, so the test is isolated from built-in `defaultLanguageConfigurations`.
      const String id = 'css';
      expect(defaultLanguageConfigurations.get(id), isNull);

      final MonacoSubscription standalone = configure(
        id,
        const MonacoLanguageConfiguration(wordPattern: 'standalone'),
      );
      expect(defaultLanguageConfigurations.get(id)!.wordPattern, 'standalone');

      // Lower priority (99 < 100) loses declared fields but its undeclared-by-
      // standalone fields still compose in.
      final void Function() lower = defaultLanguageConfigurations.register(
        id,
        const LanguageConfiguration(
          wordPattern: 'lower',
          brackets: <CharacterPair>[CharacterPair('<', '>')],
        ),
        99,
      );
      track(lower);
      final LanguageConfiguration afterLower = defaultLanguageConfigurations
          .get(id)!;
      expect(afterLower.wordPattern, 'standalone');
      expect(_opens(afterLower.brackets), <String>['<']);

      // Higher priority (101 > 100) wins its declared field while standalone
      // contributes its own declared fields.
      final void Function() higher = defaultLanguageConfigurations.register(
        id,
        const LanguageConfiguration(wordPattern: 'higher'),
        101,
      );
      track(higher);
      expect(defaultLanguageConfigurations.get(id)!.wordPattern, 'higher');
      expect(_opens(defaultLanguageConfigurations.get(id)!.brackets), <String>[
        '<',
      ]);

      // A second standalone registration is at the same priority (100).
      // While the 101 entry is live it still outranks both 100s; the later
      // 100 entry adds fields it declares.
      final MonacoSubscription second = configure(
        id,
        const MonacoLanguageConfiguration(
          wordPattern: 'second',
          comments: CommentRule(lineComment: '#'),
        ),
      );
      final LanguageConfiguration afterSecond = defaultLanguageConfigurations
          .get(id)!;
      expect(afterSecond.wordPattern, 'higher');
      expect(afterSecond.comments!.lineComment, '#');
      expect(_opens(afterSecond.brackets), <String>['<']);

      // Without the 101 entry, equal priorities let the later registration
      // (second) win per field over the first standalone registration.
      higher();
      expect(defaultLanguageConfigurations.get(id)!.wordPattern, 'second');
      expect(defaultLanguageConfigurations.get(id)!.comments!.lineComment, '#');
      expect(_opens(defaultLanguageConfigurations.get(id)!.brackets), <String>[
        '<',
      ]);

      second.dispose();
      expect(defaultLanguageConfigurations.get(id)!.wordPattern, 'standalone');
      expect(defaultLanguageConfigurations.get(id)!.comments, isNull);

      standalone.dispose();
      // Only the priority-99 registration remains now.
      expect(defaultLanguageConfigurations.get(id)!.wordPattern, 'lower');
      expect(_opens(defaultLanguageConfigurations.get(id)!.brackets), <String>[
        '<',
      ]);

      lower();
      expect(defaultLanguageConfigurations.get(id), isNull);
    });

    test('rejects configuration values that are neither typed nor a map', () {
      expect(
        () => monaco.languages.setLanguageConfiguration('css', 'nope'),
        throwsA(
          isA<ArgumentError>().having(
            (ArgumentError error) => error.name,
            'name',
            'configuration',
          ),
        ),
      );
      expect(defaultLanguageConfigurations.get('css'), isNull);
    });

    test('accepts the port-internal LanguageConfiguration at priority 100', () {
      const String id = 'css';
      final MonacoSubscription registration = configure(
        id,
        const LanguageConfiguration(
          wordPattern: r'[a-z]+',
          brackets: <CharacterPair>[CharacterPair('(', ')')],
        ),
      );
      expect(defaultLanguageConfigurations.get(id)!.wordPattern, r'[a-z]+');
      expect(_opens(defaultLanguageConfigurations.get(id)!.brackets), <String>[
        '(',
      ]);

      // Same fixed priority 100 as the typed adapter: a lower-priority (99)
      // registration cannot override it.
      final void Function() lower = defaultLanguageConfigurations.register(
        id,
        const LanguageConfiguration(wordPattern: 'lower'),
        99,
      );
      track(lower);
      expect(defaultLanguageConfigurations.get(id)!.wordPattern, r'[a-z]+');

      registration.dispose();
      expect(defaultLanguageConfigurations.get(id)!.wordPattern, 'lower');
      lower();
      expect(defaultLanguageConfigurations.get(id), isNull);
    });
  });

  group('typed MonacoLanguageConfiguration mapping', () {
    const String id = 'wave126-typed';

    test('maps every port-modeled upstream field into the registry', () {
      registerLanguage(id);
      configure(
        id,
        const MonacoLanguageConfiguration(
          comments: CommentRule(
            lineComment: '//',
            blockComment: BlockCommentConfig(start: '/*', end: '*/'),
          ),
          brackets: <CharacterPair>[
            CharacterPair('(', ')'),
            CharacterPair('{', '}'),
          ],
          autoClosingPairs: <CharacterPair>[
            CharacterPair(
              '"',
              '"',
              notIn: <String>['string'],
              beforeText: r'^\s*$',
            ),
            CharacterPair('{', '}'),
          ],
          surroundingPairs: <CharacterPair>[CharacterPair('<', '>')],
          wordPattern: r'[A-Za-z0-9_]+',
          indentationRules: IndentationRules(
            increaseIndentPattern: r'\{$',
            decreaseIndentPattern: r'^\}',
            indentNextLinePattern: r'=>$',
            unIndentedLinePattern: r'^\s*\*',
          ),
          onEnterRules: <MonacoOnEnterRule>[
            MonacoOnEnterRule(
              beforeText: r'^\s*/\*\*$',
              afterText: r'^(?!\s*$)',
              previousLineText: r'^class ',
              action: MonacoEnterAction(
                indentAction: MonacoIndentAction.indentOutdent,
                appendText: ' * ',
                removeText: 2,
              ),
            ),
            MonacoOnEnterRule(
              beforeText: r'^\s*$',
              action: MonacoEnterAction(indentAction: MonacoIndentAction.none),
            ),
          ],
          folding: FoldingRules(
            offSide: true,
            markers: FoldingMarkers(
              start: r'^#region',
              end: r'^#endregion',
              startFlags: 'gi',
              endFlags: 'g',
            ),
          ),
          autoCloseBefore: r';:.,=}])> ',
        ),
      );

      final LanguageConfiguration? stored = defaultLanguageConfigurations.get(
        id,
      );
      expect(stored, isNotNull);
      expect(stored!.comments!.lineComment, '//');
      expect(stored.comments!.blockComment!.start, '/*');
      expect(stored.comments!.blockComment!.end, '*/');
      expect(_opens(stored.brackets), <String>['(', '{']);
      expect(_closes(stored.brackets), <String>[')', '}']);

      expect(stored.autoClosingPairs, hasLength(2));
      expect(stored.autoClosingPairs[0].open, '"');
      expect(stored.autoClosingPairs[0].close, '"');
      expect(stored.autoClosingPairs[0].notIn, <String>['string']);
      expect(stored.autoClosingPairs[0].beforeText, r'^\s*$');
      expect(stored.autoClosingPairs[1].notIn, isNull);
      expect(stored.autoClosingPairs[1].beforeText, isNull);
      expect(stored.effectiveAutoClosingPairs, hasLength(2));

      expect(stored.surroundingPairs, hasLength(1));
      expect(stored.surroundingPairs!.single.open, '<');
      expect(stored.surroundingPairs!.single.close, '>');
      expect(stored.effectiveSurroundingPairs.single.open, '<');

      expect(stored.wordPattern, r'[A-Za-z0-9_]+');
      expect(stored.indentationRules!.increaseIndentPattern, r'\{$');
      expect(stored.indentationRules!.decreaseIndentPattern, r'^\}');
      expect(stored.indentationRules!.indentNextLinePattern, r'=>$');
      expect(stored.indentationRules!.unIndentedLinePattern, r'^\s*\*');

      // The port-internal `OnEnterRule` names are reversed relative to
      // upstream: `afterPattern` is matched against the text before the
      // caret (upstream `beforeText`) and `beforePattern` against the text
      // after the caret (upstream `afterText`).
      expect(stored.onEnterRules, hasLength(2));
      expect(stored.onEnterRules[0].afterPattern, r'^\s*/\*\*$');
      expect(stored.onEnterRules[0].beforePattern, r'^(?!\s*$)');
      expect(stored.onEnterRules[0].previousLineText, r'^class ');
      expect(stored.onEnterRules[0].action, OnEnterAction.indentOutdent);
      expect(stored.onEnterRules[0].appendText, ' * ');
      expect(stored.onEnterRules[0].removeText, 2);
      // Absent upstream `afterText` => the empty port pattern ("always
      // matches", `_matchesRulePattern`).
      expect(stored.onEnterRules[1].afterPattern, r'^\s*$');
      expect(stored.onEnterRules[1].beforePattern, '');
      expect(stored.onEnterRules[1].action, OnEnterAction.none);
      expect(stored.onEnterRules[1].appendText, isNull);
      expect(stored.onEnterRules[1].removeText, isNull);

      expect(stored.foldingRules!.offSide, isTrue);
      expect(stored.foldingRules!.markers!.start, r'^#region');
      expect(stored.foldingRules!.markers!.end, r'^#endregion');
      expect(stored.foldingRules!.markers!.startFlags, 'gi');
      expect(stored.foldingRules!.markers!.endFlags, 'g');
      expect(stored.autoCloseBefore, r';:.,=}])> ');
    });

    test('undeclared fields compose with lower entries; explicit [] overrides', () {
      registerLanguage(id);
      final MonacoSubscription high = configure(
        id,
        const MonacoLanguageConfiguration(wordPattern: 'high'),
      );
      track(
        defaultLanguageConfigurations.register(
          id,
          const LanguageConfiguration(
            wordPattern: 'low',
            brackets: <CharacterPair>[CharacterPair('(', ')')],
            autoClosingPairs: <CharacterPair>[CharacterPair('<', '>')],
          ),
          0,
        ),
      );

      LanguageConfiguration resolved = defaultLanguageConfigurations.get(id)!;
      expect(resolved.wordPattern, 'high');
      // The standalone config did not declare brackets/autoClosingPairs, so
      // the priority-0 registration supplies them (`entry.field || result.field`).
      expect(_opens(resolved.brackets), <String>['(']);
      expect(_opens(resolved.autoClosingPairs), <String>['<']);
      // surroundingPairs was never declared -> falls back to autoClosingPairs.
      expect(_opens(resolved.effectiveSurroundingPairs), <String>['<']);

      // Explicit empty lists are defined values upstream (`[]` is truthy) and
      // override the lower registration instead of falling back.
      final MonacoSubscription empty = configure(
        id,
        const MonacoLanguageConfiguration(
          brackets: <CharacterPair>[],
          autoClosingPairs: <CharacterPair>[],
          surroundingPairs: <CharacterPair>[],
          onEnterRules: <MonacoOnEnterRule>[],
        ),
      );
      resolved = defaultLanguageConfigurations.get(id)!;
      expect(resolved.wordPattern, 'high');
      expect(resolved.brackets, isEmpty);
      expect(resolved.autoClosingPairs, isEmpty);
      expect(resolved.effectiveAutoClosingPairs, isEmpty);
      expect(resolved.surroundingPairs, isEmpty);
      expect(resolved.effectiveSurroundingPairs, isEmpty);
      expect(resolved.onEnterRules, isEmpty);

      // Disposing the explicit-empty override reverts to the earlier
      // composition.
      empty.dispose();
      resolved = defaultLanguageConfigurations.get(id)!;
      expect(_opens(resolved.brackets), <String>['(']);
      expect(_opens(resolved.autoClosingPairs), <String>['<']);

      high.dispose();
      resolved = defaultLanguageConfigurations.get(id)!;
      expect(resolved.wordPattern, 'low');
      expect(resolved.onEnterRules, isEmpty);
    });

    test(
      'an explicit empty surrounding list stays empty (no auto-close fallback)',
      () {
        registerLanguage(id);
        configure(
          id,
          const MonacoLanguageConfiguration(
            autoClosingPairs: <CharacterPair>[CharacterPair('{', '}')],
            surroundingPairs: <CharacterPair>[],
          ),
        );
        final LanguageConfiguration resolved = defaultLanguageConfigurations
            .get(id)!;
        expect(resolved.effectiveAutoClosingPairs, hasLength(1));
        expect(resolved.surroundingPairs, isEmpty);
        expect(resolved.effectiveSurroundingPairs, isEmpty);
      },
    );
  });

  group('disposal lifecycle', () {
    test(
      'disposal reverts a built-in language to its previous configuration',
      () {
        final LanguageConfiguration before = defaultLanguageConfigurations.get(
          'javascript',
        )!;
        final List<String> beforeJavascriptBrackets = _opens(before.brackets);
        final List<String> beforeJavascriptAutoClosing = _opens(
          before.autoClosingPairs,
        );

        final MonacoSubscription registration = configure(
          'javascript',
          const MonacoLanguageConfiguration(
            wordPattern: 'a+',
            brackets: <CharacterPair>[CharacterPair('<', '>')],
          ),
        );

        final LanguageConfiguration withOverride = defaultLanguageConfigurations
            .get('javascript')!;
        expect(withOverride.wordPattern, 'a+');
        expect(_opens(withOverride.brackets), <String>['<']);
        // Fields the standalone config leaves undeclared keep the built-in
        // javascript contribution.
        expect(
          _opens(withOverride.autoClosingPairs),
          beforeJavascriptAutoClosing,
        );
        expect(withOverride.comments!.lineComment, '//');
        expect(
          withOverride.indentationRules!.increaseIndentPattern,
          before.indentationRules!.increaseIndentPattern,
        );

        registration.dispose();

        final LanguageConfiguration restored = defaultLanguageConfigurations
            .get('javascript')!;
        // With the single live registration back, the registry returns the
        // original registration object itself (wave125 identity shortcut).
        expect(identical(restored, before), isTrue);
        expect(restored.wordPattern, isNull);
        expect(_opens(restored.brackets), beforeJavascriptBrackets);
        expect(_opens(restored.autoClosingPairs), beforeJavascriptAutoClosing);
      },
    );

    test('disposal removes only its own duplicate registration', () {
      registerLanguage('wave126-duplicates');
      const String id = 'wave126-duplicates';

      final MonacoSubscription first = configure(
        id,
        const MonacoLanguageConfiguration(
          wordPattern: 'first',
          brackets: <CharacterPair>[CharacterPair('(', ')')],
          comments: CommentRule(lineComment: '#'),
        ),
      );
      final MonacoSubscription second = configure(
        id,
        const MonacoLanguageConfiguration(wordPattern: 'second'),
      );

      // Same priority (100): later registration wins per declared field;
      // first's other fields still compose in.
      LanguageConfiguration resolved = defaultLanguageConfigurations.get(id)!;
      expect(resolved.wordPattern, 'second');
      expect(_opens(resolved.brackets), <String>['(']);
      expect(resolved.comments!.lineComment, '#');

      // Disposing the first removes only its entry; the second remains.
      first.dispose();
      resolved = defaultLanguageConfigurations.get(id)!;
      expect(resolved.wordPattern, 'second');
      expect(resolved.brackets, isEmpty);
      expect(resolved.comments, isNull);

      // Disposing the second leaves nothing registered.
      second.dispose();
      expect(defaultLanguageConfigurations.get(id), isNull);

      // Disposing twice is a no-op (MonacoSubscription and the registry both
      // guard) and re-registering works afterwards.
      second.dispose();
      configure(id, const MonacoLanguageConfiguration(wordPattern: 'third'));
      expect(defaultLanguageConfigurations.get(id)!.wordPattern, 'third');
    });

    test('registration and disposal fire the wave125 change events', () {
      registerLanguage('wave126-events');
      const String id = 'wave126-events';
      final List<LanguageConfigurationChangeEvent> events =
          <LanguageConfigurationChangeEvent>[];
      final void Function() listener = defaultLanguageConfigurations
          .onDidChange(events.add);
      addTearDown(listener);

      final MonacoSubscription registration = configure(
        id,
        const MonacoLanguageConfiguration(wordPattern: 'x'),
      );
      expect(events.map((e) => e.languageId).toList(), <String>[id]);

      // An unrelated language registration is still reported (the registry's
      // event is unfiltered; controllers filter by their language).
      final MonacoSubscription other = configure(
        'html',
        const MonacoLanguageConfiguration(wordPattern: 'y'),
      );
      expect(events.map((e) => e.languageId).toList(), <String>[id, 'html']);

      registration.dispose();
      // Disposal fires once even when called through the idempotent
      // MonacoSubscription twice.
      registration.dispose();
      expect(events.map((e) => e.languageId).toList(), <String>[
        id,
        'html',
        id,
      ]);
      expect(events.last.languageId, id);

      other.dispose();
      expect(events.map((e) => e.languageId).toList(), <String>[
        id,
        'html',
        id,
        'html',
      ]);
    });

    test('a MonacoLanguageRegistry can isolate its configuration registry', () {
      final LanguageConfigurationRegistry isolated =
          LanguageConfigurationRegistry();
      final MonacoLanguageRegistry languages = MonacoLanguageRegistry(
        builtinLanguageMetadata,
        languageConfigurations: isolated,
      );
      final MonacoSubscription registration = languages.register(
        const MonacoLanguageMetadata(id: 'wave126-isolated'),
      );
      addTearDown(registration.dispose);

      final MonacoSubscription config = languages.setLanguageConfiguration(
        'wave126-isolated',
        const MonacoLanguageConfiguration(wordPattern: 'isolated'),
      );
      expect(isolated.get('wave126-isolated')!.wordPattern, 'isolated');
      // The global default is untouched.
      expect(defaultLanguageConfigurations.get('wave126-isolated'), isNull);

      config.dispose();
      expect(isolated.get('wave126-isolated'), isNull);
    });
  });

  group('JSON-like language-configuration.json parsing', () {
    test('fromJson parses the VS Code JSON shape', () {
      final Map<String, Object?> json = (jsonDecode(
        _dartLikeJson,
      ) as Map<Object?, Object?>).cast<String, Object?>();
      final MonacoLanguageConfiguration parsed =
          MonacoLanguageConfiguration.fromJson(json);

      expect(parsed.comments!.lineComment, '//');
      expect(parsed.comments!.blockComment!.start, '/*');
      expect(parsed.comments!.blockComment!.end, '*/');
      expect(_opens(parsed.brackets!), <String>['{', '[', '(']);
      expect(_closes(parsed.brackets!), <String>['}', ']', ')']);

      expect(parsed.autoClosingPairs, hasLength(3));
      expect(parsed.autoClosingPairs![0].open, '{');
      expect(parsed.autoClosingPairs![0].close, '}');
      expect(parsed.autoClosingPairs![0].notIn, isNull);
      expect(parsed.autoClosingPairs![1].notIn, <String>['string', 'comment']);
      expect(parsed.autoClosingPairs![1].beforeText, isNull);
      expect(parsed.autoClosingPairs![2].open, '/**');
      expect(parsed.autoClosingPairs![2].close, ' */');
      expect(parsed.autoClosingPairs![2].notIn, <String>['string']);
      expect(parsed.autoClosingPairs![2].beforeText, r'^\s*$');

      // Surrounding pairs in the config use the legacy `[open, close]` tuples;
      // the adapter normalises them to CharacterPairs.
      expect(_opens(parsed.surroundingPairs!), <String>['{', '<']);
      expect(_closes(parsed.surroundingPairs!), <String>['}', '>']);

      // `{pattern, flags}` objects keep their source and flags on every regex
      // field (wave158). This fixture uses `flags: ""` for wordPattern and
      // plain strings elsewhere, so all flag strings default to `''`; the
      // dedicated flag tests cover non-empty flags.
      expect(parsed.wordPattern, '[a-zA-Z_][a-zA-Z0-9_]*');
      expect(parsed.indentationRules!.increaseIndentPattern, r'^.*\{$');
      expect(parsed.indentationRules!.decreaseIndentPattern, r'^\s*\}');
      expect(parsed.indentationRules!.indentNextLinePattern, '=>\$');
      expect(parsed.indentationRules!.unIndentedLinePattern, r'^\s*\*');

      expect(parsed.onEnterRules, hasLength(2));
      expect(parsed.onEnterRules![0].beforeText, r'^\s*/\*\*$');
      expect(parsed.onEnterRules![0].afterText, r'^(?!\s*$)');
      expect(parsed.onEnterRules![0].previousLineText, '^class ');
      expect(
        parsed.onEnterRules![0].action.indentAction,
        MonacoIndentAction.indentOutdent,
      );
      expect(parsed.onEnterRules![0].action.appendText, ' * ');
      expect(parsed.onEnterRules![0].action.removeText, 1);
      expect(parsed.onEnterRules![1].beforeText, r'^\s*//');
      expect(parsed.onEnterRules![1].afterText, isNull);
      expect(
        parsed.onEnterRules![1].action.indentAction,
        MonacoIndentAction.none,
      );
      expect(parsed.onEnterRules![1].action.appendText, '// ');
      expect(parsed.onEnterRules![1].action.removeText, isNull);

      expect(parsed.folding!.offSide, isTrue);
      // Plain-string markers have no `flags`; the default JS flag string is
      // empty (non-stateful, case-sensitive).
      expect(parsed.folding!.markers!.start, '^#region');
      expect(parsed.folding!.markers!.end, '^#endregion');
      expect(parsed.folding!.markers!.startFlags, '');
      expect(parsed.folding!.markers!.endFlags, '');
      expect(parsed.autoCloseBefore, r';:.,=}])> ');

      // `colorizedBracketPairs` and the deprecated
      // `__electricCharacterSupport` are parsed too and do not fail
      // parsing; the docComment pair lands in the effective auto-closing
      // pairs (`characterPair.ts:27-31`).
      final LanguageConfiguration port = parsed.toLanguageConfiguration();
      expect(port.comments!.lineComment, '//');
      expect(port.onEnterRules[0].afterPattern, r'^\s*/\*\*$');
      expect(port.onEnterRules[0].beforePattern, r'^(?!\s*$)');
      expect(port.autoCloseBefore, r';:.,=}])> ');
      expect(port.colorizedBracketPairs, isNotEmpty);
      expect(port.electricCharacterSupport?.docComment?.open, '/**');
      expect(port.electricCharacterSupport?.docComment?.close, isNull);
      expect(
        port.effectiveAutoClosingPairs.last.open,
        '/**',
      );
      expect(port.effectiveAutoClosingPairs.last.close, '');
    });

    test('fromJson preserves folding marker regex flags for the scanner', () {
      final MonacoLanguageConfiguration parsed =
          MonacoLanguageConfiguration.fromJson(<String, Object?>{
            'folding': <String, Object?>{
              'markers': <String, Object?>{
                'start': <String, Object?>{
                  'pattern': r'^\s*#region\b',
                  'flags': 'gi',
                },
                'end': <String, Object?>{
                  'pattern': r'^\s*#endregion\b',
                  'flags': 'g',
                },
              },
            },
          });
      final FoldingMarkers markers = parsed.folding!.markers!;
      expect(markers.start, r'^\s*#region\b');
      expect(markers.end, r'^\s*#endregion\b');
      expect(markers.startFlags, 'gi');
      expect(markers.endFlags, 'g');
      expect(markers.hasSameFlags, isFalse);

      final LanguageConfiguration port = parsed.toLanguageConfiguration();
      expect(port.foldingRules!.markers!.startFlags, 'gi');
      expect(port.foldingRules!.markers!.endFlags, 'g');
      // The scanner reads the flags (upstream `Markers with stateful flags`
      // fixture): `#REGION` opens a region because `start` has `i`.
      expect(
        computeIndentRangesFromLines(
          const <String>['#REGION', 'content', '#endregion'],
          tabSize: 4,
          foldingRules: port.foldingRules,
        ).map((MonacoFoldingRange r) => (r.startLine, r.endLine)),
        <(int, int)>[(1, 3)],
      );

      // The negative upstream fixture: an `i` flag on the end marker only
      // does not make the lower-case `#endregion` opener match.
      final MonacoLanguageConfiguration endOnly =
          MonacoLanguageConfiguration.fromJson(<String, Object?>{
            'folding': <String, Object?>{
              'markers': <String, Object?>{
                'start': <String, Object?>{'pattern': r'#region', 'flags': 'g'},
                'end': <String, Object?>{
                  'pattern': r'#endregion',
                  'flags': 'gi',
                },
              },
            },
          });
      expect(
        computeIndentRangesFromLines(
          const <String>['#REGION', 'content', '#ENDREGION'],
          tabSize: 4,
          foldingRules: endOnly.folding,
        ),
        isEmpty,
      );

      // A JSON `flags` value must be a string, like upstream's schema.
      expect(
        () => MonacoLanguageConfiguration.fromJson(<String, Object?>{
          'folding': <String, Object?>{
            'markers': <String, Object?>{
              'start': <String, Object?>{'pattern': '^a', 'flags': 7},
              'end': '^b',
            },
          },
        }),
        throwsA(
          isA<FormatException>().having(
            (FormatException error) => error.message,
            'message',
            contains('folding.markers.start.flags'),
          ),
        ),
      );
    });

    test('a raw JSON map can be passed straight to the API', () async {
      // `html` is built-in metadata without a port default configuration.
      expect(defaultLanguageConfigurations.get('html'), isNull);
      final Map<String, Object?> json = (jsonDecode(
        _dartLikeJson,
      ) as Map<Object?, Object?>).cast<String, Object?>();
      final MonacoSubscription registration = configure('html', json);

      final LanguageConfiguration stored = defaultLanguageConfigurations.get(
        'html',
      )!;
      expect(stored.comments!.lineComment, '//');
      expect(_opens(stored.brackets), <String>['{', '[', '(']);
      expect(stored.autoClosingPairs[1].notIn, <String>['string', 'comment']);
      expect(stored.wordPattern, '[a-zA-Z_][a-zA-Z0-9_]*');
      expect(stored.onEnterRules[0].action, OnEnterAction.indentOutdent);
      expect(stored.foldingRules!.offSide, isTrue);

      registration.dispose();
      expect(defaultLanguageConfigurations.get('html'), isNull);
    });

    test('accepts runtime enum values for onEnter actions', () {
      final MonacoLanguageConfiguration parsed =
          MonacoLanguageConfiguration.fromJson(<String, Object?>{
            'onEnterRules': <Object?>[
              <String, Object?>{
                'beforeText': 'a',
                'action': <String, Object?>{'indentAction': 2},
              },
              <String, Object?>{
                'beforeText': 'b',
                'action': <String, Object?>{
                  'indentAction': 3,
                  'appendText': 'x',
                  'removeText': 4,
                },
              },
              <String, Object?>{
                'beforeText': 'c',
                'action': <String, Object?>{'indentAction': 0},
              },
              <String, Object?>{
                'beforeText': 'd',
                'action': <String, Object?>{'indentAction': 1},
              },
            ],
          });
      expect(
        parsed.onEnterRules!
            .map((MonacoOnEnterRule rule) => rule.action.indentAction)
            .toList(),
        <MonacoIndentAction>[
          MonacoIndentAction.indentOutdent,
          MonacoIndentAction.outdent,
          MonacoIndentAction.none,
          MonacoIndentAction.indent,
        ],
      );
      expect(parsed.onEnterRules![1].action.appendText, 'x');
      expect(parsed.onEnterRules![1].action.removeText, 4);
    });

    test('explicit empty JSON lists stay defined (override lower entries)', () {
      final MonacoLanguageConfiguration parsed =
          MonacoLanguageConfiguration.fromJson(<String, Object?>{
            'brackets': <Object?>[],
            'autoClosingPairs': <Object?>[],
            'surroundingPairs': <Object?>[],
            'onEnterRules': <Object?>[],
            'comments': <String, Object?>{},
          });
      expect(parsed.brackets, isEmpty);
      expect(parsed.autoClosingPairs, isEmpty);
      expect(parsed.surroundingPairs, isEmpty);
      expect(parsed.onEnterRules, isEmpty);
      // No valid comment field in the JSON object -> no comments override,
      // like upstream `_extractValidCommentRule` returning undefined.
      expect(parsed.comments, isNull);
      expect(parsed.indentationRules, isNull);
      expect(parsed.folding, isNull);
      expect(parsed.wordPattern, isNull);

      final LanguageConfiguration port = parsed.toLanguageConfiguration();
      expect(port.brackets, isEmpty);
      expect(port.autoClosingPairs, isEmpty);
      expect(port.effectiveAutoClosingPairs, isEmpty);
      expect(port.surroundingPairs, isEmpty);
      expect(port.effectiveSurroundingPairs, isEmpty);
      expect(port.onEnterRules, isEmpty);
    });
  });

  group('invalid configuration handling', () {
    test('malformed JSON-like values throw path-named FormatException', () {
      void expectFormat(Map<Object?, Object?> json, String pathFragment) {
        expect(
          () => MonacoLanguageConfiguration.fromJson(json),
          throwsA(
            isA<FormatException>().having(
              (FormatException error) => error.message,
              'message',
              contains(pathFragment),
            ),
          ),
        );
      }

      expectFormat(<String, Object?>{'brackets': 'nope'}, 'brackets');
      expectFormat(<String, Object?>{
        'brackets': <Object?>[
          <Object?>['(', 1],
        ],
      }, 'brackets[0][1]');
      expectFormat(<String, Object?>{
        'brackets': <Object?>[
          <Object?>['('],
        ],
      }, 'brackets[0]');
      expectFormat(<String, Object?>{'comments': 'nope'}, 'comments');
      expectFormat(<String, Object?>{
        'comments': <String, Object?>{'lineComment': 42},
      }, 'comments.lineComment');
      expectFormat(<String, Object?>{
        'comments': <String, Object?>{
          'lineComment': <String, Object?>{'noIndent': 'yes'},
        },
      }, 'comments.lineComment.comment');
      expectFormat(<String, Object?>{
        'comments': <String, Object?>{
          'lineComment': <String, Object?>{'comment': '//', 'noIndent': 'yes'},
        },
      }, 'comments.lineComment.noIndent');
      expectFormat(<String, Object?>{
        'comments': <String, Object?>{
          'blockComment': <Object?>['/*'],
        },
      }, 'comments.blockComment');
      expectFormat(<String, Object?>{
        'autoClosingPairs': <Object?>[
          <String, Object?>{'open': '{'},
        ],
      }, 'autoClosingPairs[0].close');
      expectFormat(<String, Object?>{
        'autoClosingPairs': <Object?>[
          <String, Object?>{'open': '{', 'close': '}', 'notIn': 'string'},
        ],
      }, 'autoClosingPairs[0].notIn');
      expectFormat(<String, Object?>{
        'surroundingPairs': <Object?>[
          <Object?>['<'],
        ],
      }, 'surroundingPairs[0]');
      expectFormat(<String, Object?>{'wordPattern': 12}, 'wordPattern');
      expectFormat(<String, Object?>{
        'wordPattern': <String, Object?>{'pattern': 12},
      }, 'wordPattern.pattern');
      expectFormat(<String, Object?>{
        'indentationRules': <String, Object?>{'increaseIndentPattern': '^x'},
      }, 'indentationRules.decreaseIndentPattern');
      expectFormat(<String, Object?>{
        'onEnterRules': <Object?>[
          <String, Object?>{'beforeText': 'x'},
        ],
      }, 'onEnterRules[0].action');
      expectFormat(<String, Object?>{
        'onEnterRules': <Object?>[
          <String, Object?>{
            'beforeText': 'x',
            'action': <String, Object?>{'indent': 'bogus'},
          },
        ],
      }, 'onEnterRules[0].action.indent');
      expectFormat(<String, Object?>{
        'onEnterRules': <Object?>[
          <String, Object?>{
            'beforeText': 'x',
            'action': <String, Object?>{'indentAction': 9},
          },
        ],
      }, 'onEnterRules[0].action.indentAction');
      expectFormat(<String, Object?>{
        'onEnterRules': <Object?>[
          <String, Object?>{
            'beforeText': 'x',
            'action': <String, Object?>{'indent': 'none', 'removeText': '2'},
          },
        ],
      }, 'onEnterRules[0].action.removeText');
      expectFormat(<String, Object?>{
        'folding': <String, Object?>{'offSide': 'yes'},
      }, 'folding.offSide');
      expectFormat(<String, Object?>{
        'folding': <String, Object?>{
          'markers': <String, Object?>{'start': '^a'},
        },
      }, 'folding.markers.end');
      expectFormat(<String, Object?>{'autoCloseBefore': 5}, 'autoCloseBefore');
    });

    test('a malformed map does not touch or notify the registry', () {
      const String id = 'css';
      expect(defaultLanguageConfigurations.get(id), isNull);
      final MonacoSubscription valid = configure(
        id,
        const MonacoLanguageConfiguration(wordPattern: 'keep'),
      );
      int events = 0;
      final void Function() listener = defaultLanguageConfigurations
          .onDidChange((_) => events++);
      addTearDown(listener);

      expect(
        () => monaco.languages.setLanguageConfiguration(id, <String, Object?>{
          'brackets': 'nope',
        }),
        throwsFormatException,
      );
      expect(defaultLanguageConfigurations.get(id)!.wordPattern, 'keep');
      expect(events, 0);

      valid.dispose();
      expect(events, 1);
    });

    test('invalid regex sources are stored verbatim and consumers degrade', () {
      // Upstream's typed API receives `RegExp` objects, so invalid syntax can
      // only enter the port through its string-based config model. The
      // registration is accepted (upstream `register` does not validate the
      // configuration), while consumers treat a non-compiling pattern as a
      // non-match / no restriction instead of throwing.
      const String id = 'wave126-bad-regex';
      registerLanguage(id);
      configure(id, <String, Object?>{
        'wordPattern': '(',
        'indentationRules': <String, Object?>{
          'increaseIndentPattern': '[',
          'decreaseIndentPattern': ')',
        },
      });
      final LanguageConfiguration stored = defaultLanguageConfigurations.get(
        id,
      )!;
      expect(stored.wordPattern, '(');
      expect(stored.indentationRules!.increaseIndentPattern, '[');
      expect(compileLinkedEditingWordPattern(stored.wordPattern), isNull);

      // The controller's pattern matcher catches the FormatException and
      // reports "no match"; pressing Enter on `{` must not throw.
      final MonacoEditorController controller = monaco.createEditor(
        text: '{',
        languageId: id,
      );
      addTearDown(controller.dispose);
      expect(controller.languageConfiguration!.indentationRules, isNotNull);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      // Pressing Enter runs the indentation rules; an invalid
      // `increaseIndentPattern` is treated as a non-match (no exception).
      expect(
        () => controller.applyTextInput(
          '{\n',
          selectionAnchorOffset: 2,
          selectionExtentOffset: 2,
        ),
        returnsNormally,
      );
    });
  });

  group('controller, linked editing and smart select integration', () {
    test('a live controller sees registration, replacement and disposal', () async {
      const String id = 'wave126-controller';
      registerLanguage(id);
      final MonacoEditorController controller = monaco.createEditor(
        text: '«foo-bar»',
        languageId: id,
        options: MonacoEditorOptions(
          extraOptions: <String, Object?>{'linkedEditing': true},
        ),
      );
      addTearDown(controller.dispose);
      expect(controller.languageId, id);
      expect(controller.languageConfiguration, isNull);
      expect(
        controller.languageConfigurationRegistry,
        same(defaultLanguageConfigurations),
      );

      int changes = 0;
      controller.addLanguageConfigurationChangeListener(() => changes++);

      final MonacoSubscription first = configure(
        id,
        const MonacoLanguageConfiguration(
          wordPattern: r'[a-z]+-[a-z]+',
          brackets: <CharacterPair>[CharacterPair('«', '»')],
          comments: CommentRule(lineComment: '//'),
        ),
      );
      expect(changes, 1);
      expect(controller.languageConfiguration!.wordPattern, r'[a-z]+-[a-z]+');
      expect(_opens(controller.languageConfiguration!.brackets), <String>['«']);
      expect(controller.languageConfiguration!.comments!.lineComment, '//');

      // Smart select reads both the language's wordPattern and its brackets:
      // the custom pattern makes `foo-bar` one word (`[1,2 -> 1,9]`, where the
      // default `[a-zA-Z]+` word would stop at `foo`), and the custom `«»`
      // brackets produce the bracket range `[1,1 -> 1,10]`.
      final List<List<Range>> chains = await controller
          .executeSelectionRangeProvider(const <Position>[Position(1, 4)]);
      final List<String> rangeStrings = <String>[
        for (final Range range in chains.single) range.toString(),
      ];
      expect(rangeStrings, contains('[1,2 -> 1,9]'));
      expect(rangeStrings, contains('[1,1 -> 1,10]'));

      // Linked editing: the provider returns a range without its own
      // wordPattern, so the session validates against the language
      // configuration registered through `monaco.languages`.
      controller.linkedEditingRangeService.registry.register(
        selector: const LanguageSelector.language(id),
        provider: _RangeProvider(<Range>[Range(1, 2, 1, 9)]),
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 4)),
      ]);
      await controller.linkedEditing.settled;
      expect(controller.linkedEditingInputVisible, isTrue);
      expect(controller.linkedEditing.wordPattern?.pattern, r'[a-z]+-[a-z]+');
      expect(controller.linkedEditingRanges, <Range>[Range(1, 2, 1, 9)]);

      // A later standalone registration (same upstream priority 100) wins.
      // The configuration-change listener refreshes the cached language word
      // pattern (`languageWordPattern`); the active session keeps its
      // `_currentWordPattern` until the next provider result (upstream
      // `linkedEditing.ts:140-144,335`), which `startLinkedEditing` triggers.
      final MonacoSubscription second = configure(
        id,
        const MonacoLanguageConfiguration(wordPattern: r'[a-z]+'),
      );
      expect(changes, 2);
      expect(controller.languageConfiguration!.wordPattern, r'[a-z]+');
      // Fields the second registration leaves undeclared still come from the
      // first one.
      expect(_opens(controller.languageConfiguration!.brackets), <String>['«']);
      expect(controller.linkedEditing.languageWordPattern?.pattern, r'[a-z]+');
      await controller.startLinkedEditing();
      expect(controller.linkedEditing.wordPattern?.pattern, r'[a-z]+');
      expect(controller.linkedEditingInputVisible, isTrue);

      // Disposing the replacement reveals the first registration again.
      second.dispose();
      expect(changes, 3);
      expect(controller.languageConfiguration!.wordPattern, r'[a-z]+-[a-z]+');
      expect(
        controller.linkedEditing.languageWordPattern?.pattern,
        r'[a-z]+-[a-z]+',
      );
      await controller.startLinkedEditing();
      expect(controller.linkedEditing.wordPattern?.pattern, r'[a-z]+-[a-z]+');

      // Disposing the last registration removes the configuration; smart
      // select falls back to the default word definition and brackets again.
      first.dispose();
      expect(changes, 4);
      expect(controller.languageConfiguration, isNull);
    });

    test('configuration set before createEditor is inherited', () {
      const String id = 'wave126-before-create';
      registerLanguage(id);
      configure(
        id,
        const MonacoLanguageConfiguration(
          wordPattern: r'[0-9]+',
          brackets: <CharacterPair>[CharacterPair('(', ')')],
        ),
      );
      final MonacoEditorController controller = monaco.createEditor(
        text: '(abc)',
        languageId: id,
      );
      addTearDown(controller.dispose);
      expect(controller.languageConfiguration!.wordPattern, r'[0-9]+');
      expect(_opens(controller.languageConfiguration!.brackets), <String>['(']);
    });
  });

  group('MonacoEditorOptions linked editing default', () {
    test('a controller without the linkedEditing option still reads the '
        'language configuration', () async {
      // The language-configuration listener is installed whenever the
      // session exists; a disabled option must not prevent the configuration
      // from being observable through the controller getter.
      const String id = 'wave126-option-off';
      registerLanguage(id);
      final MonacoEditorController controller = monaco.createEditor(
        text: 'foo-bar',
        languageId: id,
        options: MonacoEditorOptions(
          extraOptions: <String, Object?>{'linkedEditing': false},
        ),
      );
      addTearDown(controller.dispose);

      configure(
        id,
        const MonacoLanguageConfiguration(wordPattern: r'[a-z]+-[a-z]+'),
      );
      expect(controller.languageConfiguration!.wordPattern, r'[a-z]+-[a-z]+');
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.linkedEditing.settled;
      // Option off and no explicit action: no session is created.
      expect(controller.linkedEditingInputVisible, isFalse);
    });
  });
}
