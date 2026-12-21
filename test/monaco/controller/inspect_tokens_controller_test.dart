// Controller state for `editor.action.inspectTokens`.
//
// Upstream `InspectTokensController` (`standalone/browser/inspectTokens`):
//   * `launch()` is a no-op while a widget already exists (the action does not
//     toggle the inspector off);
//   * the widget stops on `onDidChangeModel`, `onDidChangeModelLanguage`,
//     tokenization-registry changes and Escape;
//   * the action has no precondition, so it is available on read-only editors;
//   * the contribution is lazy and the widget is owned by the editor, so a
//     disposed editor leaves no inspector behind.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart'
    show LanguageTokenizationRegistry;
import 'package:semi_design_flutter/src/monaco/languages/json_tokenizer.dart'
    show JsonTokenizer;

MonacoEditorController _controller({
  String text = 'true',
  bool readOnly = false,
  String languageId = 'plaintext',
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    options: readOnly ? MonacoEditorOptions(readOnly: true) : null,
  );
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  group('inspect tokens controller', () {
    test('starts hidden and opens through the command', () {
      final MonacoEditorController controller = _controller();
      expect(controller.inspectTokensVisible, isFalse);
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      expect(
        controller.isCommandRegistered('editor.action.inspectTokens'),
        isTrue,
      );
      expect(controller.executeCommand('editor.action.inspectTokens'), isTrue);
      expect(controller.inspectTokensVisible, isTrue);
      expect(changes, hasLength(1));
      expect(changes.single.inspectTokens, isTrue);
      expect(changes.single.userInitiated, isTrue);
      expect(changes.single.content, isFalse);
      expect(changes.single.selection, isFalse);
    });

    test(
      'running the command while open is a no-op (launch does not toggle)',
      () {
        final MonacoEditorController controller = _controller();
        expect(
          controller.executeCommand('editor.action.inspectTokens'),
          isTrue,
        );
        final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
        controller.addListener(changes.add);
        expect(
          controller.executeCommand('editor.action.inspectTokens'),
          isTrue,
        );
        expect(controller.inspectTokensVisible, isTrue);
        expect(changes, isEmpty);
        controller.showInspectTokens();
        expect(changes, isEmpty);
      },
    );

    test('hideInspectTokens closes once and notifies', () {
      final MonacoEditorController controller = _controller();
      controller.showInspectTokens();
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      controller.hideInspectTokens();
      expect(controller.inspectTokensVisible, isFalse);
      expect(changes, hasLength(1));
      expect(changes.single.inspectTokens, isTrue);
      controller.hideInspectTokens();
      expect(changes, hasLength(1));
    });

    test('changing the language stops the inspector', () {
      final MonacoEditorController controller = _controller(
        languageId: 'plaintext',
      );
      controller.showInspectTokens();
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      controller.languageId = 'json';
      expect(controller.inspectTokensVisible, isFalse);
      expect(changes, hasLength(1));
      expect(changes.single.language, isTrue);
      expect(changes.single.inspectTokens, isTrue);
    });

    test('setting the same language does not close the inspector', () {
      final MonacoEditorController controller = _controller(languageId: 'json');
      controller.showInspectTokens();
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      controller.languageId = 'json';
      expect(controller.inspectTokensVisible, isTrue);
      expect(changes, isEmpty);
    });

    test('works on read-only models (the action has no precondition)', () {
      final MonacoEditorController controller = _controller(readOnly: true);
      expect(controller.executeCommand('editor.action.inspectTokens'), isTrue);
      expect(controller.inspectTokensVisible, isTrue);
      controller.hideInspectTokens();
      expect(controller.inspectTokensVisible, isFalse);
    });

    test('content edits and cursor moves keep the inspector open', () {
      final MonacoEditorController controller = _controller();
      controller.showInspectTokens();
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      controller.applyTextInput(
        'xtrue',
        selectionAnchorOffset: 1,
        selectionExtentOffset: 1,
        closeUndoGroup: true,
      );
      expect(controller.inspectTokensVisible, isTrue);
      expect(changes.any((MonacoEditorChange c) => c.content), isTrue);
      expect(changes.any((MonacoEditorChange c) => c.inspectTokens), isFalse);
      controller.hideInspectTokens();
      expect(controller.inspectTokensVisible, isFalse);
    });

    test('is part of the command metadata and quick-access list', () {
      final MonacoEditorController controller = _controller();
      final List<MonacoCommandMetadata> metadata = controller.commandMetadata;
      final MonacoCommandMetadata descriptor = metadata.firstWhere(
        (MonacoCommandMetadata d) => d.id == 'editor.action.inspectTokens',
      );
      expect(descriptor.title, '检查 Token');
      expect(descriptor.category, '开发');
      expect(descriptor.when, isNull);
      expect(descriptor.showInQuickAccess, isTrue);
    });

    test('a tokenization-registry change stops the inspector '
        '(TokenizationRegistry.onDidChange)', () {
      // `inspectTokens.ts:49`: `this._register(TokenizationRegistry.onDidChange(
      // (e) => this.stop()))` — any tokenization-support change closes the
      // open widget.
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      final MonacoEditorController controller = _controller(languageId: 'json');
      controller.tokenizationRegistry = registry;
      controller.showInspectTokens();
      expect(controller.inspectTokensVisible, isTrue);
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);

      // `register` / `unregister` fire `handleChange([languageId])`.
      registry.register('json', JsonTokenizer());
      expect(controller.inspectTokensVisible, isFalse);
      controller.showInspectTokens();
      expect(controller.inspectTokensVisible, isTrue);
      changes.clear();
      registry.unregister('json');
      expect(controller.inspectTokensVisible, isFalse);
      expect(changes, hasLength(1));
      expect(changes.single.inspectTokens, isTrue);
    });

    test('a registry change while the inspector is closed is a no-op', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      final MonacoEditorController controller = _controller(languageId: 'json');
      controller.tokenizationRegistry = registry;
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      registry.unregister('json'); // nothing registered: no event
      registry.register('json', JsonTokenizer());
      expect(controller.inspectTokensVisible, isFalse);
      expect(changes, isEmpty);
    });

    test('replacing the registry detaches the previous listener', () {
      final LanguageTokenizationRegistry first = LanguageTokenizationRegistry();
      final LanguageTokenizationRegistry second =
          LanguageTokenizationRegistry();
      final MonacoEditorController controller = _controller(languageId: 'json');
      controller.tokenizationRegistry = first;
      controller.tokenizationRegistry = second;
      controller.showInspectTokens();
      // The old registry no longer closes the inspector.
      first.handleChange(<String>['json']);
      expect(controller.inspectTokensVisible, isTrue);
      // The new registry does.
      second.handleChange(<String>['json']);
      expect(controller.inspectTokensVisible, isFalse);
    });

    test('dispose detaches the registry listener', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'true',
      );
      controller.tokenizationRegistry = registry;
      expect(registry.hasChangeListeners, isTrue);
      controller.dispose();
      expect(registry.hasChangeListeners, isFalse);
    });

    test('disposing the controller clears the inspector state', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'true',
      );
      controller.showInspectTokens();
      expect(controller.inspectTokensVisible, isTrue);
      controller.dispose();
      expect(controller.inspectTokensVisible, isFalse);
    });
  });
}
