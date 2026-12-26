// Upstream `ViewLines` tracks the widest rendered row in `_maxLineWidth`
// (`browser/viewParts/viewLines/viewLines.ts`):
//  * `_ensureMaxLineWidth` only *grows* the maximum (`viewLines.ts:681-690`);
//  * `onFlushed` clears it to 0 (`viewLines.ts:255-258`) — a whole-model flush
//    (`TextModel.setValue`, `RawContentChangedType.Flush`), a wrapping/font
//    configuration change, and a tab-size change (`viewModelImpl.ts:540-556`);
//  * `_updateLineWidths` clears it when the rendered range covers every line
//    (`rendStartLineNumber === 1 && rendEndLineNumber === getLineCount()`) and
//    then recomputes it from the current rows (`viewLines.ts:564-567`);
//  * `onConfigurationChanged` also clears it on `wrappingInfo` / `layoutInfo`
//    changes (`viewLines.ts:186-219`).
// Ordinary `LineChanged` / `LinesInserted` / `LinesDeleted` content changes do
// NOT reset it while some lines are scrolled out of view.
//
// The port's `MonacoEditorView` used to reset `_measuredContentWidth` on every
// document content change. These tests pin the upstream invalidation.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

Widget _view(
  Document doc,
  EditorScrollState scroll, {
  int tabSize = 4,
  List<EditorInlayHint> inlayHints = const <EditorInlayHint>[],
  double width = 400,
  double height = 200,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      height: height,
      child: MonacoEditorView(
        document: doc,
        metrics: _metrics,
        textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
        colors: EditorLayerPalettes.light,
        scrollState: scroll,
        showIndentGuides: false,
        scrollBeyondLastLine: false,
        overscanRows: 0,
        tabSize: tabSize,
        inlayHints: inlayHints,
        verticalScrollbarVisibility: ScrollbarVisibility.visible,
        horizontalScrollbarVisibility: ScrollbarVisibility.visible,
      ),
    ),
  ),
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

/// A document whose longest row is line 1 and which is taller than the 10
/// visible rows, so the rendered range does not cover every line.
Document _longDoc({int lines = 200, int widestChars = 400}) {
  final StringBuffer sb = StringBuffer('x' * widestChars);
  for (int i = 2; i <= lines; i++) {
    sb.write('\nline $i');
  }
  return Document.create(sb.toString());
}

/// Replaces line [line]'s content through the ordinary edit path
/// (`LineChanged`, not a flush).
void _replaceLine(Document doc, int line, String text) {
  final int length = doc.getLineLength(line);
  doc.applyEdits(<ValidAnnotatedEditOperation>[
    ValidAnnotatedEditOperation(
      null,
      Range(line, 1, line, length + 1),
      text,
      false,
      false,
      false,
    ),
  ]);
}

void main() {
  testWidgets('普通内容编辑（缩短可见最长行、删行）不重置已测最大行宽', (WidgetTester tester) async {
    final Document doc = _longDoc();
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll));
    await _settle(tester);
    final double contentWidth = scroll.contentWidth;
    final double maxScrollLeft = scroll.maxScrollLeft;
    // The 400-char row is far wider than the viewport: its shaped width (the
    // flutter test font advances one em per glyph, 14px at fontSize 14) is
    // folded into the tracked maximum: 5600 + 4 × 8 + 14 = 5646.
    expect(contentWidth, greaterThan(3000));
    expect(maxScrollLeft, greaterThan(2000));

    // 1) Shorten the visible widest row (`LineChanged`).
    _replaceLine(doc, 1, 'x' * 10);
    await _settle(tester);
    expect(doc.getLineLength(1), 10);
    expect(
      scroll.contentWidth,
      closeTo(contentWidth, 0.01),
      reason:
          '上游 _maxLineWidth 只在 flush / 全部行可见 / 配置变化时重置；'
          '普通行编辑不重置（最长行仍可能被滚出视口，不能缩短滚动范围）',
    );
    expect(scroll.maxScrollLeft, closeTo(maxScrollLeft, 0.01));

    // 2) Delete lines (`LinesDeleted`): line count changes but no flush.
    final int before = doc.getLineCount();
    doc.applyEdits(<ValidAnnotatedEditOperation>[
      ValidAnnotatedEditOperation(
        null,
        Range(2, 1, 4, 1),
        '',
        false,
        false,
        false,
      ),
    ]);
    await _settle(tester);
    expect(doc.getLineCount(), before - 2);
    expect(
      scroll.contentWidth,
      closeTo(contentWidth, 0.01),
      reason: '删行不是 flush，也不重置最大行宽',
    );
  });

  testWidgets('flush（setValue）清空最大行宽，滚动范围可回缩', (WidgetTester tester) async {
    final Document doc = _longDoc();
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll));
    await _settle(tester);
    expect(scroll.contentWidth, greaterThan(3000));

    // `Document.setValue` emits `isFlush: true` — upstream `RawContentChangedType.Flush`
    // → `ViewFlushedEvent` → `ViewLines.onFlushed` clears `_maxLineWidth`.
    doc.setValue('short');
    await _settle(tester);

    expect(scroll.contentWidth, lessThan(200));
    expect(scroll.maxScrollLeft, 0);
  });

  testWidgets('全部行可见时普通编辑会按当前行重算最大行宽（可回缩）', (WidgetTester tester) async {
    final Document doc = Document.create(
      <String>['x' * 200, 'line 2', 'line 3', 'line 4', 'line 5'].join('\n'),
    );
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll));
    await _settle(tester);
    expect(scroll.contentWidth, greaterThan(1500));
    expect(scroll.maxScrollLeft, greaterThan(1000));

    // 5 lines in a 200 px / 20 px viewport: the rendered range is 1..5, so
    // `_updateLineWidths` resets the maximum on render and a shrinking edit
    // takes effect without a flush.
    _replaceLine(doc, 1, 'x' * 10);
    await _settle(tester);

    expect(
      scroll.contentWidth,
      lessThan(300),
      reason: '全部行可见 → 每次渲染按当前行重算最大行宽',
    );
    expect(scroll.maxScrollLeft, 0);
  });

  testWidgets('tabSize 变化重置已测最大宽度（未全部可见也能回缩）', (WidgetTester tester) async {
    final StringBuffer sb = StringBuffer('\tx');
    for (int i = 2; i <= 200; i++) {
      sb.write('\na');
    }
    final Document doc = Document.create(sb.toString());
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    // Upstream `onDidChangeOptions` → `setTabSize` → `ViewFlushedEvent` →
    // `_maxLineWidth = 0` (`viewModelImpl.ts:540-556`).
    await tester.pumpWidget(_view(doc, scroll, tabSize: 4));
    await _settle(tester);
    final double tab4 = scroll.contentWidth;
    expect(
      tab4,
      lessThan(120),
      reason: '\t at tabSize 4 = 4 columns + x → 40px',
    );

    await tester.pumpWidget(_view(doc, scroll, tabSize: 8));
    await _settle(tester);
    final double tab8 = scroll.contentWidth;
    expect(
      tab8,
      greaterThan(tab4 + 20),
      reason: 'tab 8 → 8 columns + x → 72px',
    );

    await tester.pumpWidget(_view(doc, scroll, tabSize: 4));
    await _settle(tester);
    expect(
      scroll.contentWidth,
      closeTo(tab4, 0.01),
      reason: 'tabSize 缩小必须重置已测最大宽度（长文档未全部可见）',
    );
  });

  testWidgets('inlayHints 选项变化重置已测最大宽度（未全部可见也能回缩）', (
    WidgetTester tester,
  ) async {
    final StringBuffer sb = StringBuffer('abc');
    for (int i = 2; i <= 200; i++) {
      sb.write('\na');
    }
    final Document doc = Document.create(sb.toString());
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll));
    await _settle(tester);
    final double withoutHints = scroll.contentWidth;
    expect(withoutHints, lessThan(120));

    // Legacy inlay hints widen the row (`_hintColumnsForRow` / injected text).
    const EditorInlayHint hint = EditorInlayHint(
      line: 1,
      column: 1,
      label: 'int',
    );
    await tester.pumpWidget(
      _view(doc, scroll, inlayHints: <EditorInlayHint>[hint]),
    );
    await _settle(tester);
    final double withHints = scroll.contentWidth;
    expect(withHints, greaterThan(withoutHints + 20));

    await tester.pumpWidget(_view(doc, scroll));
    await _settle(tester);
    expect(
      scroll.contentWidth,
      closeTo(withoutHints, 0.01),
      reason: 'inlayHints 列表变化属于宽度配置变化 → 重置最大行宽',
    );
  });

  testWidgets('视口尺寸变化（layoutInfo）重置已测最大宽度', (WidgetTester tester) async {
    // The widest row is line 50, off-screen at scrollTop 0.
    final StringBuffer sb = StringBuffer();
    for (int i = 1; i <= 200; i++) {
      sb.write(i == 50 ? 'x' * 400 : 'a');
      if (i < 200) sb.write('\n');
    }
    final Document doc = Document.create(sb.toString());
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll, height: 200));
    await _settle(tester);
    expect(scroll.contentWidth, lessThan(200), reason: '初始只量到可见的短行');

    // Scroll line 50 into view: its shaped width grows the tracked maximum.
    scroll.setScrollPosition(top: 49 * 20);
    await _settle(tester);
    final double wide = scroll.contentWidth;
    expect(wide, greaterThan(5000));

    // Scroll back to the top: the maximum is retained while lines are not all
    // visible (growth-only tracking).
    scroll.setScrollPosition(top: 0);
    await _settle(tester);
    expect(scroll.contentWidth, closeTo(wide, 0.01));

    // Upstream `ViewLines.onConfigurationChanged` clears `_maxLineWidth` when
    // `layoutInfo` changes (the editor was resized). The next render measures
    // only the lines now visible, so the horizontal extent can shrink again.
    await tester.pumpWidget(_view(doc, scroll, height: 100));
    await _settle(tester);
    expect(
      scroll.contentWidth,
      lessThan(200),
      reason: 'layoutInfo 变化（视口高度）→ 清空已测最大宽度，按当前可见行重算',
    );
    expect(scroll.maxScrollLeft, 0);
  });
}
