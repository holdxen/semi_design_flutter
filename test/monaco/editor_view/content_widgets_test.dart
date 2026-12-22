// Upstream-derived tests for the host content-widget registry.
//
// Upstream references (VS Code HEAD bfbf12b35b9, 1.148.0):
//   * `editor/browser/viewParts/contentWidgets/contentWidgets.ts`
//     (`ViewContentWidgets`, `Widget._layoutBoxInViewport` /
//     `_layoutBoxInPage` / `_getAnchorsCoordinates` /
//     `_reduceAnchorCoordinates` / `_prepareRenderWidget`);
//   * `editor/browser/editorBrowser.ts` (`IContentWidget`,
//     `IContentWidgetPosition`, `ContentWidgetPositionPreference`);
//   * `editor/browser/widget/codeEditor/codeEditorWidget.ts`
//     (`addContentWidget` / `layoutContentWidget` / `removeContentWidget`).
//
// The geometry is exercised with a synthetic 14px monospace cell grid so the
// pixel expectations are exactly the upstream formulas (`lineTop - scrollTop`,
// `column x - scrollLeft`, `anchor.top - height`, ...). Host-view rendering is
// pinned separately in `content_widgets_view_test.dart`.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/content_widgets.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_zones.dart'
    show PositionAffinity;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 14,
  letterSpacing: 0,
);

/// A document with [lines] rows of identical [columns]-character content.
Document _doc({int lines = 20, int columns = 10}) {
  final String row = List<String>.generate(
    columns,
    (int i) => '${i % 10}',
  ).join();
  return Document.create(List<String>.filled(lines, row).join('\n'));
}

ViewLayout _fixedLayout(
  Document doc, {
  double scrollTop = 0,
  double viewportHeight = 200,
}) {
  return ViewLayout.forRowCount(
    metrics: _metrics,
    viewLineCount: doc.getLineCount(),
    scrollTop: scrollTop,
    viewportHeight: viewportHeight,
    overscanRows: 1,
  );
}

/// A geometry over the fixed-height grid. `columnOffset` is the cell grid:
/// column `c` of a row is `(c - 1) * 14` content-space pixels.
ContentWidgetViewportGeometry _geometry(
  Document doc, {
  double scrollTop = 0,
  double scrollLeft = 0,
  double viewportWidth = 400,
  double viewportHeight = 200,
  double contentLeft = 0,
  double typicalFullwidthCharacterWidth = 14,
  ViewModel? viewModel,
}) {
  final ViewLayout layout = viewModel != null
      ? ViewLayout.compute(
          metrics: _metrics,
          viewModel: viewModel,
          scrollTop: scrollTop,
          viewportHeight: viewportHeight,
          overscanRows: 1,
        )
      : _fixedLayout(doc, scrollTop: scrollTop, viewportHeight: viewportHeight);
  return ContentWidgetViewportGeometry(
    layout: layout,
    document: doc,
    viewModel: viewModel,
    scrollLeft: scrollLeft,
    viewportWidth: viewportWidth,
    viewportHeight: viewportHeight,
    columnOffset: (int viewLine, int viewColumn) =>
        (viewColumn - 1) * _metrics.charWidth,
    typicalFullwidthCharacterWidth: typicalFullwidthCharacterWidth,
    contentLeft: contentLeft,
  );
}

EditorContentWidgetPosition _pos(
  Position? position, {
  List<ContentWidgetPositionPreference> preference =
      const <ContentWidgetPositionPreference>[
        ContentWidgetPositionPreference.exact,
      ],
  Position? secondary,
  PositionAffinity? affinity,
}) {
  return EditorContentWidgetPosition(
    position: position,
    secondaryPosition: secondary,
    preference: preference,
    positionAffinity: affinity,
  );
}

class _StubWidget extends EditorContentWidget {
  _StubWidget({required this.id, EditorContentWidgetPosition? initialPosition})
    : _position = initialPosition;

  @override
  final String id;

  EditorContentWidgetPosition? _position;
  @override
  EditorContentWidgetPosition? get position => _position;
  set position(EditorContentWidgetPosition? value) => _position = value;

  final List<
    (ContentWidgetPositionPreference?, ContentWidgetRenderedCoordinate?)
  >
  afterRenderCalls =
      <(ContentWidgetPositionPreference?, ContentWidgetRenderedCoordinate?)>[];
  bool disposed = false;

  @override
  Widget build(BuildContext context) => const SizedBox(width: 10, height: 10);

  @override
  void afterRender(
    ContentWidgetPositionPreference? position,
    ContentWidgetRenderedCoordinate? coordinate,
  ) {
    afterRenderCalls.add((position, coordinate));
  }

  @override
  void dispose() {
    disposed = true;
  }
}

/// A bare `IContentWidget` implementation used to pin the optional contract
/// defaults (all flags false, all hooks no-ops).
class _MinimalWidget extends EditorContentWidget {
  @override
  String get id => 'minimal';

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();

  @override
  EditorContentWidgetPosition? get position => null;
}

void main() {
  group('EditorContentWidget defaults', () {
    test('the optional IContentWidget members default to off / no-ops', () {
      final _MinimalWidget widget = _MinimalWidget();
      expect(widget.id, 'minimal');
      expect(widget.position, isNull);
      expect(widget.allowEditorOverflow, isFalse);
      expect(widget.useDisplayNone, isFalse);
      expect(widget.suppressMouseDown, isFalse);
      expect(widget.beforeRender(), isNull);
      widget.afterRender(
        ContentWidgetPositionPreference.above,
        const ContentWidgetRenderedCoordinate(top: 0, left: 0),
      );
      widget.dispose();
    });
  });

  group('EditorContentWidgetPosition', () {
    test('defaults to the EXACT preference and stores all upstream fields', () {
      final EditorContentWidgetPosition position = EditorContentWidgetPosition(
        position: const Position(2, 3),
        secondaryPosition: const Position(2, 7),
        positionAffinity: PositionAffinity.right,
      );
      expect(position.preference, <ContentWidgetPositionPreference>[
        ContentWidgetPositionPreference.exact,
      ]);
      expect(position.position, const Position(2, 3));
      expect(position.secondaryPosition, const Position(2, 7));
      expect(position.positionAffinity, PositionAffinity.right);
    });

    test('the preference list is ordered EXACT, ABOVE, BELOW', () {
      expect(
        ContentWidgetPositionPreference.values,
        <ContentWidgetPositionPreference>[
          ContentWidgetPositionPreference.exact,
          ContentWidgetPositionPreference.above,
          ContentWidgetPositionPreference.below,
        ],
      );
    });

    test('copyWith replaces single fields and keeps the rest', () {
      const EditorContentWidgetPosition original = EditorContentWidgetPosition(
        position: Position(1, 1),
        secondaryPosition: Position(1, 4),
        preference: <ContentWidgetPositionPreference>[
          ContentWidgetPositionPreference.above,
        ],
        positionAffinity: PositionAffinity.left,
      );
      final EditorContentWidgetPosition moved = original.copyWith(
        position: const Position(5, 2),
      );
      expect(moved.position, const Position(5, 2));
      expect(moved.secondaryPosition, const Position(1, 4));
      expect(moved.preference, original.preference);
      expect(moved.positionAffinity, PositionAffinity.left);
      expect(moved == original, isFalse);
      expect(original.copyWith(), original);
    });

    test(
      'equality compares position, secondary, preference list and affinity',
      () {
        const EditorContentWidgetPosition a = EditorContentWidgetPosition(
          position: Position(3, 2),
          preference: <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.above,
            ContentWidgetPositionPreference.below,
          ],
        );
        final EditorContentWidgetPosition b = EditorContentWidgetPosition(
          position: const Position(3, 2),
          preference: <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.above,
            ContentWidgetPositionPreference.below,
          ],
        );
        expect(a, b);
        expect(a.hashCode, b.hashCode);
        expect(
          a ==
              const EditorContentWidgetPosition(
                position: Position(3, 2),
                preference: <ContentWidgetPositionPreference>[
                  ContentWidgetPositionPreference.below,
                  ContentWidgetPositionPreference.above,
                ],
              ),
          isFalse,
          reason: 'preference order is significant',
        );
      },
    );
  });

  group('ContentWidgetRegistry', () {
    test('addContentWidget stores the widget and its position snapshot, '
        'notifies listeners and bumps the revision', () {
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(registry.dispose);
      int notifications = 0;
      registry.addListener(() => notifications++);

      final _StubWidget widget = _StubWidget(
        id: 'a',
        initialPosition: _pos(const Position(1, 1)),
      );
      registry.addContentWidget(widget);

      expect(registry.length, 1);
      expect(registry.contains('a'), isTrue);
      expect(registry.widgetById('a'), same(widget));
      expect(registry.entryFor('a')!.position, widget.position);
      expect(registry.entries.single.widget, same(widget));
      expect(notifications, 1);
      expect(registry.revision, 1);
    });

    test('replacing an id overwrites in place, notifies once and disposes the '
        'overwritten widget (upstream: "widgets must have unique ids, '
        'otherwise they will be overwritten")', () {
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(registry.dispose);
      final _StubWidget first = _StubWidget(
        id: 'first',
        initialPosition: _pos(const Position(1, 1)),
      );
      final _StubWidget middle = _StubWidget(
        id: 'middle',
        initialPosition: _pos(const Position(2, 1)),
      );
      final _StubWidget replacement = _StubWidget(
        id: 'first',
        initialPosition: _pos(const Position(9, 4)),
      );
      registry
        ..addContentWidget(first)
        ..addContentWidget(middle);
      int notifications = 0;
      registry.addListener(() => notifications++);

      registry.addContentWidget(replacement);

      expect(notifications, 1);
      expect(registry.length, 2);
      expect(
        registry.entries.map((ContentWidgetData d) => d.id).toList(),
        <String>['first', 'middle'],
        reason: 'a JS object overwrite keeps the original key order',
      );
      expect(registry.widgetById('first'), same(replacement));
      expect(
        registry.positionFor('first'),
        _pos(const Position(9, 4)),
        reason: 'the replacement position is read at add time',
      );
      expect(first.disposed, isTrue);
      expect(replacement.disposed, isFalse);
      expect(middle.disposed, isFalse);
    });

    test('adding the same instance again replaces the snapshot without '
        'disposing it', () {
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(registry.dispose);
      final _StubWidget widget = _StubWidget(
        id: 'a',
        initialPosition: _pos(const Position(1, 1)),
      );
      registry.addContentWidget(widget);
      widget.position = _pos(const Position(4, 2));
      registry.addContentWidget(widget);
      expect(registry.positionFor('a')!.position, const Position(4, 2));
      expect(widget.disposed, isFalse);
      expect(registry.length, 1);
    });

    test('layoutContentWidget re-reads the getter for a registered widget only '
        '(upstream layoutContentWidget ping)', () {
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(registry.dispose);
      final _StubWidget widget = _StubWidget(
        id: 'a',
        initialPosition: _pos(const Position(1, 1)),
      );
      registry.addContentWidget(widget);
      int notifications = 0;
      registry.addListener(() => notifications++);

      // Mutating the getter alone does not move the widget: the stored
      // snapshot is only refreshed by an explicit layout ping.
      widget.position = _pos(const Position(5, 3));
      expect(registry.positionFor('a')!.position, const Position(1, 1));

      registry.layoutContentWidget(widget);
      expect(registry.positionFor('a')!.position, const Position(5, 3));
      expect(notifications, 1);

      // Unregistered widgets are ignored silently (upstream `hasOwnProperty`).
      final _StubWidget unknown = _StubWidget(
        id: 'unknown',
        initialPosition: _pos(const Position(1, 1)),
      );
      registry.layoutContentWidget(unknown);
      expect(notifications, 1);
      expect(registry.contains('unknown'), isFalse);
    });

    test('moveContentWidget takes an explicit position or falls back to the '
        'getter (upstream has no separate move API)', () {
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(registry.dispose);
      final _StubWidget widget = _StubWidget(
        id: 'a',
        initialPosition: _pos(const Position(1, 1)),
      );
      registry.addContentWidget(widget);
      int notifications = 0;
      registry.addListener(() => notifications++);

      registry.moveContentWidget(widget, _pos(const Position(7, 2)));
      expect(registry.positionFor('a')!.position, const Position(7, 2));
      expect(notifications, 1);

      widget.position = _pos(const Position(8, 2));
      registry.moveContentWidget(widget);
      expect(registry.positionFor('a')!.position, const Position(8, 2));
      expect(notifications, 2);

      registry.moveContentWidget(
        _StubWidget(id: 'missing'),
        _pos(const Position(1, 1)),
      );
      expect(notifications, 2);
    });

    test('changeContentWidgetPosition updates the preference list and '
        'secondary anchor of a registered widget', () {
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(registry.dispose);
      final _StubWidget widget = _StubWidget(
        id: 'a',
        initialPosition: _pos(
          const Position(4, 1),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.above,
          ],
        ),
      );
      registry.addContentWidget(widget);
      int notifications = 0;
      registry.addListener(() => notifications++);

      final EditorContentWidgetPosition changed = _pos(
        const Position(4, 1),
        secondary: const Position(4, 6),
        preference: const <ContentWidgetPositionPreference>[
          ContentWidgetPositionPreference.below,
          ContentWidgetPositionPreference.above,
        ],
      );
      registry.changeContentWidgetPosition(widget, changed);
      expect(registry.positionFor('a'), changed);
      expect(notifications, 1);

      registry.changeContentWidgetPosition(widget, null);
      expect(registry.positionFor('a'), isNull);
      expect(notifications, 2);

      registry.changeContentWidgetPosition(_StubWidget(id: 'missing'), changed);
      expect(notifications, 2);
    });

    test('removeContentWidget accepts the id or the widget, ignores unknown '
        'ids, and returns ownership of the removed widget to the caller', () {
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(registry.dispose);
      final _StubWidget byId = _StubWidget(id: 'by-id');
      final _StubWidget byWidget = _StubWidget(id: 'by-widget');
      registry
        ..addContentWidget(byId)
        ..addContentWidget(byWidget);
      int notifications = 0;
      registry.addListener(() => notifications++);

      expect(registry.removeContentWidget('by-id'), isTrue);
      expect(registry.contains('by-id'), isFalse);
      expect(
        byId.disposed,
        isFalse,
        reason: 'removal detaches, does not dispose',
      );
      expect(notifications, 1);

      expect(registry.removeContentWidget(byWidget), isTrue);
      expect(registry.isEmpty, isTrue);
      expect(byWidget.disposed, isFalse);
      expect(notifications, 2);

      expect(registry.removeContentWidget('missing'), isFalse);
      expect(
        notifications,
        2,
        reason:
            'upstream removeWidget ignores unknown ids; no change to publish',
      );
    });

    test('remove then re-add appends at the end of the insertion order', () {
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(registry.dispose);
      final _StubWidget a = _StubWidget(id: 'a');
      final _StubWidget b = _StubWidget(id: 'b');
      registry
        ..addContentWidget(a)
        ..addContentWidget(b)
        ..removeContentWidget('a')
        ..addContentWidget(a);
      expect(
        registry.entries.map((ContentWidgetData d) => d.id).toList(),
        <String>['b', 'a'],
      );
    });

    test('clear removes every entry without disposing widgets and notifies '
        'once', () {
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(registry.dispose);
      final _StubWidget a = _StubWidget(id: 'a');
      final _StubWidget b = _StubWidget(id: 'b');
      registry
        ..addContentWidget(a)
        ..addContentWidget(b);
      int notifications = 0;
      registry.addListener(() => notifications++);

      registry.clear();
      expect(registry.isEmpty, isTrue);
      expect(notifications, 1);
      expect(a.disposed, isFalse);
      expect(b.disposed, isFalse);

      registry.clear();
      expect(notifications, 1);
    });

    test('dispose drops entries, disposes the widgets it still owns, and '
        'rejects later mutation or listening', () {
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      final _StubWidget kept = _StubWidget(id: 'kept');
      final _StubWidget removed = _StubWidget(id: 'removed');
      registry
        ..addContentWidget(kept)
        ..addContentWidget(removed);
      registry.removeContentWidget('removed');
      int notifications = 0;
      registry.addListener(() => notifications++);

      registry.dispose();
      expect(registry.isDisposed, isTrue);
      expect(registry.isEmpty, isTrue);
      expect(kept.disposed, isTrue);
      expect(
        removed.disposed,
        isFalse,
        reason: 'a removed widget had already been handed back to its owner',
      );
      expect(
        notifications,
        0,
        reason: 'dispose detaches, it does not emit a change',
      );

      registry.dispose(); // idempotent
      expect(
        () => registry.addContentWidget(_StubWidget(id: 'c')),
        throwsStateError,
      );
      expect(() => registry.removeContentWidget('kept'), throwsStateError);
      expect(() => registry.clear(), throwsStateError);
      expect(() => registry.addListener(() {}), throwsStateError);
    });
  });

  group('ContentWidgetViewportGeometry: anchor conversion', () {
    test('line/column map to viewport pixels from layout, scroll and the '
        'column offset', () {
      final Document doc = _doc();
      addTearDown(doc.dispose);
      final ContentWidgetViewportGeometry geometry = _geometry(
        doc,
        scrollTop: 20,
        scrollLeft: 28,
      );

      // Row 3 top = 2 * 20 = 40 content; minus scrollTop 20 -> 20 viewport.
      // Column 5 x = (5 - 1) * 14 = 56 content; minus scrollLeft 28 -> 28.
      final ContentWidgetAnchor? anchor = geometry.primaryAnchor(
        _pos(const Position(3, 5)),
      );
      expect(anchor, isNotNull);
      expect(anchor!.top, 20);
      expect(anchor.left, 28);
      expect(anchor.height, 20);

      // Column 1 after horizontal scroll: x = 0 - 28 = -28 (negative; the
      // caller's layout box decides whether it fits, EXACT does not clamp).
      final ContentWidgetAnchor firstColumn = geometry.primaryAnchor(
        _pos(const Position(3, 1)),
      )!;
      expect(firstColumn.left, -28);
    });

    test(
      'a position outside the visible row range has no anchor (offscreen '
      'widgets are not rendered, upstream visibleRangeForPosition == null)',
      () {
        final Document doc = _doc();
        addTearDown(doc.dispose);
        final ContentWidgetViewportGeometry top = _geometry(doc);
        // Viewport 200 high shows rows 1..10; row 15 is offscreen.
        expect(top.primaryAnchor(_pos(const Position(15, 1))), isNull);
        expect(top.primaryAnchor(_pos(const Position(10, 1))), isNotNull);
        expect(top.primaryAnchor(_pos(const Position(10, 1)))!.top, 180);

        // Scrolling to 100 makes rows 6..15 visible; row 15 now anchors at
        // 280 - 100 = 180.
        final ContentWidgetViewportGeometry scrolled = _geometry(
          doc,
          scrollTop: 100,
        );
        final ContentWidgetAnchor? row15 = scrolled.primaryAnchor(
          _pos(const Position(15, 1)),
        );
        expect(row15, isNotNull);
        expect(row15!.top, 180);
        expect(scrolled.primaryAnchor(_pos(const Position(5, 1))), isNull);
      },
    );

    test('a null position has no anchor', () {
      final Document doc = _doc();
      addTearDown(doc.dispose);
      final ContentWidgetViewportGeometry geometry = _geometry(doc);
      expect(geometry.primaryAnchor(_pos(null)), isNull);
      expect(
        geometry.primaryAnchor(const EditorContentWidgetPosition()),
        isNull,
      );
    });

    test('out-of-range positions are clamped to the document (upstream '
        'validatePosition)', () {
      final Document doc = _doc(lines: 20, columns: 10);
      addTearDown(doc.dispose);
      final ContentWidgetViewportGeometry geometry = _geometry(
        doc,
        viewportHeight: 500,
      );
      // Line 999 -> 20 (top 380), column 999 -> 11 (the line max column,
      // x = 10 * 14 = 140).
      final ContentWidgetAnchor? anchor = geometry.primaryAnchor(
        _pos(const Position(999, 999)),
      );
      expect(anchor, isNotNull);
      expect(anchor!.top, 380);
      expect(anchor.left, 140);

      final ContentWidgetAnchor? clampedLow = geometry.primaryAnchor(
        _pos(const Position(0, 0)),
      );
      expect(clampedLow!.top, 0);
      expect(clampedLow.left, 0);
    });

    test('folded-away model lines have no anchor; visible lines use their '
        'projected view row (ViewModel.modelToViewPosition)', () {
      final Document doc = _doc(lines: 10);
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
      });
      // Fold 3..8: view rows are m1, m2, m3 (head), m9, m10.
      viewModel.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 3, endLine: 8),
      ]);
      expect(viewModel.viewLineCount, 5);

      final ContentWidgetViewportGeometry geometry = _geometry(
        doc,
        viewModel: viewModel,
      );
      // m5 is hidden: modelPositionIsVisible false -> no anchor.
      expect(geometry.primaryAnchor(_pos(const Position(5, 1))), isNull);
      // m9 is view row 4: top = 3 * 20 = 60.
      final ContentWidgetAnchor? row9 = geometry.primaryAnchor(
        _pos(const Position(9, 1)),
      );
      expect(row9, isNotNull);
      expect(row9!.top, 60);
      // The fold head m3 stays at view row 3 -> top 40.
      expect(geometry.primaryAnchor(_pos(const Position(3, 1)))!.top, 40);
    });
  });

  group('ContentWidgetViewportGeometry: placement', () {
    test('ABOVE places the widget above the anchor line and reports the '
        'coordinate', () {
      final Document doc = _doc();
      addTearDown(doc.dispose);
      final ContentWidgetViewportGeometry geometry = _geometry(doc);
      final ContentWidgetPlacement? placement = geometry.place(
        position: _pos(
          const Position(5, 1),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.above,
          ],
        ),
        widgetSize: const Size(50, 22),
        allowEditorOverflow: false,
      );
      expect(placement, isNotNull);
      // Anchor top = 4 * 20 = 80; aboveTop = 80 - 22 = 58.
      expect(placement!.top, 58);
      expect(placement.left, 0);
      expect(placement.preference, ContentWidgetPositionPreference.above);
      expect(
        placement.coordinate,
        const ContentWidgetRenderedCoordinate(top: 58, left: 0),
      );
    });

    test(
      'BELOW places the widget below the anchor line (top + line height)',
      () {
        final Document doc = _doc();
        addTearDown(doc.dispose);
        final ContentWidgetViewportGeometry geometry = _geometry(doc);
        final ContentWidgetPlacement? placement = geometry.place(
          position: _pos(
            const Position(5, 1),
            preference: const <ContentWidgetPositionPreference>[
              ContentWidgetPositionPreference.below,
            ],
          ),
          widgetSize: const Size(50, 22),
          allowEditorOverflow: false,
        );
        expect(placement!.top, 100);
        expect(placement.left, 0);
        expect(placement.preference, ContentWidgetPositionPreference.below);
      },
    );

    test('EXACT places at the anchor and is not clamped for a non-overflow '
        'widget (upstream returns anchor.left directly)', () {
      final Document doc = _doc(columns: 30);
      addTearDown(doc.dispose);
      final ContentWidgetViewportGeometry geometry = _geometry(doc);
      // Column 25 -> x = 24 * 14 = 336; widget 100 wide would not fit in 400
      // but EXACT is not clamped (only ABOVE/BELOW go through the clamp).
      final ContentWidgetPlacement? placement = geometry.place(
        position: _pos(
          const Position(5, 25),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.exact,
          ],
        ),
        widgetSize: const Size(100, 20),
        allowEditorOverflow: false,
      );
      expect(placement!.top, 80);
      expect(placement.left, 336);
      expect(placement.preference, ContentWidgetPositionPreference.exact);
    });

    test('a preference that does not fit falls through to the next one '
        '(pass 1: perfect fit)', () {
      final Document doc = _doc();
      addTearDown(doc.dispose);
      final ContentWidgetViewportGeometry geometry = _geometry(doc);

      // Row 1 top 0: ABOVE (height 30) does not fit above; BELOW does.
      final ContentWidgetPlacement? top = geometry.place(
        position: _pos(
          const Position(1, 1),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.above,
            ContentWidgetPositionPreference.below,
          ],
        ),
        widgetSize: const Size(50, 30),
        allowEditorOverflow: false,
      );
      expect(top!.preference, ContentWidgetPositionPreference.below);
      expect(top.top, 20);

      // Row 10 top 180, line height 20, viewport 200: BELOW (height 24) does
      // not fit; ABOVE does (180 >= 24).
      final ContentWidgetPlacement? bottom = geometry.place(
        position: _pos(
          const Position(10, 1),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.below,
            ContentWidgetPositionPreference.above,
          ],
        ),
        widgetSize: const Size(50, 24),
        allowEditorOverflow: false,
      );
      expect(bottom!.preference, ContentWidgetPositionPreference.above);
      expect(bottom.top, 156);
    });

    test('when no preference fits, pass 2 uses the first listed preference '
        '(a widget must touch the primary anchor)', () {
      final Document doc = _doc(lines: 2);
      addTearDown(doc.dispose);
      final ContentWidgetViewportGeometry geometry = _geometry(
        doc,
        viewportHeight: 40,
      );
      // Row 2 top 20, viewport 40, widget height 100: neither above (20 >= 100
      // false) nor below (40 - 40 = 0 >= 100 false) fits.
      final ContentWidgetPlacement? aboveFirst = geometry.place(
        position: _pos(
          const Position(2, 1),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.above,
            ContentWidgetPositionPreference.below,
          ],
        ),
        widgetSize: const Size(50, 100),
        allowEditorOverflow: false,
      );
      expect(aboveFirst!.preference, ContentWidgetPositionPreference.above);
      expect(aboveFirst.top, 20 - 100);

      final ContentWidgetPlacement? belowFirst = geometry.place(
        position: _pos(
          const Position(2, 1),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.below,
            ContentWidgetPositionPreference.above,
          ],
        ),
        widgetSize: const Size(50, 100),
        allowEditorOverflow: false,
      );
      expect(belowFirst!.preference, ContentWidgetPositionPreference.below);
      expect(belowFirst.top, 40);
    });

    test(
      'EXACT is returned as soon as it is reached in the preference order',
      () {
        final Document doc = _doc();
        addTearDown(doc.dispose);
        final ContentWidgetViewportGeometry geometry = _geometry(doc);
        // Row 1: ABOVE does not fit; the next preference is EXACT.
        final ContentWidgetPlacement? placement = geometry.place(
          position: _pos(
            const Position(1, 1),
            preference: const <ContentWidgetPositionPreference>[
              ContentWidgetPositionPreference.above,
              ContentWidgetPositionPreference.exact,
              ContentWidgetPositionPreference.below,
            ],
          ),
          widgetSize: const Size(50, 30),
          allowEditorOverflow: false,
        );
        expect(placement!.preference, ContentWidgetPositionPreference.exact);
        expect(placement.top, 0);
      },
    );

    test('an empty preference list or a null position yields no placement '
        '(widget hidden, afterRender null)', () {
      final Document doc = _doc();
      addTearDown(doc.dispose);
      final ContentWidgetViewportGeometry geometry = _geometry(doc);
      expect(
        geometry.place(
          position: _pos(
            const Position(2, 1),
            preference: const <ContentWidgetPositionPreference>[],
          ),
          widgetSize: const Size(50, 20),
          allowEditorOverflow: false,
        ),
        isNull,
      );
      expect(
        geometry.place(
          position: null,
          widgetSize: const Size(50, 20),
          allowEditorOverflow: false,
        ),
        isNull,
      );
    });

    test('non-overflow ABOVE/BELOW clamp the left edge into the viewport '
        '(upstream _layoutBoxInViewport)', () {
      final Document doc = _doc(columns: 30);
      addTearDown(doc.dispose);
      final ContentWidgetViewportGeometry geometry = _geometry(doc);
      final ContentWidgetPlacement? placement = geometry.place(
        position: _pos(
          const Position(5, 25),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.below,
          ],
        ),
        widgetSize: const Size(100, 20),
        allowEditorOverflow: false,
      );
      // anchor.left = 336; 336 + 100 > 400 -> left = 400 - 100 = 300.
      expect(placement!.left, 300);

      // After scrolling left, an anchor left of the viewport clamps to 0.
      final ContentWidgetViewportGeometry scrolled = _geometry(
        doc,
        scrollLeft: 100,
      );
      final ContentWidgetPlacement? clampedLeft = scrolled.place(
        position: _pos(
          const Position(5, 3),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.below,
          ],
        ),
        widgetSize: const Size(100, 20),
        allowEditorOverflow: false,
      );
      // anchor.left = 28 - 100 = -72 -> clamped to 0.
      expect(clampedLeft!.left, 0);
    });

    test('allowEditorOverflow skips the viewport horizontal clamp, keeps the '
        'anchor outside the viewport and adds contentLeft (gutter)', () {
      final Document doc = _doc(columns: 30);
      addTearDown(doc.dispose);
      final ContentWidgetViewportGeometry geometry = _geometry(
        doc,
        contentLeft: 40,
      );
      const EditorContentWidgetPosition position = EditorContentWidgetPosition(
        position: Position(5, 25),
        preference: <ContentWidgetPositionPreference>[
          ContentWidgetPositionPreference.below,
        ],
      );
      // Non-overflow: clamped and no contentLeft.
      final ContentWidgetPlacement inEditor = geometry.place(
        position: position,
        widgetSize: const Size(100, 20),
        allowEditorOverflow: false,
      )!;
      expect(inEditor.left, 300);

      // Overflow: anchor.left 336 + contentLeft 40 = 376 (no clamp).
      final ContentWidgetPlacement overflow = geometry.place(
        position: position,
        widgetSize: const Size(100, 20),
        allowEditorOverflow: true,
      )!;
      expect(overflow.left, 376);
      expect(overflow.top, 100);

      // ABOVE overflow also adds contentLeft and is not clamped.
      final ContentWidgetPlacement above = geometry.place(
        position: const EditorContentWidgetPosition(
          position: Position(5, 25),
          preference: <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.above,
          ],
        ),
        widgetSize: const Size(100, 20),
        allowEditorOverflow: true,
      )!;
      expect(above.left, 376);
      expect(above.top, 60);

      // EXACT overflow uses anchor.left + contentLeft; non-overflow EXACT uses
      // the raw anchor.left without adding the gutter.
      const EditorContentWidgetPosition exact = EditorContentWidgetPosition(
        position: Position(5, 25),
      );
      expect(
        geometry
            .place(
              position: exact,
              widgetSize: const Size(100, 20),
              allowEditorOverflow: true,
            )!
            .left,
        376,
      );
      expect(
        geometry
            .place(
              position: exact,
              widgetSize: const Size(100, 20),
              allowEditorOverflow: false,
            )!
            .left,
        336,
      );
    });

    test('overflow placement can be negative (left of the viewport) after '
        'horizontal scroll, while the non-overflow clamp pins it to 0', () {
      final Document doc = _doc(columns: 30);
      addTearDown(doc.dispose);
      final ContentWidgetViewportGeometry geometry = _geometry(
        doc,
        scrollLeft: 100,
      );
      const EditorContentWidgetPosition position = EditorContentWidgetPosition(
        position: Position(5, 3),
        preference: <ContentWidgetPositionPreference>[
          ContentWidgetPositionPreference.below,
        ],
      );
      // anchor.left = 28 - 100 = -72.
      expect(
        geometry
            .place(
              position: position,
              widgetSize: const Size(100, 20),
              allowEditorOverflow: false,
            )!
            .left,
        0,
      );
      expect(
        geometry
            .place(
              position: position,
              widgetSize: const Size(100, 20),
              allowEditorOverflow: true,
            )!
            .left,
        -72,
      );
    });

    test('secondary anchor on the same line pulls the left edge toward it '
        '(upstream _reduceAnchorCoordinates)', () {
      final Document doc = _doc(columns: 30);
      addTearDown(doc.dispose);
      final ContentWidgetViewportGeometry geometry = _geometry(doc);
      const Size widgetSize = Size(100, 20);
      // Primary column 20 -> 266. Secondary column 2 -> 14; 266 - 100 + 14 =
      // 180 is the leftmost the widget can reach while touching the primary;
      // the secondary at 14 is unreachable, so max(14, 180) = 180.
      final ContentWidgetPlacement left = geometry.place(
        position: _pos(
          const Position(5, 20),
          secondary: const Position(5, 2),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.below,
          ],
        ),
        widgetSize: widgetSize,
        allowEditorOverflow: false,
      )!;
      expect(left.left, 180);

      // Secondary within reach (column 14 -> 182) wins over the primary clamp.
      final ContentWidgetPlacement inReach = geometry.place(
        position: _pos(
          const Position(5, 20),
          secondary: const Position(5, 14),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.below,
          ],
        ),
        widgetSize: widgetSize,
        allowEditorOverflow: false,
      )!;
      expect(inReach.left, 182);

      // Secondary to the right: primary column 5 -> 56; 56 + 100 - 14 = 142
      // is the rightmost reachable while touching the primary; 266 is not
      // reachable, so min(266, 142) = 142.
      final ContentWidgetPlacement right = geometry.place(
        position: _pos(
          const Position(5, 5),
          secondary: const Position(5, 20),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.below,
          ],
        ),
        widgetSize: widgetSize,
        allowEditorOverflow: false,
      )!;
      expect(right.left, 142);

      // Primary anchor (used for vertical placement) is unchanged: row 5 -> 80.
      expect(right.top, 100);
    });

    test('a secondary anchor on another line or offscreen is ignored', () {
      final Document doc = _doc(columns: 30);
      addTearDown(doc.dispose);
      final ContentWidgetViewportGeometry geometry = _geometry(doc);
      const Size widgetSize = Size(100, 20);

      // Different line: ignored; left stays the primary's 266.
      final ContentWidgetPlacement otherLine = geometry.place(
        position: _pos(
          const Position(5, 20),
          secondary: const Position(6, 2),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.below,
          ],
        ),
        widgetSize: widgetSize,
        allowEditorOverflow: false,
      )!;
      expect(otherLine.left, 266);

      // Secondary offscreen (row 15 is outside rows 1..10): ignored.
      final ContentWidgetPlacement offscreen = geometry.place(
        position: _pos(
          const Position(5, 20),
          secondary: const Position(15, 2),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.below,
          ],
        ),
        widgetSize: widgetSize,
        allowEditorOverflow: false,
      )!;
      expect(offscreen.left, 266);
    });

    test('overflow keeps the same above/below fit rules as the viewport', () {
      final Document doc = _doc();
      addTearDown(doc.dispose);
      final ContentWidgetViewportGeometry geometry = _geometry(doc);
      // Row 1: above (height 30) does not fit in the viewport; BELOW wins.
      final ContentWidgetPlacement placement = geometry.place(
        position: _pos(
          const Position(1, 1),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.above,
            ContentWidgetPositionPreference.below,
          ],
        ),
        widgetSize: const Size(50, 30),
        allowEditorOverflow: true,
      )!;
      expect(placement.preference, ContentWidgetPositionPreference.below);
      expect(placement.top, 20);
      expect(placement.left, 0);
    });
  });
}
