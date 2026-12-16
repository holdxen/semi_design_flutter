import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'support/fake_lsp_server.dart';
import 'support/lsp_test_utils.dart';

List<ValidAnnotatedEditOperation> insertOp(int line, int column, String text) =>
    <ValidAnnotatedEditOperation>[
      ValidAnnotatedEditOperation(
        null,
        Range(line, column, line, column),
        text,
        false,
        false,
        false,
      ),
    ];

List<ValidAnnotatedEditOperation> replaceOp(
  int sl,
  int sc,
  int el,
  int ec,
  String text,
) => <ValidAnnotatedEditOperation>[
  ValidAnnotatedEditOperation(
    null,
    Range(sl, sc, el, ec),
    text,
    false,
    false,
    false,
  ),
];

Map<String, Object?> textDocumentOf(JsonRpcNotification notification) =>
    Map<String, Object?>.from(notification.paramsMap!['textDocument'] as Map);

List<Map<String, Object?>> contentChangesOf(JsonRpcNotification notification) =>
    <Map<String, Object?>>[
      for (final Object? change
          in notification.paramsMap!['contentChanges'] as List)
        Map<String, Object?>.from(change as Map),
    ];

LspClient newClient(
  FakeLspServerHarness harness, {
  TextDocumentRegistry? documents,
  List<String>? logs,
}) => LspClient(
  id: 'sync-test',
  createTransport: harness.createTransport,
  documents: documents,
  restartPolicy: const LspRestartPolicy.disabled(),
  logger: logs?.add,
);

void main() {
  const String uri = 'file:///Project/Main.dart';

  group('incremental sync (textDocumentSync: 2)', () {
    test(
      'sends didOpen after initialize, then incremental didChange and didClose',
      () async {
        final FakeLspServerHarness harness = FakeLspServerHarness();
        final LspClient client = newClient(harness);
        final Document document = Document.create('abc\ndef\nghi');
        client.trackDocument(uri, 'dart', document);

        await client.start();
        await pumpLsp();

        // initialize → initialized → didOpen.
        expect(harness.latest.methodSequence, <String>[
          'initialize',
          'initialized',
          'textDocument/didOpen',
        ]);
        final Map<String, Object?> openParams = harness.latest
            .lastNotificationParams('textDocument/didOpen')!;
        final Map<String, Object?> opened = Map<String, Object?>.from(
          openParams['textDocument'] as Map,
        );
        expect(opened['uri'], uri);
        expect(opened['languageId'], 'dart');
        expect(opened['version'], 0);
        expect(opened['text'], 'abc\ndef\nghi');
        String shadow = opened['text']! as String;

        // 1) insert 'X' at (1,2).
        document.applyEdits(insertOp(1, 2, 'X'));
        await pumpLsp();
        expect(
          harness.latest.notificationsFor('textDocument/didChange'),
          hasLength(1),
        );
        JsonRpcNotification change = harness.latest
            .notificationsFor('textDocument/didChange')
            .single;
        expect(textDocumentOf(change), <String, Object?>{
          'uri': uri,
          'version': 1,
        });
        List<Map<String, Object?>> changes = contentChangesOf(change);
        expect(changes, hasLength(1));
        expect(changes.single, <String, Object?>{
          'range': <String, Object?>{
            'start': <String, Object?>{'line': 0, 'character': 1},
            'end': <String, Object?>{'line': 0, 'character': 1},
          },
          'rangeLength': 0,
          'text': 'X',
        });
        shadow = applyLspContentChanges(shadow, changes);
        expect(shadow, 'aXbc\ndef\nghi');
        expect(shadow, document.getValue());

        // 2) replace 'def' with 'D\nE' (multi-line replacement).
        document.applyEdits(replaceOp(2, 1, 2, 4, 'D\nE'));
        await pumpLsp();
        expect(
          harness.latest.notificationsFor('textDocument/didChange'),
          hasLength(2),
        );
        change = harness.latest.notificationsFor('textDocument/didChange').last;
        expect(textDocumentOf(change)['version'], 2);
        changes = contentChangesOf(change);
        expect(changes.single, <String, Object?>{
          'range': <String, Object?>{
            'start': <String, Object?>{'line': 1, 'character': 0},
            'end': <String, Object?>{'line': 1, 'character': 3},
          },
          'rangeLength': 3,
          'text': 'D\nE',
        });
        shadow = applyLspContentChanges(shadow, changes);
        expect(shadow, 'aXbc\nD\nE\nghi');
        expect(shadow, document.getValue());

        // 3) two edits in one batch: insert at start + delete old last line.
        // Document reports pre-batch ranges in descending offset order; LSP
        // applies contentChanges sequentially, so order must be descending.
        document.applyEdits(<ValidAnnotatedEditOperation>[
          ...insertOp(1, 1, '1'),
          ...replaceOp(4, 1, 4, 4, ''),
        ]);
        await pumpLsp();
        change = harness.latest.notificationsFor('textDocument/didChange').last;
        expect(textDocumentOf(change)['version'], 3);
        changes = contentChangesOf(change);
        expect(changes, hasLength(2));
        // Highest offset first: delete 'ghi' on old line 4.
        expect(changes[0], <String, Object?>{
          'range': <String, Object?>{
            'start': <String, Object?>{'line': 3, 'character': 0},
            'end': <String, Object?>{'line': 3, 'character': 3},
          },
          'rangeLength': 3,
          'text': '',
        });
        // Then the insert at the start.
        expect(changes[1], <String, Object?>{
          'range': <String, Object?>{
            'start': <String, Object?>{'line': 0, 'character': 0},
            'end': <String, Object?>{'line': 0, 'character': 0},
          },
          'rangeLength': 0,
          'text': '1',
        });
        shadow = applyLspContentChanges(shadow, changes);
        expect(shadow, '1aXbc\nD\nE\n');
        expect(shadow, document.getValue());

        // didClose on untrack.
        client.untrackDocument(uri);
        await pumpLsp();
        final JsonRpcNotification close = harness.latest
            .notificationsFor('textDocument/didClose')
            .single;
        expect(close.paramsMap, <String, Object?>{
          'textDocument': <String, Object?>{'uri': uri},
        });

        // No further didChange after close.
        final int changesBefore = harness.latest
            .notificationsFor('textDocument/didChange')
            .length;
        document.applyEdits(insertOp(1, 1, 'z'));
        await pumpLsp();
        expect(
          harness.latest.notificationsFor('textDocument/didChange'),
          hasLength(changesBefore),
        );

        await client.dispose();
        await harness.closeAll();
      },
    );

    test('counts UTF-16 code units for emoji positions', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness();
      final LspClient client = newClient(harness);
      final Document document = Document.create('😀a\nb');
      client.trackDocument(uri, 'dart', document);
      await client.start();
      await pumpLsp();
      String shadow = document.getValue();

      // Insert after the emoji: LSP character is 2 (two UTF-16 code units).
      document.applyEdits(insertOp(1, 3, 'x'));
      await pumpLsp();
      JsonRpcNotification change = harness.latest
          .notificationsFor('textDocument/didChange')
          .single;
      List<Map<String, Object?>> changes = contentChangesOf(change);
      expect(changes.single['range'], <String, Object?>{
        'start': <String, Object?>{'line': 0, 'character': 2},
        'end': <String, Object?>{'line': 0, 'character': 2},
      });
      shadow = applyLspContentChanges(shadow, changes);
      expect(shadow, '😀xa\nb');
      expect(shadow, document.getValue());

      // Delete the emoji itself: rangeLength is 2 UTF-16 code units.
      document.applyEdits(replaceOp(1, 1, 1, 3, ''));
      await pumpLsp();
      change = harness.latest.notificationsFor('textDocument/didChange').last;
      changes = contentChangesOf(change);
      expect(changes.single['range'], <String, Object?>{
        'start': <String, Object?>{'line': 0, 'character': 0},
        'end': <String, Object?>{'line': 0, 'character': 2},
      });
      expect(changes.single['rangeLength'], 2);
      shadow = applyLspContentChanges(shadow, changes);
      expect(shadow, 'xa\nb');
      expect(shadow, document.getValue());

      await client.dispose();
      await harness.closeAll();
    });

    test(
      'tracks a document opened after start and reopens it after close',
      () async {
        final FakeLspServerHarness harness = FakeLspServerHarness();
        final LspClient client = newClient(harness);
        await client.start();
        await pumpLsp();
        expect(
          harness.latest.notificationsFor('textDocument/didOpen'),
          isEmpty,
        );

        final Document document = Document.create('one');
        client.trackDocument(uri, 'dart', document);
        await pumpLsp();
        expect(
          harness.latest.notificationsFor('textDocument/didOpen'),
          hasLength(1),
        );
        document.applyEdits(insertOp(1, 4, ' two'));
        await pumpLsp();
        expect(
          harness.latest.notificationsFor('textDocument/didChange'),
          hasLength(1),
        );

        client.untrackDocument(uri);
        await pumpLsp();
        expect(
          harness.latest.notificationsFor('textDocument/didClose'),
          hasLength(1),
        );

        // Re-tracking the same URI opens it again at the current version/text.
        final Document reopened = Document.create('three');
        client.trackDocument(uri, 'json', reopened);
        await pumpLsp();
        final List<JsonRpcNotification> opens = harness.latest.notificationsFor(
          'textDocument/didOpen',
        );
        expect(opens, hasLength(2));
        expect(textDocumentOf(opens.last), <String, Object?>{
          'uri': uri,
          'languageId': 'json',
          'version': 0,
          'text': 'three',
        });

        await client.dispose();
        await harness.closeAll();
      },
    );

    test(
      'language change sends didClose then didOpen under the new language',
      () async {
        final FakeLspServerHarness harness = FakeLspServerHarness();
        final LspClient client = newClient(harness);
        final Document document = Document.create('{"a": 1}');
        client.trackDocument(uri, 'dart', document);
        await client.start();
        await pumpLsp();

        client.documents.setLanguageId(uri, 'json');
        await pumpLsp();
        final List<String> sequence = harness.latest.methodSequence;
        expect(sequence, <String>[
          'initialize',
          'initialized',
          'textDocument/didOpen',
          'textDocument/didClose',
          'textDocument/didOpen',
        ]);
        final JsonRpcNotification reopened = harness.latest
            .notificationsFor('textDocument/didOpen')
            .last;
        expect(textDocumentOf(reopened)['languageId'], 'json');

        // Content listener was re-attached: edits still sync.
        document.applyEdits(insertOp(1, 2, ' '));
        await pumpLsp();
        final JsonRpcNotification change = harness.latest
            .notificationsFor('textDocument/didChange')
            .single;
        expect(textDocumentOf(change)['version'], 1);

        await client.dispose();
        await harness.closeAll();
      },
    );

    test(
      'tracks edits made before start and opens at the current version',
      () async {
        final FakeLspServerHarness harness = FakeLspServerHarness();
        final LspClient client = newClient(harness);
        final Document document = Document.create('abc');
        client.trackDocument(uri, 'dart', document);
        document.applyEdits(insertOp(1, 4, 'd'));
        document.applyEdits(insertOp(1, 5, 'e'));
        expect(document.getVersionId(), 2);
        expect(document.getValue(), 'abcde');

        await client.start();
        await pumpLsp();
        final JsonRpcNotification open = harness.latest
            .notificationsFor('textDocument/didOpen')
            .single;
        expect(textDocumentOf(open), <String, Object?>{
          'uri': uri,
          'languageId': 'dart',
          'version': 2,
          'text': 'abcde',
        });
        expect(
          harness.latest.notificationsFor('textDocument/didChange'),
          isEmpty,
        );

        await client.dispose();
        await harness.closeAll();
      },
    );
  });

  group('full sync (textDocumentSync: 1)', () {
    test('sends the whole document text without a range', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness(
        capabilities: const <String, Object?>{'textDocumentSync': 1},
      );
      final LspClient client = newClient(harness);
      final Document document = Document.create('abc');
      client.trackDocument(uri, 'dart', document);
      await client.start();
      await pumpLsp();

      document.applyEdits(insertOp(1, 2, 'XY'));
      await pumpLsp();
      final JsonRpcNotification change = harness.latest
          .notificationsFor('textDocument/didChange')
          .single;
      expect(textDocumentOf(change), <String, Object?>{
        'uri': uri,
        'version': 1,
      });
      expect(contentChangesOf(change), <Map<String, Object?>>[
        <String, Object?>{'text': 'aXYbc'},
      ]);
      String shadow = applyLspContentChanges('abc', contentChangesOf(change));
      expect(shadow, document.getValue());

      // Multi-edit batch is still a single full-text change.
      document.applyEdits(<ValidAnnotatedEditOperation>[
        ...insertOp(1, 1, '1'),
        ...insertOp(1, 6, '2'),
      ]);
      await pumpLsp();
      final JsonRpcNotification second = harness.latest
          .notificationsFor('textDocument/didChange')
          .last;
      expect(contentChangesOf(second), <Map<String, Object?>>[
        <String, Object?>{'text': '1aXYbc2'},
      ]);
      expect(textDocumentOf(second)['version'], 2);

      await client.dispose();
      await harness.closeAll();
    });
  });

  group('sync capability variants', () {
    test('no textDocumentSync capability sends nothing', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness(
        capabilities: const <String, Object?>{},
      );
      final LspClient client = newClient(harness);
      final Document document = Document.create('abc');
      client.trackDocument(uri, 'dart', document);
      await client.start();
      await pumpLsp();
      document.applyEdits(insertOp(1, 2, 'X'));
      client.untrackDocument(uri);
      await pumpLsp();
      expect(harness.latest.methodSequence, <String>[
        'initialize',
        'initialized',
      ]);

      await client.dispose();
      await harness.closeAll();
    });

    test('openClose without change sync sends didOpen/didClose only', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness(
        capabilities: const <String, Object?>{
          'textDocumentSync': <String, Object?>{'openClose': true, 'change': 0},
        },
      );
      final LspClient client = newClient(harness);
      final Document document = Document.create('abc');
      client.trackDocument(uri, 'dart', document);
      await client.start();
      await pumpLsp();

      document.applyEdits(insertOp(1, 2, 'X'));
      await pumpLsp();
      expect(
        harness.latest.notificationsFor('textDocument/didOpen'),
        hasLength(1),
      );
      expect(
        harness.latest.notificationsFor('textDocument/didChange'),
        isEmpty,
      );

      client.untrackDocument(uri);
      await pumpLsp();
      expect(
        harness.latest.notificationsFor('textDocument/didClose'),
        hasLength(1),
      );

      await client.dispose();
      await harness.closeAll();
    });

    test(
      'options object with change: 2 is incremental and opens documents',
      () async {
        final FakeLspServerHarness harness = FakeLspServerHarness(
          capabilities: const <String, Object?>{
            'textDocumentSync': <String, Object?>{
              'openClose': true,
              'change': 2,
            },
          },
        );
        final LspClient client = newClient(harness);
        final Document document = Document.create('abc');
        client.trackDocument(uri, 'dart', document);
        await client.start();
        await pumpLsp();
        document.applyEdits(insertOp(1, 2, 'X'));
        await pumpLsp();
        final JsonRpcNotification change = harness.latest
            .notificationsFor('textDocument/didChange')
            .single;
        expect(contentChangesOf(change).single['range'], isNotNull);
        expect(contentChangesOf(change).single['rangeLength'], 0);

        await client.dispose();
        await harness.closeAll();
      },
    );
  });
}
