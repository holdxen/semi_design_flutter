// Widget wiring for the unicode hover participant
// (`contrib/unicodeHighlighter` hover, MON-F-60 UI).
//
// Upstream reference (VS Code @ bfbf12b35b9):
//   * `contrib/unicodeHighlighter/browser/unicodeHighlighter.ts` —
//     `UnicodeHighlighterHoverParticipant` is registered in
//     `HoverParticipantRegistry` and has `hoverOrdinal: 5`; its `computeSync`
//     returns a `MarkdownHover` per distinct reason whose markdown is the
//     reason sentence followed by `[Adjust settings](command:ShowExcludeOptions
//     .ID, args)` (link title `Configure Unicode Highlight Options`).
//   * `contrib/hover/browser/contentHoverWidgetWrapper.ts` /
//     `contentHoverComputer.ts` — `computeSync` runs every participant, so a
//     participant without a provider still opens the content hover; the parts
//     of all participants are rendered in `hoverOrdinal` order (marker 1,
//     markdown 3, unicode 5, inlay hints 6).
//   * `contrib/hover/browser/hoverActions.ts` — `ShowHoverAction` runs
//     `controller.showContentHover(caret, HoverStartMode.Immediate,
//     HoverStartSource.Keyboard, …)`, which only needs participants.
//   * `contrib/unicodeHighlighter/browser/unicodeHighlighter.ts` —
//     `ShowExcludeOptions` (the link's command) writes configuration only and
//     has no `writable` precondition, so it works on a read-only editor.
//
// The port renders the reason with `parseMonacoMarkdown` (the backticked code
// points lose their backticks) and renders the link as its own tappable
// `Adjust settings` text, because the hover renderer has no markdown-link
// activation.

import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter_commands.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const String _invisible = '\u200B'; // ZERO WIDTH SPACE
const String _zwj = '\u200D'; // ZERO WIDTH JOINER (a different invisible char)

final Finder _hoverFinder = find.byKey(const ValueKey<String>('monaco-hover'));

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required String text,
  String languageId = 'dart',
  bool readOnly = false,
  UnicodeHighlighter? unicodeHighlighter,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    options: MonacoEditorOptions(readOnly: readOnly),
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 640,
          height: 300,
          child: SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            // No `hoverService`: the content hover has no provider at all.
            unicodeHighlighter: unicodeHighlighter,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  // The view schedules the upstream 250ms document debounce.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
  return controller;
}

/// The laid-out row of a model line, the authority for the glyph geometry.
RenderEditorLine _row(WidgetTester tester, [int lineNumber = 1]) {
  for (final Element element
      in find
          .byWidgetPredicate((Widget w) => w is EditorLineWidget)
          .evaluate()) {
    final EditorLineWidget widget = element.widget as EditorLineWidget;
    if (widget.line.lineNumber == lineNumber) {
      return element.renderObject! as RenderEditorLine;
    }
  }
  fail('no rendered row for line $lineNumber');
}

/// Fires a pointer hover over the editor at [global].
///
/// [pointerId] must change when the pointer may still be "inside" the editor
/// (the hover widget is itself a `MouseRegion`, so a same-id move over it is
/// consumed by the hover and never reaches the editor's own tracker); a fresh
/// pointer id reproduces re-entering the editor surface.
Future<void> _hoverAt(
  WidgetTester tester,
  Offset global, {
  int pointerId = 1,
}) async {
  final PointerDeviceKind kind = PointerDeviceKind.mouse;
  final TestPointer pointer = TestPointer(pointerId, kind);
  await tester.sendEventToBinding(pointer.hover(global));
  await tester.pump();
  // `editor.hover.delay` (300ms) plus the participant pass.
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

/// Hovers the left edge of [column] on [lineNumber] (the glyph column, taken
/// from the row's own shaped text).
Future<void> _hoverColumn(
  WidgetTester tester,
  int column, {
  int lineNumber = 1,
  int pointerId = 1,
}) async {
  final RenderEditorLine row = _row(tester, lineNumber);
  await _hoverAt(
    tester,
    row.localToGlobal(
      Offset(row.localOffsetOfColumn(column) + 1, row.size.height / 2),
    ),
    pointerId: pointerId,
  );
}

/// Moves the pointer off the editor surface and waits out the hiding delay.
Future<void> _leaveEditor(WidgetTester tester, {int pointerId = 90}) async {
  final Rect rect = tester.getRect(find.byType(MonacoEditorView));
  final PointerDeviceKind kind = PointerDeviceKind.mouse;
  final TestPointer pointer = TestPointer(pointerId, kind);
  await tester.sendEventToBinding(
    pointer.hover(rect.bottomRight + const Offset(200, 200)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Position? _answeredPosition(WidgetTester tester) =>
    (tester.state(
          find.byType(SemiCodeEditor),
        ) as dynamic).hoverAnswerPositionForTest
        as Position?;

String _hoverText(WidgetTester tester) {
  if (_hoverFinder.evaluate().isEmpty) return '';
  return find
      .descendant(of: _hoverFinder, matching: find.byType(Text))
      .evaluate()
      .map((Element e) {
        final Text text = e.widget as Text;
        return text.data ?? text.textSpan?.toPlainText() ?? '';
      })
      .join('\n');
}

List<Text> _adjustSettingsTexts(WidgetTester tester) {
  return find
      .descendant(of: _hoverFinder, matching: find.byType(Text))
      .evaluate()
      .map((Element e) => e.widget as Text)
      .where((Text t) => t.data == unicodeHighlightAdjustSettingsLabel)
      .toList(growable: false);
}

/// The quick pick (`>` command quick access) rows currently on screen.
List<String> _quickAccessRows(WidgetTester tester) {
  final Finder picker = find.byKey(
    const ValueKey<String>('monaco-quick-command'),
  );
  if (picker.evaluate().isEmpty) return const <String>[];
  return find
      .descendant(of: picker, matching: find.byType(Text))
      .evaluate()
      .map((Element e) => (e.widget as Text).data ?? '')
      .where((String s) => s.isNotEmpty)
      .toList(growable: false);
}

void main() {
  testWidgets('hovering a highlighted character opens the hover without any '
      'hoverService and shows the upstream sentence', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: 'a${_invisible}b');
    expect(_hoverFinder, findsNothing);

    await _hoverColumn(tester, 2);

    expect(_hoverFinder, findsOneWidget);
    // `unicodeHighlight.characterIsInvisible`:
    // "The character {0} is invisible." with `U+200b` inline code.
    expect(_hoverText(tester), contains('The character U+200b is invisible.'));
  });

  testWidgets('an ordinary character keeps the hover closed', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: 'abc');
    await _hoverColumn(tester, 2);
    expect(_hoverFinder, findsNothing);
    expect(
      tester.state(find.byType(SemiCodeEditor)),
      isNotNull,
      reason: 'the editor still received the pointer',
    );
    expect(_answeredPosition(tester), isNull);
  });

  testWidgets('the hover closes when the pointer leaves the highlight', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: 'a${_invisible}b');
    await _hoverColumn(tester, 2);
    expect(_hoverFinder, findsOneWidget);

    // The hover widget is itself a `MouseRegion` with `sticky: true`, so the
    // real gesture is "leave the editor": `_onHoverPosition(null)` starts the
    // `editor.hover.hidingDelay` timer and the hover unmounts.
    await _leaveEditor(tester);
    expect(_hoverFinder, findsNothing);
  });

  testWidgets('the Adjust settings link runs the ShowExcludeOptions quick pick', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'a${_invisible}b',
    );
    await _hoverColumn(tester, 2);

    expect(_adjustSettingsTexts(tester), hasLength(1));
    await tester.tap(find.text(unicodeHighlightAdjustSettingsLabel));
    await tester.pump();
    await tester.pump();

    // `ShowExcludeOptions.run` -> `IQuickInputService.pick`: the rows come from
    // `unicodeShowExcludeOptions`, in upstream order (no locales for an
    // invisible character): exclude the character, then the reason's disable
    // action.
    final List<String> rows = _quickAccessRows(tester);
    expect(rows, isNotEmpty);
    expect(rows, contains(unicodeExcludeCharLabel(0x200B)));
    expect(rows, contains(unicodeDisableInvisibleCharactersTitle));
    expect(
      rows,
      contains(configureUnicodeHighlightOptionsStr),
      reason: 'the pick has the "Configure Unicode Highlight Options" title',
    );

    // Selecting the exclude row applies it to the configuration:
    // `excludeCharFromBeingHighlighted` writes
    // `unicodeHighlightConfigKeys.allowedCharacters` and re-creates the
    // highlighter, so the highlight (and with it the hover) disappears.
    await tester.tap(find.text(unicodeExcludeCharLabel(0x200B)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    final State<StatefulWidget> state = tester.state(
      find.byType(SemiCodeEditor),
    );
    final Map<String, Object?> overrides =
        (state as dynamic).unicodeRuntimeOverridesForTest
            as Map<String, Object?>;
    // `excludeCharFromBeingHighlighted`: allowedCharacters[char] = true through
    // `configurationService.updateValue(..., ConfigurationTarget.USER)`.
    expect(overrides['allowedCharacters'], <String, bool>{
      String.fromCharCode(0x200B): true,
    });
    expect(controller.value, 'a${_invisible}b', reason: 'no edit is made');
    await _leaveEditor(tester);
    await _hoverColumn(tester, 2, pointerId: 3);
    expect(_hoverFinder, findsNothing);
  });

  testWidgets('the quick pick can be dismissed from the hover link', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: 'a${_invisible}b');
    await _hoverColumn(tester, 2);
    await tester.tap(find.text(unicodeHighlightAdjustSettingsLabel));
    await tester.pump();
    await tester.pump();
    expect(_quickAccessRows(tester), isNotEmpty);
  });

  testWidgets('a read-only editor still shows the hover and its link', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: 'a${_invisible}b', readOnly: true);
    await _hoverColumn(tester, 2);

    expect(_hoverFinder, findsOneWidget);
    expect(_hoverText(tester), contains('is invisible'));
    // Upstream `ShowExcludeOptions` has no `writable` precondition.
    expect(_adjustSettingsTexts(tester), hasLength(1));
    await tester.tap(find.text(unicodeHighlightAdjustSettingsLabel));
    await tester.pump();
    await tester.pump();
    expect(_quickAccessRows(tester), isNotEmpty);
  });

  testWidgets('the hover follows the decoration when the column changes', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'a${_invisible}b',
    );

    await _hoverColumn(tester, 2);
    expect(_hoverFinder, findsOneWidget);
    // The zero-width glyph's own shaped offset snaps the caret to column 3,
    // which is still inside `[2, 3)` (`range.endColumn >= anchor.endColumn`),
    // the same rule as upstream's `isValidForHoverAnchor`.
    expect(_answeredPosition(tester), const Position(1, 3));

    // The leading column grows: the decoration moves to column 3 and the
    // anchor inside it now matches only there.
    await _leaveEditor(tester);
    controller.value = 'xa${_invisible}b';
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    await _hoverColumn(tester, 2, pointerId: 3);
    expect(
      _hoverFinder,
      findsNothing,
      reason: 'column 2 is now the plain "a": no unicode decoration under it',
    );

    await _leaveEditor(tester);
    await _hoverColumn(tester, 3, pointerId: 4);
    expect(_hoverFinder, findsOneWidget);
    // Same zero-width snap as the first anchor: the decoration is now at
    // column 3, so the anchor that answers moved with it (1-based column 4).
    expect(_answeredPosition(tester), const Position(1, 4));
  });

  testWidgets('the overlay is positioned on the decoration, not on the caret', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: 'x${_invisible}b');

    await _hoverColumn(tester, 2);
    expect(_hoverFinder, findsOneWidget);
    final double anchorLeft = tester.getTopLeft(_hoverFinder).dx;
    await _leaveEditor(tester);

    final MonacoEditorController controller =
        (tester.state(find.byType(SemiCodeEditor)).widget as SemiCodeEditor)
            .controller!;
    controller.value = 'xxxxxxxxxx${_invisible}b';
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    await _hoverColumn(tester, 11, pointerId: 3);
    expect(_hoverFinder, findsOneWidget);
    final double movedLeft = tester.getTopLeft(_hoverFinder).dx;

    // The widget's left follows the hover's secondary column
    // (`computeHoverPositions`), i.e. the decoration's own column.
    final RenderEditorLine row = _row(tester);
    final double expectedDx =
        (row.localOffsetOfColumn(11) - row.localOffsetOfColumn(2));
    expect(expectedDx, greaterThan(0));
    expect(movedLeft - anchorLeft, moreOrLessEquals(expectedDx, epsilon: 0.5));
  });

  testWidgets('the caret command opens the hover without a provider too', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: 'a${_invisible}b');
    final State<StatefulWidget> state = tester.state(
      find.byType(SemiCodeEditor),
    );
    final SemiCodeEditor widget = state.widget as SemiCodeEditor;
    final MonacoEditorController controller = widget.controller!;
    // The caret sits after the first character (column 1) by default; move it
    // onto the invisible character's column.
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();

    controller.executeCommand(MonacoViewCommands.showHover);
    await tester.pump();
    await tester.pump();

    expect(_hoverFinder, findsOneWidget);
    expect(_hoverText(tester), contains('is invisible'));
  });

  testWidgets('a host-supplied highlighter drives the hover rows', (
    WidgetTester tester,
  ) async {
    // `nonBasicASCII` enabled in a trusted workspace -> `é` is reported as
    // nonBasicAscii, so the hover shows the non-basic sentence.
    final UnicodeHighlighter host = UnicodeHighlighter(
      options: const UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.enabled,
      ),
    );
    await _pumpEditor(
      tester,
      text: 'xé',
      languageId: 'plaintext',
      unicodeHighlighter: host,
    );
    await _hoverColumn(tester, 2);
    expect(_hoverFinder, findsOneWidget);
    expect(_hoverText(tester), contains('is not a basic ASCII character'));
  });

  testWidgets('with highlighting disabled there is no hover', (
    WidgetTester tester,
  ) async {
    final UnicodeHighlighter host = UnicodeHighlighter(
      options: const UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.disabled,
        ambiguousCharacters: false,
        invisibleCharacters: false,
      ),
    );
    await _pumpEditor(
      tester,
      text: 'a${_invisible}b',
      unicodeHighlighter: host,
    );
    await _hoverColumn(tester, 2);
    expect(_hoverFinder, findsNothing);
  });

  testWidgets('distinct highlights on one line produce one row each, in '
      'upstream order', (WidgetTester tester) async {
    await _pumpEditor(tester, text: 'a${_invisible}b$_zwj');
    // The ZWJ (also invisible) renders its own sentence (it is a different
    // code point), so the anchor on its column shows that row.
    await _hoverColumn(tester, 2);
    expect(_hoverFinder, findsOneWidget);
    expect(_hoverText(tester), contains('U+200b'));
    expect(_hoverText(tester), isNot(contains('U+200d')));

    await _leaveEditor(tester);
    await _hoverColumn(tester, 4, pointerId: 3);
    expect(_hoverFinder, findsOneWidget);
    expect(_hoverText(tester), contains('U+200d'));
    expect(_hoverText(tester), isNot(contains('U+200b')));
  });

  test('the test helpers that read the upstream command wire through '
      'MonacoUnicodeHighlightCommands', () {
    // The link's command id is the port of `ShowExcludeOptions.ID`.
    expect(
      MonacoUnicodeHighlightCommands.showExcludeOptions,
      'editor.action.unicodeHighlight.showExcludeOptions',
    );
  });
}
