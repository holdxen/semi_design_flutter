// Upstream-derived tests for the typed `editor.inlayHints.enabled` option.
//
// Reference (`bfbf12b35b9`):
//  * `src/vs/editor/common/config/editorOptions.ts:3383-3442` —
//    `EditorInlayHints`: `enabled: 'on' | 'onUnlessPressed' |
//    'offUnlessPressed' | 'off'` (defaults `'on'`), `validate` normalises a
//    bool (`true → 'on'`, `false → 'off'`) and `stringSet` falls back to the
//    default for unknown strings;
//  * `inlayHintsController.ts:183-220` — `enabled === 'off'` early return,
//    `on` → Normal, `onUnlessPressed` → Normal/Invisible, `offUnlessPressed`
//    → Invisible/Normal on `e.altKey && e.ctrlKey && !(e.shiftKey || e.metaKey)`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';

void main() {
  group('MonacoInlayHintsEnabled', () {
    test('carries the four upstream configuration values', () {
      expect(
        MonacoInlayHintsEnabled.values
            .map((MonacoInlayHintsEnabled value) => value.monacoValue)
            .toList(),
        <String>['on', 'onUnlessPressed', 'offUnlessPressed', 'off'],
      );
      expect(MonacoInlayHintsEnabled.on.monacoValue, 'on');
      expect(
        MonacoInlayHintsEnabled.onUnlessPressed.monacoValue,
        'onUnlessPressed',
      );
      expect(
        MonacoInlayHintsEnabled.offUnlessPressed.monacoValue,
        'offUnlessPressed',
      );
      expect(MonacoInlayHintsEnabled.off.monacoValue, 'off');
    });

    test('isEnabled mirrors the `enabled === "off"` early return', () {
      expect(MonacoInlayHintsEnabled.on.isEnabled, isTrue);
      expect(MonacoInlayHintsEnabled.onUnlessPressed.isEnabled, isTrue);
      expect(MonacoInlayHintsEnabled.offUnlessPressed.isEnabled, isTrue);
      expect(MonacoInlayHintsEnabled.off.isEnabled, isFalse);
    });

    test(
      'fromValue normalises bool and strings like EditorInlayHints.validate',
      () {
        expect(
          MonacoInlayHintsEnabled.fromValue(true),
          MonacoInlayHintsEnabled.on,
        );
        expect(
          MonacoInlayHintsEnabled.fromValue(false),
          MonacoInlayHintsEnabled.off,
        );
        for (final MonacoInlayHintsEnabled value
            in MonacoInlayHintsEnabled.values) {
          expect(MonacoInlayHintsEnabled.fromValue(value), value);
          expect(MonacoInlayHintsEnabled.fromValue(value.monacoValue), value);
        }
        // `stringSet` falls back to the default (`'on'`) for unknown values.
        expect(
          MonacoInlayHintsEnabled.fromValue('bogus'),
          MonacoInlayHintsEnabled.on,
        );
        expect(
          MonacoInlayHintsEnabled.fromValue(null),
          MonacoInlayHintsEnabled.on,
        );
        expect(
          MonacoInlayHintsEnabled.fromValue(3),
          MonacoInlayHintsEnabled.on,
        );
        expect(
          MonacoInlayHintsEnabled.fromValue(
            'bogus',
            fallback: MonacoInlayHintsEnabled.offUnlessPressed,
          ),
          MonacoInlayHintsEnabled.offUnlessPressed,
        );
      },
    );

    test('showsInlayHints is the ModifierKeyEmitter render-mode matrix', () {
      const MonacoInlayHintsEnabled on = MonacoInlayHintsEnabled.on;
      const MonacoInlayHintsEnabled off = MonacoInlayHintsEnabled.off;
      const MonacoInlayHintsEnabled onUnless =
          MonacoInlayHintsEnabled.onUnlessPressed;
      const MonacoInlayHintsEnabled offUnless =
          MonacoInlayHintsEnabled.offUnlessPressed;
      expect(on.showsInlayHints(altKey: true, ctrlKey: true), isTrue);
      expect(on.showsInlayHints(), isTrue);
      expect(off.showsInlayHints(altKey: true, ctrlKey: true), isFalse);
      expect(off.showsInlayHints(), isFalse);

      bool pressed(
        MonacoInlayHintsEnabled mode, {
        bool alt = true,
        bool ctrl = true,
        bool shift = false,
        bool meta = false,
      }) => mode.showsInlayHints(
        altKey: alt,
        ctrlKey: ctrl,
        shiftKey: shift,
        metaKey: meta,
      );
      // no modifier chord → default mode
      expect(onUnless.showsInlayHints(), isTrue);
      expect(offUnless.showsInlayHints(), isFalse);
      // Alt+Ctrl (macOS Ctrl+Option) → alternate mode
      expect(pressed(onUnless), isFalse);
      expect(pressed(offUnless), isTrue);
      // shift/meta break the chord; alt-only / ctrl-only never trigger it
      for (final ({bool alt, bool ctrl, bool shift, bool meta}) state
          in <({bool alt, bool ctrl, bool shift, bool meta})>[
            (alt: true, ctrl: true, shift: true, meta: false),
            (alt: true, ctrl: true, shift: false, meta: true),
            (alt: true, ctrl: false, shift: false, meta: false),
            (alt: false, ctrl: true, shift: false, meta: false),
            (alt: false, ctrl: false, shift: false, meta: false),
          ]) {
        expect(
          onUnless.showsInlayHints(
            altKey: state.alt,
            ctrlKey: state.ctrl,
            shiftKey: state.shift,
            metaKey: state.meta,
          ),
          isTrue,
          reason: 'onUnlessPressed stays visible for $state',
        );
        expect(
          offUnless.showsInlayHints(
            altKey: state.alt,
            ctrlKey: state.ctrl,
            shiftKey: state.shift,
            metaKey: state.meta,
          ),
          isFalse,
          reason: 'offUnlessPressed stays hidden for $state',
        );
      }
    });
  });

  group('MonacoInlayHintsOptions.enabledMode', () {
    test('the default is `on` (and the legacy bool is true)', () {
      const MonacoInlayHintsOptions options = MonacoInlayHintsOptions();
      expect(options.enabledMode, MonacoInlayHintsEnabled.on);
      expect(options.enabled, isTrue);
    });

    test('the legacy bool constructor maps true/false to on/off', () {
      const MonacoInlayHintsOptions disabled = MonacoInlayHintsOptions(
        enabled: false,
      );
      expect(disabled.enabledMode, MonacoInlayHintsEnabled.off);
      expect(disabled.enabled, isFalse);
      const MonacoInlayHintsOptions enabled = MonacoInlayHintsOptions(
        enabled: true,
      );
      expect(enabled.enabledMode, MonacoInlayHintsEnabled.on);
      expect(enabled.enabled, isTrue);
    });

    test('the pressed variants are enabled and keep their mode', () {
      const MonacoInlayHintsOptions onUnless = MonacoInlayHintsOptions(
        enabledMode: MonacoInlayHintsEnabled.onUnlessPressed,
      );
      expect(onUnless.enabledMode, MonacoInlayHintsEnabled.onUnlessPressed);
      expect(
        onUnless.enabled,
        isTrue,
        reason: 'the hint provider pass still runs; only rendering is gated',
      );
      const MonacoInlayHintsOptions offUnless = MonacoInlayHintsOptions(
        enabledMode: MonacoInlayHintsEnabled.offUnlessPressed,
      );
      expect(offUnless.enabledMode, MonacoInlayHintsEnabled.offUnlessPressed);
      expect(offUnless.enabled, isTrue);
      const MonacoInlayHintsOptions off = MonacoInlayHintsOptions(
        enabledMode: MonacoInlayHintsEnabled.off,
      );
      expect(off.enabledMode, MonacoInlayHintsEnabled.off);
      expect(off.enabled, isFalse);
    });

    test('contradictory enabled + enabledMode assert', () {
      expect(
        () => MonacoInlayHintsOptions(
          enabled: false,
          enabledMode: MonacoInlayHintsEnabled.on,
        ),
        throwsAssertionError,
      );
      expect(
        () => MonacoInlayHintsOptions(
          enabled: true,
          enabledMode: MonacoInlayHintsEnabled.off,
        ),
        throwsAssertionError,
      );
      // Consistent pairs are accepted.
      const MonacoInlayHintsOptions consistent = MonacoInlayHintsOptions(
        enabled: true,
        enabledMode: MonacoInlayHintsEnabled.offUnlessPressed,
      );
      expect(consistent.enabledMode, MonacoInlayHintsEnabled.offUnlessPressed);
      expect(consistent.enabled, isTrue);
    });

    test('copyWith replaces the mode and keeps the rest', () {
      const MonacoInlayHintsOptions base = MonacoInlayHintsOptions();
      final MonacoInlayHintsOptions mode = base.copyWith(
        enabledMode: MonacoInlayHintsEnabled.offUnlessPressed,
        fontSize: 12,
        fontFamily: 'Fira Code',
        padding: true,
        maximumLength: 7,
      );
      expect(mode.enabledMode, MonacoInlayHintsEnabled.offUnlessPressed);
      expect(mode.enabled, isTrue);
      expect(mode.fontSize, 12);
      expect(mode.fontFamily, 'Fira Code');
      expect(mode.padding, isTrue);
      expect(mode.maximumLength, 7);
      expect(
        base.enabledMode,
        MonacoInlayHintsEnabled.on,
        reason: 'copyWith is not a mutation',
      );

      // The legacy bool still selects on/off.
      expect(
        base.copyWith(enabled: false).enabledMode,
        MonacoInlayHintsEnabled.off,
      );
      expect(base.copyWith(enabled: false).enabled, isFalse);
      expect(
        mode.copyWith(enabled: true).enabledMode,
        MonacoInlayHintsEnabled.on,
      );
      // An unrelated field keeps the pressed mode.
      expect(
        mode.copyWith(fontSize: 9).enabledMode,
        MonacoInlayHintsEnabled.offUnlessPressed,
      );
      // enabledMode wins when both are supplied (no contradictory assert).
      expect(
        base
            .copyWith(
              enabled: false,
              enabledMode: MonacoInlayHintsEnabled.onUnlessPressed,
            )
            .enabledMode,
        MonacoInlayHintsEnabled.onUnlessPressed,
      );
    });

    test('equality and hashCode cover the typed mode', () {
      const MonacoInlayHintsOptions a = MonacoInlayHintsOptions(
        enabledMode: MonacoInlayHintsEnabled.offUnlessPressed,
        fontSize: 12,
        fontFamily: 'Fira Code',
        maximumLength: 20,
      );
      const MonacoInlayHintsOptions b = MonacoInlayHintsOptions(
        enabledMode: MonacoInlayHintsEnabled.offUnlessPressed,
        fontSize: 12,
        fontFamily: 'Fira Code',
        maximumLength: 20,
      );
      const MonacoInlayHintsOptions c = MonacoInlayHintsOptions(
        enabledMode: MonacoInlayHintsEnabled.onUnlessPressed,
        fontSize: 12,
        fontFamily: 'Fira Code',
        maximumLength: 20,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(
        a == c,
        isFalse,
        reason: 'onUnlessPressed and offUnlessPressed are different modes',
      );
      expect(
        const MonacoInlayHintsOptions(enabled: false),
        const MonacoInlayHintsOptions(enabledMode: MonacoInlayHintsEnabled.off),
      );
      expect(
        const MonacoInlayHintsOptions(),
        const MonacoInlayHintsOptions(enabledMode: MonacoInlayHintsEnabled.on),
      );
    });

    test('optionValue reports the raw mode string', () {
      Map<String, Object?> value(MonacoInlayHintsOptions options) =>
          MonacoEditorOptions(inlayHints: options).optionValue('inlayHints')!
              as Map<String, Object?>;

      expect(value(const MonacoInlayHintsOptions())['enabled'], 'on');
      expect(
        value(
          const MonacoInlayHintsOptions(
            enabledMode: MonacoInlayHintsEnabled.onUnlessPressed,
          ),
        )['enabled'],
        'onUnlessPressed',
      );
      expect(
        value(
          const MonacoInlayHintsOptions(
            enabledMode: MonacoInlayHintsEnabled.offUnlessPressed,
          ),
        )['enabled'],
        'offUnlessPressed',
      );
      expect(
        value(
          const MonacoInlayHintsOptions(
            enabledMode: MonacoInlayHintsEnabled.off,
          ),
        )['enabled'],
        'off',
      );
      expect(
        value(const MonacoInlayHintsOptions(enabled: false))['enabled'],
        'off',
      );
      expect(
        value(const MonacoInlayHintsOptions(enabled: true))['enabled'],
        'on',
      );
    });

    test('MonacoEditorOptions equality sees a mode-only change', () {
      final MonacoEditorOptions a = MonacoEditorOptions(
        inlayHints: const MonacoInlayHintsOptions(
          enabledMode: MonacoInlayHintsEnabled.offUnlessPressed,
        ),
      );
      final MonacoEditorOptions b = MonacoEditorOptions(
        inlayHints: const MonacoInlayHintsOptions(
          enabledMode: MonacoInlayHintsEnabled.onUnlessPressed,
        ),
      );
      expect(a == b, isFalse);
      expect(
        a ==
            MonacoEditorOptions(
              inlayHints: const MonacoInlayHintsOptions(
                enabledMode: MonacoInlayHintsEnabled.offUnlessPressed,
              ),
            ),
        isTrue,
      );
    });
  });
}
