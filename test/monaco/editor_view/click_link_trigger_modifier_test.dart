// Upstream-derived pure tests for `ClickLinkGesture` trigger/side-by-side
// modifier selection and the link key-hint label.
//
// Reference (`bfbf12b35b9` = VS Code 1.148.0):
//  * `src/vs/editor/contrib/gotoSymbol/browser/link/clickLinkGesture.ts`
//    - `hasModifier` (:15-17): `!!e[modifier]`;
//    - `TriggerModifier = 'ctrlKey' | 'shiftKey' | 'altKey' | 'metaKey'` (:68);
//    - `createOptions` (:101-113):
//        altKey -> Mac: trigger Meta/'metaKey', side Alt/'altKey';
//                  non-Mac: trigger Ctrl/'ctrlKey', side Alt/'altKey';
//        metaKey/ctrlKey -> Mac: trigger Alt/'altKey', side Meta/'metaKey';
//                  non-Mac: trigger Alt/'altKey', side Ctrl/'ctrlKey';
//    - `ClickLinkMouseEvent.hasTriggerModifier / hasSideBySideModifier` (:42,:48);
//    - `ClickLinkKeyboardEvent.keyCodeIsTriggerKey / keyCodeIsSideBySideKey`
//      (:56-66).
//  * `src/vs/editor/common/config/editorOptions.ts:3723-3727`
//    (`_multiCursorModifierFromString`): `ctrlCmd` -> metaKey on macOS,
//    ctrlKey elsewhere; `alt` -> altKey.
//  * `src/vs/editor/contrib/links/browser/links.ts:363-378` and
//    `inlayHintsHover.ts:121-126`: `cmd/ctrl + click` when multiCursorModifier
//    is `altKey`, else `option/alt + click`.
//  * Deliberately NOT `hoverUtils.isTriggerModifierPressed`
//    (`hoverUtils.ts:51-62`), which accepts Ctrl OR Cmd for altKey.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart'
    show MonacoMultiCursorModifier;
import 'package:semi_design_flutter/src/monaco/editor_view/click_link_trigger_modifier.dart';

void main() {
  group('createClickLinkOptions matches clickLinkGesture.createOptions', () {
    const List<
      (
        String,
        bool,
        ClickLinkKey,
        TriggerModifier,
        ClickLinkKey,
        TriggerModifier,
      )
    >
    cases =
        <
          (
            String,
            bool,
            ClickLinkKey,
            TriggerModifier,
            ClickLinkKey,
            TriggerModifier,
          )
        >[
          (
            'altKey',
            true,
            ClickLinkKey.meta,
            TriggerModifier.metaKey,
            ClickLinkKey.alt,
            TriggerModifier.altKey,
          ),
          (
            'altKey',
            false,
            ClickLinkKey.ctrl,
            TriggerModifier.ctrlKey,
            ClickLinkKey.alt,
            TriggerModifier.altKey,
          ),
          (
            'metaKey',
            true,
            ClickLinkKey.alt,
            TriggerModifier.altKey,
            ClickLinkKey.meta,
            TriggerModifier.metaKey,
          ),
          (
            'metaKey',
            false,
            ClickLinkKey.alt,
            TriggerModifier.altKey,
            ClickLinkKey.ctrl,
            TriggerModifier.ctrlKey,
          ),
          (
            'ctrlKey',
            true,
            ClickLinkKey.alt,
            TriggerModifier.altKey,
            ClickLinkKey.meta,
            TriggerModifier.metaKey,
          ),
          (
            'ctrlKey',
            false,
            ClickLinkKey.alt,
            TriggerModifier.altKey,
            ClickLinkKey.ctrl,
            TriggerModifier.ctrlKey,
          ),
        ];

    for (final (
          String multiCursorModifier,
          bool isMacintosh,
          ClickLinkKey triggerKey,
          TriggerModifier triggerModifier,
          ClickLinkKey sideKey,
          TriggerModifier sideModifier,
        )
        in cases) {
      test('$multiCursorModifier on ${isMacintosh ? 'mac' : 'non-mac'}', () {
        final ClickLinkOptions options = createClickLinkOptions(
          isMacintosh: isMacintosh,
          multiCursorModifier: multiCursorModifier,
        );
        expect(options.triggerKey, triggerKey);
        expect(options.triggerModifier, triggerModifier);
        expect(options.triggerSideBySideKey, sideKey);
        expect(options.triggerSideBySideModifier, sideModifier);
        expect(options.mouseMiddleClickAction, 'default');
      });
    }

    test('carries mouseMiddleClickAction through like ClickLinkOptions', () {
      final ClickLinkOptions options = createClickLinkOptions(
        isMacintosh: false,
        multiCursorModifier: 'altKey',
        mouseMiddleClickAction: 'openLink',
      );
      expect(options.mouseMiddleClickAction, 'openLink');
    });

    test('rejects values outside altKey/ctrlKey/metaKey', () {
      expect(
        () => createClickLinkOptions(
          isMacintosh: false,
          multiCursorModifier: 'ctrlCmd',
        ),
        throwsArgumentError,
        reason:
            'ctrlCmd is the raw option value, normalized before createOptions',
      );
    });
  });

  group('_multiCursorModifierFromString (editorOptions.ts:3723-3727)', () {
    test('ctrlCmd maps to metaKey on mac and ctrlKey elsewhere', () {
      expect(
        multiCursorModifierFromOption(
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          isMacintosh: true,
        ),
        'metaKey',
      );
      expect(
        multiCursorModifierFromOption(
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          isMacintosh: false,
        ),
        'ctrlKey',
      );
    });

    test('altKey maps to altKey on every platform', () {
      expect(
        multiCursorModifierFromOption(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: true,
        ),
        'altKey',
      );
      expect(
        multiCursorModifierFromOption(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: false,
        ),
        'altKey',
      );
    });
  });

  group('raw port option -> ClickLinkGesture modifiers', () {
    test('ctrlCmd on non-mac: Alt triggers, Ctrl/Cmd/Meta do not', () {
      final ClickLinkOptions options = clickLinkOptionsFor(
        multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
        isMacintosh: false,
      );
      expect(options.triggerModifier, TriggerModifier.altKey);
      expect(options.triggerSideBySideModifier, TriggerModifier.ctrlKey);
      expect(
        options.triggerModifierPressed(<LogicalKeyboardKey>{
          LogicalKeyboardKey.altLeft,
        }),
        isTrue,
      );
      expect(
        options.triggerModifierPressed(<LogicalKeyboardKey>{
          LogicalKeyboardKey.controlLeft,
        }),
        isFalse,
      );
      expect(
        options.triggerModifierPressed(<LogicalKeyboardKey>{
          LogicalKeyboardKey.metaLeft,
        }),
        isFalse,
      );
    });

    test('ctrlCmd on mac: Alt triggers, side modifier is Meta', () {
      final ClickLinkOptions options = clickLinkOptionsFor(
        multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
        isMacintosh: true,
      );
      expect(options.triggerModifier, TriggerModifier.altKey);
      expect(
        options.triggerModifierPressed(<LogicalKeyboardKey>{
          LogicalKeyboardKey.altRight,
        }),
        isTrue,
      );
      expect(
        options.triggerModifierPressed(<LogicalKeyboardKey>{
          LogicalKeyboardKey.metaLeft,
        }),
        isFalse,
      );
      expect(
        options.sideBySideModifierPressed(<LogicalKeyboardKey>{
          LogicalKeyboardKey.metaLeft,
        }),
        isTrue,
      );
      expect(
        options.sideBySideModifierPressed(<LogicalKeyboardKey>{
          LogicalKeyboardKey.controlLeft,
        }),
        isFalse,
      );
    });
  });

  group('pressed-key sets follow upstream hasModifier', () {
    test(
      'mac + altKey: only Meta triggers (Ctrl alone and Alt alone false)',
      () {
        final ClickLinkOptions options = clickLinkOptionsFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: true,
        );
        expect(options.triggerModifier, TriggerModifier.metaKey);
        expect(options.triggerModifierPressed(<LogicalKeyboardKey>{}), isFalse);
        expect(
          options.triggerModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.metaLeft,
          }),
          isTrue,
        );
        expect(
          options.triggerModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.metaRight,
          }),
          isTrue,
        );
        expect(
          options.triggerModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.controlLeft,
          }),
          isFalse,
          reason:
              'Ctrl is not the trigger on macOS for multiCursorModifier altKey',
        );
        expect(
          options.triggerModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.altLeft,
          }),
          isFalse,
        );
        expect(
          options.triggerModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.shiftLeft,
          }),
          isFalse,
        );
        // Side-by-side is Alt on both platforms.
        expect(
          options.sideBySideModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.altLeft,
          }),
          isTrue,
        );
        expect(
          options.sideBySideModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.metaLeft,
          }),
          isFalse,
        );
      },
    );

    test(
      'non-mac + altKey: only Ctrl triggers (Meta alone and Alt alone false)',
      () {
        final ClickLinkOptions options = clickLinkOptionsFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: false,
        );
        expect(options.triggerModifier, TriggerModifier.ctrlKey);
        expect(
          options.triggerModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.controlLeft,
          }),
          isTrue,
        );
        expect(
          options.triggerModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.controlRight,
          }),
          isTrue,
        );
        expect(
          options.triggerModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.metaLeft,
          }),
          isFalse,
          reason:
              'Cmd is not the trigger off macOS for multiCursorModifier altKey',
        );
        expect(
          options.triggerModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.altLeft,
          }),
          isFalse,
        );
        expect(
          options.triggerModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.shiftLeft,
          }),
          isFalse,
        );
        expect(
          options.sideBySideModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.altRight,
          }),
          isTrue,
        );
        expect(
          options.sideBySideModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.controlLeft,
          }),
          isFalse,
        );
      },
    );

    test('mac + ctrlKey/metaKey: Alt triggers, Meta is side-by-side', () {
      for (final String modifier in <String>['ctrlKey', 'metaKey']) {
        final ClickLinkOptions options = createClickLinkOptions(
          isMacintosh: true,
          multiCursorModifier: modifier,
        );
        expect(
          options.triggerModifier,
          TriggerModifier.altKey,
          reason: modifier,
        );
        expect(
          options.triggerModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.altLeft,
          }),
          isTrue,
        );
        expect(
          options.triggerModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.metaLeft,
          }),
          isFalse,
        );
        expect(
          options.sideBySideModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.metaLeft,
          }),
          isTrue,
        );
        expect(
          options.sideBySideModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.controlLeft,
          }),
          isFalse,
        );
      }
    });

    test('non-mac + ctrlKey/metaKey: Alt triggers, Ctrl is side-by-side', () {
      for (final String modifier in <String>['ctrlKey', 'metaKey']) {
        final ClickLinkOptions options = createClickLinkOptions(
          isMacintosh: false,
          multiCursorModifier: modifier,
        );
        expect(
          options.triggerModifier,
          TriggerModifier.altKey,
          reason: modifier,
        );
        expect(
          options.triggerModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.altRight,
          }),
          isTrue,
        );
        expect(
          options.triggerModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.controlLeft,
          }),
          isFalse,
        );
        expect(
          options.sideBySideModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.controlRight,
          }),
          isTrue,
        );
        expect(
          options.sideBySideModifierPressed(<LogicalKeyboardKey>{
            LogicalKeyboardKey.metaLeft,
          }),
          isFalse,
        );
      }
    });

    test('ClickLinkKeyboardEvent trigger/side key codes', () {
      final ClickLinkOptions macAlt = createClickLinkOptions(
        isMacintosh: true,
        multiCursorModifier: 'altKey',
      );
      expect(macAlt.isTriggerKey(LogicalKeyboardKey.metaLeft), isTrue);
      expect(macAlt.isTriggerKey(LogicalKeyboardKey.controlLeft), isFalse);
      expect(macAlt.isSideBySideKey(LogicalKeyboardKey.altRight), isTrue);

      final ClickLinkOptions winAlt = createClickLinkOptions(
        isMacintosh: false,
        multiCursorModifier: 'altKey',
      );
      expect(winAlt.isTriggerKey(LogicalKeyboardKey.controlRight), isTrue);
      expect(winAlt.isTriggerKey(LogicalKeyboardKey.metaLeft), isFalse);
      expect(winAlt.isSideBySideKey(LogicalKeyboardKey.altLeft), isTrue);

      final ClickLinkOptions macCtrlCmd = createClickLinkOptions(
        isMacintosh: true,
        multiCursorModifier: 'metaKey',
      );
      expect(macCtrlCmd.isTriggerKey(LogicalKeyboardKey.altLeft), isTrue);
      expect(macCtrlCmd.isSideBySideKey(LogicalKeyboardKey.metaRight), isTrue);
      expect(
        macCtrlCmd.isSideBySideKey(LogicalKeyboardKey.controlLeft),
        isFalse,
      );
    });

    test('shiftKey modifier reads shift flags (hasModifier generic)', () {
      expect(
        clickLinkModifierPressed(TriggerModifier.shiftKey, <LogicalKeyboardKey>{
          LogicalKeyboardKey.shiftRight,
        }),
        isTrue,
      );
      expect(
        clickLinkModifierPressed(TriggerModifier.shiftKey, <LogicalKeyboardKey>{
          LogicalKeyboardKey.altRight,
        }),
        isFalse,
      );
    });

    test('clickLinkTriggerModifierPressedFor is strict per platform', () {
      expect(
        clickLinkTriggerModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: true,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.controlLeft},
        ),
        isFalse,
      );
      expect(
        clickLinkTriggerModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: true,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.metaLeft},
        ),
        isTrue,
      );
      expect(
        clickLinkTriggerModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: false,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.metaLeft},
        ),
        isFalse,
      );
      expect(
        clickLinkTriggerModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: false,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.controlLeft},
        ),
        isTrue,
      );
    });
  });

  group(
    'link key hint label (links.ts:372-378, inlayHintsHover.ts:121-126)',
    () {
      test('altKey uses cmd/ctrl + click', () {
        expect(
          clickLinkKeyHintLabel(
            multiCursorModifier: 'altKey',
            isMacintosh: true,
          ),
          'cmd + click',
        );
        expect(
          clickLinkKeyHintLabel(
            multiCursorModifier: 'altKey',
            isMacintosh: false,
          ),
          'ctrl + click',
        );
      });

      test('metaKey/ctrlKey use option/alt + click', () {
        for (final String modifier in <String>['metaKey', 'ctrlKey']) {
          expect(
            clickLinkKeyHintLabel(
              multiCursorModifier: modifier,
              isMacintosh: true,
            ),
            'option + click',
            reason: modifier,
          );
          expect(
            clickLinkKeyHintLabel(
              multiCursorModifier: modifier,
              isMacintosh: false,
            ),
            'alt + click',
            reason: modifier,
          );
        }
      });

      test('raw ctrlCmd uses option/alt + click through normalization', () {
        expect(
          clickLinkKeyHintLabelFor(
            multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
            isMacintosh: true,
          ),
          'option + click',
        );
        expect(
          clickLinkKeyHintLabelFor(
            multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
            isMacintosh: false,
          ),
          'alt + click',
        );
        expect(
          clickLinkKeyHintLabelFor(
            multiCursorModifier: MonacoMultiCursorModifier.altKey,
            isMacintosh: true,
          ),
          'cmd + click',
        );
        expect(
          clickLinkKeyHintLabelFor(
            multiCursorModifier: MonacoMultiCursorModifier.altKey,
            isMacintosh: false,
          ),
          'ctrl + click',
        );
      });
    },
  );
}
