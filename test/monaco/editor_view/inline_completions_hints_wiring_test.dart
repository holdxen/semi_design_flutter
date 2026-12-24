// Upstream-derived host-wiring tests for the inline suggestion hints toolbar
// in `SemiCodeEditor` (VS Code `bfbf12b35b9`, 1.148.0,
// `src/vs/editor/contrib/inlineCompletions/browser/`):
//
//   * `inlineCompletionsController.ts` + `hintsWidget/
//     inlineCompletionsHintsWidget.ts:40-116`: with
//     `editor.inlineSuggest.showToolbar === 'always'` an
//     `InlineSuggestionHintsContentWidget` is added as an editor content
//     widget anchored at `model.position` (preferences `ABOVE`, `BELOW`), and
//     `model.triggerExplicitly()` runs when the position is non-null and
//     `lastTriggerKind !== Explicit`.
//   * `hintsWidget/hoverParticipant.ts:79-145`: with `'onHover'` the same
//     content widget renders `withBorder = false` only while
//     `controller.shouldShowHoverAt(range)` (`inlineCompletionsController.ts:
//     447-453`: the hover range contains a primary ghost-text part position).
//   * `inlineCompletionsController.ts:281-283`: blur does not hide the
//     suggestion while `InlineSuggestionHintsContentWidget.dropDownVisible`.
//   * `controller/commands.ts:229-396`: the toolbar's actions execute
//     `editor.action.inlineSuggest.commit` / `.acceptNextWord` /
//     `.acceptNextLine` / `.showNext` / `.showPrevious` /
//     `.toggleAlwaysShowToolbar`; `hide` stays on Escape/keybinding. The
//     menu's `Always Show Toolbar` entry flips
//     `editor.inlineSuggest.showToolbar` between `always` and `onHover`.
//   * `model/inlineCompletionsModel.ts:581-587`: the x/y counter is
//     `lastTriggerKind === Explicit ? items.length : undefined`, selected
//     index + 1 shown; only explicit lists have a count and cycling buttons.
//   * `hintsWidget/inlineCompletionsHintsWidget.ts:49-51,183-215,283-308`:
//     `editorHoverWidget.*` / `disabledForeground` / `menu.*` colours come
//     from the owning editor's theme; provider `activeCommands` and legacy
//     `InlineCompletionsActions` actions execute through
//     `ICommandService.executeCommand(id, ...arguments)`.
//
// The wiring under test (port): `_SemiCodeEditorState` owns one
// `InlineCompletionsHintsModel`, feeds it after every inline-state write,
// renders `InlineCompletionsHintsWidget` through an `EditorContentWidget` in
// the inner view's `ContentWidgetRegistry`, gates blur on
// `hintsModel.dropDownVisible`, reports `shouldShowHoverAt(range)` through
// `updateHover`, and resolves colours from `_theme`.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inline_completions_hints_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inline_suggest_hints.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/input/flutter_keymap.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';

import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _ghostKey = ValueKey<String>('monaco-inline-completion');

/// Provider recording every trigger kind; answers [answer] for the request.
class _Provider
    implements InlineCompletionProvider, InlineCompletionContextProvider {
  _Provider(this.answer);

  final List<String> Function(InlineCompletionTriggerKind kind) answer;
  final List<InlineCompletionTriggerKind> triggerKinds =
      <InlineCompletionTriggerKind>[];

  int get calls => triggerKinds.length;

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) => provideInlineCompletionsWithContext(
    model,
    position,
    const InlineCompletionContext(),
    token,
  );

  @override
  Future<InlineCompletionList?> provideInlineCompletionsWithContext(
    Document model,
    Position position,
    InlineCompletionContext context,
    CancellationToken token,
  ) async {
    triggerKinds.add(context.triggerKind);
    return InlineCompletionList(
      items: <MonacoInlineCompletion>[
        for (final String text in answer(context.triggerKind))
          if (text.isNotEmpty) MonacoInlineCompletion(insertText: text),
      ],
    );
  }
}

List<String> Function(InlineCompletionTriggerKind)
_always(List<String> items) => (InlineCompletionTriggerKind _) => items;

MonacoEditorOptions _options(
  MonacoInlineSuggestShowToolbar showToolbar, {
  bool keepOnBlur = false,
}) => MonacoEditorOptions(
  inlineSuggest: MonacoInlineSuggestOptions(
    showToolbar: showToolbar,
    keepOnBlur: keepOnBlur,
  ),
);

Widget _host(Widget child, {FocusNode? otherFocus}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(width: 800, height: 220, child: child),
          if (otherFocus != null)
            Focus(focusNode: otherFocus, child: const SizedBox(width: 10, height: 10)),
        ],
      ),
    ),
  ),
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

/// Mounts an editor with an external controller focused and the caret at
/// [caret] (defaults to the end of the first line of [text]).
Future<({MonacoEditorController controller, FocusNode focus, _Provider provider})>
_mount(
  WidgetTester tester, {
  required List<String> items,
  String text = 'he',
  Position? caret,
  MonacoInlineSuggestShowToolbar showToolbar =
      MonacoInlineSuggestShowToolbar.always,
  bool keepOnBlur = false,
  FocusNode? otherFocus,
  SemiCodeTheme? theme,
}) async {
  final _Provider provider = _Provider(_always(items));
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: 'plaintext',
    options: _options(showToolbar, keepOnBlur: keepOnBlur),
  );
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  final InlineCompletionService service = InlineCompletionService()
    ..registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        inlineCompletionService: service,
        theme: theme,
      ),
      otherFocus: otherFocus,
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  final Position target =
      caret ?? Position(1, text.split('\n').first.length + 1);
  controller.setSelections(<Selection>[Selection.collapsed(target)]);
  await tester.pump();
  return (controller: controller, focus: focus, provider: provider);
}

Future<void> _trigger(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  expect(
    controller.executeCommand(MonacoViewCommands.inlineSuggestTrigger),
    isTrue,
  );
  await _settle(tester);
  expect(find.byKey(_ghostKey), findsOneWidget);
}

Finder _action(String id) => find.byKey(InlineSuggestionHintsKeys.action(id));

String? _ghostText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(_ghostKey)).data;

String _countLabel(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(InlineSuggestionHintsKeys.count)).data!;

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

InlineCompletionsHintsModel _model(WidgetTester tester) =>
    _state(tester).inlineHintsModelForTest;

bool _withBorder(WidgetTester tester) => tester
    .widget<InlineSuggestionHintsContentWidget>(
      find.byType(InlineSuggestionHintsContentWidget),
    )
    .withBorder;

/// Points the mouse at [position] via a real hover event.
Future<void> _hoverAt(WidgetTester tester, Offset position) async {
  await tester.sendEventToBinding(
    TestPointer(1, PointerDeviceKind.mouse).hover(position),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _hoverGhost(WidgetTester tester) =>
    _hoverAt(tester, tester.getCenter(find.byKey(_ghostKey)));

Future<void> _hoverAwayFromGhost(WidgetTester tester) async {
  final Rect view = tester.getRect(find.byType(MonacoEditorView));
  await _hoverAt(tester, view.bottomRight - const Offset(24, 24));
}

Future<void> _tapMore(WidgetTester tester) async {
  await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
  await _settle(tester);
}

void main() {
  group('showToolbar: always', () {
    testWidgets('bordered toolbar mounts at the ghost anchor with x/y counter, '
        'primary actions and keybinding tooltips', (WidgetTester tester) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(
        tester,
        items: <String>['alpha', 'beta', 'gamma'],
      );
      await _trigger(tester, env.controller);

      expect(_ghostText(tester), 'alpha');
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(_withBorder(tester), isTrue);
      expect(_countLabel(tester), '1/3');

      final InlineCompletionsHintsModel model = _model(tester);
      expect(model.showToolbar, MonacoInlineSuggestShowToolbar.always);
      expect(model.position, const InlineHintPosition(1, 3));
      expect(model.lastTriggerKind, InlineCompletionTriggerKind.explicit);
      expect(model.suggestionItemCount, 3);
      expect(model.selectedSuggestionIndex, 0);
      expect(model.alwaysToolbarVisible, isTrue);

      // `inlineCompletionsHintsWidget.ts:139-149`: icon action tooltips are
      // the label with the host keybinding appended.
      final String nextLabel =
          monacoCommandKeybindingLabel(
            MonacoViewCommands.inlineSuggestShowNext,
            os: currentMonacoOperatingSystem(),
          ) ??
          '';
      expect(nextLabel, isNotEmpty);
      final Tooltip nextTooltip = tester.widget<Tooltip>(
        find.ancestor(
          of: _action(MonacoViewCommands.inlineSuggestShowNext),
          matching: find.byType(Tooltip),
        ),
      );
      expect(nextTooltip.message, 'Next ($nextLabel)');

      // Every primary action and the more-actions button are mounted.
      for (final String id in <String>[
        MonacoViewCommands.inlineSuggestShowPrevious,
        InlineSuggestHintIds.availableSuggestionCount,
        MonacoViewCommands.inlineSuggestShowNext,
        MonacoViewCommands.inlineSuggestAccept,
        MonacoViewCommands.inlineSuggestAcceptNextWord,
      ]) {
        expect(_action(id), findsOneWidget, reason: id);
      }
      expect(find.byKey(InlineSuggestionHintsKeys.more), findsOneWidget);
    });

    testWidgets('always: ABOVE/BELOW preferences place the panel below the '
        'anchor at the top and above it near the bottom', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(
        tester,
        items: <String>['alpha'],
        text: 'a\nb\nc\nd\ne\nf\ng\nh\ni',
        caret: const Position(1, 2),
      );
      await _trigger(tester, env.controller);
      Rect panelRect = tester.getRect(
        find.byKey(InlineSuggestionHintsKeys.panel),
      );
      Rect ghostRect = tester.getRect(find.byKey(_ghostKey));
      // Line 1 at the top: `ABOVE` does not fit -> `BELOW`.
      expect(panelRect.top, greaterThanOrEqualTo(ghostRect.bottom - 0.5));

      // Move the ghost to line 9 near the bottom: `BELOW` no longer fits in
      // the 220px viewport, so the first preference `ABOVE` is chosen.
      env.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(9, 2)),
      ]);
      await _settle(tester);
      expect(find.byKey(_ghostKey), findsNothing);
      await _trigger(tester, env.controller);
      panelRect = tester.getRect(find.byKey(InlineSuggestionHintsKeys.panel));
      ghostRect = tester.getRect(find.byKey(_ghostKey));
      expect(panelRect.bottom, lessThanOrEqualTo(ghostRect.top + 0.5));
    });

    testWidgets('x/y counter and selection index follow showNext/showPrevious '
        'with wrap-around', (WidgetTester tester) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(
        tester,
        items: <String>['alpha', 'beta', 'gamma'],
      );
      await _trigger(tester, env.controller);
      expect(_countLabel(tester), '1/3');

      await tester.tap(_action(MonacoViewCommands.inlineSuggestShowNext));
      await _settle(tester);
      expect(_ghostText(tester), 'beta');
      expect(_countLabel(tester), '2/3');
      expect(_model(tester).selectedSuggestionIndex, 1);

      await tester.tap(_action(MonacoViewCommands.inlineSuggestShowNext));
      await _settle(tester);
      expect(_ghostText(tester), 'gamma');
      expect(_countLabel(tester), '3/3');

      await tester.tap(_action(MonacoViewCommands.inlineSuggestShowNext));
      await _settle(tester);
      expect(_ghostText(tester), 'alpha');
      expect(_countLabel(tester), '1/3');

      await tester.tap(_action(MonacoViewCommands.inlineSuggestShowPrevious));
      await _settle(tester);
      expect(_ghostText(tester), 'gamma');
      expect(_countLabel(tester), '3/3');
      expect(_model(tester).selectedSuggestionIndex, 2);

      // The model stays in step when the editor command runs instead of a
      // tap (the same `_runViewCommand` handler).
      expect(
        env.controller.executeCommand(MonacoViewCommands.inlineSuggestShowNext),
        isTrue,
      );
      await _settle(tester);
      expect(_ghostText(tester), 'alpha');
      expect(_countLabel(tester), '1/3');
      expect(_model(tester).selectedSuggestionIndex, 0);
    });

    testWidgets('automatic ghost: no x/y count; always toolbar triggers the '
        'explicit request (upstream position/lastTriggerKind autorun)', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(
        tester,
        items: <String>['alpha', 'beta'],
        text: 'he',
      );
      // Type through the text input -> automatic trigger (150 ms debounce).
      env.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      await tester.pump();
      // The mount's explicit trigger is not used here; type the last char
      // through the controller so `_onControllerChanged` schedules automatic.
      env.controller.value = 'h';
      await tester.pump();
      env.controller.value = 'he';
      await tester.pump(const Duration(milliseconds: 200));
      await _settle(tester);

      expect(find.byKey(_ghostKey), findsOneWidget);
      final List<InlineCompletionTriggerKind> kinds = env.provider.triggerKinds;
      // The automatic request shows the ghost; showing the always toolbar
      // calls `triggerExplicitly()` because `lastTriggerKind !== Explicit`.
      expect(kinds.first, InlineCompletionTriggerKind.automatic);
      expect(kinds, contains(InlineCompletionTriggerKind.explicit));
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(
        _model(tester).lastTriggerKind,
        InlineCompletionTriggerKind.explicit,
      );
      expect(_countLabel(tester), '1/2');
    });

    testWidgets('hide drops the toolbar but keeps the hadPosition cache; the '
        'next explicit trigger remounts it', (WidgetTester tester) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(
        tester,
        items: <String>['alpha', 'beta'],
      );
      await _trigger(tester, env.controller);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);

      expect(
        env.controller.executeCommand(MonacoViewCommands.inlineSuggestHide),
        isTrue,
      );
      await _settle(tester);
      expect(find.byKey(_ghostKey), findsNothing);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
      final InlineCompletionsHintsModel model = _model(tester);
      expect(model.position, isNull);
      expect(model.lastTriggerKind, isNull);
      expect(model.alwaysToolbarActive, isTrue);

      await _trigger(tester, env.controller);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(_model(tester).position, const InlineHintPosition(1, 3));
    });
  });

  group('showToolbar: onHover / never', () {
    testWidgets('onHover: borderless toolbar appears only while the pointer '
        'is over the ghost text range', (WidgetTester tester) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(
        tester,
        items: <String>['alpha', 'beta'],
        text: 'he\nxy',
        caret: const Position(1, 3),
        showToolbar: MonacoInlineSuggestShowToolbar.onHover,
      );
      await _trigger(tester, env.controller);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
      expect(_model(tester).hoveringGhostText, isFalse);

      // Not over the ghost text (second line): the hover participant's
      // `shouldShowHoverAt(anchor.range)` is false.
      await _hoverAwayFromGhost(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
      expect(_model(tester).hoveringGhostText, isFalse);

      await _hoverGhost(tester);
      expect(_model(tester).hoveringGhostText, isTrue);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(_withBorder(tester), isFalse);
      expect(_countLabel(tester), '1/2');
      // Hover rendering calls `model.triggerExplicitly()` unconditionally
      // (`hoverParticipant.ts:128-140`). The already cached explicit request
      // satisfies the incoming one at the same position / version / provider
      // set (`InlineCompletionsSource.fetch`: `target?.request?.satisfies
      // (request)`), so no provider call is made and the selection stays.
      expect(env.provider.calls, 1);

      await _hoverAwayFromGhost(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
      expect(_model(tester).hoveringGhostText, isFalse);
    });

    testWidgets('never: no toolbar is rendered with ghost text or a ghost '
        'hover, and flipping never -> always shows the bordered toolbar', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(
        tester,
        items: <String>['alpha', 'beta'],
        text: 'he\nxy',
        caret: const Position(1, 3),
        showToolbar: MonacoInlineSuggestShowToolbar.never,
      );
      await _trigger(tester, env.controller);
      expect(find.byKey(_ghostKey), findsOneWidget);
      await _hoverGhost(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
      expect(_model(tester).alwaysToolbarVisible, isFalse);
      expect(_model(tester).hoverToolbarVisible, isFalse);
      expect(_model(tester).toolbarVisible, isFalse);

      env.controller.options = env.controller.options.copyWith(
        inlineSuggest: env.controller.options.inlineSuggest.copyWith(
          showToolbar: MonacoInlineSuggestShowToolbar.always,
        ),
      );
      await _settle(tester);
      expect(_model(tester).showToolbar, MonacoInlineSuggestShowToolbar.always);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(_withBorder(tester), isTrue);
    });

    testWidgets('onHover: moving the pointer from the ghost text onto the '
        'hover toolbar keeps it open and its actions work', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(
        tester,
        items: <String>['alpha', 'beta'],
        text: 'he\nxy',
        caret: const Position(1, 3),
        showToolbar: MonacoInlineSuggestShowToolbar.onHover,
      );
      await _trigger(tester, env.controller);
      await _hoverGhost(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);

      // The hover container hosts the borderless toolbar; resting the pointer
      // on the toolbar (not the ghost text) must not dismiss it.
      await _hoverAt(
        tester,
        tester.getCenter(find.byKey(InlineSuggestionHintsKeys.panel)),
      );
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(_model(tester).hoveringGhostText, isTrue);
      expect(_model(tester).hoverToolbarVisible, isTrue);

      await _hoverAt(
        tester,
        tester.getCenter(
          _action(MonacoViewCommands.inlineSuggestAccept),
        ),
      );
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      await tester.tap(
        _action(MonacoViewCommands.inlineSuggestAccept),
      );
      await _settle(tester);
      expect(env.controller.value, 'healpha\nxy');
      expect(find.byKey(_ghostKey), findsNothing);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
    });

    testWidgets('onHover: a ghost that overlays existing line text is hovered '
        'across the whole ghost span (injected-text normalization)', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(
        tester,
        items: <String>['zzz'],
        text: 'ab\nxy',
        caret: const Position(1, 2),
        showToolbar: MonacoInlineSuggestShowToolbar.onHover,
      );
      await _trigger(tester, env.controller);
      expect(_ghostText(tester), 'zzz');
      // The ghost is painted over "b" and continues past the end of line 1;
      // hovering its center resolves past the ghost's first column in model
      // space, which upstream normalizes back to the injected-text position.
      await _hoverGhost(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(_withBorder(tester), isFalse);
      expect(_model(tester).hoveringGhostText, isTrue);

      await _hoverAwayFromGhost(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
    });

    testWidgets('onHover: hovering an automatic ghost triggers the explicit '
        'request and only then shows the x/y counter', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(
        tester,
        items: <String>['alpha', 'beta'],
        text: 'he\nxy',
        caret: const Position(1, 3),
        showToolbar: MonacoInlineSuggestShowToolbar.onHover,
      );
      // Type to show the automatic ghost; no toolbar until the pointer enters
      // the ghost range.
      env.controller.value = 'h';
      await tester.pump();
      env.controller.value = 'he';
      await tester.pump();
      env.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      await tester.pump(const Duration(milliseconds: 200));
      await _settle(tester);
      expect(find.byKey(_ghostKey), findsOneWidget);
      expect(
        env.provider.triggerKinds.first,
        InlineCompletionTriggerKind.automatic,
      );
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);

      await _hoverGhost(tester);
      await _settle(tester);
      // `renderHoverParts` calls `triggerExplicitly()` for every rendered
      // hover, even an automatic one (`hoverParticipant.ts:128-140`).
      expect(
        env.provider.triggerKinds,
        contains(InlineCompletionTriggerKind.explicit),
      );
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(_model(tester).lastTriggerKind, InlineCompletionTriggerKind.explicit);
      expect(_countLabel(tester), '1/2');

      await _hoverAwayFromGhost(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
    });
  });

  group('blur gating and the more-actions dropdown', () {
    testWidgets('an open dropdown keeps the suggestion alive on blur; '
        'tapping the toolbar does not blur the editor', (
      WidgetTester tester,
    ) async {
      final FocusNode otherFocus = FocusNode();
      addTearDown(otherFocus.dispose);
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(
        tester,
        items: <String>['alpha', 'beta'],
        otherFocus: otherFocus,
      );
      await _trigger(tester, env.controller);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(env.focus.hasFocus, isTrue);

      await _tapMore(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsOneWidget);
      expect(_state(tester).inlineHintsDropDownVisibleForTest, isTrue);
      expect(_model(tester).dropDownVisible, isTrue);
      // The dropdown is painted inside the toolbar slot; the editor keeps
      // text focus while it is open.
      expect(env.focus.hasFocus, isTrue);

      // Blur the editor with the dropdown open:
      // `inlineCompletionsController.ts:281-283` returns early.
      otherFocus.requestFocus();
      await _settle(tester);
      expect(env.focus.hasFocus, isFalse);
      expect(find.byKey(_ghostKey), findsOneWidget);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsOneWidget);

      // Close the dropdown: the next blur hides the suggestion.
      await _tapMore(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsNothing);
      expect(_state(tester).inlineHintsDropDownVisibleForTest, isFalse);
      env.focus.requestFocus();
      await _settle(tester);
      expect(env.focus.hasFocus, isTrue);
      expect(find.byKey(_ghostKey), findsOneWidget);
      otherFocus.requestFocus();
      await _settle(tester);
      expect(find.byKey(_ghostKey), findsNothing);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
    });

    testWidgets('dropdown lists the secondary actions; toggleAlwaysShowToolbar '
        'flips the option and the toolbar mode live', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(
        tester,
        items: <String>['alpha', 'beta'],
        text: 'he\nxy',
        caret: const Position(1, 3),
        showToolbar: MonacoInlineSuggestShowToolbar.onHover,
      );
      await _trigger(tester, env.controller);
      await _hoverGhost(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(_withBorder(tester), isFalse);

      await _tapMore(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsOneWidget);
      expect(
        _action(MonacoViewCommands.inlineSuggestAcceptNextLine),
        findsOneWidget,
      );
      expect(
        _action(MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar),
        findsOneWidget,
      );
      // Not checked while the option is `onHover`.
      expect(
        find.byKey(
          InlineSuggestionHintsKeys.check(
            MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
          ),
        ),
        findsNothing,
      );

      await tester.tap(
        _action(MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar),
      );
      await _settle(tester);
      expect(
        env.controller.options.inlineSuggest.showToolbar,
        MonacoInlineSuggestShowToolbar.always,
      );
      expect(_model(tester).showToolbar, MonacoInlineSuggestShowToolbar.always);
      expect(
        _state(tester).inlineSuggestionContextKeysForTest()[
            'config.editor.inlineSuggest.showToolbar'],
        'always',
      );
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(_withBorder(tester), isTrue);
      expect(env.focus.hasFocus, isTrue);
      // Running a dropdown action closes the dropdown.
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsNothing);

      // Always ignores hover: leaving the ghost text keeps the toolbar.
      await _hoverAwayFromGhost(tester);
      expect(_model(tester).hoveringGhostText, isFalse);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(_withBorder(tester), isTrue);

      // The toggled item is checked while `showToolbar === 'always'`.
      await _tapMore(tester);
      expect(
        find.byKey(
          InlineSuggestionHintsKeys.check(
            MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(
        _action(MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar),
      );
      await _settle(tester);
      expect(
        env.controller.options.inlineSuggest.showToolbar,
        MonacoInlineSuggestShowToolbar.onHover,
      );
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
    });
  });

  group('toolbar command callbacks', () {
    testWidgets('Accept commits the suggestion and hides the toolbar', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(tester, items: <String>['llo']);
      await _trigger(tester, env.controller);
      expect(_ghostText(tester), 'llo');
      await tester.tap(_action(MonacoViewCommands.inlineSuggestAccept));
      await _settle(tester);
      expect(env.controller.value, 'hello');
      expect(find.byKey(_ghostKey), findsNothing);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
      expect(_model(tester).lastTriggerKind, isNull);
      expect(_model(tester).position, isNull);
    });

    testWidgets('Accept Word accepts one word and keeps the remainder as the '
        'next ghost text', (WidgetTester tester) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(tester, items: <String>['llo world']);
      await _trigger(tester, env.controller);
      expect(_ghostText(tester), 'llo world');

      await tester.tap(
        _action(MonacoViewCommands.inlineSuggestAcceptNextWord),
      );
      await _settle(tester);
      expect(env.controller.value, 'hello');
      expect(_ghostText(tester), ' world');
      // The toolbar follows the accepted remainder: anchor moved to the new
      // caret (column 6), while `InlineCompletionsHintsWidget.position` keeps
      // the remembered session column on the same line
      // (`inlineCompletionsHintsWidget.ts:66-68`: min(firstColumn,
      // sessionPosition.column)) so the panel stays at column 3 and is still
      // mounted.
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(
        _model(tester).ghostTextAnchor,
        const InlineGhostTextHintAnchor(lineNumber: 1, firstColumn: 6),
      );
      expect(_model(tester).position, const InlineHintPosition(1, 3));
      expect(_model(tester).lastTriggerKind, InlineCompletionTriggerKind.explicit);

      await tester.tap(_action(MonacoViewCommands.inlineSuggestAccept));
      await _settle(tester);
      expect(env.controller.value, 'hello world');
      expect(find.byKey(_ghostKey), findsNothing);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
    });

    testWidgets('Accept Line is in the dropdown and accepts the first line', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(tester, items: <String>['llo\nworld']);
      await _trigger(tester, env.controller);
      expect(_ghostText(tester), 'llo\nworld');

      await _tapMore(tester);
      await tester.tap(_action(MonacoViewCommands.inlineSuggestAcceptNextLine));
      await _settle(tester);
      expect(env.controller.value, 'hello\n');
      expect(_ghostText(tester), 'world');
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(_model(tester).position, const InlineHintPosition(2, 1));

      await tester.tap(_action(MonacoViewCommands.inlineSuggestAccept));
      await _settle(tester);
      expect(env.controller.value, 'hello\nworld');
      expect(find.byKey(_ghostKey), findsNothing);
    });

    testWidgets('provider activeCommands and legacy menu actions route through '
        'the editor command registry with their arguments', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(tester, items: <String>['alpha', 'beta']);
      final List<Object?> providerArgs = <Object?>[];
      final List<Object?> legacyArgs = <Object?>[];
      env.controller.registerCommand(
        'test.inline.providerCommand',
        (Object? argument) => providerArgs.add(argument),
      );
      env.controller.registerCommand(
        'test.inline.legacyCommand',
        (Object? argument) => legacyArgs.add(argument),
      );
      await _trigger(tester, env.controller);

      final InlineCompletionsHintsModel model = _model(tester);
      model.updateExtraCommands(const <InlineCompletionCommand>[
        InlineCompletionCommand(
          id: 'test.inline.providerCommand',
          title: 'Provider Action',
          tooltip: 'Run the provider action',
          arguments: <Object?>['x', 2],
        ),
      ]);
      model.updateLegacyMenuActions(const <InlineSuggestHintAction>[
        InlineSuggestHintAction(
          kind: InlineSuggestHintActionKind.extra,
          id: 'test.inline.legacyCommand',
          label: 'Legacy Action',
          arguments: <Object?>[42],
        ),
      ]);
      await tester.pump();
      expect(model.secondaryActions.length, greaterThan(2));

      await _tapMore(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsOneWidget);
      expect(
        find.byKey(InlineSuggestionHintsKeys.menuSeparator),
        findsOneWidget,
      );
      expect(_action('test.inline.providerCommand'), findsOneWidget);
      expect(_action('test.inline.legacyCommand'), findsOneWidget);

      await tester.tap(_action('test.inline.providerCommand'));
      await _settle(tester);
      expect(providerArgs, <Object?>[
        <Object?>['x', 2],
      ]);
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsNothing);
      // A provider command does not dismiss the suggestion.
      expect(find.byKey(_ghostKey), findsOneWidget);

      await _tapMore(tester);
      await tester.tap(_action('test.inline.legacyCommand'));
      await _settle(tester);
      expect(legacyArgs, <Object?>[42]);
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsNothing);
    });
  });

  group('live options and per-editor theming', () {
    testWidgets('controller option changes update showToolbar and toolbar '
        'visibility live (always -> never -> onHover -> always)', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus, _Provider provider})
      env = await _mount(
        tester,
        items: <String>['alpha', 'beta'],
        text: 'he\nxy',
        caret: const Position(1, 3),
      );
      await _trigger(tester, env.controller);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);

      void setShowToolbar(MonacoInlineSuggestShowToolbar value) {
        env.controller.options = env.controller.options.copyWith(
          inlineSuggest: env.controller.options.inlineSuggest.copyWith(
            showToolbar: value,
          ),
        );
      }

      setShowToolbar(MonacoInlineSuggestShowToolbar.never);
      await _settle(tester);
      expect(_model(tester).showToolbar, MonacoInlineSuggestShowToolbar.never);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
      // The option does not drop the ghost text itself.
      expect(find.byKey(_ghostKey), findsOneWidget);

      setShowToolbar(MonacoInlineSuggestShowToolbar.onHover);
      await _settle(tester);
      expect(
        _model(tester).showToolbar,
        MonacoInlineSuggestShowToolbar.onHover,
      );
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
      await _hoverGhost(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(_withBorder(tester), isFalse);

      setShowToolbar(MonacoInlineSuggestShowToolbar.always);
      await _settle(tester);
      expect(_model(tester).showToolbar, MonacoInlineSuggestShowToolbar.always);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(_withBorder(tester), isTrue);
      await _hoverAwayFromGhost(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
    });

    testWidgets('owned editor options prop update reaches the hints model', (
      WidgetTester tester,
    ) async {
      final _Provider provider = _Provider(_always(<String>['alpha', 'beta']));
      final InlineCompletionService service = InlineCompletionService()
        ..registry.register(
          selector: const LanguageSelector.language('plaintext'),
          provider: provider,
        );
      final FocusNode focus = FocusNode();
      addTearDown(focus.dispose);
      Widget build(MonacoInlineSuggestShowToolbar showToolbar) => _host(
        SemiCodeEditor(
          text: 'he',
          focusNode: focus,
          inlineCompletionService: service,
          options: _options(showToolbar),
        ),
      );
      await tester.pumpWidget(build(MonacoInlineSuggestShowToolbar.always));
      await tester.pump();
      focus.requestFocus();
      await tester.pump();
      final SemiCodeEditorStateOf state = _state(tester);
      state.controllerForTest.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      await tester.pump();
      expect(
        state.controllerForTest.executeCommand(
          MonacoViewCommands.inlineSuggestTrigger,
        ),
        isTrue,
      );
      await _settle(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(state.inlineHintsModelForTest.showToolbar,
          MonacoInlineSuggestShowToolbar.always);

      await tester.pumpWidget(build(MonacoInlineSuggestShowToolbar.never));
      await _settle(tester);
      expect(
        state.inlineHintsModelForTest.showToolbar,
        MonacoInlineSuggestShowToolbar.never,
      );
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
      expect(find.byKey(_ghostKey), findsOneWidget);
    });

    testWidgets('each editor resolves the toolbar colours from its own theme', (
      WidgetTester tester,
    ) async {
      // Two side-by-side editors with their own toolbars need a wider test
      // surface than the default 800px (Ahem glyphs make the labels wide).
      tester.view.physicalSize = const Size(2000, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final List<
        ({
          MonacoEditorController controller,
          FocusNode focus,
          InlineCompletionService service,
          _Provider provider,
        })
      >
      envs =
          <
            ({
              MonacoEditorController controller,
              FocusNode focus,
              InlineCompletionService service,
              _Provider provider,
            })
          >[];
      for (int i = 0; i < 2; i++) {
        final _Provider provider = _Provider(_always(<String>['alpha', 'beta']));
        final MonacoEditorController controller = MonacoEditorController(
          text: 'he',
          languageId: 'plaintext',
          options: _options(MonacoInlineSuggestShowToolbar.always),
        );
        addTearDown(controller.dispose);
        final FocusNode focus = FocusNode();
        addTearDown(focus.dispose);
        final InlineCompletionService service = InlineCompletionService()
          ..registry.register(
            selector: const LanguageSelector.language('plaintext'),
            provider: provider,
          );
        envs.add((
          controller: controller,
          focus: focus,
          service: service,
          provider: provider,
        ));
      }

      Widget editor(int index, SemiCodeTheme theme) => SizedBox(
        width: 800,
        height: 220,
        child: SemiCodeEditor(
          controller: envs[index].controller,
          focusNode: envs[index].focus,
          inlineCompletionService: envs[index].service,
          theme: theme,
        ),
      );
      Widget pair(SemiCodeTheme first, SemiCodeTheme second) => Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[editor(0, first), editor(1, second)],
            ),
          ),
        ),
      );

      await tester.pumpWidget(pair(SemiCodeTheme.vsDark, SemiCodeTheme.vs));
      await tester.pump();
      for (final env in envs) {
        env.controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 3)),
        ]);
      }
      await tester.pump();
      for (final env in envs) {
        expect(
          env.controller.executeCommand(
            MonacoViewCommands.inlineSuggestTrigger,
          ),
          isTrue,
        );
      }
      await _settle(tester);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNWidgets(2));

      final InlineCompletionsHintsColors darkColors =
          InlineCompletionsHintsColors.fromTheme(SemiCodeTheme.vsDark);
      final InlineCompletionsHintsColors lightColors =
          InlineCompletionsHintsColors.fromTheme(SemiCodeTheme.vs);

      BoxDecoration panelDecorationAt(int index) =>
          tester
                  .widget<Container>(
                    find.byKey(InlineSuggestionHintsKeys.panel).at(index),
                  )
                  .decoration!
              as BoxDecoration;
      Color acceptColorAt(int index) => tester
          .widget<Text>(
            find.descendant(
              of: find
                  .byKey(
                    InlineSuggestionHintsKeys.action(
                      MonacoViewCommands.inlineSuggestAccept,
                    ),
                  )
                  .at(index),
              matching: find.byType(Text),
            ).first,
          )
          .style!
          .color!;

      final BoxDecoration darkDecoration = panelDecorationAt(0);
      final BoxDecoration lightDecoration = panelDecorationAt(1);
      expect(darkDecoration.color, darkColors.background);
      expect(lightDecoration.color, lightColors.background);
      expect(
        (darkDecoration.border! as Border).top.color,
        darkColors.border,
      );
      expect(
        (lightDecoration.border! as Border).top.color,
        lightColors.border,
      );
      expect(acceptColorAt(0), darkColors.foreground);
      expect(acceptColorAt(1), lightColors.foreground);
      expect(darkColors.background, isNot(lightColors.background));

      // Swapping the per-widget themes repaints each editor's own toolbar
      // (the content widget's builder reads the owning state's `_theme`).
      await tester.pumpWidget(pair(SemiCodeTheme.vs, SemiCodeTheme.vsDark));
      await _settle(tester);
      expect(panelDecorationAt(0).color, lightColors.background);
      expect(panelDecorationAt(1).color, darkColors.background);
      expect(acceptColorAt(0), lightColors.foreground);
      expect(acceptColorAt(1), darkColors.foreground);
    });
  });
}
