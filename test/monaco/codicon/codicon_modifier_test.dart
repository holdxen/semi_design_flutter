import 'dart:io';

import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';

/// Independent parser for the vendored upstream `codicon-modifiers.css`.
class ModifierCssReference {
  ModifierCssReference(this.css) {
    final RegExpMatch? animation = RegExp(
      r'animation:\s*codicon-spin\s+([0-9.]+)s\s+steps\((\d+)\)\s+infinite',
    ).firstMatch(css);
    if (animation == null) {
      throw StateError('spin animation rule not found');
    }
    spinDuration = Duration(
      milliseconds: (double.parse(animation.group(1)!) * 1000).round(),
    );
    spinSteps = int.parse(animation.group(2)!);

    final RegExpMatch? keyframes = RegExp(
      r'@keyframes\s+codicon-spin\s*\{\s*100%\s*\{\s*transform:\s*rotate\(360deg\)\s*;?\s*\}\s*\}',
    ).firstMatch(css);
    if (keyframes == null) {
      throw StateError('codicon-spin keyframes not found');
    }

    for (final RegExpMatch block in RegExp(
      r'([^{}]+)\{([^{}]*)\}',
    ).allMatches(css)) {
      final String selectors = block.group(1)!;
      final String body = block.group(2)!;
      if (!body.contains('animation:') || !body.contains('codicon-spin')) {
        continue;
      }
      for (final String raw in selectors.split(',')) {
        final String selector = raw.trim();
        final RegExpMatch? modifierSpin = RegExp(
          r'^\.codicon-([a-z0-9-]+)\.codicon-modifier-spin$',
        ).firstMatch(selector);
        if (modifierSpin != null) {
          modifierSpinNames.add(modifierSpin.group(1)!);
          continue;
        }
        final RegExpMatch? defaultSpin = RegExp(
          r'^\.codicon-([a-z0-9-]+)(?:::before)?$',
        ).firstMatch(selector);
        if (defaultSpin != null) {
          defaultSpinNames.add(defaultSpin.group(1)!);
        }
      }
    }

    final RegExpMatch? wrench = RegExp(
      r'\.codicon-wrench-subaction\s*\{\s*opacity:\s*([0-9.]+)\s*;?\s*\}',
    ).firstMatch(css);
    final RegExpMatch? disabled = RegExp(
      r'\.codicon-modifier-disabled\s*\{\s*opacity:\s*([0-9.]+)\s*;?\s*\}',
    ).firstMatch(css);
    if (wrench == null || disabled == null) {
      throw StateError('opacity modifier rules not found');
    }
    wrenchSubactionOpacity = double.parse(wrench.group(1)!);
    disabledOpacity = double.parse(disabled.group(1)!);
  }

  final String css;
  late final Duration spinDuration;
  late final int spinSteps;
  final Set<String> defaultSpinNames = <String>{};
  final Set<String> modifierSpinNames = <String>{};
  late final double wrenchSubactionOpacity;
  late final double disabledOpacity;
}

void main() {
  final ModifierCssReference reference = ModifierCssReference(
    File('test/monaco/codicon/fixtures/codicon-modifiers.css')
        .readAsStringSync(),
  );

  group('modifier CSS reference', () {
    test('constants match upstream animation and opacity values', () {
      expect(reference.spinDuration, const Duration(milliseconds: 1500));
      expect(reference.spinSteps, 30);
      expect(codiconSpinDuration, reference.spinDuration);
      expect(codiconSpinSteps, reference.spinSteps);
      expect(reference.disabledOpacity, 0.4);
      expect(reference.wrenchSubactionOpacity, 0.5);
      expect(codiconDisabledOpacity, reference.disabledOpacity);
      expect(codiconWrenchSubactionOpacity, reference.wrenchSubactionOpacity);
    });

    test('spin rules are parsed from CSS selectors, not hard-coded', () {
      // The parser must really see the upstream rules, including
      // `notebook-state-executing`, which VS Code HEAD does not define.
      expect(reference.modifierSpinNames, <String>{
        'sync',
        'loading',
        'gear',
        'notebook-state-executing',
      });
      expect(reference.defaultSpinNames, <String>{
        'loading',
        'tree-item-loading',
      });

      final Set<String> mappedDefault = reference.defaultSpinNames
          .where(codiconIcons.containsKey)
          .toSet();
      final Set<String> mappedModifier = reference.modifierSpinNames
          .where(codiconIcons.containsKey)
          .toSet();

      // `tree-item-loading` is now a derived alias of `loading` in HEAD, so it
      // is part of the renderable mapping and spins by default.
      expect(mappedDefault, <String>{'loading', 'tree-item-loading'});
      expect(mappedModifier, <String>{'gear', 'loading', 'sync'});
      expect(codiconDefaultSpinNames, mappedDefault);
      expect(codiconModifierSpinNames, mappedModifier);

      // `tree-item-loading` resolves to the `loading` glyph.
      expect(Codicon.treeItemLoading, same(Codicon.loading));
      expect(Codicon.byName('tree-item-loading'), same(Codicon.loading));
      expect(Codicon.aliasesOf('tree-item-loading'), <String>['loading']);
      expect(Codicon.isDefaultSpin(Codicon.treeItemLoading), isTrue);
      expect(Codicon.isModifierSpin(Codicon.treeItemLoading), isTrue);

      // `notebook-state-executing` is not a HEAD codicon at all, so it is
      // neither mapped nor listed as an unavailable HEAD name.
      expect(codiconIcons.containsKey('notebook-state-executing'), isFalse);
      expect(Codicon.headCodepointOf('notebook-state-executing'), isNull);
      expect(Codicon.isUnavailable('notebook-state-executing'), isFalse);

      expect(
        codiconDefaultSpinCodepoints,
        mappedDefault.map((String name) => codiconCodepoints[name]!).toSet(),
      );
      expect(
        codiconModifierSpinCodepoints,
        mappedModifier.map((String name) => codiconCodepoints[name]!).toSet(),
      );
      expect(codiconDefaultSpinCodepoints, <int>{0xeb19});
      expect(codiconModifierSpinCodepoints, <int>{0xea77, 0xeaf8, 0xeb19});
    });
  });

  group('CodiconModifier', () {
    test('defaults mirror the upstream rules without applying them', () {
      const CodiconModifier modifier = CodiconModifier.none;
      expect(modifier.spin, isFalse);
      expect(modifier.spinDuration, codiconSpinDuration);
      expect(modifier.spinSteps, codiconSpinSteps);
      expect(modifier.rotation, 0.0);
      expect(modifier.disabled, isFalse);
      expect(modifier.wrenchSubaction, isFalse);
      expect(modifier.opacity, isNull);
      expect(modifier.respectDefaultSpin, isTrue);
      expect(modifier.effectiveOpacity, 1.0);
      expect(modifier.rotationRadians, 0.0);
    });

    test('opacity precedence matches the CSS cascade', () {
      expect(CodiconModifier.none.effectiveOpacity, 1.0);
      expect(const CodiconModifier.disabled().effectiveOpacity, 0.4);
      expect(const CodiconModifier.wrenchSubaction().effectiveOpacity, 0.5);
      // `.codicon-modifier-disabled` is declared after
      // `.codicon-wrench-subaction` in codicon-modifiers.css, so 0.4 wins.
      expect(
        const CodiconModifier(
          disabled: true,
          wrenchSubaction: true,
        ).effectiveOpacity,
        0.4,
      );
      // Explicit opacity overrides both classes.
      expect(
        const CodiconModifier(disabled: true, opacity: 0.7).effectiveOpacity,
        0.7,
      );
      expect(
        const CodiconModifier(
          wrenchSubaction: true,
          opacity: 0.9,
        ).effectiveOpacity,
        0.9,
      );
    });

    test('named constructors and rotate', () {
      expect(const CodiconModifier.spin(), const CodiconModifier(spin: true));
      expect(
        const CodiconModifier.disabled(),
        const CodiconModifier(disabled: true),
      );
      expect(
        const CodiconModifier.wrenchSubaction(),
        const CodiconModifier(wrenchSubaction: true),
      );
      expect(
        const CodiconModifier.rotate(90),
        const CodiconModifier(rotation: 90),
      );
      expect(
        const CodiconModifier.rotate(90).rotationRadians,
        closeTo(1.5707963267948966, 1e-12),
      );
      expect(
        const CodiconModifier.rotate(-90).rotationRadians,
        closeTo(-1.5707963267948966, 1e-12),
      );
      expect(
        const CodiconModifier.rotate(180).rotationRadians,
        closeTo(3.141592653589793, 1e-12),
      );
    });

    test('spin defaults and custom animation parameters are configurable', () {
      const CodiconModifier spin = CodiconModifier.spin();
      expect(spin.spin, isTrue);
      expect(spin.spinDuration, const Duration(milliseconds: 1500));
      expect(spin.spinSteps, 30);

      const CodiconModifier custom = CodiconModifier.spin(
        spinDuration: Duration(milliseconds: 600),
        spinSteps: 12,
      );
      expect(custom.spinDuration, const Duration(milliseconds: 600));
      expect(custom.spinSteps, 12);
    });

    test(
      'shouldSpin covers explicit spin, default spin and respectDefaultSpin',
      () {
        const CodiconModifier none = CodiconModifier.none;
        expect(none.shouldSpin(Codicon.add), isFalse);
        expect(
          none.shouldSpin(Codicon.loading),
          isTrue,
          reason: 'upstream `.codicon-loading` spins by default',
        );
        expect(
          none.shouldSpin(Codicon.treeItemLoading),
          isTrue,
          reason: 'derived alias of loading, same glyph and default spin',
        );
        expect(none.shouldSpin(null), isFalse);

        const CodiconModifier spin = CodiconModifier.spin();
        expect(spin.shouldSpin(Codicon.add), isTrue);
        expect(spin.shouldSpin(Codicon.loading), isTrue);
        expect(spin.shouldSpin(null), isTrue);

        const CodiconModifier noDefault = CodiconModifier(
          respectDefaultSpin: false,
        );
        expect(noDefault.shouldSpin(Codicon.loading), isFalse);
        expect(noDefault.shouldSpin(Codicon.add), isFalse);

        const CodiconModifier explicitNoDefault = CodiconModifier(
          spin: true,
          respectDefaultSpin: false,
        );
        expect(explicitNoDefault.shouldSpin(Codicon.add), isTrue);
        expect(explicitNoDefault.shouldSpin(Codicon.loading), isTrue);
      },
    );

    test('Codicon default/modifier spin sets classify icons', () {
      expect(Codicon.isDefaultSpin(Codicon.loading), isTrue);
      expect(Codicon.isDefaultSpin(Codicon.treeItemLoading), isTrue);
      expect(Codicon.isDefaultSpin(Codicon.add), isFalse);
      expect(Codicon.isDefaultSpin(Codicon.sync), isFalse);
      expect(Codicon.isModifierSpin(Codicon.sync), isTrue);
      expect(
        Codicon.isModifierSpin(Codicon.repoSync),
        isTrue,
        reason: 'alias of sync',
      );
      expect(Codicon.isModifierSpin(Codicon.gear), isTrue);
      expect(Codicon.isModifierSpin(Codicon.loading), isTrue);
      expect(Codicon.isModifierSpin(Codicon.add), isFalse);
      // A non-codicon IconData with the same code point must not match.
      const IconData materialLoading = IconData(
        0xeb19,
        fontFamily: 'MaterialIcons',
      );
      expect(Codicon.isDefaultSpin(materialLoading), isFalse);
      expect(Codicon.isModifierSpin(materialLoading), isFalse);
    });

    test('copyWith, equality and hashCode', () {
      const CodiconModifier base = CodiconModifier(spin: true, rotation: 90);
      final CodiconModifier copy = base.copyWith(
        rotation: 180,
        disabled: true,
        opacity: 0.25,
      );
      expect(copy.spin, isTrue);
      expect(copy.rotation, 180);
      expect(copy.disabled, isTrue);
      expect(copy.opacity, 0.25);
      expect(copy, isNot(base));
      expect(
        copy,
        const CodiconModifier(
          spin: true,
          rotation: 180,
          disabled: true,
          opacity: 0.25,
        ),
      );
      expect(
        copy.hashCode,
        const CodiconModifier(
          spin: true,
          rotation: 180,
          disabled: true,
          opacity: 0.25,
        ).hashCode,
      );

      final CodiconModifier cleared = copy.copyWith(opacity: null);
      // copyWith cannot clear nullable opacity; verify it preserves the value.
      expect(cleared.opacity, 0.25);
    });

    test('invalid spinSteps is rejected by assert', () {
      expect(() => CodiconModifier(spinSteps: 0), throwsAssertionError);
      expect(() => CodiconModifier.spin(spinSteps: -1), throwsAssertionError);
    });
  });
}
