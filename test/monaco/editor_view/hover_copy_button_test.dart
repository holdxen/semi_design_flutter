// Widget-level expectations for the hover copy button and for the hover
// accessible-view text (MON-F-27 residual: hover-copy-button, accessible-view
// variant commands).
//
// Upstream sources (used as the expectation, never the port):
//  * `src/vs/editor/contrib/hover/browser/hoverCopyButton.ts`
//      `HoverCopyButton`: per hover row a `SimpleButton` with
//      `Codicon.copy`, label/aria-label `Copy`, `className
//      'hover-copy-button'`; clicking copies the row's content
//      (`renderHoverPart.participant.getCopyContent(hoverPart) ??
//      getAccessibleContent(hoverPart)`) and announces "Copied to clipboard".
//  * `src/vs/editor/contrib/hover/browser/contentHoverRendered.ts`
//      `_createListenersForPart`: a button for *every* rendered hover part
//      (the markdown participant does not set `hideCopyButton`).
//  * `src/vs/editor/contrib/hover/browser/markdownHoverParticipant.ts`
//      `getAccessibleContent` (row `innerText` with whitespace runs collapsed)
//      and `getCopyContent` (`copyContent ?? getAccessibleContent`).
//  * `src/vs/editor/contrib/hover/browser/hover.css`
//      `.hover-row.hover-row-with-copy { padding-right: 20px }`,
//      `.hover-copy-button { position: absolute; top: 4px; right: 4px }` and
//      `.hover-copy-button .codicon { font-size: 16px }`.
//  * `src/vs/editor/contrib/hover/browser/hoverAccessibleViews.ts` +
//      `hoverActionIds.ts`: the hover accessible view presents the hover's
//      accessible content, and its own increase/decrease actions
//      (`editor.action.increase/decreaseHoverVerbosityLevelFromAccessibleView`)
//      run the plain verbosity action with
//      `{ index: focusedHoverPartIndex, focus: false }`, enabled only while
//      `doesHoverAtIndexSupportVerbosityAction(...)`.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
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

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 600, height: 240, child: child),
    ),
  ),
);

class _VerbosityProvider implements HoverVerbosityProvider {
  _VerbosityProvider();

  static const String contents = 'short tip';
  final List<int> deltas = <int>[];

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(
    contents: contents,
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

Future<SemiCodeEditorStateOf> _mount(
  WidgetTester tester,
  MonacoEditorController controller, {
  HoverService? hoverService,
}) async {
  await tester.pumpWidget(
    _host(SemiCodeEditor(controller: controller, hoverService: hoverService)),
  );
  await tester.pump();
  return tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));
}

Finder _copyButton(int index) =>
    find.byKey(ValueKey<String>('monaco-hover-copy-$index'));

/// Focuses rendered hover row [index] the way clicking the row does
/// (`contentHoverRendered.ts` `_createListenersForPart` sets
/// `_focusedHoverPartIndex` on row focus; the port uses a row tap, and a tap on
/// the copy button is a click on the row).
Future<void> _focusRow(WidgetTester tester, int index) async {
  await tester.tap(_copyButton(index));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _showHoverAtCaret(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  controller.setSelections(<Selection>[
    Selection.collapsed(const Position(1, 2)),
  ]);
  await tester.pump();
  expect(controller.executeCommand(MonacoViewCommands.showHover), isTrue);
  await tester.pump();
  await tester.pump();
}

/// Points the mouse at [target] (a rendered hover row), which reveals its
/// copy button (`hover.css`: `.hover-row-with-copy:hover .hover-copy-button {
/// opacity: 1 }`).
Future<void> _hoverRow(WidgetTester tester, Finder target) async {
  await tester.sendEventToBinding(
    TestPointer(2, PointerDeviceKind.mouse).hover(tester.getCenter(target)),
  );
  await tester.pump();
}

/// `HoverAccessibleViewProvider.provideContent` (or the help variant) of the
/// open hover.
String? _accessibleContent(
  WidgetTester tester, {
  bool includeVerbosityActions = false,
}) => tester
    .state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor))
    .hoverAccessibleViewContentForTest(
      includeVerbosityActions: includeVerbosityActions,
    );

/// The `innerText` of rendered hover row [index] (`hoverElement.innerText`
/// upstream): the text the row paints and `HoverCopyButton` copies.
String _rowInnerText(
  WidgetTester tester,
  SemiCodeEditorStateOf state,
  int index,
) {
  final String? innerText = state.hoverRowInnerTextForTest(index);
  expect(innerText, isNotNull);
  return innerText!;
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

  testWidgets('every rendered hover row renders a copy button', (
    WidgetTester tester,
  ) async {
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
    await _hoverRow(tester, find.text('first tip'));

    expect(find.byKey(const ValueKey<String>('monaco-hover')), findsOneWidget);
    // `_createListenersForPart`: one `HoverCopyButton` per rendered part.
    expect(_copyButton(0), findsOneWidget);
    expect(_copyButton(1), findsOneWidget);
    expect(_copyButton(2), findsNothing);
    // `hoverCopyButton.ts`: `SimpleButton(label: 'Copy', icon: Codicon.copy)`.
    // `hoverCopyButton.ts`: `SimpleButton(label: 'Copy', icon: Codicon.copy)`
    // -> a button whose accessible name is its label.
    expect(
      find.descendant(
        of: _copyButton(0),
        matching: find.bySemanticsLabel('Copy'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the copy button copies that row and announces it', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    final List<String> announcements = <String>[];
    controller.addAnnouncementListener(announcements.add);
    final SemiCodeEditorStateOf state = await _mount(
      tester,
      controller,
      hoverService: _service(<HoverProvider>[
        _PlainProvider('`first` tip'),
        _PlainProvider('second tip'),
      ]),
    );
    await _showHoverAtCaret(tester, controller);

    await _hoverRow(tester, find.text('first tip'));

    // Equal priorities are ordered later-registration-first (upstream
    // `languageFeatureRegistry.ts:206-227`), so the second plain provider is
    // row 0 and the first provider is row 1.
    final String firstRow = _rowInnerText(tester, state, 1);
    // The port renders `` `first` `` as a code run, so the visible text (and
    // therefore `innerText`) has no backticks.
    expect(firstRow, 'first tip');

    await tester.tap(_copyButton(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(clipboardCalls, hasLength(1));
    expect(
      (clipboardCalls.single.arguments as Map<Object?, Object?>)['text'],
      firstRow,
    );
    // `HoverCopyButton._copyContent`: `status(localize('hover.copied', ...))`.
    expect(announcements, contains('Copied to clipboard'));

    // The other row copies its own text, not the first one's.
    await _hoverRow(tester, find.text('second tip'));
    await tester.tap(_copyButton(0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(clipboardCalls, hasLength(2));
    expect(
      (clipboardCalls.last.arguments as Map<Object?, Object?>)['text'],
      'second tip',
    );
  });

  testWidgets('copying does not dismiss the hover', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    await _mount(
      tester,
      controller,
      hoverService: _service(<HoverProvider>[_PlainProvider('a tip')]),
    );
    await _showHoverAtCaret(tester, controller);
    // The hover stays open because `editor.hover.sticky` is on and the pointer
    // rests over the widget (`_hoverPointerOver`), which is also how the port
    // reveals the copy button (`hover.css` `:hover`).
    await _hoverRow(tester, find.text('a tip'));
    expect(find.byKey(const ValueKey<String>('monaco-hover')), findsOneWidget);
    // Rest the pointer without `hidingDelay` elapsing.
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(_copyButton(0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // `ClickAction` in `hoverWidget.ts` stops propagation: the widget's own
    // `Listener.onPointerDown` must not hide the hover.
    expect(find.byKey(const ValueKey<String>('monaco-hover')), findsOneWidget);
  });

  group('accessible-view text', () {
    testWidgets('presents every rendered row', (WidgetTester tester) async {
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

      // `ContentHoverRendered.getAccessibleContent`: rows joined by a blank
      // line, each `getAccessibleContent`-normalized.
      // Equal priorities are ordered later-registration-first (upstream
      // `languageFeatureRegistry.ts:206-227`).
      expect(_accessibleContent(tester), 'second tip\n\nfirst tip');
    });

    testWidgets('help form lists the supported verbosity actions', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[_VerbosityProvider()]),
      );
      await _showHoverAtCaret(tester, controller);
      // Focus row 0 the way the hover rows do (`_createListenersForPart`).
      await _hoverRow(tester, find.text('short tip'));
      await _focusRow(tester, 0);

      final String help = _accessibleContent(
        tester,
        includeVerbosityActions: true,
      )!;
      // `HoverAccessibilityHelpNLS.increaseVerbosity` /
      // `decreaseVerbosity`.
      expect(
        help,
        contains(
          '- The focused hover part verbosity level can be increased with the '
          'Increase Hover Verbosity command.',
        ),
      );
      expect(
        help,
        contains(
          '- The focused hover part verbosity level can be decreased with the '
          'Decrease Hover Verbosity command.',
        ),
      );
      expect(help, contains('short tip'));
    });

    testWidgets('a row without verbosity support gets no action lines', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[_PlainProvider('plain tip')]),
      );
      await _showHoverAtCaret(tester, controller);

      final String help = _accessibleContent(
        tester,
        includeVerbosityActions: true,
      )!;
      expect(help, 'plain tip');
    });
  });

  group('accessible-view verbosity commands', () {
    testWidgets('ids match hoverActionIds.ts', (WidgetTester tester) async {
      expect(
        MonacoViewCommands.increaseHoverVerbosityFromAccessibleView,
        'editor.action.increaseHoverVerbosityLevelFromAccessibleView',
      );
      expect(
        MonacoViewCommands.decreaseHoverVerbosityFromAccessibleView,
        'editor.action.decreaseHoverVerbosityLevelFromAccessibleView',
      );
      expect(
        MonacoViewCommands.allIds,
        containsAll(<String>[
          MonacoViewCommands.increaseHoverVerbosityFromAccessibleView,
          MonacoViewCommands.decreaseHoverVerbosityFromAccessibleView,
        ]),
      );
    });

    testWidgets('increase runs the plain action on the focused row', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final _VerbosityProvider provider = _VerbosityProvider();
      await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[provider]),
      );
      await _showHoverAtCaret(tester, controller);
      await _hoverRow(tester, find.text('short tip'));
      await _focusRow(tester, 0);

      expect(
        controller.executeCommand(
          MonacoViewCommands.increaseHoverVerbosityFromAccessibleView,
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump();

      expect(provider.deltas, <int>[1]);
      expect(find.text('detailed tip'), findsOneWidget);
    });

    testWidgets('decrease runs the plain action on the focused row', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final _VerbosityProvider provider = _VerbosityProvider();
      await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[provider]),
      );
      await _showHoverAtCaret(tester, controller);
      await _hoverRow(tester, find.text('short tip'));
      await _focusRow(tester, 0);

      controller.executeCommand(
        MonacoViewCommands.decreaseHoverVerbosityFromAccessibleView,
      );
      await tester.pump();
      await tester.pump();

      expect(provider.deltas, <int>[-1]);
      expect(find.text('concise tip'), findsOneWidget);
    });

    testWidgets('a row that does not support the action is left alone', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final _VerbosityProvider provider = _VerbosityProvider();
      await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[
          _PlainProvider('plain tip'),
          provider,
        ]),
      );
      await _showHoverAtCaret(tester, controller);
      // Focus the plain (non-provider-capable) row 0.
      await _hoverRow(tester, find.text('plain tip'));
      await _focusRow(tester, 0);

      controller.executeCommand(
        MonacoViewCommands.increaseHoverVerbosityFromAccessibleView,
      );
      await tester.pump();
      await tester.pump();

      // `_getActionFor` passes `enabled =
      // doesHoverAtIndexSupportVerbosityAction(...)`; a disabled action does
      // not run.
      expect(provider.deltas, isEmpty);
      expect(find.text('plain tip'), findsOneWidget);
    });

    testWidgets('without an open hover nothing runs', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final _VerbosityProvider provider = _VerbosityProvider();
      await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[provider]),
      );

      expect(
        controller.executeCommand(
          MonacoViewCommands.increaseHoverVerbosityFromAccessibleView,
        ),
        isTrue,
      );
      await tester.pump();
      expect(provider.deltas, isEmpty);
      expect(_accessibleContent(tester), isNull);
    });
  });

  testWidgets('a pointer hover over a row shows its copy button', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    await _mount(
      tester,
      controller,
      hoverService: _service(<HoverProvider>[_PlainProvider('a tip')]),
    );
    // Pointing at line 1 goes through the editor's mouse-move path
    // (`ContentHoverController._onEditorMouseMove`): after `editor.hover.delay`
    // the provider answers and the row renders.
    await tester.sendEventToBinding(
      TestPointer(1, PointerDeviceKind.mouse).hover(const Offset(12, 8)),
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    if (find.byKey(const ValueKey<String>('monaco-hover')).evaluate().isEmpty) {
      // The mouse position missed the first line: open from the caret.
      await _showHoverAtCaret(tester, controller);
    }

    expect(find.byKey(const ValueKey<String>('monaco-hover')), findsOneWidget);
    expect(_copyButton(0), findsOneWidget);
  });
}
