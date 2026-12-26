// Upstream `ScrollbarArrow` renders a `.scra` codicon with no colour rule of
// its own (`base/browser/ui/scrollbar/media/scrollbars.css` only sets the
// cursor and font size): the glyph inherits the editor's text colour from
// `.monaco-editor { color: var(--vscode-editor-foreground) }`
// (`codeEditor/editor.css`). The thumb keeps the `scrollbarSlider.*` theme
// colours. `EditorScrollbar` therefore takes a separate `arrowColor` (falling
// back to `thumbColor` for direct constructions), and `MonacoEditorView` / the
// diff panes pass `colors.foreground`.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

const EditorLayerColors _colors = EditorLayerColors(
  background: Color(0xFFFFFFFF),
  foreground: Color(0xFF112233),
  selection: Color(0x33000000),
  currentLine: Color(0x11000000),
  scrollbarSlider: Color(0x66223344),
  scrollbarSliderHover: Color(0x99223344),
  scrollbarSliderActive: Color(0xCC223344),
);

const ValueKey<String> _verticalBarKey = ValueKey<String>(
  'editor-vertical-scrollbar',
);

Document _doc(int lines) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    sb.write(i == 1 ? 'x' * 80 : 'line $i');
    if (i < lines) sb.write('\n');
  }
  return Document.create(sb.toString());
}

List<CodiconIcon> _arrowIcons(WidgetTester tester, Finder within) => tester
    .widgetList<CodiconIcon>(
      find.descendant(of: within, matching: find.byType(CodiconIcon)),
    )
    .toList(growable: false);

void main() {
  testWidgets('MonacoEditorView 箭头用 editor.foreground，拇指用 scrollbarSlider', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 200,
            child: MonacoEditorView(
              document: doc,
              metrics: _metrics,
              textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
              colors: _colors,
              scrollState: scroll,
              showIndentGuides: false,
              scrollBeyondLastLine: false,
              overscanRows: 0,
              verticalScrollbarVisibility: ScrollbarVisibility.visible,
              verticalHasArrows: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final Finder bar = find.byKey(_verticalBarKey);
    final EditorScrollbar scrollbar = tester.widget<EditorScrollbar>(bar);
    expect(
      scrollbar.thumbColor,
      _colors.scrollbarSlider,
      reason: '拇指用 scrollbarSlider.background',
    );
    expect(
      scrollbar.arrowColor,
      _colors.foreground,
      reason: '箭头继承 editor.foreground',
    );
    expect(scrollbar.arrowColor, isNot(scrollbar.thumbColor));

    final List<CodiconIcon> arrows = _arrowIcons(tester, bar);
    expect(arrows, hasLength(2));
    for (final CodiconIcon arrow in arrows) {
      expect(arrow.size, 11);
      expect(arrow.color, _colors.foreground, reason: '两个箭头都不使用拇指色');
      expect(arrow.color, isNot(_colors.scrollbarSlider));
    }
  });

  testWidgets('EditorScrollbar: 未传 arrowColor 时回退 thumbColor；传了则用独立颜色', (
    WidgetTester tester,
  ) async {
    const Color thumb = Color(0x55AA0000);
    Future<void> pump({Color? arrowColor}) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: 20,
              height: 200,
              child: EditorScrollbar(
                axis: Axis.vertical,
                scrollOffset: 0,
                maxScrollOffset: 100,
                thumbFraction: 0.5,
                visible: true,
                thumbColor: thumb,
                thumbHoverColor: thumb,
                arrowColor: arrowColor,
                onScrollTo: (_) {},
                hasArrows: true,
                arrowSize: 11,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await pump();
    List<CodiconIcon> arrows = _arrowIcons(
      tester,
      find.byType(EditorScrollbar),
    );
    expect(arrows, hasLength(2));
    for (final CodiconIcon arrow in arrows) {
      expect(arrow.color, thumb, reason: '旧构造未传 arrowColor → 回退 thumbColor');
    }

    const Color explicit = Color(0xFF00FF00);
    await pump(arrowColor: explicit);
    arrows = _arrowIcons(tester, find.byType(EditorScrollbar));
    expect(arrows, hasLength(2));
    for (final CodiconIcon arrow in arrows) {
      expect(arrow.color, explicit);
      expect(arrow.color, isNot(thumb));
    }
  });
}
