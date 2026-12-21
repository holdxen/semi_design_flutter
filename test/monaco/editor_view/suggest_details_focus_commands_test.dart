// Widget-level expectations for the wave-116 suggest details focus work
// (MON-F-56): `toggleSuggestionFocus`, `suggestWidgetCopy`, and the keys that
// reach the details pane.
//
// Upstream sources (VS Code `bfbf12b35b9`, 1.148.0; used as the expectation,
// never the port):
//  * `contrib/suggest/browser/suggestController.ts:739-741`
//    `toggleSuggestionFocus() -> widget.toggleDetailsFocus()`.
//  * `:1050-1062` `toggleSuggestionFocus` command: precondition
//    `SuggestContext.Visible` (false -> command does not run), `kbExpr`
//    `textInputFocus`, weight `EditorContrib + 90`, CtrlCmd+Alt+Space / mac
//    WinCtrl+Alt+Space.
//  * `:1119-1135` `suggestWidgetCopy`: precondition + `kbExpr`
//    `SuggestContext.DetailsFocused`, weight `EditorContrib + 90 + 10`,
//    CtrlCmd+C (Windows secondary CtrlCmd+Insert, #207014); run body
//    `document.execCommand('copy')` — i.e. it copies the details pane's DOM
//    text selection, not the whole details text and not the editor selection.
//  * `suggestWidget.ts:712-725` `toggleDetailsFocus`: `State.Details` ->
//    list (`_list.setFocus`), `State.Open` -> `State.Details`
//    (`_setState(State.Details)` then `toggleDetails(true)` when the sticky
//    details preference is off, else `this._details.widget.focus()`).
//    `Frozen`/`Loading`/`Empty`/`Hidden` have no branch.
//  * `suggestWidget.ts:307-310` `DetailsFocused` from
//    `dom.trackFocus(this._details.widget.domNode)`.
//  * `suggestWidget.ts:338-343` `_onEditorMouseDown`: clicking inside the
//    details DOM focuses `this._details.widget.domNode`.
//  * `suggestWidgetDetails.ts:194-195,260-262` the details DOM node is
//    `userSelect = 'text'`, `tabIndex = -1`, focused via `.focus()`.
//  * `4e1f33661de` removed the old `widget.onDetailsKeyDown` handler
//    (which refocused the editor on every non-modifier key and swallowed
//    Ctrl/Cmd+C); `suggestWidget.ts:312-314` only re-emits the now-unconsumed
//    event. Every other suggest keybinding uses `textInputFocus`, false once
//    DOM focus is in the details pane. So Escape / Up / Down / PageUp /
//    PageDown have no suggest-specific handler at HEAD; only the copy
//    keybinding is live.
//
// The tests run on a Material host (`MaterialApp`) because the port makes the
// details text selectable through Flutter's `SelectionArea`, which needs
// `MaterialLocalizations` and an `Overlay`; bare hosts keep a non-selectable
// pane so the editor keeps working without Material.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      // Wide enough for the 420px suggest panel plus its 220px details pane.
      child: SizedBox(width: 760, height: 300, child: child),
    ),
  ),
);

Finder get _suggestWidget =>
    find.byKey(const ValueKey<String>('monaco-suggest'));

Finder get _details =>
    find.byKey(const ValueKey<String>('monaco-suggest-details'));

/// The detail line rendered inside the details pane (the list rows also show
/// inline details, so the pane's copy must be addressed specifically).
Finder get _detailsDetailText =>
    find.descendant(of: _details, matching: find.text('local variable'));

class _ItemsProvider implements CompletionProvider {
  _ItemsProvider(this.items);
  final List<CompletionItem> items;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(items: items);
}

typedef _Harness = ({
  MonacoEditorController controller,
  FocusNode focus,
  SemiCodeEditorStateOf state,
});

Future<_Harness> _mount(
  WidgetTester tester, {
  required CompletionService service,
  String text = '',
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(
      // Only the registered test provider should contribute items.
      wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      readOnly: false,
    ),
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        completionService: service,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (
    controller: controller,
    focus: focus,
    state: tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
  );
}

CompletionService _serviceWith(List<CompletionItem> items) {
  final CompletionService service = CompletionService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _ItemsProvider(items),
  );
  return service;
}

const List<CompletionItem> _expandableItems = <CompletionItem>[
  CompletionItem(
    label: 'alpha',
    insertText: 'alpha',
    detail: 'local variable',
    documentation: 'The alpha value.',
  ),
  CompletionItem(
    label: 'beta',
    insertText: 'beta',
    detail: 'second detail',
    documentation: 'The beta value.',
  ),
];

/// `TriggerSuggestAction` (Ctrl + Space): an explicit invocation.
Future<void> _triggerSuggest(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.space);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Future<_Harness> _mountWithSuggest(
  WidgetTester tester,
  List<CompletionItem> items, {
  String text = 'a',
}) async {
  final _Harness harness = await _mount(
    tester,
    service: _serviceWith(items),
    text: text,
  );
  harness.controller.setSelections(<Selection>[
    Selection.collapsed(Position(1, text.length + 1)),
  ]);
  await tester.pump();
  await _triggerSuggest(tester);
  expect(_suggestWidget, findsOneWidget);
  return harness;
}

/// Opens the details pane and moves focus into it through the command under
/// test, then lets the post-frame focus request settle.
Future<void> _focusDetails(WidgetTester tester, _Harness harness) async {
  expect(
    harness.controller.executeCommand(MonacoViewCommands.toggleSuggestionFocus),
    isTrue,
  );
  await tester.pump();
  await tester.pump();
  expect(_details, findsOneWidget);
  expect(
    harness.state.suggestContextKeysForTest()['suggestWidgetDetailsFocused'],
    isTrue,
  );
}

Future<void> _pressChord(
  WidgetTester tester, {
  bool ctrl = false,
  bool meta = false,
  bool alt = false,
  required LogicalKeyboardKey key,
}) async {
  if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (meta) await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
  if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyEvent(key);
  if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  if (meta) await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

/// Drags the mouse across [target] (a rendered details text) from its left
/// edge to its right edge, selecting (at least part of) that text through the
/// pane's `SelectionArea`.
Future<void> _selectWithMouse(WidgetTester tester, Finder target) async {
  final Rect rect = tester.getRect(target);
  // The details pane is only as tall as the list (one row in this test), so
  // the first detail line can be taller than the scroll viewport; drag inside
  // the visible top of the line rather than at its clipped vertical centre.
  final double y = rect.top + 2;
  final TestGesture gesture = await tester.startGesture(
    Offset(rect.left + 1, y),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  for (int step = 1; step <= 8; step++) {
    await gesture.moveTo(
      Offset(rect.left + 1 + (rect.width - 2) * step / 8, y),
    );
    await tester.pump();
  }
  await gesture.up();
  await tester.pump();
}

List<String> _clipboardWrites(List<MethodCall> calls) => <String>[
  for (final MethodCall call in calls)
    if (call.method == 'Clipboard.setData')
      (call.arguments as Map<Object?, Object?>)['text']! as String,
];

/// Sets the platform the editor sees for the duration of [body] and restores
/// it before the test body returns (flutter_test's invariant check requires
/// `debugDefaultTargetPlatformOverride` to be unset when the body ends).
Future<void> _onPlatform(
  TargetPlatform platform,
  Future<void> Function() body,
) async {
  final TargetPlatform? previous = debugDefaultTargetPlatformOverride;
  debugDefaultTargetPlatformOverride = platform;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = previous;
  }
}

void main() {
  final List<MethodCall> clipboardCalls = <MethodCall>[];

  setUp(() {
    clipboardCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (
          MethodCall call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            clipboardCalls.add(call);
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  // ------------------------------------------------- toggleSuggestionFocus --

  testWidgets('toggleSuggestionFocus requires a visible suggest widget', (
    WidgetTester tester,
  ) async {
    await _onPlatform(TargetPlatform.linux, () async {
      final _Harness harness = await _mount(
        tester,
        service: _serviceWith(_expandableItems),
        text: 'a',
      );
      await tester.pump();
      expect(_suggestWidget, findsNothing);
      // Upstream precondition `SuggestContext.Visible` fails -> the handler
      // returns before touching focus or the details preference. (The port's
      // `executeCommand` reports true for any registered command; its view
      // handler's `false` return only drives keybinding fallthrough, so
      // assert the state instead of the return value.)
      harness.controller.executeCommand(
        MonacoViewCommands.toggleSuggestionFocus,
      );
      await tester.pump();
      expect(_details, findsNothing);
      expect(harness.focus.hasFocus, isTrue);
      expect(
        harness.state
            .suggestContextKeysForTest()['suggestWidgetDetailsFocused'],
        isFalse,
      );
    });
  });

  testWidgets(
    'toggleSuggestionFocus opens the details pane, focuses it, and toggles '
    'back to the list',
    (WidgetTester tester) async {
      await _onPlatform(TargetPlatform.linux, () async {
        final _Harness harness = await _mountWithSuggest(
          tester,
          _expandableItems,
        );
        expect(_details, findsNothing);
        expect(
          harness.state
              .suggestContextKeysForTest()['suggestWidgetDetailsFocused'],
          isFalse,
        );

        // `State.Open` -> `State.Details`: `toggleDetailsFocus` calls
        // `toggleDetails(true)` when details are not visible, which renders
        // the pane and focuses it (`suggestWidget.ts:718-723`).
        await _focusDetails(tester, harness);
        final Map<String, Object?> focused = harness.state
            .suggestContextKeysForTest();
        expect(focused['suggestWidgetDetailsVisible'], isTrue);
        expect(focused['suggestWidgetDetailsFocused'], isTrue);
        expect(harness.focus.hasFocus, isFalse);
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'monaco-suggest-details',
        );

        // `State.Details` -> list: `_list.setFocus(this._list.getFocus())`,
        // `_setState(State.Open)`; the details stay visible.
        expect(
          harness.controller.executeCommand(
            MonacoViewCommands.toggleSuggestionFocus,
          ),
          isTrue,
        );
        await tester.pump();
        final Map<String, Object?> backToList = harness.state
            .suggestContextKeysForTest();
        expect(backToList['suggestWidgetDetailsFocused'], isFalse);
        expect(backToList['suggestWidgetDetailsVisible'], isTrue);
        expect(_details, findsOneWidget);
        expect(harness.focus.hasFocus, isTrue);
        expect(harness.focus.hasPrimaryFocus, isTrue);
      });
    },
  );

  testWidgets(
    'toggleSuggestionFocus leaves the list focused when the item cannot '
    'expand',
    (WidgetTester tester) async {
      await _onPlatform(TargetPlatform.linux, () async {
        final _Harness harness = await _mountWithSuggest(
          tester,
          const <CompletionItem>[
            CompletionItem(label: 'alpha', insertText: 'alpha'),
          ],
        );
        // `toggleDetails(true)` needs `canExpandCompletionItem` (or explain
        // mode); an unexpandable item has no details DOM to focus (the empty
        // `.suggest-details.no-docs` is `display: none`, so `focus()` cannot
        // move `DetailsFocused`).
        expect(
          harness.controller.executeCommand(
            MonacoViewCommands.toggleSuggestionFocus,
          ),
          isTrue,
        );
        await tester.pump();
        await tester.pump();
        expect(_details, findsNothing);
        expect(
          harness.state
              .suggestContextKeysForTest()['suggestWidgetDetailsFocused'],
          isFalse,
        );
        expect(harness.focus.hasFocus, isTrue);
      });
    },
  );

  testWidgets(
    'Ctrl+Alt+Space toggles from the list into the details pane; the chord is '
    'not bound once details owns focus (textInputFocus is false)',
    (WidgetTester tester) async {
      await _onPlatform(TargetPlatform.linux, () async {
        final _Harness harness = await _mountWithSuggest(
          tester,
          _expandableItems,
        );
        expect(_details, findsNothing);
        // `toggleSuggestionFocus` primary chord; `when` is
        // `suggestWidgetVisible && textInputFocus` (true for the list).
        await _pressChord(
          tester,
          ctrl: true,
          alt: true,
          key: LogicalKeyboardKey.space,
        );
        await tester.pump();
        await tester.pump();
        expect(_details, findsOneWidget);
        final Map<String, Object?> keys = harness.state
            .suggestContextKeysForTest();
        expect(keys['suggestWidgetDetailsFocused'], isTrue);
        expect(harness.focus.hasFocus, isFalse);

        // Once the details pane owns focus `textInputFocus` is false, so the
        // same chord no longer matches `toggleSuggestionFocus`
        // (`suggestController.ts:1056-1061`); details stay focused.
        await _pressChord(
          tester,
          ctrl: true,
          alt: true,
          key: LogicalKeyboardKey.space,
        );
        await tester.pump();
        expect(
          harness.state
              .suggestContextKeysForTest()['suggestWidgetDetailsFocused'],
          isTrue,
        );
        expect(_details, findsOneWidget);
        expect(harness.focus.hasFocus, isFalse);
      });
    },
  );

  // ----------------------------------------------------- suggestWidgetCopy --

  testWidgets(
    'suggestWidgetCopy is gated on details focus and copies nothing without '
    'a selection',
    (WidgetTester tester) async {
      await _onPlatform(TargetPlatform.linux, () async {
        final _Harness harness = await _mountWithSuggest(
          tester,
          _expandableItems,
        );
        await tester.pump();
        // `toggleSuggestionDetails` opens the pane but leaves the list focused.
        expect(
          harness.controller.executeCommand(
            MonacoViewCommands.toggleSuggestionDetails,
          ),
          isTrue,
        );
        await tester.pump();
        expect(_details, findsOneWidget);
        expect(
          harness.state
              .suggestContextKeysForTest()['suggestWidgetDetailsFocused'],
          isFalse,
        );
        // Precondition `SuggestContext.DetailsFocused` fails -> the handler
        // returns false (no copy). `executeCommand` itself reports true for
        // any registered command, so observe the clipboard.
        harness.controller.executeCommand(MonacoViewCommands.suggestWidgetCopy);
        await tester.pump();
        expect(_clipboardWrites(clipboardCalls), isEmpty);

        await _focusDetails(tester, harness);
        // The command runs, but `document.execCommand('copy')` with no
        // selection leaves the clipboard untouched.
        expect(
          harness.controller.executeCommand(
            MonacoViewCommands.suggestWidgetCopy,
          ),
          isTrue,
        );
        await tester.pump();
        expect(_clipboardWrites(clipboardCalls), isEmpty);
      });
    },
  );

  testWidgets(
    'Ctrl+C copies the selected details text only while the details pane is '
    'focused',
    (WidgetTester tester) async {
      await _onPlatform(TargetPlatform.linux, () async {
        final _Harness harness = await _mountWithSuggest(
          tester,
          _expandableItems,
        );
        await _focusDetails(tester, harness);

        expect(_detailsDetailText, findsOneWidget);
        clipboardCalls.clear();
        await _selectWithMouse(tester, _detailsDetailText);
        // The selection gesture focuses the SelectableRegion inside the
        // details Focus subtree, so the details pane still reports focus.
        expect(
          harness.state
              .suggestContextKeysForTest()['suggestWidgetDetailsFocused'],
          isTrue,
        );

        // `suggestWidgetCopy` primary chord (Linux: Ctrl+C).
        await _pressChord(tester, ctrl: true, key: LogicalKeyboardKey.keyC);
        final List<String> copied = _clipboardWrites(clipboardCalls);
        expect(copied, hasLength(1));
        expect(copied.single, isNotEmpty);
        // It is the selected text from the details pane, not the whole pane
        // and not the editor document.
        expect('local variable'.contains(copied.single), isTrue);
        expect(copied.single, isNot('local variable\nThe alpha value.'));

        // The same command also runs through `controller.executeCommand`.
        clipboardCalls.clear();
        expect(
          harness.controller.executeCommand(
            MonacoViewCommands.suggestWidgetCopy,
          ),
          isTrue,
        );
        expect(_clipboardWrites(clipboardCalls), <String>[copied.single]);

        // Back to the list: the details command's precondition fails, and the
        // Ctrl+C key no longer copies details text.
        expect(
          harness.controller.executeCommand(
            MonacoViewCommands.toggleSuggestionFocus,
          ),
          isTrue,
        );
        await tester.pump();
        expect(harness.focus.hasFocus, isTrue);
        clipboardCalls.clear();
        // Precondition fails -> no copy (return value stays true because the
        // command is registered; observe the clipboard).
        harness.controller.executeCommand(MonacoViewCommands.suggestWidgetCopy);
        await tester.pump();
        expect(_clipboardWrites(clipboardCalls), isEmpty);
        await _pressChord(tester, ctrl: true, key: LogicalKeyboardKey.keyC);
        for (final String text in _clipboardWrites(clipboardCalls)) {
          expect(text.contains('local variable'), isFalse);
          expect(text.contains('alpha value'), isFalse);
        }
      });
    },
  );

  testWidgets('Cmd+C copies details text on macOS (CtrlCmd = Cmd)', (
    WidgetTester tester,
  ) async {
    await _onPlatform(TargetPlatform.macOS, () async {
      final _Harness harness = await _mountWithSuggest(
        tester,
        _expandableItems,
      );
      await _focusDetails(tester, harness);
      clipboardCalls.clear();
      await _selectWithMouse(tester, _detailsDetailText);
      expect(
        harness.state
            .suggestContextKeysForTest()['suggestWidgetDetailsFocused'],
        isTrue,
      );
      // Plain Ctrl+C is not the CtrlCmd chord on macOS and is not bound to
      // `suggestWidgetCopy`.
      await _pressChord(tester, ctrl: true, key: LogicalKeyboardKey.keyC);
      expect(_clipboardWrites(clipboardCalls), isEmpty);
      await _pressChord(tester, meta: true, key: LogicalKeyboardKey.keyC);
      final List<String> copied = _clipboardWrites(clipboardCalls);
      expect(copied, hasLength(1));
      expect('local variable'.contains(copied.single), isTrue);
    });
  });

  testWidgets('Windows Ctrl+Insert copies details text (VS Code #207014)', (
    WidgetTester tester,
  ) async {
    await _onPlatform(TargetPlatform.windows, () async {
      final _Harness harness = await _mountWithSuggest(
        tester,
        _expandableItems,
      );
      await _focusDetails(tester, harness);
      clipboardCalls.clear();
      await _selectWithMouse(tester, _detailsDetailText);
      await _pressChord(tester, ctrl: true, key: LogicalKeyboardKey.insert);
      final List<String> copied = _clipboardWrites(clipboardCalls);
      expect(copied, hasLength(1));
      expect('local variable'.contains(copied.single), isTrue);
    });
  });

  // ------------------------------------------------ details keydown handling --

  testWidgets(
    'details focus owns only the copy key: Escape / arrows / Enter do not '
    'close, refocus, or accept',
    (WidgetTester tester) async {
      await _onPlatform(TargetPlatform.linux, () async {
        final _Harness harness = await _mountWithSuggest(
          tester,
          _expandableItems,
        );
        await _focusDetails(tester, harness);

        // Upstream HEAD has no suggest handler for Escape and the hide command
        // is gated on `textInputFocus` (false here), so Escape neither hides
        // the widget nor moves focus back to the list.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(_suggestWidget, findsOneWidget);
        expect(_details, findsOneWidget);
        Map<String, Object?> keys = harness.state.suggestContextKeysForTest();
        expect(keys['suggestWidgetDetailsFocused'], isTrue);
        expect(harness.focus.hasFocus, isFalse);

        // ArrowDown is not list navigation while the details pane owns
        // focus: it scrolls the details body (browser default) and keeps
        // focus there; the focused list item stays `alpha`.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(_suggestWidget, findsOneWidget);
        expect(_details, findsOneWidget);
        keys = harness.state.suggestContextKeysForTest();
        expect(keys['suggestWidgetDetailsFocused'], isTrue);
        expect(harness.focus.hasFocus, isFalse);
        expect(
          tester.getSemantics(
            find.byKey(const ValueKey<String>('monaco-suggest-item-0')),
          ),
          isSemantics(isSelected: true),
        );

        // Enter does not accept the suggestion: the document keeps its text.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(harness.controller.value, 'a');
        expect(_suggestWidget, findsOneWidget);
        keys = harness.state.suggestContextKeysForTest();
        expect(keys['suggestWidgetDetailsFocused'], isTrue);
      });
    },
  );

  testWidgets('PageDown / PageUp scroll the details body without leaving it', (
    WidgetTester tester,
  ) async {
    await _onPlatform(TargetPlatform.linux, () async {
      // Enough documentation to make the pane scroll.
      final _Harness harness = await _mountWithSuggest(tester, <CompletionItem>[
        CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          detail: 'local variable',
          documentation: 'The alpha value. ' * 20,
        ),
      ]);
      await _focusDetails(tester, harness);
      // Read the scroll position through the rendered Scrollable instead of
      // touching the private controller.
      final ScrollableState scrollable = tester.state<ScrollableState>(
        find.descendant(of: _details, matching: find.byType(Scrollable)),
      );
      final double before = scrollable.position.pixels;
      expect(scrollable.position.maxScrollExtent, greaterThan(0));

      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pump();
      expect(scrollable.position.pixels, greaterThan(before));
      expect(
        harness.state
            .suggestContextKeysForTest()['suggestWidgetDetailsFocused'],
        isTrue,
      );
      expect(harness.focus.hasFocus, isFalse);

      final double afterPageDown = scrollable.position.pixels;
      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pump();
      expect(scrollable.position.pixels, lessThan(afterPageDown));
      expect(harness.focus.hasFocus, isFalse);
      expect(_details, findsOneWidget);
    });
  });

  testWidgets('clicking inside the details pane focuses it', (
    WidgetTester tester,
  ) async {
    await _onPlatform(TargetPlatform.linux, () async {
      final _Harness harness = await _mountWithSuggest(
        tester,
        _expandableItems,
      );
      expect(
        harness.controller.executeCommand(
          MonacoViewCommands.toggleSuggestionDetails,
        ),
        isTrue,
      );
      await tester.pump();
      expect(_details, findsOneWidget);
      expect(harness.focus.hasFocus, isTrue);
      expect(
        harness.state
            .suggestContextKeysForTest()['suggestWidgetDetailsFocused'],
        isFalse,
      );

      // `_onEditorMouseDown` (`suggestWidget.ts:338-343`): clicking inside the
      // details DOM focuses the details widget.
      await tester.tap(_detailsDetailText);
      await tester.pump();
      expect(
        harness.state
            .suggestContextKeysForTest()['suggestWidgetDetailsFocused'],
        isTrue,
      );
      expect(harness.focus.hasFocus, isFalse);
      expect(_suggestWidget, findsOneWidget);
    });
  });
}
