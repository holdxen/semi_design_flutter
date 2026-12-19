// `FoldingController` persists `foldedImports` in the view state
// (`folding.ts:199,216`): a model whose `imports` ranges were folded by
// `foldingImportsByDefault` keeps that flag across a save/restore cycle, so the
// restore does not re-fold them. This pins the port's memento.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

class _ImportsProvider implements FoldingRangeProvider {
  const _ImportsProvider();

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async => <MonacoFoldingRange>[
    MonacoFoldingRange(
      startLine: 1,
      endLine: 3,
      kind: FoldingRangeKind.imports,
    ),
  ];
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

void main() {
  testWidgets('foldedImports survives a save/restore cycle', (WidgetTester tester) async {
    final controller = MonacoEditorController(
      text: 'import a;\nimport b;\nimport c;\n',
      options: MonacoEditorOptions(
        folding: true,
        foldingImportsByDefault: true,
      ),
    );
    addTearDown(controller.dispose);
    final registry = LanguageFeatureRegistry<FoldingRangeProvider>()
      ..register(
        selector: const LanguageSelector.language('plaintext'),
        provider: const _ImportsProvider(),
      );
    final service = FoldingRangeService(registry);
    final handle = SemiCodeEditorHandle();
    addTearDown(handle.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(
        controller: controller,
        foldingRangeService: service,
        handle: handle,
      )),
    );
    await tester.pump();
    // Let the folding provider answer.
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();

    // The imports range is folded by the option; save captures `foldedImports`.
    final state = handle.saveViewState();
    expect(state!.foldedImports, isTrue);

    // A fresh model resets the flag; restoring it keeps the memento
    // (`folding.ts:216`) so the restore does not re-fold.
    controller.value = 'import a;\nimport b;\nimport c;\n';
    handle.restoreViewState(state);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();

    final restored = handle.saveViewState();
    expect(restored!.foldedImports, isTrue);
  });
}
