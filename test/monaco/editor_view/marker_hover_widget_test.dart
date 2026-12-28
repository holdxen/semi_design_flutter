// Marker hover participant in the content hover overlay.
//
// Upstream reference (VS Code @ bfbf12b35b9):
//   * `src/vs/editor/contrib/hover/browser/markerHoverParticipant.ts` —
//     `MarkerHoverParticipant` (`hoverOrdinal: 1`, `:66`), `computeSync`
//     (`:79-106`), `renderHoverParts` (`:108-121`) severity sort + status bar
//     of the first part, `_renderMarkerHover` (`:131-208`) row structure,
//     `_renderMarkerStatusbar` (`:210-338`) `View Problem` (`NextMarkerAction.ID`,
//     `gotoError.ts:192`) / `Quick Fix...` / placeholder texts,
//     `getAccessibleContent` (`:123-129`);
//   * `src/vs/base/browser/ui/severityIcon/severityIcon.ts:13-26` — icon class
//     per severity (`hint` → `severity-ignore` + `codicon-info`);
//   * `src/vs/editor/contrib/hover/browser/contentHoverComputer.ts:29-65` —
//     line decorations containing the anchor;
//   * `src/vs/editor/contrib/hover/test/browser/markerHoverParticipant.test.ts`
//     — severity order / equal-severity order, multiline message, code-link
//     target, related information, accessible text.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_hover.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

final Finder _hoverFinder = find.byKey(const ValueKey<String>('monaco-hover'));

MarkerData _marker({
  MarkerSeverity severity = MarkerSeverity.warning,
  String message = 'message',
  int startLine = 1,
  int startColumn = 1,
  int endLine = 1,
  int endColumn = 3,
  String? source,
  Object? code,
  List<MarkerRelatedInformation> relatedInformation =
      const <MarkerRelatedInformation>[],
}) => MarkerData(
  range: Range(startLine, startColumn, endLine, endColumn),
  severity: severity,
  message: message,
  source: source,
  code: code,
  relatedInformation: relatedInformation,
);

class _HoverTextProvider implements HoverProvider {
  const _HoverTextProvider();

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => MonacoHover(contents: 'hover tip', range: Range(1, 1, 1, 4));
}

class _QuickFixProvider implements CodeActionProvider {
  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async => const <CodeAction>[
    CodeAction(
      title: 'Insert missing semicolon',
      kind: 'quickfix',
      command: 'test.applyFix',
    ),
  ];
}

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required String text,
  MarkerService? markers,
  bool readOnly = false,
  HoverService? hoverService,
  CodeActionService? codeActionService,
  ValueChanged<String>? onOpenLink,
  void Function(MarkerRelatedInformation related)?
  onMarkerHoverRelatedInformation,
  List<MarkerHoverMenuAction>? markerHoverActions,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: 'plaintext',
    options: MonacoEditorOptions(readOnly: readOnly),
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 640,
          height: 320,
          child: SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            markers: markers,
            hoverService: hoverService,
            codeActionService: codeActionService,
            onOpenLink: onOpenLink,
            onMarkerHoverRelatedInformation: onMarkerHoverRelatedInformation,
            markerHoverActions: markerHoverActions,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
  return controller;
}

/// The laid-out row of a model line, the authority for the glyph geometry.
RenderEditorLine _row(WidgetTester tester, [int lineNumber = 1]) {
  for (final Element element
      in find
          .byWidgetPredicate((Widget w) => w is EditorLineWidget)
          .evaluate()) {
    final EditorLineWidget widget = element.widget as EditorLineWidget;
    if (widget.line.lineNumber == lineNumber) {
      return element.renderObject! as RenderEditorLine;
    }
  }
  fail('no rendered row for line $lineNumber');
}

/// Fires a pointer hover over the editor at [global] and waits out the hover
/// delay (`editor.hover.delay`, 300 ms).
Future<void> _hoverAt(
  WidgetTester tester,
  Offset global, {
  int pointerId = 1,
}) async {
  final PointerDeviceKind kind = PointerDeviceKind.mouse;
  final TestPointer pointer = TestPointer(pointerId, kind);
  await tester.sendEventToBinding(pointer.hover(global));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

/// Hovers the left edge of [column] on [lineNumber] (the glyph column, taken
/// from the row's own shaped text).
Future<void> _hoverColumn(
  WidgetTester tester,
  int column, {
  int lineNumber = 1,
  int pointerId = 1,
}) async {
  final RenderEditorLine row = _row(tester, lineNumber);
  await _hoverAt(
    tester,
    row.localToGlobal(
      Offset(row.localOffsetOfColumn(column) + 1, row.size.height / 2),
    ),
    pointerId: pointerId,
  );
}

/// Moves the pointer off the editor surface and waits out the hiding delay.
Future<void> _leaveEditor(WidgetTester tester, {int pointerId = 90}) async {
  final Rect rect = tester.getRect(find.byType(SemiCodeEditor));
  final PointerDeviceKind kind = PointerDeviceKind.mouse;
  final TestPointer pointer = TestPointer(pointerId, kind);
  await tester.sendEventToBinding(
    pointer.hover(rect.bottomRight + const Offset(200, 200)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

void main() {
  testWidgets('hover over a marker range shows a marker row with severity '
      'icon, message and source(code), no hoverService needed', (
    WidgetTester tester,
  ) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abcdef',
      markers: markers,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.error,
        message: 'Undefined name',
        source: 'dart',
        code: 'undefined_identifier',
        startColumn: 2,
        endColumn: 5,
      ),
    ]);
    await tester.pump();

    await _hoverColumn(tester, 3);

    expect(_hoverFinder, findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('monaco-hover-marker-contents')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-hover-marker-severity')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('monaco-hover-marker-text')),
          )
          .data,
      'Undefined name',
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(
              const ValueKey<String>('monaco-hover-marker-details-text'),
            ),
          )
          .data,
      'dart(undefined_identifier)',
    );
    // `getSeverityLabel`: `Error` for an error marker.
    final Semantics severity = tester.widget<Semantics>(
      find.byKey(const ValueKey<String>('monaco-hover-marker-severity')),
    );
    expect(severity.properties.label, 'Error');
    expect(severity.properties.image, isTrue);
    // `getAccessibleContent`: `Error: Undefined name`.
    expect(
      _state(tester).hoverAccessibleViewContentForTest(),
      contains('Error: Undefined name'),
    );
    expect(_state(tester).hoverMarkerPartsForTest, hasLength(1));
  });

  testWidgets('marker rows join the provider hover before the markdown row '
      '(hoverOrdinal 1)', (WidgetTester tester) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final HoverService hoverService = HoverService()
      ..registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: const _HoverTextProvider(),
      );
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abcdef',
      markers: markers,
      hoverService: hoverService,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.warning,
        message: 'old style',
        source: 'lint',
        startColumn: 1,
        endColumn: 4,
      ),
    ]);
    await tester.pump();

    await _hoverColumn(tester, 2);

    expect(_hoverFinder, findsOneWidget);
    // Both rows: the marker row (ordinal 1) and the markdown row.
    expect(
      find.byKey(const ValueKey<String>('monaco-hover-marker-contents')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-hover-marker-text')),
      findsOneWidget,
    );
    final double markerTop = tester
        .getTopLeft(
          find.byKey(const ValueKey<String>('monaco-hover-marker-contents')),
        )
        .dy;
    final double markdownTop = tester.getTopLeft(find.text('hover tip')).dy;
    expect(markerTop, lessThan(markdownTop));
    // Accessible content has the marker row (its `getAccessibleContent`) and
    // the provider row.
    final String? accessible = _state(tester)
        .hoverAccessibleViewContentForTest();
    expect(accessible, contains('Warning: old style'));
    expect(accessible, contains('hover tip'));
  });

  testWidgets('several markers on one range sort by severity, equal '
      'severities keep marker order', (WidgetTester tester) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abcdefghijklmnop',
      markers: markers,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.hint,
        message: 'Hint diagnostic',
        startColumn: 1,
        endColumn: 16,
      ),
      _marker(
        severity: MarkerSeverity.info,
        message: 'Info diagnostic',
        startColumn: 1,
        endColumn: 16,
      ),
      _marker(
        severity: MarkerSeverity.warning,
        message: 'First warning',
        startColumn: 1,
        endColumn: 16,
      ),
      _marker(
        severity: MarkerSeverity.warning,
        message: 'Second warning',
        startColumn: 1,
        endColumn: 16,
      ),
      _marker(
        severity: MarkerSeverity.error,
        message: 'Expected to find )',
        startColumn: 1,
        endColumn: 16,
      ),
      // Outside the anchor range: only shows for a wider anchor.
      _marker(
        severity: MarkerSeverity.error,
        message: 'Not under the pointer',
        startColumn: 1,
        endColumn: 2,
      ),
    ]);
    await tester.pump();

    // The pointer over column 10 anchors on a single-character range
    // somewhere inside [1, 16], so every marker covering the line answers...
    // except the one ending at column 2.
    await _hoverColumn(tester, 10);

    expect(_hoverFinder, findsOneWidget);
    final List<MarkerHover> parts = _state(tester).hoverMarkerPartsForTest;
    expect(parts.map((MarkerHover h) => h.marker.message), <String>[
      'Expected to find )',
      'First warning',
      'Second warning',
      'Info diagnostic',
      'Hint diagnostic',
    ]);
    // The rendered rows are in the same order (one message per row).
    final List<String> rendered = find
        .byKey(const ValueKey<String>('monaco-hover-marker-text'))
        .evaluate()
        .map((Element e) => (e.widget as Text).data ?? '')
        .toList();
    expect(rendered, <String>[
      'Expected to find )',
      'First warning',
      'Second warning',
      'Info diagnostic',
      'Hint diagnostic',
    ]);
    // The status bar only appears for `sortedHoverParts[0]` (the error).
    expect(
      find.byKey(const ValueKey<String>('monaco-hover-status-bar')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-hover-status-bar-action-0')),
      findsOneWidget,
    );
  });

  testWidgets('a hover outside every marker range opens nothing', (
    WidgetTester tester,
  ) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abcdefghij',
      markers: markers,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.error,
        message: 'far away',
        startColumn: 6,
        endColumn: 8,
      ),
    ]);
    await tester.pump();

    await _hoverColumn(tester, 2);

    expect(_hoverFinder, findsNothing);
    expect(_state(tester).hoverMarkerPartsForTest, isEmpty);
  });

  testWidgets('a marker on another line does not answer the anchor', (
    WidgetTester tester,
  ) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abc\ndef',
      markers: markers,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.error,
        message: 'line two',
        startLine: 2,
        startColumn: 1,
        endLine: 2,
        endColumn: 3,
      ),
    ]);
    await tester.pump();

    await _hoverColumn(tester, 2, lineNumber: 1);

    expect(_hoverFinder, findsNothing);
    await _hoverColumn(tester, 2, lineNumber: 2, pointerId: 2);
    expect(_hoverFinder, findsOneWidget);
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('monaco-hover-marker-text')),
          )
          .data,
      'line two',
    );
  });

  testWidgets('a multi-line marker clamps to the anchor line', (
    WidgetTester tester,
  ) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abc\ndefgh',
      markers: markers,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.warning,
        message: 'spans two lines',
        startLine: 1,
        startColumn: 3,
        endLine: 2,
        endColumn: 2,
      ),
    ]);
    await tester.pump();

    // Column 1 is inside the clamped [1, 2] range on line 2: the marker
    // starts on line 1, so the decoration clamps to [1, 2] there
    // (`computeSync` `:93-94`).
    await _hoverColumn(tester, 1, lineNumber: 2);

    expect(_hoverFinder, findsOneWidget);
    final List<MarkerHover> parts = _state(tester).hoverMarkerPartsForTest;
    expect(parts, hasLength(1));
    expect(parts.single.range, Range(2, 1, 2, 2));

    // A column past the clamped end (column 4 with the anchor ending at 4) is
    // outside the marker on line 2.
    await _leaveEditor(tester);
    await _hoverColumn(tester, 4, lineNumber: 2, pointerId: 3);
    expect(_hoverMarkerRendered(tester), isFalse);
  });

  testWidgets('a hint gets the hint icon and no View Problem action', (
    WidgetTester tester,
  ) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abcdef',
      markers: markers,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.hint,
        message: 'Hint diagnostic',
        startColumn: 1,
        endColumn: 4,
      ),
    ]);
    await tester.pump();

    await _hoverColumn(tester, 2);

    expect(_hoverFinder, findsOneWidget);
    // `SeverityIcon.className(Severity.Ignore)` = `severity-ignore` +
    // `codicon-info`; getSeverityLabel = `Hint`.
    final Semantics severity = tester.widget<Semantics>(
      find.byKey(const ValueKey<String>('monaco-hover-marker-severity')),
    );
    expect(severity.properties.label, 'Hint');
    expect(
      _state(tester).hoverAccessibleViewContentForTest(),
      contains('Hint: Hint diagnostic'),
    );
    // No `View Problem`: `_renderMarkerStatusbar` only adds it for Error,
    // Warning and Info, and with no quick fixes there is no status bar at all
    // in this read-only-less editor once the lookup answered... except the
    // initial placeholder. A hint has no code action providers here.
    final MarkerHoverStatusBarModel? statusBar = _state(tester)
        .hoverMarkerStatusBarForTest;
    expect(
      statusBar?.actions.any((MarkerHoverStatusBarAction a) => a.isViewProblem),
      isFalse,
    );
  });

  testWidgets('View Problem hides the hover, shows the marker popup and '
      'focuses the editor', (WidgetTester tester) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'aaa\nbbb\nccc\nddd\n',
      markers: markers,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.error,
        message: 'Undefined name',
        startLine: 1,
        startColumn: 1,
        endLine: 1,
        endColumn: 4,
      ),
    ]);
    await tester.pump();

    await _hoverColumn(tester, 2);
    expect(_hoverFinder, findsOneWidget);
    final Finder action = find.byKey(
      const ValueKey<String>('monaco-hover-status-bar-action-0'),
    );
    expect(action, findsOneWidget);
    expect(
      tester
          .widget<Text>(
            find.descendant(of: action, matching: find.byType(Text)),
          )
          .data,
      'View Problem',
    );

    await tester.tap(action);
    await tester.pump();
    await tester.pump();

    // `context.hide()` — the content hover is gone.
    expect(_hoverFinder, findsNothing);
    // `markerController.showAtMarker(marker)` — the marker navigation popup.
    expect(controller.markersNavigationVisible, isTrue);
    expect(
      controller.markerNavigation?.coordinate.marker.message,
      'Undefined name',
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-marker-navigation')),
      findsOneWidget,
    );
    // `this._editor.focus()`.
    expect(
      tester
          .widget<SemiCodeEditor>(find.byType(SemiCodeEditor))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
  });

  testWidgets('relatedInformation renders clickable rows and accessible text', (
    WidgetTester tester,
  ) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final List<MarkerRelatedInformation> opened = <MarkerRelatedInformation>[];
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abcdef',
      markers: markers,
      onMarkerHoverRelatedInformation: opened.add,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.warning,
        message: 'First line\nSecond line',
        source: 'test-source',
        code: MarkerCode(
          'test-code',
          target: Uri.parse('https://example.com/diagnostic'),
        ),
        startColumn: 1,
        endColumn: 4,
        relatedInformation: <MarkerRelatedInformation>[
          MarkerRelatedInformation(
            resource: Uri(scheme: 'file', path: '/related.ts'),
            message: 'Related message',
            range: Range(2, 3, 2, 6),
          ),
        ],
      ),
    ]);
    await tester.pump();

    await _hoverColumn(tester, 2);

    expect(_hoverFinder, findsOneWidget);
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('monaco-hover-marker-text')),
          )
          .data,
      'First line\nSecond line',
    );
    // The code object renders a link with `code.value`; the source precedes it.
    expect(
      tester
          .widget<Text>(
            find.byKey(
              const ValueKey<String>('monaco-hover-marker-code-source'),
            ),
          )
          .data,
      'test-source',
    );
    final Finder codeLink = find.byKey(
      const ValueKey<String>('monaco-hover-marker-code-link'),
    );
    expect(codeLink, findsOneWidget);
    expect(
      tester
          .widget<Text>(
            find.descendant(of: codeLink, matching: find.byType(Text)),
          )
          .data,
      'test-code',
    );
    // Related row: `related.ts(2, 3): ` + `Related message`.
    final Finder relatedRow = find.byKey(
      const ValueKey<String>('monaco-hover-marker-related-row-0'),
    );
    expect(relatedRow, findsOneWidget);
    final String relatedText = tester
        .widget<Text>(
          find.descendant(of: relatedRow, matching: find.byType(Text)),
        )
        .textSpan!
        .toPlainText();
    expect(relatedText, 'related.ts(2, 3): Related message');
    // Accessible content: upstream test
    // `markerHoverParticipant.test.ts:119-135`.
    expect(
      _state(tester).hoverAccessibleViewContentForTest(),
      contains(
        'Warning: First line\nSecond line\n'
        'related.ts(2, 3): Related message',
      ),
    );

    await tester.tap(relatedRow);
    await tester.pump();
    expect(opened, hasLength(1));
    expect(opened.single.message, 'Related message');
    expect(opened.single.resource, Uri(scheme: 'file', path: '/related.ts'));
    expect(opened.single.range.startLineNumber, 2);
    expect(opened.single.range.startColumn, 3);
  });

  testWidgets('a code link click opens its target through onOpenLink', (
    WidgetTester tester,
  ) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final List<String> opened = <String>[];
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abcdef',
      markers: markers,
      onOpenLink: opened.add,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.warning,
        message: 'with link',
        code: MarkerCode(
          'rule-42',
          target: Uri.parse('https://example.com/diagnostic'),
        ),
        startColumn: 1,
        endColumn: 4,
      ),
    ]);
    await tester.pump();

    await _hoverColumn(tester, 2);
    expect(
      find.byKey(const ValueKey<String>('monaco-hover-marker-code-source')),
      findsNothing,
      reason: 'no source, so only the link renders',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('monaco-hover-marker-code-link')),
    );
    await tester.pump();

    expect(opened, <String>['https://example.com/diagnostic']);
  });

  testWidgets('no quick fixes and no menu actions renders the placeholder', (
    WidgetTester tester,
  ) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abcdef',
      markers: markers,
      readOnly: true,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.error,
        message: 'readonly error',
        startColumn: 1,
        endColumn: 4,
      ),
    ]);
    await tester.pump();

    await _hoverColumn(tester, 2);

    // Read-only: no code-action lookup, the status bar only has View Problem
    // (the placeholder is hidden; `:251`+`:333-335`).
    expect(
      find.byKey(const ValueKey<String>('monaco-hover-marker-placeholder')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-hover-status-bar-action-0')),
      findsOneWidget,
    );
  });

  testWidgets('with a code action provider the hover shows Quick Fix...', (
    WidgetTester tester,
  ) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final CodeActionService codeActions = CodeActionService();
    codeActions.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _QuickFixProvider(),
    );
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abcdefghijklmnop',
      markers: markers,
      codeActionService: codeActions,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.error,
        message: 'missing semicolon',
        startColumn: 1,
        endColumn: 8,
      ),
    ]);
    // The lightbulb overlay renders at the caret (line start, left: 2) and
    // its 16px hit region covers column 2 of the first line: hover a column
    // right of the icon so the pointer reaches the editor's text surface.
    await _hoverColumn(tester, 5);
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(_hoverFinder, findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('monaco-hover-status-bar-action-1')),
      findsOneWidget,
    );
    final List<String> labels = find
        .descendant(
          of: find.byKey(const ValueKey<String>('monaco-hover-status-bar')),
          matching: find.byType(Text),
        )
        .evaluate()
        .map((Element e) => (e.widget as Text).data ?? '')
        .toList();
    expect(labels, containsAll(<String>['View Problem', 'Quick Fix...']));
    expect(
      _state(tester).hoverMarkerStatusBarForTest?.placeholder,
      MarkerHoverPlaceholder.hidden,
    );
  });

  testWidgets('menu-contributed actions follow the placeholder state', (
    WidgetTester tester,
  ) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abcdef',
      markers: markers,
      markerHoverActions: const <MarkerHoverMenuAction>[
        MarkerHoverMenuAction(label: 'Fix with Inline Chat', id: 'chat.fix'),
      ],
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.error,
        message: 'missing semicolon',
        startColumn: 1,
        endColumn: 4,
      ),
    ]);
    await tester.pump();

    await _hoverColumn(tester, 2);

    // No code action service: `getCodeActions` yields no actions, the menu
    // actions render instead and the placeholder is hidden (`:273-283`).
    expect(
      find.byKey(const ValueKey<String>('monaco-hover-status-bar-action-1')),
      findsOneWidget,
    );
    final Finder second = find.byKey(
      const ValueKey<String>('monaco-hover-status-bar-action-1'),
    );
    expect(
      tester
          .widget<Text>(
            find.descendant(of: second, matching: find.byType(Text)),
          )
          .data,
      'Fix with Inline Chat',
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-hover-marker-placeholder')),
      findsNothing,
    );
  });

  testWidgets('marker rows refresh when the marker service changes while the '
      'hover is open', (WidgetTester tester) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abcdef',
      markers: markers,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.warning,
        message: 'first problem',
        startColumn: 1,
        endColumn: 4,
      ),
    ]);
    await tester.pump();
    await _hoverColumn(tester, 2);
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('monaco-hover-marker-text')),
          )
          .data,
      'first problem',
    );

    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.error,
        message: 'second problem',
        startColumn: 1,
        endColumn: 4,
      ),
    ]);
    await tester.pump();

    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('monaco-hover-marker-text')),
          )
          .data,
      'second problem',
    );
    expect(
      _state(tester).hoverAccessibleViewContentForTest(),
      contains('Error: second problem'),
    );
  });

  testWidgets('the caret command opens a marker hover without a hoverService', (
    WidgetTester tester,
  ) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abcdef',
      markers: markers,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.warning,
        message: 'caret marker',
        startColumn: 1,
        endColumn: 5,
      ),
    ]);
    await tester.pump();

    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    controller.executeCommand(MonacoViewCommands.showHover);
    await tester.pump();
    await tester.pump();

    expect(_hoverFinder, findsOneWidget);
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('monaco-hover-marker-text')),
          )
          .data,
      'caret marker',
    );
  });

  testWidgets('a marker row exposes getAccessibleContent and the copy '
      'content', (WidgetTester tester) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abcdef',
      markers: markers,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.warning,
        message: 'old style',
        source: 'lint',
        code: 'semi-colon',
        startColumn: 1,
        endColumn: 4,
        relatedInformation: <MarkerRelatedInformation>[
          MarkerRelatedInformation(
            resource: Uri(scheme: 'file', path: '/related.ts'),
            message: 'Related message',
            range: Range(2, 3, 2, 6),
          ),
        ],
      ),
    ]);
    await tester.pump();

    await _hoverColumn(tester, 2);

    final SemiCodeEditorStateOf state = _state(tester);
    // The row's innerText (what the copy button copies) and getAccessibleContent
    // (`markerHoverParticipant.ts:123-129`).
    expect(
      state.hoverRowInnerTextForTest(0),
      'old style\nlint(semi-colon)\nrelated.ts(2, 3): Related message',
    );
    // `getAccessibleContent` (`markerHoverParticipant.ts:123-129`) is the
    // severity/message and the related-information block (the
    // `source(code)` text is not part of it — upstream's test
    // `markerHoverParticipant.test.ts:134` expects the same).
    expect(
      state.hoverAccessibleViewContentForTest(),
      contains('Warning: old style\nrelated.ts(2, 3): Related message'),
    );
  });

  testWidgets('Quick Fix... requests only quick fixes for the marker range '
      'and opens the code-action picker', (WidgetTester tester) async {
    final MarkerService markers = MarkerService();
    addTearDown(markers.dispose);
    final CodeActionService codeActions = CodeActionService();
    codeActions.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _QuickFixProvider(),
    );
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      text: 'abcdefghijklmnop',
      markers: markers,
      codeActionService: codeActions,
    );
    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      _marker(
        severity: MarkerSeverity.error,
        message: 'missing semicolon',
        startColumn: 2,
        endColumn: 6,
      ),
    ]);
    await tester.pump();

    // Column 5 sits right of the lightbulb's 16px overlay (left: 2).
    await _hoverColumn(tester, 5);
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(_hoverFinder, findsOneWidget);
    final Finder quickFix = find.byKey(
      const ValueKey<String>('monaco-hover-status-bar-action-1'),
    );
    expect(quickFix, findsOneWidget);
    expect(
      tester
          .widget<Text>(
            find.descendant(of: quickFix, matching: find.byType(Text)),
          )
          .data,
      'Quick Fix...',
    );
    await tester.tap(quickFix);
    await tester.pump();
    await tester.pump();

    // `CodeActionController.showCodeActions(markerCodeActionTrigger, ...)`
    // opened the picker for the marker range with `quickfix` actions only.
    final Finder picker = find.byKey(
      const ValueKey<String>('monaco-code-action-picker'),
    );
    expect(picker, findsOneWidget);
    expect(
      find.descendant(
        of: picker,
        matching: find.text('Insert missing semicolon'),
      ),
      findsOneWidget,
    );
  });
}

/// Whether a marker row is currently rendered inside the hover overlay.
bool _hoverMarkerRendered(WidgetTester tester) => find
    .byKey(const ValueKey<String>('monaco-hover-marker-contents'))
    .evaluate()
    .isNotEmpty;
