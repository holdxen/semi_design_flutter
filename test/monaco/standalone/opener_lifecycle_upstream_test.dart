// Upstream-derived tests for the CORE-01 opener registration lifecycle/order
// gap (MON-CORE-01-D3): before this wave, `Monaco.registerLinkOpener` and
// `Monaco.registerEditorOpener` returned `void` (no way to unregister) and
// tried openers in registration order (FIFO), while upstream unshifts each
// registration so the last registered opener is tried first and returns a
// disposable that removes exactly that registration.
//
// References (VS Code HEAD bfbf12b35b9, 1.148.0):
//   * src/vs/editor/standalone/browser/standaloneEditor.ts:434-454
//     `registerLinkOpener`: "The handler that was registered last will be
//     called first when a link is opened. Returns a disposable that can
//     unregister the opener again." It forwards to
//     `IOpenerService.registerOpener`, wrapping the string/URI argument.
//   * src/vs/editor/browser/services/openerService.ts:167-170
//     `registerOpener`: `const remove = this._openers.unshift(opener); return
//     { dispose: remove };` — insertion at the front, disposal removes that
//     linked-list node.
//   * src/vs/editor/browser/services/openerService.ts:215-223 `open`: walks
//     `_openers` in list order (most recently unshifted first) and returns
//     `true` on the first opener that reports handled; otherwise `false`.
//   * src/vs/editor/standalone/browser/standaloneEditor.ts:479-497
//     `registerEditorOpener`: forwards to
//     `CodeEditorService.registerCodeEditorOpenHandler` and returns the
//     disposable for unregistering. Its handler returns the source editor
//     when `opener.openCodeEditor(source, resource, selectionOrPosition)` is
//     truthy and `null` to fall back to other handlers; a missing selection is
//     passed as `undefined`.
//   * src/vs/editor/browser/services/abstractCodeEditorService.ts:282-295
//     `registerCodeEditorOpenHandler` unshifts each handler and returns
//     `toDisposable(remove)`; `openCodeEditor` iterates the handlers (last
//     registered first) and returns the first non-null candidate.
//   * src/vs/base/common/linkedList.ts:49-86,117-150,143-151: each
//     registration is its own node (`unshift` creates a new node), the
//     returned `remove` removes that node and nothing else, and iteration
//     captures the current head so re-registering/disposing during a
//     callback does not disturb the in-flight pass.
//
// Port mapping (SCOPE-001 accepted API-shape differences): upstream's async
// `Promise<boolean>` callbacks map to synchronous `bool` callbacks (`true` =
// handled, `false` = fall through), upstream's `IDisposable` maps to
// `MonacoSubscription`, and `openEditor` takes the source/target
// `MonacoModel`s plus an optional `Range` instead of the source editor, the
// target's URI and a position-or-range. The registration order, unregistration
// and handled/fall-through behavior are upstream's.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

void main() {
  group('MON-CORE-01-D3 link opener registration', () {
    test(
      'the last registered opener is tried first and false falls through',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final List<String> calls = <String>[];

        monaco.registerLinkOpener((String link) {
          calls.add('first:$link');
          return false;
        });
        monaco.registerLinkOpener((String link) {
          calls.add('second:$link');
          return false;
        });
        monaco.registerLinkOpener((String link) {
          calls.add('third:$link');
          return false;
        });

        expect(monaco.openLink('https://example.com/a'), isFalse);
        expect(calls, <String>[
          'third:https://example.com/a',
          'second:https://example.com/a',
          'first:https://example.com/a',
        ]);
      },
    );

    test('a handled result returns true and stops the fallback chain', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final List<String> calls = <String>[];

      monaco.registerLinkOpener((String link) {
        calls.add('older');
        return true;
      });
      monaco.registerLinkOpener((String link) {
        calls.add('newer');
        return false;
      });

      expect(monaco.openLink('https://example.com/b'), isTrue);
      expect(calls, <String>['newer', 'older']);

      calls.clear();
      monaco.registerLinkOpener((String link) {
        calls.add('newest');
        return true;
      });
      expect(monaco.openLink('https://example.com/b'), isTrue);
      expect(calls, <String>['newest']);
    });

    test(
      'disposing the returned subscription unregisters only that opener',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final List<String> calls = <String>[];

        final MonacoSubscription older = monaco.registerLinkOpener((
          String link,
        ) {
          calls.add('older');
          return false;
        });
        final MonacoSubscription newer = monaco.registerLinkOpener((
          String link,
        ) {
          calls.add('newer');
          return false;
        });

        expect(monaco.openLink('one'), isFalse);
        expect(calls, <String>['newer', 'older']);
        calls.clear();

        newer.dispose();
        expect(monaco.openLink('two'), isFalse);
        expect(calls, <String>['older']);
        calls.clear();

        older.dispose();
        expect(monaco.openLink('three'), isFalse);
        expect(calls, isEmpty);

        // `MonacoSubscription.dispose` is idempotent: a second dispose (or a
        // dispose after a later registration) never removes another opener.
        older.dispose();
        newer.dispose();
        final MonacoSubscription again = monaco.registerLinkOpener((
          String link,
        ) {
          calls.add('again');
          return true;
        });
        newer.dispose();
        expect(monaco.openLink('four'), isTrue);
        expect(calls, <String>['again']);
        again.dispose();
        calls.clear();
        expect(monaco.openLink('five'), isFalse);
        expect(calls, isEmpty);
      },
    );

    test(
      'the same callback registered twice has two independent registrations',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        int calls = 0;

        bool reject(String link) {
          calls++;
          return false;
        }

        final MonacoSubscription firstRegistration = monaco.registerLinkOpener(
          reject,
        );
        final MonacoSubscription secondRegistration = monaco.registerLinkOpener(
          reject,
        );

        expect(monaco.openLink('one'), isFalse);
        expect(calls, 2);
        calls = 0;

        // Upstream creates one linked-list node per `registerOpener` call, so
        // disposing one subscription leaves the other registration active.
        firstRegistration.dispose();
        expect(monaco.openLink('two'), isFalse);
        expect(calls, 1);
        calls = 0;

        secondRegistration.dispose();
        expect(monaco.openLink('three'), isFalse);
        expect(calls, 0);
      },
    );

    test('an opener may dispose itself while the open pass continues', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final List<String> calls = <String>[];

      monaco.registerLinkOpener((String link) {
        calls.add('older');
        return true;
      });
      late final MonacoSubscription self;
      self = monaco.registerLinkOpener((String link) {
        calls.add('self');
        self.dispose();
        return false;
      });

      // Removing the current linked-list node does not skip its successor in
      // the same pass (`LinkedList` iterator holds the node's `next`), so the
      // older opener is still consulted after `self` unregisters.
      expect(monaco.openLink('one'), isTrue);
      expect(calls, <String>['self', 'older']);
      calls.clear();

      expect(monaco.openLink('two'), isTrue);
      expect(calls, <String>['older']);
    });

    test('Monaco.dispose clears registered link openers', () {
      final Monaco monaco = Monaco();
      int calls = 0;
      monaco.registerLinkOpener((String link) {
        calls++;
        return true;
      });

      expect(monaco.openLink('before'), isTrue);
      monaco.dispose();
      expect(monaco.openLink('after'), isFalse);
      expect(calls, 1);
    });
  });

  group('MON-CORE-01-D3 code-editor opener registration', () {
    test(
      'the last registered opener is tried first and receives the request',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoModel source = monaco.createModel(
          id: 'source.dart',
          text: 'void a() {}',
        );
        final MonacoModel target = monaco.createModel(
          id: 'target.dart',
          text: 'void b() {}',
        );
        final Range selection = Range(2, 3, 2, 5);
        final List<(String, Range?)> calls = <(String, Range?)>[];

        monaco.registerEditorOpener((MonacoModel s, MonacoModel t, Range? r) {
          expect(s, same(source));
          expect(t, same(target));
          calls.add(('older', r));
          return true;
        });
        monaco.registerEditorOpener((MonacoModel s, MonacoModel t, Range? r) {
          expect(s, same(source));
          expect(t, same(target));
          calls.add(('newer', r));
          return false;
        });

        // No selection: upstream passes `undefined` as `selectionOrPosition`;
        // the port's nullable `Range?` is `null`.
        expect(monaco.openEditor(source, target), isTrue);
        expect(calls, <(String, Range?)>[('newer', null), ('older', null)]);
        calls.clear();

        expect(monaco.openEditor(source, target, selection: selection), isTrue);
        expect(calls.map((record) => record.$1), <String>['newer', 'older']);
        expect(calls[0].$2, same(selection));
        expect(calls[1].$2, same(selection));
        calls.clear();

        monaco.registerEditorOpener((MonacoModel s, MonacoModel t, Range? r) {
          calls.add(('newest', r));
          return true;
        });
        expect(monaco.openEditor(source, target), isTrue);
        expect(calls.map((record) => record.$1), <String>['newest']);
      },
    );

    test(
      'disposing the returned subscription unregisters only that opener',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoModel source = monaco.createModel(id: 'a.dart', text: '');
        final MonacoModel target = monaco.createModel(id: 'b.dart', text: '');
        final List<String> calls = <String>[];

        final MonacoSubscription older = monaco.registerEditorOpener((
          MonacoModel s,
          MonacoModel t,
          Range? r,
        ) {
          calls.add('older');
          return false;
        });
        final MonacoSubscription newer = monaco.registerEditorOpener((
          MonacoModel s,
          MonacoModel t,
          Range? r,
        ) {
          calls.add('newer');
          return false;
        });

        expect(monaco.openEditor(source, target), isFalse);
        expect(calls, <String>['newer', 'older']);
        calls.clear();

        newer.dispose();
        expect(monaco.openEditor(source, target), isFalse);
        expect(calls, <String>['older']);
        calls.clear();

        older.dispose();
        expect(monaco.openEditor(source, target), isFalse);
        expect(calls, isEmpty);

        // A registration made after both disposals works on its own.
        final MonacoSubscription again = monaco.registerEditorOpener((
          MonacoModel s,
          MonacoModel t,
          Range? r,
        ) {
          calls.add('again');
          return true;
        });
        expect(monaco.openEditor(source, target), isTrue);
        expect(calls, <String>['again']);
        again.dispose();
        calls.clear();
        expect(monaco.openEditor(source, target), isFalse);
        expect(calls, isEmpty);
      },
    );

    test(
      'the same callback registered twice has two independent registrations',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoModel source = monaco.createModel(id: 'a.dart', text: '');
        final MonacoModel target = monaco.createModel(id: 'b.dart', text: '');
        int calls = 0;

        bool reject(MonacoModel s, MonacoModel t, Range? r) {
          calls++;
          return false;
        }

        final MonacoSubscription firstRegistration = monaco
            .registerEditorOpener(reject);
        final MonacoSubscription secondRegistration = monaco
            .registerEditorOpener(reject);

        expect(monaco.openEditor(source, target), isFalse);
        expect(calls, 2);
        calls = 0;

        firstRegistration.dispose();
        expect(monaco.openEditor(source, target), isFalse);
        expect(calls, 1);
        calls = 0;

        secondRegistration.dispose();
        expect(monaco.openEditor(source, target), isFalse);
        expect(calls, 0);
      },
    );

    test('Monaco.dispose clears registered editor openers', () {
      final Monaco monaco = Monaco();
      final MonacoModel source = monaco.createModel(id: 'a.dart', text: '');
      final MonacoModel target = monaco.createModel(id: 'b.dart', text: '');
      int calls = 0;
      monaco.registerEditorOpener((MonacoModel s, MonacoModel t, Range? r) {
        calls++;
        return true;
      });

      expect(monaco.openEditor(source, target), isTrue);
      monaco.dispose();
      expect(monaco.openEditor(source, target), isFalse);
      expect(calls, 1);
    });
  });

  group('MON-CORE-01-D3 opener registration through MonacoEditorAPI', () {
    test(
      'registerLinkOpener / registerEditorOpener share the Monaco registry',
      () {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoEditorAPI api = monaco.createMonacoEditorAPI();
        final List<String> calls = <String>[];

        final MonacoSubscription viaApiOlder = api.registerLinkOpener((
          String link,
        ) {
          calls.add('api-older');
          return false;
        });
        final MonacoSubscription viaApiNewer = api.registerLinkOpener((
          String link,
        ) {
          calls.add('api-newer');
          return false;
        });

        expect(monaco.openLink('https://example.com/c'), isFalse);
        expect(calls, <String>['api-newer', 'api-older']);
        calls.clear();

        // Disposing the API-returned subscription unregisters the same opener
        // that `Monaco.openLink` would have called.
        viaApiNewer.dispose();
        expect(monaco.openLink('https://example.com/c'), isFalse);
        expect(calls, <String>['api-older']);
        calls.clear();
        viaApiOlder.dispose();
        expect(monaco.openLink('https://example.com/c'), isFalse);
        expect(calls, isEmpty);

        final MonacoModel source = monaco.createModel(id: 'a.dart', text: '');
        final MonacoModel target = monaco.createModel(id: 'b.dart', text: '');
        final MonacoSubscription editorSubscription = api.registerEditorOpener(
          (MonacoModel s, MonacoModel t, Range? r) => true,
        );
        expect(monaco.openEditor(source, target), isTrue);
        editorSubscription.dispose();
        expect(monaco.openEditor(source, target), isFalse);
      },
    );
  });
}
