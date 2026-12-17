// WP3-E: view zones / line heights wired through the public `SemiCodeEditor`
// host, plus the per-line CodeLens view-zone migration.
//
// `MonacoEditorView`-level zone behaviour is pinned by
// `monaco_editor_view_zones_test.dart`; these tests cover the host layer that
// now owns/forwards `LineHeightsManager` and `ViewZoneController` and renders
// CodeLens as real per-line view zones instead of a fixed top band.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_lines_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';

const double _lineHeight = 20;

Widget _host(Widget child, {double width = 520, double height = 240}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

MonacoEditorController _controller(String text) => MonacoEditorController(
  text: text,
  options: MonacoEditorOptions(fontSize: 14, lineHeight: _lineHeight),
);

List<EditorLineSlot> _lineSlots(WidgetTester tester, {int viewport = 0}) {
  final Finder viewports = find.byType(EditorViewport);
  final Finder slots = find.descendant(
    of: viewports.at(viewport),
    matching: find.byType(EditorLineSlot),
  );
  final List<EditorLineSlot> result =
      tester.widgetList<EditorLineSlot>(slots).toList()..sort(
        (EditorLineSlot a, EditorLineSlot b) => a.offsetY.compareTo(b.offsetY),
      );
  return result;
}

ViewLayout _layoutOf(WidgetTester tester, {int viewport = 0}) {
  final dynamic state = tester.state(find.byType(EditorViewport).at(viewport));
  return state.debugLayout as ViewLayout;
}

class _TwoLineCodeLensProvider implements CodeLensProvider {
  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async => <MonacoCodeLens>[
    MonacoCodeLens(
      range: Range(1, 1, 1, 2),
      command: const MonacoCommand(id: 'refs', title: '1 reference'),
    ),
    MonacoCodeLens(
      range: Range(3, 1, 3, 2),
      command: const MonacoCommand(id: 'impl', title: 'implementations'),
    ),
  ];
}

void main() {
  testWidgets('host view zones reserve space, reach the gutter and push rows', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller(
      List<String>.generate(20, (int i) => 'line ${i + 1}').join('\n'),
    );
    addTearDown(controller.dispose);
    final ViewZoneController zones = ViewZoneController(
      zones: <ViewZoneSpec>[
        ViewZoneSpec.afterLine(
          2,
          id: 'host.zone',
          heightInLines: 2,
          builder: (BuildContext context) => Container(
            key: const ValueKey<String>('host-zone-body'),
            color: const Color(0xFF112233),
          ),
        ),
      ],
    );
    addTearDown(zones.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
          viewZoneController: zones,
        ),
      ),
    );
    await tester.pump();

    // Rows 1..2 at 0..40, the 2-line zone at 40..80, row 3 at 80.
    final List<EditorLineSlot> rows = _lineSlots(tester);
    expect(rows.length, greaterThanOrEqualTo(3));
    expect(rows[0].offsetY, 0);
    expect(rows[1].offsetY, 20);
    expect(rows[2].offsetY, 80);
    expect(
      find.byKey(const ValueKey<String>('host-zone-body')),
      findsOneWidget,
    );

    final EditorViewZoneSlot slot = tester.widget<EditorViewZoneSlot>(
      find.byKey(const ValueKey<String>('viewZone:host.zone')),
    );
    expect(slot.offsetY, 40);
    expect(slot.height, 40);

    // The line-number gutter receives the same zone/line-height inputs and
    // resolves its geometry through ViewLayout (so numbers line up with rows).
    final EditorLineNumberGutter gutter = tester.widget<EditorLineNumberGutter>(
      find.byType(EditorLineNumberGutter),
    );
    // The gutter receives the merged controller (host zones + editor-owned
    // CodeLens zones), which still carries the host zone.
    expect(gutter.viewZoneController, isNotNull);
    expect(gutter.viewZoneController!.zoneById('host.zone'), isNotNull);
    expect(gutter.lineHeights, isNull);
    final ViewLayout gutterLayout = gutter.resolveLayout(240)!;
    expect(gutterLayout.lineTop(3), 80);

    // Reveal follows the zone-aware layout: `revealLine: 15` scrolls minimally
    // using the real row top (which includes the 40px zone above it).
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
          viewZoneController: zones,
          revealLine: 15,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final ViewLayout layout = _layoutOf(tester);
    expect(layout.hasVisibleZones, isTrue);
    // lineTop(15) = 14 * 20 + 40 = 320; viewport is 240 tall.
    expect(layout.lineTop(15), 320);
    expect(scroll.scrollTop, closeTo(100, 0.01));
    expect(layout.lineTop(15) - scroll.scrollTop, 220);
  });

  testWidgets('lineHeightDecorations resize rows and reach the gutter', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller('a\nb\nc\nd');
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          lineHeightDecorations: <EditorLineHeightDecoration>[
            EditorLineHeightDecoration(
              id: 'tall',
              range: Range(2, 1, 2, 1),
              multiplier: 2,
            ),
          ],
        ),
      ),
    );
    await tester.pump();

    final List<EditorLineSlot> rows = _lineSlots(tester);
    expect(rows.map((EditorLineSlot s) => s.offsetY).toList(), <double>[
      0,
      20,
      60,
      80,
    ]);
    expect(rows.map((EditorLineSlot s) => s.height).toList(), <double>[
      20,
      40,
      20,
      20,
    ]);

    final EditorLineNumberGutter gutter = tester.widget<EditorLineNumberGutter>(
      find.byType(EditorLineNumberGutter),
    );
    // The gutter sees the internally owned manager and its resolved heights.
    expect(gutter.lineHeights, isNotNull);
    final ViewLayout gutterLayout = gutter.resolveLayout(240)!;
    expect(gutterLayout.lineHeightFor(2), 40);
    expect(gutterLayout.lineTop(3), 60);
  });

  testWidgets(
    'host LineHeightsManager is forwarded unchanged to view and gutter',
    (WidgetTester tester) async {
      final MonacoEditorController controller = _controller('a\nb\nc');
      addTearDown(controller.dispose);
      final LineHeightsManager manager = LineHeightsManager();
      addTearDown(manager.clear);
      final ViewModel seed = ViewModel(TextModel.wrap(controller.model));
      addTearDown(seed.dispose);
      manager.apply(<EditorLineHeightDecoration>[
        EditorLineHeightDecoration(
          id: 'tall',
          range: Range(2, 1, 2, 1),
          multiplier: 2,
        ),
      ], seed);

      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, lineHeights: manager)),
      );
      await tester.pump();

      final List<EditorLineSlot> rows = _lineSlots(tester);
      expect(rows.map((EditorLineSlot s) => s.offsetY).toList(), <double>[
        0,
        20,
        60,
      ]);
      expect(rows.map((EditorLineSlot s) => s.height).toList(), <double>[
        20,
        40,
        20,
      ]);
      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      expect(view.lineHeights, same(manager));
      final EditorLineNumberGutter gutter = tester
          .widget<EditorLineNumberGutter>(find.byType(EditorLineNumberGutter));
      expect(gutter.lineHeights, same(manager));
    },
  );

  testWidgets('CodeLens renders as per-line view zones with click and capture', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller('a\nb\nc\nd');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: LanguageSelector.language('plaintext'),
      provider: _TwoLineCodeLensProvider(),
    );
    final List<MonacoCommand> commands = <MonacoCommand>[];
    final Selection before = controller.primarySelection;

    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          codeLensService: service,
          onCodeLensCommand: commands.add,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    // One zone per lens line, anchored before the line; no fixed top band.
    final List<EditorViewZoneSlot> zoneSlots =
        tester
            .widgetList<EditorViewZoneSlot>(find.byType(EditorViewZoneSlot))
            .toList()
          ..sort(
            (EditorViewZoneSlot a, EditorViewZoneSlot b) =>
                a.offsetY.compareTo(b.offsetY),
          );
    expect(zoneSlots.length, 2);
    expect(
      zoneSlots.map(
        (EditorViewZoneSlot z) => (z.key! as ValueKey<String>).value,
      ),
      <String>['viewZone:codeLens:1', 'viewZone:codeLens:3'],
    );
    expect(zoneSlots[0].offsetY, 0);
    // Upstream `_getLayoutInfo` with fontSize 14 / lineHeight 20: lens
    // fontSize 12, line-height factor 20/14 -> codeLensHeight 17.
    expect(zoneSlots[0].height, 17);
    // Line 1 is pushed down by its lens row; line 3 sits directly below the
    // second lens row (row 1 at 17, row 2 at 37, row 3 at 57, zone at 57..74).
    final List<EditorLineSlot> rows = _lineSlots(tester);
    expect(rows.map((EditorLineSlot s) => s.offsetY).toList(), <double>[
      17,
      37,
      74,
      94,
    ]);
    expect(zoneSlots[1].offsetY, 57);
    expect(zoneSlots[1].offsetY + zoneSlots[1].height, rows[2].offsetY);
    expect(
      find.byKey(const ValueKey<String>('monaco-code-lens-band-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-code-lens-band-3')),
      findsOneWidget,
    );
    expect(find.text('1 reference'), findsOneWidget);
    expect(find.text('implementations'), findsOneWidget);
    // No band is drawn above row 1 unless a lens is anchored before it.
    expect(
      find.byKey(const ValueKey<String>('monaco-code-lens-band-2')),
      findsNothing,
    );

    // Click the line-3 lens at its painted position inside the zone band. The
    // row/zone slots carry the paint offset because `EditorLinesViewport` paints
    // children itself; dispatching at the visual point exercises real hit testing.
    final Rect viewport = tester.getRect(
      find.byType(EditorLinesViewport).first,
    );
    await tester.tapAt(
      Offset(viewport.left + 20, viewport.top + zoneSlots[1].offsetY + 11),
    );
    await tester.pump();
    expect(commands.map((MonacoCommand c) => c.id).toList(), <String>['impl']);
    // The zone captures the click: the caret must not jump into the lens band.
    expect(controller.primarySelection.getPosition(), before.getPosition());
  });

  testWidgets('clicking a line-3 CodeLens does not move the caret to row 1', (
    WidgetTester tester,
  ) async {
    // Same setup as above but the lens is on line 3 only: the hit test must use
    // the zone offset (row 1 starts at 0 when there is no lens before it).
    final MonacoEditorController controller = _controller('a\nb\nc\nd');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: LanguageSelector.language('plaintext'),
      provider: _OnlyLineThreeCodeLensProvider(),
    );
    final List<MonacoCommand> commands = <MonacoCommand>[];

    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          codeLensService: service,
          onCodeLensCommand: commands.add,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    final EditorViewZoneSlot zone = tester.widget<EditorViewZoneSlot>(
      find.byKey(const ValueKey<String>('viewZone:codeLens:3')),
    );
    // Row 1 is not padded: the zone only occupies space above line 3.
    expect(_lineSlots(tester).first.offsetY, 0);
    expect(zone.offsetY, 2 * _lineHeight);
    expect(
      find.byKey(const ValueKey<String>('monaco-code-lens-band-1')),
      findsNothing,
    );

    final Rect viewport = tester.getRect(
      find.byType(EditorLinesViewport).first,
    );
    await tester.tapAt(
      Offset(viewport.left + 20, viewport.top + zone.offsetY + 11),
    );
    await tester.pump();
    expect(commands.map((MonacoCommand c) => c.id).toList(), <String>['impl']);
    // The caret stayed at the initial position instead of moving to line 1.
    expect(controller.primarySelection.getPosition(), const Position(1, 1));
  });

  testWidgets('host zone submissions and CodeLens zones are merged', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller('a\nb\nc\nd');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: LanguageSelector.language('plaintext'),
      provider: _OnlyLineThreeCodeLensProvider(),
    );
    final List<MonacoCommand> commands = <MonacoCommand>[];
    final ViewZoneController zones = ViewZoneController();
    addTearDown(zones.dispose);

    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          codeLensService: service,
          onCodeLensCommand: commands.add,
          viewZoneController: zones,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('monaco-code-lens-band-3')),
      findsOneWidget,
    );
    expect(
      _layoutOf(tester).resolvedZones
          .map((ResolvedViewZone z) => z.id)
          .toList(),
      <String>['codeLens:3'],
    );

    // A host `setZones` replaces only the host set; the editor's CodeLens zone
    // stays merged instead of being wiped.
    zones.setZones(<ViewZoneSpec>[
      ViewZoneSpec.afterLine(2, id: 'host.band', heightInLines: 1),
    ]);
    await tester.pump();

    final ViewLayout layout = _layoutOf(tester);
    expect(
      layout.resolvedZones.map((ResolvedViewZone z) => z.id).toList(),
      <String>['host.band', 'codeLens:3'],
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-code-lens-band-3')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-code-lens-0')),
      findsOneWidget,
    );
    // Row 1: 0, row 2: LH, host zone: [2LH, 3LH), CodeLens zone: [3LH, 3LH+17).
    final List<EditorLineSlot> rows = _lineSlots(tester);
    expect(rows.map((EditorLineSlot s) => s.offsetY).toList(), <double>[
      0,
      _lineHeight,
      3 * _lineHeight + 17,
      4 * _lineHeight + 17,
    ]);

    final EditorViewZoneSlot lensSlot = tester
        .widgetList<EditorViewZoneSlot>(find.byType(EditorViewZoneSlot))
        .firstWhere(
          (EditorViewZoneSlot z) =>
              (z.key! as ValueKey<String>).value == 'viewZone:codeLens:3',
        );
    final Rect viewport = tester.getRect(
      find.byType(EditorLinesViewport).first,
    );
    await tester.tapAt(
      Offset(viewport.left + 20, viewport.top + lensSlot.offsetY + 11),
    );
    await tester.pump();
    expect(commands.map((MonacoCommand c) => c.id).toList(), <String>['impl']);
  });
}

class _OnlyLineThreeCodeLensProvider implements CodeLensProvider {
  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async => <MonacoCodeLens>[
    MonacoCodeLens(
      range: Range(3, 1, 3, 2),
      command: const MonacoCommand(id: 'impl', title: 'implementations'),
    ),
  ];
}
