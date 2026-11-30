// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/model/suggestWidgetAdapter.ts @bfbf12b (279 lines). Translated 1:1. Do not refactor.
//
// Adaptations (mechanical only; no refactoring of the source logic):
//   - `ICodeEditor`, `ITextModel`, `CompletionItem` and `SuggestController` are
//     erased interfaces / not-yet-ported modules: they are carried by the
//     narrow structural interfaces below or by `dynamic` handles, and
//     `SuggestController.get` is an injectable hook.
//   - `SnippetSession` (unported) and `observableFromEvent`'s construction are
//     injectable hooks, so the module can be replayed headlessly; the default
//     hooks use the real ported snippet parser / observable implementation.
//   - Listeners that ignore their TS event argument take an optional Dart
//     parameter, matching Dart Emitter delivery.
//   - TS private fields observed by the replay test are public here (Dart
//     library privacy), keeping the original names where possible.
//   - JS `??` maps to Dart `??`; `item.completion.insertTextRules! & 4` maps to
//     a nullable read defaulting to 0.

import 'dart:math' as math;

import '../../../../../base/common/arrays.dart' show compareBy, numberComparator;
import '../../../../../base/common/arrays_find.dart' show findFirstMax;
import '../../../../../base/common/event.dart' show Emitter, Event, eventOnce;
import '../../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../../base/common/observable.dart' show observableFromEvent;
import '../../../../common/core/edits/text_edit.dart' show TextReplacement;
import '../../../../common/core/position.dart' show IPosition, Position;
import '../../../../common/core/range.dart' show Range;
import '../../../../common/languages.dart'
    show CompletionItemInsertTextRule, SelectedSuggestionInfo;
import '../../../snippet/browser/snippet_parser.dart' show SnippetParser;
import '../../../inlineCompletions/browser/model/single_text_edit_helpers.dart'
    show
        ITextModelForSingleTextEditHelpers,
        singleTextEditAugments,
        singleTextRemoveCommonPrefix;

/// 1:1: the erased `ICodeEditor` surface read by this module.
abstract class ICodeEditorForSuggestWidgetAdapter {
  Event<Object> get onKeyDown;
  Event<Object> get onKeyUp;
  Object? getModel();
  Object? getPosition();
}

/// 1:1: the erased `CompletionItem` surface read by this module.
abstract class ICompletionItemForSuggestWidgetAdapter {
  dynamic get completion;
  dynamic get container;
}

/// 1:1: `SuggestController.get(editor)` (unported controller module).
Object? Function(Object editor) suggestControllerGet = (Object editor) => null;

/// 1:1: `new SnippetParser().parse(insertText)`; injectable for replay.
Object Function(String insertText) suggestWidgetParseSnippet =
    (String insertText) => SnippetParser().parse(insertText);

/// 1:1: `SnippetSession.adjustWhitespace(...)` (unported module).
void Function(
  Object model,
  Position position,
  bool trimWhitespace,
  Object snippet,
) snippetSessionAdjustWhitespace = (
  Object model,
  Position position,
  bool trimWhitespace,
  Object snippet,
) {};

/// 1:1: `observableFromEvent(owner, event, getValue)`; injectable for replay.
Object Function(
  Object owner,
  Function event,
  Function getValue,
) suggestWidgetObservableFromEvent = (
  Object owner,
  Function event,
  Function getValue,
) =>
    observableFromEvent<SuggestItemInfo?, Object?>(
      owner,
      event as Event<Object?>,
      getValue as SuggestItemInfo? Function(Object?),
    );

/// 1:1: `export class SuggestWidgetAdaptor extends Disposable`.
class SuggestWidgetAdaptor extends Disposable {
  late final ICodeEditorForSuggestWidgetAdapter editor;
  late final TextReplacement? Function() suggestControllerPreselector;
  late final void Function(SuggestItemInfo item) onWillAccept;

  bool isSuggestWidgetVisible = false;
  bool isShiftKeyPressed = false;
  bool isActive = false;
  SuggestItemInfo? currentSuggestItemInfo;

  SuggestItemInfo? get selectedItem => currentSuggestItemInfo;

  final Emitter<Object?> onDidSelectedItemChangeEmitter =
      Emitter<Object?>();
  late final Event<Object?> onDidSelectedItemChange;

  SuggestWidgetAdaptor(
    ICodeEditorForSuggestWidgetAdapter editor,
    TextReplacement? Function() suggestControllerPreselector,
    void Function(SuggestItemInfo item) onWillAccept,
  ) {
    this.editor = editor;
    this.suggestControllerPreselector = suggestControllerPreselector;
    this.onWillAccept = onWillAccept;
    onDidSelectedItemChange = onDidSelectedItemChangeEmitter.event;

    // See the command acceptAlternativeSelectedSuggestion that is bound to shift+tab
    register(editor.onKeyDown((dynamic e) {
      if ((e as dynamic).shiftKey as bool && !isShiftKeyPressed) {
        isShiftKeyPressed = true;
        update(isActive);
      }
    }));
    register(editor.onKeyUp((dynamic e) {
      if ((e as dynamic).shiftKey as bool && isShiftKeyPressed) {
        isShiftKeyPressed = false;
        update(isActive);
      }
    }));

    final Object? suggestController = suggestControllerGet(editor);
    if (suggestController != null) {
      register((suggestController as dynamic).registerSelector(<String, Object?>{
        'priority': 100,
        'select': (
          Object? model,
          Object? pos,
          List<ICompletionItemForSuggestWidgetAdapter> suggestItems,
        ) {
          final Object? textModel = editor.getModel();
          if (textModel == null) {
            // Should not happen
            return -1;
          }

          final TextReplacement? i = suggestControllerPreselector();
          final TextReplacement? itemToPreselect = i != null
              ? singleTextRemoveCommonPrefix(
                  i,
                  textModel as ITextModelForSingleTextEditHelpers,
                )
              : null;
          if (itemToPreselect == null) {
            return -1;
          }
          final Position position = Position.lift(pos as IPosition);

          final List<_Candidate> candidates = <_Candidate>[];
          for (int index = 0; index < suggestItems.length; index++) {
            final ICompletionItemForSuggestWidgetAdapter suggestItem =
                suggestItems[index];
            final SuggestItemInfo suggestItemInfo = SuggestItemInfo.fromSuggestion(
              suggestController,
              textModel as ITextModelForSingleTextEditHelpers,
              position,
              suggestItem,
              isShiftKeyPressed,
            );
            final TextReplacement suggestItemTextEdit =
                singleTextRemoveCommonPrefix(
              suggestItemInfo.getSingleTextEdit(),
              textModel,
            );
            final bool valid =
                singleTextEditAugments(itemToPreselect, suggestItemTextEdit);
            candidates.add(_Candidate(
              index,
              valid,
              suggestItemTextEdit.text.length,
              suggestItem,
            ));
          }
          candidates.removeWhere((_Candidate item) =>
              !item.valid || item.prefixLength <= 0);

          final _Candidate? result = findFirstMax<_Candidate>(
            candidates,
            compareBy<_Candidate, int>(
              (_Candidate s) => s.prefixLength,
              numberComparator,
            ),
          );
          return result != null ? result.index : -1;
        },
      }));

      bool isBoundToSuggestWidget = false;
      void bindToSuggestWidget() {
        if (isBoundToSuggestWidget) {
          return;
        }
        isBoundToSuggestWidget = true;

        final dynamic widget = (suggestController as dynamic).widget.value;
        register((widget.onDidShow(([dynamic e]) {
          isSuggestWidgetVisible = true;
          update(true);
        })));
        register((widget.onDidHide(([dynamic e]) {
          isSuggestWidgetVisible = false;
          update(false);
        })));
        register((widget.onDidFocus(([dynamic e]) {
          isSuggestWidgetVisible = true;
          update(true);
        })));
      }

      register((eventOnce<Object>(
        (suggestController as dynamic).model.onDidTrigger as Event<Object>,
      ))((dynamic e) {
        bindToSuggestWidget();
      }));

      register(((suggestController as dynamic).onWillInsertSuggestItem as Event<Object>)((
        dynamic e,
      ) {
        final Object? position = editor.getPosition();
        final Object? model = editor.getModel();
        if (position == null || model == null) {
          return null;
        }

        final SuggestItemInfo suggestItemInfo =
            SuggestItemInfo.fromSuggestion(
          suggestController,
          model as ITextModelForSingleTextEditHelpers,
          position as Position,
          (e as dynamic).item as ICompletionItemForSuggestWidgetAdapter,
          isShiftKeyPressed,
        );

        onWillAccept(suggestItemInfo);
        return null;
      }));
    }
    update(isActive);
  }

  void update(bool newActive) {
    final SuggestItemInfo? newInlineCompletion = getSuggestItemInfo();

    if (isActive != newActive ||
        !suggestItemInfoEquals(currentSuggestItemInfo, newInlineCompletion)) {
      isActive = newActive;
      currentSuggestItemInfo = newInlineCompletion;

      onDidSelectedItemChangeEmitter.fire(null);
    }
  }

  SuggestItemInfo? getSuggestItemInfo() {
    final Object? suggestController = suggestControllerGet(editor);
    if (suggestController == null || !isSuggestWidgetVisible) {
      return null;
    }

    final Object? focusedItem =
        (suggestController as dynamic).widget.value.getFocusedItem() as Object?;
    final Object? position = editor.getPosition();
    final Object? model = editor.getModel();

    if (focusedItem == null || position == null || model == null) {
      return null;
    }

    return SuggestItemInfo.fromSuggestion(
      suggestController,
      model as ITextModelForSingleTextEditHelpers,
      position as Position,
      (focusedItem as dynamic).item as ICompletionItemForSuggestWidgetAdapter,
      isShiftKeyPressed,
    );
  }

  void stopForceRenderingAbove() {
    final Object? suggestController = suggestControllerGet(editor);
    (suggestController as dynamic)?.stopForceRenderingAbove();
  }

  void forceRenderingAbove() {
    final Object? suggestController = suggestControllerGet(editor);
    (suggestController as dynamic)?.forceRenderingAbove();
  }
}

/// 1:1: `export class SuggestItemInfo`.
class SuggestItemInfo {
  /// 1:1: `SuggestItemInfo.fromSuggestion`.
  static SuggestItemInfo fromSuggestion(
    Object suggestController,
    ITextModelForSingleTextEditHelpers model,
    Position position,
    ICompletionItemForSuggestWidgetAdapter item,
    bool toggleMode,
  ) {
    String insertText = item.completion.insertText as String;
    bool isSnippetText = false;
    final Object? insertTextRules = item.completion.insertTextRules;
    if (insertTextRules != null &&
        ((insertTextRules as int) &
                CompletionItemInsertTextRule.InsertAsSnippet) !=
            0) {
      final Object snippet = suggestWidgetParseSnippet(insertText);
      final int childrenLength = (snippet as dynamic).children.length as int;
      if (childrenLength < 100) {
        // Adjust whitespace is expensive.
        snippetSessionAdjustWhitespace(model, position, true, snippet);
      }

      insertText = snippet.toString();
      isSnippetText = true;
    }

    final dynamic info =
        (suggestController as dynamic).getOverwriteInfo(item, toggleMode);
    final int overwriteBefore = info.overwriteBefore as int;
    final int overwriteAfter = info.overwriteAfter as int;

    return SuggestItemInfo(
      Range.fromPositions(
        position.delta(deltaColumn: -overwriteBefore),
        end: position.delta(
          deltaColumn: math.max(overwriteAfter, 0),
        ),
      ),
      insertText,
      item.completion.kind as int,
      isSnippetText,
      (item.container.incomplete as bool?) ?? false,
    );
  }

  SuggestItemInfo(
    this.range,
    this.insertText,
    this.completionItemKind,
    this.isSnippetText,
    this.listIncomplete,
  );

  final Range range;
  final String insertText;
  final int completionItemKind;
  final bool isSnippetText;
  final bool listIncomplete;

  bool equals(SuggestItemInfo other) {
    return range.equalsRange(other.range) &&
        insertText == other.insertText &&
        completionItemKind == other.completionItemKind &&
        isSnippetText == other.isSnippetText;
  }

  SelectedSuggestionInfo toSelectedSuggestionInfo() {
    return SelectedSuggestionInfo(
      range,
      insertText,
      completionItemKind,
      isSnippetText,
    );
  }

  TextReplacement getSingleTextEdit() => TextReplacement(range, insertText);
}

/// 1:1: `function suggestItemInfoEquals`.
bool suggestItemInfoEquals(
  SuggestItemInfo? a,
  SuggestItemInfo? b,
) {
  if (identical(a, b)) {
    return true;
  }
  if (a == null || b == null) {
    return false;
  }
  return a.equals(b);
}

/// 1:1: `interface` used by the selector's mapped candidates.
class _Candidate {
  _Candidate(this.index, this.valid, this.prefixLength, this.suggestItem);

  final int index;
  final bool valid;
  final int prefixLength;
  final ICompletionItemForSuggestWidgetAdapter suggestItem;
}

/// 1:1: `export class ObservableSuggestWidgetAdapter extends Disposable`.
class ObservableSuggestWidgetAdapter extends Disposable {
  late final SuggestWidgetAdaptor suggestWidgetAdaptor;
  late final Object selectedItem;

  ObservableSuggestWidgetAdapter(
    Object editorObs,
    void Function(SuggestItemInfo item) handleSuggestAccepted,
    TextReplacement? Function() suggestControllerPreselector,
  ) {
    suggestWidgetAdaptor = register(SuggestWidgetAdaptor(
      (editorObs as dynamic).editor as ICodeEditorForSuggestWidgetAdapter,
      () {
        (editorObs as dynamic).forceUpdate();
        return suggestControllerPreselector();
      },
      (SuggestItemInfo item) {
        (editorObs as dynamic).forceUpdate((Object? tx) {
          /** @description InlineCompletionsController.handleSuggestAccepted */
          handleSuggestAccepted(item);
        });
      },
    ));
    selectedItem = suggestWidgetObservableFromEvent(
      this,
      (Object? cb) {
        return suggestWidgetAdaptor.onDidSelectedItemChange(([dynamic e]) {
          (editorObs as dynamic).forceUpdate((Object? tx) {
            (cb as void Function())();
          });
        });
      },
      (Object? arg) => suggestWidgetAdaptor.selectedItem,
    );
  }

  void stopForceRenderingAbove() {
    suggestWidgetAdaptor.stopForceRenderingAbove();
  }

  void forceRenderingAbove() {
    suggestWidgetAdaptor.forceRenderingAbove();
  }
}
