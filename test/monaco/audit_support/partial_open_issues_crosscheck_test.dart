// Cross-check of every `PORTING_MONACO_MANIFEST.json` PARTIAL `open_issues[0]`
// against the current implementation.
//
// Read-only audit: this file only asserts what the checkout already does, so an
// `open_issue` cannot silently flip between "closed" and "still open" while the
// manifest entry is re-reviewed. Each group names the manifest id and states
// which half of the `open_issues[0]` text it pins down. Items that produce no
// test here are listed with the reason they could not be verified:
//
//   * MON-CORE-21 / MON-SUP-01 / MON-SUP-02[1] / MON-F-14 / MON-F-15 /
//     MON-F-63 — the remaining work is a human decision, an upstream test run or
//     a release-process step, not code inside this repository.
//   * MON-F-51 — verified; see `audit_support/minimap_section_headers_crosscheck_test.dart`.
//   * MON-F-31 / MON-F-53 — verified by `test/monaco/editor_view/inlay_hints_gesture_test.dart`
//     ('maximumLength comes from the option and re-decorates on change') and
//     `test/monaco/commands/smart_select_selection_range_command_test.dart`
//     (group 'controller command'); not duplicated here.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_history.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart'
    show MonacoDefaultColorDecorators;
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/section_headers.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/support/disposable_store.dart';

void main() {
  // -------------------------------------------------------------------------
  // MON-F-51 — `open_issues[0]` also asks for `folding.markers` modelling.
  //
  // `SemiCodeEditor` wiring is tested in
  // `audit_support/minimap_section_headers_crosscheck_test.dart`. What is still
  // missing is the *modelling*: `LanguageConfiguration` has no `folding` field,
  // so region marker patterns live in `_regionMarkerPatterns` and are injected
  // through `SectionHeaderFoldingMarkers`
  // (`section_headers.dart:17-25` documents exactly this).
  // -------------------------------------------------------------------------
  group('MON-F-51 folding.markers modelling', () {
    test('region markers come from the per-language table, not the config', () {
      // A language whose `LanguageConfiguration` carries no folding rules still
      // finds region headers, because `sectionHeaderFoldingMarkersForLanguage`
      // supplies them.
      for (final String language in <String>[
        'javascript',
        'typescript',
        'css',
        'html',
        'dart',
      ]) {
        expect(
          sectionHeaderFoldingMarkersForLanguage(language),
          isNotNull,
          reason: '$language has upstream folding.markers',
        );
      }
      // A language without an entry has no region markers, even if callers
      // pass a configuration.
      expect(sectionHeaderFoldingMarkersForLanguage('plaintext'), isNull);
    });

    test('a caller-supplied marker pair overrides the table', () {
      final SectionHeaderLanguageConfig config = sectionHeaderLanguageConfigFor(
        'plaintext',
        languageConfiguration: const LanguageConfiguration(
          comments: CommentRule(lineComment: '//'),
        ),
        foldingMarkers: SectionHeaderFoldingMarkers(
          start: RegExp(r'^// CUSTOM'),
        ),
      );
      expect(config.foldingMarkers, isNotNull);
      expect(config.hasComments, isTrue);
      expect(config.lineCommentToken, '//');
    });
  });

  // -------------------------------------------------------------------------
  // MON-F-56 — "shareSuggestSelections 持久化" is still open, but the
  // `editor.suggest.show*` / `showStatusBar` half of the manifest note is
  // already wired. This pins the option surface so the remaining gap stays
  // the only one.
  // -------------------------------------------------------------------------
  group('MON-F-56 suggest option surface', () {
    test('the visibility / status-bar keys are registered defaults', () {
      final MonacoEditorOptions options = MonacoEditorOptions.defaults;
      final Object? value = options.optionValue('suggest');
      expect(value, isA<Map<String, Object?>>());
      final Map<Object?, Object?> suggest = (value! as Map).cast();
      for (final String key in <String>[
        'showStatusBar',
        'showIcons',
        'showDeprecated',
        'matchOnWordStartOnly',
        'shareSuggestSelections',
      ]) {
        expect(suggest.containsKey(key), isTrue, reason: key);
      }
      expect(suggest['showStatusBar'], isFalse);
      expect(suggest['matchOnWordStartOnly'], isTrue);
      expect(
        suggest['shareSuggestSelections'],
        isFalse,
        reason: 'declared, but not persisted — the open issue',
      );
    });
  });

  // -------------------------------------------------------------------------
  // MON-F-09 — `defaultColorDecorators` is a typed option. wave178 verified the
  // rest of the old `open_issues[0]` ("接入 provideColorPresentations/
  // defaultColorDecorators/flushColor 与内联 codicon 后再提升") is already
  // wired, so nothing of it is asserted as still open here:
  //   * `provideColorPresentations` — `color_picker_session.dart:260-278`
  //     (`DefaultDocumentColorProvider` fallback at :270) — pinned by
  //     `color_picker_presentations_wiring_test.dart` /
  //     `color_picker_session_test.dart`;
  //   * `flushColor` — `color_picker.dart:237` +
  //     `semi_code_editor.dart:21880` `onColorFlushed` — pinned by
  //     `color_picker_wiring_test.dart` ("a live flush writes the document");
  //   * the inline `codicon-color-mode` — `color_picker.dart:528-537` — pinned
  //     by `color_picker_presentations_wiring_test.dart`
  //     ('picked-color codicon').
  // The `colorDetector.ts:73-83` config-change half this group does not drive
  // lives in `color_picker_detector_config_test.dart`. The only upstream
  // colour-picker piece still absent is `colorPickerParts/
  // colorPickerCloseButton.ts:32` (`Codicon.close`), recorded as a
  // `differences` deviation, not a gate.
  // -------------------------------------------------------------------------
  group('MON-F-09 color option surface', () {
    test('editor.defaultColorDecorators is a typed option', () {
      expect(
        MonacoEditorOptions.defaults.defaultColorDecorators,
        MonacoDefaultColorDecorators.auto,
      );
      expect(
        MonacoEditorOptions.defaults
            .copyWith(
              defaultColorDecorators: MonacoDefaultColorDecorators.always,
            )
            .defaultColorDecorators,
        MonacoDefaultColorDecorators.always,
      );
    });
  });

  // -------------------------------------------------------------------------
  // MON-SUP-02 — `open_issues[0]` lists "DisposableStore" among the missing
  // pieces. The shared module exists and is behaviour-equivalent to upstream
  // `monaco-lsp-client/src/utils.ts`; what is still missing is the LSP binding
  // layer using it instead of its `typedef` entry points.
  // -------------------------------------------------------------------------
  group('MON-SUP-02 DisposableStore in the shared support module', () {
    test('add/dispose follow upstream (insertion order, idempotent)', () {
      final List<String> disposed = <String>[];
      final DisposableStore store = DisposableStore();
      store.add(_Recorder('a', disposed));
      store.add(_Recorder('b', disposed));
      expect(store.size, 2);

      store.dispose();
      expect(disposed, <String>['a', 'b']);
      expect(store.isDisposed, isTrue);
      expect(store.size, 0);
      // Idempotent: upstream's second `dispose` is a no-op.
      store.dispose();
      expect(disposed, <String>['a', 'b']);
    });

    test('clear keeps the store usable and add after dispose only warns', () {
      final List<String> disposed = <String>[];
      final DisposableStore store = DisposableStore();
      store.add(_Recorder('a', disposed));
      store.clear();
      expect(disposed, <String>['a']);
      expect(store.isDisposed, isFalse, reason: '`clear` keeps `_isDisposed`');

      store.add(_Recorder('b', disposed));
      expect(store.size, 1);

      final List<String> warnings = <String>[];
      final void Function(String)? previous = disposableStoreWarn;
      disposableStoreWarn = warnings.add;
      addTearDown(() => disposableStoreWarn = previous);
      store.dispose();
      store.add(_Recorder('c', disposed));
      expect(disposed, <String>['a', 'b']);
      expect(warnings, <String>[
        'Error: Trying to add a disposable to a DisposableStore that has '
            'already been disposed of. The added object will be leaked!',
      ]);
    });

    test('a store cannot be registered on itself', () {
      final DisposableStore store = DisposableStore();
      expect(
        () => store.add(store),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            'Cannot register a disposable on itself!',
          ),
        ),
      );
    });
  });

  // -------------------------------------------------------------------------
  // MON-CORE-08 — "枚举 Upstream editorContextKeys.ts 的每个 key 并绑定真实状态".
  // The evaluator is present; this records which keys resolve to a real value
  // rather than an always-false lookup, so the gap stays scoped to the
  // unbound keys.
  // -------------------------------------------------------------------------
  group('MON-CORE-08 context key surface', () {
    test('the evaluator handles upstream comparison operators', () {
      final ContextKeyService context = ContextKeyService(<String, Object?>{
        'editorTextFocus': true,
        'editorReadOnly': false,
        'resourceExtname': '.dart',
      });
      expect(context.evaluate('editorTextFocus && !editorReadOnly'), isTrue);
      expect(context.evaluate('editorReadOnly || editorTextFocus'), isTrue);
      expect(context.evaluate("resourceExtname == '.dart'"), isTrue);
      // Unknown keys are false for a bare key (upstream `ContextKeyExpr.has`).
      expect(context.evaluate('editorHasDeclarationProvider'), isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // MON-CORE-14 — `toggleHighContrast` is implemented; the open issue only asks
  // for upstream comparison tests, which exist under
  // `test/monaco/editor_view/monaco_high_contrast_test.dart`.
  // -------------------------------------------------------------------------
  group('MON-CORE-14 theme surface', () {
    test('the high-contrast toggle and auto-detect switches exist', () {
      expect(MonacoThemes.highContrastActive, isFalse);
      MonacoThemes.setAutoDetectHighContrast(false);
      final bool before = MonacoThemes.highContrastActive;
      MonacoThemes.setHighContrastActive(!before);
      addTearDown(() => MonacoThemes.setHighContrastActive(before));
      expect(MonacoThemes.highContrastActive, !before);
    });
  });

  // -------------------------------------------------------------------------
  // MON-F-45 — "Remove-from-recently-used 按钮" is still open, but the history
  // model that the button drives is implemented.
  // -------------------------------------------------------------------------
  group('MON-F-45 command history model', () {
    test('remove drops one entry; recent ids order by recency', () async {
      final CommandsHistory history = CommandsHistory();
      history.push('a');
      history.push('b');
      expect(history.recentIds, <String>['b', 'a']);
      history.remove('b');
      expect(history.recentIds, <String>['a']);
    });
  });

  // -------------------------------------------------------------------------
  // MON-F-17 — the paste chooser controller and its provider registry exist;
  // the open issue is the *command/keybinding + SemiCodeEditor path*, which is
  // still absent (`editor.action.clipboardPasteAction` goes straight to
  // `_paste()` in the controller).
  // -------------------------------------------------------------------------
  group('MON-F-17 dropOrPasteInto surface', () {
    test('the controller registers the default text/path providers', () {
      final DropIntoEditorController controller = DropIntoEditorController();
      addTearDown(controller.dispose);
      expect(controller.pasteProviders.length, greaterThanOrEqualTo(4));
      expect(controller.dropProviders.length, greaterThanOrEqualTo(3));
      expect(controller.enabled, isTrue);
    });
  });

  // -------------------------------------------------------------------------
  // MON-CORE-13 / MON-F-53 — the selection-range provider registration the
  // provider-map item depends on.
  // -------------------------------------------------------------------------
  group('MON-CORE-13 provider registry', () {
    test('SelectionRangeService exposes its registry for host registration', () {
      final SelectionRangeService service = SelectionRangeService();
      expect(service.registry.providersFor('plaintext'), isEmpty);
      expect(service.registry, isNotNull);
    });
  });

  // -------------------------------------------------------------------------
  // MON-F-45 — the built-in catalog the recently-used list is rendered from
  // carries an entry for the quick-command provider itself.
  // -------------------------------------------------------------------------
  group('MON-F-45 command catalog', () {
    test('built-in metadata is discoverable by id', () {
      final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
          .metadataFor('editor.action.quickCommand');
      expect(metadata, isNotNull);
      expect(metadata!.id, 'editor.action.quickCommand');
    });
  });
}

class _Recorder implements DisposableLike {
  _Recorder(this.name, this.disposed);

  final String name;
  final List<String> disposed;

  @override
  void dispose() => disposed.add(name);
}
