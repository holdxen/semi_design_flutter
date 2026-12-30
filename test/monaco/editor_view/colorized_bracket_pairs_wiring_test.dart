// NOTE FOR LEAD: 本文件是 wave178 的**临时** e2e 测试，依赖随报告提交的
// `semi_code_editor.dart` hunks（`_syncBracketColorizer` 传 colorized 子集、
// `_onLanguageConfigurationChanged` 重新同步、引导线改读
// `recognizedBracketPairs`）。主 diff 不含 semi_code_editor.dart，因此本文件
// 也不进主 diff —— 它保存在 `/tmp/wave178-by-semi.diff` 里随 hunk 一起交付，
// 主会话应用 hunk 后再加入。
//
// 行为学 RED-before：未接线时 (a) 着色器仍用语言无关默认 `()[]{}`（子集外的
// `()` 被着色、子集内的 `/*` 不着色），(b) 引导线只读 `brackets`（`{}` 这对
// colorized-only 的括号不画引导线）。
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/indent_guides_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';

import 'upstream_feature_support.dart';

class _GuideCanvas implements Canvas {
  final List<({Offset p1, Offset p2})> lines = <({Offset p1, Offset p2})>[];

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    lines.add((p1: p1, p2: p2));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

bool _isVertical(({Offset p1, Offset p2}) line) =>
    (line.p1.dx - line.p2.dx).abs() < 1e-6;

/// 挂载后的引导线绘制（与 bracket_pair_guides_test 的 `_paintMountedGuides`
/// 相同路径：真实 `EditorIndentGuidesLayer` → SemiCodeEditor 的
/// `_indentGuideRowsForContext`）。
List<({Offset p1, Offset p2})> _paintGuides(WidgetTester tester) {
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    find.byKey(const ValueKey<String>('editor-underlays')),
  );
  final EditorIndentGuidesLayer layer =
      stack.layers.whereType<EditorIndentGuidesLayer>().single;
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
  return canvas.lines;
}

Future<void> _mount(WidgetTester tester, Widget editor) async {
  await tester.pumpWidget(featureHost(editor));
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

void main() {
  group('wave178 wiring（需要报告的 semi_code_editor.dart hunks）', () {
    testWidgets('语言 colorizedBracketPairs 子集到达着色器', (
      WidgetTester tester,
    ) async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register(
              'colorlang',
              const LanguageConfiguration(
                brackets: <CharacterPair>[CharacterPair('(', ')')],
                colorizedBracketPairs: <CharacterPair>[
                  CharacterPair('/*', '*/'),
                ],
              ),
            );
      final MonacoEditorController controller = MonacoEditorController(
        text: '/* a */ ( b )',
        languageId: 'colorlang',
        languageConfigurations: registry,
        options: MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 4,
          bracketPairColorization: true,
        ),
      );
      addTearDown(controller.dispose);
      await _mount(tester, SemiCodeEditor(controller: controller));

      final MonacoEditorView view = tester
          .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
          .firstWhere((MonacoEditorView v) => v.bracketColorizer != null);
      final Map<int, int> colors = view.bracketColorizer!.colorsFor(
        1,
        (_) => '/* a */ ( b )',
        totalLines: 1,
      );
      // 0:/ 1:* 5:* 6:/ 属于 colorized 子集 → 整段着色。
      expect(
        colors.keys.toList()..sort(),
        <int>[0, 1, 5, 6],
        reason: '子集 /*…*/ 着色；接线前着色器是默认 (){}[] → [8,12]',
      );
      expect(colors[0], colors[1], reason: '同一 token 同色');
      expect(colors[5], colors[0], reason: '*/ 与 /* 同色');
      expect(colors.containsKey(8), isFalse, reason: '子集外的 ( 不着色');
      expect(colors.containsKey(12), isFalse, reason: '子集外的 ) 不着色');
    });

    testWidgets('colorized-only 的括号对画出引导线（并集接线）', (
      WidgetTester tester,
    ) async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register(
              'guidesublang',
              const LanguageConfiguration(
                brackets: <CharacterPair>[CharacterPair('[', ']')],
                colorizedBracketPairs: <CharacterPair>[
                  CharacterPair('{', '}'),
                ],
              ),
            );
      final MonacoEditorController controller = MonacoEditorController(
        text: '{\n  x\n}',
        languageId: 'guidesublang',
        languageConfigurations: registry,
        options: MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 4,
          bracketPairs: MonacoBracketGuideMode.all,
          bracketPairsHorizontal: MonacoBracketGuideMode.off,
          showIndentGuides: false,
        ),
      );
      addTearDown(controller.dispose);
      await _mount(tester, SemiCodeEditor(controller: controller));

      final List<({Offset p1, Offset p2})> lines = _paintGuides(tester);
      final List<({Offset p1, Offset p2})> verticals = <({Offset p1, Offset p2})>[
        for (final ({Offset p1, Offset p2}) line in lines)
          if (_isVertical(line)) line,
      ];
      expect(
        verticals,
        hasLength(1),
        reason: '只有 {} 这对（colorized-only）的竖线；接线前 brackets 只有 [] '
            '→ 文本里没有 [] → 没有任何引导线',
      );
    });
  });
}
