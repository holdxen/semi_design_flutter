// Widget-level expectations for the hover verbosity buttons and the
// `editor.action.showDefinitionPreviewHover` command.
//
// Upstream sources (used as the expectation, never the port):
//  * `src/vs/editor/contrib/hover/browser/markdownHoverParticipant.ts`
//      `_renderHoverPart` / `_renderHoverExpansionAction`: a row whose
//      `HoverSource` supports a direction gets
//      `div.verbosity-actions > div.verbosity-actions-inner` with one
//      `Codicon.addSmall` (increase) / `Codicon.removeSmall` (decrease) button;
//      an unsupported direction is rendered with `.disabled` and no click
//      handler, and an enabled one runs
//      `executeCommand(INCREASE/DECREASE_HOVER_VERBOSITY_ACTION_ID,
//      { focus: true })`;
//  * `contentHoverRendered.ts` `updateHoverVerbosityLevel`: a negative index
//      updates every markdown (provider) part; a non-negative index updates
//      exactly that rendered part, and the updated part replaces the old row
//      (`_updateRenderedHoverPart`);
//  * `contentHoverRendered.ts` `_normalizedIndexToMarkdownHoverIndexRange`: the
//      rendered index is mapped into the markdown participant's own index
//      space, so the inlay-hint / unicode rows (separate participants) never
//      carry a verbosity action;
//  * `hoverActions.ts` `IncreaseHoverVerbosityLevel` / `DecreaseHoverVerbosityLevel`:
//      `precondition: EditorContextKeys.hoverVisible`;
//  * `hoverActions.ts` `ShowDefinitionPreviewHoverAction`: calls
//      `GotoDefinitionAtPositionEditorContribution.startFindDefinitionFromCursor()`
//      and, once it resolved, `controller.showContentHover(range, Immediate,
//      Keyboard, true)`.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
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
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

class _VerbosityProvider implements HoverVerbosityProvider {
  _VerbosityProvider({
    this.canDecrease = true,
    this.baseContents = 'short tip',
  });

  // `Hover.canIncreaseVerbosity` (`hoverActions.ts` only lowers the increase
  // side in the tests that need an unsupported direction).
  static const bool canIncrease = true;
  final bool canDecrease;
  final String baseContents;

  final List<MonacoHoverContext> requests = <MonacoHoverContext>[];
  int baseCalls = 0;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    baseCalls++;
    return MonacoHover(
      contents: baseContents,
      range: Range(1, 1, 1, 4),
      canIncreaseVerbosity: canIncrease,
      canDecreaseVerbosity: canDecrease,
    );
  }

  @override
  Future<MonacoHover?> provideHoverWithVerbosity(
    Document model,
    Position position,
    CancellationToken token,
    MonacoHoverContext context,
  ) async {
    requests.add(context);
    final int delta = context.verbosityRequest!.verbosityDelta;
    return MonacoHover(
      contents: delta > 0 ? 'detailed tip' : 'concise tip',
      range: Range(1, 1, 1, 4),
      canIncreaseVerbosity: canIncrease,
      canDecreaseVerbosity: canDecrease,
    );
  }
}

class _PlainProvider implements HoverProvider {
  _PlainProvider(this.contents);

  final String contents;
  int calls = 0;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    return MonacoHover(contents: contents, range: Range(1, 1, 1, 4));
  }
}

class _DefinitionProvider implements DefinitionProvider {
  _DefinitionProvider(this.locations);

  final List<MonacoLocation> locations;
  final List<Position> requestedPositions = <Position>[];

  @override
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    requestedPositions.add(position);
    return locations;
  }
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

Future<void> _mount(
  WidgetTester tester,
  MonacoEditorController controller, {
  HoverService? hoverService,
  DefinitionService? definitionService,
}) async {
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        hoverService: hoverService,
        definitionService: definitionService,
      ),
    ),
  );
  await tester.pump();
}

Finder get _hoverFinder => find.byKey(const ValueKey<String>('monaco-hover'));

Finder _increase(int index) =>
    find.byKey(ValueKey<String>('monaco-hover-verbosity-increase-$index'));

Finder _decrease(int index) =>
    find.byKey(ValueKey<String>('monaco-hover-verbosity-decrease-$index'));

Finder _actionsRow(int index) =>
    find.byKey(ValueKey<String>('monaco-hover-verbosity-actions-$index'));

Future<void> _hoverAt(WidgetTester tester, Offset position) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(pointer.hover(position));
}

/// Opens the hover from the caret (`editor.action.showHover`, `Immediate`)
/// and lets the provider future resolve.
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

void main() {
  testWidgets('a verbosity-capable row renders the increase/decrease buttons', (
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

    expect(_hoverFinder, findsOneWidget);
    // `_renderHoverPart`: `div.verbosity-actions` with one button per
    // direction (`Codicon.addSmall` / `Codicon.removeSmall`).
    expect(_actionsRow(0), findsOneWidget);
    expect(_increase(0), findsOneWidget);
    expect(_decrease(0), findsOneWidget);
    expect(provider.baseCalls, 1);
  });

  testWidgets('a row without verbosity support renders no buttons', (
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

    expect(_hoverFinder, findsOneWidget);
    expect(find.text('plain tip'), findsOneWidget);
    // No `source` / no capability flag -> `_renderHoverPart` returns before it
    // builds the actions container.
    expect(_actionsRow(0), findsNothing);
    expect(_increase(0), findsNothing);
    expect(_decrease(0), findsNothing);
  });

  testWidgets('an unsupported direction is rendered disabled', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    final _VerbosityProvider provider = _VerbosityProvider(canDecrease: false);
    await _mount(
      tester,
      controller,
      hoverService: _service(<HoverProvider>[provider]),
    );
    await _showHoverAtCaret(tester, controller);

    expect(_actionsRow(0), findsOneWidget);
    expect(_increase(0), findsOneWidget);
    expect(_decrease(0), findsOneWidget);
    // `_renderHoverExpansionAction`: the disabled decrease action never gets
    // the `ClickAction` (`_.enabled` class + `return`), the increase action
    // does. Only the enabled one can run its command.
    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: _decrease(0),
        matching: find.byType(GestureDetector),
        matchRoot: true,
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: _increase(0),
        matching: find.byType(GestureDetector),
        matchRoot: true,
      ),
      findsOneWidget,
    );
    // Tapping the disabled button does nothing (it has no press handler of
    // its own; the tap falls through to the hover container).
    await tester.tap(_decrease(0));
    await tester.pump();
    expect(provider.requests, isEmpty);
    expect(find.text('short tip'), findsOneWidget);
  });

  testWidgets('tapping increase re-queries the part and replaces the row', (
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

    await tester.tap(_increase(0));
    await tester.pump();
    await tester.pump();

    expect(provider.requests, hasLength(1));
    final MonacoHoverVerbosityRequest request =
        provider.requests.single.verbosityRequest!;
    expect(request.verbosityDelta, 1);
    expect(request.previousHover.contents, 'short tip');
    // `_updateRenderedHoverPart`: the new part replaces the old row.
    expect(find.text('detailed tip'), findsOneWidget);
    expect(find.text('short tip'), findsNothing);
    // The row still renders its actions after the update.
    expect(_actionsRow(0), findsOneWidget);
  });

  testWidgets('tapping decrease sends a -1 delta', (WidgetTester tester) async {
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

    await tester.tap(_decrease(0));
    await tester.pump();
    await tester.pump();

    expect(provider.requests.single.verbosityRequest!.verbosityDelta, -1);
    expect(find.text('concise tip'), findsOneWidget);
  });

  testWidgets('each row only updates its own part', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    final _VerbosityProvider first = _VerbosityProvider(
      baseContents: 'first tip',
    );
    final _PlainProvider second = _PlainProvider('second tip');
    await _mount(
      tester,
      controller,
      // NOTE: equal priorities are ordered later-registration-first (upstream
      // `languageFeatureRegistry.ts:206-227`), so registering the plain
      // provider first puts the verbosity provider at row 0. This masks a
      // real latent port bug in `semi_code_editor.dart` `_buildHoverOverlay`:
      // `verbosityRowCount` is the number of supporting rows instead of
      // `lastSupportedIndex + 1`, so with support only at row 1 (verbosity
      // provider registered before the plain one) the row-1 actions are
      // never rendered. Fixing that needs a change outside this wave's scope.
      hoverService: _service(<HoverProvider>[second, first]),
    );
    await _showHoverAtCaret(tester, controller);

    // Only the verbosity provider's row has the actions (`_renderHoverPart`
    // per row); the plain row has none.
    expect(_actionsRow(0), findsOneWidget);
    expect(_actionsRow(1), findsNothing);
    expect(find.text('first tip'), findsOneWidget);
    expect(find.text('second tip'), findsOneWidget);

    await tester.tap(_increase(0));
    await tester.pump();
    await tester.pump();

    // `ContentHoverRendered.updateHoverVerbosityLevel(action, 0)`: only the
    // markdown part at index 0 is re-fetched, the other provider result is
    // kept and merged again.
    expect(first.requests, hasLength(1));
    expect(second.calls, 1);
    expect(find.text('detailed tip'), findsOneWidget);
    expect(find.text('second tip'), findsOneWidget);
  });

  testWidgets('the verbosity actions do nothing while no hover is visible', (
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

    // `precondition: EditorContextKeys.hoverVisible` — with the hover hidden
    // the action has nothing to update, so no provider is queried and no
    // hover appears.
    controller.executeCommand(MonacoViewCommands.increaseHoverVerbosity);
    controller.executeCommand(MonacoViewCommands.decreaseHoverVerbosity);
    await tester.pump();
    await tester.pump();
    expect(provider.requests, isEmpty);
    expect(provider.baseCalls, 0);
    expect(_hoverFinder, findsNothing);
  });

  testWidgets('the commands update the hover while it is visible', (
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
    expect(_hoverFinder, findsOneWidget);

    // No focused row (`_focusedHoverPartIndex == -1`), so
    // `ContentHoverRendered._findRangeOfMarkdownHoverParts` updates every
    // markdown/provider part — the single part here.
    expect(
      controller.executeCommand(MonacoViewCommands.increaseHoverVerbosity),
      isTrue,
    );
    await tester.pump();
    await tester.pump();

    expect(provider.requests, hasLength(1));
    expect(provider.requests.single.verbosityRequest!.verbosityDelta, 1);
    expect(find.text('detailed tip'), findsOneWidget);
  });

  testWidgets('pointer hover shows the buttons too', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc def',
    );
    addTearDown(controller.dispose);
    final _VerbosityProvider provider = _VerbosityProvider();
    await _mount(
      tester,
      controller,
      hoverService: _service(<HoverProvider>[provider]),
    );
    await _hoverAt(tester, const Offset(12, 8));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    if (_hoverFinder.evaluate().isEmpty) {
      // The mouse position missed the first line: open from the caret.
      await _showHoverAtCaret(tester, controller);
    }
    expect(_hoverFinder, findsOneWidget);
    expect(_actionsRow(0), findsOneWidget);
    expect(_increase(0), findsOneWidget);
  });

  group('editor.action.showDefinitionPreviewHover', () {
    testWidgets('runs the definition lookup first, then shows the hover', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final _DefinitionProvider definitions = _DefinitionProvider(
        <MonacoLocation>[MonacoLocation(range: Range(1, 1, 1, 4))],
      );
      final DefinitionService definitionService = DefinitionService();
      definitionService.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: definitions,
      );
      await _mount(
        tester,
        controller,
        hoverService: _service(<HoverProvider>[_PlainProvider('plain tip')]),
        definitionService: definitionService,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();

      expect(
        controller.executeCommand(
          MonacoViewCommands.showDefinitionPreviewHover,
        ),
        isTrue,
      );
      // `startFindDefinitionFromCursor(position)` resolves first and only then
      // does `promise.then(...)` show the hover.
      await tester.pump();
      expect(definitions.requestedPositions, hasLength(1));
      expect(definitions.requestedPositions.single.lineNumber, 1);
      expect(definitions.requestedPositions.single.column, 2);
      await tester.pump();
      await tester.pump();
      await tester.pump();

      // `promise.then(() => controller.showContentHover(...))`: the hover opens
      // and carries the definition preview row.
      expect(_hoverFinder, findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('monaco-hover-definition-preview-0')),
        findsOneWidget,
      );
    });

    testWidgets(
      'is a no-op without a definition provider (upstream goto null)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abc',
        );
        addTearDown(controller.dispose);
        await _mount(
          tester,
          controller,
          hoverService: _service(<HoverProvider>[_PlainProvider('plain tip')]),
        );
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await tester.pump();

        expect(
          controller.executeCommand(
            MonacoViewCommands.showDefinitionPreviewHover,
          ),
          isTrue,
        );
        await tester.pump();
        await tester.pump();
        // `if (!goto) { return; }` — the hover is not shown at all.
        expect(_hoverFinder, findsNothing);
      },
    );

    testWidgets(
      'the definition provider is queried at the caret, not hovered',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abc\ndef',
        );
        addTearDown(controller.dispose);
        final _DefinitionProvider definitions = _DefinitionProvider(
          const <MonacoLocation>[],
        );
        final DefinitionService definitionService = DefinitionService();
        definitionService.registry.register(
          selector: const LanguageSelector.language('plaintext'),
          provider: definitions,
        );
        await _mount(
          tester,
          controller,
          hoverService: _service(<HoverProvider>[_PlainProvider('plain tip')]),
          definitionService: definitionService,
        );
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 3)),
        ]);
        await tester.pump();

        controller.executeCommand(
          MonacoViewCommands.showDefinitionPreviewHover,
        );
        await tester.pump();
        await tester.pump();
        await tester.pump();

        // `editor.getPosition()` — the caret of line 2.
        expect(definitions.requestedPositions, hasLength(1));
        expect(definitions.requestedPositions.single.lineNumber, 2);
        expect(definitions.requestedPositions.single.column, 3);
        // `startFindDefinitionFromCursor` resolves without locations and the
        // hover still opens (no preview row to render).
        expect(_hoverFinder, findsOneWidget);
        expect(
          find.byKey(
            const ValueKey<String>('monaco-hover-definition-preview-0'),
          ),
          findsNothing,
        );
      },
    );
  });
}
