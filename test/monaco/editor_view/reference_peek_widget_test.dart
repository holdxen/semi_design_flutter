// Upstream-derived tests for the references peek view (MON-F-25).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesWidget.ts`
//       - `ReferenceWidget` head: `setTitle(basename(uri), dirname(uri))`,
//         `setMetaTitle("{0} ({1})", title, references.length)` (hidden when the
//         model is empty), `_revealReference`'s in-memory alternate title
//         "References";
//       - `_onNewModel`: empty model shows the `.messages` pane with
//         "No results"; a single group is passed to the tree as `groups[0]`;
//       - `LayoutData` defaults `ratio: 0.7`, `heightInLines: 18`;
//       - `_onTitleClick` fires kind `side` when Ctrl/Cmd/Alt is held, `open`
//         otherwise;
//       - `toggleWidget` returns early when the widget is already open and the
//         requested range contains the current position.
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesTree.ts`
//       - `Delegate.getHeight()` = 23;
//       - `FileReferencesTemplate.set`: label `basename`, description
//         `dirname` (relative), count badge with title format
//         "{0} references" / "{0} reference";
//       - `OneReferenceTemplate.set`: the `FilePreview.preview(range)` value
//         with the match highlighted, falling back to
//         `basename:startLineNumber + 1:startColumn + 1`;
//       - `AccessibilityProvider`: widget aria label "References",
//         element aria labels from `element.ariaMessage`;
//       - `DataSource.getChildren`: `ReferencesModel` → `groups`,
//         `FileReferences` → `children`.
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesController.ts`
//       - `ctxReferenceSearchVisible` is the `referenceSearchVisible` context
//         key, set in `toggleWidget` and reset in `closeWidget`;
//       - `goToNextOrPreviousReference` walks
//         `ReferencesModel.nextOrPreviousReference`;
//       - `_gotoReference` selects `Range.lift(range).collapseToStart()`.
//   * `src/vs/editor/contrib/gotoSymbol/browser/symbolNavigation.ts`
//       - `ctxHasSymbols` gates `editor.gotoNextSymbolFromResult` and its
//         `.cancel` companion.
//   * `src/vs/editor/contrib/peekView/browser/peekView.ts`
//       - `peekView*` theme ids and the `{0}` head/title structure;
//         `PeekViewWidget._doLayout` uses `ceil(lineHeight * 1.2)` for the head.
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/reference_peek_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/language/navigation.dart'
    show referenceSearchVisibleContextKey;
import 'package:semi_design_flutter/src/monaco/language/references_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

final SemiCodeTheme _theme = SemiCodeTheme.fromThemeColors(const <String, int>{
  'editor.background': 0xFF1E1E1E,
  'editor.foreground': 0xFFD4D4D4,
  'peekView.border': 0xFF59A4F9,
  'peekViewTitle.background': 0xFF252526,
  'peekViewTitleLabel.foreground': 0xFFFFFFFF,
  'peekViewTitleDescription.foreground': 0xB2CCCCCC,
  'peekViewResult.background': 0xFF252526,
  'peekViewResult.fileForeground': 0xFFFFFFFF,
  'peekViewResult.lineForeground': 0xFFBBBBBB,
  'peekViewResult.selectionBackground': 0x333399FF,
  'peekViewResult.selectionForeground': 0xFFFFFFFF,
  'peekViewResult.matchHighlightBackground': 0x4CEA5C00,
  'peekViewEditor.background': 0xFF001F33,
});

ReferenceLocation _ref(String uri, int line, int column, [int length = 3]) =>
    ReferenceLocation(
      uri: uri,
      range: Range(line, column, line, column + length),
    );

/// Attaches a preview for [uri] whose document text is [text].
void _attachPreview(FileReferences group, String text) {
  for (final OneReference child in group.children) {
    group.setPreview(child.uri, FilePreview(Document.create(text)));
  }
}

const ReferencePeekGeometry _geometry = ReferencePeekGeometry(
  anchorRowTop: 100,
  anchorLineHeight: 18,
  viewportWidth: 400,
  viewportHeight: 300,
);

Future<void> _pump(
  WidgetTester tester,
  ReferencePeekController controller, {
  SemiCodeTheme? theme,
  ReferencePeekGeometry? geometry = _geometry,
  bool autofocus = false,
  VoidCallback? onClose,
  void Function(OneReference reference)? onOpenReference,
  void Function(OneReference reference)? onRevealReference,
  void Function(OneReference reference)? onOpenReferenceToSide,
  void Function(OneReference reference)? onPreviewReference,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 400,
          height: 300,
          child: Stack(
            children: <Widget>[
              ReferencePeekWidget(
                controller: controller,
                theme: theme ?? _theme,
                geometry: geometry,
                autofocus: autofocus,
                onClose: onClose,
                onOpenReference: onOpenReference,
                onRevealReference: onRevealReference,
                onOpenReferenceToSide: onOpenReferenceToSide,
                onPreviewReference: onPreviewReference,
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey<String>(key))).data!;

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('upstream presentation helpers', () {
    test('count badge title is "{0} references" / "{0} reference"', () {
      // `FileReferencesTemplate.set` uses `localize('referencesCount', "{0}
      // references")` when `len > 1` and `referenceCount` otherwise.
      expect(referencePeekBadgeTitle(1), '1 reference');
      expect(referencePeekBadgeTitle(2), '2 references');
      expect(referencePeekBadgeTitle(7), '7 references');
    });

    test('meta title is "{title} ({count})" and empty for an empty model', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///a.dart', 2, 1),
        _ref('file:///b.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      expect(referencePeekMetaTitle(model), 'References (3)');

      final ReferencesModel empty = ReferencesModel(
        const <ReferenceLocation>[],
        'References',
      );
      addTearDown(empty.dispose);
      // `setMetaTitle('')` hides the meta heading.
      expect(referencePeekMetaTitle(empty), isEmpty);
    });

    test('fallback label is basename:startLineNumber+1:startColumn+1', () {
      // `OneReferenceTemplate.set` literally adds 1 to both (the ranges are
      // already 1-based), reproduced verbatim.
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///src/a.dart', 4, 6),
      ], 'References');
      addTearDown(model.dispose);
      expect(
        referencePeekFallbackLabel(model.references.single),
        'a.dart:5:7',
      );
    });

    test('reference label uses the preview value, falling back when '
        'unresolved or empty', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 5, 3),
      ], 'References');
      addTearDown(model.dispose);
      final OneReference reference = model.references.single;
      // Unresolved resource → fallback.
      expect(referencePeekReferenceLabel(reference), 'a.dart:2:6');

      _attachPreview(model.groups.single, 'let foo = bar;');
      // `FilePreview.preview` renders the reference in context.
      expect(referencePeekReferenceLabel(reference), 'let foo = bar;');
    });

    test('preview highlight marks the referenced text', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 5, 3),
      ], 'References');
      addTearDown(model.dispose);
      _attachPreview(model.groups.single, 'let foo = bar;');
      final ReferencePreview preview = referencePeekPreview(
        model.references.single,
      )!;
      expect(preview.value, 'let foo = bar;');
      expect(
        preview.value.substring(preview.highlightStart, preview.highlightEnd),
        'foo',
      );
    });

    test('headings are basename + dirname, with the in-memory alternate '
        'title', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///src/lib/a.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final OneReference reference = model.references.single;
      expect(referencePeekPrimaryHeading(reference), 'a.dart');
      expect(referencePeekSecondaryHeading(reference), '/src/lib');

      // `_revealReference` uses `peekView.alternateTitle` for in-memory uris.
      final ReferencesModel memory = ReferencesModel(<ReferenceLocation>[
        _ref('inmemory://model/1', 1, 1),
      ], 'References');
      addTearDown(memory.dispose);
      final OneReference inMemory = memory.references.single;
      expect(referencePeekPrimaryHeading(inMemory), 'References');
      expect(referencePeekSecondaryHeading(inMemory), isEmpty);
    });

    test('reveal position collapses the range to its start', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 3, 7, 5),
      ], 'References');
      addTearDown(model.dispose);
      final Position position = referencePeekRevealPosition(
        model.references.single,
      );
      expect(position.lineNumber, 3);
      expect(position.column, 7);
    });

    test('title click kind is "side" with a modifier and "open" without', () {
      // `_onTitleClick`: `e.ctrlKey || e.metaKey || e.altKey ? 'side' : 'open'`.
      expect(
        referencePeekTitleClickKind(ctrl: false, meta: false, alt: false),
        'open',
      );
      expect(
        referencePeekTitleClickKind(ctrl: true, meta: false, alt: false),
        'side',
      );
      expect(
        referencePeekTitleClickKind(ctrl: false, meta: true, alt: false),
        'side',
      );
      expect(
        referencePeekTitleClickKind(ctrl: false, meta: false, alt: true),
        'side',
      );
    });

    test('the peek acts as a toggle when reopened at a contained position', () {
      // `toggleWidget` closes and returns early when the widget's position is
      // contained in the requested range.
      expect(
        referencePeekTogglesClosed(
          currentAnchor: Range(2, 1, 2, 1),
          range: Range(1, 1, 3, 1),
        ),
        isTrue,
      );
      expect(
        referencePeekTogglesClosed(
          currentAnchor: Range(5, 1, 5, 1),
          range: Range(1, 1, 3, 1),
        ),
        isFalse,
      );
      expect(
        referencePeekTogglesClosed(
          currentAnchor: null,
          range: Range(1, 1, 3, 1),
        ),
        isFalse,
      );
    });

    test('layout defaults match LayoutData', () {
      // `LayoutData` defaults: `ratio: 0.7`, `heightInLines: 18`.
      expect(referencePeekDefaultRatio, 0.7);
      expect(referencePeekDefaultHeightInLines, 18);
      // `Delegate.getHeight()`.
      expect(referencePeekRowHeight, 23);
    });

    test('context key helpers publish the upstream key names', () {
      expect(referenceSearchVisibleContextKey, 'referenceSearchVisible');
      expect(referencePeekContextKeys(visible: true), <String, Object?>{
        'referenceSearchVisible': true,
        'listFocus': false,
        'treeElementCanCollapse': false,
        'treeElementCanExpand': false,
        'hasSymbols': false,
      });
      expect(referencePeekContextKeys(visible: false), <String, Object?>{
        'referenceSearchVisible': false,
        'listFocus': false,
        'treeElementCanCollapse': false,
        'treeElementCanExpand': false,
        'hasSymbols': false,
      });
      expect(referenceSymbolNavigationContextKeys(hasSymbols: true), <String, Object?>{
        'hasSymbols': true,
      });
    });

    test('overlay placement sits below the anchor line, capped by the '
        'viewport', () {
      final ReferencePeekPlacement placement = referencePeekPlacement(
        geometry: _geometry,
      );
      // Head height is `ceil(lineHeight * 1.2)` = 22.
      expect(placement.top, 118);
      expect(placement.left, 0);
      expect(placement.width, 400);
      // 18 rows + head would need 22 + 414 = 436px, but only 300 - 118 = 182
      // remain, so the height is clamped to the viewport.
      expect(placement.height, 182);

      // A taller viewport uses the requested 18 lines.
      final ReferencePeekPlacement roomy = referencePeekPlacement(
        geometry: const ReferencePeekGeometry(
          anchorRowTop: 0,
          anchorLineHeight: 18,
          viewportWidth: 400,
          viewportHeight: 600,
        ),
      );
      expect(roomy.height, 22 + 18 * 23);
    });
  });

  group('rows (DataSource.getChildren)', () {
    test('a single group renders its references at the root without a file '
        'node', () {
      // `_onNewModel` passes `groups.length === 1 ? groups[0] : model`.
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 2, 1),
        _ref('file:///a.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final List<ReferencePeekRow> rows = referencePeekRows(model);
      expect(rows, hasLength(2));
      expect(rows.every((ReferencePeekRow row) => !row.isFile), isTrue);
    });

    test('several groups render one file row plus its references', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///b.dart', 1, 1),
        _ref('file:///b.dart', 2, 1),
      ], 'References');
      addTearDown(model.dispose);
      // `DataSource.getChildren`: model -> groups (2), each FileReferences ->
      // children (1 + 2), so the flattened tree is 2 + 3 = 5 rows.
      final List<ReferencePeekRow> rows = referencePeekRows(model);
      expect(rows, hasLength(5));
      expect(rows[0].isFile, isTrue);
      expect(rows[0].group!.uri, 'file:///a.dart');
      expect(rows[1].isFile, isFalse);
      expect(rows[2].isFile, isTrue);
      expect(rows[2].group!.uri, 'file:///b.dart');
      expect(rows[3].isFile, isFalse);
      expect(rows[4].isFile, isFalse);
    });

    test('collapsed groups hide their children', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///b.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final List<ReferencePeekRow> rows = referencePeekRows(
        model,
        collapsedGroups: <String>{'file:///a.dart'},
      );
      expect(rows, hasLength(3));
      expect(rows[0].isFile, isTrue);
      // The collapsed group's child is gone; the second group follows.
      expect(rows[1].isFile, isTrue);
      expect(rows[1].group!.uri, 'file:///b.dart');
    });

    test('an empty model has no rows', () {
      final ReferencesModel model = ReferencesModel(
        const <ReferenceLocation>[],
        'References',
      );
      addTearDown(model.dispose);
      expect(referencePeekRows(model), isEmpty);
    });
  });

  group('controller (ReferencesController semantics)', () {
    test('nextOrPrevious walks ReferencesModel.nextOrPreviousReference', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///a.dart', 2, 1),
        _ref('file:///b.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.first,
      );
      addTearDown(controller.dispose);

      expect(controller.nextOrPrevious(next: true)!.range.startLineNumber, 2);
      expect(controller.nextOrPrevious(next: true)!.uri, 'file:///b.dart');
      expect(controller.nextOrPrevious(next: true)!.uri, 'file:///a.dart');
      expect(controller.nextOrPrevious(next: false)!.uri, 'file:///b.dart');
    });

    test('nextOrPrevious without a selection starts at firstReference', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///b.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      final OneReference? next = controller.nextOrPrevious(next: true);
      expect(next, isNotNull);
      expect(controller.selected, same(next));
    });

    test('close() resets the open state and notifies', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      int notifications = 0;
      controller.addListener(() => notifications++);
      expect(controller.isOpen, isTrue);
      controller.close();
      expect(controller.isOpen, isFalse);
      expect(notifications, 1);
      // A second close is a no-op (`closeWidget` is idempotent).
      controller.close();
      expect(notifications, 1);
    });

    test('toggleGroup collapses and expands a file node', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///b.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      final FileReferences group = model.groups.first;
      expect(controller.isCollapsed(group), isFalse);
      controller.toggleGroup(group);
      expect(controller.isCollapsed(group), isTrue);
      expect(controller.rows, hasLength(3));
      controller.toggleGroup(group);
      expect(controller.isCollapsed(group), isFalse);
      expect(controller.rows, hasLength(4));
    });

    test('a single-file model has no collapsible file node', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      controller.toggleGroup(model.groups.single);
      expect(controller.rows, hasLength(1));
    });

    test('nearestFor mirrors model.nearestReference', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///b.dart', 9, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      expect(
        controller.nearestFor('file:///b.dart', const Position(9, 2))!.uri,
        'file:///b.dart',
      );
    });
  });

  group('widget rendering', () {
    testWidgets('renders the head, meta title and reference rows', (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 5, 3),
        _ref('file:///a.dart', 2, 5, 3),
      ], 'References');
      addTearDown(model.dispose);
      _attachPreview(model.groups.single, 'let foo = bar;');
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.first,
      );
      addTearDown(controller.dispose);
      await _pump(tester, controller);

      expect(
        find.byKey(const ValueKey<String>('monaco-reference-peek')),
        findsOneWidget,
      );
      // Head: `setTitle(basename, dirname)` + `setMetaTitle`.
      expect(
        _textOf(tester, 'monaco-reference-peek-title'),
        'a.dart',
      );
      expect(_textOf(tester, 'monaco-reference-peek-meta'), 'References (2)');
      // Single group → no file node, both references rendered.
      expect(
        find.byKey(
          ValueKey<String>('monaco-reference-peek-file-file:///a.dart'),
        ),
        findsNothing,
      );
      expect(
        find.byKey(
          ValueKey<String>(
            'monaco-reference-peek-ref-${model.references.first.id}',
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('renders file rows with basename, dirname and count badge', (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///src/lib/a.dart', 1, 1),
        _ref('file:///src/lib/a.dart', 2, 1),
        _ref('file:///src/lib/b.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      await _pump(tester, controller);

      expect(
        find.byKey(
          ValueKey<String>(
            'monaco-reference-peek-file-file:///src/lib/a.dart',
          ),
        ),
        findsOneWidget,
      );
      expect(
        _textOf(tester, 'monaco-reference-peek-count-file:///src/lib/a.dart'),
        '2',
      );
      expect(
        _textOf(tester, 'monaco-reference-peek-count-file:///src/lib/b.dart'),
        '1',
      );
    });

    testWidgets('an empty model shows the "No results" message pane', (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = ReferencesModel(
        const <ReferenceLocation>[],
        'References',
      );
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      await _pump(tester, controller);

      expect(
        _textOf(tester, 'monaco-reference-peek-message'),
        'No results',
      );
      // `setMetaTitle('')` hides the meta heading.
      expect(
        find.byKey(const ValueKey<String>('monaco-reference-peek-meta')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('monaco-reference-peek-tree')),
        findsNothing,
      );
    });

    testWidgets('tapping a file row collapses and expands it', (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///b.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      await _pump(tester, controller);

      final Finder aGroup = find.byKey(
        ValueKey<String>('monaco-reference-peek-file-file:///a.dart'),
      );
      final String firstRefId = model.groups.first.children.first.id;
      expect(
        find.byKey(
          ValueKey<String>('monaco-reference-peek-ref-$firstRefId'),
        ),
        findsOneWidget,
      );
      await tester.tap(aGroup);
      await tester.pump();
      expect(
        find.byKey(
          ValueKey<String>('monaco-reference-peek-ref-$firstRefId'),
        ),
        findsNothing,
      );
      await tester.tap(aGroup);
      await tester.pump();
      expect(
        find.byKey(
          ValueKey<String>('monaco-reference-peek-ref-$firstRefId'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('tapping a reference selects it and reports the preview', (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///b.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final OneReference second = model.groups[1].children.single;
      OneReference? previewed;
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.groups[0].children.single,
      );
      addTearDown(controller.dispose);
      await _pump(
        tester,
        controller,
        onPreviewReference: (OneReference reference) => previewed = reference,
      );

      await tester.tap(
        find.byKey(
          ValueKey<String>('monaco-reference-peek-ref-${second.id}'),
        ),
      );
      // The row also handles double taps (`onDoubleTap` → open), so the single
      // tap is only delivered after `kDoubleTapTimeout`.
      await tester.pump(const Duration(milliseconds: 400));
      expect(previewed, same(second));
      expect(controller.selected, same(second));
    });

    testWidgets('Escape calls onClose (closeReferenceSearch)', (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      int closes = 0;
      await _pump(
        tester,
        controller,
        autofocus: true,
        onClose: () => closes++,
      );
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(closes, 1);
    });

    testWidgets('F4 / Shift+F4 walk the references', (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///a.dart', 2, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.first,
      );
      addTearDown(controller.dispose);
      await _pump(tester, controller, autofocus: true);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.f4);
      await tester.pump();
      expect(controller.selected!.range.startLineNumber, 2);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f4);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(controller.selected!.range.startLineNumber, 1);
    });

    testWidgets('Enter opens the selected reference (revealReference)', (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.single,
      );
      addTearDown(controller.dispose);
      OneReference? opened;
      await _pump(
        tester,
        controller,
        autofocus: true,
        onOpenReference: (OneReference reference) => opened = reference,
      );
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(opened, same(model.references.single));
    });

    testWidgets('Enter prefers onRevealReference over onOpenReference', (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///a.dart', 2, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.last,
      );
      addTearDown(controller.dispose);
      OneReference? revealed;
      OneReference? opened;
      await _pump(
        tester,
        controller,
        autofocus: true,
        onRevealReference: (OneReference reference) => revealed = reference,
        onOpenReference: (OneReference reference) => opened = reference,
      );
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      // `ReferenceWidget.revealReference` acts on the focused OneReference.
      expect(revealed, same(model.references.last));
      expect(opened, isNull);
    });

    testWidgets('Ctrl+Enter calls onOpenReferenceToSide with the focused '
        'reference', (WidgetTester tester) async {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///a.dart', 2, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.last,
      );
      addTearDown(controller.dispose);
      OneReference? toSide;
      OneReference? revealed;
      OneReference? opened;
      await _pump(
        tester,
        controller,
        autofocus: true,
        onOpenReferenceToSide: (OneReference reference) => toSide = reference,
        onRevealReference: (OneReference reference) => revealed = reference,
        onOpenReference: (OneReference reference) => opened = reference,
      );
      await tester.pump();

      // `openReferenceToSide` (`CtrlCmd+Enter`; mac `WinCtrl+Enter` = Ctrl+Enter).
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(toSide, same(model.references.last));
      expect(revealed, isNull);
      expect(opened, isNull);
    });

    testWidgets('Ctrl+Enter falls back to the Enter behavior when no side '
        'callback is supplied', (WidgetTester tester) async {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.single,
      );
      addTearDown(controller.dispose);
      OneReference? revealed;
      await _pump(
        tester,
        controller,
        autofocus: true,
        onRevealReference: (OneReference reference) => revealed = reference,
      );
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(revealed, same(model.references.single));
    });

    testWidgets('mac Cmd+DownArrow is the secondary revealReference chord', (
      WidgetTester tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///a.dart', 2, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.last,
      );
      addTearDown(controller.dispose);
      OneReference? revealed;
      await _pump(
        tester,
        controller,
        autofocus: true,
        onRevealReference: (OneReference reference) => revealed = reference,
      );
      await tester.pump();

      // `mac: { secondary: [KeyMod.CtrlCmd | KeyCode.DownArrow] }`.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(revealed, same(model.references.last));
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Cmd+DownArrow outside mac still walks the tree', (
      WidgetTester tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///a.dart', 2, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.first,
      );
      addTearDown(controller.dispose);
      OneReference? revealed;
      await _pump(
        tester,
        controller,
        autofocus: true,
        onRevealReference: (OneReference reference) => revealed = reference,
      );
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(revealed, isNull);
      expect(controller.selected!.range.startLineNumber, 2);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('the close button calls onClose', (WidgetTester tester) async {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      int closes = 0;
      await _pump(tester, controller, onClose: () => closes++);

      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-reference-peek-close')),
      );
      await tester.pump();
      expect(closes, 1);
    });

    testWidgets('a null geometry renders inline instead of positioned', (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
      );
      addTearDown(controller.dispose);
      await _pump(tester, controller, geometry: null);

      expect(
        find.byKey(
          const ValueKey<String>('monaco-reference-peek-positioned'),
        ),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('monaco-reference-peek')),
        findsOneWidget,
      );
    });

    testWidgets('the overlay reports the upstream aria labels', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///src/a.dart', 1, 5, 3),
      ], 'References');
      addTearDown(model.dispose);
      _attachPreview(model.groups.single, 'let foo = bar;');
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.single,
      );
      addTearDown(controller.dispose);
      await _pump(tester, controller);

      // `ReferencesModel.ariaMessage` ("Found 1 symbol in <path>") is the
      // widget-level live-region label; the tree keeps
      // `AccessibilityProvider.getWidgetAriaLabel()`'s "References".
      expect(
        controller.ariaMessage,
        'Found 1 symbol in ${model.groups.single.uri.replaceFirst('file://', '')}',
      );
      expect(
        find.bySemanticsLabel(referencePeekTreeAriaLabel),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(model.references.single.ariaMessage),
        findsOneWidget,
      );
      handle.dispose();
    });
  });
}
