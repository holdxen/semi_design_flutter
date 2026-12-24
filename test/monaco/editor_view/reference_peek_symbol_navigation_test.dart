// Upstream-derived tests for the reference peek widget's F-25 residuals:
// the `Loading...` placeholder, `hasSymbols` context publication,
// `editor.stablePeek`, `LayoutData` storage contract and the cross-editor peek
// migration hand-off.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesController.ts`:
//       - `toggleWidget` (`:87-103`): closes the current widget, returns early
//         when the new range contains the old widget position, sets
//         `_referenceSearchVisible` synchronously, shows the widget with
//         `_widget.setTitle(nls.localize('labelLoading', "Loading..."))` and
//         `_widget.show(range)` before the model promise resolves;
//         `modelPromise.then` (`:155-196`): `setModel`, `setMetaTitle`,
//         `model.nearestReference(uri, pos)` → `setSelection`; a closed widget /
//         superseded request ignores the result (`model.dispose()`);
//       - `LayoutData` storage (`:98-100`, `:110-111`): read
//         `storageService.get('peekViewLayout', PROFILE, '{}')` through
//         `LayoutData.fromJSON`, store `JSON.stringify(widget.layoutData)` on
//         the widget's `onDidClose`;
//       - `onDidSelectReference` `case 'open'` (`:123-131`):
//         `if (event.source !== 'editor' ||
//         !configurationService.getValue('editor.stablePeek')) openReference(...)`;
//         and `closeReferenceSearch` keybindings carry
//         `!config.editor.stablePeek` (`:371`, `:380`);
//       - `_gotoReference`'s foreign-editor branch (`:268-286`): clone the
//         model, `closeWidget()`, focus the other editor and call
//         `other?.toggleWidget(range, createCancelablePromise(_ =>
//         Promise.resolve(model)), this._peekMode ?? false)`;
//   * `src/vs/editor/contrib/gotoSymbol/browser/symbolNavigation.ts:32`:
//         `ctxHasSymbols = new RawContextKey('hasSymbols', false, ...)`.
//   * `src/vs/editor/common/config/editorConfigurationSchema.ts:89-93`:
//         `editor.stablePeek` default false, "Keep peek editors open even when
//         double-clicking their content or when hitting `Escape`."
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/reference_peek_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/language/references_model.dart';
import 'package:semi_design_flutter/src/monaco/language/symbol_navigation.dart'
    show hasSymbolsContextKey, SymbolNavigationService;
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

const ReferencePeekGeometry _geometry = ReferencePeekGeometry(
  anchorRowTop: 100,
  anchorLineHeight: 18,
  viewportWidth: 400,
  viewportHeight: 300,
);

Future<void> _pump(
  WidgetTester tester,
  ReferencePeekController controller, {
  bool autofocus = false,
  bool hasSymbols = false,
  bool stablePeek = false,
  VoidCallback? onClose,
  ValueChanged<Map<String, Object?>>? onContextKeysChanged,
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
                theme: _theme,
                geometry: _geometry,
                autofocus: autofocus,
                hasSymbols: hasSymbols,
                stablePeek: stablePeek,
                onClose: onClose,
                onContextKeysChanged: onContextKeysChanged,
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

const ValueKey<String> _titleKey = ValueKey<String>(
  'monaco-reference-peek-title',
);
const ValueKey<String> _subtitleKey = ValueKey<String>(
  'monaco-reference-peek-subtitle',
);
const ValueKey<String> _metaKey = ValueKey<String>(
  'monaco-reference-peek-meta',
);
const ValueKey<String> _treeKey = ValueKey<String>(
  'monaco-reference-peek-tree',
);
const ValueKey<String> _loadingKey = ValueKey<String>(
  'monaco-reference-peek-loading',
);
const ValueKey<String> _messageKey = ValueKey<String>(
  'monaco-reference-peek-message',
);

void main() {
  group('Loading placeholder (ReferencesController.toggleWidget)', () {
    testWidgets('a loading controller renders the Loading... title and hides '
        'the tree, rows and No results message until complete', (
      WidgetTester tester,
    ) async {
      // `_widget.setTitle(nls.localize('labelLoading', "Loading..."))` +
      // `_widget.show(range)` run before `modelPromise.then`.
      final ReferencePeekController controller =
          ReferencePeekController.loading(anchor: Range(1, 1, 1, 1));
      addTearDown(controller.dispose);
      expect(controller.isLoading, isTrue);
      expect(controller.isOpen, isTrue);
      expect(controller.selected, isNull);
      expect(controller.model.isEmpty, isTrue);
      expect(controller.isEmpty, isTrue);
      expect(controller.metaTitle, '');
      expect(controller.rows, isEmpty);
      expect(controller.ariaMessage, referencePeekLoadingTitle);
      expect(referencePeekLoadingTitle, 'Loading...');

      await _pump(tester, controller);
      expect(tester.widget<Text>(find.byKey(_titleKey)).data, 'Loading...');
      expect(find.byKey(_loadingKey), findsOneWidget);
      // The tree/preview containers stay hidden until `setModel`.
      expect(find.byKey(_treeKey), findsNothing);
      expect(find.byKey(_messageKey), findsNothing);
      expect(find.byKey(_metaKey), findsNothing);
      expect(find.byKey(_subtitleKey), findsNothing);
    });

    testWidgets('complete applies the resolved model: meta title, nearest '
        'selection and tree appear; Loading... disappears', (
      WidgetTester tester,
    ) async {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///a.dart', 2, 1),
        _ref('file:///b.dart', 1, 1),
      ], 'Definitions');
      addTearDown(model.dispose);
      final ReferencePeekController controller =
          ReferencePeekController.loading(anchor: Range(1, 1, 1, 2));
      addTearDown(controller.dispose);
      await _pump(tester, controller);
      expect(_textOf(tester, 'monaco-reference-peek-title'), 'Loading...');

      // `toggleWidget`: `const selection = this._model.nearestReference(uri,
      // pos); return this._widget.setSelection(selection)`.
      final OneReference selected = model.nearestReference(
        'file:///a.dart',
        const Position(2, 1),
      )!;
      expect(selected.range.startLineNumber, 2);

      expect(controller.complete(model, selected: selected), isTrue);
      await tester.pump();
      expect(controller.isLoading, isFalse);
      expect(controller.model, same(model));
      expect(controller.selected, same(selected));
      expect(controller.metaTitle, 'Definitions (3)');
      expect(find.byKey(_loadingKey), findsNothing);
      expect(_textOf(tester, 'monaco-reference-peek-title'), 'a.dart');
      expect(_textOf(tester, 'monaco-reference-peek-subtitle'), '/');
      expect(_textOf(tester, 'monaco-reference-peek-meta'), 'Definitions (3)');
      expect(find.byKey(_treeKey), findsOneWidget);
      expect(find.byKey(_messageKey), findsNothing);
      // `setSelection` expands the selected reference's parent file node.
      expect(controller.isCollapsed(model.groups.first), isFalse);
      expect(find.text('Loading...'), findsNothing);
    });

    test('complete is ignored after close (pending request cancelled) or on a '
        'controller that was not loading', () {
      final ReferencesModel first = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///b.dart', 1, 1),
      ], 'Definitions');
      addTearDown(first.dispose);
      final ReferencesModel second = ReferencesModel(<ReferenceLocation>[
        _ref('file:///c.dart', 1, 1),
        _ref('file:///d.dart', 1, 1),
      ], 'Definitions');
      addTearDown(second.dispose);

      final ReferencePeekController loading = ReferencePeekController.loading(
        anchor: Range(1, 1, 1, 1),
      );
      addTearDown(loading.dispose);
      loading.close();
      // Upstream `requestId !== this._requestIdPool || !this._widget`:
      // `model.dispose()` and return without setting the model.
      expect(
        loading.complete(first, selected: first.references.first),
        isFalse,
      );
      expect(loading.isLoading, isTrue);
      expect(loading.isOpen, isFalse);
      expect(loading.model.isEmpty, isTrue);
      expect(loading.selected, isNull);
      expect(loading.metaTitle, '');

      final ReferencePeekController resolved = ReferencePeekController(
        model: first,
        selected: first.references.first,
      );
      addTearDown(resolved.dispose);
      expect(resolved.complete(second), isFalse);
      expect(resolved.model, same(first));
      expect(resolved.isLoading, isFalse);
      expect(resolved.selected, same(first.references.first));
    });

    testWidgets('a loading controller publishes referenceSearchVisible true '
        'synchronously (before the model arrives)', (
      WidgetTester tester,
    ) async {
      // `toggleWidget` sets `this._referenceSearchVisible.set(true)` before
      // awaiting the model promise.
      final ReferencePeekController controller =
          ReferencePeekController.loading(anchor: Range(1, 1, 1, 1));
      addTearDown(controller.dispose);
      final List<Map<String, Object?>> maps = <Map<String, Object?>>[];
      await _pump(
        tester,
        controller,
        autofocus: true,
        onContextKeysChanged: maps.add,
      );
      expect(maps, isNotEmpty);
      expect(maps.last, <String, Object?>{
        'referenceSearchVisible': true,
        'listFocus': true,
        'treeElementCanCollapse': false,
        'treeElementCanExpand': false,
        'hasSymbols': false,
      });
      // Context keys on the controller agree while loading.
      expect(controller.contextKeys(listFocus: false), <String, Object?>{
        'referenceSearchVisible': true,
        'listFocus': false,
        'treeElementCanCollapse': false,
        'treeElementCanExpand': false,
        'hasSymbols': false,
      });
    });
  });

  group('hasSymbols context publication', () {
    test(
      'referencePeekContextKeys carries the SymbolNavigationService key',
      () {
        // `ctxHasSymbols` is the only context key `SymbolNavigationService`
        // publishes (`symbolNavigation.ts:32`); there is no `symbolNavigation`
        // key upstream.
        expect(hasSymbolsContextKey, 'hasSymbols');
        final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
          _ref('file:///a.dart', 1, 1),
          _ref('file:///b.dart', 1, 1),
        ], 'Definitions');
        addTearDown(model.dispose);
        final SymbolNavigationService navigation = SymbolNavigationService(
          openReference: (OneReference reference) async {},
          keybindingLabel: (String commandId) => 'F12',
        );
        expect(navigation.hasSymbols, isFalse);
        navigation.put(model.references.first);
        expect(navigation.contextKeys, <String, Object?>{'hasSymbols': true});
        expect(
          referenceSymbolNavigationContextKeys(
            hasSymbols: navigation.hasSymbols,
          ),
          navigation.contextKeys,
        );

        final Map<String, Object?> visible = referencePeekContextKeys(
          visible: true,
          hasSymbols: navigation.hasSymbols,
        );
        expect(visible['hasSymbols'], isTrue);
        expect(visible['referenceSearchVisible'], isTrue);
        expect(visible.containsKey('symbolNavigation'), isFalse);
        // Default hasSymbols on the peek map is false.
        expect(referencePeekContextKeys(visible: true)['hasSymbols'], isFalse);
        expect(
          referencePeekContextKeys(visible: true, hasSymbols: true),
          <String, Object?>{
            'referenceSearchVisible': true,
            'listFocus': false,
            'treeElementCanCollapse': false,
            'treeElementCanExpand': false,
            'hasSymbols': true,
          },
        );

        final ReferencePeekController controller = ReferencePeekController(
          model: model,
          selected: model.references.first,
        );
        addTearDown(controller.dispose);
        expect(
          controller.contextKeys(
            listFocus: true,
            hasSymbols: true,
          )['hasSymbols'],
          isTrue,
        );
        expect(controller.contextKeys(listFocus: true)['hasSymbols'], isFalse);
      },
    );

    testWidgets('the widget publishes hasSymbols from its live input and '
        'republishes when it changes', (WidgetTester tester) async {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///b.dart', 1, 1),
      ], 'Definitions');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.first,
      );
      addTearDown(controller.dispose);
      final List<Map<String, Object?>> maps = <Map<String, Object?>>[];
      await _pump(
        tester,
        controller,
        autofocus: true,
        hasSymbols: true,
        onContextKeysChanged: maps.add,
      );
      expect(maps, isNotEmpty);
      expect(maps.last['hasSymbols'], isTrue);
      expect(maps.last['referenceSearchVisible'], isTrue);
      expect(maps.last['listFocus'], isTrue);

      // The host rebuilds with the service's new value.
      await _pump(
        tester,
        controller,
        autofocus: true,
        hasSymbols: false,
        onContextKeysChanged: maps.add,
      );
      await tester.pump();
      expect(maps.last['hasSymbols'], isFalse);
    });
  });

  group('stablePeek (editor.stablePeek)', () {
    test('referencePeekOpenClosesPeek follows the onDidSelectReference open '
        'branch', () {
      // `case 'open': if (event.source !== 'editor' ||
      // !configurationService.getValue('editor.stablePeek')) openReference(...)`.
      expect(referencePeekDefaultStablePeek, isFalse);
      // From the editor only a stable peek is kept open.
      expect(
        referencePeekOpenClosesPeek(
          source: ReferencePeekSelectionSource.editor,
          stablePeek: false,
        ),
        isTrue,
      );
      expect(
        referencePeekOpenClosesPeek(
          source: ReferencePeekSelectionSource.editor,
          stablePeek: true,
        ),
        isFalse,
      );
      // Tree and title 'open' events always close, stable peek or not.
      for (final ReferencePeekSelectionSource source
          in <ReferencePeekSelectionSource>[
            ReferencePeekSelectionSource.tree,
            ReferencePeekSelectionSource.title,
          ]) {
        expect(
          referencePeekOpenClosesPeek(source: source, stablePeek: false),
          isTrue,
        );
        expect(
          referencePeekOpenClosesPeek(source: source, stablePeek: true),
          isTrue,
        );
      }
    });

    testWidgets('stablePeek keeps Escape from closing the peek', (
      WidgetTester tester,
    ) async {
      // `closeReferenceSearch` is gated on `!config.editor.stablePeek`, so
      // Escape must not close a stable peek.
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
        stablePeek: true,
        onClose: () => closes++,
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(closes, 0);
      expect(controller.isOpen, isTrue);
    });

    testWidgets('with stablePeek off Escape still calls onClose', (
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
        stablePeek: false,
        onClose: () => closes++,
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(closes, 1);
    });
  });

  group('LayoutData persistence (peekViewLayout)', () {
    test('storage key and read/store helpers round-trip LayoutData', () {
      // `const storageKey = 'peekViewLayout';` (`referencesController.ts:98`).
      expect(referencePeekLayoutStorageKey, 'peekViewLayout');
      // Missing value is upstream's `'{}'` default → `fromJSON` defaults.
      expect(
        referencePeekLayoutDataFromStorage(null),
        ReferencePeekLayoutData(ratio: 0.7, heightInLines: 18),
      );
      expect(
        referencePeekLayoutDataFromStorage('{}'),
        ReferencePeekLayoutData(ratio: 0.7, heightInLines: 18),
      );
      // `LayoutData.fromJSON`: parsed values win, falsy ones fall back.
      expect(
        referencePeekLayoutDataFromStorage('{"ratio":0.42,"heightInLines":9}'),
        ReferencePeekLayoutData(ratio: 0.42, heightInLines: 9),
      );
      expect(
        referencePeekLayoutDataFromStorage('{"ratio":0,"heightInLines":0}'),
        ReferencePeekLayoutData(ratio: 0.7, heightInLines: 18),
      );
      expect(
        referencePeekLayoutDataFromStorage('not json'),
        ReferencePeekLayoutData(ratio: 0.7, heightInLines: 18),
      );
      // `JSON.stringify(this._widget.layoutData)` on close, read back on open.
      final ReferencePeekLayoutData stored = ReferencePeekLayoutData(
        ratio: 0.55,
        heightInLines: 12,
      );
      final String raw = referencePeekLayoutDataToStorage(stored);
      expect(raw, '{"ratio":0.55,"heightInLines":12}');
      expect(referencePeekLayoutDataFromStorage(raw), stored);
    });

    test('a loading controller keeps the persisted LayoutData through '
        'complete', () async {
      final ReferencePeekLayoutData layout = ReferencePeekLayoutData(
        ratio: 0.5,
        heightInLines: 11,
      );
      final ReferencePeekController controller =
          ReferencePeekController.loading(
            anchor: Range(1, 1, 1, 1),
            layoutData: layout,
          );
      addTearDown(controller.dispose);
      expect(controller.layoutData, same(layout));
      expect(controller.layoutData.ratio, 0.5);
      expect(controller.layoutData.heightInLines, 11);

      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///b.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      expect(
        controller.complete(model, selected: model.references.first),
        isTrue,
      );
      expect(controller.layoutData, same(layout));
      expect(controller.layoutData.ratio, 0.5);
      // The stored form is what `onDidClose` writes for the next open.
      expect(
        referencePeekLayoutDataFromStorage(
          referencePeekLayoutDataToStorage(controller.layoutData),
        ),
        layout,
      );
    });
  });

  group('cross-editor peek migration (_gotoReference foreign editor)', () {
    test('migrationTarget clones the model, keeps peekMode and anchors at the '
        'target range', () {
      // `const other = ReferencesController.get(openedEditor);
      // const model = this._model!.clone();
      // this.closeWidget(); openedEditor.focus();
      // other?.toggleWidget(range, createCancelablePromise(_ =>
      // Promise.resolve(model)), this._peekMode ?? false);`
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///a.dart', 2, 1),
        _ref('file:///b.dart', 1, 1),
      ], 'Definitions');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        anchor: Range(1, 1, 1, 1),
        selected: model.references.first,
        peekMode: true,
      );
      addTearDown(controller.dispose);

      // `Range.lift(ref.range).collapseToStart()`.
      final Range target = Range(2, 3, 2, 3);
      final ReferencePeekMigration migration = controller.migrationTarget(
        target,
      )!;
      expect(migration.peekMode, isTrue);
      expect(migration.anchor, target);
      // `model.clone()`: a fresh model with the same links.
      expect(migration.model, isNot(same(model)));
      expect(migration.model.title, 'Definitions');
      expect(migration.model.references.length, model.references.length);
      for (int i = 0; i < model.references.length; i++) {
        expect(migration.model.references[i], isNot(same(model.references[i])));
        expect(migration.model.references[i].uri, model.references[i].uri);
        expect(migration.model.references[i].range, model.references[i].range);
      }

      // The foreign editor's `toggleWidget`: a fresh, open, non-loading
      // controller over the clone with the same peekMode, target anchor and
      // its own nearest selection.
      final OneReference otherSelected = migration.model.nearestReference(
        'file:///b.dart',
        const Position(1, 1),
      )!;
      final ReferencePeekController other = migration.toController(
        layoutData: ReferencePeekLayoutData(ratio: 0.5, heightInLines: 10),
        selected: otherSelected,
      );
      addTearDown(other.dispose);
      expect(other.model, same(migration.model));
      expect(other.anchor, target);
      expect(other.peekMode, isTrue);
      expect(other.isOpen, isTrue);
      expect(other.isLoading, isFalse);
      expect(other.selected, same(otherSelected));
      expect(
        other.layoutData,
        ReferencePeekLayoutData(ratio: 0.5, heightInLines: 10),
      );

      // Disposing the clone does not touch the source model.
      migration.model.dispose();
      expect(model.references, isNotEmpty);
    });

    test('a non-peek controller migrates with peekMode false', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///b.dart', 1, 1),
      ], 'References');
      addTearDown(model.dispose);
      final ReferencePeekController controller = ReferencePeekController(
        model: model,
        selected: model.references.first,
      );
      addTearDown(controller.dispose);
      final ReferencePeekMigration migration = controller.migrationTarget(
        Range(1, 1, 1, 1),
      )!;
      expect(migration.peekMode, isFalse);
      addTearDown(() => migration.model.dispose());
      final ReferencePeekController other = migration.toController();
      addTearDown(other.dispose);
      expect(other.peekMode, isFalse);
      expect(other.anchor, Range(1, 1, 1, 1));
      expect(other.selected, isNull);
    });

    test('migrationTarget is null while the model is still loading', () async {
      final ReferencePeekController loading = ReferencePeekController.loading(
        anchor: Range(1, 1, 1, 1),
      );
      addTearDown(loading.dispose);
      // Nothing to clone before `modelPromise` resolves.
      expect(loading.migrationTarget(Range(2, 1, 2, 1)), isNull);

      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        _ref('file:///a.dart', 1, 1),
        _ref('file:///b.dart', 1, 1),
      ], 'Definitions');
      addTearDown(model.dispose);
      expect(loading.complete(model, selected: model.references.first), isTrue);
      final ReferencePeekMigration? migration = loading.migrationTarget(
        Range(2, 1, 2, 1),
      );
      expect(migration, isNotNull);
      addTearDown(() => migration!.model.dispose());
      expect(migration!.model.references.length, model.references.length);
      expect(migration.peekMode, isFalse);

      // Closed while loading: complete is ignored and there is nothing to
      // migrate.
      final ReferencePeekController closed = ReferencePeekController.loading(
        anchor: Range(1, 1, 1, 1),
      );
      addTearDown(closed.dispose);
      closed.close();
      expect(closed.complete(model, selected: model.references.first), isFalse);
      expect(closed.migrationTarget(Range(2, 1, 2, 1)), isNull);
    });
  });
}
