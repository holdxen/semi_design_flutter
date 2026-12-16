// Default providers, provider selection and resolution for dropOrPasteInto.
//
// Upstream references:
//   * `contrib/dropOrPasteInto/browser/defaultProviders.ts` — text / path /
//     relative path / HTML provider behaviour and labels.
//   * `contrib/dropOrPasteInto/browser/dropIntoEditorController.ts` — MIME
//     filtering, provider ordering, yield-to sorting, preferred kinds.
//   * `contrib/dropOrPasteInto/test/browser/editSort.test.ts` — the yield-to
//     ordering cases mirrored below.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

CancellationToken _token() => CancellationTokenSource().token;

class _EditProvider implements DocumentDropEditProvider {
  _EditProvider({
    this.id,
    this.dropMimeTypes,
    this.build,
    this.delay,
    this.throwError = false,
  });

  @override
  final String? id;

  @override
  final List<String>? dropMimeTypes;

  final HierarchicalKind kind = const HierarchicalKind('custom');
  final List<DocumentDropEdit> Function()? build;
  final Future<void>? delay;
  final bool throwError;

  int calls = 0;
  int disposed = 0;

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
    if (delay != null) await delay;
    if (throwError) throw StateError('provider failed');
    return DocumentDropEditsSession(
      build?.call() ?? const <DocumentDropEdit>[],
      onDispose: () => disposed++,
    );
  }
}

class _PasteProvider implements DocumentPasteEditProvider {
  _PasteProvider({
    this.id,
    this.kind = const HierarchicalKind('custom'),
    this.build,
  });

  @override
  final String? id;

  @override
  List<String> get copyMimeTypes => const <String>[];

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.text];

  final HierarchicalKind kind;
  final List<DocumentPasteEdit> Function(DocumentPasteContext context)? build;

  int calls = 0;
  DocumentPasteContext? lastContext;
  List<Range>? lastRanges;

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
    calls++;
    lastContext = context;
    lastRanges = ranges;
    return DocumentPasteEditsSession(
      build?.call(context) ?? const <DocumentPasteEdit>[],
    );
  }
}

void main() {
  group('EditorDataTransfer', () {
    test('text and uri-list factories expose MIME entries', () {
      final EditorDataTransfer text = EditorDataTransfer.text('hello');
      expect(text.size, 1);
      expect(text.has('text/plain'), isTrue);
      expect(text.getString('TEXT/PLAIN'), 'hello');
      expect(text.matches('text/*'), isTrue);
      expect(text.matches('*/*'), isTrue);
      expect(text.matches('text/uri-list'), isFalse);

      final EditorDataTransfer uriList = EditorDataTransfer.uriList(<String>[
        'file:///a',
        'file:///b',
      ]);
      expect(uriList.getString('text/uri-list'), 'file:///a\r\nfile:///b');
    });

    test('tryFrom bridges String, Uri, URI lists and MIME maps', () {
      expect(
        EditorDataTransfer.tryFrom('plain')!.getString('text/plain'),
        'plain',
      );
      expect(
        EditorDataTransfer.tryFrom(Uri.parse('file:///work/a.dart'))!
            .getString('text/uri-list'),
        'file:///work/a.dart',
      );
      expect(
        EditorDataTransfer.tryFrom(<Uri>[
          Uri.parse('file:///a'),
          Uri.parse('file:///b'),
        ])!.getString('text/uri-list'),
        'file:///a\r\nfile:///b',
      );

      final EditorDataTransfer fromMap = EditorDataTransfer.tryFrom(
        <String, Object?>{'text': 'mapped', 'uri-list': 'file:///mapped.txt'},
      )!;
      expect(fromMap.getString('text/plain'), 'mapped');
      expect(fromMap.getString('text/uri-list'), 'file:///mapped.txt');

      expect(EditorDataTransfer.tryFrom(42), isNull);
      expect(EditorDataTransfer.tryFrom(null), isNull);
      expect(EditorDataTransfer.tryFrom(<String, Object?>{}), isNull);
    });

    test('lazy entries are read asynchronously', () async {
      final Completer<String> completer = Completer<String>();
      final EditorDataTransfer transfer = EditorDataTransfer(<String, Object?>{
        'text/plain': completer.future,
      });
      expect(transfer.has('text/plain'), isTrue);
      expect(transfer.matches('text/*'), isTrue);
      expect(transfer.getString('text/plain'), isNull);
      final Future<String?> pending = transfer.readString('text/plain');
      completer.complete('resolved');
      expect(await pending, 'resolved');
    });
  });

  group('HierarchicalKind', () {
    test('contains follows the dotted hierarchy', () {
      const HierarchicalKind text = HierarchicalKind('text');
      expect(text.contains(const HierarchicalKind('text.plain')), isTrue);
      expect(text.contains(const HierarchicalKind('text')), isTrue);
      expect(text.contains(const HierarchicalKind('textx')), isFalse);
      expect(HierarchicalKind.empty.contains(text), isTrue);
      expect(HierarchicalKind.none.contains(text), isFalse);
      expect(
        const HierarchicalKind('a').intersects(const HierarchicalKind('a.b')),
        isTrue,
      );
      expect(
        HierarchicalKind.empty.append(<String>['text', 'plain']).value,
        'text.plain',
      );
    });
  });

  group('default drop providers', () {
    test('text/plain inserts text verbatim', () async {
      final DefaultTextPasteOrDropEditProvider provider =
          DefaultTextPasteOrDropEditProvider();
      final DocumentDropEditsSession? session = await provider
          .provideDocumentDropEdits(
            Document.create('abc'),
            const Position(1, 2),
            EditorDataTransfer.text('hello'),
            _token(),
          );
      addTearDown(() => session?.dispose());
      expect(session, isNotNull);
      final DocumentDropEdit edit = session!.edits.single;
      expect(edit.insertText, 'hello');
      expect(edit.title, 'Insert Plain Text');
      expect(edit.kind, const HierarchicalKind('text.plain'));
      expect(edit.handledMimeType, EditorMimeTypes.text);
      expect(provider.id, 'text');
      expect(provider.dropMimeTypes, <String>[EditorMimeTypes.text]);
      expect(provider.pasteMimeTypes, <String>[EditorMimeTypes.text]);
    });

    test(
      'text provider suppresses itself when a uri-list is also present',
      () async {
        final DefaultTextPasteOrDropEditProvider provider =
            DefaultTextPasteOrDropEditProvider();
        final EditorDataTransfer transfer = EditorDataTransfer(
          <String, Object?>{
            EditorMimeTypes.text: 'same text',
            EditorMimeTypes.uriList: 'file:///work/a.txt',
          },
        );
        expect(
          await provider.provideDocumentDropEdits(
            Document.create(''),
            const Position(1, 1),
            transfer,
            _token(),
          ),
          isNull,
        );
      },
    );

    test('file URIs become absolute filesystem paths', () async {
      final PathDropEditProvider provider = PathDropEditProvider();
      final DocumentDropEditsSession? session = await provider
          .provideDocumentDropEdits(
            Document.create(''),
            const Position(1, 1),
            EditorDataTransfer(<String, Object?>{
              EditorMimeTypes.uriList:
                  'file:///Users/me/a.txt\r\nfile:///Users/me/b.txt',
            }),
            _token(),
          );
      addTearDown(() => session?.dispose());
      final DocumentDropEdit edit = session!.edits.single;
      expect(edit.insertText, '/Users/me/a.txt /Users/me/b.txt');
      expect(edit.title, 'Insert Paths');
      expect(edit.kind, const HierarchicalKind('uri.path.absolute'));
      expect(edit.handledMimeType, EditorMimeTypes.uriList);
    });

    test('single file URI label is Insert Path', () async {
      final PathDropEditProvider provider = PathDropEditProvider();
      final DocumentDropEditsSession? session = await provider
          .provideDocumentDropEdits(
            Document.create(''),
            const Position(1, 1),
            EditorDataTransfer.uriList(<String>['file:///tmp/a.dart']),
            _token(),
          );
      addTearDown(() => session?.dispose());
      expect(session!.edits.single.insertText, '/tmp/a.dart');
      expect(session.edits.single.title, 'Insert Path');
    });

    test('non-file URIs keep their original text', () async {
      final PathDropEditProvider provider = PathDropEditProvider();
      final DocumentDropEditsSession? session = await provider
          .provideDocumentDropEdits(
            Document.create(''),
            const Position(1, 1),
            EditorDataTransfer.uriList(<String>['https://example.com/a']),
            _token(),
          );
      addTearDown(() => session?.dispose());
      final DocumentDropEdit edit = session!.edits.single;
      expect(edit.insertText, 'https://example.com/a');
      expect(edit.title, 'Insert Uri');
    });

    test(
      'mixed file and generic URIs use the generic label and keep order',
      () async {
        final PathDropEditProvider provider = PathDropEditProvider();
        final DocumentDropEditsSession? session = await provider
            .provideDocumentDropEdits(
              Document.create(''),
              const Position(1, 1),
              EditorDataTransfer.uriList(<String>[
                'https://example.com/a',
                'file:///tmp/b.txt',
              ]),
              _token(),
            );
        addTearDown(() => session?.dispose());
        final DocumentDropEdit edit = session!.edits.single;
        expect(edit.insertText, 'https://example.com/a /tmp/b.txt');
        expect(edit.title, 'Insert Uris');
      },
    );

    test('uri-list comments and malformed entries are ignored', () async {
      final PathDropEditProvider provider = PathDropEditProvider();
      final EditorDataTransfer transfer = EditorDataTransfer(<String, Object?>{
        EditorMimeTypes.uriList:
            '# comment\r\nfile:///tmp/a.txt\r\n\r\nhttp://[::1',
      });
      final DocumentDropEditsSession? session = await provider
          .provideDocumentDropEdits(
            Document.create(''),
            const Position(1, 1),
            transfer,
            _token(),
          );
      addTearDown(() => session?.dispose());
      expect(session!.edits.single.insertText, '/tmp/a.txt');
      expect(session.edits.single.title, 'Insert Path');
    });

    test('relative path provider needs a workspace root and only handles URIs inside it', () async {
      final RelativePathDropEditProvider withoutRoot =
          RelativePathDropEditProvider();
      expect(
        await withoutRoot.provideDocumentDropEdits(
          Document.create(''),
          const Position(1, 1),
          EditorDataTransfer.uriList(<String>['file:///work/src/a.dart']),
          _token(),
        ),
        isNull,
      );

      final RelativePathDropEditProvider provider =
          RelativePathDropEditProvider(
            workspaceRoot: Uri.parse('file:///work'),
          );
      final DocumentDropEditsSession? session = await provider
          .provideDocumentDropEdits(
            Document.create(''),
            const Position(1, 1),
            EditorDataTransfer.uriList(<String>[
              'file:///work/src/a.dart',
              'file:///elsewhere/b.dart',
            ]),
            _token(),
          );
      addTearDown(() => session?.dispose());
      final DocumentDropEdit edit = session!.edits.single;
      expect(edit.insertText, 'src/a.dart');
      expect(edit.title, 'Insert Relative Paths');
      expect(edit.kind, const HierarchicalKind('uri.path.relative'));
    });

    test(
      'relative path provider handles a single relative path label',
      () async {
        final RelativePathDropEditProvider provider =
            RelativePathDropEditProvider(
              workspaceRoot: Uri.parse('file:///work/'),
            );
        final DocumentDropEditsSession? session = await provider
            .provideDocumentDropEdits(
              Document.create(''),
              const Position(1, 1),
              EditorDataTransfer.uriList(<String>['file:///work/a.dart']),
              _token(),
            );
        addTearDown(() => session?.dispose());
        expect(session!.edits.single.insertText, 'a.dart');
        expect(session.edits.single.title, 'Insert Relative Path');
      },
    );
  });

  group('sortEditsByYieldTo (upstream editSort.test.ts)', () {
    DocumentDropEdit edit(String kind, {List<DropYieldTo>? yieldTo}) =>
        DocumentDropEdit(
          title: '',
          insertText: '',
          kind: HierarchicalKind(kind),
          yieldTo: yieldTo ?? const <DropYieldTo>[],
        );

    test('noop for empty edits', () {
      expect(sortEditsByYieldTo(<DocumentDropEdit>[]), isEmpty);
    });

    test('yielded-to edit is sorted after its target', () {
      final List<DocumentDropEdit> edits = <DocumentDropEdit>[
        edit(
          'a',
          yieldTo: <DropYieldTo>[const DropYieldTo.kind(HierarchicalKind('b'))],
        ),
        edit('b'),
      ];
      expect(
        sortEditsByYieldTo(edits).map((DocumentDropEdit e) => e.kind?.value),
        <String>['b', 'a'],
      );
    });

    test('handles a chain of yield-to', () {
      final List<DocumentDropEdit> first = <DocumentDropEdit>[
        edit(
          'c',
          yieldTo: <DropYieldTo>[const DropYieldTo.kind(HierarchicalKind('a'))],
        ),
        edit(
          'a',
          yieldTo: <DropYieldTo>[const DropYieldTo.kind(HierarchicalKind('b'))],
        ),
        edit('b'),
      ];
      expect(
        sortEditsByYieldTo(first).map((DocumentDropEdit e) => e.kind?.value),
        <String>['b', 'a', 'c'],
      );

      final List<DocumentDropEdit> second = <DocumentDropEdit>[
        edit(
          'a',
          yieldTo: <DropYieldTo>[const DropYieldTo.kind(HierarchicalKind('b'))],
        ),
        edit(
          'c',
          yieldTo: <DropYieldTo>[const DropYieldTo.kind(HierarchicalKind('a'))],
        ),
        edit('b'),
      ];
      expect(
        sortEditsByYieldTo(second).map((DocumentDropEdit e) => e.kind?.value),
        <String>['b', 'a', 'c'],
      );
    });

    test('does not reorder when yield-to targets are absent', () {
      final List<DocumentDropEdit> edits = <DocumentDropEdit>[
        edit(
          'c',
          yieldTo: <DropYieldTo>[const DropYieldTo.kind(HierarchicalKind('x'))],
        ),
        edit(
          'a',
          yieldTo: <DropYieldTo>[const DropYieldTo.kind(HierarchicalKind('y'))],
        ),
        edit('b'),
      ];
      expect(
        sortEditsByYieldTo(edits).map((DocumentDropEdit e) => e.kind?.value),
        <String>['c', 'a', 'b'],
      );
    });

    test('yields by handled MIME type', () {
      final List<DocumentDropEdit> edits = <DocumentDropEdit>[
        DocumentDropEdit(
          title: 'html',
          insertText: '<b>x</b>',
          kind: const HierarchicalKind('html'),
          handledMimeType: 'text/html',
          yieldTo: const <DropYieldTo>[
            DropYieldTo.mimeType(EditorMimeTypes.text),
          ],
        ),
        DocumentDropEdit(
          title: 'plain',
          insertText: 'x',
          kind: const HierarchicalKind('text.plain'),
          handledMimeType: EditorMimeTypes.text,
        ),
      ];
      expect(
        sortEditsByYieldTo(edits).map((DocumentDropEdit e) => e.title),
        <String>['plain', 'html'],
      );
    });

    test('kind yield-to matches hierarchy containment', () {
      final List<DocumentDropEdit> edits = <DocumentDropEdit>[
        edit(
          'custom.special',
          yieldTo: <DropYieldTo>[
            const DropYieldTo.kind(HierarchicalKind('text')),
          ],
        ),
        edit('text.plain'),
      ];
      expect(
        sortEditsByYieldTo(edits).map((DocumentDropEdit e) => e.kind?.value),
        <String>['text.plain', 'custom.special'],
      );
    });
  });

  group('drop provider resolution', () {
    late MonacoEditorController controller;

    setUp(() {
      controller = MonacoEditorController(text: 'abc');
    });

    tearDown(() {
      controller.dispose();
    });

    test(
      'default text provider is the only edit for a plain-text drop',
      () async {
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);
        final DropEditResolution<DocumentDropEdit> resolution = await drop
            .resolveDropEdits(
              controller: controller,
              position: const Position(1, 2),
              dataTransfer: EditorDataTransfer.text('hello'),
            );
        expect(resolution.edits, hasLength(1));
        expect(resolution.edits.single.insertText, 'hello');
        expect(resolution.edits.single.providerId, 'text');
        expect(resolution.edits.single.title, 'Insert Plain Text');
        expect(resolution.activeEditIndex, 0);
        expect(resolution.errors, isEmpty);
      },
    );

    test(
      'text + uri-list resolves only the path edit (text suppressed)',
      () async {
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);
        final DropEditResolution<DocumentDropEdit> resolution = await drop
            .resolveDropEdits(
              controller: controller,
              position: const Position(1, 1),
              dataTransfer: EditorDataTransfer(<String, Object?>{
                EditorMimeTypes.text: 'same text',
                EditorMimeTypes.uriList: 'file:///tmp/a.dart',
              }),
            );
        expect(
          resolution.edits.map((DocumentDropEdit e) => e.kind?.value),
          <String>['uri.path.absolute'],
        );
        expect(resolution.edits.single.insertText, '/tmp/a.dart');
        expect(resolution.edits.single.title, 'Insert Path');
      },
    );

    test(
      'workspace root adds the relative path edit; preferred kind selects it',
      () async {
        final DropIntoEditorController drop = DropIntoEditorController(
          workspaceRoot: Uri.parse('file:///work'),
          preferredDropKinds: const <String>['uri.path.relative'],
        );
        addTearDown(drop.dispose);
        final DropEditResolution<DocumentDropEdit> resolution = await drop
            .resolveDropEdits(
              controller: controller,
              position: const Position(1, 1),
              dataTransfer: EditorDataTransfer.uriList(<String>[
                'file:///work/src/a.dart',
              ]),
            );
        expect(
          resolution.edits.map((DocumentDropEdit e) => e.kind?.value),
          <String>['uri.path.absolute', 'uri.path.relative'],
        );
        expect(resolution.edits[1].insertText, 'src/a.dart');
        expect(resolution.edits[1].title, 'Insert Relative Path');
        expect(resolution.activeEditIndex, 1);
        expect(resolution.activeEdit?.kind?.value, 'uri.path.relative');
      },
    );

    test(
      'a one-shot preferredKinds argument overrides the controller preference',
      () async {
        final DropIntoEditorController drop = DropIntoEditorController(
          workspaceRoot: Uri.parse('file:///work'),
          preferredDropKinds: const <String>['uri.path.relative'],
        );
        addTearDown(drop.dispose);
        final DropEditResolution<DocumentDropEdit> resolution = await drop
            .resolveDropEdits(
              controller: controller,
              position: const Position(1, 1),
              dataTransfer: EditorDataTransfer.uriList(<String>[
                'file:///work/src/a.dart',
              ]),
              preferredKinds: const <String>['uri.path.absolute'],
            );
        expect(resolution.activeEditIndex, 0);
        expect(resolution.activeEdit?.kind?.value, 'uri.path.absolute');
      },
    );

    test(
      'higher-priority custom provider sorts first and is the default edit',
      () async {
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);
        final _EditProvider normal = _EditProvider(
          id: 'normal',
          build: () => const <DocumentDropEdit>[
            DocumentDropEdit(
              insertText: 'NORMAL',
              title: 'Normal',
              kind: HierarchicalKind('custom.normal'),
            ),
          ],
        );
        final _EditProvider priority = _EditProvider(
          id: 'important',
          build: () => const <DocumentDropEdit>[
            DocumentDropEdit(
              insertText: 'IMPORTANT',
              title: 'Important',
              kind: HierarchicalKind('custom.important'),
            ),
          ],
        );
        drop.registerDropProvider(normal);
        drop.registerDropProvider(priority, priority: 10);

        final DropEditResolution<DocumentDropEdit> resolution = await drop
            .resolveDropEdits(
              controller: controller,
              position: const Position(1, 1),
              dataTransfer: EditorDataTransfer.text('x'),
            );
        expect(
          resolution.edits.map((DocumentDropEdit e) => e.providerId),
          <String>['important', 'text', 'normal'],
        );
        expect(resolution.activeEditIndex, 0);
        expect(resolution.activeEdit?.insertText, 'IMPORTANT');
      },
    );

    test(
      'preferredKinds chooses an edit from a lower-priority provider',
      () async {
        final DropIntoEditorController drop = DropIntoEditorController(
          preferredDropKinds: const <String>['text.plain'],
        );
        addTearDown(drop.dispose);
        drop.registerDropProvider(
          _EditProvider(
            id: 'important',
            build: () => const <DocumentDropEdit>[
              DocumentDropEdit(
                insertText: 'IMPORTANT',
                title: 'Important',
                kind: HierarchicalKind('custom.important'),
              ),
            ],
          ),
          priority: 10,
        );
        final DropEditResolution<DocumentDropEdit> resolution = await drop
            .resolveDropEdits(
              controller: controller,
              position: const Position(1, 1),
              dataTransfer: EditorDataTransfer.text('plain'),
            );
        expect(resolution.edits.first.providerId, 'important');
        expect(resolution.activeEditIndex, 1);
        expect(resolution.activeEdit?.insertText, 'plain');
        expect(
          resolution.activeEdit?.kind,
          const HierarchicalKind('text.plain'),
        );
      },
    );

    test(
      'yield-to moves a lower-priority role after the default text edit',
      () async {
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);
        drop.registerDropProvider(
          _EditProvider(
            id: 'link',
            build: () => const <DocumentDropEdit>[
              DocumentDropEdit(
                insertText: '[link](url)',
                title: 'Insert Link',
                kind: HierarchicalKind('custom.link'),
                handledMimeType: EditorMimeTypes.text,
                yieldTo: <DropYieldTo>[
                  DropYieldTo.kind(HierarchicalKind('text.plain')),
                ],
              ),
            ],
          ),
          priority: 10,
        );
        final DropEditResolution<DocumentDropEdit> resolution = await drop
            .resolveDropEdits(
              controller: controller,
              position: const Position(1, 1),
              dataTransfer: EditorDataTransfer.text('url'),
            );
        // The link provider has higher priority, but it yields to `text.plain`
        // so the default text edit still comes first.
        expect(
          resolution.edits.map((DocumentDropEdit e) => e.providerId),
          <String>['text', 'link'],
        );
        expect(resolution.activeEditIndex, 0);
        expect(resolution.activeEdit?.insertText, 'url');
      },
    );

    test(
      'providers are filtered by MIME type; null dropMimeTypes means all',
      () async {
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        final _EditProvider customMime = _EditProvider(
          id: 'custom-mime',
          dropMimeTypes: const <String>['application/x-custom'],
          build: () => const <DocumentDropEdit>[
            DocumentDropEdit(insertText: 'custom', title: 'Custom'),
          ],
        );
        final _EditProvider wildcard = _EditProvider(
          id: 'wildcard',
          dropMimeTypes: const <String>['text/*'],
          build: () => const <DocumentDropEdit>[
            DocumentDropEdit(insertText: 'wild', title: 'Wild'),
          ],
        );
        final _EditProvider any = _EditProvider(
          id: 'any',
          build: () => const <DocumentDropEdit>[
            DocumentDropEdit(insertText: 'any', title: 'Any'),
          ],
        );
        drop.registerDropProvider(customMime);
        drop.registerDropProvider(wildcard);
        drop.registerDropProvider(any);

        final DropEditResolution<DocumentDropEdit> resolution = await drop
            .resolveDropEdits(
              controller: controller,
              position: const Position(1, 1),
              dataTransfer: EditorDataTransfer.text('x'),
            );
        expect(customMime.calls, 0);
        expect(wildcard.calls, 1);
        expect(any.calls, 1);
        expect(
          resolution.edits.map((DocumentDropEdit e) => e.providerId),
          <String>['wildcard', 'any'],
        );
      },
    );

    test('a throwing provider is isolated and its error is reported', () async {
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _EditProvider(
          id: 'broken',
          throwError: true,
          build: () => const <DocumentDropEdit>[],
        ),
        priority: 10,
      );
      final DropEditResolution<DocumentDropEdit> resolution = await drop
          .resolveDropEdits(
            controller: controller,
            position: const Position(1, 1),
            dataTransfer: EditorDataTransfer.text('x'),
          );
      expect(resolution.errors, hasLength(1));
      expect(resolution.errors.single, isA<StateError>());
      expect(resolution.edits.single.insertText, 'x');
    });

    test('async providers are awaited and their sessions disposed', () async {
      final Completer<void> gate = Completer<void>();
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      final _EditProvider slow = _EditProvider(
        id: 'slow',
        delay: gate.future,
        build: () => const <DocumentDropEdit>[
          DocumentDropEdit(insertText: 'slow', title: 'Slow'),
        ],
      );
      drop.registerDropProvider(slow);

      bool done = false;
      final Future<DropEditResolution<DocumentDropEdit>> pending = drop
          .resolveDropEdits(
            controller: controller,
            position: const Position(1, 1),
            dataTransfer: EditorDataTransfer.text('x'),
          )
          .then((DropEditResolution<DocumentDropEdit> value) {
            done = true;
            return value;
          });
      await Future<void>.delayed(Duration.zero);
      expect(done, isFalse);
      gate.complete();
      final DropEditResolution<DocumentDropEdit> resolution = await pending;
      expect(resolution.edits.single.insertText, 'slow');
      expect(slow.disposed, 1);
    });

    test(
      'language selector restricts a provider to matching languages',
      () async {
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);
        final _EditProvider dartOnly = _EditProvider(
          id: 'dart-only',
          build: () => const <DocumentDropEdit>[
            DocumentDropEdit(insertText: 'dart', title: 'Dart'),
          ],
        );
        drop.registerDropProvider(
          dartOnly,
          priority: 20,
          selector: const LanguageSelector.language('dart'),
        );

        final DropEditResolution<DocumentDropEdit> plaintext = await drop
            .resolveDropEdits(
              controller: controller,
              position: const Position(1, 1),
              dataTransfer: EditorDataTransfer.text('x'),
            );
        expect(
          plaintext.edits.map((DocumentDropEdit e) => e.providerId),
          <String>['text'],
        );
        expect(dartOnly.calls, 0);

        final MonacoEditorController dartController = MonacoEditorController(
          text: 'abc',
          languageId: 'dart',
        );
        addTearDown(dartController.dispose);
        final DropEditResolution<DocumentDropEdit> dart = await drop
            .resolveDropEdits(
              controller: dartController,
              position: const Position(1, 1),
              dataTransfer: EditorDataTransfer.text('x'),
            );
        expect(dart.edits.map((DocumentDropEdit e) => e.providerId), <String>[
          'dart-only',
          'text',
        ]);
        expect(dartOnly.calls, 1);
      },
    );
  });

  group('paste provider resolution', () {
    late MonacoEditorController controller;

    setUp(() {
      controller = MonacoEditorController(text: 'abc');
    });

    tearDown(() {
      controller.dispose();
    });

    List<Range> ranges() => <Range>[Range(1, 1, 1, 1)];

    test('default text provider inserts clipboard text', () async {
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);
      final DropEditResolution<DocumentPasteEdit> resolution = await drop
          .resolvePasteEdits(
            controller: controller,
            ranges: ranges(),
            dataTransfer: EditorDataTransfer.text('pasted'),
          );
      expect(resolution.edits, hasLength(1));
      expect(resolution.edits.single.insertText, 'pasted');
      expect(resolution.edits.single.title, 'Insert Plain Text');
      expect(
        resolution.edits.single.kind,
        const HierarchicalKind('text.plain'),
      );
      expect(resolution.edits.single.providerId, 'text');
      expect(resolution.activeEditIndex, 0);
    });

    test(
      'URI list pastes file paths, with the text provider suppressed',
      () async {
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);
        final DropEditResolution<DocumentPasteEdit> resolution = await drop
            .resolvePasteEdits(
              controller: controller,
              ranges: ranges(),
              dataTransfer: EditorDataTransfer(<String, Object?>{
                EditorMimeTypes.text: 'same text',
                EditorMimeTypes.uriList: 'file:///tmp/a.dart',
              }),
            );
        expect(
          resolution.edits.map((DocumentPasteEdit e) => e.kind?.value),
          <String>['uri.path.absolute'],
        );
        expect(resolution.edits.single.insertText, '/tmp/a.dart');
        expect(resolution.edits.single.title, 'Insert Path');
      },
    );

    test('HTML paste provider only runs for paste-as', () async {
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);
      final EditorDataTransfer html = EditorDataTransfer(<String, Object?>{
        EditorMimeTypes.html: '<b>bold</b>',
      });

      final DropEditResolution<DocumentPasteEdit> automatic = await drop
          .resolvePasteEdits(
            controller: controller,
            ranges: ranges(),
            dataTransfer: html,
          );
      expect(automatic.edits, isEmpty);
      expect(automatic.activeEdit, isNull);

      final DropEditResolution<DocumentPasteEdit> pasteAs = await drop
          .resolvePasteEdits(
            controller: controller,
            ranges: ranges(),
            dataTransfer: html,
            preference: const PastePreference.only('html'),
          );
      expect(pasteAs.edits, hasLength(1));
      expect(pasteAs.edits.single.title, 'Insert HTML');
      expect(pasteAs.edits.single.insertText, '<b>bold</b>');
      expect(pasteAs.edits.single.kind, const HierarchicalKind('html'));
      expect(pasteAs.edits.single.yieldTo, hasLength(1));
    });

    test(
      'paste-as only kind filters providers and edits; context carries only',
      () async {
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);
        final _PasteProvider link = _PasteProvider(
          id: 'link',
          kind: const HierarchicalKind('custom.link'),
          build: (DocumentPasteContext context) => const <DocumentPasteEdit>[
            DocumentPasteEdit(
              insertText: '[url](url)',
              title: 'Insert Link',
              kind: HierarchicalKind('custom.link'),
            ),
          ],
        );
        drop.registerPasteProvider(link, priority: 10);

        final DropEditResolution<DocumentPasteEdit> won = await drop
            .resolvePasteEdits(
              controller: controller,
              ranges: ranges(),
              dataTransfer: EditorDataTransfer.text('url'),
              preference: const PastePreference.only('custom.link'),
            );
        expect(link.calls, 1);
        expect(link.lastContext?.triggerKind, DocumentPasteTriggerKind.pasteAs);
        expect(link.lastContext?.only, const HierarchicalKind('custom.link'));
        expect(won.edits, hasLength(1));
        expect(won.edits.single.title, 'Insert Link');
        expect(won.edits.single.providerId, 'link');

        final DropEditResolution<DocumentPasteEdit> none = await drop
            .resolvePasteEdits(
              controller: controller,
              ranges: ranges(),
              dataTransfer: EditorDataTransfer.text('url'),
              preference: const PastePreference.only('does.not.exist'),
            );
        expect(none.edits, isEmpty);
      },
    );

    test('paste-as provider preference picks the text provider over a higher-priority custom one', () async {
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);
      final _PasteProvider custom = _PasteProvider(
        id: 'link',
        kind: const HierarchicalKind('custom.link'),
        build: (_) => const <DocumentPasteEdit>[
          DocumentPasteEdit(
            insertText: '[url](url)',
            title: 'Insert Link',
            kind: HierarchicalKind('custom.link'),
            yieldTo: <DropYieldTo>[
              DropYieldTo.kind(HierarchicalKind('text.plain')),
            ],
          ),
        ],
      );
      drop.registerPasteProvider(custom, priority: 10);

      final DropEditResolution<DocumentPasteEdit> automatic = await drop
          .resolvePasteEdits(
            controller: controller,
            ranges: ranges(),
            dataTransfer: EditorDataTransfer.text('url'),
          );
      // Link yields to plain text, so the default follows upstream ordering.
      expect(
        automatic.edits.map((DocumentPasteEdit e) => e.providerId),
        <String>['text', 'link'],
      );

      final DropEditResolution<DocumentPasteEdit> asText = await drop
          .resolvePasteEdits(
            controller: controller,
            ranges: ranges(),
            dataTransfer: EditorDataTransfer.text('url'),
            preference: const PastePreference.provider('text'),
          );
      expect(
        custom.calls,
        1,
        reason: 'same resolution again only calls the text provider',
      );
      expect(asText.edits, hasLength(1));
      expect(asText.edits.single.insertText, 'url');
      expect(asText.edits.single.providerId, 'text');
    });

    test('preferredPasteKinds chooses the active edit', () async {
      final DropIntoEditorController drop = DropIntoEditorController(
        preferredPasteKinds: const <String>['custom.link'],
      );
      addTearDown(drop.dispose);
      drop.registerPasteProvider(
        _PasteProvider(
          id: 'link',
          kind: const HierarchicalKind('custom.link'),
          build: (_) => const <DocumentPasteEdit>[
            DocumentPasteEdit(
              insertText: '[url](url)',
              title: 'Insert Link',
              kind: HierarchicalKind('custom.link'),
              yieldTo: <DropYieldTo>[
                DropYieldTo.kind(HierarchicalKind('text.plain')),
              ],
            ),
          ],
        ),
        priority: 10,
      );
      final DropEditResolution<DocumentPasteEdit> resolution = await drop
          .resolvePasteEdits(
            controller: controller,
            ranges: ranges(),
            dataTransfer: EditorDataTransfer.text('url'),
          );
      expect(
        resolution.edits.map((DocumentPasteEdit e) => e.providerId),
        <String>['text', 'link'],
      );
      expect(resolution.activeEditIndex, 1);
      expect(resolution.activeEdit?.providerId, 'link');
    });
  });
}
