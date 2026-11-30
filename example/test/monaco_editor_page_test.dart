import 'package:example/pages/monaco_editor.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

void main() {
  testWidgets('Monaco editor follows the window size', (tester) async {
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    await tester.binding.setSurfaceSize(const Size(800, 600));
    await tester.pumpWidget(const SemiApp(home: MonacoEditorPage()));
    await tester.pump();

    final RenderMonacoEditor render = tester.allRenderObjects
        .whereType<RenderMonacoEditor>()
        .first;
    final Size small = render.size;

    await tester.binding.setSurfaceSize(const Size(1200, 900));
    await tester.pumpAndSettle();

    final Size large = tester.allRenderObjects
        .whereType<RenderMonacoEditor>()
        .first
        .size;

    expect(large.width, greaterThan(small.width));
    expect(large.height, greaterThan(small.height));
    expect(tester.takeException(), isNull);
  });
}