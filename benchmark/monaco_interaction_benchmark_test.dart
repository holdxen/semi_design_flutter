// Interaction-level performance probes (M9): find, suggest service, theme
// switching, 100k-row scroll window and input apply on a 100k-line document.
//
// Run with:
//   flutter test benchmark/monaco_interaction_benchmark_test.dart --reporter expanded
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_row_window.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';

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
  return sb.toString().substring(0, sb.length - 1);
}

double medianMs(List<double> values) {
  final List<double> sorted = List<double>.of(values)..sort();
  return sorted[sorted.length ~/ 2];
}

void printMetric(String name, double ms) {
  // ignore: avoid_print
  print('BENCH $name ${ms.toStringAsFixed(3)} ms');
}

class _ManyItemsProvider implements CompletionProvider {
  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(
    items: <CompletionItem>[
      for (int i = 0; i < 1000; i++)
        CompletionItem(label: 'item$i', insertText: 'item$i', detail: 'd$i'),
    ],
  );
}

void main() {
  final String text = buildDocumentText();

  test('100k find / suggest / scroll-window response', () async {
    final MonacoEditorController controller = MonacoEditorController(
      model: Document.create(text),
      languageId: 'dart',
    );

    // Find: first match across a 100k-line document.
    final List<double> findSamples = <double>[];
    for (int i = 0; i < 5; i++) {
      final FindController find = FindController(controller);
      final Stopwatch watch = Stopwatch()..start();
      find.updateOptions(const FindOptions(searchString: 'value99997'));
      watch.stop();
      findSamples.add(watch.elapsedMicroseconds / 1000.0);
      expect(find.matchCount, greaterThan(0));
      find.dispose();
    }
    final double findMs = medianMs(findSamples);
    printMetric('find_100k_match', findMs);
    expect(findMs, lessThan(1000));

    // Suggest service: 1000 completion items merged from one provider.
    final CompletionService completion = CompletionService();
    completion.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _ManyItemsProvider(),
    );
    final List<double> suggestSamples = <double>[];
    for (int i = 0; i < 20; i++) {
      final Stopwatch watch = Stopwatch()..start();
      final CompletionList? list = await completion.provideCompletions(
        controller: controller,
        position: const Position(1, 1),
      );
      watch.stop();
      suggestSamples.add(watch.elapsedMicroseconds / 1000.0);
      expect(list!.items, hasLength(1000));
    }
    final double suggestMs = medianMs(suggestSamples);
    printMetric('suggest_service_1000_items', suggestMs);
    expect(suggestMs, lessThan(100));

    // 100k scroll: row-window computation for 40 different offsets.
    const EditorLineMetrics metrics = EditorLineMetrics(
      fontSize: 13,
      lineHeight: 20,
      charWidth: 8,
      letterSpacing: 0,
    );
    final List<double> scrollSamples = <double>[];
    for (int i = 0; i < 40; i++) {
      final Stopwatch watch = Stopwatch()..start();
      final EditorRowWindow window = computeRowWindow(
        metrics: metrics,
        scrollTop: i * 50000.0,
        viewportHeight: 600,
        totalLines: lineCount,
      );
      watch.stop();
      scrollSamples.add(watch.elapsedMicroseconds / 1000.0);
      expect(window.lastBuilt - window.firstBuilt, lessThan(60));
    }
    final double scrollMs = medianMs(scrollSamples);
    printMetric('scroll_window_100k', scrollMs);
    expect(scrollMs, lessThan(5));

    controller.dispose();
  });

  test('theme switching across built-in themes', () {
    final List<double> samples = <double>[];
    for (int i = 0; i < 100; i++) {
      final Stopwatch watch = Stopwatch()..start();
      MonacoThemes.setTheme(i.isEven ? 'vs-dark' : 'vs');
      watch.stop();
      samples.add(watch.elapsedMicroseconds / 1000.0);
    }
    MonacoThemes.setTheme('vs');
    final double themeMs = medianMs(samples);
    printMetric('theme_switch', themeMs);
    expect(themeMs, lessThan(10));
  });

  test('100k input apply with identity ViewModel attached', () {
    final Document document = Document.create(text);
    final MonacoEditorController controller = MonacoEditorController(
      model: document,
      languageId: 'dart',
    );
    final TextModel model = TextModel.wrap(document);
    final ViewModel viewModel = ViewModel(model);
    controller.attachViewModel(viewModel);
    final String value = controller.value;
    final int offset = document.getOffsetAt(50000, 1);
    final List<double> samples = <double>[];
    for (int i = 0; i < 5; i++) {
      final String next =
          value.substring(0, offset) + 'x' + value.substring(offset);
      final Stopwatch watch = Stopwatch()..start();
      controller.applyTextInput(
        next,
        selectionAnchorOffset: offset + 1,
        selectionExtentOffset: offset + 1,
        closeUndoGroup: true,
      );
      watch.stop();
      samples.add(watch.elapsedMicroseconds / 1000.0);
    }
    final double inputMs = medianMs(samples);
    printMetric('input_apply_100k', inputMs);
    expect(inputMs, lessThan(500));
    viewModel.dispose();
    controller.dispose();
  });
}
