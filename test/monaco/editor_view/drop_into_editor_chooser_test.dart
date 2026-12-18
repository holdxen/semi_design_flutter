// The post-edit selector (`postEditWidget.ts` / `showPasteAsPick`) driven
// through `DropIntoEditorController`: when several provider edits resolve the
// controller exposes a "Drop as…"/"Paste as…" request, picking another edit
// undoes the applied one and re-applies the choice, `editor.action.pasteAs`
// lists the edits before applying and honours a `PastePreference`, and
// `editor.changeDropType` / `editor.changePasteType` reopen the chooser.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

MonacoEditorController _controller(String text, {bool readOnly = false}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(readOnly: readOnly),
  );
  addTearDown(controller.dispose);
  return controller;
}

class _StaticDropProvider implements DocumentDropEditProvider {
  _StaticDropProvider({
    required this.id,
    required this.insertText,
    required this.kind,
    String? title,
  }) : title = title ?? insertText;

  @override
  final String? id;

  final String insertText;
  final HierarchicalKind kind;
  final String title;

  @override
  List<String>? get dropMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedDropEditKinds => <HierarchicalKind>[kind];

  @override
  Future<DocumentDropEditsSession?> provideDocumentDropEdits(
    Document model,
    Position position,
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) async {
    return DocumentDropEditsSession(<DocumentDropEdit>[
      DocumentDropEdit(insertText: insertText, title: title, kind: kind),
    ]);
  }
}

class _StaticPasteProvider implements DocumentPasteEditProvider {
  _StaticPasteProvider({
    required this.id,
    required this.insertText,
    required this.kind,
  });

  @override
  final String? id;

  final String insertText;
  final HierarchicalKind kind;

  @override
  List<String> get copyMimeTypes => const <String>[];

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedPasteEditKinds => <HierarchicalKind>[kind];

  @override
  Future<DocumentPasteEditsSession?> provideDocumentPasteEdits(
    Document model,
    List<Range> ranges,
    EditorDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
  ) async {
    return DocumentPasteEditsSession(<DocumentPasteEdit>[
      DocumentPasteEdit(insertText: insertText, title: insertText, kind: kind),
    ]);
  }
}

/// A controller with three drop providers and two paste providers, each
/// returning one distinct edit from a `text/plain` transfer.
DropIntoEditorController _multiProviderController() {
  final DropIntoEditorController drop = DropIntoEditorController(
    includeDefaultProviders: false,
  );
  addTearDown(drop.dispose);
  drop.registerDropProvider(
    _StaticDropProvider(
      id: 'one',
      insertText: 'ONE',
      kind: const HierarchicalKind('custom.one'),
      title: 'Insert One',
    ),
  );
  drop.registerDropProvider(
    _StaticDropProvider(
      id: 'two',
      insertText: 'TWO',
      kind: const HierarchicalKind('custom.two'),
      title: 'Insert Two',
    ),
  );
  drop.registerDropProvider(
    _StaticDropProvider(
      id: 'three',
      insertText: 'THREE',
      kind: const HierarchicalKind('custom.three'),
      title: 'Insert Three',
    ),
  );
  drop.registerPasteProvider(
    _StaticPasteProvider(
      id: 'paste-one',
      insertText: 'PASTE_ONE',
      kind: const HierarchicalKind('custom.pone'),
    ),
  );
  drop.registerPasteProvider(
    _StaticPasteProvider(
      id: 'paste-two',
      insertText: 'PASTE_TWO',
      kind: const HierarchicalKind('custom.ptwo'),
    ),
  );
  return drop;
}

void main() {
  group('drop selector', () {
    test(
      'several edits apply the active edit and open the "Drop as…" selector',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = _multiProviderController();

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isTrue);
        expect(result.selectorShown, isTrue);
        expect(controller.model.getValue(), 'aONEbc');
        final DropPasteSelectorRequest selector = drop.selector!;
        expect(selector.mode, DropPasteSelectorMode.drop);
        expect(selector.title, 'Drop as…');
        expect(selector.length, 3);
        expect(selector.activeEditIndex, 0);
        expect(selector.items[0].title, 'Insert One');
        expect(selector.items[0].description, 'custom.one');
        expect(selector.items[0].preview, 'ONE');
        expect(selector.items[1].title, 'Insert Two');
        expect(selector.items[2].description, 'custom.three');
      },
    );

    test(
      'a single provider edit applies directly without a selector',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        drop.registerDropProvider(
          _StaticDropProvider(
            id: 'only',
            insertText: 'ONLY',
            kind: const HierarchicalKind('custom.only'),
          ),
        );

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 1),
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isTrue);
        expect(result.selectorShown, isFalse);
        expect(drop.hasSelector, isFalse);
        expect(controller.model.getValue(), 'ONLYabc');
      },
    );

    test(
      'showDropSelector: never applies without opening the selector',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = _multiProviderController()
          ..showDropSelector = DropPasteSelectorTiming.never;
        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 1),
          dataTransfer: EditorDataTransfer.text('payload'),
        );
        expect(result.applied, isTrue);
        expect(result.selectorShown, isFalse);
        expect(drop.hasSelector, isFalse);
        expect(controller.model.getValue(), 'ONEabc');
      },
    );

    test(
      'picking another edit undoes the applied edit and re-applies the choice',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = _multiProviderController();
        await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('payload'),
        );
        expect(controller.model.getValue(), 'aONEbc');

        final bool applied = await drop.selectSelectorItem(2);

        expect(applied, isTrue);
        expect(controller.model.getValue(), 'aTHREEbc');
        expect(drop.selector, isNotNull);
        expect(drop.selector!.activeEditIndex, 2);
        expect(drop.selector!.mode, DropPasteSelectorMode.drop);
      },
    );

    test('picking the already-applied edit just closes the selector', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = _multiProviderController();
      await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      final bool picked = await drop.selectSelectorItem(0);
      expect(picked, isTrue);
      expect(controller.model.getValue(), 'aONEbc');
      expect(drop.hasSelector, isFalse);
    });

    test('dismissing keeps the applied edit and changeDropType reopens the chooser', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = _multiProviderController();
      await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      expect(drop.hasSelector, isTrue);
      expect(drop.clearWidgets(), isTrue);
      expect(drop.hasSelector, isFalse);
      expect(controller.model.getValue(), 'aONEbc');

      expect(drop.changeDropType(), isTrue);
      expect(drop.hasSelector, isTrue);
      expect(drop.selector!.mode, DropPasteSelectorMode.drop);
      expect(drop.selector!.activeEditIndex, 0);
    });

    test('changeDropType without a drop session reports false', () async {
      final DropIntoEditorController drop = _multiProviderController();
      expect(drop.changeDropType(), isFalse);
      expect(drop.hasSelector, isFalse);
    });

    test(
      'an out-of-range pick is ignored and leaves the selector open',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = _multiProviderController();
        await drop.dropAt(
          controller: controller,
          position: const Position(1, 1),
          dataTransfer: EditorDataTransfer.text('payload'),
        );
        expect(await drop.selectSelectorItem(5), isFalse);
        expect(controller.model.getValue(), 'ONEabc');
        expect(drop.hasSelector, isTrue);
      },
    );

    test('a stale document rejects the pick and closes the selector', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = _multiProviderController();
      await drop.dropAt(
        controller: controller,
        position: const Position(1, 1),
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      controller.model.setValue('changed');
      expect(await drop.selectSelectorItem(1), isFalse);
      expect(controller.model.getValue(), 'changed');
      expect(drop.hasSelector, isFalse);
    });

    test(
      'the long insert text is previewed truncated on its first line',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        drop.registerDropProvider(
          _StaticDropProvider(
            id: 'long',
            insertText: '${'x' * 100}\nsecond line',
            kind: const HierarchicalKind('custom.long'),
          ),
        );
        drop.registerDropProvider(
          _StaticDropProvider(
            id: 'other',
            insertText: 'OTHER',
            kind: const HierarchicalKind('custom.other'),
          ),
        );
        await drop.dropAt(
          controller: controller,
          position: const Position(1, 1),
          dataTransfer: EditorDataTransfer.text('payload'),
        );
        final String preview = drop.selector!.items[0].preview;
        expect(preview.length, 80);
        expect(preview.endsWith('…'), isTrue);
        expect(preview.contains('\n'), isFalse);
      },
    );

    test('a read-only controller never opens the selector', () async {
      final MonacoEditorController controller = _controller(
        'abc',
        readOnly: true,
      );
      final DropIntoEditorController drop = _multiProviderController();
      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 1),
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      expect(result.applied, isFalse);
      expect(result.reason, 'read-only');
      expect(drop.hasSelector, isFalse);
    });

    test(
      'selector listeners fire when the chooser opens, changes and closes',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = _multiProviderController();
        int opened = 0;
        final MonacoDisposable disposeListener = drop.addSelectorListener(
          () => opened++,
        );
        addTearDown(disposeListener);

        await drop.dropAt(
          controller: controller,
          position: const Position(1, 1),
          dataTransfer: EditorDataTransfer.text('payload'),
        );
        expect(opened, 1);

        await drop.selectSelectorItem(1);
        expect(opened, 2);

        drop.clearWidgets();
        expect(opened, 3);

        disposeListener();
        drop.changeDropType();
        expect(opened, 3);
      },
    );
  });

  group('paste selector', () {
    test(
      'pasteInto applies the active edit and opens the "Paste as…" selector',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = _multiProviderController();

        final DropOrPasteEditResult result = await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isTrue);
        expect(result.selectorShown, isTrue);
        expect(controller.model.getValue(), 'PASTE_ONEabc');
        final DropPasteSelectorRequest selector = drop.selector!;
        expect(selector.mode, DropPasteSelectorMode.paste);
        expect(selector.title, 'Paste as…');
        expect(selector.length, 2);
        expect(selector.items[0].preview, 'PASTE_ONE');
      },
    );

    test('a single paste edit applies directly without a selector', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerPasteProvider(
        _StaticPasteProvider(
          id: 'only',
          insertText: 'ONLY',
          kind: const HierarchicalKind('custom.only'),
        ),
      );
      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      expect(result.applied, isTrue);
      expect(result.selectorShown, isFalse);
      expect(drop.hasSelector, isFalse);
      expect(controller.model.getValue(), 'ONLYabc');
    });

    test(
      'odd selector rows are cancelled by Escape and changePasteType reopens',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = _multiProviderController();
        await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
        );
        expect(drop.changePasteType(), isTrue);
        expect(drop.hasSelector, isTrue);
        expect(drop.selector!.mode, DropPasteSelectorMode.paste);
        expect(drop.clearWidgets(), isTrue);
        expect(drop.hasSelector, isFalse);
        // The applied edit stays; only the chooser closes.
        expect(controller.model.getValue(), 'PASTE_ONEabc');
      },
    );
  });

  group('editor.action.pasteAs', () {
    test('without a preference it lists the edits before applying', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = _multiProviderController();

      final DropOrPasteEditResult result = await drop.pasteAs(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isFalse);
      expect(result.reason, 'selector');
      expect(result.selectorShown, isTrue);
      expect(result.edits.length, 2);
      expect(controller.model.getValue(), 'abc');
      expect(drop.selector!.mode, DropPasteSelectorMode.paste);
      expect(drop.selector!.activeEditIndex, 0);
    });

    test('picking an edit applies it and closes the picker', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = _multiProviderController();
      await drop.pasteAs(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      final bool applied = await drop.selectSelectorItem(1);
      expect(applied, isTrue);
      expect(controller.model.getValue(), 'PASTE_TWOabc');
      expect(drop.hasSelector, isFalse);
    });

    test(
      'dismissing applies nothing and changePasteType reopens the picker',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = _multiProviderController();
        await drop.pasteAs(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
        );
        expect(drop.clearWidgets(), isTrue);
        expect(controller.model.getValue(), 'abc');
        expect(drop.hasSelector, isFalse);

        expect(drop.changePasteType(), isTrue);
        expect(drop.hasSelector, isTrue);
        final bool applied = await drop.selectSelectorItem(0);
        expect(applied, isTrue);
        expect(controller.model.getValue(), 'PASTE_ONEabc');
      },
    );

    test('a single edit applies directly without listing', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerPasteProvider(
        _StaticPasteProvider(
          id: 'only',
          insertText: 'ONLY',
          kind: const HierarchicalKind('custom.only'),
        ),
      );
      final DropOrPasteEditResult result = await drop.pasteAs(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      expect(result.applied, isTrue);
      expect(result.selectorShown, isFalse);
      expect(controller.model.getValue(), 'ONLYabc');
    });

    test('a kind preference applies the matching edit directly', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = _multiProviderController();

      final DropOrPasteEditResult result = await drop.pasteAs(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
        preference: const PastePreference.only('custom.ptwo'),
      );

      expect(result.applied, isTrue);
      expect(result.selectorShown, isFalse);
      expect(result.edit!.insertText, 'PASTE_TWO');
      expect(controller.model.getValue(), 'PASTE_TWOabc');
    });

    test(
      'an unmatched preference reports no-edit without touching the document',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = _multiProviderController();

        final DropOrPasteEditResult result = await drop.pasteAs(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
          preference: const PastePreference.only('html'),
        );

        expect(result.applied, isFalse);
        expect(result.reason, 'no-edit');
        expect(result.selectorShown, isFalse);
        expect(controller.model.getValue(), 'abc');
      },
    );

    test('a provider preference selects the default text provider', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);
      final DropOrPasteEditResult result = await drop.pasteAs(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
        preference: const PastePreference.provider(
          DefaultTextPasteOrDropEditProvider.providerId,
        ),
      );
      expect(result.applied, isTrue);
      expect(result.selectorShown, isFalse);
      expect(controller.model.getValue(), 'payloadabc');
      expect(result.edit!.providerId, 'text');
    });
  });
}
