// `SemiCodeEditor` installs the `Monaco` instance's tokenizer registry on its
// controller (`_wireControllerTokenization`), which is what makes
// `model.tokenization.getLineTokens`-based features (reindent, indentation
// context, AutoIndentOnPaste bracket detection) see real token types instead
// of the null tokenizer. This pins the wiring itself.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 200, child: child),
    ),
  ),
);

void main() {
  testWidgets('a mounted editor wires the Monaco tokenizer registry', (
    WidgetTester tester,
  ) async {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);
    final MonacoEditorController controller = MonacoEditorController(
      text: 'const a = 1;',
      languageId: 'typescript',
    );
    addTearDown(controller.dispose);
    expect(controller.tokenizationRegistry, isNull);

    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, monaco: monaco)),
    );
    await tester.pump();
    expect(controller.tokenizationRegistry, same(monaco.tokenizers));

    // A different Monaco instance replaces it (`didUpdateWidget`
    // re-wires when only `monaco` changes).
    final Monaco other = Monaco();
    addTearDown(other.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, monaco: other)),
    );
    await tester.pump();
    expect(controller.tokenizationRegistry, same(other.tokenizers));
  });
}
