// A tracked folding model driving the view.
//
// The chain worth proving: `FoldingModel` (tracked decorations) → `ViewModel` projection
// → rendered rows. Each link is tested on its own elsewhere; this test exists because the
// links can be individually correct and still not be connected.
//
// The scenario is the one that separates a tracked model from a static line list: fold a
// body, insert a line above it, and check the fold still covers the same text.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/textbuffer.dart'
    show FoldingModel, FoldingRegion;
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Widget _host(Widget child, {double width = 600, double height = 300}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

/// The rendered rows' text, in vertical order.
List<String> _rowTexts(WidgetTester tester) {
  final List<(double, String)> positioned = <(double, String)>[];
  for (final EditorLineWidget w
      in tester.widgetList<EditorLineWidget>(find.byType(EditorLineWidget))) {
    final EditorLineSlot slot = tester.widget<EditorLineSlot>(
      find.ancestor(of: find.byWidget(w), matching: find.byType(EditorLineSlot)),
    );
    positioned.add((slot.offsetY, w.line.text));
  }
  positioned.sort(((double, String) a, (double, String) b) =>
      a.$1.compareTo(b.$1));
  return positioned.map(((double, String) e) => e.$2).toList();
}

void _edit(Document doc, int line, String text) {
  doc.applyEdits(<ValidAnnotatedEditOperation>[
    ValidAnnotatedEditOperation(
      null,
      Range(line, 1, line, 1),
      text,
      false,
      false,
      false,
    ),
  ]);
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('collapsing through the model hides the body',
      (WidgetTester tester) async {
    final Document doc = Document.create('fn {\n  a\n  b\n}\nz');
    final FoldingModel folds = FoldingModel(doc);
    addTearDown(() {
      folds.dispose();
      doc.dispose();
    });

    // Declare lines 1..4 as foldable. `SemiCodeView` builds the projection from the
    // model, so nothing is hidden yet.
    folds.setRegions(const <FoldingRegion>[
      FoldingRegion(startLine: 1, endLine: 4),
    ]);

    await tester.pumpWidget(_host(SemiCodeView(
      text: doc.getValue(),
      foldingModel: folds,
    )));
    expect(_rowTexts(tester), <String>['fn {', '  a', '  b', '}', 'z']);

    // Collapse it. The widget re-reads the model on build, so a plain pump suffices.
    folds.setCollapsed(1, collapsed: true);
    await tester.pumpWidget(_host(SemiCodeView(
      text: doc.getValue(),
      foldingModel: folds,
    )));
    await tester.pump();

    expect(_rowTexts(tester), <String>['fn {', 'z'],
        reason: 'lines 2..4 must be hidden, leaving the head and the tail');
  });

  testWidgets('the fold follows text inserted above it',
      (WidgetTester tester) async {
    final Document doc = Document.create('fn {\n  a\n  b\n}\nz');
    final FoldingModel folds = FoldingModel(doc);
    addTearDown(() {
      folds.dispose();
      doc.dispose();
    });

    folds.setRegions(const <FoldingRegion>[
      FoldingRegion(startLine: 1, endLine: 4),
    ]);
    folds.setCollapsed(1, collapsed: true);

    // Insert a line above the fold. A static line list would leave the fold on line 1 and
    // hide the wrong rows; the tracked decoration moves to line 2 and keeps covering
    // `fn {` .. `}`.
    _edit(doc, 1, 'header\n');

    await tester.pumpWidget(_host(SemiCodeView(
      text: doc.getValue(),
      foldingModel: folds,
    )));
    await tester.pump();

    expect(_rowTexts(tester), <String>['header', 'fn {', 'z'],
        reason: 'the fold moved down with its text, so `header` is visible and the '
            'body is still hidden');
  });

  testWidgets('expanding restores the body', (WidgetTester tester) async {
    final Document doc = Document.create('fn {\n  a\n}\nz');
    final FoldingModel folds = FoldingModel(doc);
    addTearDown(() {
      folds.dispose();
      doc.dispose();
    });

    folds.setRegions(const <FoldingRegion>[
      FoldingRegion(startLine: 1, endLine: 3),
    ]);
    folds.setCollapsed(1, collapsed: true);

    Future<void> pump() async {
      await tester.pumpWidget(_host(SemiCodeView(
        text: doc.getValue(),
        foldingModel: folds,
      )));
      await tester.pump();
    }

    await pump();
    expect(_rowTexts(tester), <String>['fn {', 'z']);

    folds.setCollapsed(1, collapsed: false);
    await pump();
    expect(_rowTexts(tester), <String>['fn {', '  a', '}', 'z']);
  });

  testWidgets('a static folds list still works', (WidgetTester tester) async {
    // Callers that never edit can pass a plain list and skip the model.
    await tester.pumpWidget(_host(const SemiCodeView(
      text: 'a\nb\nc\nd',
      folds: <FoldingRegion>[FoldingRegion(startLine: 1, endLine: 3, isCollapsed: true)],
    )));
    await tester.pump();

    expect(_rowTexts(tester), <String>['a', 'd']);
  });
}
