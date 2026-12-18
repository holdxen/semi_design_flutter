// Behaviour of the two goto-symbol ids that were missing from the port.
//
// Upstream reference (VS Code `bfbf12b35b9`),
// `src/vs/editor/contrib/gotoSymbol/browser/goToCommands.ts`:
//   * `editor.action.goToLocation` (`:743`) — `GenericGoToLocationAction` is
//     constructed with an explicit `Location[]`; a single result is jumped to
//     (`_openReference` on `model.firstReference()`), several results open the
//     peek when the `editor.gotoLocation.multipleReferences` preference is
//     `peek` (the default) or both when `gotoAndPeek`;
//   * `editor.action.peekDeclaration` (`:447`) — `PeekDeclarationAction`
//     (`DeclarationAction`, `openInPeek: true`) resolves
//     `getDeclarationsAtPosition` and always opens the peek; an empty provider
//     result shows `_getNoResultFoundMessage`
//     ("No declaration found for '{0}'" / "No declaration found").
//
// The port has no peek editor: the location picker is its peek surface, which is
// what `peekDefinition`/`peekLocations` already use.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child, {double width = 500, double height = 260}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

const ValueKey<String> _locationPickerKey = ValueKey<String>(
  'monaco-location-picker',
);

class _DeclarationProvider implements DeclarationProvider {
  @override
  Future<List<MonacoLocation>?> provideDeclaration(
    Document model,
    Position position,
    CancellationToken token,
  ) async => <MonacoLocation>[
    MonacoLocation(range: Range(1, 1, 1, 4)),
    MonacoLocation(range: Range(2, 1, 2, 4)),
  ];
}

class _EmptyDeclarationProvider implements DeclarationProvider {
  @override
  Future<List<MonacoLocation>?> provideDeclaration(
    Document model,
    Position position,
    CancellationToken token,
  ) async => <MonacoLocation>[];
}

class _DefinitionProvider implements DefinitionProvider {
  @override
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) async => <MonacoLocation>[
    MonacoLocation(range: Range(3, 1, 3, 4)),
    MonacoLocation(range: Range(4, 1, 4, 4)),
  ];
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('command registration', () {
    testWidgets('both ids are registered while mounted and removed after', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'alpha\nbeta\ngamma\ndelta',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
      await tester.pump();
      expect(
        controller.isCommandRegistered(MonacoViewCommands.goToLocation),
        isTrue,
      );
      expect(
        controller.isCommandRegistered(MonacoViewCommands.peekDeclaration),
        isTrue,
      );

      await tester.pumpWidget(_host(const SizedBox.shrink()));
      await tester.pump();
      expect(
        controller.isCommandRegistered(MonacoViewCommands.goToLocation),
        isFalse,
      );
      expect(
        controller.isCommandRegistered(MonacoViewCommands.peekDeclaration),
        isFalse,
      );
    });
  });

  group('editor.action.goToLocation', () {
    testWidgets('jumps to the single location passed as the argument', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'alpha\nbeta\ngamma\ndelta',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
      await tester.pump();

      controller.executeCommand(
        MonacoViewCommands.goToLocation,
        MonacoLocation(range: Range(3, 1, 3, 4)),
      );
      await tester.pump();
      expect(controller.primarySelection, Selection(3, 1, 3, 4));
      expect(find.byKey(_locationPickerKey), findsNothing);
    });

    testWidgets('several locations open the location peek', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'alpha\nbeta\ngamma\ndelta',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
      await tester.pump();

      controller.executeCommand(
        MonacoViewCommands.goToLocation,
        <MonacoLocation>[
          MonacoLocation(range: Range(2, 1, 2, 4)),
          MonacoLocation(range: Range(4, 1, 4, 4)),
        ],
      );
      await tester.pump();
      expect(find.byKey(_locationPickerKey), findsOneWidget);
      // Accepting the first row jumps to it (`_acceptLocation`).
      await tester.tap(find.textContaining('第 2 行').first);
      await tester.pump();
      expect(controller.primarySelection, Selection(2, 1, 2, 4));
      expect(find.byKey(_locationPickerKey), findsNothing);
    });

    testWidgets(
      'without an argument nothing happens (upstream needs references)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'alpha\nbeta',
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
        await tester.pump();

        controller.setSelections(<Selection>[
          Selection.collapsed(Position(1, 2)),
        ]);
        final Selection before = controller.primarySelection;
        controller.executeCommand(MonacoViewCommands.goToLocation);
        await tester.pump();
        expect(controller.primarySelection, before);
        expect(find.byKey(_locationPickerKey), findsNothing);
      },
    );
  });

  group('editor.action.peekDeclaration', () {
    testWidgets('opens the peek with the declaration locations', (
      WidgetTester tester,
    ) async {
      final DeclarationService declarations = DeclarationService();
      declarations.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _DeclarationProvider(),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'alpha\nbeta\ngamma',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            declarationService: declarations,
          ),
        ),
      );
      await tester.pump();

      controller.executeCommand(MonacoViewCommands.peekDeclaration);
      await tester.pump();
      expect(find.byKey(_locationPickerKey), findsOneWidget);
      expect(find.text('声明'), findsOneWidget);
      // Peek always opens (`openInPeek: true`), even for a single result; the
      // selection only moves when a row is accepted.
      expect(controller.primarySelection, Selection.collapsed(Position(1, 1)));
    });

    testWidgets('without declaration providers it falls back to definitions', (
      WidgetTester tester,
    ) async {
      final DefinitionService definitions = DefinitionService();
      definitions.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _DefinitionProvider(),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'alpha\nbeta\ngamma\ndelta',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            definitionService: definitions,
          ),
        ),
      );
      await tester.pump();

      controller.executeCommand(MonacoViewCommands.peekDeclaration);
      await tester.pump();
      expect(find.byKey(_locationPickerKey), findsOneWidget);
      expect(find.text('声明'), findsOneWidget);
    });

    testWidgets('an empty declaration result shows the upstream message', (
      WidgetTester tester,
    ) async {
      final DeclarationService declarations = DeclarationService();
      declarations.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _EmptyDeclarationProvider(),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'alpha beta',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            declarationService: declarations,
          ),
        ),
      );
      await tester.pump();
      controller.setSelections(<Selection>[
        Selection.collapsed(Position(1, 2)),
      ]);

      controller.executeCommand(MonacoViewCommands.peekDeclaration);
      await tester.pump();
      expect(find.byKey(_locationPickerKey), findsNothing);
      expect(controller.messageController.isVisible, isTrue);
      // `DeclarationAction._getNoResultFoundMessage`: the word under the caret.
      expect(
        controller.messageController.message,
        "No declaration found for 'alpha'",
      );
    });

    testWidgets(
      'is unavailable when no declaration/definition provider exists',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'alpha',
          options: MonacoEditorOptions(),
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
        await tester.pump();
        controller.executeCommand(MonacoViewCommands.peekDeclaration);
        await tester.pump();
        expect(find.byKey(_locationPickerKey), findsNothing);
      },
    );
  });
}
