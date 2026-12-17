// Folding actions from upstream `src/vs/editor/contrib/folding/browser/folding.ts`
// that the port added while closing MON-F-20:
//
//   * editor.foldAllBlockComments        (`setCollapseStateForType('comment')`,
//                                         language-configuration fallback through
//                                         `setCollapseStateForMatchingLines`)
//   * editor.foldAllMarkerRegions        (`setCollapseStateForType('region')`)
//   * editor.unfoldAllMarkerRegions      (same, expanding)
//   * editor.foldAllExcept               (`setCollapseStateForRest`, blocked by
//   * editor.unfoldAllExcept              the regions at the selections)
//   * editor.toggleImportFold            (toggle every `imports` range)
//   * editor.createFoldingRangeFromSelection
//                                        (manual range, `FoldSource.userDefined`)
//   * editor.removeManualFoldingRanges    (`FoldingModel.removeManualRanges`)
//   * editor.foldLevel1..7               (`setCollapseStateAtLevel`)
//
// The marker-region fallback (`languageConfiguration.foldingRules.markers`) is
// not ported: the port's `LanguageConfiguration` has no folding rules, so
// marker-region folding only works through provider-supplied `region` kinds.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 260, child: child),
    ),
  ),
);

int _rowCount(WidgetTester tester) =>
    tester.widgetList(find.byType(EditorLineWidget)).length;

Finder _foldToggle(int startLine) =>
    find.byKey(ValueKey<String>('monaco-fold-toggle-$startLine'));

class _FixedFoldingProvider implements FoldingRangeProvider {
  _FixedFoldingProvider(this.ranges);

  List<MonacoFoldingRange> ranges;
  int calls = 0;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    if (token.isCancelled) return null;
    return ranges;
  }
}

class _Harness {
  _Harness(
    this.tester, {
    String text = 'a\nb\nc\nd\ne\nf\ng\nh',
    String languageId = 'plaintext',
    bool withService = false,
  }) : controller = MonacoEditorController(
         text: text,
         languageId: languageId,
       ),
       service = withService ? FoldingRangeService() : null {
    addTearDown(controller.dispose);
  }

  final WidgetTester tester;
  final MonacoEditorController controller;
  final FoldingRangeService? service;

  Future<void> pump({List<FoldingRegion> foldingRegions = const <FoldingRegion>[]}) async {
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRangeService: service,
          foldingRegions: foldingRegions,
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> settle() async {
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
  }

  Future<void> select(int line) async {
    controller.setSelections(<Selection>[
      Selection.collapsed(Position(line, 1)),
    ]);
    await tester.pump();
  }
}

void main() {
  group('kind-based folding (foldAllBlockComments / marker regions / imports)', () {
    const List<FoldingRegion> kinds = <FoldingRegion>[
      FoldingRegion(startLine: 1, endLine: 2, kind: FoldingRegionKind.comment),
      FoldingRegion(startLine: 3, endLine: 4, kind: FoldingRegionKind.region),
      FoldingRegion(startLine: 5, endLine: 6, kind: FoldingRegionKind.imports),
      FoldingRegion(startLine: 7, endLine: 8),
    ];

    testWidgets('foldAllBlockComments folds only comment-typed ranges', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester);
      await harness.pump(foldingRegions: kinds);
      expect(_rowCount(tester), 8);

      expect(
        harness.controller.executeCommand('editor.foldAllBlockComments'),
        isTrue,
      );
      await tester.pump();
      expect(
        _rowCount(tester),
        7,
        reason: 'upstream `setCollapseStateForType(comment, true)`',
      );
      expect(
        find.byKey(const ValueKey<String>('monaco-fold-toggle-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('monaco-fold-toggle-3')),
        findsOneWidget,
      );
    });

    testWidgets('marker regions fold and unfold through the region kind', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester);
      await harness.pump(foldingRegions: kinds);

      expect(
        harness.controller.executeCommand('editor.foldAllMarkerRegions'),
        isTrue,
      );
      await tester.pump();
      expect(_rowCount(tester), 7, reason: 'only 3..4 (kind region) collapses');

      expect(
        harness.controller.executeCommand('editor.unfoldAllMarkerRegions'),
        isTrue,
      );
      await tester.pump();
      expect(_rowCount(tester), 8);
    });

    testWidgets('toggleImportFold toggles the imports range', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester);
      await harness.pump(foldingRegions: kinds);

      expect(
        harness.controller.executeCommand('editor.toggleImportFold'),
        isTrue,
      );
      await tester.pump();
      expect(_rowCount(tester), 7, reason: 'collapsed 5..6 hides line 6');

      expect(
        harness.controller.executeCommand('editor.toggleImportFold'),
        isTrue,
      );
      await tester.pump();
      expect(_rowCount(tester), 8);
    });

    testWidgets('foldAllBlockComments falls back to the block-comment token', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(
        tester,
        languageId: 'dart',
        text: '/* block\nmiddle\n*/\nplain\nend',
      );
      await harness.pump(
        foldingRegions: const <FoldingRegion>[
          FoldingRegion(startLine: 1, endLine: 3),
          FoldingRegion(startLine: 4, endLine: 5),
        ],
      );
      expect(_rowCount(tester), 5);

      expect(
        harness.controller.executeCommand('editor.foldAllBlockComments'),
        isTrue,
      );
      await tester.pump();
      expect(
        _rowCount(tester),
        3,
        reason:
            'no typed ranges: upstream `setCollapseStateForMatchingLines` folds '
            'ranges whose head line starts with the block-comment token (line 1)',
      );
    });

    testWidgets(
      'a typed range set without a comment type folds no block comment',
      (WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester);
      await harness.pump(
        foldingRegions: const <FoldingRegion>[
          FoldingRegion(startLine: 1, endLine: 3, kind: FoldingRegionKind.region),
          FoldingRegion(startLine: 5, endLine: 6),
        ],
      );

      expect(
        harness.controller.executeCommand('editor.foldAllBlockComments'),
        isTrue,
      );
      await tester.pump();
      expect(
        _rowCount(tester),
        8,
        reason:
            'upstream only falls back to the comment token when no range has a '
            'type at all (`regions.hasTypes()`)',
      );
    });
  });

  group('foldAllExcept / unfoldAllExcept', () {
    const List<FoldingRegion> nested = <FoldingRegion>[
      FoldingRegion(startLine: 1, endLine: 4),
      FoldingRegion(startLine: 2, endLine: 3),
      FoldingRegion(startLine: 5, endLine: 6),
    ];

    testWidgets('foldAllExcept keeps the regions around the selection open', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester);
      await harness.pump(foldingRegions: nested);
      await harness.select(2);
      expect(_rowCount(tester), 8);

      expect(
        harness.controller.executeCommand('editor.foldAllExcept'),
        isTrue,
      );
      await tester.pump();
      expect(
        _rowCount(tester),
        7,
        reason:
            'regions containing/contained by the selection region (2..3) stay '
            'open; 5..6 collapses',
      );
    });

    testWidgets('unfoldAllExcept expands everything else', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester);
      await harness.pump(foldingRegions: nested);
      expect(harness.controller.executeCommand('editor.foldAll'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 4, reason: 'fold heads 1, 5 and lines 7, 8');

      await harness.select(3);
      expect(
        harness.controller.executeCommand('editor.unfoldAllExcept'),
        isTrue,
      );
      await tester.pump();
      expect(
        _rowCount(tester),
        5,
        reason:
            'only 5..6 expands (2..3 and its parent 1..4 stay folded): '
            '1, 5, 6, 7 and 8 stay visible',
      );
    });
  });

  group('manual folding ranges', () {
    testWidgets('createFoldingRangeFromSelection adds a collapsed manual range', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester, text: 'a\nb\nc\nd\ne\nf');
      await harness.pump();

      harness.controller.setSelections(<Selection>[
        Selection(2, 1, 4, 1),
      ]);
      expect(
        harness.controller.executeCommand('editor.createFoldingRangeFromSelection'),
        isTrue,
      );
      await tester.pump();

      expect(
        _rowCount(tester),
        5,
        reason:
            'the range ends before the line the selection ends on column 1 '
            '(`if endColumn === 1 then --endLineNumber`): 2..3 hides line 3',
      );
      expect(
        harness.controller.primarySelection.getPosition(),
        const Position(2, 1),
        reason: 'upstream snaps the selection to the fold head',
      );
    });

    testWidgets('removeManualFoldingRanges removes the manual ancestor', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester, text: 'a\nb\nc\nd\ne\nf');
      await harness.pump();

      harness.controller.setSelections(<Selection>[
        Selection(2, 1, 4, 1),
      ]);
      expect(
        harness.controller.executeCommand('editor.createFoldingRangeFromSelection'),
        isTrue,
      );
      await tester.pump();
      expect(_rowCount(tester), 5);

      await harness.select(3);
      expect(
        harness.controller.executeCommand('editor.removeManualFoldingRanges'),
        isTrue,
      );
      await tester.pump();
      expect(_rowCount(tester), 6, reason: 'the manual range is gone');
    });

    testWidgets('a cursor outside every range removes all manual ranges', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester, text: 'a\nb\nc\nd\ne\nf');
      await harness.pump();

      harness.controller.setSelections(<Selection>[
        Selection(1, 1, 3, 1),
      ]);
      expect(
        harness.controller.executeCommand('editor.createFoldingRangeFromSelection'),
        isTrue,
      );
      await tester.pump();
      expect(_rowCount(tester), 5);

      await harness.select(6);
      expect(
        harness.controller.executeCommand('editor.removeManualFoldingRanges'),
        isTrue,
      );
      await tester.pump();
      expect(
        _rowCount(tester),
        6,
        reason:
            'upstream `removeManualRanges`: `index === -1` means "remove all"',
      );
    });

    testWidgets('a manual range survives a provider refresh and beats overlaps', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester, text: 'a\nb\nc\nd\ne\nf', withService: true);
      final _FixedFoldingProvider provider = _FixedFoldingProvider(
        <MonacoFoldingRange>[MonacoFoldingRange(startLine: 1, endLine: 2)],
      );
      harness.service!.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      await harness.pump();
      await harness.settle();
      expect(_foldToggle(1), findsOneWidget);

      harness.controller.setSelections(<Selection>[
        Selection(3, 1, 5, 1),
      ]);
      expect(
        harness.controller.executeCommand('editor.createFoldingRangeFromSelection'),
        isTrue,
      );
      await tester.pump();
      expect(_foldToggle(3), findsOneWidget);
      expect(_rowCount(tester), 5, reason: 'manual 3..4 hides line 4');

      // A content edit (outside the folds) re-queries the provider; the manual
      // range is user-defined and survives, `sanitizeAndMerge` keeps it.
      harness.controller.value = 'a\nb\nc\nd\ne\nf!';
      await harness.settle();
      expect(provider.calls, 2);
      expect(_foldToggle(3), findsOneWidget);
      expect(_rowCount(tester), 5);
    });

    testWidgets('a manual range overlapping a provider range wins', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester, text: 'a\nb\nc\nd\ne\nf', withService: true);
      final _FixedFoldingProvider provider = _FixedFoldingProvider(
        <MonacoFoldingRange>[MonacoFoldingRange(startLine: 1, endLine: 4)],
      );
      harness.service!.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      await harness.pump();
      await harness.settle();
      expect(_foldToggle(1), findsOneWidget);

      harness.controller.setSelections(<Selection>[
        Selection(1, 1, 3, 1),
      ]);
      expect(
        harness.controller.executeCommand('editor.createFoldingRangeFromSelection'),
        isTrue,
      );
      await tester.pump();

      expect(
        _foldToggle(1),
        findsOneWidget,
        reason: 'the manual 1..2 replaces the overlapping provider 1..4',
      );
      expect(
        find.byKey(const ValueKey<String>('monaco-fold-toggle-5')),
        findsNothing,
      );
      expect(_rowCount(tester), 5);
    });
  });

  group('foldLevel1..7', () {
    const List<FoldingRegion> nested = <FoldingRegion>[
      FoldingRegion(startLine: 1, endLine: 6),
      FoldingRegion(startLine: 2, endLine: 4),
      FoldingRegion(startLine: 5, endLine: 6),
    ];

    testWidgets('foldLevel2 collapses exactly the nested level', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester);
      await harness.pump(foldingRegions: nested);
      await harness.select(1);
      expect(_rowCount(tester), 8);

      expect(harness.controller.executeCommand('editor.foldLevel2'), isTrue);
      await tester.pump();
      expect(
        _rowCount(tester),
        5,
        reason: '2..4 hides 3..4 and 5..6 hides 6; top level 1..6 stays open',
      );
    });

    testWidgets('foldLevel1 collapses the top level only', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester);
      await harness.pump(foldingRegions: nested);
      await harness.select(7);
      expect(_rowCount(tester), 8);

      expect(harness.controller.executeCommand('editor.foldLevel1'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 3, reason: 'head 1 plus lines 7 and 8');
    });

    testWidgets('foldLevel1 skips regions containing a selection', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester);
      await harness.pump(foldingRegions: nested);
      await harness.select(3);
      expect(_rowCount(tester), 8);

      expect(
        harness.controller.executeCommand('editor.foldLevel1'),
        isTrue,
      );
      await tester.pump();
      expect(
        _rowCount(tester),
        8,
        reason:
            'upstream `setCollapseStateAtLevel` blocks regions that contain a '
            'selected line',
      );
    });

    testWidgets('foldLevel7 with no matching level is a no-op', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester);
      await harness.pump(foldingRegions: nested);
      expect(harness.controller.executeCommand('editor.foldLevel7'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 8);
    });
  });

  group('keybindings and palette metadata', () {
    test('Ctrl+K chords resolve and label the new folding actions', () {
      final KeybindingResolver resolver = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
      );
      final ContextKeyService enabled = ContextKeyService(<String, Object?>{
        'editorTextFocus': true,
        'foldingEnabled': true,
      });
      EditorKeyChord chord(EditorKey key) =>
          EditorKeyChord(key, ctrl: true);
      String? resolve(EditorKey key) => resolver.resolveSequence(
        <EditorKeyChord>[chord(EditorKey.keyK), chord(key)],
        enabled,
      );

      expect(resolve(EditorKey.slash), 'editor.foldAllBlockComments');
      expect(resolve(EditorKey.comma), 'editor.createFoldingRangeFromSelection');
      expect(resolve(EditorKey.period), 'editor.removeManualFoldingRanges');

      expect(
        monacoCommandKeybindingLabel(
          'editor.foldAllBlockComments',
          os: MonacoOperatingSystem.linux,
        ),
        'Ctrl+K Ctrl+/',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.createFoldingRangeFromSelection',
          os: MonacoOperatingSystem.linux,
        ),
        'Ctrl+K Ctrl+,',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.removeManualFoldingRanges',
          os: MonacoOperatingSystem.linux,
        ),
        'Ctrl+K Ctrl+.',
      );

      // The folding precondition gates them (upstream CONTEXT_FOLDING_ENABLED).
      final ContextKeyService disabled = ContextKeyService(<String, Object?>{
        'editorTextFocus': true,
        'foldingEnabled': false,
      });
      expect(
        resolver.resolveSequence(
          <EditorKeyChord>[chord(EditorKey.keyK), chord(EditorKey.slash)],
          disabled,
        ),
        isNull,
      );
    });

    testWidgets('the palette lists the new folding actions', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness(tester);
      await harness.pump();

      final List<String> ids = <String>[
        'editor.foldAllBlockComments',
        'editor.foldAllMarkerRegions',
        'editor.unfoldAllMarkerRegions',
        'editor.foldAllExcept',
        'editor.unfoldAllExcept',
        'editor.toggleImportFold',
        'editor.createFoldingRangeFromSelection',
        'editor.removeManualFoldingRanges',
        for (int level = 1; level <= 7; level++) 'editor.foldLevel$level',
      ];
      final ContextKeyService context = ContextKeyService(<String, Object?>{
        'foldingEnabled': true,
      });
      final List<MonacoCommandMetadata> available =
          MonacoCommandCatalog.availableCommands(
            MonacoCommandCatalog.builtIn.descriptors,
            availableIds: ids.toSet(),
            context: context,
          );
      expect(
        available.map((MonacoCommandMetadata c) => c.id).toSet(),
        ids.toSet(),
      );
    });
  });
}
