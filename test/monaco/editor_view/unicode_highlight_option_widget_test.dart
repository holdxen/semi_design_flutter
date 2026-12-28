// wave169 widget audit tests for `editor.unicodeHighlight` on `SemiCodeEditor`.
//
// Runs against the unmodified `lib/src/monaco/editor_view/semi_code_editor.dart`
// through public controller / widget hooks and existing `@visibleForTesting`
// getters (`unicodeHighlightsForTest`, `unicodeHoverEntriesForTest`,
// `unicodeRuntimeOverridesForTest`).
//
// Upstream references (`bfbf12b35b9`):
//   * `contrib/unicodeHighlighter/browser/unicodeHighlighter.ts:87-133`
//     (`_updateState` banner, `_bannerClosed` onClose and persistence),
//     `:58-61` (`onDidChangeModel` resets `_bannerClosed`), `:135-156`
//     (`_updateHighlighter` hides banner and skips disabled feature),
//     `:266-277` (`hasMore` suppresses decorations even when banner closed),
//     `:494-507` (`Adjust settings` link args and command),
//     `:578-622, 624-712, 735-786, 789-824, 830-833` (command reachability,
//     quick-pick rows and `{key: true}` configuration map writes).
//   * `common/services/unicodeTextModelHighlighter.ts:71-88` (1000 cap).
//   * `common/config/editorOptions.ts:4579-4589` (`validateBooleanMap`).

import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter_commands.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _zwsp = '\u200B'; // ZERO WIDTH SPACE
const String _zwj = '\u200D'; // ZERO WIDTH JOINER
const String _cyrA = '\u0430'; // Cyrillic small letter a (confusable with 'a')

final Finder _banner = find.byKey(
  const ValueKey<String>('unicode-highlight-banner'),
);
final Finder _bannerAction = find.byKey(
  const ValueKey<String>('unicode-highlight-banner-action'),
);
final Finder _bannerClose = find.byKey(
  const ValueKey<String>('unicode-highlight-banner-close'),
);
final Finder _hover = find.byKey(const ValueKey<String>('monaco-hover'));
final Finder _picker = find.byKey(
  const ValueKey<String>('monaco-quick-command'),
);

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required String text,
  String languageId = 'dart',
  Map<String, Object?>? unicodeHighlightOption,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    options: MonacoEditorOptions(
      extraOptions: <String, Object?>{
        'unicodeHighlight': ?unicodeHighlightOption,
      },
    ),
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 720,
          height: 320,
          child: SemiCodeEditor(controller: controller, focusNode: focus),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  await _settleScan(tester);
  return controller;
}

Future<void> _settleScan(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
  await tester.pump();
}

dynamic _state(WidgetTester tester) =>
    tester.state(find.byType(SemiCodeEditor));

List<UnicodeHighlight> _highlights(WidgetTester tester) =>
    (_state(tester).unicodeHighlightsForTest as List<Object?>)
        .cast<UnicodeHighlight>();

Map<String, Object?> _overrides(WidgetTester tester) =>
    Map<String, Object?>.from(
      _state(tester).unicodeRuntimeOverridesForTest as Map<Object?, Object?>,
    );

RenderEditorLine _row(WidgetTester tester, int lineNumber) {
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

Future<void> _hoverColumn(
  WidgetTester tester,
  int column, {
  int lineNumber = 1,
  int pointerId = 1,
}) async {
  final RenderEditorLine row = _row(tester, lineNumber);
  final TestPointer pointer = TestPointer(pointerId, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    pointer.hover(
      row.localToGlobal(
        Offset(row.localOffsetOfColumn(column) + 1, row.size.height / 2),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

void main() {
  group('banner threshold and conditions', () {
    testWidgets(
      '1000 highlights render decorations without banner; 1001 shows banner and hides all',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: 'a${_zwj * 1000}',
        );
        expect(_highlights(tester), hasLength(1000));
        expect(_banner, findsNothing);

        controller.value = 'a${_zwj * 1001}';
        await _settleScan(tester);
        expect(_banner, findsOneWidget);
        // `unicodeHighlighter.ts:267` / `semi_code_editor.dart:9098`: when
        // hasMore is set no unicode highlight decorations are published.
        expect(_highlights(tester), isEmpty);
        expect(
          find.text('This document contains many invisible unicode characters'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'non-basic ASCII overflow banner uses its message/label and action disables nonBasicASCII',
      (WidgetTester tester) async {
        await _pumpEditor(
          tester,
          text: 'é' * 1001,
          unicodeHighlightOption: const <String, Object?>{
            'nonBasicASCII': true,
          },
        );
        expect(_banner, findsOneWidget);
        expect(
          find.text(
            'This document contains many non-basic ASCII unicode characters',
          ),
          findsOneWidget,
        );
        expect(find.text('Disable Non ASCII Highlight'), findsOneWidget);

        await tester.tap(_bannerAction);
        await tester.pump();
        await _settleScan(tester);
        expect(_overrides(tester), <String, Object?>{'nonBasicASCII': false});
        expect(_banner, findsNothing);
        expect(_highlights(tester), isEmpty);
      },
    );

    testWidgets(
      'ambiguous overflow banner runs ambiguous disable action via controller command',
      (WidgetTester tester) async {
        // Sanity-check the pure precondition: an ASCII letter makes the run of
        // Cyrillic а ambiguous under trusted defaults (`nonBasicASCII` off).
        final UnicodeHighlightsResult pure = UnicodeHighlighter().highlight(
          Document.create('a${_cyrA * 1001}'),
        );
        expect(pure.hasMore, isTrue);
        expect(pure.ambiguousCharacterCount, 1001);

        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: 'a${_cyrA * 1001}',
        );
        expect(_banner, findsOneWidget);
        expect(
          find.text('This document contains many ambiguous unicode characters'),
          findsOneWidget,
        );
        expect(find.text('Disable Ambiguous Highlight'), findsOneWidget);

        // Drive the command through the controller registry (same path the
        // banner action invokes).
        expect(
          controller.executeCommand(
            MonacoUnicodeHighlightCommands
                .disableHighlightingOfAmbiguousCharacters,
          ),
          isTrue,
        );
        await _settleScan(tester);
        expect(_overrides(tester), <String, Object?>{
          'ambiguousCharacters': false,
        });
        expect(_banner, findsNothing);
        expect(_highlights(tester), isEmpty);
      },
    );

    testWidgets(
      'closed banner stays closed and decorations stay suppressed until model switch; plaintext disables banner',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: 'a${_zwj * 1001}',
        );
        expect(_banner, findsOneWidget);
        await tester.tap(_bannerClose);
        await tester.pump();
        expect(_banner, findsNothing);

        // Still overflowing after an edit: upstream `_updateState` early-returns
        // on `_bannerClosed`, while `DocumentUnicodeHighlighter._update` still
        // skips `decorations.set` for `info.hasMore` (`unicodeHighlighter.ts:267`).
        controller.value = 'a${_zwj * 1002}';
        await _settleScan(tester);
        expect(_banner, findsNothing);
        expect(_highlights(tester), isEmpty);

        // Model switch (`onDidChangeModel`) resets `_bannerClosed`.
        controller.setModel(Document.create('b${_zwj * 1001}'));
        await _settleScan(tester);
        expect(_banner, findsOneWidget);

        // Switching to a language whose resolved `unicodeHighlight` disables
        // ambiguous+invisible+nonBasic stops the highlighter and hides banner.
        controller.languageId = 'plaintext';
        await _settleScan(tester);
        expect(_banner, findsNothing);
        expect(_highlights(tester), isEmpty);
      },
    );
  });

  group('unicodeHighlight option map consumption on SemiCodeEditor', () {
    testWidgets(
      'allowedCharacters honors only value===true entries in live decorations',
      (WidgetTester tester) async {
        // U+200D at column 2 and U+200B at column 3, both inside ASCII word 'a'.
        await _pumpEditor(
          tester,
          text: 'a$_zwj$_zwsp',
          unicodeHighlightOption: const <String, Object?>{
            'nonBasicASCII': false,
            'ambiguousCharacters': false,
            'invisibleCharacters': true,
            'allowedCharacters': <String, Object?>{
              '\u200D': true,
              '\u200B': false,
            },
          },
        );
        final List<UnicodeHighlight> highlights = _highlights(tester);
        expect(highlights, hasLength(1));
        expect(highlights.single.codePoint, 0x200B);
        expect(highlights.single.range, Range(1, 3, 1, 4));
      },
    );

    testWidgets(
      'setting all three kind switches false disables highlighting and hides banner',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: 'a${_zwj * 1001}',
        );
        expect(_banner, findsOneWidget);

        controller.options = controller.options.copyWith(
          extraOptions: const <String, Object?>{
            'unicodeHighlight': <String, Object?>{
              'nonBasicASCII': false,
              'ambiguousCharacters': false,
              'invisibleCharacters': false,
              // include* stay true to verify they do not keep feature enabled.
              'includeComments': true,
              'includeStrings': true,
            },
          },
        );
        await _settleScan(tester);
        expect(_banner, findsNothing);
        expect(_highlights(tester), isEmpty);
      },
    );
  });

  group('command registry reachability and configuration patches', () {
    testWidgets(
      'the four upstream registerAction2 ids execute and write exact user keys; comment/string ids are quick-pick only',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: 'a$_zwj$_zwsp',
        );
        expect(MonacoUnicodeHighlightCommands.allIds, hasLength(4));
        for (final String id in MonacoUnicodeHighlightCommands.allIds) {
          expect(controller.isCommandRegistered(id), isTrue, reason: id);
        }
        // Upstream never registers these two via registerAction2 (`:830-833`);
        // they run from the ShowExcludeOptions pick rows.
        expect(
          controller.isCommandRegistered(
            MonacoUnicodeHighlightCommands.disableHighlightingInComments,
          ),
          isFalse,
        );
        expect(
          controller.isCommandRegistered(
            MonacoUnicodeHighlightCommands.disableHighlightingInStrings,
          ),
          isFalse,
        );

        // Each disable action writes ONLY its own `unicodeHighlight` subkey false.
        controller.executeCommand(
          MonacoUnicodeHighlightCommands
              .disableHighlightingOfInvisibleCharacters,
        );
        await _settleScan(tester);
        expect(_overrides(tester), <String, Object?>{
          'invisibleCharacters': false,
        });

        controller.executeCommand(
          MonacoUnicodeHighlightCommands
              .disableHighlightingOfNonBasicAsciiCharacters,
        );
        await _settleScan(tester);
        expect(_overrides(tester), <String, Object?>{
          'invisibleCharacters': false,
          'nonBasicASCII': false,
        });
      },
    );

    testWidgets(
      'excludeCharacter accumulates {char: true} map entries across picks like upstream updateValue',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: 'a$_zwsp$_zwj',
        );
        expect(_highlights(tester), hasLength(2));

        for (final (int cp, String charLabel) in <(int, String)>[
          (0x200B, unicodeExcludeCharLabel(0x200B)),
          (0x200D, unicodeExcludeCharLabel(0x200D)),
        ]) {
          expect(
            controller.executeCommand(
              MonacoUnicodeHighlightCommands.showExcludeOptions,
              UnicodeShowExcludeOptionsArgs(
                codePoint: cp,
                reason: const UnicodeInvisibleReason(),
                inComment: false,
                inString: false,
              ),
            ),
            isTrue,
          );
          await tester.pump();
          await tester.pump();
          expect(_picker, findsOneWidget);
          await tester.tap(find.text(charLabel));
          await tester.pump();
          await _settleScan(tester);
        }

        expect(_overrides(tester)['allowedCharacters'], <String, bool>{
          _zwsp: true,
          _zwj: true,
        });
        expect(_highlights(tester), isEmpty);
      },
    );

    testWidgets(
      'excludeLocale row writes allowedLocales map patch via quick pick',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: 'a${_cyrA}b',
        );
        final UnicodeHighlightReason reason = UnicodeHighlighter()
            .highlightReason(_cyrA)!;
        expect(reason, isA<UnicodeAmbiguousReason>());
        final UnicodeAmbiguousReason ambiguous =
            reason as UnicodeAmbiguousReason;
        expect(ambiguous.notAmbiguousInLocales, isNotEmpty);
        final String firstLocale = ambiguous.notAmbiguousInLocales.first;

        expect(
          controller.executeCommand(
            MonacoUnicodeHighlightCommands.showExcludeOptions,
            UnicodeShowExcludeOptionsArgs(
              codePoint: 0x0430,
              reason: reason,
              inComment: false,
              inString: false,
            ),
          ),
          isTrue,
        );
        await tester.pump();
        await tester.pump();

        final String label = unicodeAllowCommonCharactersInLanguageLabel(
          firstLocale,
        );
        expect(find.text(label), findsOneWidget);
        await tester.tap(find.text(label));
        await tester.pump();
        await _settleScan(tester);

        expect(_overrides(tester)['allowedLocales'], <String, bool>{
          firstLocale: true,
        });
        expect(_overrides(tester)['ambiguousCharacters'], isNull);
      },
    );
  });

  group('hover participant rows and Adjust settings action in overlay', () {
    testWidgets(
      'hover over comment highlight exposes ordinal-300 entry with inComment args and quick pick applies disableInComments',
      (WidgetTester tester) async {
        await _pumpEditor(
          tester,
          text: '{"a": "x${_zwsp}y"}\n// c${_zwsp}d',
          languageId: 'json',
          unicodeHighlightOption: const <String, Object?>{
            'nonBasicASCII': false,
            'ambiguousCharacters': false,
            'invisibleCharacters': true,
            'includeComments': true,
            'includeStrings': true,
          },
        );
        expect(_highlights(tester), hasLength(2));

        await _hoverColumn(tester, 5, lineNumber: 2);
        expect(_hover, findsOneWidget);
        final List<Object?> entries =
            _state(tester).unicodeHoverEntriesForTest as List<Object?>;
        expect(entries, hasLength(1));
        final dynamic entry = entries.single;
        expect(entry.ordinal as int, 300);
        expect(entry.range, Range(2, 5, 2, 6));
        final UnicodeShowExcludeOptionsArgs args =
            entry.adjustSettingsArgs as UnicodeShowExcludeOptionsArgs;
        expect(args.codePoint, 0x200B);
        expect(
          args.inComment,
          isTrue,
          reason:
              'wave169: requires the reported semi_code_editor.dart hunk '
              'removing the `if (!resolved.includeComments || '
              '!resolved.includeStrings)` gate around '
              'TokenizedUnicodeHighlightContext in _refreshUnicodeHighlights '
              '(~line 9075); without that hunk context is skipped when both '
              'include flags are true',
        );
        expect(args.inString, isFalse);

        await tester.tap(find.text(unicodeHighlightAdjustSettingsLabel));
        await tester.pump();
        await tester.pump();
        expect(_picker, findsOneWidget);
        expect(
          find.text('Disable highlighting of characters in comments'),
          findsOneWidget,
        );
        expect(
          find.text('Disable highlighting of characters in strings'),
          findsNothing,
        );

        await tester.tap(
          find.text('Disable highlighting of characters in comments'),
        );
        await tester.pump();
        await _settleScan(tester);
        expect(_overrides(tester)['includeComments'], isFalse);
        final List<UnicodeHighlight> remaining = _highlights(tester);
        expect(remaining, hasLength(1));
        expect(remaining.single.range, Range(1, 9, 1, 10));
      },
    );
  });
}
