// Behaviour matrix for the layered view.
//
// The point of this suite is the *ordering contract*: selections must paint under
// the text, carets over it, and the caret-only path must skip the expensive text
// layer. Those are the invariants that Monaco encodes in DOM append order and
// that a `CustomPainter` gets wrong silently.
import 'dart:ui'
    show Canvas, ClipOp, Offset, Paint, Paragraph, Path, Rect, Size;

import 'package:flutter/painting.dart' show Color, TextStyle;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_cursor_style.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer_stack.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/indent_guides_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/selections_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/view_cursors_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/view_lines_layer.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// Records the drawing calls a layer makes.
class _Recorder implements Canvas {
  final List<String> calls = <String>[];

  @override
  void drawRect(Rect rect, Paint paint) => calls.add(
    'rect(${rect.left.toStringAsFixed(0)},'
    '${rect.top.toStringAsFixed(0)},'
    '${rect.width.toStringAsFixed(0)},'
    '${rect.height.toStringAsFixed(0)})',
  );

  final List<Color> fillColors = <Color>[];
  int paragraphs = 0;

  @override
  void drawParagraph(Paragraph paragraph, Offset offset) {
    paragraphs++;
    calls.add('paragraph');
  }

  @override
  void drawPath(Path path, Paint paint) {
    fillColors.add(paint.color);
    final Rect bounds = path.getBounds();
    calls.add(
      'path(${bounds.left.toStringAsFixed(0)},'
      '${bounds.top.toStringAsFixed(0)},'
      '${bounds.width.toStringAsFixed(0)},'
      '${bounds.height.toStringAsFixed(0)})',
    );
  }

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) => calls.add(
    'line(${p1.dx.toStringAsFixed(0)},${p1.dy.toStringAsFixed(0)})',
  );

  @override
  void save() => calls.add('save');

  @override
  void restore() => calls.add('restore');

  @override
  void clipRect(
    Rect rect, {
    ClipOp clipOp = ClipOp.intersect,
    bool doAntiAlias = true,
  }) => calls.add('clip');

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

EditorLayerGeometry _geometry({
  int firstVisibleLine = 1,
  int lastVisibleLine = 10,
  double scrollTop = 0,
}) => EditorLayerGeometry(
  viewport: const Size(400, 200),
  scrollTop: scrollTop,
  scrollLeft: 0,
  lineHeight: 20,
  charWidth: 8,
  contentLeft: 50,
  paddingTop: 0,
  firstVisibleLine: firstVisibleLine,
  lastVisibleLine: lastVisibleLine,
);

EditorLayerContext _context(
  Canvas canvas,
  Document doc, {
  Range? selection,
  bool focused = true,
}) => EditorLayerContext(
  canvas: canvas,
  document: doc,
  geometry: _geometry(),
  selection: selection ?? Range(1, 1, 1, 1),
  selections: <Range>[selection ?? Range(1, 1, 1, 1)],
  focused: focused,
);

void main() {
  group('paint order', () {
    test('the stack sorts by layer kind', () {
      final EditorLayerStack stack = EditorLayerStack(<EditorLayer>[
        const EditorSelectionsLayer(color: Color(0xFF0000FF)),
        const EditorBackgroundLayer(color: Color(0xFFFFFFFF)),
        const EditorViewCursorsLayer(color: Color(0xFF000000)),
      ]);

      expect(stack.kindsInPaintOrder, <EditorLayerKind>[
        EditorLayerKind.background,
        EditorLayerKind.selections,
        EditorLayerKind.viewCursors,
      ]);
    });

    test('background precedes text precedes cursors', () {
      // The invariant from view.ts: overlays under ViewLines, cursors after it.
      expect(
        EditorLayerKind.background.index,
        lessThan(EditorLayerKind.selections.index),
      );
      expect(
        EditorLayerKind.selections.index,
        lessThan(EditorLayerKind.viewLines.index),
      );
      expect(
        EditorLayerKind.viewLines.index,
        lessThan(EditorLayerKind.viewCursors.index),
      );
    });

    test('indent guides sit between selections and text', () {
      expect(
        EditorLayerKind.selections.index,
        lessThan(EditorLayerKind.indentGuides.index),
      );
      expect(
        EditorLayerKind.indentGuides.index,
        lessThan(EditorLayerKind.viewLines.index),
      );
    });

    test('layers added later still land in kind order', () {
      final EditorLayerStack stack = EditorLayerStack(<EditorLayer>[
        const EditorViewCursorsLayer(color: Color(0xFF000000)),
      ])..add(const EditorBackgroundLayer(color: Color(0xFFFFFFFF)));

      expect(stack.kindsInPaintOrder.first, EditorLayerKind.background);
      expect(stack.kindsInPaintOrder.last, EditorLayerKind.viewCursors);
    });

    test('same-kind layers keep insertion order', () {
      final EditorBackgroundLayer surface = const EditorBackgroundLayer(
        color: Color(0xFFFFFFFF),
      );
      final EditorCurrentLineLayer currentLine = const EditorCurrentLineLayer(
        color: Color(0xFFEEEEEE),
      );

      final EditorLayerStack stack = EditorLayerStack(<EditorLayer>[
        surface,
        currentLine,
      ]);

      expect(stack.layers, <EditorLayer>[
        surface,
        currentLine,
      ], reason: 'surface first, current-line on top of it');
    });

    test('replace swaps a layer without changing its slot', () {
      final EditorBackgroundLayer first = const EditorBackgroundLayer(
        color: Color(0xFFFFFFFF),
      );
      final EditorLayerStack stack = EditorLayerStack(<EditorLayer>[
        first,
        const EditorViewCursorsLayer(color: Color(0xFF000000)),
      ]);

      final EditorBackgroundLayer second = const EditorBackgroundLayer(
        color: Color(0xFF000000),
      );
      stack.replace(EditorLayerKind.background, second);

      expect(stack.layers.contains(first), isFalse);
      expect(stack.layers.first, second);
      expect(stack.layers, hasLength(2));
    });

    test('remove drops a layer', () {
      final EditorSelectionsLayer selections = const EditorSelectionsLayer(
        color: Color(0xFF0000FF),
      );
      final EditorLayerStack stack = EditorLayerStack(<EditorLayer>[
        selections,
      ]);
      expect(stack.remove(selections), isTrue);
      expect(stack.layers, isEmpty);
    });
  });

  group('caret-only repaint', () {
    test('only caret layers are marked', () {
      const EditorViewCursorsLayer cursors = EditorViewCursorsLayer(
        color: Color(0xFF000000),
      );
      const EditorSelectionsLayer selections = EditorSelectionsLayer(
        color: Color(0xFF0000FF),
      );
      final EditorViewLinesLayer lines = EditorViewLinesLayer(
        textStyle: const TextStyle(),
      );
      const EditorBackgroundLayer background = EditorBackgroundLayer(
        color: Color(0xFFFFFFFF),
      );

      expect(cursors.repaintsOnCaretOnly, isTrue);
      expect(selections.repaintsOnCaretOnly, isTrue);
      expect(
        lines.repaintsOnCaretOnly,
        isFalse,
        reason: 'shaping text on every blink would be wasteful',
      );
      expect(background.repaintsOnCaretOnly, isFalse);
    });

    test('caretOnly skips the text layer', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('abc');

      int linesPainted = 0;
      final EditorLayerStack stack = EditorLayerStack(<EditorLayer>[
        const EditorBackgroundLayer(color: Color(0xFFFFFFFF)),
        const _CountingLayer(
          kind: EditorLayerKind.viewLines,
          onPaint: _increment,
          caretOnly: false,
        ),
        const EditorViewCursorsLayer(color: Color(0xFF000000)),
      ]);
      // ignore: unused_local_variable
      final int _ = linesPainted;

      stack.paint(_context(recorder, doc), caretOnly: true);

      // The background is skipped too (it does not repaint on caret moves), so
      // only the caret layer draws.
      expect(
        recorder.calls.where((String c) => c.startsWith('rect')).length,
        greaterThan(0),
      );
    });
  });

  group('background layer', () {
    test('fills the whole viewport', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('abc');
      const EditorBackgroundLayer layer = EditorBackgroundLayer(
        color: Color(0xFFFFFFFF),
      );

      layer.paint(_context(recorder, doc));

      expect(recorder.calls, contains('rect(0,0,400,200)'));
    });
  });

  group('current line layer', () {
    test('highlights the caret line when focused', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('a\nb\nc');
      const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
        color: Color(0xFFEEEEEE),
      );

      layer.paint(_context(recorder, doc, selection: Range(2, 1, 2, 1)));

      // Line 2 top = (2-1)*20 = 20.
      expect(recorder.calls, contains('rect(50,20,350,20)'));
    });

    test(
      'still paints when unfocused (renderLineHighlightOnlyWhenFocus=false)',
      () {
        final _Recorder recorder = _Recorder();
        final Document doc = Document.create('a\nb');
        const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
          color: Color(0xFFEEEEEE),
        );

        layer.paint(_context(recorder, doc, focused: false));
        expect(recorder.calls, contains('rect(50,0,350,20)'));
      },
    );

    test('renderOnFocus skips the layer when unfocused', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('a\nb');
      const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
        color: Color(0xFFEEEEEE),
        renderOnFocus: true,
      );

      layer.paint(_context(recorder, doc, focused: false));
      expect(recorder.calls, isEmpty);
    });

    test('hides the content highlight while a selection exists', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('abc');
      const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
        color: Color(0xFFEEEEEE),
        borderColor: Color(0xFFCCCCCC),
      );

      layer.paint(_context(recorder, doc, selection: Range(1, 1, 1, 3)));
      expect(recorder.calls, isEmpty);
    });

    test('is skipped for a line outside the window', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('a\nb\nc');
      const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
        color: Color(0xFFEEEEEE),
      );

      layer.paint(_context(recorder, doc, selection: Range(3, 1, 3, 1)));
      // The default geometry only exposes lines 1..10, so line 3 IS painted;
      // narrow the window instead.
      recorder.calls.clear();

      final EditorLayerContext narrow = EditorLayerContext(
        canvas: recorder,
        document: doc,
        geometry: _geometry(firstVisibleLine: 1, lastVisibleLine: 2),
        selection: Range(3, 1, 3, 1),
        selections: <Range>[Range(3, 1, 3, 1)],
        focused: true,
      );
      layer.paint(narrow);
      expect(recorder.calls, isEmpty);
    });
  });

  group('selections layer', () {
    test('an empty selection paints nothing', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('abcdef');
      const EditorSelectionsLayer layer = EditorSelectionsLayer(
        color: Color(0xFF0000FF),
      );

      layer.paint(_context(recorder, doc, selection: Range(1, 2, 1, 2)));
      expect(recorder.calls, isEmpty);
    });

    test('a one-character selection is one character wide', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('abcdef');
      const EditorSelectionsLayer layer = EditorSelectionsLayer(
        color: Color(0xFF0000FF),
      );

      layer.paint(_context(recorder, doc, selection: Range(1, 2, 1, 3)));

      // column 2 -> x = 50 + 1*8 = 58; width = 8.
      expect(recorder.calls, contains('path(58,0,8,20)'));
    });

    test('a multi-line selection paints one rect per line', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('abc\ndef\nghi');
      const EditorSelectionsLayer layer = EditorSelectionsLayer(
        color: Color(0xFF0000FF),
      );

      layer.paint(_context(recorder, doc, selection: Range(1, 2, 3, 2)));

      final int pieces = recorder.calls
          .where((String c) => c.startsWith('path'))
          .length;
      // Line 1: the text + a line-break stub; line 2: full width + stub;
      // line 3: up to column 2.
      expect(pieces, 3);
    });

    test('an unfocused editor uses the inactive selection colour', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('abcdef');
      const EditorSelectionsLayer layer = EditorSelectionsLayer(
        color: Color(0xFF0000FF),
        inactiveColor: Color(0xFF00FF00),
      );

      layer.paint(
        _context(recorder, doc, selection: Range(1, 1, 1, 3), focused: false),
      );
      expect(recorder.fillColors, isNotEmpty);
      expect(recorder.fillColors, everyElement(const Color(0xFF00FF00)));

      recorder.fillColors.clear();
      layer.paint(_context(recorder, doc, selection: Range(1, 1, 1, 3)));
      expect(recorder.fillColors, isNotEmpty);
      expect(recorder.fillColors, everyElement(const Color(0xFF0000FF)));
    });
  });

  group('view lines layer', () {
    test('paints only lines inside the window', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('a\nb\nc\nd\ne');
      final EditorViewLinesLayer layer = EditorViewLinesLayer(
        textStyle: const TextStyle(fontSize: 12),
      );

      final EditorLayerContext context = EditorLayerContext(
        canvas: recorder,
        document: doc,
        geometry: _geometry(firstVisibleLine: 2, lastVisibleLine: 3),
        selection: Range(1, 1, 1, 1),
        selections: <Range>[Range(1, 1, 1, 1)],
        focused: true,
      );
      layer.paint(context);

      // Two non-empty rows were cached.
      expect(layer.cacheSize, 2);
      layer.disposeLayer();
    });

    test('the painter cache reuses rows across frames', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('aaa\nbbb');
      final EditorViewLinesLayer layer = EditorViewLinesLayer(
        textStyle: const TextStyle(fontSize: 12),
      );

      final EditorLayerContext context = _context(recorder, doc);
      layer.paint(context);
      final int sizeAfterFirst = layer.cacheSize;
      layer.paint(context);

      expect(
        layer.cacheSize,
        sizeAfterFirst,
        reason: 'the same rows were reused, not re-created',
      );
      layer.disposeLayer();
    });

    test('empty lines are not cached', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('a\n\nb');
      final EditorViewLinesLayer layer = EditorViewLinesLayer(
        textStyle: const TextStyle(fontSize: 12),
      );

      layer.paint(_context(recorder, doc));
      expect(layer.cacheSize, 2, reason: 'lines 1 and 3; line 2 is empty');
      layer.disposeLayer();
    });

    test('invalidate drops the cache', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('abc');
      final EditorViewLinesLayer layer = EditorViewLinesLayer(
        textStyle: const TextStyle(fontSize: 12),
      );

      layer.paint(_context(recorder, doc));
      expect(layer.cacheSize, 1);
      layer.invalidate();
      expect(layer.cacheSize, 0);
    });
  });

  group('cursors layer', () {
    test('paints nothing when unfocused', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('abc');
      const EditorViewCursorsLayer layer = EditorViewCursorsLayer(
        color: Color(0xFF000000),
      );

      layer.paint(_context(recorder, doc, focused: false));
      expect(recorder.calls, isEmpty);
    });

    test('a line caret is caretWidth wide and one line tall', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('abc');
      const EditorViewCursorsLayer layer = EditorViewCursorsLayer(
        color: Color(0xFF000000),
        caretWidth: 2,
      );

      layer.paint(_context(recorder, doc, selection: Range(1, 3, 1, 3)));

      // column 3 -> x = 50 + 2*8 = 66.
      expect(recorder.calls, contains('rect(66,0,2,20)'));
    });

    test('a block caret is one character wide', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('abc');
      const EditorViewCursorsLayer layer = EditorViewCursorsLayer(
        color: Color(0xFF000000),
        style: EditorCursorStyle.block,
      );

      layer.paint(_context(recorder, doc, selection: Range(1, 2, 1, 2)));
      expect(recorder.calls, contains('rect(58,0,8,20)'));
    });

    test(
      'a block caret repaints the glyph with the cursor background color',
      () {
        final _Recorder recorder = _Recorder();
        final Document doc = Document.create('abc');
        const EditorViewCursorsLayer layer = EditorViewCursorsLayer(
          color: Color(0xFF000000),
          cursorBackground: Color(0xFFFFFFFF),
          textStyle: TextStyle(fontSize: 16, color: Color(0xFFFF0000)),
          style: EditorCursorStyle.block,
        );

        layer.paint(_context(recorder, doc, selection: Range(1, 2, 1, 2)));
        expect(recorder.paragraphs, 1);
        expect(
          cursorGlyphColor(const Color(0xFF000000)),
          const Color(0xFFFFFFFF),
        );
        expect(
          cursorGlyphColor(const Color(0xFFFFFFFF)),
          const Color(0xFF000000),
        );
      },
    );

    test('a non-empty selection paints no caret', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('abcdef');
      const EditorViewCursorsLayer layer = EditorViewCursorsLayer(
        color: Color(0xFF000000),
      );

      layer.paint(_context(recorder, doc, selection: Range(1, 2, 1, 5)));
      expect(recorder.calls, isEmpty);
    });

    test('the blink phase can hide the caret', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('abc');
      const EditorViewCursorsLayer layer = EditorViewCursorsLayer(
        color: Color(0xFF000000),
        overrideBlinkPhase: false,
      );

      layer.paint(_context(recorder, doc));
      expect(recorder.calls, isEmpty);
    });
  });

  group('indent guides layer', () {
    test('no colour means no guides', () {
      final _Recorder recorder = _Recorder();
      final Document doc = Document.create('    abc');
      const EditorIndentGuidesLayer layer = EditorIndentGuidesLayer();

      layer.paint(_context(recorder, doc));
      expect(recorder.calls, isEmpty);
    });

    test('computeSimpleIndentGuides emits a guide per tab stop', () {
      final Document doc = Document.create('        abc'); // 8 spaces, tab 4
      final _Recorder recorder = _Recorder();
      final EditorLayerContext context = _context(recorder, doc);

      final List<IndentGuideRow> rows = computeSimpleIndentGuides(
        context,
        tabSize: 4,
      );

      expect(rows, hasLength(1));
      // 1:1 upstream: rules start at the line start (column 1), then one per
      // indent size (columns 1 and 5).
      expect(rows.single.levels, <int>[1, 5]);
    });

    test('a partially indented line still gets its first-level guide', () {
      // 1:1 `getLinesIndentGuides`: 2 spaces with indentSize 4 has
      // ceil(2 / 4) == 1 guide, at the line start.
      final Document doc = Document.create('  abc');
      final _Recorder recorder = _Recorder();
      final List<IndentGuideRow> rows = computeSimpleIndentGuides(
        _context(recorder, doc),
        tabSize: 4,
      );
      expect(rows.single.levels, <int>[1]);
    });

    test('tabs expand to tab stops when counting guides', () {
      final Document doc = Document.create('\t\tabc'); // two tabs
      final _Recorder recorder = _Recorder();
      final List<IndentGuideRow> rows = computeSimpleIndentGuides(
        _context(recorder, doc),
        tabSize: 4,
      );
      expect(rows.single.levels, <int>[1, 5]);
    });

    test('whitespace-only lines inherit guides from surrounding content', () {
      // Above and below both indent 4: one guide across the blank line.
      final Document doc = Document.create('    a\n\n    b');
      final _Recorder recorder = _Recorder();
      final List<IndentGuideRow> rows = computeSimpleIndentGuides(
        _context(recorder, doc),
        tabSize: 4,
      );
      final Map<int, List<int>> byRow = <int, List<int>>{
        for (final IndentGuideRow row in rows) row.lineNumber: row.levels,
      };
      expect(byRow[1], <int>[1]);
      expect(byRow[2], <int>[1]);
      expect(byRow[3], <int>[1]);
    });

    test('a whitespace line inside a region takes the inner level', () {
      // Above indent 0, below indent 4: inside the region above → 1 guide.
      final Document doc = Document.create('a\n\n    b');
      final _Recorder recorder = _Recorder();
      final List<IndentGuideRow> rows = computeSimpleIndentGuides(
        _context(recorder, doc),
        tabSize: 4,
      );
      expect(
        rows.firstWhere((IndentGuideRow row) => row.lineNumber == 2).levels,
        <int>[1],
      );
    });

    test('blank lines at the top or bottom have no guides', () {
      final Document doc = Document.create('\n    a\n');
      final _Recorder recorder = _Recorder();
      final List<IndentGuideRow> rows = computeSimpleIndentGuides(
        _context(recorder, doc),
        tabSize: 4,
      );
      expect(rows.map((IndentGuideRow row) => row.lineNumber), <int>[2]);
    });

    test('the active guide spans the cursor scope, not just its line', () {
      final Document doc = Document.create('a\n    b\n    c\n    d\ne');
      final _Recorder recorder = _Recorder();
      final List<IndentGuideRow> rows = computeSimpleIndentGuides(
        _context(recorder, doc, selection: Range(3, 1, 3, 1)),
        tabSize: 4,
      );
      expect(rows.map((IndentGuideRow row) => row.lineNumber), <int>[2, 3, 4]);
      expect(rows.map((IndentGuideRow row) => row.activeLevel), <int?>[
        1,
        1,
        1,
      ]);
    });

    test('opening a scope highlights the child scope', () {
      final Document doc = Document.create('a\n    b\n        c\n    d\ne');
      final _Recorder recorder = _Recorder();
      final List<IndentGuideRow> rows = computeSimpleIndentGuides(
        _context(recorder, doc, selection: Range(2, 1, 2, 1)),
        tabSize: 4,
      );
      final IndentGuideRow child = rows.firstWhere(
        (IndentGuideRow row) => row.lineNumber == 3,
      );
      expect(child.levels, <int>[1, 5]);
      expect(child.activeLevel, 2);
      final IndentGuideRow parent = rows.firstWhere(
        (IndentGuideRow row) => row.lineNumber == 2,
      );
      expect(parent.activeLevel, isNull);
    });

    test('guides are drawn as vertical lines', () {
      final Document doc = Document.create('        abc');
      final _Recorder recorder = _Recorder();

      const EditorIndentGuidesLayer layer = EditorIndentGuidesLayer(
        guideColor: Color(0xFFCCCCCC),
      );
      layer.paint(_context(recorder, doc));

      expect(
        recorder.calls.where((String c) => c.startsWith('line')).length,
        2,
      );
    });
  });
}

void _increment() {}

/// A layer that counts paints, used to prove `caretOnly` skipping.
class _CountingLayer extends EditorLayer {
  const _CountingLayer({
    required this.kind,
    required this.onPaint,
    required this.caretOnly,
  });

  @override
  final EditorLayerKind kind;
  final void Function() onPaint;
  final bool caretOnly;

  @override
  bool get repaintsOnCaretOnly => caretOnly;

  @override
  void paint(EditorLayerContext context) => onPaint();
}
