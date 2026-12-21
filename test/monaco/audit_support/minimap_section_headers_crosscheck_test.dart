// Cross-check for MON-F-51's `open_issues[0]`:
//
//   "在 SemiCodeEditor 接线 sectionHeaders（含 debounce/选项变化），
//    补 folding.markers 建模后再提升。"
//
// `SemiCodeEditor` now detects the minimap section headers itself and hands
// them to `EditorMinimap`. Wave111 modelled `SectionHeaderDetector`'s
// `RunOnceScheduler` (`contrib/sectionHeaders/browser/sectionHeaders.ts:25,
// 41-96`):
//
//   * content change (`onDidChangeModelContent`) -> `schedule()` = 250 ms,
//     cancelling any pending run; the previous headers stay visible until it
//     fires;
//   * model / language / language-configuration / `editor.minimap` change ->
//     stop pending work and `schedule(0)` (a minimap change also clears the
//     previous decorations immediately via `updateDecorations([])`);
//   * `onDidChangeModelTokens` -> `schedule(1000)` only if nothing is already
//     scheduled;
//   * the constructor ends with `schedule(0)`, and dispose stops the scheduler;
//   * `findSectionHeaders` returns early for `model.isTooLargeForSyncing()`
//     (50 MB, `textModel.ts:188,368`).
//
// A zero-duration timer only runs once the fake clock advances, so the tests
// pump 1 ms for `schedule(0)` runs and 250 ms for content debounces (the
// scheduler/too-large/token-timing cases live in
// `test/monaco/editor_view/section_headers_scheduler_test.dart`).
//
// Region markers resolve from `LanguageConfiguration.foldingRules.markers.start`
// (`foldingRules` is modelled now) and fall back to `_regionMarkerPatterns` for
// languages whose configuration does not declare markers.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/section_headers.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

import '../editor_view/upstream_feature_support.dart';

const ValueKey<String> _minimapKey = ValueKey<String>('monaco-minimap');

EditorMinimap _minimap(WidgetTester tester) =>
    tester.widget<EditorMinimap>(find.byType(EditorMinimap));

MinimapPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byKey(_minimapKey)).painter! as MinimapPainter;

List<String> _texts(WidgetTester tester) => _minimap(tester)
    .sectionHeaders
    .map((SectionHeader header) => header.text)
    .toList();

MonacoEditorOptions _minimapOptions(Map<String, Object?> minimap) =>
    MonacoEditorOptions(extraOptions: <String, Object?>{'minimap': minimap});

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  String text = '// #region Alpha\nprint(1);\n// MARK: - Marked\n',
  String languageId = 'javascript',
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    featureHost(SemiCodeEditor(controller: controller, focusNode: focus)),
  );
  // Initial `schedule(0)` (`sectionHeaders.ts:96`).
  await tester.pump(const Duration(milliseconds: 1));
  return controller;
}

void main() {
  testWidgets('MON-F-51 SemiCodeEditor feeds detected headers to the minimap', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);

    expect(find.byKey(_minimapKey), findsOneWidget);
    expect(_texts(tester), <String>['Alpha', 'Marked']);
    // The painter the widget actually paints with receives the same list.
    expect(_painter(tester).sectionHeaders, _minimap(tester).sectionHeaders);
  });

  testWidgets('MON-F-51 an editor.minimap option change is reflected', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(tester);
    expect(_texts(tester), <String>['Alpha', 'Marked']);

    controller.options = _minimapOptions(<String, Object?>{
      'showMarkSectionHeaders': false,
    });
    // `onDidChangeConfiguration` -> `updateDecorations([])` + `stop()` +
    // `schedule(0)` (`sectionHeaders.ts:65-80`).
    await tester.pump(const Duration(milliseconds: 1));
    expect(_texts(tester), <String>['Alpha']);

    controller.options = _minimapOptions(<String, Object?>{
      'showRegionSectionHeaders': false,
    });
    await tester.pump(const Duration(milliseconds: 1));
    expect(_texts(tester), <String>['Marked']);

    controller.options = _minimapOptions(<String, Object?>{
      'showRegionSectionHeaders': false,
      'showMarkSectionHeaders': false,
    });
    await tester.pump(const Duration(milliseconds: 1));
    expect(_minimap(tester).sectionHeaders, isEmpty);
  });

  testWidgets('MON-F-51 a document change recomputes the headers', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: '// MARK: One\n',
    );
    expect(_texts(tester), <String>['One']);

    controller.value = '// MARK: One\n// MARK: Two\n';
    // `onDidChangeModelContent` -> `schedule()` (250 ms); the old headers stay
    // visible while the debounce is pending.
    await tester.pump();
    expect(_texts(tester), <String>['One']);
    await tester.pump(const Duration(milliseconds: 250));
    expect(_texts(tester), <String>['One', 'Two']);
  });

  testWidgets('MON-F-51 a language change recomputes the headers', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: '// MARK: Section\n',
    );
    expect(_texts(tester), <String>['Section']);

    // `plaintext` has neither comments nor folding markers, so
    // `SectionHeaderDetector.createOptions` yields no options at all.
    controller.languageId = 'plaintext';
    // `onDidChangeModelLanguage` -> `stop()` + `schedule(0)`
    // (`sectionHeaders.ts:48-53`).
    await tester.pump(const Duration(milliseconds: 1));
    expect(_minimap(tester).sectionHeaders, isEmpty);

    controller.languageId = 'javascript';
    await tester.pump(const Duration(milliseconds: 1));
    expect(_texts(tester), <String>['Section']);
  });
}
