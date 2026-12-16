// ViewLayout is the single vertical authority (WP3 P1/P2).
//
// These pure tests pin:
//   1. the fixed-height geometry (line top/bottom, content height, visible row
//      window, content-y hit testing, reveal offsets) and its O(1) fast path;
//   2. the contract that migrated call sites read that geometry from `ViewLayout`
//      instead of re-deriving `(line - 1) * lineHeight` — including a source grep
//      gate so a new direct call cannot creep back in;
//   3. legacy compatibility: `EditorLineMetrics`' old helpers and
//      `computeRowWindow` are thin wrappers over the same arithmetic.
//
// Widget-level consistency (rows, layer geometry, scroll extent and caret
// reveal) lives in `view_layout_widget_test.dart`.
//
// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_row_window.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

const EditorLineMetrics _paddedMetrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
  paddingTop: 10,
  paddingBottom: 6,
);

Document _doc(int lines) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    sb.write('line $i');
    if (i < lines) sb.write('\n');
  }
  return Document.create(sb.toString());
}

void main() {
  group('ViewLayout — fixed-height geometry', () {
    test('content height and line edges include padding', () {
      final ViewLayout layout = ViewLayout.forRowCount(
        metrics: _paddedMetrics,
        viewLineCount: 50,
        scrollTop: 0,
        viewportHeight: 200,
      );

      expect(layout.defaultLineHeight, 20);
      expect(
        layout.lineHeight,
        20,
        reason: 'legacy alias for defaultLineHeight',
      );
      expect(layout.paddingTop, 10);
      expect(layout.paddingBottom, 6);
      expect(layout.contentHeight, 10 + 50 * 20 + 6);
      expect(layout.lineTop(1), 10);
      expect(layout.lineTop(2), 30);
      expect(layout.lineTop(50), 10 + 49 * 20);
      expect(layout.lineBottom(50), 10 + 50 * 20);
      expect(layout.lineTopExcludingAdjacentZone(2), layout.lineTop(2));
    });

    test('lineHeightFor is uniform on the empty-zone fast path', () {
      final ViewLayout layout = ViewLayout.forRowCount(
        metrics: _metrics,
        viewLineCount: 1000,
        scrollTop: 0,
        viewportHeight: 200,
      );
      for (final int line in <int>[1, 2, 17, 500, 1000]) {
        expect(layout.lineHeightFor(line), 20);
        expect(layout.lineBottom(line) - layout.lineTop(line), 20);
      }
    });

    test('content-y maps back to the row that contains it', () {
      final ViewLayout layout = ViewLayout.forRowCount(
        metrics: _paddedMetrics,
        viewLineCount: 50,
        scrollTop: 0,
        viewportHeight: 200,
      );

      // Padding top is rows 0..10 in content space.
      expect(layout.lineAtContentY(9.9), isNull);
      expect(layout.lineNumberAtContentY(9.9), 1);
      expect(layout.locateContentY(9.9).inPadding, isTrue);
      expect(layout.locateContentY(9.9).viewLine, isNull);
      expect(layout.locateContentY(9.9).height, 10);

      // Row 1 occupies [10, 30), row 2 [30, 50).
      expect(layout.lineAtContentY(10), 1);
      expect(layout.lineAtContentY(29.9), 1);
      expect(layout.lineAtContentY(30), 2);
      expect(layout.lineNumberAtContentY(30), 2);
      final hit = layout.locateContentY(35);
      expect(hit.viewLine, 2);
      expect(hit.inPadding, isFalse);
      expect(hit.top, 30);
      expect(hit.height, 20);

      // The last row ends at lineBottom(50); the bottom padding follows.
      expect(layout.lineAtContentY(layout.lineBottom(50) - 0.1), 50);
      expect(layout.lineAtContentY(layout.lineBottom(50)), isNull);
      final paddingHit = layout.locateContentY(layout.lineBottom(50) + 2);
      expect(paddingHit.inPadding, isTrue);
      expect(paddingHit.viewLine, isNull);
      expect(paddingHit.top, layout.lineBottom(50));
      expect(paddingHit.height, 6);
    });

    test('without padding row 1 starts at content y=0', () {
      final ViewLayout layout = ViewLayout.forRowCount(
        metrics: _metrics,
        viewLineCount: 100,
        scrollTop: 0,
        viewportHeight: 200,
      );
      expect(layout.lineAtContentY(0), 1);
      expect(layout.lineNumberAtContentY(0), 1);
      expect(
        layout.lineNumberAtContentY(-20),
        1,
        reason: 'clamped like the legacy helper',
      );
      expect(layout.lineAtContentY(-0.1), isNull);
      expect(layout.locateContentY(-0.1).inPadding, isTrue);
      expect(layout.lineAtContentY(2000), isNull);
      expect(layout.locateContentY(2000).inPadding, isTrue);
    });

    test('an empty view line count has an empty window and no hit row', () {
      final ViewLayout layout = ViewLayout.forRowCount(
        metrics: _metrics,
        viewLineCount: 0,
        scrollTop: 0,
        viewportHeight: 200,
      );
      expect(layout.visibleRowRange, (startLineNumber: 1, endLineNumber: 1));
      expect(layout.window_.builtCount, 0);
      expect(layout.lineAtContentY(0), isNull);
      expect(layout.locateContentY(0).inPadding, isTrue);
    });
  });

  group('ViewLayout — visible band and fast path', () {
    test('the visible band matches the row window', () {
      final ViewLayout layout = ViewLayout.forRowCount(
        metrics: _metrics,
        viewLineCount: 1000,
        scrollTop: 1000,
        viewportHeight: 200,
        overscanRows: 2,
      );

      expect(layout.firstVisibleLine, 51);
      expect(layout.lastVisibleLine, 60);
      expect(layout.firstBuiltLine, 49);
      expect(layout.lastBuiltLine, 62);
      expect(layout.visibleRowRange, (startLineNumber: 51, endLineNumber: 60));
      expect(layout.viewportData.firstVisible, 51);
      expect(layout.viewportData.lastVisible, 60);
      expect(layout.viewportData.top, 0);
      expect(layout.viewportData.bottom, 200);
      expect(layout.viewportData.firstLineDeltaTop, 0);
      expect(layout.viewportData.contentHeight, 20000);
      expect(layout.maxScrollTop, 19800);
    });

    test('a partial scroll makes the first visible line start above the viewport', () {
      final ViewLayout layout = ViewLayout.forRowCount(
        metrics: _metrics,
        viewLineCount: 1000,
        scrollTop: 1010,
        viewportHeight: 200,
      );
      // 1010 / 20 = 50.5 -> row 51; content y 1000 is 10px above the viewport.
      expect(layout.firstVisibleLine, 51);
      expect(layout.viewportData.top, -10);
      expect(layout.viewportData.firstLineDeltaTop, -10);
      // (1010 + 200) / 20 = 60.5 -> ceil 61.
      expect(layout.lastVisibleLine, 61);
      expect(layout.viewportData.bottom, 210);
    });

    test('vertical offsets are scroll-relative and invertible', () {
      final ViewLayout layout = ViewLayout.forRowCount(
        metrics: _metrics,
        viewLineCount: 100,
        scrollTop: 100,
        viewportHeight: 200,
      );
      expect(layout.verticalOffsetForLine(1), -100);
      expect(layout.verticalOffsetForLine(6), 0);
      expect(layout.contentOffsetForLine(6), 100);
      expect(layout.lineNumberAtVerticalOffset(0), 6);
      expect(layout.lineNumberAtVerticalOffset(20), 7);
      expect(
        layout.lineNumberAtVerticalOffset(1e9),
        100,
        reason: 'clamped to the document',
      );
    });

    test('100k lines stay O(1) per frame with no zones', () {
      final Stopwatch stopwatch = Stopwatch()..start();
      ViewLayout? last;
      for (int i = 0; i < 2000; i++) {
        last = ViewLayout.forRowCount(
          metrics: _metrics,
          viewLineCount: 100000,
          scrollTop: i * 7.0,
          viewportHeight: 600,
          overscanRows: 2,
        );
        // Force the window arithmetic each iteration.
        expect(last.window_.builtCount, lessThanOrEqualTo(40));
      }
      stopwatch.stop();

      expect(last, isNotNull);
      expect(last!.contentHeight, 2000000);
      expect(last.window_.totalLines, 100000);
      expect(
        stopwatch.elapsedMilliseconds,
        lessThan(2000),
        reason: 'fixed-height layout must not scale with document size',
      );
    });

    test('lineCountForViewportHeight is the shared paging division', () {
      final ViewLayout layout = ViewLayout.forRowCount(
        metrics: _metrics,
        viewLineCount: 100,
        scrollTop: 0,
        viewportHeight: 200,
      );
      expect(layout.lineCountForViewportHeight(200), 10);
      expect(layout.lineCountForViewportHeight(210), 10);
      expect(layout.lineCountForViewportHeight(0), 0);
      expect(
        ViewLayout.forRowCount(
          metrics: const EditorLineMetrics(
            fontSize: 14,
            lineHeight: 0,
            charWidth: 8,
            letterSpacing: 0,
          ),
          viewLineCount: 1,
          scrollTop: 0,
          viewportHeight: 200,
        ).lineCountForViewportHeight(200),
        0,
      );
    });
  });

  group('ViewLayout — reveal and relayout', () {
    test('scrollOffsetToRevealLine is the legacy reveal rule', () {
      final ViewLayout layout = ViewLayout.forRowCount(
        metrics: _metrics,
        viewLineCount: 100,
        scrollTop: 100,
        viewportHeight: 200,
      );
      expect(layout.scrollOffsetToReveal(6), isNull);
      expect(layout.scrollOffsetToRevealLine(6), isNull);
      expect(
        layout.scrollOffsetToRevealLine(3),
        40,
        reason: 'scroll up to the line top',
      );
      expect(
        layout.scrollOffsetToRevealLine(20),
        200,
        reason: 'line 20 bottom 400 minus viewport 200',
      );
      expect(layout.scrollOffsetForLineTop(6), 100);
    });

    test('scrollOffsetToRevealRange follows minimum-scrolling semantics', () {
      ViewLayout layout({double scrollTop = 0}) => ViewLayout.forRowCount(
        metrics: _metrics,
        viewLineCount: 100,
        scrollTop: scrollTop,
        viewportHeight: 200,
      );

      // Already visible.
      expect(layout().scrollOffsetToRevealRange(1, 5), isNull);
      // Below the viewport: scroll just enough to show the range's bottom.
      expect(layout().scrollOffsetToRevealRange(10, 12), 40);
      expect(
        layout(scrollTop: 100).scrollOffsetToRevealRange(2, 3),
        20,
        reason: 'range above the viewport: scroll to its top',
      );
      // Taller than the viewport: reveal the top edge.
      expect(layout(scrollTop: 100).scrollOffsetToRevealRange(1, 20), 0);
      expect(
        layout(scrollTop: 0).scrollOffsetToRevealRange(1, 20),
        isNull,
        reason: 'already at its top edge',
      );
      expect(layout().scrollOffsetToRevealRange(50, 60), 980);
      // Clamps both ends into the document.
      expect(layout(scrollTop: 100).scrollOffsetToRevealRange(-10, 200), 0);
    });

    test('relayout only when pixels would change', () {
      final ViewLayout base = ViewLayout.forRowCount(
        metrics: _metrics,
        viewLineCount: 1000,
        scrollTop: 0,
        viewportHeight: 200,
      );

      expect(base.needsRelayoutComparedTo(null), isTrue);
      expect(
        base.needsRelayoutComparedTo(
          ViewLayout.forRowCount(
            metrics: _metrics,
            viewLineCount: 1000,
            scrollTop: 1,
            viewportHeight: 200,
          ),
        ),
        isFalse,
        reason: 'a sub-row scroll stays inside the built band',
      );
      expect(
        base.needsRelayoutComparedTo(
          ViewLayout.forRowCount(
            metrics: _metrics,
            viewLineCount: 1000,
            scrollTop: 20,
            viewportHeight: 200,
          ),
        ),
        isTrue,
      );
      expect(
        base.needsRelayoutComparedTo(
          ViewLayout.forRowCount(
            metrics: const EditorLineMetrics(
              fontSize: 14,
              lineHeight: 21,
              charWidth: 8,
              letterSpacing: 0,
            ),
            viewLineCount: 1000,
            scrollTop: 0,
            viewportHeight: 200,
          ),
        ),
        isTrue,
        reason: 'line height change',
      );
      expect(
        base.needsRelayoutComparedTo(
          ViewLayout.forRowCount(
            metrics: _metrics,
            viewLineCount: 1000,
            scrollTop: 0,
            viewportHeight: 240,
          ),
        ),
        isTrue,
        reason: 'viewport height change',
      );
      expect(
        base.needsRelayoutComparedTo(
          ViewLayout.forRowCount(
            metrics: _metrics,
            viewLineCount: 1000,
            scrollTop: 0,
            viewportHeight: 200,
            overscanRows: 4,
          ),
        ),
        isTrue,
        reason: 'built band changes',
      );
      expect(
        base.needsRelayoutComparedTo(
          ViewLayout.forRowCount(
            metrics: _metrics,
            viewLineCount: 999,
            scrollTop: 0,
            viewportHeight: 200,
          ),
        ),
        isTrue,
        reason: 'row count change',
      );
    });

    test(
      'folding changes content height and reveal maps through the view model',
      () {
        final Document doc = _doc(50);
        final TextModel model = TextModel.wrap(doc);
        final ViewModel viewModel = ViewModel(model);
        addTearDown(() {
          viewModel.dispose();
          model.dispose();
        });

        viewModel.setCollapsedRegions(<FoldingRegion>[
          const FoldingRegion(startLine: 10, endLine: 40),
        ]);

        final ViewLayout layout = ViewLayout.compute(
          metrics: _metrics,
          viewModel: viewModel,
          scrollTop: 0,
          viewportHeight: 200,
        );

        // 50 model lines - 31 hidden + 1 fold head = 20 view lines.
        expect(layout.viewLineCount, 20);
        expect(layout.contentHeight, 400);
        expect(layout.window_.totalLines, 20);

        // Model line 50 is view line 20; revealing it needs 20*20 - 200.
        final int viewLine = viewModel.modelToViewLine(50, 1);
        expect(viewLine, 20);
        expect(layout.scrollOffsetToRevealLine(viewLine), 200);
      },
    );
  });

  group('ViewLayout — legacy compatibility', () {
    test('EditorLineMetrics helpers delegate to the same arithmetic', () {
      final List<EditorLineMetrics> metricsList = <EditorLineMetrics>[
        _metrics,
        _paddedMetrics,
      ];
      for (final EditorLineMetrics metrics in metricsList) {
        for (final int total in <int>[0, 1, 3, 1000]) {
          for (final double height in <double>[0, 40, 200]) {
            for (final double scroll in <double>[-50, 0, 10, 1000, 10000]) {
              final ViewLayout layout = ViewLayout.forRowCount(
                metrics: metrics,
                viewLineCount: total,
                scrollTop: scroll,
                viewportHeight: height,
                overscanRows: 2,
              );

              expect(
                layout.visibleRowRange,
                metrics.visibleRowRange(
                  scrollTop: scroll,
                  viewportHeight: height,
                  totalLines: total,
                ),
              );
              expect(layout.contentHeight, metrics.contentHeight(total));
              for (final int line in <int>[0, 1, 2, 50, 1001]) {
                expect(layout.lineTop(line), metrics.rowTop(line));
              }
              for (final double y in <double>[-5, 0, 10, 19.9, 20, 1000]) {
                expect(
                  layout.lineNumberAtContentY(y),
                  metrics.rowAtContentY(y),
                );
              }
            }
          }
        }
      }
    });

    test('computeRowWindow returns exactly the ViewLayout window', () {
      for (final double scroll in <double>[0, 1, 10, 100, 1000, 10000]) {
        final ViewLayout layout = ViewLayout.forRowCount(
          metrics: _paddedMetrics,
          viewLineCount: 1000,
          scrollTop: scroll,
          viewportHeight: 200,
          overscanRows: 2,
        );
        final EditorRowWindow legacy = computeRowWindow(
          metrics: _paddedMetrics,
          scrollTop: scroll,
          viewportHeight: 200,
          totalLines: 1000,
          overscanRows: 2,
        );
        expect(legacy.firstVisible, layout.window_.firstVisible);
        expect(legacy.lastVisible, layout.window_.lastVisible);
        expect(legacy.firstBuilt, layout.window_.firstBuilt);
        expect(legacy.lastBuilt, layout.window_.lastBuilt);
        expect(legacy.builtTop, layout.window_.builtTop);
        expect(legacy.builtBottom, layout.window_.builtBottom);
      }
    });
  });

  group('ViewLayout — grep gate', () {
    String source(String file) =>
        File('lib/src/monaco/editor_view/$file').readAsStringSync();

    test('migrated call sites no longer derive vertical geometry themselves', () {
      // Remaining fixed-height formulas live in ViewLayout only.
      const List<String> forbidden = <String>[
        'metrics.rowTop',
        'metrics.rowAtContentY',
        'metrics.visibleRowRange',
        'metrics.contentHeight',
        'LayerGeometryFromScroll',
      ];

      for (final String file in <String>[
        'monaco_editor_view.dart',
        'editor_viewport.dart',
        'editor_row_window.dart',
        'editor_lines_viewport.dart',
      ]) {
        final String text = source(file);
        for (final String token in forbidden) {
          expect(
            text.contains(token),
            isFalse,
            reason:
                '$file must read vertical geometry from ViewLayout, '
                'but still contains "$token"',
          );
        }
      }

      // `EditorLinesViewport.fromMetrics` is a compatibility constructor whose
      // whole job is "use this metrics' fixed height"; every other migrated file
      // must ask the layout even for the default height.
      for (final String file in <String>[
        'monaco_editor_view.dart',
        'editor_viewport.dart',
        'editor_row_window.dart',
      ]) {
        expect(
          source(file).contains('metrics.lineHeight'),
          isFalse,
          reason: '$file must read the row height from ViewLayout',
        );
      }

      // The viewport and the assembled view must not rebuild the old ad-hoc
      // window either; they read `layout.window_` / `layout.firstBuiltLine`.
      for (final String file in <String>[
        'monaco_editor_view.dart',
        'editor_viewport.dart',
      ]) {
        expect(
          source(file).contains('computeRowWindow('),
          isFalse,
          reason:
              '$file should materialise rows from ViewLayout, not '
              'computeRowWindow',
        );
      }
    });

    test('migrated call sites actually go through ViewLayout', () {
      expect(
        source('monaco_editor_view.dart'),
        contains('ViewLayout.forRowCount'),
      );
      expect(source('monaco_editor_view.dart'), contains('layout: layout'));
      expect(source('monaco_editor_view.dart'), contains('layout.lineTop'));
      expect(
        source('editor_viewport.dart'),
        contains('ViewLayout.forRowCount'),
      );
      expect(source('editor_viewport.dart'), contains('layout.lineTop(row)'));
      expect(
        source('editor_row_window.dart'),
        contains('ViewLayout.forRowCount'),
      );
      expect(
        source('editor_row_window.dart'),
        contains('ViewLayout.fixedRowTop'),
      );
      expect(
        source('editor_lines_viewport.dart'),
        contains('parentData.height'),
      );
    });

    test(
      'EditorLineMetrics keeps only deprecated wrappers over ViewLayout',
      () {
        final String text = source('editor_line_metrics.dart');
        expect(text, contains('@Deprecated'));
        expect(text, contains('ViewLayout.fixedVisibleRowRange'));
        expect(text, contains('ViewLayout.fixedContentHeight'));
        expect(text, contains('ViewLayout.fixedRowTop'));
        expect(text, contains('ViewLayout.fixedRowAtContentY'));
        expect(
          text.contains('(lineNumber - 1) * lineHeight'),
          isFalse,
          reason: 'the fixed-height row formula lives in ViewLayout',
        );
        expect(
          text.contains('(contentTop / lineHeight)'),
          isFalse,
          reason: 'the visible-row formula lives in ViewLayout',
        );
      },
    );

    test('the fixed-height row formulas exist in ViewLayout only', () {
      final String text = source('view_layout.dart');
      expect(text, contains('paddingTop + (viewLineNumber - 1) * lineHeight'));
      expect(
        text,
        contains('paddingTop + totalLines * lineHeight + paddingBottom'),
      );
      expect(text, contains('static int fixedRowAtContentY'));
      expect(
        text,
        contains('static ({int startLineNumber, int endLineNumber})'),
      );
    });
  });
}
