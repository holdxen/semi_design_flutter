// High-contrast theming: upstream service semantics, not JS API shapes.
//
// References (VS Code @ bfbf12b35b9):
//   * src/vs/editor/standalone/browser/standaloneThemeService.ts
//     - `_autoDetectHighContrast = true` in the constructor;
//     - `_onOSSchemeChanged()` switches HC <-> non-HC only when the host's
//       `(forced-colors: active)` state differs from `isHighContrast(type)`,
//       and keeps the dark/light base (`vs-dark` <-> `hc-black`,
//       `vs` <-> `hc-light`);
//     - `setAutoDetectHighContrast()` stores the flag and immediately runs
//       `_onOSSchemeChanged()`;
//     - `setTheme()` falls back to `vs` for an unknown id.
//   * src/vs/editor/standalone/browser/toggleHighContrast/toggleHighContrast.ts
//     - `editor.action.toggleHighContrast` saves the non-HC `themeName` before
//       switching to `hc-black`/`hc-light`, and restores that saved theme on
//       the next call (or the non-HC theme matching the HC base when no theme
//       was saved).
//   * src/vs/platform/theme/common/theme.ts
//     - `isDark()` is true for `dark` and `hcDark`; `isHighContrast()` is true
//       for `hcDark` and `hcLight`.
//
// In this port the host feeds the platform's high-contrast/forced-colors state
// through [MonacoThemes.setHighContrastActive] instead of a browser media
// query; `MonacoThemes.syncHighContrastFromPlatform` is a BuildContext-free
// convenience for Flutter hosts.

import 'package:flutter/widgets.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

void main() {
  setUp(MonacoThemes.resetForTesting);
  tearDown(MonacoThemes.resetForTesting);

  MonacoTheme defineCustom(String id, String base) => MonacoThemes.defineTheme(
    id: id,
    base: base,
    colors: const <String, Color>{'editor.background': Color(0xFF101010)},
  );

  group('high-contrast defaults', () {
    test(
      'auto-detection starts on with no host signal and the light theme',
      () {
        // StandaloneThemeService constructor: `_autoDetectHighContrast = true`,
        // `setTheme(VS_LIGHT_THEME_NAME)` then `_onOSSchemeChanged()`.
        expect(MonacoThemes.autoDetectHighContrast, isTrue);
        expect(MonacoThemes.highContrastActive, isFalse);
        expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
        expect(MonacoThemes.currentTheme.isHighContrast, isFalse);
        expect(MonacoThemes.currentTheme.isDark, isFalse);
      },
    );
  });

  group('auto-detect high contrast', () {
    test('follows the host signal from a light theme', () {
      MonacoThemes.setTheme('vs');
      MonacoThemes.setHighContrastActive(true);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
      expect(MonacoThemes.currentTheme.isHighContrast, isTrue);
      expect(MonacoThemes.currentTheme.isDark, isFalse);

      MonacoThemes.setHighContrastActive(false);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
    });

    test('follows the host signal from a dark theme', () {
      MonacoThemes.setTheme('vs-dark');
      MonacoThemes.setHighContrastActive(true);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));
      expect(MonacoThemes.currentTheme.isHighContrast, isTrue);
      expect(MonacoThemes.currentTheme.isDark, isTrue);

      MonacoThemes.setHighContrastActive(false);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));
    });

    test(
      'keeps the base brightness of a custom theme but not its identity',
      () {
        // Upstream `_onOSSchemeChanged` picks HC_BLACK_THEME_NAME /
        // VS_DARK_THEME_NAME (or the light pair) from `isDark(type)`; it never
        // restores an integrator's custom theme.
        final MonacoTheme customDark = defineCustom(
          'hc-custom-dark',
          'vs-dark',
        );
        final MonacoTheme customLight = defineCustom('hc-custom-light', 'vs');
        addTearDown(() {
          MonacoThemes.setTheme('vs');
        });

        MonacoThemes.setTheme(customDark.id);
        MonacoThemes.setHighContrastActive(true);
        expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));
        MonacoThemes.setHighContrastActive(false);
        expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));

        MonacoThemes.setTheme(customLight.id);
        MonacoThemes.setHighContrastActive(true);
        expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
        MonacoThemes.setHighContrastActive(false);
        expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
      },
    );

    test(
      'treats a custom theme based on a high-contrast base as high contrast',
      () {
        final MonacoTheme customHcLight = defineCustom(
          'hc-custom-hc-light',
          'hc-light',
        );
        expect(customHcLight.isHighContrast, isTrue);
        expect(customHcLight.isDark, isFalse);

        MonacoThemes.setTheme(customHcLight.id);
        MonacoThemes.setHighContrastActive(true);
        // Already high contrast: no switch, and the custom theme stays current.
        expect(MonacoThemes.currentTheme, same(customHcLight));

        MonacoThemes.setHighContrastActive(false);
        // Left the HC base: the light non-HC built-in is used.
        expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
      },
    );

    test('stores a host signal received while auto-detect is off', () {
      MonacoThemes.setAutoDetectHighContrast(false);
      MonacoThemes.setHighContrastActive(true);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));

      // Enabling auto-detect runs the scheme check immediately.
      MonacoThemes.setAutoDetectHighContrast(true);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));

      MonacoThemes.setHighContrastActive(false);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
    });

    test('ignores host signal changes while auto-detect is off', () {
      MonacoThemes.setAutoDetectHighContrast(false);
      MonacoThemes.setTheme('vs-dark');

      MonacoThemes.setHighContrastActive(true);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));
      MonacoThemes.setHighContrastActive(false);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));
      expect(MonacoThemes.highContrastActive, isFalse);
    });

    test('disabling auto-detect does not switch the current HC theme back', () {
      MonacoThemes.setTheme('vs-dark');
      MonacoThemes.setHighContrastActive(true);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));

      // `setAutoDetectHighContrast(false)` only stores the flag and runs
      // `_onOSSchemeChanged`, which is a no-op while auto-detect is off.
      MonacoThemes.setAutoDetectHighContrast(false);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));
      MonacoThemes.setHighContrastActive(false);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));

      // Re-enabling it reconciles the stored non-HC state.
      MonacoThemes.setAutoDetectHighContrast(true);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));
    });

    test('only switches when the HC state actually differs', () {
      int notifications = 0;
      void listener() => notifications++;
      MonacoThemes.current.addListener(listener);
      addTearDown(() => MonacoThemes.current.removeListener(listener));

      MonacoThemes.setTheme('vs-dark');
      notifications = 0;

      MonacoThemes.setAutoDetectHighContrast(true);
      expect(notifications, 0);

      MonacoThemes.setHighContrastActive(true);
      expect(notifications, 1);
      MonacoThemes.setHighContrastActive(true);
      expect(notifications, 1);

      MonacoThemes.setAutoDetectHighContrast(false);
      expect(notifications, 1);
      MonacoThemes.setHighContrastActive(false);
      expect(notifications, 1);

      MonacoThemes.setAutoDetectHighContrast(true);
      expect(notifications, 2);
      MonacoThemes.setAutoDetectHighContrast(true);
      expect(notifications, 2);

      MonacoThemes.setHighContrastActive(true);
      expect(notifications, 3);
      MonacoThemes.setHighContrastActive(true);
      expect(notifications, 3);
    });
  });

  group('toggle high contrast', () {
    test('toggles the light theme to hc-light and back', () {
      MonacoThemes.setTheme('vs');
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
    });

    test('toggles the dark theme to hc-black and back', () {
      MonacoThemes.setTheme('vs-dark');
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));
    });

    test('restores the original custom theme on the second toggle', () {
      final MonacoTheme customDark = defineCustom(
        'toggle-custom-dark',
        'vs-dark',
      );
      final MonacoTheme customLight = defineCustom('toggle-custom-light', 'vs');

      MonacoThemes.setTheme(customDark.id);
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(customDark));

      MonacoThemes.setTheme(customLight.id);
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(customLight));
    });

    test('falls back to the non-HC base when no theme was saved', () {
      // Directly selecting a high-contrast theme never goes through the
      // toggle action, so there is no saved original: use the HC base.
      MonacoThemes.setTheme('hc-black');
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));

      MonacoThemes.setTheme('hc-light');
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
    });

    test('treats a custom HC-based theme as high contrast when toggling', () {
      final MonacoTheme customHcDark = defineCustom(
        'toggle-custom-hc-dark',
        'hc-black',
      );
      final MonacoTheme customHcLight = defineCustom(
        'toggle-custom-hc-light',
        'hc-light',
      );

      MonacoThemes.setTheme(customHcDark.id);
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));

      MonacoThemes.setTheme(customHcLight.id);
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
    });

    test('restores the non-HC built-in after an auto-detect switch', () {
      MonacoThemes.setTheme('vs-dark');
      MonacoThemes.setHighContrastActive(true);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));

      // The toggle saves `vs-dark` when it switches into HC.
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));

      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));

      MonacoThemes.setHighContrastActive(false);
      MonacoThemes.setTheme('vs');
      MonacoThemes.setHighContrastActive(true);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
    });

    test('auto-detect leaving HC does not consume the toggle saved theme', () {
      final MonacoTheme customDark = defineCustom(
        'toggle-saved-custom',
        'vs-dark',
      );
      MonacoThemes.setTheme(customDark.id);
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));

      // Auto-detect (not the toggle) leaves HC; upstream keeps
      // `_originalThemeName` for the toggle action.
      MonacoThemes.setHighContrastActive(true);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));
      MonacoThemes.setHighContrastActive(false);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));

      // A later toggle out of a manually selected HC theme still restores the
      // integrator theme that the toggle saved.
      MonacoThemes.setTheme('hc-black');
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(customDark));
    });
  });

  group('unknown theme fallback', () {
    test('falls back to vs and leaves auto-detect usable', () {
      expect(MonacoThemes.autoDetectHighContrast, isTrue);
      expect(MonacoThemes.highContrastActive, isFalse);

      MonacoThemes.setTheme('no-such-theme');
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
      expect(MonacoThemes.autoDetectHighContrast, isTrue);
      expect(MonacoThemes.highContrastActive, isFalse);

      MonacoThemes.setHighContrastActive(true);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
      MonacoThemes.setHighContrastActive(false);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
    });

    test('does not overwrite the theme saved by an earlier toggle', () {
      final MonacoTheme customDark = defineCustom(
        'fallback-saved-custom',
        'vs-dark',
      );
      MonacoThemes.setTheme(customDark.id);
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));

      MonacoThemes.setTheme('no-such-theme');
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));

      // Upstream `setTheme()` does not touch `_originalThemeName`.
      MonacoThemes.setTheme('hc-black');
      MonacoThemes.toggleHighContrast();
      expect(MonacoThemes.currentTheme, same(customDark));
    });

    test(
      'toggle from a fallback saves the resolved theme, not the unknown id',
      () {
        MonacoThemes.setTheme('no-such-theme');
        expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));

        MonacoThemes.toggleHighContrast();
        expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
        MonacoThemes.toggleHighContrast();
        expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
      },
    );

    test(
      'fallback while auto-detect is off leaves flags and signal intact',
      () {
        MonacoThemes.setAutoDetectHighContrast(false);
        MonacoThemes.setHighContrastActive(true);

        // An explicit setTheme is never auto-corrected.
        MonacoThemes.setTheme('no-such-theme');
        expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
        expect(MonacoThemes.autoDetectHighContrast, isFalse);
        expect(MonacoThemes.highContrastActive, isTrue);

        MonacoThemes.setHighContrastActive(false);
        expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));

        // Enabling auto-detect while the signal is off is a no-op; the next
        // signal transition still switches.
        MonacoThemes.setAutoDetectHighContrast(true);
        expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
        MonacoThemes.setHighContrastActive(true);
        expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
      },
    );
  });

  group('theme type', () {
    test(
      'built-in and derived themes expose isHighContrast like upstream type',
      () {
        expect(MonacoThemes.vs.isHighContrast, isFalse);
        expect(MonacoThemes.vsDark.isHighContrast, isFalse);
        expect(MonacoThemes.hcBlack.isHighContrast, isTrue);
        expect(MonacoThemes.hcLight.isHighContrast, isTrue);

        final MonacoTheme fromHcBlack = defineCustom(
          'type-hc-black',
          'hc-black',
        );
        expect(fromHcBlack.isHighContrast, isTrue);
        expect(fromHcBlack.isDark, isTrue);

        final MonacoTheme fromHcLight = defineCustom(
          'type-hc-light',
          'hc-light',
        );
        expect(fromHcLight.isHighContrast, isTrue);
        expect(fromHcLight.isDark, isFalse);

        final MonacoTheme fromVsDark = defineCustom('type-vs-dark', 'vs-dark');
        expect(fromVsDark.isHighContrast, isFalse);
        expect(fromVsDark.isDark, isTrue);
      },
    );
  });

  group('platform signal', () {
    testWidgets('syncHighContrastFromPlatform feeds the accessibility flag', (
      WidgetTester tester,
    ) async {
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      MonacoThemes.setTheme('vs-dark');

      expect(MonacoThemes.syncHighContrastFromPlatform(), isTrue);
      expect(MonacoThemes.highContrastActive, isTrue);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures();
      expect(MonacoThemes.syncHighContrastFromPlatform(), isFalse);
      expect(MonacoThemes.highContrastActive, isFalse);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));
    });
  });
}
