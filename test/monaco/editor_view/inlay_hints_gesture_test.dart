// Upstream-derived tests for the inlay-hint editor wiring:
// `editor.inlayHints` option feeding the injection layer, plus the hover and
// click gestures.
//
// Reference (`bfbf12b35b9`):
//  * `src/vs/editor/common/config/editorOptions.ts` — `inlayHints.maximumLength`
//    (default 43), `inlayHints.fontSize` (default 0 = editor font),
//    `inlayHints.fontFamily` (default '' = editor font);
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts` —
//    `onDidChangeConfiguration` re-schedules on `EditorOption.inlayHints`,
//    `_getLayoutInfo`, `_installLinkGesture` (`goToDefinitionWithLocation` /
//    `_invokeCommand`), `_installDblClickGesture` (`executeEdits('inlayHint.default')`);
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsHover.ts` —
//    `InlayHintsHover.computeAsync` (tooltip ordinals 0 / 1, link hint 10000,
//    "Double-click to insert" 10001).
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart'
    show MonacoCommand;
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken, LanguageSelector;
import 'package:semi_design_flutter/src/monaco/language/navigation.dart'
    show MonacoLocation;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/line_injected_text.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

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

class _HintEditor {
  _HintEditor(this.controller, this.row, this.origin, this.lineHeight);

  final MonacoEditorController controller;
  final RenderEditorLine row;
  final Offset origin;
  final double lineHeight;

  /// Global position at the middle of the 1-based rendered column [column].
  Offset columnOffset(int column) =>
      origin + Offset(row.localOffsetOfColumn(column), lineHeight / 2);

  List<LineInjectedText> injectedRuns() => LineInjectedText.fromDecorations(
    controller.model.getInjectedTextInInterval(0, controller.value.length),
  );
}

Future<_HintEditor> _pumpHintEditor(
  WidgetTester tester, {
  MonacoEditorOptions? options,
  List<MonacoInlayHint> hints = const <MonacoInlayHint>[],
  HoverService? hoverService,
  ValueChanged<MonacoLocation>? onOpenLocation,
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
    _host(
      SemiCodeEditor(
        controller: controller,
        inlayHintService: service,
        hoverService: hoverService,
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
  return _HintEditor(
    controller,
    tester.renderObject<RenderEditorLine>(find.byWidget(row)),
    tester.getTopLeft(find.byType(MonacoEditorView)),
    view.metrics.lineHeight,
  );
}

MonacoInlayHint _hint({
  String label = ': int',
  String? tooltip,
  List<InlayHintLabelPart>? labelParts,
  List<MonacoTextEdit> textEdits = const <MonacoTextEdit>[],
  bool paddingLeft = true,
  bool paddingRight = true,
}) => MonacoInlayHint(
  position: const Position(1, 4),
  label: label,
  labelParts: labelParts,
  tooltip: tooltip,
  textEdits: textEdits,
  paddingLeft: paddingLeft,
  paddingRight: paddingRight,
);

void main() {
  group('editor.inlayHints option wiring', () {
    testWidgets(
      'maximumLength comes from the option and re-decorates on change',
      (WidgetTester tester) async {
        final _HintEditor editor = await _pumpHintEditor(
          tester,
          options: MonacoEditorOptions(
            inlayHints: const MonacoInlayHintsOptions(maximumLength: 5),
          ),
          hints: <MonacoInlayHint>[
            _hint(label: 'abcdefghij', paddingLeft: false, paddingRight: false),
          ],
        );
        expect(
          _rowText(tester),
          'varabcde\u2026 x',
          reason: 'maximumLength 5 trims the 10-character label',
        );

        // `onDidChangeConfiguration` -> `scheduler.schedule()` when
        // `EditorOption.inlayHints` changed: 0 means unlimited upstream.
        editor.controller.options = editor.controller.options.copyWith(
          inlayHints: editor.controller.options.inlayHints.copyWith(
            maximumLength: 0,
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();
        expect(_rowText(tester), 'varabcdefghij x');
      },
    );

    testWidgets('inlayHints.fontSize feeds the injected padding width', (
      WidgetTester tester,
    ) async {
      final _HintEditor editor = await _pumpHintEditor(
        tester,
        options: MonacoEditorOptions(
          inlayHints: const MonacoInlayHintsOptions(fontSize: 9),
        ),
        hints: <MonacoInlayHint>[_hint()],
      );
      // `_getLayoutInfo`: fontSize 9 (> 5 and <= editor 14) stays, so the
      // padding half is `(9 / 3) | 0 = 3px` = 3/14 em.
      final LineInjectedText padding = editor.injectedRuns().firstWhere(
        (LineInjectedText run) => run.options.content.isEmpty,
      );
      expect(padding.options.widthInEm, closeTo(3 / 14, 1e-9));

      editor.controller.options = editor.controller.options.copyWith(
        inlayHints: editor.controller.options.inlayHints.copyWith(fontSize: 0),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      // fontSize 0 falls back to `editor.fontSize` (14): 4px = 4/14 em.
      final LineInjectedText updated = editor.injectedRuns().firstWhere(
        (LineInjectedText run) => run.options.content.isEmpty,
      );
      expect(updated.options.widthInEm, closeTo(4 / 14, 1e-9));
    });
  });

  group('inlay-hint hover participant', () {
    testWidgets('the hovered label part renders the inlay-hint hover rows', (
      WidgetTester tester,
    ) async {
      final HoverService hoverService = HoverService();
      final _HintEditor editor = await _pumpHintEditor(
        tester,
        hoverService: hoverService,
        hints: <MonacoInlayHint>[
          _hint(
            tooltip: 'hint tip',
            labelParts: <InlayHintLabelPart>[
              InlayHintLabelPart(
                label: ': int',
                tooltip: 'part tip',
                location: MonacoLocation(
                  range: Range(1, 1, 1, 4),
                  uri: 'file:///target.dart',
                ),
              ),
            ],
            textEdits: <MonacoTextEdit>[
              MonacoTextEdit(range: Range(1, 5, 1, 6), newText: 'y'),
            ],
          ),
        ],
      );
      // The label starts at rendered column 5 (padding-left materialised as one
      // cell, the label itself being `:\u00a0int`).
      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(editor.columnOffset(7)));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      expect(
        find.text('hint tip'),
        findsOneWidget,
        reason: 'item tooltip, ordinal 0',
      );
      expect(
        find.text('part tip'),
        findsOneWidget,
        reason: 'label part tooltip, ordinal 1',
      );
      expect(
        find.textContaining('Go to Definition'),
        findsOneWidget,
        reason: 'link hint, ordinal 10000',
      );
      expect(
        find.text('Double-click to insert'),
        findsOneWidget,
        reason: 'textEdits present, ordinal 10001',
      );
      // Only the inlay participant answered (the hover service has no
      // providers), so every rendered row is an inlay-hint row.
      expect(
        find.byKey(const ValueKey<String>('monaco-hover')),
        findsOneWidget,
      );
    });
  });

  group('inlay-hint link gesture', () {
    testWidgets('a trigger-modified click on a location opens it', (
      WidgetTester tester,
    ) async {
      final List<MonacoLocation> opened = <MonacoLocation>[];
      final _HintEditor editor = await _pumpHintEditor(
        tester,
        onOpenLocation: opened.add,
        hints: <MonacoInlayHint>[
          _hint(
            labelParts: <InlayHintLabelPart>[
              InlayHintLabelPart(
                label: ': int',
                location: MonacoLocation(
                  range: Range(1, 1, 1, 4),
                  uri: 'file:///target.dart',
                ),
              ),
            ],
          ),
        ],
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft));
      await tester.tapAt(editor.columnOffset(7));
      await tester.pump();

      // `_installLinkGesture().onExecute` -> `goToDefinitionWithLocation`.
      expect(opened, hasLength(1));
      expect(opened.single.uri, 'file:///target.dart');
      // The gesture consumes the click, so no caret movement / word selection.
      expect(editor.controller.primarySelection.startColumn, 1);
      expect(editor.controller.primarySelection.endColumn, 1);
    });

    testWidgets('a location wins over a command for the same part', (
      WidgetTester tester,
    ) async {
      final List<MonacoLocation> opened = <MonacoLocation>[];
      int commands = 0;
      final _HintEditor editor = await _pumpHintEditor(
        tester,
        onOpenLocation: opened.add,
        hints: <MonacoInlayHint>[
          _hint(
            labelParts: <InlayHintLabelPart>[
              InlayHintLabelPart(
                label: ': int',
                location: MonacoLocation(
                  range: Range(1, 1, 1, 4),
                  uri: 'file:///target.dart',
                ),
                command: MonacoCommand(id: 'inlay.cmd', title: 'Run'),
              ),
            ],
          ),
        ],
      );
      editor.controller.registerCommand('inlay.cmd', (Object? argument) {
        commands++;
      });
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft));
      await tester.tapAt(editor.columnOffset(7));
      await tester.pump();

      expect(opened, hasLength(1));
      expect(commands, 0, reason: '`part.location` wins over `part.command`');
    });

    testWidgets('a command-only part executes the command with its arguments', (
      WidgetTester tester,
    ) async {
      Object? argument;
      final _HintEditor editor = await _pumpHintEditor(
        tester,
        hints: <MonacoInlayHint>[
          _hint(
            labelParts: <InlayHintLabelPart>[
              InlayHintLabelPart(
                label: ': int',
                command: MonacoCommand(
                  id: 'inlay.cmd',
                  title: 'Run',
                  arguments: <Object?>[42],
                ),
              ),
            ],
          ),
        ],
      );
      editor.controller.registerCommand('inlay.cmd', (Object? value) {
        argument = value;
      });
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft));
      await tester.tapAt(editor.columnOffset(7));
      await tester.pump();

      // `_invokeCommand`: `executeCommand(command.id, ...command.arguments)`.
      expect(argument, 42);
    });
  });

  group('inlay-hint double-click gesture', () {
    testWidgets('a double click applies the hint textEdits', (
      WidgetTester tester,
    ) async {
      final _HintEditor editor = await _pumpHintEditor(
        tester,
        hints: <MonacoInlayHint>[
          _hint(
            textEdits: <MonacoTextEdit>[
              MonacoTextEdit(range: Range(1, 5, 1, 6), newText: 'y'),
            ],
          ),
        ],
      );
      // Two presses inside the platform double-click interval target the same
      // injection, so the second one is `_clickCount == 2`.
      await tester.tapAt(editor.columnOffset(7));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(editor.columnOffset(7));
      await tester.pump();
      await tester.pump();

      // `EditOperation.replace` for `hint.textEdits` applied as one batch.
      expect(editor.controller.value, 'var y');
    });

    testWidgets('a double click on plain model text still selects the word', (
      WidgetTester tester,
    ) async {
      final _HintEditor editor = await _pumpHintEditor(
        tester,
        hints: <MonacoInlayHint>[_hint()],
      );
      // `v` / `a` / `r` is model text, not injected text: the gesture must not
      // consume the double click.
      await tester.tapAt(editor.columnOffset(1));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(editor.columnOffset(1));
      await tester.pump();

      expect(editor.controller.primarySelection.startColumn, 1);
      expect(editor.controller.primarySelection.endColumn, 4);
    });
  });
}

String _rowText(WidgetTester tester) => tester
    .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
    .firstWhere((EditorLineWidget row) => row.line.lineNumber == 1)
    .line
    .text;
