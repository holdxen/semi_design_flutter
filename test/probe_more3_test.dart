import 'dart:async' show FutureOr;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

EngineAdoptionConfig eng() => EngineAdoptionConfig.resolve(
      adoption: EngineAdoption.hybrid,
      features: <EngineFeature>{EngineFeature.model, EngineFeature.viewModel},
    );

Future<void> cmp(String label, FutureOr<void> Function(MonacoEditorController c) sc) async {
  final out = <String>[];
  for (final a in <EngineAdoptionConfig>[EngineAdoptionConfig.compat, eng()]) {
    final c = MonacoEditorController(text: 'aaa\nbbb\nccc\nddd', adoption: a);
    try {
      await sc(c);
      out.add('${a.adoption.name}=${c.text.replaceAll("\n","|")}'
          '/sel=${c.selection.anchor.lineNumber}:${c.selection.anchor.column}'
          '${c.hasMultipleSelections ? "+${c.selectionCount - 1}" : ""}');
    } catch (e) {
      out.add('${a.adoption.name}=THROW(${e.runtimeType})');
    }
    c.dispose();
  }
  final same = out[0].split('=')[1] == out[1].split('=')[1];
  print('${same ? "SAME" : "DIFF"} $label: ${out.join("  ")}');
}

void main() {
  test('edit matrix 2', () async {
    await cmp('setText then insert', (c) { c.setText('x'); c.insertText('Y'); });
    await cmp('insert at line start', (c) { c.setCursor(const MonacoPosition(2,1)); c.insertText('@@'); });
    await cmp('tab insert', (c) { c.setCursor(const MonacoPosition(1,1)); c.insertText('\t'); });
    await cmp('crlf insert', (c) { c.setCursor(const MonacoPosition(1,2)); c.insertText('\r\n'); });
    await cmp('emoji split', (c) { c.setCursor(const MonacoPosition(1,2)); c.insertText('😀'); });
    await cmp('surrogate delete', (c) { c.setText('😀x'); c.setCursor(const MonacoPosition(1,3)); c.deleteBackward(); });
    await cmp('multicursor delete fwd', (c) { c.setCursor(const MonacoPosition(1,1)); c.addCursorBelow(); c.deleteForward(); c.deleteForward(); });
    await cmp('select line then type', (c) { c.setSelection(const MonacoSelection(MonacoPosition(1,1), MonacoPosition(1,4))); c.insertText('Z'); });
    await cmp('multicursor select+type', (c) { c.setSelection(const MonacoSelection(MonacoPosition(1,1), MonacoPosition(1,3))); c.addSelection(const MonacoSelection(MonacoPosition(2,1), MonacoPosition(2,3))); c.insertText('Z'); });
  });
}
