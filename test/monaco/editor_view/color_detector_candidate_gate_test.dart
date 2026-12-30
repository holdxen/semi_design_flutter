// Production-wiring proof for the color-detector gate that `SemiCodeEditor`
// runs before it debounces a color compute — MON-F-52 residual.
//
// Upstream `ColorDetector.updateColors`
// (`src/vs/editor/contrib/colorPicker/browser/colorDetector.ts:126-145`):
//
//     const model = this._editor.getModel();
//     if (!model || !this._languageFeaturesService.colorProvider.has(model)) {
//         return;
//     }
//     ... subscribe to onDidChangeModelContent ...
//     this.beginCompute();
//
// `LanguageFeatureRegistry.has(model)` is `all(model).length > 0`
// (`languageFeatureRegistry.ts:92-94`) and `all` scores the model candidate
// (`:104-120` → `_updateScores`, `:171-203`), so the gate is candidate-aware:
// a `{scheme}` / `glob` registration the language-id-only `hasProvidersFor`
// cannot see still opens it.
//
// The matching provider walk is `_findColorData`'s
// `colorProviderRegistry.ordered(model)` (`color.ts:80`), which the port now
// reaches through `DocumentColorService.provideColors`.
//
// RED without the `semi_code_editor.dart` hunk: unregistering the last color
// provider no longer clears the decorators synchronously — the port schedules
// the 100 ms debounce instead, so a single frame later the swatch is still on
// screen.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

ValueKey<String> _swatchKey(int index) =>
    ValueKey<String>('monaco-color-swatch-$index');

class _ColorProvider implements DocumentColorProvider {
  _ColorProvider(this.colors);

  final List<MonacoColorInformation> colors;

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => colors;
}

List<MonacoColorInformation> get _oneColor => <MonacoColorInformation>[
  MonacoColorInformation(
    range: Range(1, 1, 1, 8),
    color: const MonacoColor(0xFFFF0000),
  ),
];

Widget _host(Widget child) => MaterialApp(
  home: Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 540, height: 460, child: child),
      ),
    ),
  ),
);

Future<void> _pumpColors(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump();
}

Future<
  ({
    MonacoEditorController controller,
    DocumentColorService service,
    FocusNode focus,
    MonacoDisposable? providerRegistration,
  })
>
_pumpEditor(
  WidgetTester tester, {
  required String languageId,
  String? documentUri,
  required LanguageSelector selector,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: '#ff0000',
    languageId: languageId,
    documentUri: documentUri,
  );
  final DocumentColorService service = DocumentColorService();
  final MonacoDisposable providerRegistration = service.registry.register(
    selector: selector,
    provider: _ColorProvider(_oneColor),
  );
  addTearDown(providerRegistration);
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        documentColorService: service,
        focusNode: focus,
      ),
    ),
  );
  await _pumpColors(tester);
  focus.requestFocus();
  await tester.pump();
  return (
    controller: controller,
    service: service,
    focus: focus,
    providerRegistration: providerRegistration,
  );
}

void main() {
  testWidgets(
    'a scheme-scoped color provider renders decorators through the widget',
    (WidgetTester tester) async {
      // The language-id-only `providersFor('dart')` cannot see a filter with
      // no `language`, so without the candidate walk in
      // `DocumentColorService.provideColors` (upstream `color.ts:80`
      // `colorProviderRegistry.ordered(model)`) no decorator is ever painted.
      await _pumpEditor(
        tester,
        languageId: 'dart',
        documentUri: 'file:///work/main.dart',
        selector: const LanguageSelector.filter(scheme: 'file'),
      );
      expect(
        find.byKey(_swatchKey(0)),
        findsOneWidget,
        reason:
            'a `{scheme: "file"}` registration scores 10 against the '
            'controller documentUri (languageSelector.ts:78-86) and must '
            'reach `ordered(model)`',
      );
    },
  );

  testWidgets(
    'unregistering the last color provider clears decorators synchronously',
    (WidgetTester tester) async {
      // `colorDetector.ts:136`: without a color provider for the model
      // `updateColors()` returns before it subscribes to content changes or
      // starts a compute, so the gate must be evaluated on the registry's
      // `onDidChange` notification too — here it clears the stale decorators
      // instead of scheduling the 100 ms debounce.
      final ({
        MonacoEditorController controller,
        DocumentColorService service,
        FocusNode focus,
        MonacoDisposable? providerRegistration,
      })
      editor = await _pumpEditor(
        tester,
        languageId: 'dart',
        documentUri: 'file:///work/main.dart',
        selector: const LanguageSelector.filter(scheme: 'file'),
      );
      expect(find.byKey(_swatchKey(0)), findsOneWidget);

      editor.providerRegistration!();
      // Only a frame: no 100 ms debounce may elapse.
      await tester.pump();
      expect(
        find.byKey(_swatchKey(0)),
        findsNothing,
        reason:
            'the `colorProvider.has(model)` gate short-circuits the debounce; '
            'without it `_scheduleDocumentColors` arms a 100 ms timer and the '
            'swatch survives this frame',
      );
    },
  );

  testWidgets(
    'a scheme mismatch never paints decorators',
    (WidgetTester tester) async {
      // Complementary exclusion: the same registration must not open the gate
      // for a document on another scheme, so `has(model)` stays false.
      await _pumpEditor(
        tester,
        languageId: 'dart',
        documentUri: 'untitled:Untitled-1',
        selector: const LanguageSelector.filter(scheme: 'file'),
      );
      expect(find.byKey(_swatchKey(0)), findsNothing);
    },
  );
}
