// Default keybindings and command metadata for the anchorSelect and
// wordHighlighter contributions.
//
// Upstream sources:
//   * `contrib/anchorSelect/browser/anchorSelect.ts`: CtrlCmd+K CtrlCmd+B,
//     CtrlCmd+K CtrlCmd+K, Escape (EditorContrib weight), `selectionAnchorSet`
//     precondition, no keybinding for goToSelectionAnchor.
//   * `contrib/wordHighlighter/browser/wordHighlighter.ts`: F7, Shift+F7
//     (`hasWordHighlights`), no default keybinding for trigger.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';

EditorKeyChord chord(
  EditorKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  bool meta = false,
}) => EditorKeyChord(key, ctrl: ctrl, shift: shift, alt: alt, meta: meta);

ContextKeyService context({
  bool textInputFocus = true,
  bool editorReadonly = false,
  bool selectionAnchorSet = false,
  bool hasWordHighlights = false,
  bool hasSelection = false,
  bool hasMultipleSelections = false,
}) => ContextKeyService(<String, Object?>{
  'textInputFocus': textInputFocus,
  'editorTextFocus': textInputFocus,
  'editorFocus': textInputFocus,
  'editorReadonly': editorReadonly,
  'editorReadOnly': editorReadonly,
  'writable': !editorReadonly,
  'editorHasSelection': hasSelection,
  'editorHasMultipleSelections': hasMultipleSelections,
  'selectionAnchorSet': selectionAnchorSet,
  'hasWordHighlights': hasWordHighlights,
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

  group('anchorSelect keybindings', () {
    test('setSelectionAnchor is CtrlCmd+K CtrlCmd+B with text focus', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        final bool isMac = identical(resolver, mac);
        final EditorKeyChord first = isMac
            ? chord(EditorKey.keyK, meta: true)
            : chord(EditorKey.keyK, ctrl: true);
        final EditorKeyChord second = isMac
            ? chord(EditorKey.keyB, meta: true)
            : chord(EditorKey.keyB, ctrl: true);
        expect(
          resolver.resolveSequence(<EditorKeyChord>[first, second], context()),
          'editor.action.setSelectionAnchor',
        );
        expect(
          resolver.resolveSequence(<EditorKeyChord>[
            first,
            second,
          ], context(textInputFocus: false)),
          isNull,
        );
        expect(resolver.startsSequence(first, context()), isTrue);
      }
    });

    test('selectFromAnchorToCursor is CtrlCmd+K CtrlCmd+K, gated on '
        'selectionAnchorSet', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        final bool isMac = identical(resolver, mac);
        final EditorKeyChord k = isMac
            ? chord(EditorKey.keyK, meta: true)
            : chord(EditorKey.keyK, ctrl: true);
        expect(
          resolver.resolveSequence(<EditorKeyChord>[
            k,
            k,
          ], context(selectionAnchorSet: true)),
          'editor.action.selectFromAnchorToCursor',
        );
        expect(
          resolver.resolveSequence(<EditorKeyChord>[
            k,
            k,
          ], context(selectionAnchorSet: false)),
          isNull,
        );
        expect(
          resolver.resolveSequence(<EditorKeyChord>[
            k,
            k,
          ], context(selectionAnchorSet: true, textInputFocus: false)),
          isNull,
        );
      }
    });

    test('Escape cancels the anchor ahead of the core selection commands', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        final EditorKeyChord escape = chord(EditorKey.escape);
        expect(
          resolver.resolve(
            escape,
            context(
              selectionAnchorSet: true,
              hasSelection: true,
              hasMultipleSelections: true,
            ),
          ),
          'editor.action.cancelSelectionAnchor',
        );
        // Without an anchor the core commands are untouched.
        expect(
          resolver.resolve(escape, context(hasMultipleSelections: true)),
          'removeSecondaryCursors',
        );
        expect(
          resolver.resolve(escape, context(hasSelection: true)),
          'cancelSelection',
        );
        // The contrib rule requires text focus.
        expect(
          resolver.resolve(
            escape,
            context(selectionAnchorSet: true, textInputFocus: false),
          ),
          isNull,
        );
      }
    });

    test('cancelSelectionAnchor has EditorContrib weight (above core)', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final KeybindingRule rule = defaultMonacoKeybindings(os: os).firstWhere(
          (KeybindingRule r) =>
              r.commandId == 'editor.action.cancelSelectionAnchor',
        );
        expect(rule.chord, chord(EditorKey.escape));
        expect(rule.when, 'textInputFocus && selectionAnchorSet');
        expect(rule.weight, greaterThan(1001));
      }
    });

    test('goToSelectionAnchor has no default keybinding upstream', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        expect(
          defaultMonacoKeybindings(os: os).any(
            (KeybindingRule r) =>
                r.commandId == 'editor.action.goToSelectionAnchor',
          ),
          isFalse,
        );
      }
    });
  });

  group('wordHighlighter keybindings', () {
    test('F7 goes to the next highlight only while highlights exist', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        expect(
          resolver.resolve(
            chord(EditorKey.f7),
            context(hasWordHighlights: true),
          ),
          'editor.action.wordHighlight.next',
        );
        expect(
          resolver.resolve(
            chord(EditorKey.f7),
            context(hasWordHighlights: false),
          ),
          isNull,
        );
        expect(
          resolver.resolve(
            chord(EditorKey.f7),
            context(hasWordHighlights: true, textInputFocus: false),
          ),
          isNull,
        );
      }
    });

    test('Shift+F7 goes to the previous highlight', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        expect(
          resolver.resolve(
            chord(EditorKey.f7, shift: true),
            context(hasWordHighlights: true),
          ),
          'editor.action.wordHighlight.prev',
        );
        expect(
          resolver.resolve(
            chord(EditorKey.f7, shift: true),
            context(hasWordHighlights: false),
          ),
          isNull,
        );
      }
    });

    test('trigger has no default keybinding upstream', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        expect(
          defaultMonacoKeybindings(os: os).any(
            (KeybindingRule r) =>
                r.commandId == 'editor.action.wordHighlight.trigger',
          ),
          isFalse,
        );
      }
    });

    test(
      'keybinding labels include the F7 shortcuts and two-chord anchors',
      () {
        expect(
          monacoCommandKeybindingLabel(
            'editor.action.wordHighlight.next',
            os: MonacoOperatingSystem.mac,
          ),
          'F7',
        );
        expect(
          monacoCommandKeybindingLabel(
            'editor.action.wordHighlight.prev',
            os: MonacoOperatingSystem.mac,
          ),
          '⇧F7',
        );
        expect(
          monacoCommandKeybindingLabel(
            'editor.action.setSelectionAnchor',
            os: MonacoOperatingSystem.mac,
          ),
          '⌘K ⌘B',
        );
        expect(
          monacoCommandKeybindingLabel(
            'editor.action.selectFromAnchorToCursor',
            os: MonacoOperatingSystem.mac,
          ),
          '⌘K ⌘K',
        );
        expect(
          monacoCommandKeybindingLabel(
            'editor.action.cancelSelectionAnchor',
            os: MonacoOperatingSystem.mac,
          ),
          'Esc',
        );
      },
    );
  });

  group('command metadata', () {
    test('every anchor and word-highlight command is described', () {
      final MonacoCommandCatalog catalog = MonacoCommandCatalog.builtIn;
      const Map<String, String?> expectedWhen = <String, String?>{
        'editor.action.setSelectionAnchor': null,
        'editor.action.goToSelectionAnchor': 'selectionAnchorSet',
        'editor.action.selectFromAnchorToCursor': 'selectionAnchorSet',
        'editor.action.cancelSelectionAnchor': 'selectionAnchorSet',
        'editor.action.wordHighlight.next': 'hasWordHighlights',
        'editor.action.wordHighlight.prev': 'hasWordHighlights',
        'editor.action.wordHighlight.trigger': null,
      };
      for (final MapEntry<String, String?> entry in expectedWhen.entries) {
        final MonacoCommandMetadata? metadata = catalog.metadataFor(entry.key);
        expect(metadata, isNotNull, reason: entry.key);
        expect(metadata!.when, entry.value, reason: entry.key);
        expect(metadata.title, isNotEmpty);
        expect(metadata.category, isNotEmpty);
        expect(metadata.showInQuickAccess, isTrue);
      }
    });

    test('availability follows selectionAnchorSet / hasWordHighlights', () {
      final MonacoCommandCatalog catalog = MonacoCommandCatalog.builtIn;
      const Set<String> anchorWordIds = <String>{
        'editor.action.setSelectionAnchor',
        'editor.action.goToSelectionAnchor',
        'editor.action.selectFromAnchorToCursor',
        'editor.action.cancelSelectionAnchor',
        'editor.action.wordHighlight.next',
        'editor.action.wordHighlight.prev',
        'editor.action.wordHighlight.trigger',
      };
      List<String> visible(ContextKeyService ctx) => catalog.descriptors
          .where(
            (MonacoCommandMetadata d) =>
                anchorWordIds.contains(d.id) && d.isAvailable(ctx),
          )
          .map((MonacoCommandMetadata d) => d.id)
          .toList();

      expect(visible(context()), <String>[
        'editor.action.wordHighlight.trigger',
        'editor.action.setSelectionAnchor',
      ]);
      expect(
        visible(context(selectionAnchorSet: true)),
        containsAll(<String>[
          'editor.action.goToSelectionAnchor',
          'editor.action.selectFromAnchorToCursor',
          'editor.action.cancelSelectionAnchor',
        ]),
      );
      expect(
        visible(context(hasWordHighlights: true)),
        containsAll(<String>[
          'editor.action.wordHighlight.next',
          'editor.action.wordHighlight.prev',
        ]),
      );
    });
  });

  group('controller registration', () {
    test('all seven commands are registered and exposed through metadata', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar\nfoo',
      );
      addTearDown(controller.dispose);
      const List<String> ids = <String>[
        'editor.action.setSelectionAnchor',
        'editor.action.goToSelectionAnchor',
        'editor.action.selectFromAnchorToCursor',
        'editor.action.cancelSelectionAnchor',
        'editor.action.wordHighlight.next',
        'editor.action.wordHighlight.prev',
        'editor.action.wordHighlight.trigger',
      ];
      for (final String id in ids) {
        expect(controller.registeredCommandIds, contains(id));
        expect(controller.isCommandRegistered(id), isTrue);
        expect(
          controller.commandMetadata.any(
            (MonacoCommandMetadata d) => d.id == id,
          ),
          isTrue,
        );
      }
    });
  });
}
