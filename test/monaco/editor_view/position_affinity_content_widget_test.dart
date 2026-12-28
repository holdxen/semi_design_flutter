// Upstream-derived tests for `PositionAffinity.leftOfInjectedText` on content
// widget placement (`contentWidgets.ts:432`).
//
// Upstream references (VS Code HEAD bfbf12b35b9, 1.148.0):
//   * `editor/common/model.ts:1466-1487` (`PositionAffinity`: `Left = 0`,
//     `Right = 1`, `None = 2`, `LeftOfInjectedText = 3`,
//     `RightOfInjectedText = 4`);
//   * `editor/common/standalone/standaloneEnums.ts:814-833` (public standalone
//     enum with the same numeric values);
//   * `editor/browser/viewParts/contentWidgets/contentWidgets.ts`:
//     `_setPosition` :272-291 (`convertModelPositionToViewPosition(
//     validModelPosition, affinity ?? undefined)`), `_getAnchorsCoordinates` /
//     `getCoordinates` :415-438 (passes `viewPosition` into `getCoordinates`,
//     so `position.column === 1` is the VIEW position column; `left` in
//     `AnchorCoordinate` is content-space x before `ctx.scrollLeft` is
//     subtracted in `_layoutBoxInViewport` :338-342 and `_layoutBoxInPage`
//     :384);
//   * `editor/contrib/inlineCompletions/browser/hintsWidget/
//     inlineCompletionsHintsWidget.ts:315-323` (`LeftOfInjectedText`).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart'
    show MonacoWrappingIndent;
import 'package:semi_design_flutter/src/monaco/editor_view/content_widgets.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_zones.dart'
    show PositionAffinity, ViewZoneSpec;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/line_injected_text.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 14,
  letterSpacing: 0,
);

ViewLayout _layoutFor(
  ViewModel? viewModel,
  int rowCount, {
  double scrollTop = 0,
  double viewportHeight = 400,
}) {
  return viewModel != null
      ? ViewLayout.compute(
          metrics: _metrics,
          viewModel: viewModel,
          scrollTop: scrollTop,
          viewportHeight: viewportHeight,
          overscanRows: 2,
        )
      : ViewLayout.forRowCount(
          metrics: _metrics,
          viewLineCount: rowCount,
          scrollTop: scrollTop,
          viewportHeight: viewportHeight,
          overscanRows: 2,
        );
}

ContentWidgetViewportGeometry _geometry(
  Document doc, {
  ViewModel? viewModel,
  double scrollLeft = 0,
  double contentLeft = 0,
  double viewportWidth = 400,
  double viewportHeight = 400,
  double Function(int viewLine, int viewColumn)? columnOffset,
}) {
  return ContentWidgetViewportGeometry(
    layout: _layoutFor(viewModel, doc.getLineCount()),
    document: doc,
    viewModel: viewModel,
    scrollLeft: scrollLeft,
    viewportWidth: viewportWidth,
    viewportHeight: viewportHeight,
    columnOffset:
        columnOffset ?? (int vl, int vc) => (vc - 1) * _metrics.charWidth,
    typicalFullwidthCharacterWidth: _metrics.charWidth,
    contentLeft: contentLeft,
  );
}

EditorContentWidgetPosition _pos(
  Position? position, {
  Position? secondaryPosition,
  PositionAffinity? affinity,
  List<ContentWidgetPositionPreference> preference =
      const <ContentWidgetPositionPreference>[
        ContentWidgetPositionPreference.above,
        ContentWidgetPositionPreference.below,
      ],
}) {
  return EditorContentWidgetPosition(
    position: position,
    secondaryPosition: secondaryPosition,
    preference: preference,
    positionAffinity: affinity,
  );
}

void main() {
  group('PositionAffinity enum and position model', () {
    test(
      'enum indices for left/right unchanged; leftOfInjectedText appended',
      () {
        expect(PositionAffinity.values, <PositionAffinity>[
          PositionAffinity.left,
          PositionAffinity.right,
          PositionAffinity.leftOfInjectedText,
        ]);
        expect(PositionAffinity.left.index, 0);
        expect(PositionAffinity.right.index, 1);
        expect(PositionAffinity.leftOfInjectedText.index, 2);
      },
    );

    test('EditorContentWidgetPosition round-trip with leftOfInjectedText', () {
      const EditorContentWidgetPosition original = EditorContentWidgetPosition(
        position: Position(3, 7),
        secondaryPosition: Position(3, 12),
        preference: <ContentWidgetPositionPreference>[
          ContentWidgetPositionPreference.above,
        ],
        positionAffinity: PositionAffinity.leftOfInjectedText,
      );
      const EditorContentWidgetPosition same = EditorContentWidgetPosition(
        position: Position(3, 7),
        secondaryPosition: Position(3, 12),
        preference: <ContentWidgetPositionPreference>[
          ContentWidgetPositionPreference.above,
        ],
        positionAffinity: PositionAffinity.leftOfInjectedText,
      );
      expect(original, same);
      expect(original.hashCode, same.hashCode);
      expect(original.copyWith(), original);
      expect(
        original.copyWith().positionAffinity,
        PositionAffinity.leftOfInjectedText,
      );
      final EditorContentWidgetPosition moved = original.copyWith(
        positionAffinity: PositionAffinity.left,
      );
      expect(moved.positionAffinity, PositionAffinity.left);
      expect(moved, isNot(original));
      expect(
        original.toString(),
        contains('positionAffinity: PositionAffinity.leftOfInjectedText'),
      );
    });

    test('view zone default affinity and left/right resolution unchanged', () {
      const ViewZoneSpec defaultZone = ViewZoneSpec(id: 'z', afterModelLine: 1);
      expect(defaultZone.affinity, PositionAffinity.left);
      // View zones resolve `affinity == right` locally (`view_layout.dart`);
      // `leftOfInjectedText` is non-right so it keeps left wrap ownership.
      expect(defaultZone.affinity == PositionAffinity.right, isFalse);
      expect(
        PositionAffinity.leftOfInjectedText == PositionAffinity.right,
        isFalse,
      );
    });
  });

  group('contentWidgets.ts:432 column==1 left-alignment rule', () {
    test('unwrapped column 1 with non-zero horizontal left and scrollLeft', () {
      final Document doc = Document.create('    foo\nbar');
      // Column 1 has content-space x = 20 (e.g. leading :before content before
      // the view column 1 glyph offset), mimicking horizontalPosition.left.
      double offsetWithBefore(int vl, int vc) =>
          (vc == 1 ? 20.0 : 20.0 + (vc - 1) * _metrics.charWidth);

      final ContentWidgetViewportGeometry plain = _geometry(
        doc,
        columnOffset: offsetWithBefore,
      );
      final EditorContentWidgetPosition p = _pos(
        const Position(1, 1),
        affinity: null,
      );
      expect(plain.primaryAnchor(p)!.left, 20.0);

      // Other affinities (including left/right) never force left = 0.
      for (final PositionAffinity? affinity in <PositionAffinity?>[
        PositionAffinity.left,
        PositionAffinity.right,
      ]) {
        final EditorContentWidgetPosition pos = _pos(
          const Position(1, 1),
          affinity: affinity,
        );
        expect(plain.primaryAnchor(pos)!.left, 20.0);
        final ContentWidgetPlacement? placement = plain.place(
          position: pos,
          widgetSize: const Size(40, 18),
          allowEditorOverflow: true,
        );
        expect(placement!.left, 20.0);
      }

      final ContentWidgetViewportGeometry leftOf = _geometry(
        doc,
        columnOffset: offsetWithBefore,
      );
      final EditorContentWidgetPosition leftOfPos = _pos(
        const Position(1, 1),
        affinity: PositionAffinity.leftOfInjectedText,
      );
      // scrollLeft == 0 -> anchor left 0 (content-space 0 == viewport-local 0).
      expect(leftOf.primaryAnchor(leftOfPos)!.left, 0.0);
      final ContentWidgetPlacement? leftOfPlacement = leftOf.place(
        position: leftOfPos,
        widgetSize: const Size(40, 18),
        allowEditorOverflow: true,
      );
      expect(leftOfPlacement!.left, 0.0);

      // With scrollLeft = 30 and contentLeft = 12 (overflow `_layoutBoxInPage`):
      // upstream anchor.left = 0 -> 0 - ctx.scrollLeft + contentLeft.
      final ContentWidgetViewportGeometry scrolled = _geometry(
        doc,
        scrollLeft: 30,
        contentLeft: 12,
        columnOffset: offsetWithBefore,
      );
      expect(scrolled.primaryAnchor(leftOfPos)!.left, -30.0);
      final ContentWidgetPlacement? overflowPlacement = scrolled.place(
        position: leftOfPos,
        widgetSize: const Size(40, 18),
        allowEditorOverflow: true,
      );
      expect(overflowPlacement!.left, 12.0 - 30.0);

      // Non-overflow `_layoutBoxInViewport` clamps content-space `0` to
      // `ctx.scrollLeft`, which is viewport-local 0.
      final ContentWidgetPlacement? viewportPlacement = scrolled.place(
        position: leftOfPos,
        widgetSize: const Size(40, 18),
        allowEditorOverflow: false,
      );
      expect(viewportPlacement!.left, 0.0);

      // Control: without the affinity the scrolled anchor left is unchanged.
      expect(
        scrolled.primaryAnchor(_pos(const Position(1, 1)))!.left,
        20.0 - 30.0,
      );
    });

    test('model column > 1 and view column == 1 uses VIEW column for rule', () {
      // Real ViewModel wrap with continuation indent: on wrapped row 2 the
      // model start column is > 1 while the view position column is 1, and
      // normal column 1 pixel offset is indent * charWidth (> 0).
      final String text = '    foo bar baz qux quux corge grault garply';
      final TextModel model = TextModel.createFromString(text);
      final ViewModel vm = ViewModel(model);
      addTearDown(() {
        vm.dispose();
        model.dispose();
      });
      vm.setWrappingIndent(MonacoWrappingIndent.indent);
      vm.setWrapColumn(12);
      expect(vm.viewLineCount, greaterThan(1));
      final ViewLine row2 = vm.getLine(2);
      expect(row2.modelLineNumber, 1);
      expect(row2.indent, greaterThan(0));
      expect(row2.startColumn, greaterThan(1));

      final Document doc = Document.create(text);
      double withIndent(int vl, int vc) {
        final ViewLine line = vm.getLine(vl);
        return (line.indent + vc - 1) * _metrics.charWidth;
      }

      final ContentWidgetViewportGeometry geo = _geometry(
        doc,
        viewModel: vm,
        scrollLeft: 10,
        columnOffset: withIndent,
      );
      final Position modelStartRow2 = Position(1, row2.startColumn);
      // Model start of row 2 is a wrap boundary: default conversion puts it on
      // row 1 end, whereas leftOfInjectedText puts it on row 2 at view col 1.
      expect(vm.modelToViewPosition(modelStartRow2).lineNumber, 1);
      expect(
        vm.modelToViewPosition(
          modelStartRow2,
          affinity: PositionAffinity.leftOfInjectedText,
        ),
        const Position(2, 1),
      );
      // Normal horizontal left at row 2 view column 1 is indent * charWidth
      // (> 0 content-space, and not equal to -scrollLeft = -10).
      expect(row2.indent * _metrics.charWidth - 10, isNot(-10.0));

      final ContentWidgetAnchor? normal = geo.primaryAnchor(
        _pos(modelStartRow2, affinity: PositionAffinity.left),
      );
      expect(normal!.top, 0);

      final ContentWidgetAnchor? leftOf = geo.primaryAnchor(
        _pos(modelStartRow2, affinity: PositionAffinity.leftOfInjectedText),
      );
      expect(leftOf!.top, 20);
      expect(leftOf.left, -10.0);
    });

    test('wrap boundary with leftOfInjectedText lands at view column 1', () {
      final String text = 'abcdefghij';
      final Document doc = Document.create(text);
      final TextModel model = TextModel.wrap(doc);
      final ViewModel vm = ViewModel(model);
      addTearDown(() {
        vm.dispose();
        model.dispose();
      });
      vm.setWrapColumn(4);
      // Row 1 covers model columns 1..4; model column 5 is the wrap boundary.
      final Position boundary = Position(1, 5);

      // Null / left affinity keep the boundary on row 1 end (view column 5).
      final double boundaryLeft = geoLeft(
        doc,
        vm,
        boundary,
        PositionAffinity.left,
      );
      expect(boundaryLeft, 4 * _metrics.charWidth);
      expect(geoLeft(doc, vm, boundary, null), boundaryLeft);

      // leftOfInjectedText follows upstream `modelLineProjectionData.ts:142-145`
      // (only `Left` takes the preceding wrap row; others start row 2 at view
      // column 1) and then triggers `contentWidgets.ts:432` left = 0.
      final double leftOfLeft = geoLeft(
        doc,
        vm,
        boundary,
        PositionAffinity.leftOfInjectedText,
      );
      expect(leftOfLeft, 0.0);

      // Non-boundary interior column > 1 keeps normal horizontal left.
      expect(
        geoLeft(
          doc,
          vm,
          const Position(1, 3),
          PositionAffinity.leftOfInjectedText,
        ),
        2 * _metrics.charWidth,
      );
      // Model max column 11 on last wrapped row maps to view column 3
      // (`column != 1`), so leftOfInjectedText is NOT forced to 0.
      expect(
        geoLeft(
          doc,
          vm,
          const Position(1, 11),
          PositionAffinity.leftOfInjectedText,
        ),
        2 * _metrics.charWidth,
      );
    });

    test('column > 1 with leftOfInjectedText is never forced to 0', () {
      final Document doc = Document.create('    foo');
      final ContentWidgetViewportGeometry geo = _geometry(doc, scrollLeft: 20);
      // Column 5 normal content x = 4 * 14 = 56; minus scrollLeft 20 -> 36.
      final EditorContentWidgetPosition pos = _pos(
        const Position(1, 5),
        affinity: PositionAffinity.leftOfInjectedText,
      );
      expect(geo.primaryAnchor(pos)!.left, 56.0 - 20.0);
      final ContentWidgetPlacement? placement = geo.place(
        position: pos,
        widgetSize: const Size(40, 18),
        allowEditorOverflow: true,
      );
      expect(placement!.left, 36.0);
    });

    test('secondary anchor also receives positionAffinity in place()', () {
      final Document doc = Document.create('abcdefghij');
      final ContentWidgetViewportGeometry geo = _geometry(
        doc,
        columnOffset: (int vl, int vc) => vc == 1 ? 40.0 : (vc - 1) * 14.0,
      );
      // Primary at column 5 (x = 4 * 14 = 56); secondary at column 1 (normal
      // left 40, with leftOfInjectedText secondary left becomes 0 -> reduces).
      final ContentWidgetPlacement? withAffinity = geo.place(
        position: _pos(
          const Position(1, 5),
          secondaryPosition: const Position(1, 1),
          affinity: PositionAffinity.leftOfInjectedText,
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.exact,
          ],
        ),
        widgetSize: const Size(100, 20),
        allowEditorOverflow: true,
      );
      final ContentWidgetPlacement? plain = geo.place(
        position: _pos(
          const Position(1, 5),
          secondaryPosition: const Position(1, 1),
          affinity: PositionAffinity.left,
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.exact,
          ],
        ),
        widgetSize: const Size(100, 20),
        allowEditorOverflow: true,
      );
      // primaryLeft = 56, width = 100, typicalFullwidth = 14:
      // primaryLeft - width + typical = 56 - 100 + 14 = -30.
      // With left affinity secondaryLeft = 40 < 56 -> max(40, -30) = 40.
      expect(plain!.left, 40.0);
      // With leftOfInjectedText secondaryLeft = 0 < 56 -> max(0, -30) = 0.
      expect(withAffinity!.left, 0.0);
    });
  });

  group('ViewModel.modelToViewPosition optional affinity', () {
    test('default/null/left unchanged; leftOfInjectedText/right use next row '
        'column 1 at wrap boundary', () {
      final TextModel model = TextModel.createFromString('abcdefghij');
      final ViewModel vm = ViewModel(model);
      addTearDown(() {
        vm.dispose();
        model.dispose();
      });
      vm.setWrapColumn(4);

      // Boundary model column 5 (= row 1 endColumn 4 + 1).
      const Position boundary = Position(1, 5);
      expect(vm.modelToViewPosition(boundary), const Position(1, 5));
      expect(
        vm.modelToViewPosition(boundary, affinity: PositionAffinity.left),
        const Position(1, 5),
      );
      expect(
        vm.modelToViewPosition(
          boundary,
          affinity: PositionAffinity.leftOfInjectedText,
        ),
        const Position(2, 1),
      );
      expect(
        vm.modelToViewPosition(boundary, affinity: PositionAffinity.right),
        const Position(2, 1),
      );

      // Non-boundary interior columns map identically for every affinity.
      for (final int column in <int>[1, 2, 3, 4, 7, 11]) {
        final Position pos = Position(1, column);
        final Position expected = vm.modelToViewPosition(pos);
        expect(
          vm.modelToViewPosition(pos, affinity: PositionAffinity.left),
          expected,
        );
        expect(
          vm.modelToViewPosition(
            pos,
            affinity: PositionAffinity.leftOfInjectedText,
          ),
          expected,
        );
      }

      // Last row's max cursor position has no following wrapped row: unchanged.
      final Position maxCol = Position(1, model.getLineMaxColumn(1));
      expect(
        vm.modelToViewPosition(
          maxCol,
          affinity: PositionAffinity.leftOfInjectedText,
        ),
        vm.modelToViewPosition(maxCol),
      );
    });
  });

  group('existing injected-text projection affinity parity', () {
    test('normalizeOutputOffset left and leftOfInjectedText agree (:241)', () {
      final InjectedTextProjection projection = InjectedTextProjection(
        <LineInjectedText>[
          LineInjectedText(
            0,
            1,
            4,
            const ModelDecorationInjectedTextOptions(
              content: 'XX',
              cursorStops: InjectedTextCursorStops.none,
            ),
            1,
          ),
        ],
      );
      // Offset 3 is the injection offset; output offset 3..5 spans 'XX'.
      for (final int offset in <int>[3, 4, 5]) {
        final int leftOffset = projection.normalizeOutputOffset(
          offset,
          affinity: InjectedTextPositionAffinity.left,
        );
        final int leftOfOffset = projection.normalizeOutputOffset(
          offset,
          affinity: InjectedTextPositionAffinity.leftOfInjectedText,
        );
        expect(leftOfOffset, leftOffset);
      }
    });
  });
}

double geoLeft(
  Document doc,
  ViewModel vm,
  Position modelPosition,
  PositionAffinity? affinity,
) {
  final ContentWidgetViewportGeometry geo = _geometry(doc, viewModel: vm);
  final ContentWidgetAnchor? anchor = geo.primaryAnchor(
    _pos(modelPosition, affinity: affinity),
  );
  expect(anchor, isNotNull);
  return anchor!.left;
}
