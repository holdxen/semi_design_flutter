// Upstream-derived widget tests for the `ClickLinkGesture` gesture-state
// semantics in `SemiCodeEditor` / `MonacoEditorView`:
//  * mousedown trigger capture (`_onEditorMouseDown`: a press without the
//    trigger does not execute even if the trigger is pressed before mouse up);
//  * execution on mouse up, same-line check (`_onEditorMouseUp`);
//  * `mouseMiddleClickAction`: `openLink` opens a link on a middle click
//    without a modifier, `ctrlLeftClick` redirects a middle click to a
//    trigger-modified left click, `default` does not open;
//  * keydown cancellation (`_onEditorKeyDown`'s `hasTriggerModifier` branch
//    cancels the active link decoration / inlay active part; a trigger key or
//    trigger+side key re-activates) and trigger-key release cancellation.
//
// Reference (`bfbf12b35b9` = VS Code 1.148.0):
//  * `src/vs/editor/contrib/gotoSymbol/browser/link/clickLinkGesture.ts`
//    `:22-51` (ClickLinkMouseEvent, middle-click redirect), `:188-192`
//    (mouse move), `:194-201` (mousedown capture), `:203-209` (mouseup
//    execute), `:211-229` (keydown/keyup cancel).
//  * `src/vs/editor/contrib/links/browser/links.ts:210-219,292-301`
//    (`LinkDetector.onEditorMouseUp` / `isEnabled`).
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts:324-366`
//    (`onExecute` does not re-check the trigger; `onCancel` clears the active
//    part) and `:627-633` (underline/colour gated on `hasTriggerModifier`).
//  * `src/vs/editor/common/config/editorOptions.ts:6645-6649,7102`
//    `MouseMiddleClickAction = 'default' | 'openLink' | 'ctrlLeftClick'`.
//
// Dependency on delivered diffs:
//  * gesture state + option enum: `click_link_trigger_modifier.dart` /
//    `editor_options.dart` (final diff).
//  * pointer-down capture / mouse-up execution / middle click:
//    `/tmp/wave173-ay-view.diff` (`monaco_editor_view.dart`).
//  * keydown-cancellation of link hover / inlay active part:
//    `/tmp/wave173-ay-semi.diff` (`semi_code_editor.dart`).
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show kMiddleMouseButton, kPrimaryButton;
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
    show DefinitionProvider, DefinitionService, MonacoLocation;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/line_injected_text.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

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

class _DefinitionProvider implements DefinitionProvider {
  @override
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) async => <MonacoLocation>[MonacoLocation(range: Range(2, 1, 2, 4))];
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

/// `detected-link-active` highlight: inline `editorLink.activeForeground` at
/// 14% alpha (`SemiCodeEditor._decorations`).
List<EditorDecoration> _linkHighlightDecorations(WidgetTester tester) =>
    _decorations(tester)
        .where(
          (EditorDecoration d) =>
              d.kind == EditorDecorationKind.inline &&
              (d.color.a - 0.14).abs() < 0.01,
        )
        .toList();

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
  MonacoMouseMiddleClickAction mouseMiddleClickAction =
      MonacoMouseMiddleClickAction.defaultAction,
  List<MonacoInlayHint> hints = const <MonacoInlayHint>[],
  ValueChanged<MonacoLocation>? onOpenLocation,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'var x',
    options: MonacoEditorOptions(
      mouseMiddleClickAction: mouseMiddleClickAction,
    ),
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

Future<MonacoEditorController> _pumpLinkEditor(
  WidgetTester tester, {
  required DocumentLinkService linkService,
  required List<String> opened,
  MonacoMouseMiddleClickAction mouseMiddleClickAction =
      MonacoMouseMiddleClickAction.defaultAction,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'abcdefghij',
    options: MonacoEditorOptions(
      mouseMiddleClickAction: mouseMiddleClickAction,
    ),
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

/// Presses the mouse at [position] and releases it without any key pressed or
/// released in between; the caller is responsible for keyboard modifiers
/// around the whole press/release sequence.
Future<TestGesture> _mouseDown(
  WidgetTester tester,
  Offset position, {
  int buttons = kPrimaryButton,
}) async {
  final TestGesture gesture = await tester.startGesture(
    position,
    kind: PointerDeviceKind.mouse,
    buttons: buttons,
  );
  await tester.pump();
  return gesture;
}

/// Presses [modifier] while the mouse is down, then releases the button.
Future<void> _mouseUpWithTrigger(
  WidgetTester tester,
  TestGesture gesture,
  LogicalKeyboardKey modifier,
) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.pump();
  await gesture.up();
  await tester.pump();
  await tester.sendKeyUpEvent(modifier);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 10));
}

/// Middle click (press + release) at [position] with no keyboard modifier.
Future<void> _middleClick(WidgetTester tester, Offset position) async {
  final TestGesture gesture = await _mouseDown(
    tester,
    position,
    buttons: kMiddleMouseButton,
  );
  await gesture.up();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 10));
}

void main() {
  group('mousedown trigger capture / mouse-up execution', () {
    testWidgets(
      'inlay link: holding the trigger after mousedown does not execute '
      '(mousedown without trigger)',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<MonacoLocation> opened = <MonacoLocation>[];
          final _InlayEditor editor = await _pumpInlayEditor(
            tester,
            hints: <MonacoInlayHint>[_inlayLocationHint()],
            onOpenLocation: opened.add,
          );
          // `clickLinkGesture.ts:194-201`: the flag is recorded at mousedown.
          final TestGesture gesture = await _mouseDown(
            tester,
            editor.columnOffset(5),
          );
          await _mouseUpWithTrigger(
            tester,
            gesture,
            LogicalKeyboardKey.controlLeft,
          );
          expect(
            opened,
            isEmpty,
            reason: 'the trigger was pressed after mousedown; no execute',
          );
        });
      },
    );

    testWidgets(
      'inlay link: trigger held at mousedown executes on mouse up, not down',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<MonacoLocation> opened = <MonacoLocation>[];
          final _InlayEditor editor = await _pumpInlayEditor(
            tester,
            hints: <MonacoInlayHint>[_inlayLocationHint()],
            onOpenLocation: opened.add,
          );
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          addTearDown(
            () => tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft),
          );
          final TestGesture gesture = await _mouseDown(
            tester,
            editor.columnOffset(5),
          );
          expect(
            opened,
            isEmpty,
            reason: '`onExecute` fires on mouse up (`:203-209`), not mousedown',
          );
          await gesture.up();
          await tester.pump();
          expect(opened, hasLength(1));
        });
      },
    );

    testWidgets('inlay link: trigger released before mouse up still executes '
        '(captured at mousedown; keyup only fires onCancel)', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.linux, () async {
        final List<MonacoLocation> opened = <MonacoLocation>[];
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          hints: <MonacoInlayHint>[_inlayLocationHint()],
          onOpenLocation: opened.add,
        );
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        final TestGesture gesture = await _mouseDown(
          tester,
          editor.columnOffset(5),
        );
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        await gesture.up();
        await tester.pump();
        expect(opened, hasLength(1));
      });
    });

    testWidgets(
      'document link: holding the trigger after mousedown does not open',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<String> opened = <String>[];
          await _pumpLinkEditor(
            tester,
            linkService: _linkService('https://example.com'),
            opened: opened,
          );
          final TestGesture gesture = await _mouseDown(
            tester,
            _linkTargetPoint(tester),
          );
          await _mouseUpWithTrigger(
            tester,
            gesture,
            LogicalKeyboardKey.controlLeft,
          );
          expect(opened, isEmpty);
        });
      },
    );

    testWidgets(
      'document link: trigger at mousedown opens on mouse up and the handled '
      'click does not move the caret',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<String> opened = <String>[];
          final MonacoEditorController controller = await _pumpLinkEditor(
            tester,
            linkService: _linkService('https://example.com'),
            opened: opened,
          );
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          addTearDown(
            () => tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft),
          );
          final TestGesture gesture = await _mouseDown(
            tester,
            _linkTargetPoint(tester),
          );
          expect(opened, isEmpty);
          expect(
            controller.primarySelection,
            Selection(1, 1, 1, 1),
            reason: 'a press on a link candidate defers the tap',
          );
          await gesture.up();
          await tester.pump();
          expect(opened, <String>['https://example.com']);
          expect(
            controller.primarySelection.startColumn,
            1,
            reason: 'the handled link consumes the click (legacy port gate)',
          );
        });
      },
    );

    testWidgets(
      'mousedown trigger on a line, release on another line does not execute',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<MonacoLocation> opened = <MonacoLocation>[];
          final MonacoEditorController controller = MonacoEditorController(
            text: 'var x\nvar y',
            options: MonacoEditorOptions(),
          );
          addTearDown(controller.dispose);
          final InlayHintService service = InlayHintService();
          service.registry.register(
            selector: const LanguageSelector.language('plaintext'),
            provider: _FixedHintProvider(<MonacoInlayHint>[
              _inlayLocationHint(),
            ]),
          );
          await tester.pumpWidget(
            _host(
              SemiCodeEditor(
                controller: controller,
                inlayHintService: service,
                onOpenLocation: opened.add,
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pump();
          final MonacoEditorView view = tester.widget<MonacoEditorView>(
            find.byType(MonacoEditorView),
          );
          final EditorLineWidget row = tester
              .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
              .firstWhere((EditorLineWidget row) => row.line.lineNumber == 1);
          final RenderEditorLine render = tester.renderObject<RenderEditorLine>(
            find.byWidget(row),
          );
          final Offset origin = tester.getTopLeft(
            find.byType(MonacoEditorView),
          );
          final Offset column5 =
              origin +
              Offset(
                render.localOffsetOfColumn(5),
                view.metrics.lineHeight / 2,
              );
          // Drag from line 1 to line 2: `onMouseDrag` resets the gesture
          // (`clickLinkGesture.ts:170`), and the line number differs.
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          addTearDown(
            () => tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft),
          );
          final TestGesture gesture = await _mouseDown(tester, column5);
          await gesture.moveTo(
            column5 + Offset(0, view.metrics.lineHeight * 1.5),
          );
          await tester.pump();
          await gesture.up();
          await tester.pump();
          expect(opened, isEmpty);
        });
      },
    );

    testWidgets(
      'a plain trigger-modified click outside a link keeps the definition '
      'fallback at mouse up',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<String> opened = <String>[];
          final MonacoEditorController controller = await _pumpLinkEditor(
            tester,
            linkService: _linkService('https://example.com'),
            opened: opened,
          );
          // Click on column 11 (past the link range 1..10).
          final MonacoEditorView view = tester.widget<MonacoEditorView>(
            find.byType(MonacoEditorView),
          );
          final Offset origin = tester.getTopLeft(
            find.byType(MonacoEditorView),
          );
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          addTearDown(
            () => tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft),
          );
          final TestGesture gesture = await _mouseDown(
            tester,
            origin +
                Offset(
                  view.metrics.charWidth * 10.5,
                  view.metrics.lineHeight / 2,
                ),
          );
          await gesture.up();
          await tester.pump();
          expect(opened, isEmpty);
          expect(
            controller.primarySelection.startColumn,
            isNot(1),
            reason: 'no link handled; the tap semantics run at mouse up',
          );
        });
      },
    );

    testWidgets(
      'a middle click with openLink outside every link does not fall through '
      'to Go to Definition (goToDefinitionAtPosition.ts:285-291 requires '
      'isLeftClick)',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final MonacoEditorController controller = MonacoEditorController(
            text: 'abcdefghij',
            options: MonacoEditorOptions(
              mouseMiddleClickAction: MonacoMouseMiddleClickAction.openLink,
            ),
          );
          addTearDown(controller.dispose);
          final DocumentLinkService service = _linkService(
            'https://example.com',
          );
          final DefinitionService definition = DefinitionService();
          definition.registry.register(
            selector: const LanguageSelector.language('plaintext'),
            provider: _DefinitionProvider(),
          );
          await tester.pumpWidget(
            _host(
              SemiCodeEditor(
                controller: controller,
                documentLinkService: service,
                definitionService: definition,
                onOpenLink: (String _) {},
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 130));
          await tester.pump();
          expect(controller.primarySelection, Selection(1, 1, 1, 1));
          final MonacoEditorView view = tester.widget<MonacoEditorView>(
            find.byType(MonacoEditorView),
          );
          final Offset origin = tester.getTopLeft(
            find.byType(MonacoEditorView),
          );
          // Column 11 is past the link range 1..10.
          await _middleClick(
            tester,
            origin +
                Offset(
                  view.metrics.charWidth * 10.5,
                  view.metrics.lineHeight / 2,
                ),
          );
          await tester.pump(const Duration(milliseconds: 20));
          expect(
            controller.primarySelection.startLineNumber,
            1,
            reason:
                'no definition navigation (would move to line 2); the '
                'definition fallback requires a left click '
                '(goToDefinitionAtPosition.ts:285-291)',
          );
        });
      },
    );

    testWidgets(
      'a trigger-modified left click outside every link still reaches the '
      'definition fallback (isLeftClick true)',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final MonacoEditorController controller = MonacoEditorController(
            text: 'abcdefghij',
          );
          addTearDown(controller.dispose);
          final DocumentLinkService service = _linkService(
            'https://example.com',
          );
          final DefinitionService definition = DefinitionService();
          definition.registry.register(
            selector: const LanguageSelector.language('plaintext'),
            provider: _DefinitionProvider(),
          );
          await tester.pumpWidget(
            _host(
              SemiCodeEditor(
                controller: controller,
                documentLinkService: service,
                definitionService: definition,
                onOpenLink: (String _) {},
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 130));
          await tester.pump();
          final MonacoEditorView view = tester.widget<MonacoEditorView>(
            find.byType(MonacoEditorView),
          );
          final Offset origin = tester.getTopLeft(
            find.byType(MonacoEditorView),
          );
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          addTearDown(
            () => tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft),
          );
          final TestGesture gesture = await _mouseDown(
            tester,
            origin +
                Offset(
                  view.metrics.charWidth * 10.5,
                  view.metrics.lineHeight / 2,
                ),
          );
          await gesture.up();
          await tester.pump(const Duration(milliseconds: 20));
          await tester.pump();
          // `goToDefinitionAtPosition.ts:303-307` `gotoDefinition` jumps to
          // the definition location; the port's definition picker applies the
          // provider's range clamped to the single-line model.
          expect(controller.primarySelection.endColumn, 4);
          expect(controller.primarySelection.startColumn, 1);
        });
      },
    );
  });

  group('mouseMiddleClickAction', () {
    testWidgets('document link: openLink opens on a middle click without a '
        'modifier', (WidgetTester tester) async {
      await _withPlatform(TargetPlatform.linux, () async {
        final List<String> opened = <String>[];
        await _pumpLinkEditor(
          tester,
          linkService: _linkService('https://example.com'),
          opened: opened,
          mouseMiddleClickAction: MonacoMouseMiddleClickAction.openLink,
        );
        await _middleClick(tester, _linkTargetPoint(tester));
        expect(opened, <String>['https://example.com']);
      });
    });

    testWidgets('document link: default middle click does not open', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.linux, () async {
        final List<String> opened = <String>[];
        await _pumpLinkEditor(
          tester,
          linkService: _linkService('https://example.com'),
          opened: opened,
        );
        await _middleClick(tester, _linkTargetPoint(tester));
        expect(opened, isEmpty);
      });
    });

    testWidgets('document link: ctrlLeftClick redirects a middle click to a '
        'trigger-modified left click', (WidgetTester tester) async {
      await _withPlatform(TargetPlatform.linux, () async {
        final List<String> opened = <String>[];
        await _pumpLinkEditor(
          tester,
          linkService: _linkService('https://example.com'),
          opened: opened,
          mouseMiddleClickAction: MonacoMouseMiddleClickAction.ctrlLeftClick,
        );
        await _middleClick(tester, _linkTargetPoint(tester));
        expect(opened, <String>['https://example.com']);
      });
    });

    testWidgets('inlay link: openLink opens on a middle click without a '
        'modifier', (WidgetTester tester) async {
      await _withPlatform(TargetPlatform.linux, () async {
        final List<MonacoLocation> opened = <MonacoLocation>[];
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          mouseMiddleClickAction: MonacoMouseMiddleClickAction.openLink,
          hints: <MonacoInlayHint>[_inlayLocationHint()],
          onOpenLocation: opened.add,
        );
        await _middleClick(tester, editor.columnOffset(5));
        expect(opened, hasLength(1));
        expect(opened.single.uri, 'file:///target.dart');
      });
    });

    testWidgets('inlay link: default middle click does not open', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.linux, () async {
        final List<MonacoLocation> opened = <MonacoLocation>[];
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          hints: <MonacoInlayHint>[_inlayLocationHint()],
          onOpenLocation: opened.add,
        );
        await _middleClick(tester, editor.columnOffset(5));
        expect(opened, isEmpty);
      });
    });

    testWidgets('inlay link: ctrlLeftClick redirects a middle click to a '
        'trigger-modified left click', (WidgetTester tester) async {
      await _withPlatform(TargetPlatform.linux, () async {
        final List<MonacoLocation> opened = <MonacoLocation>[];
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          mouseMiddleClickAction: MonacoMouseMiddleClickAction.ctrlLeftClick,
          hints: <MonacoInlayHint>[_inlayLocationHint()],
          onOpenLocation: opened.add,
        );
        await _middleClick(tester, editor.columnOffset(5));
        expect(opened, hasLength(1));
      });
    });

    testWidgets('unknown mouseMiddleClickAction falls back to default (no '
        'open)', (WidgetTester tester) async {
      await _withPlatform(TargetPlatform.linux, () async {
        final List<String> opened = <String>[];
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abcdefghij',
          // Raw extraOptions value reaches the gesture through optionValue
          // only if typed; an unknown typed value normalizes to default.
          options: MonacoEditorOptions(mouseMiddleClickAction: 'paste'),
        );
        addTearDown(controller.dispose);
        final DocumentLinkService service = _linkService('https://example.com');
        await tester.pumpWidget(
          _host(
            SemiCodeEditor(
              controller: controller,
              documentLinkService: service,
              onOpenLink: opened.add,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 130));
        await tester.pump();
        expect(
          controller.options.mouseMiddleClickAction,
          MonacoMouseMiddleClickAction.defaultAction,
        );
        await _middleClick(tester, _linkTargetPoint(tester));
        expect(opened, isEmpty);
      });
    });
  });

  group('keydown cancellation / trigger key release (hover state)', () {
    testWidgets('document link: another key held with the trigger cancels the '
        'active decoration; the trigger keydown restores it', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.linux, () async {
        final List<String> opened = <String>[];
        await _pumpLinkEditor(
          tester,
          linkService: _linkService('https://example.com'),
          opened: opened,
        );
        final TestGesture hover = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await hover.addPointer(location: _linkTargetPoint(tester));
        await hover.moveTo(_linkTargetPoint(tester));
        await tester.pump();
        addTearDown(hover.removePointer);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(_linkHighlightDecorations(tester), hasLength(1));

        // `clickLinkGesture.ts:220-222`: another key with the trigger cancels.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
        await tester.pump();
        expect(
          _linkHighlightDecorations(tester),
          isEmpty,
          reason: 'another key with Ctrl cancels the active link decoration',
        );
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
        await tester.pump();
        expect(
          _linkHighlightDecorations(tester),
          isEmpty,
          reason: 'keyup of the other key does not restore',
        );

        // Trigger keydown fires onMouseMoveOrRelevantKeyDown (`:211-219`).
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(_linkHighlightDecorations(tester), hasLength(1));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        // `_onEditorKeyUp` trigger-key release cancels (`:225-229`).
        expect(_linkHighlightDecorations(tester), isEmpty);
      });
    });

    testWidgets('inlay link: another key held with the trigger clears the '
        'active part; the trigger keydown restores it', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.linux, () async {
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          hints: <MonacoInlayHint>[_inlayLocationHint()],
        );
        final TestGesture hover = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await hover.addPointer(location: editor.columnOffset(5));
        await hover.moveTo(editor.columnOffset(5));
        await tester.pump();
        addTearDown(hover.removePointer);
        expect(editor.labelCss()!.isActiveLink, isTrue);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(editor.labelCss()!.isActiveLink, isTrue);
        expect(editor.labelCss()!.hasTriggerModifier, isTrue);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
        await tester.pump();
        expect(
          editor.labelCss()!.isActiveLink,
          isFalse,
          reason:
              '`_activeInlayHintPart` is cleared by onCancel '
              '(inlayHintsController.ts:353)',
        );
        expect(editor.labelCss()!.textDecoration, isNull);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
        await tester.pump();
        expect(editor.labelCss()!.isActiveLink, isFalse);

        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(editor.labelCss()!.isActiveLink, isTrue);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        // Trigger-key release cancels the active part.
        expect(editor.labelCss()!.isActiveLink, isFalse);
      });
    });

    testWidgets('the trigger+side keydown re-activates after a cancel', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.linux, () async {
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          hints: <MonacoInlayHint>[_inlayLocationHint()],
        );
        final TestGesture hover = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await hover.addPointer(location: editor.columnOffset(5));
        await hover.moveTo(editor.columnOffset(5));
        await tester.pump();
        addTearDown(hover.removePointer);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(editor.labelCss()!.isActiveLink, isFalse);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        // Ctrl+Alt: the side key with the trigger fires
        // onMouseMoveOrRelevantKeyDown (`:216`).
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();
        expect(editor.labelCss()!.isActiveLink, isTrue);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
      });
    });
  });
}
