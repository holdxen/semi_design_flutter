// Codicon UI wiring: the remaining Material `Icon(...)` call sites in the
// editor widget were replaced with `CodiconIcon` using the upstream codicons.
//
// Upstream reference (VS Code @ bfbf12b35b9):
//   * Unicode highlight banner:
//     - `contrib/unicodeHighlighter/browser/unicodeHighlighter.ts:37,119`:
//       `warningIcon = registerIcon('extensions-warning-message',
//       Codicon.warning)` is passed as the banner `icon`;
//       `bannerController.css:83-85` paints `.icon-container .codicon` with
//       `--vscode-banner-iconForeground` (`banner.iconForeground`).
//     - `contrib/unicodeHighlighter/browser/bannerController.ts:127-133`:
//       the close button is the `banner.close` `Action` with
//       `ThemeIcon.asClassName(widgetClose)`;
//       `platform/theme/common/iconRegistry.ts:339` defines
//       `widgetClose = registerIcon('widget-close', Codicon.close)`;
//       `bannerController.css:78-81` paints `.action-container .codicon`
//       with `--vscode-banner-foreground` (`banner.foreground`).
//   * Code-action lightbulb:
//     - `contrib/codeAction/browser/lightBulbWidget.ts:86`: the in-editor bulb
//       is `Codicon.lightBulb` (`base/common/codiconsLibrary.ts:17`,
//       `register('light-bulb', 0xea61)`); `lightBulbWidget.css:16-18`
//       colours `.codicon-light-bulb` with `editorLightBulb.foreground`.
//   * Signature help previous/next buttons:
//     - `contrib/parameterHints/browser/parameterHintsWidget.ts:33-34,76-78`:
//       `parameterHintsPreviousIcon = registerIcon('parameter-hints-previous',
//       Codicon.chevronUp)` and `parameterHintsNextIcon =
//       registerIcon('parameter-hints-next', Codicon.chevronDown)`, painted
//       through `ThemeIcon.asCSSSelector(...)` on the `.button` elements.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/signature_help.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'upstream_feature_support.dart';

const String _zwj = '\u200D'; // ZERO WIDTH JOINER (invisible)

const ValueKey<String> _bannerKey = ValueKey<String>(
  'unicode-highlight-banner',
);
const ValueKey<String> _bannerCloseKey = ValueKey<String>(
  'unicode-highlight-banner-close',
);
const ValueKey<String> _lightbulbKey = ValueKey<String>('monaco-lightbulb');
const ValueKey<String> _signatureHelpKey = ValueKey<String>(
  'monaco-signature-help',
);
const ValueKey<String> _signaturePrevKey = ValueKey<String>(
  'monaco-signature-help-prev',
);
const ValueKey<String> _signatureNextKey = ValueKey<String>(
  'monaco-signature-help-next',
);

Future<MonacoEditorController> _pumpOnly(
  WidgetTester tester, {
  required String text,
  String languageId = 'dart',
  MonacoEditorOptions? options,
  SemiCodeTheme theme = SemiCodeTheme.vsDark,
  CodeActionService? codeActionService,
  SignatureHelpService? signatureHelpService,
  UnicodeHighlighter? unicodeHighlighter,
  double height = 240,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    options: options,
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        theme: theme,
        codeActionService: codeActionService,
        signatureHelpService: signatureHelpService,
        unicodeHighlighter: unicodeHighlighter,
      ),
      height: height,
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  // The view schedules the upstream 250 ms unicode scan debounce and the
  // 250 ms code-action auto-trigger debounce on focus/initial layout.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
  return controller;
}

CodiconIcon _codiconIn(WidgetTester tester, Finder scope) {
  return tester.widget<CodiconIcon>(
    find.descendant(of: scope, matching: find.byType(CodiconIcon)),
  );
}

List<CodiconIcon> _codiconsIn(WidgetTester tester, Finder scope) {
  return tester
      .widgetList<CodiconIcon>(
        find.descendant(of: scope, matching: find.byType(CodiconIcon)),
      )
      .toList(growable: false);
}

class _LightbulbProvider implements CodeActionProvider {
  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async => <CodeAction>[
    CodeAction(
      title: 'Fix it',
      kind: 'quickfix',
      edit: <MonacoTextEdit>[
        MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'baz'),
      ],
    ),
  ];
}

SignatureHelp _twoSignatures() => const SignatureHelp(
  signatures: <SignatureInformation>[
    SignatureInformation(
      label: 'foo(int a, String b)',
      parameters: <ParameterInformation>[
        ParameterInformation(label: 'int a'),
        ParameterInformation(label: 'String b'),
      ],
    ),
    SignatureInformation(
      label: 'foo(double c, int d)',
      parameters: <ParameterInformation>[
        ParameterInformation(label: 'double c'),
        ParameterInformation(label: 'int d'),
      ],
    ),
  ],
  activeSignature: 0,
  activeParameter: 0,
);

class _SignatureProvider
    implements
        SignatureHelpProvider,
        SignatureHelpContextProvider,
        SignatureHelpTriggerProvider {
  @override
  List<String> get signatureHelpTriggerCharacters => const <String>['('];

  @override
  List<String> get signatureHelpRetriggerCharacters => const <String>[','];

  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) async => null;

  @override
  Future<SignatureHelp?> provideSignatureHelpWithContext(
    Document model,
    Position position,
    SignatureHelpContext context,
    CancellationToken token,
  ) async => _twoSignatures();
}

void main() {
  group('unicode-highlight banner codicons', () {
    testWidgets(
      'the banner warning glyph is Codicon.warning in banner.iconForeground',
      (WidgetTester tester) async {
        await _pumpOnly(
          tester,
          text: 'a${_zwj * 1001}',
          languageId: 'plaintext',
          unicodeHighlighter: UnicodeHighlighter(),
        );
        final Finder banner = find.byKey(_bannerKey);
        expect(banner, findsOneWidget);

        // `warningIcon = registerIcon('extensions-warning-message',
        // Codicon.warning)` (`unicodeHighlighter.ts:37,119`); the glyph carries
        // `codicon` (0xea6c), not a Material icon.
        final List<CodiconIcon> icons = _codiconsIn(tester, banner);
        expect(icons, hasLength(2), reason: 'banner warning + close');
        final CodiconIcon warning = icons.first;
        expect(
          warning.icon?.codePoint,
          Codicon.warning.codePoint,
          reason: 'Codicon.warning is U+EA6C',
        );
        expect(warning.icon?.fontFamily, codiconFontFamily);
        expect(warning.size, 16);
        // `bannerController.css:83-85`: `.icon-container .codicon` uses
        // `--vscode-banner-iconForeground` (`banner.iconForeground`); the
        // port falls back to the severity border colour when the theme has
        // no banner key.
        expect(
          warning.color,
          SemiCodeTheme.vsDark.colorOrNull('banner.iconForeground') ??
              Color(0xFFCCA700),
        );
        // `CodiconIcon` renders its `IconData` through Flutter's `Icon`
        // widget; only the codicon font family tells the two apart (an
        // `Icons.warning_amber_outlined` glyph would use `MaterialIcons`).
        for (final Icon icon in tester.widgetList<Icon>(
          find.descendant(of: banner, matching: find.byType(Icon)),
        )) {
          expect(
            icon.icon?.fontFamily,
            codiconFontFamily,
            reason: 'the banner must not render a Material Icons glyph',
          );
        }
      },
    );

    testWidgets(
      'the banner close glyph is Codicon.close in banner.foreground',
      (WidgetTester tester) async {
        await _pumpOnly(
          tester,
          text: 'a${_zwj * 1001}',
          languageId: 'plaintext',
          unicodeHighlighter: UnicodeHighlighter(),
        );
        final Finder close = find.byKey(_bannerCloseKey);
        expect(close, findsOneWidget);
        // `widgetClose = registerIcon('widget-close', Codicon.close)`
        // (`iconRegistry.ts:339`), used by the `banner.close` action
        // (`bannerController.ts:127-133`).
        final CodiconIcon icon = _codiconIn(tester, close);
        expect(icon.icon?.codePoint, Codicon.close.codePoint);
        expect(icon.icon?.fontFamily, codiconFontFamily);
        expect(icon.size, 16);
        // `bannerController.css:78-81`: `.action-container .codicon` uses
        // `--vscode-banner-foreground`.
        expect(
          icon.color,
          SemiCodeTheme.vsDark.colorOrNull('banner.foreground') ??
              SemiCodeTheme.vsDark.colors.foreground,
        );
        // Closing still works after the icon swap.
        await tester.tap(close);
        await tester.pump();
        expect(find.byKey(_bannerKey), findsNothing);
      },
    );
  });

  group('code-action lightbulb codicon', () {
    testWidgets(
      'the lightbulb is Codicon.lightBulb in editorLightBulb.foreground',
      (WidgetTester tester) async {
        final CodeActionService service = CodeActionService();
        service.registry.register(
          selector: const LanguageSelector.language('plaintext'),
          provider: _LightbulbProvider(),
        );
        await _pumpOnly(
          tester,
          text: 'foo\nbar',
          languageId: 'plaintext',
          codeActionService: service,
        );
        // `CodeActionOracle` debounces auto triggers by 250 ms.
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();

        final Finder bulb = find.byKey(_lightbulbKey);
        expect(bulb, findsOneWidget);
        // `lightBulbWidget.ts:86` non-gutter bulb is `Codicon.lightBulb`
        // (`codiconsLibrary.ts:17`, U+EA61).
        final CodiconIcon icon = _codiconIn(tester, bulb);
        expect(icon.icon?.codePoint, Codicon.lightBulb.codePoint);
        expect(icon.icon?.fontFamily, codiconFontFamily);
        expect(icon.size, 16);
        // `lightBulbWidget.css:16-20`: `editorLightBulb.foreground`.
        expect(
          icon.color,
          SemiCodeTheme.vsDark.colorOrNull('editorLightBulb.foreground'),
        );
        for (final Icon child in tester.widgetList<Icon>(
          find.descendant(of: bulb, matching: find.byType(Icon)),
        )) {
          expect(
            child.icon?.fontFamily,
            codiconFontFamily,
            reason: 'the lightbulb is a codicon, not a Material glyph',
          );
        }
        // The bulb still opens the code action picker.
        await tester.tap(bulb);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 10));
        expect(
          find.byKey(const ValueKey<String>('monaco-code-action-picker')),
          findsOneWidget,
        );
      },
    );
  });

  group('signature help arrow codicons', () {
    Future<void> openSignatureHelp(WidgetTester tester) async {
      final SignatureHelpService service = SignatureHelpService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _SignatureProvider(),
      );
      await _pumpOnly(
        tester,
        text: 'foo(a, ',
        languageId: 'plaintext',
        signatureHelpService: service,
      );
      await pressShortcut(tester, <LogicalKeyboardKey>[
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.shiftLeft,
      ], command: LogicalKeyboardKey.space);
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.byKey(_signatureHelpKey), findsOneWidget);
    }

    testWidgets(
      'previous/next buttons are Codicon.chevronUp / Codicon.chevronDown',
      (WidgetTester tester) async {
        await openSignatureHelp(tester);
        // `parameterHintsWidget.ts:33-34`: `parameterHintsPreviousIcon`
        // (`Codicon.chevronUp`) and `parameterHintsNextIcon`
        // (`Codicon.chevronDown`), painted at 16px (`.button` 16x16,
        // `parameterHints.css:131-136`).
        final CodiconIcon prev = _codiconIn(
          tester,
          find.byKey(_signaturePrevKey),
        );
        final CodiconIcon next = _codiconIn(
          tester,
          find.byKey(_signatureNextKey),
        );
        expect(prev.icon?.codePoint, Codicon.chevronUp.codePoint);
        expect(next.icon?.codePoint, Codicon.chevronDown.codePoint);
        expect(prev.icon?.fontFamily, codiconFontFamily);
        expect(next.icon?.fontFamily, codiconFontFamily);
        expect(prev.size, 16);
        expect(next.size, 16);
        for (final Icon icon in tester.widgetList<Icon>(
          find.descendant(
            of: find.byKey(_signatureHelpKey),
            matching: find.byType(Icon),
          ),
        )) {
          expect(
            icon.icon?.fontFamily,
            codiconFontFamily,
            reason: 'no Material chevrons remain in the signature help overlay',
          );
        }
      },
    );

    testWidgets('tapping the codicon chevrons still cycles signatures', (
      WidgetTester tester,
    ) async {
      await openSignatureHelp(tester);
      expect(find.text('1/2'), findsOneWidget);
      await tester.tap(find.byKey(_signatureNextKey));
      await tester.pump();
      expect(find.text('2/2'), findsOneWidget);
      await tester.tap(find.byKey(_signaturePrevKey));
      await tester.pump();
      expect(find.text('1/2'), findsOneWidget);
    });
  });
}
