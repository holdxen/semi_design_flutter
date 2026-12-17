// Upstream-derived tests for the anchorSelect accessibility announcement and
// the `onDidChangeModel` contract (MON-F-01 D3).
//
// Reference: `src/vs/editor/contrib/anchorSelect/browser/anchorSelect.ts`
//   * `setSelectionAnchor` calls `alert(localize('anchorSet',
//     "Anchor set at {0}:{1}", line, column))`;
//   * the controller listens to `editor.onDidChangeModel` and resets the
//     `selectionAnchorSet` context key; the tracked decoration belongs to the
//     old model and disappears with it.
//
// The Dart controller owns the anchor, so the announcement is emitted as a
// controller event; `SemiCodeEditor` forwards it to `onAnnounce` (or
// `SemanticsService.sendAnnouncement` when no host hook is given).
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Future<({MonacoEditorController controller, FocusNode focus})> _pump(
  WidgetTester tester, {
  required String text,
  List<String>? announcements,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 520,
          height: 240,
          child: SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            autofocus: true,
            onAnnounce: announcements?.add,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus);
}

List<String> _renderedLineTexts(WidgetTester tester) => <String>[
  for (final EditorLineWidget widget
      in tester.widgetList<EditorLineWidget>(find.byType(EditorLineWidget)))
    widget.line.text,
];

Future<void> _chord(
  WidgetTester tester, {
  required List<LogicalKeyboardKey> modifiers,
  required LogicalKeyboardKey key,
}) async {
  for (final LogicalKeyboardKey modifier in modifiers) {
    await tester.sendKeyDownEvent(modifier);
  }
  await tester.sendKeyEvent(key);
  for (final LogicalKeyboardKey modifier in modifiers.reversed) {
    await tester.sendKeyUpEvent(modifier);
  }
  await tester.pump();
}

void _testLinux(String description, Future<void> Function(WidgetTester) body) {
  testWidgets(description, (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

void main() {
  _testLinux(
    'anchor commands are announced through the editor accessibility hook',
    (WidgetTester tester) async {
      final List<String> announcements = <String>[];
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pump(tester, text: 'abc\ndef', announcements: announcements);

      env.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 3)),
      ]);
      await tester.pump();

      // Ctrl+K Ctrl+B -> setSelectionAnchor -> aria.alert("Anchor set at 2:3").
      await _chord(
        tester,
        modifiers: <LogicalKeyboardKey>[
          LogicalKeyboardKey.controlLeft,
          LogicalKeyboardKey.keyK,
        ],
        key: LogicalKeyboardKey.keyB,
      );
      expect(env.controller.selectionAnchorSet, isTrue);
      expect(announcements, <String>['Anchor set at 2:3']);

      // Moving the caret and jumping back announces the destination too.
      env.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      env.controller.goToSelectionAnchor();
      await tester.pump();
      expect(env.controller.primarySelection, Selection.collapsed(const Position(2, 3)));
      expect(
        announcements,
        <String>['Anchor set at 2:3', 'Anchor at 2:3'],
      );
    },
  );

  _testLinux(
    'controller.setModel switches the rendered document and clears the anchor',
    (WidgetTester tester) async {
      final List<String> announcements = <String>[];
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pump(tester, text: 'alpha\nbeta', announcements: announcements);
      expect(_renderedLineTexts(tester), containsAll(<String>['alpha', 'beta']));

      env.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      env.controller.setSelectionAnchor();
      await tester.pump();
      expect(env.controller.selectionAnchorSet, isTrue);

      final Document next = Document.create('gamma\ndelta');
      addTearDown(next.dispose);
      env.controller.setModel(next);
      await tester.pump();
      await tester.pump();

      // The projection was rebuilt for the new model.
      final List<String> lines = _renderedLineTexts(tester);
      expect(lines, containsAll(<String>['gamma', 'delta']));
      expect(lines, isNot(contains('alpha')));
      // `onDidChangeModel` resets the anchor and its context key.
      expect(env.controller.selectionAnchorSet, isFalse);
      expect(env.controller.primarySelection, Selection.collapsed(const Position(1, 1)));

      // `selectionAnchorSet` is false in the widget context, so the default
      // Ctrl+K Ctrl+K chord no longer selects from the old anchor.
      await _chord(
        tester,
        modifiers: <LogicalKeyboardKey>[
          LogicalKeyboardKey.controlLeft,
          LogicalKeyboardKey.keyK,
        ],
        key: LogicalKeyboardKey.keyK,
      );
      expect(env.controller.primarySelection, Selection.collapsed(const Position(1, 1)));
      expect(
        env.controller.selectionAnchor,
        isNull,
        reason: 'the anchor belonged to the replaced model',
      );
    },
  );
}
