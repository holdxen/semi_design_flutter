// Pure model of the `QuickAccessController` rules behind the MON-F-45
// residuals, derived from VS Code:
//
//  * `src/vs/platform/quickinput/browser/quickAccess.ts`:
//    - `doShowOrPick` (`:56-146`): same-provider early return (only rewrite
//      `picker.value` when the value is "more specific than the prefix" and
//      not `preserveValue`), cross-provider remainder rewrite, then
//      `defaultFilterValue` (`DefaultQuickAccessFilterValue.LAST` ->
//      `lastAcceptedPickerValues.get(descriptor)`), and `adjustValueSelection`.
//    - `registerPickerListeners` (`:195-238`): `picker.onDidAccept` records
//      `lastAcceptedPickerValues.set(descriptor, picker.value)` for every
//      quick-access provider accept, before the accepted item's own handler.
//  * `src/vs/platform/quickinput/browser/pickerQuickAccess.ts:339-362`:
//    `picker.hide()` runs before `item.accept()`, and `QuickInputController.
//    hide` (`quickInputController.ts:911-951`) fires `onDidHide` synchronously
//    (`quickInput.ts:366-378`), clearing `visibleQuickAccess`. An accepted
//    row's handler therefore sees no visible picker: `show('>')` from the
//    accepted `editor.action.quickCommand` row creates a *fresh* picker.
//  * `src/vs/platform/quickinput/browser/commandsQuickAccess.ts:303-307`:
//    only `toCommandPick.accept` pushes into `CommandsHistory`; an
//    `IQuickInputService.pick` row (unicode exclude options) never reaches it.
//  * `src/vs/workbench/contrib/quickaccess/browser/commandsQuickAccess.ts:
//    102-115`: `suggestedCommandIds` is populated only when
//    `experimental.suggestCommands` is true and the product list is non-empty;
//    the setting defaults to false (`workbench.contribution.ts:549-554`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/quick_access.dart';

void main() {
  group('resolveQuickAccessShow (QuickAccessController.doShowOrPick)', () {
    test('same-provider bare show keeps the typed value (command palette)', () {
      // `show('>')` while the command picker is visible: the value equals the
      // provider prefix, so upstream leaves `picker.value` as typed.
      final QuickAccessShowResolution plan = resolveQuickAccessShow(
        provider: '>',
        visibleProvider: '>',
        visibleValue: '撤销',
        requestedValue: null,
        defaultFilterValue: QuickAccessDefaultFilterValue.last,
        lastAcceptedValue: '重做',
      );
      expect(plan.reusesVisiblePicker, isTrue);
      expect(plan.value, '撤销');
      expect(plan.selectionStart, 0);
      expect(plan.selectionEnd, 2);
    });

    test('same-provider bare show keeps the typed goto line/offset/help value', () {
      // Goto line `show(':')` while the `:` picker is visible, goto offset
      // `show('::')` while the `::` picker is visible, and help `show('')`
      // while the default-prefix picker is visible.
      final QuickAccessShowResolution gotoLine = resolveQuickAccessShow(
        provider: ':',
        visibleProvider: ':',
        visibleValue: '42',
      );
      expect(gotoLine.reusesVisiblePicker, isTrue);
      expect(gotoLine.value, '42');

      final QuickAccessShowResolution gotoOffset = resolveQuickAccessShow(
        provider: '::',
        visibleProvider: '::',
        visibleValue: '::8',
      );
      expect(gotoOffset.reusesVisiblePicker, isTrue);
      expect(gotoOffset.value, '::8');

      final QuickAccessShowResolution help = resolveQuickAccessShow(
        provider: '?',
        visibleProvider: '?',
        visibleValue: '转到行',
        defaultFilterValue: QuickAccessDefaultFilterValue.last,
        lastAcceptedValue: '快速帮助',
      );
      expect(help.reusesVisiblePicker, isTrue);
      expect(help.value, '转到行');
    });

    test('same-provider show with a more specific value rewrites the picker', () {
      // Upstream: `if (value !== descriptor.prefix && !options?.preserveValue)
      // { visibleQuickAccess.picker.value = value; }`.
      final QuickAccessShowResolution plan = resolveQuickAccessShow(
        provider: '>',
        visibleProvider: '>',
        visibleValue: '撤销',
        requestedValue: '重做',
      );
      expect(plan.reusesVisiblePicker, isTrue);
      expect(plan.value, '重做');
      expect(plan.selectionStart, 0);
      expect(plan.selectionEnd, 2);
    });

    test('same-provider preserveValue show never rewrites the value', () {
      final QuickAccessShowResolution plan = resolveQuickAccessShow(
        provider: '>',
        visibleProvider: '>',
        visibleValue: '撤销',
        requestedValue: '重做',
        preserveValue: true,
      );
      expect(plan.reusesVisiblePicker, isTrue);
      expect(plan.value, '撤销');
      // `adjustValueSelection({preserveValue: true})`: cursor at the end.
      expect(plan.selectionStart, 2);
      expect(plan.selectionEnd, 2);
    });

    test(
      'accepting the quickCommand row sees no visible picker: fresh `>` without preserveInput',
      () {
        // `picker.hide()` before `item.accept()` clears `visibleQuickAccess`
        // synchronously. The accepted row pushed itself into
        // `lastAcceptedPickerValues`, but `workbench.commandPalette.
        // preserveInput` is false, so the fresh picker is `>` alone: the typed
        // filter is NOT kept by the early return.
        final QuickAccessShowResolution plan = resolveQuickAccessShow(
          provider: '>',
          visibleProvider: null,
          visibleValue: '显示并运行命令',
          requestedValue: null,
          defaultFilterValue: QuickAccessDefaultFilterValue.preserve,
          lastAcceptedValue: '显示并运行命令',
        );
        expect(plan.reusesVisiblePicker, isFalse);
        expect(plan.value, '');
        expect(plan.selectionStart, 0);
        expect(plan.selectionEnd, 0);
      },
    );

    test(
      'accepting the quickCommand row with preserveInput restores the accepted filter via LAST',
      () {
        // `registerPickerListeners` recorded the accepting picker's filter
        // (`显示并运行命令`) before `item.accept()`; the fresh picker's
        // `defaultFilterValue = LAST` restores it — the same visible filter,
        // but through a re-created picker/list, not the early return.
        final QuickAccessShowResolution plan = resolveQuickAccessShow(
          provider: '>',
          visibleProvider: null,
          visibleValue: '显示并运行命令',
          requestedValue: null,
          defaultFilterValue: QuickAccessDefaultFilterValue.last,
          lastAcceptedValue: '显示并运行命令',
        );
        expect(plan.reusesVisiblePicker, isFalse);
        expect(plan.value, '显示并运行命令');
        expect(plan.selectionStart, 0);
        expect(plan.selectionEnd, 7);
      },
    );

    test('LAST without a recorded accept leaves the bare prefix', () {
      final QuickAccessShowResolution plan = resolveQuickAccessShow(
        provider: '>',
        visibleProvider: null,
        requestedValue: null,
        defaultFilterValue: QuickAccessDefaultFilterValue.last,
      );
      expect(plan.value, '');
    });

    test('cross-provider rewrite beats the LAST default value', () {
      // Raw upstream: visible goto line `:42` -> `show('>')` writes `>42`;
      // the rewrite happens before the `defaultFilterValue` branch, so the
      // remembered `撤销` is not restored.
      final QuickAccessShowResolution plan = resolveQuickAccessShow(
        provider: '>',
        visibleProvider: ':',
        visibleValue: '42',
        carriedValue: '42',
        requestedValue: null,
        defaultFilterValue: QuickAccessDefaultFilterValue.last,
        lastAcceptedValue: '撤销',
      );
      expect(plan.reusesVisiblePicker, isFalse);
      expect(plan.value, '42');
    });

    test('cross-provider carry reaches goto line and goto offset', () {
      final QuickAccessShowResolution gotoLine = resolveQuickAccessShow(
        provider: ':',
        visibleProvider: '>',
        visibleValue: '42',
        carriedValue: '42',
        requestedValue: null,
      );
      expect(gotoLine.reusesVisiblePicker, isFalse);
      expect(gotoLine.value, '42');

      // The offset overlay's text keeps the `::` prefix (`::42`).
      final QuickAccessShowResolution gotoOffset = resolveQuickAccessShow(
        provider: '::',
        visibleProvider: '>',
        visibleValue: '42',
        carriedValue: '::42',
        requestedValue: null,
      );
      expect(gotoOffset.reusesVisiblePicker, isFalse);
      expect(gotoOffset.value, '::42');
    });

    test(
      'visible other provider with no remainder falls back to LAST',
      () {
        // `newValueCandidateWithoutPrefix` is empty (value is only the old
        // prefix), so the `defaultFilterValue = LAST` branch runs.
        final QuickAccessShowResolution plan = resolveQuickAccessShow(
          provider: '>',
          visibleProvider: ':',
          visibleValue: '',
          carriedValue: null,
          requestedValue: null,
          defaultFilterValue: QuickAccessDefaultFilterValue.last,
          lastAcceptedValue: '撤销',
        );
        expect(plan.reusesVisiblePicker, isFalse);
        expect(plan.value, '撤销');
      },
    );

    test('preserveValue skips both the carry and the LAST restore', () {
      // Help rows and typed prefix switches call `show(prefix, { preserveValue:
      // true })`: the value passed is taken as is (the bare port filter).
      final QuickAccessShowResolution plan = resolveQuickAccessShow(
        provider: '>',
        visibleProvider: ':',
        visibleValue: '42',
        carriedValue: '42',
        requestedValue: null,
        preserveValue: true,
        defaultFilterValue: QuickAccessDefaultFilterValue.last,
        lastAcceptedValue: '撤销',
      );
      expect(plan.reusesVisiblePicker, isFalse);
      expect(plan.value, '');
    });

    test('fresh show without carry or LAST keeps the requested value', () {
      final QuickAccessShowResolution plan = resolveQuickAccessShow(
        provider: ':',
        visibleProvider: null,
        requestedValue: '42',
      );
      expect(plan.reusesVisiblePicker, isFalse);
      expect(plan.value, '42');
      expect(plan.selectionStart, 0);
      expect(plan.selectionEnd, 2);
    });

    test('fresh preserveValue with an explicit value puts the cursor at the end', () {
      final QuickAccessShowResolution plan = resolveQuickAccessShow(
        provider: '@',
        visibleProvider: null,
        requestedValue: 'line',
        preserveValue: true,
      );
      expect(plan.reusesVisiblePicker, isFalse);
      expect(plan.value, 'line');
      expect(plan.selectionStart, 4);
      expect(plan.selectionEnd, 4);
    });
  });

  group('QuickAccessMemory (lastAcceptedPickerValues)', () {
    test('remembers one filter per provider and overwrites on re-accept', () {
      final QuickAccessMemory memory = QuickAccessMemory();
      expect(memory['>'], isNull);
      memory.recordAccepted('>', '撤销');
      memory.recordAccepted('?', '转到行');
      memory.recordAccepted(':', '42');
      memory.recordAccepted('::', '8');
      memory.recordAccepted('@', 'line');
      expect(memory['>'], '撤销');
      expect(memory['?'], '转到行');
      expect(memory[':'], '42');
      expect(memory['::'], '8');
      expect(memory['@'], 'line');

      // The map is keyed per provider descriptor: accepting again replaces
      // only that provider's remembered value.
      memory.recordAccepted('>', '重做');
      expect(memory['>'], '重做');
      expect(memory['?'], '转到行');
    });

    test('an accepted empty filter is remembered as an empty string', () {
      final QuickAccessMemory memory = QuickAccessMemory()
        ..recordAccepted('>', '');
      expect(memory['>'], '');
      expect(memory['>'], isNotNull);
    });

    test('values is a read-only view and clear forgets every provider', () {
      final QuickAccessMemory memory = QuickAccessMemory()
        ..recordAccepted('>', '撤销')
        ..recordAccepted('?', '转到行');
      expect(memory.values, <String, String>{'>': '撤销', '?': '转到行'});
      expect(
        () => memory.values['>'] = 'changed',
        throwsUnsupportedError,
      );
      memory.clear();
      expect(memory.values, isEmpty);
      expect(memory['>'], isNull);
      expect(memory['?'], isNull);
    });

    test('shared is one workbench-wide instance; a fresh instance is isolated', () {
      // Upstream `lastAcceptedPickerValues` is a field of the workbench-wide
      // `IQuickAccessController` service: every editor sees the same map.
      expect(identical(QuickAccessMemory.shared, QuickAccessMemory.shared), isTrue);
      final QuickAccessMemory isolated = QuickAccessMemory();
      QuickAccessMemory.shared.recordAccepted('>', '共享');
      isolated.recordAccepted('>', '独立');
      expect(QuickAccessMemory.shared['>'], '共享');
      expect(isolated['>'], '独立');
      QuickAccessMemory.shared.clear();
      expect(QuickAccessMemory.shared['>'], isNull);
      expect(isolated['>'], '独立');
    });
  });

  group('quickAccessAcceptPushesCommandHistory', () {
    test('command-provider rows push, IQuickInputService.pick rows do not', () {
      // Upstream `toCommandPick.accept` pushes `commandPick.commandId` into
      // `CommandsHistory`; IQuickInputService.pick rows never reach it.
      expect(
        quickAccessAcceptPushesCommandHistory(commandProviderRow: true),
        isTrue,
      );
      expect(
        quickAccessAcceptPushesCommandHistory(commandProviderRow: false),
        isFalse,
      );
    });
  });

  group('resolveSuggestedCommandIds (updateOptions suggestCommands gate)', () {
    const Set<String> ids = <String>{'undo'};

    test('empty or absent product ids never produce a suggested set', () {
      expect(resolveSuggestedCommandIds(productIds: null), isNull);
      expect(
        resolveSuggestedCommandIds(
          productIds: <String>{},
          widgetGate: true,
          configuredGate: true,
        ),
        isNull,
      );
    });

    test('an absent gate disables the group even when the product list is given', () {
      // Upstream `suggestCommands` defaults to false: supplying
      // `productService.commandPaletteSuggestedCommandIds` alone does not
      // enable the "commonly used" group (the port's previous opt-in
      // deviation).
      expect(resolveSuggestedCommandIds(productIds: ids), isNull);
    });

    test('the configured gate enables the group only when true', () {
      expect(
        resolveSuggestedCommandIds(productIds: ids, configuredGate: true),
        ids,
      );
      expect(
        resolveSuggestedCommandIds(productIds: ids, configuredGate: false),
        isNull,
      );
    });

    test('the widget override wins over the configured gate', () {
      expect(
        resolveSuggestedCommandIds(
          productIds: ids,
          widgetGate: true,
          configuredGate: false,
        ),
        ids,
      );
      expect(
        resolveSuggestedCommandIds(
          productIds: ids,
          widgetGate: false,
          configuredGate: true,
        ),
        isNull,
      );
    });
  });
}
