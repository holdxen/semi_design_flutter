import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

/// A plain `split('\n')` reference implementation.
///
/// This used to be the production `InMemoryEngineBinding`; P1 removed it because
/// nothing shipped with it any more. Keeping the trivial oracle here preserves
/// the "the ported model agrees with the obvious implementation" check without
/// carrying dead production code.
class _ReferenceBinding implements EngineBinding {
  _ReferenceBinding(String initialText) : _lines = _split(initialText);

  List<String> _lines;

  static List<String> _split(String text) {
    final List<String> lines = text.split('\n');
    return lines.isEmpty ? <String>[''] : lines;
  }

  @override
  String get text => _lines.join('\n');

  @override
  void setText(String text) => _lines = _split(text);

  @override
  int get lineCount => _lines.isEmpty ? 1 : _lines.length;

  @override
  String lineAt(int lineNumber) =>
      lineNumber < 1 || lineNumber > _lines.length ? '' : _lines[lineNumber - 1];

  @override
  int lineLength(int lineNumber) => lineAt(lineNumber).length;

  @override
  void replaceRange(int startOffset, int endOffset, String text) {
    final String doc = this.text;
    final int start = startOffset.clamp(0, doc.length);
    final int end = endOffset.clamp(0, doc.length);
    if (start == end && text.isEmpty) return;
    setText(doc.replaceRange(start, end, text));
  }

  @override
  void dispose() {}
}

void expectSameText(EngineBinding a, EngineBinding b) {
  expect(a.text, b.text);
  expect(a.lineCount, b.lineCount);
  for (int line = 1; line <= a.lineCount; line++) {
    expect(a.lineAt(line), b.lineAt(line), reason: 'line $line');
    expect(a.lineLength(line), b.lineLength(line), reason: 'line $line');
  }
}

void main() {
  test('TextModelEngineBinding mirrors the reference implementation', () {
    for (final String text in <String>[
      '',
      'a',
      'a\nb\nc',
      'a\n\nb',
      'line1\r\nline2\r\nline3',
      '😀 emoji\n中文 line',
      'trailing\n',
    ]) {
      final TextModelEngineBinding ported = TextModelEngineBinding(text);
      // The ported TextModel normalizes EOL to LF; compare against the same
      // normalized document (the in-memory binding splits on \n only).
      final String normalized =
          text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
      final _ReferenceBinding memory = _ReferenceBinding(normalized);
      expectSameText(ported, memory);
      ported.dispose();
      memory.dispose();
    }
  });

  test('replaceRange updates the ported PieceTree buffer incrementally', () {
    final TextModelEngineBinding b = TextModelEngineBinding('abc\ndef\nghi');
    b.replaceRange(4, 7, 'XYZ'); // def -> XYZ
    expect(b.text, 'abc\nXYZ\nghi');
    b.replaceRange(0, 0, '> ');
    expect(b.text, '> abc\nXYZ\nghi');
    b.replaceRange(0, 2, '');
    expect(b.text, 'abc\nXYZ\nghi');
    b.replaceRange(3, 4, '\nnew');
    expect(b.text, 'abc\nnewXYZ\nghi');
    expect(b.lineCount, 3);
    b.dispose();
  });

  test('setText resets the document', () {
    final TextModelEngineBinding b = TextModelEngineBinding('a\nb');
    b.setText('x\ny\nz');
    expect(b.text, 'x\ny\nz');
    expect(b.lineCount, 3);
    b.dispose();
  });

  test('controllers use the ported TextModel by default', () {
    final MonacoEditorController c = MonacoEditorController(text: 'a\r\nb');
    // TextModel normalizes the document to LF.
    expect(c.text, 'a\nb');
    c.setCursor(const MonacoPosition(1, 2));
    c.insertText('X');
    expect(c.text, 'aX\nb');
    c.undo();
    expect(c.text, 'a\nb');
    c.dispose();
  });

  testWidgets('editing flows through the ported TextModel', (tester) async {
    final MonacoEditorController c = MonacoEditorController(
      text: 'hello world',
      binding: TextModelEngineBinding('hello world'),
      options: const MonacoEditorOptions(cursorBlinking: false),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
            width: 400, height: 160, child: MonacoEditor(controller: c)),
      ),
    ));
    await tester.pump();

    c.setCursor(const MonacoPosition(1, 6));
    c.insertText(',');
    expect(c.text, 'hello, world');
    c.setSelection(const MonacoSelection(
        MonacoPosition(1, 1), MonacoPosition(1, 6)));
    c.replaceSelection('HELLO');
    expect(c.text, 'HELLO, world');
    c.deleteBackward();
    // Monaco leaves the caret after the inserted text, so Backspace removes
    // the last inserted character.
    expect(c.text, 'HELL, world');
    c.undo();
    expect(c.text, 'HELLO, world');
    c.redo();
    expect(c.text, 'HELL, world');
    expect(tester.takeException(), isNull);
    c.dispose();
  });
}
