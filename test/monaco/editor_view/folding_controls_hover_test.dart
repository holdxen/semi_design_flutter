// `editor.showFoldingControls` gutter-icon visibility, derived from upstream
// `src/vs/editor/contrib/folding/browser/foldingDecorations.ts` and
// `folding.css`:
//
//  * `never`    — no folding control is rendered at all (collapsed ranges still
//                 hide their lines);
//  * `mouseover`— collapsed icons are always opaque, expanded icons appear
//                 while the pointer is over the gutter (`.margin-view-overlays:hover`);
//  * `always`   — every foldable range shows its icon.
//
// The port renders the icon into the gutter overlay and expresses the CSS
// `opacity` rule through `Opacity`; these tests pin the per-option decision.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

int _rowCount(WidgetTester tester) =>
    tester.widgetList(find.byType(EditorLineWidget)).length;

double _foldIconOpacity(WidgetTester tester, int startLine) {
  final Finder opacity = find.byKey(
    ValueKey<String>('monaco-fold-toggle-visible-$startLine'),
  );
  if (opacity.evaluate().isEmpty) return -1;
  return tester.widget<Opacity>(opacity).opacity;
}

/// Moves the mouse to [position] (no button pressed) so the gutter
/// `MouseRegion` sees an enter/exit.
Future<void> _hover(
  WidgetTester tester,
  Offset position,
) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(pointer.hover(position));
  await tester.pump();
}

const List<FoldingRegion> _regions = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 3),
  FoldingRegion(startLine: 5, endLine: 6, isCollapsed: true),
];

class _Harness {
  _Harness(
    this.tester, {
    MonacoEditorOptions? options,
  }) : controller = MonacoEditorController(
         text: 'a\nb\nc\nd\ne\nf\ng\nh',
         options: options,
       ) {
    addTearDown(controller.dispose);
  }

  final WidgetTester tester;
  final MonacoEditorController controller;

  Future<void> pump() async {
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, foldingRegions: _regions),
      ),
    );
    await tester.pump();
  }
}

void main() {
  testWidgets('mouseover hides expanded icons until the gutter is hovered', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    await harness.pump();

    expect(
      _foldIconOpacity(tester, 1),
      0,
      reason: 'expanded icons are hidden by default (CSS opacity: 0)',
    );
    expect(
      _foldIconOpacity(tester, 5),
      1,
      reason: 'collapsed icons are always visible',
    );
    expect(_rowCount(tester), 7, reason: 'the collapsed 5..6 hides line 6');

    await _hover(
      tester,
      tester.getCenter(find.byKey(const ValueKey<String>('monaco-fold-toggle-1'))),
    );
    expect(
      _foldIconOpacity(tester, 1),
      1,
      reason: '`.margin-view-overlays:hover .codicon` reveals expanded icons',
    );
    expect(_foldIconOpacity(tester, 5), 1);

    // Leave the gutter: the expanded icon hides again.
    final Offset topLeft = tester.getTopLeft(find.byType(SemiCodeEditor));
    await _hover(tester, topLeft + const Offset(300, 60));
    expect(
      _foldIconOpacity(tester, 1),
      0,
      reason: 'leaving the gutter restores the hidden state',
    );
  });

  testWidgets('always keeps every icon visible', (WidgetTester tester) async {
    final _Harness harness = _Harness(
      tester,
      options: MonacoEditorOptions(
        showFoldingControls: MonacoShowFoldingControls.always,
      ),
    );
    await harness.pump();

    expect(_foldIconOpacity(tester, 1), 1);
    expect(_foldIconOpacity(tester, 5), 1);
    expect(_rowCount(tester), 7);
  });

  testWidgets('never renders no folding control but keeps collapsed ranges', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      tester,
      options: MonacoEditorOptions(
        showFoldingControls: MonacoShowFoldingControls.never,
      ),
    );
    await harness.pump();

    expect(
      find.byKey(const ValueKey<String>('monaco-fold-toggle-1')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-fold-toggle-5')),
      findsNothing,
    );
    expect(
      _rowCount(tester),
      7,
      reason: '`never` hides the icons, not the collapsed ranges',
    );
  });

  testWidgets('folding: false renders no folding control either', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      tester,
      options: MonacoEditorOptions(folding: false),
    );
    await harness.pump();

    expect(find.byKey(const ValueKey<String>('monaco-fold-toggle-1')), findsNothing);
    expect(_rowCount(tester), 8, reason: 'folding off expands every range');
  });

  testWidgets('changing showFoldingControls rebuilds the icon visibility', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    await harness.pump();
    expect(_foldIconOpacity(tester, 1), 0);

    harness.controller.options = harness.controller.options.copyWith(
      showFoldingControls: MonacoShowFoldingControls.always,
    );
    await tester.pump();
    expect(_foldIconOpacity(tester, 1), 1);

    harness.controller.options = harness.controller.options.copyWith(
      showFoldingControls: MonacoShowFoldingControls.never,
    );
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('monaco-fold-toggle-1')), findsNothing);
  });
}
