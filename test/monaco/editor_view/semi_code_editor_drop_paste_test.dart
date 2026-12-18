// `SemiCodeEditor` wiring for `contrib/dropOrPasteInto`: the host drop
// controller is shared with the inner view's drag target, the paste-as
// commands run the paste providers and render the "Paste as…" / "Drop as…"
// chooser overlay, and the chooser commands (`editor.changePasteType`,
// `editor.changeDropType`, `editor.hidePasteWidget`, `editor.hideDropWidget`)
// are registered by the mounted widget.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _selectorKey = ValueKey<String>('drop-paste-selector');

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 520, height: 260, child: child),
    ),
  ),
);

class _PasteProvider implements DocumentPasteEditProvider {
  _PasteProvider({
    required this.id,
    required this.insertText,
    required this.kind,
  });

  @override
  final String id;

  final String insertText;
  final HierarchicalKind kind;

  @override
  List<String> get copyMimeTypes => const <String>[];

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedPasteEditKinds => <HierarchicalKind>[kind];

  @override
  Future<DocumentPasteEditsSession?> provideDocumentPasteEdits(
    Document model,
    List<Range> ranges,
    EditorDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
  ) async {
    return DocumentPasteEditsSession(<DocumentPasteEdit>[
      DocumentPasteEdit(
        insertText: insertText,
        title: 'Paste $insertText',
        kind: kind,
      ),
    ]);
  }
}

class _DropProvider implements DocumentDropEditProvider {
  _DropProvider({
    required this.id,
    required this.insertText,
    required this.kind,
  });

  @override
  final String id;

  final String insertText;
  final HierarchicalKind kind;

  @override
  List<String>? get dropMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedDropEditKinds => <HierarchicalKind>[kind];

  @override
  Future<DocumentDropEditsSession?> provideDocumentDropEdits(
    Document model,
    Position position,
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) async {
    return DocumentDropEditsSession(<DocumentDropEdit>[
      DocumentDropEdit(
        insertText: insertText,
        title: 'Drop $insertText',
        kind: kind,
      ),
    ]);
  }
}

DropIntoEditorController _twoPasteProviders() {
  final DropIntoEditorController drop = DropIntoEditorController(
    includeDefaultProviders: false,
  );
  addTearDown(drop.dispose);
  drop.registerPasteProvider(
    _PasteProvider(
      id: 'paste-one',
      insertText: 'ONE',
      kind: const HierarchicalKind('custom.pone'),
    ),
  );
  drop.registerPasteProvider(
    _PasteProvider(
      id: 'paste-two',
      insertText: 'TWO',
      kind: const HierarchicalKind('custom.ptwo'),
    ),
  );
  return drop;
}

DropIntoEditorController _twoDropProviders() {
  final DropIntoEditorController drop = DropIntoEditorController(
    includeDefaultProviders: false,
  );
  addTearDown(drop.dispose);
  drop.registerDropProvider(
    _DropProvider(
      id: 'drop-one',
      insertText: 'ONE',
      kind: const HierarchicalKind('custom.done'),
    ),
  );
  drop.registerDropProvider(
    _DropProvider(
      id: 'drop-two',
      insertText: 'TWO',
      kind: const HierarchicalKind('custom.dtwo'),
    ),
  );
  return drop;
}

Future<void> _flush(WidgetTester tester) async {
  // Provider results resolve through microtasks; a few zero-duration pumps
  // flush them (the editor's caret ticker rules out pumpAndSettle).
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

void main() {
  testWidgets('the host drop controller backs the inner view drag target', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    final DropIntoEditorController drop = _twoDropProviders();
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, dropIntoEditor: drop)),
    );
    final MonacoEditorView view = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    expect(identical(view.dropIntoEditor, drop), isTrue);
    expect(view.dropIntoEditorEnabled, isTrue);
  });

  testWidgets(
    'editor.action.pasteAs lists the paste edits and Enter applies the active one',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final DropIntoEditorController drop = _twoPasteProviders();
      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, dropIntoEditor: drop)),
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);

      expect(
        controller.executeCommand(
          'editor.action.pasteAs',
          EditorDataTransfer.text('clipboard'),
        ),
        isTrue,
      );
      await _flush(tester);

      expect(controller.model.getValue(), 'abc');
      expect(find.byKey(_selectorKey), findsOneWidget);
      expect(find.text('Paste as…'), findsOneWidget);
      expect(find.text('Paste ONE'), findsOneWidget);
      expect(find.text('Paste TWO'), findsOneWidget);

      // Arrow keys drive the chooser rather than the editor's keymap.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(controller.model.getValue(), 'aTWObc');
      expect(find.byKey(_selectorKey), findsNothing);
    },
  );

  testWidgets('Escape dismisses the picker and changePasteType reopens it', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    final DropIntoEditorController drop = _twoPasteProviders();
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, dropIntoEditor: drop)),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    controller.executeCommand(
      'editor.action.pasteAs',
      EditorDataTransfer.text('clipboard'),
    );
    await _flush(tester);
    expect(find.byKey(_selectorKey), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_selectorKey), findsNothing);
    expect(controller.model.getValue(), 'abc');

    expect(controller.executeCommand('editor.changePasteType'), isTrue);
    await tester.pump();
    expect(find.byKey(_selectorKey), findsOneWidget);
    expect(find.text('Paste as…'), findsOneWidget);
    // `editor.hidePasteWidget` is the Escape command upstream binds.
    expect(controller.executeCommand('editor.hidePasteWidget'), isTrue);
    await tester.pump();
    expect(find.byKey(_selectorKey), findsNothing);
  });

  testWidgets('a kind argument applies the matching paste edit directly', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    final DropIntoEditorController drop = _twoPasteProviders();
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, dropIntoEditor: drop)),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    expect(
      controller.executeCommand('editor.action.pasteAs', <String, Object?>{
        'kind': 'custom.ptwo',
        'dataTransfer': EditorDataTransfer.text('clipboard'),
      }),
      isTrue,
    );
    await _flush(tester);
    expect(controller.model.getValue(), 'aTWObc');
    expect(find.byKey(_selectorKey), findsNothing);
  });

  testWidgets('editor.action.pasteAsText uses the default text provider', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    final DropIntoEditorController drop = DropIntoEditorController();
    addTearDown(drop.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, dropIntoEditor: drop)),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    expect(
      controller.executeCommand(
        'editor.action.pasteAsText',
        EditorDataTransfer.text('PASTED'),
      ),
      isTrue,
    );
    await _flush(tester);
    expect(controller.model.getValue(), 'aPASTEDbc');
    expect(find.byKey(_selectorKey), findsNothing);
  });

  testWidgets(
    'a multi-edit drop shows the "Drop as…" chooser and picking re-applies',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final DropIntoEditorController drop = _twoDropProviders();
      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, dropIntoEditor: drop)),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('dragged'),
      );
      await _flush(tester);

      expect(result.applied, isTrue);
      expect(controller.model.getValue(), 'aONEbc');
      expect(find.byKey(_selectorKey), findsOneWidget);
      expect(find.text('Drop as…'), findsOneWidget);

      // Picking the second row undoes the applied edit and applies it.
      await tester.tap(find.text('Drop TWO'));
      await _flush(tester);
      expect(controller.model.getValue(), 'aTWObc');
      expect(find.byKey(_selectorKey), findsOneWidget);
      expect(controller.executeCommand('editor.hideDropWidget'), isTrue);
      await tester.pump();
      expect(find.byKey(_selectorKey), findsNothing);
    },
  );
}
