// `colorizedBracketPairs` 在括号对引导线（bracket-pair guides）上的消费。
//
// Upstream evidence:
//  * `src/vs/editor/common/languages/supports/languageBracketsConfiguration.ts:50-65`
//    —— 「Treat colorized brackets as brackets」：colorized 子集被并入同一份
//    opening/closing 括号表，因此同时被 `brackets` 的所有结构消费者看到；
//  * `src/vs/editor/common/model/guidesTextModelPart.ts:274-305`
//    —— `getLinesBracketGuides` 用 `getBracketPairsInRange*`（**不**带
//    `onlyColorizedBrackets` 过滤）：引导线画「所有被识别的括号对」，即
//    brackets ∪ colorized 子集，非 colorized 的对（如 fixture 的 `<>`）同样
//    出现在引导线里；
//  * `src/vs/editor/test/common/model/bracketPairColorizer/`
//    `getBracketPairsInRange.test.ts:43-53`（fixture：`brackets: [['<','>']]`
//    + `colorizedBracketPairs: [['{','}'],['[',']'],['(',')']]`）与 `:55-84`
//    （Basic 1 oracle：range cols 8..13 内 3 对，level 0/1/1）。
//
// Port 对应：引导线的括号列表来自 `LanguageConfiguration.recognizedBracketPairs`
// （brackets 在前、声明的 colorized 子集去重追加），`scanBracketPairs` /
// `attachBracketPairGuides` 消费该列表；token 感知（注释/字符串内括号跳过）
// 与既有行为一致（见 bracket_pair_guides_test 的 token 用例）。
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/bracket_pair_guides.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/indent_guides_layer.dart';

const BracketGuideColorPalette _palette = BracketGuideColorPalette(
  inactive: <Color>[Color(0xFF100000), Color(0xFF200000), Color(0xFF300000)],
  active: <Color>[Color(0xFF110000), Color(0xFF210000), Color(0xFF310000)],
);

class _NoopCanvas implements Canvas {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// 1:1: upstream `AnnotatedDocument`
/// (`getBracketPairsInRange.test.ts:559-601`)：上标数字是注记，从文本里剥掉，
/// 并记录它们在剥除后文本中的位置（marker `¹`/`²` 给出查询 range 的端点）。
({String text, int startColumn, int endColumn}) _annotated(String src) {
  const String markers = '⁰¹²³⁴⁵⁶⁷⁸⁹';
  final StringBuffer buffer = StringBuffer();
  final Map<int, int> offsets = <int, int>{};
  for (int i = 0; i < src.length; i++) {
    final String ch = src[i];
    final int index = markers.indexOf(ch);
    if (index >= 0) {
      offsets[index] = buffer.length;
    } else {
      buffer.write(ch);
    }
  }
  return (
    text: buffer.toString(),
    startColumn: offsets[1]! + 1,
    endColumn: offsets[2]! + 1,
  );
}

bool _intersects(BracketPairInfo pair, int startColumn, int endColumn) {
  final int closeEnd = pair.closeEndColumn ?? pair.rangeEndColumn;
  return pair.openColumn <= endColumn && closeEnd >= startColumn;
}

/// 与 `SemiCodeEditor` 引导线相同的计算路径（`computeSimpleIndentGuides` +
/// `attachBracketPairGuides`），输入显式给出，`scannedPairs` 走内部
/// `scanBracketPairs(brackets)`。
List<IndentGuideRow> _rows(
  String text, {
  required List<CharacterPair> brackets,
}) {
  final Document doc = Document.create(text);
  final EditorLayerGeometry geometry = EditorLayerGeometry(
    viewport: const Size(800, 800),
    scrollTop: 0,
    scrollLeft: 0,
    lineHeight: 20,
    charWidth: 8,
    contentLeft: 50,
    paddingTop: 0,
    firstVisibleLine: 1,
    lastVisibleLine: doc.getLineCount(),
  );
  final Range sel = Range(1, 1, 1, 1);
  final EditorLayerContext context = EditorLayerContext(
    canvas: _NoopCanvas(),
    document: doc,
    geometry: geometry,
    selection: sel,
    selections: <Range>[sel],
    focused: true,
    caretPositions: <Position>[],
  );
  final List<IndentGuideRow> indentRows = computeSimpleIndentGuides(
    context,
    tabSize: 4,
    highlightActiveIndentGuide: true,
  );
  return attachBracketPairGuides(
    context,
    indentRows: indentRows,
    bracketPairs: MonacoBracketGuideMode.all,
    bracketPairsHorizontal: MonacoBracketGuideMode.off,
    highlightActiveBracketPair: true,
    highlightActiveIndentation: MonacoHighlightActiveIndentation.on,
    brackets: brackets,
    palette: _palette,
    tokenizationRegistry: null,
    languageId: '',
    tabSize: 4,
  );
}

Map<int, IndentGuideRow> _rowsByLine(List<IndentGuideRow> rows) =>
    <int, IndentGuideRow>{
      for (final IndentGuideRow row in rows) row.lineNumber: row,
    };

void main() {
  // Upstream fixture（getBracketPairsInRange.test.ts:43-53）。
  const LanguageConfiguration fixture = LanguageConfiguration(
    brackets: <CharacterPair>[CharacterPair('<', '>')],
    colorizedBracketPairs: <CharacterPair>[
      CharacterPair('{', '}'),
      CharacterPair('[', ']'),
      CharacterPair('(', ')'),
    ],
  );

  group('getBracketPairsInRange.test.ts oracle（fixture：brackets=<>，colorized=(){}[]）', () {
    test('recognizedBracketPairs 扫描出 Basic 1 的 3 对，level 0/1/1（:55-84）', () {
      final ({String text, int startColumn, int endColumn}) doc = _annotated(
        '{ ( [] ¹ ) [ ² { } ] () } []',
      );
      expect(doc.startColumn, 8, reason: 'marker ¹ → range 起点列');
      expect(doc.endColumn, 13, reason: 'marker ² → range 终点列');

      final List<BracketPairInfo> pairs = scanBracketPairs(
        Document.create(doc.text),
        fixture.recognizedBracketPairs,
      );
      final List<BracketPairInfo> inRange = <BracketPairInfo>[
        for (final BracketPairInfo pair in pairs)
          if (_intersects(pair, doc.startColumn, doc.endColumn)) pair,
      ];
      expect(inRange, hasLength(3), reason: 'Basic 1 恰好 3 对进入 range');
      // oracle：open/close range 与 level 逐字段等于上游断言。
      expect(inRange[0].openColumn, 1);
      expect(inRange[0].openEndColumn, 2);
      expect(inRange[0].closeColumn, 23);
      expect(inRange[0].closeEndColumn, 24);
      expect(inRange[0].nestingLevel, 0);
      expect(inRange[1].openColumn, 3);
      expect(inRange[1].openEndColumn, 4);
      expect(inRange[1].closeColumn, 9);
      expect(inRange[1].closeEndColumn, 10);
      expect(inRange[1].nestingLevel, 1);
      expect(inRange[2].openColumn, 11);
      expect(inRange[2].openEndColumn, 12);
      expect(inRange[2].closeColumn, 18);
      expect(inRange[2].closeEndColumn, 19);
      expect(inRange[2].nestingLevel, 1);
      // 全量扫描的形状（7 对，全部闭合；`[`5-6 与 `{`14-16 与 `(`20-21 与
      // 末尾 `[]`25-26 都在查询 range 之外）。
      expect(pairs, hasLength(7));
      expect(
        <int>[for (final BracketPairInfo p in pairs) p.openColumn],
        <int>[1, 3, 5, 11, 14, 20, 25],
        reason: '按开括号位置的文档顺序',
      );
      expect(
        <int>[for (final BracketPairInfo p in pairs) p.nestingLevel],
        <int>[0, 1, 2, 1, 2, 1, 0],
      );
      expect(
        <int>[for (final BracketPairInfo p in pairs) p.closeColumn!],
        <int>[23, 9, 6, 18, 16, 21, 26],
      );
    });

    test('只用 brackets（不并入 colorized 子集）时一对都扫不到 —— 引导线必须消费子集', () {
      final ({String text, int startColumn, int endColumn}) doc = _annotated(
        '{ ( [] ¹ ) [ ² { } ] () } []',
      );
      final List<BracketPairInfo> pairs = scanBracketPairs(
        Document.create(doc.text),
        fixture.brackets,
      );
      expect(pairs, isEmpty,
          reason: 'brackets 只有 <>，文本里没有 <>；(){}[] 全部只在 colorized 子集里');
    });
  });

  group('引导线消费 recognizedBracketPairs（brackets ∪ colorized）', () {
    test('colorized-only 的括号对画出引导线（上游 guides 不做 colorized 过滤）', () {
      // brackets=`<>`（文本中不出现），colorized=`(){}`：
      // `{`1..`}`5 level0、`(`2..`)`4 level1，引导线必须来自 colorized 子集。
      final Map<int, IndentGuideRow> rows = _rowsByLine(_rows(
        '{\n  (\n    x\n  )\n}',
        brackets: fixture.recognizedBracketPairs,
      ));
      expect(rows[2]!.bracketGuides, hasLength(1),
          reason: 'line2 只有外层 { 的竖线（( 的开括号行不画）');
      expect(rows[2]!.bracketGuides.single.level, 0);
      expect(rows[3]!.bracketGuides, hasLength(2),
          reason: 'line3 同时有 {（level0）与 (（level1）');
      final List<int> levels = <int>[
        for (final BracketGuide guide in rows[3]!.bracketGuides) guide.level,
      ]..sort();
      expect(levels, <int>[0, 1]);
      expect(rows[4]!.bracketGuides, hasLength(1),
          reason: 'line4 只有外层 { 的竖线');
      expect(rows.containsKey(1), isFalse,
          reason: '开括号行没有任何 guide（不画竖线）');
    });

    test('同一份列表里非 colorized 的 <> 也保留（并集的另一半）', () {
      // brackets=`<>`（非 colorized），colorized=`{}`（不在 brackets 里）：
      // 引导线同时画两对 → 证明 recognizedBracketPairs 是并集而非替换。
      const LanguageConfiguration config = LanguageConfiguration(
        brackets: <CharacterPair>[CharacterPair('<', '>')],
        colorizedBracketPairs: <CharacterPair>[CharacterPair('{', '}')],
      );
      final Map<int, IndentGuideRow> rows = _rowsByLine(_rows(
        '<\n{\n  x\n}\n>',
        brackets: config.recognizedBracketPairs,
      ));
      expect(rows[3]!.bracketGuides, hasLength(2),
          reason: 'line3 有外层 <（非 colorized，来自 brackets）与 {（colorized-only）');
      final List<int> levels = <int>[
        for (final BracketGuide guide in rows[3]!.bracketGuides) guide.level,
      ]..sort();
      expect(levels, <int>[0, 1]);
      expect(rows[4]!.bracketGuides, hasLength(1),
          reason: 'line4 只有外层 < 的竖线');
      expect(
        _rowsByLine(_rows('<\n{\n  x\n}\n>', brackets: config.brackets))[3]!
            .bracketGuides,
        hasLength(1),
        reason: '对照：只喂 brackets 时 {} 这对不存在（level0 的 < 仍在）',
      );
    });

    test('未声明 colorizedBracketPairs 时并集等于 brackets（引导线行为不变）', () {
      const LanguageConfiguration config = LanguageConfiguration(
        brackets: <CharacterPair>[
          CharacterPair('{', '}'),
          CharacterPair('[', ']'),
        ],
      );
      expect(config.recognizedBracketPairs, config.brackets);
      final Map<int, IndentGuideRow> union = _rowsByLine(
        _rows('{\n  [\n    x\n  ]\n}', brackets: config.recognizedBracketPairs),
      );
      final Map<int, IndentGuideRow> plain = _rowsByLine(
        _rows('{\n  [\n    x\n  ]\n}', brackets: config.brackets),
      );
      expect(union.keys, plain.keys);
      for (final int line in union.keys) {
        expect(
          union[line]!.bracketGuides.length,
          plain[line]!.bracketGuides.length,
          reason: 'line $line：未声明时两条路径完全一致',
        );
      }
      expect(union[3]!.bracketGuides, hasLength(2));
    });
  });
}
