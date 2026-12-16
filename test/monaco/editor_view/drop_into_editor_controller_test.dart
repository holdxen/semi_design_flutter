// Drop/paste application through `DropIntoEditorController` on a real
// `MonacoEditorController`: position, selection / multi-cursor replacement,
// read-only, cancellation, provider selection and paste-as.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

MonacoEditorController _controller(String text, {bool readOnly = false}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(readOnly: readOnly),
  );
  addTearDown(controller.dispose);
  return controller;
}

class _AsyncDropProvider implements DocumentDropEditProvider {
  _AsyncDropProvider({this.insertText = 'ASYNC'}) : gate = Completer<void>();

  @override
  String? get id => 'async';

  final String insertText;
  final HierarchicalKind kind = const HierarchicalKind('custom.async');
  final Completer<void> gate;

  int calls = 0;
  int disposed = 0;
  CancellationToken? seenToken;

  @override
  List<String>? get dropMimeTypes => null;

  @override
  List<HierarchicalKind> get providedDropEditKinds => <HierarchicalKind>[kind];

  @override
  Future<DocumentDropEditsSession?> provideDocumentDropEdits(
    Document model,
    Position position,
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) async {
    calls++;
    seenToken = token;
    await gate.future;
    return DocumentDropEditsSession(<DocumentDropEdit>[
      DocumentDropEdit(insertText: insertText, title: 'Async', kind: kind),
    ], onDispose: () => disposed++);
  }
}

class _AsyncPasteProvider implements DocumentPasteEditProvider {
  _AsyncPasteProvider() : gate = Completer<void>();

  @override
  String? get id => 'async-paste';

  final Completer<void> gate;

  int calls = 0;
  int disposed = 0;
  CancellationToken? seenToken;

  @override
  List<String> get copyMimeTypes => const <String>[];

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedPasteEditKinds => const <HierarchicalKind>[
    HierarchicalKind('custom.asyncPaste'),
  ];

  @override
  Future<DocumentPasteEditsSession?> provideDocumentPasteEdits(
    Document model,
    List<Range> ranges,
    EditorDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
  ) async {
    calls++;
    seenToken = token;
    await gate.future;
    return DocumentPasteEditsSession(<DocumentPasteEdit>[
      const DocumentPasteEdit(
        insertText: 'PASTED',
        title: 'Async Paste',
        kind: HierarchicalKind('custom.asyncPaste'),
      ),
    ], onDispose: () => disposed++);
  }
}

class _StaticDropProvider implements DocumentDropEditProvider {
  _StaticDropProvider({
    required this.id,
    required this.insertText,
    required this.kind,
  });

  @override
  final String? id;

  final String insertText;
  final HierarchicalKind kind;

  @override
  List<String>? get dropMimeTypes => null;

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
      DocumentDropEdit(insertText: insertText, title: insertText, kind: kind),
    ]);
  }
}

class _StaticPasteProvider implements DocumentPasteEditProvider {
  _StaticPasteProvider({
    required this.id,
    required this.insertText,
    required this.kind,
    this.yieldTo = const <DropYieldTo>[],
  });

  @override
  final String? id;

  final String insertText;
  final HierarchicalKind kind;
  final List<DropYieldTo> yieldTo;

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
      DocumentPasteEdit(
        insertText: insertText,
        title: insertText,
        kind: kind,
        yieldTo: yieldTo,
      ),
    ]);
  }
}

List<Map<String, Object?>> _selectionSummary(MonacoEditorController c) =>
    <Map<String, Object?>>[
      for (final Selection s in c.selections)
        <String, Object?>{
          'start': '${s.startLineNumber}:${s.startColumn}',
          'end': '${s.endLineNumber}:${s.endColumn}',
        },
    ];

void main() {
  group('dropAt', () {
    test(
      'inserts plain text at the drop position and moves the caret after it',
      () async {
        final MonacoEditorController controller = _controller('abc\ndef');
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('X'),
        );

        expect(result.applied, isTrue);
        expect(result.cancelled, isFalse);
        expect(result.reason, isNull);
        expect(result.edit?.title, 'Insert Plain Text');
        expect(result.edit?.providerId, 'text');
        expect(result.ranges, <Range>[Range(1, 2, 1, 2)]);
        expect(controller.value, 'aXbc\ndef');
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 3)),
        );
      },
    );

    test('a file URI drops its absolute path', () async {
      final MonacoEditorController controller = _controller('const x = ;');
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 11),
        dataTransfer: EditorDataTransfer.uriList(<String>[
          'file:///Users/me/lib/main.dart',
        ]),
      );

      expect(result.applied, isTrue);
      expect(controller.value, 'const x = /Users/me/lib/main.dart;');
      expect(result.edit?.title, 'Insert Path');
      expect(
        controller.primarySelection,
        Selection.collapsed(
          const Position(1, 11 + '/Users/me/lib/main.dart'.length),
        ),
      );
    });

    test('http URI drops its original URL text', () async {
      final MonacoEditorController controller = _controller('');
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);

      await drop.dropAt(
        controller: controller,
        position: const Position(1, 1),
        dataTransfer: EditorDataTransfer.uriList(<String>[
          'https://example.com/docs',
        ]),
      );

      expect(controller.value, 'https://example.com/docs');
    });

    test(
      'dropping on a selection replaces it (drop point inside the selection)',
      () async {
        final MonacoEditorController controller = _controller('abcdef');
        controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 3),
          dataTransfer: EditorDataTransfer.text('Z'),
        );

        expect(result.applied, isTrue);
        expect(result.ranges, <Range>[Range(1, 2, 1, 5)]);
        expect(controller.value, 'aZef');
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 3)),
        );
      },
    );

    test(
      'a drop outside the selection inserts at the drop point only',
      () async {
        final MonacoEditorController controller = _controller('abc\ndef');
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
          Selection.collapsed(const Position(2, 3)),
        ]);
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 3),
          dataTransfer: EditorDataTransfer.text('X'),
        );

        expect(result.applied, isTrue);
        expect(result.ranges, <Range>[Range(1, 3, 1, 3)]);
        expect(controller.value, 'abXc\ndef');
        expect(controller.selections, hasLength(1));
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 4)),
        );
      },
    );

    test(
      'dropping on a multi-cursor position inserts at every cursor',
      () async {
        final MonacoEditorController controller = _controller('abc\ndef');
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
          Selection.collapsed(const Position(2, 2)),
        ]);
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('X'),
        );

        expect(result.applied, isTrue);
        expect(controller.value, 'aXbc\ndXef');
        expect(_selectionSummary(controller), <Map<String, Object?>>[
          <String, Object?>{'start': '1:3', 'end': '1:3'},
          <String, Object?>{'start': '2:3', 'end': '2:3'},
        ]);
      },
    );

    test(
      'dropping on a multi-cursor selection replaces every selection',
      () async {
        final MonacoEditorController controller = _controller('abcdef\nghijkl');
        controller.setSelections(<Selection>[
          Selection(1, 1, 1, 3),
          Selection(2, 2, 2, 5),
        ]);
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('X'),
        );

        expect(result.applied, isTrue);
        expect(controller.value, 'Xcdef\ngXkl');
        expect(_selectionSummary(controller), <Map<String, Object?>>[
          <String, Object?>{'start': '1:2', 'end': '1:2'},
          <String, Object?>{'start': '2:3', 'end': '2:3'},
        ]);
      },
    );

    test(
      'dropping inside the second of several selections replaces all of them',
      () async {
        final MonacoEditorController controller = _controller('abcdef\nghijkl');
        controller.setSelections(<Selection>[
          Selection(1, 1, 1, 3),
          Selection(2, 2, 2, 5),
        ]);
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        await drop.dropAt(
          controller: controller,
          position: const Position(2, 3),
          dataTransfer: EditorDataTransfer.text('X'),
        );

        expect(controller.value, 'Xcdef\ngXkl');
        expect(controller.selections, hasLength(2));
      },
    );

    test(
      'explicit targetRanges replace those ranges regardless of the drop point',
      () async {
        final MonacoEditorController controller = _controller('abcdef');
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 6),
          dataTransfer: EditorDataTransfer.text('X'),
          targetRanges: <Range>[Range(1, 2, 1, 4)],
        );

        expect(result.applied, isTrue);
        expect(result.ranges, <Range>[Range(1, 2, 1, 4)]);
        expect(controller.value, 'aXdef');
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 3)),
        );
      },
    );

    test('dropPoint strategy never replaces a selection', () async {
      final MonacoEditorController controller = _controller('abcdef');
      controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);
      final DropIntoEditorController drop = DropIntoEditorController(
        targetStrategy: DropTargetStrategy.dropPoint,
      );
      addTearDown(drop.dispose);

      await drop.dropAt(
        controller: controller,
        position: const Position(1, 3),
        dataTransfer: EditorDataTransfer.text('Z'),
      );

      expect(controller.value, 'abZcdef');
    });

    test('selections strategy replaces every selection even when dropping elsewhere', () async {
      final MonacoEditorController controller = _controller('abcdef\nghijkl');
      controller.setSelections(<Selection>[
        Selection(1, 1, 1, 2),
        Selection(2, 1, 2, 2),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        targetStrategy: DropTargetStrategy.selections,
      );
      addTearDown(drop.dispose);

      await drop.dropAt(
        controller: controller,
        position: const Position(1, 6),
        dataTransfer: EditorDataTransfer.text('X'),
      );

      expect(controller.value, 'Xbcdef\nXhijkl');
    });

    test(
      'a newline in the payload is normalised to the document EOL',
      () async {
        final MonacoEditorController controller = _controller('a\r\nb');
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);
        final String eol = controller.model.getEOL();

        await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('X\nY'),
        );

        expect(controller.value, 'aX${eol}Y${eol}b');
      },
    );

    test(
      'read-only controller does not change text, selection or the status',
      () async {
        final MonacoEditorController controller = _controller(
          'abc',
          readOnly: true,
        );
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('X'),
        );

        expect(result.applied, isFalse);
        expect(result.reason, 'read-only');
        expect(controller.value, 'abc');
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 1)),
        );
      },
    );

    test('disabled controller does nothing', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        enabled: false,
      );
      addTearDown(drop.dispose);

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('X'),
      );

      expect(result.applied, isFalse);
      expect(result.reason, 'disabled');
      expect(controller.value, 'abc');
    });

    test(
      'no matching provider leaves the text alone and reports no-edit',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('X'),
        );

        expect(result.applied, isFalse);
        expect(result.reason, 'no-edit');
        expect(controller.value, 'abc');
        // Upstream setPosition(position) runs when the drop event fires.
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 2)),
        );
      },
    );

    test('empty insert text is a no-op (upstream skips range edits)', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text(''),
      );

      expect(result.applied, isFalse);
      expect(result.reason, 'empty-edit');
      expect(controller.value, 'abc');
    });

    test('editIndex forces a lower-priority edit; default applies the highest-priority one', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(
          id: 'high',
          insertText: 'HIGH',
          kind: const HierarchicalKind('custom.high'),
        ),
        priority: 10,
      );

      final DropOrPasteEditResult high = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('plain'),
      );
      expect(high.applied, isTrue);
      expect(high.edit?.providerId, 'high');
      expect(high.edits, hasLength(2));
      expect(controller.value, 'aHIGHbc');

      controller.value = 'abc';
      final DropOrPasteEditResult forced = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('plain'),
        editIndex: 1,
      );
      expect(forced.applied, isTrue);
      expect(forced.edit?.providerId, 'text');
      expect(forced.activeEditIndex, 1);
      expect(controller.value, 'aplainbc');
    });

    test(
      'invalid editIndex reports invalid-edit-index and changes nothing',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('X'),
          editIndex: 7,
        );

        expect(result.applied, isFalse);
        expect(result.reason, 'invalid-edit-index');
        expect(controller.value, 'abc');
      },
    );

    test('a drop is one undo step', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);

      await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('X'),
      );
      expect(controller.value, 'aXbc');
      controller.undo();
      expect(controller.value, 'abc');
      controller.redo();
      expect(controller.value, 'aXbc');
    });

    test('cancelling while providers resolve discards the edit', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      final _AsyncDropProvider asyncProvider = _AsyncDropProvider();
      drop.registerDropProvider(asyncProvider);

      final Future<DropOrPasteEditResult> pending = drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('X'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(asyncProvider.calls, 1);
      expect(drop.isBusy, isTrue);

      drop.cancelPending();
      expect(drop.isBusy, isFalse);
      asyncProvider.gate.complete();
      final DropOrPasteEditResult result = await pending;

      expect(result.applied, isFalse);
      expect(result.cancelled, isTrue);
      expect(result.reason, 'cancelled');
      expect(controller.value, 'abc');
      expect(asyncProvider.seenToken?.isCancelled, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(
        asyncProvider.disposed,
        1,
        reason: 'late session must be disposed',
      );
      expect(drop.isBusy, isFalse);
    });

    test(
      'changing the document while providers resolve cancels the drop',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        final _AsyncDropProvider asyncProvider = _AsyncDropProvider();
        drop.registerDropProvider(asyncProvider);

        final Future<DropOrPasteEditResult> pending = drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('X'),
        );
        await Future<void>.delayed(Duration.zero);
        controller.value = 'changed';
        asyncProvider.gate.complete();
        final DropOrPasteEditResult result = await pending;

        expect(result.applied, isFalse);
        expect(result.cancelled, isTrue);
        expect(result.reason, 'cancelled');
        expect(controller.value, 'changed');
        expect(asyncProvider.seenToken?.isCancelled, isTrue);
      },
    );

    test(
      'moving the selection while providers resolve cancels the drop',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        final _AsyncDropProvider asyncProvider = _AsyncDropProvider();
        drop.registerDropProvider(asyncProvider);

        final Future<DropOrPasteEditResult> pending = drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('X'),
        );
        await Future<void>.delayed(Duration.zero);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 3)),
        ]);
        asyncProvider.gate.complete();
        final DropOrPasteEditResult result = await pending;

        expect(result.applied, isFalse);
        expect(result.cancelled, isTrue);
        expect(controller.value, 'abc');
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 3)),
        );
      },
    );

    test('starting a new drop cancels the previous in-flight one', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      final _AsyncDropProvider first = _AsyncDropProvider(insertText: 'FIRST');
      drop.registerDropProvider(first);

      final Future<DropOrPasteEditResult> firstPending = drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('X'),
      );
      await Future<void>.delayed(Duration.zero);
      // Second drop uses the same async provider; its own gate is already
      // completed so only the first is left pending.
      first.gate.complete();
      drop.registerDropProvider(
        _StaticDropProvider(
          id: 'instant',
          insertText: 'SECOND',
          kind: const HierarchicalKind('custom.second'),
        ),
        priority: 10,
      );
      final DropOrPasteEditResult second = await drop.dropAt(
        controller: controller,
        position: const Position(1, 3),
        dataTransfer: EditorDataTransfer.text('X'),
      );
      final DropOrPasteEditResult firstResult = await firstPending;

      expect(second.applied, isTrue);
      expect(second.edit?.insertText, 'SECOND');
      expect(firstResult.applied, isFalse);
      expect(firstResult.cancelled, isTrue);
    });

    test('exceptions from one provider still let another apply', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);
      drop.registerDropProvider(_FailingDropProvider(), priority: 10);

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('X'),
      );

      expect(result.applied, isTrue);
      expect(controller.value, 'aXbc');
      expect(result.errors, hasLength(1));
    });

    test('disposed controller rejects operations', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController();
      drop.dispose();

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('X'),
      );
      expect(result.applied, isFalse);
      expect(result.reason, 'disposed');
      expect(controller.value, 'abc');
    });
  });

  group('pasteInto', () {
    test('inserts text at every cursor', () async {
      final MonacoEditorController controller = _controller('abc\ndef');
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
        Selection.collapsed(const Position(2, 2)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('P'),
      );

      expect(result.applied, isTrue);
      expect(result.edit?.title, 'Insert Plain Text');
      expect(controller.value, 'aPbc\ndPef');
      expect(_selectionSummary(controller), <Map<String, Object?>>[
        <String, Object?>{'start': '1:3', 'end': '1:3'},
        <String, Object?>{'start': '2:3', 'end': '2:3'},
      ]);
    });

    test('replaces the selected range', () async {
      final MonacoEditorController controller = _controller('abcdef');
      controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);

      await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('Z'),
      );

      expect(controller.value, 'aZef');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 3)),
      );
    });

    test(
      'pasting a uri-list inserts file paths and suppresses the text edit',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer(<String, Object?>{
            EditorMimeTypes.text: 'same',
            EditorMimeTypes.uriList: 'file:///tmp/a.dart',
          }),
        );

        expect(result.applied, isTrue);
        expect(result.edit?.title, 'Insert Path');
        expect(controller.value, '/tmp/a.dartabc');
      },
    );

    test(
      'explicit ranges can target a selection other than the current one',
      () async {
        final MonacoEditorController controller = _controller('abcdef');
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('X'),
          ranges: <Range>[Range(1, 2, 1, 4)],
        );

        expect(controller.value, 'aXdef');
      },
    );

    test('paste-as only a custom kind selects that provider', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);
      drop.registerPasteProvider(
        _StaticPasteProvider(
          id: 'link',
          insertText: '[url](url)',
          kind: const HierarchicalKind('custom.link'),
          yieldTo: const <DropYieldTo>[
            DropYieldTo.kind(HierarchicalKind('text.plain')),
          ],
        ),
        priority: 10,
      );

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('url'),
        preference: const PastePreference.only('custom.link'),
      );

      expect(result.applied, isTrue);
      expect(result.edit?.title, '[url](url)');
      expect(result.edit?.providerId, 'link');
      expect(controller.value, '[url](url)abc');
    });

    test('paste-as provider id picks the default text provider', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);
      drop.registerPasteProvider(
        _StaticPasteProvider(
          id: 'link',
          insertText: '[url](url)',
          kind: const HierarchicalKind('custom.link'),
          yieldTo: const <DropYieldTo>[
            DropYieldTo.kind(HierarchicalKind('text.plain')),
          ],
        ),
        priority: 10,
      );

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('url'),
        preference: const PastePreference.provider('text'),
      );

      expect(result.applied, isTrue);
      expect(result.edit?.providerId, 'text');
      expect(controller.value, 'urlabc');
    });

    test('preferredPasteKinds picks the custom link edit over the default text edit', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        preferredPasteKinds: const <String>['custom.link'],
      );
      addTearDown(drop.dispose);
      drop.registerPasteProvider(
        _StaticPasteProvider(
          id: 'link',
          insertText: '[url](url)',
          kind: const HierarchicalKind('custom.link'),
          yieldTo: const <DropYieldTo>[
            DropYieldTo.kind(HierarchicalKind('text.plain')),
          ],
        ),
        priority: 10,
      );

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('url'),
      );

      expect(result.applied, isTrue);
      expect(result.edit?.providerId, 'link');
      expect(result.edits, hasLength(2));
      expect(controller.value, '[url](url)abc');
    });

    test('paste-as html inserts raw HTML', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer(<String, Object?>{
          EditorMimeTypes.html: '<b>bold</b>',
        }),
        preference: const PastePreference.only('html'),
      );

      expect(result.applied, isTrue);
      expect(result.edit?.title, 'Insert HTML');
      expect(controller.value, '<b>bold</b>abc');
    });

    test(
      'automatic paste ignores HTML without a text/plain fallback',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer(<String, Object?>{
            EditorMimeTypes.html: '<b>bold</b>',
          }),
        );

        expect(result.applied, isFalse);
        expect(result.reason, 'no-edit');
        expect(controller.value, 'abc');
      },
    );

    test(
      'editIndex forces the default text edit over a higher-priority provider',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);
        drop.registerPasteProvider(
          _StaticPasteProvider(
            id: 'high',
            insertText: 'HIGH',
            kind: const HierarchicalKind('custom.high'),
          ),
          priority: 10,
        );

        final DropOrPasteEditResult high = await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('plain'),
        );
        expect(high.edit?.providerId, 'high');
        expect(controller.value, 'HIGHabc');

        controller.value = 'abc';
        final DropOrPasteEditResult forced = await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('plain'),
          editIndex: 1,
        );
        expect(forced.edit?.providerId, 'text');
        expect(controller.value, 'plainabc');
      },
    );

    test('read-only controller rejects paste', () async {
      final MonacoEditorController controller = _controller(
        'abc',
        readOnly: true,
      );
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('X'),
      );

      expect(result.applied, isFalse);
      expect(result.reason, 'read-only');
      expect(controller.value, 'abc');
    });

    test(
      'no matching edit reports no-edit without changing the selection',
      () async {
        final MonacoEditorController controller = _controller('abc');
        controller.setSelections(<Selection>[Selection(1, 2, 1, 4)]);
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('X'),
        );

        expect(result.applied, isFalse);
        expect(result.reason, 'no-edit');
        expect(controller.value, 'abc');
        expect(controller.primarySelection, Selection(1, 2, 1, 4));
      },
    );

    test(
      'cancelling while paste providers resolve discards the edit',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        final _AsyncPasteProvider asyncProvider = _AsyncPasteProvider();
        drop.registerPasteProvider(asyncProvider);

        final Future<DropOrPasteEditResult> pending = drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('X'),
        );
        await Future<void>.delayed(Duration.zero);
        expect(asyncProvider.calls, 1);
        expect(drop.isBusy, isTrue);
        drop.cancelPending();
        asyncProvider.gate.complete();
        final DropOrPasteEditResult result = await pending;

        expect(result.applied, isFalse);
        expect(result.cancelled, isTrue);
        expect(result.reason, 'cancelled');
        expect(controller.value, 'abc');
        expect(asyncProvider.seenToken?.isCancelled, isTrue);
        await Future<void>.delayed(Duration.zero);
        expect(asyncProvider.disposed, 1);
      },
    );

    test(
      'changing the document while paste providers resolve cancels the paste',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        final _AsyncPasteProvider asyncProvider = _AsyncPasteProvider();
        drop.registerPasteProvider(asyncProvider);

        final Future<DropOrPasteEditResult> pending = drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('X'),
        );
        await Future<void>.delayed(Duration.zero);
        controller.value = 'changed';
        asyncProvider.gate.complete();
        final DropOrPasteEditResult result = await pending;

        expect(result.applied, isFalse);
        expect(result.cancelled, isTrue);
        expect(controller.value, 'changed');
      },
    );
  });
}

class _FailingDropProvider implements DocumentDropEditProvider {
  @override
  String? get id => 'failing';

  @override
  List<String>? get dropMimeTypes => null;

  @override
  List<HierarchicalKind> get providedDropEditKinds =>
      const <HierarchicalKind>[];

  @override
  Future<DocumentDropEditsSession?> provideDocumentDropEdits(
    Document model,
    Position position,
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) async {
    throw StateError('boom');
  }
}
