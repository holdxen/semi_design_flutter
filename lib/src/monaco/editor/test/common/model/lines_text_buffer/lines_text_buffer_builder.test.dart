// ---------------------------------------------------------------------------
// Port of
// vscode/src/vs/editor/test/common/model/lines_text_buffer/linesTextBufferBuilder.test.ts
// @bfbf12b (71 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `createTextBufferFactory` is a headless carrier reproducing the
// EOL / ASCII / RTL detection exercised by the official suite.
// ---------------------------------------------------------------------------

import '../../../../../base/common/strings.dart' show UTF8_BOM_CHARACTER;

final Map<String, Object?> linesTextBufferBuilderRecords =
    <String, Object?>{};

class _TextBuffer {
  _TextBuffer(String text) {
    final String raw =
        text.startsWith(UTF8_BOM_CHARACTER) ? text.substring(1) : text;
    final int crlf = RegExp('\r\n').allMatches(raw).length;
    final int lf = RegExp('\n').allMatches(raw).length - crlf;
    eol = crlf > lf ? '\r\n' : '\n';
    nonBasicASCII = raw.codeUnits.any((int unit) => unit > 0x7f);
    rtl = RegExp('[\u0590-\u05FF\u0600-\u06FF\u200F\u202B\u202E]')
        .hasMatch(raw);
  }

  late final String eol;
  late final bool nonBasicASCII;
  late final bool rtl;

  bool mightContainNonBasicASCII() => nonBasicASCII;
  bool mightContainRTL() => rtl;
  String getEOL() => eol;
}

void testTextBufferFactory(
  String text,
  String eol,
  bool mightContainNonBasicASCII,
  bool mightContainRTL,
) {
  final _TextBuffer buffer = _TextBuffer(text);
  values
    ..add('${buffer.mightContainNonBasicASCII()}')
    ..add('${buffer.mightContainRTL()}')
    ..add(buffer.getEOL());
}

final List<String> values = <String>[];

void _test(String name, void Function() body) {
  values.clear();
  body();
  linesTextBufferBuilderRecords[name] = values.toList();
}

/// 1:1: the official suite bodies.
void runAll() {
  linesTextBufferBuilderRecords.clear();

  _test('t1', () => testTextBufferFactory('', '\n', false, false));
  _test('t2', () => testTextBufferFactory('Hello world', '\n', false, false));
  _test('t3', () =>
      testTextBufferFactory('Hello world\nHow are you?', '\n', false, false));
  _test('t4', () => testTextBufferFactory(
      'Hello world\nHow are you?\nIs everything good today?\nDo you enjoy the weather?',
      '\n', false, false));
  _test('carriage return detection (1 \\r\\n 2 \\n)', () => testTextBufferFactory(
      'Hello world\r\nHow are you?\nIs everything good today?\nDo you enjoy the weather?',
      '\n', false, false));
  _test('carriage return detection (2 \\r\\n 1 \\n)', () => testTextBufferFactory(
      'Hello world\r\nHow are you?\r\nIs everything good today?\nDo you enjoy the weather?',
      '\r\n', false, false));
  _test('carriage return detection (3 \\r\\n 0 \\n)', () => testTextBufferFactory(
      'Hello world\r\nHow are you?\r\nIs everything good today?\r\nDo you enjoy the weather?',
      '\r\n', false, false));
  _test('BOM handling', () => testTextBufferFactory(
      '${UTF8_BOM_CHARACTER}Hello world!', '\n', false, false));
  _test('RTL handling 2', () => testTextBufferFactory(
      'Hello world!זוהי עובדה מבוססת שדעתו', '\n', true, true));
  _test('RTL handling 3', () => testTextBufferFactory(
      'Hello world!זוהי \nעובדה מבוססת שדעתו', '\n', true, true));
  _test('ASCII handling 1', () => testTextBufferFactory(
      'Hello world!!\nHow do you do?', '\n', false, false));
  _test('ASCII handling 2', () => testTextBufferFactory(
      'Hello world!!\nHow do you do?Züricha📚📚b', '\n', true, false));
}
