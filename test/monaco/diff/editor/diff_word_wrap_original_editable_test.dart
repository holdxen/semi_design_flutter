// Integration: `Monaco.createDiffEditor` options reach the diff widgets.
//
// * `diffEditor.diffWordWrap` is applied to the inner editors as upstream
//   `wordWrapOverride1` (`off` / `on`; `inherit` keeps the editor's
//   `wordWrap`). `EditableDiffEditor` renders its panes with `SemiCodeEditor`,
//   which honours the controller's `wordWrap`, so wrapping is observable in
//   the view model's view-line count.
// * `diffEditor.originalEditable` / `editor.readOnly` decide which pane accepts
//   an edit (`DiffEditorEditors`: original readOnly = !originalEditable;
//   modified readOnly = editor.readOnly). `applyTextInput` refuses changes on a
//   read-only controller, mirroring upstream `ReadOnlyEditAttempt`.
//
// The read-only `SemiDiffEditor` does not wrap long lines (fixed-row
// `DiffPane` without a wrap projection); see the class comment there.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

import 'editable_diff_test_helpers.dart';

String _longLine() => List<String>.filled(80, 'word').join(' ');

Widget _host(Widget child) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 700, height: 400, child: child),
  ),
);

void main() {
  setUp(() {
    clearFontMeasurementCache();
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.physicalSize = const Size(1200, 900);
    view.devicePixelRatio = 1.0;
  });
  tearDown(() {
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
    clearFontMeasurementCache();
  });

  Future<MonacoDiffEditor> pumpDiff(
    WidgetTester tester, {
    required MonacoEditorOptions editorOptions,
    required DiffEditorOptions diffOptions,
    String? originalText,
    String? modifiedText,
  }) async {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);
    final MonacoModel original = monaco.createModel(
      id: 'original.txt',
      text: originalText ?? 'a\n${_longLine()}\nend',
    );
    final MonacoModel modified = monaco.createModel(
      id: 'modified.txt',
      text: modifiedText ?? 'b\n${_longLine()}\nend',
    );
    final MonacoDiffEditor diff = monaco.createDiffEditor(
      original: original,
      modified: modified,
      options: editorOptions,
      diffOptions: diffOptions,
    );
    await tester.pumpWidget(
      _host(
        EditableDiffEditor(
          originalController: diff.originalController,
          modifiedController: diff.modifiedController,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return diff;
  }

  group('diffWordWrap reaches the editable diff panes', () {
    testWidgets('on overrides the editor wordWrap (off) and wraps both panes', (
      WidgetTester tester,
    ) async {
      final MonacoDiffEditor diff = await pumpDiff(
        tester,
        editorOptions: MonacoEditorOptions(wordWrap: MonacoWordWrap.off),
        diffOptions: DiffEditorOptions(diffWordWrap: DiffWordWrap.on),
      );
      expect(diff.originalController.options.wordWrap, MonacoWordWrap.on);
      expect(diff.modifiedController.options.wordWrap, MonacoWordWrap.on);

      // 3 model lines; the long line wraps into several view lines.
      for (final int pane in <int>[0, 1]) {
        expect(
          editableDiffLayoutAt(tester, pane).viewLineCount,
          greaterThan(3),
          reason: 'pane $pane should wrap when diffWordWrap is on',
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('inherit keeps editor wordWrap: off does not wrap', (
      WidgetTester tester,
    ) async {
      final MonacoDiffEditor diff = await pumpDiff(
        tester,
        editorOptions: MonacoEditorOptions(wordWrap: MonacoWordWrap.off),
        diffOptions: DiffEditorOptions(),
      );
      expect(diff.originalController.options.wordWrap, MonacoWordWrap.off);
      expect(diff.modifiedController.options.wordWrap, MonacoWordWrap.off);
      expect(editableDiffLayoutAt(tester, 0).viewLineCount, 3);
      expect(editableDiffLayoutAt(tester, 1).viewLineCount, 3);
      expect(tester.takeException(), isNull);
    });

    testWidgets('inherit + editor wordWrap: on wraps', (
      WidgetTester tester,
    ) async {
      final MonacoDiffEditor diff = await pumpDiff(
        tester,
        editorOptions: MonacoEditorOptions(wordWrap: MonacoWordWrap.on),
        diffOptions: DiffEditorOptions(),
      );
      expect(diff.originalController.options.wordWrap, MonacoWordWrap.on);
      expect(diff.modifiedController.options.wordWrap, MonacoWordWrap.on);
      expect(editableDiffLayoutAt(tester, 0).viewLineCount, greaterThan(3));
      expect(editableDiffLayoutAt(tester, 1).viewLineCount, greaterThan(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('off overrides the editor wordWrap (on) and does not wrap', (
      WidgetTester tester,
    ) async {
      final MonacoDiffEditor diff = await pumpDiff(
        tester,
        editorOptions: MonacoEditorOptions(wordWrap: MonacoWordWrap.on),
        diffOptions: DiffEditorOptions(diffWordWrap: DiffWordWrap.off),
      );
      expect(diff.originalController.options.wordWrap, MonacoWordWrap.off);
      expect(diff.modifiedController.options.wordWrap, MonacoWordWrap.off);
      expect(editableDiffLayoutAt(tester, 0).viewLineCount, 3);
      expect(editableDiffLayoutAt(tester, 1).viewLineCount, 3);
      expect(tester.takeException(), isNull);
    });
  });

  group('originalEditable / readOnly on the editable diff', () {
    testWidgets('default: original is read-only, modified accepts edits', (
      WidgetTester tester,
    ) async {
      final MonacoDiffEditor diff = await pumpDiff(
        tester,
        editorOptions: MonacoEditorOptions(readOnly: false),
        diffOptions: DiffEditorOptions(),
        originalText: 'a\nc',
        modifiedText: 'a\nb\nc',
      );
      expect(
        diff.originalController.applyTextInput(
          'xa\nc',
          selectionAnchorOffset: 1,
          selectionExtentOffset: 1,
        ),
        isFalse,
      );
      expect(diff.originalController.value, 'a\nc');

      expect(
        diff.modifiedController.applyTextInput(
          'xa\nb\nc',
          selectionAnchorOffset: 1,
          selectionExtentOffset: 1,
        ),
        isTrue,
      );
      expect(diff.modifiedController.value, startsWith('xa'));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'originalEditable: true makes the original writable; readOnly still '
      'blocks the modified pane',
      (WidgetTester tester) async {
        final MonacoDiffEditor diff = await pumpDiff(
          tester,
          editorOptions: MonacoEditorOptions(readOnly: true),
          diffOptions: DiffEditorOptions(originalEditable: true),
          originalText: 'a\nc',
          modifiedText: 'a\nb\nc',
        );
        expect(diff.originalController.readOnly, isFalse);
        expect(diff.modifiedController.readOnly, isTrue);

        expect(
          diff.originalController.applyTextInput(
            'xa\nc',
            selectionAnchorOffset: 1,
            selectionExtentOffset: 1,
          ),
          isTrue,
        );
        expect(diff.originalController.value, startsWith('xa'));

        expect(
          diff.modifiedController.applyTextInput(
            'xa\nb\nc',
            selectionAnchorOffset: 1,
            selectionExtentOffset: 1,
          ),
          isFalse,
        );
        expect(diff.modifiedController.value, 'a\nb\nc');
        expect(tester.takeException(), isNull);
      },
    );
  });
}
