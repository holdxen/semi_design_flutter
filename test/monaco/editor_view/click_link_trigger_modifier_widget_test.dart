// Upstream-derived widget tests for the strict per-platform `ClickLinkGesture`
// trigger modifier and the link key-hint labels.
//
// Reference (`bfbf12b35b9` = VS Code 1.148.0):
//  * `clickLinkGesture.ts:101-113` `createOptions`: `altKey` -> trigger
//    Meta/'metaKey' on macOS and Ctrl/'ctrlKey' elsewhere; `ctrlKey`/`metaKey`
//    -> trigger Alt/'altKey'; side-by-side modifier Alt on macOS for altKey,
//    else Meta (mac) / Ctrl (non-mac).
//  * `editorOptions.ts:3723-3727` `_multiCursorModifierFromString`: raw
//    `ctrlCmd` -> metaKey on macOS, ctrlKey elsewhere.
//  * `links.ts:292-301` `LinkDetector.isEnabled` + `LinkDetector._onEditorMouseMove`
//    activate the link decoration only while `hasTriggerModifier`;
//    `links.ts:363-378` `getHoverMessage` label;
//  * `inlayHintsController.ts:324-335` `_activeInlayHintPart` uses
//    `mouseEvent.hasTriggerModifier`; `inlayHintsHover.ts:121-126` label.
//
// Dependency on delivered diffs:
//  * inlay hover CSS + link hover activation + tooltip label: requires
//    `/tmp/wave171-an-semi.diff` (`semi_code_editor.dart`).
//  * inlay link click + document-link click: requires
//    `/tmp/wave171-an-view.diff` (`monaco_editor_view.dart`).
//  * tooltip label does not need the view diff; click does not need the semi
//    diff (semi's click seam is the view's onLinkActivated/onInlayHintClick).
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inlay_hints_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/document_link.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken, LanguageSelector;
import 'package:semi_design_flutter/src/monaco/language/navigation.dart'
    show MonacoLocation;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/line_injected_text.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'upstream_feature_support.dart';

class _FixedHintProvider implements InlayHintProvider {
  _FixedHintProvider(this.hints);

  final List<MonacoInlayHint> hints;

  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => hints;
}

class _LinkProvider implements DocumentLinkProvider {
  _LinkProvider(this.links);

  final List<MonacoDocumentLink> links;

  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async => links;
}

Widget _host(Widget child) => featureHost(child, width: 600, height: 240);

/// Runs [body] with `defaultTargetPlatform` forced to [platform], restoring the
/// previous override afterwards (same convention as options_registry_test).
Future<void> _withPlatform(
  TargetPlatform platform,
  Future<void> Function() body,
) async {
  final TargetPlatform? previous = debugDefaultTargetPlatformOverride;
  debugDefaultTargetPlatformOverride = platform;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = previous;
  }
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

/// `detected-link-active` highlight: inline `editorLink.activeForeground`
/// at 14% alpha (`SemiCodeEditor._decorations`).
List<EditorDecoration> _linkHighlightDecorations(WidgetTester tester) =>
    _decorations(tester)
        .where(
          (EditorDecoration d) =>
              d.kind == EditorDecorationKind.inline &&
              (d.color.a - 0.14).abs() < 0.01,
        )
        .toList();

class _InlayEditor {
  _InlayEditor(
    this.controller,
    this.row,
    this.origin,
    this.lineHeight,
    this.state,
  );

  final MonacoEditorController controller;
  final RenderEditorLine row;
  final Offset origin;
  final double lineHeight;
  final SemiCodeEditorStateOf state;

  Offset columnOffset(int column) =>
      origin + Offset(row.localOffsetOfColumn(column), lineHeight / 2);

  List<LineInjectedText> injectedRuns() => LineInjectedText.fromDecorations(
    controller.model.getInjectedTextInInterval(0, controller.value.length),
  );

  InlayHintsInjectionLayer get layer => state.inlayLayerForTest!;

  InlayHintCssProperties? labelCss() {
    for (final LineInjectedText run in injectedRuns()) {
      if (run.options.content.isEmpty) continue;
      final InlayHintCssProperties? css = layer.cssPropertiesForRun(run);
      if (css != null) return css;
    }
    return null;
  }
}

Future<_InlayEditor> _pumpInlayEditor(
  WidgetTester tester, {
  MonacoMultiCursorModifier multiCursorModifier =
      MonacoMultiCursorModifier.altKey,
  List<MonacoInlayHint> hints = const <MonacoInlayHint>[],
  ValueChanged<MonacoLocation>? onOpenLocation,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'var x',
    options: MonacoEditorOptions(multiCursorModifier: multiCursorModifier),
  );
  addTearDown(controller.dispose);
  final InlayHintService service = InlayHintService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _FixedHintProvider(hints),
  );
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        inlayHintService: service,
        onOpenLocation: onOpenLocation,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();

  final EditorLineWidget row = tester
      .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
      .firstWhere((EditorLineWidget row) => row.line.lineNumber == 1);
  final MonacoEditorView view = tester.widget<MonacoEditorView>(
    find.byType(MonacoEditorView),
  );
  return _InlayEditor(
    controller,
    tester.renderObject<RenderEditorLine>(find.byWidget(row)),
    tester.getTopLeft(find.byType(MonacoEditorView)),
    view.metrics.lineHeight,
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
  );
}

MonacoInlayHint _inlayLocationHint() => MonacoInlayHint(
  position: const Position(1, 4),
  label: ': int',
  labelParts: <InlayHintLabelPart>[
    InlayHintLabelPart(
      label: ': int',
      location: MonacoLocation(
        range: Range(1, 1, 1, 4),
        uri: 'file:///target.dart',
      ),
    ),
  ],
  paddingLeft: false,
  paddingRight: false,
);

MonacoInlayHint _inlayLocationHintWithPadding() => MonacoInlayHint(
  position: const Position(1, 4),
  label: ': int',
  labelParts: <InlayHintLabelPart>[
    InlayHintLabelPart(
      label: ': int',
      location: MonacoLocation(
        range: Range(1, 1, 1, 4),
        uri: 'file:///target.dart',
      ),
    ),
  ],
  paddingLeft: true,
  paddingRight: true,
);

Future<MonacoEditorController> _pumpLinkEditor(
  WidgetTester tester, {
  required DocumentLinkService linkService,
  required List<String> opened,
  MonacoMultiCursorModifier multiCursorModifier =
      MonacoMultiCursorModifier.altKey,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'abcdefghij',
    options: MonacoEditorOptions(multiCursorModifier: multiCursorModifier),
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        documentLinkService: linkService,
        onOpenLink: opened.add,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 130));
  await tester.pump();
  return controller;
}

Offset _linkTargetPoint(WidgetTester tester) {
  final MonacoEditorView view = tester.widget<MonacoEditorView>(
    find.byType(MonacoEditorView),
  );
  final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
  return origin +
      Offset(view.metrics.charWidth * 2, view.metrics.lineHeight / 2);
}

DocumentLinkService _linkService(String target) {
  final DocumentLinkService service = DocumentLinkService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _LinkProvider(<MonacoDocumentLink>[
      MonacoDocumentLink(range: Range(1, 1, 1, 10), target: target),
    ]),
  );
  return service;
}

Future<void> _clickWith(
  WidgetTester tester,
  LogicalKeyboardKey modifier,
  Offset position,
) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.tapAt(position);
  await tester.sendKeyUpEvent(modifier);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 10));
}

void main() {
  group('inlay-hint link click uses strict ClickLinkGesture trigger', () {
    testWidgets('macOS + altKey: Cmd+click opens, Ctrl+click does not', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.macOS, () async {
        final List<MonacoLocation> opened = <MonacoLocation>[];
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          hints: <MonacoInlayHint>[_inlayLocationHint()],
          onOpenLocation: opened.add,
        );
        // `clickLinkGesture.ts:103-106`: Mac + altKey -> trigger Meta.
        await _clickWith(
          tester,
          LogicalKeyboardKey.controlLeft,
          editor.columnOffset(5),
        );
        expect(opened, isEmpty, reason: 'Ctrl is not the trigger on macOS');
        await _clickWith(
          tester,
          LogicalKeyboardKey.metaLeft,
          editor.columnOffset(5),
        );
        expect(opened, hasLength(1), reason: 'Meta is the trigger on macOS');
        expect(opened.single.uri, 'file:///target.dart');
      });
    });

    testWidgets('non-macOS + altKey: Ctrl+click opens, Cmd+click does not', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.linux, () async {
        final List<MonacoLocation> opened = <MonacoLocation>[];
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          hints: <MonacoInlayHint>[_inlayLocationHint()],
          onOpenLocation: opened.add,
        );
        // `clickLinkGesture.ts:107`: non-Mac + altKey -> trigger Ctrl.
        await _clickWith(
          tester,
          LogicalKeyboardKey.metaLeft,
          editor.columnOffset(5),
        );
        expect(opened, isEmpty, reason: 'Cmd is not the trigger off macOS');
        await _clickWith(
          tester,
          LogicalKeyboardKey.controlLeft,
          editor.columnOffset(5),
        );
        expect(opened, hasLength(1));
      });
    });

    testWidgets('macOS + ctrlCmd: Alt+click opens, Ctrl+click does not', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.macOS, () async {
        final List<MonacoLocation> opened = <MonacoLocation>[];
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          hints: <MonacoInlayHint>[_inlayLocationHint()],
          onOpenLocation: opened.add,
        );
        // `editorOptions.ts:3724-3726` -> metaKey on macOS;
        // `clickLinkGesture.ts:110-112` -> trigger Alt.
        await _clickWith(
          tester,
          LogicalKeyboardKey.controlLeft,
          editor.columnOffset(5),
        );
        expect(opened, isEmpty);
        await _clickWith(
          tester,
          LogicalKeyboardKey.altLeft,
          editor.columnOffset(5),
        );
        expect(opened, hasLength(1));
      });
    });

    testWidgets('non-macOS + ctrlCmd: Alt+click opens, Ctrl+click does not', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.linux, () async {
        final List<MonacoLocation> opened = <MonacoLocation>[];
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          hints: <MonacoInlayHint>[_inlayLocationHint()],
          onOpenLocation: opened.add,
        );
        await _clickWith(
          tester,
          LogicalKeyboardKey.metaLeft,
          editor.columnOffset(5),
        );
        expect(opened, isEmpty);
        await _clickWith(
          tester,
          LogicalKeyboardKey.altLeft,
          editor.columnOffset(5),
        );
        expect(opened, hasLength(1));
      });
    });
  });

  group('inlay-hint active link CSS uses strict trigger modifier', () {
    testWidgets('macOS + altKey: Meta activates, Ctrl does not', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.macOS, () async {
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          hints: <MonacoInlayHint>[_inlayLocationHintWithPadding()],
        );
        final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(pointer.hover(editor.columnOffset(7)));
        await tester.pump();

        expect(editor.labelCss()!.hasTriggerModifier, isFalse);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(
          editor.labelCss()!.hasTriggerModifier,
          isFalse,
          reason: 'Ctrl must not activate an inlay link on macOS',
        );
        expect(editor.labelCss()!.cursor, isNull);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        expect(editor.labelCss()!.hasTriggerModifier, isTrue);
        expect(editor.labelCss()!.cursor, 'pointer');
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
      });
    });

    testWidgets('non-macOS + altKey: Ctrl activates, Meta does not', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.linux, () async {
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          hints: <MonacoInlayHint>[_inlayLocationHintWithPadding()],
        );
        final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(pointer.hover(editor.columnOffset(7)));
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        expect(
          editor.labelCss()!.hasTriggerModifier,
          isFalse,
          reason: 'Cmd must not activate an inlay link off macOS',
        );
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(editor.labelCss()!.hasTriggerModifier, isTrue);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
      });
    });

    testWidgets('macOS + ctrlCmd: Alt activates, Ctrl does not', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.macOS, () async {
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          hints: <MonacoInlayHint>[_inlayLocationHintWithPadding()],
        );
        final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(pointer.hover(editor.columnOffset(7)));
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(editor.labelCss()!.hasTriggerModifier, isFalse);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();
        expect(editor.labelCss()!.hasTriggerModifier, isTrue);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();
      });
    });
  });

  group('document-link hover / click uses strict trigger modifier', () {
    testWidgets('macOS + altKey: Meta activates link hover, Ctrl does not', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.macOS, () async {
        final List<String> opened = <String>[];
        await _pumpLinkEditor(
          tester,
          linkService: _linkService('https://example.com'),
          opened: opened,
        );
        final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          pointer.hover(_linkTargetPoint(tester)),
        );
        await tester.pump();
        expect(_linkHighlightDecorations(tester), isEmpty);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(
          _linkHighlightDecorations(tester),
          isEmpty,
          reason: 'Ctrl is not the trigger on macOS',
        );
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        expect(_linkHighlightDecorations(tester), hasLength(1));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        expect(_linkHighlightDecorations(tester), isEmpty);
      });
    });

    testWidgets('macOS + altKey: Cmd+click opens link, Ctrl+click does not', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.macOS, () async {
        final List<String> opened = <String>[];
        await _pumpLinkEditor(
          tester,
          linkService: _linkService('https://example.com'),
          opened: opened,
        );
        await _clickWith(
          tester,
          LogicalKeyboardKey.controlLeft,
          _linkTargetPoint(tester),
        );
        expect(opened, isEmpty);
        await _clickWith(
          tester,
          LogicalKeyboardKey.metaLeft,
          _linkTargetPoint(tester),
        );
        expect(opened, <String>['https://example.com']);
      });
    });

    testWidgets(
      'non-macOS + altKey: Ctrl+click opens link, Cmd+click does not',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<String> opened = <String>[];
          await _pumpLinkEditor(
            tester,
            linkService: _linkService('https://example.com'),
            opened: opened,
          );
          await _clickWith(
            tester,
            LogicalKeyboardKey.metaLeft,
            _linkTargetPoint(tester),
          );
          expect(opened, isEmpty);
          await _clickWith(
            tester,
            LogicalKeyboardKey.controlLeft,
            _linkTargetPoint(tester),
          );
          expect(opened, <String>['https://example.com']);
        });
      },
    );

    testWidgets('macOS + ctrlCmd: Alt+click opens link, Ctrl+click does not', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.macOS, () async {
        final List<String> opened = <String>[];
        await _pumpLinkEditor(
          tester,
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          linkService: _linkService('https://example.com'),
          opened: opened,
        );
        await _clickWith(
          tester,
          LogicalKeyboardKey.controlLeft,
          _linkTargetPoint(tester),
        );
        expect(opened, isEmpty);
        await _clickWith(
          tester,
          LogicalKeyboardKey.altLeft,
          _linkTargetPoint(tester),
        );
        expect(opened, <String>['https://example.com']);
      });
    });

    testWidgets(
      'link tooltip key hint follows multiCursorModifier and platform',
      (WidgetTester tester) async {
        Future<void> expectLabel(
          TargetPlatform platform,
          MonacoMultiCursorModifier modifier,
          String label,
        ) async {
          await _withPlatform(platform, () async {
            final List<String> opened = <String>[];
            await _pumpLinkEditor(
              tester,
              multiCursorModifier: modifier,
              linkService: _linkService('https://example.com'),
              opened: opened,
            );
            final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
            await tester.sendEventToBinding(
              pointer.hover(_linkTargetPoint(tester)),
            );
            await tester.pump();
            expect(
              find.text('($label)'),
              findsOneWidget,
              reason: '$platform $modifier',
            );
            // Leave the text and release all modifiers for the next iteration.
            await tester.sendEventToBinding(
              pointer.hover(const Offset(1, 500)),
            );
            await tester.pump();
          });
        }

        // `links.ts:372-378` + `inlayHintsHover.ts:121-126`.
        await expectLabel(
          TargetPlatform.macOS,
          MonacoMultiCursorModifier.altKey,
          'cmd + click',
        );
        await expectLabel(
          TargetPlatform.linux,
          MonacoMultiCursorModifier.altKey,
          'ctrl + click',
        );
        await expectLabel(
          TargetPlatform.macOS,
          MonacoMultiCursorModifier.ctrlCmd,
          'option + click',
        );
        await expectLabel(
          TargetPlatform.linux,
          MonacoMultiCursorModifier.ctrlCmd,
          'alt + click',
        );
      },
    );
  });
}
