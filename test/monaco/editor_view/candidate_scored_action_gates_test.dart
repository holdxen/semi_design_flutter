// The four remaining action-time language-id-only gates in
// `semi_code_editor.dart` converted to candidate-scored lookups (audit entry
// MON-F-52's `semi_code_editor.dart` residuals; wave179 already converted the
// eight `has*Provider` context keys — this file does not touch those).
//
// REQUIRES the wave180 `semi_code_editor.dart` hunks: the four production
// gates must read `hasProvidersForCandidate` /
// `highestPriorityGroupForCandidate`, and the
// `SemiCodeEditorStateOf.semanticRenderingLegendForTest` hook must exist.
// With the legacy language-id gate restored, every `*-excluded` case below
// fails: `hasProvidersFor(languageId)` / `highestPriorityGroupFor(languageId)`
// only run `selector.matches(languageId)`
// (`language_features.dart` `hasProvidersFor`), which cannot see a `pattern`
// / `globPattern` / `scheme` constraint at all — it answers `true` for a
// registration whose glob excludes this document and `false` for a glob-only
// registration that *does* match it.
//
// Upstream (VS Code `bfbf12b35b9`):
//
//  * `src/vs/editor/browser/widget/codeEditor/codeEditorWidget.ts:2411`
//    ```
//    this._hasDeclarationProvider.set(
//      this._languageFeaturesService.declarationProvider.has(model));
//    ```
//    recomputed by `_update()` on `declarationProvider.onDidChange` (`:2357`);
//    `has(model)` is `all(model).length > 0`
//    (`src/vs/editor/common/languageFeatureRegistry.ts:92-94`), i.e. a
//    selector score > 0 against the model's URI + language id. Both declaration
//    actions in the port (`_revealDeclaration` / `_openDeclarationPicker`) run
//    that same "is there a provider for *this document*" pre-check.
//
//  * `src/vs/editor/contrib/semanticTokens/common/getSemanticTokens.ts:40-43`
//    ```
//    function getDocumentSemanticTokensProviders(registry, model) {
//      const groups = registry.orderedGroups(model);
//      return (groups.length > 0 ? groups[0] : []);
//    }
//    ```
//    the top score group only — `providers.first` carries the legend
//    (`DocumentSemanticTokensResult.provider`).
//
//  * `src/vs/editor/contrib/hover/browser/markerHoverParticipant.ts:340-349`
//    ```
//    return getCodeActions(
//      this._languageFeaturesService.codeActionProvider,
//      this._editor.getModel()!, new Range(...), markerCodeActionTrigger,
//      Progress.None, cancellationToken);
//    ```
//    no language-id gate at all: upstream always runs the walk, which is
//    `codeAction.ts`'s `getCodeActionProviders` over `registry.all(model)` —
//    candidate-scored in the port (`code_action.dart:219`). The port's
//    action-time pre-check must therefore score the same way.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_hover.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

import 'upstream_feature_support.dart';

/// The host-supplied URI every candidate scores `pattern` / `globPattern`
/// / `scheme` filters against (`MonacoEditorController.documentUri`, the
/// port's `model.uri`).
const String _documentUri = 'file:///work/lib/main.dart';

const ValueKey<String> _locationPickerKey = ValueKey<String>(
  'monaco-location-picker',
);

// ---------------------------------------------------------------------------
// Providers. Every provider records how often the gate let it through.
// ---------------------------------------------------------------------------

class _DeclarationProvider implements DeclarationProvider {
  _DeclarationProvider(this.locations);

  final List<MonacoLocation> locations;
  int calls = 0;

  @override
  Future<List<MonacoLocation>?> provideDeclaration(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    return locations;
  }
}

class _SemanticProvider implements SemanticTokensProvider {
  _SemanticProvider(this.legendValue);

  final SemanticTokensLegend legendValue;
  int calls = 0;

  @override
  SemanticTokensLegend get legend => legendValue;

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return null;
  }
}

class _QuickFixProvider implements CodeActionProvider {
  int calls = 0;

  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    calls++;
    return const <CodeAction>[
      CodeAction(
        title: 'Insert missing semicolon',
        kind: 'quickfix',
        command: 'test.applyFix',
      ),
    ];
  }
}

/// Counts how often the widget's marker-hover pre-check asked the service at
/// all. The provider itself is never reached when the registration's glob
/// excludes the document (`provideCodeActions`'s own candidate walk drops it
/// first), so the service entry point is the only observable of the gate.
class _CountingCodeActionService extends CodeActionService {
  int provideCalls = 0;

  @override
  Future<List<CodeAction>> provideCodeActions({
    required MonacoEditorController controller,
    required Range range,
    CancellationToken? token,
    String? onlyKind,
    List<String> excludeKinds = const <String>[],
    bool includeSourceActions = false,
    bool onlyPreferred = false,
  }) async {
    provideCalls++;
    return super.provideCodeActions(
      controller: controller,
      range: range,
      token: token,
      onlyKind: onlyKind,
      excludeKinds: excludeKinds,
      includeSourceActions: includeSourceActions,
      onlyPreferred: onlyPreferred,
    );
  }
}

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------

typedef _Harness = ({
  MonacoEditorController controller,
  SemiCodeEditorStateOf state,
});

Future<_Harness> _pumpEditor(
  WidgetTester tester, {
  String text = 'alpha\nbeta\ngamma\ndelta',
  String languageId = 'plaintext',
  DeclarationService? declarationService,
  DefinitionService? definitionService,
  SemanticTokensService? semanticTokensService,
  CodeActionService? codeActionService,
  MarkerService? markers,
  bool lightbulb = true,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    documentUri: _documentUri,
    options: lightbulb
        ? MonacoEditorOptions()
        : MonacoEditorOptions(
            extraOptions: const <String, Object?>{
              'lightbulb': <String, Object?>{'enabled': 'off'},
            },
          ),
  );
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        declarationService: declarationService,
        definitionService: definitionService,
        semanticTokensService: semanticTokensService,
        codeActionService: codeActionService,
        markers: markers,
      ),
      height: 320,
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
  return (
    controller: controller,
    state: tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
  );
}

DeclarationService _declarationsWith(
  LanguageSelector selector,
  _DeclarationProvider provider,
) {
  final DeclarationService service = DeclarationService();
  service.registry.register(selector: selector, provider: provider);
  return service;
}

// ---------------------------------------------------------------------------
// Marker-hover helpers (the geometry dance of `marker_hover_widget_test.dart`)
// ---------------------------------------------------------------------------

RenderEditorLine _row(WidgetTester tester, [int lineNumber = 1]) {
  for (final Element element
      in find
          .byWidgetPredicate((Widget w) => w is EditorLineWidget)
          .evaluate()) {
    final EditorLineWidget widget = element.widget as EditorLineWidget;
    if (widget.line.lineNumber == lineNumber) {
      return element.renderObject! as RenderEditorLine;
    }
  }
  fail('no rendered row for line $lineNumber');
}

/// Fires a pointer hover over the left edge of [column] and waits out the
/// hover delay (`editor.hover.delay`, 300 ms).
Future<void> _hoverColumn(WidgetTester tester, int column) async {
  final RenderEditorLine row = _row(tester);
  await tester.sendEventToBinding(
    TestPointer(1, PointerDeviceKind.mouse).hover(
      row.localToGlobal(
        Offset(row.localOffsetOfColumn(column) + 1, row.size.height / 2),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
  await tester.pump();
}

/// Moves the pointer off the editor and waits out the hiding delay, which
/// clears `_hoverMarkerStatusKey` so the next hover re-runs the pre-check.
Future<void> _leaveEditor(WidgetTester tester) async {
  final Rect rect = tester.getRect(find.byType(SemiCodeEditor));
  await tester.sendEventToBinding(
    TestPointer(90, PointerDeviceKind.mouse).hover(
      rect.bottomRight + const Offset(200, 200),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Future<void> _setMarkers(
  WidgetTester tester,
  MonacoEditorController controller,
  MarkerService markers,
) async {
  markers.setMarkers(controller.model, 'lint', <MarkerData>[
    MarkerData(
      range: Range(1, 1, 1, 8),
      severity: MarkerSeverity.error,
      message: 'missing semicolon',
    ),
  ]);
  await tester.pump();
}

/// The labels of the open marker-hover status bar.
List<String> _statusLabels(SemiCodeEditorStateOf state) =>
    state.hoverMarkerStatusBarForTest
            ?.actions
            .map((MarkerHoverStatusBarAction action) => action.label)
            .toList() ??
        <String>[];

void main() {
  // -------------------------------------------------------------------------
  // `editor.action.revealDeclaration` (`_revealDeclaration`)
  // -------------------------------------------------------------------------

  group('revealDeclaration gate', () {
    testWidgets(
      'reaches a glob-only declaration registration that matches this '
      'document (the legacy language-id gate would answer no)',
      (WidgetTester tester) async {
        final _DeclarationProvider provider = _DeclarationProvider(<
          MonacoLocation
        >[MonacoLocation(range: Range(2, 2, 2, 5))]);
        final _Harness harness = await _pumpEditor(
          tester,
          declarationService: _declarationsWith(
            const LanguageSelector.globPattern('**/main.dart'),
            provider,
          ),
        );

        harness.controller.executeCommand(
          MonacoViewCommands.revealDeclaration,
        );
        await tester.pump();
        await tester.pump();

        expect(provider.calls, 1);
        expect(harness.controller.primarySelection, Selection(2, 2, 2, 5));
        expect(find.byKey(_locationPickerKey), findsNothing);
      },
    );

    testWidgets(
      'never consults a language-matching registration whose glob excludes '
      'this document (the legacy gate would ask and show the empty message)',
      (WidgetTester tester) async {
        final _DeclarationProvider provider = _DeclarationProvider(<
          MonacoLocation
        >[MonacoLocation(range: Range(2, 2, 2, 5))]);
        final _Harness harness = await _pumpEditor(
          tester,
          declarationService: _declarationsWith(
            const LanguageSelector.filter(
              language: 'plaintext',
              globPattern: '**/other.dart',
            ),
            provider,
          ),
        );

        harness.controller.executeCommand(
          MonacoViewCommands.revealDeclaration,
        );
        await tester.pump();
        await tester.pump();

        // The gate returns before any lookup: no provider asked, no
        // "No declaration found" message, no jump.
        expect(provider.calls, 0);
        expect(harness.controller.messageController.isVisible, isFalse);
        expect(find.byKey(_locationPickerKey), findsNothing);
        expect(
          harness.controller.primarySelection,
          Selection.collapsed(Position(1, 1)),
        );
      },
    );

    testWidgets('without any provider nothing happens', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpEditor(tester);

      harness.controller.executeCommand(MonacoViewCommands.revealDeclaration);
      await tester.pump();
      await tester.pump();

      expect(harness.controller.messageController.isVisible, isFalse);
      expect(find.byKey(_locationPickerKey), findsNothing);
      expect(
        harness.controller.primarySelection,
        Selection.collapsed(Position(1, 1)),
      );
    });

    testWidgets(
      'a language change re-runs the gate (plain registration: wrong '
      'language silent, right language jumps)',
      (WidgetTester tester) async {
        final _DeclarationProvider provider = _DeclarationProvider(<
          MonacoLocation
        >[MonacoLocation(range: Range(3, 1, 3, 4))]);
        final _Harness harness = await _pumpEditor(
          tester,
          declarationService: _declarationsWith(
            const LanguageSelector.language('dart'),
            provider,
          ),
        );

        harness.controller.executeCommand(
          MonacoViewCommands.revealDeclaration,
        );
        await tester.pump();
        await tester.pump();
        expect(provider.calls, 0);
        expect(harness.controller.messageController.isVisible, isFalse);

        harness.controller.languageId = 'dart';
        await tester.pump();
        harness.controller.executeCommand(
          MonacoViewCommands.revealDeclaration,
        );
        await tester.pump();
        await tester.pump();

        expect(provider.calls, 1);
        expect(harness.controller.primarySelection, Selection(3, 1, 3, 4));
      },
    );

    testWidgets(
      'a language change never opens the gate for a glob-excluded '
      'registration (the legacy gate would flip to the empty message)',
      (WidgetTester tester) async {
        final _DeclarationProvider provider = _DeclarationProvider(<
          MonacoLocation
        >[MonacoLocation(range: Range(2, 2, 2, 5))]);
        final _Harness harness = await _pumpEditor(
          tester,
          declarationService: _declarationsWith(
            const LanguageSelector.filter(
              language: 'dart',
              globPattern: '**/other.dart',
            ),
            provider,
          ),
        );

        harness.controller.languageId = 'dart';
        await tester.pump();
        harness.controller.executeCommand(
          MonacoViewCommands.revealDeclaration,
        );
        await tester.pump();
        await tester.pump();

        expect(provider.calls, 0);
        expect(harness.controller.messageController.isVisible, isFalse);
      },
    );

    testWidgets(
      'setModel re-runs the gate and keeps the glob constraint (the legacy '
      'gate would fire on the new language id)',
      (WidgetTester tester) async {
        final _DeclarationProvider provider = _DeclarationProvider(<
          MonacoLocation
        >[MonacoLocation(range: Range(2, 2, 2, 5))]);
        final _Harness harness = await _pumpEditor(
          tester,
          declarationService: _declarationsWith(
            const LanguageSelector.filter(
              language: 'dart',
              globPattern: '**/other.dart',
            ),
            provider,
          ),
        );

        final Document replacement = Document.create('replacement');
        addTearDown(() {
          // Controller first (idempotent `_disposed` guard), then the
          // document it no longer owns.
          harness.controller.dispose();
          replacement.dispose();
        });
        harness.controller.setModel(replacement, languageId: 'dart');
        await tester.pump();
        harness.controller.executeCommand(
          MonacoViewCommands.revealDeclaration,
        );
        await tester.pump();
        await tester.pump();

        expect(provider.calls, 0);
        expect(harness.controller.messageController.isVisible, isFalse);
      },
    );
  });

  // -------------------------------------------------------------------------
  // `editor.action.peekDeclaration` (`_openDeclarationPicker`)
  // -------------------------------------------------------------------------

  group('peekDeclaration gate', () {
    testWidgets(
      'opens the peek for a glob-only declaration registration that matches '
      'this document (the legacy language-id gate would answer no)',
      (WidgetTester tester) async {
        final _DeclarationProvider provider = _DeclarationProvider(<
          MonacoLocation
        >[
          MonacoLocation(range: Range(1, 1, 1, 4)),
          MonacoLocation(range: Range(2, 1, 2, 4)),
        ]);
        final _Harness harness = await _pumpEditor(
          tester,
          declarationService: _declarationsWith(
            const LanguageSelector.globPattern('**/main.dart'),
            provider,
          ),
        );

        harness.controller.executeCommand(MonacoViewCommands.peekDeclaration);
        await tester.pump();
        await tester.pump();

        expect(provider.calls, 1);
        expect(find.byKey(_locationPickerKey), findsOneWidget);
        expect(find.text('声明'), findsOneWidget);
      },
    );

    testWidgets(
      'never consults a language-matching registration whose glob excludes '
      'this document (the legacy gate would ask and show the empty message)',
      (WidgetTester tester) async {
        final _DeclarationProvider provider = _DeclarationProvider(<
          MonacoLocation
        >[
          MonacoLocation(range: Range(1, 1, 1, 4)),
          MonacoLocation(range: Range(2, 1, 2, 4)),
        ]);
        final _Harness harness = await _pumpEditor(
          tester,
          declarationService: _declarationsWith(
            const LanguageSelector.filter(
              language: 'plaintext',
              globPattern: '**/other.dart',
            ),
            provider,
          ),
        );

        harness.controller.executeCommand(MonacoViewCommands.peekDeclaration);
        await tester.pump();
        await tester.pump();

        expect(provider.calls, 0);
        expect(harness.controller.messageController.isVisible, isFalse);
        expect(find.byKey(_locationPickerKey), findsNothing);
      },
    );

    testWidgets('without any provider nothing happens', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpEditor(tester);

      harness.controller.executeCommand(MonacoViewCommands.peekDeclaration);
      await tester.pump();
      await tester.pump();

      expect(harness.controller.messageController.isVisible, isFalse);
      expect(find.byKey(_locationPickerKey), findsNothing);
    });

    testWidgets(
      'a language change re-runs the gate (plain registration: wrong '
      'language silent, right language peeks)',
      (WidgetTester tester) async {
        final _DeclarationProvider provider = _DeclarationProvider(<
          MonacoLocation
        >[
          MonacoLocation(range: Range(1, 1, 1, 4)),
          MonacoLocation(range: Range(2, 1, 2, 4)),
        ]);
        final _Harness harness = await _pumpEditor(
          tester,
          declarationService: _declarationsWith(
            const LanguageSelector.language('dart'),
            provider,
          ),
        );

        harness.controller.executeCommand(MonacoViewCommands.peekDeclaration);
        await tester.pump();
        await tester.pump();
        expect(provider.calls, 0);
        expect(find.byKey(_locationPickerKey), findsNothing);

        harness.controller.languageId = 'dart';
        await tester.pump();
        harness.controller.executeCommand(MonacoViewCommands.peekDeclaration);
        await tester.pump();
        await tester.pump();

        expect(provider.calls, 1);
        expect(find.byKey(_locationPickerKey), findsOneWidget);
      },
    );

    testWidgets(
      'a language change never opens the gate for a glob-excluded '
      'registration (the legacy gate would flip to the empty message)',
      (WidgetTester tester) async {
        final _DeclarationProvider provider = _DeclarationProvider(<
          MonacoLocation
        >[
          MonacoLocation(range: Range(1, 1, 1, 4)),
          MonacoLocation(range: Range(2, 1, 2, 4)),
        ]);
        final _Harness harness = await _pumpEditor(
          tester,
          declarationService: _declarationsWith(
            const LanguageSelector.filter(
              language: 'dart',
              globPattern: '**/other.dart',
            ),
            provider,
          ),
        );

        harness.controller.languageId = 'dart';
        await tester.pump();
        harness.controller.executeCommand(MonacoViewCommands.peekDeclaration);
        await tester.pump();
        await tester.pump();

        expect(provider.calls, 0);
        expect(harness.controller.messageController.isVisible, isFalse);
        expect(find.byKey(_locationPickerKey), findsNothing);
      },
    );

    testWidgets(
      'setModel re-runs the gate and keeps the glob constraint (the legacy '
      'gate would fire on the new language id)',
      (WidgetTester tester) async {
        final _DeclarationProvider provider = _DeclarationProvider(<
          MonacoLocation
        >[
          MonacoLocation(range: Range(1, 1, 1, 4)),
          MonacoLocation(range: Range(2, 1, 2, 4)),
        ]);
        final _Harness harness = await _pumpEditor(
          tester,
          declarationService: _declarationsWith(
            const LanguageSelector.filter(
              language: 'dart',
              globPattern: '**/other.dart',
            ),
            provider,
          ),
        );

        final Document replacement = Document.create('replacement');
        addTearDown(() {
          harness.controller.dispose();
          replacement.dispose();
        });
        harness.controller.setModel(replacement, languageId: 'dart');
        await tester.pump();
        harness.controller.executeCommand(MonacoViewCommands.peekDeclaration);
        await tester.pump();
        await tester.pump();

        expect(provider.calls, 0);
        expect(harness.controller.messageController.isVisible, isFalse);
        expect(find.byKey(_locationPickerKey), findsNothing);
      },
    );
  });

  // -------------------------------------------------------------------------
  // `_semanticLegendFor` (`getSemanticTokens.ts:40-43`'s top group)
  // -------------------------------------------------------------------------

  group('semantic legend gate', () {
    testWidgets(
      'a glob-only document provider that matches this document supplies the '
      'legend (the legacy language-id group would be empty)',
      (WidgetTester tester) async {
        final SemanticTokensService service = SemanticTokensService();
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: _SemanticProvider(
            const SemanticTokensLegend(tokenTypes: <String>['class']),
          ),
        );
        final _Harness harness = await _pumpEditor(
          tester,
          semanticTokensService: service,
        );

        final SemanticTokensLegend? legend =
            harness.state.semanticRenderingLegendForTest;
        expect(legend, isNotNull);
        expect(legend!.tokenTypes, <String>['class']);
      },
    );

    testWidgets(
      'a language-matching registration whose glob excludes this document '
      'never supplies the legend (the legacy group would pick it)',
      (WidgetTester tester) async {
        // Two registrations: the glob-only one matches this document, the
        // language-scoped one does not. The legacy
        // `highestPriorityGroupFor('plaintext')` cannot see the glob-only
        // registration and would serve the excluded provider's legend.
        final SemanticTokensService service = SemanticTokensService();
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: _SemanticProvider(
            const SemanticTokensLegend(tokenTypes: <String>['class']),
          ),
        );
        service.registry.register(
          selector: const LanguageSelector.filter(
            language: 'plaintext',
            globPattern: '**/other.dart',
          ),
          provider: _SemanticProvider(
            const SemanticTokensLegend(tokenTypes: <String>['parameter']),
          ),
        );
        final _Harness harness = await _pumpEditor(
          tester,
          semanticTokensService: service,
        );

        final SemanticTokensLegend? legend =
            harness.state.semanticRenderingLegendForTest;
        expect(legend, isNotNull);
        expect(legend!.tokenTypes, <String>['class']);
        expect(legend.tokenTypes, isNot(contains('parameter')));
      },
    );

    testWidgets('a plain language-id registration supplies its legend', (
      WidgetTester tester,
    ) async {
      final SemanticTokensService service = SemanticTokensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _SemanticProvider(
          const SemanticTokensLegend(tokenTypes: <String>['function']),
        ),
      );
      final _Harness harness = await _pumpEditor(
        tester,
        languageId: 'dart',
        semanticTokensService: service,
      );

      final SemanticTokensLegend? legend =
          harness.state.semanticRenderingLegendForTest;
      expect(legend, isNotNull);
      expect(legend!.tokenTypes, <String>['function']);
    });

    testWidgets('without any provider no driver (and no legend) exists', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpEditor(
        tester,
        semanticTokensService: SemanticTokensService(),
      );

      expect(harness.state.semanticRenderingLegendForTest, isNull);
    });

    testWidgets(
      'a language change re-runs the gate and attaches the driver',
      (WidgetTester tester) async {
        final SemanticTokensService service = SemanticTokensService();
        final _SemanticProvider provider = _SemanticProvider(
          const SemanticTokensLegend(tokenTypes: <String>['class']),
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        final _Harness harness = await _pumpEditor(
          tester,
          semanticTokensService: service,
        );
        expect(harness.state.semanticRenderingLegendForTest, isNull);

        harness.controller.languageId = 'dart';
        await tester.pump();

        final SemanticTokensLegend? legend =
            harness.state.semanticRenderingLegendForTest;
        expect(legend, isNotNull);
        expect(legend!.tokenTypes, <String>['class']);
      },
    );

    testWidgets(
      'setModel / a language change never swaps in a glob-excluded legend',
      (WidgetTester tester) async {
        final SemanticTokensService service = SemanticTokensService();
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: _SemanticProvider(
            const SemanticTokensLegend(tokenTypes: <String>['class']),
          ),
        );
        service.registry.register(
          selector: const LanguageSelector.filter(
            language: 'dart',
            globPattern: '**/other.dart',
          ),
          provider: _SemanticProvider(
            const SemanticTokensLegend(tokenTypes: <String>['parameter']),
          ),
        );
        final _Harness harness = await _pumpEditor(
          tester,
          semanticTokensService: service,
        );
        expect(
          harness.state.semanticRenderingLegendForTest?.tokenTypes,
          <String>['class'],
        );

        final Document replacement = Document.create('replacement');
        addTearDown(() {
          harness.controller.dispose();
          replacement.dispose();
        });
        harness.controller.setModel(replacement, languageId: 'dart');
        await tester.pump();

        final SemanticTokensLegend? legend =
            harness.state.semanticRenderingLegendForTest;
        expect(legend, isNotNull);
        expect(legend!.tokenTypes, <String>['class']);
        expect(legend.tokenTypes, isNot(contains('parameter')));
      },
    );
  });

  // -------------------------------------------------------------------------
  // `_ensureMarkerHoverCodeActions` (markerHoverParticipant.ts:340-349)
  // -------------------------------------------------------------------------

  group('marker-hover code-action gate', () {
    testWidgets(
      'asks a glob-only quick-fix registration that matches this document '
      '(the legacy language-id gate would never ask)',
      (WidgetTester tester) async {
        final MarkerService markers = MarkerService();
        addTearDown(markers.dispose);
        final _QuickFixProvider provider = _QuickFixProvider();
        final _CountingCodeActionService codeActions =
            _CountingCodeActionService();
        codeActions.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: provider,
        );
        final _Harness harness = await _pumpEditor(
          tester,
          text: 'abcdefghijklmnop',
          markers: markers,
          codeActionService: codeActions,
          lightbulb: false,
        );
        await _setMarkers(tester, harness.controller, markers);

        await _hoverColumn(tester, 5);

        expect(codeActions.provideCalls, 1);
        expect(provider.calls, 1);
        expect(_statusLabels(harness.state), contains('Quick Fix...'));
      },
    );

    testWidgets(
      'never asks a language-matching registration whose glob excludes this '
      'document (the legacy gate would ask)',
      (WidgetTester tester) async {
        final MarkerService markers = MarkerService();
        addTearDown(markers.dispose);
        final _QuickFixProvider provider = _QuickFixProvider();
        final _CountingCodeActionService codeActions =
            _CountingCodeActionService();
        codeActions.registry.register(
          selector: const LanguageSelector.filter(
            language: 'plaintext',
            globPattern: '**/other.dart',
          ),
          provider: provider,
        );
        final _Harness harness = await _pumpEditor(
          tester,
          text: 'abcdefghijklmnop',
          markers: markers,
          codeActionService: codeActions,
          lightbulb: false,
        );
        await _setMarkers(tester, harness.controller, markers);

        await _hoverColumn(tester, 5);

        // The candidate walk inside `provideCodeActions` would drop the
        // registration anyway; the pre-check must not even ask.
        expect(codeActions.provideCalls, 0);
        expect(provider.calls, 0);
        expect(_statusLabels(harness.state), isNot(contains('Quick Fix...')));
      },
    );

    testWidgets('a plain language-id registration answers with Quick Fix...', (
      WidgetTester tester,
    ) async {
      final MarkerService markers = MarkerService();
      addTearDown(markers.dispose);
      final _QuickFixProvider provider = _QuickFixProvider();
      final _CountingCodeActionService codeActions =
          _CountingCodeActionService();
      codeActions.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      final _Harness harness = await _pumpEditor(
        tester,
        text: 'abcdefghijklmnop',
        markers: markers,
        codeActionService: codeActions,
        lightbulb: false,
      );
      await _setMarkers(tester, harness.controller, markers);

      await _hoverColumn(tester, 5);

      expect(codeActions.provideCalls, 1);
      expect(provider.calls, 1);
      expect(_statusLabels(harness.state), contains('Quick Fix...'));
    });

    testWidgets('without a registration the hover never asks the service', (
      WidgetTester tester,
    ) async {
      final MarkerService markers = MarkerService();
      addTearDown(markers.dispose);
      final _CountingCodeActionService codeActions =
          _CountingCodeActionService();
      final _Harness harness = await _pumpEditor(
        tester,
        text: 'abcdefghijklmnop',
        markers: markers,
        codeActionService: codeActions,
        lightbulb: false,
      );
      await _setMarkers(tester, harness.controller, markers);

      await _hoverColumn(tester, 5);

      expect(harness.state.hoverMarkerPartsForTest, isNotEmpty);
      expect(codeActions.provideCalls, 0);
      expect(_statusLabels(harness.state), isNot(contains('Quick Fix...')));
    });

    testWidgets(
      'a language change re-runs the gate (plain registration: wrong '
      'language silent, right language asked)',
      (WidgetTester tester) async {
        final MarkerService markers = MarkerService();
        addTearDown(markers.dispose);
        final _QuickFixProvider provider = _QuickFixProvider();
        final _CountingCodeActionService codeActions =
            _CountingCodeActionService();
        codeActions.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        final _Harness harness = await _pumpEditor(
          tester,
          text: 'abcdefghijklmnop',
          markers: markers,
          codeActionService: codeActions,
          lightbulb: false,
        );
        await _setMarkers(tester, harness.controller, markers);

        await _hoverColumn(tester, 5);
        expect(codeActions.provideCalls, 0);

        await _leaveEditor(tester);
        harness.controller.languageId = 'dart';
        await tester.pump();
        await _hoverColumn(tester, 5);

        expect(codeActions.provideCalls, 1);
        expect(provider.calls, 1);
        expect(_statusLabels(harness.state), contains('Quick Fix...'));
      },
    );

    testWidgets(
      'a language change never opens the gate for a glob-excluded '
      'registration (the legacy gate would ask)',
      (WidgetTester tester) async {
        final MarkerService markers = MarkerService();
        addTearDown(markers.dispose);
        final _QuickFixProvider provider = _QuickFixProvider();
        final _CountingCodeActionService codeActions =
            _CountingCodeActionService();
        codeActions.registry.register(
          selector: const LanguageSelector.filter(
            language: 'dart',
            globPattern: '**/other.dart',
          ),
          provider: provider,
        );
        final _Harness harness = await _pumpEditor(
          tester,
          text: 'abcdefghijklmnop',
          markers: markers,
          codeActionService: codeActions,
          lightbulb: false,
        );
        await _setMarkers(tester, harness.controller, markers);

        await _hoverColumn(tester, 5);
        expect(codeActions.provideCalls, 0);

        await _leaveEditor(tester);
        harness.controller.languageId = 'dart';
        await tester.pump();
        await _hoverColumn(tester, 5);

        expect(codeActions.provideCalls, 0);
        expect(provider.calls, 0);
        expect(_statusLabels(harness.state), isNot(contains('Quick Fix...')));
      },
    );
  });
}
