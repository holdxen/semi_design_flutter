// Wave132: drop/paste snippet edits pre-read the clipboard so `$CLIPBOARD`
// resolves synchronously inside `SnippetSession.applyEdits`.
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//   * `contrib/dropOrPasteInto/browser/edit.ts:17-34` — a provider edit becomes
//     a `WorkspaceEdit` whose per-range inserts are `insertAsSnippet: true`
//     templates; plain strings are escaped (`$CLIPBOARD` in plain text stays
//     literal);
//   * `workbench/contrib/bulkEdit/browser/bulkTextEdits.ts:148-164` —
//     `EditorEditTask.apply` hands snippet edits to `SnippetController2.apply`;
//   * `contrib/snippet/browser/snippetController2.ts:100-118` ->
//     `contrib/snippet/browser/snippetSession.ts:589-647` — per-edit
//     `ClipboardBasedVariableResolver(readClipboardText, idx, count,
//     clipboardSpread)`;
//   * `contrib/snippet/browser/snippetVariables.ts:212-244` +
//     `test/browser/snippetVariables.test.ts:266-291` — null/empty clipboard
//     text resolves to undefined; `multiCursorPaste == spread` distributes one
//     non-blank clipboard line per edit when the counts match;
//   * `contrib/suggest/browser/suggestModel.ts:600-602` — the port's pre-read
//     pattern for the synchronous snippet pipeline.
//
// `DropIntoEditorController._applyEdit` now awaits `controller.clipboard`
// (`MonacoClipboard.readText`) before the synchronous
// `applySnippetEditsToEditor` callback when an `insertAsSnippet` edit mentions
// `$CLIPBOARD`, and passes the snapshot as the resolver factory's
// `readClipboardText` override. Without a clipboard service the controller's
// synchronous `readClipboardText` seam applies; the optional
// `snippetVariableResolver` fills anything the built-ins leave unresolved.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/language/snippet.dart'
    show MapSnippetVariableResolver;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

class _TestClipboard implements MonacoClipboard {
  _TestClipboard([this._text]);

  String? _text;
  int readCount = 0;

  @override
  Future<String?> readText() async {
    readCount++;
    return _text;
  }

  @override
  Future<void> writeText(String text) async {
    _text = text;
  }
}

class _StaticDropProvider implements DocumentDropEditProvider {
  _StaticDropProvider(this.edits);

  final List<DocumentDropEdit> edits;

  @override
  String get id => 'clipboard-snippet-drop';

  @override
  List<String>? get dropMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedDropEditKinds => <HierarchicalKind>[
    for (final DocumentDropEdit edit in edits)
      if (edit.kind != null) edit.kind!,
  ];

  @override
  Future<DocumentDropEditsSession?> provideDocumentDropEdits(
    Document model,
    Position position,
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) async => DocumentDropEditsSession(edits);
}

class _StaticPasteProvider implements DocumentPasteEditProvider {
  _StaticPasteProvider(this.edits);

  final List<DocumentPasteEdit> edits;

  @override
  String get id => 'clipboard-snippet-paste';

  @override
  List<String> get copyMimeTypes => const <String>[];

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedPasteEditKinds => <HierarchicalKind>[
    for (final DocumentPasteEdit edit in edits)
      if (edit.kind != null) edit.kind!,
  ];

  @override
  Future<DocumentPasteEditsSession?> provideDocumentPasteEdits(
    Document model,
    List<Range> ranges,
    EditorDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
  ) async => DocumentPasteEditsSession(edits);
}

DropIntoEditorController _dropController({
  List<DocumentDropEdit> dropEdits = const <DocumentDropEdit>[],
  List<DocumentPasteEdit> pasteEdits = const <DocumentPasteEdit>[],
  MapSnippetVariableResolver? variables,
}) {
  final DropIntoEditorController drop = DropIntoEditorController(
    includeDefaultProviders: false,
    snippetVariableResolver: variables,
  );
  addTearDown(drop.dispose);
  if (dropEdits.isNotEmpty) {
    drop.registerDropProvider(_StaticDropProvider(dropEdits));
  }
  if (pasteEdits.isNotEmpty) {
    drop.registerPasteProvider(_StaticPasteProvider(pasteEdits));
  }
  return drop;
}

DocumentDropEdit _snippetDrop(String template) => DocumentDropEdit(
  insertText: DocumentDropEditSnippet(template),
  title: 'Insert snippet',
  kind: HierarchicalKind('custom.snippet'),
);

DocumentPasteEdit _snippetPaste(String template) => DocumentPasteEdit(
  insertText: DocumentDropEditSnippet(template),
  title: 'Paste snippet',
  kind: HierarchicalKind('custom.snippet'),
);

void main() {
  test('drop pre-reads the controller clipboard and resolves \$CLIPBOARD in a '
      '{snippet} edit before the synchronous applyEdits callback', () async {
    final _TestClipboard clipboard = _TestClipboard('drop-clip');
    final MonacoEditorController controller = MonacoEditorController(
      text: 'aaa',
      clipboard: clipboard,
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    final DropIntoEditorController drop = _dropController(
      dropEdits: <DocumentDropEdit>[_snippetDrop(r'[$CLIPBOARD]')],
    );

    final DropOrPasteEditResult result = await drop.dropAt(
      controller: controller,
      position: const Position(1, 2),
      dataTransfer: EditorDataTransfer.text('payload'),
    );

    expect(result.applied, isTrue);
    expect(controller.value, 'a[drop-clip]aa');
    expect(clipboard.readCount, 1);
  });

  test('paste pre-reads the controller clipboard and resolves \$CLIPBOARD in a '
      '{snippet} edit', () async {
    final _TestClipboard clipboard = _TestClipboard('paste-clip');
    final MonacoEditorController controller = MonacoEditorController(
      text: 'aaa',
      clipboard: clipboard,
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    final DropIntoEditorController drop = _dropController(
      pasteEdits: <DocumentPasteEdit>[_snippetPaste(r'<$CLIPBOARD>')],
    );

    final DropOrPasteEditResult result = await drop.pasteInto(
      controller: controller,
      dataTransfer: EditorDataTransfer.text('payload'),
    );

    expect(result.applied, isTrue);
    expect(controller.value, '<paste-clip>');
    expect(clipboard.readCount, 1);
  });

  test('drop leaves \$CLIPBOARD unresolved when no clipboard text is available '
      '(case-sensitive; default fallback still applies)', () async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'aaa',
    );
    addTearDown(controller.dispose);
    final DropIntoEditorController drop = _dropController(
      dropEdits: <DocumentDropEdit>[
        _snippetDrop(r'A${CLIPBOARD:fallback}B$CLIPBOARD|$cLIPBOARD'),
      ],
    );

    final DropOrPasteEditResult result = await drop.dropAt(
      controller: controller,
      position: const Position(1, 2),
      dataTransfer: EditorDataTransfer.text('payload'),
    );

    expect(result.applied, isTrue);
    // `snippetVariables.test.ts:266-276`: undefined/null/'' resolve to
    // undefined and `CLIPBOARD` is case-sensitive.
    expect(controller.value, 'aAfallbackB|aa');
  });

  test('paste leaves \$CLIPBOARD unresolved when the clipboard service returns '
      'null', () async {
    final _TestClipboard clipboard = _TestClipboard(null);
    final MonacoEditorController controller = MonacoEditorController(
      text: 'aaa',
      clipboard: clipboard,
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    final DropIntoEditorController drop = _dropController(
      pasteEdits: <DocumentPasteEdit>[
        _snippetPaste(r'A${CLIPBOARD:fallback}B$CLIPBOARD'),
      ],
    );

    final DropOrPasteEditResult result = await drop.pasteInto(
      controller: controller,
      dataTransfer: EditorDataTransfer.text('payload'),
    );

    expect(result.applied, isTrue);
    expect(controller.value, 'AfallbackB');
    expect(clipboard.readCount, 1);
  });

  test(
    'a plain string drop edit keeps \$CLIPBOARD literal (escaped, never '
    'resolved) and does not trigger the snippet clipboard pre-read',
    () async {
      final _TestClipboard clipboard = _TestClipboard('unused');
      final MonacoEditorController controller = MonacoEditorController(
        text: 'aaa',
        clipboard: clipboard,
      );
      addTearDown(controller.dispose);
      final DropIntoEditorController drop = _dropController(
        dropEdits: <DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: r'$CURSOR_INDEX:$CLIPBOARD',
            title: 'Plain insert text',
            kind: HierarchicalKind('custom.plain'),
          ),
        ],
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      // Plain `insertText` is `SnippetParser.escape`d + `$0`
      // (`edit.ts:29`), so `$CLIPBOARD` stays literal; the trusty pre-read is
      // skipped because no `insertAsSnippet` template mentions it.
      expect(controller.value, r'a$CURSOR_INDEX:$CLIPBOARDaa');
      expect(clipboard.readCount, 0);
    },
  );

  test(
    'a snippet drop edit without \$CLIPBOARD does not read the clipboard',
    () async {
      final _TestClipboard clipboard = _TestClipboard('unused');
      final MonacoEditorController controller = MonacoEditorController(
        text: 'aaa',
        clipboard: clipboard,
      );
      addTearDown(controller.dispose);
      final DropIntoEditorController drop = _dropController(
        dropEdits: <DocumentDropEdit>[_snippetDrop(r'$CURSOR_INDEX')],
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      expect(controller.value, 'a0aa');
      expect(clipboard.readCount, 0);
    },
  );

  test(
    'drop/paste precedence: the async clipboard snapshot beats the controller '
    'readClipboardText seam and the host resolver; with no clipboard service '
    'the seam beats the host resolver; a null snapshot lets the host resolver '
    'fill the gap',
    () async {
      // 1. Clipboard service text wins over both the synchronous seam and the
      // host resolver; the host resolver still supplies HOST_ONLY.
      final _TestClipboard asyncClipboard = _TestClipboard('async-clip');
      final MonacoEditorController c1 = MonacoEditorController(
        text: 'aaa',
        clipboard: asyncClipboard,
        readClipboardText: () => 'sync-seam',
      );
      addTearDown(c1.dispose);
      c1.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
      final DropIntoEditorController d1 = _dropController(
        dropEdits: <DocumentDropEdit>[_snippetDrop(r'$CLIPBOARD|$HOST_ONLY')],
        variables: const MapSnippetVariableResolver(<String, String>{
          'CLIPBOARD': 'host-clip',
          'HOST_ONLY': 'host-only',
        }),
      );
      final DropOrPasteEditResult r1 = await d1.dropAt(
        controller: c1,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      expect(r1.applied, isTrue);
      expect(c1.value, 'aasync-clip|host-onlyaa');
      expect(asyncClipboard.readCount, 1);

      // 2. No clipboard service: the controller's synchronous seam (upstream
      // `ISnippetSessionInsertOptions.clipboardText`) is the built-in source
      // and still wins over the host resolver.
      final MonacoEditorController c2 = MonacoEditorController(
        text: 'aaa',
        readClipboardText: () => 'sync-seam',
      );
      addTearDown(c2.dispose);
      c2.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      final DropIntoEditorController d2 = _dropController(
        pasteEdits: <DocumentPasteEdit>[
          _snippetPaste(r'$CLIPBOARD|$HOST_ONLY'),
        ],
        variables: const MapSnippetVariableResolver(<String, String>{
          'CLIPBOARD': 'host-clip',
          'HOST_ONLY': 'host-only',
        }),
      );
      final DropOrPasteEditResult r2 = await d2.pasteInto(
        controller: c2,
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      expect(r2.applied, isTrue);
      expect(c2.value, 'sync-seam|host-only');

      // 3. A clipboard service that returns null is authoritative over the
      // seam (built-in unresolved); the host resolver can fill `$CLIPBOARD`.
      final _TestClipboard nullClipboard = _TestClipboard(null);
      final MonacoEditorController c3 = MonacoEditorController(
        text: 'aaa',
        clipboard: nullClipboard,
        readClipboardText: () => 'sync-seam',
      );
      addTearDown(c3.dispose);
      final DropIntoEditorController d3 = _dropController(
        dropEdits: <DocumentDropEdit>[_snippetDrop(r'$CLIPBOARD|$HOST_ONLY')],
        variables: const MapSnippetVariableResolver(<String, String>{
          'CLIPBOARD': 'host-clip',
          'HOST_ONLY': 'host-only',
        }),
      );
      final DropOrPasteEditResult r3 = await d3.dropAt(
        controller: c3,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      expect(r3.applied, isTrue);
      expect(c3.value, 'ahost-clip|host-onlyaa');
      expect(nullClipboard.readCount, 1);
    },
  );

  test('multi-cursor drop distributes the pre-read clipboard lines per snippet '
      'context when multiCursorPaste is spread', () async {
    final _TestClipboard clipboard = _TestClipboard('one\ntwo');
    final MonacoEditorController controller = MonacoEditorController(
      text: 'aaa\nbbb',
      clipboard: clipboard,
      options: MonacoEditorOptions(
        multiCursorPaste: MonacoMultiCursorPaste.spread,
      ),
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
      Selection.collapsed(const Position(2, 2)),
    ]);
    final DropIntoEditorController drop = _dropController(
      dropEdits: <DocumentDropEdit>[_snippetDrop(r'[$CLIPBOARD]')],
    );

    final DropOrPasteEditResult result = await drop.dropAt(
      controller: controller,
      position: const Position(1, 2),
      dataTransfer: EditorDataTransfer.text('payload'),
    );

    expect(result.applied, isTrue);
    // Two edits/cursors, two non-blank clipboard lines: edit index 0
    // (line 1) gets `one`, index 1 (line 2) gets `two` (`snippetSession.ts:605-
    // 606,636-647`, `snippetVariables.ts:233-239`).
    expect(controller.value, 'a[one]aa\nb[two]bb');
    expect(clipboard.readCount, 1);
  });
}
