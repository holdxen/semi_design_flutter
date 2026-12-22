// Upstream-derived widget tests for the inline suggestion hints toolbar
// (VS Code `bfbf12b35b9`, 1.148.0,
// `src/vs/editor/contrib/inlineCompletions/browser/hintsWidget/
// inlineCompletionsHintsWidget.ts` + `.css`, `hoverParticipant.ts`,
// `controller/commands.ts`):
//
//   * `showToolbar` visibility: `always` → bordered `inlineSuggestionsHints`
//     content widget (`monaco-hover monaco-hover-content`, `withBorder`);
//     `onHover` → borderless instance rendered only while the pointer is over
//     the ghost text; `never` → nothing;
//   * toolbar order: previous, count, next (prepended primary), then the
//     `primary` menu group sorted by order/title → Accept, Accept Word;
//     secondary group → Accept Line, Always Show Toolbar inside the `...`
//     dropdown (`toolbar.toggle.more` / `toolbar-more`), with a checked
//     glyph for the toggled Always Show Toolbar item;
//   * icon actions: codicons chevron-left / chevron-right, tooltip =
//     `appendKeybinding(label, commandId)` → "Next (Alt+])";
//   * `StatusBarViewItem`: menu labels + keybinding label keycaps (8px,
//     2px 3px padding, 1px current-colour border, 3px radius, 0.6 opacity
//     wrapper, 4px left margin, 2px label margin-right); no tooltip;
//   * `availableSuggestionCount`: label `${idx + 1}/${count}` in 11px
//     disabledForeground, min-width 19, centred; cleared after 100 ms when
//     the count is undefined; previous/next enabled until 100 ms disable;
//   * warning node: `maxWidth 400`, `margin 4`, string or markdown message;
//     removed when null;
//   * theme colours: `editorHoverWidget.{background,foreground,border}` for
//     withBorder, `disabledForeground`, link `foreground`, menu colours for
//     the dropdown;
//   * extra provider commands + legacy `InlineCompletionsActions` actions
//     after a separator, executed with their arguments.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inline_completions_hints_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inline_suggest_hints.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';

const InlineGhostTextHintAnchor _anchor = InlineGhostTextHintAnchor(
  lineNumber: 2,
  firstColumn: 10,
);

Widget _host(Widget child) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 700, height: 380, child: child),
  ),
);

/// Owns the model's timer subscriptions for the lifetime of the mounted test
/// tree: Flutter's test binding unmounts the tree before checking for pending
/// timers, so this disposes the model (and cancels its 100 ms timers) there.
class _ModelOwner extends StatefulWidget {
  const _ModelOwner({required this.model, required this.child});

  final InlineCompletionsHintsModel model;
  final Widget child;

  @override
  State<_ModelOwner> createState() => _ModelOwnerState();
}

class _ModelOwnerState extends State<_ModelOwner> {
  @override
  void dispose() {
    widget.model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

InlineCompletionsHintsModel _model({
  MonacoInlineSuggestShowToolbar showToolbar =
      MonacoInlineSuggestShowToolbar.always,
  InlineSuggestHintsCommandHandler? onExecuteCommand,
  void Function()? onTriggerExplicitly,
  InlineSuggestHintsKeybindingLookup? keybindingLabelFor,
  void Function()? onRelayout,
}) {
  return InlineCompletionsHintsModel(
    showToolbar: showToolbar,
    onExecuteCommand: onExecuteCommand,
    onTriggerExplicitly: onTriggerExplicitly,
    keybindingLabelFor: keybindingLabelFor,
    onRelayout: onRelayout,
  );
}

Future<void> _mount(
  WidgetTester tester,
  InlineCompletionsHintsModel model, {
  InlineCompletionsHintsColors colors = InlineCompletionsHintsColors.dark,
  TextStyle? textStyle,
}) async {
  await tester.pumpWidget(
    _host(
      _ModelOwner(
        model: model,
        child: InlineCompletionsHintsWidget(
          model: model,
          colors: colors,
          textStyle: textStyle,
        ),
      ),
    ),
  );
}

void _showAlwaysToolbar(
  InlineCompletionsHintsModel model, {
  int count = 3,
  int index = 0,
}) {
  model.updateGhostText(_anchor);
  model.updateCompletions(
    lastTriggerKind: InlineCompletionTriggerKind.explicit,
    itemCount: count,
    selectedIndex: index,
  );
}

Finder _action(String id) => find.byKey(InlineSuggestionHintsKeys.action(id));

void main() {
  group('showToolbar visibility', () {
    testWidgets('always: bordered panel appears with ghost text; theme colours '
        'and padding match the upstream CSS', (WidgetTester tester) async {
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.always,
      );
      await _mount(
        tester,
        model,
        colors: InlineCompletionsHintsColors.fromTheme(SemiCodeTheme.vsDark),
      );
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);

      _showAlwaysToolbar(model, count: 3, index: 1);
      await tester.pump();

      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(
        tester
            .widget<InlineSuggestionHintsContentWidget>(
              find.byType(InlineSuggestionHintsContentWidget),
            )
            .withBorder,
        isTrue,
      );
      final Container panel = tester.widget<Container>(
        find.byKey(InlineSuggestionHintsKeys.panel),
      );
      expect(panel.padding, const EdgeInsets.all(4));
      final BoxDecoration decoration = panel.decoration! as BoxDecoration;
      expect(decoration.color, const Color(0xFF252526));
      final Border border = decoration.border! as Border;
      expect(border.top.color, const Color(0x33CCCCCC));
      expect(border.top.width, 1);
      expect(decoration.borderRadius, BorderRadius.circular(8));

      final Text countText = tester.widget<Text>(
        find.byKey(InlineSuggestionHintsKeys.count),
      );
      expect(countText.data, '2/3');
      expect(countText.style!.fontSize, 11);
      expect(countText.style!.color, const Color(0x80CCCCCC));

      final Text acceptText = tester.widget<Text>(
        find.descendant(
          of: _action(MonacoViewCommands.inlineSuggestAccept),
          matching: find.byType(Text),
        ),
      );
      expect(acceptText.data, 'Accept');
      expect(acceptText.style!.fontSize, 11);
      expect(acceptText.style!.color, const Color(0xFFCCCCCC));

      // Clearing the ghost text hides the panel; hadPosition stays true.
      model.updateGhostText(null);
      await tester.pump();
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
      expect(model.hadPosition, isTrue);
    });

    testWidgets('onHover: borderless panel appears only while hovering ghost '
        'text and uses the light theme text colour', (
        WidgetTester tester,
      ) async {
      int triggers = 0;
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.onHover,
        onTriggerExplicitly: () => triggers++,
      );
      await _mount(
        tester,
        model,
        colors: InlineCompletionsHintsColors.fromTheme(SemiCodeTheme.vs),
      );
      model.updateGhostText(_anchor);
      await tester.pump();
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
      expect(triggers, 0);

      model.updateHover(true);
      await tester.pump();
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(
        tester
            .widget<InlineSuggestionHintsContentWidget>(
              find.byType(InlineSuggestionHintsContentWidget),
            )
            .withBorder,
        isFalse,
      );
      final Container panel = tester.widget<Container>(
        find.byKey(InlineSuggestionHintsKeys.panel),
      );
      // The hover container supplies the background and border.
      expect(panel.decoration, isNull);
      final Text acceptText = tester.widget<Text>(
        find.descendant(
          of: _action(MonacoViewCommands.inlineSuggestAccept),
          matching: find.byType(Text),
        ),
      );
      expect(acceptText.style!.color, const Color(0xFF616161));
      expect(triggers, 1);

      model.updateHover(false);
      await tester.pump();
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
    });

    testWidgets('never: no toolbar is rendered even with ghost text and hover', (
      WidgetTester tester,
    ) async {
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.never,
      );
      await _mount(tester, model);
      model.updateGhostText(_anchor);
      model.updateHover(true);
      await tester.pump();
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
      expect(find.byType(InlineSuggestionHintsContentWidget), findsNothing);
    });

    testWidgets('always ignores hover; switching to onHover while hovered '
        'shows the borderless hover toolbar', (WidgetTester tester) async {
      final InlineCompletionsHintsModel model = _model(
        showToolbar: MonacoInlineSuggestShowToolbar.always,
      );
      await _mount(tester, model);
      _showAlwaysToolbar(model);
      await tester.pump();
      model.updateHover(true);
      await tester.pump();
      expect(
        tester
            .widget<InlineSuggestionHintsContentWidget>(
              find.byType(InlineSuggestionHintsContentWidget),
            )
            .withBorder,
        isTrue,
      );

      model.updateShowToolbar(MonacoInlineSuggestShowToolbar.onHover);
      await tester.pump();
      // Hover state was already true, so the onHover toolbar is rendered.
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      expect(
        tester
            .widget<InlineSuggestionHintsContentWidget>(
              find.byType(InlineSuggestionHintsContentWidget),
            )
            .withBorder,
        isFalse,
      );
    });
  });

  group('toolbar contents and action callbacks', () {
    testWidgets('primary actions render previous, count, next, Accept, '
        'Accept Word in upstream order with codicons; secondary actions are '
        'only in the more-actions dropdown', (WidgetTester tester) async {
      final InlineCompletionsHintsModel model = _model();
      await _mount(tester, model);
      _showAlwaysToolbar(model);
      await tester.pump();

      final List<String> ordered = <String>[
        MonacoViewCommands.inlineSuggestShowPrevious,
        InlineSuggestHintIds.availableSuggestionCount,
        MonacoViewCommands.inlineSuggestShowNext,
        MonacoViewCommands.inlineSuggestAccept,
        MonacoViewCommands.inlineSuggestAcceptNextWord,
      ];
      double previousX = -1;
      for (final String id in ordered) {
        expect(_action(id), findsOneWidget);
        final double x = tester.getTopLeft(_action(id)).dx;
        expect(x, greaterThan(previousX));
        previousX = x;
      }
      expect(
        tester.getTopLeft(find.byKey(InlineSuggestionHintsKeys.more)).dx,
        greaterThan(previousX),
      );

      CodiconIcon iconIn(String id) => tester.widget<CodiconIcon>(
        find.descendant(
          of: _action(id),
          matching: find.byType(CodiconIcon),
        ),
      );
      expect(
        iconIn(MonacoViewCommands.inlineSuggestShowPrevious).icon,
        Codicon.byName('chevron-left'),
      );
      expect(
        iconIn(MonacoViewCommands.inlineSuggestShowNext).icon,
        Codicon.byName('chevron-right'),
      );
      expect(
        tester
            .widget<CodiconIcon>(
              find.descendant(
                of: find.byKey(InlineSuggestionHintsKeys.more),
                matching: find.byType(CodiconIcon),
              ),
            )
            .icon,
        Codicon.byName('toolbar-more'),
      );

      expect(
        tester
            .widget<Text>(find.byKey(InlineSuggestionHintsKeys.count))
            .data,
        '1/3',
      );

      // Secondary actions are not in the DOM until the more menu opens.
      expect(
        _action(MonacoViewCommands.inlineSuggestAcceptNextLine),
        findsNothing,
      );
      expect(
        _action(MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar),
        findsNothing,
      );
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsNothing);

      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();
      expect(model.dropDownVisible, isTrue);
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsOneWidget);
      final Finder acceptLine = _action(
        MonacoViewCommands.inlineSuggestAcceptNextLine,
      );
      final Finder toggle = _action(
        MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
      );
      expect(acceptLine, findsOneWidget);
      expect(toggle, findsOneWidget);
      expect(
        tester.getTopLeft(acceptLine).dy,
        lessThan(tester.getTopLeft(toggle).dy),
      );
      // Always mode → the toggled action is checked; Accept Line is not.
      expect(
        find.byKey(
          InlineSuggestionHintsKeys.check(
            MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          InlineSuggestionHintsKeys.check(
            MonacoViewCommands.inlineSuggestAcceptNextLine,
          ),
        ),
        findsNothing,
      );
      expect(
        find.byKey(InlineSuggestionHintsKeys.menuSeparator),
        findsNothing,
      );
      final Container menu = tester.widget<Container>(
        find.byKey(InlineSuggestionHintsKeys.menu),
      );
      final BoxDecoration menuDecoration = menu.decoration! as BoxDecoration;
      expect(
        menuDecoration.color,
        InlineCompletionsHintsColors.dark.menuBackground,
      );

      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsNothing);
      expect(model.dropDownVisible, isFalse);
    });

    testWidgets('primary actions and dropdown items execute upstream command '
        'ids', (WidgetTester tester) async {
      final List<String> calls = <String>[];
      final InlineCompletionsHintsModel model = _model(
        onExecuteCommand: (String id, List<Object?> arguments) {
          calls.add(id);
        },
      );
      await _mount(tester, model);
      _showAlwaysToolbar(model);
      await tester.pump();

      await tester.tap(
        _action(MonacoViewCommands.inlineSuggestAccept),
      );
      await tester.pump();
      await tester.tap(
        _action(MonacoViewCommands.inlineSuggestAcceptNextWord),
      );
      await tester.pump();
      await tester.tap(
        _action(MonacoViewCommands.inlineSuggestShowPrevious),
      );
      await tester.pump();
      await tester.tap(_action(MonacoViewCommands.inlineSuggestShowNext));
      await tester.pump();
      expect(calls, <String>[
        MonacoViewCommands.inlineSuggestAccept,
        MonacoViewCommands.inlineSuggestAcceptNextWord,
        MonacoViewCommands.inlineSuggestShowPrevious,
        MonacoViewCommands.inlineSuggestShowNext,
      ]);

      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();
      await tester.tap(
        _action(MonacoViewCommands.inlineSuggestAcceptNextLine),
      );
      await tester.pump();
      expect(calls.last, MonacoViewCommands.inlineSuggestAcceptNextLine);
      // A dropdown row closes the dropdown on run.
      expect(model.dropDownVisible, isFalse);
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsNothing);

      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();
      await tester.tap(
        _action(MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar),
      );
      await tester.pump();
      expect(calls.last, MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar);
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsNothing);
    });

    testWidgets('Always Show Toolbar toggle: host handler flips the option, '
        'checked state follows, visibility follows the new mode', (
        WidgetTester tester,
      ) async {
      late final InlineCompletionsHintsModel model;
      final List<String> calls = <String>[];
      model = InlineCompletionsHintsModel(
        showToolbar: MonacoInlineSuggestShowToolbar.always,
        onExecuteCommand: (String id, List<Object?> arguments) {
          calls.add(id);
          if (id ==
              MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar) {
            model.toggleAlwaysShowToolbar();
          }
        },
      );
      await _mount(tester, model);
      _showAlwaysToolbar(model, count: 2);
      await tester.pump();
      expect(model.secondaryActions[1].checked, isTrue);

      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();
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
      await tester.pump();
      expect(calls, <String>[
        MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
      ]);
      expect(model.showToolbar, MonacoInlineSuggestShowToolbar.onHover);
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsNothing);
      // Not hovering → the hover toolbar is not visible.
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);

      model.updateHover(true);
      await tester.pump();
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();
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
      await tester.pump();
      expect(model.showToolbar, MonacoInlineSuggestShowToolbar.always);
      // Always mode: visible regardless of hover.
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsOneWidget);
      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();
      expect(
        find.byKey(
          InlineSuggestionHintsKeys.check(
            MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
          ),
        ),
        findsOneWidget,
      );
      expect(calls.length, 2);
    });
  });

  group('x/y counter and 100 ms timers', () {
    testWidgets('automatic trigger clears the counter label and disables the '
        'previous/next buttons after 100 ms', (WidgetTester tester) async {
      final List<String> calls = <String>[];
      final InlineCompletionsHintsModel model = _model(
        onExecuteCommand: (String id, List<Object?> arguments) {
          calls.add(id);
        },
      );
      await _mount(tester, model);
      model.updateGhostText(_anchor);
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 3,
        selectedIndex: 1,
      );
      await tester.pump();
      expect(
        tester
            .widget<Text>(find.byKey(InlineSuggestionHintsKeys.count))
            .data,
        '2/3',
      );

      await tester.tap(
        _action(MonacoViewCommands.inlineSuggestShowPrevious),
      );
      await tester.pump();
      await tester.tap(_action(MonacoViewCommands.inlineSuggestShowNext));
      await tester.pump();
      expect(calls, <String>[
        MonacoViewCommands.inlineSuggestShowPrevious,
        MonacoViewCommands.inlineSuggestShowNext,
      ]);

      // Automatic request: no count → the label stays for 100 ms.
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.automatic,
        itemCount: 3,
        selectedIndex: 0,
      );
      await tester.pump();
      expect(
        tester
            .widget<Text>(find.byKey(InlineSuggestionHintsKeys.count))
            .data,
        '2/3',
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        tester
            .widget<Text>(find.byKey(InlineSuggestionHintsKeys.count))
            .data,
        '2/3',
      );
      // Still enabled at 50 ms.
      await tester.tap(_action(MonacoViewCommands.inlineSuggestShowNext));
      await tester.pump();
      expect(calls.length, 3);

      await tester.pump(const Duration(milliseconds: 49));
      expect(
        tester
            .widget<Text>(find.byKey(InlineSuggestionHintsKeys.count))
            .data,
        '2/3',
      );
      await tester.pump(const Duration(milliseconds: 1));
      expect(
        tester
            .widget<Text>(find.byKey(InlineSuggestionHintsKeys.count))
            .data,
        '',
      );
      expect(model.previousActionEnabled, isFalse);
      expect(model.nextActionEnabled, isFalse);

      await tester.tap(
        _action(MonacoViewCommands.inlineSuggestShowPrevious),
      );
      await tester.pump();
      await tester.tap(_action(MonacoViewCommands.inlineSuggestShowNext));
      await tester.pump();
      expect(calls.length, 3);
    });

    testWidgets('single candidate: label 1/1, buttons stay enabled for 100 ms, '
        'then become disabled (icon opacity 0.6) and ignore taps', (
        WidgetTester tester,
      ) async {
      final List<String> calls = <String>[];
      final InlineCompletionsHintsModel model = _model(
        onExecuteCommand: (String id, List<Object?> arguments) {
          calls.add(id);
        },
      );
      await _mount(tester, model);
      model.updateGhostText(_anchor);
      model.updateCompletions(
        lastTriggerKind: InlineCompletionTriggerKind.explicit,
        itemCount: 1,
        selectedIndex: 0,
      );
      await tester.pump();
      expect(
        tester
            .widget<Text>(find.byKey(InlineSuggestionHintsKeys.count))
            .data,
        '1/1',
      );
      expect(model.previousActionEnabled, isTrue);

      // Still enabled before the 100 ms timer fires.
      await tester.tap(
        _action(MonacoViewCommands.inlineSuggestShowPrevious),
      );
      await tester.pump();
      expect(calls, <String>[
        MonacoViewCommands.inlineSuggestShowPrevious,
      ]);

      await tester.pump(const Duration(milliseconds: 100));
      expect(model.previousActionEnabled, isFalse);

      final Opacity previousOpacity = tester.widget<Opacity>(
        find.descendant(
          of: _action(MonacoViewCommands.inlineSuggestShowPrevious),
          matching: find.byType(Opacity),
        ),
      );
      expect(previousOpacity.opacity, 0.6);

      await tester.tap(
        _action(MonacoViewCommands.inlineSuggestShowPrevious),
      );
      await tester.pump();
      await tester.tap(_action(MonacoViewCommands.inlineSuggestShowNext));
      await tester.pump();
      expect(calls, <String>[
        MonacoViewCommands.inlineSuggestShowPrevious,
      ]);
    });
  });

  group('keybinding labels and tooltips', () {
    test('splitInlineSuggestKeybindingLabel recovers keycaps from formatted '
        'labels', () {
      expect(
        splitInlineSuggestKeybindingLabel('Ctrl+Shift+Z'),
        <String>['Ctrl', 'Shift', 'Z'],
      );
      expect(splitInlineSuggestKeybindingLabel('Alt+]'), <String>['Alt', ']']);
      expect(
        splitInlineSuggestKeybindingLabel('⇧⌘Z'),
        <String>['⇧', '⌘', 'Z'],
      );
      expect(splitInlineSuggestKeybindingLabel('⌥]'), <String>['⌥', ']']);
      expect(splitInlineSuggestKeybindingLabel('Tab'), <String>['Tab']);
      expect(splitInlineSuggestKeybindingLabel(''), isEmpty);
    });

    testWidgets('StatusBarViewItem-style label + keybinding keycaps; icon '
        'tooltips append the keybinding; menu items have no tooltip', (
        WidgetTester tester,
      ) async {
      final InlineCompletionsHintsModel model = _model(
        keybindingLabelFor: (String commandId) => switch (commandId) {
          MonacoViewCommands.inlineSuggestShowPrevious => 'Alt+[',
          MonacoViewCommands.inlineSuggestShowNext => 'Alt+]',
          MonacoViewCommands.inlineSuggestAccept => 'Tab',
          MonacoViewCommands.inlineSuggestAcceptNextWord => '⌥→',
          _ => null,
        },
      );
      await _mount(tester, model);
      _showAlwaysToolbar(model);
      await tester.pump();

      final Finder accept = _action(MonacoViewCommands.inlineSuggestAccept);
      expect(
        find.descendant(of: accept, matching: find.text('Accept')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: accept, matching: find.text('Tab')),
        findsOneWidget,
      );
      final Text tab = tester.widget<Text>(
        find.descendant(of: accept, matching: find.text('Tab')),
      );
      expect(tab.style!.fontSize, 8);
      expect(tab.style!.color, InlineCompletionsHintsColors.dark.foreground);
      // Keycap: 1px current-colour border, 3px radius, min-width 12.
      final Container cap = tester.widget<Container>(
        find.descendant(
          of: accept,
          matching: find.byKey(InlineSuggestionHintsKeys.keybindingKey(0)),
        ),
      );
      final BoxDecoration capDecoration = cap.decoration! as BoxDecoration;
      expect(
        (capDecoration.border! as Border).top.color,
        InlineCompletionsHintsColors.dark.foreground,
      );
      expect(capDecoration.borderRadius, BorderRadius.circular(3));
      expect(cap.constraints!.minWidth, 12);
      expect(cap.padding, const EdgeInsets.symmetric(horizontal: 3, vertical: 2));

      // mac label is split into individual keycaps.
      final Finder acceptWord = _action(
        MonacoViewCommands.inlineSuggestAcceptNextWord,
      );
      expect(
        find.descendant(of: acceptWord, matching: find.text('⌥')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: acceptWord, matching: find.text('→')),
        findsOneWidget,
      );

      // Icon actions: appendKeybinding tooltip.
      final Tooltip previousTooltip = tester.widget<Tooltip>(
        find
            .ancestor(
              of: _action(MonacoViewCommands.inlineSuggestShowPrevious),
              matching: find.byType(Tooltip),
            )
            .first,
      );
      expect(previousTooltip.message, 'Previous (Alt+[)');
      final Tooltip nextTooltip = tester.widget<Tooltip>(
        find
            .ancestor(
              of: _action(MonacoViewCommands.inlineSuggestShowNext),
              matching: find.byType(Tooltip),
            )
            .first,
      );
      expect(nextTooltip.message, 'Next (Alt+])');

      // StatusBarViewItem.updateTooltip is a NOOP: no Tooltip around menu
      // actions.
      expect(
        find.ancestor(of: accept, matching: find.byType(Tooltip)),
        findsNothing,
      );

      // Accept Line (no keybinding) renders just the label, also in the
      // dropdown.
      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();
      final Finder acceptLine = _action(
        MonacoViewCommands.inlineSuggestAcceptNextLine,
      );
      expect(
        find.descendant(of: acceptLine, matching: find.text('Accept Line')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: acceptLine,
          matching: find.byKey(InlineSuggestionHintsKeys.keybindingKey(0)),
        ),
        findsNothing,
      );
    });

    testWidgets('without keybinding lookups menu actions render only their '
        'labels', (WidgetTester tester) async {
      final InlineCompletionsHintsModel model = _model();
      await _mount(tester, model);
      _showAlwaysToolbar(model);
      await tester.pump();
      expect(
        find.byKey(InlineSuggestionHintsKeys.keybindingKey(0)),
        findsNothing,
      );
      final Finder accept = _action(MonacoViewCommands.inlineSuggestAccept);
      expect(
        find.descendant(of: accept, matching: find.byType(Text)),
        findsOneWidget,
      );
    });
  });

  group('warning message node', () {
    testWidgets('string and markdown warnings render in a 400px / margin 4 '
        'node; null removes it; onRelayout fires', (
        WidgetTester tester,
      ) async {
      int relayouts = 0;
      final InlineCompletionsHintsModel model = _model(
        onRelayout: () => relayouts++,
      );
      await _mount(tester, model);
      _showAlwaysToolbar(model);
      await tester.pump();
      expect(relayouts, 1); // construction autorun
      expect(find.byKey(InlineSuggestionHintsKeys.warning), findsNothing);

      const InlineCompletionWarning warning = InlineCompletionWarning(
        message: 'No inline completions available.',
      );
      model.updateWarning(warning);
      await tester.pump();
      expect(relayouts, 2);
      final Finder warningNode = find.byKey(InlineSuggestionHintsKeys.warning);
      expect(warningNode, findsOneWidget);
      expect(find.text('No inline completions available.'), findsOneWidget);
      final Container warningContainer = tester.widget<Container>(warningNode);
      expect(warningContainer.constraints!.maxWidth, 400);
      expect(warningContainer.margin, const EdgeInsets.all(4));

      model.updateWarning(
        const InlineCompletionWarning(
          message: InlineCompletionMarkdownString('**Bold** and `code`'),
        ),
      );
      await tester.pump();
      expect(relayouts, 3);
      final Text rich = tester.widget<Text>(
        find.descendant(of: warningNode, matching: find.byType(Text)),
      );
      expect(rich.textSpan, isNotNull);
      expect(rich.textSpan!.toPlainText(), contains('Bold'));
      expect(rich.textSpan!.toPlainText(), contains('code'));
      expect(rich.textSpan!.toPlainText(), isNot(contains('**')));

      model.updateWarning(null);
      await tester.pump();
      expect(relayouts, 4);
      expect(find.byKey(InlineSuggestionHintsKeys.warning), findsNothing);
    });
  });

  group('extra commands and legacy menu actions', () {
    testWidgets('provider commands appear after a separator and execute with '
        'their arguments; legacy menu actions append after them', (
        WidgetTester tester,
      ) async {
      final List<({String id, List<Object?> arguments})> calls =
          <({String id, List<Object?> arguments})>[];
      final InlineCompletionsHintsModel model = _model(
        onExecuteCommand: (String id, List<Object?> arguments) {
          calls.add((id: id, arguments: arguments));
        },
      );
      await _mount(tester, model);
      _showAlwaysToolbar(model);
      await tester.pump();

      // Built-in secondary actions only: no separator.
      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();
      expect(
        find.byKey(InlineSuggestionHintsKeys.menuSeparator),
        findsNothing,
      );
      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();

      model.updateExtraCommands(const <InlineCompletionCommand>[
        InlineCompletionCommand(
          id: 'inline.provider.explain',
          title: 'Explain This',
          tooltip: 'Ask the provider to explain',
          arguments: <Object?>[42, 'x'],
        ),
        InlineCompletionCommand(
          id: 'inline.provider.other',
          title: 'Other Command',
        ),
      ]);
      model.updateLegacyMenuActions(const <InlineSuggestHintAction>[
        InlineSuggestHintAction(
          kind: InlineSuggestHintActionKind.menu,
          id: 'legacy.action',
          label: 'Legacy Action',
          keybindingLabel: 'Ctrl+L',
        ),
      ]);
      await tester.pump();

      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();
      final Finder separator = find.byKey(
        InlineSuggestionHintsKeys.menuSeparator,
      );
      expect(separator, findsOneWidget);
      final double separatorY = tester.getTopLeft(separator).dy;
      expect(
        tester
                .getTopLeft(
                  _action(
                    MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
                  ),
                )
                .dy <
            separatorY,
        isTrue,
      );
      expect(
        separatorY <
            tester.getTopLeft(_action('inline.provider.explain')).dy,
        isTrue,
      );
      expect(
        tester.getTopLeft(_action('inline.provider.explain')).dy <
            tester.getTopLeft(_action('inline.provider.other')).dy,
        isTrue,
      );
      expect(
        tester.getTopLeft(_action('inline.provider.other')).dy <
            tester.getTopLeft(_action('legacy.action')).dy,
        isTrue,
      );
      expect(
        find.descendant(
          of: _action('inline.provider.explain'),
          matching: find.text('Explain This'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _action('legacy.action'),
          matching: find.text('Legacy Action'),
        ),
        findsOneWidget,
      );
      // `Ctrl+L` is split into two keycaps by KeybindingLabel.
      expect(
        find.descendant(
          of: _action('legacy.action'),
          matching: find.text('Ctrl'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _action('legacy.action'),
          matching: find.text('L'),
        ),
        findsOneWidget,
      );

      await tester.tap(_action('inline.provider.explain'));
      await tester.pump();
      expect(calls.length, 1);
      expect(calls.single.id, 'inline.provider.explain');
      expect(calls.single.arguments, <Object?>[42, 'x']);
      expect(model.dropDownVisible, isFalse);
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsNothing);

      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();
      await tester.tap(_action('legacy.action'));
      await tester.pump();
      expect(calls.length, 2);
      expect(calls.last.id, 'legacy.action');
      expect(calls.last.arguments, isEmpty);
    });

    testWidgets('clearing the ghost text closes an open dropdown and hides '
        'the toolbar', (WidgetTester tester) async {
      final InlineCompletionsHintsModel model = _model();
      await _mount(tester, model);
      _showAlwaysToolbar(model);
      await tester.pump();
      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();
      expect(model.dropDownVisible, isTrue);
      expect(find.byKey(InlineSuggestionHintsKeys.menu), findsOneWidget);

      model.updateGhostText(null);
      await tester.pump();
      expect(model.dropDownVisible, isFalse);
      expect(find.byKey(InlineSuggestionHintsKeys.panel), findsNothing);
    });
  });

  group('theme colours', () {
    test('fromTheme resolves editorHoverWidget, disabledForeground, link and '
        'menu colours from the dark/light registry maps', () {
      final InlineCompletionsHintsColors dark =
          InlineCompletionsHintsColors.fromTheme(SemiCodeTheme.vsDark);
      expect(dark.background, const Color(0xFF252526));
      expect(dark.foreground, const Color(0xFFCCCCCC));
      expect(dark.border, const Color(0x33CCCCCC));
      expect(dark.disabledForeground, const Color(0x80CCCCCC));
      expect(dark.linkColor, const Color(0xFFCCCCCC));
      expect(dark.menuBackground, const Color(0xFF3C3C3C));
      expect(dark.menuForeground, const Color(0xFFF0F0F0));
      expect(dark.menuBorder, const Color(0x33CCCCCC));
      expect(dark.menuSelectionBackground, const Color(0xFF04395E));
      expect(dark.menuSelectionForeground, const Color(0xFFFFFFFF));
      expect(dark.menuSeparatorBackground, const Color(0x33CCCCCC));

      final InlineCompletionsHintsColors light =
          InlineCompletionsHintsColors.fromTheme(SemiCodeTheme.vs);
      expect(light.background, const Color(0xFFF3F3F3));
      expect(light.foreground, const Color(0xFF616161));
      expect(light.border, const Color(0x33616161));
      expect(light.disabledForeground, const Color(0x80616161));
      expect(light.linkColor, const Color(0xFF616161));
      expect(light.menuBackground, const Color(0xFFFFFFFF));
      expect(light.menuForeground, const Color(0xFF616161));
      expect(light.menuBorder, const Color(0x33616161));
      expect(light.menuSelectionBackground, const Color(0xFF0060C0));
      expect(light.menuSelectionForeground, const Color(0xFFFFFFFF));
      expect(light.menuSeparatorBackground, const Color(0x33616161));
    });

    test('legacy themes without a resolved colour map fall back by background '
        'luminance', () {
      final InlineCompletionsHintsColors darkLegacy =
          InlineCompletionsHintsColors.fromTheme(
            SemiCodeTheme.fromColors(0xFF1E1E1E, 0xFFD4D4D4),
          );
      expect(darkLegacy.background, InlineCompletionsHintsColors.dark.background);
      expect(darkLegacy.foreground, InlineCompletionsHintsColors.dark.foreground);

      final InlineCompletionsHintsColors lightLegacy =
          InlineCompletionsHintsColors.fromTheme(
            SemiCodeTheme.fromColors(0xFFFFFFFF, 0xFF000000),
          );
      expect(lightLegacy.background, InlineCompletionsHintsColors.light.background);
      expect(lightLegacy.foreground, InlineCompletionsHintsColors.light.foreground);
    });

    testWidgets('a custom theme supplied by the host drives the panel colours', (
      WidgetTester tester,
    ) async {
      final SemiCodeTheme custom = SemiCodeTheme.fromThemeColors(<String, int>{
        'editor.background': 0xFF101010,
        'editor.foreground': 0xFFEEEEEE,
        'editorHoverWidget.background': 0xFF112233,
        'editorHoverWidget.foreground': 0xFFAABBCC,
        'editorHoverWidget.border': 0xFF445566,
        'disabledForeground': 0xFF778899,
        'foreground': 0xFFAABBCC,
        'menu.background': 0xFF222222,
        'menu.foreground': 0xFFDDDDDD,
        'menu.selectionBackground': 0xFF334455,
        'menu.selectionForeground': 0xFFEEEEEE,
        'menu.separatorBackground': 0xFF556677,
      });
      final InlineCompletionsHintsColors colors =
          InlineCompletionsHintsColors.fromTheme(custom);
      final InlineCompletionsHintsModel model = _model();
      await _mount(tester, model, colors: colors);
      _showAlwaysToolbar(model);
      await tester.pump();

      final Container panel = tester.widget<Container>(
        find.byKey(InlineSuggestionHintsKeys.panel),
      );
      final BoxDecoration decoration = panel.decoration! as BoxDecoration;
      expect(decoration.color, const Color(0xFF112233));
      expect(
        (decoration.border! as Border).top.color,
        const Color(0xFF445566),
      );
      final Text countText = tester.widget<Text>(
        find.byKey(InlineSuggestionHintsKeys.count),
      );
      expect(countText.style!.color, const Color(0xFF778899));
      final Text acceptText = tester.widget<Text>(
        find.descendant(
          of: _action(MonacoViewCommands.inlineSuggestAccept),
          matching: find.byType(Text),
        ),
      );
      expect(acceptText.style!.color, const Color(0xFFAABBCC));

      await tester.tap(find.byKey(InlineSuggestionHintsKeys.more));
      await tester.pump();
      final Container menu = tester.widget<Container>(
        find.byKey(InlineSuggestionHintsKeys.menu),
      );
      expect(
        (menu.decoration! as BoxDecoration).color,
        const Color(0xFF222222),
      );
    });
  });
}
