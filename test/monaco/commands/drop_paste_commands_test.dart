// `contrib/dropOrPasteInto` command family: ids, catalog metadata, the
// post-edit chooser context keys and the default keybindings.
//
// Upstream reference (VS Code `bfbf12b35b9`):
//   * `src/vs/editor/contrib/dropOrPasteInto/browser/copyPasteContribution.ts`:
//       - `editor.action.pasteAs` (PasteAsAction, label "Paste As…",
//         precondition `writable`, args `{kind}` / `{preferences}`);
//       - `editor.action.pasteAsText` (label "Paste as Text", `writable`);
//       - `editor.changePasteType` (precondition `pasteWidgetVisible`,
//         CtrlCmd+Period, EditorContrib weight);
//       - `editor.hidePasteWidget` (precondition `pasteWidgetVisible`, Escape);
//   * `src/vs/editor/contrib/dropOrPasteInto/browser/dropIntoEditorContribution.ts`:
//       - `editor.changeDropType` (precondition `dropWidgetVisible`,
//         CtrlCmd+Period);
//       - `editor.hideDropWidget` (precondition `dropWidgetVisible`, Escape).
//
// The port keeps the upstream preconditions verbatim as `when` expressions and
// maps `KeybindingWeight.EditorContrib` to 1200 (above the core Escape rules
// 1000/1001, below `leaveEditorMessage` 1300).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';

ContextKeyService _context({
  bool pasteWidgetVisible = false,
  bool dropWidgetVisible = false,
}) => ContextKeyService(<String, Object?>{
  'editorTextFocus': true,
  'textInputFocus': true,
  'editorFocus': true,
  'writable': true,
  'editorReadonly': false,
  'pasteWidgetVisible': pasteWidgetVisible,
  'dropWidgetVisible': dropWidgetVisible,
});

void main() {
  group('command ids', () {
    test('the six ids are the upstream spellings', () {
      expect(MonacoDropOrPasteCommands.pasteAs, 'editor.action.pasteAs');
      expect(
        MonacoDropOrPasteCommands.pasteAsText,
        'editor.action.pasteAsText',
      );
      expect(
        MonacoDropOrPasteCommands.changePasteType,
        'editor.changePasteType',
      );
      expect(
        MonacoDropOrPasteCommands.hidePasteWidget,
        'editor.hidePasteWidget',
      );
      expect(MonacoDropOrPasteCommands.changeDropType, 'editor.changeDropType');
      expect(MonacoDropOrPasteCommands.hideDropWidget, 'editor.hideDropWidget');
    });

    test('uiActionIds carries the whole family exactly once', () {
      expect(MonacoDropOrPasteCommands.uiActionIds, <String>[
        'editor.action.pasteAs',
        'editor.action.pasteAsText',
        'editor.changePasteType',
        'editor.hidePasteWidget',
        'editor.changeDropType',
        'editor.hideDropWidget',
      ]);
      for (final String id in MonacoDropOrPasteCommands.uiActionIds) {
        expect(MonacoQuickAccessCommands.uiActionIds, contains(id));
      }
      expect(
        MonacoQuickAccessCommands.uiActionIds
            .where((String id) => id == MonacoDropOrPasteCommands.pasteAs)
            .length,
        1,
      );
    });
  });

  group('catalog metadata', () {
    test('pasteAs and pasteAsText are writable edit actions', () {
      final MonacoCommandMetadata? pasteAs = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoDropOrPasteCommands.pasteAs);
      expect(pasteAs, isNotNull);
      expect(pasteAs!.title, '粘贴为…');
      expect(pasteAs.when, '!editorReadonly');
      expect(pasteAs.showInQuickAccess, isTrue);
      expect(pasteAs.aliases, contains('Paste As…'));
      final MonacoCommandMetadata? pasteAsText = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoDropOrPasteCommands.pasteAsText);
      expect(pasteAsText, isNotNull);
      expect(pasteAsText!.title, '粘贴为纯文本');
      expect(pasteAsText.when, '!editorReadonly');
    });

    test('the chooser commands carry the visible-widget preconditions', () {
      for (final (String id, String whenExpr) in <(String, String)>[
        (MonacoDropOrPasteCommands.changePasteType, 'pasteWidgetVisible'),
        (MonacoDropOrPasteCommands.changeDropType, 'dropWidgetVisible'),
        (MonacoDropOrPasteCommands.hidePasteWidget, 'pasteWidgetVisible'),
        (MonacoDropOrPasteCommands.hideDropWidget, 'dropWidgetVisible'),
      ]) {
        final MonacoCommandMetadata? descriptor = MonacoCommandCatalog.builtIn
            .metadataFor(id);
        expect(descriptor, isNotNull, reason: id);
        expect(descriptor!.when, whenExpr, reason: id);
        expect(
          descriptor.isAvailable(
            _context(pasteWidgetVisible: true, dropWidgetVisible: true),
          ),
          isTrue,
          reason: id,
        );
        expect(descriptor.isAvailable(_context()), isFalse, reason: id);
      }
    });

    test(
      'the hide commands are keyboard-only and stay out of quick access',
      () {
        for (final String id in <String>[
          MonacoDropOrPasteCommands.hidePasteWidget,
          MonacoDropOrPasteCommands.hideDropWidget,
        ]) {
          expect(
            MonacoCommandCatalog.builtIn.metadataFor(id)!.showInQuickAccess,
            isFalse,
            reason: id,
          );
        }
      },
    );

    test(
      'quick access lists the chooser commands only while it is visible',
      () {
        final List<MonacoCommandMetadata> visible =
            MonacoCommandCatalog.availableCommands(
              MonacoCommandCatalog.builtIn.descriptors,
              availableIds: MonacoQuickAccessCommands.uiActionIds.toSet(),
              context: _context(pasteWidgetVisible: true),
            );
        expect(
          visible.map((MonacoCommandMetadata d) => d.id),
          contains(MonacoDropOrPasteCommands.changePasteType),
        );
        expect(
          visible.map((MonacoCommandMetadata d) => d.id),
          isNot(contains(MonacoDropOrPasteCommands.hidePasteWidget)),
        );
        final List<MonacoCommandMetadata> hiddenByContext =
            MonacoCommandCatalog.availableCommands(
              MonacoCommandCatalog.builtIn.descriptors,
              availableIds: MonacoQuickAccessCommands.uiActionIds.toSet(),
              context: _context(),
            );
        expect(
          hiddenByContext.map((MonacoCommandMetadata d) => d.id),
          isNot(contains(MonacoDropOrPasteCommands.changePasteType)),
        );
      },
    );
  });

  group('keybindings', () {
    test('CtrlCmd+. opens the chooser while it is visible', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final bool mac = os == MonacoOperatingSystem.mac;
        final List<KeybindingRule> rules = defaultMonacoKeybindings(os: os);
        KeybindingRule ruleFor(String id) => rules.firstWhere(
          (KeybindingRule rule) => rule.commandId == id,
          orElse: () => throw StateError('$id has no rule'),
        );
        final EditorKeyChord period = EditorKeyChord(
          EditorKey.period,
          ctrl: !mac,
          meta: mac,
        );
        final KeybindingRule paste = ruleFor(
          MonacoDropOrPasteCommands.changePasteType,
        );
        expect(paste.chord, period);
        expect(paste.when, 'pasteWidgetVisible');
        expect(paste.weight, 1200);
        final KeybindingRule drop = ruleFor(
          MonacoDropOrPasteCommands.changeDropType,
        );
        expect(drop.chord, period);
        expect(drop.when, 'dropWidgetVisible');
        expect(drop.weight, 1200);
      }
    });

    test('Escape hides the chooser above the core Escape rules', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final List<KeybindingRule> rules = defaultMonacoKeybindings(os: os);
        for (final (String id, String whenExpr) in <(String, String)>[
          (MonacoDropOrPasteCommands.hidePasteWidget, 'pasteWidgetVisible'),
          (MonacoDropOrPasteCommands.hideDropWidget, 'dropWidgetVisible'),
        ]) {
          final KeybindingRule rule = rules.firstWhere(
            (KeybindingRule rule) => rule.commandId == id,
            orElse: () => throw StateError('$id has no rule'),
          );
          expect(rule.chord, const EditorKeyChord(EditorKey.escape));
          expect(rule.when, whenExpr);
          expect(rule.weight, 1200);
        }
      }
    });

    test('the chooser chords have keyboard labels', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        for (final String id in <String>[
          MonacoDropOrPasteCommands.changePasteType,
          MonacoDropOrPasteCommands.changeDropType,
          MonacoDropOrPasteCommands.hidePasteWidget,
          MonacoDropOrPasteCommands.hideDropWidget,
        ]) {
          expect(
            monacoCommandKeybindingLabel(id, os: os),
            isNotNull,
            reason: '$id on $os',
          );
        }
      }
    });
  });
}
