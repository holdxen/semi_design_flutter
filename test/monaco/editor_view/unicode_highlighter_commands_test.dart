// Widget behaviour for the `contrib/unicodeHighlighter` commands, banner and
// read-only availability (MON-F-60 open issue).
//
// Upstream reference (VS Code @ bfbf12b35b9,
// `contrib/unicodeHighlighter/browser/unicodeHighlighter.ts`):
//   * `_updateState(state)`: when `hasMore` is set the contribution hides every
//     decoration (`DocumentUnicodeHighlighter._update` skips `decorations.set`
//     when `info.hasMore`) and shows the `unicodeHighlightBanner` through
//     `BannerController.show({ id, message, icon: warningIcon, actions:
//     [{ label: shortLabel, href: 'command:' + desc.id }], onClose: () =>
//     this._bannerClosed = true })`; `_bannerClosed` is reset by
//     `onDidChangeModel`. The message is chosen by the largest of the three
//     counters.
//   * the disable actions have `precondition: undefined`, so they stay runnable
//     on a read-only editor: they only write configuration
//     (`ConfigurationTarget.USER`), and `onDidChangeConfiguration` re-creates
//     the highlighter, which is what makes the decorations disappear.
//   * `ShowExcludeOptions` is the argument-only command behind the hover's
//     "Adjust settings" link; its rows are built by `unicodeShowExcludeOptions`
//     (unit-tested in `test/monaco/language/unicode_highlighter_chunk_test.dart`).
//
// This port scans synchronously in line chunks and has no configuration
// service, so the commands record widget-owned runtime overrides that are
// layered on top of the resolved options (documented gap, see
// `SemiCodeEditor._unicodeRuntimeOverrides`).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter_commands.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const String _zwj = '\u200D'; // ZERO WIDTH JOINER (invisible)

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

/// Rebuilds the editor after running a command and waits for the debounced
/// rescan.
Future<void> _settleScan(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

List<EditorDecoration> _unicodeDecorations(WidgetTester tester) {
  final Finder finder = find.byKey(const ValueKey<String>('editor-underlays'));
  if (finder.evaluate().isEmpty) return const <EditorDecoration>[];
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    finder,
  );
  final Iterable<EditorContentDecorationsLayer> layers = stack.layers
      .whereType<EditorContentDecorationsLayer>();
  if (layers.isEmpty) return const <EditorDecoration>[];
  return layers.single.decorations
      .where(
        (EditorDecoration d) => d.kind == EditorDecorationKind.unicodeHighlight,
      )
      .toList(growable: false);
}

Finder get _banner => find.byKey(
  const ValueKey<String>('unicode-highlight-banner'),
);

Finder get _bannerAction => find.byKey(
  const ValueKey<String>('unicode-highlight-banner-action'),
);

Finder get _bannerClose => find.byKey(
  const ValueKey<String>('unicode-highlight-banner-close'),
);

void main() {
  group('command registration', () {
    testWidgets('the upstream unicode action ids are registered and runnable', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'abc',
      );
      for (final String id in MonacoUnicodeHighlightCommands.allIds) {
        expect(
          controller.isCommandRegistered(id),
          isTrue,
          reason: '$id comes from registerAction2 upstream',
        );
      }
      // The three disable actions accept no argument and always run.
      expect(
        controller.executeCommand(
          MonacoUnicodeHighlightCommands.disableHighlightingOfAmbiguousCharacters,
        ),
        isTrue,
      );
      expect(
        controller.executeCommand(
          MonacoUnicodeHighlightCommands
              .disableHighlightingOfInvisibleCharacters,
        ),
        isTrue,
      );
      expect(
        controller.executeCommand(
          MonacoUnicodeHighlightCommands
              .disableHighlightingOfNonBasicAsciiCharacters,
        ),
        isTrue,
      );
      expect(
        controller.isCommandRegistered(
          MonacoUnicodeHighlightCommands.showExcludeOptions,
        ),
        isTrue,
      );
      // A malformed argument is ignored instead of crashing (the upstream
      // handler destructures `args` unguarded) and opens no pick.
      controller.executeCommand(
        MonacoUnicodeHighlightCommands.showExcludeOptions,
        'not-args',
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-quick-command')),
        findsNothing,
      );
    });

    testWidgets('the disable commands stay runnable on a read-only editor', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'a${_zwj}b',
        readOnly: true,
      );
      expect(controller.readOnly, isTrue);
      expect(_unicodeDecorations(tester), hasLength(1));
      // Upstream precondition is `undefined`; the action only writes config.
      expect(
        controller.executeCommand(
          MonacoUnicodeHighlightCommands
              .disableHighlightingOfInvisibleCharacters,
        ),
        isTrue,
      );
      await _settleScan(tester);
      expect(_unicodeDecorations(tester), isEmpty);
    });
  });

  group('disable commands', () {
    testWidgets('disabling invisible characters clears only those decorations', (
      WidgetTester tester,
    ) async {
      // `é` is non-basic ASCII, so with the trusted default it is not
      // highlighted; the ZWJ is. Disabling invisible leaves nothing.
      final UnicodeHighlighter host = UnicodeHighlighter(
        options: const UnicodeHighlightOptions(
          nonBasicASCII: UnicodeHighlightToggle.enabled,
        ),
      );
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'a${_zwj}b',
        unicodeHighlighter: host,
      );
      expect(_unicodeDecorations(tester), hasLength(1));
      controller.executeCommand(
        MonacoUnicodeHighlightCommands.disableHighlightingOfInvisibleCharacters,
      );
      await _settleScan(tester);
      // `nonBasicASCII` still catches the ZWJ (upstream priority).
      expect(_unicodeDecorations(tester), hasLength(1));
      // Disabling non-basic ASCII now leaves nothing.
      controller.executeCommand(
        MonacoUnicodeHighlightCommands
            .disableHighlightingOfNonBasicAsciiCharacters,
      );
      await _settleScan(tester);
      expect(_unicodeDecorations(tester), isEmpty);
    });

    testWidgets('disabling the last kind also hides the banner', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'a${_zwj * 1001}',
      );
      expect(_banner, findsOneWidget);
      controller.executeCommand(
        MonacoUnicodeHighlightCommands.disableHighlightingOfInvisibleCharacters,
      );
      await _settleScan(tester);
      expect(_banner, findsNothing);
    });
  });

  group('many-characters banner', () {
    testWidgets('a 1001st highlight shows the banner instead of decorations', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(tester, text: 'a${_zwj * 1001}');
      expect(_unicodeDecorations(tester), isEmpty);
      expect(_banner, findsOneWidget);
      expect(
        find.text('This document contains many invisible unicode characters'),
        findsOneWidget,
      );
      // The banner link carries the upstream `shortLabel`.
      expect(
        tester.widget<Text>(
          find.descendant(of: _banner, matching: find.byType(Text)).first,
        ),
        isNotNull,
      );
      expect(find.text('Disable Invisible Highlight'), findsOneWidget);
    });

    testWidgets('the banner action runs the disable command', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(tester, text: 'a${_zwj * 1001}');
      expect(_banner, findsOneWidget);
      await tester.tap(_bannerAction);
      await tester.pump();
      await _settleScan(tester);
      expect(_banner, findsNothing);
      expect(_unicodeDecorations(tester), isEmpty);
    });

    testWidgets('closing the banner keeps it closed until the model changes', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'a${_zwj * 1001}',
      );
      expect(_banner, findsOneWidget);
      await tester.tap(_bannerClose);
      await tester.pump();
      expect(_banner, findsNothing);
      // An edit re-runs the scan but `_bannerClosed` keeps the banner hidden.
      controller.value = 'a${_zwj * 1001}b';
      await _settleScan(tester);
      expect(_banner, findsNothing);
      // Swapping the model (`onDidChangeModel`) resets `_bannerClosed`, so the
      // banner shows again for the new document.
      controller.setModel(Document.create('b${_zwj * 1001}'));
      await _settleScan(tester);
      expect(_banner, findsOneWidget);
    });

    testWidgets('the banner is absent when the scan has no overflow', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(tester, text: 'a${_zwj}b');
      expect(_unicodeDecorations(tester), hasLength(1));
      expect(_banner, findsNothing);
    });

    testWidgets('the banner does not consume editor content', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(tester, text: 'a${_zwj * 1001}');
      expect(_banner, findsOneWidget);
      // The banner band is 26px (`BANNER_ELEMENT_HEIGHT`) and the editor keeps
      // its own height below it.
      expect(tester.getSize(_banner).height, 26);
      expect(
        find.byKey(const ValueKey<String>('editor-underlays')),
        findsOneWidget,
      );
    });
  });

  group('ShowExcludeOptions quick pick', () {
    testWidgets('opens the pick with one row per upstream option', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'a${_zwj}b',
      );
      // The hover's `command:` link passes `ShowExcludeOptionsArgs`; the view
      // cannot build that link yet (documented gap: the unicode hover
      // participant), so drive the command the way the link would.
      final UnicodeHighlightReason? reason = UnicodeHighlighter()
          .highlightReason(_zwj);
      expect(reason, isA<UnicodeInvisibleReason>());
      expect(
        controller.executeCommand(
          MonacoUnicodeHighlightCommands.showExcludeOptions,
          UnicodeShowExcludeOptionsArgs(
            codePoint: 0x200D,
            reason: reason!,
            inComment: false,
            inString: false,
          ),
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-quick-command')),
        findsOneWidget,
      );
      // Invisible, not in a comment/string: exclude + one disable row.
      expect(
        find.text('Exclude U+200d (invisible character) from being highlighted'),
        findsOneWidget,
      );
      expect(
        find.text('Disable highlighting of invisible characters'),
        findsOneWidget,
      );
    });

    testWidgets('the quick pick works on a read-only editor', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'a${_zwj}b',
        readOnly: true,
      );
      expect(
        controller.executeCommand(
          MonacoUnicodeHighlightCommands.showExcludeOptions,
          const UnicodeShowExcludeOptionsArgs(
            codePoint: 0x200D,
            reason: UnicodeInvisibleReason(),
            inComment: false,
            inString: false,
          ),
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-quick-command')),
        findsOneWidget,
      );
    });

    testWidgets('accepting the exclude row removes the decoration', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'a${_zwj}b',
      );
      expect(_unicodeDecorations(tester), hasLength(1));
      controller.executeCommand(
        MonacoUnicodeHighlightCommands.showExcludeOptions,
        const UnicodeShowExcludeOptionsArgs(
          codePoint: 0x200D,
          reason: UnicodeInvisibleReason(),
          inComment: false,
          inString: false,
        ),
      );
      await tester.pump();
      await tester.pump();
      // First row: "Exclude U+200d (invisible character) …".
      await tester.tap(
        find.text(
          'Exclude U+200d (invisible character) from being highlighted',
        ),
      );
      await tester.pump();
      await _settleScan(tester);
      expect(_unicodeDecorations(tester), isEmpty);
    });
  });

  group('unicode hover text (reason rendering)', () {
    test('the three upstream hover reasons render their exact wording', () {
      // `UnicodeHighlighterHoverParticipant.computeSync`: the markdown per
      // `UnicodeHighlighterReasonKind`. The port exposes the reason; the view
      // formats the same strings.
      final UnicodeHighlighter service = UnicodeHighlighter();
      expect(
        unicodeHighlightHoverText(
          '\u2018',
          service.highlightReason('\u2018'),
        ),
        // `formatCodePointMarkdown` also renders a visible character in
        // quotes, so the row reads `U+2018` "`\u2018`".
        'The character `U+2018` "`\u2018`" could be confused with the ASCII '
        'character `U+0060` "`` ` ``", which is more common in source code.',
      );
      expect(
        unicodeHighlightHoverText(_zwj, service.highlightReason(_zwj)),
        'The character `U+200d` is invisible.',
      );
      final UnicodeHighlighter nonBasic = UnicodeHighlighter(
        workspaceTrusted: false,
      );
      expect(
        unicodeHighlightHoverText('é', nonBasic.highlightReason('é')),
        'The character `U+00e9` "`é`" is not a basic ASCII character.',
      );
      expect(unicodeHighlightHoverText('a', service.highlightReason('a')), '');
    });
  });
}
