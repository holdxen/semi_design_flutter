import 'package:flutter/services.dart'
    show KeyDownEvent, LogicalKeyboardKey, PhysicalKeyboardKey;
import 'package:flutter/widgets.dart' show KeyEventResult, Offset;
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

class _FakeClipboard implements EditorClipboard {
  String? data;
  final List<String> writes = <String>[];

  @override
  Future<String?> readText() async => data;

  @override
  Future<void> writeText(String text) async {
    data = text;
    writes.add(text);
  }
}

KeyDownEvent _key(LogicalKeyboardKey logical, PhysicalKeyboardKey physical) =>
    KeyDownEvent(
      physicalKey: physical,
      logicalKey: logical,
      timeStamp: Duration.zero,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('KeyboardAdapter', () {
    test('arrow keys navigate and report handled', () {
      final MonacoEditorController c = MonacoEditorController(text: 'abc');
      c.setCursor(const MonacoPosition(1, 1));
      final KeyboardAdapter k = KeyboardAdapter(controller: c);

      final KeyEventResult r = k.handleKey(
        _key(LogicalKeyboardKey.arrowRight, PhysicalKeyboardKey.arrowRight),
        viewportHeight: 200,
        lineHeight: 16,
      );
      expect(r, KeyEventResult.handled);
      expect(c.selection.active, const MonacoPosition(1, 2));

      final KeyEventResult down = k.handleKey(
        _key(LogicalKeyboardKey.arrowDown, PhysicalKeyboardKey.arrowDown),
        viewportHeight: 200,
        lineHeight: 16,
      );
      expect(down, KeyEventResult.handled);
      c.dispose();
    });

    test('unhandled key is ignored', () {
      final MonacoEditorController c = MonacoEditorController(text: 'abc');
      final KeyboardAdapter k = KeyboardAdapter(controller: c);
      final KeyEventResult r = k.handleKey(
        _key(LogicalKeyboardKey.keyQ, PhysicalKeyboardKey.keyQ),
        viewportHeight: 200,
        lineHeight: 16,
      );
      expect(r, KeyEventResult.ignored);
      c.dispose();
    });

    test('copy / cut / paste via injected clipboard', () async {
      final _FakeClipboard clip = _FakeClipboard();
      final MonacoEditorController c = MonacoEditorController(text: 'abcd');
      final KeyboardAdapter k =
          KeyboardAdapter(controller: c, clipboard: clip);

      c.selectAll();
      await k.copy();
      expect(clip.data, 'abcd');

      await k.cut();
      expect(c.text, '');

      clip.data = 'XY';
      c.setCursor(const MonacoPosition(1, 1));
      await k.paste();
      expect(c.text, 'XY');
      c.dispose();
    });
  });

  group('MouseAdapter', () {
    test('tap sets caret; double-tap selects word', () {
      final MonacoEditorController c =
          MonacoEditorController(text: 'hello world');
      // char width 10, line height 20, no gutter/padding.
      final MouseAdapter m = MouseAdapter(
        controller: c,
        resolvePosition: (Offset o) =>
            MonacoPosition(o.dy ~/ 20 + 1, o.dx ~/ 10 + 1),
      );

      m.onTap(const Offset(30, 5)); // column 4
      expect(c.selection.active, const MonacoPosition(1, 4));

      // Double-tap inside "world" (cols 7..11 => offsets 60..110).
      m.onDoubleTap(const Offset(80, 5));
      expect(c.selectionOffsets.start, 6);
      expect(c.selectionOffsets.end, 11);

      // wordRangeAt direct.
      final ({MonacoPosition start, MonacoPosition end})? w =
          m.wordRangeAt(const MonacoPosition(1, 8));
      expect(w!.start, const MonacoPosition(1, 7));
      expect(w.end, const MonacoPosition(1, 12));

      c.dispose();
    });

    test('drag extends selection from anchor', () {
      final MonacoEditorController c = MonacoEditorController(text: 'abcdef');
      final MouseAdapter m = MouseAdapter(
        controller: c,
        resolvePosition: (Offset o) =>
            MonacoPosition(o.dy ~/ 20 + 1, o.dx ~/ 10 + 1),
      );

      m.onPanStart(const Offset(0, 5)); // col 1
      m.onPanUpdate(const Offset(30, 5)); // col 4
      m.onPanEnd();

      expect(c.selectionOffsets.start, 0);
      expect(c.selectionOffsets.end, 3);
      c.dispose();
    });
  });
}
