// Inline completion warning message flags.
//
// Reference (VS Code @ bfbf12b35b9):
// - `src/vs/editor/common/languages.ts:908-911`: `InlineCompletionWarning`'s
//   `message` is `IMarkdownString | string`;
// - `src/vs/workbench/api/common/extHostLanguageFeatures.ts:1536-1538`: the
//   warning message is converted with `typeConvert.MarkdownString.from`, which
//   keeps `isTrusted`, `supportThemeIcons`, `supportHtml`, `supportAlertSyntax`
//   and `baseUri` (`extHostTypeConverters.ts:369-397`);
// - `src/vs/editor/contrib/inlineCompletions/browser/hintsWidget/inlineCompletionsHintsWidget.ts:183-206`:
//   a non-string warning message is rendered with `renderMarkdown(
//   warning.message, { sanitizerConfig: getEditorMarkdownSanitizerConfig(this.editor) })`
//   — no `actionHandler`, so links render without click listeners
//   (`markdownRenderer.ts:316-334`).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon_widget.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inline_completions_hints_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inline_suggest_hints.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';

const InlineGhostTextHintAnchor _anchor = InlineGhostTextHintAnchor(
  lineNumber: 2,
  firstColumn: 10,
);

Widget _host(Widget child) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 700, height: 380, child: child),
  ),
);

class _ModelOwner extends StatefulWidget {
  const _ModelOwner({required this.model, required this.child});

  final InlineCompletionsHintsModel model;
  final Widget child;

  @override
  State<_ModelOwner> createState() => _ModelOwnerState();
}

class _ModelOwnerState extends State<_ModelOwner> {
  @override
  void dispose() {
    widget.model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Future<InlineCompletionsHintsModel> _mountWarning(
  WidgetTester tester,
  InlineCompletionWarning warning,
) async {
  final InlineCompletionsHintsModel model = InlineCompletionsHintsModel(
    showToolbar: MonacoInlineSuggestShowToolbar.always,
  );
  await tester.pumpWidget(
    _host(
      _ModelOwner(
        model: model,
        child: InlineCompletionsHintsWidget(model: model),
      ),
    ),
  );
  model.updateGhostText(_anchor);
  model.updateCompletions(
    lastTriggerKind: InlineCompletionTriggerKind.explicit,
    itemCount: 1,
    selectedIndex: 0,
  );
  model.updateWarning(warning);
  await tester.pump();
  return model;
}

Finder get _warningNode => find.byKey(InlineSuggestionHintsKeys.warning);

bool _warningHasCodicon(WidgetTester tester) {
  bool found = false;
  void visit(InlineSpan span) {
    if (span is WidgetSpan && span.child is CodiconIcon) found = true;
    if (span is TextSpan) span.children?.forEach(visit);
  }

  for (final RichText rich in tester.widgetList<RichText>(
    find.descendant(of: _warningNode, matching: find.byType(RichText)),
  )) {
    visit(rich.text);
  }
  return found;
}

void main() {
  test('InlineCompletionMarkdownString defaults all flags off', () {
    const InlineCompletionMarkdownString markdown =
        InlineCompletionMarkdownString('plain');
    expect(markdown.isTrusted, isFalse);
    expect(markdown.supportThemeIcons, isFalse);
    expect(markdown.supportHtml, isFalse);
    expect(markdown.supportAlertSyntax, isFalse);
    expect(markdown.baseUri, isNull);
    final monaco = markdown.toMonacoMarkdownString();
    expect(monaco.value, 'plain');
    expect(monaco.isTrusted, isFalse);
  });

  test('flags are part of equality', () {
    const InlineCompletionMarkdownString one = InlineCompletionMarkdownString(
      'v',
      supportHtml: true,
    );
    const InlineCompletionMarkdownString two = InlineCompletionMarkdownString(
      'v',
      supportThemeIcons: true,
    );
    expect(one == two, isFalse);
    expect(
      one == const InlineCompletionMarkdownString('v', supportHtml: true),
      isTrue,
    );
  });

  testWidgets('warning message with supportHtml styles kbd', (
    WidgetTester tester,
  ) async {
    await _mountWarning(
      tester,
      const InlineCompletionWarning(
        message: InlineCompletionMarkdownString(
          '<kbd>Ctrl</kbd>',
          supportHtml: true,
        ),
      ),
    );
    expect(_warningNode, findsOneWidget);
    final Text rich = tester.widget<Text>(
      find.descendant(of: _warningNode, matching: find.byType(Text)),
    );
    bool foundKbd(InlineSpan span) {
      if (span is TextSpan) {
        if (span.text == 'Ctrl') {
          // `kbd` style from `_kbdStyle`: monospace + the theme's kbd
          // background fallback `baseStyle.color.withValues(alpha: 0.12)`
          // (the warning widget passes no `kbdBackground`).
          expect(span.style!.fontFamily, 'monospace');
          expect(span.style!.backgroundColor, isNotNull);
          return true;
        }
        return span.children?.any(foundKbd) ?? false;
      }
      return false;
    }

    expect(foundKbd(rich.textSpan!), isTrue);
  });

  testWidgets('warning message without supportHtml renders kbd as plain text', (
    WidgetTester tester,
  ) async {
    await _mountWarning(
      tester,
      const InlineCompletionWarning(
        message: InlineCompletionMarkdownString('<kbd>Ctrl</kbd>'),
      ),
    );
    final Text rich = tester.widget<Text>(
      find.descendant(of: _warningNode, matching: find.byType(Text)),
    );
    bool hasKbdStyle(InlineSpan span) {
      if (span is TextSpan) {
        if (span.style?.backgroundColor != null) return true;
        return span.children?.any(hasKbdStyle) ?? false;
      }
      return false;
    }

    expect(rich.textSpan!.toPlainText(), 'Ctrl');
    expect(hasKbdStyle(rich.textSpan!), isFalse);
  });

  testWidgets('warning message renders theme icons with supportThemeIcons', (
    WidgetTester tester,
  ) async {
    await _mountWarning(
      tester,
      const InlineCompletionWarning(
        message: InlineCompletionMarkdownString(
          r'$(zap) check',
          supportThemeIcons: true,
        ),
      ),
    );
    expect(_warningHasCodicon(tester), isTrue);
  });

  testWidgets(
    'warning message keeps the icon syntax literal without the flag',
    (WidgetTester tester) async {
      await _mountWarning(
        tester,
        const InlineCompletionWarning(
          message: InlineCompletionMarkdownString(r'$(zap) check'),
        ),
      );
      expect(_warningHasCodicon(tester), isFalse);
    },
  );
}
