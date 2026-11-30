// batch958 — replay of tool/ts2dart/_batch958_truth.json, recorded from the
// real `contentHoverWidget.ts` geometry and proximity logic.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/content_hover_widget.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch958_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _Editor {
  bool hasModelValue = true;

  bool hasModel() => hasModelValue;
}

num _close(num a) => a;

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch958 contentHoverWidget (truth replay)', () {
    test('computeDistanceFromPointToRectangle matches truth', () {
      for (final Object? raw in truth['distance']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final num actual = computeDistanceFromPointToRectangle(
          c['px']! as num,
          c['py']! as num,
          c['left']! as num,
          c['top']! as num,
          c['width']! as num,
          c['height']! as num,
        );
        expect(actual, closeTo(c['result']! as num, 1e-9),
            reason: 'p=(${c['px']},${c['py']}) rect='
                '(${c['left']},${c['top']},${c['width']},${c['height']})');
      }
    });

    test('isMouseGettingCloser latches, tolerates 4px and tracks the minimum',
        () {
      for (final Object? raw
          in truth['isMouseGettingCloser']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final List<Object?> steps = c['steps']! as List<Object?>;

        final ContentHoverWidget sut = ContentHoverWidget(_Editor());
        final RenderedContentHoverLike rendered =
            RenderedContentHoverLike(showAtPosition: <String, int>{'lineNumber': 1});
        sut.setRenderedHover(rendered);
        sut.domNodePagePositionProvider = (Object? _) =>
            const HoverDomNodePagePosition(
                left: 100, top: 100, width: 200, height: 100);

        for (final Object? stepRaw in steps) {
          final Map<String, Object?> step = stepRaw as Map<String, Object?>;
          final bool actual =
              sut.isMouseGettingCloser(step['x']! as num, step['y']! as num);
          expect(actual, step['result'],
              reason: '$name at (${step['x']},${step['y']})');
          if (step['closest'] != null) {
            expect(rendered.closestMouseDistance,
                closeTo(step['closest']! as num, 1e-9),
                reason: '$name closest after (${step['x']},${step['y']})');
          }
        }
        sut.dispose();
      }
    });

    test('no rendered hover never reports the mouse as getting closer', () {
      final ContentHoverWidget sut = ContentHoverWidget(_Editor());
      expect(sut.isMouseGettingCloser(0, 0), isFalse);
      sut.dispose();
    });

    test('_applyDimensions / _applyMaxDimensions coerce number|string', () {
      for (final Object? raw in truth['dimensions']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final InMemoryHoverWidgetDom container = InMemoryHoverWidgetDom();
        ContentHoverWidget.applyDimensions(
            container, c['w']!, c['h']!);
        expect(container.styles['width'], c['widthCss'],
            reason: 'w=${c['w']}');
        expect(container.styles['height'], c['heightCss'],
            reason: 'h=${c['h']}');

        ContentHoverWidget.applyMaxDimensions(
            container, c['w']!, c['h']!);
        expect(container.maxStyles['maxWidth'], c['widthCss']);
        expect(container.maxStyles['maxHeight'], c['heightCss']);
      }
    });

    test('_findAvailableSpaceVertically picks above/below by preference', () {
      final ContentHoverWidget sut = ContentHoverWidget(_Editor());
      sut.setRenderedHover(
          RenderedContentHoverLike(showAtPosition: <String, int>{'lineNumber': 3}));
      sut.availableVerticalSpaceAbove = (Object _) => 400;
      sut.availableVerticalSpaceBelow = (Object _) => 200;

      sut.installPositionPreferenceForReplay(ContentHoverPositionPreference.ABOVE);
      expect(sut.findAvailableSpaceVertically(), 400);
      sut.installPositionPreferenceForReplay(ContentHoverPositionPreference.BELOW);
      expect(sut.findAvailableSpaceVertically(), 200);

      // No rendered hover → null.
      sut.setRenderedHover(null);
      expect(sut.findAvailableSpaceVertically(), isNull);
      sut.dispose();
    });

    test('_findMaximumRenderingHeight matches truth', () {
      for (final Object? raw in truth['renderingHeight']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final ContentHoverWidget sut = ContentHoverWidget(_Editor());
        final bool hasPosition = c['above'] != null || c['below'] != null;
        sut.setRenderedHover(hasPosition
            ? RenderedContentHoverLike(
                showAtPosition: <String, int>{'lineNumber': 1})
            : null);
        final num? above = c['above'] as num?;
        final num? below = c['below'] as num?;
        sut.availableVerticalSpaceAbove =
            (Object _) => above ?? 0;
        sut.availableVerticalSpaceBelow =
            (Object _) => below ?? 0;
        sut.installPositionPreferenceForReplay(
            c['preference'] == 'ABOVE'
                ? ContentHoverPositionPreference.ABOVE
                : ContentHoverPositionPreference.BELOW);

        final List<num> children =
            (c['children']! as List<Object?>).cast<num>();
        sut.hoverContentsChildrenLength = () => children.length;
        sut.hoverContentsChildrenHeights = () => children;
        // The port reads heights through the hook array.
        final ContentHoverWidget widget = sut;

        final num? expected = c['computed'] as num?;
        final num? actual = widget.findMaximumRenderingHeight();
        if (expected == null) {
          expect(actual, isNull, reason: 'preference=${c['preference']}');
        } else {
          expect(actual, closeTo(expected, 1e-9),
              reason: 'preference=${c['preference']} above=$above below=$below');
        }
        sut.dispose();
      }
    });

    test('_findMaximumRenderingWidth matches truth', () {
      for (final Object? raw in truth['renderingWidth']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final ContentHoverWidget sut = ContentHoverWidget(_Editor());
        sut.setRenderedHover(null);
        sut.installContentWidthForReplay(c['contentWidth'] as num?);
        (sut.getDomNode() as InMemoryHoverWidgetDom)
            .setClientSize(c['clientWidth']! as num, 100);
        sut.hoverElementOverflowsHook = () => c['overflowing']! as bool;
        sut.bodyClientAreaWidth = () => c['bodyWidth']! as num;

        expect(sut.findMaximumRenderingWidth(), c['result'],
            reason: 'overflowing=${c['overflowing']} '
                'client=${c['clientWidth']} content=${c['contentWidth']}');
        sut.dispose();
      }
    });

    test('_findMaximumRenderingWidth requires a model', () {
      final _Editor editor = _Editor()..hasModelValue = false;
      final ContentHoverWidget sut = ContentHoverWidget(editor);
      expect(sut.findMaximumRenderingWidth(), isNull);
      sut.dispose();
    });

    test('_resize records last dimensions and adjusted CSS', () {
      final ContentHoverWidget sut = ContentHoverWidget(_Editor());
      sut.resize(const HoverDimension(320, 210));
      expect(ContentHoverWidget.lastDimensions.width, 320);
      expect(ContentHoverWidget.lastDimensions.height, 210);
      final InMemoryHoverWidgetDom dom =
          sut.getDomNode() as InMemoryHoverWidgetDom;
      expect(dom.styles['width'], '320px');
      expect(dom.styles['height'], '210px');
      sut.dispose();
    });

    test('_updateFont ratio and widget id', () {
      expect(ContentHoverWidget.fontLineHeightRatio(13, 19), closeTo(19 / 13, 1e-9));
      expect(ContentHoverWidget.ID,
          'editor.contrib.resizableContentHoverWidget');
      final ContentHoverWidget sut = ContentHoverWidget(_Editor());
      expect(sut.getId(), ContentHoverWidget.ID);
      sut.dispose();
    });
  });
}
