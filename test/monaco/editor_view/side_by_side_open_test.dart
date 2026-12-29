// Upstream-derived pure tests for the side-by-side modifier that travels with
// document links and inlay-hint link clicks (`openToSide`).
//
// Reference (`bfbf12b35b9` = VS Code 1.148.0):
//  * `src/vs/editor/contrib/gotoSymbol/browser/link/clickLinkGesture.ts`
//    - `ClickLinkMouseEvent.hasSideBySideModifier` (:48):
//      `hasModifier(source.event, opts.triggerSideBySideModifier)`;
//    - `createOptions` (:101-113): `altKey` → Mac: trigger `Meta`/`metaKey`,
//      side `Alt`/`altKey`; non-Mac: trigger `Ctrl`/`ctrlKey`, side
//      `Alt`/`altKey`; `metaKey`/`ctrlKey` → Mac: trigger `Alt`/`altKey`, side
//      `Meta`/`metaKey`; non-Mac: trigger `Alt`/`altKey`, side `Ctrl`/`ctrlKey`.
//  * `src/vs/editor/contrib/links/browser/links.ts:218`
//    `openLinkOccurrence(occurrence, mouseEvent.hasSideBySideModifier, true)`
//    and `:253` `openerService.open(uri, { openToSide, fromUserGesture,
//    allowContributedOpeners: true, allowCommands: true, fromWorkspace: true })`.
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsLocations.ts:104-110`
//    `const openToSide = event.hasSideBySideModifier;` → `new
//    DefinitionAction({ openToSide, openInPeek: canPeek, muteMessage: true })`.
//  * `src/vs/editor/contrib/gotoSymbol/browser/goToCommands.ts:186,201-230`
//    `SymbolNavigationAction._openReference(editor, editorService, next,
//    configuration.openToSide, !peek)` → `openCodeEditor(..., sideBySide)`;
//    `isEnabled` on the inlay gesture still requires `hasTriggerModifier`, so
//    the side modifier alone never activates a link.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart'
    show MonacoMultiCursorModifier;
import 'package:semi_design_flutter/src/monaco/editor_view/click_link_trigger_modifier.dart';

void main() {
  group('clickLinkSideBySideModifierPressedFor', () {
    test('altKey on macOS: Alt is side-by-side, Meta is the trigger', () {
      // `clickLinkGesture.ts:103-106`.
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: true,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.altLeft},
        ),
        isTrue,
      );
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: true,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.altRight},
        ),
        isTrue,
      );
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: true,
          pressed: <LogicalKeyboardKey>{
            LogicalKeyboardKey.metaLeft,
            LogicalKeyboardKey.altLeft,
          },
        ),
        isTrue,
      );
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: true,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.metaLeft},
        ),
        isFalse,
        reason: 'Meta is the trigger, not the side-by-side modifier',
      );
      // Trigger-only gate still refuses a side-only press.
      expect(
        clickLinkTriggerModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: true,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.altLeft},
        ),
        isFalse,
      );
    });

    test('altKey off macOS: Alt is side-by-side, Ctrl is the trigger', () {
      // `clickLinkGesture.ts:107-108`.
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: false,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.altLeft},
        ),
        isTrue,
      );
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: false,
          pressed: <LogicalKeyboardKey>{
            LogicalKeyboardKey.controlLeft,
            LogicalKeyboardKey.altLeft,
          },
        ),
        isTrue,
      );
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: false,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.controlLeft},
        ),
        isFalse,
      );
      expect(
        clickLinkTriggerModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: false,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.altLeft},
        ),
        isFalse,
        reason: 'the side modifier alone does not open a link',
      );
    });

    test('ctrlCmd on macOS: Meta is side-by-side, Alt is the trigger', () {
      // `editorOptions.ts:3723-3727` (ctrlCmd -> metaKey on mac) +
      // `clickLinkGesture.ts:109-112`.
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          isMacintosh: true,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.metaLeft},
        ),
        isTrue,
      );
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          isMacintosh: true,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.metaRight},
        ),
        isTrue,
      );
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          isMacintosh: true,
          pressed: <LogicalKeyboardKey>{
            LogicalKeyboardKey.altLeft,
            LogicalKeyboardKey.metaLeft,
          },
        ),
        isTrue,
      );
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          isMacintosh: true,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.altLeft},
        ),
        isFalse,
        reason: 'Alt is the trigger, not the side-by-side modifier',
      );
      expect(
        clickLinkTriggerModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          isMacintosh: true,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.metaLeft},
        ),
        isFalse,
      );
    });

    test('ctrlCmd off macOS: Ctrl is side-by-side, Alt is the trigger', () {
      // `editorOptions.ts:3723-3727` (ctrlCmd -> ctrlKey elsewhere) +
      // `clickLinkGesture.ts:113`.
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          isMacintosh: false,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.controlLeft},
        ),
        isTrue,
      );
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          isMacintosh: false,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.controlRight},
        ),
        isTrue,
      );
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          isMacintosh: false,
          pressed: <LogicalKeyboardKey>{
            LogicalKeyboardKey.altLeft,
            LogicalKeyboardKey.controlLeft,
          },
        ),
        isTrue,
      );
      expect(
        clickLinkSideBySideModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          isMacintosh: false,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.altLeft},
        ),
        isFalse,
      );
      expect(
        clickLinkTriggerModifierPressedFor(
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          isMacintosh: false,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.controlLeft},
        ),
        isFalse,
      );
    });

    test('empty pressed set is never side-by-side', () {
      for (final bool isMac in <bool>[true, false]) {
        for (final MonacoMultiCursorModifier modifier
            in MonacoMultiCursorModifier.values) {
          expect(
            clickLinkSideBySideModifierPressedFor(
              multiCursorModifier: modifier,
              isMacintosh: isMac,
              pressed: const <LogicalKeyboardKey>{},
            ),
            isFalse,
          );
        }
      }
    });

    test('the side modifier is independent of the trigger modifier', () {
      // Both keys held: only the side predicate is true for the other key.
      for (final bool isMac in <bool>[true, false]) {
        for (final MonacoMultiCursorModifier modifier
            in MonacoMultiCursorModifier.values) {
          final ClickLinkOptions options = clickLinkOptionsFor(
            multiCursorModifier: modifier,
            isMacintosh: isMac,
          );
          final Set<LogicalKeyboardKey> both = <LogicalKeyboardKey>{
            LogicalKeyboardKey.controlLeft,
            LogicalKeyboardKey.altLeft,
            LogicalKeyboardKey.metaLeft,
          };
          expect(options.triggerModifierPressed(both), isTrue);
          expect(options.sideBySideModifierPressed(both), isTrue);
          expect(
            options.triggerSideBySideModifier != options.triggerModifier,
            isTrue,
            reason: 'createOptions never picks the same key for both',
          );
        }
      }
    });
  });
}
