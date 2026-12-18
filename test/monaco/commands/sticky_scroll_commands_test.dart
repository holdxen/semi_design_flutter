// Sticky-scroll focus family: command ids, metadata, preconditions and default
// keybindings.
//
// Upstream reference (VS Code `bfbf12b35b9`),
// `src/vs/editor/contrib/stickyScroll/browser/stickyScrollActions.ts`:
//   * `editor.action.focusStickyScroll` (`FocusStickyScroll`) —
//     title "Focus Editor Sticky Scroll", precondition
//     `config.editor.stickyScroll.enabled && stickyScrollVisible`,
//     only in MenuId.CommandPalette, **no** keybinding;
//   * `editor.action.selectNextStickyScrollLine` — title "Select the next editor
//     sticky scroll line", precondition `stickyScrollFocused == true`,
//     keybinding DownArrow, weight EditorContrib;
//   * `editor.action.selectPreviousStickyScrollLine` — title "Select the
//     previous sticky scroll line", same precondition, keybinding UpArrow;
//   * `editor.action.goToFocusedStickyScrollLine` — title "Go to the focused
//     sticky scroll line", same precondition, keybinding Enter;
//   * `editor.action.selectEditor` — title "Select Editor", same precondition,
//     keybinding Escape.
//
// The port keeps the upstream preconditions verbatim as `when` expressions and
// uses the port's 1000-based contrib scale: `KeybindingWeight.EditorContrib`
// is 1100, so the four rules outrank the core cursor/Enter/Escape rules only
// while `stickyScrollFocused` is true.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';

ContextKeyService _context({
  bool stickyScrollFocused = false,
  bool stickyScrollEnabled = true,
  bool stickyScrollVisible = true,
}) => ContextKeyService(<String, Object?>{
  'editorTextFocus': true,
  'textInputFocus': true,
  'editorFocus': true,
  'editorReadonly': false,
  'editorReadOnly': false,
  'writable': true,
  'config.editor.stickyScroll.enabled': stickyScrollEnabled,
  'stickyScrollVisible': stickyScrollVisible,
  'stickyScrollFocused': stickyScrollFocused,
});

void main() {
  group('command ids', () {
    test('ids are the upstream spellings', () {
      expect(
        MonacoViewCommands.focusStickyScroll,
        'editor.action.focusStickyScroll',
      );
      expect(
        MonacoViewCommands.selectNextStickyScrollLine,
        'editor.action.selectNextStickyScrollLine',
      );
      expect(
        MonacoViewCommands.selectPreviousStickyScrollLine,
        'editor.action.selectPreviousStickyScrollLine',
      );
      expect(
        MonacoViewCommands.goToFocusedStickyScrollLine,
        'editor.action.goToFocusedStickyScrollLine',
      );
      expect(MonacoViewCommands.selectEditor, 'editor.action.selectEditor');
      expect(
        MonacoViewCommands.toggleStickyScroll,
        'editor.action.toggleStickyScroll',
      );
    });

    test('stickyScrollIds carries the whole family exactly once', () {
      expect(MonacoViewCommands.stickyScrollIds.toSet().length, 6);
      expect(MonacoViewCommands.stickyScrollIds, <String>[
        MonacoViewCommands.toggleStickyScroll,
        MonacoViewCommands.focusStickyScroll,
        MonacoViewCommands.selectNextStickyScrollLine,
        MonacoViewCommands.selectPreviousStickyScrollLine,
        MonacoViewCommands.goToFocusedStickyScrollLine,
        MonacoViewCommands.selectEditor,
      ]);
    });

    test('every id is registered by the mounted editor (allIds)', () {
      for (final String id in MonacoViewCommands.stickyScrollIds) {
        expect(MonacoViewCommands.allIds, contains(id));
        expect(
          MonacoViewCommands.allIds.where((String entry) => entry == id).length,
          1,
          reason: '$id must appear exactly once',
        );
      }
    });
  });

  group('catalog metadata', () {
    test('focusStickyScroll keeps the upstream precondition', () {
      final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.focusStickyScroll);
      expect(metadata, isNotNull);
      expect(metadata!.title, '聚焦粘性滚动');
      expect(metadata.category, '外观');
      expect(
        metadata.when,
        'config.editor.stickyScroll.enabled && stickyScrollVisible',
      );
      expect(metadata.aliases, contains('Focus Editor Sticky Scroll'));
      expect(metadata.showInQuickAccess, isTrue);
      expect(
        metadata.isAvailable(
          _context(stickyScrollEnabled: true, stickyScrollVisible: true),
        ),
        isTrue,
      );
      expect(
        metadata.isAvailable(
          _context(stickyScrollEnabled: false, stickyScrollVisible: true),
        ),
        isFalse,
      );
      expect(
        metadata.isAvailable(
          _context(stickyScrollEnabled: true, stickyScrollVisible: false),
        ),
        isFalse,
      );
    });

    test('the four navigation actions are gated on stickyScrollFocused', () {
      for (final String id in <String>[
        MonacoViewCommands.selectNextStickyScrollLine,
        MonacoViewCommands.selectPreviousStickyScrollLine,
        MonacoViewCommands.goToFocusedStickyScrollLine,
        MonacoViewCommands.selectEditor,
      ]) {
        final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
            .metadataFor(id);
        expect(metadata, isNotNull, reason: '$id needs catalog metadata');
        expect(metadata!.when, 'stickyScrollFocused');
        expect(
          metadata.isAvailable(_context(stickyScrollFocused: true)),
          isTrue,
        );
        expect(
          metadata.isAvailable(_context(stickyScrollFocused: false)),
          isFalse,
        );
      }
    });

    test('titles match stickyScrollActions.ts', () {
      expect(
        MonacoCommandCatalog.builtIn
            .metadataFor(MonacoViewCommands.selectNextStickyScrollLine)!
            .title,
        '选择下一个粘性滚动行',
      );
      expect(
        MonacoCommandCatalog.builtIn
            .metadataFor(MonacoViewCommands.selectPreviousStickyScrollLine)!
            .title,
        '选择上一个粘性滚动行',
      );
      expect(
        MonacoCommandCatalog.builtIn
            .metadataFor(MonacoViewCommands.goToFocusedStickyScrollLine)!
            .title,
        '转到聚焦的粘性滚动行',
      );
      expect(
        MonacoCommandCatalog.builtIn
            .metadataFor(MonacoViewCommands.selectEditor)!
            .title,
        '选择编辑器',
      );
    });
  });

  group('keybindings', () {
    test('focusStickyScroll and toggleStickyScroll have none upstream', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        expect(
          monacoCommandKeybindingLabel(
            MonacoViewCommands.focusStickyScroll,
            os: os,
          ),
          isNull,
        );
        expect(
          monacoCommandKeybindingLabel(
            MonacoViewCommands.toggleStickyScroll,
            os: os,
          ),
          isNull,
        );
      }
    });

    test('the four rules carry the upstream chords, when and weight', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final List<KeybindingRule> rules = defaultMonacoKeybindings(os: os);
        KeybindingRule ruleFor(String id) => rules.firstWhere(
          (KeybindingRule rule) => rule.commandId == id,
          orElse: () => throw StateError('$id has no rule'),
        );

        expect(
          ruleFor(MonacoViewCommands.selectNextStickyScrollLine).chord,
          const EditorKeyChord(EditorKey.arrowDown),
        );
        expect(
          ruleFor(MonacoViewCommands.selectPreviousStickyScrollLine).chord,
          const EditorKeyChord(EditorKey.arrowUp),
        );
        expect(
          ruleFor(MonacoViewCommands.goToFocusedStickyScrollLine).chord,
          const EditorKeyChord(EditorKey.enter),
        );
        expect(
          ruleFor(MonacoViewCommands.selectEditor).chord,
          const EditorKeyChord(EditorKey.escape),
        );
        for (final String id in <String>[
          MonacoViewCommands.selectNextStickyScrollLine,
          MonacoViewCommands.selectPreviousStickyScrollLine,
          MonacoViewCommands.goToFocusedStickyScrollLine,
          MonacoViewCommands.selectEditor,
        ]) {
          expect(ruleFor(id).when, 'stickyScrollFocused');
          expect(
            ruleFor(id).weight,
            1100,
            reason: 'KeybindingWeight.EditorContrib',
          );
        }
      }
    });

    test('sticky commands win only while stickyScrollFocused is true', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final KeybindingResolver resolver = KeybindingResolver(
          defaultMonacoKeybindings(os: os),
        );
        expect(
          resolver.resolve(
            const EditorKeyChord(EditorKey.arrowDown),
            _context(stickyScrollFocused: true),
          ),
          MonacoViewCommands.selectNextStickyScrollLine,
        );
        expect(
          resolver.resolve(
            const EditorKeyChord(EditorKey.arrowUp),
            _context(stickyScrollFocused: true),
          ),
          MonacoViewCommands.selectPreviousStickyScrollLine,
        );
        expect(
          resolver.resolve(
            const EditorKeyChord(EditorKey.enter),
            _context(stickyScrollFocused: true),
          ),
          MonacoViewCommands.goToFocusedStickyScrollLine,
        );
        expect(
          resolver.resolve(
            const EditorKeyChord(EditorKey.escape),
            _context(stickyScrollFocused: true),
          ),
          MonacoViewCommands.selectEditor,
        );

        // Without the sticky focus the core rules keep the chords.
        expect(
          resolver.resolve(
            const EditorKeyChord(EditorKey.arrowDown),
            _context(stickyScrollFocused: false),
          ),
          'cursorDown',
        );
        expect(
          resolver.resolve(
            const EditorKeyChord(EditorKey.arrowUp),
            _context(stickyScrollFocused: false),
          ),
          'cursorUp',
        );
        expect(
          resolver.resolve(
            const EditorKeyChord(EditorKey.enter),
            _context(stickyScrollFocused: false),
          ),
          isNot(MonacoViewCommands.goToFocusedStickyScrollLine),
        );
      }
    });
  });
}
