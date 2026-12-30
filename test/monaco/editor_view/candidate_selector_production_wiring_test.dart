// Production wiring for the candidate-scored language-feature gates that
// live inside `SemiCodeEditor` (the port's counterparts of upstream's
// `XProvider.has(model)` early returns).
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/codelens/browser/codelensController.ts:149` —
//    `if (!this._languageFeaturesService.codeLensProvider.has(model)) return;`
//    before the `:164` provider walk and the 150ms debounced provide pass;
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts:189` —
//    `if (!model || !this._languageFeaturesService.inlayHintsProvider.has(model))
//    return;` inside `_update()`, after `_removeAllDecorations()`;
//  * `languageFeatureRegistry.ts:171-189` — `has(model)` scores
//    `new MatchCandidate(model.uri, model.getLanguageId(), …)` with
//    `shouldSynchronizeModel(model)`.
//
// The port's `Document` has no URI of its own, so the candidate URI is the
// host's `MonacoEditorController.documentUri`. Before the wave179 hunk these
// gates used `registry.hasProvidersFor(languageId)`, which cannot see a glob /
// relative-pattern / `scheme` filter: a glob-scoped registration was reported
// as "no provider" when it *did* match, and as "a provider" when it did not.
//
// The two tests below are RED until the `semi_code_editor.dart` hunks they
// name are applied (that file is delivered as a separate diff, never as part
// of this wave's `git diff`).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

const String _matchingUri = 'file:///work/lib/main.dart';
const String _foreignUri = 'file:///work/lib/other.txt';

Widget _host(Widget child, {double width = 520, double height = 240}) =>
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

MonacoEditorController _controller({required String documentUri}) =>
    MonacoEditorController(
      text: 'a\nb\nc\nd',
      languageId: 'dart',
      documentUri: documentUri,
      options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
    );

MonacoCodeLens _lens(int line) => MonacoCodeLens(
  range: Range(line, 1, line, 2),
  command: MonacoCommand(id: 'run', title: 'Run'),
);

class _LensProvider implements CodeLensProvider {
  int calls = 0;

  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return <MonacoCodeLens>[_lens(1)];
  }
}

class _GlobHintProvider implements InlayHintProvider {
  int calls = 0;

  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    calls++;
    return <MonacoInlayHint>[
      const MonacoInlayHint(position: Position(1, 1), label: ': int'),
    ];
  }
}

void main() {
  /// `codelensController.ts:149` — the gate must answer with the *candidate*:
  /// a glob registration that matches this document runs the provider pass, one
  /// that does not must not.
  ///
  /// RED without the `semi_code_editor.dart` `_scheduleCodeLenses` hunk:
  /// `hasProvidersFor('dart')` answers `false` for a glob-only selector, so the
  /// provider is never asked and no view zone is rendered.
  testWidgets('a glob-scoped code-lens provider matching the document runs the '
      'provider pass', (WidgetTester tester) async {
    final MonacoEditorController controller = _controller(
      documentUri: _matchingUri,
    );
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    final _LensProvider glob = _LensProvider();
    service.registry.register(
      selector: const LanguageSelector.globPattern('**/main.dart'),
      provider: glob,
    );

    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, codeLensService: service)),
    );
    // `_scheduleCodeLenses` debounces 150ms before querying providers.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    expect(glob.calls, 1, reason: 'codelensController.ts:149 let it through');
    expect(
      find.byKey(const ValueKey<String>('viewZone:codeLens:1')),
      findsOneWidget,
    );
  });

  /// `codelensController.ts:149` — a glob registration that does *not* match
  /// this document must take the no-provider branch (no provide pass), exactly
  /// like upstream's `has(model)` returning false.
  ///
  /// RED without the `semi_code_editor.dart` `_scheduleCodeLenses` hunk:
  /// `hasProvidersFor('dart')` answers `false` for a glob-only selector in
  /// *both* cases, so this assertion passes for the wrong reason on the
  /// baseline and the matching case above is what pins the hunk down.
  testWidgets(
    'a glob-scoped code-lens provider that does not match the document is '
    'never asked',
    (WidgetTester tester) async {
      final MonacoEditorController controller = _controller(
        documentUri: _foreignUri,
      );
      addTearDown(controller.dispose);
      final CodeLensService service = CodeLensService();
      final _LensProvider glob = _LensProvider();
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: glob,
      );

      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, codeLensService: service)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      expect(glob.calls, 0);
      expect(
        find.byKey(const ValueKey<String>('viewZone:codeLens:1')),
        findsNothing,
      );
    },
  );

  /// `inlayHintsController.ts:189` — `_update()` returns before creating the
  /// session (and therefore before `_inlayLayer` exists) when no registration
  /// scores for the model.
  ///
  /// RED without the `semi_code_editor.dart` `_refreshInlayHints` hunk: the
  /// pass runs anyway and builds the injection layer for a provider that does
  /// not match the document.
  testWidgets(
    'a glob-scoped inlay provider that does not match the document never '
    'builds the injection layer',
    (WidgetTester tester) async {
      final MonacoEditorController controller = _controller(
        documentUri: _foreignUri,
      );
      addTearDown(controller.dispose);
      final InlayHintService service = InlayHintService();
      final _GlobHintProvider glob = _GlobHintProvider();
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: glob,
      );

      await tester.pumpWidget(
        _host(
          SemiCodeEditor(controller: controller, inlayHintService: service),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
        find.byType(SemiCodeEditor),
      );
      expect(
        glob.calls,
        0,
        reason: 'inlayHintsController.ts:189 gated the pass',
      );
      expect(state.inlayLayerForTest, isNull);
    },
  );
}
