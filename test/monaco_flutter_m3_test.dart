import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show KeyDownEvent, LogicalKeyboardKey, PhysicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

class _FakeClipboard implements EditorClipboard {
  String? data;

  @override
  Future<String?> readText() async => data;

  @override
  Future<void> writeText(String text) async => data = text;
}

KeyDownEvent _key(LogicalKeyboardKey logical, PhysicalKeyboardKey physical) =>
    KeyDownEvent(
      physicalKey: physical,
      logicalKey: logical,
      timeStamp: Duration.zero,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EditorCommandRegistry (standard)', () {
    test('undo / redo / selectAll / deleteLeft', () {
      final MonacoEditorController c = MonacoEditorController(text: 'abc');
      final EditorClipboard clip = _FakeClipboard();

      expect(c.executeCommand('undo', clipboard: clip), isFalse); // nothing to undo

      c.setCursor(const MonacoPosition(1, 4));
      c.insertText('d'); // 'abcd'
      expect(c.text, 'abcd');

      expect(c.executeCommand('undo', clipboard: clip), isTrue);
      expect(c.text, 'abc');

      expect(c.executeCommand('redo', clipboard: clip), isTrue);
      expect(c.text, 'abcd');

      expect(c.executeCommand('selectAll', clipboard: clip), isTrue);
      expect(c.selectionOffsets.start, 0);
      expect(c.selectionOffsets.end, 4);

      expect(c.executeCommand('deleteLeft', clipboard: clip), isTrue);
      expect(c.text, '');
      c.dispose();
    });

    test('copy / paste via injected clipboard', () async {
      final _FakeClipboard clip = _FakeClipboard();
      final MonacoEditorController c = MonacoEditorController(text: 'hello');

      c.selectAll();
      expect(c.executeCommand('copy', clipboard: clip), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(clip.data, 'hello');

      c.setCursor(const MonacoPosition(1, 1));
      clip.data = 'X';
      expect(c.executeCommand('paste', clipboard: clip), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(c.text, 'Xhello');
      c.dispose();
    });

    test('custom command registration + execution', () {
      final MonacoEditorController c = MonacoEditorController(text: '');
      bool ran = false;
      c.commands.register(EditorCommand(
        id: 'custom.noop',
        label: 'Noop',
        run: (EditorCommandContext ctx) => ran = true,
      ));
      expect(c.commands.contains('custom.noop'), isTrue);
      expect(c.executeCommand('custom.noop'), isTrue);
      expect(ran, isTrue);
      expect(c.executeCommand('does.not.exist'), isFalse);
      c.dispose();
    });
  });

  group('KeybindingRegistry + KeyboardAdapter', () {
    test('resolve returns bound command id', () {
      final KeybindingRegistry kb = KeybindingRegistry();
      kb.bind(const KeyBinding(
          key: LogicalKeyboardKey.keyB, commandId: 'myCommand'));
      final String? id = kb.resolve(
        _key(LogicalKeyboardKey.keyB, PhysicalKeyboardKey.keyB),
      );
      expect(id, 'myCommand');

      final String? none = kb.resolve(
        _key(LogicalKeyboardKey.keyQ, PhysicalKeyboardKey.keyQ),
      );
      expect(none, isNull);
    });

    test('adapter dispatches a custom keybinding to a custom command', () {
      bool ran = false;
      final EditorCommandRegistry commands = EditorCommandRegistry();
      commands.register(EditorCommand(
        id: 'custom.run',
        label: 'Run',
        run: (EditorCommandContext ctx) => ran = true,
      ));
      final KeybindingRegistry kb = KeybindingRegistry();
      kb.bind(const KeyBinding(
          key: LogicalKeyboardKey.keyK, commandId: 'custom.run'));

      final MonacoEditorController c = MonacoEditorController(text: '');
      final KeyboardAdapter adapter = KeyboardAdapter(
        controller: c,
        commands: commands,
        keybindings: kb,
      );
      final KeyEventResult r = adapter.handleKey(
        _key(LogicalKeyboardKey.keyK, PhysicalKeyboardKey.keyK),
        viewportHeight: 200,
        lineHeight: 16,
      );
      expect(r, KeyEventResult.handled);
      expect(ran, isTrue);
      c.dispose();
    });

    test('standard bindings: Escape clears secondary cursors', () {
      final MonacoEditorController c = MonacoEditorController(text: 'a\nb');
      c.setCursor(const MonacoPosition(1, 1));
      c.addCursorBelow();
      expect(c.selectionCount, 2);

      final KeyboardAdapter adapter = KeyboardAdapter(controller: c);
      final KeyEventResult r = adapter.handleKey(
        _key(LogicalKeyboardKey.escape, PhysicalKeyboardKey.escape),
        viewportHeight: 200,
        lineHeight: 16,
      );
      expect(r, KeyEventResult.handled);
      expect(c.selectionCount, 1);
      c.dispose();
    });
  });

  group('ContextMenuBridge', () {
    test('entries reflect command enablement', () {
      final MonacoEditorController c = MonacoEditorController(text: 'abc');
      final ContextMenuBridge menu = ContextMenuBridge(
        controller: c,
        clipboard: _FakeClipboard(),
      );

      Map<String, bool> m() =>
          <String, bool>{for (final e in menu.entries()) e.id: e.enabled};

      expect(m()['undo'], isFalse); // nothing to undo
      expect(m()['copy'], isFalse); // no selection
      expect(m()['selectAll'], isTrue);
      expect(m()['paste'], isTrue);

      c.selectAll();
      expect(m()['copy'], isTrue);

      c.insertText('x'); // edit -> undo now enabled
      expect(m()['undo'], isTrue);
      c.dispose();
    });

    testWidgets('right-click shows the context menu',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(text: 'hello');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 200,
            child: MonacoEditor(controller: c),
          ),
        ),
      ));

      final Offset origin = tester.getTopLeft(find.byType(MonacoEditor));
      final TestGesture gesture = await tester.startGesture(
        origin + const Offset(40, 20),
        buttons: kSecondaryButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Select All'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });
}
