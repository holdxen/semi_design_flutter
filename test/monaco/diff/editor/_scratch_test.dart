import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

void main() {
  testWidgets('scratch keys', (WidgetTester tester) async {
    final List<String> originalLines = <String>[for (int i = 1; i <= 80; i++) 'line $i'];
    final List<String> modifiedLines = List<String>.of(originalLines)
      ..[4] = 'line five changed'
      ..[59] = 'line sixty changed';
    final MonacoEditorController original = MonacoEditorController(text: originalLines.join('\n'));
    final MonacoEditorController modified = MonacoEditorController(text: modifiedLines.join('\n'));
    addTearDown(original.dispose);
    addTearDown(modified.dispose);
    await tester.pumpWidget(MaterialApp(home: Align(alignment: Alignment.topLeft, child: SizedBox(width: 700, height: 360, child: EditableDiffEditor(originalController: original, modifiedController: modified)))));
    await tester.pump();
    // ignore: avoid_print
    print('before: ${find.textContaining('差异').evaluate().map((e) => (e.widget as Text).data).toList()}');
    await tester.tap(find.byType(MonacoEditorView).last);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.f7);
    await tester.pump();
    // ignore: avoid_print
    print('after down: ${find.textContaining('差异').evaluate().map((e) => (e.widget as Text).data).toList()}');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.f7);
    await tester.pump();
    // ignore: avoid_print
    print('after up: ${find.textContaining('差异').evaluate().map((e) => (e.widget as Text).data).toList()}');
    final bool handled = await tester.sendKeyEvent(LogicalKeyboardKey.f7);
    await tester.pump();
    // ignore: avoid_print
    print('sendKeyEvent handled=$handled: ${find.textContaining('差异').evaluate().map((e) => (e.widget as Text).data).toList()}');
  });
}
