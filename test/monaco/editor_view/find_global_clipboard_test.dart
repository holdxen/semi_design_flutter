// `editor.find.globalFindClipboard` + `editor.find.history` / `replaceHistory`
// (wave105) — ported from
// `src/vs/editor/contrib/find/browser/findController.ts` and `findWidget.ts`
// (VS Code `bfbf12b35b9`).
//
// Upstream reference:
//   * `findController.ts:441-459` `getGlobalBufferTerm` / `setGlobalBufferTerm`:
//     when `editor.find.globalFindClipboard` is on and the model is not too
//     large for syncing, the shared find-clipboard term comes from
//     `IClipboardService.readFindText` and every search-string change is
//     written back with `writeFindText`.
//   * `findController.ts:347-359` `_start`: with no selection seed and
//     `seedSearchStringFromGlobalClipboard`, the search string is
//     `await getGlobalBufferTerm()`.
//   * `findController.ts:592` `matchFindAction` passes
//     `seedSearchStringFromGlobalClipboard: editor.getOption(
//     EditorOption.find).globalFindClipboard`; `StartFindAction` /
//     `StartFindReplaceAction` pass it too and write the resulting search
//     string back (`:662`, `:699`).
//   * `findWidget.ts:235-243`: `onDidFocusEditorWidget` re-reads
//     `getGlobalBufferTerm()` into the search input while the widget is
//     visible and selects it when it differs.
//   * `findWidget.ts:988-1017`: the find/replace inputs' history is the
//     workspace history only while `history` / `replaceHistory` is
//     `'workspace'`; `'never'` gives an empty history.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/find/find_controller.dart';
import 'package:semi_design_flutter/src/monaco/find/find_start.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/strings.dart'
    show escapeRegExpCharacters;

const ValueKey<String> _searchKey = ValueKey<String>('monaco-find-search');

typedef _Harness = ({
  MonacoEditorController controller,
  FocusNode focus,
});

Future<_Harness> _pumpEditor(
  WidgetTester tester, {
  String text = 'foo bar foo baz',
  MonacoEditorOptions? options,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 500,
          height: 240,
          child: SemiCodeEditor(controller: controller, focusNode: focus),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus);
}

String _searchText(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(_searchKey))
    .controller!
    .text;

void main() {
  setUp(() {
    findTextClipboard.clear();
  });

  group('FindController.getGlobalBufferTerm / setGlobalBufferTerm', () {
    test('is off unless editor.find.globalFindClipboard is on', () {
      final MonacoEditorController editor = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(editor.dispose);
      final FindController find = FindController(editor);
      addTearDown(find.dispose);
      find.setGlobalBufferTerm('abc');
      expect(find.getGlobalBufferTerm(), '');
      expect(findTextClipboard.text, '');
    });

    test('reads and writes the shared buffer when the option is on', () {
      final MonacoEditorController editor = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(
          find: MonacoFindOptions(globalFindClipboard: true),
        ),
      );
      addTearDown(editor.dispose);
      final FindController find = FindController(editor);
      addTearDown(find.dispose);
      // A search-string change goes through `FindController._onStateChanged`
      // (`findController.ts:193-195`).
      find.setSearchString('abc');
      expect(findTextClipboard.text, 'abc');
      expect(find.getGlobalBufferTerm(), 'abc');
    });

    test('prefers the host readFindText / writeFindText callbacks', () {
      String hostText = 'host-term';
      final MonacoEditorController editor = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(
          find: MonacoFindOptions(globalFindClipboard: true),
        ),
      );
      addTearDown(editor.dispose);
      editor.readFindText = () => hostText;
      editor.writeFindText = (String value) => hostText = value;
      final FindController find = FindController(editor);
      addTearDown(find.dispose);
      expect(find.getGlobalBufferTerm(), 'host-term');
      find.setSearchString('xyz');
      expect(hostText, 'xyz');
      // The shared default buffer is untouched while a host callback exists.
      expect(findTextClipboard.text, '');
    });
  });

  group('seedSearchStringFromGlobalClipboard', () {
    test('falls back to the shared term when no selection seed exists', () {
      findTextClipboard.text = 'baz';
      final MonacoEditorController editor = MonacoEditorController(
        text: 'foo bar baz',
        options: MonacoEditorOptions(
          find: MonacoFindOptions(globalFindClipboard: true),
        ),
      );
      addTearDown(editor.dispose);
      editor.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      // `seedSearchStringFromSelection: 'never'` (single + non-empty-only seed
      // = no word fallback, like the widget's `seedMode == never` branch):
      // no selection seed, so the global clipboard term is used
      // (`findController.ts:347-359`).
      const FindStartSeedOptions noSelectionSeed = FindStartSeedOptions(
        seedSearchStringFromSelection: FindSeedSearchString.single,
        seedSearchStringFromNonEmptySelection: true,
        seedSearchStringFromGlobalClipboard: true,
      );
      expect(
        seedSearchStringForFindStart(editor, noSelectionSeed, isRegex: false),
        'baz',
      );
      // A regex state escapes the seeded term (`issue #6149`).
      expect(
        seedSearchStringForFindStart(editor, noSelectionSeed, isRegex: true),
        'baz',
      );
      findTextClipboard.text = 'a(b)';
      expect(
        seedSearchStringForFindStart(editor, noSelectionSeed, isRegex: true),
        escapeRegExpCharacters('a(b)'),
      );
    });

    test('a selection seed wins over the global term', () {
      findTextClipboard.text = 'baz';
      final MonacoEditorController editor = MonacoEditorController(
        text: 'foo bar baz',
        options: MonacoEditorOptions(
          find: MonacoFindOptions(globalFindClipboard: true),
        ),
      );
      addTearDown(editor.dispose);
      editor.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      const FindStartSeedOptions seed = FindStartSeedOptions(
        seedSearchStringFromGlobalClipboard: true,
      );
      expect(
        seedSearchStringForFindStart(editor, seed, isRegex: false),
        'foo',
      );
    });

    test('the global term is ignored when the option is off', () {
      findTextClipboard.text = 'baz';
      final MonacoEditorController editor = MonacoEditorController(
        text: 'foo bar baz',
      );
      addTearDown(editor.dispose);
      editor.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      const FindStartSeedOptions seed = FindStartSeedOptions(
        seedSearchStringFromSelection: FindSeedSearchString.single,
        seedSearchStringFromNonEmptySelection: true,
        seedSearchStringFromGlobalClipboard: true,
      );
      expect(seedSearchStringForFindStart(editor, seed, isRegex: false), isNull);
    });

    test('forOption / matchFindSeedOptions carry the clipboard flag', () {
      expect(
        FindStartSeedOptions.forOption(
          MonacoSeedSearchStringFromSelection.always,
          seedSearchStringFromGlobalClipboard: true,
        )!.seedSearchStringFromGlobalClipboard,
        isTrue,
      );
      expect(
        matchFindSeedOptions(
          MonacoSeedSearchStringFromSelection.always,
          searchStringIsEmpty: true,
          seedSearchStringFromGlobalClipboard: true,
        )!.seedSearchStringFromGlobalClipboard,
        isTrue,
      );
    });
  });

  group('widget: globalFindClipboard', () {
    testWidgets('actions.find seeds the closed widget from the shared term and '
        'writes back', (WidgetTester tester) async {
      findTextClipboard.text = 'baz';
      final _Harness harness = await _pumpEditor(
        tester,
        options: MonacoEditorOptions(
          find: MonacoFindOptions(
            globalFindClipboard: true,
            seedSearchStringFromSelection:
                MonacoSeedSearchStringFromSelection.never,
          ),
        ),
      );
      expect(harness.controller.executeCommand('actions.find'), isTrue);
      await tester.pump();
      expect(_searchText(tester), 'baz');
      // Typing a new term writes the shared term (`setGlobalBufferTerm`
      // runs on every search-string change).
      await tester.enterText(find.byKey(_searchKey), 'foo');
      await tester.pump();
      expect(findTextClipboard.text, 'foo');
    });

    testWidgets('F3 on a hidden widget seeds from the shared term when the '
        'selection does not seed', (WidgetTester tester) async {
      findTextClipboard.text = 'baz';
      final _Harness harness = await _pumpEditor(
        tester,
        options: MonacoEditorOptions(
          find: MonacoFindOptions(
            globalFindClipboard: true,
            seedSearchStringFromSelection:
                MonacoSeedSearchStringFromSelection.never,
          ),
        ),
      );
      harness.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.f3);
      await tester.pump();
      expect(_searchText(tester), 'baz');
      expect(
        harness.controller.primarySelection,
        Selection(1, 13, 1, 16),
      );
    });

    testWidgets('the host readFindText / writeFindText seam drives the '
        'widget', (WidgetTester tester) async {
      String hostText = 'bar';
      final _Harness harness = await _pumpEditor(
        tester,
        options: MonacoEditorOptions(
          find: MonacoFindOptions(
            globalFindClipboard: true,
            seedSearchStringFromSelection:
                MonacoSeedSearchStringFromSelection.never,
          ),
        ),
      );
      harness.controller.readFindText = () => hostText;
      harness.controller.writeFindText = (String value) => hostText = value;
      harness.controller.executeCommand('actions.find');
      await tester.pump();
      expect(_searchText(tester), 'bar');
      await tester.enterText(find.byKey(_searchKey), 'foo');
      await tester.pump();
      expect(hostText, 'foo');
      expect(findTextClipboard.text, '');
    });

    testWidgets('without globalFindClipboard the shared term is neither read '
        'nor written', (WidgetTester tester) async {
      findTextClipboard.text = 'baz';
      final _Harness harness = await _pumpEditor(
        tester,
        options: MonacoEditorOptions(
          find: MonacoFindOptions(
            seedSearchStringFromSelection:
                MonacoSeedSearchStringFromSelection.never,
          ),
        ),
      );
      harness.controller.executeCommand('actions.find');
      await tester.pump();
      expect(_searchText(tester), isEmpty);
      await tester.enterText(find.byKey(_searchKey), 'foo');
      await tester.pump();
      expect(findTextClipboard.text, 'baz');
    });
  });

  group('widget: history / replaceHistory option', () {
    testWidgets('history: never does not record the search history', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(
        tester,
        options: MonacoEditorOptions(
          find: MonacoFindOptions(history: MonacoFindHistory.never),
        ),
      );
      final MonacoEditorController controller = tester
          .widget<SemiCodeEditor>(find.byType(SemiCodeEditor))
          .controller!;
      controller.executeCommand('actions.find');
      await tester.pump();
      await tester.enterText(find.byKey(_searchKey), 'foo');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.enterText(find.byKey(_searchKey), 'bar');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      // Submit records the term into the history only with `'workspace'`;
      // with `'never'` the history stays empty so the history button is a
      // no-op (it must not replace the typed term with an older one).
      await tester.tap(find.bySemanticsLabel('查找历史'));
      await tester.pump();
      expect(_searchText(tester), 'bar');
    });

    testWidgets('history: workspace records and cycles the search history', (
      WidgetTester tester,
    ) async {
      final _Harness harness = await _pumpEditor(tester);
      harness.controller.executeCommand('actions.find');
      await tester.pump();
      await tester.enterText(find.byKey(_searchKey), 'foo');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.enterText(find.byKey(_searchKey), 'bar');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('查找历史'));
      await tester.pump();
      // The history contains 'foo', 'bar'; the first tap (index -1) selects
      // the older term ('foo') when the current input equals the last term.
      expect(_searchText(tester), 'foo');
    });
  });
}
