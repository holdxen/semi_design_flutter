// Upstream-derived widget tests for `contrib/codelens`.
//
// Reference: `src/vs/editor/contrib/codelens/browser/codelensController.ts`,
// `codelensWidget.ts`, `codelens.ts`. VS Code's checkout has no
// `contrib/codelens/test` directory, so the scenarios are derived from the
// upstream controller/widget behaviour: one view zone per line, lenses grouped
// per line in `(line, provider rank, column)` order, commands executed with
// their arguments, `editor.codeLens` toggling, cancellation of stale provide
// passes, provider registration changes, and resolve.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_lines_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';

const double _lineHeight = 20;
// Upstream `_getLayoutInfo` with `fontSize: 14, lineHeight: 20`:
// fontSize = (14 * 0.9) | 0 = 12; factor = max(1.3, 20 / 14) ~= 1.4286;
// codeLensHeight = (12 * 1.4286) | 0 = 17.
const double _lensHeight = 17;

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

List<EditorLineSlot> _lineSlots(WidgetTester tester) {
  final Finder slots = find.descendant(
    of: find.byType(EditorLinesViewport).first,
    matching: find.byType(EditorLineSlot),
  );
  return tester.widgetList<EditorLineSlot>(slots).toList()..sort(
    (EditorLineSlot a, EditorLineSlot b) => a.offsetY.compareTo(b.offsetY),
  );
}

EditorViewZoneSlot _zoneSlot(WidgetTester tester, int line) =>
    tester.widget<EditorViewZoneSlot>(
      find.byKey(ValueKey<String>('viewZone:codeLens:$line')),
    );

/// Taps a lens command inside the zone above [line].
///
/// The viewport positions zone children in its custom render object without an
/// `applyPaintTransform` override, so `tester.getCenter` of a lens text has the
/// right x but the content-space y: hit-test at the zone's real offset instead
/// (the same way `semi_code_editor_view_zones_test.dart` does).
Future<void> _tapLens(WidgetTester tester, int line, String title) async {
  final Offset center = tester.getCenter(find.text(title));
  final EditorViewZoneSlot zone = _zoneSlot(tester, line);
  final Rect viewport = tester.getRect(find.byType(EditorLinesViewport).first);
  await tester.tapAt(
    Offset(center.dx, viewport.top + zone.offsetY + _lensHeight / 2),
  );
  await tester.pump();
}

Future<void> _settleCodeLenses(WidgetTester tester) async {
  // `_scheduleCodeLenses` debounces 150ms before querying providers.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();
}

MonacoCodeLens _lens(
  int line, {
  String? id,
  String? title,
  List<Object?> arguments = const <Object?>[],
  int column = 1,
}) => MonacoCodeLens(
  range: Range(line, column, line, column + 1),
  command: id == null
      ? null
      : MonacoCommand(id: id, title: title ?? id, arguments: arguments),
);

class _StaticProvider implements CodeLensProvider {
  _StaticProvider(this.lenses);

  final List<MonacoCodeLens>? lenses;

  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async => lenses;
}

class _CallbackProvider implements CodeLensProvider {
  _CallbackProvider(this.build);

  final List<MonacoCodeLens>? Function(Document model) build;

  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async => build(model);
}

class _ThrowingProvider implements CodeLensProvider {
  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async => throw StateError('provider failed');
}

class _ScriptedProvider implements CodeLensProvider {
  final List<Completer<List<MonacoCodeLens>?>> requests =
      <Completer<List<MonacoCodeLens>?>>[];
  final List<CancellationToken> tokens = <CancellationToken>[];

  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) {
    tokens.add(token);
    final Completer<List<MonacoCodeLens>?> completer =
        Completer<List<MonacoCodeLens>?>();
    requests.add(completer);
    return completer.future;
  }
}

class _ResolveProvider implements CodeLensProvider, CodeLensResolveProvider {
  _ResolveProvider(this.lenses, {this.fail = false});

  final List<MonacoCodeLens>? lenses;
  final bool fail;
  int resolveCalls = 0;

  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async => lenses;

  @override
  Future<MonacoCodeLens?> resolveCodeLens(
    Document model,
    MonacoCodeLens lens,
    CancellationToken token,
  ) async {
    resolveCalls++;
    if (fail) throw StateError('resolve failed');
    return MonacoCodeLens(
      range: lens.range,
      command: const MonacoCommand(
        id: 'resolved',
        title: 'resolved title',
        arguments: <Object?>['owner', 'repo'],
      ),
    );
  }
}

void main() {
  testWidgets('renders one zone per line and groups lenses on the same line', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller('a\nb\nc\nd');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _StaticProvider(<MonacoCodeLens>[
        _lens(1, id: 'refs', title: '1 reference'),
        _lens(3, id: 'run', title: 'Run'),
        _lens(3, id: 'debug', title: 'Debug', column: 5),
        _lens(2, id: 'impl', title: 'Implementations'),
      ]),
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
    await _settleCodeLenses(tester);

    // Lines 1, 2 and 3 have zones; line 4 has none.
    expect(
      find.byKey(const ValueKey<String>('viewZone:codeLens:1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('viewZone:codeLens:2')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('viewZone:codeLens:3')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('viewZone:codeLens:4')),
      findsNothing,
    );

    // Lenses on the same line share one zone (upstream groups by line).
    expect(
      find.byKey(const ValueKey<String>('monaco-code-lens-band-3')),
      findsOneWidget,
    );
    expect(find.text('Run'), findsOneWidget);
    expect(find.text('Debug'), findsOneWidget);

    // Zones are anchored before their line, pushing the source row down.
    expect(_zoneSlot(tester, 1).offsetY, 0);
    expect(_zoneSlot(tester, 1).height, _lensHeight);
    final List<EditorLineSlot> rows = _lineSlots(tester);
    expect(rows[0].offsetY, _lensHeight);
    // Row 1 (20) -> zone 2 (22) -> row 2 (20) -> zone 3 (22) -> row 3 (20).
    expect(_zoneSlot(tester, 2).offsetY, _lensHeight + _lineHeight);
    expect(rows[1].offsetY, 2 * _lensHeight + _lineHeight);
    expect(_zoneSlot(tester, 3).offsetY, 2 * _lensHeight + 2 * _lineHeight);
    expect(rows[2].offsetY, 3 * _lensHeight + 2 * _lineHeight);
    expect(
      rows[2].offsetY,
      greaterThanOrEqualTo(_zoneSlot(tester, 3).offsetY + _lensHeight),
      reason: 'a lens row must sit above and never cover its source line',
    );

    // Every command is clickable, including a second lens on the same line.
    await _tapLens(tester, 1, '1 reference');
    expect(commands.map((MonacoCommand c) => c.id).toList(), <String>['refs']);
    await _tapLens(tester, 3, 'Run');
    await _tapLens(tester, 3, 'Debug');
    expect(commands.map((MonacoCommand c) => c.id).toList(), <String>[
      'refs',
      'run',
      'debug',
    ]);
  });

  testWidgets('clicking a lens runs its command with arguments without moving '
      'the caret', (WidgetTester tester) async {
    final MonacoEditorController controller = _controller('a\nb\nc');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _StaticProvider(<MonacoCodeLens>[
        _lens(
          2,
          id: 'refs',
          title: '1 reference',
          arguments: <Object?>['main.dart', 12],
        ),
      ]),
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
    await _settleCodeLenses(tester);

    await _tapLens(tester, 2, '1 reference');
    expect(commands, hasLength(1));
    expect(commands.single.id, 'refs');
    expect(commands.single.arguments, <Object?>['main.dart', 12]);
    // `suppressMouseDown` / `ViewZoneHitPolicy.capture`: the caret stays put.
    expect(controller.primarySelection.getPosition(), const Position(1, 1));
  });

  testWidgets('editor.codeLens off removes zones and turning it back on '
      're-queries', (WidgetTester tester) async {
    final MonacoEditorController controller = _controller('a\nb');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    int provideCalls = 0;
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _CallbackProvider((Document model) {
        provideCalls++;
        return <MonacoCodeLens>[
          _lens(1, id: 'refs', title: '1 reference'),
          _lens(2, id: 'impl', title: 'Implementations'),
        ];
      }),
    );

    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, codeLensService: service)),
    );
    await _settleCodeLenses(tester);
    expect(find.text('1 reference'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('viewZone:codeLens:1')),
      findsOneWidget,
    );
    final int callsWhileOn = provideCalls;

    controller.options = controller.options.copyWith(codeLens: false);
    await tester.pump();
    expect(find.text('1 reference'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('viewZone:codeLens:1')),
      findsNothing,
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      provideCalls,
      callsWhileOn,
      reason: 'turning editor.codeLens off must not query providers',
    );

    controller.options = controller.options.copyWith(codeLens: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('1 reference'), findsOneWidget);
    expect(provideCalls, greaterThan(callsWhileOn));
  });

  testWidgets('null, empty and throwing providers produce no lens rows', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller('a\nb');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _StaticProvider(null),
      priority: 3,
    );
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _StaticProvider(const <MonacoCodeLens>[]),
      priority: 2,
    );
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ThrowingProvider(),
      priority: 1,
    );

    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, codeLensService: service)),
    );
    await _settleCodeLenses(tester);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(EditorViewZoneSlot), findsNothing);
    expect(find.textContaining('reference'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lenses whose line is outside the document are skipped', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller('a\nb');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _StaticProvider(<MonacoCodeLens>[
        _lens(0, id: 'zero', title: 'Line zero'),
        _lens(99, id: 'far', title: 'Line 99'),
        _lens(2, id: 'impl', title: 'Implementations'),
      ]),
    );

    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, codeLensService: service)),
    );
    await _settleCodeLenses(tester);

    expect(find.text('Line zero'), findsNothing);
    expect(find.text('Line 99'), findsNothing);
    expect(find.text('Implementations'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('viewZone:codeLens:2')),
      findsOneWidget,
    );
  });

  testWidgets('content changes re-query providers and replace the lenses', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller('a');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _CallbackProvider((Document model) {
        return <MonacoCodeLens>[
          model.getValue() == 'x'
              ? _lens(1, id: 'fresh', title: 'Fresh lens')
              : _lens(1, id: 'initial', title: 'Initial lens'),
        ];
      }),
    );

    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, codeLensService: service)),
    );
    await _settleCodeLenses(tester);
    expect(find.text('Initial lens'), findsOneWidget);

    controller.value = 'x';
    await _settleCodeLenses(tester);
    expect(find.text('Initial lens'), findsNothing);
    expect(find.text('Fresh lens'), findsOneWidget);
  });

  testWidgets('a stale provide pass is discarded and the previous request '
      'is cancelled', (WidgetTester tester) async {
    final MonacoEditorController controller = _controller('a');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    final _ScriptedProvider provider = _ScriptedProvider();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );

    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, codeLensService: service)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(provider.requests, hasLength(1));
    expect(provider.tokens[0].isCancelled, isFalse);

    // An edit schedules a second pass and cancels the in-flight first one
    // (upstream cancels `_getCodeLensModelPromise`).
    controller.value = 'ab';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(provider.requests, hasLength(2));
    expect(provider.tokens[0].isCancelled, isTrue);
    expect(provider.tokens[1].isCancelled, isFalse);

    // The newer pass wins even if the older provider finishes later.
    provider.requests[1].complete(<MonacoCodeLens>[
      _lens(1, id: 'fresh', title: 'Fresh lens'),
    ]);
    await tester.pump();
    await tester.pump();
    expect(find.text('Fresh lens'), findsOneWidget);

    provider.requests[0].complete(<MonacoCodeLens>[
      _lens(1, id: 'stale', title: 'Stale lens'),
    ]);
    await tester.pump();
    await tester.pump();
    expect(find.text('Fresh lens'), findsOneWidget);
    expect(find.text('Stale lens'), findsNothing);
  });

  testWidgets('lens row height/font follow the editor metrics '
      '(upstream _getLayoutInfo)', (WidgetTester tester) async {
    final MonacoEditorController controller = _controller('a');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _StaticProvider(<MonacoCodeLens>[
        _lens(1, id: 'refs', title: '1 reference'),
      ]),
    );

    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, codeLensService: service)),
    );
    await _settleCodeLenses(tester);
    expect(_zoneSlot(tester, 1).height, 17);
    TextStyle lensStyle = tester.widget<Text>(find.text('1 reference')).style!;
    expect(lensStyle.fontSize, 12);
    expect(
      lensStyle.height! * lensStyle.fontSize!,
      moreOrLessEquals(17, epsilon: 0.01),
    );

    // lineHeight 30 with fontSize 14: factor = max(1.3, 30/14) -> 30px;
    // codeLensHeight = (12 * 30 / 14) | 0 = 25.
    controller.options = controller.options.copyWith(lineHeight: 30);
    await tester.pump();
    expect(_zoneSlot(tester, 1).height, 25);
    lensStyle = tester.widget<Text>(find.text('1 reference')).style!;
    expect(lensStyle.fontSize, 12);
    expect(
      lensStyle.height! * lensStyle.fontSize!,
      moreOrLessEquals(25, epsilon: 0.01),
    );

    // fontSize 20, lineHeight 30: lens fontSize = 18, factor = 1.5 -> 27.
    controller.options = controller.options.copyWith(
      fontSize: 20,
      lineHeight: 30,
    );
    await tester.pump();
    expect(_zoneSlot(tester, 1).height, 27);
    lensStyle = tester.widget<Text>(find.text('1 reference')).style!;
    expect(lensStyle.fontSize, 18);
    expect(
      lensStyle.height! * lensStyle.fontSize!,
      moreOrLessEquals(27, epsilon: 0.01),
    );
    // A metric change resizes the zone without re-querying providers.
    expect(find.text('1 reference'), findsOneWidget);
  });

  testWidgets('adding and removing a provider refreshes the lens rows', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller('a\nb');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();

    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, codeLensService: service)),
    );
    await _settleCodeLenses(tester);
    expect(find.byType(EditorViewZoneSlot), findsNothing);

    final MonacoDisposable registration = service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _StaticProvider(<MonacoCodeLens>[
        _lens(1, id: 'refs', title: '1 reference'),
      ]),
    );
    await _settleCodeLenses(tester);
    expect(find.text('1 reference'), findsOneWidget);

    registration();
    await _settleCodeLenses(tester);
    await tester.pump();
    // Upstream `_onModelChange`: when the last provider disappears the cached
    // lenses are still rendered (as plain text, command ids stripped by
    // `CodeLensCache.put`) and expire 30 seconds later.
    expect(find.text('1 reference'), findsOneWidget);
    expect(find.byType(EditorViewZoneSlot), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('monaco-code-lens-0')),
      findsNothing,
      reason: 'a cached lens has no command id and must not be clickable',
    );
    await tester.pump(CodeLensCache.noProviderExpiry);
    await tester.pump();
    expect(find.text('1 reference'), findsNothing);
    expect(find.byType(EditorViewZoneSlot), findsNothing);
  });

  testWidgets('language change re-queries providers for the new language', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller('a\nb');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _StaticProvider(<MonacoCodeLens>[
        _lens(1, id: 'plain', title: 'Plain lens'),
      ]),
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _StaticProvider(<MonacoCodeLens>[
        _lens(2, id: 'dart', title: 'Dart lens'),
      ]),
    );

    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, codeLensService: service)),
    );
    await _settleCodeLenses(tester);
    expect(find.text('Plain lens'), findsOneWidget);
    expect(find.text('Dart lens'), findsNothing);

    controller.languageId = 'dart';
    await _settleCodeLenses(tester);
    expect(find.text('Plain lens'), findsNothing);
    expect(find.text('Dart lens'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('viewZone:codeLens:1')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('viewZone:codeLens:2')),
      findsOneWidget,
    );
  });

  testWidgets('resolve fills in commands and failures keep the lens hidden', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller('a\nb');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    final _ResolveProvider resolving = _ResolveProvider(<MonacoCodeLens>[
      _lens(2),
      _lens(1, id: 'existing', title: 'Existing command'),
    ]);
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: resolving,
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
    await _settleCodeLenses(tester);

    // The already-resolved lens is not resolved again; the unresolved one is.
    expect(resolving.resolveCalls, 1);
    expect(find.text('Existing command'), findsOneWidget);
    expect(find.text('resolved title'), findsOneWidget);
    await _tapLens(tester, 2, 'resolved title');
    expect(commands.single.id, 'resolved');
    expect(commands.single.arguments, <Object?>['owner', 'repo']);
    // Resolved lenses keep the provider-returned range (line 2 here).
    expect(
      find.byKey(const ValueKey<String>('viewZone:codeLens:2')),
      findsOneWidget,
    );

    // A throwing resolve leaves the lens without a command, so it is not
    // rendered (upstream `updateCommands` ignores command-less lenses).
    final _ResolveProvider failing = _ResolveProvider(<MonacoCodeLens>[
      _lens(1),
    ], fail: true);
    final CodeLensService failingService = CodeLensService();
    failingService.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: failing,
    );
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, codeLensService: failingService),
      ),
    );
    await _settleCodeLenses(tester);
    expect(failing.resolveCalls, 1);
    expect(find.byType(EditorViewZoneSlot), findsNothing);
    expect(find.text('resolved title'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('two providers on the same line keep priority order and are '
      'individually clickable', (WidgetTester tester) async {
    final MonacoEditorController controller = _controller('a\nb');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _StaticProvider(<MonacoCodeLens>[
        _lens(1, id: 'low', title: 'Low priority', column: 1),
      ]),
      priority: 1,
    );
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _StaticProvider(<MonacoCodeLens>[
        _lens(1, id: 'high', title: 'High priority', column: 9),
      ]),
      priority: 5,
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
    await _settleCodeLenses(tester);

    // Upstream sorts by provider rank before column, so the higher-priority
    // provider's lens is first even though its column is later.
    final double highLeft = tester.getTopLeft(find.text('High priority')).dx;
    final double lowLeft = tester.getTopLeft(find.text('Low priority')).dx;
    expect(highLeft, lessThan(lowLeft));

    await _tapLens(tester, 1, 'Low priority');
    await _tapLens(tester, 1, 'High priority');
    expect(commands.map((MonacoCommand c) => c.id).toList(), <String>[
      'low',
      'high',
    ]);
  });

  testWidgets('disposing the editor cancels an in-flight lens request', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller('a');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    final _ScriptedProvider provider = _ScriptedProvider();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );

    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, codeLensService: service)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(provider.requests, hasLength(1));
    expect(provider.tokens[0].isCancelled, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(provider.tokens[0].isCancelled, isTrue);
    // Complete the stale request; disposing must not throw.
    provider.requests[0].complete(<MonacoCodeLens>[
      _lens(1, id: 'late', title: 'Late lens'),
    ]);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'resolves only lenses in the viewport and resolves the rest on scroll',
    (WidgetTester tester) async {
      final String text = List<String>.generate(
        80,
        (int i) => 'line $i',
      ).join('\n');
      final MonacoEditorController controller = _controller(text);
      addTearDown(controller.dispose);
      final CodeLensService service = CodeLensService();
      final _ResolveProvider provider = _ResolveProvider(<MonacoCodeLens>[
        _lens(1),
        _lens(70),
      ]);
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      final EditorScrollState scrollState = EditorScrollState();
      addTearDown(scrollState.dispose);

      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            codeLensService: service,
            scrollState: scrollState,
          ),
        ),
      );
      await _settleCodeLenses(tester);
      // Only line 1's zone is in the viewport; line 70 stays unresolved.
      expect(provider.resolveCalls, 1);
      expect(find.text('resolved title'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('viewZone:codeLens:70')),
        findsNothing,
      );

      // Scrolling to the bottom resolves the newly visible lens.
      scrollState.setScrollPosition(top: 69 * _lineHeight);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(provider.resolveCalls, 2);
      expect(
        find.byKey(const ValueKey<String>('viewZone:codeLens:70')),
        findsOneWidget,
      );
      expect(find.text('resolved title'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('viewZone:codeLens:1')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'codelens.showLensesInCurrentLine picks among the current line lenses',
    (WidgetTester tester) async {
      final MonacoEditorController controller = _controller('a\nb\nc');
      addTearDown(controller.dispose);
      final CodeLensService service = CodeLensService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _StaticProvider(<MonacoCodeLens>[
          _lens(1, id: 'refs', title: '1 reference'),
          _lens(1, id: 'run', title: 'Run', column: 5),
          _lens(2, id: 'other', title: 'Other line'),
        ]),
      );
      final List<MonacoCommand> commands = <MonacoCommand>[];
      final FocusNode focus = FocusNode();
      addTearDown(focus.dispose);

      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            codeLensService: service,
            onCodeLensCommand: commands.add,
            focusNode: focus,
            autofocus: true,
          ),
        ),
      );
      await _settleCodeLenses(tester);
      focus.requestFocus();
      await tester.pump();

      // The action is advertised through quick command (upstream registers it
      // as an editor action without a default keybinding).
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pump();
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey<String>('monaco-quick-command-input')),
        'CodeLens',
      );
      await tester.pump();
      expect(
        find.byKey(
          const ValueKey<String>(
            'monaco-quick-command-item-codelens.showLensesInCurrentLine',
          ),
        ),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-code-lens-picker')),
        findsOneWidget,
      );
      // Only the two lenses of line 1 are offered by the picker.
      final Finder picker = find.byKey(
        const ValueKey<String>('monaco-code-lens-picker'),
      );
      expect(
        find.descendant(of: picker, matching: find.text('Other line')),
        findsNothing,
      );
      expect(
        find.descendant(of: picker, matching: find.text('1 reference')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: picker, matching: find.text('Run')),
        findsOneWidget,
      );

      // Arrow down selects the second command; Enter runs it.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(commands.map((MonacoCommand c) => c.id), <String>['run']);
      expect(
        find.byKey(const ValueKey<String>('monaco-code-lens-picker')),
        findsNothing,
      );

      // Escape closes the picker without executing anything.
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pump();
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey<String>('monaco-quick-command-input')),
        'CodeLens',
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-code-lens-picker')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-code-lens-picker')),
        findsNothing,
      );
      expect(commands, hasLength(1));
    },
  );

  testWidgets('codelens.showLensesInCurrentLine is a no-op on an empty line', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller('a\nb');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _StaticProvider(<MonacoCodeLens>[
        _lens(1, id: 'refs', title: '1 reference'),
      ]),
    );
    final List<MonacoCommand> commands = <MonacoCommand>[];
    final FocusNode focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          codeLensService: service,
          onCodeLensCommand: commands.add,
          focusNode: focus,
          autofocus: true,
        ),
      ),
    );
    await _settleCodeLenses(tester);
    focus.requestFocus();
    await tester.pump();
    // Move the caret to line 2, which has no lens.
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(2, 1)),
    ]);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pump();
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey<String>('monaco-quick-command-input')),
      'CodeLens',
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    // Upstream never shows an empty picker.
    expect(
      find.byKey(const ValueKey<String>('monaco-code-lens-picker')),
      findsNothing,
    );
    expect(commands, isEmpty);
  });

  testWidgets('renders cached lens titles before providers answer', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller('a\nb');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    // Seed the cache the way a previous editor session would have.
    service.cache.put(controller.model, <MonacoCodeLens>[
      _lens(1, id: 'refs', title: 'Cached reference'),
    ]);
    final _ScriptedProvider provider = _ScriptedProvider();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );

    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, codeLensService: service)),
    );
    await tester.pump();
    // Before the 150 ms debounce/provider answer the cached title is visible.
    expect(find.text('Cached reference'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    expect(provider.requests, hasLength(1));
    expect(find.text('Cached reference'), findsOneWidget);
    provider.requests[0].complete(<MonacoCodeLens>[
      _lens(1, id: 'refs', title: 'Fresh reference'),
    ]);
    await tester.pump();
    await tester.pump();
    expect(find.text('Cached reference'), findsNothing);
    expect(find.text('Fresh reference'), findsOneWidget);
  });

  testWidgets('editor.codeLensFontSize and codeLensFontFamily drive the lens row', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = _controller('a');
    addTearDown(controller.dispose);
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _StaticProvider(<MonacoCodeLens>[
        _lens(1, id: 'refs', title: '1 reference'),
      ]),
    );
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, codeLensService: service)),
    );
    await _settleCodeLenses(tester);

    controller.options = controller.options.copyWith(
      extraOptions: <String, Object?>{
        'codeLensFontSize': 20,
        'codeLensFontFamily': 'Courier New',
      },
    );
    await tester.pump();
    // fontSize 20, lineHeight 20, editor.fontSize 14: factor = max(1.3, 20/14)
    // -> height = (20 * 1.4286) | 0 = 28.
    expect(_zoneSlot(tester, 1).height, 28);
    final TextStyle style = tester.widget<Text>(find.text('1 reference')).style!;
    expect(style.fontSize, 20);
    expect(style.fontFamily, 'Courier New');

    // A configured size below 5 falls back to 90% of editor.fontSize (12).
    controller.options = controller.options.copyWith(
      extraOptions: <String, Object?>{'codeLensFontSize': 3},
    );
    await tester.pump();
    final TextStyle fallback = tester
        .widget<Text>(find.text('1 reference'))
        .style!;
    expect(fallback.fontSize, 12);
    expect(fallback.fontFamily, isNot('Courier New'));
  });
}
