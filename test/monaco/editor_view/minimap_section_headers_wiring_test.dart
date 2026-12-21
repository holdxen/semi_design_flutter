// Minimap section headers wired into `SemiCodeEditor`.
//
// Derived from upstream:
//   * `contrib/sectionHeaders/browser/sectionHeaders.ts` — `SectionHeaderDetector`
//     builds `FindSectionHeaderOptions` from `editor.minimap`
//     (`showRegionSectionHeaders`, `showMarkSectionHeaders`,
//     `markSectionHeaderRegex`) plus the language configuration, recomputes when
//     the model / language / language configuration / options change, and drops
//     mark headers that are not inside a comment token;
//   * `common/config/editorOptions.ts` — `EditorMinimap` clamps
//     `sectionHeaderFontSize` to 4..32 and `sectionHeaderLetterSpacing` to 0..5;
//   * `viewParts/minimap/minimap.ts` — `MinimapOptions.sectionHeaderFontSize` /
//     `sectionHeaderLetterSpacing` are what `_renderSectionLabel` paints with.
//
// The finder (`section_headers.dart`) and the painter (`editor_minimap.dart`)
// were implemented before this wiring; these tests prove `SemiCodeEditor` now
// computes the headers from the editor options and hands them to the minimap.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/section_headers.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _minimapKey = ValueKey<String>('monaco-minimap');

/// A document with one region marker and one mark header.
const String _regionAndMark =
    'void main() {\n'
    '  // #region Alpha\n'
    '  print(1);\n'
    '  // #endregion Alpha\n'
    '  // MARK: - Marked\n'
    '  print(2);\n'
    '}\n';

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  String text = _regionAndMark,
  String languageId = 'javascript',
  MonacoEditorOptions? options,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    options: options,
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    featureHost(SemiCodeEditor(controller: controller, focusNode: focus)),
  );
  // `SectionHeaderDetector`'s constructor ends with `schedule(0)`
  // (`sectionHeaders.ts:96`); a zero-duration timer only runs once the fake
  // clock advances (one event-loop turn), so pump 1 ms past it.
  await tester.pump(const Duration(milliseconds: 1));
  return controller;
}

EditorMinimap _minimap(WidgetTester tester) =>
    tester.widget<EditorMinimap>(find.byType(EditorMinimap));

MinimapPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byKey(_minimapKey)).painter!
        as MinimapPainter;

List<String> _texts(WidgetTester tester) =>
    _minimap(tester).sectionHeaders
        .map((SectionHeader header) => header.text)
        .toList();

/// Builds the options a host uses to override nested `editor.minimap` values.
MonacoEditorOptions _minimapOptions(Map<String, Object?> minimap) =>
    MonacoEditorOptions(extraOptions: <String, Object?>{'minimap': minimap});

void main() {
  testWidgets('region and mark headers reach the minimap and its painter', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);

    final List<SectionHeader> headers = _minimap(tester).sectionHeaders;
    expect(
      headers.map((SectionHeader header) => header.text).toList(),
      <String>['Alpha', 'Marked'],
      reason: 'the region marker line and the MARK: line both become headers',
    );
    expect(headers, hasLength(2), reason: '#endregion is not a region marker');
    // `SectionHeaderOccurrence` in `sectionHeaders.ts`: region headers never
    // require a comment token, mark headers do (`shouldBeInComments: true`).
    expect(headers[0].shouldBeInComments, isFalse);
    expect(headers[0].hasSeparatorLine, isFalse);
    expect(headers[1].range.startLineNumber, 5);
    expect(headers[1].shouldBeInComments, isTrue);
    expect(
      headers[1].hasSeparatorLine,
      isTrue,
      reason: 'the `separator` group captured `-` for the underline style',
    );

    // The painter the widget actually paints with must get the same labels.
    expect(_painter(tester).sectionHeaders, headers);
    expect(_texts(tester), <String>['Alpha', 'Marked']);
  });

  testWidgets('editor.minimap options disable the header kinds', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(tester);
    expect(_texts(tester), <String>['Alpha', 'Marked']);

    // `showMarkSectionHeaders: false`: the detector no longer finds MARK headers.
    controller.options = _minimapOptions(<String, Object?>{
      'showMarkSectionHeaders': false,
    });
    // `onDidChangeConfiguration` clears the decorations and schedules(0)
    // (`sectionHeaders.ts:65-80`).
    await tester.pump(const Duration(milliseconds: 1));
    expect(_texts(tester), <String>[
      'Alpha',
    ], reason: 'region headers are independent of the mark option');

    // `showRegionSectionHeaders: false` leaves only the mark header.
    controller.options = _minimapOptions(<String, Object?>{
      'showRegionSectionHeaders': false,
    });
    await tester.pump(const Duration(milliseconds: 1));
    expect(_texts(tester), <String>['Marked']);

    // Both off: `findSectionHeaders` returns early and nothing is painted.
    controller.options = _minimapOptions(<String, Object?>{
      'showRegionSectionHeaders': false,
      'showMarkSectionHeaders': false,
    });
    await tester.pump(const Duration(milliseconds: 1));
    expect(_minimap(tester).sectionHeaders, isEmpty);
    expect(_painter(tester).sectionHeaders, isEmpty);
  });

  testWidgets('a custom markSectionHeaderRegex replaces the MARK finder', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      text:
          '// TODO: Custom\n'
          '// MARK: - Default\n',
      options: _minimapOptions(<String, Object?>{
        'markSectionHeaderRegex': r'TODO:\s*(?<separator>-?)\s*(?<label>.*)$',
      }),
    );

    expect(_texts(tester), <String>[
      'Custom',
    ], reason: 'the default `MARK:` pattern must not be applied any more');
    expect(_minimap(tester).sectionHeaders.single.hasSeparatorLine, isFalse);
  });

  testWidgets('an empty markSectionHeaderRegex disables mark headers', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      text: '// #region Alpha\n// MARK: - Marked\n',
      options: _minimapOptions(<String, Object?>{'markSectionHeaderRegex': ''}),
    );

    expect(_texts(tester), <String>[
      'Alpha',
    ], reason: 'upstream treats an empty pattern as "no mark headers"');
  });

  testWidgets('a separator-only header is kept for the underline', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: '// MARK: -\n');

    final List<SectionHeader> headers = _minimap(tester).sectionHeaders;
    expect(headers, hasLength(1));
    // `getHeaderText` trims the dashes: text empty, separator line present.
    expect(headers.single.text, isEmpty);
    expect(headers.single.hasSeparatorLine, isTrue);
  });

  testWidgets('the block comment closer is stripped from the label', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: '/* MARK: Block */\n// MARK: - Second\n');

    expect(_texts(tester), <String>[
      'Block',
      'Second',
    ], reason: '`stripBlockCommentEnd` removes the `*/` comment syntax');
    expect(_minimap(tester).sectionHeaders[0].hasSeparatorLine, isFalse);
    expect(_minimap(tester).sectionHeaders[1].hasSeparatorLine, isTrue);
  });

  testWidgets('only mark headers inside comments survive tokenization', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      text: "const s = 'MARK: in string';\n// MARK: in comment\n",
    );

    expect(
      _texts(tester),
      <String>['in comment'],
      reason:
          '`updateDecorations` drops the match inside the string token; the '
          'line comment match stays',
    );
  });

  testWidgets('font size and letter spacing are read, clamped and painted', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(tester);
    EditorMinimap minimap = _minimap(tester);
    expect(minimap.sectionHeaderFontSize, kMinimapSectionHeaderFontSize);
    expect(
      minimap.sectionHeaderLetterSpacing,
      kMinimapSectionHeaderLetterSpacing,
    );

    controller.options = _minimapOptions(<String, Object?>{
      'sectionHeaderFontSize': 13,
      'sectionHeaderLetterSpacing': 2.5,
    });
    await tester.pump(const Duration(milliseconds: 1));
    minimap = _minimap(tester);
    expect(minimap.sectionHeaderFontSize, 13);
    expect(minimap.sectionHeaderLetterSpacing, 2.5);
    expect(_painter(tester).sectionHeaderFontSize, 13);
    expect(_painter(tester).sectionHeaderLetterSpacing, 2.5);

    // `EditorMinimap`'s option validator clamps font size to 4..32 and letter
    // spacing to 0..5.
    controller.options = _minimapOptions(<String, Object?>{
      'sectionHeaderFontSize': 100,
      'sectionHeaderLetterSpacing': 9,
    });
    await tester.pump(const Duration(milliseconds: 1));
    expect(_minimap(tester).sectionHeaderFontSize, 32);
    expect(_minimap(tester).sectionHeaderLetterSpacing, 5);

    controller.options = _minimapOptions(<String, Object?>{
      'sectionHeaderFontSize': 1,
      'sectionHeaderLetterSpacing': -2,
    });
    await tester.pump(const Duration(milliseconds: 1));
    expect(_minimap(tester).sectionHeaderFontSize, 4);
    expect(_minimap(tester).sectionHeaderLetterSpacing, 0);
  });

  testWidgets('document changes recompute the headers', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: '// MARK: One\n',
    );
    expect(_texts(tester), <String>['One']);

    controller.value = '// MARK: One\n// MARK: Two\n';
    // `onDidChangeModelContent` calls `schedule()` with the scheduler's
    // 250 ms timeout (`sectionHeaders.ts:82-84, 92-94`). The previous
    // headers stay visible until that run applies the new result.
    await tester.pump();
    expect(_texts(tester), <String>['One']);
    await tester.pump(const Duration(milliseconds: 249));
    expect(_texts(tester), <String>['One']);
    await tester.pump(const Duration(milliseconds: 1));
    expect(_texts(tester), <String>[
      'One',
      'Two',
    ], reason: 'the debounced run sees the new model version');
    expect(_painter(tester).sectionHeaders, _minimap(tester).sectionHeaders);

    controller.value = 'no headers here\n';
    await tester.pump(const Duration(milliseconds: 250));
    expect(_texts(tester), isEmpty);
    expect(_painter(tester).sectionHeaders, isEmpty);
  });

  testWidgets('a language without comments or markers has no headers', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: '// MARK: Nope\n', languageId: 'plaintext');

    expect(
      _minimap(tester).sectionHeaders,
      isEmpty,
      reason: '`SectionHeaderDetector.createOptions` returns undefined for it',
    );
  });
}
