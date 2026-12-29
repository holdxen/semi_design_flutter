// Widget wiring of markdown flags and link activation in the editor hover.
//
// Reference (VS Code @ bfbf12b35b9):
// - `src/vs/editor/contrib/hover/browser/markdownHoverParticipant.ts:517-545`:
//   hover renders `markdownHover.contents` (`IMarkdownString[]`) through
//   `IMarkdownRendererService.render`, which forwards every flatten flag
//   (`supportHtml`/`supportThemeIcons`/`supportAlertSyntax`/`isTrusted`/
//   `baseUri`); `MarkdownHoverParticipant.computeSync` builds the long-line
//   warning with `isTrusted: true` (`:121-133`);
// - `src/vs/editor/contrib/inlayHints/browser/inlayHintsHover.ts:135` builds
//   the command hint with `{ isTrusted: true }`;
// - `src/vs/platform/markdown/browser/markdownRenderer.ts:62-72,86-102`:
//   the default action handler calls `openLinkFromMarkdown` with
//   `allowCommands: toAllowCommandsOption(isTrusted)` (commands only for a
//   trusted markdown string);
// - `src/vs/base/browser/markdownRenderer.ts:581-600` `activateLink`:
//   clicks on `a[data-href]` are handled through `options.actionHandler`;
// - `src/vs/editor/contrib/hover/browser/contentHoverController.ts:138-158`:
//   a press inside the hover content does not hide the hover, so a link's
//   click reaches its click handler.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph, TextBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon_widget.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/editor_view/upstream_theme_colors.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/markdown_string.dart';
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
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

class _MarkdownHover implements HoverProvider {
  _MarkdownHover(this.markdown, {this.range});

  final MonacoMarkdownString markdown;
  final Range? range;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async =>
      MonacoHover(contents: markdown.value, markdown: markdown, range: range);
}

HoverService _service(MonacoMarkdownString markdown, {Range? range}) {
  final HoverService service = HoverService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _MarkdownHover(markdown, range: range),
  );
  return service;
}

Future<MonacoEditorController> _mount(
  WidgetTester tester,
  HoverService service, {
  ValueChanged<String>? onOpenLink,
  SemiCodeTheme? theme,
  String text = 'abc',
  MonacoEditorOptions? options,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        hoverService: service,
        onOpenLink: onOpenLink,
        theme: theme,
      ),
    ),
  );
  await tester.pump();
  return controller;
}

Future<void> _showHover(WidgetTester tester) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    pointer.hover(tester.getCenter(find.byType(MonacoEditorView))),
  );
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Finder get _hoverFinder => find.byKey(const ValueKey<String>('monaco-hover'));

/// Taps the glyphs of the hover paragraph text containing [label].
///
/// `find.textContaining` resolves to the whole `RichText`; its center can
/// point at plain text of a wrapped paragraph, so the tap position is derived
/// from the label's own glyph boxes (`RenderParagraph.
/// getBoxesForSelection`), like a pointer hitting the DOM `<a>`.
Future<void> _tapHoverLink(WidgetTester tester, String label) async {
  final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: _hoverFinder, matching: find.byType(RichText)).first,
  );
  final String text = paragraph.text.toPlainText();
  final int start = text.indexOf(label);
  expect(start, greaterThanOrEqualTo(0), reason: 'label "$label" in "$text"');
  final List<TextBox> boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: start + label.length),
  );
  expect(boxes, isNotEmpty);
  final Offset local = boxes.first.toRect().center;
  final Offset global = paragraph.localToGlobal(local);
  await tester.tapAt(global);
  await tester.pump();
}

/// Whether the hover row's markdown spans contain a theme icon: the icon is a
/// `WidgetSpan` wrapping a `CodiconIcon` (the copy button's icon is a plain
/// widget, not inside a `RichText` span).
bool _hoverSpansHaveCodicon(WidgetTester tester) {
  bool found = false;
  void visit(InlineSpan span) {
    if (span is WidgetSpan && span.child is CodiconIcon) found = true;
    if (span is TextSpan) span.children?.forEach(visit);
  }

  for (final RichText rich in tester.widgetList<RichText>(
    find.descendant(of: _hoverFinder, matching: find.byType(RichText)),
  )) {
    visit(rich.text);
  }
  return found;
}

void main() {
  testWidgets('hover renders a MarkdownString with supportHtml', (
    WidgetTester tester,
  ) async {
    await _mount(
      tester,
      _service(
        const MonacoMarkdownString('<kbd>Ctrl</kbd>', supportHtml: true),
      ),
    );
    await _showHover(tester);
    expect(_hoverFinder, findsOneWidget);
    // `kbd` style from `renderedMarkdown.css:6-17` uses
    // `keybindingLabel.background` (`vsThemeColors`: 0x66DDDDDD) and
    // `keybindingLabel.foreground` (0xFF555555).
    final Text kbd = tester.widget<Text>(
      find.descendant(of: _hoverFinder, matching: find.text('Ctrl')),
    );
    final InlineSpan? span = (kbd.textSpan as TextSpan?)?.children?.single;
    expect(span, isA<TextSpan>());
    expect((span! as TextSpan).style!.backgroundColor, const Color(0x66DDDDDD));
    expect((span as TextSpan).style!.color, const Color(0xFF555555));
  });

  testWidgets('the same kbd is plain text without supportHtml', (
    WidgetTester tester,
  ) async {
    await _mount(
      tester,
      _service(const MonacoMarkdownString('<kbd>Ctrl</kbd>')),
    );
    await _showHover(tester);
    final Text kbd = tester.widget<Text>(
      find.descendant(of: _hoverFinder, matching: find.text('Ctrl')),
    );
    final InlineSpan span = (kbd.textSpan as TextSpan);
    bool hasKbdBackground(InlineSpan s) =>
        s is TextSpan &&
        (s.style?.backgroundColor == const Color(0x66DDDDDD) ||
            (s.children?.any(hasKbdBackground) ?? false));
    expect(hasKbdBackground(span), isFalse);
  });

  testWidgets('hover renders theme icons with supportThemeIcons', (
    WidgetTester tester,
  ) async {
    await _mount(
      tester,
      _service(
        const MonacoMarkdownString(r'a $(zap) b', supportThemeIcons: true),
      ),
    );
    await _showHover(tester);
    expect(_hoverSpansHaveCodicon(tester), isTrue);
  });

  testWidgets('without supportThemeIcons the icon syntax stays literal', (
    WidgetTester tester,
  ) async {
    await _mount(tester, _service(const MonacoMarkdownString(r'a $(zap) b')));
    await _showHover(tester);
    expect(_hoverSpansHaveCodicon(tester), isFalse);
    expect(find.textContaining(r'$(zap)'), findsOneWidget);
  });

  testWidgets('supportAlertSyntax renders the alert title', (
    WidgetTester tester,
  ) async {
    await _mount(
      tester,
      _service(
        const MonacoMarkdownString(
          '> [!WARNING]\n> careful',
          supportAlertSyntax: true,
        ),
      ),
      theme: SemiCodeTheme.fromThemeColors(vsThemeColors),
    );
    await _showHover(tester);
    // `markdownRenderer.ts:164-211`: the marker becomes `Warning` (title
    // case severity).
    expect(
      find.descendant(
        of: _hoverFinder,
        matching: find.textContaining('Warning'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: _hoverFinder,
        matching: find.textContaining('[!WARNING]'),
      ),
      findsNothing,
    );
  });

  testWidgets(
    'an http hover link opens through onOpenLink and keeps the hover',
    (WidgetTester tester) async {
      final List<String> opened = <String>[];
      await _mount(
        tester,
        _service(
          const MonacoMarkdownString(
            'see [the docs](https://example.com/docs) now',
          ),
        ),
        onOpenLink: opened.add,
      );
      await _showHover(tester);
      expect(
        find.descendant(
          of: _hoverFinder,
          matching: find.textContaining('see '),
        ),
        findsOneWidget,
      );
      // With link activation the label is the whole link (no ` (href)` text).
      expect(
        find.descendant(
          of: _hoverFinder,
          matching: find.textContaining('(https'),
        ),
        findsNothing,
      );
      await tester.tap(
        find.descendant(
          of: _hoverFinder,
          matching: find.textContaining('the docs'),
        ),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(opened, <String>['https://example.com/docs']);
      expect(_hoverFinder, findsOneWidget);
    },
  );

  testWidgets('a trusted command link runs the command', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _mount(
      tester,
      _service(
        const MonacoMarkdownString(
          '[Do It](command:test.hoverCommand)',
          isTrusted: true,
        ),
      ),
    );
    int runs = 0;
    controller.registerCommand('test.hoverCommand', (Object? argument) {
      runs++;
    });
    await _showHover(tester);
    await _tapHoverLink(tester, 'Do It');
    expect(runs, 1);
  });

  testWidgets(
    'an untrusted command link renders as plain label and does not run',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _mount(
        tester,
        _service(
          const MonacoMarkdownString('[Do It](command:test.hoverCommand)'),
        ),
      );
      int runs = 0;
      controller.registerCommand('test.hoverCommand', (Object? argument) {
        runs++;
      });
      await _showHover(tester);
      final Finder label = find.descendant(
        of: _hoverFinder,
        matching: find.textContaining('Do It'),
      );
      expect(label, findsOneWidget);
      await tester.tap(label, warnIfMissed: false);
      await tester.pump();
      expect(runs, 0);
    },
  );

  testWidgets('a baseUri resolves a relative hover link before onOpenLink', (
    WidgetTester tester,
  ) async {
    final List<String> opened = <String>[];
    await _mount(
      tester,
      _service(
        const MonacoMarkdownString(
          'see [rel](./guide) now',
          baseUri: 'https://example.com/docs/',
        ),
      ),
      onOpenLink: opened.add,
    );
    await _showHover(tester);
    expect(
      find.descendant(of: _hoverFinder, matching: find.textContaining('rel')),
      findsOneWidget,
    );
    await _tapHoverLink(tester, 'rel');
    expect(opened, <String>['https://example.com/docs/guide']);
  });

  testWidgets('a relative hover link without baseUri is plain label', (
    WidgetTester tester,
  ) async {
    final List<String> opened = <String>[];
    await _mount(
      tester,
      _service(const MonacoMarkdownString('see [rel](./guide) now')),
      onOpenLink: opened.add,
    );
    await _showHover(tester);
    expect(
      find.descendant(of: _hoverFinder, matching: find.textContaining('rel')),
      findsOneWidget,
    );
    // Upstream strips the href when there is no base url and the link scheme
    // is not absolute (`rewriteRenderedLinks`), so the label is plain text.
    expect(
      find.descendant(
        of: _hoverFinder,
        matching: find.textContaining('(./guide)'),
      ),
      findsNothing,
    );
    await _tapHoverLink(tester, 'rel');
    expect(opened, isEmpty);
  });

  testWidgets('long-line warning link is a trusted command link', (
    WidgetTester tester,
  ) async {
    // `markdownHoverParticipant.ts:120-132` + `hoverContribution.ts:39-41`:
    // the warning markdown is trusted and its "Don't Show Again" link is
    // `command:HIDE_LONG_LINE_WARNING_HOVER_ACTION_ID`.
    final HoverService service = HoverService();
    final MonacoEditorController controller = await _mount(
      tester,
      service,
      text: 'aaaa bbbb cccc dddd eeee ffff gggg hhhh',
      options: MonacoEditorOptions(
        extraOptions: <String, Object?>{'stopRenderingLineAfter': 10},
      ),
    );
    controller.setSelections(<Selection>[Selection(1, 20, 1, 20)]);
    await tester.pump();
    expect(controller.executeCommand('editor.action.showHover'), isTrue);
    await tester.pump();
    await tester.pump();
    expect(_hoverFinder, findsOneWidget);
    expect(
      find.descendant(
        of: _hoverFinder,
        matching: find.textContaining('Rendering paused'),
      ),
      findsOneWidget,
    );
    // The hover link label is "Don't Show Again" (the plain `(href)` suffix is
    // gone now that the link activates).
    final Finder link = find.descendant(
      of: _hoverFinder,
      matching: find.textContaining('Show Again'),
    );
    expect(link, findsOneWidget);
    await _tapHoverLink(tester, 'Show Again');
    await tester.pump();
    await tester.pump();
    // The command suppressed the warning (`HoverService.hideLongLineWarning`)
    // and hid the hover.
    expect(_hoverFinder, findsNothing);
    expect(service.showsLongLineWarning, isFalse);
  });
}
