// Diff editor scrollbar track colour + diff content size (wave172).
//
// Upstream evidence (VS Code bfbf12b35b9 = 1.148.0):
//   * `src/vs/platform/theme/common/colors/miscColors.ts:68-70`:
//       `registerColor('scrollbar.background', null, "Scrollbar track background color.")`
//     (`scrollbars.css:67-69` paints `.monaco-scrollable-element > .scrollbar
//     { background: var(--vscode-scrollbar-background); }`). The diff editor's
//     sub-editors are regular `CodeEditorWidget`s (`diffEditorEditors.ts`),
//     so their scrollbars receive the same theme colour.
//   * `src/vs/editor/browser/widget/diffEditor/components/diffEditorEditors.ts:128-137`:
//       `editor.onDidContentSizeChange(e => {
//          const width = this.original.getContentWidth() + this.modified.getContentWidth()
//            + OverviewRulerFeature.ENTIRE_DIFF_OVERVIEW_WIDTH;
//          this._onDidContentSizeChange.fire({ contentHeight: this.getContentHeight(),
//            contentWidth: width, contentHeightChanged: e.contentHeightChanged,
//            contentWidthChanged: e.contentWidthChanged });
//        })`
//     `getContentHeight()` is `max(modified.getContentHeight(),
//     original.getContentHeight())` (`diffEditorEditors.ts:44-46`);
//     `DiffEditorWidget` re-exports the event (`diffEditorWidget.ts:71`).
//   * `src/vs/editor/browser/widget/diffEditor/features/overviewRulerFeature.ts:25-27`:
//       `private static readonly ONE_OVERVIEW_WIDTH = 15;`
//       `public static readonly ENTIRE_DIFF_OVERVIEW_WIDTH = this.ONE_OVERVIEW_WIDTH * 2;`
//     (`= 30`; `diff_overview_ruler.dart` already pins both constants).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

/// 1000 px wide host so the split layout stays side by side.
Widget _host(Widget child, {double width = 1000, double height = 400}) =>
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

/// 200 rows of 400-char lines: both axes overflow in both split panes.
String _longText() =>
    <String>[for (int i = 0; i < 200; i++) '${'x' * 400} $i'].join('\n');

Finder _bar(String side, Axis axis) => find.byKey(
  ValueKey<String>(
    'diff-${axis == Axis.vertical ? 'vertical' : 'horizontal'}-scrollbar-$side',
  ),
);

EditorScrollbar _widget(WidgetTester tester, String side, Axis axis) =>
    tester.widget<EditorScrollbar>(_bar(side, axis));

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

const Color _track = Color(0x80223344);

SemiCodeTheme _themeWithTrack() => SemiCodeTheme.fromThemeColors(<String, int>{
  'editor.background': 0xFF101820,
  'editor.foreground': 0xFFE0E0E0,
  'scrollbar.background': 0x80223344,
}, fallback: SemiCodeTheme.vs);

Widget _split(SemiCodeTheme? theme, {bool withTrack = true}) => SemiDiffEditor(
  originalText: _longText(),
  modifiedText: _longText(),
  useInlineViewWhenSpaceIsLimited: false,
  theme: theme ?? (withTrack ? _themeWithTrack() : SemiCodeTheme.vs),
  verticalScrollbarVisibility: ScrollbarVisibility.visible,
  horizontalScrollbarVisibility: ScrollbarVisibility.visible,
);

void main() {
  group(
    'diff panes forward scrollbar.background as EditorScrollbar.trackColor',
    () {
      testWidgets(
        'split: all four pane scrollbars carry the theme scrollbar.background',
        (WidgetTester tester) async {
          await tester.pumpWidget(_host(_split(null)));
          await _settle(tester);

          for (final String side in <String>['original', 'modified']) {
            for (final Axis axis in <Axis>[Axis.vertical, Axis.horizontal]) {
              expect(
                _widget(tester, side, axis).trackColor,
                _track,
                reason:
                    '$side $axis scrollbar must receive scrollbar.background',
              );
            }
          }
        },
      );

      testWidgets('inline unified pane scrollbar carries the track colour', (
        WidgetTester tester,
      ) async {
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _longText(),
              modifiedText: _longText(),
              renderSideBySide: false,
              useInlineViewWhenSpaceIsLimited: false,
              theme: _themeWithTrack(),
              verticalScrollbarVisibility: ScrollbarVisibility.visible,
              horizontalScrollbarVisibility: ScrollbarVisibility.visible,
            ),
          ),
        );
        await _settle(tester);

        expect(_widget(tester, 'unified', Axis.vertical).trackColor, _track);
        expect(_widget(tester, 'unified', Axis.horizontal).trackColor, _track);
      });

      testWidgets(
        'true-inline fallback (DiffPane) scrollbar carries the track colour',
        (WidgetTester tester) async {
          await tester.pumpWidget(
            _host(
              SemiDiffEditor(
                originalText: _longText(),
                modifiedText: _longText(),
                renderSideBySide: false,
                useTrueInlineView: true,
                useInlineViewWhenSpaceIsLimited: false,
                theme: _themeWithTrack(),
                verticalScrollbarVisibility: ScrollbarVisibility.visible,
                horizontalScrollbarVisibility: ScrollbarVisibility.visible,
              ),
            ),
          );
          await _settle(tester);

          expect(_widget(tester, 'unified', Axis.vertical).trackColor, _track);
          expect(
            _widget(tester, 'unified', Axis.horizontal).trackColor,
            _track,
          );
        },
      );

      testWidgets(
        'default theme (no scrollbar.background key) keeps trackColor null',
        (WidgetTester tester) async {
          await tester.pumpWidget(_host(_split(null, withTrack: false)));
          await _settle(tester);

          for (final String side in <String>['original', 'modified']) {
            for (final Axis axis in <Axis>[Axis.vertical, Axis.horizontal]) {
              expect(
                _widget(tester, side, axis).trackColor,
                isNull,
                reason:
                    'built-in themes omit the null key → pixel-identical track',
              );
            }
          }
        },
      );
    },
  );

  group('diff content size formulas (diffEditorEditors.ts:44-46,129)', () {
    test(
      'diffContentWidth adds ENTIRE_DIFF_OVERVIEW_WIDTH (30) to both panes',
      () {
        expect(DiffOverviewRuler.entireDiffOverviewWidth, 30);
        expect(
          diffContentWidth(originalContentWidth: 100, modifiedContentWidth: 50),
          180,
          reason: '100 + 50 + 30',
        );
      },
    );

    test('diffContentHeight is the maximum of both panes', () {
      expect(
        diffContentHeight(originalContentHeight: 10, modifiedContentHeight: 20),
        20,
      );
      expect(
        diffContentHeight(originalContentHeight: 30, modifiedContentHeight: 20),
        30,
      );
    });

    test('paneContentWidthFromReportedRow adds scrollBeyondLastColumn and the vertical bar', () {
      // `viewLayout.ts:313-333`: widestRow + 4 * charWidth(8) + vertical(14).
      expect(
        paneContentWidthFromReportedRow(
          reportedRowWidth: 24,
          metrics: _metrics,
          verticalScrollbarSize: 14,
        ),
        70,
      );
    });

    test('estimatedPaneContentWidth matches the ViewLayout content width', () {
      expect(
        estimatedPaneContentWidth(
          lines: const <String>['abc'],
          metrics: _metrics,
          verticalScrollbarSize: 14,
        ),
        70,
        reason: '3 * 8 + 4 * 8 + 14',
      );
      expect(
        estimatedPaneContentWidth(
          lines: const <String>['\tabc'],
          metrics: _metrics,
          verticalScrollbarSize: 14,
          tabSize: 4,
        ),
        3 * 8 + 4 * 8 + 14 + 4 * 8,
        reason: 'tab expands to 4 columns',
      );
    });
  });

  group(
    'SemiDiffEditor reports diff content size through contentSizeHandle',
    () {
      testWidgets(
        'split: contentWidth = original pane width + modified pane width + 30',
        (WidgetTester tester) async {
          final DiffContentSizeHandle handle = DiffContentSizeHandle();
          addTearDown(handle.dispose);
          // Identical short documents: every pane has the same contentWidth.
          const String text = 'abc';
          await tester.pumpWidget(
            _host(
              SemiDiffEditor(
                originalText: text,
                modifiedText: text,
                useInlineViewWhenSpaceIsLimited: false,
                contentSizeHandle: handle,
                theme: _themeWithTrack(),
              ),
            ),
          );
          await _settle(tester);

          final DiffContentSizeChangedEvent? event = handle.current;
          expect(event, isNotNull);
          // Flutter test font advances one em per glyph at the default
          // fontSize 13: widestRow = 3 * 13 = 39; + 4 * 13
          // (scrollBeyondLastColumn) + 14 (verticalScrollbarSize) = 105 per
          // pane; diff = 105 + 105 + 30 = 240.
          const double paneWidth = 3 * 13 + 4 * 13 + 14;
          expect(
            event!.contentWidth,
            closeTo(2 * paneWidth + 30, 0.01),
            reason:
                'original.getContentWidth() + modified.getContentWidth() + '
                'ENTIRE_DIFF_OVERVIEW_WIDTH (30), diffEditorEditors.ts:129',
          );
          expect(handle.isAttached, isTrue);
          expect(event.contentWidthChanged, isTrue);
        },
      );

      testWidgets(
        'contentWidth grows when the modified content becomes wider and a '
        'listener on the handle hears it',
        (WidgetTester tester) async {
          final DiffContentSizeHandle handle = DiffContentSizeHandle();
          addTearDown(handle.dispose);
          final Monaco monaco = Monaco();
          addTearDown(monaco.dispose);
          final MonacoModel a = monaco.createModel(
            id: 'w172-a.txt',
            text: 'abc',
          );
          final MonacoModel b = monaco.createModel(
            id: 'w172-b.txt',
            text: 'abc',
          );
          final MonacoDiffEditor diff = monaco.createDiffEditor(
            original: a,
            modified: b,
          );
          addTearDown(diff.dispose);
          final List<DiffContentSizeChangedEvent> events =
              <DiffContentSizeChangedEvent>[];
          handle.addListener(() => events.add(handle.current!));

          await tester.pumpWidget(
            _host(
              SemiDiffEditor(
                originalText: 'abc',
                modifiedText: 'abc',
                useInlineViewWhenSpaceIsLimited: false,
                originalController: diff.originalController,
                modifiedController: diff.modifiedController,
                scrollState: diff.scrollState,
                contentSizeHandle: handle,
                theme: _themeWithTrack(),
              ),
            ),
          );
          await _settle(tester);
          final double before = handle.current!.contentWidth;
          events.clear();

          // No change → no further content-size event.
          await _settle(tester);
          expect(events, isEmpty);

          // A wider modified line reports a larger diff content width.
          diff.modifiedController.value = 'abcdefghij';
          await _settle(tester);
          await _settle(tester);
          expect(events, isNotEmpty);
          final DiffContentSizeChangedEvent widthEvent = events.firstWhere(
            (DiffContentSizeChangedEvent e) => e.contentWidthChanged,
          );
          expect(widthEvent.contentWidth, greaterThan(before));
          // +7 columns on the modified pane only, at charWidth 13 (test font at
          // the default fontSize 13).
          expect(widthEvent.contentWidth - before, closeTo(7 * 13, 0.01));
          expect(handle.current!.contentWidth, widthEvent.contentWidth);
          expect(handle.isAttached, isTrue);
        },
      );

      testWidgets(
        'contentHeight reports the shared pane content height and its '
        'contentHeightChanged flag',
        (WidgetTester tester) async {
          final DiffContentSizeHandle handle = DiffContentSizeHandle();
          addTearDown(handle.dispose);
          final EditorScrollState scroll = EditorScrollState();
          addTearDown(scroll.dispose);
          await tester.pumpWidget(
            _host(
              SemiDiffEditor(
                originalText: 'a\nb\nc',
                modifiedText: 'a\nb\nc',
                useInlineViewWhenSpaceIsLimited: false,
                scrollState: scroll,
                contentSizeHandle: handle,
                theme: _themeWithTrack(),
              ),
            ),
          );
          await _settle(tester);

          final DiffContentSizeChangedEvent? event = handle.current;
          expect(event, isNotNull);
          expect(event!.contentHeight, closeTo(scroll.contentHeight, 0.01));
          expect(event.contentHeightChanged, isTrue);
        },
      );
    },
  );

  group('MonacoDiffEditor content size facade (DiffEditorWidget.onDidContentSizeChange)', () {
    test('unattached facade: getContentWidth returns 0 + 0 + 30 and '
        'getContentHeight the max of the pane handles (0)', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoModel a = monaco.createModel(id: 'w172-fa.txt', text: 'a');
      final MonacoModel b = monaco.createModel(id: 'w172-fb.txt', text: 'b');
      final MonacoDiffEditor diff = monaco.createDiffEditor(
        original: a,
        modified: b,
      );
      addTearDown(diff.dispose);

      expect(diff.getContentWidth(), 30);
      expect(diff.getContentHeight(), 0);
      expect(diff.onDidContentSizeChange, same(diff.contentSizeHandle));
      expect(diff.contentSizeHandle.current, isNull);
      expect(diff.contentSizeHandle.isAttached, isFalse);
    });

    testWidgets(
      'mounted widget reports to diff.contentSizeHandle and getContentWidth '
      'uses the reported payload',
      (WidgetTester tester) async {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoModel a = monaco.createModel(
          id: 'w172-ca.txt',
          text: 'abc',
        );
        final MonacoModel b = monaco.createModel(
          id: 'w172-cb.txt',
          text: 'abc',
        );
        final MonacoDiffEditor diff = monaco.createDiffEditor(
          original: a,
          modified: b,
        );
        addTearDown(diff.dispose);

        final List<DiffContentSizeChangedEvent> events =
            <DiffContentSizeChangedEvent>[];
        diff.onDidContentSizeChange.addListener(
          () => events.add(diff.contentSizeHandle.current!),
        );

        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: 'abc',
              modifiedText: 'abc',
              useInlineViewWhenSpaceIsLimited: false,
              originalController: diff.originalController,
              modifiedController: diff.modifiedController,
              scrollState: diff.scrollState,
              contentSizeHandle: diff.contentSizeHandle,
              theme: _themeWithTrack(),
            ),
          ),
        );
        await _settle(tester);

        expect(diff.contentSizeHandle.isAttached, isTrue);
        expect(events, isNotEmpty);
        expect(diff.getContentWidth(), events.last.contentWidth);
        const double paneWidth = 3 * 13 + 4 * 13 + 14;
        expect(diff.getContentWidth(), closeTo(2 * paneWidth + 30, 0.01));

        // Detaching the widget stops reports; the latest payload stays
        // readable as the facade's content width.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(diff.contentSizeHandle.isAttached, isFalse);
        expect(diff.getContentWidth(), closeTo(2 * paneWidth + 30, 0.01));
      },
    );
  });
}
