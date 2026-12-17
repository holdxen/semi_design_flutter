// Upstream: `src/vs/editor/test/common/model/linesTextBuffer/linesTextBufferBuilder.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `PieceTreeTextBufferBuilder` / `PieceTreeTextBufferFactory`
// (`lib/src/monaco/textbuffer/piece_tree_text_buffer_builder.dart`), the port of
// upstream `createTextBufferFactory(text)` + `builder.finish()`.
//
// Every expectation (`getEOL()`, `mightContainNonBasicASCII()`,
// `mightContainRTL()`) is copied from the upstream helper
// `testTextBufferFactory(text, eol, mightContainNonBasicASCII,
// mightContainRTL)`. All 12 upstream `test(...)` cases are ported.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_text_buffer.dart'
    show PieceTreeTextBuffer;
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_text_buffer_builder.dart'
    show PieceTreeTextBufferBuilder;
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_types.dart'
    show DefaultEndOfLine;

/// Upstream `createTextBufferFactory(text).create(DefaultEndOfLine.LF)`.
PieceTreeTextBuffer _createTextBuffer(String text) {
  final PieceTreeTextBufferBuilder builder = PieceTreeTextBufferBuilder()
    ..acceptChunk(text);
  return builder.finish().create(DefaultEndOfLine.lf).textBuffer;
}

void _testTextBufferFactory(
  String text,
  String eol,
  bool mightContainNonBasicASCII,
  bool mightContainRTL,
) {
  final PieceTreeTextBuffer textBuffer = _createTextBuffer(text);

  expect(textBuffer.mightContainNonBasicASCII(), mightContainNonBasicASCII);
  expect(textBuffer.mightContainRTL(), mightContainRTL);
  expect(textBuffer.getEOL(), eol);
}

void main() {
  group('ModelBuilder (upstream common/model/linesTextBuffer/linesTextBufferBuilder.test.ts)',
      () {
    test('t1', () {
      _testTextBufferFactory('', '\n', false, false);
    });

    test('t2', () {
      _testTextBufferFactory('Hello world', '\n', false, false);
    });

    test('t3', () {
      _testTextBufferFactory('Hello world\nHow are you?', '\n', false, false);
    });

    test('t4', () {
      _testTextBufferFactory(
        'Hello world\nHow are you?\nIs everything good today?\nDo you enjoy the weather?',
        '\n',
        false,
        false,
      );
    });

    test('carriage return detection (1 \\r\\n 2 \\n)', () {
      _testTextBufferFactory(
        'Hello world\r\nHow are you?\nIs everything good today?\nDo you enjoy the weather?',
        '\n',
        false,
        false,
      );
    });

    test('carriage return detection (2 \\r\\n 1 \\n)', () {
      _testTextBufferFactory(
        'Hello world\r\nHow are you?\r\nIs everything good today?\nDo you enjoy the weather?',
        '\r\n',
        false,
        false,
      );
    });

    test('carriage return detection (3 \\r\\n 0 \\n)', () {
      _testTextBufferFactory(
        'Hello world\r\nHow are you?\r\nIs everything good today?\r\nDo you enjoy the weather?',
        '\r\n',
        false,
        false,
      );
    });

    test('BOM handling', () {
      // Upstream `strings.UTF8_BOM_CHARACTER` is U+FEFF.
      _testTextBufferFactory('\uFEFFHello world!', '\n', false, false);
    });

    test('RTL handling 2', () {
      _testTextBufferFactory('Hello world!זוהי עובדה מבוססת שדעתו', '\n', true,
          true);
    });

    test('RTL handling 3', () {
      _testTextBufferFactory('Hello world!זוהי \nעובדה מבוססת שדעתו', '\n',
          true, true);
    });

    test('ASCII handling 1', () {
      _testTextBufferFactory('Hello world!!\nHow do you do?', '\n', false,
          false);
    });

    test('ASCII handling 2', () {
      _testTextBufferFactory(
        'Hello world!!\nHow do you do?Züricha📚📚b',
        '\n',
        true,
        false,
      );
    });
  });
}
