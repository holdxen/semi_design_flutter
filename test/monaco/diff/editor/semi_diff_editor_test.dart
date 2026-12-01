import 'package:flutter/services.dart' show SystemMouseCursors;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 800, height: 400, child: child),
    ),
  ),
);

String _text(List<String> lines) => lines.join('\n');

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('renders two aligned panes sharing one scroll state', (
    WidgetTester tester,
  ) async {
    final List<String> original = <String>[
      for (int i = 0; i < 120; i++) 'original line $i',
    ];
    final List<String> modified = <String>[
      for (int i = 0; i < 120; i++)
        i == 60 ? 'changed line 60' : 'original line $i',
    ];
    final EditorScrollState scroll = EditorScrollState();

    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _text(original),
          modifiedText: _text(modified),
          scrollState: scroll,
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    final List<DiffPane> panes = tester
        .widgetList<DiffPane>(find.byType(DiffPane))
        .toList();
    expect(panes, hasLength(2));

    final List<MonacoEditorView> views = tester
        .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
        .toList();
    expect(views, hasLength(2));
    expect(identical(views[0].scrollState, scroll), isTrue);
    expect(identical(views[1].scrollState, scroll), isTrue);
    expect(
      views[0].document.getLineCount(),
      views[1].document.getLineCount(),
      reason: 'both panes render the same number of display rows',
    );

    scroll.scrollBy(dy: 80);
    await tester.pump();
    expect(scroll.scrollTop, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an insertion aligns with a spacer row', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const SemiDiffEditor(originalText: 'a\nc', modifiedText: 'a\nb\nc'),
      ),
    );
    await tester.pump();

    final List<MonacoEditorView> views = tester
        .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
        .toList();
    expect(views[0].document.getLineCount(), 3);
    expect(views[1].document.getLineCount(), 3);
    // The original's middle display row is the empty alignment spacer.
    expect(views[0].document.getLineContent(2), '');
    expect(views[1].document.getLineContent(2), 'b');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the unchanged-region band expands on tap', (
    WidgetTester tester,
  ) async {
    final List<String> original = <String>[
      'A',
      for (int i = 0; i < 22; i++) 'same',
      'Z',
    ];
    final List<String> modified = <String>[
      'A2',
      for (int i = 0; i < 22; i++) 'same',
      'Z2',
    ];

    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _text(original),
          modifiedText: _text(modified),
          hideUnchangedRegions: true,
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('16 unchanged lines'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.textContaining('16 unchanged lines'));
    await tester.pump();

    expect(find.textContaining('unchanged lines'), findsNothing);
    final List<MonacoEditorView> views = tester
        .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
        .toList();
    expect(views[0].document.getLineCount(), 24);
    expect(views[1].document.getLineCount(), 24);
    expect(tester.takeException(), isNull);
  });

  testWidgets('draws the overview ruler', (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(
        const SemiDiffEditor(originalText: 'a\nb\nc', modifiedText: 'a\nB\nc'),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('diff-overview-ruler')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the whole surface uses the text-input cursor', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(const SemiDiffEditor(originalText: 'a\nb', modifiedText: 'a\nB')),
    );
    await tester.pump();

    final List<MouseRegion> outer = tester
        .widgetList<MouseRegion>(
          find.ancestor(
            of: find.byType(DiffPane).first,
            matching: find.byType(MouseRegion),
          ),
        )
        .toList();
    expect(outer, isNotEmpty);
    expect(
      outer.any((MouseRegion r) => r.cursor == SystemMouseCursors.text),
      isTrue,
      reason: 'gutters, bands and the overview ruler inherit the text cursor',
    );
  });

  testWidgets('clicking a pane focuses it and only that pane shows a caret', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(const SemiDiffEditor(originalText: 'a\nb', modifiedText: 'a\nB')),
    );
    await tester.pump();

    final List<MonacoEditorView> views = tester
        .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
        .toList();

    bool focusedFor(MonacoEditorView view) {
      final List<EditorLayerStackView> stacks = tester
          .widgetList<EditorLayerStackView>(find.byType(EditorLayerStackView))
          .toList();
      return stacks.any(
        (EditorLayerStackView s) =>
            identical(s.document, view.document) && s.focused,
      );
    }

    expect(
      focusedFor(views[0]) || focusedFor(views[1]),
      isFalse,
      reason: 'nothing is focused before the user clicks',
    );

    await tester.tap(find.byType(MonacoEditorView).first);
    await tester.pump();
    expect(focusedFor(views[0]), isTrue);
    expect(focusedFor(views[1]), isFalse);

    await tester.tap(find.byType(MonacoEditorView).last);
    await tester.pump();
    expect(
      focusedFor(views[0]),
      isFalse,
      reason: 'the previous pane rebuilds when focus leaves it',
    );
    expect(focusedFor(views[1]), isTrue);
  });
}
