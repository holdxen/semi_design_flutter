// Monaco editor performance baselines.
//
// Run with:
//   flutter test benchmark/monaco_benchmark_test.dart --reporter expanded
//
// This file deliberately lives outside test/ so the normal suite stays fast.
// Values are printed and asserted against generous regression thresholds; see
// docs/monaco_editor_baseline.md for observed numbers and history.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const int lineCount = 100000;

String buildDocumentText() {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lineCount; i++) {
    switch (i % 7) {
      case 1:
        sb.writeln('// section $i');
      case 2:
        sb.writeln('final int value$i = $i * 3;');
      case 3:
        sb.writeln('void handler$i(int input) {');
      case 4:
        sb.writeln('  if (input > $i) return;');
      case 5:
        sb.writeln("  print('line \$i of $lineCount');");
      case 6:
        sb.writeln('}');
      default:
        sb.writeln('//  \u2500\u2500 divider \u2500\u2500');
    }
  }
  // No trailing newline: the document should have exactly lineCount lines.
  return sb.toString().substring(0, sb.length - 1);
}

double medianMs(List<double> values) {
  final List<double> sorted = List<double>.of(values)..sort();
  return sorted[sorted.length ~/ 2];
}

void printMetric(String name, double ms) {
  // ignore: avoid_print
  print('BENCH $name ${ms.toStringAsFixed(2)} ms');
}

void main() {
  final String text = buildDocumentText();

  test('baseline: model operations on $lineCount lines', () {
    // Warm up the VM/JIT with a smaller document.
    final Document warm = Document.create('a\nb\nc');
    warm.dispose();

    final List<double> createSamples = <double>[];
    final List<double> editSamples = <double>[];
    final List<double> rebuildSamples = <double>[];
    for (int run = 0; run < 5; run++) {
      final Stopwatch create = Stopwatch()..start();
      final Document doc = Document.create(text);
      create.stop();
      createSamples.add(create.elapsedMicroseconds / 1000.0);

      // Edit one line without a ViewModel attached.
      final Stopwatch edit = Stopwatch()..start();
      doc.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
          null,
          Range(50000, 1, 50000, 1),
          'x',
          false,
          false,
          false,
        ),
      ]);
      edit.stop();
      editSamples.add(edit.elapsedMicroseconds / 1000.0);
      expect(doc.getLineContent(50000).startsWith('x'), isTrue);

      // Now measure the eager ViewModel rebuild caused by the same edit shape.
      final TextModel model = TextModel.wrap(Document.create(text));
      final ViewModel viewModel = ViewModel(model);
      final Stopwatch rebuild = Stopwatch()..start();
      model.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
          null,
          Range(50000, 1, 50000, 1),
          'x',
          false,
          false,
          false,
        ),
      ]);
      rebuild.stop();
      rebuildSamples.add(rebuild.elapsedMicroseconds / 1000.0);
      expect(viewModel.isDirty, isTrue);

      viewModel.dispose();
      model.dispose();
      doc.dispose();
    }

    final double createMs = medianMs(createSamples);
    final double editMs = medianMs(editSamples);
    final double rebuildMs = medianMs(rebuildSamples);
    printMetric('document_create_100k', createMs);
    printMetric('document_edit_100k', editMs);
    printMetric('view_model_rebuild_after_edit_100k', rebuildMs);
    // Regression thresholds: the identity incremental path must keep the
    // single-line edit well below the old full-rebuild cost.
    expect(createMs, lessThan(1000));
    expect(editMs, lessThan(100));
    expect(rebuildMs, lessThan(5));
  });

  test('baseline: view model construction on $lineCount lines', () {
    final List<double> samples = <double>[];
    for (int run = 0; run < 3; run++) {
      final Document doc = Document.create(text);
      final TextModel model = TextModel.wrap(doc);
      final Stopwatch sw = Stopwatch()..start();
      final ViewModel viewModel = ViewModel(model);
      sw.stop();
      samples.add(sw.elapsedMicroseconds / 1000.0);
      expect(viewModel.viewLineCount, lineCount);
      viewModel.dispose();
      model.dispose();
      doc.dispose();
    }
    final double buildMs = medianMs(samples);
    printMetric('view_model_build_100k', buildMs);
    expect(buildMs, lessThan(3000));
  });
}
