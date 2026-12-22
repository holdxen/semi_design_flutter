// Host-view wiring for content widgets: `MonacoEditorView` consumes a
// `ContentWidgetRegistry` and renders its entries in the overlay stack.
//
// Upstream: `ViewContentWidgets` (`contentWidgets.ts`) renders widgets against
// `View`'s lines; `CodeEditorWidget.addContentWidget` /
// `layoutContentWidget` / `removeContentWidget` drive them. These tests pin the
// Flutter host seam:
//   * model line/column -> pixel placement through the live `ViewLayout`
//     (row top minus scroll, column x from the shaped row, line height);
//   * ABOVE / BELOW placement and the two-pass preference fallback;
//   * `allowEditorOverflow`: outside the horizontal clamp and the `ClipRect`,
//     gated by the host's `allowOverflow` option (`contentLeft`/gutter
//     compensation is pinned on `ContentWidgetViewportGeometry` in
//     `content_widgets_test.dart`, because this view's overlay is already
//     content-relative);
//   * offscreen anchors keep the widget mounted offstage, report
//     `afterRender(null, null)`, and show again once scrolled into range;
//   * registry notifications rebuild the view (add / replace / move / remove);
//   * `beforeRender`, `afterRender`, `useDisplayNone`, projection via
//     `ViewModel`, and swap of the registry prop.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/content_widgets.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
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

const TextStyle _textStyle = TextStyle(
  fontSize: 14,
  fontFamily: 'monospace',
  color: Color(0xFF000000),
);

/// Rows of 30 characters: wide enough to make the viewport scroll horizontally
/// (`30 * 14 = 420 > 400`), so `scrollLeft` is not clamped to 0.
Document _doc({int lines = 20}) {
  const String row = '012345678901234567890123456789';
  return Document.create(List<String>.filled(lines, row).join('\n'));
}

Widget _host(Widget child, {double width = 400, double height = 200}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: height, child: child),
      ),
    ),
  );
}

Widget _view(
  Document doc, {
  required ContentWidgetRegistry registry,
  EditorScrollState? scroll,
  ViewModel? viewModel,
  double width = 400,
  double height = 200,
  bool allowOverflow = true,
  ValueChanged<Position>? onCaretMoved,
}) {
  return _host(
    MonacoEditorView(
      document: doc,
      metrics: _metrics,
      textStyle: _textStyle,
      colors: EditorLayerPalettes.light,
      scrollState: scroll,
      contentWidgetRegistry: registry,
      viewModel: viewModel,
      allowOverflow: allowOverflow,
      onCaretMoved: onCaretMoved,
      showIndentGuides: false,
      showCurrentLine: false,
    ),
    width: width,
    height: height,
  );
}

ViewLayout _layoutOf(WidgetTester tester) {
  final dynamic state = tester.state(find.byType(MonacoEditorView));
  return state.debugLayout as ViewLayout;
}

/// Pumps a frame and lets the row render objects report their shaped widths, so
/// `_columnOffsetFor` uses the real glyph offsets (14px per character here).
Future<void> _pumpView(WidgetTester tester, Widget view) async {
  await tester.pumpWidget(view);
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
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

class _TestWidget extends EditorContentWidget {
  _TestWidget({
    required this.id,
    required this.position,
    this.allowEditorOverflow = false,
    this.useDisplayNone = false,
    this.suppressMouseDown = false,
    this.bodyKey,
    this.size = const Size(50, 20),
    this.beforeRenderSize,
    this.throwOnBeforeRender = false,
    this.onTap,
  });

  @override
  final String id;

  @override
  EditorContentWidgetPosition? position;

  @override
  final bool allowEditorOverflow;

  @override
  final bool useDisplayNone;

  @override
  final bool suppressMouseDown;

  final String? bodyKey;
  final Size size;
  final Size? beforeRenderSize;
  final bool throwOnBeforeRender;
  final VoidCallback? onTap;

  int beforeRenderCalls = 0;
  final List<
    (ContentWidgetPositionPreference?, ContentWidgetRenderedCoordinate?)
  >
  afterRenderCalls =
      <(ContentWidgetPositionPreference?, ContentWidgetRenderedCoordinate?)>[];
  bool disposed = false;

  @override
  Widget build(BuildContext context) {
    final Key? key = bodyKey == null ? null : ValueKey<String>(bodyKey!);
    final Widget body = SizedBox(width: size.width, height: size.height);
    if (onTap == null) {
      return SizedBox(key: key, width: size.width, height: size.height);
    }
    // The key sits on the hit-testable widget itself so a tap at its centre
    // exercises the overlay hit test (a bare SizedBox does not hit test itself).
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: body,
    );
  }

  @override
  Size? beforeRender() {
    beforeRenderCalls++;
    if (throwOnBeforeRender) {
      throw StateError('beforeRender failed');
    }
    return beforeRenderSize;
  }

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

void main() {
  testWidgets(
    'EXACT renders at the line/column pixel derived from the live layout and '
    'follows vertical + horizontal scroll',
    (WidgetTester tester) async {
      final Document doc = _doc();
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(doc.dispose);
      addTearDown(registry.dispose);
      addTearDown(scroll.dispose);

      final _TestWidget widget = _TestWidget(
        id: 'exact',
        position: _pos(const Position(3, 5)),
        bodyKey: 'exact-body',
        size: const Size(60, 18),
      );
      registry.addContentWidget(widget);
      await _pumpView(tester, _view(doc, registry: registry, scroll: scroll));

      // Row 3 top = 2 * 20 = 40; column 5 x = 4 glyphs * 14 = 56.
      ViewLayout layout = _layoutOf(tester);
      expect(layout.lineTop(3), 40);
      expect(scroll.scrollTop, 0);
      expect(scroll.scrollLeft, 0);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey<String>('exact-body'))),
        const Offset(56, 40),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey<String>('exact-body'))),
        const Size(60, 18),
      );
      expect(widget.afterRenderCalls, isNotEmpty);
      expect(widget.afterRenderCalls.last, (
        ContentWidgetPositionPreference.exact,
        const ContentWidgetRenderedCoordinate(top: 40, left: 56),
      ));

      // Scroll: anchor = lineTop - scrollTop, column x - scrollLeft.
      scroll.setScrollPosition(top: 40, left: 28);
      await _pump(tester);
      layout = _layoutOf(tester);
      expect(layout.scrollTop, 40);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey<String>('exact-body'))),
        const Offset(28, 0),
      );
      expect(widget.afterRenderCalls.last, (
        ContentWidgetPositionPreference.exact,
        const ContentWidgetRenderedCoordinate(top: 0, left: 28),
      ));
    },
  );

  testWidgets('ABOVE sits above the anchor and BELOW sits under the line', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc();
    final ContentWidgetRegistry registry = ContentWidgetRegistry();
    addTearDown(doc.dispose);
    addTearDown(registry.dispose);

    final _TestWidget above = _TestWidget(
      id: 'above',
      position: _pos(
        const Position(5, 1),
        preference: const <ContentWidgetPositionPreference>[
          ContentWidgetPositionPreference.above,
        ],
      ),
      bodyKey: 'above-body',
      size: const Size(50, 22),
    );
    final _TestWidget below = _TestWidget(
      id: 'below',
      position: _pos(
        const Position(5, 1),
        preference: const <ContentWidgetPositionPreference>[
          ContentWidgetPositionPreference.below,
        ],
      ),
      bodyKey: 'below-body',
      size: const Size(50, 22),
    );
    registry
      ..addContentWidget(above)
      ..addContentWidget(below);
    await _pumpView(tester, _view(doc, registry: registry));

    // Row 5 top = 80. ABOVE: 80 - 22 = 58. BELOW: 80 + 20 = 100.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey<String>('above-body'))),
      const Offset(0, 58),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey<String>('below-body'))),
      const Offset(0, 100),
    );
    expect(above.afterRenderCalls.last, (
      ContentWidgetPositionPreference.above,
      const ContentWidgetRenderedCoordinate(top: 58, left: 0),
    ));
    expect(below.afterRenderCalls.last, (
      ContentWidgetPositionPreference.below,
      const ContentWidgetRenderedCoordinate(top: 100, left: 0),
    ));
  });

  testWidgets(
    'changing preferences and moving via registry notifications rebuilds the '
    'overlay without a host setState',
    (WidgetTester tester) async {
      final Document doc = _doc();
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(doc.dispose);
      addTearDown(registry.dispose);
      final _TestWidget widget = _TestWidget(
        id: 'moving',
        position: _pos(
          const Position(5, 1),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.above,
          ],
        ),
        bodyKey: 'moving-body',
        size: const Size(50, 22),
      );
      registry.addContentWidget(widget);
      await _pumpView(tester, _view(doc, registry: registry));
      Finder body = find.byKey(const ValueKey<String>('moving-body'));
      expect(tester.getTopLeft(body), const Offset(0, 58));

      // Preference change: ABOVE -> BELOW at the same anchor (row 5 -> 100).
      registry.changeContentWidgetPosition(
        widget,
        _pos(
          const Position(5, 1),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.below,
          ],
        ),
      );
      await _pump(tester);
      expect(tester.getTopLeft(body), const Offset(0, 100));
      expect(
        widget.afterRenderCalls.last.$1,
        ContentWidgetPositionPreference.below,
      );

      // Upstream `layoutContentWidget` re-reads the widget's position getter.
      widget.position = _pos(
        const Position(7, 1),
        preference: const <ContentWidgetPositionPreference>[
          ContentWidgetPositionPreference.below,
        ],
      );
      registry.layoutContentWidget(widget);
      await _pump(tester);
      expect(tester.getTopLeft(body), const Offset(0, 140));

      // Explicit move: row 4 -> BELOW at 60 + 20 = 80.
      registry.moveContentWidget(
        widget,
        _pos(
          const Position(4, 1),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.below,
          ],
        ),
      );
      await _pump(tester);
      expect(tester.getTopLeft(body), const Offset(0, 80));

      // Move with no explicit position: falls back to `widget.position`
      // (row 6 -> BELOW at 100 + 20 = 120).
      widget.position = _pos(
        const Position(6, 1),
        preference: const <ContentWidgetPositionPreference>[
          ContentWidgetPositionPreference.below,
        ],
      );
      registry.moveContentWidget(widget);
      await _pump(tester);
      expect(tester.getTopLeft(body), const Offset(0, 120));
      expect(registry.positionFor('moving')!.position, const Position(6, 1));
    },
  );

  testWidgets(
    'the two-pass preference loop: a non-fitting ABOVE falls through to '
    'BELOW; a lone non-fitting preference is still used on pass 2',
    (WidgetTester tester) async {
      final Document doc = _doc();
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(doc.dispose);
      addTearDown(registry.dispose);

      // Row 1: anchor top 0, widget height 30. ABOVE cannot fit above the
      // line; BELOW is second in the preference list and fits (20..50).
      final _TestWidget fallback = _TestWidget(
        id: 'fallback',
        position: _pos(
          const Position(1, 1),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.above,
            ContentWidgetPositionPreference.below,
          ],
        ),
        bodyKey: 'fallback-body',
        size: const Size(50, 30),
      );
      // Only ABOVE: pass 2 takes it anyway so the widget touches the anchor
      // (upstream `_prepareRenderWidget` pass 2), top = 0 - 30 = -30.
      final _TestWidget onlyAbove = _TestWidget(
        id: 'only-above',
        position: _pos(
          const Position(1, 1),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.above,
          ],
        ),
        bodyKey: 'only-above-body',
        size: const Size(50, 30),
      );
      registry
        ..addContentWidget(fallback)
        ..addContentWidget(onlyAbove);
      await _pumpView(tester, _view(doc, registry: registry));

      expect(
        tester.getTopLeft(find.byKey(const ValueKey<String>('fallback-body'))),
        const Offset(0, 20),
      );
      expect(fallback.afterRenderCalls.last, (
        ContentWidgetPositionPreference.below,
        const ContentWidgetRenderedCoordinate(top: 20, left: 0),
      ));
      expect(
        tester.getTopLeft(
          find.byKey(const ValueKey<String>('only-above-body')),
        ),
        const Offset(0, -30),
      );
      expect(onlyAbove.afterRenderCalls.last, (
        ContentWidgetPositionPreference.above,
        const ContentWidgetRenderedCoordinate(top: -30, left: 0),
      ));
    },
  );

  testWidgets('non-overflow widgets are clamped to the viewport and clipped; '
      'allowEditorOverflow keeps the anchor outside the clamp and outside the '
      'ClipRect', (WidgetTester tester) async {
    final Document doc = _doc();
    final ContentWidgetRegistry registry = ContentWidgetRegistry();
    addTearDown(doc.dispose);
    addTearDown(registry.dispose);

    // Column 25 -> x = 24 * 14 = 336; widget 100 wide does not fit in 400.
    final _TestWidget inEditor = _TestWidget(
      id: 'in-editor',
      position: _pos(
        const Position(5, 25),
        preference: const <ContentWidgetPositionPreference>[
          ContentWidgetPositionPreference.below,
        ],
      ),
      bodyKey: 'in-editor-body',
      size: const Size(100, 20),
    );
    final _TestWidget overflow = _TestWidget(
      id: 'overflow',
      position: _pos(
        const Position(5, 25),
        preference: const <ContentWidgetPositionPreference>[
          ContentWidgetPositionPreference.below,
        ],
      ),
      allowEditorOverflow: true,
      bodyKey: 'overflow-body',
      size: const Size(100, 20),
    );
    registry
      ..addContentWidget(inEditor)
      ..addContentWidget(overflow);
    await _pumpView(tester, _view(doc, registry: registry));

    // Non-overflow: left = viewportWidth - width = 400 - 100 = 300.
    final Finder inEditorBody = find.byKey(
      const ValueKey<String>('in-editor-body'),
    );
    expect(tester.getTopLeft(inEditorBody), const Offset(300, 100));
    expect(
      find
          .ancestor(of: inEditorBody, matching: find.byType(ClipRect))
          .evaluate()
          .isNotEmpty,
      isTrue,
      reason: 'a non-overflow widget is clipped like linesContent',
    );

    // Overflow: left = anchor 336 (no clamp), extends past the editor's
    // right edge and has no ClipRect ancestor.
    final Finder overflowBody = find.byKey(
      const ValueKey<String>('overflow-body'),
    );
    expect(tester.getTopLeft(overflowBody), const Offset(336, 100));
    expect(tester.getRect(overflowBody).right, 436);
    expect(
      find
          .ancestor(of: overflowBody, matching: find.byType(ClipRect))
          .evaluate()
          .isEmpty,
      isTrue,
      reason: 'allowEditorOverflow renders outside the clipped content stack',
    );
    expect(
      find.ancestor(
        of: overflowBody,
        matching: find.byKey(const ValueKey<String>('content-widget-overflow')),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'the host allowOverflow option gates the widget flag (effective flag = '
    'widget.allowEditorOverflow && allowOverflow)',
    (WidgetTester tester) async {
      final Document doc = _doc();
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(doc.dispose);
      addTearDown(registry.dispose);
      final _TestWidget overflow = _TestWidget(
        id: 'overflow',
        position: _pos(const Position(5, 25)),
        allowEditorOverflow: true,
        bodyKey: 'overflow-body',
        size: const Size(100, 20),
      );
      registry.addContentWidget(overflow);

      // The view's overlay origin is its own content box (no gutter), so a
      // content-relative EXACT widget sits at the raw anchor x = 336, in the
      // unclipped overflow layer. `contentLeft` (the gutter compensation of
      // upstream `_prepareRenderWidgetAtExactPositionOverflowing`) is 0 here
      // and is exercised on `ContentWidgetViewportGeometry` directly in
      // `content_widgets_test.dart`.
      await _pumpView(tester, _view(doc, registry: registry));
      final Finder body = find.byKey(const ValueKey<String>('overflow-body'));
      expect(tester.getTopLeft(body), const Offset(336, 80));
      expect(
        find
            .ancestor(of: body, matching: find.byType(ClipRect))
            .evaluate()
            .isEmpty,
        isTrue,
      );

      // allowOverflow: false is upstream's `EditorOption.allowOverflow`; the
      // effective flag is widget.allowEditorOverflow && host.allowOverflow, so
      // the widget becomes a clipped in-editor widget. EXACT is still not
      // clamped horizontally: left = 336, but now inside the ClipRect.
      await tester.pumpWidget(
        _view(doc, registry: registry, allowOverflow: false),
      );
      await _pump(tester);
      expect(tester.getTopLeft(body), const Offset(336, 80));
      expect(
        find
            .ancestor(of: body, matching: find.byType(ClipRect))
            .evaluate()
            .isNotEmpty,
        isTrue,
      );
    },
  );

  testWidgets(
    'an offscreen widget stays mounted offstage, reports afterRender(null, '
    'null), appears when scrolled into range and hides again',
    (WidgetTester tester) async {
      final Document doc = _doc();
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(doc.dispose);
      addTearDown(registry.dispose);
      addTearDown(scroll.dispose);
      final _TestWidget widget = _TestWidget(
        id: 'offscreen',
        position: _pos(const Position(15, 1)),
        bodyKey: 'offscreen-body',
        size: const Size(50, 20),
      );
      registry.addContentWidget(widget);
      await _pumpView(tester, _view(doc, registry: registry, scroll: scroll));

      // Row 15 top = 280; the viewport shows rows 1..10 at scrollTop 0.
      expect(
        find.byKey(const ValueKey<String>('offscreen-body')),
        findsNothing,
      );
      expect(
        find.byKey(
          const ValueKey<String>('offscreen-body'),
          skipOffstage: false,
        ),
        findsOneWidget,
        reason: 'the DOM node stays in the tree (visibility: hidden upstream)',
      );
      expect(widget.afterRenderCalls, isNotEmpty);
      expect(widget.afterRenderCalls.last, (null, null));

      // Scroll to 100: visible rows 6..15; row 15 top = 280 - 100 = 180.
      scroll.setScrollPosition(top: 100);
      await _pump(tester);
      final Finder visible = find.byKey(
        const ValueKey<String>('offscreen-body'),
      );
      expect(visible, findsOneWidget);
      expect(tester.getTopLeft(visible), const Offset(0, 180));
      expect(widget.afterRenderCalls.last, (
        ContentWidgetPositionPreference.exact,
        const ContentWidgetRenderedCoordinate(top: 180, left: 0),
      ));

      // Scroll back: hidden again, still mounted, afterRender(null, null).
      scroll.setScrollPosition(top: 0);
      await _pump(tester);
      expect(
        find.byKey(const ValueKey<String>('offscreen-body')),
        findsNothing,
      );
      expect(
        find.byKey(
          const ValueKey<String>('offscreen-body'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      expect(widget.afterRenderCalls.last, (null, null));
    },
  );

  testWidgets(
    'listener-driven add, id replacement and removal rebuild the view without '
    'a host setState',
    (WidgetTester tester) async {
      final Document doc = _doc();
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(doc.dispose);
      addTearDown(registry.dispose);
      await _pumpView(tester, _view(doc, registry: registry));
      expect(find.byKey(const ValueKey<String>('a-body')), findsNothing);

      final _TestWidget first = _TestWidget(
        id: 'slot',
        position: _pos(const Position(3, 1)),
        bodyKey: 'a-body',
      );
      registry.addContentWidget(first);
      await _pump(tester);
      expect(find.byKey(const ValueKey<String>('a-body')), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey<String>('a-body'))),
        const Offset(0, 40),
      );

      // Same id replaces in place: old body gone, new body at the new anchor.
      final _TestWidget second = _TestWidget(
        id: 'slot',
        position: _pos(const Position(6, 1)),
        bodyKey: 'b-body',
      );
      registry.addContentWidget(second);
      await _pump(tester);
      expect(find.byKey(const ValueKey<String>('a-body')), findsNothing);
      expect(find.byKey(const ValueKey<String>('b-body')), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey<String>('b-body'))),
        const Offset(0, 100),
      );
      expect(first.disposed, isTrue);
      expect(second.disposed, isFalse);
      expect(registry.length, 1);

      // Removal: gone, synchronously via the ChangeNotifier listener.
      expect(registry.removeContentWidget('slot'), isTrue);
      await _pump(tester);
      expect(find.byKey(const ValueKey<String>('b-body')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('b-body'), skipOffstage: false),
        findsNothing,
      );
      expect(second.disposed, isFalse);
    },
  );

  testWidgets(
    'swapping the contentWidgetRegistry prop re-subscribes the view',
    (WidgetTester tester) async {
      final Document doc = _doc();
      final ContentWidgetRegistry first = ContentWidgetRegistry();
      final ContentWidgetRegistry second = ContentWidgetRegistry();
      addTearDown(doc.dispose);
      addTearDown(first.dispose);
      addTearDown(second.dispose);

      final _TestWidget a = _TestWidget(
        id: 'a',
        position: _pos(const Position(2, 1)),
        bodyKey: 'a-body',
      );
      first.addContentWidget(a);
      await _pumpView(tester, _view(doc, registry: first));
      expect(find.byKey(const ValueKey<String>('a-body')), findsOneWidget);

      await tester.pumpWidget(_view(doc, registry: second));
      await _pump(tester);
      expect(find.byKey(const ValueKey<String>('a-body')), findsNothing);

      // The old registry no longer drives the view.
      first.addContentWidget(
        _TestWidget(
          id: 'old',
          position: _pos(const Position(3, 1)),
          bodyKey: 'old-body',
        ),
      );
      await _pump(tester);
      expect(find.byKey(const ValueKey<String>('old-body')), findsNothing);

      // The new registry does.
      second.addContentWidget(
        _TestWidget(
          id: 'new',
          position: _pos(const Position(4, 1)),
          bodyKey: 'new-body',
        ),
      );
      await _pump(tester);
      expect(find.byKey(const ValueKey<String>('new-body')), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey<String>('new-body'))),
        const Offset(0, 60),
      );
    },
  );

  testWidgets(
    'beforeRender preferred dimensions drive ABOVE placement; a throwing '
    'beforeRender falls back to the measured widget',
    (WidgetTester tester) async {
      final Document doc = _doc();
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(doc.dispose);
      addTearDown(registry.dispose);

      // Actual height 20, preferred height 40: ABOVE top = 80 - 40 = 40.
      final _TestWidget preferred = _TestWidget(
        id: 'preferred',
        position: _pos(
          const Position(5, 1),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.above,
          ],
        ),
        bodyKey: 'preferred-body',
        size: const Size(50, 20),
        beforeRenderSize: const Size(50, 40),
      );
      // Throwing beforeRender: ignore it and use the measured 20 -> 80 - 20.
      final _TestWidget throwing = _TestWidget(
        id: 'throwing',
        position: _pos(
          const Position(5, 1),
          preference: const <ContentWidgetPositionPreference>[
            ContentWidgetPositionPreference.above,
          ],
        ),
        bodyKey: 'throwing-body',
        size: const Size(50, 20),
        throwOnBeforeRender: true,
      );
      registry
        ..addContentWidget(preferred)
        ..addContentWidget(throwing);
      await _pumpView(tester, _view(doc, registry: registry));

      expect(
        tester.getTopLeft(find.byKey(const ValueKey<String>('preferred-body'))),
        const Offset(0, 40),
      );
      expect(preferred.beforeRenderCalls, greaterThan(0));
      expect(preferred.afterRenderCalls.last, (
        ContentWidgetPositionPreference.above,
        const ContentWidgetRenderedCoordinate(top: 40, left: 0),
      ));
      expect(
        tester.getTopLeft(find.byKey(const ValueKey<String>('throwing-body'))),
        const Offset(0, 60),
      );
      expect(throwing.beforeRenderCalls, greaterThan(0));
    },
  );

  testWidgets(
    'useDisplayNone keeps the widget offstage while afterRender still reports '
    'the selected placement',
    (WidgetTester tester) async {
      final Document doc = _doc();
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(doc.dispose);
      addTearDown(registry.dispose);
      final _TestWidget widget = _TestWidget(
        id: 'hidden',
        position: _pos(const Position(3, 1)),
        useDisplayNone: true,
        bodyKey: 'hidden-body',
      );
      registry.addContentWidget(widget);
      await _pumpView(tester, _view(doc, registry: registry));

      expect(find.byKey(const ValueKey<String>('hidden-body')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('hidden-body'), skipOffstage: false),
        findsOneWidget,
      );
      expect(widget.afterRenderCalls, isNotEmpty);
      // Upstream measures a `display: none` node as 0x0 (unless beforeRender
      // supplies dimensions), so the exact coordinate is still the anchor.
      expect(widget.afterRenderCalls.last, (
        ContentWidgetPositionPreference.exact,
        const ContentWidgetRenderedCoordinate(top: 40, left: 0),
      ));
    },
  );

  testWidgets(
    'the ViewModel projection positions content widgets by view row and hides '
    'folded-away model lines',
    (WidgetTester tester) async {
      final Document doc = _doc(lines: 10);
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
      });
      addTearDown(registry.dispose);

      // Fold 3..8: view rows are m1, m2, m3 (head), m9, m10.
      viewModel.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 3, endLine: 8),
      ]);
      expect(viewModel.viewLineCount, 5);

      final _TestWidget visible = _TestWidget(
        id: 'visible',
        position: _pos(const Position(9, 1)),
        bodyKey: 'visible-body',
      );
      final _TestWidget hidden = _TestWidget(
        id: 'folded',
        position: _pos(const Position(5, 1)),
        bodyKey: 'folded-body',
      );
      registry
        ..addContentWidget(visible)
        ..addContentWidget(hidden);
      await _pumpView(
        tester,
        _view(doc, registry: registry, viewModel: viewModel),
      );

      // m9 is view row 4 -> top 3 * 20 = 60 (not model line 9 * 20 = 160).
      expect(
        tester.getTopLeft(find.byKey(const ValueKey<String>('visible-body'))),
        const Offset(0, 60),
      );
      expect(visible.afterRenderCalls.last, isNot((null, null)));

      // m5 is folded away: modelPositionIsVisible false -> no anchor, hidden.
      expect(find.byKey(const ValueKey<String>('folded-body')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('folded-body'), skipOffstage: false),
        findsOneWidget,
      );
      expect(hidden.afterRenderCalls.last, (null, null));
    },
  );

  testWidgets(
    'a press on a content widget does not move the caret (CONTENT_WIDGET), '
    'and suppressMouseDown keeps the widget tap while requesting focus',
    (WidgetTester tester) async {
      final Document doc = _doc();
      final ContentWidgetRegistry registry = ContentWidgetRegistry();
      addTearDown(doc.dispose);
      addTearDown(registry.dispose);
      final List<Position> moved = <Position>[];
      int plainTaps = 0;
      int suppressTaps = 0;

      final _TestWidget plain = _TestWidget(
        id: 'plain',
        position: _pos(const Position(3, 1)),
        bodyKey: 'plain-body',
        size: const Size(80, 24),
        onTap: () => plainTaps++,
      );
      final _TestWidget suppress = _TestWidget(
        id: 'suppress',
        position: _pos(const Position(7, 1)),
        bodyKey: 'suppress-body',
        size: const Size(80, 24),
        suppressMouseDown: true,
        onTap: () => suppressTaps++,
      );
      // A content widget with no interactive child at all: its box is still
      // the press target (CONTENT_WIDGET), so the caret does not move.
      final _TestWidget passive = _TestWidget(
        id: 'passive',
        position: _pos(const Position(9, 1)),
        bodyKey: 'passive-body',
        size: const Size(80, 24),
      );
      registry
        ..addContentWidget(plain)
        ..addContentWidget(suppress)
        ..addContentWidget(passive);
      await _pumpView(
        tester,
        _view(doc, registry: registry, onCaretMoved: moved.add),
      );

      // Row 3 top 40, widget 24 high -> press at its centre (40, 52). The
      // widget handles the tap, but the editor's mouse-down (which would move
      // the caret) is not started: `targetIsWidget` is not `targetIsContent`.
      await tester.tapAt(const Offset(40, 52));
      await _pump(tester);
      expect(plainTaps, 1);
      expect(moved, isEmpty);

      // A press on text outside the widget still moves the caret.
      await tester.tapAt(const Offset(200, 52));
      await _pump(tester);
      expect(moved, isNotEmpty);
      expect(moved.last.lineNumber, 3);
      moved.clear();

      // Row 7 top 120 -> centre (40, 132). `suppressMouseDown` does not
      // swallow the widget's own tap, but the editor still does not move the
      // caret; the editor also requests focus (`focus(); e.preventDefault()`).
      await tester.tapAt(const Offset(40, 132));
      await _pump(tester);
      expect(suppressTaps, 1);
      expect(moved, isEmpty);

      // Row 9 top 160 -> centre (40, 172): the passive widget's own box is the
      // target even though it has no interactive child; the text underneath
      // must not receive the press.
      await tester.tapAt(const Offset(40, 172));
      await _pump(tester);
      expect(moved, isEmpty);
    },
  );

  testWidgets('a content widget is hit-testable and receives taps above the '
      'text', (WidgetTester tester) async {
    final Document doc = _doc();
    final ContentWidgetRegistry registry = ContentWidgetRegistry();
    addTearDown(doc.dispose);
    addTearDown(registry.dispose);
    int taps = 0;
    final _TestWidget widget = _TestWidget(
      id: 'clickable',
      position: _pos(const Position(5, 1)),
      bodyKey: 'clickable-body',
      size: const Size(80, 24),
      onTap: () => taps++,
    );
    registry.addContentWidget(widget);
    await _pumpView(tester, _view(doc, registry: registry));

    final Finder body = find.byKey(const ValueKey<String>('clickable-body'));
    expect(tester.getTopLeft(body), const Offset(0, 80));
    await tester.tap(body);
    await tester.pump();
    expect(taps, 1);
  });
}
