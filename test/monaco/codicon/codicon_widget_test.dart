import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';

Widget _host(Widget child) {
  return Directionality(textDirection: TextDirection.ltr, child: child);
}

double _rotationAngle(Transform transform) {
  final List<double> m = transform.transform.storage;
  return math.atan2(m[1], m[0]);
}

void main() {
  group('rendering', () {
    testWidgets(
      'renders CodiconIcon with default size and codicon font family',
      (WidgetTester tester) async {
        await tester.pumpWidget(_host(const CodiconIcon(Codicon.add)));

        final Icon icon = tester.widget<Icon>(find.byType(Icon));
        expect(icon.icon, same(Codicon.add));
        expect(icon.size, 16.0);
        expect(icon.color, isNull);
        expect(icon.semanticLabel, isNull);

        final RichText richText = tester.widget<RichText>(
          find.byType(RichText),
        );
        expect(richText.text.toPlainText(), String.fromCharCode(0xea60));
        expect(richText.text.style?.fontFamily, codiconPackagedFontFamily);
        expect(richText.text.style?.fontSize, 16.0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('CodiconIcon.byName resolves names and aliases', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(CodiconIcon.byName('plus')));
      Icon icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.icon, same(Codicon.add));

      await tester.pumpWidget(_host(CodiconIcon.byName('git-pull-request')));
      icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.icon, same(Codicon.gitPullRequest));
    });

    testWidgets('color, size and semanticLabel are forwarded to Icon', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const CodiconIcon(
            Codicon.error,
            size: 24,
            color: Color(0xFFFF0000),
            semanticLabel: 'Error',
          ),
        ),
      );
      final Icon icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.icon, same(Codicon.error));
      expect(icon.size, 24.0);
      expect(icon.color, const Color(0xFFFF0000));
      expect(icon.semanticLabel, 'Error');

      final RichText richText = tester.widget<RichText>(find.byType(RichText));
      expect(richText.text.style?.color, const Color(0xFFFF0000));
      expect(richText.text.style?.fontSize, 24.0);
    });

    testWidgets('null color and size inherit the ambient IconTheme', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        IconTheme(
          data: const IconThemeData(color: Color(0xFF112233), size: 32),
          child: _host(const CodiconIcon(Codicon.add, size: null)),
        ),
      );
      final Icon icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.size, isNull);
      expect(icon.color, isNull);
      final RichText richText = tester.widget<RichText>(find.byType(RichText));
      expect(richText.text.style?.fontSize, 32.0);
      expect(richText.text.style?.color, const Color(0xFF112233));
    });

    testWidgets('unknown name renders a sized empty box instead of throwing', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(CodiconIcon.byName('definitely-not-a-codicon')),
      );

      expect(find.byType(Icon), findsNothing);
      final SizedBox box = tester.widget<SizedBox>(find.byType(SizedBox));
      expect(box.width, 16.0);
      expect(box.height, 16.0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('unknown name honors size and fallback widget', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(CodiconIcon.byName('definitely-not-a-codicon', size: 24)),
      );
      final SizedBox box = tester.widget<SizedBox>(find.byType(SizedBox));
      expect(box.width, 24.0);
      expect(box.height, 24.0);

      await tester.pumpWidget(
        _host(
          CodiconIcon.byName(
            'definitely-not-a-codicon',
            fallback: const Text('?'),
          ),
        ),
      );
      expect(find.byType(Icon), findsNothing);
      expect(find.text('?'), findsOneWidget);
    });

    testWidgets('unknown name with semanticLabel keeps the label', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          CodiconIcon.byName(
            'definitely-not-a-codicon',
            semanticLabel: 'Missing icon',
          ),
        ),
      );
      final Semantics semantics = tester.widget<Semantics>(
        find.byType(Semantics),
      );
      expect(semantics.properties.label, 'Missing icon');
    });

    testWidgets(
      'formerly missing HEAD names render after the 0.0.46-51 font upgrade',
      (WidgetTester tester) async {
        // `compare` (U+ECFA) and `git-branch-checkout` (U+ECFB) are the HEAD
        // derived icons the old Monaco 0.57 `@vscode/codicons@0.0.46-21/22`
        // font could not draw. The upgraded 0.0.46-51 font renders them as
        // real glyphs instead of falling back (the fallback is still provided
        // to prove it is not used).
        await tester.pumpWidget(
          _host(CodiconIcon.byName('compare', fallback: const Text('missing'))),
        );
        expect(find.byType(Icon), findsOneWidget);
        expect(find.text('missing'), findsNothing);
        expect(Codicon.byName('compare'), isNotNull);
        expect(Codicon.isUnavailable('compare'), isFalse);
        expect(Codicon.byName('compare')!.codePoint, 0xecfa);
        final RichText compareText = tester.widget<RichText>(
          find.byType(RichText),
        );
        expect(compareText.text.toPlainText(), String.fromCharCode(0xecfa));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _host(CodiconIcon.byName('git-branch-checkout')),
        );
        final Icon icon = tester.widget<Icon>(find.byType(Icon));
        expect(find.byType(Icon), findsOneWidget);
        expect(icon.icon!.codePoint, 0xecfb);
        expect(
          tester.widget<RichText>(find.byType(RichText)).text.toPlainText(),
          String.fromCharCode(0xecfb),
        );
      },
    );

    testWidgets('new codicon 1.15 icons render through byName', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(CodiconIcon.byName('voice-mode')));
      final Icon icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.icon, same(Codicon.voiceMode));
      expect(icon.icon!.codePoint, 0xeccb);
      final RichText richText = tester.widget<RichText>(find.byType(RichText));
      expect(richText.text.toPlainText(), String.fromCharCode(0xeccb));

      // Derived alias of loading: renders the loading glyph and spins by
      // default through Codicon.isDefaultSpin.
      await tester.pumpWidget(_host(CodiconIcon.byName('tree-item-loading')));
      final Icon loadingIcon = tester.widget<Icon>(find.byType(Icon));
      expect(loadingIcon.icon, same(Codicon.loading));
      expect(loadingIcon.icon!.codePoint, 0xeb19);
      expect(find.byType(Transform), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });
  });

  group('opacity modifiers', () {
    testWidgets('no opacity wrapper for the default modifier', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const CodiconIcon(Codicon.add)));
      expect(find.byType(Opacity), findsNothing);
    });

    testWidgets('disabled applies upstream opacity 0.4', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const CodiconIcon(Codicon.add, modifier: CodiconModifier.disabled()),
        ),
      );
      final Opacity opacity = tester.widget<Opacity>(find.byType(Opacity));
      expect(opacity.opacity, 0.4);
    });

    testWidgets('wrench subaction applies upstream opacity 0.5', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const CodiconIcon(
            Codicon.wrench,
            modifier: CodiconModifier.wrenchSubaction(),
          ),
        ),
      );
      final Opacity opacity = tester.widget<Opacity>(find.byType(Opacity));
      expect(opacity.opacity, 0.5);
    });

    testWidgets('explicit opacity overrides disabled and subaction', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const CodiconIcon(
            Codicon.add,
            modifier: CodiconModifier(
              disabled: true,
              wrenchSubaction: true,
              opacity: 0.7,
            ),
          ),
        ),
      );
      final Opacity opacity = tester.widget<Opacity>(find.byType(Opacity));
      expect(opacity.opacity, 0.7);
    });
  });

  group('rotation modifier', () {
    testWidgets('static rotation applies a clockwise transform in degrees', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const CodiconIcon(
            Codicon.chevronDown,
            modifier: CodiconModifier.rotate(90),
          ),
        ),
      );
      final Transform transform = tester.widget<Transform>(
        find.byType(Transform),
      );
      final List<double> m = transform.transform.storage;
      expect(m[0], closeTo(0.0, 1e-9));
      expect(m[1], closeTo(1.0, 1e-9));
      expect(m[4], closeTo(-1.0, 1e-9));
      expect(m[5], closeTo(0.0, 1e-9));
      expect(_rotationAngle(transform), closeTo(math.pi / 2, 1e-9));
    });

    testWidgets('rotation and opacity compose', (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(
          const CodiconIcon(
            Codicon.chevronRight,
            modifier: CodiconModifier(rotation: 180, disabled: true),
          ),
        ),
      );
      final Transform transform = tester.widget<Transform>(
        find.byType(Transform),
      );
      expect(_rotationAngle(transform).abs(), closeTo(math.pi, 1e-9));
      final Opacity opacity = tester.widget<Opacity>(find.byType(Opacity));
      expect(opacity.opacity, 0.4);
    });
  });

  group('spin modifier', () {
    testWidgets('spin quantizes rotation to steps(30) over 1.5s and repeats', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const CodiconIcon(Codicon.sync, modifier: CodiconModifier.spin()),
        ),
      );

      Transform transform = tester.widget<Transform>(find.byType(Transform));
      expect(_rotationAngle(transform), closeTo(0.0, 1e-9));

      // 250ms => 1/6 turn => floor(5)/30 = 60 degrees.
      await tester.pump(const Duration(milliseconds: 250));
      transform = tester.widget<Transform>(find.byType(Transform));
      expect(_rotationAngle(transform), closeTo(math.pi / 3, 1e-9));

      // 750ms total => 1/2 turn => 15/30 = 180 degrees.
      await tester.pump(const Duration(milliseconds: 500));
      transform = tester.widget<Transform>(find.byType(Transform));
      expect(_rotationAngle(transform), closeTo(math.pi, 1e-9));

      // 1750ms total => wrap-around: 1/6 turn again (60 degrees).
      await tester.pump(const Duration(milliseconds: 1000));
      transform = tester.widget<Transform>(find.byType(Transform));
      expect(_rotationAngle(transform), closeTo(math.pi / 3, 1e-9));

      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });

    testWidgets('custom spinDuration and spinSteps are honored', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const CodiconIcon(
            Codicon.gear,
            modifier: CodiconModifier.spin(
              spinDuration: Duration(milliseconds: 800),
              spinSteps: 8,
            ),
          ),
        ),
      );

      // 100ms => 1/8 turn => 45 degrees.
      await tester.pump(const Duration(milliseconds: 100));
      Transform transform = tester.widget<Transform>(find.byType(Transform));
      expect(_rotationAngle(transform), closeTo(math.pi / 4, 1e-9));

      // 150ms => 1.5/8 => quantized down to 1/8 turn (still 45 degrees).
      await tester.pump(const Duration(milliseconds: 50));
      transform = tester.widget<Transform>(find.byType(Transform));
      expect(_rotationAngle(transform), closeTo(math.pi / 4, 1e-9));

      // 250ms => 2.5/8 => quantized down to 2/8 turn (90 degrees).
      await tester.pump(const Duration(milliseconds: 100));
      transform = tester.widget<Transform>(find.byType(Transform));
      expect(_rotationAngle(transform), closeTo(math.pi / 2, 1e-9));

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('loading spins by default, other icons do not', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(const CodiconIcon(Codicon.loading)));
      expect(find.byType(Transform), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 250));
      final Transform transform = tester.widget<Transform>(
        find.byType(Transform),
      );
      expect(_rotationAngle(transform), closeTo(math.pi / 3, 1e-9));

      // Switching to a normal icon stops the default spin and removes Transform.
      await tester.pumpWidget(_host(const CodiconIcon(Codicon.add)));
      expect(find.byType(Transform), findsNothing);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(Transform), findsNothing);

      // respectDefaultSpin: false opts out of the automatic loading spin.
      await tester.pumpWidget(
        _host(
          const CodiconIcon(
            Codicon.loading,
            modifier: CodiconModifier(respectDefaultSpin: false),
          ),
        ),
      );
      expect(find.byType(Transform), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('switching the modifier starts and stops the spinner', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(const CodiconIcon(Codicon.add, modifier: CodiconModifier.spin())),
      );
      await tester.pump(const Duration(milliseconds: 250));
      Transform transform = tester.widget<Transform>(find.byType(Transform));
      expect(_rotationAngle(transform), closeTo(math.pi / 3, 1e-9));

      await tester.pumpWidget(_host(const CodiconIcon(Codicon.add)));
      expect(find.byType(Transform), findsNothing);

      await tester.pumpWidget(
        _host(const CodiconIcon(Codicon.add, modifier: CodiconModifier.spin())),
      );
      await tester.pump(const Duration(milliseconds: 250));
      transform = tester.widget<Transform>(find.byType(Transform));
      expect(
        _rotationAngle(transform),
        closeTo(math.pi / 3, 1e-9),
        reason: 'spinner restarts from zero after being re-enabled',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });

    testWidgets('changing spinDuration restarts with the new period', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const CodiconIcon(
            Codicon.sync,
            modifier: CodiconModifier.spin(
              spinDuration: Duration(milliseconds: 800),
              spinSteps: 8,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      Transform transform = tester.widget<Transform>(find.byType(Transform));
      expect(_rotationAngle(transform), closeTo(math.pi / 4, 1e-9));

      await tester.pumpWidget(
        _host(
          const CodiconIcon(
            Codicon.sync,
            modifier: CodiconModifier.spin(
              spinDuration: Duration(milliseconds: 400),
              spinSteps: 8,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      transform = tester.widget<Transform>(find.byType(Transform));
      expect(
        _rotationAngle(transform),
        closeTo(math.pi / 2, 1e-9),
        reason: '100ms of a 400ms/8-step spin is 2/8 of a turn',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });

    testWidgets('unknown icon with spin modifier does not animate or throw', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          CodiconIcon.byName(
            'definitely-not-a-codicon',
            modifier: CodiconModifier.spin(),
          ),
        ),
      );
      expect(find.byType(Icon), findsNothing);
      expect(find.byType(Transform), findsNothing);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(Transform), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('spin and static rotation compose', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const CodiconIcon(
            Codicon.sync,
            modifier: CodiconModifier.rotate(90, spin: true),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      final List<Transform> transforms = tester
          .widgetList<Transform>(find.byType(Transform))
          .toList();
      expect(transforms, hasLength(2));
      // Outer transform: static 90 degrees; inner transform: 60 degrees spin.
      expect(_rotationAngle(transforms[0]), closeTo(math.pi / 2, 1e-9));
      expect(_rotationAngle(transforms[1]), closeTo(math.pi / 3, 1e-9));

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
