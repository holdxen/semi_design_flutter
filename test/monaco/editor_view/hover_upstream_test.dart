import 'dart:async' show Completer;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/editor_view/upstream_theme_colors.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

// Expectations in this file are derived from upstream, not from the port:
// - `src/vs/editor/common/config/editorOptions.ts` `class EditorHover`
//   (enabled/delay/hidingDelay/sticky/above/showLongLineWarning defaults),
// - `src/vs/editor/contrib/hover/browser/hoverUtils.ts` (`shouldShowHover`),
// - `src/vs/editor/contrib/hover/browser/resizableContentWidget.ts`
//   (`_findPositionPreference`),
// - `src/vs/editor/contrib/hover/browser/contentHoverRendered.ts`
//   (`computeHoverPositions`, `hoverHighlight` decoration, one row per part),
// - `src/vs/editor/contrib/hover/browser/hoverActions.ts` (`showContentHover`
//   with `HoverStartMode.Immediate`).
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

class _RangedHover implements HoverProvider {
  _RangedHover(this.contents, {this.range});

  final String contents;
  final Range? range;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(contents: contents, range: range);
}

class _PendingHover implements HoverProvider {
  _PendingHover(this.future);

  final Future<MonacoHover?> future;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) => future;
}

HoverService _service({
  String contents = 'hover text',
  Range? range,
  MonacoHoverOptions options = const MonacoHoverOptions(),
}) {
  final HoverService service = HoverService();
  service.options = options;
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _RangedHover(contents, range: range),
  );
  return service;
}

Future<void> _mount(
  WidgetTester tester,
  MonacoEditorController controller, {
  HoverService? service,
  SemiCodeTheme? theme,
}) async {
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        hoverService: service,
        theme: theme,
      ),
    ),
  );
  await tester.pump();
}

Finder get _hoverFinder => find.byKey(const ValueKey<String>('monaco-hover'));

List<EditorDecoration> _paintedDecorations(WidgetTester tester) {
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    find.byKey(const ValueKey<String>('editor-underlays')),
  );
  return stack.layers
      .whereType<EditorContentDecorationsLayer>()
      .single
      .decorations;
}

Future<void> _hoverAt(WidgetTester tester, Offset position) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(pointer.hover(position));
}

bool _shouldShow(
  MonacoHoverOptions options,
  MonacoMultiCursorModifier modifier, {
  bool ctrl = false,
  bool meta = false,
  bool alt = false,
}) => options.shouldShowHover(
  multiCursorModifier: modifier,
  ctrlKey: ctrl,
  metaKey: meta,
  altKey: alt,
);

void main() {
  test('hover options default to upstream EditorHover', () {
    const MonacoHoverOptions options = MonacoHoverOptions();
    expect(options.enabled, MonacoHoverEnabled.on);
    expect(options.delay, 300);
    expect(options.hidingDelay, 300);
    expect(options.sticky, isTrue);
    expect(options.above, isTrue);
    expect(options.showLongLineWarning, isTrue);
  });

  test('shouldShowHover mirrors hoverUtils for every enabled mode', () {
    const MonacoHoverOptions on = MonacoHoverOptions();
    expect(_shouldShow(on, MonacoMultiCursorModifier.altKey), isTrue);
    expect(
      _shouldShow(on, MonacoMultiCursorModifier.altKey, alt: true),
      isTrue,
    );

    const MonacoHoverOptions off = MonacoHoverOptions(
      enabled: MonacoHoverEnabled.off,
    );
    expect(
      _shouldShow(off, MonacoMultiCursorModifier.altKey, ctrl: true),
      isFalse,
    );

    const MonacoHoverOptions onModifier = MonacoHoverOptions(
      enabled: MonacoHoverEnabled.onKeyboardModifier,
    );
    // `multiCursorModifier: 'altKey'` -> the trigger modifier is Ctrl/Cmd.
    expect(_shouldShow(onModifier, MonacoMultiCursorModifier.altKey), isFalse);
    expect(
      _shouldShow(onModifier, MonacoMultiCursorModifier.altKey, ctrl: true),
      isTrue,
    );
    expect(
      _shouldShow(onModifier, MonacoMultiCursorModifier.altKey, meta: true),
      isTrue,
    );
    expect(
      _shouldShow(onModifier, MonacoMultiCursorModifier.altKey, alt: true),
      isFalse,
    );
    // `multiCursorModifier: 'ctrlCmd'` -> the trigger modifier is Alt.
    expect(
      _shouldShow(onModifier, MonacoMultiCursorModifier.ctrlCmd, alt: true),
      isTrue,
    );
    expect(
      _shouldShow(onModifier, MonacoMultiCursorModifier.ctrlCmd, ctrl: true),
      isFalse,
    );
  });

  test('hover placement follows editor.hover.above', () {
    // `_findPositionPreference`: above when it fits above with above=true;
    // below when it fits below with above=false.
    expect(
      monacoHoverPlacesAbove(
        preferAbove: true,
        widgetHeight: 40,
        availableAbove: 100,
        availableBelow: 100,
      ),
      isTrue,
    );
    expect(
      monacoHoverPlacesAbove(
        preferAbove: true,
        widgetHeight: 40,
        availableAbove: 10,
        availableBelow: 100,
      ),
      isFalse,
    );
    expect(
      monacoHoverPlacesAbove(
        preferAbove: false,
        widgetHeight: 40,
        availableAbove: 100,
        availableBelow: 100,
      ),
      isFalse,
    );
    expect(
      monacoHoverPlacesAbove(
        preferAbove: false,
        widgetHeight: 40,
        availableAbove: 100,
        availableBelow: 10,
      ),
      isTrue,
    );
  });

  test('hover left edge follows the left-most hover-part range', () {
    // `computeHoverPositions`: secondaryPositionColumn = min(anchor column,
    // start columns of every hover part on the anchor line), clamped to the
    // line's first column.
    final List<MonacoHoverPart> parts = <MonacoHoverPart>[
      MonacoHoverPart(contents: 'first', ordinal: 0, range: Range(1, 5, 1, 9)),
      MonacoHoverPart(contents: 'second', ordinal: 1, range: Range(1, 3, 1, 4)),
      // A part spanning another line does not move the secondary position.
      MonacoHoverPart(contents: 'multi', ordinal: 2, range: Range(1, 1, 2, 2)),
    ];
    expect(
      monacoHoverSecondaryColumn(anchor: const Position(1, 8), parts: parts),
      3,
    );
    // `startColumnBoundary` is the first column of the anchor's view line.
    expect(
      monacoHoverSecondaryColumn(
        anchor: const Position(1, 8),
        parts: parts,
        startColumnBoundary: 4,
      ),
      4,
    );
    expect(
      monacoHoverSecondaryColumn(anchor: const Position(1, 2), parts: parts),
      2,
    );
  });

  test(
    'hover service keeps one part per provider with its own range',
    () async {
      final HoverService service = HoverService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangedHover('high', range: Range(1, 2, 1, 4)),
        priority: 10,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangedHover('low', range: Range(1, 5, 1, 7)),
        priority: 1,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcdef',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final MonacoHover? hover = await service.provideHover(
        controller: controller,
        position: const Position(1, 1),
      );

      expect(hover!.parts.length, 2);
      expect(hover.parts.map((MonacoHoverPart part) => part.contents), <String>[
        'high',
        'low',
      ]);
      expect(hover.parts.map((MonacoHoverPart part) => part.ordinal), <int>[
        0,
        1,
      ]);
      expect(hover.parts[0].range, Range(1, 2, 1, 4));
      expect(hover.parts[1].range, Range(1, 5, 1, 7));
      // `RenderedContentHoverParts._createEditorDecorations` highlights the
      // union (`Range.plusRange`) of all part ranges.
      expect(hover.highlightRange, Range(1, 2, 1, 7));
      expect(hover.contents, 'high\n\n---\n\nlow');
    },
  );

  test('a host-built hover falls back to its own range for highlighting', () {
    final MonacoHover hover = MonacoHover(
      contents: 'tip',
      range: Range(2, 3, 2, 5),
    );
    expect(hover.highlightRange, Range(2, 3, 2, 5));
    expect(hover.parts, isEmpty);
  });

  testWidgets('the hover paints the hoverHighlight decoration', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef',
    );
    addTearDown(controller.dispose);
    // `vsThemeColors` carries `editor.hoverHighlightBackground` (#ADD6FF26).
    await _mount(
      tester,
      controller,
      service: _service(range: Range(1, 2, 1, 5)),
      theme: SemiCodeTheme.fromThemeColors(vsThemeColors),
    );
    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(_hoverFinder, findsOneWidget);
    expect(
      _paintedDecorations(tester).any(
        (EditorDecoration decoration) =>
            decoration.kind == EditorDecorationKind.inline &&
            decoration.range.startLineNumber == 1 &&
            decoration.range.startColumn == 2 &&
            decoration.range.endColumn == 5 &&
            decoration.color == const Color(0x26ADD6FF),
      ),
      isTrue,
      reason: 'editor.hoverHighlightBackground covers the provider range',
    );

    // Leaving the editor hides the hover after `editor.hover.hidingDelay`.
    await _hoverAt(tester, const Offset(520, 300));
    await tester.pump(const Duration(milliseconds: 350));
    expect(_hoverFinder, findsNothing);
    expect(
      _paintedDecorations(tester).any(
        (EditorDecoration decoration) =>
            decoration.color == const Color(0x26ADD6FF),
      ),
      isFalse,
    );
  });

  testWidgets(
    'high-contrast light leaves editor.hoverHighlightBackground unset',
    (WidgetTester tester) async {
      // `editor.hoverHighlightBackground` is registered as `null` for hcLight
      // (`src/vs/platform/theme/common/colors/editorColors.ts`), so no
      // highlight decoration is painted there.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcdef',
      );
      addTearDown(controller.dispose);
      await _mount(
        tester,
        controller,
        service: _service(range: Range(1, 2, 1, 5)),
        theme: SemiCodeTheme.fromThemeColors(hcLightThemeColors),
      );
      await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(_hoverFinder, findsOneWidget);
      expect(
        _paintedDecorations(tester).any(
          (EditorDecoration decoration) =>
              decoration.range.startColumn == 2 &&
              decoration.range.endColumn == 5,
        ),
        isFalse,
      );
    },
  );

  testWidgets('editor.hover.delay postpones the hover', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    await _mount(
      tester,
      controller,
      service: _service(options: const MonacoHoverOptions(delay: 600)),
    );
    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(_hoverFinder, findsNothing);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(_hoverFinder, findsOneWidget);
  });

  testWidgets('editor.action.showHover starts immediately', (
    WidgetTester tester,
  ) async {
    // `hoverActions.ts`: `ContentHoverController.showContentHover(..., Immediate,
    // HoverStartSource.Keyboard, ...)` bypasses `editor.hover.delay`.
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    await _mount(
      tester,
      controller,
      service: _service(options: const MonacoHoverOptions(delay: 600)),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    await tester.pump();
    expect(controller.executeCommand('editor.action.showHover'), isTrue);
    await tester.pump();
    await tester.pump();
    expect(_hoverFinder, findsOneWidget);
  });

  testWidgets('each provider result renders as its own hover row', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    final HoverService service = HoverService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _RangedHover('first tip'),
      priority: 10,
    );
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _RangedHover('second tip'),
      priority: 1,
    );
    await _mount(tester, controller, service: service);
    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(find.text('first tip'), findsOneWidget);
    expect(find.text('second tip'), findsOneWidget);
    // Upstream renders separate `.hover-row`s; the port's merged `contents`
    // separator is not shown as a literal horizontal rule.
    expect(find.textContaining('---'), findsNothing);
  });

  testWidgets('hover works on a read-only editor', (WidgetTester tester) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: MonacoEditorOptions(readOnly: true),
    );
    addTearDown(controller.dispose);
    await _mount(
      tester,
      controller,
      service: _service(contents: 'read only tip', range: Range(1, 1, 1, 4)),
    );
    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(_hoverFinder, findsOneWidget);
    expect(find.text('read only tip'), findsOneWidget);
  });

  testWidgets('editor.hover.enabled off suppresses the mouse hover', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    await _mount(
      tester,
      controller,
      service: _service(
        options: const MonacoHoverOptions(enabled: MonacoHoverEnabled.off),
      ),
    );
    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(_hoverFinder, findsNothing);
  });

  testWidgets('onKeyboardModifier waits for the trigger modifier key', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    await _mount(
      tester,
      controller,
      service: _service(
        options: const MonacoHoverOptions(
          enabled: MonacoHoverEnabled.onKeyboardModifier,
        ),
      ),
    );
    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      _hoverFinder,
      findsNothing,
      reason: 'default multiCursorModifier altKey requires Ctrl/Cmd',
    );

    // `ContentHoverController._onKeyDown` shows the hover for the last mouse
    // position as soon as the trigger modifier goes down.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump();
    expect(_hoverFinder, findsOneWidget);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  });

  testWidgets(
    'editor.hover.sticky false does not keep the hover under the mouse',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      await _mount(
        tester,
        controller,
        service: _service(options: const MonacoHoverOptions(sticky: false)),
      );
      await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(_hoverFinder, findsOneWidget);

      // The hover is placed above the pointer (above defaults to true); moving
      // the pointer onto it must not keep it open when sticky is off.
      await _hoverAt(
        tester,
        tester.getTopLeft(_hoverFinder) + const Offset(4, 4),
      );
      await tester.pump();
      expect(_hoverFinder, findsNothing);
    },
  );

  testWidgets('editor.hover.above false prefers the space below the anchor', (
    WidgetTester tester,
  ) async {
    final StringBuffer buffer = StringBuffer();
    for (int i = 1; i <= 30; i++) {
      buffer.writeln('line $i');
    }
    final MonacoEditorController controller = MonacoEditorController(
      text: buffer.toString(),
    );
    addTearDown(controller.dispose);
    await _mount(
      tester,
      controller,
      service: _service(options: const MonacoHoverOptions(above: false)),
    );
    final Offset pointerPosition = tester.getCenter(
      find.byType(MonacoEditorView),
    );
    await _hoverAt(tester, pointerPosition);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(_hoverFinder, findsOneWidget);
    expect(
      tester.getTopLeft(_hoverFinder).dy,
      greaterThan(pointerPosition.dy),
      reason: 'above=false shows the hover below when there is room',
    );
  });

  testWidgets('a non-modifier key press hides the content hover', (
    WidgetTester tester,
  ) async {
    // `ContentHoverController._onKeyDown` hides the content hover unless the
    // key is a modifier or a (potential) hover shortcut.
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    await _mount(tester, controller, service: _service());
    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(_hoverFinder, findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(_hoverFinder, findsNothing);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
  });

  testWidgets('an unfinished provider shows the Loading... message', (
    WidgetTester tester,
  ) async {
    // `hoverOperation.ts`: at 3 × `editor.hover.delay` the loading message is
    // added (`MarkdownHoverParticipant.createLoadingMessage`).
    final Completer<MonacoHover?> pending = Completer<MonacoHover?>();
    final HoverService service = HoverService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _PendingHover(pending.future),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    await _mount(tester, controller, service: service);
    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Loading...'), findsNothing);
    // The request starts at the 300 ms delay, so the loading message is due
    // at 1200 ms; 1300 ms is safely past it.
    await tester.pump(const Duration(milliseconds: 900));
    expect(_hoverFinder, findsOneWidget);
    expect(find.text('Loading...'), findsOneWidget);

    pending.complete(const MonacoHover(contents: 'Tip'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Loading...'), findsNothing);
    expect(find.text('Tip'), findsOneWidget);
  });
}
