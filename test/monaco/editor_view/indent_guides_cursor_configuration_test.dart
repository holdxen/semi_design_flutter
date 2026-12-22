// Upstream-derived tests for the indent-guide renderer reading the
// controller's cached `CursorConfiguration` (wave130, MON-F-51).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/browser/viewParts/indentGuides/indentGuides.ts:160-232`
//     — `IndentGuidesOverlay.getGuidesByLine`: the guide *columns* come from
//     `model.getOptions().indentSize` (`:200`: `const { indentSize } =
//     viewModel.model.getOptions()`; `:213`: `(indentLvl - 1) * indentSize + 1`);
//     `:190-196` computes the active scope with `getActiveIndentGuide`;
//     `:103-105` returns `true` on `onLanguageConfigurationChanged`.
//   * `src/vs/editor/common/model/guidesTextModelPart.ts:34-39,41-302,471-589`
//     — `getLinesIndentGuides` / `getActiveIndentGuide`: raw indentation is
//     `computeIndentLevel(line, model.getOptions().tabSize)` while the guide
//     *count* uses `model.getOptions().indentSize` (`:516,575,581,584`); the
//     level of a whitespace-only line depends on the language configuration's
//     `foldingRules.offSide` (`:55-56,489,579`).
//   * `src/vs/editor/test/common/model/textModelWithTokens.test.ts:716-960`
//     — `TextModel.getLineIndentGuide`: `assertIndentGuides(..., indentSize)`
//     calls `model.updateOptions({ indentSize })` with the default
//     `tabSize: 4`; e.g. the "two levels" case (`indentSize: 2`) puts guides
//     at columns 1 and 3 for a 4-space line.
//   * `src/vs/editor/common/viewModel/viewModelImpl.ts:528-536,803-810` —
//     recreation on `onDidChangeLanguageConfiguration` / language switch and
//     the view-model guide accessors; `:313-316` on option changes.
//   * `src/vs/editor/common/viewModel/viewModelLines.ts:463-472,707-714` —
//     the view-model wrappers delegate to `model.guides`.
//
// Two upstream facts the wiring must not invent:
//   * `LanguageConfiguration` has no `tabSize` field. A language configuration
//     only reaches the guides through `foldingRules.offSide`; per-model
//     `tabSize` / `indentSize` are model options mirrored by
//     `CursorConfiguration`.
//   * `insertSpaces` and `autoIndent` are *not* guide inputs: neither
//     `IndentGuidesOverlay` nor `guidesTextModelPart` reads them. Their only
//     effect is on indentation edits; the tests below pin that toggling them
//     leaves the guide columns unchanged.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/indent_guides_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';

import 'upstream_feature_support.dart';

// ---------------------------------------------------------------------------
// Recording canvas / layer helpers
// ---------------------------------------------------------------------------

class _RecordedLine {
  const _RecordedLine(this.p1, this.p2, this.paint);

  final Offset p1;
  final Offset p2;
  final Paint paint;
}

/// Records each `Canvas.drawLine` the indent-guides layer paints.
class _GuideCanvas implements Canvas {
  final List<_RecordedLine> lines = <_RecordedLine>[];

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    lines.add(_RecordedLine(p1, p2, paint));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

EditorLayerGeometry _geometry() => EditorLayerGeometry(
  viewport: const Size(400, 200),
  scrollTop: 0,
  scrollLeft: 0,
  lineHeight: 20,
  charWidth: 8,
  contentLeft: 50,
  paddingTop: 0,
  firstVisibleLine: 1,
  lastVisibleLine: 10,
);

EditorLayerContext _context(
  Canvas canvas,
  Document doc, {
  Range? selection,
  ViewModel? viewModel,
}) => EditorLayerContext(
  canvas: canvas,
  document: doc,
  geometry: _geometry(),
  selection: selection ?? Range(1, 1, 1, 1),
  selections: <Range>[selection ?? Range(1, 1, 1, 1)],
  focused: true,
  viewModel: viewModel,
);

EditorLayerStackView _underlayStack(WidgetTester tester) =>
    tester.widget<EditorLayerStackView>(
      find.byKey(const ValueKey<String>('editor-underlays')),
    );

/// Paints the mounted editor's real indent-guides layer into a recording
/// canvas and returns its horizontal guide positions grouped by model line.
Map<int, List<double>> _guideXsByRow(WidgetTester tester) {
  final EditorLayerStackView stack = _underlayStack(tester);
  final EditorIndentGuidesLayer layer = stack.layers
      .whereType<EditorIndentGuidesLayer>()
      .single;
  final _GuideCanvas canvas = _GuideCanvas();
  layer.paint(
    EditorLayerContext(
      canvas: canvas,
      document: stack.document,
      geometry: stack.geometry,
      selection: stack.selection,
      selections: stack.selections,
      caretPositions: stack.caretPositions,
      focused: stack.focused,
      viewModel: stack.viewModel,
    ),
  );

  final EditorLayerGeometry g = stack.geometry;
  final int lineCount = stack.document.getLineCount();
  double? rowTop(int row) => g.lineTop(row);

  final Map<int, List<double>> byRow = <int, List<double>>{};
  for (final _RecordedLine line in canvas.lines) {
    int row = 0;
    for (int candidate = 1; candidate <= lineCount; candidate++) {
      final double? top = rowTop(candidate);
      if (top != null && (line.p1.dy - top).abs() < 1e-6) {
        row = candidate;
        break;
      }
    }
    if (row == 0) continue;
    (byRow[row] ??= <double>[]).add(line.p1.dx);
  }
  for (final List<double> xs in byRow.values) {
    xs.sort();
  }
  return byRow;
}

/// The horizontal positions the layer should draw for [columns] on [row].
List<double> _expectedXs(WidgetTester tester, int row, List<int> columns) {
  final EditorLayerGeometry g = _underlayStack(tester).geometry;
  final List<double> xs = <double>[
    for (final int column in columns)
      // `EditorIndentGuidesLayer.paint` draws the 1-logical-pixel line at
      // `x + lineWidth / 2`.
      g.columnLeft(column, lineNumber: row) + 0.5,
  ];
  xs.sort();
  return xs;
}

/// Upstream `guidesTextModelPart.ts:55-56`: `Boolean(foldingRules && foldingRules.offSide)`.
bool _offSide(MonacoEditorController controller) =>
    controller.cursorConfiguration.foldingRules?.offSide ?? false;

Future<void> _mount(WidgetTester tester, SemiCodeEditor editor) async {
  await tester.pumpWidget(featureHost(editor));
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

/// A language-configuration service whose `onDidChange` stream the test drives,
/// including the null / empty-language-id *global* events only the service
/// layer can emit (`LanguageConfigurationServiceChangeEvent.affects`).
/// Same pattern as `test/monaco/controller/cursor_configuration_test.dart`.
class _EmittingService extends LanguageConfigurationService {
  _EmittingService();

  final List<void Function(LanguageConfigurationServiceChangeEvent)>
  _listeners = <void Function(LanguageConfigurationServiceChangeEvent)>[];
  LanguageConfiguration configuration = const LanguageConfiguration();

  @override
  MonacoDisposable onDidChange(
    void Function(LanguageConfigurationServiceChangeEvent event) listener,
  ) {
    _listeners.add(listener);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _listeners.remove(listener);
    };
  }

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      ResolvedLanguageConfiguration(languageId, configuration);

  void emit(LanguageConfigurationServiceChangeEvent event) {
    for (final void Function(LanguageConfigurationServiceChangeEvent) listener
        in List<void Function(LanguageConfigurationServiceChangeEvent)>.of(
          _listeners,
        )) {
      listener(event);
    }
  }

  @override
  void dispose() {
    super.dispose();
    _listeners.clear();
  }
}

const LanguageConfiguration _plainConfiguration = LanguageConfiguration();

const LanguageConfiguration _offSideConfiguration = LanguageConfiguration(
  foldingRules: FoldingRules(offSide: true),
);

void main() {
  tearDown(() {
    // The layer-level hook is the bare-view/test seam; never let one test's
    // override leak into the next.
    indentGuideRowsForContext = null;
  });

  group('computeSimpleIndentGuides input semantics', () {
    test('upstream "two levels": indentSize 2 with the default tabSize 4', () {
      // `textModelWithTokens.test.ts` "getLineIndentGuide two levels":
      // `assertIndentGuides([...], 2)` updates only `indentSize`; the model's
      // `tabSize` remains 4. Guide counts therefore come from `indentSize`
      // (2-space lines get one guide, 4-space lines get two at columns 1, 3).
      final Document doc = Document.create('A\n  A\n    A\n    A');
      final List<IndentGuideRow> rows = computeSimpleIndentGuides(
        _context(_GuideCanvas(), doc),
        tabSize: 4,
        indentSize: 2,
      );
      final Map<int, List<int>> levels = <int, List<int>>{
        for (final IndentGuideRow row in rows) row.lineNumber: row.levels,
      };
      expect(levels.containsKey(1), isFalse, reason: 'no indent -> no guides');
      expect(levels[2], <int>[1]);
      expect(levels[3], <int>[1, 3]);
      expect(levels[4], <int>[1, 3]);
    });

    test('raw indent uses tabSize while the guide count and columns use '
        'indentSize', () {
      // Tab stops expand with `tabSize` (`computeIndentLevel`); with
      // `indentSize: 2` the same 4-column tab needs 2 guides at columns 1, 3.
      final Document doc = Document.create('\tindent1\n\t\tindent2');
      final List<IndentGuideRow> rows = computeSimpleIndentGuides(
        _context(_GuideCanvas(), doc),
        tabSize: 4,
        indentSize: 2,
      );
      final Map<int, List<int>> levels = <int, List<int>>{
        for (final IndentGuideRow row in rows) row.lineNumber: row.levels,
      };
      expect(levels[1], <int>[1, 3]);
      expect(levels[2], <int>[1, 3, 5, 7]);

      // Same document with the port's previous single tabSize behaviour:
      // indentSize defaults to tabSize (4), so a tab is exactly one guide.
      final List<IndentGuideRow> defaultWidth = computeSimpleIndentGuides(
        _context(_GuideCanvas(), doc),
        tabSize: 4,
      );
      expect(
        defaultWidth.firstWhere((IndentGuideRow r) => r.lineNumber == 1).levels,
        <int>[1],
      );
    });

    test('whitespace-only line between a deeper block above and a shallower '
        'block below follows foldingRules.offSide', () {
      // `guidesTextModelPart.ts:562-589` `_getIndentLevelForWhitespaceLine`:
      // above 8 > below 4 -> offSide false: 1 + floor(4/4) = 2 guides [1, 5];
      // offSide true: ceil(4/4) = 1 guide [1].
      final Document doc = Document.create('        a\n\n    b');
      final List<IndentGuideRow> normal = computeSimpleIndentGuides(
        _context(_GuideCanvas(), doc),
        tabSize: 4,
      );
      expect(
        normal.firstWhere((IndentGuideRow r) => r.lineNumber == 2).levels,
        <int>[1, 5],
      );

      final List<IndentGuideRow> offSide = computeSimpleIndentGuides(
        _context(_GuideCanvas(), doc),
        tabSize: 4,
        offSide: true,
      );
      expect(
        offSide.firstWhere((IndentGuideRow r) => r.lineNumber == 2).levels,
        <int>[1],
      );

      // With indentSize 2 the same line is [1, 3, 5] (offSide false) vs
      // [1, 3] (offSide true): 1 + 4 ~/ 2 = 3 vs ceil(4 / 2) = 2.
      final List<IndentGuideRow> normalTwo = computeSimpleIndentGuides(
        _context(_GuideCanvas(), doc),
        tabSize: 4,
        indentSize: 2,
      );
      expect(
        normalTwo.firstWhere((IndentGuideRow r) => r.lineNumber == 3).levels,
        <int>[1, 3],
        reason: 'row 3 is the 4-space content line',
      );
      expect(
        normalTwo.firstWhere((IndentGuideRow r) => r.lineNumber == 2).levels,
        <int>[1, 3, 5],
      );
      final List<IndentGuideRow> offSideTwo = computeSimpleIndentGuides(
        _context(_GuideCanvas(), doc),
        tabSize: 4,
        indentSize: 2,
        offSide: true,
      );
      expect(
        offSideTwo.firstWhere((IndentGuideRow r) => r.lineNumber == 2).levels,
        <int>[1, 3],
      );

      // Equal surrounding indents do not depend on offSide.
      final Document equal = Document.create('    a\n\n    b');
      for (final bool offSide in <bool>[false, true]) {
        final List<IndentGuideRow> rows = computeSimpleIndentGuides(
          _context(_GuideCanvas(), equal),
          tabSize: 4,
          offSide: offSide,
        );
        expect(
          rows.firstWhere((IndentGuideRow r) => r.lineNumber == 2).levels,
          <int>[1],
        );
      }
    });

    test('the active guide level and scope use indentSize as well', () {
      // `guidesTextModelPart.ts:172-208` computes content-line indent levels
      // as `Math.ceil(currentIndent / indentSize)` and the whitespace levels
      // through `_getIndentLevelForWhitespaceLine`. With tabSize 4 and
      // indentSize 2 the 4-space line 4 is level 2, so the scope of the
      // cursor there is lines 3-4 at level 2 (row 2 is outside it).
      final Document doc = Document.create('A\n  A\n    A\n    A');
      final List<IndentGuideRow> rows = computeSimpleIndentGuides(
        _context(_GuideCanvas(), doc, selection: Range(4, 1, 4, 1)),
        tabSize: 4,
        indentSize: 2,
      );
      final Map<int, IndentGuideRow> byLine = <int, IndentGuideRow>{
        for (final IndentGuideRow row in rows) row.lineNumber: row,
      };
      expect(byLine[2]!.levels, <int>[1]);
      expect(byLine[2]!.activeLevel, isNull);
      expect(byLine[3]!.levels, <int>[1, 3]);
      expect(byLine[3]!.activeLevel, 2);
      expect(byLine[4]!.levels, <int>[1, 3]);
      expect(byLine[4]!.activeLevel, 2);
    });
  });

  group('indent-guides layer fallback and resolver registry', () {
    test('without a resolver the layer falls back to its tabSize', () {
      // The bare-view/no-controller path: no view model and no registered
      // resolver, so `EditorIndentGuidesLayer.tabSize` drives the guides.
      final Document doc = Document.create('    abc');
      final _GuideCanvas canvas = _GuideCanvas();
      const EditorIndentGuidesLayer layer = EditorIndentGuidesLayer(
        guideColor: Color(0xFFCCCCCC),
        tabSize: 2,
      );
      layer.paint(_context(canvas, doc));
      expect(canvas.lines, hasLength(2));
      final List<double> xs = canvas.lines.map((l) => l.p1.dx).toList()..sort();
      expect(xs, <double>[
        50 + 0.5,
        50 + 2 * 8 + 0.5,
      ], reason: '4-space indent at tabSize 2 -> columns 1 and 3');
    });

    test('a resolver registered for the frame ViewModel takes precedence and '
        'each projection keeps its own resolver', () {
      final Document firstDoc = Document.create('        abc');
      final ViewModel first = ViewModel(TextModel.wrap(firstDoc));
      final Document secondDoc = Document.create('    abc');
      final ViewModel second = ViewModel(TextModel.wrap(secondDoc));
      addTearDown(() {
        first.dispose();
        second.dispose();
      });

      // The layer's own tabSize would give 1 guide for 8 spaces (tabSize 8);
      // the resolver for the first projection uses tabSize 2 (4 guides).
      final void Function() disposeFirst = registerIndentGuideRowsResolver(
        first,
        (EditorLayerContext context) =>
            computeSimpleIndentGuides(context, tabSize: 2, indentSize: 2),
      );
      final void Function() disposeSecond = registerIndentGuideRowsResolver(
        second,
        (EditorLayerContext context) =>
            computeSimpleIndentGuides(context, tabSize: 8, indentSize: 8),
      );
      addTearDown(() {
        disposeFirst();
        disposeSecond();
      });

      const EditorIndentGuidesLayer layer = EditorIndentGuidesLayer(
        guideColor: Color(0xFFCCCCCC),
        tabSize: 8,
      );

      final _GuideCanvas firstCanvas = _GuideCanvas();
      layer.paint(_context(firstCanvas, firstDoc, viewModel: first));
      expect(firstCanvas.lines.map((l) => l.p1.dx).toList()..sort(), <double>[
        50 + 0.5,
        50 + 2 * 8 + 0.5,
        50 + 4 * 8 + 0.5,
        50 + 6 * 8 + 0.5,
      ], reason: 'first projection: 8 spaces at tabSize/indentSize 2');

      final _GuideCanvas secondCanvas = _GuideCanvas();
      layer.paint(_context(secondCanvas, secondDoc, viewModel: second));
      expect(secondCanvas.lines.map((l) => l.p1.dx).toList(), <double>[
        50 + 0.5,
      ], reason: 'second projection: 4 spaces at tabSize/indentSize 8');

      // Disposing the first registration falls back to the layer default for
      // that projection only; the second resolver stays in effect.
      disposeFirst();
      final _GuideCanvas afterDispose = _GuideCanvas();
      layer.paint(_context(afterDispose, firstDoc, viewModel: first));
      expect(afterDispose.lines.map((l) => l.p1.dx).toList(), <double>[
        50 + 0.5,
      ], reason: 'fallback layer tabSize 8: 8 spaces -> one guide at column 1');
      final _GuideCanvas secondAgain = _GuideCanvas();
      layer.paint(_context(secondAgain, secondDoc, viewModel: second));
      expect(secondAgain.lines, hasLength(1));
    });
  });

  group('SemiCodeEditor wires guides to controller.cursorConfiguration', () {
    testWidgets('an option tabSize change moves the guide columns', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '        abc',
        languageId: 'plaintext',
        options: MonacoEditorOptions(detectIndentation: false, tabSize: 4),
      );
      addTearDown(controller.dispose);
      await _mount(tester, SemiCodeEditor(controller: controller));

      expect(controller.cursorConfiguration.tabSize, 4);
      expect(_guideXsByRow(tester)[1], _expectedXs(tester, 1, <int>[1, 5]));

      controller.options = controller.options.copyWith(tabSize: 2);
      await _settle(tester);

      expect(controller.cursorConfiguration.tabSize, 2);
      expect(
        _guideXsByRow(tester)[1],
        _expectedXs(tester, 1, <int>[1, 3, 5, 7]),
      );

      // The option's own off switch still removes the layer (unchanged
      // upstream `editor.guides.indentation: false`).
      controller.options = controller.options.copyWith(showIndentGuides: false);
      await _settle(tester);
      expect(
        _underlayStack(tester).layers.whereType<EditorIndentGuidesLayer>(),
        isEmpty,
      );
      controller.options = controller.options.copyWith(showIndentGuides: true);
      await _settle(tester);
      expect(
        _guideXsByRow(tester)[1],
        _expectedXs(tester, 1, <int>[1, 3, 5, 7]),
      );
    });

    testWidgets('a language switch re-reads the language configuration '
        '(foldingRules.offSide) for the guides', (WidgetTester tester) async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register('langA', _plainConfiguration)
            ..register('langB', _offSideConfiguration);
      final MonacoEditorController controller = MonacoEditorController(
        text: '        a\n\n    b',
        languageId: 'langA',
        languageConfigurations: registry,
        options: MonacoEditorOptions(detectIndentation: false, tabSize: 4),
      );
      addTearDown(controller.dispose);
      await _mount(tester, SemiCodeEditor(controller: controller));

      // langA: offSide false -> whitespace line 2 belongs to the block above
      // (indent 8 vs 4) -> 1 + floor(4 / 4) = 2 guides at columns 1, 5.
      expect(_guideXsByRow(tester)[2], _expectedXs(tester, 2, <int>[1, 5]));
      expect(_offSide(controller), isFalse);

      controller.languageId = 'langB';
      await _settle(tester);

      // langB: offSide true -> line 2 belongs to the block below ->
      // ceil(4 / 4) = 1 guide at column 1.
      expect(_offSide(controller), isTrue);
      expect(_guideXsByRow(tester)[2], _expectedXs(tester, 2, <int>[1]));

      controller.languageId = 'langA';
      await _settle(tester);
      expect(_guideXsByRow(tester)[2], _expectedXs(tester, 2, <int>[1, 5]));
    });

    testWidgets('a language-scoped configuration change refreshes the cached '
        'snapshot and repaints the guides', (WidgetTester tester) async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register('mylang', _plainConfiguration);
      final MonacoEditorController controller = MonacoEditorController(
        text: '        a\n\n    b',
        languageId: 'mylang',
        languageConfigurations: registry,
        options: MonacoEditorOptions(detectIndentation: false, tabSize: 4),
      );
      addTearDown(controller.dispose);
      await _mount(tester, SemiCodeEditor(controller: controller));

      expect(_guideXsByRow(tester)[2], _expectedXs(tester, 2, <int>[1, 5]));
      expect(_offSide(controller), isFalse);

      // Higher priority registration wins the composed `foldingRules`.
      final MonacoDisposable offSideRegistration = registry.register(
        'mylang',
        _offSideConfiguration,
        1,
      );
      await _settle(tester);

      expect(_offSide(controller), isTrue);
      expect(_guideXsByRow(tester)[2], _expectedXs(tester, 2, <int>[1]));

      // Disposing it restores the lower registration; the starts-with-a-
      // different-marker folding rules fall back to offSide false.
      offSideRegistration();
      await _settle(tester);
      expect(_offSide(controller), isFalse);
      expect(_guideXsByRow(tester)[2], _expectedXs(tester, 2, <int>[1, 5]));
    });

    testWidgets('a global (null / empty language id) configuration event '
        'recomputes the guides; an unrelated scoped event does not', (
      WidgetTester tester,
    ) async {
      // The custom service drives `onDidChange` directly so a global event can
      // carry a changed resolved configuration — the public bracket-override
      // setters only change brackets, which the guides do not read.
      final _EmittingService service = _EmittingService();
      addTearDown(service.dispose);
      service.configuration = _plainConfiguration;
      final MonacoEditorController controller = MonacoEditorController(
        text: '        a\n\n    b',
        languageId: 'mylang',
        languageConfigurationService: service,
        options: MonacoEditorOptions(detectIndentation: false, tabSize: 4),
      );
      addTearDown(controller.dispose);
      await _mount(tester, SemiCodeEditor(controller: controller));

      expect(_guideXsByRow(tester)[2], _expectedXs(tester, 2, <int>[1, 5]));

      // A language-scoped event for another language is filtered out by
      // `affects`: the changed service answer is not picked up yet.
      service.configuration = _offSideConfiguration;
      service.emit(const LanguageConfigurationServiceChangeEvent('other'));
      await _settle(tester);
      expect(_offSide(controller), isFalse);
      expect(_guideXsByRow(tester)[2], _expectedXs(tester, 2, <int>[1, 5]));

      // Null language id is upstream `undefined`: global. The controller
      // refreshes its cached cursor configuration before notifying the view,
      // and the view repaints with the new offSide.
      service.emit(const LanguageConfigurationServiceChangeEvent(null));
      await _settle(tester);
      expect(_offSide(controller), isTrue);
      expect(_guideXsByRow(tester)[2], _expectedXs(tester, 2, <int>[1]));

      // Empty string is also global (`!this.languageId`).
      service.configuration = _plainConfiguration;
      service.emit(const LanguageConfigurationServiceChangeEvent(''));
      await _settle(tester);
      expect(_offSide(controller), isFalse);
      expect(_guideXsByRow(tester)[2], _expectedXs(tester, 2, <int>[1, 5]));
    });

    testWidgets('detected indentation (editor.action.detectIndentation) '
        'updates the guide columns', (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '  ab\n    cd',
        languageId: 'plaintext',
        options: MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 4,
          insertSpaces: true,
        ),
      );
      addTearDown(controller.dispose);
      await _mount(tester, SemiCodeEditor(controller: controller));

      // tabSize 4: a 4-space line has ceil(4 / 4) = 1 guide at column 1.
      expect(_guideXsByRow(tester)[2], _expectedXs(tester, 2, <int>[1]));

      expect(
        controller.executeCommand('editor.action.detectIndentation'),
        isNot(false),
      );
      await _settle(tester);

      // The content votes for 2-space indentation; the detected model options
      // refresh `cursorConfiguration` and the 4-space line now has two guides.
      expect(controller.tabSize, 2);
      expect(controller.cursorConfiguration.tabSize, 2);
      expect(controller.cursorConfiguration.indentSize, 2);
      expect(_guideXsByRow(tester)[2], _expectedXs(tester, 2, <int>[1, 3]));
    });

    testWidgets('insertSpaces and autoIndent changes do not move the guides', (
      WidgetTester tester,
    ) async {
      // Upstream truth: `IndentGuidesOverlay` / `guidesTextModelPart` never
      // read `insertSpaces` or `autoIndent`. They are still part of the cached
      // CursorConfiguration, and changing them repaints the view, but the
      // guide columns must stay put.
      final MonacoEditorController controller = MonacoEditorController(
        text: '    abc',
        languageId: 'plaintext',
        options: MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 2,
          insertSpaces: true,
          autoIndent: MonacoAutoIndent.full,
        ),
      );
      addTearDown(controller.dispose);
      await _mount(tester, SemiCodeEditor(controller: controller));

      expect(_guideXsByRow(tester)[1], _expectedXs(tester, 1, <int>[1, 3]));

      controller.options = controller.options.copyWith(insertSpaces: false);
      await _settle(tester);
      expect(controller.cursorConfiguration.insertSpaces, isFalse);
      expect(_guideXsByRow(tester)[1], _expectedXs(tester, 1, <int>[1, 3]));

      controller.options = controller.options.copyWith(
        autoIndent: MonacoAutoIndent.none,
      );
      await _settle(tester);
      expect(controller.cursorConfiguration.autoIndent, MonacoAutoIndent.none);
      expect(_guideXsByRow(tester)[1], _expectedXs(tester, 1, <int>[1, 3]));
    });

    testWidgets('setModel rebuilds the projection, its guide resolver and the '
        'rendered guides', (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '        abc',
        languageId: 'plaintext',
        options: MonacoEditorOptions(detectIndentation: false, tabSize: 2),
      );
      addTearDown(controller.dispose);
      await _mount(tester, SemiCodeEditor(controller: controller));

      // 8 spaces at tabSize 2 -> guides at columns 1, 3, 5, 7.
      expect(
        _guideXsByRow(tester)[1],
        _expectedXs(tester, 1, <int>[1, 3, 5, 7]),
      );

      controller.setModel(Document.create('    abc'));
      await _settle(tester);

      // The new projection got a fresh resolver; 4 spaces at tabSize 2 -> 1, 3.
      expect(controller.cursorConfiguration.tabSize, 2);
      expect(_guideXsByRow(tester)[1], _expectedXs(tester, 1, <int>[1, 3]));
    });

    testWidgets('disposing the editor releases its projection resolver', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '    abc',
        languageId: 'plaintext',
        options: MonacoEditorOptions(detectIndentation: false, tabSize: 2),
      );
      addTearDown(controller.dispose);
      await _mount(tester, SemiCodeEditor(controller: controller));

      final EditorLayerStackView stack = _underlayStack(tester);
      final ViewModel viewModel = stack.viewModel!;
      final Document document = stack.document;
      final EditorLayerGeometry geometry = stack.geometry;
      expect(_guideXsByRow(tester)[1], _expectedXs(tester, 1, <int>[1, 3]));

      // Unmount the editor: its resolver registration must be removed.
      await tester.pumpWidget(featureHost(const SizedBox.shrink()));
      await tester.pump();

      // A fresh layer (tabSize 8) painting the old frame's view model sees no
      // resolver, so it falls back to its own tabSize: 4 spaces -> 1 guide.
      final _GuideCanvas canvas = _GuideCanvas();
      const EditorIndentGuidesLayer layer = EditorIndentGuidesLayer(
        guideColor: Color(0xFFCCCCCC),
        tabSize: 8,
      );
      layer.paint(
        EditorLayerContext(
          canvas: canvas,
          document: document,
          geometry: geometry,
          selection: Range(1, 1, 1, 1),
          selections: <Range>[Range(1, 1, 1, 1)],
          focused: true,
          viewModel: viewModel,
        ),
      );
      expect(canvas.lines.map((l) => l.p1.dx).toList()..sort(), <double>[
        geometry.columnLeft(1, lineNumber: 1) + 0.5,
      ]);
    });
  });
}
