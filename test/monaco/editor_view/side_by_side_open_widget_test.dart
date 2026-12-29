// Upstream-derived widget tests for opening document links and inlay-hint
// location parts to the side while the side-by-side modifier is held.
//
// Reference (`bfbf12b35b9` = VS Code 1.148.0):
//  * `src/vs/editor/contrib/gotoSymbol/browser/link/clickLinkGesture.ts:48`
//    `ClickLinkMouseEvent.hasSideBySideModifier`; `createOptions` (:101-113)
//    maps `altKey` → Mac: trigger Meta / side Alt, non-Mac: trigger Ctrl / side
//    Alt; `ctrlCmd` → Mac: trigger Alt / side Meta, non-Mac: trigger Alt / side
//    Ctrl.
//  * `src/vs/editor/contrib/links/browser/links.ts:218`
//    `onEditorMouseUp`: `openLinkOccurrence(occurrence,
//    mouseEvent.hasSideBySideModifier, true)`; `:253`
//    `openerService.open(uri, { openToSide, fromUserGesture, ... })`;
//    `:292-301` `isEnabled` still requires `hasTriggerModifier`, so a
//    side-only click never opens. `CommandOpener.open`
//    (`src/vs/editor/browser/services/openerService.ts:32-60`) ignores
//    `openToSide`.
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsLocations.ts:104-110`
//    `goToDefinitionWithLocation`: `openToSide = event.hasSideBySideModifier`,
//    `canPeek = !openToSide && definitionLinkOpensInPeek && !isInPeek`, then
//    `DefinitionAction({ openToSide, openInPeek: canPeek }).run(...)`.
//  * `src/vs/editor/contrib/gotoSymbol/browser/goToCommands.ts:186,201-230`
//    `_openReference(..., openToSide, ...)` → `openCodeEditor(..., sideBySide)`;
//    a same-document location with `sideBySide` opens another editor pane
//    (`src/vs/editor/browser/services/openerService.ts:79-104` `EditorOpener`).
//  * `src/vs/editor/contrib/gotoSymbol/browser/link/goToDefinitionAtPosition.ts:64-69,303-307`
//    (definition-link Ctrl-hover) is not part of this port's click surface.
//
// Dependency on delivered diff:
//  * `semi_code_editor.dart` `/tmp/wave172-aq-semi.diff` (new
//    `SemiCodeEditor.onOpenLinkToSide`, `_acceptLocation(openToSide:)`,
//    `_openLinkOccurrence/_openLinkTarget(openToSide:)`, and the
//    `_linkSideBySideModifierPressed` helper read in `_handleLinkActivated` /
//    `_onInlayHintClick`). No view diff is needed: `MonacoEditorView`'s trigger
//    gates (`onLinkActivated` / `onInlayHintClick`) already require the trigger
//    modifier; semi reads the side-by-side modifier at the same pointer-down.
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart'
    show MonacoCommand;
import 'package:semi_design_flutter/src/monaco/language/document_link.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken, LanguageSelector;
import 'package:semi_design_flutter/src/monaco/language/navigation.dart'
    show MonacoLocation;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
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

class _LinkProvider implements DocumentLinkProvider {
  _LinkProvider(this.links);

  final List<MonacoDocumentLink> links;

  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async => links;
}

/// Runs [body] with `defaultTargetPlatform` forced to [platform], restoring the
/// previous override afterwards (same convention as wave171's
/// click_link_trigger_modifier_widget_test).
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

/// Presses [keys] in order, taps at [position], releases in reverse order.
/// `hasTriggerModifier` and `hasSideBySideModifier` are both read from the
/// mouse event's modifier flags upstream (`clickLinkGesture.ts:42,48`).
Future<void> _clickWith(
  WidgetTester tester,
  List<LogicalKeyboardKey> keys,
  Offset position,
) async {
  for (final LogicalKeyboardKey key in keys) {
    await tester.sendKeyDownEvent(key);
  }
  await tester.tapAt(position);
  for (final LogicalKeyboardKey key in keys.reversed) {
    await tester.sendKeyUpEvent(key);
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 10));
}

MonacoInlayHint _inlayLocationHint({
  MonacoLocation? location,
  MonacoCommand? command,
}) => MonacoInlayHint(
  position: const Position(1, 4),
  label: ': int',
  labelParts: <InlayHintLabelPart>[
    InlayHintLabelPart(
      label: ': int',
      location:
          location ??
          MonacoLocation(range: Range(1, 1, 1, 4), uri: 'file:///target.dart'),
      command: command,
    ),
  ],
  paddingLeft: false,
  paddingRight: false,
);

class _InlayEditor {
  _InlayEditor(this.controller, this.row, this.origin, this.lineHeight);

  final MonacoEditorController controller;
  final RenderEditorLine row;
  final Offset origin;
  final double lineHeight;

  Offset columnOffset(int column) =>
      origin + Offset(row.localOffsetOfColumn(column), lineHeight / 2);
}

Future<_InlayEditor> _pumpInlayEditor(
  WidgetTester tester, {
  MonacoMultiCursorModifier multiCursorModifier =
      MonacoMultiCursorModifier.altKey,
  List<MonacoInlayHint> hints = const <MonacoInlayHint>[],
  ValueChanged<MonacoLocation>? onOpenLocation,
  ValueChanged<MonacoLocation>? onOpenLocationToSide,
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
    featureHost(
      SemiCodeEditor(
        controller: controller,
        inlayHintService: service,
        onOpenLocation: onOpenLocation,
        onOpenLocationToSide: onOpenLocationToSide,
      ),
      width: 600,
      height: 240,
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
  );
}

class _LinkEditor {
  _LinkEditor(this.controller, this.origin, this.charWidth, this.lineHeight);

  final MonacoEditorController controller;
  final Offset origin;
  final double charWidth;
  final double lineHeight;

  Offset get targetPoint => origin + Offset(charWidth * 2, lineHeight / 2);
}

Future<_LinkEditor> _pumpLinkEditor(
  WidgetTester tester, {
  required DocumentLinkService linkService,
  required List<String> opened,
  List<String>? openedToSide,
  MonacoMultiCursorModifier multiCursorModifier =
      MonacoMultiCursorModifier.altKey,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'abcdefghij',
    options: MonacoEditorOptions(multiCursorModifier: multiCursorModifier),
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(
        controller: controller,
        documentLinkService: linkService,
        onOpenLink: opened.add,
        onOpenLinkToSide: openedToSide?.add,
      ),
      width: 600,
      height: 240,
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 130));
  await tester.pump();
  final MonacoEditorView view = tester.widget<MonacoEditorView>(
    find.byType(MonacoEditorView),
  );
  return _LinkEditor(
    controller,
    tester.getTopLeft(find.byType(MonacoEditorView)),
    view.metrics.charWidth,
    view.metrics.lineHeight,
  );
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

void main() {
  group('inlay-hint location part: trigger+side opens side-by-side', () {
    testWidgets('macOS+altKey: Cmd+click opens in place, Cmd+Option+click uses '
        'onOpenLocationToSide', (WidgetTester tester) async {
      await _withPlatform(TargetPlatform.macOS, () async {
        final List<MonacoLocation> opened = <MonacoLocation>[];
        final List<MonacoLocation> side = <MonacoLocation>[];
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          hints: <MonacoInlayHint>[_inlayLocationHint()],
          onOpenLocation: opened.add,
          onOpenLocationToSide: side.add,
        );
        // `clickLinkGesture.ts:103-106`: Mac+altKey -> trigger Meta, side Alt.
        await _clickWith(tester, <LogicalKeyboardKey>[
          LogicalKeyboardKey.altLeft,
        ], editor.columnOffset(5));
        expect(opened, isEmpty, reason: 'Option alone is not the trigger');
        expect(side, isEmpty);

        await _clickWith(tester, <LogicalKeyboardKey>[
          LogicalKeyboardKey.metaLeft,
        ], editor.columnOffset(5));
        expect(opened, hasLength(1));
        expect(opened.single.uri, 'file:///target.dart');
        expect(side, isEmpty);
        opened.clear();

        await _clickWith(tester, <LogicalKeyboardKey>[
          LogicalKeyboardKey.metaLeft,
          LogicalKeyboardKey.altLeft,
        ], editor.columnOffset(5));
        expect(
          side,
          hasLength(1),
          reason:
              '`inlayHintsLocations.ts:104`: openToSide = '
              'event.hasSideBySideModifier',
        );
        expect(side.single.uri, 'file:///target.dart');
        expect(side.single.range, Range(1, 1, 1, 4));
        expect(opened, isEmpty, reason: 'side click must not open in place');
      });
    });

    testWidgets(
      'non-macOS+altKey: Ctrl+click opens in place, Ctrl+Alt+click uses '
      'onOpenLocationToSide',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<MonacoLocation> opened = <MonacoLocation>[];
          final List<MonacoLocation> side = <MonacoLocation>[];
          final _InlayEditor editor = await _pumpInlayEditor(
            tester,
            hints: <MonacoInlayHint>[_inlayLocationHint()],
            onOpenLocation: opened.add,
            onOpenLocationToSide: side.add,
          );
          // `clickLinkGesture.ts:107-108`.
          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.altLeft,
          ], editor.columnOffset(5));
          expect(opened, isEmpty);
          expect(side, isEmpty);

          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.controlLeft,
          ], editor.columnOffset(5));
          expect(opened, hasLength(1));
          expect(side, isEmpty);
          opened.clear();

          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.controlLeft,
            LogicalKeyboardKey.altLeft,
          ], editor.columnOffset(5));
          expect(side, hasLength(1));
          expect(opened, isEmpty);
        });
      },
    );

    testWidgets(
      'macOS+ctrlCmd: Option+click opens in place, Option+Cmd+click uses '
      'onOpenLocationToSide',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.macOS, () async {
          final List<MonacoLocation> opened = <MonacoLocation>[];
          final List<MonacoLocation> side = <MonacoLocation>[];
          final _InlayEditor editor = await _pumpInlayEditor(
            tester,
            multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
            hints: <MonacoInlayHint>[_inlayLocationHint()],
            onOpenLocation: opened.add,
            onOpenLocationToSide: side.add,
          );
          // `editorOptions.ts:3723-3727` + `clickLinkGesture.ts:109-112`:
          // trigger Alt, side Meta.
          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.metaLeft,
          ], editor.columnOffset(5));
          expect(opened, isEmpty);
          expect(side, isEmpty);

          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.altLeft,
          ], editor.columnOffset(5));
          expect(opened, hasLength(1));
          expect(side, isEmpty);
          opened.clear();

          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.altLeft,
            LogicalKeyboardKey.metaLeft,
          ], editor.columnOffset(5));
          expect(side, hasLength(1));
          expect(opened, isEmpty);
        });
      },
    );

    testWidgets(
      'non-macOS+ctrlCmd: Alt+click opens in place, Alt+Ctrl+click uses '
      'onOpenLocationToSide',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<MonacoLocation> opened = <MonacoLocation>[];
          final List<MonacoLocation> side = <MonacoLocation>[];
          final _InlayEditor editor = await _pumpInlayEditor(
            tester,
            multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
            hints: <MonacoInlayHint>[_inlayLocationHint()],
            onOpenLocation: opened.add,
            onOpenLocationToSide: side.add,
          );
          // `clickLinkGesture.ts:113`: trigger Alt, side Ctrl.
          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.controlLeft,
          ], editor.columnOffset(5));
          expect(opened, isEmpty);
          expect(side, isEmpty);

          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.altLeft,
          ], editor.columnOffset(5));
          expect(opened, hasLength(1));
          expect(side, isEmpty);
          opened.clear();

          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.altLeft,
            LogicalKeyboardKey.controlLeft,
          ], editor.columnOffset(5));
          expect(side, hasLength(1));
          expect(opened, isEmpty);
        });
      },
    );

    testWidgets(
      'without onOpenLocationToSide a side click falls back to onOpenLocation',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<MonacoLocation> opened = <MonacoLocation>[];
          final _InlayEditor editor = await _pumpInlayEditor(
            tester,
            hints: <MonacoInlayHint>[_inlayLocationHint()],
            onOpenLocation: opened.add,
          );
          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.controlLeft,
            LogicalKeyboardKey.altLeft,
          ], editor.columnOffset(5));
          expect(
            opened,
            hasLength(1),
            reason: 'no side hook: the host opener is the port fallback',
          );
          expect(opened.single.uri, 'file:///target.dart');
        });
      },
    );

    testWidgets(
      'same-document location opened to the side goes to the side hook with a '
      'null uri and does not move the selection in place',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<MonacoLocation> opened = <MonacoLocation>[];
          final List<MonacoLocation> side = <MonacoLocation>[];
          final _InlayEditor editor = await _pumpInlayEditor(
            tester,
            hints: <MonacoInlayHint>[
              _inlayLocationHint(
                location: MonacoLocation(range: Range(1, 1, 1, 3)),
              ),
            ],
            onOpenLocation: opened.add,
            onOpenLocationToSide: side.add,
          );
          final Selection before = editor.controller.primarySelection;
          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.controlLeft,
            LogicalKeyboardKey.altLeft,
          ], editor.columnOffset(5));
          expect(side, hasLength(1));
          expect(side.single.uri, isNull, reason: 'null uri = this document');
          expect(side.single.range, Range(1, 1, 1, 3));
          expect(opened, isEmpty);
          expect(
            editor.controller.primarySelection,
            before,
            reason:
                '`DefinitionAction({openToSide: true})` opens a side editor '
                'instead of jumping in place',
          );
          // A plain trigger click on the same-document location still jumps in
          // place (`_acceptLocation`'s uri-less path).
          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.controlLeft,
          ], editor.columnOffset(5));
          expect(editor.controller.primarySelection.startLineNumber, 1);
          expect(editor.controller.primarySelection.startColumn, 1);
          expect(editor.controller.primarySelection.endColumn, 3);
        });
      },
    );

    testWidgets(
      'a command-only inlay part executes its command regardless of the side '
      'modifier and never calls the open hooks',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          int sideRuns = 0;
          int plainRuns = 0;
          final List<MonacoLocation> opened = <MonacoLocation>[];
          final List<MonacoLocation> side = <MonacoLocation>[];
          final _InlayEditor editor = await _pumpInlayEditor(
            tester,
            hints: <MonacoInlayHint>[
              MonacoInlayHint(
                position: const Position(1, 4),
                label: ': int',
                labelParts: <InlayHintLabelPart>[
                  InlayHintLabelPart(
                    label: ': int',
                    command: MonacoCommand(
                      id: 'inlay.cmd',
                      title: 'Run',
                      arguments: <Object?>[7],
                    ),
                  ),
                ],
                paddingLeft: false,
                paddingRight: false,
              ),
            ],
            onOpenLocation: opened.add,
            onOpenLocationToSide: side.add,
          );
          editor.controller.registerCommand('inlay.cmd', (Object? value) {
            if (value == 7) sideRuns++;
          });
          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.controlLeft,
            LogicalKeyboardKey.altLeft,
          ], editor.columnOffset(5));
          // `inlayHintsController._installLinkGesture().onExecute`: a command
          // part runs `_invokeCommand`; `openToSide` only feeds
          // `goToDefinitionWithLocation` for a location part.
          expect(sideRuns, 1);
          expect(opened, isEmpty);
          expect(side, isEmpty);

          editor.controller.registerCommand('inlay.cmd', (Object? value) {
            if (value == 7) plainRuns++;
          });
          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.controlLeft,
          ], editor.columnOffset(5));
          expect(plainRuns, 1);
        });
      },
    );
  });

  group('document link: trigger+side calls onOpenLinkToSide', () {
    testWidgets('macOS+altKey: Cmd+click opens the link, Cmd+Option+click uses '
        'onOpenLinkToSide', (WidgetTester tester) async {
      await _withPlatform(TargetPlatform.macOS, () async {
        final List<String> opened = <String>[];
        final List<String> side = <String>[];
        final _LinkEditor editor = await _pumpLinkEditor(
          tester,
          linkService: _linkService('https://example.com'),
          opened: opened,
          openedToSide: side,
        );
        // `clickLinkGesture.ts:103-106`: trigger Meta, side Alt.
        await _clickWith(tester, <LogicalKeyboardKey>[
          LogicalKeyboardKey.altLeft,
        ], editor.targetPoint);
        expect(opened, isEmpty);
        expect(side, isEmpty);

        await _clickWith(tester, <LogicalKeyboardKey>[
          LogicalKeyboardKey.metaLeft,
        ], editor.targetPoint);
        expect(opened, <String>['https://example.com']);
        expect(side, isEmpty);
        opened.clear();

        await _clickWith(tester, <LogicalKeyboardKey>[
          LogicalKeyboardKey.altLeft,
          LogicalKeyboardKey.metaLeft,
        ], editor.targetPoint);
        expect(
          side,
          <String>['https://example.com'],
          reason:
              '`links.ts:218`: openLinkOccurrence(occurrence, '
              'mouseEvent.hasSideBySideModifier, true)',
        );
        expect(opened, isEmpty, reason: 'side click must not open in place');
      });
    });

    testWidgets(
      'non-macOS+altKey: Ctrl+click opens the link, Ctrl+Alt+click uses '
      'onOpenLinkToSide',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<String> opened = <String>[];
          final List<String> side = <String>[];
          final _LinkEditor editor = await _pumpLinkEditor(
            tester,
            linkService: _linkService('https://example.com'),
            opened: opened,
            openedToSide: side,
          );
          // `clickLinkGesture.ts:107-108`: trigger Ctrl, side Alt.
          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.altLeft,
          ], editor.targetPoint);
          expect(opened, isEmpty);
          expect(side, isEmpty);

          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.controlLeft,
          ], editor.targetPoint);
          expect(opened, <String>['https://example.com']);
          expect(side, isEmpty);
          opened.clear();

          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.controlLeft,
            LogicalKeyboardKey.altLeft,
          ], editor.targetPoint);
          expect(side, <String>['https://example.com']);
          expect(opened, isEmpty);
        });
      },
    );

    testWidgets(
      'macOS+ctrlCmd: Option+click opens the link, Option+Cmd+click uses '
      'onOpenLinkToSide (trigger Alt, side Meta)',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.macOS, () async {
          final List<String> opened = <String>[];
          final List<String> side = <String>[];
          final _LinkEditor editor = await _pumpLinkEditor(
            tester,
            multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
            linkService: _linkService('https://example.com'),
            opened: opened,
            openedToSide: side,
          );
          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.altLeft,
          ], editor.targetPoint);
          expect(opened, <String>['https://example.com']);
          expect(side, isEmpty);
          opened.clear();

          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.metaLeft,
          ], editor.targetPoint);
          expect(opened, isEmpty, reason: 'Cmd alone is the side key');
          expect(side, isEmpty);

          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.metaLeft,
            LogicalKeyboardKey.altLeft,
          ], editor.targetPoint);
          expect(side, <String>['https://example.com']);
          expect(opened, isEmpty);
        });
      },
    );

    testWidgets(
      'non-macOS+ctrlCmd: Alt+click opens the link, Alt+Ctrl+click uses '
      'onOpenLinkToSide (trigger Alt, side Ctrl)',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<String> opened = <String>[];
          final List<String> side = <String>[];
          final _LinkEditor editor = await _pumpLinkEditor(
            tester,
            multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
            linkService: _linkService('https://example.com'),
            opened: opened,
            openedToSide: side,
          );
          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.altLeft,
          ], editor.targetPoint);
          expect(opened, <String>['https://example.com']);
          expect(side, isEmpty);
          opened.clear();

          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.controlLeft,
          ], editor.targetPoint);
          expect(opened, isEmpty, reason: 'Ctrl alone is the side key');
          expect(side, isEmpty);

          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.altLeft,
            LogicalKeyboardKey.controlLeft,
          ], editor.targetPoint);
          expect(side, <String>['https://example.com']);
          expect(opened, isEmpty);
        });
      },
    );

    testWidgets(
      'without onOpenLinkToSide a side click falls back to onOpenLink',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<String> opened = <String>[];
          final _LinkEditor editor = await _pumpLinkEditor(
            tester,
            linkService: _linkService('https://example.com'),
            opened: opened,
          );
          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.controlLeft,
            LogicalKeyboardKey.altLeft,
          ], editor.targetPoint);
          expect(opened, <String>['https://example.com']);
        });
      },
    );

    testWidgets(
      'a command: link executes with the side modifier held and never calls '
      'the link open hooks',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          int commands = 0;
          final List<String> opened = <String>[];
          final List<String> side = <String>[];
          final _LinkEditor editor = await _pumpLinkEditor(
            tester,
            linkService: _linkService('command:side.cmd'),
            opened: opened,
            openedToSide: side,
          );
          editor.controller.registerCommand('side.cmd', (Object? argument) {
            commands++;
          });
          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.controlLeft,
            LogicalKeyboardKey.altLeft,
          ], editor.targetPoint);
          // `CommandOpener.open` ignores `openToSide` and executes the command.
          expect(commands, 1);
          expect(opened, isEmpty);
          expect(side, isEmpty);
        });
      },
    );

    testWidgets(
      'a side-only press of the side modifier does not activate the document '
      'link (LinkDetector.isEnabled requires the trigger modifier)',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.linux, () async {
          final List<String> opened = <String>[];
          final List<String> side = <String>[];
          final _LinkEditor editor = await _pumpLinkEditor(
            tester,
            linkService: _linkService('https://example.com'),
            opened: opened,
            openedToSide: side,
          );
          // Linux + altKey: side key is Alt, trigger is Ctrl.
          await _clickWith(tester, <LogicalKeyboardKey>[
            LogicalKeyboardKey.altLeft,
          ], editor.targetPoint);
          expect(opened, isEmpty);
          expect(side, isEmpty);
        });
      },
    );
  });
}
