// wave164 Task L: keyboard focus / Tab navigation of hover rows.
//
// Upstream sources (used as the expectation, never the port):
//  * `src/vs/editor/contrib/hover/browser/contentHoverRendered.ts:338-350`
//      `_createListenersForPart`: every rendered part's `hoverElement` gets
//      `element.tabIndex = 0` (it is in the tab ring); `FOCUS_IN` sets
//      `_focusedHoverPartIndex = index`, `FOCUS_OUT` resets it to -1.
//  * `contentHoverRendered.ts:372-378` `focusHoverPartWithIndex(index)`:
//      `this._renderedParts[index].hoverElement.focus()`.
//  * `contentHoverRendered.ts:441-447` `updateHoverVerbosityLevel`:
//      after updating, `if (focus) { if (index >= 0) focusHoverPartWithIndex(
//      index); else this._context.focus(); }`.
//  * `contentHoverWidgetWrapper.ts:353-360` `focus()`: a hover with one
//      rendered part focuses that part (`focusHoverPartWithIndex(0)`),
//      otherwise the `.monaco-hover` container is focused.
//  * `contentHoverWidget.ts:350-352` `show()`: `if (renderedHover.shouldFocus)
//      this._hover.containerDomNode.focus()`; `:370-377` `hide()`:
//      `hoverStoleFocus = this._renderedHover.shouldFocus ||
//      this._hoverFocusedKey.get()` -> `this._editor.focus()`;
//      `:91-96` `dom.trackFocus(this._resizableNode.domNode)` drives the
//      `hoverFocused` context key.
//  * `src/vs/editor/contrib/hover/browser/hoverActions.ts:28-107`
//      `ShowOrFocusHoverAction` (`editor.action.showHover`, Ctrl/Cmd+K
//      Ctrl/Cmd+I): `{ focus?: 'noAutoFocus' | 'focusIfVisible' |
//      'autoFocusImmediately' | boolean }`, default `focusIfVisible`; while
//      visible, anything but `noAutoFocus` focuses the hover, otherwise it
//      shows at the caret with
//      `focus = accessibilitySupportEnabled || focusOption ===
//      autoFocusImmediately`.
//  * `hoverActions.ts:200-215` / `:432-465`: the verbosity actions call
//      `updateHoverVerbosityLevel(action, index, focus)`.
//  * `src/vs/editor/contrib/hover/browser/markdownHoverParticipant.ts:340-356`
//      `_renderHoverExpansionAction`: the verbosity icons are `tabIndex = 0`
//      and activated by Enter/Space; they run the verbosity command with
//      `{ focus: true }`.
//  * `src/vs/editor/contrib/hover/browser/hoverAccessibleViews.ts:99-111`
//      `onClose()`: when the focused index is -1 the hover is focused, else
//      `focusHoverPartWithIndex`.
//  * `src/vs/editor/contrib/hover/browser/hover.css`:
//      `.hover-row-with-copy:hover .hover-copy-button,
//      .hover-row-with-copy:focus-within .hover-copy-button { opacity: 1 }`;
//      `.hover-copy-button:focus { outline: 1px solid var(--vscode-focusBorder);
//      outline-offset: -1px }`.
//  * `src/vs/base/browser/ui/hover/hoverWidget.ts:33-36`: the `.monaco-hover`
//      container itself is `tabIndex = 0`, `role="tooltip"`.
//  * `src/vs/editor/contrib/find/browser/findWidget.ts:1397-1440`
//      `SimpleButton` (the copy button): `tabIndex = 0` `role="button"`,
//      Enter/Space activate it.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _hoverKey = ValueKey<String>('monaco-hover');

Widget _host(Widget child, {FocusNode? before, FocusNode? after}) {
  final Widget editor = SizedBox(width: 600, height: 240, child: child);
  return MaterialApp(
    home: Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Focus(
                focusNode: before,
                child: const SizedBox(width: 40, height: 20),
              ),
              editor,
              Focus(
                focusNode: after,
                child: const SizedBox(width: 40, height: 20),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _VerbosityProvider implements HoverVerbosityProvider {
  _VerbosityProvider({this.baseContents = 'short tip'});

  final String baseContents;
  final List<int> deltas = <int>[];

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(
    contents: baseContents,
    range: Range(1, 1, 1, 4),
    canIncreaseVerbosity: true,
    canDecreaseVerbosity: true,
  );

  @override
  Future<MonacoHover?> provideHoverWithVerbosity(
    Document model,
    Position position,
    CancellationToken token,
    MonacoHoverContext context,
  ) async {
    final int delta = context.verbosityRequest!.verbosityDelta;
    deltas.add(delta);
    return MonacoHover(
      contents: delta > 0 ? 'detailed tip' : 'concise tip',
      range: Range(1, 1, 1, 4),
      canIncreaseVerbosity: true,
      canDecreaseVerbosity: true,
    );
  }
}

class _PlainProvider implements HoverProvider {
  _PlainProvider(this.contents);

  final String contents;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(contents: contents, range: Range(1, 1, 1, 4));
}

HoverService _service(List<HoverProvider> providers) {
  final HoverService service = HoverService();
  // Equal priorities are ordered later-registration-first, matching upstream
  // `LanguageFeatureRegistry._compareByScoreAndTime`
  // (`languageFeatureRegistry.ts:206-227`).
  for (final HoverProvider provider in providers) {
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
  }
  return service;
}

Finder get _hoverFinder => find.byKey(_hoverKey);

Finder _rowFocus(int index) =>
    find.byKey(ValueKey<String>('monaco-hover-row-focus-$index'));

Finder _copyButton(int index) =>
    find.byKey(ValueKey<String>('monaco-hover-copy-$index'));

FocusNode _rowFocusNode(WidgetTester tester, int index) =>
    tester.widget<Focus>(_rowFocus(index)).focusNode!;

String? _primaryLabel() => FocusManager.instance.primaryFocus?.debugLabel;

Future<SemiCodeEditorStateOf> _mount(
  WidgetTester tester,
  MonacoEditorController controller, {
  HoverService? hoverService,
  FocusNode? focusNode,
  FocusNode? before,
  FocusNode? after,
}) async {
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        hoverService: hoverService,
        focusNode: focusNode,
      ),
      before: before,
      after: after,
    ),
  );
  await tester.pump();
  return tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));
}

Future<void> _showHoverAtCaret(
  WidgetTester tester,
  MonacoEditorController controller, {
  String? focus,
}) async {
  controller.setSelections(<Selection>[
    Selection.collapsed(const Position(1, 2)),
  ]);
  await tester.pump();
  expect(
    controller.executeCommand(
      MonacoViewCommands.showHover,
      focus == null ? null : <String, Object?>{'focus': focus},
    ),
    isTrue,
  );
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

/// Points the mouse at [target], e.g. to start a pointer hover on the editor.
Future<void> _hoverAt(WidgetTester tester, Offset position) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(pointer.hover(position));
}

bool _isFocused(WidgetTester tester, int index) =>
    _rowFocusNode(tester, index).hasPrimaryFocus;

double _opacityOf(WidgetTester tester, Finder finder) => tester
    .widget<Opacity>(
      find.descendant(of: finder, matching: find.byType(Opacity)),
    )
    .opacity;

/// Whether the copy button of rendered row [index] holds Flutter focus: the
/// primary focus node's own [Focus] element (`primary.context`) is the
/// anonymous [Focus] wrapping the button's `GestureDetector`.
bool _copyButtonFocusHasFocus(int index) {
  final Finder box = find.byKey(
    ValueKey<String>('monaco-hover-copy-box-$index'),
  );
  final FocusNode? primary = FocusManager.instance.primaryFocus;
  if (primary == null || primary.context == null) return false;
  for (final Element e
      in find.ancestor(of: box, matching: find.byType(Focus)).evaluate()) {
    if (identical(primary.context, e)) return true;
  }
  return false;
}

/// Whether the [Focus] node of the copy button of any row holds primary
/// focus.
bool _copyButtonHasFocus(WidgetTester tester) {
  final Finder boxes = find.byWidgetPredicate(
    (Widget w) =>
        w is Container &&
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('monaco-hover-copy-box-'),
  );
  for (final Element e in boxes.evaluate()) {
    final Container container = e.widget as Container;
    final Decoration? decoration = container.foregroundDecoration;
    if (decoration is BoxDecoration && decoration.border != null) {
      return true;
    }
  }
  return false;
}

bool _copyButtonHasOutline(WidgetTester tester, int index) {
  final Container container = tester.widget<Container>(
    find.byKey(ValueKey<String>('monaco-hover-copy-box-$index')),
  );
  final Decoration? decoration = container.foregroundDecoration;
  return decoration is BoxDecoration && decoration.border != null;
}

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          SystemChannels.platform,
          (MethodCall call) async => null,
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets(
    'every rendered hover row is tab-focusable (tabIndex = 0) and Tab walks '
    'the rows in order, setting the focused index and hoverFocused',
    (WidgetTester tester) async {
      // `contentHoverRendered.ts:338-350`: each rendered part's element gets
      // `tabIndex = 0`, FOCUS_IN sets `_focusedHoverPartIndex = index`.
      _VerbosityProvider verbosity = _VerbosityProvider(
        baseContents: 'first tip',
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final SemiCodeEditorStateOf state = await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[
          verbosity,
          _PlainProvider('second tip'),
        ]),
      );
      await _showHoverAtCaret(tester, controller);
      expect(_hoverFinder, findsOneWidget);
      // Two rendered rows: the plain provider (row 0) and the verbosity
      // provider (row 1), later-registration-first.
      expect(_rowFocus(0), findsOneWidget);
      expect(_rowFocus(1), findsOneWidget);
      for (final int i in <int>[0, 1]) {
        expect(
          tester.widget<Focus>(_rowFocus(i)).canRequestFocus,
          isTrue,
          reason: 'row $i is in the tab ring',
        );
        expect(_rowFocusNode(tester, i).skipTraversal, isFalse);
      }
      expect(_rowFocusNode(tester, 0).debugLabel, 'monaco-hover-row-0');
      expect(_rowFocusNode(tester, 1).debugLabel, 'monaco-hover-row-1');
      expect(
        state.inlineSuggestionContextKeysForTest()['editorHoverFocused'],
        isFalse,
      );

      // Focus the first row (the first focusable node in the overlay).
      _rowFocusNode(tester, 0).requestFocus();
      await tester.pump();
      expect(_isFocused(tester, 0), isTrue);
      expect(_rowFocusNode(tester, 1).hasFocus, isFalse);
      expect(
        state.inlineSuggestionContextKeysForTest()['editorHoverFocused'],
        isTrue,
      );
      // The focused row's verbosity support and accessible text follow
      // `ContentHoverController.focusedHoverPartIndex`.
      final String help = state.hoverAccessibleViewContentForTest(
        includeVerbosityActions: true,
      )!;
      // The focused row is the plain row 0: no verbosity action lines.
      expect(help, 'second tip');

      // `contentHoverRendered.ts:338-350`: Tab moves through the DOM order
      // of the hover: row 0, its own focusable descendants (its copy button,
      // `SimpleButton` `tabIndex = 0`), then row 1. Two Tabs from row 0 land
      // on row 1 (row 0 has one focusable descendant: the copy button).
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_isFocused(tester, 0), isFalse);
      expect(_rowFocusNode(tester, 1).hasFocus, isFalse);
      // The copy button of row 0 holds focus; the row stays the focused row
      // (`:focus-within`): `focusedHoverPartIndex` still names row 0.
      expect(_copyButtonFocusHasFocus(0), isTrue);
      expect(
        state.inlineSuggestionContextKeysForTest()['editorHoverFocused'],
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_isFocused(tester, 1), isTrue);
      expect(_rowFocusNode(tester, 0).hasFocus, isFalse);
      expect(_copyButtonFocusHasFocus(0), isFalse);
      expect(
        state.inlineSuggestionContextKeysForTest()['editorHoverFocused'],
        isTrue,
      );
      final String help1 = state.hoverAccessibleViewContentForTest(
        includeVerbosityActions: true,
      )!;
      expect(
        help1,
        contains(
          '- The focused hover part verbosity level can be increased with the '
          'Increase Hover Verbosity command.',
        ),
      );
      expect(help1, contains('first tip'));
      expect(verbosity.deltas, isEmpty);
    },
  );

  testWidgets(
    'Shift+Tab walks back to the previous row and blurring the hover clears '
    'the focused index',
    (WidgetTester tester) async {
      // `contentHoverRendered.ts:338-350`: FOCUS_IN -> index, FOCUS_OUT -> -1.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final SemiCodeEditorStateOf state = await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[
          _PlainProvider('first tip'),
          _PlainProvider('second tip'),
        ]),
      );
      await _showHoverAtCaret(tester, controller);
      expect(_rowFocus(0), findsOneWidget);
      expect(_rowFocus(1), findsOneWidget);

      // Start at row 1 and Shift+Tab back through the ring: row 0's copy
      // button first (the node just before row 1 in DOM order), then row 0.
      _rowFocusNode(tester, 1).requestFocus();
      await tester.pump();
      expect(_isFocused(tester, 1), isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_isFocused(tester, 0), isFalse);
      expect(_copyButtonFocusHasFocus(0), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_isFocused(tester, 0), isTrue);
      expect(_rowFocusNode(tester, 1).hasFocus, isFalse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(
        state.inlineSuggestionContextKeysForTest()['editorHoverFocused'],
        isTrue,
      );

      // Leaving the hover for another widget (`FOCUS_OUT`): the focused
      // index resets to -1, so `editorHoverFocused` turns off while the
      // hover stays visible.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(
        state.inlineSuggestionContextKeysForTest()['editorHoverFocused'],
        isFalse,
      );
      expect(_hoverFinder, findsOneWidget);
    },
  );

  testWidgets(
    'Tab walks the hover in upstream DOM order: container (tabIndex = 0), '
    'row 0, row 1, then back out to the editor',
    (WidgetTester tester) async {
      // `hoverWidget.ts:33-36`: the `.monaco-hover` container is
      // `tabIndex = 0`; `contentHoverRendered.ts:338-350` makes every
      // `.hover-row` focusable after it. `HoverWidget` comes first in the DOM,
      // so Tab visits container -> row 0 -> row 1 -> whatever follows.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final FocusNode before = FocusNode(debugLabel: 'before');
      final FocusNode after = FocusNode(debugLabel: 'after');
      addTearDown(before.dispose);
      addTearDown(after.dispose);
      final SemiCodeEditorStateOf state = await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[
          _PlainProvider('first tip'),
          _PlainProvider('second tip'),
        ]),
        before: before,
        after: after,
      );
      await _showHoverAtCaret(tester, controller);
      expect(_hoverFinder, findsOneWidget);

      before.requestFocus();
      await tester.pump();
      // The editor's FocusNode is the next node after `before` (the editor
      // comes before the overlay in the tree); the overlay's focusable nodes
      // are the container and the two rows. Walk with the policy directly so
      // the order is observable regardless of the editor's own Tab handling.
      final FocusNode container = tester
          .widget<Focus>(
            find.byKey(const ValueKey<String>('monaco-hover-focus')),
          )
          .focusNode!;
      expect(container.debugLabel, 'monaco-hover');
      expect(container.canRequestFocus, isTrue);
      // DOM order of the `tabIndex = 0` elements: the `.monaco-hover`
      // container, row 0, row 0's copy button (the row's own focusable
      // descendant), row 1, row 1's copy button.
      container.requestFocus();
      await tester.pump();
      expect(_primaryLabel(), 'monaco-hover');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_primaryLabel(), 'monaco-hover-row-0');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_copyButtonFocusHasFocus(0), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_primaryLabel(), 'monaco-hover-row-1');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_copyButtonFocusHasFocus(1), isTrue);
      // Tab leaves the hover widget for the next focusable node outside.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        _primaryLabel() != 'monaco-hover' &&
            !_rowFocusNode(tester, 0).hasPrimaryFocus &&
            !_rowFocusNode(tester, 1).hasPrimaryFocus,
        isTrue,
      );
      // While the container itself holds focus no row is focused.
      container.requestFocus();
      await tester.pump();
      expect(_isFocused(tester, 0), isFalse);
      expect(_isFocused(tester, 1), isFalse);
      // Focusing the container itself is focus inside the hover widget
      // (`dom.trackFocus(this._resizableNode.domNode)`,
      // `contentHoverWidget.ts:91-96`), so `hoverFocused` holds; the focused
      // *row* index stays -1 (that is the `ContentHoverRendered.
      // focusedHoverPartIndex` half).
      expect(
        state.inlineSuggestionContextKeysForTest()['editorHoverFocused'],
        isTrue,
      );
      expect(_hoverFinder, findsOneWidget);
    },
  );

  testWidgets(
    'a focused row reveals its copy button (hover.css :focus-within) and the '
    'focused copy button draws the focusBorder outline',
    (WidgetTester tester) async {
      // `hover.css`: `.hover-row-with-copy:focus-within .hover-copy-button
      // { opacity: 1 }` and `.hover-copy-button:focus { outline: 1px solid
      // var(--vscode-focusBorder); outline-offset: -1px }`.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final SemiCodeEditorStateOf state = await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[
          _PlainProvider('first tip'),
          _PlainProvider('second tip'),
        ]),
      );
      await _showHoverAtCaret(tester, controller);
      expect(_copyButton(0), findsOneWidget);
      expect(_copyButton(1), findsOneWidget);
      // Nothing hovered or focused yet: both copy buttons are hidden.
      expect(_opacityOf(tester, _copyButton(0)), 0);
      expect(_opacityOf(tester, _copyButton(1)), 0);
      expect(_copyButtonHasOutline(tester, 0), isFalse);

      // Keyboard focus on row 1 reveals row 1's button only.
      _rowFocusNode(tester, 1).requestFocus();
      await tester.pump();
      expect(_opacityOf(tester, _copyButton(1)), 1);
      expect(_opacityOf(tester, _copyButton(0)), 0);

      // Tab from the row reaches the row's focusable descendants (the
      // `.verbosity-actions` icons and the copy button are `tabIndex = 0`
      // upstream, `markdownHoverParticipant.ts:344`,
      // `findWidget.ts:1397-1440`). The copy button of row 0 is the next
      // stop after row 1's own descendants? — row 1 has none, so Tab lands
      // on the copy button of the *next* node in DOM order: the first
      // descendant of row 0's node in the traversal ring is the row 0 copy
      // button (row 0's own Focus node is after row 1 in row order, and its
      // focusable child sits inside it).
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      // Walk further until the copy button of row 1 holds focus (it is the
      // second focusable descendant).
      for (int i = 0; i < 4 && !_copyButtonHasOutline(tester, 1); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(_copyButtonHasOutline(tester, 1), isTrue);
      expect(_copyButtonHasOutline(tester, 0), isFalse);
      expect(_opacityOf(tester, _copyButton(1)), 1);
      // A row is still the focused row while its copy button holds focus
      // (the row's `:focus-within`); `editorHoverFocused` stays true.
      expect(
        state.inlineSuggestionContextKeysForTest()['editorHoverFocused'],
        isTrue,
      );
    },
  );

  testWidgets(
    'Enter and Space activate the focused copy button and copy the row '
    '(SimpleButton onkeydown)',
    (WidgetTester tester) async {
      final List<MethodCall> clipboardCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (
            MethodCall call,
          ) async {
            if (call.method == 'Clipboard.setData') {
              clipboardCalls.add(call);
            }
            return null;
          });
      // `HoverCopyButton` -> `SimpleButton` (`findWidget.ts:1432-1439`):
      // `Space` / `Enter` trigger the button.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[
          _PlainProvider('first tip'),
          _PlainProvider('second tip'),
        ]),
      );
      await _showHoverAtCaret(tester, controller);
      _rowFocusNode(tester, 1).requestFocus();
      await tester.pump();
      // Tab through the ring until the row's copy button holds focus.
      for (int i = 0; i < 6 && !_copyButtonHasFocus(tester); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(_copyButtonHasFocus(tester), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(clipboardCalls, hasLength(1));
      expect(
        (clipboardCalls.single.arguments as Map<Object?, Object?>)['text'],
        'first tip',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(clipboardCalls, hasLength(2));
    },
  );

  testWidgets(
    'the verbosity command with { focus: true } refocuses the updated row '
    '(updateHoverVerbosityLevel)',
    (WidgetTester tester) async {
      // `markdownHoverParticipant.ts:352`: the hover buttons run
      // `executeCommand(INCREASE_HOVER_VERBOSITY_ACTION_ID, { focus: true })`;
      // `contentHoverRendered.ts:441-447`: after the update
      // `if (focus) this.focusHoverPartWithIndex(index)`.
      final _VerbosityProvider provider = _VerbosityProvider();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final SemiCodeEditorStateOf state = await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[provider]),
      );
      await _showHoverAtCaret(tester, controller);
      // Blur any row: no row is focused.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(
        state.inlineSuggestionContextKeysForTest()['editorHoverFocused'],
        isFalse,
      );

      // The verbosity button (pointer path) runs the command with focus=true.
      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-hover-verbosity-increase-0')),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(provider.deltas, <int>[1]);
      expect(find.text('detailed tip'), findsOneWidget);
      // The updated row is focused again (rebuild keeps the row FocusNode
      // attached; focusHoverPartWithIndex(0)).
      expect(_isFocused(tester, 0), isTrue);
      expect(
        state.inlineSuggestionContextKeysForTest()['editorHoverFocused'],
        isTrue,
      );

      // Programmatic invocation with an explicit index and focus: true.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(
        controller.executeCommand(
          MonacoViewCommands.decreaseHoverVerbosity,
          <String, Object?>{'index': 0, 'focus': true},
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('concise tip'), findsOneWidget);
      expect(_isFocused(tester, 0), isTrue);
    },
  );

  testWidgets(
    'updateHoverVerbosityLevel with a negative index and focus: true focuses '
    'the single row, and the multi-row container',
    (WidgetTester tester) async {
      // `contentHoverRendered.ts:441-447`: `else this._context.focus()` ->
      // `ContentHoverWidgetWrapper.focus()` (`contentHoverWidgetWrapper.ts:
      // 353-360`): one rendered part -> `focusHoverPartWithIndex(0)`, else the
      // `.monaco-hover` container (`ContentHoverWidget.focus()`).
      final _VerbosityProvider provider = _VerbosityProvider();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final SemiCodeEditorStateOf state = await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[provider]),
      );
      await _showHoverAtCaret(tester, controller);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(
        state.inlineSuggestionContextKeysForTest()['editorHoverFocused'],
        isFalse,
      );
      expect(
        controller.executeCommand(
          MonacoViewCommands.increaseHoverVerbosity,
          <String, Object?>{'index': -1, 'focus': true},
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      // Single rendered row: `focusHoverPartWithIndex(0)`.
      expect(_isFocused(tester, 0), isTrue);

      // Multi-row hover: the container is focused instead (no row focused).
      // A second provider is added; a fresh hover opens at the caret. Unmount
      // the first editor so the new one starts with empty hover state.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      final MonacoEditorController controller2 = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller2.dispose);
      final SemiCodeEditorStateOf state2 = await _mount(
        tester,
        controller2,
        hoverService: _service(<HoverProvider>[
          _VerbosityProvider(),
          _PlainProvider('second tip'),
        ]),
      );
      await _showHoverAtCaret(tester, controller2);
      // Two rendered rows: `ContentHoverWidgetWrapper.focus()` focuses the
      // `.monaco-hover` container instead of a row.
      expect(_rowFocus(0), findsOneWidget);
      expect(_rowFocus(1), findsOneWidget);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(
        controller2.executeCommand(
          MonacoViewCommands.decreaseHoverVerbosity,
          <String, Object?>{'index': -1, 'focus': true},
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(_primaryLabel(), 'monaco-hover');
      expect(_isFocused(tester, 0), isFalse);
      expect(_isFocused(tester, 1), isFalse);
      // Focusing the container is still focus inside the hover widget
      // (`dom.trackFocus(this._resizableNode.domNode)`,
      // `contentHoverWidget.ts:91-96`), so `hoverFocused` holds while no row
      // is the focused one (`ContentHoverRendered.focusedHoverPartIndex`
      // stays -1).
      expect(
        state2.inlineSuggestionContextKeysForTest()['editorHoverFocused'],
        isTrue,
      );
    },
  );

  testWidgets(
    'showHover with focus: autoFocusImmediately focuses the single rendered '
    'row (ContentHoverWidget.show shouldFocus)',
    (WidgetTester tester) async {
      // `hoverActions.ts:82-106`: `showContentHover(..., focus: true)` ->
      // `contentHoverWidget.ts:350-352` `if (renderedHover.shouldFocus)
      // containerDomNode.focus()`; the single-part wrapper `focus()` lands on
      // `focusHoverPartWithIndex(0)`.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[_PlainProvider('only tip')]),
      );
      await _showHoverAtCaret(
        tester,
        controller,
        focus: 'autoFocusImmediately',
      );
      expect(_hoverFinder, findsOneWidget);
      expect(_isFocused(tester, 0), isTrue);
    },
  );

  testWidgets(
    'showHover with the default focusIfVisible does not focus a new hover, '
    'and while visible it focuses the hover',
    (WidgetTester tester) async {
      // `hoverActions.ts:82-104`: default `focusIfVisible`; visible hover ->
      // `controller.focus()`; not visible -> `showContentHover(focus =
      // accessibilitySupportEnabled)`.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[_PlainProvider('only tip')]),
      );
      await _showHoverAtCaret(tester, controller);
      expect(_hoverFinder, findsOneWidget);
      expect(_isFocused(tester, 0), isFalse);
      // Visible: `controller.focus()` -> single-part `focusHoverPartWithIndex(0)`.
      expect(controller.executeCommand(MonacoViewCommands.showHover), isTrue);
      await tester.pump();
      await tester.pump();
      expect(_isFocused(tester, 0), isTrue);
      // `noAutoFocus` on a visible hover re-shows at the caret without focus.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(
        controller.executeCommand(
          MonacoViewCommands.showHover,
          <String, Object?>{'focus': 'noAutoFocus'},
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(_isFocused(tester, 0), isFalse);
    },
  );

  testWidgets(
    'hiding the hover while a row holds focus returns focus to the editor '
    '(hoverStoleFocus) and clears hoverFocused',
    (WidgetTester tester) async {
      // `contentHoverWidget.ts:370-377`: `hoverStoleFocus =
      // this._renderedHover.shouldFocus || this._hoverFocusedKey.get()`; when
      // true `this._editor.focus()`.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final FocusNode editorFocus = FocusNode(debugLabel: 'editor');
      addTearDown(editorFocus.dispose);
      final SemiCodeEditorStateOf state = await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[_PlainProvider('only tip')]),
        focusNode: editorFocus,
      );
      // Open the hover from the pointer (a keyboard-visible sticky hover is
      // kept open by `_shouldKeepCurrentHover`/`isStickyAndVisibleFromKeyboard`
      // when the pointer leaves the editor, `contentHoverController.ts:
      // 218-223`, so the pointer-leave hide path needs a pointer hover).
      await _hoverAt(tester, tester.getCenter(find.byType(SemiCodeEditor)));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(_hoverFinder, findsOneWidget);
      _rowFocusNode(tester, 0).requestFocus();
      await tester.pump();
      expect(_isFocused(tester, 0), isTrue);
      expect(
        state.inlineSuggestionContextKeysForTest()['editorHoverFocused'],
        isTrue,
      );

      // Hide through the public path: the pointer leaves the editor and the
      // hiding delay elapses (`_scheduleHoverHide` -> `_hideHover`).
      await _hoverAt(tester, const Offset(1, 1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(_hoverFinder, findsNothing);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'editor',
        reason: 'hover hide returned focus to the editor',
      );
      expect(editorFocus.hasPrimaryFocus, isTrue);
      expect(
        state.inlineSuggestionContextKeysForTest()['editorHoverFocused'],
        isFalse,
      );
    },
  );

  testWidgets(
    'focusing a hover row does not hide the hover (the hover DOM is inside '
    'the editor widget) and Tab-on-focus keeps it open',
    (WidgetTester tester) async {
      // `contentHoverController.ts:216-227`: `isFocused` keeps the hover open;
      // `contentHoverController.ts:299-301`: Tab while the hover widget is
      // focused does not hide it (`if (this._contentWidget.isFocused &&
      // e.keyCode === KeyCode.Tab) return`).
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final FocusNode editorFocus = FocusNode(debugLabel: 'editor');
      addTearDown(editorFocus.dispose);
      await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[_PlainProvider('only tip')]),
        focusNode: editorFocus,
      );
      await _showHoverAtCaret(tester, controller);
      editorFocus.requestFocus();
      await tester.pump();
      // Focusing a row blurs the editor's own FocusNode.
      _rowFocusNode(tester, 0).requestFocus();
      await tester.pump();
      expect(editorFocus.hasFocus, isFalse);
      expect(_hoverFinder, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      expect(_hoverFinder, findsOneWidget);

      // Other keys handled by the editor do not hide the focused hover either
      // (the editor's own hardware key handler only hides unfocused hovers).
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_hoverFinder, findsOneWidget);
    },
  );

  testWidgets(
    'the `.monaco-hover` container is a tooltip-role focus stop and a new '
    'multi-row hover autoFocusImmediately focuses the container',
    (WidgetTester tester) async {
      // `hoverWidget.ts:33-36`: `containerDomNode.tabIndex = 0`,
      // `role="tooltip"`; `contentHoverWidget.ts:350-352`: shouldFocus
      // focuses the container; `contentHoverWidgetWrapper.ts:353-360` only
      // delegates to the first row for a single-part hover.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[
          _PlainProvider('first tip'),
          _PlainProvider('second tip'),
        ]),
      );
      await _showHoverAtCaret(
        tester,
        controller,
        focus: 'autoFocusImmediately',
      );
      expect(_hoverFinder, findsOneWidget);
      expect(_primaryLabel(), 'monaco-hover');
      expect(_isFocused(tester, 0), isFalse);
      expect(_isFocused(tester, 1), isFalse);
    },
  );
}
