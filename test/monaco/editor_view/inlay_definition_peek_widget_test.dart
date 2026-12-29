// Upstream-derived widget tests for the inlay-hint label-part definition
// click: `definitionLinkOpensInPeek` opens the peek, the side-by-side
// modifier suppresses it, and a host-provided `isInPeek` prevents a nested
// peek.
//
// Reference (`bfbf12b35b9` = VS Code 1.148.0):
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsLocations.ts:104-110`
//    `goToDefinitionWithLocation`: `openToSide = event.hasSideBySideModifier`;
//    `isInPeek = PeekContext.inPeekEditor.getValue(contextKeyService)`;
//    `canPeek = !openToSide && editor.getOption(EditorOption.definitionLinkOpensInPeek)
//     && !isInPeek`; then
//    `new DefinitionAction({ openToSide, openInPeek: canPeek, muteMessage: true }, ...)`.
//  * `src/vs/editor/contrib/gotoSymbol/browser/goToCommands.ts:177-199`
//    `SymbolNavigationAction._onResult`: with `openInPeek` set the peek opens
//    (`_openInPeek` → `ReferencesController.toggleWidget`) and the caret does
//    not jump; otherwise the first reference is opened (`_openReference`, with
//    `openToSide` honoured).
//  * `src/vs/editor/contrib/peekView/browser/peekView.ts:60-73` —
//    `PeekContext.inPeekEditor` is bound when the editor itself is hosted
//    inside a peek view; the port exposes the host-provided counterpart as
//    `SemiCodeEditor.isInPeek` (default `false`).
//  * `src/vs/editor/common/config/editorOptions.ts:6723-6725` —
//    `definitionLinkOpensInPeek`, `EditorBooleanOption`, default `false`.
//
// Dependency on delivered diffs (like wave172's `side_by_side_open_widget_test`):
//  * `semi_code_editor.dart` `/tmp/wave174-bc-semi.diff` — `_onInlayHintClick`
//    now builds `inlayHintDefinitionRequest(...)` with the live option value
//    and `widget.isInPeek`, opens the definition peek
//    (`_openLocationPicker`, the `monaco-location-picker` overlay) when
//    `openInPeek` and keeps `_acceptLocation` otherwise, plus the new
//    `SemiCodeEditor.isInPeek` flag.
//  * `editor_options.dart` (final diff) — typed
//    `MonacoEditorOptions.definitionLinkOpensInPeek` field (default `false`).
// Both are required for this file to compile; the RED-before run without them
// is recorded in `wave174_report.md`.
import 'package:flutter/foundation.dart'
    show TargetPlatform, ValueKey, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken, LanguageSelector;
import 'package:semi_design_flutter/src/monaco/language/navigation.dart'
    show MonacoLocation;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'upstream_feature_support.dart';

/// The port's peek surface for definitions (`_buildLocationPickerOverlay`'s
/// `ValueKey('monaco-location-picker')`), the same widget
/// `MonacoViewCommands.peekDefinition` opens.
const ValueKey<String> peekKey = ValueKey<String>('monaco-location-picker');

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

/// Runs [body] with `defaultTargetPlatform` forced to [platform] (same
/// convention as wave171/wave172 widget tests).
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

/// A label part whose location is this document when [uri] is null
/// (`_acceptLocation`'s select+reveal path) or a foreign document otherwise.
MonacoInlayHint _inlayLocationHint({String? uri}) => MonacoInlayHint(
  position: const Position(1, 4),
  label: ': int',
  labelParts: <InlayHintLabelPart>[
    InlayHintLabelPart(
      label: ': int',
      location: MonacoLocation(range: Range(1, 3, 1, 4), uri: uri),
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

  /// The caret's `(line, column)` before/after a click.
  (int, int) get caret => (
    controller.primarySelection.startLineNumber,
    controller.primarySelection.startColumn,
  );
}

Future<_InlayEditor> _pumpInlayEditor(
  WidgetTester tester, {
  MonacoEditorOptions? options,
  bool isInPeek = false,
  List<MonacoInlayHint> hints = const <MonacoInlayHint>[],
  ValueChanged<MonacoLocation>? onOpenLocation,
  ValueChanged<MonacoLocation>? onOpenLocationToSide,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'var x',
    options: options ?? MonacoEditorOptions(),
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
        isInPeek: isInPeek,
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

/// macOS: trigger = Meta, side-by-side = Alt (`clickLinkGesture.ts:101-113`).
Future<void> _triggerClick(_InlayEditor editor, WidgetTester tester) =>
    _clickWith(tester, <LogicalKeyboardKey>[
      LogicalKeyboardKey.metaLeft,
    ], editor.columnOffset(5));

Future<void> _triggerSideClick(_InlayEditor editor, WidgetTester tester) =>
    _clickWith(tester, <LogicalKeyboardKey>[
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.altLeft,
    ], editor.columnOffset(5));

void main() {
  group('inlay-hint location part: definitionLinkOpensInPeek gating '
      '(inlayHintsLocations.ts:104-110)', () {
    testWidgets(
      'option true → trigger click opens the definition peek and does not '
      'move the caret the plain-jump way',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.macOS, () async {
          final List<MonacoLocation> opened = <MonacoLocation>[];
          final _InlayEditor editor = await _pumpInlayEditor(
            tester,
            options: MonacoEditorOptions(definitionLinkOpensInPeek: true),
            hints: <MonacoInlayHint>[_inlayLocationHint()],
            onOpenLocation: opened.add,
          );
          final (int, int) before = editor.caret;
          expect(before, (1, 1), reason: 'caret starts at the document head');

          await _triggerClick(editor, tester);

          expect(
            find.byKey(peekKey),
            findsOneWidget,
            reason: 'openInPeek → `_openLocationPicker` (the definition peek)',
          );
          expect(find.text('定义'), findsOneWidget);
          expect(
            editor.caret,
            before,
            reason: '`_onResult` peeks instead of `_openReference` jumping',
          );
          expect(opened, isEmpty, reason: 'no host open for the peek branch');
        });
      },
    );

    testWidgets('option false (default) → trigger click keeps the plain jump', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.macOS, () async {
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          hints: <MonacoInlayHint>[_inlayLocationHint()],
        );
        expect(
          editor.controller.options.optionValue('definitionLinkOpensInPeek'),
          isFalse,
          reason: 'upstream default is false (editorOptions.ts:6723-6725)',
        );

        await _triggerClick(editor, tester);

        expect(find.byKey(peekKey), findsNothing);
        expect(editor.caret, (
          1,
          3,
        ), reason: 'the pre-wave174 jump: select+reveal at the location start');
      });
    });

    testWidgets('option true + side-by-side modifier → side open, no peek', (
      WidgetTester tester,
    ) async {
      await _withPlatform(TargetPlatform.macOS, () async {
        final List<MonacoLocation> opened = <MonacoLocation>[];
        final List<MonacoLocation> side = <MonacoLocation>[];
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          options: MonacoEditorOptions(definitionLinkOpensInPeek: true),
          hints: <MonacoInlayHint>[
            _inlayLocationHint(uri: 'file:///target.dart'),
          ],
          onOpenLocation: opened.add,
          onOpenLocationToSide: side.add,
        );
        final (int, int) before = editor.caret;

        await _triggerSideClick(editor, tester);

        expect(side, hasLength(1), reason: 'openToSide is honoured');
        expect(side.single.uri, 'file:///target.dart');
        expect(side.single.range, Range(1, 3, 1, 4));
        expect(
          find.byKey(peekKey),
          findsNothing,
          reason: 'canPeek = !openToSide && ...',
        );
        expect(opened, isEmpty, reason: 'side click must not open in place');
        expect(editor.caret, before);
      });
    });

    testWidgets(
      'option true + isInPeek → no nested peek, the jump runs instead',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.macOS, () async {
          final _InlayEditor editor = await _pumpInlayEditor(
            tester,
            options: MonacoEditorOptions(definitionLinkOpensInPeek: true),
            isInPeek: true,
            hints: <MonacoInlayHint>[_inlayLocationHint()],
          );

          await _triggerClick(editor, tester);

          expect(
            find.byKey(peekKey),
            findsNothing,
            reason: 'canPeek = ... && !isInPeek (peekView.ts:60-73)',
          );
          expect(editor.caret, (1, 3), reason: 'falls back to the jump');
        });
      },
    );

    testWidgets('the option reaches the widget from MonacoEditorOptions '
        '(typed field and extraOptions override)', (WidgetTester tester) async {
      await _withPlatform(TargetPlatform.macOS, () async {
        // Typed field round-trips through `optionValue`.
        final MonacoEditorOptions typed = MonacoEditorOptions(
          definitionLinkOpensInPeek: true,
        );
        expect(typed.optionValue('definitionLinkOpensInPeek'), isTrue);
        expect(
          MonacoEditorOptions().optionValue('definitionLinkOpensInPeek'),
          isFalse,
          reason: 'upstream default false (editorOptions.ts:6725)',
        );

        // ... and the value reaches the widget: the controller's live
        // options drive the click, so the typed field opens the peek.
        final _InlayEditor editor = await _pumpInlayEditor(
          tester,
          options: typed,
          hints: <MonacoInlayHint>[_inlayLocationHint()],
        );
        expect(
          editor.controller.options.optionValue('definitionLinkOpensInPeek'),
          isTrue,
        );
        await _triggerClick(editor, tester);
        expect(find.byKey(peekKey), findsOneWidget);
        expect(editor.caret, (1, 1), reason: 'peek, no jump');
      });
    });

    testWidgets(
      'extraOptions override opens the peek (stablePeek-style precedence)',
      (WidgetTester tester) async {
        await _withPlatform(TargetPlatform.macOS, () async {
          final _InlayEditor editor = await _pumpInlayEditor(
            tester,
            options: MonacoEditorOptions(
              extraOptions: <String, Object?>{
                'definitionLinkOpensInPeek': true,
              },
            ),
            hints: <MonacoInlayHint>[_inlayLocationHint()],
          );
          expect(
            editor.controller.options.optionValue('definitionLinkOpensInPeek'),
            isTrue,
          );

          await _triggerClick(editor, tester);

          expect(find.byKey(peekKey), findsOneWidget);
          expect(editor.caret, (1, 1), reason: 'peek, no jump');
        });
      },
    );
  });
}
