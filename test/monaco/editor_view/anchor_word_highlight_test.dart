// Widget-level behaviour for anchorSelect and wordHighlighter:
//   * the selection anchor renders as the 2px `selection-anchor` bar;
//   * word occurrences render with the theme's wordHighlight* colours;
//   * both update on selection/content/option changes;
//   * the default chords (CtrlCmd+K CtrlCmd+B, CtrlCmd+K CtrlCmd+K, Escape,
//     F7/Shift+F7) are dispatched with the right context keys.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

class _Provider implements DocumentHighlightProvider {
  _Provider(this.result);

  final List<DocumentHighlight> result;
  int calls = 0;

  @override
  Future<List<DocumentHighlight>?> provideDocumentHighlights(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    return result;
  }
}

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  String text = 'foo bar foo',
  MonacoEditorController? controller,
  SemiCodeTheme theme = SemiCodeTheme.vsDark,
  FocusNode? focusNode,
}) async {
  final MonacoEditorController c =
      controller ?? MonacoEditorController(text: text, languageId: 'dart');
  final FocusNode focus = focusNode ?? FocusNode();
  addTearDown(() {
    if (controller == null) c.dispose();
    if (focusNode == null) focus.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 640,
          height: 300,
          child: SemiCodeEditor(controller: c, focusNode: focus, theme: theme),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return c;
}

Future<void> _sendChord(
  WidgetTester tester, {
  LogicalKeyboardKey? modifier,
  LogicalKeyboardKey? secondModifier,
  required LogicalKeyboardKey key,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  if (secondModifier != null) await tester.sendKeyDownEvent(secondModifier);
  await tester.sendKeyEvent(key);
  if (secondModifier != null) await tester.sendKeyUpEvent(secondModifier);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

/// The content-decoration layer is only built when there is at least one
/// decoration, so an empty document state has no such layer.
EditorContentDecorationsLayer? _layerOrNull(WidgetTester tester) {
  final Finder finder = find.byKey(const ValueKey<String>('editor-underlays'));
  if (finder.evaluate().isEmpty) return null;
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    finder,
  );
  final Iterable<EditorContentDecorationsLayer> layers = stack.layers
      .whereType<EditorContentDecorationsLayer>();
  return layers.isEmpty ? null : layers.single;
}

List<EditorDecoration> _anchorDecorations(WidgetTester tester) =>
    (_layerOrNull(tester)?.decorations ?? const <EditorDecoration>[])
        .where((EditorDecoration d) => d.kind == EditorDecorationKind.anchor)
        .toList();

List<EditorDecoration> _wordDecorations(WidgetTester tester) =>
    (_layerOrNull(tester)?.decorations ?? const <EditorDecoration>[])
        .where(
          (EditorDecoration d) =>
              d.kind == EditorDecorationKind.inline ||
              d.kind == EditorDecorationKind.bracketMatch,
        )
        .toList();

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('selection anchor rendering', () {
    testWidgets('paints the 2px anchor bar at the tracked position', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'abc\ndef',
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      await tester.pump();

      List<EditorDecoration> anchors = _anchorDecorations(tester);
      expect(anchors, hasLength(1));
      expect(anchors.single.range, Range(1, 2, 1, 2));
      expect(anchors.single.color.toARGB32(), 0xFF007ACC);
      expect(anchors.single.kind, EditorDecorationKind.anchor);

      // Moving the cursor does not move the anchor marker.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      await tester.pump();
      anchors = _anchorDecorations(tester);
      expect(anchors.single.range, Range(1, 2, 1, 2));

      controller.cancelSelectionAnchor();
      await tester.pump();
      expect(_anchorDecorations(tester), isEmpty);
    });

    testWidgets('the marker follows content edits through the tracked range', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'abc\ndef',
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      controller.setSelectionAnchor();
      await tester.pump();

      controller.value = 'Xabc\ndef';
      await tester.pump();
      expect(_anchorDecorations(tester).single.range, Range(1, 3, 1, 3));

      controller.undo();
      await tester.pump();
      expect(_anchorDecorations(tester).single.range, Range(1, 2, 1, 2));
    });

    testWidgets('switching the controller drops the old marker and shows the '
        'new controller anchor', (WidgetTester tester) async {
      final MonacoEditorController first = MonacoEditorController(text: 'abc');
      final MonacoEditorController second = MonacoEditorController(text: 'xyz');
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      first.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      first.setSelectionAnchor();
      second.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      second.setSelectionAnchor();

      final FocusNode focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 640,
              height: 300,
              child: SemiCodeEditor(
                controller: first,
                focusNode: focus,
                theme: SemiCodeTheme.vsDark,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(_anchorDecorations(tester).single.range, Range(1, 2, 1, 2));

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 640,
              height: 300,
              child: SemiCodeEditor(
                controller: second,
                focusNode: focus,
                theme: SemiCodeTheme.vsDark,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(_anchorDecorations(tester).single.range, Range(1, 3, 1, 3));
    });
  });

  group('word highlight rendering', () {
    testWidgets('paints the occurrences of the cursor word', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'foo bar foo',
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      await tester.pump();

      final List<EditorDecoration> word = _wordDecorations(tester);
      expect(word.map((EditorDecoration d) => d.range), <Range>[
        Range(1, 1, 1, 4),
        Range(1, 9, 1, 12),
      ]);
      expect(
        word.map((EditorDecoration d) => d.color.toARGB32()),
        everyElement(0xB8575757),
        reason: 'vsDark editor.wordHighlightTextBackground',
      );
    });

    testWidgets('updates when the cursor moves to another word, and clears on '
        'whitespace', (WidgetTester tester) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'foo  bar foo',
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      await tester.pump();
      expect(
        _wordDecorations(tester).map((EditorDecoration d) => d.range),
        <Range>[Range(1, 1, 1, 4), Range(1, 10, 1, 13)],
      );

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 7)),
      ]);
      await controller.wordHighlighter.settled;
      await tester.pump();
      expect(
        _wordDecorations(tester).map((EditorDecoration d) => d.range),
        <Range>[Range(1, 6, 1, 9)],
      );

      // Column 5 sits between the two spaces: no word, no highlights.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 5)),
      ]);
      await controller.wordHighlighter.settled;
      await tester.pump();
      expect(_wordDecorations(tester), isEmpty);
    });

    testWidgets('a content edit clears the decorations', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'foo bar foo',
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      await tester.pump();
      expect(_wordDecorations(tester), hasLength(2));

      controller.value = 'foo bar foo!';
      await tester.pump();
      expect(_wordDecorations(tester), isEmpty);
    });

    testWidgets('blur clears the highlights and focus restores them', (
      WidgetTester tester,
    ) async {
      final FocusNode focus = FocusNode();
      addTearDown(focus.dispose);
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'foo bar foo',
        focusNode: focus,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      await tester.pump();
      expect(_wordDecorations(tester), hasLength(2));

      focus.unfocus();
      await tester.pump();
      expect(
        _wordDecorations(tester),
        isEmpty,
        reason: 'upstream stops highlights on editor blur',
      );

      focus.requestFocus();
      await tester.pump();
      await controller.wordHighlighter.settled;
      await tester.pump();
      expect(
        _wordDecorations(tester),
        hasLength(2),
        reason: 'upstream re-runs the query when text focus returns',
      );
    });

    testWidgets('write highlights use wordHighlightStrongBackground', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar foo',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      controller.documentHighlightService.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(<DocumentHighlight>[
          DocumentHighlight(
            range: Range(1, 1, 1, 4),
            kind: DocumentHighlightKind.write,
          ),
          DocumentHighlight(
            range: Range(1, 9, 1, 12),
            kind: DocumentHighlightKind.read,
          ),
        ]),
        priority: 10,
      );
      await _pumpEditor(tester, controller: controller);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      await tester.pump();

      final List<EditorDecoration> word = _wordDecorations(tester);
      expect(word.map((EditorDecoration d) => d.range), <Range>[
        Range(1, 1, 1, 4),
        Range(1, 9, 1, 12),
      ]);
      expect(
        word[0].color.toARGB32(),
        0xB8004972,
        reason: 'write => editor.wordHighlightStrongBackground',
      );
      expect(
        word[1].color.toARGB32(),
        0xB8575757,
        reason: 'read => editor.wordHighlightBackground',
      );
    });

    testWidgets('high-contrast themes draw the wordHighlight border', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'foo bar foo',
        theme: SemiCodeTheme.hcBlack,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      await tester.pump();

      final List<EditorDecoration> word = _wordDecorations(tester);
      expect(word, hasLength(2));
      for (final EditorDecoration decoration in word) {
        expect(decoration.kind, EditorDecorationKind.bracketMatch);
        expect(decoration.borderColor?.toARGB32(), 0xFFF38518);
      }
    });

    testWidgets('occurrencesHighlight off clears and suppresses highlights', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'foo bar foo',
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      await tester.pump();
      expect(_wordDecorations(tester), hasLength(2));

      controller.options = controller.options.copyWith(
        extraOptions: const <String, Object?>{'occurrencesHighlight': 'off'},
      );
      await controller.wordHighlighter.settled;
      await tester.pump();
      expect(_wordDecorations(tester), isEmpty);

      // Moving the cursor while off does not bring them back.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 6)),
      ]);
      await controller.wordHighlighter.settled;
      await tester.pump();
      expect(_wordDecorations(tester), isEmpty);
    });
  });

  group('keyboard dispatch', () {
    testWidgets('CtrlCmd+K CtrlCmd+B sets the anchor and CtrlCmd+K CtrlCmd+K '
        'selects from it', (WidgetTester tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'abc\ndef',
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();

      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.metaLeft,
        key: LogicalKeyboardKey.keyK,
      );
      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.metaLeft,
        key: LogicalKeyboardKey.keyB,
      );
      expect(controller.selectionAnchorSet, isTrue);
      expect(controller.selectionAnchor, const Position(1, 2));

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      await tester.pump();
      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.metaLeft,
        key: LogicalKeyboardKey.keyK,
      );
      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.metaLeft,
        key: LogicalKeyboardKey.keyK,
      );
      expect(controller.primarySelection, Selection(1, 2, 2, 2));
      expect(controller.selectionAnchorSet, isFalse);
      expect(_anchorDecorations(tester), isEmpty);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Escape cancels the anchor before the selection', (
      WidgetTester tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'abc\ndef',
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      controller.setSelectionAnchor();
      controller.setSelections(<Selection>[Selection(1, 1, 1, 3)]);
      await tester.pump();
      expect(controller.selectionAnchorSet, isTrue);

      await _sendChord(tester, key: LogicalKeyboardKey.escape);
      expect(controller.selectionAnchorSet, isFalse);
      expect(
        controller.primarySelection,
        Selection(1, 1, 1, 3),
        reason: 'the first Escape only cancels the anchor',
      );
      expect(_anchorDecorations(tester), isEmpty);

      await _sendChord(tester, key: LogicalKeyboardKey.escape);
      expect(
        controller.primarySelection.getStartPosition(),
        controller.primarySelection.getPosition(),
        reason: 'the next Escape collapses the selection',
      );
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('F7 / Shift+F7 move between highlighted occurrences', (
      WidgetTester tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'foo bar foo',
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      await tester.pump();

      await _sendChord(tester, key: LogicalKeyboardKey.f7);
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 9)),
      );

      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.shiftLeft,
        key: LogicalKeyboardKey.f7,
      );
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 1)),
      );
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('F7 does nothing without highlights', (
      WidgetTester tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'foo  bar',
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 5)),
      ]);
      await controller.wordHighlighter.settled;
      await tester.pump();
      expect(controller.hasWordHighlights, isFalse);

      await _sendChord(tester, key: LogicalKeyboardKey.f7);
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 5)),
      );
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('F7 reveals the destination occurrence through the view hook', (
      WidgetTester tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'foo bar foo',
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await controller.wordHighlighter.settled;
      await tester.pump();

      // The view attaches `revealRangeInCenterIfOutsideViewport` for
      // `WordHighlighter.moveNext` (`_attachWordHighlighterHooks`).
      final void Function(Range)? attached =
          controller.onRevealWordHighlightInCenterIfOutsideViewport;
      expect(attached, isNotNull);
      Range? revealed;
      controller.onRevealWordHighlightInCenterIfOutsideViewport =
          (Range range) {
            revealed = range;
            attached!(range);
          };

      await _sendChord(tester, key: LogicalKeyboardKey.f7);
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 9)),
      );
      expect(revealed, Range(1, 9, 1, 12));
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('CtrlCmd+K sequences that are not anchor commands still run '
        '(comment line)', (WidgetTester tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'abc',
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();

      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.metaLeft,
        key: LogicalKeyboardKey.keyK,
      );
      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.metaLeft,
        key: LogicalKeyboardKey.keyC,
      );
      expect(controller.value, '// abc');
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
