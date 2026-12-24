// Wave136: async clipboard pre-read for `editor.action.insertSnippet` /
// `insertSnippetAsync` and the per-call `readClipboardText` snapshot override
// (MON-F-54 residuals).
//
// Reference: VS Code `src/vs/editor` / `src/vs/workbench` (checkout
// `bfbf12b35b9` = 1.148.0):
//
//   * `contrib/snippet/browser/snippetParser.ts:662-664` —
//     `SnippetParser.guessNeedsClipboard(template)` is
//     `/\${?CLIPBOARD/.test(template)` (single argument, no regex override);
//   * `workbench/api/browser/mainThreadEditor.ts:512-550` —
//     `MainThreadTextEditor.insertSnippet` captures an `EditorState(Value |
//     Position)`, awaits `clipboardService.readText()` only when the template
//     needs the clipboard, validates the state (`:523-527`) and the model
//     version (`:529-531`), then passes `clipboardText` into
//     `snippetController.apply`;
//   * `contrib/snippet/browser/snippetController2.ts:36,47,100-118,132-160` —
//     `ISnippetInsertOptions.clipboardText` flows into a fresh
//     `SnippetSession` or `SnippetSession.merge`;
//   * `contrib/snippet/browser/snippetSession.ts:554-575,636-650` — every
//     per-selection / per-edit `ClipboardBasedVariableResolver` reads the
//     awaited snapshot; merging rebuilds one composite per selection;
//   * `contrib/snippet/browser/snippetVariables.ts:212-244` — null/empty
//     clipboard leaves `CLIPBOARD` unresolved (default/host resolver apply);
//   * `contrib/suggest/browser/suggestModel.ts:600-602` — pre-read only when
//     completions need it and no `clipboardText` was already supplied.
//
// Port shape: the snippet session itself stays synchronous. The synchronous
// `insertSnippet` accepts an optional `readClipboardText` override (the
// snapshot) that wins over the controller's synchronous seam and is forwarded
// to both the fresh and the active-session-merge resolver paths.
// `insertSnippetAsync` is the async entry point equivalent to upstream
// `MainThreadTextEditor.insertSnippet`; the built-in
// `editor.action.insertSnippet` command handler delegates to it. A sync call
// with no `$CLIPBOARD` / no clipboard service still inserts before
// `executeCommand` returns.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

class _GatedClipboard implements MonacoClipboard {
  _GatedClipboard({this.text, this.gate, this.throwOnRead = false});

  String? text;

  /// When set, [readText] waits on this completer (an async clipboard read in
  /// flight).
  final Completer<String?>? gate;
  final bool throwOnRead;
  int readCount = 0;
  int writeCount = 0;

  @override
  Future<String?> readText() {
    readCount++;
    if (throwOnRead) {
      return Future<String?>.error(StateError('clipboard read failed'));
    }
    final Completer<String?>? pending = gate;
    if (pending != null) return pending.future;
    return Future<String?>.value(text);
  }

  @override
  Future<void> writeText(String text) async {
    writeCount++;
    this.text = text;
  }
}

MonacoEditorController _controller({
  String text = '',
  MonacoClipboard? clipboard,
  String? Function()? readClipboardText,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    clipboard: clipboard,
    readClipboardText: readClipboardText,
  );
  addTearDown(controller.dispose);
  return controller;
}

const MapSnippetVariableResolver _hostResolver = MapSnippetVariableResolver(
  <String, String>{'CLIPBOARD': 'host-clip', 'HOST_ONLY': 'host-only'},
);

/// Lets a pending async clipboard read and its continuation run.
Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  group('synchronous insertSnippet readClipboardText override', () {
    test(
      'precedence fresh insert: override > controller seam > host resolver',
      () {
        final MonacoEditorController seam = _controller(
          readClipboardText: () => 'sync-seam',
        );
        seam.insertSnippet(r'$CLIPBOARD|$HOST_ONLY', resolver: _hostResolver);
        expect(seam.value, 'sync-seam|host-only');

        final MonacoEditorController overridden = _controller(
          readClipboardText: () => 'sync-seam',
        );
        overridden.insertSnippet(
          r'$CLIPBOARD|$HOST_ONLY',
          resolver: _hostResolver,
          readClipboardText: () => 'override-clip',
        );
        expect(overridden.value, 'override-clip|host-only');

        final MonacoEditorController noSeam = _controller();
        noSeam.insertSnippet(r'$CLIPBOARD|$HOST_ONLY', resolver: _hostResolver);
        expect(noSeam.value, 'host-clip|host-only');
      },
    );

    test('explicit variables entry still wins over the snapshot override', () {
      final MonacoEditorController controller = _controller(
        readClipboardText: () => 'sync-seam',
      );
      controller.insertSnippet(
        r'$CLIPBOARD',
        variables: const <String, String>{'CLIPBOARD': 'map-clip'},
        resolver: _hostResolver,
        readClipboardText: () => 'override-clip',
      );
      expect(controller.value, 'map-clip');
    });

    test('active-session merge forwards the override to the per-selection '
        'resolver factory', () {
      final MonacoEditorController overridden = _controller(
        readClipboardText: () => 'sync-seam',
      );
      final SnippetSession first = overridden.insertSnippet(r'(${1:x})');
      final SnippetSession merged = overridden.insertSnippet(
        r'${1:$CLIPBOARD}',
        resolver: _hostResolver,
        readClipboardText: () => 'merged-clip',
      );
      expect(merged, same(first));
      expect(overridden.value, '(merged-clip)');
      expect(merged.modeState.inSnippetMode, isTrue);
      expect(overridden.activeSnippetSession, same(first));

      // Without the override the controller seam still applies to a merge.
      final MonacoEditorController seam = _controller(
        readClipboardText: () => 'sync-seam',
      );
      seam.insertSnippet(r'(${1:x})');
      seam.insertSnippet(r'${1:$CLIPBOARD}', resolver: _hostResolver);
      expect(seam.value, '(sync-seam)');

      // Without a seam the host resolver fills a merge's $CLIPBOARD.
      final MonacoEditorController host = _controller();
      host.insertSnippet(r'(${1:x})');
      host.insertSnippet(r'${1:$CLIPBOARD}', resolver: _hostResolver);
      expect(host.value, '(host-clip)');
    });

    test('active-session merge resolves the override per selection with '
        'spread', () {
      final MonacoEditorController controller = _controller(
        readClipboardText: () => 'seam1\nseam2',
      );
      final SnippetSession first = controller.insertSnippet(
        r'${1:a}'
        '\n'
        r'${1:a}',
      );
      expect(controller.value, 'a\na');
      expect(first.modeState.inSnippetMode, isTrue);

      final SnippetSession merged = controller.insertSnippet(
        r'$CLIPBOARD',
        readClipboardText: () => 'over1\nover2',
      );
      expect(merged, same(first));
      expect(controller.value, 'over1\nover2');
    });

    test('null or empty override shadows the seam; default and host resolver '
        'still fill the variable', () {
      final MonacoEditorController nullOverride = _controller(
        readClipboardText: () => 'sync-seam',
      );
      nullOverride.insertSnippet(
        r'$CLIPBOARD|$HOST_ONLY',
        resolver: _hostResolver,
        readClipboardText: () => null,
      );
      expect(nullOverride.value, 'host-clip|host-only');

      final MonacoEditorController emptyOverride = _controller(
        readClipboardText: () => 'sync-seam',
      );
      emptyOverride.insertSnippet(
        r'A${CLIPBOARD:fallback}B$CLIPBOARD',
        readClipboardText: () => '',
      );
      expect(emptyOverride.value, 'AfallbackB');

      final MonacoEditorController defaulted = _controller(
        readClipboardText: () => 'sync-seam',
      );
      defaulted.insertSnippet(
        r'A${CLIPBOARD:fallback}B$CLIPBOARD',
        readClipboardText: () => null,
      );
      expect(defaulted.value, 'AfallbackB');
    });

    test(r'templates without $CLIPBOARD and escaped literals never call the '
        'override', () {
      int calls = 0;
      String? override() {
        calls++;
        return 'unused';
      }

      final MonacoEditorController plain = _controller();
      plain.insertSnippet('plain text', readClipboardText: override);
      expect(plain.value, 'plain text');
      expect(calls, 0);

      final MonacoEditorController escaped = _controller();
      escaped.insertSnippet(r'\$CLIPBOARD', readClipboardText: override);
      expect(escaped.value, r'$CLIPBOARD');
      expect(calls, 0);
    });

    test('sync insertSnippet never awaits the async clipboard service', () {
      final _GatedClipboard clipboard = _GatedClipboard(text: 'async-clip');
      final MonacoEditorController controller = _controller(
        clipboard: clipboard,
        readClipboardText: () => 'sync-seam',
      );
      controller.insertSnippet(r'$CLIPBOARD');
      expect(controller.value, 'sync-seam');
      expect(clipboard.readCount, 0);
    });
  });

  group('insertSnippetAsync', () {
    test('awaits a gated clipboard read before a fresh insert', () async {
      final Completer<String?> gate = Completer<String?>();
      final _GatedClipboard clipboard = _GatedClipboard(gate: gate);
      final MonacoEditorController controller = _controller(
        clipboard: clipboard,
        readClipboardText: () => 'sync-seam',
      );
      final Future<SnippetSession?> pending = controller.insertSnippetAsync(
        r'[$CLIPBOARD]|${CLIPBOARD:fallback}',
      );
      expect(clipboard.readCount, 1);
      expect(controller.value, '');

      gate.complete('async-clip');
      final SnippetSession? session = await pending;
      expect(controller.value, '[async-clip]|async-clip');
      expect(session, isNotNull);
      expect(clipboard.readCount, 1);
    });

    test(
      'fresh multi-cursor insert forwards the awaited snapshot per selection '
      '(spread)',
      () async {
        // Upstream `MainThreadTextEditor.insertSnippet` passes the awaited
        // `clipboardText` into `SnippetSession.insert`, which builds one
        // `ClipboardBasedVariableResolver` per selection with the caller
        // index and count (`snippetSession.ts:567-575`); the port's fresh
        // `resolverFactory` forwards the snapshot to every context.
        final _GatedClipboard clipboard = _GatedClipboard(text: 'one\ntwo');
        final MonacoEditorController controller = _controller(
          text: 'a\nb',
          clipboard: clipboard,
          readClipboardText: () => 'seam1\nseam2',
        );
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
          Selection.collapsed(const Position(2, 2)),
        ]);

        final SnippetSession? session = await controller.insertSnippetAsync(
          r'$CLIPBOARD',
        );

        expect(controller.value, 'aone\nbtwo');
        expect(session, isNotNull);
        expect(clipboard.readCount, 1);
      },
    );

    test(r'awaits before merging $CLIPBOARD into the active session', () async {
      final Completer<String?> gate = Completer<String?>();
      final _GatedClipboard clipboard = _GatedClipboard(gate: gate);
      final MonacoEditorController controller = _controller(
        clipboard: clipboard,
      );
      final SnippetSession first = controller.insertSnippet(r'(${1:x})');
      expect(clipboard.readCount, 0);

      final Future<SnippetSession?> pending = controller.insertSnippetAsync(
        r'${1:$CLIPBOARD}',
      );
      expect(clipboard.readCount, 1);
      expect(controller.value, '(x)');

      gate.complete('merged');
      final SnippetSession? merged = await pending;
      expect(merged, same(first));
      expect(controller.value, '(merged)');
      expect(controller.activeSnippetSession, same(first));
      expect(first.modeState.inSnippetMode, isTrue);
    });

    test(
      'merge forwards the awaited snapshot per selection (spread)',
      () async {
        final _GatedClipboard clipboard = _GatedClipboard(text: 'one\ntwo');
        final MonacoEditorController controller = _controller(
          clipboard: clipboard,
          readClipboardText: () => 'seam1\nseam2',
        );
        final SnippetSession first = controller.insertSnippet(
          r'${1:a}'
          '\n'
          r'${1:a}',
        );
        expect(controller.value, 'a\na');
        expect(first.modeState.inSnippetMode, isTrue);

        final SnippetSession? merged = await controller.insertSnippetAsync(
          r'$CLIPBOARD',
        );
        expect(merged, same(first));
        expect(controller.value, 'one\ntwo');
        expect(clipboard.readCount, 1);
      },
    );

    test('awaited snapshot > controller seam > host resolver', () async {
      final _GatedClipboard clipboard = _GatedClipboard(text: 'async-clip');
      final MonacoEditorController controller = _controller(
        clipboard: clipboard,
        readClipboardText: () => 'sync-seam',
      );
      await controller.insertSnippetAsync(
        r'$CLIPBOARD|$HOST_ONLY',
        resolver: _hostResolver,
      );
      expect(controller.value, 'async-clip|host-only');
      expect(clipboard.readCount, 1);
    });

    test('null, empty and read-error snapshots shadow the seam; host resolver '
        'or default fills the variable', () async {
      Future<void> check({
        String? text,
        bool throwOnRead = false,
        required String expected,
      }) async {
        final _GatedClipboard clipboard = _GatedClipboard(
          text: text,
          throwOnRead: throwOnRead,
        );
        final MonacoEditorController controller = _controller(
          clipboard: clipboard,
          readClipboardText: () => 'sync-seam',
        );
        await controller.insertSnippetAsync(
          r'$CLIPBOARD|$HOST_ONLY',
          resolver: _hostResolver,
        );
        expect(controller.value, expected);
        expect(clipboard.readCount, 1);
      }

      await check(text: null, expected: 'host-clip|host-only');
      await check(text: '', expected: 'host-clip|host-only');
      await check(throwOnRead: true, expected: 'host-clip|host-only');

      // Without a host resolver the built-ins stay unresolved: the default /
      // empty rendering applies instead of the shadowed sync seam.
      Future<void> checkDefault({
        String? text,
        bool throwOnRead = false,
      }) async {
        final _GatedClipboard clipboard = _GatedClipboard(
          text: text,
          throwOnRead: throwOnRead,
        );
        final MonacoEditorController controller = _controller(
          clipboard: clipboard,
          readClipboardText: () => 'sync-seam',
        );
        await controller.insertSnippetAsync(
          r'A${CLIPBOARD:fallback}B$CLIPBOARD',
        );
        expect(controller.value, 'AfallbackB');
        expect(clipboard.readCount, 1);
      }

      await checkDefault(text: null);
      await checkDefault(text: '');
      await checkDefault(throwOnRead: true);
    });

    test('aborts when the document value changes during the read', () async {
      final Completer<String?> gate = Completer<String?>();
      final _GatedClipboard clipboard = _GatedClipboard(gate: gate);
      final MonacoEditorController controller = _controller(
        clipboard: clipboard,
      );
      final Future<SnippetSession?> pending = controller.insertSnippetAsync(
        r'$CLIPBOARD',
      );
      expect(clipboard.readCount, 1);

      controller.applyTextInput(
        'typed',
        selectionAnchorOffset: 5,
        selectionExtentOffset: 5,
      );
      expect(controller.value, 'typed');
      gate.complete('clip');
      expect(await pending, isNull);
      expect(controller.value, 'typed');
      expect(controller.activeSnippetSession, isNull);
    });

    test('aborts when the primary caret moves during the read', () async {
      final Completer<String?> gate = Completer<String?>();
      final _GatedClipboard clipboard = _GatedClipboard(gate: gate);
      final MonacoEditorController controller = _controller(
        text: 'abc',
        clipboard: clipboard,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      final Future<SnippetSession?> pending = controller.insertSnippetAsync(
        r'$CLIPBOARD',
      );
      expect(clipboard.readCount, 1);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      gate.complete('clip');
      expect(await pending, isNull);
      expect(controller.value, 'abc');
      expect(controller.activeSnippetSession, isNull);
    });

    test('aborts quietly when disposed during the read', () async {
      final Completer<String?> gate = Completer<String?>();
      final _GatedClipboard clipboard = _GatedClipboard(gate: gate);
      final MonacoEditorController controller = _controller(
        clipboard: clipboard,
      );
      final Future<SnippetSession?> pending = controller.insertSnippetAsync(
        r'$CLIPBOARD',
      );
      controller.dispose();
      gate.complete('late');
      expect(await pending, isNull);
    });

    test('an explicit pre-read override skips the async read', () async {
      final _GatedClipboard clipboard = _GatedClipboard(text: 'async-clip');
      final MonacoEditorController controller = _controller(
        clipboard: clipboard,
        readClipboardText: () => 'sync-seam',
      );
      await controller.insertSnippetAsync(
        r'$CLIPBOARD',
        readClipboardText: () => 'pre-read',
      );
      expect(controller.value, 'pre-read');
      expect(clipboard.readCount, 0);

      // An explicit null pre-read shadows the seam without reading either.
      final _GatedClipboard nullClipboard = _GatedClipboard(text: 'async-clip');
      final MonacoEditorController nullController = _controller(
        clipboard: nullClipboard,
        readClipboardText: () => 'sync-seam',
      );
      await nullController.insertSnippetAsync(
        r'$CLIPBOARD',
        readClipboardText: () => null,
      );
      expect(nullController.value, '');
      expect(nullClipboard.readCount, 0);
    });

    test(
      r'a template without $CLIPBOARD inserts synchronously without reading',
      () async {
        final _GatedClipboard clipboard = _GatedClipboard();
        final MonacoEditorController controller = _controller(
          clipboard: clipboard,
        );
        final Future<SnippetSession?> pending = controller.insertSnippetAsync(
          r'plain ${1:x}$0',
        );
        // No await point was hit: the insertion is already applied.
        expect(controller.value, 'plain x');
        final SnippetSession? session = await pending;
        expect(clipboard.readCount, 0);
        expect(session, same(controller.activeSnippetSession));
        expect(session!.modeState.inSnippetMode, isTrue);
      },
    );
  });

  group('editor.action.insertSnippet command', () {
    test('awaits the clipboard and inserts after the read completes', () async {
      final Completer<String?> gate = Completer<String?>();
      final _GatedClipboard clipboard = _GatedClipboard(gate: gate);
      final MonacoEditorController controller = _controller(
        clipboard: clipboard,
      );
      final bool ran = controller.executeCommand(
        'editor.action.insertSnippet',
        <String, Object?>{'snippet': r'[$CLIPBOARD]'},
      );
      expect(ran, isTrue);
      expect(clipboard.readCount, 1);
      expect(controller.value, '');
      expect(controller.activeSnippetSession, isNull);

      gate.complete('from-command');
      await _flush();
      expect(controller.value, '[from-command]');
      expect(clipboard.readCount, 1);
    });

    test('the string argument form awaits too', () async {
      final _GatedClipboard clipboard = _GatedClipboard(text: 'string-clip');
      final MonacoEditorController controller = _controller(
        clipboard: clipboard,
      );
      expect(
        controller.executeCommand(
          'editor.action.insertSnippet',
          r'<$CLIPBOARD>',
        ),
        isTrue,
      );
      expect(clipboard.readCount, 1);
      await _flush();
      expect(controller.value, '<string-clip>');
    });

    test('merges into the active session after the async pre-read', () async {
      final Completer<String?> gate = Completer<String?>();
      final _GatedClipboard clipboard = _GatedClipboard(gate: gate);
      final MonacoEditorController controller = _controller(
        clipboard: clipboard,
      );
      expect(
        controller.executeCommand(
          'editor.action.insertSnippet',
          <String, Object?>{'snippet': r'(${1:x})'},
        ),
        isTrue,
      );
      expect(controller.value, '(x)');
      expect(clipboard.readCount, 0);
      final SnippetSession? first = controller.activeSnippetSession;
      expect(first, isNotNull);

      expect(
        controller.executeCommand(
          'editor.action.insertSnippet',
          <String, Object?>{'snippet': r'${1:$CLIPBOARD}'},
        ),
        isTrue,
      );
      expect(clipboard.readCount, 1);
      expect(controller.value, '(x)');

      gate.complete('merged');
      await _flush();
      expect(controller.value, '(merged)');
      expect(controller.activeSnippetSession, same(first));
      expect(first!.modeState.inSnippetMode, isTrue);
    });

    test(r'a template without $CLIPBOARD inserts synchronously and does not '
        'read', () {
      final _GatedClipboard clipboard = _GatedClipboard(text: 'unused');
      final MonacoEditorController controller = _controller(
        clipboard: clipboard,
      );
      expect(
        controller.executeCommand(
          'editor.action.insertSnippet',
          <String, Object?>{'snippet': r'plain ${1:x}$0'},
        ),
        isTrue,
      );
      expect(clipboard.readCount, 0);
      expect(controller.value, 'plain x');
      expect(controller.activeSnippetSession, isNotNull);
    });

    test('null snapshot shadows the controller seam; default and explicit '
        'variables still apply', () async {
      final _GatedClipboard clipboard = _GatedClipboard(text: null);
      final MonacoEditorController controller = _controller(
        clipboard: clipboard,
        readClipboardText: () => 'sync-seam',
      );
      expect(
        controller.executeCommand(
          'editor.action.insertSnippet',
          <String, Object?>{'snippet': r'A${CLIPBOARD:fallback}B$CLIPBOARD'},
        ),
        isTrue,
      );
      expect(clipboard.readCount, 1);
      await _flush();
      expect(controller.value, 'AfallbackB');

      final _GatedClipboard variablesClipboard = _GatedClipboard(text: null);
      final MonacoEditorController variablesController = _controller(
        clipboard: variablesClipboard,
      );
      expect(
        variablesController.executeCommand(
          'editor.action.insertSnippet',
          <String, Object?>{
            'snippet': r'$CLIPBOARD',
            'variables': <String, String>{'CLIPBOARD': 'map-clip'},
          },
        ),
        isTrue,
      );
      expect(variablesClipboard.readCount, 1);
      await _flush();
      expect(variablesController.value, 'map-clip');
    });

    test(r'a clipboard read error leaves $CLIPBOARD unresolved and does not '
        'throw', () async {
      final _GatedClipboard clipboard = _GatedClipboard(throwOnRead: true);
      final MonacoEditorController controller = _controller(
        clipboard: clipboard,
        readClipboardText: () => 'sync-seam',
      );
      expect(
        controller.executeCommand(
          'editor.action.insertSnippet',
          <String, Object?>{'snippet': r'A${CLIPBOARD:fallback}B$CLIPBOARD'},
        ),
        isTrue,
      );
      expect(clipboard.readCount, 1);
      await _flush();
      expect(controller.value, 'AfallbackB');
    });

    test('an invalid argument is a no-op and does not read', () {
      final _GatedClipboard clipboard = _GatedClipboard(text: 'unused');
      final MonacoEditorController controller = _controller(
        clipboard: clipboard,
      );
      expect(
        controller.executeCommand('editor.action.insertSnippet', 42),
        isTrue,
      );
      expect(
        controller.executeCommand(
          'editor.action.insertSnippet',
          <String, Object?>{
            'variables': <String, String>{'CLIPBOARD': 'map-clip'},
          },
        ),
        isTrue,
      );
      expect(clipboard.readCount, 0);
      expect(controller.value, '');
    });
  });
}
