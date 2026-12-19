// Upstream `contrib/folding/browser/folding.ts` binds the remaining folding
// actions to chords whose keys the shared `EditorKey` vocabulary now carries
// (`digit1..digit9`, `minus`, `equal`): marker regions (`Ctrl+K Ctrl+Shift+8/9`),
// fold-except (`Ctrl+K Ctrl+-`), unfold-except (`Ctrl+K Ctrl+=`) and
// `editor.foldLevel1..7` (`Ctrl+K Ctrl+1..7`), plus block comments
// (`Ctrl+K Ctrl+/`), create/remove manual ranges (`Ctrl+K Ctrl+,`/`.`).
// This pins the port's default bindings resolving those chords to the ids.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';

KeybindingResolver _resolver(MonacoOperatingSystem os) =>
    KeybindingResolver(defaultMonacoKeybindings(os: os));

/// Context with `foldingEnabled` (the `editor.folding` precondition of every
/// fold binding) and the editor-focus keys.
ContextKeyService _context() => ContextKeyService(<String, Object?>{
  'editorTextFocus': true,
  'textInputFocus': true,
  'editorFocus': true,
  'editorReadOnly': false,
  'writable': true,
  'foldingEnabled': true,
});

EditorKeyChord _mod(
  MonacoOperatingSystem os,
  EditorKey key, {
  bool shift = false,
}) => os == MonacoOperatingSystem.mac
      ? EditorKeyChord(key, meta: true, shift: shift)
      : EditorKeyChord(key, ctrl: true, shift: shift);

EditorKeyChord _k(MonacoOperatingSystem os) => _mod(os, EditorKey.keyK);

void main() {
  test('the remaining fold chords resolve on all platforms', () {
    for (final MonacoOperatingSystem os
        in <MonacoOperatingSystem>[
          MonacoOperatingSystem.mac,
          MonacoOperatingSystem.windows,
          MonacoOperatingSystem.linux,
        ]) {
      final KeybindingResolver resolver = _resolver(os);
      final ContextKeyService context = _context();

      expect(
        resolver.resolveSequence(
          <EditorKeyChord>[_k(os), EditorKeyChord(EditorKey.slash, meta: os == MonacoOperatingSystem.mac ? true : false, ctrl: os != MonacoOperatingSystem.mac)],
          context,
        ),
        'editor.foldAllBlockComments',
        reason: '$os: Ctrl+K Ctrl+/',
      );
      expect(
        resolver.resolveSequence(
          <EditorKeyChord>[
            _k(os),
            EditorKeyChord(EditorKey.digit8, meta: os == MonacoOperatingSystem.mac ? true : false, ctrl: os != MonacoOperatingSystem.mac, shift: true),
          ],
          context,
        ),
        'editor.foldAllMarkerRegions',
        reason: '$os: Ctrl+K Ctrl+Shift+8',
      );
      expect(
        resolver.resolveSequence(
          <EditorKeyChord>[
            _k(os),
            EditorKeyChord(EditorKey.digit9, meta: os == MonacoOperatingSystem.mac ? true : false, ctrl: os != MonacoOperatingSystem.mac, shift: true),
          ],
          context,
        ),
        'editor.unfoldAllMarkerRegions',
        reason: '$os: Ctrl+K Ctrl+Shift+9',
      );
      expect(
        resolver.resolveSequence(
          <EditorKeyChord>[_k(os), EditorKeyChord(EditorKey.minus, meta: os == MonacoOperatingSystem.mac ? true : false, ctrl: os != MonacoOperatingSystem.mac)],
          context,
        ),
        'editor.foldAllExcept',
        reason: '$os: Ctrl+K Ctrl+-',
      );
      expect(
        resolver.resolveSequence(
          <EditorKeyChord>[_k(os), EditorKeyChord(EditorKey.equal, meta: os == MonacoOperatingSystem.mac ? true : false, ctrl: os != MonacoOperatingSystem.mac)],
          context,
        ),
        'editor.unfoldAllExcept',
        reason: '$os: Ctrl+K Ctrl+=',
      );
      const List<EditorKey> foldLevelKeys = <EditorKey>[
        EditorKey.digit1,
        EditorKey.digit2,
        EditorKey.digit3,
        EditorKey.digit4,
        EditorKey.digit5,
        EditorKey.digit6,
        EditorKey.digit7,
      ];
      for (int level = 1; level <= foldLevelKeys.length; level++) {
        final EditorKey key = foldLevelKeys[level - 1];
        expect(
          resolver.resolveSequence(
            <EditorKeyChord>[_k(os), EditorKeyChord(key, meta: os == MonacoOperatingSystem.mac ? true : false, ctrl: os != MonacoOperatingSystem.mac)],
            context,
          ),
          'editor.foldLevel$level',
          reason: '$os: Ctrl+K Ctrl+$level',
        );
      }
      expect(
        resolver.resolveSequence(
          <EditorKeyChord>[_k(os), EditorKeyChord(EditorKey.comma, meta: os == MonacoOperatingSystem.mac ? true : false, ctrl: os != MonacoOperatingSystem.mac)],
          context,
        ),
        'editor.createFoldingRangeFromSelection',
        reason: '$os: Ctrl+K Ctrl+,',
      );
      expect(
        resolver.resolveSequence(
          <EditorKeyChord>[_k(os), EditorKeyChord(EditorKey.period, meta: os == MonacoOperatingSystem.mac ? true : false, ctrl: os != MonacoOperatingSystem.mac)],
          context,
        ),
        'editor.removeManualFoldingRanges',
        reason: '$os: Ctrl+K Ctrl+.',
      );
    }
  });
}
