// Behaviour matrix for the caret animation.
//
// Monaco drives the caret from CSS keyframes (`viewCursors.css`), not JS. This
// suite pins the same timings: a 0.5s half-cycle, `alternate`, 20 iterations, and
// the four fade curves. The numbers below come straight from the CSS, so a
// future "let's simplify the blink" change fails here instead of silently
// changing the feel.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/caret_animation.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_cursor_style.dart';

CaretFrame at(int ms, EditorCursorBlinking blinking,
        {bool focused = true}) =>
    CaretAnimation.frameAt(Duration(milliseconds: ms),
        blinking: blinking, focused: focused);

void main() {
  group('timing constants', () {
    test('match viewCursors.css', () {
      expect(CaretAnimationTiming.halfCycle,
          const Duration(milliseconds: 500));
      expect(CaretAnimationTiming.halfCycles, 20);
      expect(CaretAnimationTiming.period,
          const Duration(milliseconds: 1000));
      expect(CaretAnimationTiming.total,
          const Duration(milliseconds: 10000));
    });
  });

  group('blink', () {
    test('is fully visible in the first half of each period', () {
      expect(at(0, EditorCursorBlinking.blink).opacity, 1);
      expect(at(499, EditorCursorBlinking.blink).opacity, 1);
    });

    test('is hidden in the second half', () {
      expect(at(500, EditorCursorBlinking.blink).opacity, 0);
      expect(at(999, EditorCursorBlinking.blink).opacity, 0);
    });

    test('alternates every period', () {
      expect(at(1000, EditorCursorBlinking.blink).opacity, 1);
      expect(at(1500, EditorCursorBlinking.blink).opacity, 0);
    });
  });

  group('solid', () {
    test('never blinks', () {
      for (final int ms in <int>[0, 400, 600, 1000, 5000]) {
        expect(at(ms, EditorCursorBlinking.solid).opacity, 1);
      }
    });
  });

  group('smooth — opacity 1 until 20%, 0 from 60%', () {
    test('holds full opacity through the first fifth', () {
      // 20% of a 500ms half-cycle is 100ms.
      expect(at(0, EditorCursorBlinking.smooth).opacity, 1);
      expect(at(90, EditorCursorBlinking.smooth).opacity, 1);
    });

    test('fades between 20% and 60%', () {
      final double mid = at(180, EditorCursorBlinking.smooth).opacity;
      expect(mid, lessThan(1));
      expect(mid, greaterThan(0));
    });

    test('reaches zero at 60%', () {
      // 60% of 500ms is 300ms.
      expect(at(310, EditorCursorBlinking.smooth).opacity, 0);
      expect(at(499, EditorCursorBlinking.smooth).opacity, 0);
    });
  });

  group('phase — opacity 1 until 20%, 0 from 90%', () {
    test('stays visible much longer than smooth', () {
      // At 300ms (60%) `smooth` is already gone while `phase` is still fading.
      expect(at(300, EditorCursorBlinking.smooth).opacity, 0);
      expect(at(300, EditorCursorBlinking.phase).opacity, greaterThan(0));
    });

    test('reaches zero at 90%', () {
      // 90% of 500ms is 450ms.
      expect(at(460, EditorCursorBlinking.phase).opacity, 0);
    });
  });

  group('expand — scaleY 1 until 20%, 0 from 80%', () {
    test('keeps full scale early', () {
      expect(at(0, EditorCursorBlinking.expand).scaleY, 1);
      expect(at(90, EditorCursorBlinking.expand).scaleY, 1);
    });

    test('shrinks between 20% and 80%', () {
      final double mid = at(250, EditorCursorBlinking.expand).scaleY;
      expect(mid, lessThan(1));
      expect(mid, greaterThan(0));
    });

    test('reaches zero at 80%', () {
      // 80% of 500ms is 400ms.
      expect(at(410, EditorCursorBlinking.expand).scaleY, 0);
    });

    test('opacity stays 1 (expand only scales)', () {
      expect(at(450, EditorCursorBlinking.expand).opacity, 1);
    });
  });

  group('alternate — every other half-cycle reverses', () {
    test('smooth rises again in the second half-cycle', () {
      // First half-cycle ends invisible...
      final double endOfFirst = at(499, EditorCursorBlinking.smooth).opacity;
      // ...and the reversed second half-cycle starts invisible then comes back.
      final double earlySecond = at(600, EditorCursorBlinking.smooth).opacity;
      final double lateSecond = at(950, EditorCursorBlinking.smooth).opacity;

      expect(endOfFirst, 0);
      expect(lateSecond, greaterThan(earlySecond),
          reason: 'reversed: opacity climbs back toward 1');
    });
  });

  group('focus and completion', () {
    test('an unfocused editor has no caret at all', () {
      for (final EditorCursorBlinking blinking in EditorCursorBlinking.values) {
        expect(at(0, blinking, focused: false).opacity, 0);
      }
    });

    test('after the animation ends the caret is solid again', () {
      // CSS animations are not `forwards`, so the element returns to its
      // un-animated state: visible.
      expect(at(10000, EditorCursorBlinking.blink).opacity, 1);
      expect(at(12000, EditorCursorBlinking.smooth).opacity, 1);
      expect(at(12000, EditorCursorBlinking.expand).scaleY, 1);
    });

    test('isVisibleAt mirrors the frame', () {
      expect(
          CaretAnimation.isVisibleAt(const Duration(milliseconds: 0),
              blinking: EditorCursorBlinking.blink),
          isTrue);
      expect(
          CaretAnimation.isVisibleAt(const Duration(milliseconds: 600),
              blinking: EditorCursorBlinking.blink),
          isFalse);
    });
  });

  group('easing', () {
    test('is monotonic and bounded', () {
      double previous = 2; // above any legal opacity, so the first step passes
      for (int ms = 0; ms < 500; ms += 25) {
        final double value = at(ms, EditorCursorBlinking.smooth).opacity;
        expect(value, greaterThanOrEqualTo(0));
        expect(value, lessThanOrEqualTo(1));
        expect(value, lessThanOrEqualTo(previous),
            reason: 'smooth only fades out within a half-cycle');
        previous = value;
      }
    });
  });
}
