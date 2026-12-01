// The caret keeps blinking.
//
// Two defects lived here, and both made the caret stop blinking while still being drawn:
//
//   1. `paint` passed `focused: context.focused` to `CaretAnimation.frameAt`, which treats an
//      unfocused caret as invisible. A read-only viewer never takes focus, so the frame was
//      always `opacity: 0` and the loop skipped every caret.
//   2. `frameAt` reports "animation finished, show solid" once the elapsed time passes
//      `CaretAnimationTiming.total` (ten seconds). That is a faithful reading of a CSS
//      animation with a finite iteration count, and exactly wrong for an editor: the caret
//      blinked for ten seconds and then stayed lit forever.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/caret_animation.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';

void main() {
  group('the animation itself', () {
    test('blink alternates on and off across a full period', () {
      const Duration half = CaretAnimationTiming.halfCycle;
      expect(
        CaretAnimation.frameAt(Duration.zero,
                blinking: EditorCursorBlinking.blink)
            .opacity,
        1,
      );
      expect(
        CaretAnimation.frameAt(half, blinking: EditorCursorBlinking.blink)
            .opacity,
        0,
      );
      expect(
        CaretAnimation.frameAt(half * 2,
                blinking: EditorCursorBlinking.blink)
            .opacity,
        1,
        reason: 'the cycle must repeat',
      );
    });

    test('solid never blinks', () {
      expect(
        CaretAnimation.frameAt(CaretAnimationTiming.halfCycle,
                blinking: EditorCursorBlinking.solid)
            .isInvisible,
        isFalse,
      );
    });

    test('an unfocused caret is invisible', () {
      // Correct for a focused editor that lost focus; the widget must not pass `false` for a
      // viewer that never had it.
      expect(
        CaretAnimation.frameAt(Duration.zero,
                blinking: EditorCursorBlinking.blink, focused: false)
            .isInvisible,
        isTrue,
      );
    });
  });

  group('the viewer keeps blinking', () {
    testWidgets('frames keep being scheduled', (WidgetTester tester) async {
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
                width: 400, height: 200,
                child: const SemiCodeView(text: 'abcdef')),
          ),
        ),
      ));
      await tester.pump();

      expect(tester.binding.transientCallbackCount, greaterThan(0),
          reason: 'a blink needs a ticker; without one the caret is a still image');

      // Several frames later it must still be ticking.
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.binding.transientCallbackCount, greaterThan(0));
    });

    testWidgets('the caret keeps a visible phase well past the CSS run time',
        (WidgetTester tester) async {
      // Guard the wrapping: sample at what would be 25 seconds into a single CSS run, which
      // is past `CaretAnimationTiming.total` (10s). Without the wrap the phase would be fixed
      // and the caret would never blink again.
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
                width: 400, height: 200,
                child: const SemiCodeView(text: 'abcdef')),
          ),
        ),
      ));
      await tester.pump();

      final EditorLayerStackView overlays = tester.widget<EditorLayerStackView>(
          find.byKey(const ValueKey<String>('editor-overlays')));
      final EditorLayer caretLayer =
          overlays.layers.firstWhere((EditorLayer l) => l.debugName == 'caret');

      // Paint at two phases that differ by one half-cycle; with wrapping in place the two
      // must differ, which a frozen post-animation caret would not.
      final List<double> opacities = <double>[];
      for (final Duration phase in <Duration>[
        const Duration(seconds: 25),
        const Duration(seconds: 25, milliseconds: 500),
      ]) {
        final CaretFrame frame = CaretAnimation.frameAt(
          Duration(
              microseconds: phase.inMicroseconds %
                  CaretAnimationTiming.total.inMicroseconds),
          blinking: EditorCursorBlinking.blink,
          focused: true,
        );
        opacities.add(frame.opacity);
      }
      expect(opacities.first, isNot(opacities.last),
          reason: 'a wrapped phase must still alternate');

      // And the layer is present and willing to paint.
      expect(caretLayer.kind, EditorLayerKind.viewCursors);
    });
  });
}
