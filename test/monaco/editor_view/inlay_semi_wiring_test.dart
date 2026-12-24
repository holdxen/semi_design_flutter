// wave152 SemiCodeEditor inlay-hint wiring (F-31): render mode / modifier
// chord, active label part + trigger modifier, and async location hover.
//
// Upstream references (VS Code bfbf12b35b9 = 1.148.0):
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts:190-219`
//    (`_update`'s `ModifierKeyEmitter` listener): `onUnlessPressed` /
//    `offUnlessPressed` select the default/alt `RenderMode` from
//    `e.altKey && e.ctrlKey && !(e.shiftKey || e.metaKey)`; a change
//    re-decorates with the cached hint items (`_updateHintsDecorators`) and
//    schedules a provider pass. `RenderMode.Invisible` still creates the
//    decoration but with `[direction]: undefined` (no injection, `:558`).
//  * `inlayHintsController.ts:331-360` (`_installLinkGesture`):
//    `_activeInlayHintPart = new ActiveInlayHintInfo(labelPart,
//    mouseEvent.hasTriggerModifier)` only when `part.command || part.location`;
//    `:627-634` underline for the active label part, plus active-link colour /
//    pointer cursor only with `hasTriggerModifier`.
//  * `src/vs/editor/contrib/gotoSymbol/browser/link/clickLinkGesture.ts:
//    112-125` (`createOptions(multiCursorModifier)`): `altKey` → Ctrl/Cmd,
//    otherwise Alt.
//  * `inlayHintsHover.ts:151-172` (`_resolveInlayHintLabelPartHover`):
//    `createModelReference(location.uri)`, early return when the target model
//    has no hover provider, hover results at `(range.startLineNumber,
//    range.startColumn)` emitted at `2 + item.ordinal`; `computeAsync` awaits
//    `part.item.resolve(token)` first.
import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inlay_hints_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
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

/// Returns [contents] only for [positionColumn] so the main hover at the
/// pointer position does not produce a provider row: any rendered row then
/// comes from the inlay-hint `location` resolver.
class _PositionHoverProvider implements HoverProvider {
  _PositionHoverProvider({
    required this.positionColumn,
    required this.contents,
  });

  final int positionColumn;
  final String contents;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    if (position.column != positionColumn) return null;
    return MonacoHover(
      contents: contents,
      range: Range(
        position.lineNumber,
        position.column,
        position.lineNumber,
        position.column,
      ),
    );
  }
}

/// A hover provider whose answer for the location target stays pending until
/// the test completes it, so cancellation can be observed.
class _DelayedLocationHoverProvider implements HoverProvider {
  final Completer<MonacoHover?> completer = Completer<MonacoHover?>();
  int calls = 0;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) {
    if (position.column != 1) return Future<MonacoHover?>.value();
    calls++;
    return completer.future;
  }
}

/// Returns [contents] only for the document whose first line is [firstLine],
/// so a foreign `location.uri`'s hover can be told apart from the main hover.
class _TargetHoverProvider implements HoverProvider {
  _TargetHoverProvider({required this.firstLine, required this.contents});

  final String firstLine;
  final String contents;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    if (model.getLineContent(1) != firstLine) return null;
    return MonacoHover(
      contents: contents,
      range: Range(
        position.lineNumber,
        position.column,
        position.lineNumber,
        position.column,
      ),
    );
  }
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 600, height: 240, child: child),
    ),
  ),
);

class _HintEditor {
  _HintEditor(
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

  /// The CSS properties the layer resolved for the injected label part
  /// (non-empty content run), or null when the run carries no label part.
  InlayHintCssProperties? labelCss() {
    for (final LineInjectedText run in injectedRuns()) {
      if (run.options.content.isEmpty) continue;
      final InlayHintCssProperties? css = layer.cssPropertiesForRun(run);
      if (css != null) return css;
    }
    return null;
  }
}

Future<_HintEditor> _pumpHintEditor(
  WidgetTester tester, {
  MonacoEditorOptions? options,
  List<MonacoInlayHint> hints = const <MonacoInlayHint>[],
  HoverService? hoverService,
  Future<Document?> Function(String uri)? resolveReferenceDocument,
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
        resolveReferenceDocument: resolveReferenceDocument,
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
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
  );
}

MonacoInlayHint _hint({
  String label = ': int',
  String? tooltip,
  List<InlayHintLabelPart>? labelParts,
  bool paddingLeft = false,
  bool paddingRight = false,
}) => MonacoInlayHint(
  position: const Position(1, 4),
  label: label,
  labelParts: labelParts,
  tooltip: tooltip,
  paddingLeft: paddingLeft,
  paddingRight: paddingRight,
);

Future<void> _releaseChord(WidgetTester tester) async {
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
}

Future<void> _pressChord(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
}

void main() {
  testWidgets('onUnlessPressed hides injections while Alt+Ctrl is held', (
    WidgetTester tester,
  ) async {
    final _HintEditor editor = await _pumpHintEditor(
      tester,
      options: MonacoEditorOptions(
        inlayHints: const MonacoInlayHintsOptions(
          enabledMode: MonacoInlayHintsEnabled.onUnlessPressed,
        ),
      ),
      hints: <MonacoInlayHint>[_hint()],
    );
    expect(
      editor.injectedRuns().where(
        (LineInjectedText run) => run.options.content.isNotEmpty,
      ),
      isNotEmpty,
      reason: 'normal mode injects the label text',
    );
    expect(editor.layer.decorationIds, isNotEmpty);

    await _pressChord(tester);
    addTearDown(() => _releaseChord(tester));
    await tester.pump();
    expect(
      editor.injectedRuns(),
      isEmpty,
      reason:
          'invisible mode still decorates the anchor but injects no text '
          '(upstream `[direction]: _activeRenderMode === Normal ? opts : undefined`)',
    );
    expect(
      editor.layer.decorationIds,
      isNotEmpty,
      reason: 'the invisible decoration is kept for a later chord change',
    );

    await _releaseChord(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(
      editor.injectedRuns().where(
        (LineInjectedText run) => run.options.content.isNotEmpty,
      ),
      isNotEmpty,
      reason: 'releasing the chord restores normal render mode',
    );
  });

  testWidgets('offUnlessPressed shows injections only while Alt+Ctrl is held', (
    WidgetTester tester,
  ) async {
    final _HintEditor editor = await _pumpHintEditor(
      tester,
      options: MonacoEditorOptions(
        inlayHints: const MonacoInlayHintsOptions(
          enabledMode: MonacoInlayHintsEnabled.offUnlessPressed,
        ),
      ),
      hints: <MonacoInlayHint>[_hint()],
    );
    // The provider pass still runs in the invisible default mode: decorations
    // exist, there is just no injected text.
    expect(editor.layer.decorationIds, isNotEmpty);
    expect(editor.injectedRuns(), isEmpty);

    await _pressChord(tester);
    addTearDown(() => _releaseChord(tester));
    await tester.pump();
    expect(
      editor.injectedRuns().where(
        (LineInjectedText run) => run.options.content.isNotEmpty,
      ),
      isNotEmpty,
      reason: 'the Alt+Ctrl chord switches to the alt normal render mode',
    );

    await _releaseChord(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(editor.injectedRuns(), isEmpty);
  });

  testWidgets('enabled off clears the layer and never injects', (
    WidgetTester tester,
  ) async {
    final _HintEditor editor = await _pumpHintEditor(
      tester,
      options: MonacoEditorOptions(
        inlayHints: const MonacoInlayHintsOptions(
          enabledMode: MonacoInlayHintsEnabled.off,
        ),
      ),
      hints: <MonacoInlayHint>[_hint()],
    );
    expect(editor.state.inlayLayerForTest, isNull);
    expect(editor.injectedRuns(), isEmpty);
  });

  testWidgets('hovering a link part applies the active-link CSS and trigger', (
    WidgetTester tester,
  ) async {
    final _HintEditor editor = await _pumpHintEditor(
      tester,
      hints: <MonacoInlayHint>[
        _hint(
          labelParts: <InlayHintLabelPart>[
            InlayHintLabelPart(
              label: ': int',
              location: MonacoLocation(range: Range(1, 1, 1, 4)),
            ),
          ],
        ),
      ],
    );
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(editor.columnOffset(5)));
    await tester.pump();

    InlayHintCssProperties? css = editor.labelCss();
    expect(css, isNotNull);
    expect(
      css!.isActiveLink,
      isTrue,
      reason: 'the hovered location part is a link',
    );
    expect(css.textDecoration, 'underline');
    expect(css.cursor, isNull, reason: 'no trigger modifier yet');
    expect(css.foregroundColorId, isNot(activeLinkForegroundColorId));
    expect(css.hasTriggerModifier, isFalse);

    // ClickLinkGesture trigger modifier for the default `altKey`
    // multiCursorModifier is Ctrl/Cmd; holding it re-decorates the hovered
    // label part with the active-link colour and pointer cursor.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft));
    await tester.pump();
    css = editor.labelCss();
    expect(css, isNotNull);
    expect(css!.isActiveLink, isTrue);
    expect(css.textDecoration, 'underline');
    expect(css.cursor, 'pointer');
    expect(css.foregroundColorId, activeLinkForegroundColorId);
    expect(css.hasTriggerModifier, isTrue);

    // The view hook is wired to the layer for this run.
    final MonacoEditorView view = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    expect(view.injectedTextCssProperties, isNotNull);
    final LineInjectedText labelRun = editor.injectedRuns().firstWhere(
      (LineInjectedText run) => run.options.content.isNotEmpty,
    );
    expect(view.injectedTextCssProperties!(labelRun), isNotNull);

    // Moving off the label clears the active-link underline and pointer.
    await tester.sendEventToBinding(pointer.hover(editor.columnOffset(1)));
    await tester.pump();
    css = editor.labelCss();
    expect(css, isNotNull);
    expect(css!.isActiveLink, isFalse);
    expect(css.textDecoration, isNull);
    expect(css.cursor, isNull);
  });

  testWidgets('a tooltip-only label part is never an active link', (
    WidgetTester tester,
  ) async {
    final _HintEditor editor = await _pumpHintEditor(
      tester,
      hints: <MonacoInlayHint>[
        _hint(
          labelParts: <InlayHintLabelPart>[
            InlayHintLabelPart(label: ': int', tooltip: 'plain part'),
          ],
        ),
      ],
    );
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(editor.columnOffset(5)));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft));
    await tester.pump();
    final InlayHintCssProperties? css = editor.labelCss();
    expect(css, isNotNull);
    expect(
      css!.isActiveLink,
      isFalse,
      reason: 'upstream sets active only for `part.command || part.location`',
    );
    expect(css.textDecoration, isNull);
    expect(css.cursor, isNull);
  });

  testWidgets('location hover uses the same-document controller hover', (
    WidgetTester tester,
  ) async {
    final HoverService hoverService = HoverService();
    hoverService.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _PositionHoverProvider(
        positionColumn: 1,
        contents: 'same doc location hover',
      ),
    );
    final _HintEditor editor = await _pumpHintEditor(
      tester,
      hoverService: hoverService,
      hints: <MonacoInlayHint>[
        _hint(
          labelParts: <InlayHintLabelPart>[
            InlayHintLabelPart(
              label: ': int',
              location: MonacoLocation(range: Range(1, 1, 1, 4)),
            ),
          ],
        ),
      ],
    );
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(editor.columnOffset(5)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(
      find.text('same doc location hover'),
      findsOneWidget,
      reason:
          'the location hover resolves the live controller at '
          '`(range.startLineNumber, range.startColumn)` and emits the '
          '`MonacoHoverPart` at `2 + ordinal`',
    );
    expect(find.textContaining('Go to Definition'), findsOneWidget);
  });

  testWidgets('location hover resolves a foreign document by uri', (
    WidgetTester tester,
  ) async {
    final Document target = Document.create('target line');
    addTearDown(target.dispose);
    final List<String> requestedUris = <String>[];
    final HoverService hoverService = HoverService();
    hoverService.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TargetHoverProvider(
        firstLine: 'target line',
        contents: 'foreign location hover',
      ),
    );
    final _HintEditor editor = await _pumpHintEditor(
      tester,
      hoverService: hoverService,
      resolveReferenceDocument: (String uri) async {
        requestedUris.add(uri);
        return uri == 'file:///target.dart' ? target : null;
      },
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
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(editor.columnOffset(5)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(requestedUris, <String>['file:///target.dart']);
    expect(
      find.text('foreign location hover'),
      findsOneWidget,
      reason:
          'the foreign uri is resolved to its document and the hover '
          'provider runs against that model',
    );
    // The temp target controller must not own the host document.
    expect(target.isDisposed, isFalse);
  });

  testWidgets(
    'location hover is empty when the hover service has no provider',
    (WidgetTester tester) async {
      // A hover service with no registered provider still opens the hover (the
      // inlay participant answered) but yields no location rows; the sync rows
      // survive (`part tooltip`, link hint).
      final _HintEditor editor = await _pumpHintEditor(
        tester,
        hoverService: HoverService(),
        hints: <MonacoInlayHint>[
          _hint(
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
          ),
        ],
      );
      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(editor.columnOffset(5)));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      expect(
        find.text('part tip'),
        findsOneWidget,
        reason: 'sync part tooltip',
      );
      expect(find.textContaining('Go to Definition'), findsOneWidget);
      expect(find.text('hint tip'), findsNothing);
    },
  );

  testWidgets('no hover service means no hover overlay for a hint', (
    WidgetTester tester,
  ) async {
    int calls = 0;
    final _HintEditor editor = await _pumpHintEditor(
      tester,
      resolveReferenceDocument: (String uri) async {
        calls++;
        return Document.create('unused');
      },
      hints: <MonacoInlayHint>[
        _hint(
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
        ),
      ],
    );
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(editor.columnOffset(5)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(calls, 0, reason: 'no hover service: the resolver is never needed');
    expect(find.text('part tip'), findsNothing);
    expect(find.byKey(const ValueKey<String>('monaco-hover')), findsNothing);
  });

  testWidgets('a part change cancels the in-flight location hover', (
    WidgetTester tester,
  ) async {
    final _DelayedLocationHoverProvider provider =
        _DelayedLocationHoverProvider();
    final HoverService hoverService = HoverService();
    hoverService.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    final _HintEditor editor = await _pumpHintEditor(
      tester,
      hoverService: hoverService,
      hints: <MonacoInlayHint>[
        _hint(
          labelParts: <InlayHintLabelPart>[
            InlayHintLabelPart(
              label: ': int',
              location: MonacoLocation(range: Range(1, 1, 1, 4)),
            ),
            InlayHintLabelPart(label: ' ok', tooltip: 'second tip'),
          ],
        ),
      ],
    );
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    // Hover the first (location) part: the resolver's provider stays pending.
    await tester.sendEventToBinding(pointer.hover(editor.columnOffset(5)));
    await tester.pump();
    expect(provider.calls, 1);

    // Move to the second part: the old compute token is cancelled and the
    // second part's sync tooltip resolves immediately.
    await tester.sendEventToBinding(pointer.hover(editor.columnOffset(10)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(find.text('second tip'), findsOneWidget);

    // The abandoned location answer completes late and must be dropped.
    provider.completer.complete(
      MonacoHover(contents: 'slow location hover', range: Range(1, 1, 1, 1)),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('slow location hover'), findsNothing);
    expect(find.text('second tip'), findsOneWidget);
    expect(provider.calls, 1);
  });

  testWidgets('leaving the label cancels the in-flight location hover', (
    WidgetTester tester,
  ) async {
    final _DelayedLocationHoverProvider provider =
        _DelayedLocationHoverProvider();
    final HoverService hoverService = HoverService();
    hoverService.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    final _HintEditor editor = await _pumpHintEditor(
      tester,
      hoverService: hoverService,
      hints: <MonacoInlayHint>[
        _hint(
          labelParts: <InlayHintLabelPart>[
            InlayHintLabelPart(
              label: ': int',
              location: MonacoLocation(range: Range(1, 1, 1, 4)),
            ),
          ],
        ),
      ],
    );
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(editor.columnOffset(5)));
    await tester.pump();
    expect(provider.calls, 1);

    // Move past the injected label (model column 5, `x`): the link-gesture
    // session ends and the pending hover token is cancelled.
    await tester.sendEventToBinding(pointer.hover(editor.columnOffset(10)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    provider.completer.complete(
      MonacoHover(contents: 'slow location hover', range: Range(1, 1, 1, 1)),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('slow location hover'), findsNothing);
    expect(find.textContaining('Go to Definition'), findsNothing);
  });

  testWidgets('invisible mode disables the hover hit test', (
    WidgetTester tester,
  ) async {
    final HoverService hoverService = HoverService();
    // Only answers at column 1; the pointer over the (invisible) label maps to
    // a later model column, so any rendered row would come from the inlay hit.
    hoverService.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _PositionHoverProvider(
        positionColumn: 1,
        contents: 'should not show',
      ),
    );
    final _HintEditor editor = await _pumpHintEditor(
      tester,
      options: MonacoEditorOptions(
        inlayHints: const MonacoInlayHintsOptions(
          enabledMode: MonacoInlayHintsEnabled.offUnlessPressed,
        ),
      ),
      hoverService: hoverService,
      hints: <MonacoInlayHint>[
        _hint(
          tooltip: 'hidden tooltip',
          labelParts: <InlayHintLabelPart>[
            InlayHintLabelPart(
              label: ': int',
              location: MonacoLocation(range: Range(1, 1, 1, 4)),
            ),
          ],
        ),
      ],
    );
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(editor.columnOffset(5)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(find.text('hidden tooltip'), findsNothing);
    expect(find.textContaining('Go to Definition'), findsNothing);
    expect(find.text('should not show'), findsNothing);
  });
}
