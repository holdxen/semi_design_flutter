// Default keybindings/metadata for `inPlaceReplace` and `inspectTokens`.
//
// Upstream (`contrib/inPlaceReplace/browser/inPlaceReplace.ts`):
//   * editor.action.inPlaceReplace.up   — CtrlCmd+Shift+, (editorTextFocus,
//     EditorContrib weight, writable precondition);
//   * editor.action.inPlaceReplace.down — CtrlCmd+Shift+.;
//   * editor.action.inspectTokens has no default keybinding upstream.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/input/flutter_keymap.dart';

ContextKeyService _context({bool writable = true}) =>
    ContextKeyService(<String, Object?>{
      'editorTextFocus': true,
      'textInputFocus': true,
      'editorFocus': true,
      'editorReadOnly': !writable,
      'editorReadonly': !writable,
      'writable': writable,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('in-place replace default keybindings', () {
    test('Linux/Windows: Ctrl+Shift+, is up and Ctrl+Shift+. is down', () {
      for (final MonacoOperatingSystem os in <MonacoOperatingSystem>[
        MonacoOperatingSystem.linux,
        MonacoOperatingSystem.windows,
      ]) {
        final KeybindingResolver resolver = KeybindingResolver(
          defaultMonacoKeybindings(os: os),
        );
        expect(
          resolver.resolve(
            const EditorKeyChord(EditorKey.comma, ctrl: true, shift: true),
            _context(),
          ),
          'editor.action.inPlaceReplace.up',
        );
        expect(
          resolver.resolve(
            const EditorKeyChord(EditorKey.period, ctrl: true, shift: true),
            _context(),
          ),
          'editor.action.inPlaceReplace.down',
        );
      }
    });

    test('macOS: Cmd+Shift+, is up and Cmd+Shift+. is down', () {
      final KeybindingResolver resolver = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.mac),
      );
      expect(
        resolver.resolve(
          const EditorKeyChord(EditorKey.comma, meta: true, shift: true),
          _context(),
        ),
        'editor.action.inPlaceReplace.up',
      );
      expect(
        resolver.resolve(
          const EditorKeyChord(EditorKey.period, meta: true, shift: true),
          _context(),
        ),
        'editor.action.inPlaceReplace.down',
      );
      // Ctrl+Shift+, is not the macOS binding.
      expect(
        resolver.resolve(
          const EditorKeyChord(EditorKey.comma, ctrl: true, shift: true),
          _context(),
        ),
        isNull,
      );
    });

    test('the writable precondition blocks read-only editors', () {
      final KeybindingResolver resolver = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
      );
      expect(
        resolver.resolve(
          const EditorKeyChord(EditorKey.period, ctrl: true, shift: true),
          _context(writable: false),
        ),
        isNull,
      );
    });

    test('without shift the chords are not in-place replace', () {
      final KeybindingResolver resolver = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
      );
      expect(
        resolver.resolve(
          const EditorKeyChord(EditorKey.period, ctrl: true),
          _context(),
        ),
        isNull,
      );
    });
  });

  group('keybinding labels', () {
    test('derives Ctrl+Shift+, / . on Linux and ⇧⌘, / . on macOS', () {
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.inPlaceReplace.up',
          os: MonacoOperatingSystem.linux,
        ),
        'Ctrl+Shift+,',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.inPlaceReplace.down',
          os: MonacoOperatingSystem.linux,
        ),
        'Ctrl+Shift+.',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.inPlaceReplace.up',
          os: MonacoOperatingSystem.mac,
        ),
        '⇧⌘,',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.inPlaceReplace.down',
          os: MonacoOperatingSystem.mac,
        ),
        '⇧⌘.',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.inspectTokens',
          os: MonacoOperatingSystem.linux,
        ),
        isNull,
      );
    });
  });

  group('Flutter keymap', () {
    test('comma and period map to EditorKey.comma / EditorKey.period', () {
      expect(editorKeyFor(LogicalKeyboardKey.comma), EditorKey.comma);
      expect(editorKeyFor(LogicalKeyboardKey.period), EditorKey.period);
    });

    test('a comma key event becomes a comma chord', () {
      final EditorKeyChord? chord = chordForKeyboardEvent(
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.comma,
          logicalKey: LogicalKeyboardKey.comma,
          timeStamp: Duration.zero,
        ),
      );
      expect(chord, const EditorKeyChord(EditorKey.comma));
    });
  });

  group('command catalog metadata', () {
    test('inPlaceReplace up/down are listed as writable edit commands', () {
      final MonacoCommandMetadata? up = MonacoCommandCatalog.builtIn
          .metadataFor('editor.action.inPlaceReplace.up');
      final MonacoCommandMetadata? down = MonacoCommandCatalog.builtIn
          .metadataFor('editor.action.inPlaceReplace.down');
      expect(up, isNotNull);
      expect(down, isNotNull);
      expect(up!.title, '替换为上一个值');
      expect(down!.title, '替换为下一个值');
      expect(up.when, '!editorReadonly');
      expect(down.when, '!editorReadonly');
      expect(up.aliases, contains('Replace with Previous Value'));
      expect(down.aliases, contains('Replace with Next Value'));
    });

    test(
      'inspectTokens is listed as a developer command with no precondition',
      () {
        final MonacoCommandMetadata? inspect = MonacoCommandCatalog.builtIn
            .metadataFor('editor.action.inspectTokens');
        expect(inspect, isNotNull);
        expect(inspect!.title, '检查 Token');
        expect(inspect.category, '开发');
        expect(inspect.when, isNull);
        expect(inspect.showInQuickAccess, isTrue);
        expect(inspect.aliases, contains('Developer: Inspect Tokens'));
        expect(
          MonacoCommandCatalog.builtIn.metadataFor(
            'editor.action.inspectTokens',
          ),
          isNotNull,
        );
      },
    );
  });
}
