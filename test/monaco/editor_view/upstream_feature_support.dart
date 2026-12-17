// Shared helpers for the Upstream-derived feature tests
// (context menu, goto line, links, quick outline, parameter hints, code
// actions). Kept in its own (non `_test.dart`) file so the six suites share the
// same host geometry and keyboard driver.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fixed 500x240 host used by the feature suites.
Widget featureHost(Widget child, {double width = 500, double height = 240}) =>
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, height: height, child: child),
          ),
        ),
      ),
    );

/// Presses [keys] in order, taps [command] (when given) and releases [keys] in
/// reverse order. Matches how Flutter delivers modifier + key chords.
Future<void> pressShortcut(
  WidgetTester tester,
  List<LogicalKeyboardKey> keys, {
  LogicalKeyboardKey? command,
}) async {
  for (final LogicalKeyboardKey key in keys) {
    await tester.sendKeyDownEvent(key);
  }
  if (command != null) {
    await tester.sendKeyEvent(command);
  }
  for (final LogicalKeyboardKey key in keys.reversed) {
    await tester.sendKeyUpEvent(key);
  }
  await tester.pump();
}

/// Right-clicks at [position] with a real mouse secondary button.
Future<void> rightClickAt(WidgetTester tester, Offset position) async {
  await tester.tapAt(
    position,
    buttons: kSecondaryButton,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
}

/// Types [text] through the platform text input connection with the caret at
/// [caret] (UTF-16 offset).
void typeText(WidgetTester tester, String text, {int? caret}) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
    ),
  );
}
