// Cross-check for the half of MON-F-51's `open_issues[0]` that has been
// closed:
//
//   "在 SemiCodeEditor 接线 sectionHeaders（含 debounce/选项变化），
//    补 folding.markers 建模后再提升。"
//
// `SemiCodeEditor` now detects the minimap section headers itself and hands
// them to `EditorMinimap`; an `editor.minimap` option change, a document change
// and a language change are all reflected on the next frame. Upstream
// (`contrib/sectionHeaders/browser/sectionHeaders.ts`) recomputes from
// `onDidChangeConfiguration` / `onModelChanged` / `onLanguageChanged`; it only
// *debounces* because the detection runs on a background worker, which the port
// does not have (it computes synchronously and caches per model version).
//
// The `folding.markers` modelling half is still open and is deliberately NOT
// asserted here: `LanguageConfiguration` has no folding field yet, so region
// marker patterns come from `_regionMarkerPatterns`
// (`lib/src/monaco/editor_view/section_headers.dart:167-180`).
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
  await tester.pump();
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
    await tester.pump();
    expect(_texts(tester), <String>['Alpha']);

    controller.options = _minimapOptions(<String, Object?>{
      'showRegionSectionHeaders': false,
    });
    await tester.pump();
    expect(_texts(tester), <String>['Marked']);

    controller.options = _minimapOptions(<String, Object?>{
      'showRegionSectionHeaders': false,
      'showMarkSectionHeaders': false,
    });
    await tester.pump();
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
    await tester.pump();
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
    await tester.pump();
    expect(_minimap(tester).sectionHeaders, isEmpty);

    controller.languageId = 'javascript';
    await tester.pump();
    expect(_texts(tester), <String>['Section']);
  });
}
