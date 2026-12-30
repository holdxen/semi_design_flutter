// Sticky-model update scheduler wiring (MON-F-55 residual: upstream's
// `Delayer(300)` vs the port's former raw `Timer`).
//
// Upstream `src/vs/editor/contrib/stickyScroll/browser/stickyScrollModelProvider.ts`:
//
//  * `:49`  `private _updateScheduler: Delayer<StickyModel | null> =
//              this._register(new Delayer<StickyModel | null>(300));`
//  * `:89-96` `update()` first clears `_updateOperation`, whose dispose hook
//             runs `_cancelModelPromise()` **and** `_updateScheduler.cancel()`
//             — the in-flight provider query is cancelled *immediately*, not
//             when the delay elapses;
//  * `:98`  every path into the chain ends in
//           `return await this._updateScheduler.trigger(async () => {...})`
//           (trailing 300 ms debounce: re-trigger reschedules the single run);
//  * `:116-119` `.catch((error) => { onUnexpectedError(error); return null; })`
//               absorbs the delayer's cancellation;
//  * `:73-78` `dispose()` clears the operation and `super.dispose()` disposes
//             the registered scheduler (`Delayer.dispose()` = `cancel()`).
//
// The port mirrors those points with `_stickyUpdateScheduler`
// (`Delayer<void>(300)`) inside `SemiCodeEditor._scheduleStickyModelRefresh`
// / `_SemiCodeEditorState.dispose`, so the observable contract is:
//
//  * a content change cancels the in-flight query right away and starts one
//    delayed query 300 ms later;
//  * a content change *while* a refresh is pending reschedules that single
//    query instead of firing at the old deadline;
//  * disposing the editor cancels the armed delay (no live timer is left).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Widget _host(Widget child, {double width = 400, double height = 160}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

/// 30 lines: `class A {` (1) / `  void f() {` (2) / 25 statements / `  }` /
/// `}` — the outline model yields two scopes, so the widget has something to
/// re-resolve after every content change.
String _nestedText() {
  final List<String> lines = <String>['class A {', '  void f() {'];
  for (int i = 0; i < 25; i++) {
    lines.add('    s$i();');
  }
  lines.addAll(<String>['  }', '}', '']);
  return lines.join('\n');
}

/// Outline model: class (1..29) containing method (2..28).
List<DocumentSymbol> _outlineSymbols() => <DocumentSymbol>[
  DocumentSymbol(
    name: 'A',
    kind: 'class',
    range: Range(1, 1, 29, 1),
    selectionRange: Range(1, 1, 1, 9),
    children: <DocumentSymbol>[
      DocumentSymbol(
        name: 'f',
        kind: 'method',
        range: Range(2, 3, 28, 3),
        selectionRange: Range(2, 3, 2, 10),
      ),
    ],
  ),
];

/// One fold region covering the whole class, so the folding fallback renders a
/// single row while the outline model renders two.
const List<FoldingRegion> _singleOuterFold = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 29),
];

Finder _stickyRows() => find.byWidgetPredicate(
  (Widget widget) =>
      widget.key is ValueKey<String> &&
      RegExp(r'^monaco-sticky-line-\d+$')
          .hasMatch((widget.key! as ValueKey<String>).value),
);

class _EditorHarness {
  _EditorHarness(this.controller, this.scroll);

  final MonacoEditorController controller;
  final EditorScrollState scroll;
}

/// Auto-completing provider that counts queries and records the cancellation
/// token each query received.
class _RecordingSymbolProvider implements DocumentSymbolProvider {
  int calls = 0;
  final List<CancellationToken> tokens = <CancellationToken>[];

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    tokens.add(token);
    return _outlineSymbols();
  }
}

/// Provider whose results the test completes by hand, so an "in-flight" query
/// can be observed across a content change.
class _ControlledSymbolProvider implements DocumentSymbolProvider {
  int calls = 0;
  final List<CancellationToken> tokens = <CancellationToken>[];
  final List<Completer<List<DocumentSymbol>?>> pending =
      <Completer<List<DocumentSymbol>?>>[];

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) {
    calls++;
    tokens.add(token);
    final Completer<List<DocumentSymbol>?> completer =
        Completer<List<DocumentSymbol>?>();
    pending.add(completer);
    return completer.future;
  }

  void releaseAll() {
    for (final Completer<List<DocumentSymbol>?> completer in pending) {
      if (!completer.isCompleted) completer.complete(_outlineSymbols());
    }
  }
}

Future<_EditorHarness> _mount(
  WidgetTester tester, {
  required DocumentSymbolService symbols,
  List<FoldingRegion> folds = _singleOuterFold,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: _nestedText(),
    languageId: 'dart',
  );
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(controller.dispose);
  addTearDown(scroll.dispose);
  controller.options = MonacoEditorOptions(stickyScroll: true);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        scrollState: scroll,
        foldingRegions: folds,
        documentSymbolService: symbols,
      ),
    ),
  );
  await tester.pump();
  return _EditorHarness(controller, scroll);
}

/// Flushes the mount-time schedule (the explicit fold source re-schedules a
/// delayed refresh) so a test starts from an idle scheduler.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

void main() {
  testWidgets(
    'a content change cancels the in-flight provider query immediately, then '
    'the chain runs once after the 300 ms delay',
    (WidgetTester tester) async {
      final _ControlledSymbolProvider controlled = _ControlledSymbolProvider();
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: controlled,
      );
      final _EditorHarness harness = await _mount(tester, symbols: service);
      await _settle(tester);
      harness.scroll.setScrollPosition(top: 361);
      await tester.pump();
      expect(_stickyRows(), findsWidgets, reason: 'rows render while idle');
      expect(controlled.tokens, isNotEmpty);
      final CancellationToken inflight = controlled.tokens.last;
      expect(inflight.isCancelled, isFalse);
      final int queriesBefore = controlled.calls;

      // `onDidChangeModelContent` -> `_scheduleStickyModelRefresh()`
      // (`semi_code_editor.dart`), the port of
      // `stickyScrollModelProvider.ts:89-96`: clearing the previous update
      // operation cancels the in-flight model promise *before* the new 300 ms
      // delay starts.
      harness.controller.value = '${harness.controller.value}\n';
      await tester.pump();
      expect(
        inflight.isCancelled,
        isTrue,
        reason: 'update() cancels the running query synchronously '
            '(stickyScrollModelProvider.ts:90-96), not 300 ms later',
      );
      expect(
        controlled.calls,
        queriesBefore,
        reason: 'the new query is delayed, not started synchronously',
      );

      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(
        controlled.calls,
        queriesBefore + 1,
        reason: 'the update still lands exactly once after the delay',
      );
      expect(
        controlled.tokens.last.isCancelled,
        isFalse,
        reason: 'the fresh query owns a live token',
      );
      controlled.releaseAll();
      await tester.pump();
      expect(_stickyRows(), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a content change while a refresh is pending reschedules that single '
    'query (trailing 300 ms debounce)',
    (WidgetTester tester) async {
      final _RecordingSymbolProvider recording = _RecordingSymbolProvider();
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: recording,
      );
      final _EditorHarness harness = await _mount(tester, symbols: service);
      await _settle(tester);
      expect(recording.calls, 1);

      // First change at t=0 …
      harness.controller.value = '${harness.controller.value}a';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      // … second change at t=150: the first deadline (t=300) must not fire.
      harness.controller.value = '${harness.controller.value}b';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        recording.calls,
        1,
        reason: 'the replaced schedule must not run at its old deadline',
      );

      await tester.pump(const Duration(milliseconds: 150));
      expect(
        recording.calls,
        2,
        reason: 'exactly one query 300 ms after the *last* change',
      );

      await tester.pump(const Duration(milliseconds: 400));
      expect(recording.calls, 2, reason: 'never a duplicate run');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'disposing the editor with a refresh pending cancels the Delayer: no live '
    'timer is left behind',
    (WidgetTester tester) async {
      final _RecordingSymbolProvider recording = _RecordingSymbolProvider();
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: recording,
      );
      final _EditorHarness harness = await _mount(tester, symbols: service);
      await _settle(tester);
      expect(recording.calls, 1);

      // Arm the 300 ms delay …
      harness.controller.value = '${harness.controller.value}\n';
      await tester.pump();
      expect(recording.calls, 1);

      // … then unmount before it can fire. `flutter_test` fails the test with
      // "A Timer is still pending even after the widget tree was disposed."
      // (`packages/flutter_test/lib/src/binding.dart:2543`) if `dispose()`
      // left the `Delayer` timer armed; upstream disposes `_updateScheduler`
      // with the provider (`stickyScrollModelProvider.ts:73-78`).
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(recording.calls, 1, reason: 'no query may start after dispose');
    },
  );
}
