// Upstream-derived widget tests for the wave139 MON-F-54 residuals:
//
//   * `contrib/suggest/browser/suggestOvertypingCapturer.ts:10-74`
//     `OvertypingCapturer`: `suggestModel.onDidTrigger` locks (`:69-72`),
//     `suggestModel.onDidCancel` unlocks (`:74-76`); the snapshot survives
//     typing while the list is open because `onWillType` returns early while
//     locked (`:21-22`), and unlock does not clear it.
//   * `contrib/suggest/browser/suggestModel.ts:316-329,546`: `cancel()` fires
//     `onDidCancel`; `trigger()` fires `onDidTrigger`.
//   * `contrib/suggest/browser/suggestController.ts:357,442,451`: accept calls
//     `model.cancel()` (unlocking) and then passes the capturer explicitly into
//     `snippetController.insert({ overtypingCapturer })`; the snippet resolver
//     still reads the retained snapshot.
//   * `contrib/snippet/browser/snippetVariables.ts:95-137`: `$SELECTION` /
//     `$TM_SELECTED_TEXT` use the overtyped value when the current selection is
//     empty; a multiline value (selection or overtyped info) gets the template
//     indentation adjustment measured from `variable.snippet` (the adjusted
//     template text before the variable).
//   * `contrib/snippet/test/browser/snippetSession.test.ts:700-727`
//     ("Snippet variable text isn't whitespace normalised, #31124") supplies
//     the same multiline '+ tab' case ported in
//     `snippet_multiline_selection_indent_test.dart`.
import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken, LanguageSelector;
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart'
    show SnippetOvertypedInfo;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 760, height: 320, child: child),
    ),
  ),
);

class _ItemsProvider implements CompletionProvider {
  _ItemsProvider(this.items);

  final List<CompletionItem> items;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(items: items);
}

/// A provider whose answer the test completes by hand (for the explicit
/// trigger Loading state).
class _PendingProvider implements CompletionProvider {
  final Completer<CompletionList?> completer = Completer<CompletionList?>();

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) => completer.future;
}

/// Returns one snippet item whose replacement range and `filterText` follow
/// the word at the current caret, like upstream `provideSuggestionItems`'s
/// `defaultRange` recomputed for each request while the user types.
class _DynamicSnippetProvider implements CompletionProvider {
  _DynamicSnippetProvider({
    required this.insertText,
    this.additionalTextEdits = const <MonacoTextEdit>[],
    this.collapsedRange = false,
  });

  final String insertText;
  final List<MonacoTextEdit> additionalTextEdits;

  /// When true the item's `range` is the collapsed caret (an insert-only
  /// suggestion, used to make the main edit's `$SELECTION` selection empty).
  final bool collapsedRange;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    final String line = model.getLineContent(position.lineNumber);
    int start = position.column - 1;
    int index = start;
    while (index > 0) {
      final int c = line.codeUnitAt(index - 1);
      final bool isWord =
          (c >= 0x30 && c <= 0x39) ||
          (c >= 0x41 && c <= 0x5A) ||
          (c >= 0x61 && c <= 0x7A) ||
          c == 0x5F ||
          c == 0x24;
      if (!isWord) break;
      index--;
    }
    final String prefix = line.substring(index, start);
    return CompletionList(
      items: <CompletionItem>[
        CompletionItem(
          label: 'wrap',
          filterText: prefix.isEmpty ? 'wrap' : prefix,
          insertText: insertText,
          range: collapsedRange
              ? Range(
                  position.lineNumber,
                  position.column,
                  position.lineNumber,
                  position.column,
                )
              : Range(
                  position.lineNumber,
                  index + 1,
                  position.lineNumber,
                  position.column,
                ),
          insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
          additionalTextEdits: additionalTextEdits,
        ),
      ],
    );
  }
}

const MonacoQuickSuggestionsOptions _quickSuggestionsOff =
    MonacoQuickSuggestionsOptions(
      other: MonacoQuickSuggestionsValue.off,
      comments: MonacoQuickSuggestionsValue.off,
      strings: MonacoQuickSuggestionsValue.off,
    );

const MonacoQuickSuggestionsOptions _quickSuggestionsOn =
    MonacoQuickSuggestionsOptions(
      other: MonacoQuickSuggestionsValue.on,
      comments: MonacoQuickSuggestionsValue.off,
      strings: MonacoQuickSuggestionsValue.off,
    );

typedef _Harness = ({
  MonacoEditorController controller,
  FocusNode focus,
  CompletionService service,
});

Future<_Harness> _mount(
  WidgetTester tester, {
  required String text,
  required Selection selection,
  required CompletionProvider provider,
  MonacoQuickSuggestionsOptions quickSuggestions = _quickSuggestionsOff,
  bool detectIndentation = true,
  bool insertSpaces = true,
  int tabSize = 4,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(
      wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      readOnly: false,
      quickSuggestions: quickSuggestions,
      quickSuggestionsDelay: 10,
      detectIndentation: detectIndentation,
      insertSpaces: insertSpaces,
      tabSize: tabSize,
    ),
  );
  controller.setSelections(<Selection>[selection]);
  final CompletionService service = CompletionService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: provider,
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        completionService: service,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus, service: service);
}

Future<void> _triggerSuggest(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.space);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Finder get _suggestWidget =>
    find.byKey(const ValueKey<String>('monaco-suggest'));

/// Overtypes `foo` (1,1)-(1,4) with `X` through the controller's platform
/// text-input seam: `onWillType` snapshots `foo` before the edit.
void _overtypeFoo(MonacoEditorController controller) {
  expect(
    controller.applyTextInput(
      'X bar',
      selectionAnchorOffset: 1,
      selectionExtentOffset: 1,
    ),
    isTrue,
  );
}

void main() {
  testWidgets(
    'suggest trigger locks the capturer; typing while the list is open keeps '
    'the overtyped snapshot and accept resolves \$SELECTION from it',
    (WidgetTester tester) async {
      final _Harness harness = await _mount(
        tester,
        text: 'foo bar',
        selection: Selection(1, 1, 1, 4),
        provider: _DynamicSnippetProvider(insertText: r'[$SELECTION]'),
        // Quick suggestions are on like the real editor: typing the second
        // character while the list is open refilters/retriggers the session.
        quickSuggestions: _quickSuggestionsOn,
      );
      final MonacoEditorController controller = harness.controller;
      _overtypeFoo(controller);
      expect(controller.value, 'X bar');
      expect(
        controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value,
        'foo',
      );

      // The overtype's quick-suggest timer triggers the suggest model:
      // `onDidTrigger` locks (`suggestOvertypingCapturer.ts:55-57`).
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump();
      await tester.pump();
      expect(_suggestWidget, findsOneWidget);
      expect(controller.snippetOvertypingCapturer.isLocked, isTrue);

      // Typing a second character while the list is open runs `onWillType`
      // while locked: the collapsed caret would otherwise clear the snapshot.
      expect(
        controller.applyTextInput(
          'XY bar',
          selectionAnchorOffset: 2,
          selectionExtentOffset: 2,
        ),
        isTrue,
      );
      expect(controller.value, 'XY bar');
      expect(controller.snippetOvertypingCapturer.isLocked, isTrue);
      expect(
        controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value,
        'foo',
      );
      // The content change refilters/retriggers the session; wait for the
      // updated item (range covers `XY`) before accepting.
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump();
      await tester.pump();
      expect(_suggestWidget, findsOneWidget);
      expect(controller.snippetOvertypingCapturer.isLocked, isTrue);

      // Accept: upstream `suggestController._insertSuggestion` cancels the
      // model (unlocking) but passes the capturer explicitly to the snippet
      // resolver, which still reads the retained snapshot (the accept
      // snapshot is taken before the insertion edit).
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(controller.value, '[foo] bar');
      expect(controller.snippetOvertypingCapturer.hasCapturedInfo, isTrue);
      expect(controller.snippetOvertypingCapturer.isLocked, isFalse);
      // The accept's programmatic insertion must not overwrite the snapshot
      // with the replaced `XY` range text (upstream's insert is not a
      // keyboard `onWillType`).
      expect(
        controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value,
        'foo',
      );
    },
  );

  testWidgets(
    'Escape cancels the suggest session and unlocks; the next typing with a '
    'collapsed caret clears the overtyped snapshot',
    (WidgetTester tester) async {
      final _Harness harness = await _mount(
        tester,
        text: 'foo bar',
        selection: Selection(1, 1, 1, 4),
        provider: _ItemsProvider(<CompletionItem>[
          CompletionItem(
            label: 'wrap',
            filterText: 'X',
            insertText: r'[$SELECTION]',
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
          ),
        ]),
      );
      final MonacoEditorController controller = harness.controller;
      _overtypeFoo(controller);

      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      expect(controller.snippetOvertypingCapturer.isLocked, isTrue);

      // Escape = `hideSuggestWidget` -> `SuggestModel.cancel` -> onDidCancel.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(_suggestWidget, findsNothing);
      expect(controller.snippetOvertypingCapturer.isLocked, isFalse);
      // Unlocking does not clear the snapshot (`_lastOvertyped` is only reset
      // by a will-type, `suggestOvertypingCapturer.ts:36-41`).
      expect(
        controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value,
        'foo',
      );

      // The next keyboard type is no longer locked; with the collapsed caret
      // it clears the snapshot.
      expect(
        controller.applyTextInput(
          'XYZ bar',
          selectionAnchorOffset: 3,
          selectionExtentOffset: 3,
        ),
        isTrue,
      );
      expect(controller.snippetOvertypingCapturer.isLocked, isFalse);
      expect(controller.snippetOvertypingCapturer.hasCapturedInfo, isFalse);
      await tester.pump();
    },
  );

  testWidgets(
    'a printable key while the list is open keeps the capturer locked through '
    'the text input that follows (upstream refilters, does not cancel)',
    (WidgetTester tester) async {
      final _Harness harness = await _mount(
        tester,
        text: 'foo bar',
        selection: Selection(1, 1, 1, 4),
        provider: _DynamicSnippetProvider(insertText: r'[$SELECTION]'),
        quickSuggestions: _quickSuggestionsOn,
      );
      final MonacoEditorController controller = harness.controller;
      _overtypeFoo(controller);
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump();
      await tester.pump();
      expect(_suggestWidget, findsOneWidget);
      expect(controller.snippetOvertypingCapturer.isLocked, isTrue);

      // The port's suggest key handler drops the stale list on "any other
      // key"; for a printable key the lock must survive so the platform text
      // input that follows does not clear the snapshot in `onWillType`.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyY, character: 'y');
      await tester.pump();
      expect(_suggestWidget, findsNothing);
      expect(controller.snippetOvertypingCapturer.isLocked, isTrue);

      // The text input the printable key produces.
      expect(
        controller.applyTextInput(
          'XY bar',
          selectionAnchorOffset: 2,
          selectionExtentOffset: 2,
        ),
        isTrue,
      );
      expect(
        controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value,
        'foo',
      );
      // The content change schedules/opens a fresh suggest session (locked).
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump();
      await tester.pump();
      expect(_suggestWidget, findsOneWidget);
      expect(controller.snippetOvertypingCapturer.isLocked, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(controller.value, '[foo] bar');
    },
  );

  testWidgets(
    'focus loss dismisses the suggest session and unlocks the capturer',
    (WidgetTester tester) async {
      final _Harness harness = await _mount(
        tester,
        text: 'foo bar',
        selection: Selection(1, 1, 1, 4),
        provider: _ItemsProvider(<CompletionItem>[
          CompletionItem(
            label: 'wrap',
            filterText: 'X',
            insertText: r'[$SELECTION]',
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
          ),
        ]),
      );
      final MonacoEditorController controller = harness.controller;
      _overtypeFoo(controller);
      await _triggerSuggest(tester);
      expect(controller.snippetOvertypingCapturer.isLocked, isTrue);

      harness.focus.unfocus();
      await tester.pump();
      expect(_suggestWidget, findsNothing);
      expect(controller.snippetOvertypingCapturer.isLocked, isFalse);
    },
  );

  testWidgets(
    'an automatic trigger with no items cancels the session and unlocks the '
    'capturer',
    (WidgetTester tester) async {
      final _Harness harness = await _mount(
        tester,
        text: 'foo bar',
        selection: Selection(1, 1, 1, 4),
        provider: _ItemsProvider(const <CompletionItem>[]),
        quickSuggestions: _quickSuggestionsOn,
      );
      final MonacoEditorController controller = harness.controller;
      _overtypeFoo(controller);
      expect(
        controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value,
        'foo',
      );
      // The quick-suggest timer fires; the empty automatic result hides the
      // widget (`isAuto ? State.Hidden : State.Empty`) -> cancel -> unlock.
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump();
      await tester.pump();
      expect(_suggestWidget, findsNothing);
      expect(controller.snippetOvertypingCapturer.isLocked, isFalse);
      expect(controller.snippetOvertypingCapturer.hasCapturedInfo, isTrue);
    },
  );

  testWidgets(
    'disposing the widget releases a suggest lock on a host-owned controller',
    (WidgetTester tester) async {
      final _Harness harness = await _mount(
        tester,
        text: 'foo bar',
        selection: Selection(1, 1, 1, 4),
        provider: _ItemsProvider(<CompletionItem>[
          CompletionItem(
            label: 'wrap',
            filterText: 'X',
            insertText: r'[$SELECTION]',
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
          ),
        ]),
      );
      final MonacoEditorController controller = harness.controller;
      _overtypeFoo(controller);
      await _triggerSuggest(tester);
      expect(controller.snippetOvertypingCapturer.isLocked, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(_suggestWidget, findsNothing);
      expect(controller.snippetOvertypingCapturer.isLocked, isFalse);
    },
  );

  testWidgets(
    'an explicit trigger that answers with no items shows No suggestions., '
    'stays locked, and Escape hides it and unlocks the capturer',
    (WidgetTester tester) async {
      final _Harness harness = await _mount(
        tester,
        text: 'a',
        selection: Selection.collapsed(const Position(1, 2)),
        provider: _ItemsProvider(const <CompletionItem>[]),
      );
      final MonacoEditorController controller = harness.controller;
      expect(
        controller.executeCommand(MonacoViewCommands.triggerSuggest),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('No suggestions.'), findsOneWidget);
      // `onDidTrigger` locked; a manual empty model does not cancel upstream
      // (`SuggestModel._onNewContext` freezes/keeps the manually requested
      // session), so the capturer stays locked while the empty widget shows.
      expect(controller.snippetOvertypingCapturer.isLocked, isTrue);

      // `hideSuggestWidget` is enabled by the widget's visible state; Escape
      // cancels the session, hides the empty widget and unlocks.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.text('No suggestions.'), findsNothing);
      expect(controller.snippetOvertypingCapturer.isLocked, isFalse);
    },
  );

  testWidgets(
    'Escape while an explicit trigger is Loading cancels the request and '
    'unlocks; a late provider answer cannot reopen the widget',
    (WidgetTester tester) async {
      final _PendingProvider provider = _PendingProvider();
      final _Harness harness = await _mount(
        tester,
        text: 'a',
        selection: Selection.collapsed(const Position(1, 2)),
        provider: provider,
      );
      final MonacoEditorController controller = harness.controller;
      expect(
        controller.executeCommand(MonacoViewCommands.triggerSuggest),
        isTrue,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('Loading...'), findsOneWidget);
      expect(controller.snippetOvertypingCapturer.isLocked, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.text('Loading...'), findsNothing);
      expect(controller.snippetOvertypingCapturer.isLocked, isFalse);

      provider.completer.complete(
        CompletionList(
          items: <CompletionItem>[
            CompletionItem(
              label: 'wrap',
              filterText: 'X',
              insertText: r'[$SELECTION]',
              insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(_suggestWidget, findsNothing);
      expect(controller.snippetOvertypingCapturer.isLocked, isFalse);
    },
  );

  testWidgets(
    'an accepted snippet with additionalTextEdits resolves \$SELECTION from '
    'the explicitly passed capturer through the applyEdits factory',
    (WidgetTester tester) async {
      final _Harness harness = await _mount(
        tester,
        text: 'foo bar',
        selection: Selection(1, 1, 1, 4),
        provider: _DynamicSnippetProvider(
          // A collapsed range makes the main snippet edit's selection empty,
          // so `$SELECTION` falls through to the overtyped snapshot
          // (`snippetVariables.ts:95-106`). The additional edit forces the
          // `asSnippet && additions.isNotEmpty` (`applyEdits`) accept path.
          collapsedRange: true,
          insertText: r'[$SELECTION]',
          additionalTextEdits: <MonacoTextEdit>[
            MonacoTextEdit(range: Range(1, 6, 1, 6), newText: '!'),
          ],
        ),
      );
      final MonacoEditorController controller = harness.controller;
      _overtypeFoo(controller);
      await _triggerSuggest(tester);
      expect(controller.snippetOvertypingCapturer.isLocked, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(controller.value, 'X[foo] bar!');
      expect(controller.snippetOvertypingCapturer.hasCapturedInfo, isTrue);
      expect(
        controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value,
        'foo',
      );
      expect(controller.snippetOvertypingCapturer.isLocked, isFalse);
    },
  );

  testWidgets(
    'a multiline overtyped \$SELECTION gets the upstream indentation '
    'adjustment: template tab + unmatched leading whitespace per later line',
    (WidgetTester tester) async {
      // Adapted from `snippetSession.test.ts:700-727` / #31124: the model is
      // `start\n\t\t-one\n\t-two\nend` and the template
      // `<div>\n\t$SELECTION\n</div>`. Overtyping the multiline selection
      // `\t-one\n\t-two` with X captures it with `multiline: true`; after the
      // accept the result has the adjusted template tab on the first value
      // line (3 tabs) and the variable's extra tab on the second (2 tabs, the
      // unmatched part of the template's `\t\t` over the line's `\t`), plus the
      // indented closing `</div>`: the same shape upstream #31124 asserts.
      final _Harness harness = await _mount(
        tester,
        text: 'start\n\t\t-one\n\t-two\nend',
        selection: Selection(2, 2, 3, 6),
        provider: _DynamicSnippetProvider(
          insertText: '<div>\n\t\$SELECTION\n</div>\$0',
        ),
        detectIndentation: false,
        insertSpaces: false,
        tabSize: 4,
      );
      final MonacoEditorController controller = harness.controller;
      final Document model = controller.model;
      final int start = model.getOffsetAt(2, 2);
      final int end = model.getOffsetAt(3, 6);
      final String before = controller.value;
      // Typing `X` over the multiline selection captures `\t-one\n\t-two`
      // with `multiline: true` and collapses the selection at (2,3).
      expect(
        controller.applyTextInput(
          '${before.substring(0, start)}X${before.substring(end)}',
          selectionAnchorOffset: start + 1,
          selectionExtentOffset: start + 1,
        ),
        isTrue,
      );
      expect(controller.value, 'start\n\tX\nend');
      final SnippetOvertypedInfo? info = controller
          .snippetOvertypingCapturer
          .getLastOvertypedInfo(0);
      expect(info?.value, '\t-one\n\t-two');
      expect(info?.multiline, isTrue);

      await _triggerSuggest(tester);
      expect(controller.snippetOvertypingCapturer.isLocked, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(
        controller.value,
        'start\n\t<div>\n\t\t\t-one\n\t\t-two\n\t</div>\nend',
      );
    },
  );

  testWidgets(
    'a single-line overtyped \$SELECTION is not indentation-adjusted',
    (WidgetTester tester) async {
      final _Harness harness = await _mount(
        tester,
        text: 'foo bar',
        selection: Selection(1, 1, 1, 4),
        provider: _DynamicSnippetProvider(
          insertText: '<div>\n\t\$SELECTION\n</div>',
        ),
        detectIndentation: false,
        insertSpaces: false,
        tabSize: 4,
      );
      final MonacoEditorController controller = harness.controller;
      _overtypeFoo(controller);
      await _triggerSuggest(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      // The template's own tab is applied before resolution; the single-line
      // `foo` itself gets no extra whitespace.
      expect(controller.value, '<div>\n\tfoo\n</div> bar');
    },
  );
}
