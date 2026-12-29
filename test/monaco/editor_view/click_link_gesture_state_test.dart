// Upstream-derived pure tests for the `ClickLinkGesture` state machine
// (`mousedown` trigger capture, `mouseup` execution, keydown cancellation and
// the `mouseMiddleClickAction` redirect/openLink rules).
//
// Reference (`bfbf12b35b9` = VS Code 1.148.0):
//  * `src/vs/editor/contrib/gotoSymbol/browser/link/clickLinkGesture.ts`
//    - `ClickLinkMouseEvent` `:22-51` (left/middle/right button flags, middle
//      click redirect to trigger-modified left click for `ctrlLeftClick`,
//      `hasSideBySideModifier`, `isNoneOrSingleMouseDown`);
//    - `ClickLinkKeyboardEvent` `:56-67`;
//    - `ClickLinkOptions.equals` `:90-98`;
//    - `ClickLinkGesture._onEditorMouseDown` `:194-201` records
//      `_hasTriggerKeyOnMouseDown` and `_lineNumberOnMouseDown`;
//    - `_onEditorMouseUp` `:203-209` fires `onExecute` only when the line
//      number is unchanged and (`_hasTriggerKeyOnMouseDown` or middle click
//      with `openLink`);
//    - `_onEditorKeyDown` `:211-223` fires
//      `onMouseMoveOrRelevantKeyDown([lastMouseMove, e])` for the trigger key
//      or trigger+side key, else cancels when `hasTriggerModifier`;
//    - `_onEditorKeyUp` `:225-229` cancels on the trigger key;
//    - `_resetHandler` `:231-235`;
//    - configuration change listener `:152-164`.
//  * `src/vs/editor/common/config/editorOptions.ts:6645-6649,7102`
//    `MouseMiddleClickAction = 'default' | 'openLink' | 'ctrlLeftClick'`.
//  * No upstream `.test.ts` covers `ClickLinkGesture` (grep over
//    `src/vs/editor/test` and `contrib`); every case below is derived from
//    the source branches above.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/click_link_trigger_modifier.dart';

const ClickLinkOptions _macAltKey = ClickLinkOptions(
  triggerKey: ClickLinkKey.meta,
  triggerModifier: TriggerModifier.metaKey,
  triggerSideBySideKey: ClickLinkKey.alt,
  triggerSideBySideModifier: TriggerModifier.altKey,
);

const ClickLinkOptions _macAltKeyOpenLink = ClickLinkOptions(
  triggerKey: ClickLinkKey.meta,
  triggerModifier: TriggerModifier.metaKey,
  triggerSideBySideKey: ClickLinkKey.alt,
  triggerSideBySideModifier: TriggerModifier.altKey,
  mouseMiddleClickAction: 'openLink',
);

const ClickLinkOptions _macAltKeyCtrlLeftClick = ClickLinkOptions(
  triggerKey: ClickLinkKey.meta,
  triggerModifier: TriggerModifier.metaKey,
  triggerSideBySideKey: ClickLinkKey.alt,
  triggerSideBySideModifier: TriggerModifier.altKey,
  mouseMiddleClickAction: 'ctrlLeftClick',
);

ClickLinkMouseEvent _leftClick({
  required ClickLinkOptions options,
  LogicalKeyboardKey? modifier,
  int lineNumber = 1,
}) {
  final Set<LogicalKeyboardKey> pressed = <LogicalKeyboardKey>{?modifier};
  return ClickLinkMouseEvent.fromMouse(
    options: options,
    leftButton: true,
    middleButton: false,
    rightButton: false,
    triggerModifierPressed: options.triggerModifierPressed(pressed),
    sideBySideModifierPressed: options.sideBySideModifierPressed(pressed),
    lineNumber: lineNumber,
  );
}

ClickLinkMouseEvent _middleClick({
  required ClickLinkOptions options,
  LogicalKeyboardKey? modifier,
  int lineNumber = 1,
}) {
  final Set<LogicalKeyboardKey> pressed = <LogicalKeyboardKey>{?modifier};
  return ClickLinkMouseEvent.fromMouse(
    options: options,
    leftButton: false,
    middleButton: true,
    rightButton: false,
    triggerModifierPressed: options.triggerModifierPressed(pressed),
    sideBySideModifierPressed: options.sideBySideModifierPressed(pressed),
    lineNumber: lineNumber,
  );
}

ClickLinkKeyboardEvent _keyDown({
  required ClickLinkOptions options,
  required LogicalKeyboardKey key,
  required Set<LogicalKeyboardKey> pressed,
}) => ClickLinkKeyboardEvent.fromKey(
  options: options,
  key: key,
  pressed: pressed,
);

void main() {
  group('ClickLinkMouseEvent (clickLinkGesture.ts:22-51)', () {
    test('derives button flags, modifiers and single-click detail', () {
      final ClickLinkMouseEvent e = ClickLinkMouseEvent.fromMouse(
        options: _macAltKey,
        leftButton: false,
        middleButton: true,
        rightButton: false,
        triggerModifierPressed: true,
        sideBySideModifierPressed: false,
        detail: 2,
      );
      expect(e.isLeftClick, isFalse);
      expect(e.isMiddleClick, isTrue);
      expect(e.isRightClick, isFalse);
      expect(e.hasTriggerModifier, isTrue);
      expect(e.hasSideBySideModifier, isFalse);
      expect(e.mouseMiddleClickAction, 'default');
      expect(e.isNoneOrSingleMouseDown, isFalse, reason: 'detail 2 > 1');
      expect(e.lineNumber, 0, reason: 'no target position -> 0');
    });

    test('detail 1 and detail 0 are none-or-single mouse down', () {
      for (final int detail in <int>[0, 1]) {
        final ClickLinkMouseEvent e = ClickLinkMouseEvent.fromMouse(
          options: _macAltKey,
          leftButton: true,
          middleButton: false,
          rightButton: false,
          triggerModifierPressed: false,
          sideBySideModifierPressed: false,
          detail: detail,
        );
        expect(e.isNoneOrSingleMouseDown, isTrue, reason: 'detail $detail');
      }
    });

    test('ctrlLeftClick redirects middle click to trigger-modified left '
        'click (clickLinkGesture.ts:42-47)', () {
      final ClickLinkMouseEvent e = _middleClick(
        options: _macAltKeyCtrlLeftClick,
      );
      expect(e.isMiddleClick, isFalse);
      expect(e.isLeftClick, isTrue);
      expect(e.hasTriggerModifier, isTrue);
      expect(e.mouseMiddleClickAction, 'ctrlLeftClick');
    });

    test('ctrlLeftClick leaves real left clicks and their modifiers alone', () {
      final ClickLinkMouseEvent e = _leftClick(
        options: _macAltKeyCtrlLeftClick,
      );
      expect(e.isLeftClick, isTrue);
      expect(e.isMiddleClick, isFalse);
      expect(e.hasTriggerModifier, isFalse);
    });

    test('openLink and default keep the middle-button flags', () {
      for (final ClickLinkOptions options in <ClickLinkOptions>[
        _macAltKeyOpenLink,
        _macAltKey,
      ]) {
        final ClickLinkMouseEvent e = _middleClick(options: options);
        expect(e.isMiddleClick, isTrue);
        expect(e.isLeftClick, isFalse);
        expect(e.hasTriggerModifier, isFalse);
        expect(e.mouseMiddleClickAction, options.mouseMiddleClickAction);
      }
    });

    test('hasSideBySideModifier is independent of the trigger modifier', () {
      final ClickLinkMouseEvent e = _leftClick(
        options: _macAltKey,
        modifier: LogicalKeyboardKey.altLeft,
      );
      expect(e.hasTriggerModifier, isFalse);
      expect(e.hasSideBySideModifier, isTrue);
    });
  });

  group('ClickLinkOptions.equals (clickLinkGesture.ts:90-98)', () {
    test('compares all trigger keys and mouseMiddleClickAction', () {
      expect(_macAltKey.equals(_macAltKeyOpenLink), isFalse);
      expect(_macAltKeyOpenLink.equals(_macAltKeyOpenLink), isTrue);
      const ClickLinkOptions otherTrigger = ClickLinkOptions(
        triggerKey: ClickLinkKey.ctrl,
        triggerModifier: TriggerModifier.metaKey,
        triggerSideBySideKey: ClickLinkKey.alt,
        triggerSideBySideModifier: TriggerModifier.altKey,
      );
      expect(_macAltKey.equals(otherTrigger), isFalse);
    });
  });

  group('mousedown trigger capture (clickLinkGesture.ts:194-201)', () {
    test('trigger at mousedown executes on mouse up on the same line', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      gesture.onMouseDown(
        _leftClick(
          options: _macAltKey,
          modifier: LogicalKeyboardKey.metaLeft,
          lineNumber: 3,
        ),
      );
      expect(gesture.hasTriggerKeyOnMouseDown, isTrue);
      expect(gesture.lineNumberOnMouseDown, 3);
      final ClickLinkMouseEvent? executed = gesture.onMouseUp(
        _leftClick(
          options: _macAltKey,
          modifier: LogicalKeyboardKey.metaLeft,
          lineNumber: 3,
        ),
      );
      expect(executed, isNotNull);
    });

    test('mouse down without trigger then trigger before mouse up does not '
        'execute (the copy-operation case of :195-198)', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      gesture.onMouseDown(_leftClick(options: _macAltKey, lineNumber: 1));
      expect(gesture.hasTriggerKeyOnMouseDown, isFalse);
      expect(
        gesture.onMouseUp(
          _leftClick(
            options: _macAltKey,
            modifier: LogicalKeyboardKey.metaLeft,
            lineNumber: 1,
          ),
        ),
        isNull,
      );
    });

    test('mouse up on a different line does not execute', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      gesture.onMouseDown(
        _leftClick(
          options: _macAltKey,
          modifier: LogicalKeyboardKey.metaLeft,
          lineNumber: 1,
        ),
      );
      expect(
        gesture.onMouseUp(
          _leftClick(
            options: _macAltKey,
            modifier: LogicalKeyboardKey.metaLeft,
            lineNumber: 2,
          ),
        ),
        isNull,
      );
    });

    test(
      'a zero mousedown line never executes (:205 !!_lineNumberOnMouseDown)',
      () {
        final ClickLinkGestureState gesture = ClickLinkGestureState(
          options: _macAltKey,
        );
        gesture.onMouseDown(
          _leftClick(
            options: _macAltKey,
            modifier: LogicalKeyboardKey.metaLeft,
            lineNumber: 0,
          ),
        );
        expect(
          gesture.onMouseUp(
            _leftClick(
              options: _macAltKey,
              modifier: LogicalKeyboardKey.metaLeft,
              lineNumber: 0,
            ),
          ),
          isNull,
        );
      },
    );

    test('releasing the trigger before mouse up does not clear the captured '
        'mousedown trigger (:199, :206; onKeyUp only fires onCancel)', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      gesture.onMouseDown(
        _leftClick(
          options: _macAltKey,
          modifier: LogicalKeyboardKey.metaLeft,
          lineNumber: 1,
        ),
      );
      final bool cancel = gesture.onKeyUp(
        _keyDown(
          options: _macAltKey,
          key: LogicalKeyboardKey.metaLeft,
          pressed: const <LogicalKeyboardKey>{},
        ),
      );
      expect(cancel, isTrue);
      expect(
        gesture.onMouseUp(_leftClick(options: _macAltKey, lineNumber: 1)),
        isNotNull,
        reason: '_onEditorMouseUp checks _hasTriggerKeyOnMouseDown only',
      );
    });

    test('a later mousedown overwrites the captured trigger', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      gesture.onMouseDown(
        _leftClick(
          options: _macAltKey,
          modifier: LogicalKeyboardKey.metaLeft,
          lineNumber: 1,
        ),
      );
      gesture.onMouseDown(_leftClick(options: _macAltKey, lineNumber: 1));
      expect(gesture.hasTriggerKeyOnMouseDown, isFalse);
      expect(
        gesture.onMouseUp(
          _leftClick(
            options: _macAltKey,
            modifier: LogicalKeyboardKey.metaLeft,
            lineNumber: 1,
          ),
        ),
        isNull,
      );
    });
  });

  group('mouseMiddleClickAction at mouse up (clickLinkGesture.ts:206)', () {
    test('openLink executes a middle click without any trigger modifier', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKeyOpenLink,
      );
      gesture.onMouseDown(_middleClick(options: _macAltKeyOpenLink));
      expect(gesture.hasTriggerKeyOnMouseDown, isFalse);
      expect(
        gesture.onMouseUp(_middleClick(options: _macAltKeyOpenLink)),
        isNotNull,
      );
    });

    test('openLink middle click still requires the same line', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKeyOpenLink,
      );
      gesture.onMouseDown(_middleClick(options: _macAltKeyOpenLink));
      expect(
        gesture.onMouseUp(
          _middleClick(options: _macAltKeyOpenLink, lineNumber: 2),
        ),
        isNull,
      );
    });

    test('ctrlLeftClick redirect makes a middle click execute through the '
        'captured trigger', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKeyCtrlLeftClick,
      );
      final ClickLinkMouseEvent down = _middleClick(
        options: _macAltKeyCtrlLeftClick,
      );
      expect(down.hasTriggerModifier, isTrue, reason: 'redirect :42-47');
      gesture.onMouseDown(down);
      expect(gesture.hasTriggerKeyOnMouseDown, isTrue);
      final ClickLinkMouseEvent? executed = gesture.onMouseUp(
        _middleClick(options: _macAltKeyCtrlLeftClick),
      );
      expect(executed, isNotNull);
      expect(executed!.isLeftClick, isTrue);
      expect(executed.hasTriggerModifier, isTrue);
    });

    test('default middle click never executes on its own', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      gesture.onMouseDown(_middleClick(options: _macAltKey));
      expect(gesture.onMouseUp(_middleClick(options: _macAltKey)), isNull);
    });

    test('default middle click still executes when the trigger was held at '
        'mousedown (_hasTriggerKeyOnMouseDown)', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      gesture.onMouseDown(
        _middleClick(
          options: _macAltKey,
          modifier: LogicalKeyboardKey.metaLeft,
        ),
      );
      expect(
        gesture.onMouseUp(
          _middleClick(
            options: _macAltKey,
            modifier: LogicalKeyboardKey.metaLeft,
          ),
        ),
        isNotNull,
      );
    });

    test('a left click with openLink does not execute without the trigger', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKeyOpenLink,
      );
      gesture.onMouseDown(_leftClick(options: _macAltKeyOpenLink));
      expect(
        gesture.onMouseUp(_leftClick(options: _macAltKeyOpenLink)),
        isNull,
      );
    });
  });

  group('_onEditorKeyDown (clickLinkGesture.ts:211-223)', () {
    test('fires onMouseMoveOrRelevantKeyDown when the trigger key goes down '
        'with a last mouse move event', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      final ClickLinkMouseEvent lastMove = _leftClick(options: _macAltKey);
      gesture.onMouseMove(lastMove);
      final ClickLinkKeyDownOutcome outcome = gesture.onKeyDown(
        _keyDown(
          options: _macAltKey,
          key: LogicalKeyboardKey.metaLeft,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.metaLeft},
        ),
      );
      expect(outcome.firesMouseMoveOrRelevantKeyDown, isTrue);
      expect(outcome.lastMouseMoveEvent, same(lastMove));
      expect(outcome.keyboardEvent!.keyCodeIsTriggerKey, isTrue);
      expect(outcome.keyboardEvent!.hasTriggerModifier, isTrue);
      expect(outcome.cancel, isFalse);
    });

    test('does not fire when there is no last mouse move event', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      final ClickLinkKeyDownOutcome outcome = gesture.onKeyDown(
        _keyDown(
          options: _macAltKey,
          key: LogicalKeyboardKey.metaLeft,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.metaLeft},
        ),
      );
      expect(outcome.firesMouseMoveOrRelevantKeyDown, isFalse);
      expect(outcome.cancel, isTrue, reason: 'else if hasTriggerModifier');
    });

    test('side-by-side key with the trigger modifier fires the move event', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      final ClickLinkMouseEvent lastMove = _leftClick(options: _macAltKey);
      gesture.onMouseMove(lastMove);
      final ClickLinkKeyDownOutcome outcome = gesture.onKeyDown(
        _keyDown(
          options: _macAltKey,
          key: LogicalKeyboardKey.altLeft,
          pressed: <LogicalKeyboardKey>{
            LogicalKeyboardKey.metaLeft,
            LogicalKeyboardKey.altLeft,
          },
        ),
      );
      expect(outcome.firesMouseMoveOrRelevantKeyDown, isTrue);
      expect(outcome.keyboardEvent!.keyCodeIsSideBySideKey, isTrue);
      expect(outcome.keyboardEvent!.keyCodeIsTriggerKey, isFalse);
      expect(outcome.keyboardEvent!.hasTriggerModifier, isTrue);
    });

    test('side-by-side key without the trigger modifier cancels instead of '
        'firing (:216)', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      gesture.onMouseMove(_leftClick(options: _macAltKey));
      final ClickLinkKeyDownOutcome outcome = gesture.onKeyDown(
        _keyDown(
          options: _macAltKey,
          key: LogicalKeyboardKey.altLeft,
          pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.altLeft},
        ),
      );
      expect(outcome.firesMouseMoveOrRelevantKeyDown, isFalse);
      expect(outcome.cancel, isFalse, reason: 'hasTriggerModifier is false');
    });

    test('another key held with the trigger modifier cancels (:220-222)', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      gesture.onMouseMove(_leftClick(options: _macAltKey));
      final ClickLinkKeyDownOutcome outcome = gesture.onKeyDown(
        _keyDown(
          options: _macAltKey,
          key: LogicalKeyboardKey.keyA,
          pressed: <LogicalKeyboardKey>{
            LogicalKeyboardKey.metaLeft,
            LogicalKeyboardKey.keyA,
          },
        ),
      );
      expect(outcome.firesMouseMoveOrRelevantKeyDown, isFalse);
      expect(outcome.cancel, isTrue);
    });

    test(
      'a plain key without the trigger modifier neither fires nor cancels',
      () {
        final ClickLinkGestureState gesture = ClickLinkGestureState(
          options: _macAltKey,
        );
        gesture.onMouseMove(_leftClick(options: _macAltKey));
        final ClickLinkKeyDownOutcome outcome = gesture.onKeyDown(
          _keyDown(
            options: _macAltKey,
            key: LogicalKeyboardKey.keyA,
            pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.keyA},
          ),
        );
        expect(outcome.firesMouseMoveOrRelevantKeyDown, isFalse);
        expect(outcome.cancel, isFalse);
      },
    );

    test('the cancellation reads the event modifier flag, not the key', () {
      // `ClickLinkKeyboardEvent.hasTriggerModifier` is
      // `hasModifier(source, opts.triggerModifier)` — Ctrl is not Meta on
      // macOS for altKey (`clickLinkGesture.ts:65,103-106`).
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      gesture.onMouseMove(_leftClick(options: _macAltKey));
      final ClickLinkKeyDownOutcome outcome = gesture.onKeyDown(
        _keyDown(
          options: _macAltKey,
          key: LogicalKeyboardKey.keyA,
          pressed: <LogicalKeyboardKey>{
            LogicalKeyboardKey.controlLeft,
            LogicalKeyboardKey.keyA,
          },
        ),
      );
      expect(outcome.cancel, isFalse);
    });
  });

  group('_onEditorKeyUp and _resetHandler (clickLinkGesture.ts:225-235)', () {
    test('trigger key up cancels; other keys do not', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      expect(
        gesture.onKeyUp(
          _keyDown(
            options: _macAltKey,
            key: LogicalKeyboardKey.metaLeft,
            pressed: const <LogicalKeyboardKey>{},
          ),
        ),
        isTrue,
      );
      expect(
        gesture.onKeyUp(
          _keyDown(
            options: _macAltKey,
            key: LogicalKeyboardKey.altLeft,
            pressed: const <LogicalKeyboardKey>{},
          ),
        ),
        isFalse,
      );
    });

    test('reset clears the last mouse move and mousedown trigger but keeps '
        'the mousedown line number', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      final ClickLinkMouseEvent move = _leftClick(options: _macAltKey);
      gesture.onMouseMove(move);
      gesture.onMouseDown(
        _leftClick(
          options: _macAltKey,
          modifier: LogicalKeyboardKey.metaLeft,
          lineNumber: 4,
        ),
      );
      gesture.reset();
      expect(gesture.lastMouseMoveEvent, isNull);
      expect(gesture.hasTriggerKeyOnMouseDown, isFalse);
      expect(
        gesture.lineNumberOnMouseDown,
        4,
        reason: '_resetHandler (:231-235) does not clear the line number',
      );
      expect(
        gesture
            .onKeyDown(
              _keyDown(
                options: _macAltKey,
                key: LogicalKeyboardKey.metaLeft,
                pressed: <LogicalKeyboardKey>{LogicalKeyboardKey.metaLeft},
              ),
            )
            .cancel,
        isTrue,
        reason:
            'no last mouse move -> fire branch is skipped; still '
            'hasTriggerModifier, so the cancel branch fires',
      );
    });

    test('after reset a trigger-moved mouse up does not execute', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      gesture.onMouseDown(
        _leftClick(
          options: _macAltKey,
          modifier: LogicalKeyboardKey.metaLeft,
          lineNumber: 1,
        ),
      );
      gesture.reset();
      expect(
        gesture.onMouseUp(
          _leftClick(
            options: _macAltKey,
            modifier: LogicalKeyboardKey.metaLeft,
            lineNumber: 1,
          ),
        ),
        isNull,
      );
    });
  });

  group('configuration change (clickLinkGesture.ts:152-164)', () {
    test('setting equal options keeps the state and does not cancel', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      gesture.onMouseDown(
        _leftClick(
          options: _macAltKey,
          modifier: LogicalKeyboardKey.metaLeft,
          lineNumber: 1,
        ),
      );
      expect(gesture.setOptions(_macAltKey), isFalse);
      expect(gesture.hasTriggerKeyOnMouseDown, isTrue);
      expect(gesture.lineNumberOnMouseDown, 1);
    });

    test('changing mouseMiddleClickAction resets every field and cancels', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      gesture.onMouseMove(_leftClick(options: _macAltKey));
      gesture.onMouseDown(
        _leftClick(
          options: _macAltKey,
          modifier: LogicalKeyboardKey.metaLeft,
          lineNumber: 1,
        ),
      );
      expect(gesture.setOptions(_macAltKeyOpenLink), isTrue);
      expect(gesture.lastMouseMoveEvent, isNull);
      expect(gesture.hasTriggerKeyOnMouseDown, isFalse);
      expect(gesture.lineNumberOnMouseDown, 0);
      expect(gesture.options.mouseMiddleClickAction, 'openLink');
    });

    test('changing multiCursorModifier resets the state', () {
      final ClickLinkGestureState gesture = ClickLinkGestureState(
        options: _macAltKey,
      );
      final ClickLinkOptions nonMacAltKey = createClickLinkOptions(
        isMacintosh: false,
        multiCursorModifier: 'altKey',
      );
      gesture.onMouseDown(
        _leftClick(
          options: _macAltKey,
          modifier: LogicalKeyboardKey.metaLeft,
          lineNumber: 1,
        ),
      );
      expect(gesture.setOptions(nonMacAltKey), isTrue);
      expect(gesture.hasTriggerKeyOnMouseDown, isFalse);
      expect(gesture.lineNumberOnMouseDown, 0);
    });
  });

  group('option value enum (editorOptions.ts:6645-6649,1432-1434)', () {
    test('mouseMiddleClickAction accepts the three upstream values', () {
      expect(
        MonacoEditorOptions(mouseMiddleClickAction: 'default')
            .mouseMiddleClickAction,
        MonacoMouseMiddleClickAction.defaultAction,
      );
      expect(
        MonacoEditorOptions(mouseMiddleClickAction: 'openLink')
            .mouseMiddleClickAction,
        MonacoMouseMiddleClickAction.openLink,
      );
      expect(
        MonacoEditorOptions(mouseMiddleClickAction: 'ctrlLeftClick')
            .mouseMiddleClickAction,
        MonacoMouseMiddleClickAction.ctrlLeftClick,
      );
    });

    test('unknown values fall back to default like stringSet', () {
      for (final Object? value in <Object?>[
        'paste',
        'OPENLINK',
        '',
        null,
        42,
        true,
      ]) {
        expect(
          MonacoEditorOptions(mouseMiddleClickAction: value)
              .mouseMiddleClickAction,
          MonacoMouseMiddleClickAction.defaultAction,
          reason: '$value',
        );
      }
    });

    test('default is default and optionValue exposes the upstream string', () {
      expect(
        MonacoEditorOptions.defaults.mouseMiddleClickAction,
        MonacoMouseMiddleClickAction.defaultAction,
      );
      expect(
        MonacoEditorOptions.defaults.optionValue('mouseMiddleClickAction'),
        'default',
      );
      expect(
        MonacoEditorOptions(mouseMiddleClickAction: 'openLink')
            .optionValue('mouseMiddleClickAction'),
        'openLink',
      );
      expect(
        MonacoEditorOptions(mouseMiddleClickAction: 'ctrlLeftClick')
            .optionValue('mouseMiddleClickAction'),
        'ctrlLeftClick',
      );
    });

    test(
      'copyWith and equality treat mouseMiddleClickAction as typed state',
      () {
        final MonacoEditorOptions base = MonacoEditorOptions();
        final MonacoEditorOptions open = base.copyWith(
          mouseMiddleClickAction: 'openLink',
        );
        expect(
          open.mouseMiddleClickAction,
          MonacoMouseMiddleClickAction.openLink,
        );
        expect(open == base, isFalse);
        expect(
          open == base.copyWith(mouseMiddleClickAction: 'openLink'),
          isTrue,
        );
        expect(
          base.copyWith().mouseMiddleClickAction,
          MonacoMouseMiddleClickAction.defaultAction,
        );
      },
    );
  });
}
