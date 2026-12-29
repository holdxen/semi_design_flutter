// Upstream-derived widget tests for `contrib/links` (MON-F-39).
//
// Reference: `src/vs/editor/contrib/links/browser/links.ts`
//  * links are underlined and highlighted while hovered (`detected-link` /
//    `detected-link-active`); the hover tooltip comes from the link tooltip;
//  * Ctrl/Cmd + click (and only the opener) opens the link target;
//  * a target-less link is resolved through the provider before opening;
//  * `editor.links: false` removes the decorations and disables opening;
//  * adding/removing providers or changing the model language recomputes links;
//  * clicking text without a link keeps the Go to Definition fallback.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/document_link.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

import 'upstream_feature_support.dart';

class _LinkProvider implements DocumentLinkProvider {
  _LinkProvider(this.links);

  final List<MonacoDocumentLink> links;

  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async => links;
}

class _FailingLinkProvider implements DocumentLinkProvider {
  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async => throw StateError('no links for you');
}

class _ResolvingLinkProvider
    implements DocumentLinkProvider, DocumentLinkResolver {
  _ResolvingLinkProvider(this.links, this.resolver);

  final List<MonacoDocumentLink> links;
  final Future<MonacoDocumentLink?> Function(MonacoDocumentLink) resolver;

  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async => links;

  @override
  Future<MonacoDocumentLink?> resolveDocumentLink(
    MonacoDocumentLink link,
    CancellationToken token,
  ) async => resolver(link);
}

class _DefinitionProvider implements DefinitionProvider {
  @override
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) async => <MonacoLocation>[MonacoLocation(range: Range(2, 1, 2, 4))];
}

List<EditorDecoration> _decorations(WidgetTester tester) {
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    find.byKey(const ValueKey<String>('editor-underlays')),
  );
  return stack.layers
      .whereType<EditorContentDecorationsLayer>()
      .single
      .decorations;
}

/// Inline decorations painted for the hovered link (`editorLink.activeForeground`
/// at 14% alpha, see `SemiCodeEditor._decorations`). Word-highlight and other
/// inline decorations are ignored.
List<EditorDecoration> _linkHighlightDecorations(WidgetTester tester) =>
    _decorations(tester)
        .where(
          (EditorDecoration d) =>
              d.kind == EditorDecorationKind.inline &&
              (d.color.a - 0.14).abs() < 0.01,
        )
        .toList();

List<EditorDecoration> _underlines(WidgetTester tester) =>
    _decorations(tester)
        .where((EditorDecoration d) => d.kind == EditorDecorationKind.underline)
        .toList();

Future<({MonacoEditorController controller, FocusNode focus})> _pump(
  WidgetTester tester, {
  String text = 'abcdefghij',
  DocumentLinkService? linkService,
  ValueChanged<String>? onOpenLink,
  DefinitionService? definitionService,
  MonacoEditorController? controller,
}) async {
  final MonacoEditorController effective =
      controller ?? MonacoEditorController(text: text);
  final FocusNode focus = FocusNode();
  addTearDown(effective.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(
        controller: effective,
        focusNode: focus,
        documentLinkService: linkService,
        onOpenLink: onOpenLink,
        definitionService: definitionService,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: effective, focus: focus);
}

Future<void> _waitLinks(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 130));
  await tester.pump();
}

Future<void> _ctrlClick(
  WidgetTester tester,
  Offset position, {
  bool meta = false,
}) async {
  final LogicalKeyboardKey modifier = meta
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  await tester.tapAt(position);
  await tester.sendKeyUpEvent(modifier);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 10));
}

void main() {
  testWidgets(
    'links are underlined; the active highlight is gated on Ctrl/Cmd while '
    'the hover message shows on plain hover',
    (WidgetTester tester) async {
      final DocumentLinkService service = DocumentLinkService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _LinkProvider(<MonacoDocumentLink>[
          MonacoDocumentLink(
            range: Range(1, 2, 1, 4),
            target: 'https://example.com',
            tooltip: 'Open example',
          ),
          MonacoDocumentLink(
            range: Range(1, 7, 1, 9),
            target: 'https://second.example',
          ),
        ]),
      );
      await _pump(tester, linkService: service);
      await _waitLinks(tester);

      // Both links are underlined before any hover.
      expect(_underlines(tester), hasLength(2));
      expect(_linkHighlightDecorations(tester), isEmpty);

      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      // Column 2..3 of the first link (range 1,2-1,4).
      await tester.sendEventToBinding(
        pointer.hover(
          origin +
              Offset(view.metrics.charWidth * 1.5, view.metrics.lineHeight / 2),
        ),
      );
      await tester.pump();
      // Plain hover: the hover message is shown (upstream `getHoverMessage`),
      // but `detected-link-active` is not applied without the trigger
      // modifier (`LinkDetector.isEnabled`).
      expect(_linkHighlightDecorations(tester), isEmpty);
      expect(
        find.byKey(const ValueKey<String>('monaco-link-tooltip')),
        findsOneWidget,
      );
      expect(find.text('Open example'), findsOneWidget);
      expect(find.text('(ctrl + click)'), findsOneWidget);

      // Pressing Ctrl while hovering activates the link (`ClickLinkGesture`
      // `onMouseMoveOrRelevantKeyDown` -> active decoration).
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      final List<EditorDecoration> active = _linkHighlightDecorations(tester);
      expect(active, hasLength(1));
      expect(active.single.range, Range(1, 2, 1, 4));

      // Moving to the second link (no provider tooltip) moves the highlight;
      // the hover message falls back to "Follow link".
      await tester.sendEventToBinding(
        pointer.hover(
          origin +
              Offset(view.metrics.charWidth * 7.5, view.metrics.lineHeight / 2),
        ),
      );
      await tester.pump();
      expect(_linkHighlightDecorations(tester).single.range, Range(1, 7, 1, 9));
      expect(find.text('Follow link'), findsOneWidget);

      // Releasing Ctrl removes the active decoration, keeping the hover
      // message.
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(_linkHighlightDecorations(tester), isEmpty);
      expect(find.text('Follow link'), findsOneWidget);

      // Leaving the text clears the hover message.
      await tester.sendEventToBinding(pointer.hover(const Offset(1, 500)));
      await tester.pump();
      expect(_linkHighlightDecorations(tester), isEmpty);
      expect(
        find.byKey(const ValueKey<String>('monaco-link-tooltip')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'link click follows the strict platform trigger modifier '
    '(clickLinkGesture.ts:101-113)',
    (WidgetTester tester) async {
      final DocumentLinkService service = DocumentLinkService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _LinkProvider(<MonacoDocumentLink>[
          MonacoDocumentLink(
            range: Range(1, 1, 1, 10),
            target: 'https://example.com',
          ),
        ]),
      );
      final List<String> opened = <String>[];
      await _pump(tester, linkService: service, onOpenLink: opened.add);
      await _waitLinks(tester);
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      final Offset target =
          origin +
          Offset(view.metrics.charWidth * 2, view.metrics.lineHeight / 2);
      final bool isMacintosh =
          defaultTargetPlatform == TargetPlatform.macOS;

      // `ClickLinkGesture.createOptions` (`clickLinkGesture.ts:101-113`):
      // `multiCursorModifier: 'altKey'` -> trigger Meta/metaKey on macOS,
      // Ctrl/ctrlKey elsewhere. The non-trigger key must not open the link.
      await _ctrlClick(tester, target);
      expect(
        opened,
        isMacintosh ? isEmpty : <String>['https://example.com'],
      );

      await _ctrlClick(tester, target, meta: true);
      expect(opened, <String>['https://example.com']);
      if (!isMacintosh) {
        expect(
          opened,
          hasLength(1),
          reason: 'Cmd+click must not open a link off macOS',
        );
      }
    },
  );

  testWidgets(
    'a target-less link is resolved through the provider before opening',
    (WidgetTester tester) async {
      final DocumentLinkService service = DocumentLinkService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ResolvingLinkProvider(
          <MonacoDocumentLink>[
            MonacoDocumentLink(range: Range(1, 1, 1, 10), tooltip: 'raw'),
          ],
          (MonacoDocumentLink link) async => MonacoDocumentLink(
            range: link.range,
            target: 'https://resolved.example',
            tooltip: link.tooltip,
          ),
        ),
      );
      final List<String> opened = <String>[];
      await _pump(tester, linkService: service, onOpenLink: opened.add);
      await _waitLinks(tester);
      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
      await _ctrlClick(
        tester,
        origin +
            Offset(view.metrics.charWidth * 2, view.metrics.lineHeight / 2),
      );
      await tester.pump();
      expect(opened, <String>['https://resolved.example']);
    },
  );

  testWidgets(
    'an unresolved link does not open and does not fall through to Go to Definition',
    (WidgetTester tester) async {
      final DocumentLinkService service = DocumentLinkService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _LinkProvider(<MonacoDocumentLink>[
          MonacoDocumentLink(range: Range(1, 1, 1, 10)), // no target
        ]),
      );
      final DefinitionService definition = DefinitionService();
      definition.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _DefinitionProvider(),
      );
      final List<String> opened = <String>[];
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pump(
            tester,
            linkService: service,
            onOpenLink: opened.add,
            definitionService: definition,
          );
      await _waitLinks(tester);
      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
      await _ctrlClick(
        tester,
        origin +
            Offset(view.metrics.charWidth * 2, view.metrics.lineHeight / 2),
      );
      await tester.pump(const Duration(milliseconds: 20));
      expect(opened, isEmpty);
      // Upstream consumes the click on the link occurrence; the definition
      // fallback must not run.
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(1, 1)),
      );
      expect(
        find.byKey(const ValueKey<String>('monaco-location-picker')),
        findsNothing,
      );
      // Upstream `openLinkOccurrence` error handler (`missing`): warn that the
      // link's target is missing. The port renders it as an inline message.
      expect(env.controller.messageController.isVisible, isTrue);
      expect(
        env.controller.messageController.message,
        contains('target is missing'),
      );
    },
  );

  testWidgets(
    'Ctrl+click outside every link keeps the Go to Definition fallback',
    (WidgetTester tester) async {
      final DocumentLinkService service = DocumentLinkService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _LinkProvider(<MonacoDocumentLink>[
          MonacoDocumentLink(range: Range(1, 1, 1, 3), target: 'https://a'),
        ]),
      );
      final DefinitionService definition = DefinitionService();
      definition.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _DefinitionProvider(),
      );
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pump(
            tester,
            text: 'foo\nbar',
            linkService: service,
            definitionService: definition,
          );
      await _waitLinks(tester);
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
      await _ctrlClick(tester, origin + const Offset(40, 10));
      await tester.pump(const Duration(milliseconds: 20));
      expect(env.controller.primarySelection, Selection(2, 1, 2, 4));
    },
  );

  testWidgets(
    'editor.links: false hides link decorations and disables opening',
    (WidgetTester tester) async {
      final DocumentLinkService service = DocumentLinkService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _LinkProvider(<MonacoDocumentLink>[
          MonacoDocumentLink(
            range: Range(1, 1, 1, 10),
            target: 'https://example.com',
          ),
        ]),
      );
      final List<String> opened = <String>[];
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pump(tester, linkService: service, onOpenLink: opened.add);
      await _waitLinks(tester);
      expect(_underlines(tester), isNotEmpty);

      // Turn `editor.links` off at runtime: the widget recomputes and drops the
      // links (upstream `onDidChangeConfiguration` -> updateDecorations([])).
      env.controller.options = env.controller.options.copyWith(links: false);
      await tester.pump();
      await _waitLinks(tester);
      expect(_underlines(tester), isEmpty);
      expect(_linkHighlightDecorations(tester), isEmpty);

      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
      await _ctrlClick(
        tester,
        origin +
            Offset(view.metrics.charWidth * 2, view.metrics.lineHeight / 2),
      );
      expect(opened, isEmpty);

      // Re-enabling recomputes the links.
      env.controller.options = env.controller.options.copyWith(links: true);
      await tester.pump();
      await _waitLinks(tester);
      expect(_underlines(tester), isNotEmpty);
    },
  );

  testWidgets('provider changes and language changes recompute links', (
    WidgetTester tester,
  ) async {
    final DocumentLinkService service = DocumentLinkService();
    final ({MonacoEditorController controller, FocusNode focus}) env =
        await _pump(tester, linkService: service);
    await _waitLinks(tester);
    expect(_underlines(tester), isEmpty);

    // Register a provider for plaintext after the widget mounted.
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _LinkProvider(<MonacoDocumentLink>[
        MonacoDocumentLink(range: Range(1, 1, 1, 4), target: 'https://plain'),
      ]),
    );
    await tester.pump();
    await _waitLinks(tester);
    expect(_underlines(tester), hasLength(1));

    // A failing provider must not hide the working one.
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _FailingLinkProvider(),
    );
    await tester.pump();
    await _waitLinks(tester);
    expect(_underlines(tester), hasLength(1));

    // Language switch selects the providers of the new language (`dart` has
    // none here, so the links disappear).
    env.controller.languageId = 'dart';
    await tester.pump();
    await _waitLinks(tester);
    expect(_underlines(tester), isEmpty);

    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _LinkProvider(<MonacoDocumentLink>[
        MonacoDocumentLink(range: Range(1, 2, 1, 5), target: 'https://dart'),
      ]),
    );
    await tester.pump();
    await _waitLinks(tester);
    expect(_underlines(tester), hasLength(1));
    expect(_underlines(tester).single.range, Range(1, 2, 1, 5));
  });

  testWidgets(
    'editor.action.openLink opens the link occurrence at the selection end',
    (WidgetTester tester) async {
      final DocumentLinkService service = DocumentLinkService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _LinkProvider(<MonacoDocumentLink>[
          MonacoDocumentLink(
            range: Range(1, 1, 1, 10),
            target: 'https://openLink.example',
          ),
        ]),
      );
      final List<String> opened = <String>[];
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pump(tester, linkService: service, onOpenLink: opened.add);
      await _waitLinks(tester);
      env.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      await tester.pump();

      // Upstream OpenLinkAction has no default keybinding; it is reachable
      // through the command palette.
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pump();
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey<String>('monaco-quick-command-input')),
        'Open Link',
      );
      await tester.pump();
      expect(
        find.byKey(
          const ValueKey<String>(
            'monaco-quick-command-item-editor.action.openLink',
          ),
        ),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      expect(opened, <String>['https://openLink.example']);
    },
  );

  testWidgets(
    'openLink also works on a read-only editor (no precondition upstream)',
    (WidgetTester tester) async {
      final DocumentLinkService service = DocumentLinkService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _LinkProvider(<MonacoDocumentLink>[
          MonacoDocumentLink(
            range: Range(1, 1, 1, 10),
            target: 'https://readonly.example',
          ),
        ]),
      );
      final List<String> opened = <String>[];
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcdefghij',
      );
      controller.options = controller.options.copyWith(readOnly: true);
      addTearDown(controller.dispose);
      final FocusNode focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 520,
              height: 200,
              child: SemiCodeEditor(
                controller: controller,
                documentLinkService: service,
                onOpenLink: opened.add,
                focusNode: focus,
                autofocus: true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump();
      await _waitLinks(tester);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pump();
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey<String>('monaco-quick-command-input')),
        'Open Link',
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      expect(opened, <String>['https://readonly.example']);
    },
  );

  testWidgets(
    'a command: link URI executes the command with JSON arguments',
    (WidgetTester tester) async {
      final DocumentLinkService service = DocumentLinkService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _LinkProvider(<MonacoDocumentLink>[
          // `command:host.cmd?["hello"]`
          MonacoDocumentLink(
            range: Range(1, 1, 1, 4),
            target: 'command:host.cmd?%5B%22hello%22%5D',
          ),
          // `command:host.obj?{"a":1}` (a non-array value is wrapped upstream)
          MonacoDocumentLink(
            range: Range(1, 6, 1, 9),
            target: 'command:host.obj?%7B%22a%22%3A1%7D',
          ),
          // No query: the command receives no argument.
          MonacoDocumentLink(
            range: Range(1, 10, 1, 13),
            target: 'command:host.noargs',
          ),
        ]),
      );
      final List<Object?> arguments = <Object?>[];
      final List<String> opened = <String>[];
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pump(
            tester,
            text: 'abcdefghijklmnop',
            linkService: service,
            onOpenLink: opened.add,
          );
      env.controller.registerCommand(
        'host.cmd',
        (Object? argument) => arguments.add(argument),
      );
      env.controller.registerCommand(
        'host.obj',
        (Object? argument) => arguments.add(argument),
      );
      env.controller.registerCommand(
        'host.noargs',
        (Object? argument) => arguments.add(argument),
      );
      await _waitLinks(tester);
      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));

      // Column 2..3 of the first link.
      await _ctrlClick(
        tester,
        origin +
            Offset(view.metrics.charWidth * 1.5, view.metrics.lineHeight / 2),
      );
      expect(arguments, <Object?>['hello']);
      expect(opened, isEmpty, reason: 'command links never call the opener');

      await _ctrlClick(
        tester,
        origin +
            Offset(view.metrics.charWidth * 6.5, view.metrics.lineHeight / 2),
      );
      expect(arguments.last, <String, Object?>{'a': 1});

      await _ctrlClick(
        tester,
        origin +
            Offset(view.metrics.charWidth * 10.5, view.metrics.lineHeight / 2),
      );
      expect(arguments, hasLength(3));
      expect(arguments.last, isNull);
    },
  );

  testWidgets(
    'a failing command: link reports the error instead of opening',
    (WidgetTester tester) async {
      final DocumentLinkService service = DocumentLinkService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _LinkProvider(<MonacoDocumentLink>[
          MonacoDocumentLink(
            range: Range(1, 1, 1, 10),
            target: 'command:does.not.exist',
          ),
        ]),
      );
      final List<String> opened = <String>[];
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pump(tester, linkService: service, onOpenLink: opened.add);
      await _waitLinks(tester);
      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
      await _ctrlClick(
        tester,
        origin +
            Offset(view.metrics.charWidth * 2, view.metrics.lineHeight / 2),
      );
      await tester.pump();
      expect(opened, isEmpty);
      expect(env.controller.messageController.isVisible, isTrue);
      expect(
        env.controller.messageController.message,
        'Failed to execute command: does.not.exist',
      );
    },
  );
}
