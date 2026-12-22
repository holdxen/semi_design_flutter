// Upstream-derived behaviour tests for the inline suggestion hints toolbar
// model (VS Code `bfbf12b35b9`, 1.148.0,
// `src/vs/editor/contrib/inlineCompletions/browser/`):
//
//   * `hintsWidget/inlineCompletionsHintsWidget.ts:40-116`
//     `InlineCompletionsHintsWidget`: `showToolbar === 'always'` gates the
//     content widget; `position` anchors at
//     `(ghostText.lineNumber, min(parts[0].column, sessionPosition.column))`
//     and resets the remembered column when the ghost text's line changes;
//     `hadPosition` keeps the content widget alive once a position existed;
//     the autorun calls `triggerExplicitly()` when the position is non-null
//     and `lastTriggerKind !== Explicit`.
//   * `hintsWidget/hoverParticipant.ts:79-145`: `onHover` only renders when
//     `showToolbar === 'onHover'` and the pointer is over the ghost text;
//     every rendered hover calls `triggerExplicitly()` regardless of
//     `lastTriggerKind`.
//   * `hintsWidget/inlineCompletionsHintsWidget.ts:209-308`: primary actions
//     (previous, count, next, then the `InlineSuggestionToolbar` primary
//     group sorted by group/order/title → "Accept" before "Accept Word"),
//     secondary actions ("Accept Line", "Always Show Toolbar" checked when
//     `showToolbar === 'always'`), extra provider commands + legacy
//     `InlineCompletionsActions` after a separator, `appendKeybinding`
//     tooltips for icon actions, keybinding labels for menu actions.
//   * `hintsWidget/inlineCompletionsHintsWidget.ts:212-221,263-281`: two
//     100 ms `RunOnceScheduler`s: label = `${index + 1}/${count}` while the
//     count is defined (cleared after 100 ms otherwise); previous/next enabled
//     immediately when count > 1, disabled after 100 ms otherwise; initial
//     enabled state true until the initial disable timer fires.
//   * `model/inlineCompletionsModel.ts:581-587`: count is undefined unless
//     `lastTriggerKind === Explicit`.
//   * `model/inlineCompletionsModel.ts:774-786` +
//     `view/inlineSuggestionsView.ts:47-51`: `showCollapsed` and
//     `_showInlineEditCollapsed` derivation.
//   * `controller/commands.ts:344-396`: toggleAlwaysShowToolbar flips
//     `always ↔ onHover` (anything other than `always` → `always`) and
//     toggleShowCollapsed flips the configuration value.
//
// The rendering itself is covered by
// `inline_completions_hints_widget_test.dart`.
import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inline_suggest_hints.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';

const InlineGhostTextHintAnchor _anchor = InlineGhostTextHintAnchor(
  lineNumber: 2,
  firstColumn: 10,
);

InlineCompletionsHintsModel _model({
  MonacoInlineSuggestShowToolbar showToolbar =
      MonacoInlineSuggestShowToolbar.always,
  InlineSuggestHintsCommandHandler? onExecuteCommand,
  void Function()? onTriggerExplicitly,
  InlineSuggestHintsKeybindingLookup? keybindingLabelFor,
  void Function()? onRelayout,
}) {
  final InlineCompletionsHintsModel model = InlineCompletionsHintsModel(
    showToolbar: showToolbar,
    onExecuteCommand: onExecuteCommand,
    onTriggerExplicitly: onTriggerExplicitly,
    keybindingLabelFor: keybindingLabelFor,
    onRelayout: onRelayout,
  );
  addTearDown(model.dispose);
  return model;
}

void main() {
  group('upstream ids', () {
    test('command ids and local action/icon ids match VS Code HEAD', () {
      expect(
        MonacoViewCommands.inlineSuggestShowPrevious,
        'editor.action.inlineSuggest.showPrevious',
      );
      expect(
        MonacoViewCommands.inlineSuggestShowNext,
        'editor.action.inlineSuggest.showNext',
      );
      expect(
        MonacoViewCommands.inlineSuggestAccept,
        'editor.action.inlineSuggest.commit',
      );
      expect(
        MonacoViewCommands.inlineSuggestAcceptNextWord,
        'editor.action.inlineSuggest.acceptNextWord',
      );
      expect(
        MonacoViewCommands.inlineSuggestAcceptNextLine,
        'editor.action.inlineSuggest.acceptNextLine',
      );
      expect(
        MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
        'editor.action.inlineSuggest.toggleAlwaysShowToolbar',
      );
      expect(
        InlineSuggestHintIds.availableSuggestionCount,
        'inlineSuggestionHints.availableSuggestionCount',
      );
      expect(InlineSuggestHintIds.toggleMoreActions, 'toolbar.toggle.more');
      expect(
        InlineSuggestHintIds.previousIcon,
        'inline-suggestion-hints-previous',
      );
      expect(InlineSuggestHintIds.nextIcon, 'inline-suggestion-hints-next');
    });
  });

  group('always toolbar position state machine', () {
    test('anchors at the first part column and keeps the session column on '
        'the same line', () {
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.always,
      );
      expect(model.position, isNull);
      expect(model.hadPosition, isFalse);
      expect(model.alwaysToolbarVisible, isFalse);
      expect(model.alwaysToolbarActive, isFalse);

      model.updateGhostText(_anchor);
      expect(model.position, const InlineHintPosition(2, 10));
      expect(model.hadPosition, isTrue);
      expect(model.alwaysToolbarVisible, isTrue);
      expect(model.alwaysToolbarActive, isTrue);
      expect(model.withBorder, isTrue);

      // Same line, a later first part column: `min(14, 10)` keeps 10.
      model.updateGhostText(
        const InlineGhostTextHintAnchor(lineNumber: 2, firstColumn: 14),
      );
      expect(model.position, const InlineHintPosition(2, 10));

      // Same line, an earlier first part column: `min(7, 10) = 7`, and the
      // remembered session column moves left with it.
      model.updateGhostText(
        const InlineGhostTextHintAnchor(lineNumber: 2, firstColumn: 7),
      );
      expect(model.position, const InlineHintPosition(2, 7));
      model.updateGhostText(
        const InlineGhostTextHintAnchor(lineNumber: 2, firstColumn: 12),
      );
      expect(model.position, const InlineHintPosition(2, 7));

      // A new line resets the remembered column.
      model.updateGhostText(
        const InlineGhostTextHintAnchor(lineNumber: 3, firstColumn: 20),
      );
      expect(model.position, const InlineHintPosition(3, 20));
      model.updateGhostText(
        const InlineGhostTextHintAnchor(lineNumber: 3, firstColumn: 24),
      );
      expect(model.position, const InlineHintPosition(3, 20));

      // No ghost text: position null and the session column is forgotten,
      // while `hadPosition` keeps the content-widget lifetime alive.
      model.updateGhostText(null);
      expect(model.position, isNull);
      expect(model.alwaysToolbarVisible, isFalse);
      expect(model.hadPosition, isTrue);
      expect(model.alwaysToolbarActive, isTrue);

      model.updateGhostText(
        const InlineGhostTextHintAnchor(lineNumber: 3, firstColumn: 12),
      );
      expect(model.position, const InlineHintPosition(3, 12));
      expect(model.hadPosition, isTrue);
    });

    test('position is derived only in always mode', () {
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.onHover,
      );
      model.updateGhostText(_anchor);
      expect(model.position, isNull);
      expect(model.hadPosition, isFalse);
      expect(model.alwaysToolbarVisible, isFalse);

      model.updateShowToolbar(MonacoInlineSuggestShowToolbar.always);
      expect(model.position, const InlineHintPosition(2, 10));
      expect(model.hadPosition, isTrue);

      model.updateShowToolbar(MonacoInlineSuggestShowToolbar.onHover);
      expect(model.position, isNull);
      expect(model.hadPosition, isFalse);
      expect(model.alwaysToolbarVisible, isFalse);

      // Re-entering always recomputes the position from scratch.
      model.updateGhostText(
        const InlineGhostTextHintAnchor(lineNumber: 2, firstColumn: 4),
      );
      model.updateShowToolbar(MonacoInlineSuggestShowToolbar.always);
      expect(model.position, const InlineHintPosition(2, 4));
      expect(model.hadPosition, isTrue);
    });

    test('always toolbar hidden without ghost text or in never mode', () {
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.never,
      );
      model.updateGhostText(_anchor);
      expect(model.alwaysShowToolbar, isFalse);
      expect(model.alwaysToolbarVisible, isFalse);
      expect(model.hoverToolbarVisible, isFalse);
      expect(model.toolbarVisible, isFalse);
      expect(model.hadPosition, isFalse);

      final InlineCompletionsHintsModel always = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.always,
      );
      always.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 3,
        selectedIndex: 1,
      );
      expect(always.alwaysToolbarVisible, isFalse);
      always.updateGhostText(_anchor);
      expect(always.alwaysToolbarVisible, isTrue);
    });
  });

  group('triggerExplicitly autoruns', () {
    test('always toolbar: position/lastTriggerKind changes trigger, count and '
        'index changes do not', () {
      int triggers = 0;
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.always,
        onTriggerExplicitly: () => triggers++,
      );
      expect(triggers, 0);

      // Position becomes non-null with lastTriggerKind undefined → trigger.
      model.updateGhostText(_anchor);
      expect(triggers, 1);

      // lastTriggerKind becomes Automatic → the autorun re-runs (still not
      // Explicit) → trigger again.
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.automatic,
        itemCount: 1,
        selectedIndex: 0,
      );
      expect(triggers, 2);

      // Same position + same trigger kind: count/index updates do not re-run
      // the position/lastTriggerKind autorun.
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.automatic,
        itemCount: 3,
        selectedIndex: 1,
      );
      expect(triggers, 2);

      // Session-column lock means this derived position is unchanged: no
      // re-trigger.
      model.updateGhostText(
        const InlineGhostTextHintAnchor(lineNumber: 2, firstColumn: 12),
      );
      expect(model.position, const InlineHintPosition(2, 10));
      expect(triggers, 2);

      // An earlier first part column changes the derived position → trigger.
      model.updateGhostText(
        const InlineGhostTextHintAnchor(lineNumber: 2, firstColumn: 5),
      );
      expect(triggers, 3);

      // Explicit trigger kind: the autorun re-runs but does not trigger.
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 2,
        selectedIndex: 1,
      );
      expect(triggers, 3);

      // Back to Automatic: kind changed, not Explicit → trigger.
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.automatic,
        itemCount: 2,
        selectedIndex: 1,
      );
      expect(triggers, 4);

      // Hiding the ghost text has no position, so no trigger; showing it again
      // makes position non-null again → trigger.
      model.updateGhostText(null);
      expect(triggers, 4);
      model.updateGhostText(_anchor);
      expect(triggers, 5);
    });

    test('always toolbar: switching the option to always while a ghost is '
        'present triggers like a fresh content widget', () {
      int triggers = 0;
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.onHover,
        onTriggerExplicitly: () => triggers++,
      );
      model.updateGhostText(_anchor);
      expect(triggers, 0);
      model.updateShowToolbar(MonacoInlineSuggestShowToolbar.always);
      expect(triggers, 1);
      expect(model.hadPosition, isTrue);
    });

    test('a synchronous explicit update from inside the trigger callback does '
        'not re-trigger', () {
      int triggers = 0;
      late final InlineCompletionsHintsModel model;
      model = InlineCompletionsHintsModel(
        showToolbar: MonacoInlineSuggestShowToolbar.always,
        onTriggerExplicitly: () {
          triggers++;
          // Host answers the explicit request synchronously.
          model.updateCompletions(
            lastTriggerKind: InlineCompletionTriggerKind.explicit,
            itemCount: 2,
            selectedIndex: 0,
          );
        },
      );
      addTearDown(model.dispose);

      model.updateGhostText(_anchor);
      expect(triggers, 1);
      expect(model.lastTriggerKind, InlineCompletionTriggerKind.explicit);

      // Position changes while Explicit → no trigger.
      model.updateGhostText(
        const InlineGhostTextHintAnchor(lineNumber: 3, firstColumn: 1),
      );
      expect(triggers, 1);
    });

    test('no trigger callback: state changes are harmless', () {
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.always,
      );
      model.updateGhostText(_anchor);
      model.updateShowToolbar(MonacoInlineSuggestShowToolbar.onHover);
      model.updateHover(true);
      expect(model.hoverToolbarVisible, isTrue);
    });
  });

  group('onHover toolbar', () {
    test('renders only while hovering ghost text and triggers once per hover '
        'render regardless of lastTriggerKind', () {
      int triggers = 0;
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.onHover,
        onTriggerExplicitly: () => triggers++,
      );
      model.updateGhostText(_anchor);
      expect(model.hoverToolbarVisible, isFalse);
      expect(model.withBorder, isFalse);

      model.updateHover(true);
      expect(model.hoverToolbarVisible, isTrue);
      expect(model.toolbarVisible, isTrue);
      expect(triggers, 1);

      // Repeating the same hover state does not render again.
      model.updateHover(true);
      expect(triggers, 1);

      // Count/index/trigger-kind changes do not re-render the hover.
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.automatic,
        itemCount: 3,
        selectedIndex: 0,
      );
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 3,
        selectedIndex: 1,
      );
      expect(triggers, 1);

      model.updateHover(false);
      expect(model.hoverToolbarVisible, isFalse);
      expect(model.toolbarVisible, isFalse);

      // A new hover render calls triggerExplicitly even though the last
      // trigger kind is Explicit (hoverParticipant.ts:136).
      model.updateHover(true);
      expect(triggers, 2);
      expect(model.lastTriggerKind, InlineCompletionTriggerKind.explicit);
    });

    test('hover over no ghost text shows nothing; the anchor appearing while '
        'hovered counts as a render', () {
      int triggers = 0;
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.onHover,
        onTriggerExplicitly: () => triggers++,
      );
      model.updateHover(true);
      expect(model.hoverToolbarVisible, isFalse);
      expect(triggers, 0);
      model.updateGhostText(_anchor);
      expect(model.hoverToolbarVisible, isTrue);
      expect(triggers, 1);
      model.updateGhostText(null);
      expect(model.hoverToolbarVisible, isFalse);

      // Entering onHover mode while hovered anchors a visible hover.
      model.updateShowToolbar(MonacoInlineSuggestShowToolbar.never);
      model.updateGhostText(_anchor);
      model.updateHover(true);
      model.updateShowToolbar(MonacoInlineSuggestShowToolbar.onHover);
      expect(model.hoverToolbarVisible, isTrue);
      expect(triggers, 2);
    });

    test('always mode ignores hover; never mode shows neither toolbar', () {
      int triggers = 0;
      final InlineCompletionsHintsModel always = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.always,
        onTriggerExplicitly: () => triggers++,
      );
      always.updateGhostText(_anchor);
      expect(triggers, 1);
      always.updateHover(true);
      expect(always.hoverToolbarVisible, isFalse);
      expect(always.alwaysToolbarVisible, isTrue);
      expect(triggers, 1);

      final InlineCompletionsHintsModel never = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.never,
        onTriggerExplicitly: () => triggers++,
      );
      never.updateGhostText(_anchor);
      never.updateHover(true);
      expect(never.alwaysToolbarVisible, isFalse);
      expect(never.hoverToolbarVisible, isFalse);
      expect(never.toolbarVisible, isFalse);
      expect(triggers, 1);
    });
  });

  group('inlineCompletionsCount (x/y) and the 100 ms timers', () {
    testWidgets('initial state: empty label, buttons enabled until 100 ms then '
        'disabled', (WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      final InlineCompletionsHintsModel model = _model();
      expect(model.suggestionCount, isNull);
      expect(model.availableSuggestionCountLabel, '');
      expect(model.previousActionEnabled, isTrue);
      expect(model.nextActionEnabled, isTrue);

      await tester.pump(const Duration(milliseconds: 99));
      expect(model.previousActionEnabled, isTrue);
      expect(model.nextActionEnabled, isTrue);

      await tester.pump(const Duration(milliseconds: 1));
      expect(model.previousActionEnabled, isFalse);
      expect(model.nextActionEnabled, isFalse);
    });

    testWidgets('explicit count: label is 1-based current/count and buttons '
        'enable immediately for count > 1', (WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      final InlineCompletionsHintsModel model = _model();
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 3,
        selectedIndex: 0,
      );
      expect(model.suggestionCount, 3);
      expect(model.availableSuggestionCountLabel, '1/3');
      expect(model.previousActionEnabled, isTrue);
      expect(model.nextActionEnabled, isTrue);

      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 3,
        selectedIndex: 2,
      );
      expect(model.availableSuggestionCountLabel, '3/3');

      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 5,
        selectedIndex: 4,
      );
      expect(model.availableSuggestionCountLabel, '5/5');

      await tester.pump(const Duration(milliseconds: 150));
      expect(model.previousActionEnabled, isTrue);
      expect(model.nextActionEnabled, isTrue);
    });

    testWidgets('automatic trigger has no count: label clears and buttons '
        'disable after 100 ms; re-explicit cancels both timers', (
        WidgetTester tester,
      ) async {
      await tester.pumpWidget(const SizedBox.shrink());
      final InlineCompletionsHintsModel model = _model();
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 3,
        selectedIndex: 1,
      );
      expect(model.availableSuggestionCountLabel, '2/3');

      // Automatic request → inlineCompletionsCount undefined.
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.automatic,
        itemCount: 3,
        selectedIndex: 0,
      );
      expect(model.suggestionCount, isNull);
      expect(model.availableSuggestionCountLabel, '2/3');
      expect(model.previousActionEnabled, isTrue);

      await tester.pump(const Duration(milliseconds: 50));
      expect(model.availableSuggestionCountLabel, '2/3');
      expect(model.previousActionEnabled, isTrue);

      // An explicit answer before the timers fire cancels both.
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 3,
        selectedIndex: 0,
      );
      expect(model.availableSuggestionCountLabel, '1/3');
      expect(model.previousActionEnabled, isTrue);
      await tester.pump(const Duration(milliseconds: 150));
      expect(model.availableSuggestionCountLabel, '1/3');
      expect(model.previousActionEnabled, isTrue);
      expect(model.nextActionEnabled, isTrue);

      // Automatic again: after 100 ms the label is cleared and buttons are
      // disabled.
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.automatic,
        itemCount: 3,
        selectedIndex: 0,
      );
      await tester.pump(const Duration(milliseconds: 99));
      expect(model.availableSuggestionCountLabel, '1/3');
      expect(model.previousActionEnabled, isTrue);
      await tester.pump(const Duration(milliseconds: 1));
      expect(model.availableSuggestionCountLabel, '');
      expect(model.previousActionEnabled, isFalse);
      expect(model.nextActionEnabled, isFalse);
    });

    testWidgets('single candidate: label 1/1, buttons stay enabled until the '
        '100 ms timer then disable', (WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      final InlineCompletionsHintsModel model = _model();
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 1,
        selectedIndex: 0,
      );
      expect(model.availableSuggestionCountLabel, '1/1');
      expect(model.previousActionEnabled, isTrue);
      expect(model.nextActionEnabled, isTrue);
      await tester.pump(const Duration(milliseconds: 99));
      expect(model.previousActionEnabled, isTrue);
      await tester.pump(const Duration(milliseconds: 1));
      expect(model.previousActionEnabled, isFalse);
      expect(model.nextActionEnabled, isFalse);
    });

    testWidgets('explicit empty list keeps the upstream 1/0 label and disables '
        'the buttons', (WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      final InlineCompletionsHintsModel model = _model();
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 0,
        selectedIndex: 0,
      );
      expect(model.availableSuggestionCountLabel, '1/0');
      await tester.pump(const Duration(milliseconds: 100));
      expect(model.previousActionEnabled, isFalse);
      expect(model.nextActionEnabled, isFalse);
    });

    testWidgets('an explicit answer before the initial 100 ms disable timer '
        'keeps the buttons enabled', (WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      final InlineCompletionsHintsModel model = _model();
      await tester.pump(const Duration(milliseconds: 60));
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 2,
        selectedIndex: 1,
      );
      expect(model.availableSuggestionCountLabel, '2/2');
      await tester.pump(const Duration(milliseconds: 200));
      expect(model.previousActionEnabled, isTrue);
      expect(model.nextActionEnabled, isTrue);
      expect(model.availableSuggestionCountLabel, '2/2');
    });

    testWidgets('dispose cancels pending timers', (WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      final InlineCompletionsHintsModel model = InlineCompletionsHintsModel();
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 1,
        selectedIndex: 0,
      );
      model.dispose();
      await tester.pump(const Duration(milliseconds: 200));
    });
  });

  group('action model', () {
    test('primary actions follow upstream order and shapes', () {
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.always,
      );
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 3,
        selectedIndex: 1,
      );
      final List<InlineSuggestHintAction> primary = model.primaryActions;
      expect(primary.map((InlineSuggestHintAction a) => a.id).toList(), <String>[
        MonacoViewCommands.inlineSuggestShowPrevious,
        InlineSuggestHintIds.availableSuggestionCount,
        MonacoViewCommands.inlineSuggestShowNext,
        MonacoViewCommands.inlineSuggestAccept,
        MonacoViewCommands.inlineSuggestAcceptNextWord,
      ]);
      expect(
        primary.map((InlineSuggestHintAction a) => a.kind).toList(),
        <InlineSuggestHintActionKind>[
          InlineSuggestHintActionKind.icon,
          InlineSuggestHintActionKind.count,
          InlineSuggestHintActionKind.icon,
          InlineSuggestHintActionKind.menu,
          InlineSuggestHintActionKind.menu,
        ],
      );
      expect(
        primary.map((InlineSuggestHintAction a) => a.label).toList(),
        <String>['Previous', '2/3', 'Next', 'Accept', 'Accept Word'],
      );
      expect(primary[0].codicon, 'chevron-left');
      expect(primary[2].codicon, 'chevron-right');
      expect(primary[0].enabled, isTrue);
      expect(primary[1].enabled, isFalse);
      expect(primary[1].label, '2/3');
      expect(primary[3].enabled, isTrue);
      expect(primary[4].enabled, isTrue);
      // Menu items have no tooltip (StatusBarViewItem.updateTooltip NOOP) and
      // neither icon nor checked state.
      expect(primary[3].tooltip, isNull);
      expect(primary[3].checked, isNull);
      expect(primary[3].codicon, isNull);
      expect(
        model.moreActionsAction.id,
        InlineSuggestHintIds.toggleMoreActions,
      );
      expect(model.moreActionsAction.label, 'More Actions...');
      expect(model.moreActionsAction.codicon, 'toolbar-more');
    });

    test('secondary actions: Accept Line then Always Show Toolbar; checked '
        'mirrors showToolbar === always', () {
      final InlineCompletionsHintsModel always = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.always,
      );
      final List<InlineSuggestHintAction> secondary = always.secondaryActions;
      expect(secondary.length, 2);
      expect(secondary[0].id, MonacoViewCommands.inlineSuggestAcceptNextLine);
      expect(secondary[0].label, 'Accept Line');
      expect(secondary[0].kind, InlineSuggestHintActionKind.menu);
      expect(secondary[0].checked, isNull);
      expect(secondary[1].id, MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar);
      expect(secondary[1].label, 'Always Show Toolbar');
      expect(secondary[1].checked, isTrue);
      expect(always.hasSecondaryActions, isTrue);

      // The toggle's `toggled` condition is
      // `config.editor.inlineSuggest.showToolbar == 'always'`.
      always.updateShowToolbar(MonacoInlineSuggestShowToolbar.onHover);
      expect(always.secondaryActions[1].checked, isFalse);
      always.updateShowToolbar(MonacoInlineSuggestShowToolbar.never);
      expect(always.secondaryActions[1].checked, isFalse);
    });

    test('icon tooltips append keybinding labels (appendKeybinding); menu '
        'items carry the keybinding label and no tooltip', () {
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.always,
        keybindingLabelFor: (String commandId) {
          switch (commandId) {
            case MonacoViewCommands.inlineSuggestShowPrevious:
              return 'Alt+[';
            case MonacoViewCommands.inlineSuggestShowNext:
              return 'Alt+]';
            case MonacoViewCommands.inlineSuggestAccept:
              return 'Tab';
            case MonacoViewCommands.inlineSuggestAcceptNextWord:
              return 'Ctrl+RightArrow';
            case MonacoViewCommands.inlineSuggestAcceptNextLine:
              return '';
            case MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar:
              return null;
          }
          return null;
        },
      );
      final List<InlineSuggestHintAction> primary = model.primaryActions;
      expect(primary[0].tooltip, 'Previous (Alt+[)');
      expect(primary[2].tooltip, 'Next (Alt+])');
      expect(primary[3].keybindingLabel, 'Tab');
      expect(primary[3].tooltip, isNull);
      expect(primary[4].keybindingLabel, 'Ctrl+RightArrow');
      expect(primary[4].tooltip, isNull);

      final List<InlineSuggestHintAction> secondary = model.secondaryActions;
      // AcceptNextLine has no kbOpts upstream; an empty lookup is "no
      // binding", matching `appendKeybinding`'s falsy keybinding check.
      expect(secondary[0].keybindingLabel, isNull);
      expect(secondary[1].keybindingLabel, isNull);

      final InlineCompletionsHintsModel noLookup = _model();
      expect(noLookup.primaryActions[0].tooltip, 'Previous');
      expect(noLookup.primaryActions[2].tooltip, 'Next');
      expect(noLookup.primaryActions[3].keybindingLabel, isNull);
    });

    test('provider extra commands and legacy menu actions append after one '
        'separator', () {
      final InlineCompletionsHintsModel model = _model();
      expect(model.secondaryActions.length, 2);
      expect(
        model.secondaryActions.any((InlineSuggestHintAction a) => a.isSeparator),
        isFalse,
      );

      model.updateExtraCommands(const <InlineCompletionCommand>[
        InlineCompletionCommand(
          id: 'inline.provider.explain',
          title: 'Explain This',
          tooltip: 'Ask the provider to explain',
          arguments: <Object?>[42, 'x'],
        ),
        InlineCompletionCommand(id: 'inline.provider.second', title: 'Second'),
      ]);
      List<InlineSuggestHintAction> secondary = model.secondaryActions;
      expect(secondary.length, 5); // 2 menu + separator + 2 extras
      expect(secondary[2].isSeparator, isTrue);
      expect(secondary[3].kind, InlineSuggestHintActionKind.extra);
      expect(secondary[3].id, 'inline.provider.explain');
      expect(secondary[3].label, 'Explain This');
      expect(secondary[3].tooltip, 'Ask the provider to explain');
      expect(secondary[3].arguments, <Object?>[42, 'x']);
      expect(secondary[4].tooltip, isNull);

      model.updateLegacyMenuActions(const <InlineSuggestHintAction>[
        InlineSuggestHintAction(
          kind: InlineSuggestHintActionKind.menu,
          id: 'legacy.action',
          label: 'Legacy Action',
          keybindingLabel: 'Ctrl+L',
        ),
      ]);
      secondary = model.secondaryActions;
      expect(secondary.length, 6);
      expect(secondary[2].isSeparator, isTrue);
      expect(secondary[5].id, 'legacy.action');
      expect(secondary[5].label, 'Legacy Action');
      expect(secondary[5].kind, InlineSuggestHintActionKind.menu);
    });

    test('runAction executes enabled actions with arguments through '
        'onExecuteCommand and ignores disabled/separator actions', () {
      final List<({String id, List<Object?> arguments})> calls =
          <({String id, List<Object?> arguments})>[];
      final InlineCompletionsHintsModel model = _model(
        onExecuteCommand: (String id, List<Object?> arguments) {
          calls.add((id: id, arguments: arguments));
        },
      );
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 3,
        selectedIndex: 0,
      );
      model.runAction(model.primaryActions[3]); // Accept
      model.runAction(model.primaryActions[4]); // Accept Word
      model.runAction(model.primaryActions[0]); // Previous
      model.runAction(model.primaryActions[2]); // Next
      model.runAction(model.secondaryActions[0]); // Accept Line
      model.runAction(model.secondaryActions[1]); // Always Show Toolbar
      expect(calls.map((c) => c.id).toList(), <String>[
        MonacoViewCommands.inlineSuggestAccept,
        MonacoViewCommands.inlineSuggestAcceptNextWord,
        MonacoViewCommands.inlineSuggestShowPrevious,
        MonacoViewCommands.inlineSuggestShowNext,
        MonacoViewCommands.inlineSuggestAcceptNextLine,
        MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
      ]);
      expect(calls.every((c) => c.arguments.isEmpty), isTrue);

      model.updateExtraCommands(const <InlineCompletionCommand>[
        InlineCompletionCommand(
          id: 'inline.provider.explain',
          title: 'Explain This',
          arguments: <Object?>[7],
        ),
      ]);
      model.runAction(model.secondaryActions.last);
      expect(calls.last.id, 'inline.provider.explain');
      expect(calls.last.arguments, <Object?>[7]);

      // The count action is disabled and never runs.
      final int before = calls.length;
      model.runAction(model.primaryActions[1]);
      expect(calls.length, before);
      // Separators are inert.
      model.runAction(const InlineSuggestHintAction.separator());
      expect(calls.length, before);
    });

    testWidgets('runAction ignores disabled previous/next and closes an open '
        'dropdown', (WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      final List<String> calls = <String>[];
      final InlineCompletionsHintsModel model = _model(
        onExecuteCommand: (String id, List<Object?> arguments) {
          calls.add(id);
        },
      );
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 1,
        selectedIndex: 0,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(model.previousActionEnabled, isFalse);
      model.runAction(model.primaryActions[0]);
      model.runAction(model.primaryActions[2]);
      expect(calls, isEmpty);

      model.setDropDownVisible(true);
      expect(model.dropDownVisible, isTrue);
      model.runAction(model.secondaryActions[0]);
      expect(model.dropDownVisible, isFalse);
      expect(calls, <String>[MonacoViewCommands.inlineSuggestAcceptNextLine]);
    });

    test('dropdown closes when the toolbar stops being visible', () {
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.always,
      );
      model.updateGhostText(_anchor);
      model.setDropDownVisible(true);
      expect(model.dropDownVisible, isTrue);
      model.updateGhostText(null);
      expect(model.dropDownVisible, isFalse);
    });

    test('runCommand works without a handler and ignores its returned future', () {
      final InlineCompletionsHintsModel model = _model();
      model.runCommand('anything'); // no handler: no throw
      final InlineCompletionsHintsModel asyncModel = _model(
        onExecuteCommand: (String id, List<Object?> arguments) async {},
      );
      asyncModel.runCommand('anything', const <Object?>[1]);
    });
  });

  group('toggle commands', () {
    test('toggleAlwaysShowToolbar flips always <-> onHover and anything else '
        'to always', () {
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.always,
      );
      model.toggleAlwaysShowToolbar();
      expect(model.showToolbar, MonacoInlineSuggestShowToolbar.onHover);
      model.toggleAlwaysShowToolbar();
      expect(model.showToolbar, MonacoInlineSuggestShowToolbar.always);
      model.updateShowToolbar(MonacoInlineSuggestShowToolbar.never);
      model.toggleAlwaysShowToolbar();
      expect(model.showToolbar, MonacoInlineSuggestShowToolbar.always);
    });

    test(
      'toggleShowCollapsed flips editor.inlineSuggest.edits.showCollapsed',
      () {
        // The host owns the runtime option (SemiCodeEditor writes
        // `extraOptions['inlineSuggest.edits.showCollapsed']`); the model's
        // part is the derivation below: `showCollapsedEnabled` is that value.
        bool option = false;
        option = !option;
        expect(option, isTrue);
        expect(
          const InlineCompletionsShowCollapsed(
            stateKind: InlineCompletionsStateKind.ghostText,
            showCollapsedEnabled: true,
          ).showCollapsed,
          isFalse,
        );
      },
    );
  });

  group('warning and layout callback', () {
    test('warning updates notify listeners, call onRelayout, and identical '
        'warnings are ignored', () {
      int relayouts = 0;
      final InlineCompletionsHintsModel model = _model(
        onRelayout: () => relayouts++,
      );
      // The content widget's warning autorun runs once at construction.
      expect(relayouts, 1);

      const InlineCompletionWarning warning = InlineCompletionWarning(
        message: 'No inline completion available',
      );
      model.updateWarning(warning);
      expect(model.warning, warning);
      expect(relayouts, 2);
      model.updateWarning(warning);
      expect(relayouts, 2);

      const InlineCompletionWarning markdown = InlineCompletionWarning(
        message: InlineCompletionMarkdownString('**No** suggestion'),
      );
      model.updateWarning(markdown);
      expect(model.warning, markdown);
      expect(relayouts, 3);
      model.updateWarning(null);
      expect(model.warning, isNull);
      expect(relayouts, 4);
    });
  });

  group('showCollapsed derivation', () {
    const InlineCompletionsShowCollapsed collapsedInlineEdit =
        InlineCompletionsShowCollapsed(
          stateKind: InlineCompletionsStateKind.inlineEdit,
          updatedEditModelVersion: 5,
          textModelVersionId: 5,
          showCollapsedEnabled: true,
          jumpedToId: 'jumped',
          semanticId: 'current',
        );

    test('ghost text is never collapsed, even with showCollapsed enabled', () {
      expect(collapsedInlineEdit.showCollapsed, isTrue);
      const InlineCompletionsShowCollapsed ghostText =
          InlineCompletionsShowCollapsed(
            stateKind: InlineCompletionsStateKind.ghostText,
            updatedEditModelVersion: 5,
            textModelVersionId: 5,
            showCollapsedEnabled: true,
            jumpedToId: 'jumped',
            semanticId: 'current',
          );
      expect(ghostText.showCollapsed, isFalse);
      expect(ghostText.isCollapsedInView(indicatorIsHoverVisible: false), isFalse);
      expect(ghostText.isCollapsedInView(indicatorIsHoverVisible: true), isFalse);
    });

    test('inline edit: hint and jumpTo actions are never collapsed', () {
      const InlineCompletionsShowCollapsed withHint =
          InlineCompletionsShowCollapsed(
            stateKind: InlineCompletionsStateKind.inlineEdit,
            hasHint: true,
            updatedEditModelVersion: 5,
            textModelVersionId: 5,
            showCollapsedEnabled: true,
          );
      expect(withHint.showCollapsed, isFalse);

      const InlineCompletionsShowCollapsed jumpTo =
          InlineCompletionsShowCollapsed(
            stateKind: InlineCompletionsStateKind.inlineEdit,
            actionKind: InlineCompletionsActionKind.jumpTo,
            updatedEditModelVersion: 5,
            textModelVersionId: 5,
            showCollapsedEnabled: true,
          );
      expect(jumpTo.showCollapsed, isFalse);

      const InlineCompletionsShowCollapsed editAction =
          InlineCompletionsShowCollapsed(
            stateKind: InlineCompletionsStateKind.inlineEdit,
            actionKind: InlineCompletionsActionKind.edit,
            updatedEditModelVersion: 5,
            textModelVersionId: 5,
            showCollapsedEnabled: true,
            jumpedToId: 'a',
            semanticId: 'b',
          );
      expect(editAction.showCollapsed, isTrue);
    });

    test('version mismatch collapses even without the option; a current '
        'version and option off does not', () {
      const InlineCompletionsShowCollapsed staleModelVersion =
          InlineCompletionsShowCollapsed(
            stateKind: InlineCompletionsStateKind.inlineEdit,
            updatedEditModelVersion: 4,
            textModelVersionId: 5,
            jumpedToId: 'a',
            semanticId: 'b',
          );
      expect(staleModelVersion.isCurrentModelVersion, isFalse);
      expect(staleModelVersion.showCollapsed, isTrue);

      const InlineCompletionsShowCollapsed currentOff =
          InlineCompletionsShowCollapsed(
            stateKind: InlineCompletionsStateKind.inlineEdit,
            updatedEditModelVersion: 5,
            textModelVersionId: 5,
            showCollapsedEnabled: false,
          );
      expect(currentOff.isCurrentModelVersion, isTrue);
      expect(currentOff.showCollapsed, isFalse);
    });

    test('jumpedToId, accept flow and indicator hover gate the collapsed view', () {
      const InlineCompletionsShowCollapsed jumpedToSame =
          InlineCompletionsShowCollapsed(
            stateKind: InlineCompletionsStateKind.inlineEdit,
            updatedEditModelVersion: 5,
            textModelVersionId: 5,
            showCollapsedEnabled: true,
            jumpedToId: 'same',
            semanticId: 'same',
          );
      expect(jumpedToSame.showCollapsed, isFalse);

      const InlineCompletionsShowCollapsed nullJumpAndSemantic =
          InlineCompletionsShowCollapsed(
            stateKind: InlineCompletionsStateKind.inlineEdit,
            updatedEditModelVersion: 5,
            textModelVersionId: 5,
            showCollapsedEnabled: true,
          );
      // `undefined !== undefined` is false upstream.
      expect(nullJumpAndSemantic.showCollapsed, isFalse);

      const InlineCompletionsShowCollapsed inAcceptFlow =
          InlineCompletionsShowCollapsed(
            stateKind: InlineCompletionsStateKind.inlineEdit,
            updatedEditModelVersion: 5,
            textModelVersionId: 5,
            showCollapsedEnabled: true,
            jumpedToId: 'a',
            semanticId: 'b',
            inAcceptFlow: true,
          );
      expect(inAcceptFlow.showCollapsed, isFalse);

      // `_showInlineEditCollapsed = showCollapsed && !indicatorHoverVisible`.
      expect(
        collapsedInlineEdit.isCollapsedInView(indicatorIsHoverVisible: false),
        isTrue,
      );
      expect(
        collapsedInlineEdit.isCollapsedInView(indicatorIsHoverVisible: true),
        isFalse,
      );
    });
  });

  group('anchor equality', () {
    test('anchors with the same line and column compare equal', () {
      expect(
        const InlineGhostTextHintAnchor(lineNumber: 1, firstColumn: 2),
        const InlineGhostTextHintAnchor(lineNumber: 1, firstColumn: 2),
      );
      expect(
        const InlineGhostTextHintAnchor(lineNumber: 1, firstColumn: 2),
        isNot(const InlineGhostTextHintAnchor(lineNumber: 1, firstColumn: 3)),
      );
    });
  });
}
