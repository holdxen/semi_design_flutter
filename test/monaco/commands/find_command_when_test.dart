// `when` conditions of the find commands.
//
// Upstream reference (VS Code `bfbf12b35b9`),
// `src/vs/editor/contrib/find/browser/findController.ts`:
//   * `StartFindAction` (`actions.find`) and `StartFindReplaceAction`
//     (`editor.action.startFindReplaceAction`):
//     `precondition: ContextKeyExpr.or(EditorContextKeys.focus,
//     ContextKeyExpr.has('editorIsOpen'))`. The port is editor-local and has no
//     `editorIsOpen` provider, so `editorFocus` is the equivalent condition.
//   * `NextMatchFindAction` / `PreviousMatchFindAction`
//     (`editor.action.nextMatchFindAction` / `...previousMatchFindAction`),
//     the toggle commands and `StartFindWithSelectionAction`: `precondition:
//     undefined` (they operate while the widget is hidden too).
//   * `ReplaceOneAction`, `ReplaceAllAction`, `SelectAllMatchesAction` and
//     `CloseFindWidgetCommand`: `precondition: CONTEXT_FIND_WIDGET_VISIBLE`
//     (`findWidgetVisible`).
//
// `findController.ts` registers no `editor.action.findNext` /
// `editor.action.findPrevious` ids; the upstream ids are the
// `nextMatchFindAction` / `previousMatchFindAction` pair above.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';

void main() {
  final MonacoCommandCatalog catalog = MonacoCommandCatalog.builtIn;

  String? whenOf(String id) => catalog.metadataFor(id)?.when;

  test('ported find command ids match the upstream FIND_IDS', () {
    expect(MonacoViewCommands.find, 'actions.find');
    expect(MonacoViewCommands.findWithSelection, 'actions.findWithSelection');
    expect(
      MonacoViewCommands.startFindReplace,
      'editor.action.startFindReplaceAction',
    );
    expect(
      MonacoViewCommands.nextMatchFind,
      'editor.action.nextMatchFindAction',
    );
    expect(
      MonacoViewCommands.previousMatchFind,
      'editor.action.previousMatchFindAction',
    );
    expect(MonacoViewCommands.replaceOne, 'editor.action.replaceOne');
    expect(MonacoViewCommands.replaceAll, 'editor.action.replaceAll');
    expect(
      MonacoViewCommands.selectAllMatches,
      'editor.action.selectAllMatches',
    );
    expect(MonacoViewCommands.closeFindWidget, 'closeFindWidget');
    expect(
      MonacoViewCommands.toggleFindCaseSensitive,
      'toggleFindCaseSensitive',
    );
    expect(MonacoViewCommands.toggleFindWholeWord, 'toggleFindWholeWord');
    expect(MonacoViewCommands.toggleFindRegex, 'toggleFindRegex');
    expect(MonacoViewCommands.toggleFindInSelection, 'toggleFindInSelection');
  });

  test('find openers require editorFocus (upstream `focus || editorIsOpen`)', () {
    expect(whenOf('actions.find'), 'editorFocus');
    expect(whenOf('editor.action.startFindReplaceAction'), 'editorFocus');
  });

  test('find navigation and toggle commands have no precondition', () {
    // Upstream `precondition: undefined`: F3 / the toggles start or retarget a
    // find even while the find widget is hidden.
    for (final String id in <String>[
      'editor.action.nextMatchFindAction',
      'editor.action.previousMatchFindAction',
      'actions.findWithSelection',
      'toggleFindCaseSensitive',
      'toggleFindWholeWord',
      'toggleFindRegex',
      'toggleFindInSelection',
    ]) {
      expect(catalog.metadataFor(id), isNotNull, reason: id);
      expect(whenOf(id), isNull, reason: id);
    }
  });

  test('replace/close commands require findWidgetVisible', () {
    for (final String id in <String>[
      'editor.action.replaceOne',
      'editor.action.replaceAll',
      'editor.action.selectAllMatches',
      'closeFindWidget',
    ]) {
      expect(catalog.metadataFor(id), isNotNull, reason: id);
      expect(whenOf(id), 'findWidgetVisible', reason: id);
    }
  });

  test('findWidgetVisible gates the replace commands in the context', () {
    for (final String id in <String>[
      'editor.action.replaceOne',
      'editor.action.replaceAll',
      'editor.action.selectAllMatches',
      'closeFindWidget',
    ]) {
      final String? when = whenOf(id);
      expect(when, isNotNull, reason: id);
      // A fresh context leaves the unknown key false, like upstream's
      // `ContextKeyService`; upstream `RawContextKey` defaults to false.
      expect(ContextKeyService().evaluate(when), isFalse, reason: id);
      final ContextKeyService context = ContextKeyService(
        <String, Object?>{'findWidgetVisible': true},
      );
      expect(context.evaluate(when), isTrue, reason: id);
      context.set('findWidgetVisible', false);
      expect(context.evaluate(when), isFalse, reason: id);
    }
  });
}
