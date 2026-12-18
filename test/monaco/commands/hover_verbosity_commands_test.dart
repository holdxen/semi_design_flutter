// Command-layer expectations for the hover verbosity actions and the
// definition preview hover action.
//
// Upstream sources (used as the expectation, never the port):
//  * `src/vs/editor/contrib/hover/browser/hoverActionIds.ts`:
//      INCREASE_HOVER_VERBOSITY_ACTION_ID = 'editor.action.increaseHoverVerbosityLevel'
//      DECREASE_HOVER_VERBOSITY_ACTION_ID = 'editor.action.decreaseHoverVerbosityLevel'
//      SHOW_DEFINITION_PREVIEW_HOVER_ACTION_ID = 'editor.action.showDefinitionPreviewHover'
//      INCREASE/DECREASE_HOVER_VERBOSITY_ACTION_LABEL =
//        "Increase/Decrease Hover Verbosity Level";
//  * `src/vs/editor/contrib/hover/browser/hoverActions.ts`:
//      IncreaseHoverVerbosityLevel / DecreaseHoverVerbosityLevel —
//        `precondition: EditorContextKeys.hoverVisible`, alias
//        'Increase/Decrease Hover Verbosity Level', **no `kbOpts`** (the
//        actions are only reachable from the hover's own buttons);
//      ShowDefinitionPreviewHoverAction — label "Show Definition Preview
//        Hover", `precondition: undefined`, no `kbOpts`;
//  * `src/vs/editor/common/editorContextKeys.ts`:
//      `hoverVisible = new RawContextKey<boolean>('editorHoverVisible', false, ...)`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';

ContextKeyService _context(Map<String, Object?> extra) =>
    ContextKeyService(<String, Object?>{
      'editorTextFocus': true,
      'textInputFocus': true,
      'editorFocus': true,
      'editorReadonly': false,
      'editorReadOnly': false,
      'writable': true,
      ...extra,
    });

void main() {
  group('hover verbosity command ids', () {
    test('match hoverActionIds.ts', () {
      expect(
        MonacoViewCommands.increaseHoverVerbosity,
        'editor.action.increaseHoverVerbosityLevel',
      );
      expect(
        MonacoViewCommands.decreaseHoverVerbosity,
        'editor.action.decreaseHoverVerbosityLevel',
      );
      expect(
        MonacoViewCommands.showDefinitionPreviewHover,
        'editor.action.showDefinitionPreviewHover',
      );
    });

    test(
      'are registered by the mounted widget (in MonacoViewCommands.allIds)',
      () {
        expect(
          MonacoViewCommands.allIds,
          containsAll(<String>[
            MonacoViewCommands.increaseHoverVerbosity,
            MonacoViewCommands.decreaseHoverVerbosity,
            MonacoViewCommands.showDefinitionPreviewHover,
          ]),
        );
      },
    );
  });

  group('hover verbosity command metadata', () {
    test('carries the upstream labels as aliases', () {
      final MonacoCommandMetadata increase = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.increaseHoverVerbosity)!;
      final MonacoCommandMetadata decrease = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.decreaseHoverVerbosity)!;
      // `hoverActionIds.ts` INCREASE/DECREASE_HOVER_VERBOSITY_ACTION_LABEL.
      expect(increase.aliases, contains('Increase Hover Verbosity Level'));
      expect(decrease.aliases, contains('Decrease Hover Verbosity Level'));
      // `labelForHoverVerbosityAction` (the hover buttons' managed hover).
      expect(increase.aliases, contains('Increase Hover Verbosity'));
      expect(decrease.aliases, contains('Decrease Hover Verbosity'));
    });

    test('showDefinitionPreviewHover keeps the upstream label', () {
      final MonacoCommandMetadata preview = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.showDefinitionPreviewHover)!;
      expect(preview.aliases, contains('Show Definition Preview Hover'));
    });

    test('verbosity actions are gated on the hoverVisible precondition', () {
      final MonacoCommandMetadata increase = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.increaseHoverVerbosity)!;
      final MonacoCommandMetadata decrease = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.decreaseHoverVerbosity)!;
      // `precondition: EditorContextKeys.hoverVisible`.
      expect(increase.when, 'hoverVisible');
      expect(decrease.when, 'hoverVisible');
      expect(
        increase.isAvailable(
          _context(<String, Object?>{'hoverVisible': false}),
        ),
        isFalse,
      );
      expect(
        decrease.isAvailable(
          _context(<String, Object?>{'hoverVisible': false}),
        ),
        isFalse,
      );
      expect(
        increase.isAvailable(_context(<String, Object?>{'hoverVisible': true})),
        isTrue,
      );
      expect(
        decrease.isAvailable(_context(<String, Object?>{'hoverVisible': true})),
        isTrue,
      );
    });

    test(
      'accessible-view actions are plain Action ids without preconditions',
      () {
        final MonacoCommandMetadata increase = MonacoCommandCatalog.builtIn
            .metadataFor(
              MonacoViewCommands.increaseHoverVerbosityFromAccessibleView,
            )!;
        final MonacoCommandMetadata decrease = MonacoCommandCatalog.builtIn
            .metadataFor(
              MonacoViewCommands.decreaseHoverVerbosityFromAccessibleView,
            )!;
        // `hoverAccessibleViews.ts` `HoverAccessibleViewProvider._getActionFor`
        // builds `new Action(accessibleActionId, label, codicon, enabled, run)`
        // inside the accessible view: no `precondition` (unlike the editor
        // `hoverVisible` actions) and no keybinding.
        expect(increase.when, isNull);
        expect(decrease.when, isNull);
        expect(
          increase.isAvailable(_context(const <String, Object?>{})),
          isTrue,
        );
        expect(
          decrease.isAvailable(
            _context(<String, Object?>{'hoverVisible': false}),
          ),
          isTrue,
        );
        // `labelForHoverVerbosityAction` reuses the editor actions' labels.
        expect(increase.aliases, contains('Increase Hover Verbosity Level'));
        expect(decrease.aliases, contains('Decrease Hover Verbosity Level'));
      },
    );

    test(
      'showDefinitionPreviewHover has no precondition (upstream undefined)',
      () {
        final MonacoCommandMetadata preview = MonacoCommandCatalog.builtIn
            .metadataFor(MonacoViewCommands.showDefinitionPreviewHover)!;
        expect(preview.when, isNull);
        expect(
          preview.isAvailable(_context(const <String, Object?>{})),
          isTrue,
        );
        expect(
          preview.isAvailable(
            _context(<String, Object?>{'hoverVisible': false}),
          ),
          isTrue,
        );
      },
    );
  });

  group('hover verbosity default keybindings', () {
    // `hoverActions.ts`: neither verbosity action nor ShowDefinitionPreviewHover
    // passes `kbOpts`, so the port must not invent a keybinding for them.
    for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
      for (final String id in <String>[
        'editor.action.increaseHoverVerbosityLevel',
        'editor.action.decreaseHoverVerbosityLevel',
        'editor.action.showDefinitionPreviewHover',
      ]) {
        test('$id has no default keybinding on ${os.name}', () {
          expect(
            defaultMonacoKeybindings(os: os)
                .where((KeybindingRule rule) => rule.commandId == id),
            isEmpty,
          );
          expect(monacoCommandKeybindingLabel(id, os: os), isNull);
        });
      }
    }
  });
}
