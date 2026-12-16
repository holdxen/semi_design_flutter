// Default keybindings and command metadata for marker navigation
// (`contrib/gotoError/browser/gotoError.ts`):
//   * editor.action.marker.next        Alt+F8
//   * editor.action.marker.prev        Shift+Alt+F8
//   * editor.action.marker.nextInFiles F8
//   * editor.action.marker.prevInFiles Shift+F8
//   * closeMarkersNavigation           Escape / Shift+Escape while
//                                      `markersNavigationVisible`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';

EditorKeyChord _chord(
  EditorKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  bool meta = false,
}) => EditorKeyChord(key, ctrl: ctrl, shift: shift, alt: alt, meta: meta);

ContextKeyService _context({
  bool editorTextFocus = true,
  bool readOnly = false,
  bool markersNavigationVisible = false,
  bool selectionAnchorSet = false,
  bool linkedEditingInputVisible = false,
  bool hasSelection = false,
}) => ContextKeyService(<String, Object?>{
  'editorTextFocus': editorTextFocus,
  'textInputFocus': editorTextFocus,
  'editorFocus': editorTextFocus,
  'editorReadonly': readOnly,
  'editorReadOnly': readOnly,
  'writable': !readOnly,
  'markersNavigationVisible': markersNavigationVisible,
  'selectionAnchorSet': selectionAnchorSet,
  'LinkedEditingInputVisible': linkedEditingInputVisible,
  'editorHasSelection': hasSelection,
});

void main() {
  final KeybindingResolver mac = KeybindingResolver(
    defaultMonacoKeybindings(os: MonacoOperatingSystem.mac),
  );
  final KeybindingResolver linux = KeybindingResolver(
    defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
  );
  final KeybindingResolver windows = KeybindingResolver(
    defaultMonacoKeybindings(os: MonacoOperatingSystem.windows),
  );

  group('marker navigation chords', () {
    test('Alt+F8 is marker.next and Shift+Alt+F8 is marker.prev', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        expect(
          resolver.resolve(_chord(EditorKey.f8, alt: true), _context()),
          'editor.action.marker.next',
        );
        expect(
          resolver.resolve(
            _chord(EditorKey.f8, alt: true, shift: true),
            _context(),
          ),
          'editor.action.marker.prev',
        );
      }
    });

    test('F8 is nextInFiles and Shift+F8 is prevInFiles', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        expect(
          resolver.resolve(_chord(EditorKey.f8), _context()),
          'editor.action.marker.nextInFiles',
        );
        expect(
          resolver.resolve(_chord(EditorKey.f8, shift: true), _context()),
          'editor.action.marker.prevInFiles',
        );
      }
    });

    test('marker chords require editor text focus', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        final ContextKeyService unfocused = _context(editorTextFocus: false);
        expect(resolver.resolve(_chord(EditorKey.f8), unfocused), isNull);
        expect(
          resolver.resolve(_chord(EditorKey.f8, alt: true), unfocused),
          isNull,
        );
        expect(
          resolver.resolve(_chord(EditorKey.f8, shift: true), unfocused),
          isNull,
        );
        expect(
          resolver.resolve(
            _chord(EditorKey.f8, alt: true, shift: true),
            unfocused,
          ),
          isNull,
        );
      }
    });

    test('marker chords have no writable precondition (read-only works)', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        final ContextKeyService readOnly = _context(readOnly: true);
        expect(
          resolver.resolve(_chord(EditorKey.f8, alt: true), readOnly),
          'editor.action.marker.next',
        );
        expect(
          resolver.resolve(_chord(EditorKey.f8), readOnly),
          'editor.action.marker.nextInFiles',
        );
      }
    });

    test('F8 does not shadow other plain function-key shortcuts', () {
      expect(linux.resolve(_chord(EditorKey.f7), _context()), isNull);
      expect(
        linux.resolve(
          _chord(EditorKey.f7),
          _context(markersNavigationVisible: true),
        ),
        isNull,
      );
    });
  });

  group('closeMarkersNavigation', () {
    test('Escape closes only while markersNavigationVisible', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        final ContextKeyService visible = _context(
          markersNavigationVisible: true,
        );
        expect(
          resolver.resolve(_chord(EditorKey.escape), visible),
          'closeMarkersNavigation',
        );
        expect(
          resolver.resolve(_chord(EditorKey.escape, shift: true), visible),
          'closeMarkersNavigation',
        );

        // Hidden: no close command; a plain Escape with nothing else active
        // resolves to nothing.
        expect(
          resolver.resolve(
            _chord(EditorKey.escape),
            _context(markersNavigationVisible: false),
          ),
          isNull,
        );
      }
    });

    test('matches editorTextFocus and is available on read-only models', () {
      final ContextKeyService readOnlyVisible = _context(
        readOnly: true,
        markersNavigationVisible: true,
      );
      expect(
        linux.resolve(_chord(EditorKey.escape), readOnlyVisible),
        'closeMarkersNavigation',
      );
      expect(
        linux.resolve(
          _chord(EditorKey.escape),
          _context(markersNavigationVisible: true, editorTextFocus: false),
        ),
        isNull,
      );
    });

    test(
      'outranks the core Escape rules but not the linked-editing cancel',
      () {
        // Esc with a selection and the popup visible: closeMarkersNavigation
        // (weight 1150) wins over cancelSelection (1000) /
        // removeSecondaryCursors (1001).
        expect(
          linux.resolve(
            _chord(EditorKey.escape),
            _context(markersNavigationVisible: true, hasSelection: true),
          ),
          'closeMarkersNavigation',
        );
        // Linked editing cancel (1200) still wins over the popup close.
        expect(
          linux.resolve(
            _chord(EditorKey.escape),
            _context(
              markersNavigationVisible: true,
              linkedEditingInputVisible: true,
            ),
          ),
          'cancelLinkedEditingInput',
        );
        // The anchor cancel (1100) is below closeMarkersNavigation (1150).
        expect(
          linux.resolve(
            _chord(EditorKey.escape),
            _context(markersNavigationVisible: true, selectionAnchorSet: true),
          ),
          'closeMarkersNavigation',
        );
      },
    );
  });

  group('keybinding labels', () {
    test('format F8 chords on each platform', () {
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.marker.next',
          os: MonacoOperatingSystem.linux,
        ),
        'Alt+F8',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.marker.prev',
          os: MonacoOperatingSystem.linux,
        ),
        'Shift+Alt+F8',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.marker.nextInFiles',
          os: MonacoOperatingSystem.windows,
        ),
        'F8',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.marker.prevInFiles',
          os: MonacoOperatingSystem.mac,
        ),
        '⇧F8',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.marker.next',
          os: MonacoOperatingSystem.mac,
        ),
        '⌥F8',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.marker.prev',
          os: MonacoOperatingSystem.mac,
        ),
        // macOS label order: Control, Option, Shift, Command.
        '⌥⇧F8',
      );
      expect(
        monacoCommandKeybindingLabel(
          'closeMarkersNavigation',
          os: MonacoOperatingSystem.linux,
        ),
        'Esc',
      );
    });
  });

  group('command catalog metadata', () {
    test('covers all five marker navigation commands', () {
      final MonacoCommandCatalog catalog = MonacoCommandCatalog.builtIn;
      for (final String id in <String>[
        'editor.action.marker.next',
        'editor.action.marker.prev',
        'editor.action.marker.nextInFiles',
        'editor.action.marker.prevInFiles',
        'closeMarkersNavigation',
      ]) {
        final MonacoCommandMetadata? metadata = catalog.metadataFor(id);
        expect(metadata, isNotNull, reason: '$id metadata');
        expect(metadata!.id, id);
        expect(metadata.title, isNotEmpty);
        expect(metadata.category, '导航');
        expect(metadata.showInQuickAccess, isTrue);
      }
      expect(
        catalog.metadataFor('editor.action.marker.next')!.aliases,
        contains('Go to Next Problem (Error, Warning, Info)'),
      );
      expect(
        catalog.metadataFor('editor.action.marker.prevInFiles')!.aliases,
        contains('Go to Previous Problem in Files'),
      );
    });

    test('closeMarkersNavigation is gated on markersNavigationVisible', () {
      final MonacoCommandCatalog catalog = MonacoCommandCatalog.builtIn;
      final MonacoCommandMetadata close = catalog.metadataFor(
        'closeMarkersNavigation',
      )!;
      expect(close.when, 'markersNavigationVisible');
      expect(
        close.isAvailable(_context(markersNavigationVisible: false)),
        isFalse,
      );
      expect(
        close.isAvailable(_context(markersNavigationVisible: true)),
        isTrue,
      );
    });

    test('availableCommands hides closeMarkersNavigation while hidden', () {
      final Set<String> ids = <String>{
        'editor.action.marker.next',
        'editor.action.marker.prev',
        'editor.action.marker.nextInFiles',
        'editor.action.marker.prevInFiles',
        'closeMarkersNavigation',
      };
      final List<MonacoCommandMetadata> hidden =
          MonacoCommandCatalog.availableCommands(
            MonacoCommandCatalog.builtIn.descriptors,
            availableIds: ids,
            context: _context(markersNavigationVisible: false),
          );
      expect(hidden.map((MonacoCommandMetadata d) => d.id).toSet(), <String>{
        'editor.action.marker.next',
        'editor.action.marker.prev',
        'editor.action.marker.nextInFiles',
        'editor.action.marker.prevInFiles',
      });
      final List<MonacoCommandMetadata> visible =
          MonacoCommandCatalog.availableCommands(
            MonacoCommandCatalog.builtIn.descriptors,
            availableIds: ids,
            context: _context(markersNavigationVisible: true),
          );
      expect(visible.map((MonacoCommandMetadata d) => d.id).toSet(), ids);
    });
  });
}
