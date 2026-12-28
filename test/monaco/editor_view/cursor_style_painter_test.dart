// Painter-level audit for `editor.cursorStyle` geometry and block glyph inversion.
//
// 1:1 references:
//   * `src/vs/editor/browser/viewParts/viewCursors/viewCursor.ts:171-239`
//     `_prepareRender` (line width `cursorWidth > 0 ? cursorWidth : 2`, lineThin
//     width 1, underline `top + lineHeight - 2` height 2, underlineThin fixed 1px
//     via CSS border, `Block` textContent vs `BlockOutline` no textContent);
//   * `src/vs/editor/browser/viewParts/viewCursors/viewCursors.css:26-45`
//     (blockOutline transparent 1px border; underline 2px bottom border;
//     underline-thin 1px bottom border);
//   * `src/vs/editor/browser/viewParts/viewCursors/viewCursors.ts:460-466`
//     (`.cursor` background-color `caret`; text colour `editorCursor.background`
//     or `caret.opposite()`);
//   * `src/vs/base/common/color.ts:474-476` `Color.opposite()` =
//     `RGBA(255-r, 255-g, 255-b, a)`;
//   * `src/vs/base/test/common/color.test.ts:66,68` relative luminance oracle
//     (`#C0C0C0` = 0.5271, `#808080` = 0.2159 — both distinguish `opposite()` from
//     the old WCAG-threshold black/white approximation).
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_cursor_style.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_cursors.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/view_cursors_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _RectCall {
  const _RectCall(this.rect, this.color, this.style, this.strokeWidth);
  final Rect rect;
  final Color color;
  final PaintingStyle style;
  final double strokeWidth;
}

/// Recording `Canvas`: layers call `drawRect` and `drawParagraph` (via
/// `TextPainter.paint`); everything else is a no-op.
class _RecordingCanvas implements ui.Canvas {
  final List<_RectCall> rects = <_RectCall>[];
  final List<Offset> paragraphOffsets = <Offset>[];

  @override
  void drawRect(Rect rect, Paint paint) {
    rects.add(_RectCall(rect, paint.color, paint.style, paint.strokeWidth));
  }

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) {
    paragraphOffsets.add(offset);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

EditorLayerGeometry _geometry({
  double charWidth = 24,
  double lineHeight = 32,
  double contentLeft = 50,
}) => EditorLayerGeometry(
  viewport: const Size(200, 100),
  scrollTop: 0,
  scrollLeft: 0,
  lineHeight: lineHeight,
  charWidth: charWidth,
  contentLeft: contentLeft,
  paddingTop: 0,
  firstVisibleLine: 1,
  lastVisibleLine: 10,
);

EditorLayerContext _context(
  ui.Canvas canvas,
  Document doc, {
  Range? selection,
  EditorLayerGeometry? geometry,
}) => EditorLayerContext(
  canvas: canvas,
  document: doc,
  geometry: geometry ?? _geometry(),
  selection: selection ?? Range(1, 1, 1, 1),
  selections: <Range>[selection ?? Range(1, 1, 1, 1)],
  focused: true,
);

_RecordingCanvas _recordLayer(EditorLayer layer, Document doc) {
  final _RecordingCanvas canvas = _RecordingCanvas();
  layer.paint(_context(canvas, doc));
  return canvas;
}

/// Rasterizes [draw] into a real image and returns packed ARGB pixels.
/// Run in a plain `test` (real async) or inside `tester.runAsync`.
Future<Uint32List> _rasterArgb(
  void Function(ui.Canvas canvas) draw,
  int width,
  int height,
) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final ui.Canvas canvas = ui.Canvas(recorder);
  draw(canvas);
  final ui.Picture picture = recorder.endRecording();
  final ui.Image image = await picture.toImage(width, height);
  final ByteData? bytes = await image.toByteData(
    format: ui.ImageByteFormat.rawRgba,
  );
  image.dispose();
  picture.dispose();
  final Uint8List rgba = bytes!.buffer.asUint8List();
  final Uint32List out = Uint32List(width * height);
  for (int i = 0, p = 0; i + 3 < rgba.length; i += 4, p++) {
    out[p] =
        (rgba[i + 3] << 24) |
        (rgba[i] << 16) |
        (rgba[i + 1] << 8) |
        rgba[i + 2];
  }
  return out;
}

int _channelCount(Uint32List pixels, bool Function(int r, int g, int b) test) {
  int count = 0;
  for (final int argb in pixels) {
    final int a = (argb >> 24) & 0xFF;
    if (a == 0) continue;
    final int r = (argb >> 16) & 0xFF;
    final int g = (argb >> 8) & 0xFF;
    final int b = argb & 0xFF;
    if (test(r, g, b)) count++;
  }
  return count;
}

int _argb(int a, int r, int g, int b) => (a << 24) | (r << 16) | (g << 8) | b;

/// Crops a rectangular sub-region from an ARGB buffer of row stride [stride].
Uint32List _crop(
  Uint32List pixels,
  int stride,
  int x0,
  int y0,
  int x1,
  int y1,
) {
  final Uint32List out = Uint32List((x1 - x0) * (y1 - y0));
  int p = 0;
  for (int y = y0; y < y1; y++) {
    for (int x = x0; x < x1; x++) {
      out[p++] = pixels[y * stride + x];
    }
  }
  return out;
}

const Color _cursorGray = Color(0xFF808080);
const Color _glyphGreen = Color(0xFF00FF00);

void main() {
  group('cursorGlyphColor — viewCursors.ts:461-466 + color.ts:474-476', () {
    test('explicit editorCursor.background wins verbatim', () {
      const Color bg = Color(0xFF12AB34);
      expect(cursorGlyphColor(const Color(0xFF808080), background: bg), bg);
      expect(cursorGlyphColor(const Color(0xFFFFFFFF), background: bg), bg);
    });

    test('null background uses Color.opposite() channel inversion', () {
      const Map<int, int> cases = <int, int>{
        0xFF000000: 0xFFFFFFFF, // black -> white
        0xFFFFFFFF: 0xFF000000, // white -> black
        0xFFAEAFAD:
            0xFF515052, // dark default editorCursor.foreground -> #515052
        0xFFFF0000: 0xFF00FFFF, // red -> cyan
        0xFF00FF00: 0xFFFF00FF, // green -> magenta
        0xFF0000FF: 0xFFFFFF00, // blue -> yellow
      };
      cases.forEach((int cursor, int expected) {
        expect(
          cursorGlyphColor(Color(cursor)),
          Color(expected),
          reason: 'cursor #${cursor.toRadixString(16)} opposite()',
        );
      });
    });

    test(
      'opposite() differs from WCAG luminance threshold at 0.2159 and 0.5271',
      () {
        // `color.test.ts:68`: RGB(128,128,128) relative luminance = 0.2159 (< 0.5);
        // old threshold returned white, upstream opposite() returns RGB(127,127,127).
        expect(cursorGlyphColor(_cursorGray), const Color(0xFF7F7F7F));
        expect(cursorGlyphColor(_cursorGray), isNot(const Color(0xFFFFFFFF)));

        // `color.test.ts:66`: RGB(192,192,192) relative luminance = 0.5271 (> 0.5);
        // old threshold returned black, upstream opposite() returns RGB(63,63,63).
        expect(
          cursorGlyphColor(const Color(0xFFC0C0C0)),
          const Color(0xFF3F3F3F),
        );
        expect(
          cursorGlyphColor(const Color(0xFFC0C0C0)),
          isNot(const Color(0xFF000000)),
        );
      },
    );

    test('opposite() preserves cursor alpha like RGBA(..., this.rgba.a)', () {
      expect(
        cursorGlyphColor(const Color(0x80AEAFAD)),
        const Color(0x80515052),
      );
      expect(
        cursorGlyphColor(const Color(0x00FF0000)),
        const Color(0x0000FFFF),
      );
    });
  });

  group(
    'EditorViewCursorsLayer geometry (viewCursor.ts + viewCursors.css)',
    () {
      final Document doc = Document.create('H');

      test(
        'line uses caretWidth (and falls back to 2px when caretWidth is 0)',
        () {
          final _RecordingCanvas wide = _recordLayer(
            const EditorViewCursorsLayer(
              color: _cursorGray,
              style: EditorCursorStyle.line,
              caretWidth: 6,
              overrideBlinkPhase: true,
            ),
            doc,
          );
          expect(wide.rects, hasLength(1));
          expect(wide.rects.single.rect, const Rect.fromLTWH(50, 0, 6, 32));
          expect(wide.rects.single.style, PaintingStyle.fill);
          expect(wide.paragraphOffsets, isEmpty);

          final _RecordingCanvas zero = _recordLayer(
            const EditorViewCursorsLayer(
              color: _cursorGray,
              style: EditorCursorStyle.line,
              caretWidth: 0,
              overrideBlinkPhase: true,
            ),
            doc,
          );
          expect(zero.rects.single.rect, const Rect.fromLTWH(50, 0, 2, 32));
        },
      );

      test('lineThin is fixed 1px even when caretWidth is 6', () {
        final _RecordingCanvas c = _recordLayer(
          const EditorViewCursorsLayer(
            color: _cursorGray,
            style: EditorCursorStyle.lineThin,
            caretWidth: 6,
            overrideBlinkPhase: true,
          ),
          doc,
        );
        expect(c.rects.single.rect, const Rect.fromLTWH(50, 0, 1, 32));
        expect(c.paragraphOffsets, isEmpty);
      });

      test('underline is fixed 2px thick regardless of caretWidth', () {
        final _RecordingCanvas c = _recordLayer(
          const EditorViewCursorsLayer(
            color: _cursorGray,
            style: EditorCursorStyle.underline,
            caretWidth: 6,
            overrideBlinkPhase: true,
          ),
          doc,
        );
        expect(c.rects.single.rect, const Rect.fromLTWH(50, 30, 24, 2));
        expect(c.paragraphOffsets, isEmpty);
      });

      test('underlineThin is fixed 1px thick regardless of caretWidth', () {
        final _RecordingCanvas c = _recordLayer(
          const EditorViewCursorsLayer(
            color: _cursorGray,
            style: EditorCursorStyle.underlineThin,
            caretWidth: 6,
            overrideBlinkPhase: true,
          ),
          doc,
        );
        expect(c.rects.single.rect, const Rect.fromLTWH(50, 31, 24, 1));
        expect(c.paragraphOffsets, isEmpty);
      });

      test(
        'block fills cursor rect in cursor color and paints glyph after it',
        () {
          final _RecordingCanvas c = _recordLayer(
            const EditorViewCursorsLayer(
              color: _cursorGray,
              cursorBackground: _glyphGreen,
              textStyle: TextStyle(fontSize: 24, height: 1.0),
              style: EditorCursorStyle.block,
              overrideBlinkPhase: true,
            ),
            doc,
          );
          expect(c.rects, hasLength(1));
          expect(c.rects.single.rect, const Rect.fromLTWH(50, 0, 24, 32));
          expect(c.rects.single.color.toARGB32(), _cursorGray.toARGB32());
          expect(c.rects.single.style, PaintingStyle.fill);
          expect(c.paragraphOffsets, hasLength(1));
          expect(c.paragraphOffsets.single.dx, 50);
        },
      );

      test(
        'blockOutline is a 1px stroke with transparent background and no glyph',
        () {
          final _RecordingCanvas c = _recordLayer(
            const EditorViewCursorsLayer(
              color: _cursorGray,
              cursorBackground: _glyphGreen,
              textStyle: TextStyle(fontSize: 24, height: 1.0),
              style: EditorCursorStyle.blockOutline,
              overrideBlinkPhase: true,
            ),
            doc,
          );
          expect(c.rects, hasLength(1));
          expect(c.rects.single.rect, const Rect.fromLTWH(50, 0, 24, 32));
          expect(c.rects.single.style, PaintingStyle.stroke);
          expect(c.rects.single.strokeWidth, 1);
          expect(c.rects.single.color.toARGB32(), _cursorGray.toARGB32());
          expect(c.paragraphOffsets, isEmpty);
        },
      );
    },
  );

  group('EditorViewCursorsLayer rasterized block pixels', () {
    final EditorLayerGeometry geo = _geometry(
      charWidth: 32,
      lineHeight: 32,
      contentLeft: 8,
    );
    // Block is at contentLeft=8, width charWidth=32 -> [8..40)x[0..32).
    test(
      'with cursorBackground: glyph drawn in background color over cursor fill',
      () async {
        final Document doc = Document.create('H');
        const EditorViewCursorsLayer layer = EditorViewCursorsLayer(
          color: _cursorGray,
          cursorBackground: _glyphGreen,
          textStyle: TextStyle(fontSize: 24, height: 1.0),
          style: EditorCursorStyle.block,
          overrideBlinkPhase: true,
        );
        final Uint32List px = await _rasterArgb(
          (ui.Canvas canvas) =>
              layer.paint(_context(canvas, doc, geometry: geo)),
          64,
          40,
        );
        final Uint32List blockPx = _crop(px, 64, 8, 0, 40, 32);
        // Gray block fill pixels remain, and bright green glyph pixels sit on top.
        expect(
          _channelCount(blockPx, (r, g, b) => r == 128 && g == 128 && b == 128),
          greaterThan(0),
        );
        expect(
          _channelCount(blockPx, (r, g, b) => g > 245 && r < 15),
          greaterThan(0),
        );
      },
    );

    test('without cursorBackground: dark-ish #808080 cursor draws #7F7F7F glyph (not white)', () async {
      final Document doc = Document.create('H');
      const EditorViewCursorsLayer layer = EditorViewCursorsLayer(
        color: _cursorGray,
        textStyle: TextStyle(fontSize: 24, height: 1.0),
        style: EditorCursorStyle.block,
        overrideBlinkPhase: true,
      );
      final Uint32List px = await _rasterArgb(
        (ui.Canvas canvas) => layer.paint(_context(canvas, doc, geometry: geo)),
        64,
        40,
      );
      final Uint32List blockPx = _crop(px, 64, 8, 0, 40, 32);
      expect(
        _channelCount(blockPx, (r, g, b) => r == 127 && g == 127 && b == 127),
        greaterThan(0),
      );
      expect(
        _channelCount(blockPx, (r, g, b) => r > 200 && g > 200 && b > 200),
        0,
      );
    });

    test('without cursorBackground: #C0C0C0 cursor draws #3F3F3F glyph (not black)', () async {
      final Document doc = Document.create('H');
      const EditorViewCursorsLayer layer = EditorViewCursorsLayer(
        color: Color(0xFFC0C0C0),
        textStyle: TextStyle(fontSize: 24, height: 1.0),
        style: EditorCursorStyle.block,
        overrideBlinkPhase: true,
      );
      final Uint32List px = await _rasterArgb(
        (ui.Canvas canvas) => layer.paint(_context(canvas, doc, geometry: geo)),
        64,
        40,
      );
      final Uint32List blockPx = _crop(px, 64, 8, 0, 40, 32);
      expect(
        _channelCount(blockPx, (r, g, b) => r == 63 && g == 63 && b == 63),
        greaterThan(0),
      );
      expect(
        _channelCount(blockPx, (r, g, b) => r < 20 && g < 20 && b < 20),
        0,
      );
    });
  });

  group('RenderEditorCursors (EditorCursorsWidget) block inversion and cursorBackground', () {
    final GlobalKey boundaryKey = GlobalKey();

    Future<Uint32List> pumpAndCapture(
      WidgetTester tester, {
      required EditorCursorStyle style,
      required Color color,
      Color? cursorBackground,
    }) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 64,
              height: 40,
              child: RepaintBoundary(
                key: boundaryKey,
                child: EditorCursorsWidget(
                  carets: const <EditorCaret>[
                    EditorCaret(
                      left: 0,
                      top: 0,
                      lineHeight: 32,
                      charWidth: 32,
                      text: 'H',
                      textStyle: TextStyle(fontSize: 24, height: 1.0),
                    ),
                  ],
                  color: color,
                  cursorBackground: cursorBackground,
                  style: style,
                  caretWidth: 6,
                  visible: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final Uint32List pixels = (await tester.runAsync<Uint32List>(() async {
        final RenderRepaintBoundary boundary = tester
            .renderObject<RenderRepaintBoundary>(find.byKey(boundaryKey));
        final ui.Image image = await boundary.toImage();
        final ByteData? data = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        final Uint8List rgba = data!.buffer.asUint8List();
        final Uint32List out = Uint32List(64 * 40);
        for (int i = 0, p = 0; i + 3 < rgba.length; i += 4, p++) {
          out[p] = _argb(rgba[i + 3], rgba[i], rgba[i + 1], rgba[i + 2]);
        }
        return out;
      }))!;
      return pixels;
    }

    testWidgets(
      'cursorBackground reaches RenderEditorCursors and marksNeedsPaint on change',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          const Directionality(
            textDirection: TextDirection.ltr,
            child: EditorCursorsWidget(
              carets: <EditorCaret>[],
              color: _cursorGray,
              cursorBackground: _glyphGreen,
              style: EditorCursorStyle.block,
            ),
          ),
        );
        RenderEditorCursors box = tester.renderObject<RenderEditorCursors>(
          find.byType(EditorCursorsWidget),
        );
        expect(box.cursorBackground, _glyphGreen);

        // Update via widget rebuild (updateRenderObject path).
        await tester.pumpWidget(
          const Directionality(
            textDirection: TextDirection.ltr,
            child: EditorCursorsWidget(
              carets: <EditorCaret>[],
              color: _cursorGray,
              cursorBackground: Color(0xFF123456),
              style: EditorCursorStyle.block,
            ),
          ),
        );
        expect(box.cursorBackground, const Color(0xFF123456));

        // Direct property setter marks paint only.
        box.debugNeedsPaint;
        box.cursorBackground = _glyphGreen;
        expect(box.debugNeedsPaint, isTrue);
      },
    );

    testWidgets(
      'block with explicit cursorBackground paints green glyph over cursor fill',
      (WidgetTester tester) async {
        final Uint32List blockPx = await pumpAndCapture(
          tester,
          style: EditorCursorStyle.block,
          color: _cursorGray,
          cursorBackground: _glyphGreen,
        );
        expect(
          _channelCount(blockPx, (r, g, b) => g > 245 && r < 15),
          greaterThan(0),
        );
        expect(
          _channelCount(blockPx, (r, g, b) => r == 128 && g == 128 && b == 128),
          greaterThan(0),
        );
      },
    );

    testWidgets(
      'block without cursorBackground paints opposite() glyph, not white',
      (WidgetTester tester) async {
        final Uint32List blockPx = await pumpAndCapture(
          tester,
          style: EditorCursorStyle.block,
          color: _cursorGray,
        );
        expect(
          _channelCount(blockPx, (r, g, b) => r == 127 && g == 127 && b == 127),
          greaterThan(0),
        );
        expect(
          _channelCount(blockPx, (r, g, b) => r > 200 && g > 200 && b > 200),
          0,
        );
      },
    );

    testWidgets(
      'blockOutline paints 1px stroke and does NOT repaint glyph in cursorBackground',
      (WidgetTester tester) async {
        final Uint32List blockPx = await pumpAndCapture(
          tester,
          style: EditorCursorStyle.blockOutline,
          color: const Color(0xFFFF0000),
          cursorBackground: _glyphGreen,
        );
        // Interior border pixels at (0..2, 0..32) carry the red stroke; the interior
        // has transparent background and no textContent — so no green glyph pixels.
        final Uint32List interior = _crop(
          Uint32List.fromList(blockPx),
          64,
          3,
          2,
          29,
          30,
        );
        expect(_channelCount(interior, (r, g, b) => g > 40), 0);
        expect(_channelCount(interior, (r, g, b) => r > 40 && g < 10), 0);
        // Border stroke is drawn in cursor color.
        final Uint32List border = _crop(
          Uint32List.fromList(blockPx),
          64,
          0,
          0,
          32,
          2,
        );
        expect(
          _channelCount(border, (r, g, b) => r > 150 && g < 60),
          greaterThan(0),
        );
      },
    );

    testWidgets(
      'line paints glyph textContent only when width > 2 (viewCursor.ts:209)',
      (WidgetTester tester) async {
        Future<Uint32List> linePixels(double width) => pumpWidgetAndCaptureLine(
          tester,
          boundaryKey: boundaryKey,
          caretWidth: width,
        );

        final Uint32List wide = await linePixels(4);
        expect(
          _channelCount(wide, (r, g, b) => g > 245 && r < 15),
          greaterThan(0),
        );

        final Uint32List narrow = await linePixels(2);
        expect(_channelCount(narrow, (r, g, b) => g > 245 && r < 15), 0);
      },
    );
  });

  group('MonacoEditorView _CaretLayer (monaco_editor_view.dart render path)', () {
    const EditorLineMetrics metrics = EditorLineMetrics(
      fontSize: 24,
      lineHeight: 32,
      charWidth: 24,
      letterSpacing: 0,
    );

    Future<EditorLayer> pumpCaretLayer(
      WidgetTester tester, {
      required EditorCursorStyle style,
      required Color cursor,
      Color? cursorBackground,
      double cursorWidth = 6,
    }) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 200,
                child: MonacoEditorView(
                  document: Document.create('H'),
                  metrics: metrics,
                  textStyle: const TextStyle(fontSize: 24, height: 1.0),
                  colors: EditorLayerColors(
                    background: const Color(0xFFFFFFFF),
                    foreground: const Color(0xFF000000),
                    selection: const Color(0xFFADD6FF),
                    currentLine: const Color(0xFFF3F3F3),
                    cursor: cursor,
                    cursorBackground: cursorBackground,
                  ),
                  cursorStyle: style,
                  cursorBlinking: EditorCursorBlinking.solid,
                  cursorWidth: cursorWidth,
                  showCaretWhenUnfocused: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
        find.byKey(const ValueKey<String>('editor-overlays')),
      );
      return stack.layers.firstWhere((EditorLayer l) => l.repaintsOnCaretOnly);
    }

    testWidgets(
      'lineThin / underline / underlineThin widths do not scale with cursorWidth',
      (WidgetTester tester) async {
        final Document doc = Document.create('H');
        final List<(EditorCursorStyle, double, double)> expectedCases =
            <(EditorCursorStyle, double, double)>[
              (EditorCursorStyle.lineThin, 1, 32),
              (EditorCursorStyle.underline, 24, 2),
              (EditorCursorStyle.underlineThin, 24, 1),
            ];
        for (final (EditorCursorStyle, double, double) expected
            in expectedCases) {
          final EditorLayer layer = await pumpCaretLayer(
            tester,
            style: expected.$1,
            cursor: _cursorGray,
            cursorWidth: 6,
          );
          final _RecordingCanvas canvas = _recordLayer(layer, doc);
          expect(canvas.rects, hasLength(1));
          expect(
            canvas.rects.single.rect.width,
            expected.$2,
            reason: '${expected.$1.name} rect width (charWidth)',
          );
          expect(
            canvas.rects.single.rect.height,
            expected.$3,
            reason: '${expected.$1.name} bar thickness',
          );
        }
      },
    );

    testWidgets(
      '_CaretLayer block paints cursor rect and cursorBackground glyph',
      (WidgetTester tester) async {
        final EditorLayer layer = await pumpCaretLayer(
          tester,
          style: EditorCursorStyle.block,
          cursor: _cursorGray,
          cursorBackground: _glyphGreen,
        );
        final Document doc = Document.create('H');
        final EditorLayerGeometry geo = _geometry(
          charWidth: 24,
          lineHeight: 32,
          contentLeft: 8,
        );
        final _RecordingCanvas canvas = _recordLayerInGeometry(layer, doc, geo);
        expect(canvas.rects.single.color.toARGB32(), _cursorGray.toARGB32());
        expect(canvas.paragraphOffsets, hasLength(1));

        final Uint32List px = (await tester.runAsync<Uint32List>(
          () => _rasterArgb(
            (ui.Canvas c) => layer.paint(
              EditorLayerContext(
                canvas: c,
                document: doc,
                geometry: geo,
                selection: Range(1, 1, 1, 1),
                selections: <Range>[Range(1, 1, 1, 1)],
                focused: true,
              ),
            ),
            64,
            40,
          ),
        ))!;
        // block is at contentLeft 8 -> crop [8..32)x[0..32).
        final Uint32List blockPx = _crop(px, 64, 8, 0, 32, 32);
        expect(
          _channelCount(blockPx, (r, g, b) => g > 245 && r < 15),
          greaterThan(0),
        );
        expect(
          _channelCount(blockPx, (r, g, b) => r == 128 && g == 128 && b == 128),
          greaterThan(0),
        );
      },
    );

    testWidgets(
      '_CaretLayer block without cursorBackground uses caret.opposite() glyph',
      (WidgetTester tester) async {
        final EditorLayer layer = await pumpCaretLayer(
          tester,
          style: EditorCursorStyle.block,
          cursor: _cursorGray,
        );
        final Document doc = Document.create('H');
        final EditorLayerGeometry geo = _geometry(
          charWidth: 24,
          lineHeight: 32,
          contentLeft: 8,
        );
        final Uint32List px = (await tester.runAsync<Uint32List>(
          () => _rasterArgb(
            (ui.Canvas c) => layer.paint(
              EditorLayerContext(
                canvas: c,
                document: doc,
                geometry: geo,
                selection: Range(1, 1, 1, 1),
                selections: <Range>[Range(1, 1, 1, 1)],
                focused: true,
              ),
            ),
            64,
            40,
          ),
        ))!;
        final Uint32List blockPx = _crop(px, 64, 8, 0, 32, 32);
        expect(
          _channelCount(blockPx, (r, g, b) => r == 127 && g == 127 && b == 127),
          greaterThan(0),
        );
        expect(
          _channelCount(blockPx, (r, g, b) => r > 200 && g > 200 && b > 200),
          0,
        );
      },
    );
  });
}

_RecordingCanvas _recordLayerInGeometry(
  EditorLayer layer,
  Document doc,
  EditorLayerGeometry geo,
) {
  final _RecordingCanvas canvas = _RecordingCanvas();
  layer.paint(
    EditorLayerContext(
      canvas: canvas,
      document: doc,
      geometry: geo,
      selection: Range(1, 1, 1, 1),
      selections: <Range>[Range(1, 1, 1, 1)],
      focused: true,
    ),
  );
  return canvas;
}

Future<Uint32List> pumpWidgetAndCaptureLine(
  WidgetTester tester, {
  required GlobalKey boundaryKey,
  required double caretWidth,
}) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 64,
          height: 40,
          child: RepaintBoundary(
            key: boundaryKey,
            child: EditorCursorsWidget(
              carets: const <EditorCaret>[
                EditorCaret(
                  left: 10,
                  top: 0,
                  lineHeight: 32,
                  charWidth: 24,
                  text: 'H',
                  textStyle: TextStyle(fontSize: 24, height: 1.0),
                ),
              ],
              color: _cursorGray,
              cursorBackground: _glyphGreen,
              style: EditorCursorStyle.line,
              caretWidth: caretWidth,
              visible: true,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  final Uint32List pixels = (await tester.runAsync<Uint32List>(() async {
    final RenderRepaintBoundary boundary = tester
        .renderObject<RenderRepaintBoundary>(find.byKey(boundaryKey));
    final ui.Image image = await boundary.toImage();
    final ByteData? data = await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
    image.dispose();
    final Uint8List rgba = data!.buffer.asUint8List();
    final Uint32List out = Uint32List(64 * 40);
    for (int i = 0, p = 0; i + 3 < rgba.length; i += 4, p++) {
      out[p] = _argb(rgba[i + 3], rgba[i], rgba[i + 1], rgba[i + 2]);
    }
    return out;
  }))!;
  return pixels;
}
