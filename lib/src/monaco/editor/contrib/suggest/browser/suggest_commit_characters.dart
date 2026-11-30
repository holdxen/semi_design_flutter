// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/browser/suggestCommitCharacters.ts
// (77 lines). Translated 1:1. Do not refactor.
//
// Adaptations: SuggestModel / SuggestWidget / ICodeEditor are opaque carriers
// read structurally; `State` is a local const-enum carrier because suggestModel
// is not ported yet.
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart' show isNonEmptyArray;
import '../../../../base/common/lifecycle.dart' show DisposableStore;
import '../../../common/config/editor_options.dart'
    show EditorOption;
import '../../../common/core/character_classifier.dart' show CharacterSet;

/// 1:1: `export const enum State` (from suggestModel.ts).
class State {
  const State._();
  static const int Idle = 0;
  static const int Manual = 1;
  static const int Auto = 2;
}

/// 1:1: `export class CommitCharacterController`.
class CommitCharacterController {
  CommitCharacterController(
    Object editor,
    Object widget,
    Object model,
    void Function(Object selected) accept,
  ) {
    _disposables.add((model as dynamic).onDidSuggest((Object e) {
      final dynamic de = e;
      final dynamic items = de.completionModel.items;
      if ((items as List).isEmpty) {
        reset();
      }
    }));
    _disposables.add((model as dynamic).onDidCancel((Object e) {
      reset();
    }));

    _disposables.add((widget as dynamic).onDidShow((Object _) => _onItem(
        (widget as dynamic).getFocusedItem() as Object?)));
    _disposables.add((widget as dynamic).onDidFocus((Object e) => _onItem(e)));
    _disposables.add((widget as dynamic).onDidHide((Object _) => reset()));

    _disposables.add((editor as dynamic).onWillType((String text) {
      if (_active != null &&
          !(widget as dynamic).isFrozen() &&
          (model as dynamic).state != State.Idle) {
        final int ch = text.codeUnitAt(text.length - 1);
        if (_active!.$acceptCharacters.has(ch) &&
            (editor as dynamic).getOption(
                EditorOption.acceptSuggestionOnCommitCharacter)) {
          accept(_active!.$item);
        }
      }
    }));
  }

  final DisposableStore _disposables = DisposableStore();

  ({CharacterSet $acceptCharacters, Object $item})? _active;

  void _onItem(Object? selected) {
    if (selected == null ||
        !isNonEmptyArray(
            (selected as dynamic).item.completion.commitCharacters)) {
      // no item or no commit characters
      reset();
      return;
    }

    if (_active != null &&
        identical(_active!.$item, (selected as dynamic).item)) {
      // still the same item
      return;
    }

    // keep item and its commit characters
    final CharacterSet acceptCharacters = CharacterSet();
    for (final Object ch
        in (selected as dynamic).item.completion.commitCharacters as List<Object>) {
      if (ch.toString().isNotEmpty) {
        acceptCharacters.add(ch.toString().codeUnitAt(0));
      }
    }
    _active = (
      $acceptCharacters: acceptCharacters,
      $item: (selected as dynamic).item as Object,
    );
  }

  void reset() {
    _active = null;
  }

  void dispose() {
    _disposables.dispose();
  }
}
