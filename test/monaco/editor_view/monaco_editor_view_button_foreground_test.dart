// `.mtkoverflow` foreground is `button.foreground` (with the CSS
// undefined-variable fallback). `EditorLayerColors.buttonForeground` lets the
// read-only view resolve the precise key instead of falling back to the layer
// foreground; null falls back. This pins that wiring.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

Widget _view(
  MonacoEditorController controller, {
  int? buttonForeground,
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 300,
        child: MonacoEditorView(
          document: controller.model,
          controller: controller,
          metrics: _metrics,
          textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
          colors: EditorLayerColors(
            background: const Color(0xFFFFFFFF),
            foreground: const Color(0xFF000000),
            selection: const Color(0xFFADD6FF),
            currentLine: const Color(0xFFF3F3F3),
            buttonForeground: buttonForeground == null
                ? null
                : Color(buttonForeground!),
          ),
          viewModel: ViewModel(TextModel.wrap(controller.model)),
          selection: Range(1, 1, 1, 1),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('button.foreground resolves the Show more suffix span', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'aaaa bbbb cccc dddd eeee ffff gggg hhhh',
      options: MonacoEditorOptions(
        extraOptions: const <String, Object?>{'stopRenderingLineAfter': 10},
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller, buttonForeground: 0xFFFF0000));
    await tester.pump();
    await tester.pump();

    final List<EditorLineWidget> rows = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .toList();
    EditorLineWidget? suffixed;
    for (final EditorLineWidget row in rows) {
      if (row.line.text.contains('Show more')) {
        suffixed = row;
        break;
      }
    }
    expect(suffixed, isNotNull);
    // The suffix span carries the precise `button.foreground` colour.
    expect(suffixed!.line.spans.last.foreground, 0xFFFF0000);
  });

  testWidgets('a null button.foreground falls back to the layer foreground', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'aaaa bbbb cccc dddd eeee ffff gggg hhhh',
      options: MonacoEditorOptions(
        extraOptions: const <String, Object?>{'stopRenderingLineAfter': 10},
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_view(controller));
    await tester.pump();
    await tester.pump();

    final List<EditorLineWidget> rows = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .toList();
    EditorLineWidget? suffixed;
    for (final EditorLineWidget row in rows) {
      if (row.line.text.contains('Show more')) {
        suffixed = row;
        break;
      }
    }
    expect(suffixed, isNotNull);
    // Falls back to the layer foreground (black).
    expect(suffixed!.line.spans.last.foreground, 0xFF000000);
  });
}
