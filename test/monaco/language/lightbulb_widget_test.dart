// Upstream-derived tests for `contrib/codeAction/browser/lightBulbWidget.ts`.
//
// Reference (VS Code bfbf12b35b9):
//  * `computeLightBulbInfo` (`lightBulbWidget.ts:65-101`): five icon variants,
//    `autoRun` only for `allAIFixes && validActions.length === 1`, four title
//    variants;
//  * `ManagedCodeActionSet.hasAutoFix/hasAIFix/allAIFixes`
//    (`codeAction.ts:85-95`): `hasAutoFix` needs a preferred `quickfix` kind,
//    `hasAIFix` any `isAI`, `allAIFixes` every `isAI`;
//  * `LightBulbWidget.update` (`lightBulbWidget.ts:276-418`): placement and
//    gutter fallback rules;
//  * the `CodeAction` model field `isAI` (`common/languages.ts:1151`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/lightbulb_widget.dart';

CodeAction _action(
  String title, {
  String? kind,
  bool preferred = false,
  bool ai = false,
}) => CodeAction(title: title, kind: kind, isPreferred: preferred, isAI: ai);

void main() {
  group('CodeAction.isAI', () {
    test('defaults to false and survives the const constructor', () {
      const CodeAction plain = CodeAction(title: 'Plain');
      expect(plain.isAI, isFalse);
      const CodeAction ai = CodeAction(title: 'AI', isAI: true);
      expect(ai.isAI, isTrue);
    });

    test('non-AI actions sort before AI ones (ManagedCodeActionSet)', () {
      final CodeAction ai = _action('AI', kind: 'quickfix', ai: true);
      final CodeAction plain = _action('Plain', kind: 'quickfix');
      expect(compareCodeActions(ai, plain), greaterThan(0));
      expect(compareCodeActions(plain, ai), lessThan(0));
      // `isAI` is compared before diagnostics (codeAction.ts:53-65): an AI
      // action still sorts after a non-AI one that has a diagnostic.
      final CodeAction aiWithDiagnostics = CodeAction(
        title: 'AI with diagnostic',
        kind: 'quickfix',
        isAI: true,
        diagnostics: const <Object>[Object()],
      );
      final CodeAction plainWithDiagnostics = CodeAction(
        title: 'Plain with diagnostic',
        kind: 'quickfix',
        diagnostics: const <Object>[Object()],
      );
      expect(
        compareCodeActions(aiWithDiagnostics, plainWithDiagnostics),
        greaterThan(0),
      );
    });
  });

  group('codeActionSetInfoOf', () {
    test(
      'empty list: every() is vacuously true; computeLightBulbInfo guards it',
      () {
        final CodeActionSetInfo info = codeActionSetInfoOf(
          const <CodeAction>[],
        );
        expect(info.validActions, isEmpty);
        expect(info.hasAutoFix, isFalse);
        expect(info.hasAIFix, isFalse);
        // `ManagedCodeActionSet.allAIFixes` is `validActions.every(...)` and is
        // therefore true for an empty set; `computeLightBulbInfo` returns
        // undefined first because `validActions.length <= 0`.
        expect(info.allAIFixes, isTrue);
        expect(computeLightBulbInfo(const <CodeAction>[]), isNull);
      },
    );

    test('hasAutoFix requires quickfix kind AND isPreferred', () {
      expect(
        codeActionSetInfoOf(<CodeAction>[_action('a', kind: 'quickfix')])
            .hasAutoFix,
        isFalse,
      );
      expect(
        codeActionSetInfoOf(<CodeAction>[_action('a', preferred: true)])
            .hasAutoFix,
        isFalse,
      );
      expect(
        codeActionSetInfoOf(<CodeAction>[
          _action('a', kind: 'refactor', preferred: true),
        ]).hasAutoFix,
        isFalse,
      );
      expect(
        codeActionSetInfoOf(<CodeAction>[
          _action('a', kind: 'quickfix', preferred: true),
        ]).hasAutoFix,
        isTrue,
      );
      // `CodeActionKind.QuickFix.contains` accepts sub-kinds.
      expect(
        codeActionSetInfoOf(<CodeAction>[
          _action('a', kind: 'quickfix.myFix', preferred: true),
        ]).hasAutoFix,
        isTrue,
      );
      // `quickfix` must not match the unrelated `myquickfix`.
      expect(
        codeActionSetInfoOf(<CodeAction>[
          _action('a', kind: 'myquickfix', preferred: true),
        ]).hasAutoFix,
        isFalse,
      );
    });

    test('hasAIFix / allAIFixes across mixed lists', () {
      final CodeActionSetInfo mixed = codeActionSetInfoOf(<CodeAction>[
        _action('AI', ai: true),
        _action('Plain'),
      ]);
      expect(mixed.hasAIFix, isTrue);
      expect(mixed.allAIFixes, isFalse);
      final CodeActionSetInfo allAi = codeActionSetInfoOf(<CodeAction>[
        _action('AI 1', ai: true),
        _action('AI 2', ai: true),
      ]);
      expect(allAi.hasAIFix, isTrue);
      expect(allAi.allAIFixes, isTrue);
      final CodeActionSetInfo none = codeActionSetInfoOf(<CodeAction>[
        _action('Plain'),
      ]);
      expect(none.hasAIFix, isFalse);
      expect(none.allAIFixes, isFalse);
    });
  });

  group('computeLightBulbInfo', () {
    test('empty validActions -> undefined', () {
      expect(computeLightBulbInfo(const <CodeAction>[]), isNull);
    });

    test('plain actions -> lightBulb', () {
      final LightBulbInfo info = computeLightBulbInfo(<CodeAction>[
        _action('Do it', kind: 'quickfix'),
      ])!;
      expect(info.icon, LightBulbIcon.lightBulb);
      expect(info.autoRun, isFalse);
      expect(info.title, 'Show Code Actions');
      expect(info.isGutter, isFalse);
      expect(info.validActions.single.title, 'Do it');
    });

    test('hasAIFix without autofix -> lightbulbSparkle', () {
      final LightBulbInfo info = computeLightBulbInfo(<CodeAction>[
        _action('AI fix', kind: 'quickfix', ai: true),
        _action('Plain fix', kind: 'quickfix'),
      ])!;
      expect(info.icon, LightBulbIcon.lightbulbSparkle);
      expect(info.autoRun, isFalse);
      expect(info.title, 'Show Code Actions');
    });

    test('hasAutoFix without AI -> lightbulbAutofix', () {
      final LightBulbInfo info = computeLightBulbInfo(<CodeAction>[
        _action('Fix', kind: 'quickfix', preferred: true),
      ])!;
      expect(info.icon, LightBulbIcon.lightbulbAutofix);
      expect(info.autoRun, isFalse);
      expect(info.title, 'Show Code Actions');
    });

    test('hasAutoFix + hasAIFix -> lightbulbSparkleAutofix', () {
      final LightBulbInfo info = computeLightBulbInfo(<CodeAction>[
        _action('AI fix', kind: 'quickfix', preferred: true, ai: true),
        _action('Plain fix', kind: 'quickfix'),
      ])!;
      expect(info.icon, LightBulbIcon.lightbulbSparkleAutofix);
      expect(info.autoRun, isFalse);
    });

    test('allAIFixes with a single action -> sparkleFilled + autoRun', () {
      final LightBulbInfo info = computeLightBulbInfo(<CodeAction>[
        _action('Fix with AI', kind: 'quickfix', ai: true),
      ])!;
      expect(info.icon, LightBulbIcon.sparkleFilled);
      expect(info.autoRun, isTrue);
      expect(info.title, 'Run: Fix with AI');
    });

    test('allAIFixes with several actions -> sparkleFilled, no autoRun', () {
      final LightBulbInfo info = computeLightBulbInfo(<CodeAction>[
        _action('AI 1', kind: 'quickfix', ai: true),
        _action('AI 2', kind: 'quickfix', ai: true),
      ])!;
      expect(info.icon, LightBulbIcon.sparkleFilled);
      expect(info.autoRun, isFalse);
      expect(info.title, 'Show Code Actions');
    });

    test('forGutter shares the same five glyphs and sets isGutter', () {
      final List<LightBulbInfo> cases =
          <List<CodeAction>>[
                <CodeAction>[_action('plain')],
                <CodeAction>[_action('fix', kind: 'quickfix', preferred: true)],
                <CodeAction>[_action('ai', ai: true), _action('plain')],
                <CodeAction>[
                  _action('ai', kind: 'quickfix', preferred: true, ai: true),
                  _action('plain'),
                ],
                <CodeAction>[_action('ai', ai: true)],
              ]
              .map(
                (List<CodeAction> actions) =>
                    computeLightBulbInfo(actions, forGutter: true)!,
              )
              .toList();
      expect(cases.map((LightBulbInfo i) => i.icon).toList(), <LightBulbIcon>[
        LightBulbIcon.lightBulb,
        LightBulbIcon.lightbulbAutofix,
        LightBulbIcon.lightbulbSparkle,
        LightBulbIcon.lightbulbSparkleAutofix,
        LightBulbIcon.sparkleFilled,
      ]);
      expect(cases.every((LightBulbInfo i) => i.isGutter), isTrue);
      expect(cases.last.autoRun, isTrue);
    });

    group('titles', () {
      test('autoRun wins over keybinding labels', () {
        final LightBulbInfo info = computeLightBulbInfo(
          <CodeAction>[_action('Fix', kind: 'quickfix', ai: true)],
          preferredKbLabel: 'Ctrl+.',
          quickFixKbLabel: 'Alt+Shift+.',
        )!;
        expect(info.title, 'Run: Fix');
      });

      test('hasAutoFix + preferredKbLabel -> preferred quick fix title', () {
        final LightBulbInfo info = computeLightBulbInfo(
          <CodeAction>[
            _action('Fix', kind: 'quickfix', preferred: true),
            _action('Other'),
          ],
          preferredKbLabel: 'Alt+Shift+.',
          quickFixKbLabel: 'Ctrl+.',
        )!;
        expect(
          info.title,
          'Show Code Actions. Preferred Quick Fix Available (Alt+Shift+.)',
        );
      });

      test('hasAutoFix without preferredKbLabel -> plain title', () {
        final LightBulbInfo info = computeLightBulbInfo(<CodeAction>[
          _action('Fix', kind: 'quickfix', preferred: true),
        ], quickFixKbLabel: 'Ctrl+.')!;
        expect(info.title, 'Show Code Actions');
      });

      test('!hasAutoFix + quickFixKbLabel -> quick-fix title', () {
        final LightBulbInfo info = computeLightBulbInfo(<CodeAction>[
          _action('Fix', kind: 'quickfix'),
        ], quickFixKbLabel: 'Ctrl+.')!;
        expect(info.title, 'Show Code Actions (Ctrl+.)');
      });

      test('empty-string labels count as absent (upstream falsy)', () {
        final LightBulbInfo info = computeLightBulbInfo(
          <CodeAction>[_action('Fix', kind: 'quickfix')],
          preferredKbLabel: '',
          quickFixKbLabel: '',
        )!;
        expect(info.title, 'Show Code Actions');
      });
    });
  });

  group('computeCodeIndentLevel', () {
    test('spaces, tabs with tab stops, and all-whitespace -> -1', () {
      expect(computeCodeIndentLevel('    x', 4), 4);
      expect(computeCodeIndentLevel('\tx', 4), 4);
      expect(computeCodeIndentLevel(' \tx', 4), 4);
      expect(computeCodeIndentLevel('  \tx', 4), 4);
      expect(computeCodeIndentLevel('\t\tx', 4), 8);
      expect(computeCodeIndentLevel('   ', 4), -1);
      expect(computeCodeIndentLevel('', 4), -1);
      expect(computeCodeIndentLevel('x', 4), 0);
    });
  });

  group('computeCodeLightBulbPlacement (LightBulbWidget.update)', () {
    LightBulbUpdateContext ctx({
      int validActionCount = 1,
      bool selectionIsEmpty = true,
      bool hasTextFocus = true,
      bool lightbulbEnabled = true,
      bool modelAvailable = true,
      int cursorLine = 1,
      int cursorColumn = 1,
      int selectionStartLine = 1,
      List<String> lines = const <String>['foo', 'bar', 'baz'],
      double spaceWidth = 7,
      double Function(int)? lineTop,
      bool hasOtherGlyphDecoration = false,
      bool onlyWithEmptySelection = false,
    }) => LightBulbUpdateContext(
      validActionCount: validActionCount,
      selectionIsEmpty: selectionIsEmpty,
      hasTextFocus: hasTextFocus,
      lightbulbEnabled: lightbulbEnabled,
      modelAvailable: modelAvailable,
      cursorLine: cursorLine,
      cursorColumn: cursorColumn,
      selectionStartLine: selectionStartLine,
      lineCount: lines.length,
      lineContentAt: (int line) => lines[line - 1],
      tabSize: 4,
      spaceWidth: spaceWidth,
      lineTop: lineTop ?? (int line) => (line - 1) * 20.0,
      hasOtherGlyphDecoration: hasOtherGlyphDecoration,
      onlyWithEmptySelection: onlyWithEmptySelection,
    );

    test('early hides: no valid actions, selection, focus, off, no model', () {
      expect(
        computeCodeLightBulbPlacement(ctx(validActionCount: 0)).visible,
        isFalse,
      );
      expect(
        computeCodeLightBulbPlacement(
          ctx(onlyWithEmptySelection: true, selectionIsEmpty: false),
        ).visible,
        isFalse,
      );
      expect(
        computeCodeLightBulbPlacement(ctx(hasTextFocus: false)).visible,
        isFalse,
      );
      expect(
        computeCodeLightBulbPlacement(ctx(lightbulbEnabled: false)).visible,
        isFalse,
      );
      expect(
        computeCodeLightBulbPlacement(ctx(modelAvailable: false)).visible,
        isFalse,
      );
    });

    test('a line with space shows the content widget at the cursor line', () {
      final LightBulbPlacement p = computeCodeLightBulbPlacement(
        ctx(lines: const <String>['        foo', 'bar'], cursorLine: 1),
      );
      expect(p.visible, isTrue);
      expect(p.isGutter, isFalse);
      expect(p.lineNumber, 1);
      expect(p.column, 1);
    });

    test('line 1 without space and non-indented next line -> gutter branch', () {
      // `lightBulbWidget.ts:374-390`: first line, `lineCount > 1`, neither line
      // 1 nor line 2 empty/indented -> gutter on the selection start line.
      final LightBulbPlacement p = computeCodeLightBulbPlacement(
        ctx(
          lines: const <String>['foo', 'bar', 'baz'],
          cursorLine: 1,
          selectionStartLine: 1,
        ),
      );
      expect(p.visible, isTrue);
      expect(p.isGutter, isTrue);
      expect(p.gutterDecorationLine, 1);
    });

    test('indented line on first line, neighbour non-indented -> next line', () {
      // lineNumber === 1 and line 2 is not empty/indented: the first-line
      // branch moves to line 2 unless the first line itself is blocked too.
      final LightBulbPlacement p = computeCodeLightBulbPlacement(
        ctx(
          lines: const <String>[' foo', 'bar', 'baz'],
          cursorLine: 1,
          spaceWidth: 7,
        ),
      );
      // indent 2 * 7 = 14 <= 22 -> no space; line 1, line 2 not indented,
      // line 1 IS indented -> the first-line special check is false -> line 2.
      expect(p.visible, isTrue);
      expect(p.isGutter, isFalse);
      expect(p.lineNumber, 2);
    });

    test(
      'indented line blocked above and below -> gutter on selection line',
      () {
        final LightBulbPlacement p = computeCodeLightBulbPlacement(
          ctx(
            lines: const <String>['bar', ' foo', 'baz'],
            cursorLine: 2,
            selectionStartLine: 2,
            spaceWidth: 14,
          ),
        );
        expect(p.visible, isTrue);
        expect(p.isGutter, isTrue);
        expect(p.gutterDecorationLine, 2);
        expect(p.lineNumber, 2);
      },
    );

    test('blocked above/below but a glyph decoration exists -> no gutter', () {
      final LightBulbPlacement p = computeCodeLightBulbPlacement(
        ctx(
          lines: const <String>['bar', ' foo', 'baz'],
          cursorLine: 2,
          hasOtherGlyphDecoration: true,
          spaceWidth: 14,
        ),
      );
      // With both neighbours blocking and a decoration, the gutter branch is
      // skipped; `notEmpty && currLineEmptyOrIndented` then moves the content
      // widget to line 3 (`lightBulbWidget.ts:362-368`).
      expect(p.visible, isTrue);
      expect(p.isGutter, isFalse);
      expect(p.lineNumber, 3);
    });

    test('single line document at line 1 falls into the gutter branch', () {
      final LightBulbPlacement p = computeCodeLightBulbPlacement(
        ctx(lines: const <String>['  foo'], cursorLine: 1, spaceWidth: 7),
      );
      expect(p.visible, isTrue);
      expect(p.isGutter, isTrue);
      expect(p.gutterDecorationLine, 1);
    });

    test('folded line above moves the widget down a line', () {
      // line3 is folded under line2: top(3) == top(2).
      double top(int line) => line == 3 ? 20.0 : (line - 1) * 20.0;
      final LightBulbPlacement p = computeCodeLightBulbPlacement(
        ctx(
          lines: const <String>['bar', ' foo', 'baz', 'qux'],
          cursorLine: 3,
          lineTop: top,
          spaceWidth: 14,
        ),
      );
      // line > 1, line - 1 (2) is not folded; above/below blocked? line 2 is
      // indented, so prevLineEmptyOrIndented is true: effective line becomes 2.
      expect(p.visible, isTrue);
      expect(p.isGutter, isFalse);
      expect(p.lineNumber, 2);
    });

    test('column heuristic: cannot place above/below and inline overlaps -> hidden', () {
      // `lightBulbWidget.ts:396-403`: cursor on line 4 with lines 3/4 folded
      // under line 2 (so `isFolded(lineNumber - 1)` and `lineNumber ===
      // lineCount`), with a column close enough that inline would overlay the
      // cursor: `column * spaceWidth < 22`.
      double top(int line) => line <= 2 ? (line - 1) * 20.0 : 20.0;
      final LightBulbPlacement p = computeCodeLightBulbPlacement(
        ctx(
          lines: const <String>['bar', 'bar', 'bar', ' baz'],
          cursorLine: 4,
          cursorColumn: 1,
          lineTop: top,
          spaceWidth: 14,
        ),
      );
      expect(p.visible, isFalse);
    });
  });
}
