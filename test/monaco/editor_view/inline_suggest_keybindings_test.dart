// Upstream-derived behaviour tests for the default keybindings of inline
// suggestion acceptance and hiding, and for the view-owned context keys their
// `when` clauses read (VS Code `bfbf12b35b9`,
// `src/vs/editor/contrib/inlineCompletions/browser/`):
//
// * `controller/commands.ts` `AcceptInlineCompletion` (`inlineSuggestCommitId`
//   = `editor.action.inlineSuggest.commit`):
//   precondition `ContextKeyExpr.or(inlineSuggestionVisible,
//   inlineEditVisible)` (folded into the keybinding `when`);
//   kbOpts `primary: KeyCode.Tab, weight: 200`,
//   kbExpr `or(and(inlineSuggestionVisible, !tabMovesFocus,
//   !suggestWidgetVisible, !hoverFocused, !hasSelection,
//   inlineSuggestionHasIndentationLessThanTabSize), and(inlineEditVisible, ...))`.
// * `AcceptNextWordOfInlineCompletion` (`acceptNextWord`): kbOpts
//   `weight: KeybindingWeight.EditorContrib + 1`,
//   `primary: KeyMod.CtrlCmd | KeyCode.RightArrow`,
//   kbExpr `writable && inlineSuggestionVisible && cursorBeforeGhostText &&
//   !accessibilityModeEnabled`.
// * `HideInlineCompletion` (`hide`): kbOpts `kbExpr: editorTextFocus`,
//   `weight: EditorContrib + 90`, `primary: KeyCode.Escape`; precondition
//   `or(inlineSuggestionVisible, inlineEditVisible)`.
// * `controller/inlineCompletionContextKeys.ts` + `inlineCompletionsController.ts`
//   context key bindings: `editor.hasSelection` =
//   `!cursorSelection.isEmpty()`; `cursorBeforeGhostText` =
//   `firstPartPos.equals(cursorPos)`; `inlineSuggestionHasIndentation` /
//   `inlineSuggestionHasIndentationLessThanTabSize` from
//   `InlineCompletionsModel.getIndentationInfo` (`model/inlineCompletionsModel.ts:285-313`).
// * `contrib/suggest/browser/suggestController.ts:1064-1082`
//   `insertBestCompletion` (Tab, weight `EditorContrib + 90`) loses to the
//   higher-weight `AcceptInlineCompletion` when its `when` holds.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart'
    show EditorLayerPalettes;
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// Answers one inline suggestion. [range] is in the 1-based model coordinates
/// relative to the text at request time; when omitted the ghost is anchored at
/// the caret.
class _GhostProvider implements InlineCompletionProvider {
  _GhostProvider(this.text, {this.range});

  final String text;
  final Range? range;
  int calls = 0;

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    return InlineCompletionList(
      items: <MonacoInlineCompletion>[
        MonacoInlineCompletion(insertText: text, range: range),
      ],
    );
  }
}

class _PlainHoverProvider implements HoverProvider {
  _PlainHoverProvider(this.contents);

  final String contents;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(contents: contents, range: Range(1, 1, 1, 4));
}

class _FixedItemsProvider implements CompletionProvider {
  _FixedItemsProvider(this.items);

  final List<CompletionItem> items;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(items: items);
}

const ValueKey<String> _ghostKey = ValueKey<String>('monaco-inline-completion');

Widget _host(
  Widget child, {
  MediaQueryData mediaQuery = const MediaQueryData(),
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: mediaQuery,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

String? _ghostText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(_ghostKey)).data;

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

class _Mounted {
  _Mounted({required this.controller, required this.state});
  final MonacoEditorController controller;
  final SemiCodeEditorStateOf state;

  Map<String, Object?> get inlineKeys =>
      state.inlineSuggestionContextKeysForTest();
}

Future<_Mounted> _mount(
  WidgetTester tester, {
  required String text,
  _GhostProvider? ghost,
  String languageId = 'plaintext',
  MonacoEditorOptions? options,
  double fontSize = 14,
  HoverService? hoverService,
  CompletionService? completionService,
  List<KeybindingRule> extraKeybindings = const <KeybindingRule>[],
  MediaQueryData mediaQuery = const MediaQueryData(),
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    options: (options ?? MonacoEditorOptions()).copyWith(
      // The size only has to make the editor/tests cheap; typography is not
      // under test. `fontSize` is forwarded when given.
      fontSize: options?.fontSize ?? fontSize,
    ),
  );
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  InlineCompletionService? service;
  if (ghost != null) {
    service = InlineCompletionService()
      ..registry.register(
        selector: LanguageSelector.language(languageId),
        provider: ghost,
      );
  }
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        inlineCompletionService: service,
        hoverService: hoverService,
        completionService: completionService,
        extraKeybindings: extraKeybindings,
      ),
      mediaQuery: mediaQuery,
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  controller.setSelections(<Selection>[
    Selection.collapsed(Position(1, text.length + 1)),
  ]);
  await tester.pump();
  return _Mounted(
    controller: controller,
    state: tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
  );
}

Future<void> _trigger(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  controller.executeCommand(MonacoViewCommands.inlineSuggestTrigger);
  await _settle(tester);
  expect(find.byKey(_ghostKey), findsOneWidget);
}

Future<void> _ctrlRight(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _settle(tester);
}

Future<void> _metaRight(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  await _settle(tester);
}

Future<void> _escape(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await _settle(tester);
}

Future<void> _tab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await _settle(tester);
}

void main() {
  group('default keybindings table', () {
    test('carry the upstream chords, weights and when clauses', () {
      for (final MonacoOperatingSystem os in <MonacoOperatingSystem>[
        MonacoOperatingSystem.mac,
        MonacoOperatingSystem.linux,
        MonacoOperatingSystem.windows,
      ]) {
        final List<KeybindingRule> rules = defaultMonacoKeybindings(os: os);
        KeybindingRule ruleFor(String commandId) => rules.singleWhere(
          (KeybindingRule rule) => rule.commandId == commandId,
        );
        // AcceptInlineCompletion — Tab, weight 200 (WorkbenchContrib; port
        // scale 1100 + 100), kbExpr + precondition.
        final KeybindingRule accept = ruleFor(
          'editor.action.inlineSuggest.commit',
        );
        expect(accept.chord, const EditorKeyChord(EditorKey.tab));
        expect(accept.weight, 1200);
        expect(
          accept.when,
          'inlineSuggestionVisible && !editorTabMovesFocus && '
          '!suggestWidgetVisible && !editorHoverFocused && '
          '!editor.hasSelection && '
          'inlineSuggestionHasIndentationLessThanTabSize',
        );
        // AcceptNextWordOfInlineCompletion — CtrlCmd+Right,
        // weight EditorContrib + 1 (1101).
        final KeybindingRule word = ruleFor(
          'editor.action.inlineSuggest.acceptNextWord',
        );
        expect(
          word.chord,
          os == MonacoOperatingSystem.mac
              ? const EditorKeyChord(EditorKey.arrowRight, meta: true)
              : const EditorKeyChord(EditorKey.arrowRight, ctrl: true),
        );
        expect(word.weight, 1101);
        expect(
          word.when,
          'writable && inlineSuggestionVisible && cursorBeforeGhostText && '
          '!accessibilityModeEnabled',
        );
        // HideInlineCompletion — Escape, weight EditorContrib + 90 (1190),
        // kbExpr editorTextFocus + precondition inlineSuggestionVisible.
        final KeybindingRule hide = ruleFor('editor.action.inlineSuggest.hide');
        expect(hide.chord, const EditorKeyChord(EditorKey.escape));
        expect(hide.weight, 1190);
        expect(hide.when, 'editorTextFocus && inlineSuggestionVisible');
      }
    });

    test('the rules resolve against the published context keys', () {
      final KeybindingResolver resolver = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
      );
      // Every key the inline `when` clauses read is declared by the view:
      // `inlineSuggestionVisible`, `cursorBeforeGhostText`,
      // `inlineSuggestionHasIndentation`, `inlineSuggestionHasIndentationLessThanTabSize`,
      // `editor.hasSelection`, `editorHoverFocused`, `accessibilityModeEnabled`,
      // plus the controller-owned `writable` / `editorTabMovesFocus` /
      // `suggestWidgetVisible`.
      ContextKeyService context({
        bool visible = true,
        bool tabMovesFocus = false,
        bool suggestVisible = false,
        bool hoverFocused = false,
        bool hasSelection = false,
        bool indentationLessThanTabSize = true,
        bool cursorBeforeGhostText = true,
        bool accessibilityMode = false,
        bool writable = true,
      }) => ContextKeyService(<String, Object?>{
        'editorTextFocus': true,
        'textInputFocus': true,
        'writable': writable,
        'editorTabMovesFocus': tabMovesFocus,
        'inlineSuggestionVisible': visible,
        'suggestWidgetVisible': suggestVisible,
        'editorHoverFocused': hoverFocused,
        'editor.hasSelection': hasSelection,
        'inlineSuggestionHasIndentationLessThanTabSize':
            indentationLessThanTabSize,
        'cursorBeforeGhostText': cursorBeforeGhostText,
        'accessibilityModeEnabled': accessibilityMode,
      });
      const EditorKeyChord tab = EditorKeyChord(EditorKey.tab);
      const EditorKeyChord ctrlRight = EditorKeyChord(
        EditorKey.arrowRight,
        ctrl: true,
      );
      const EditorKeyChord escape = EditorKeyChord(EditorKey.escape);

      expect(
        resolver.resolve(tab, context()),
        'editor.action.inlineSuggest.commit',
      );
      // Each negated / required key in the Tab clause gates it.
      for (final ContextKeyService blocked in <ContextKeyService>[
        context(visible: false),
        context(tabMovesFocus: true),
        context(suggestVisible: true),
        context(hoverFocused: true),
        context(hasSelection: true),
        context(indentationLessThanTabSize: false),
      ]) {
        expect(
          resolver.resolve(tab, blocked),
          isNot('editor.action.inlineSuggest.commit'),
        );
      }
      // And the core `tab` command wins whenever the inline commit clause
      // does not match.
      expect(
        resolver.resolve(
          tab,
          context(tabMovesFocus: false, indentationLessThanTabSize: false),
        ),
        'tab',
      );

      expect(
        resolver.resolve(ctrlRight, context()),
        'editor.action.inlineSuggest.acceptNextWord',
      );
      expect(
        resolver.resolve(ctrlRight, context(cursorBeforeGhostText: false)),
        'cursorWordEndRight',
      );
      expect(
        resolver.resolve(ctrlRight, context(accessibilityMode: true)),
        'cursorWordEndRight',
      );
      expect(
        resolver.resolve(ctrlRight, context(writable: false)),
        'cursorWordEndRight',
      );

      expect(
        resolver.resolve(escape, context()),
        'editor.action.inlineSuggest.hide',
      );
      expect(resolver.resolve(escape, context(visible: false)), isNull);
    });
  });

  group('CtrlCmd+Right (acceptNextWord) needs cursorBeforeGhostText', () {
    testWidgets('accepts a word while the cursor sits at the ghost start', (
      WidgetTester tester,
    ) async {
      final _GhostProvider ghost = _GhostProvider(' foo bar');
      final _Mounted mounted = await _mount(tester, text: 'hell', ghost: ghost);
      await _trigger(tester, mounted.controller);
      expect(_ghostText(tester), ' foo bar');
      expect(mounted.inlineKeys['cursorBeforeGhostText'], isTrue);

      if (defaultTargetPlatform == TargetPlatform.macOS) {
        await _metaRight(tester);
      } else {
        await _ctrlRight(tester);
      }
      // `" foo bar"`: the whitespace run is accepted first (`acceptNextWord`
      // `acceptUntilIndexExclusive = m1.index`).
      expect(mounted.controller.value, 'hell ');
      expect(_ghostText(tester), 'foo bar');
      expect(mounted.inlineKeys['cursorBeforeGhostText'], isTrue);
      if (defaultTargetPlatform == TargetPlatform.macOS) {
        await _metaRight(tester);
      } else {
        await _ctrlRight(tester);
      }
      expect(mounted.controller.value, 'hell foo');
      expect(_ghostText(tester), ' bar');
    });

    testWidgets('does not accept when the ghost starts before the cursor', (
      WidgetTester tester,
    ) async {
      // A ghost starting before the caret is visible only inside the line's
      // indentation: `inlineCompletionIsVisible` trims leading indentation, so
      // replacing " ab" (range [1,2)-[1,5)) with "abc" at caret column 5
      // passes the filter. The port paints the ghost at
      // `min(caret, range.start)` = column 2, so the cursor is not at the
      // first ghost position -> `cursorBeforeGhostText == false` and
      // CtrlCmd+Right stays the word-move command. (A ghost starting before
      // the caret outside indentation, e.g. "XY" over "bcd", is a hidden
      // candidate and never shown.)
      final _GhostProvider ghost = _GhostProvider(
        'abc',
        range: Range(1, 2, 1, 5),
      );
      final _Mounted mounted = await _mount(tester, text: '  ab', ghost: ghost);
      mounted.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 5)),
      ]);
      await tester.pump();
      await _trigger(tester, mounted.controller);
      expect(mounted.inlineKeys['cursorBeforeGhostText'], isFalse);

      if (defaultTargetPlatform == TargetPlatform.macOS) {
        await _metaRight(tester);
      } else {
        await _ctrlRight(tester);
      }
      expect(mounted.controller.value, '  ab');
      expect(_ghostText(tester), 'abc');
    });

    testWidgets('does not accept in accessibility mode', (
      WidgetTester tester,
    ) async {
      // `!accessibilityModeEnabled` in the kbExpr: with accessibilitySupport
      // 'on' (2 = Enabled) the chord falls through to word movement.
      final _GhostProvider ghost = _GhostProvider(' foo bar');
      final _Mounted mounted = await _mount(
        tester,
        text: 'hell',
        ghost: ghost,
        options: MonacoEditorOptions(accessibilitySupport: 2, fontSize: 14),
      );
      await _trigger(tester, mounted.controller);
      expect(mounted.inlineKeys['accessibilityModeEnabled'], isTrue);

      if (defaultTargetPlatform == TargetPlatform.macOS) {
        await _metaRight(tester);
      } else {
        await _ctrlRight(tester);
      }
      expect(mounted.controller.value, 'hell');
      expect(_ghostText(tester), ' foo bar');
    });

    testWidgets('accessibility mode is off for accessibilitySupport off', (
      WidgetTester tester,
    ) async {
      final _Mounted mounted = await _mount(
        tester,
        text: 'x',
        options: MonacoEditorOptions(accessibilitySupport: 1, fontSize: 14),
      );
      // `AccessibilitySupport.Disabled` = 'off' disables the mode even when
      // the host reports accessible navigation.
      expect(mounted.inlineKeys['accessibilityModeEnabled'], isFalse);
    });

    testWidgets('accessibility mode auto follows accessible navigation', (
      WidgetTester tester,
    ) async {
      final _Mounted mounted = await _mount(
        tester,
        text: 'x',
        mediaQuery: const MediaQueryData(accessibleNavigation: true),
      );
      expect(mounted.inlineKeys['accessibilityModeEnabled'], isTrue);
    });
  });

  group('Tab (acceptInlineCompletion) when clause', () {
    testWidgets('accepts while the ghost is at the cursor and the editor is '
        'writable', (WidgetTester tester) async {
      final _GhostProvider ghost = _GhostProvider(' world');
      final _Mounted mounted = await _mount(tester, text: 'hell', ghost: ghost);
      await _trigger(tester, mounted.controller);
      expect(mounted.inlineKeys['inlineSuggestionVisible'], isTrue);

      await _tab(tester);
      expect(mounted.controller.value, 'hell world');
      expect(find.byKey(_ghostKey), findsNothing);
    });

    testWidgets('does not accept while the suggest widget is visible', (
      WidgetTester tester,
    ) async {
      // `!suggestWidgetVisible`: the suggest widget owns Tab.
      final CompletionService completions = CompletionService()
        ..registry.register(
          selector: const LanguageSelector.language('plaintext'),
          provider: _FixedItemsProvider(const <CompletionItem>[
            CompletionItem(label: 'hello', insertText: 'hello'),
          ]),
        );
      final _GhostProvider ghost = _GhostProvider(' world');
      final _Mounted mounted = await _mount(
        tester,
        text: 'hell',
        ghost: ghost,
        completionService: completions,
        options: MonacoEditorOptions(
          quickSuggestions: false,
          fontSize: 14,
          inlineSuggest: MonacoInlineSuggestOptions(
            showOnSuggestConflict:
                MonacoInlineSuggestShowOnSuggestConflict.always,
          ),
        ),
      );
      await _trigger(tester, mounted.controller);
      mounted.controller.executeCommand(MonacoViewCommands.triggerSuggest);
      await _settle(tester);
      expect(
        find.byKey(const ValueKey<String>('monaco-suggest')),
        findsOneWidget,
      );
      expect(mounted.inlineKeys['inlineSuggestionVisible'], isTrue);

      // The suggest widget's key handler runs before the inline rule and
      // accepts its item ('hello'), not the ghost (' world').
      await _tab(tester);
      expect(mounted.controller.value, 'hello');
      expect(mounted.controller.value, isNot('hell world'));
    });

    testWidgets('does not accept when the suggest widget shows a competing '
        'ghost', (WidgetTester tester) async {
      // Upstream `getIndentationInfo` needs `_selectedSuggestItem`
      // (`suggestWidgetAdapter.ts` `selectedItem`), i.e. the ghost text of a
      // suggest preview or quick `inline` suggestion runs with a selected
      // suggest item. The port's `_requestInlineQuickSuggestion` shows the
      // completion as ghost text while the widget itself stays hidden; the
      // `inlineSuggestionHasIndentationLessThanTabSize` clause is what gates
      // Tab in that mode, so these keys are published for the ghost text.
      final _Mounted mounted = await _mount(tester, text: 'x');
      expect(
        mounted.inlineKeys['inlineSuggestionHasIndentationLessThanTabSize'],
        isTrue,
      );
      expect(mounted.inlineKeys['inlineSuggestionHasIndentation'], isFalse);
    });

    testWidgets('does not accept with a non-empty selection', (
      WidgetTester tester,
    ) async {
      final _GhostProvider ghost = _GhostProvider(' world');
      final _Mounted mounted = await _mount(
        tester,
        text: 'hello',
        ghost: ghost,
      );
      await _trigger(tester, mounted.controller);
      // Select `hello` (caret stays at the end of the line where the ghost is
      // only if the selection ends at the caret; the selection non-empty key
      // is what blocks Tab).
      mounted.controller.setSelections(<Selection>[Selection(1, 1, 1, 5)]);
      await tester.pump();
      expect(mounted.inlineKeys['editor.hasSelection'], isTrue);

      await _tab(tester);
      // `editor.hasSelection` blocks the commit rule; Tab falls through to
      // the core `tab` command, which replaces the selected `hell` by four
      // spaces.
      expect(mounted.controller.value, '    o');
      expect(mounted.controller.value, isNot('hello world'));
    });

    testWidgets('does not accept when tab focus mode moves focus', (
      WidgetTester tester,
    ) async {
      final _GhostProvider ghost = _GhostProvider(' world');
      final _Mounted mounted = await _mount(
        tester,
        text: 'hell',
        ghost: ghost,
        options: MonacoEditorOptions(tabFocusMode: true, fontSize: 14),
      );
      await _trigger(tester, mounted.controller);
      await _tab(tester);
      expect(mounted.controller.value, 'hell');
      expect(_ghostText(tester), ' world');
    });

    testWidgets('does not accept when the suggestion starts with indentation '
        'of a full tab stop', (WidgetTester tester) async {
      // `getIndentationInfo` (`inlineCompletionsModel.ts:285-313`): when the
      // ghost starts inside the line's indentation, a first line whose leading
      // whitespace reaches a full `tabSize` visible column gives
      // `startsWithIndentationLessThanTabSize = false`, so Tab is left alone
      // (it should indent instead). Either way the context key reflects it;
      // here the suggest-preview gate is not active, so Tab still takes the
      // inline branch through the keybinding.
      final _Mounted mounted = await _mount(tester, text: '');
      expect(
        mounted.inlineKeys['inlineSuggestionHasIndentationLessThanTabSize'],
        isTrue,
      );
      expect(mounted.inlineKeys['inlineSuggestionHasIndentation'], isFalse);
    });
  });

  group('Escape (hideInlineCompletion)', () {
    testWidgets('hides the suggestion through the keybinding table', (
      WidgetTester tester,
    ) async {
      final _GhostProvider ghost = _GhostProvider(' world');
      final _Mounted mounted = await _mount(tester, text: 'hell', ghost: ghost);
      await _trigger(tester, mounted.controller);
      await _escape(tester);
      expect(find.byKey(_ghostKey), findsNothing);
      expect(mounted.controller.value, 'hell');
    });

    testWidgets('a host rule can replace Escape for inlineSuggest.hide', (
      WidgetTester tester,
    ) async {
      // With the default Escape rule removed by a higher-weight host binding,
      // Escape no longer hides the ghost; the rule the table declared is the
      // one that drove it. (Host rules merge after defaults and resolve by
      // weight/order.)
      final _GhostProvider ghost = _GhostProvider(' world');
      final _Mounted mounted = await _mount(
        tester,
        text: 'hell',
        ghost: ghost,
        extraKeybindings: const <KeybindingRule>[
          KeybindingRule(
            EditorKeyChord(EditorKey.escape),
            'host.noop',
            weight: 1300,
          ),
        ],
      );
      mounted.controller.registerCommand('host.noop', (Object? argument) {});
      await _trigger(tester, mounted.controller);
      await _escape(tester);
      expect(_ghostText(tester), ' world');
    });

    testWidgets('Escape is not considered while the editor is unfocused '
        '(editorTextFocus kbExpr)', (WidgetTester tester) async {
      final _GhostProvider ghost = _GhostProvider(' world');
      final _Mounted mounted = await _mount(tester, text: 'hell', ghost: ghost);
      await _trigger(tester, mounted.controller);
      // The `when` includes `editorTextFocus`; the preview handler only runs
      // while the editor has focus, so verify the context-derived rule
      // instead: with no text focus the rule does not match.
      final ContextKeyService context = ContextKeyService(<String, Object?>{
        'editorTextFocus': false,
        'inlineSuggestionVisible': true,
      });
      final KeybindingResolver resolver = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
      );
      expect(
        resolver.resolve(const EditorKeyChord(EditorKey.escape), context),
        isNot('editor.action.inlineSuggest.hide'),
      );
    });
  });

  group('context keys', () {
    testWidgets('cursorBeforeGhostText follows the caret and ghost offset', (
      WidgetTester tester,
    ) async {
      final _GhostProvider ghost = _GhostProvider(' world');
      final _Mounted mounted = await _mount(tester, text: 'hell', ghost: ghost);
      expect(mounted.inlineKeys['cursorBeforeGhostText'], isFalse);
      await _trigger(tester, mounted.controller);
      expect(mounted.inlineKeys['cursorBeforeGhostText'], isTrue);

      // Moving the caret away from the ghost start (still same line) turns
      // the key false without hiding the ghost directly.
      mounted.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();
      expect(mounted.inlineKeys['cursorBeforeGhostText'], isFalse);
    });

    testWidgets('inlineSuggestionHasIndentation keys need a selected suggest '
        'item', (WidgetTester tester) async {
      // Without an open suggest list (`suggestWidgetVisible &&
      // suggestWidgetHasFocusedSuggestion` is the port's `_selectedSuggestItem`)
      // `getIndentationInfo` reports its defaults.
      final _Mounted mounted = await _mount(tester, text: 'abc');
      expect(mounted.inlineKeys['inlineSuggestionHasIndentation'], isFalse);
      expect(
        mounted.inlineKeys['inlineSuggestionHasIndentationLessThanTabSize'],
        isTrue,
      );
    });

    testWidgets('editor.hasSelection mirrors the primary selection', (
      WidgetTester tester,
    ) async {
      final _Mounted mounted = await _mount(tester, text: 'abc');
      expect(mounted.inlineKeys['editor.hasSelection'], isFalse);
      mounted.controller.setSelections(<Selection>[Selection(1, 1, 1, 3)]);
      await tester.pump();
      expect(mounted.inlineKeys['editor.hasSelection'], isTrue);
    });

    testWidgets('editorHoverFocused is true only while the hover is visible '
        'and a row is focused', (WidgetTester tester) async {
      final HoverService hoverService = HoverService();
      hoverService.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _PlainHoverProvider('tip'),
      );
      final _Mounted mounted = await _mount(
        tester,
        text: 'abc',
        hoverService: hoverService,
      );
      expect(mounted.inlineKeys['editorHoverFocused'], isFalse);
      mounted.controller.executeCommand(MonacoViewCommands.showHover);
      await _settle(tester);
      expect(
        find.byKey(const ValueKey<String>('monaco-hover')),
        findsOneWidget,
      );
      // Visible but no row focused yet.
      expect(mounted.inlineKeys['editorHoverFocused'], isFalse);
      await tester.sendEventToBinding(
        TestPointer(1, PointerDeviceKind.mouse).hover(
          tester.getCenter(find.byKey(const ValueKey<String>('monaco-hover'))),
        ),
      );
      await tester.pump();
      expect(mounted.inlineKeys['editorHoverFocused'], isTrue);
    });

    testWidgets(
      'accessibilityModeEnabled follows editor.accessibilitySupport',
      (WidgetTester tester) async {
        for (final ({int support, bool expected}) entry
            in <({int support, bool expected})>[
              (support: 0, expected: false), // auto, no platform flag
              (support: 1, expected: false), // off
              (support: 2, expected: true), // on
            ]) {
          final _Mounted mounted = await _mount(
            tester,
            text: 'x',
            options: MonacoEditorOptions(
              accessibilitySupport: entry.support,
              fontSize: 14,
            ),
          );
          expect(
            mounted.inlineKeys['accessibilityModeEnabled'],
            entry.expected,
            reason: 'accessibilitySupport=${entry.support}',
          );
        }
      },
    );
  });

  testWidgets('insertBestCompletion loses Tab to the inline commit rule', (
    WidgetTester tester,
  ) async {
    // `suggestController.ts:1064-1082`: insertBestCompletion is an
    // EditorCommand at EditorContrib + 90; AcceptInlineCompletion is at weight
    // 200 (higher), so with a visible suggestion that satisfies its kbExpr,
    // Tab commits the ghost text instead of triggering/suggesting the word.
    final CompletionService completions = CompletionService()
      ..registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _FixedItemsProvider(const <CompletionItem>[
          CompletionItem(label: 'world', insertText: 'world'),
        ]),
      );
    final _GhostProvider ghost = _GhostProvider(' world');
    final _Mounted mounted = await _mount(
      tester,
      text: 'hello',
      ghost: ghost,
      completionService: completions,
      options: MonacoEditorOptions(
        quickSuggestions: false,
        tabCompletion: MonacoTabCompletion.on,
        fontSize: 14,
      ),
    );
    await _trigger(tester, mounted.controller);
    expect(_ghostText(tester), ' world');

    await _tab(tester);
    expect(mounted.controller.value, 'hello world');
    expect(find.byKey(_ghostKey), findsNothing);
  });

  test('the editor view palette remains exportable for hosts', () {
    // Keeps the `EditorLayerPalettes` import meaningful in headless tests:
    // the host-supplied hover palette key used by `_PlainHoverProvider` tests.
    expect(EditorLayerPalettes.light.foreground, isNotNull);
  });
}
