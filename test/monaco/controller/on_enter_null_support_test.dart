// Upstream sources:
//  * `src/vs/editor/common/languages/languageConfigurationRegistry.ts`
//    - `ResolvedLanguageConfiguration` constructor `:367-378` (`_onEnterSupport`)
//    - `ResolvedLanguageConfiguration.onEnter` `:422-434` (returns `null`)
//    - `computeConfig` `:125-145` (unregistered / null language gets `{}`)
//    - `validateBracketPairs` `:166-176` (default `editor.language.brackets`
//      `null` -> `undefined`, `editorConfigurationSchema.ts:161-163`)
//  * `src/vs/editor/common/languages/supports/onEnter.ts:28-34,82-106`
//    (`opts.brackets = opts.brackets || [...]` — JS `[]` is truthy)
//  * `src/vs/editor/common/languages/enterAction.ts:31-34`
//    (`if (!enterResult) return null;`)
//  * `src/vs/editor/common/languages/autoIndent.ts:234-236,256-258,309-316`
//    (`getGoodIndentForLine` / `getIndentForEnter` use `onEnter` /
//    `indentRulesSupport`)
//  * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:590-666`
//    (`EnterOperation._enter` fallback to leading whitespace when `r` is null).
//
// Ported upstream tests:
//  * `src/vs/editor/test/browser/controller/cursor.test.ts:3891-3911`
//    `'onEnter works if there are no indentation rules'`
//  * `src/vs/editor/test/browser/controller/cursor.test.ts:3913-3929`
//    `'onEnter works if there are no indentation rules 2'`
//    (both use `createTextModel` default `languageId` = `PLAINTEXT_LANGUAGE_ID`,
//    `src/vs/editor/test/common/testTextModel.ts:79,89`, where no language
//    configuration is registered so `underlyingConfig` is `{}`).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/move_lines_indent.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection _caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

MoveLinesIndentSupport _support(
  LanguageConfiguration? configuration, {
  MonacoAutoIndent autoIndent = MonacoAutoIndent.full,
  List<String> lines = const <String>[''],
}) {
  return MoveLinesIndentSupport(
    configuration: configuration,
    autoIndent: autoIndent,
    tabSize: 4,
    insertSpaces: true,
    lineCount: lines.length,
    lineContent: (int lineNumber) => lines[lineNumber - 1],
  );
}

void main() {
  group('LanguageConfiguration / ResolvedLanguageConfiguration `_onEnterSupport` '
      'truthiness gate (languageConfigurationRegistry.ts:373-378)', () {
    test('undeclared, `{}` and comments-only configurations have null support', () {
      const List<LanguageConfiguration> configs = <LanguageConfiguration>[
        LanguageConfiguration(),
        LanguageConfiguration(
          comments: CommentRule(
            lineComment: '//',
            blockComment: BlockCommentConfig(start: '/*', end: '*/'),
          ),
        ),
        // `autoClosingPairs` is NOT one of the three `_onEnterSupport` inputs.
        LanguageConfiguration(
          autoClosingPairs: <CharacterPair>[CharacterPair('{', '}')],
        ),
        LanguageConfiguration(wordPattern: r'[a-z]+', autoCloseBefore: ';'),
      ];
      for (final LanguageConfiguration config in configs) {
        expect(config.hasOnEnterSupportSource, isFalse);
        expect(
          ResolvedLanguageConfiguration('lang', config).hasOnEnterSupport,
          isFalse,
        );
      }
    });

    test('JS truthiness: explicit `brackets: []` and `onEnterRules: []` are truthy '
        'while `null` is not', () {
      expect(
        const LanguageConfiguration(brackets: <CharacterPair>[])
            .hasOnEnterSupportSource,
        isTrue,
      );
      expect(
        const LanguageConfiguration(onEnterRules: <OnEnterRule>[])
            .hasOnEnterSupportSource,
        isTrue,
      );
      expect(
        const LanguageConfiguration(
          indentationRules: IndentationRules(
            increaseIndentPattern: '^a',
            decreaseIndentPattern: '^b',
          ),
        ).hasOnEnterSupportSource,
        isTrue,
      );
      expect(
        const LanguageConfiguration(
          brackets: <CharacterPair>[CharacterPair('(', ')')],
        ).hasOnEnterSupportSource,
        isTrue,
      );
      expect(
        const LanguageConfiguration(
          onEnterRules: <OnEnterRule>[
            OnEnterRule(
              afterPattern: 'a',
              beforePattern: '',
              action: OnEnterAction.none,
            ),
          ],
        ).hasOnEnterSupportSource,
        isTrue,
      );
    });

    test('LanguageConfigurationService.getLanguageConfiguration resolves an '
        'unregistered language to empty `{}` with null `_onEnterSupport`', () {
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: LanguageConfigurationRegistry(),
        isRegisteredLanguageId: (String id) => id != 'unknownLang',
      );
      addTearDown(service.dispose);
      final ResolvedLanguageConfiguration unregistered = service
          .getLanguageConfiguration('unknownLang');
      expect(unregistered.underlyingConfig.declaredBrackets, isNull);
      expect(unregistered.hasOnEnterSupport, isFalse);

      // Plaintext registered with `{}` likewise resolves to `_onEnterSupport`
      // null (`computeConfig` `:137-143`).
      service.register('plaintext', const LanguageConfiguration());
      expect(
        service.getLanguageConfiguration('plaintext').hasOnEnterSupport,
        isFalse,
      );

      // Brackets override on a registered language sets `brackets` and makes
      // `_onEnterSupport` non-null (`computeConfig` `:140-142,150-164`).
      service.setBracketsOverride('plaintext', <CharacterPair>[
        const CharacterPair('(', ')'),
      ]);
      expect(
        service.getLanguageConfiguration('plaintext').hasOnEnterSupport,
        isTrue,
      );
    });
  });

  group('MoveLinesIndentSupport.resolvedOnEnter '
      '(ResolvedLanguageConfiguration.onEnter :422-434)', () {
    test('returns null for configuration == null, `{}` and comments-only even '
        'between brackets', () {
      final List<LanguageConfiguration?> configs = <LanguageConfiguration?>[
        null,
        const LanguageConfiguration(),
        const LanguageConfiguration(comments: CommentRule(lineComment: '//')),
      ];
      for (final LanguageConfiguration? config in configs) {
        final MoveLinesIndentSupport support = _support(config);
        expect(
          support.resolvedOnEnter(
            previousLineText: '',
            beforeEnterText: 'if (',
            afterEnterText: ')',
          ),
          isNull,
        );
        // Direct `OnEnterSupport` probe stays the ungated class method, which
        // falls back to default brackets when `brackets` is undeclared.
        expect(
          support
              .onEnterSupport(
                previousLineText: '',
                beforeEnterText: 'if (',
                afterEnterText: ')',
              )
              ?.action,
          OnEnterAction.indentOutdent,
        );
      }
    });

    test('`brackets: []` constructs `_onEnterSupport` with empty `_brackets` '
        '(`onEnter.ts:28-34` truthy `[]`), so no bracket indent fires', () {
      final MoveLinesIndentSupport support = _support(
        const LanguageConfiguration(brackets: <CharacterPair>[]),
        autoIndent: MonacoAutoIndent.advanced,
      );
      expect(
        support.resolvedOnEnter(
          previousLineText: '',
          beforeEnterText: 'foo(',
          afterEnterText: ')',
        ),
        isNull,
      );
    });

    test('`onEnterRules: []` constructs `_onEnterSupport` and undeclared '
        'brackets still get `OnEnterSupport` default pairs', () {
      final MoveLinesIndentSupport support = _support(
        const LanguageConfiguration(onEnterRules: <OnEnterRule>[]),
        autoIndent: MonacoAutoIndent.brackets,
      );
      final ({OnEnterAction action, String? appendText, int? removeText})? r =
          support.resolvedOnEnter(
            previousLineText: '',
            beforeEnterText: '(',
            afterEnterText: ')',
          );
      expect(r?.action, OnEnterAction.indentOutdent);
      // Below `Brackets` threshold the bracket branches stay off.
      final MoveLinesIndentSupport keepSupport = _support(
        const LanguageConfiguration(onEnterRules: <OnEnterRule>[]),
        autoIndent: MonacoAutoIndent.keep,
      );
      expect(
        keepSupport.resolvedOnEnter(
          previousLineText: '',
          beforeEnterText: '(',
          afterEnterText: ')',
        ),
        isNull,
      );
    });

    test('only `onEnterRules` configured: matching rule fires and undeclared '
        'brackets still default inside `OnEnterSupport`', () {
      const LanguageConfiguration config = LanguageConfiguration(
        onEnterRules: <OnEnterRule>[
          OnEnterRule(
            afterPattern: r'^foo$',
            beforePattern: r'^$',
            action: OnEnterAction.outdent,
            appendText: '> ',
          ),
        ],
      );
      final MoveLinesIndentSupport support = _support(config);
      final ({OnEnterAction action, String? appendText, int? removeText})?
      rule = support.resolvedOnEnter(
        previousLineText: '',
        beforeEnterText: 'foo',
        afterEnterText: '',
      );
      expect(rule?.action, OnEnterAction.outdent);
      expect(rule?.appendText, '> ');
      expect(
        support
            .resolvedOnEnter(
              previousLineText: '',
              beforeEnterText: 'bar(',
              afterEnterText: '',
            )
            ?.action,
        OnEnterAction.indent,
      );
    });

    test(
      "`brackets: [('<', '>')]` only matches configured pairs, not `()`",
      () {
        final MoveLinesIndentSupport support = _support(
          const LanguageConfiguration(
            brackets: <CharacterPair>[CharacterPair('<', '>')],
          ),
        );
        expect(
          support
              .resolvedOnEnter(
                previousLineText: '',
                beforeEnterText: '<',
                afterEnterText: '>',
              )
              ?.action,
          OnEnterAction.indentOutdent,
        );
        expect(
          support.resolvedOnEnter(
            previousLineText: '',
            beforeEnterText: '(',
            afterEnterText: ')',
          ),
          isNull,
        );
      },
    );
  });

  group('EnterOperation._enter null-`onEnter` caller fallback '
      '(cursorTypeEditOperations.ts:598-666)', () {
    test(
      'upstream cursor.test.ts:3891 onEnter works if there are no indentation '
      'rules (plaintext)',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '<?\n\tif (true) {\n\t\techo \$hi;\n\t\techo \$bye;\n\t}\n?>',
          languageId: 'plaintext',
          options: MonacoEditorOptions(insertSpaces: false),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[_caret(5, 3)]);
        controller.executeCommand('editor.action.insertNewline');
        expect(
          controller.value,
          '<?\n\tif (true) {\n\t\techo \$hi;\n\t\techo \$bye;\n\t}\n\t\n?>',
        );
        expect(controller.model.getLineContent(6), '\t');
        expect(controller.primarySelection.getPosition(), const Position(6, 2));
      },
    );

    test('upstream cursor.test.ts:3913 onEnter works if there are no '
        'indentation rules 2 (plaintext)', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '\tif (5)\n\t\treturn 5;\n\t',
        languageId: 'plaintext',
        options: MonacoEditorOptions(insertSpaces: false),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[_caret(3, 2)]);
      controller.executeCommand('editor.action.insertNewline');
      expect(controller.value, '\tif (5)\n\t\treturn 5;\n\t\n\t');
      expect(controller.model.getLineContent(4), '\t');
      expect(controller.primarySelection.getPosition(), const Position(4, 2));
    });

    test('plaintext at advanced/full/brackets does NOT apply default bracket '
        'indent or indentOutdent', () {
      for (final MonacoAutoIndent level in <MonacoAutoIndent>[
        MonacoAutoIndent.brackets,
        MonacoAutoIndent.advanced,
        MonacoAutoIndent.full,
      ]) {
        final MonacoEditorController afterBrace = MonacoEditorController(
          text: 'if (x) {',
          languageId: 'plaintext',
          options: MonacoEditorOptions(autoIndent: level),
        );
        afterBrace.setSelections(<Selection>[_caret(1, 9)]);
        afterBrace.executeCommand('editor.action.insertNewline');
        expect(afterBrace.value, 'if (x) {\n', reason: 'after brace at $level');
        expect(
          afterBrace.primarySelection.getPosition(),
          const Position(2, 1),
          reason: 'cursor after brace at $level',
        );
        afterBrace.dispose();

        final MonacoEditorController inParens = MonacoEditorController(
          text: '()',
          languageId: 'plaintext',
          options: MonacoEditorOptions(autoIndent: level),
        );
        inParens.setSelections(<Selection>[_caret(1, 2)]);
        inParens.executeCommand('editor.action.insertNewline');
        expect(inParens.value, '(\n)', reason: 'inside parens at $level');
        expect(inParens.model.getLineCount(), 2);
        expect(inParens.primarySelection.getPosition(), const Position(2, 1));
        inParens.dispose();
      }
    });

    test('plaintext `(` + `)` split uses plain newline + leading indent, not '
        'indentOutdent (unregistered and `{}` configs)', () {
      for (final bool registered in <bool>[false, true]) {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry();
        if (registered) {
          registry.register('plainEmpty', const LanguageConfiguration());
        }
        final String languageId = registered
            ? 'plainEmpty'
            : 'unregisteredLang';
        final MonacoEditorController controller = MonacoEditorController(
          text: '  ()',
          languageId: languageId,
          languageConfigurations: registry,
          options: MonacoEditorOptions(autoIndent: MonacoAutoIndent.full),
        );
        controller.setSelections(<Selection>[_caret(1, 4)]);
        controller.executeCommand('editor.action.insertNewline');
        expect(
          controller.value,
          '  (\n  )',
          reason: 'registered=$registered should keep plain indent',
        );
        expect(controller.primarySelection.getPosition(), const Position(2, 3));
        controller.dispose();
      }
    });

    test('comments-only language keeps plain newline + leading whitespace and '
        'never bracket-indents at full', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'commentOnly',
            const LanguageConfiguration(
              comments: CommentRule(lineComment: '//'),
            ),
          );
      final MonacoEditorController controller = MonacoEditorController(
        text: '    {',
        languageId: 'commentOnly',
        languageConfigurations: registry,
        options: MonacoEditorOptions(autoIndent: MonacoAutoIndent.full),
      );
      addTearDown(controller.dispose);
      expect(controller.languageConfiguration?.comments?.lineComment, '//');
      controller.setSelections(<Selection>[_caret(1, 6)]);
      controller.executeCommand('editor.action.insertNewline');
      expect(controller.value, '    {\n    ');
      expect(controller.primarySelection.getPosition(), const Position(2, 5));
    });

    test(
      'fallback indentation is leading whitespace clamped at caret '
      '(cursorTypeEditOperations.ts:626 `substring(0, startColumn - 1)`)',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '    abc',
          languageId: 'plaintext',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[_caret(1, 3)]);
        controller.executeCommand('editor.action.insertNewline');
        expect(controller.model.getLineContent(1), '  ');
        expect(controller.model.getLineContent(2), '    abc');
        expect(controller.primarySelection.getPosition(), const Position(2, 3));
      },
    );

    test('autoIndent none still inserts bare newline for plaintext', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '    foo',
        languageId: 'plaintext',
        options: MonacoEditorOptions(autoIndent: MonacoAutoIndent.none),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[_caret(1, 8)]);
      controller.executeCommand('editor.action.insertNewline');
      expect(controller.value, '    foo\n');
    });

    test(
      'explicit `brackets: []` keeps `_onEnterSupport` non-null but does not '
      'apply default brackets in Enter',
      () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry()..register(
              'emptyBrackets',
              const LanguageConfiguration(brackets: <CharacterPair>[]),
            );
        final MonacoEditorController controller = MonacoEditorController(
          text: '  ()',
          languageId: 'emptyBrackets',
          languageConfigurations: registry,
          options: MonacoEditorOptions(autoIndent: MonacoAutoIndent.full),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[_caret(1, 4)]);
        controller.executeCommand('editor.action.insertNewline');
        expect(controller.value, '  (\n  )');
      },
    );

    test('non-empty `brackets` on language still applies bracket Enter actions '
        '(gate does not suppress real support)', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'angleLang',
            const LanguageConfiguration(
              brackets: <CharacterPair>[CharacterPair('<', '>')],
            ),
          );
      final MonacoEditorController controller = MonacoEditorController(
        text: '<>',
        languageId: 'angleLang',
        languageConfigurations: registry,
        options: MonacoEditorOptions(autoIndent: MonacoAutoIndent.full),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[_caret(1, 2)]);
      controller.executeCommand('editor.action.insertNewline');
      expect(controller.model.getLineCount(), 3);
      expect(controller.model.getLineContent(1), '<');
      expect(controller.model.getLineContent(2), '    ');
      expect(controller.model.getLineContent(3), '>');
    });

    test(
      'multi-cursor Enter on plaintext applies plain fallback per cursor',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '  {\n\t(  )',
          languageId: 'plaintext',
          options: MonacoEditorOptions(insertSpaces: false),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[_caret(1, 4), _caret(2, 3)]);
        controller.executeCommand('editor.action.insertNewline');
        expect(controller.value, '  {\n  \n\t(\n\t  )');
        expect(controller.model.getLineContent(2), '  ');
        expect(controller.model.getLineContent(3), '\t(');
        expect(controller.model.getLineContent(4), '\t  )');
      },
    );
  });
}
