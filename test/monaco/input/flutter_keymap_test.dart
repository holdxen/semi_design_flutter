import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/input/flutter_keymap.dart';

void main() {
  test('key T is mapped so the macOS transpose-letters default is reachable', () {
    expect(editorKeyFor(LogicalKeyboardKey.keyT), EditorKey.keyT);
  });

  test('F2 is mapped so CtrlCmd+Shift+F2 can reach the keybinding resolver', () {
    expect(editorKeyFor(LogicalKeyboardKey.f2), EditorKey.f2);
  });
}
