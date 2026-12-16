// F8 key-map coverage for marker navigation (`contrib/gotoError`).
// The F8 chords are resolved by `KeybindingResolver`; `flutter_keymap.dart`
// is the only layer that knows Flutter's `LogicalKeyboardKey`.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/input/flutter_keymap.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('F8 maps to EditorKey.f8', () {
    expect(editorKeyFor(LogicalKeyboardKey.f8), EditorKey.f8);
  });

  test('chordForKeyboardEvent maps a plain F8 press to an F8 chord', () {
    final KeyDownEvent event = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.f8,
      logicalKey: LogicalKeyboardKey.f8,
      timeStamp: Duration.zero,
    );
    expect(chordForKeyboardEvent(event), const EditorKeyChord(EditorKey.f8));
  });

  test('key-up F8 is not a chord', () {
    final KeyUpEvent event = KeyUpEvent(
      physicalKey: PhysicalKeyboardKey.f8,
      logicalKey: LogicalKeyboardKey.f8,
      timeStamp: Duration.zero,
    );
    expect(chordForKeyboardEvent(event), isNull);
  });
}
