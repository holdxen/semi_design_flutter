// Metadata, availability, search and keybinding-label behaviour shared by
// quick command and quick help. Pure Dart except for the LogicalKeyboardKey
// mapping check; widget integration lives in
// test/monaco/editor_view/quick_command_test.dart and quick_help_test.dart.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/input/flutter_keymap.dart';

Set<String> _quickAccessIds(MonacoEditorController controller) => <String>{
  ...controller.registeredCommandIds,
  ...MonacoQuickAccessCommands.uiActionIds,
};

ContextKeyService _context({bool readOnly = false}) =>
    ContextKeyService(<String, Object?>{
      'editorTextFocus': true,
      'textInputFocus': true,
      'editorFocus': true,
      'editorReadonly': readOnly,
      'editorReadOnly': readOnly,
      'writable': !readOnly,
    });

List<MonacoCommandMetadata> _quickAccessCandidates(
  MonacoEditorController controller,
) => <MonacoCommandMetadata>[
  ...controller.commandMetadata,
  MonacoCommandCatalog.builtIn.metadataFor(
    MonacoQuickAccessCommands.quickCommand,
  )!,
  MonacoCommandCatalog.builtIn.metadataFor(
    MonacoQuickAccessCommands.quickHelp,
  )!,
];

void main() {
  group('built-in metadata', () {
    test('covers every command the controller registers by default', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final Set<String> registered = controller.registeredCommandIds;
      expect(registered, isNotEmpty);
      expect(registered.contains('undo'), isTrue);
      expect(registered.contains('editor.action.insertCursorAbove'), isTrue);
      expect(registered.contains('cursorWordPartLeft'), isTrue);
      expect(registered.contains('editor.action.clipboardCopyAction'), isFalse);
      expect(registered.contains('editor.action.formatDocument'), isFalse);

      for (final String id in registered) {
        expect(
          MonacoCommandCatalog.builtIn.metadataFor(id),
          isNotNull,
          reason: '$id is registered but has no metadata',
        );
      }
    });

    test('covers conditional clipboard and formatting commands too', () {
      for (final String id in <String>[
        'editor.action.clipboardCopyAction',
        'editor.action.clipboardCutAction',
        'editor.action.clipboardPasteAction',
        'editor.action.formatDocument',
        'editor.action.formatSelection',
      ]) {
        expect(
          MonacoCommandCatalog.builtIn.metadataFor(id),
          isNotNull,
          reason:
              '$id metadata must exist even when the prerequisite is absent',
        );
      }
    });

    test('every descriptor has an id, title and category', () {
      for (final MonacoCommandMetadata descriptor
          in MonacoCommandCatalog.builtIn.descriptors) {
        expect(descriptor.id, isNotEmpty);
        expect(descriptor.title, isNotEmpty);
        expect(descriptor.category, isNotEmpty);
      }
      final List<String> ids = MonacoCommandCatalog.builtIn.descriptors
          .map((MonacoCommandMetadata d) => d.id)
          .toList();
      expect(ids.toSet().length, ids.length, reason: 'ids must be unique');
    });

    test('metadata includes the quick-access UI actions', () {
      final MonacoCommandMetadata? quickCommand = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoQuickAccessCommands.quickCommand);
      final MonacoCommandMetadata? quickHelp = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoQuickAccessCommands.quickHelp);
      expect(quickCommand, isNotNull);
      expect(quickCommand!.title, '显示并运行命令');
      expect(quickCommand.category, '命令面板');
      expect(quickHelp, isNotNull);
      expect(quickHelp!.title, '显示快速帮助');
      expect(quickHelp.keybindingLabel, '?');
    });

    test('argument-only commands stay in metadata but are hidden', () {
      final Set<String> hidden = MonacoCommandCatalog.builtIn.descriptors
          .where((MonacoCommandMetadata d) => !d.showInQuickAccess)
          .map((MonacoCommandMetadata d) => d.id)
          .toSet();
      expect(hidden, <String>{
        'editor.action.insertSnippet',
        'editor.action.applyTextEdits',
        'editor.action.dropText',
        // `contrib/gotoSymbol/browser/goToCommands.ts`: these are
        // `CommandsRegistry` commands that take structured arguments
        // (`uri`, `position`, `locations`, `multiple`), so a palette entry
        // cannot run them. Upstream has no palette menu item for them either.
        MonacoViewCommands.goToLocations,
        MonacoViewCommands.peekLocations,
        MonacoViewCommands.findReferences,
        // `goToCommands.ts:743` `GenericGoToLocationAction`: upstream builds it
        // with the `Location[]` it must navigate to, so it needs a command
        // argument as well.
        MonacoViewCommands.goToLocation,
        // `smartSelect.ts` `_executeSelectionRangeProvider`: the internal
        // command behind `vscode.executeSelectionRangeProvider` takes the
        // positions to query, so it cannot run from the palette either.
        MonacoSmartSelectCommands.executeSelectionRangeProvider,
        // `structuralDiff.contribution.ts:17-40` `_executeStructuralDiffProvider`:
        // the internal command behind `vscode.executeStructuralDiffProvider`
        // takes the original/modified resource URIs, so it cannot run from the
        // palette either (upstream has no menu item or keybinding for it).
        MonacoStructuralDiffCommands.executeStructuralDiffProvider,
        // `smartSelect.ts:176` `registerCommandAlias('editor.action.smartSelect.grow',
        // 'editor.action.smartSelect.expand')`: the old id stays a registry
        // alias (same handler) with no palette row of its own.
        'editor.action.smartSelect.grow',
        // `contrib/dropOrPasteInto`: the Escape-bound hide commands only
        // dismiss the post-edit chooser; upstream's quick access lists
        // `EditorAction`s, not these `EditorCommand`s.
        MonacoDropOrPasteCommands.hidePasteWidget,
        MonacoDropOrPasteCommands.hideDropWidget,
        // `contrib/inlineCompletions/browser/model/renameSymbolProcessor.ts`:
        // `registerCommand(renameSymbolCommandId, (source,
        // renameRunnable) => ...)` is an internal command taking the
        // structured `TextModelEditSource` and `RenameSymbolRunnable` pair;
        // its upstream id has no title or palette entry, so a palette row
        // cannot run it.
        MonacoViewCommands.inlineSuggestRenameSymbol,
      });
    });
  });

  group('controller command metadata', () {
    test('commandMetadata and registeredCommandIds agree', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final List<MonacoCommandMetadata> descriptors =
          controller.commandMetadata;
      expect(
        descriptors.map((MonacoCommandMetadata d) => d.id).toSet(),
        controller.registeredCommandIds,
      );
      expect(
        descriptors
            .where((MonacoCommandMetadata d) => d.id == 'undo')
            .single
            .title,
        '撤销',
      );
    });

    test('host command without descriptor is still listed', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      int calls = 0;
      controller.registerCommand('custom.host', (Object? argument) {
        calls++;
      });

      expect(controller.isCommandRegistered('custom.host'), isTrue);
      final MonacoCommandMetadata descriptor = controller.commandMetadata
          .singleWhere((MonacoCommandMetadata d) => d.id == 'custom.host');
      expect(descriptor.title, 'custom.host');
      expect(descriptor.category, '扩展');
      expect(descriptor.when, '!editorReadonly');

      expect(controller.executeCommand('custom.host'), isTrue);
      expect(calls, 1);
    });

    test('host command honours an explicit descriptor', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      const MonacoCommandMetadata descriptor = MonacoCommandMetadata(
        id: 'custom.documented',
        title: '自定义命令',
        category: '扩展',
        aliases: <String>['Custom Command'],
        when: 'editorHasSelection',
      );
      controller.registerCommand(
        'custom.documented',
        (Object? argument) {},
        metadata: descriptor,
      );
      final MonacoCommandMetadata registered = controller.commandMetadata
          .singleWhere(
            (MonacoCommandMetadata d) => d.id == 'custom.documented',
          );
      expect(registered.title, '自定义命令');
      expect(registered.category, '扩展');
      expect(registered.aliases, <String>['Custom Command']);
      expect(registered.when, 'editorHasSelection');
      expect(registered.isAvailable(_context()), isFalse);
    });

    test('mismatched descriptor id is rejected', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      expect(
        () => controller.registerCommand(
          'custom.id',
          (Object? argument) {},
          metadata: const MonacoCommandMetadata(
            id: 'other.id',
            title: 'Other',
            category: '扩展',
          ),
        ),
        throwsArgumentError,
      );
    });

    test('commands whose prerequisite is missing are unregistered', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      expect(
        controller.isCommandRegistered('editor.action.formatDocument'),
        isFalse,
      );
      expect(
        controller.executeCommand('editor.action.formatDocument'),
        isFalse,
      );
      expect(
        controller.commandMetadata.any(
          (MonacoCommandMetadata d) => d.id == 'editor.action.formatDocument',
        ),
        isFalse,
      );
      expect(controller.executeCommand('editor.action.quickCommand'), isFalse);
    });

    test('read-only blocks editing commands but allows navigation', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions().copyWith(readOnly: true),
      );
      addTearDown(controller.dispose);
      expect(controller.executeCommand('undo'), isFalse);
      expect(controller.executeCommand('cursorLeft'), isTrue);
    });
  });

  group('availability and hidden commands', () {
    test('read-only context hides writable commands only', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final List<MonacoCommandMetadata> writable =
          MonacoCommandCatalog.availableCommands(
            _quickAccessCandidates(controller),
            availableIds: _quickAccessIds(controller),
            context: _context(),
          );
      final List<MonacoCommandMetadata> readOnly =
          MonacoCommandCatalog.availableCommands(
            _quickAccessCandidates(controller),
            availableIds: _quickAccessIds(controller),
            context: _context(readOnly: true),
          );
      final Set<String> writableIds = writable
          .map((MonacoCommandMetadata d) => d.id)
          .toSet();
      final Set<String> readOnlyIds = readOnly
          .map((MonacoCommandMetadata d) => d.id)
          .toSet();

      expect(writableIds.contains('undo'), isTrue);
      expect(readOnlyIds.contains('undo'), isFalse);
      expect(readOnlyIds.contains('redo'), isFalse);
      expect(readOnlyIds.contains('cursorLeft'), isTrue);
      expect(readOnlyIds.contains('cursorWordPartLeft'), isTrue);
      expect(
        readOnlyIds.contains('editor.action.toggleOvertypeInsertMode'),
        isTrue,
      );
      expect(readOnlyIds.contains('editor.action.smartSelect.expand'), isTrue);
      expect(
        readOnlyIds.contains(MonacoQuickAccessCommands.quickCommand),
        isTrue,
      );
      expect(readOnlyIds.contains(MonacoQuickAccessCommands.quickHelp), isTrue);
      expect(readOnlyIds.contains('editor.action.applyTextEdits'), isFalse);
      expect(readOnlyIds.contains('editor.action.insertSnippet'), isFalse);
    });

    test('clipboard availability follows read-only writability', () {
      final Set<String> clipboardIds = <String>{
        'editor.action.clipboardCopyAction',
        'editor.action.clipboardCutAction',
        'editor.action.clipboardPasteAction',
      };
      List<MonacoCommandMetadata> visible({required bool readOnly}) =>
          MonacoCommandCatalog.availableCommands(
            MonacoCommandCatalog.builtIn.descriptors,
            availableIds: clipboardIds,
            context: _context(readOnly: readOnly),
          );
      expect(
        visible(readOnly: false).map((MonacoCommandMetadata d) => d.id),
        containsAll(clipboardIds),
      );
      expect(
        visible(readOnly: true).map((MonacoCommandMetadata d) => d.id),
        <String>['editor.action.clipboardCopyAction'],
      );
    });

    test('unavailable ids are filtered out', () {
      final List<MonacoCommandMetadata> visible =
          MonacoCommandCatalog.availableCommands(
            MonacoCommandCatalog.builtIn.descriptors,
            availableIds: <String>{
              'editor.action.formatDocument',
              'cursorLeft',
              MonacoQuickAccessCommands.quickCommand,
            },
            context: _context(),
            includeHidden: true,
          );
      expect(visible.map((MonacoCommandMetadata d) => d.id).toSet(), <String>{
        'cursorLeft',
        MonacoQuickAccessCommands.quickCommand,
        'editor.action.formatDocument',
      });
    });

    test(
      'standalone color picker commands are gated by picker context keys',
      () {
        // `standaloneColorPickerActions.ts` preconditions:
        // `standaloneColorPickerVisible == true` for hide,
        // `standaloneColorPickerFocused == true` for insert.
        final Set<String> ids = <String>{
          MonacoViewCommands.showOrFocusStandaloneColorPicker,
          MonacoViewCommands.hideColorPicker,
          MonacoViewCommands.insertColorWithStandaloneColorPicker,
        };
        List<String> visible(Map<String, Object?> keys) =>
            MonacoCommandCatalog.availableCommands(
              MonacoCommandCatalog.builtIn.descriptors,
              availableIds: ids,
              context: ContextKeyService(keys),
            ).map((MonacoCommandMetadata d) => d.id).toList();

        final List<String> closed = visible(<String, Object?>{});
        expect(closed, <String>[
          MonacoViewCommands.showOrFocusStandaloneColorPicker,
        ]);

        final List<String> openUnfocused = visible(<String, Object?>{
          'standaloneColorPickerVisible': true,
          'standaloneColorPickerFocused': false,
        });
        expect(
          openUnfocused,
          containsAll(<String>[
            MonacoViewCommands.showOrFocusStandaloneColorPicker,
            MonacoViewCommands.hideColorPicker,
          ]),
        );
        expect(
          openUnfocused.contains(
            MonacoViewCommands.insertColorWithStandaloneColorPicker,
          ),
          isFalse,
        );

        final List<String> focused = visible(<String, Object?>{
          'standaloneColorPickerVisible': true,
          'standaloneColorPickerFocused': true,
        });
        expect(
          focused,
          contains(MonacoViewCommands.insertColorWithStandaloneColorPicker),
        );
      },
    );

    test('malformed when expressions make a command unavailable', () {
      const MonacoCommandMetadata broken = MonacoCommandMetadata(
        id: 'broken',
        title: 'Broken',
        category: '扩展',
        when: 'editorReadonly &&',
      );
      expect(broken.isAvailable(_context()), isFalse);
      const MonacoCommandMetadata always = MonacoCommandMetadata(
        id: 'always',
        title: 'Always',
        category: '扩展',
      );
      expect(always.isAvailable(_context(readOnly: true)), isTrue);
    });
  });

  group('search', () {
    late MonacoEditorController controller;
    late List<MonacoCommandMetadata> candidates;

    setUp(() {
      controller = MonacoEditorController(text: 'abc');
      candidates = MonacoCommandCatalog.availableCommands(
        _quickAccessCandidates(controller),
        availableIds: _quickAccessIds(controller),
        context: _context(),
      );
    });

    tearDown(() => controller.dispose());

    List<String> idsFor(
      String query, {
      List<String> recent = const <String>[],
    }) {
      return MonacoCommandCatalog.builtIn
          .search(query, candidates: candidates, recentCommandIds: recent)
          .map((MonacoCommandMetadata d) => d.id)
          .toList();
    }

    test('empty query lists all commands', () {
      expect(idsFor('').length, candidates.length);
    });

    test('filters by Chinese title', () {
      expect(idsFor('转换为大写'), <String>['editor.action.transformToUppercase']);
      expect(idsFor('撤销'), contains('undo'));
      expect(idsFor('添加到下一个'), <String>[
        'editor.action.addSelectionToNextFindMatch',
      ]);
    });

    test('filters by English alias and id, case-insensitively', () {
      // Direct matches rank first. Upstream `AbstractCommandsQuickAccess
      // Provider` additionally appends TF-IDF "similar commands" for filters
      // of >= 3 characters, so the list may contain more rows than the direct
      // matches; the first row is the direct one.
      expect(
        idsFor('TRANSFORM TO UPPERCASE').first,
        'editor.action.transformToUppercase',
      );
      expect(idsFor('cmdpalette'), isEmpty);
      expect(
        idsFor('Command Palette'),
        contains(MonacoQuickAccessCommands.quickCommand),
      );
      expect(
        idsFor('editor.action.transformToKebabcase').first,
        'editor.action.transformToKebabcase',
      );
    });

    test('filters by category', () {
      final List<String> lineOps = idsFor('行操作');
      expect(lineOps, contains('editor.action.deleteLines'));
      expect(lineOps, contains('editor.action.sortLinesAscending'));
      for (final String id in lineOps) {
        expect(
          candidates
              .singleWhere((MonacoCommandMetadata d) => d.id == id)
              .category,
          '行操作',
        );
      }
    });

    test('direct matches require every whitespace-separated term', () {
      final List<MonacoCommandQuickPick> entries = MonacoCommandCatalog.builtIn
          .quickAccessEntries('transform uppercase', candidates: candidates);
      final List<String> direct = <String>[
        for (final MonacoCommandQuickPick pick in entries)
          if (pick.descriptor != null && pick.tfIdfScore == null)
            pick.descriptor!.id,
      ];
      expect(direct, <String>['editor.action.transformToUppercase']);

      // One extra word breaks the direct match; upstream then falls back to
      // the TF-IDF "similar commands" tier (>= 3 characters).
      final List<MonacoCommandQuickPick> extra = MonacoCommandCatalog.builtIn
          .quickAccessEntries(
            'transform uppercase zzz',
            candidates: candidates,
          );
      expect(
        extra.where(
          (MonacoCommandQuickPick pick) =>
              pick.descriptor != null && pick.tfIdfScore == null,
        ),
        isEmpty,
      );
      expect(
        extra
            .where((MonacoCommandQuickPick pick) => pick.tfIdfScore != null)
            .map((MonacoCommandQuickPick pick) => pick.descriptor!.id),
        contains('editor.action.transformToUppercase'),
      );
      expect(idsFor('  撤销  '), contains('undo'));
    });

    test('no match returns an empty list', () {
      expect(idsFor('不存在的命令'), isEmpty);
      expect(idsFor('zzzzz'), isEmpty);
    });

    test('recent commands come first, both with and without a query', () {
      final List<String> all = idsFor('', recent: <String>['redo', 'undo']);
      expect(all.take(2), <String>['redo', 'undo']);
      final List<String> filtered = idsFor(
        '撤销',
        recent: <String>['cursorUndo'],
      );
      expect(filtered.first, 'cursorUndo');
      expect(filtered, contains('undo'));
    });

    test('unregistered commands are never candidates', () {
      // Unregistered/hidden ids never appear as rows, not even through the
      // TF-IDF tier (it only indexes the filtered candidate list).
      expect(
        idsFor('editor.action.formatDocument'),
        isNot(contains('editor.action.formatDocument')),
        reason: 'formatDocument is not registered without a formatting service',
      );
      expect(
        idsFor('editor.action.applyTextEdits'),
        isNot(contains('editor.action.applyTextEdits')),
      );
      expect(
        idsFor('editor.action.insertSnippet'),
        isNot(contains('editor.action.insertSnippet')),
      );
    });
  });

  group('keybinding labels', () {
    test('F1 is mapped to the quick command action', () {
      expect(editorKeyFor(LogicalKeyboardKey.f1), EditorKey.f1);
      expect(
        KeybindingResolver(
          defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
        ).resolve(
          const EditorKeyChord(EditorKey.f1),
          ContextKeyService(<String, Object?>{'editorTextFocus': true}),
        ),
        MonacoQuickAccessCommands.quickCommand,
      );
      expect(
        KeybindingResolver(
          defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
        ).resolve(
          const EditorKeyChord(EditorKey.f1),
          ContextKeyService(<String, Object?>{'editorTextFocus': false}),
        ),
        isNull,
      );
      expect(
        monacoCommandKeybindingLabel(
          MonacoQuickAccessCommands.quickCommand,
          os: MonacoOperatingSystem.linux,
        ),
        'F1',
      );
      expect(
        monacoCommandKeybindingLabel(
          MonacoQuickAccessCommands.quickCommand,
          os: MonacoOperatingSystem.mac,
        ),
        'F1',
      );
    });

    test('platform-specific labels', () {
      expect(
        monacoCommandKeybindingLabel('undo', os: MonacoOperatingSystem.linux),
        'Ctrl+Z',
      );
      expect(
        monacoCommandKeybindingLabel('undo', os: MonacoOperatingSystem.mac),
        '⌘Z',
      );
      expect(
        monacoCommandKeybindingLabel('redo', os: MonacoOperatingSystem.windows),
        'Ctrl+Shift+Z',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.formatDocument',
          os: MonacoOperatingSystem.linux,
        ),
        'Ctrl+Shift+I',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.formatDocument',
          os: MonacoOperatingSystem.mac,
        ),
        '⌥⇧F',
      );
      expect(
        monacoCommandKeybindingLabel(
          'cursorLeft',
          os: MonacoOperatingSystem.linux,
        ),
        '←',
      );
      expect(
        monacoCommandKeybindingLabel(
          'cursorWordPartLeft',
          os: MonacoOperatingSystem.mac,
        ),
        '⌃⌥←',
      );
    });

    test('two-chord bindings are space-separated', () {
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.addCommentLine',
          os: MonacoOperatingSystem.linux,
        ),
        'Ctrl+K Ctrl+C',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.addCommentLine',
          os: MonacoOperatingSystem.mac,
        ),
        '⌘K ⌘C',
      );
    });

    test('unbound commands return null; explicit labels win', () {
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.moveCarretLeftAction',
          os: MonacoOperatingSystem.linux,
        ),
        isNull,
      );
      expect(
        monacoCommandKeybindingLabel(
          MonacoQuickAccessCommands.quickHelp,
          os: MonacoOperatingSystem.linux,
          overrideLabel: '?',
        ),
        '?',
      );
    });

    test('extra keybindings are reflected in labels', () {
      final KeybindingRule hostRule = KeybindingRule(
        const EditorKeyChord(EditorKey.keyP, ctrl: true),
        'custom.host',
      );
      expect(
        monacoCommandKeybindingLabel(
          'custom.host',
          os: MonacoOperatingSystem.linux,
          extraKeybindings: <KeybindingRule>[hostRule],
        ),
        'Ctrl+P',
      );
      expect(
        monacoCommandKeybindingLabel(
          'custom.host',
          os: MonacoOperatingSystem.mac,
          extraKeybindings: <KeybindingRule>[hostRule],
        ),
        '⌃P',
      );
    });
  });

  group('goto line / offset actions', () {
    // `standaloneGotoLineQuickAccess.ts` registers two actions over the same
    // provider: `GotoLineAction` (`editor.action.gotoLine`, prefix `:`,
    // "Go to Line/Column...", Ctrl+G) and `GotoOffsetAction`
    // (`editor.action.gotoOffset`, prefix `::`, "Go to Offset...", no default
    // keybinding).
    test('both standalone goto actions carry upstream metadata', () {
      expect(MonacoViewCommands.gotoLine, 'editor.action.gotoLine');
      expect(MonacoViewCommands.gotoOffset, 'editor.action.gotoOffset');
      expect(MonacoViewCommands.allIds, contains(MonacoViewCommands.gotoLine));
      expect(
        MonacoViewCommands.allIds,
        contains(MonacoViewCommands.gotoOffset),
      );

      final MonacoCommandMetadata line = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.gotoLine)!;
      expect(line.title, '转到行…');
      expect(line.category, '导航');
      expect(line.showInQuickAccess, isTrue);
      expect(line.aliases, contains('Go to Line/Column...'));

      final MonacoCommandMetadata offset = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.gotoOffset)!;
      expect(offset.title, '转到偏移…');
      expect(offset.category, '导航');
      expect(offset.showInQuickAccess, isTrue);
      expect(offset.aliases, contains('Go to Offset...'));
      // Upstream `GotoOffsetAction` has no `kbOpts`.
      expect(
        monacoCommandKeybindingLabel(
          MonacoViewCommands.gotoOffset,
          os: MonacoOperatingSystem.linux,
        ),
        isNull,
      );
    });
  });
}
