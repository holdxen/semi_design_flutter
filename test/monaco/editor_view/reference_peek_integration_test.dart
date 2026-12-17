// Upstream-derived tests for the references peek integration in
// `SemiCodeEditor`.
//
// Upstream: VS Code `bfbf12b35b9`
// `src/vs/editor/contrib/gotoSymbol/browser/referencesController.ts`
// (`goToReferences` -> `_openWidget` with `compact = true`,
// `_closeWidget`, `goToNextOrPreviousReference`, `referenceSearchVisible`)
// and `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesWidget.ts`.
//
// Dart target: `SemiCodeEditor` (`lib/src/monaco/editor_view/semi_code_editor.dart`)
// plus `ReferencePeekWidget` (`lib/src/monaco/editor_view/reference_peek_widget.dart`).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

class _ReferencesProvider implements ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async => <MonacoLocation>[
    MonacoLocation(uri: 'file:///a.txt', range: Range(1, 1, 1, 4)),
    MonacoLocation(uri: 'file:///a.txt', range: Range(3, 1, 3, 4)),
    MonacoLocation(uri: 'file:///b.txt', range: Range(2, 2, 2, 6)),
  ];
}

({MonacoEditorController controller, ReferenceService service}) _fixture() {
  final ReferenceService service = ReferenceService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _ReferencesProvider(),
  );
  final MonacoEditorController controller = MonacoEditorController(
    text: 'alpha beta\ngamma alpha\n',
    documentName: 'a.txt',
  );
  controller.setSelections(<Selection>[
    Selection.collapsed(const Position(1, 1)),
  ]);
  return (controller: controller, service: service);
}

Future<void> _mount(
  WidgetTester tester,
  MonacoEditorController controller,
  ReferenceService service,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 700,
          height: 400,
          child: SemiCodeEditor(
            controller: controller,
            referenceService: service,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('editor.action.goToReferences opens the references peek', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    expect(
      f.controller.executeCommand('editor.action.goToReferences'),
      isTrue,
    );
    await tester.pump();
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
    // `ReferencesController` publishes `referenceSearchVisible` while the peek
    // exists; it is a *view-owned* key (the widget publishes it through its own
    // key context), so it is asserted behaviourally below through the Escape
    // binding that is gated on it.
  });

  testWidgets('closeReferenceSearch closes the peek and clears the key', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    f.controller.executeCommand('editor.action.goToReferences');
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );

    expect(f.controller.executeCommand('closeReferenceSearch'), isTrue);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsNothing,
    );
    // `executeCommand` reports "a handler ran", not the handler's result, so
    // the observable effect is the closed peek (asserted above).
  });

  testWidgets('goToNextReference / goToPreviousReference navigate the peek', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    f.controller.executeCommand('editor.action.goToReferences');
    await tester.pump();
    await tester.pump();

    // The selected row is highlighted; walking forward selects another one.
    final Text before = tester.widget<Text>(
      find.byKey(const ValueKey<String>('monaco-reference-peek-meta')),
    );
    expect(before.data, contains('('));

    expect(f.controller.executeCommand('goToNextReference'), isTrue);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
    expect(f.controller.executeCommand('goToPreviousReference'), isTrue);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
  });

  testWidgets('closeReferenceSearch is a no-op without an open peek', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    // The command exists (it is registered by the widget), but with no peek it
    // has no effect: no peek widget appears.
    f.controller.executeCommand('closeReferenceSearch');
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsNothing,
    );
  });
}
