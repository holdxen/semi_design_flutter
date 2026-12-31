// Wave142 sticky-scroll residuals (MON-F-55):
//
// (a) Per-row Flutter focusable nodes. Upstream `RenderedStickyLine`
//     (`stickyScrollWidget.ts:487-495`) builds each `.sticky-line-content` as
//     a `<span role="listitem" tabIndex=0>` in DOM order, and
//     `StickyScrollWidget.focusLineWithIndex` (`:354-358`) focuses that DOM
//     node; `StickyScrollController.focus()` (`:182-198`) starts at the last
//     row. The port gives every rendered row a `Focus` node inside a
//     `FocusTraversalGroup(OrderedTraversalPolicy)` (one `NumericFocusOrder`
//     per row index, so the tab order stays outermost -> innermost despite the
//     Stack's reverse paint/hit order), exposes the row as a focusable/button
//     semantics node whose `focused` flag follows the sticky focus state, and
//     handles Enter/Space activation, Down/Up/Escape and Tab/Shift+Tab on the
//     row node. `focusStickyScroll` and the four sticky key chords still take
//     the editor FocusNode path covered by `sticky_scroll_focus_commands_test`.
//
// (b) `MenuId.StickyScrollContext`. Upstream `StickyScrollController`
//     (`stickyScrollController.ts:120-122, 411-419`) listens for `contextmenu`
//     on the sticky widget root and shows `MenuId.StickyScrollContext` at the
//     pointer with `renderShortTitle: true`. The only editor-contribution item
//     is `ToggleStickyScroll` (`stickyScrollActions.ts:35-40`), rendered as its
//     checked toggled title "Sticky Scroll" (`stickyScrollActions.ts:33`,
//     upstream's default English) with a check mark.
//     `ContextMenuController._onContextMenu` ignores
//     `OVERLAY_WIDGET` targets, so the editor's `EditorContext` menu does not
//     open on a sticky row and `editor.contextmenu: false` does not gate the
//     sticky menu.
//
// (c) Click column. Upstream `StickyScrollWidget.getEditorPositionFromNode`
//     (`stickyScrollWidget.ts:360-374`) maps the clicked leaf token span to
//     its *first* column via `getColumnOfNodeOffset(characterMapping, span, 0)`
//     (`viewLine.ts:746-756`); non-leaf targets (the line container, the empty
//     row tail, the line-number strip) yield no position and the controller
//     falls back to column 1 (`stickyScrollController.ts:312-319`). The port
//     has no DOM span targets: it shapes the paragraph the row paints and
//     floors the pointer into the character cell under it, and the syntax span
//     covering that offset supplies the start column (wave181; the former
//     `charWidth` cell grid lives on in
//     `sticky_scroll_shaped_column_test.dart`'s tab/grapheme/emoji cases).
import 'dart:ui' show SemanticsRole, Tristate;

import 'package:flutter/semantics.dart';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart'
    show Grammar, IThemeProvider;

import 'upstream_feature_support.dart' show rightClickAt;

const String _nestedText =
    'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

const ValueKey<String> _stickyScrollKey = ValueKey<String>(
  'monaco-sticky-scroll',
);
const ValueKey<String> _stickyMenuKey = ValueKey<String>(
  'monaco-sticky-context-menu',
);
const ValueKey<String> _editorMenuKey = ValueKey<String>('monaco-context-menu');
const ValueKey<String> _stickyCheckKey = ValueKey<String>(
  'monaco-sticky-context-check',
);

ValueKey<String> _stickyRowKey(int line) =>
    ValueKey<String>('monaco-sticky-line-$line');
ValueKey<String> _stickyRowBackgroundKey(int line) =>
    ValueKey<String>('monaco-sticky-line-bg-$line');
ValueKey<String> _stickySemanticsKey(int line) =>
    ValueKey<String>('monaco-sticky-semantics-$line');

/// The sticky row's `Focus` widget (debugLabel `monaco-sticky-row-<index>`),
/// index order outermost -> innermost.
Finder _rowFocus(int index) => find.byWidgetPredicate(
  (Widget widget) =>
      widget is Focus && widget.focusNode?.debugLabel == 'monaco-sticky-row-$index',
);

Color? _rowBackground(WidgetTester tester, int line) =>
    tester.widget<Container>(find.byKey(_stickyRowBackgroundKey(line))).color;

Semantics _rowSemantics(WidgetTester tester, int line) =>
    tester.widget<Semantics>(find.byKey(_stickySemanticsKey(line)));

class _Harness {
  _Harness(this.controller, this.scroll, this.focus, this.beforeFocus,
      this.afterFocus);

  final MonacoEditorController controller;
  final EditorScrollState scroll;
  final FocusNode focus;
  final FocusNode beforeFocus;
  final FocusNode afterFocus;
}

/// Hosts the editor between two focusable sentinels so the tab ring around the
/// sticky rows can be observed: before -> rows -> editor -> after.
Widget _host(
  Widget child, {
  required FocusNode beforeFocus,
  required FocusNode afterFocus,
  double width = 500,
  double height = 240,
}) => MaterialApp(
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
              focusNode: beforeFocus,
              child: const SizedBox(width: 40, height: 24),
            ),
            SizedBox(width: width, height: height, child: child),
            Focus(
              focusNode: afterFocus,
              child: const SizedBox(width: 40, height: 24),
            ),
          ],
        ),
      ),
    ),
  ),
);

Future<_Harness> _pump(
  WidgetTester tester, {
  String text = _nestedText,
  MonacoEditorOptions? options,
  SyntaxHighlighter? highlighter,
  bool scrollIntoScope = true,
  bool focusEditor = true,
}) async {
  // A highlighter is only supplied by the column tests; those do not exercise
  // the minimap, and the span fake has no token theme provider. Turning the
  // minimap off keeps the editor off `highlighter.tokenThemeProvider`.
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options ??
        (highlighter == null
            ? null
            : MonacoEditorOptions(minimap: false)),
  );
  final EditorScrollState scroll = EditorScrollState();
  final FocusNode focus = FocusNode(debugLabel: 'editor');
  final FocusNode beforeFocus = FocusNode(debugLabel: 'before');
  final FocusNode afterFocus = FocusNode(debugLabel: 'after');
  addTearDown(() {
    controller.dispose();
    scroll.dispose();
    focus.dispose();
    beforeFocus.dispose();
    afterFocus.dispose();
  });
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        scrollState: scroll,
        focusNode: focus,
        highlighter: highlighter,
      ),
      beforeFocus: beforeFocus,
      afterFocus: afterFocus,
    ),
  );
  await tester.pump();
  if (scrollIntoScope) {
    scroll.setScrollPosition(top: 100);
    await tester.pump();
  }
  if (focusEditor) {
    focus.requestFocus();
    await tester.pump();
  }
  return _Harness(controller, scroll, focus, beforeFocus, afterFocus);
}

/// Clicks the sticky row of [line] at [charOffset] cells into its text (plus
/// [dx] pixels), after making sure the nested scope is scrolled under the
/// viewport top. A click can scroll the editor to the row's line, so the next
/// call resets the scroll offset first.
Future<void> _clickStickyText(
  WidgetTester tester,
  _Harness harness,
  int line,
  double charOffset, {
  double dx = 0,
  double? charWidth,
}) async {
  harness.scroll.setScrollPosition(top: 100);
  await tester.pump();
  final Finder text = find.descendant(
    of: find.byKey(ValueKey<String>('monaco-sticky-line-text-$line')),
    matching: find.byType(Text),
  );
  // The line-number glyph has the same advance as the row's monospace text in
  // the test font; with `lineNumbers: 'off'` there is no glyph to measure and
  // the caller passes the measured cell advance instead.
  final double cell =
      charWidth ??
      tester
          .getSize(
            find.descendant(
              of: find.byKey(_stickyRowKey(line)),
              matching: find.text('$line'),
            ),
          )
          .width;
  final Offset textTopLeft = tester.getTopLeft(text);
  await tester.tapAt(textTopLeft + Offset(charOffset * cell + dx, 10));
  await tester.pump();
}

/// Minimal `SyntaxHighlighter` alias so the column tests can hand the sticky
/// rows token spans without compiling a grammar. Mirrors the fake used by
/// `folding_rendering_test.dart`.
class _TokenSpanHighlighter implements SyntaxHighlighter {
  _TokenSpanHighlighter(this._spansForLine);

  final List<SyntaxSpan> Function(int lineNumber, String content) _spansForLine;

  @override
  Listenable? themeListenable;

  @override
  List<String?> get colorMap => const <String?>[];

  @override
  List<String?> get themeColorMap => const <String?>[];

  @override
  IThemeProvider get tokenThemeProvider => throw UnimplementedError();

  @override
  List<String?>? get colorMapOverride => null;

  @override
  bool setColorMapOverride(List<String?>? colorMap) => false;

  @override
  void followStandaloneColorMapOverride(
    List<String?>? Function()? provider,
  ) {}

  @override
  int get themeRevision => 0;

  @override
  int get textTokenizedLineCount => 0;

  @override
  List<List<SyntaxSpan>> spansForText(String text) => <List<SyntaxSpan>>[];

  @override
  void retheme({
    required Grammar grammar,
    required List<String?> colorMap,
    required int defaultForeground,
  }) {}

  @override
  List<SyntaxSpan> spansFor(
    int lineNumber,
    String Function(int line) lineText, {
    required int totalLines,
  }) {
    final String content = lineText(lineNumber);
    if (content.isEmpty) return const <SyntaxSpan>[];
    return _spansForLine(lineNumber, content);
  }

  @override
  bool hasLine(int lineNumber) => true;

  @override
  int get tokenizedLineCount => 1;

  @override
  int get retokenizedLineCount => 0;

  @override
  void invalidateFrom(int lineNumber) {}

  @override
  void invalidateAll() {}

  @override
  void truncateTo(int lineCount) {}

  @override
  int maxTokenizationLineLength = 20000;
}

/// `root` / `child` split into two token spans each: `ro|ot`, `ch|ild`.
List<SyntaxSpan> _twoTokens(int lineNumber, String content) {
  if (lineNumber == 1 || lineNumber == 2) {
    const int split = 2;
    return <SyntaxSpan>[
      SyntaxSpan(start: 0, end: split, foreground: 0xFF112233),
      SyntaxSpan(start: split, end: content.length, foreground: 0xFF445566),
    ];
  }
  return <SyntaxSpan>[
    SyntaxSpan(start: 0, end: content.length, foreground: 0xFF112233),
  ];
}

String _longLines() => <String>[
  'class A { // ${'x' * 120}',
  '  void f() { // ${'y' * 120}',
  for (int i = 0; i < 8; i++) '    call$i(); // ${'z' * 120}',
  '  }',
  '}',
].join('\n');

/// Token spans for the long-line fixture: `class A `|rest, `  void f() `|rest.
List<SyntaxSpan> _longLineTokens(int lineNumber, String content) {
  final int split = lineNumber == 1 ? 8 : (lineNumber == 2 ? 10 : 0);
  return <SyntaxSpan>[
    if (split > 0)
      SyntaxSpan(start: 0, end: split, foreground: 0xFF112233),
    SyntaxSpan(start: split, end: content.length, foreground: 0xFF445566),
  ];
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('per-row focusable sticky rows', () {
    testWidgets(
      'each sticky row is a tabbable Focus node in DOM order with '
      'button/focusable/focused semantics',
      (WidgetTester tester) async {
        final SemanticsHandle semantics = tester.ensureSemantics();
        final _Harness h = await _pump(tester);
        expect(find.byKey(_stickyScrollKey), findsOneWidget);

        // Upstream row spans: `role="listitem"`, accessible name = the line's
        // text (the port prefixes the line number), `tabIndex = 0`. The port
        // adds button activation and the focusable/focused state.
        // Upstream's accessible name is the row's text; the row content is
        // the raw line (line 2 carries its two-space indentation).
        const List<String> rowLabels = <String>['1: root', '2:   child'];
        for (int i = 0; i < 2; i++) {
          final Semantics row = _rowSemantics(tester, i + 1);
          expect(row.properties.role, SemanticsRole.listItem);
          expect(row.properties.button, isTrue);
          expect(row.properties.focused, isFalse);
          expect(row.properties.label, rowLabels[i]);
          // The platform semantics node carries the button flag and is
          // focusable (Semantics `focused` implies focusable in Flutter; the
          // `isFocused` tristate is false until the row owns sticky focus).
          final SemanticsData data = tester
              .getSemantics(find.byKey(_stickySemanticsKey(i + 1)))
              .getSemanticsData();
          expect(data.flagsCollection.isButton, isTrue);
          expect(data.flagsCollection.isFocused, Tristate.isFalse);
        }

        // One Focus per row, in DOM (outermost -> innermost) order.
        expect(_rowFocus(0), findsOneWidget);
        expect(_rowFocus(1), findsOneWidget);
        expect(
          tester.widget<Focus>(_rowFocus(0)).focusNode!.canRequestFocus,
          isTrue,
        );
        expect(
          tester.widget<Focus>(_rowFocus(1)).focusNode!.canRequestFocus,
          isTrue,
        );

        // Ordered traversal group: row 0 before row 1, even though the Stack
        // paints row 1 (the last/pulled-up row) first.
        final FocusTraversalGroup group = tester.widget<FocusTraversalGroup>(
          find
              .ancestor(
                of: _rowFocus(0),
                matching: find.byType(FocusTraversalGroup),
              )
              .first,
        );
        expect(group.policy, isA<OrderedTraversalPolicy>());
        for (int row = 0; row < 2; row++) {
          final FocusTraversalOrder order = tester.widget<FocusTraversalOrder>(
            find
                .ancestor(
                  of: _rowFocus(row),
                  matching: find.byType(FocusTraversalOrder),
                )
                .first,
          );
          expect((order.order as NumericFocusOrder).order, row.toDouble());
        }

        // The existing focusStickyScroll command still starts at the last row
        // and the semantics `focused` flag / focus background follow it.
        h.controller.executeCommand(MonacoViewCommands.focusStickyScroll);
        await tester.pump();
        expect(_rowSemantics(tester, 2).properties.focused, isTrue);
        expect(_rowSemantics(tester, 1).properties.focused, isFalse);
        expect(_rowBackground(tester, 2), isNotNull);
        expect(_rowBackground(tester, 1), isNull);
        semantics.dispose();
      },
    );

    testWidgets(
      'Tab walks before -> row 1 -> row 2 -> editor -> after and Shift+Tab '
      'reverses; row focus blurs editor text focus',
      (WidgetTester tester) async {
        // Tab focus mode so Tab/Shift+Tab from the editor itself move focus
        // (upstream: the textarea traps Tab unless `editorTabMovesFocus`).
        final _Harness h = await _pump(
          tester,
          options: MonacoEditorOptions(tabFocusMode: true),
        );
        h.beforeFocus.requestFocus();
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'monaco-sticky-row-0',
        );
        // Upstream's textarea loses DOM focus to the row: `editorTextFocus`
        // is false while `stickyScrollFocused` holds.
        expect(h.focus.hasFocus, isFalse);
        expect(_rowBackground(tester, 1), isNotNull);
        expect(_rowSemantics(tester, 1).properties.focused, isTrue);
        expect(_rowSemantics(tester, 2).properties.focused, isFalse);

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'monaco-sticky-row-1',
        );
        expect(_rowBackground(tester, 2), isNotNull);
        expect(_rowBackground(tester, 1), isNull);

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, same(h.focus));
        expect(h.focus.hasFocus, isTrue);
        expect(_rowBackground(tester, 2), isNull);

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, same(h.afterFocus));

        // Backwards: after -> editor -> row 2 -> row 1 -> before.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, same(h.focus));
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'monaco-sticky-row-1',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'monaco-sticky-row-0',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, same(h.beforeFocus));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(_rowBackground(tester, 1), isNull);
      },
    );

    testWidgets('Enter and Space activate the focused sticky row', (
      WidgetTester tester,
    ) async {
      final _Harness h = await _pump(tester);

      // Enter on row 1 (`root`): goToFocusedStickyScrollLine selects (1, 1)
      // and returns focus to the editor.
      h.beforeFocus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'monaco-sticky-row-0',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(1, 1)),
      );
      expect(FocusManager.instance.primaryFocus, same(h.focus));
      expect(h.focus.hasFocus, isTrue);
      // Row 1 is now the viewport top, so the sticky widget is empty.
      expect(find.byKey(_stickyScrollKey), findsNothing);

      // Space activates row 2 (`child`) the same way.
      h.scroll.setScrollPosition(top: 100);
      await tester.pump();
      expect(find.byKey(_stickyScrollKey), findsOneWidget);
      h.beforeFocus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'monaco-sticky-row-1',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(2, 1)),
      );
      expect(FocusManager.instance.primaryFocus, same(h.focus));
      expect(h.focus.hasFocus, isTrue);
    });

    testWidgets(
      'Down/Up move the focused row and Escape returns focus to the editor',
      (WidgetTester tester) async {
        final _Harness h = await _pump(tester);
        h.beforeFocus.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'monaco-sticky-row-0',
        );
        expect(_rowBackground(tester, 1), isNotNull);

        // Down -> selectNextStickyScrollLine: focus and highlight move to row 2.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'monaco-sticky-row-1',
        );
        expect(_rowBackground(tester, 2), isNotNull);
        expect(_rowBackground(tester, 1), isNull);
        expect(_rowSemantics(tester, 2).properties.focused, isTrue);

        // Up -> back to row 1.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'monaco-sticky-row-0',
        );
        expect(_rowBackground(tester, 1), isNotNull);
        expect(_rowBackground(tester, 2), isNull);

        // Escape -> selectEditor: editor focus, no sticky focus highlight, and
        // the arrows drive the editor caret again.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, same(h.focus));
        expect(h.focus.hasFocus, isTrue);
        expect(_rowBackground(tester, 1), isNull);
        expect(_rowBackground(tester, 2), isNull);
        expect(_rowSemantics(tester, 1).properties.focused, isFalse);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(
          h.controller.primarySelection,
          Selection.collapsed(const Position(2, 1)),
        );
      },
    );

    testWidgets('moving focus out of the editor drops the sticky focus state', (
      WidgetTester tester,
    ) async {
      final _Harness h = await _pump(tester);
      h.controller.executeCommand(MonacoViewCommands.focusStickyScroll);
      await tester.pump();
      expect(_rowBackground(tester, 2), isNotNull);
      expect(_rowSemantics(tester, 2).properties.focused, isTrue);

      // `dom.trackFocus(stickyScrollDomNode)` blur -> dispose the focus store:
      // the row highlight / `focused` flag clear and the sticky focus commands
      // stop matching (`stickyScrollFocused == false`).
      h.afterFocus.requestFocus();
      await tester.pump();
      expect(_rowBackground(tester, 1), isNull);
      expect(_rowBackground(tester, 2), isNull);
      expect(_rowSemantics(tester, 2).properties.focused, isFalse);
      h.controller.executeCommand(
        MonacoViewCommands.goToFocusedStickyScrollLine,
      );
      await tester.pump();
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(1, 1)),
      );
    });

    testWidgets('the row semantics focus action focuses the row Focus node', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      final _Harness h = await _pump(tester);
      // The row semantics node exposes the focus action (`Semantics.onFocus`);
      // an assistive-technology focus request focuses the row's Focus node.
      tester.semantics.performAction(
        find.semantics.byLabel(RegExp(r'^2:\s+child$')),
        SemanticsAction.focus,
      );
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'monaco-sticky-row-1',
      );
      expect(h.focus.hasFocus, isFalse);
      expect(_rowSemantics(tester, 2).properties.focused, isTrue);
      expect(_rowBackground(tester, 2), isNotNull);
      semantics.dispose();
    });
  });

  group('MenuId.StickyScrollContext on sticky rows', () {
    testWidgets(
      'a secondary press on a sticky row opens the sticky menu at the pointer '
      'with the checked Sticky Scroll toggle, not EditorContext',
      (WidgetTester tester) async {
        final _Harness h = await _pump(tester);
        final Offset pointer =
            tester.getTopLeft(find.byKey(_stickyRowKey(2))) +
            const Offset(60, 10);
        await rightClickAt(tester, pointer);

        expect(find.byKey(_stickyMenuKey), findsOneWidget);
        // `ContextMenuController._onContextMenu` ignores OVERLAY_WIDGET
        // targets, so the editor menu must not open for the sticky overlay.
        expect(find.byKey(_editorMenuKey), findsNothing);
        // `renderShortTitle: true` + toggled title: the checked "Sticky Scroll"
        // item (`stickyScrollActions.ts:33`, upstream default English), and
        // only that editor-contribution item.
        expect(find.text('Sticky Scroll'), findsOneWidget);
        expect(find.text('粘性滚动'), findsNothing);
        expect(find.byKey(_stickyCheckKey), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(_stickyMenuKey),
            matching: find.byType(InkWell),
          ),
          findsOneWidget,
        );

        // Anchored at the pointer (not clamped: the press is inside the
        // viewport), and the caret/selection is untouched by the press.
        final Rect menuRect = tester.getRect(find.byKey(_stickyMenuKey));
        expect(menuRect.left, closeTo(pointer.dx, 0.5));
        expect(menuRect.top, closeTo(pointer.dy, 0.5));
        expect(
          h.controller.primarySelection,
          Selection.collapsed(const Position(1, 1)),
        );
        expect(h.controller.options.stickyScroll, isTrue);
        expect(find.byKey(_stickyScrollKey), findsOneWidget);
      },
    );

    testWidgets('the Toggle Sticky Scroll item runs editor.action.toggleStickyScroll '
        'and closes the menu', (WidgetTester tester) async {
      final _Harness h = await _pump(tester);
      final Offset pointer =
          tester.getTopLeft(find.byKey(_stickyRowKey(2))) +
          const Offset(60, 10);
      await rightClickAt(tester, pointer);
      expect(find.byKey(_stickyMenuKey), findsOneWidget);

      await tester.tap(find.text('Sticky Scroll'));
      await tester.pump();
      expect(h.controller.options.stickyScroll, isFalse);
      expect(find.byKey(_stickyScrollKey), findsNothing);
      expect(find.byKey(_stickyMenuKey), findsNothing);
    });

    testWidgets(
      'the sticky widget root is the context-menu target: line-number strip '
      'and empty row tail open the same menu',
      (WidgetTester tester) async {
        final _Harness h = await _pump(tester);
        final Rect row1 = tester.getRect(find.byKey(_stickyRowKey(1)));
        final Rect row2 = tester.getRect(find.byKey(_stickyRowKey(2)));
        expect(h.controller.options.stickyScroll, isTrue);

        // Line-number strip of row 2 (left of the text).
        await rightClickAt(tester, Offset(row2.left + 10, row2.center.dy));
        expect(find.byKey(_stickyMenuKey), findsOneWidget);
        expect(find.text('Sticky Scroll'), findsOneWidget);
        // Escape closes it without running the toggle.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.byKey(_stickyMenuKey), findsNothing);
        expect(h.controller.options.stickyScroll, isTrue);
        expect(find.byKey(_stickyScrollKey), findsOneWidget);

        // Empty tail of row 1, right of the text and inside the line-content
        // span's full width (upstream `width: --vscode-editorStickyScroll-
        // scrollableWidth`). It stops at the strip: the host is
        // `editorWidth - verticalScrollbarWidth` wide
        // (`stickyScrollWidget.ts:193`) and `view.ts:290` appends the minimap
        // above the overlay widgets, so the row's last `minimapWidth` px belong
        // to the strip now.
        final Rect strip = tester.getRect(find.byType(EditorMinimap));
        expect(row1.right, closeTo(strip.right, 0.01));
        await rightClickAt(tester, Offset(strip.left - 4, row1.center.dy));
        expect(find.byKey(_stickyMenuKey), findsOneWidget);
      },
    );

    testWidgets(
      'editor.contextmenu:false does not suppress the sticky context menu',
      (WidgetTester tester) async {
        final _Harness h = await _pump(
          tester,
          options: MonacoEditorOptions(
            extraOptions: const <String, Object?>{'contextmenu': false},
          ),
        );
        final Offset pointer =
            tester.getTopLeft(find.byKey(_stickyRowKey(1))) +
            const Offset(40, 10);
        await rightClickAt(tester, pointer);
        // The sticky listener is registered directly on the widget root, not
        // through `ContextMenuController` (which is what reads the option).
        expect(find.byKey(_stickyMenuKey), findsOneWidget);
        expect(find.byKey(_editorMenuKey), findsNothing);
        expect(find.text('Sticky Scroll'), findsOneWidget);
        expect(
          h.controller.primarySelection,
          Selection.collapsed(const Position(1, 1)),
        );
      },
    );

    testWidgets(
      'Enter runs the active sticky-menu item; Escape closes the menu without '
      'running it',
      (WidgetTester tester) async {
        final _Harness h = await _pump(tester);
        final Offset pointer =
            tester.getTopLeft(find.byKey(_stickyRowKey(2))) +
            const Offset(60, 10);

        // Enter: runs the only item (`toggleStickyScroll`).
        await rightClickAt(tester, pointer);
        expect(find.byKey(_stickyMenuKey), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(h.controller.options.stickyScroll, isFalse);
        expect(find.byKey(_stickyMenuKey), findsNothing);

        // Escape: closes the menu and leaves sticky scroll enabled.
        h.controller.options = h.controller.options.copyWith(stickyScroll: true);
        await tester.pump();
        h.focus.requestFocus();
        await tester.pump();
        final Offset pointer2 =
            tester.getTopLeft(find.byKey(_stickyRowKey(1))) +
            const Offset(40, 10);
        await rightClickAt(tester, pointer2);
        expect(find.byKey(_stickyMenuKey), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.byKey(_stickyMenuKey), findsNothing);
        expect(h.controller.options.stickyScroll, isTrue);
        expect(find.byKey(_stickyScrollKey), findsOneWidget);
      },
    );

    testWidgets(
      'while a Tab-focused row still owns Flutter focus the open sticky menu '
      'owns the keyboard',
      (WidgetTester tester) async {
        final _Harness h = await _pump(tester);
        h.beforeFocus.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'monaco-sticky-row-0',
        );

        final Offset pointer =
            tester.getTopLeft(find.byKey(_stickyRowKey(2))) +
            const Offset(60, 10);
        // A right-click does not move Flutter focus: the row Focus node still
        // owns it while the sticky menu is open.
        await rightClickAt(tester, pointer);
        expect(find.byKey(_stickyMenuKey), findsOneWidget);
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'monaco-sticky-row-0',
        );

        // Escape goes to the menu (it must not run `selectEditor`): the menu
        // closes and the row stays focused, sticky scroll still enabled.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.byKey(_stickyMenuKey), findsNothing);
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'monaco-sticky-row-0',
        );
        expect(h.controller.options.stickyScroll, isTrue);

        // Enter runs the menu item (not `goToFocusedStickyScrollLine`):
        // ToggleStickyScroll takes the editor focus back because the sticky
        // widget was focused, then the row's Focus node is detached.
        await rightClickAt(tester, pointer);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(h.controller.options.stickyScroll, isFalse);
        expect(find.byKey(_stickyMenuKey), findsNothing);
        expect(FocusManager.instance.primaryFocus, same(h.focus));
      },
    );

    testWidgets(
      'an outside press or the mouse wheel closes the sticky menu; right-click '
      'on the editor text still opens EditorContext',
      (WidgetTester tester) async {
        final _Harness h = await _pump(tester);
        final Offset pointer =
            tester.getTopLeft(find.byKey(_stickyRowKey(2))) +
            const Offset(60, 10);

        // Outside primary press: the barrier closes the menu and consumes the
        // press (like the existing EditorContext barrier).
        await rightClickAt(tester, pointer);
        expect(find.byKey(_stickyMenuKey), findsOneWidget);
        await tester.tapAt(const Offset(250, 200));
        await tester.pump();
        expect(find.byKey(_stickyMenuKey), findsNothing);
        expect(h.controller.options.stickyScroll, isTrue);

        // Mouse wheel hides the context view (`ContextMenuController`'s
        // onMouseWheel behavior).
        await rightClickAt(tester, pointer);
        expect(find.byKey(_stickyMenuKey), findsOneWidget);
        final TestPointer wheel = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          wheel.hover(const Offset(250, 150)),
        );
        await tester.sendEventToBinding(wheel.scroll(const Offset(0, 120)));
        await tester.pump();
        expect(find.byKey(_stickyMenuKey), findsNothing);

        // A secondary press on the editor text below the sticky rows opens
        // `MenuId.EditorContext`, not `MenuId.StickyScrollContext`.
        await rightClickAt(tester, const Offset(150, 150));
        expect(find.byKey(_editorMenuKey), findsOneWidget);
        expect(find.byKey(_stickyMenuKey), findsNothing);

        // ... and a right-click back on a sticky row replaces that editor menu
        // with the sticky menu (one context view at a time).
        await rightClickAt(tester, pointer);
        expect(find.byKey(_stickyMenuKey), findsOneWidget);
        expect(find.byKey(_editorMenuKey), findsNothing);
      },
    );
  });

  group('sticky click column (upstream leaf-span mapping)', () {
    testWidgets(
      'a click on an unstyled sticky line (one implicit span) maps to column 1 '
      'anywhere inside the text, and to 1 in the gutter and the tail',
      (WidgetTester tester) async {
        final _Harness h = await _pump(tester);
        final double charWidth = tester
            .getSize(
              find.descendant(
                of: find.byKey(_stickyRowKey(1)),
                matching: find.text('1'),
              ),
            )
            .width;
        // No highlighter: the row is a single `Text` span, like upstream's
        // single mtk1 token. `getColumnOfNodeOffset(..., 0)` yields column 1
        // regardless of where inside the span the pointer landed.
        for (final double chars in <double>[0.5, 2.5, 3.9]) {
          await _clickStickyText(tester, h, 1, chars);
          expect(
            h.controller.primarySelection,
            Selection.collapsed(const Position(1, 1)),
            reason: 'plain single span clicked at $chars cells',
          );
        }
        // The empty tail right of `root` is the non-leaf line container
        // upstream: fallback column 1 (not max column).
        await _clickStickyText(tester, h, 1, 10.0, dx: charWidth * 0.2);
        expect(
          h.controller.primarySelection,
          Selection.collapsed(const Position(1, 1)),
        );
        // The line-number strip is not text: column 1.
        h.scroll.setScrollPosition(top: 100);
        await tester.pump();
        final Rect row2 = tester.getRect(find.byKey(_stickyRowKey(2)));
        await tester.tapAt(Offset(row2.left + 10, row2.center.dy));
        await tester.pump();
        expect(
          h.controller.primarySelection,
          Selection.collapsed(const Position(2, 1)),
        );
      },
    );

    testWidgets(
      "a click inside a syntax token span maps to that span's first column "
      '(shaped cells locate the span; boundaries included)',
      (WidgetTester tester) async {
        final _Harness h = await _pump(
          tester,
          highlighter: _TokenSpanHighlighter(_twoTokens),
        );

        // `root` = `ro` [0,2) + `ot` [2,4): clicking either cell of the first
        // token is column 1, either cell of the second token is column 3.
        for (final (double chars, int column) in <(double, int)>[
          (0.2, 1),
          (1.9, 1),
          (2.0, 3),
          (3.5, 3),
        ]) {
          await _clickStickyText(tester, h, 1, chars);
          expect(
            h.controller.primarySelection,
            Selection.collapsed(Position(1, column)),
            reason: 'root clicked at $chars cells',
          );
        }

        // `child` = `ch` [0,2) + `ild` [2,5): column 1 in the first token,
        // column 3 in the second.
        for (final (double chars, int column) in <(double, int)>[
          (1.5, 1),
          (2.5, 3),
          (4.9, 3),
        ]) {
          await _clickStickyText(tester, h, 2, chars);
          expect(
            h.controller.primarySelection,
            Selection.collapsed(Position(2, column)),
            reason: 'child clicked at $chars cells',
          );
        }

        // Beyond the text: the line container is not a leaf token span, so
        // upstream's fallback is column 1 (not the clamped max column).
        await _clickStickyText(tester, h, 1, 20.0);
        expect(
          h.controller.primarySelection,
          Selection.collapsed(const Position(1, 1)),
        );
      },
    );

    testWidgets(
      'with scrollWithEditor the pointer is mapped back through the horizontal '
      'scroll before the token span is hit-tested',
      (WidgetTester tester) async {
        final _Harness h = await _pump(
          tester,
          text: _longLines(),
          highlighter: _TokenSpanHighlighter(_longLineTokens),
          scrollIntoScope: false,
        );
        // `scrollWithEditor` default true: the sticky text widget is translated
        // by `-scrollLeft` (40px = 5 cells at 8px), so the row text's top-left
        // is at `textLeft - 5 cells`; the 10.5-cell content offset is drawn at
        // `textTopLeft + 10.5 cells` (local x = textLeft + 5.5 cells, inside
        // the visible clipped text area).
        h.scroll.setScrollPosition(top: 4 * 19.0, left: 40);
        await tester.pump();
        expect(find.byKey(_stickyScrollKey), findsOneWidget);

        // Row 2 (`  void f() { ...`) tokens: [0,10) and [10,...). Content
        // offset 10.5 is in the second token -> its start column 11.
        final Finder row2Text = find.descendant(
          of: find.byKey(const ValueKey<String>('monaco-sticky-line-text-2')),
          matching: find.byType(Text),
        );
        final double charWidth = tester
            .getSize(
              find.descendant(
                of: find.byKey(_stickyRowKey(2)),
                matching: find.text('2'),
              ),
            )
            .width;
        final Offset textTopLeft = tester.getTopLeft(row2Text);
        final Offset click = textTopLeft + Offset(10.5 * charWidth, 10);
        await tester.tapAt(click);
        await tester.pump();
        expect(
          h.controller.primarySelection,
          Selection.collapsed(const Position(2, 11)),
        );

        // `scrollWithEditor: false`: the text does not move with the horizontal
        // scroll, so the same local x (4.5 cells) is content offset 4.5 ->
        // the first token `  void f() ` -> column 1.
        h.controller.options = h.controller.options.copyWith(
          extraOptions: <String, Object?>{
            'stickyScroll': <String, Object?>{'scrollWithEditor': false},
          },
        );
        h.scroll.setScrollPosition(top: 4 * 19.0, left: 40);
        await tester.pump();
        final Offset textTopLeft2 = tester.getTopLeft(
          find.descendant(
            of: find.byKey(
              const ValueKey<String>('monaco-sticky-line-text-2'),
            ),
            matching: find.byType(Text),
          ),
        );
        await tester.tapAt(textTopLeft2 + Offset(4.5 * charWidth, 10));
        await tester.pump();
        expect(
          h.controller.primarySelection,
          Selection.collapsed(const Position(2, 1)),
        );
      },
    );

    testWidgets(
      'lineNumbers:off still measures the text from after the folding-icon slot',
      (WidgetTester tester) async {
        final _Harness h = await _pump(
          tester,
          highlighter: _TokenSpanHighlighter(_twoTokens),
        );
        // Measure the cell advance on the default (line numbers on) row: the
        // line-number glyph shares the editor monospace advance in the test
        // font. The cell stays the same when line numbers are turned off.
        final double charWidth = tester
            .getSize(
              find.descendant(
                of: find.byKey(_stickyRowKey(1)),
                matching: find.text('1'),
              ),
            )
            .width;
        h.controller.options = h.controller.options.copyWith(
          lineNumbers: MonacoLineNumbers.off,
        );
        await tester.pump();
        expect(
          find.descendant(
            of: find.byKey(_stickyRowKey(1)),
            matching: find.text('1'),
          ),
          findsNothing,
        );
        // 'root' = `ro` [0,2) + `ot` [2,4); 2.5 cells into the text is the
        // second token (column 3). The row keeps its 26px folding-icon slot
        // even though `_gutterWidth()` is 0 with line numbers off, so the slot
        // must be part of the text-left offset used by the hit-test.
        await _clickStickyText(tester, h, 1, 2.5, charWidth: charWidth);
        expect(
          h.controller.primarySelection,
          Selection.collapsed(const Position(1, 3)),
        );
      },
    );
  });
}
