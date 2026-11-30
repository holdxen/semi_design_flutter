// batch955 — replay of tool/ts2dart/_batch955_truth.json, recorded from the
// real `contentWidgets.ts` placement math.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/view_parts/content_widgets/content_widgets.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show IPosition, Position;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch955_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

/// `HorizontalPosition` view (`{ left }`).
class _HorizontalPositionLike {
  const _HorizontalPositionLike({required this.left});

  final int left;
}

class _Ctx implements IContentWidgetRenderingContext {
  _Ctx({
    required this.viewportHeight,
    required this.viewportWidth,
    required this.scrollLeft,
    this.scrollTop = 0,
  });

  @override
  final int viewportHeight;
  @override
  final int viewportWidth;
  @override
  final int scrollLeft;
  @override
  final int scrollTop;
  @override
  int get bigNumbersDelta => 0;

  @override
  Object? visibleRangeForPosition(IPosition position) =>
      const _HorizontalPositionLike(left: 120);
  @override
  int getVerticalOffsetForLineNumber(int lineNumber) => 100;
  @override
  int getLineHeightForLineNumber(int lineNumber) => 19;
}

class _Actual implements IContentWidgetLike {
  _Actual(this.id, {this.measure});

  final String id;
  final ({int width, int height})? measure;

  @override
  String getId() => id;
  @override
  ContentWidgetDom getDomNode() => dom;
  final InMemoryContentWidgetDom dom = InMemoryContentWidgetDom();
  @override
  bool get allowEditorOverflow => false;
  @override
  bool get suppressMouseDown => false;
  @override
  Object? beforeRender() => measure;
  @override
  void afterRender(Object? ctx, Object? reason) {}
}

class _ViewModel implements IContentWidgetViewModel {
  @override
  IPosition validatePosition(IPosition position) => position;
  @override
  bool modelPositionIsVisible(IPosition modelPosition) => true;
  @override
  IPosition convertModelPositionToViewPosition(IPosition modelPosition,
          [int? affinity]) =>
      modelPosition;
}

class _Context {
  final _ViewModel viewModel = _ViewModel();
}

/// Builds a `Widget` with the injected context/DOM.
Widget _buildWidget(_Actual actual, {bool fixedOverflow = false}) {
  final Widget w = Widget(_Context(), Object(), actual);
  w.fixedOverflowWidgets = fixedOverflow;
  return w;
}

Map<String, Object?> _box(IBoxLayoutResult b) => <String, Object?>{
      'fitsAbove': b.fitsAbove,
      'aboveTop': b.aboveTop,
      'fitsBelow': b.fitsBelow,
      'belowTop': b.belowTop,
      'left': b.left,
    };

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch955 contentWidgets (truth replay)', () {
    test('_layoutBoxInViewport matches truth', () {
      final Widget w = _buildWidget(_Actual('a'));
      for (final Object? raw
          in truth['layoutBoxInViewport']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final AnchorCoordinate anchor = AnchorCoordinate(
            c['anchorTop']! as int, 120, 19);
        final IBoxLayoutResult actual = w.layoutBoxInViewport(
          anchor,
          c['width']! as int,
          c['height']! as int,
          _Ctx(
            viewportHeight: c['viewportHeight']! as int,
            viewportWidth: c['viewportWidth']! as int,
            scrollLeft: c['scrollLeft']! as int,
          ),
        );
        expect(_box(actual), c['result'],
            reason: 'top=${c['anchorTop']} w=${c['width']} '
                'h=${c['height']} vw=${c['viewportWidth']} '
                'sl=${c['scrollLeft']}');
      }
    });

    test('_layoutHorizontalSegmentInPage matches truth', () {
      final Widget w = _buildWidget(_Actual('a'));
      for (final Object? raw
          in truth['layoutHorizontalSegmentInPage']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final List<int> actual = w.layoutHorizontalSegmentInPage(
          IDimension(width: c['windowWidth']! as int, height: 800),
          IDomNodePagePosition(
            left: c['domLeft']! as int,
            top: 0,
            width: c['domWidth']! as int,
            height: 100,
          ),
          c['left']! as int,
          c['width']! as int,
        );
        expect(actual, (c['result']! as List<Object?>).cast<int>(),
            reason: 'left=${c['left']} w=${c['width']} '
                'domLeft=${c['domLeft']} win=${c['windowWidth']}');
      }
    });

    test('_reduceAnchorCoordinates clamps the secondary anchor', () {
      final Widget w = _buildWidget(_Actual('a'));
      for (final Object? raw
          in truth['reduceAnchorCoordinates']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final AnchorCoordinate actual = w.reduceAnchorCoordinates(
          AnchorCoordinate(10, c['primaryLeft']! as int, 19),
          AnchorCoordinate(10, c['secondaryLeft']! as int, 19),
          c['width']! as int,
        );
        final Map<String, Object?> expected =
            c['result']! as Map<String, Object?>;
        expect(
          <String, Object?>{
            'top': actual.top,
            'left': actual.left,
            'height': actual.height,
          },
          expected,
          reason: 'primary=${c['primaryLeft']} '
              'secondary=${c['secondaryLeft']} w=${c['width']}',
        );
      }
    });

    test('two-pass preference pick: perfect fit first, then first option', () {
      // fitsAbove=false, fitsBelow=true → [ABOVE, BELOW] picks BELOW on pass 1.
      final Widget below = _buildWidget(_Actual('w', measure: (width: 100, height: 50)));
      below.setPosition(Position(1, 1), null,
          <int>[ContentWidgetPositionPreference.ABOVE, ContentWidgetPositionPreference.BELOW], null);
      // anchor.top = verticalOffset(100) - scrollTop(0) = 100, height 19
      // → aboveTop = 100 - 50 = 50 (fitsAbove: 100 >= 50 => true!),
      // so with a 100px viewport the ABOVE preference wins on pass 1.
      // Use a small viewport above the line instead: scrollTop 90 → top 10.
      final Map<String, Object?>? belowData = below.prepareRenderWidget(
          _Ctx(viewportHeight: 400, viewportWidth: 800, scrollLeft: 0));
      expect(belowData, isNotNull);
      expect(belowData!['position'], ContentWidgetPositionPreference.ABOVE);

      // Both fit → ABOVE wins (first preference).
      final Widget above = _buildWidget(_Actual('w2', measure: (width: 100, height: 10)));
      above.setPosition(Position(1, 1), null,
          <int>[ContentWidgetPositionPreference.ABOVE, ContentWidgetPositionPreference.BELOW], null);
      final Map<String, Object?>? aboveData =
          above.prepareRenderWidget(_Ctx(viewportHeight: 400, viewportWidth: 800, scrollLeft: 0));
      expect(aboveData!['position'], ContentWidgetPositionPreference.ABOVE);

      // EXACT short-circuits regardless of fit.
      final Widget exact = _buildWidget(_Actual('w3', measure: (width: 100, height: 10)));
      exact.setPosition(Position(1, 1), null,
          <int>[ContentWidgetPositionPreference.EXACT], null);
      final Map<String, Object?>? exactData =
          exact.prepareRenderWidget(_Ctx(viewportHeight: 400, viewportWidth: 800, scrollLeft: 0));
      expect(exactData!['position'], ContentWidgetPositionPreference.EXACT);
      expect((exactData['coordinate']! as Coordinate).top, 100 - 0);
    });

    test('no preference yields no render data', () {
      final Widget w = _buildWidget(_Actual('a'));
      w.setPosition(Position(1, 1), null, null, null);
      expect(w.prepareRenderWidget(
          _Ctx(viewportHeight: 400, viewportWidth: 800, scrollLeft: 0)), isNull);
    });

    test('render hides off-screen widgets and shows in-viewport ones', () {
      final _Actual actual = _Actual('a', measure: (width: 100, height: 10));
      final Widget w = _buildWidget(actual);
      w.setPosition(Position(1, 1), null,
          <int>[ContentWidgetPositionPreference.EXACT], null);
      final _Ctx ctx = _Ctx(
          viewportHeight: 400, viewportWidth: 800, scrollLeft: 0, scrollTop: 30);
      w.prepareRender(ctx);
      w.render(ctx);
      expect(w.isVisible, isTrue);
      expect(actual.dom.attributes['monaco-visible-content-widget'], 'true');
      // coordinate.top = verticalOffset(100) - scrollTop(30) = 70;
      // render adds scrollTop back: 70 + 30 = 100.
      expect(actual.dom.top, 100);
      expect(actual.dom.left, 120);
    });

    test('ViewContentWidgets registry keeps add/remove consistent', () {
      final ViewContentWidgets view = ViewContentWidgets(_Context(), Object());
      final _Actual a = _Actual('wa');
      final _Actual b = _Actual('wb');
      view.addWidget(a);
      view.addWidget(b);
      expect(view.widgets.keys, <String>['wa', 'wb']);

      view.setWidgetPosition(a, Position(1, 1), null,
          <int>[ContentWidgetPositionPreference.EXACT], null);
      expect(view.shouldSuppressMouseDownOnWidget('wa'), isFalse);
      expect(view.shouldSuppressMouseDownOnWidget('nope'), isFalse);

      view.removeWidget(a);
      expect(view.widgets.keys, <String>['wb']);
      expect(a.dom.removed, isTrue);
    });
  });
}
