// Upstream-derived tests for MON-F-25's `SymbolNavigationService`.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/contrib/gotoSymbol/browser/symbolNavigation.ts:32-180`:
//       - `ctxHasSymbols` = RawContextKey `hasSymbols`
//         (`"Whether there are symbol locations that can be navigated via
//         keyboard-only."`), the precondition of
//         `editor.gotoNextSymbolFromResult` (F12) and the `when` of
//         `editor.gotoNextSymbolFromResult.cancel` (Escape);
//       - `SymbolNavigationService.put(anchor)`: `anchor.parent.parent` is the
//         model, `references.length <= 1` resets, otherwise `_currentModel` /
//         `_currentIdx` are stored, `hasSymbols` is set and `_showMessage` runs;
//       - `revealNext(source)`: `_currentIdx += 1; %= length`; opens
//         `references[_currentIdx]` with the selection collapsed to the range
//         start, ignoring editor changes while the open is in flight;
//       - `_showMessage`: `"Symbol {0} of {1}, {2} for next"` when
//         `lookupKeybinding('editor.gotoNextSymbolFromResult')` exists, else
//         `"Symbol {0} of {1}"`;
//       - the `EditorState` + `put` listener: after cursor/content changes,
//         reset unless the active editor's uri and position are covered by a
//         reference (`reference.uri == model.uri` and
//         `Range.containsPosition(reference.range, position)`);
//       - `reset()`: resets the context key, closes the message, clears model
//         and index.
//   * `src/vs/editor/contrib/gotoSymbol/browser/goToCommands.ts:177-205`:
//         `SymbolNavigationAction._onResult` calls `symbolNavService.put(next)`
//         only for `gotoLocation === 'goto'`.
//   * Upstream has no `revealPrevious` (only `revealNext`); previous/next over
//     the references is `goToPreviousReference`/`goToNextReference`
//     (`referencesController.ts`), modelled by
//     `ReferencePeekController.nextOrPrevious`.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/references_model.dart';
import 'package:semi_design_flutter/src/monaco/language/symbol_navigation.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// A reference at `(line, 1)..(line, 5)`.
ReferenceLocation _ref(String uri, int line) =>
    ReferenceLocation(uri: uri, range: Range(line, 1, line, 5));

ReferencesModel _model(List<(String, int)> refs) =>
    ReferencesModel(<ReferenceLocation>[
      for (final (String uri, int line) in refs) _ref(uri, line),
    ], 'Definitions');

Position _pos(int line, int column) => Position(line, column);

void main() {
  group('context keys and status messages (symbolNavigation.ts)', () {
    test(
      'hasSymbols is the upstream context key; the service publishes it when '
      'put enables the walk',
      () {
        expect(hasSymbolsContextKey, 'hasSymbols');
        expect(
          symbolNavigationNextCommandId,
          'editor.gotoNextSymbolFromResult',
        );
        expect(
          symbolNavigationCancelCommandId,
          'editor.gotoNextSymbolFromResult.cancel',
        );
        final ReferencesModel model = _model(<(String, int)>[
          ('file:///a.dart', 1),
          ('file:///a.dart', 2),
          ('file:///b.dart', 1),
        ]);
        addTearDown(model.dispose);
        final List<Map<String, Object?>> contextEvents =
            <Map<String, Object?>>[];
        final List<String?> statusEvents = <String?>[];
        final List<String> keybindingLookups = <String>[];
        final SymbolNavigationService service = SymbolNavigationService(
          openReference: (OneReference reference) async {},
          onContextKeysChanged: contextEvents.add,
          onStatusMessageChanged: statusEvents.add,
          keybindingLabel: (String commandId) {
            keybindingLookups.add(commandId);
            return 'F12';
          },
        );
        expect(service.hasSymbols, isFalse);
        expect(service.contextKeys, <String, Object?>{'hasSymbols': false});

        // `put(anchor)` at index 1 of 3.
        service.put(model.references[1]);
        expect(service.hasSymbols, isTrue);
        expect(service.currentModel, same(model));
        expect(service.locations, same(model.references));
        expect(service.currentIndex, 1);
        expect(service.currentReference, same(model.references[1]));
        expect(service.contextKeys, <String, Object?>{'hasSymbols': true});
        expect(contextEvents, <Map<String, Object?>>[
          <String, Object?>{'hasSymbols': true},
        ]);
        // `_showMessage`: `_currentIdx + 1` → "Symbol 2 of 3, F12 for next".
        expect(service.statusMessage, 'Symbol 2 of 3, F12 for next');
        expect(statusEvents, <String?>['Symbol 2 of 3, F12 for next']);
        expect(keybindingLookups, <String>['editor.gotoNextSymbolFromResult']);
      },
    );

    test('without the gotoNextSymbolFromResult keybinding the status message '
        'is the bare "Symbol {0} of {1}" form', () {
      // `_showMessage`: `const kb = this._keybindingService.lookupKeybinding(
      // 'editor.gotoNextSymbolFromResult');` — the label is only part of the
      // message when that binding exists.
      final ReferencesModel model = _model(<(String, int)>[
        ('file:///a.dart', 1),
        ('file:///a.dart', 2),
      ]);
      addTearDown(model.dispose);
      final List<String?> statusEvents = <String?>[];
      final SymbolNavigationService service = SymbolNavigationService(
        openReference: (OneReference reference) async {},
        onStatusMessageChanged: statusEvents.add,
      );
      service.put(model.references.first);
      expect(service.statusMessage, 'Symbol 1 of 2');
      expect(statusEvents, <String?>['Symbol 1 of 2']);
    });

    test('put on a model with at most one reference resets an active walk '
        'instead of enabling navigation', () {
      // `if (refModel.references.length <= 1) { this.reset(); return; }`.
      final ReferencesModel multi = _model(<(String, int)>[
        ('file:///a.dart', 1),
        ('file:///b.dart', 1),
      ]);
      addTearDown(multi.dispose);
      final ReferencesModel single = _model(<(String, int)>[
        ('file:///a.dart', 1),
      ]);
      addTearDown(single.dispose);
      final List<Map<String, Object?>> contextEvents = <Map<String, Object?>>[];
      final List<String?> statusEvents = <String?>[];
      final SymbolNavigationService service = SymbolNavigationService(
        openReference: (OneReference reference) async {},
        onContextKeysChanged: contextEvents.add,
        onStatusMessageChanged: statusEvents.add,
        keybindingLabel: (String commandId) => null,
      );

      service.put(multi.references.first);
      expect(service.hasSymbols, isTrue);
      expect(statusEvents, <String?>['Symbol 1 of 2']);

      service.put(single.references.single);
      expect(service.hasSymbols, isFalse);
      expect(service.currentModel, isNull);
      expect(service.currentIndex, -1);
      expect(service.currentReference, isNull);
      expect(service.locations, isEmpty);
      expect(service.statusMessage, isNull);
      expect(contextEvents, <Map<String, Object?>>[
        <String, Object?>{'hasSymbols': true},
        <String, Object?>{'hasSymbols': false},
      ]);
      expect(statusEvents, <String?>['Symbol 1 of 2', null]);

      // A fresh service never enabled by a single-reference result also
      // reports hasSymbols false (nothing was navigable).
      final SymbolNavigationService fresh = SymbolNavigationService(
        openReference: (OneReference reference) async {},
        keybindingLabel: (String commandId) => null,
      );
      fresh.put(single.references.single);
      expect(fresh.hasSymbols, isFalse);
      expect(fresh.statusMessage, isNull);
    });

    test(
      'put replaces the active walk in place without resetting hasSymbols',
      () {
        final ReferencesModel model = _model(<(String, int)>[
          ('file:///a.dart', 1),
          ('file:///a.dart', 2),
          ('file:///b.dart', 1),
        ]);
        addTearDown(model.dispose);
        final List<Map<String, Object?>> contextEvents =
            <Map<String, Object?>>[];
        final List<String?> statusEvents = <String?>[];
        final SymbolNavigationService service = SymbolNavigationService(
          openReference: (OneReference reference) async {},
          onContextKeysChanged: contextEvents.add,
          onStatusMessageChanged: statusEvents.add,
          keybindingLabel: (String commandId) => 'F12',
        );
        service.put(model.references[0]);
        service.put(model.references[2]);
        expect(service.hasSymbols, isTrue);
        expect(service.currentIndex, 2);
        expect(service.currentReference, same(model.references[2]));
        // `hasSymbols` was already true: the context key does not change again.
        expect(contextEvents, <Map<String, Object?>>[
          <String, Object?>{'hasSymbols': true},
        ]);
        // Each `put` runs `_showMessage` again.
        expect(statusEvents, <String?>[
          'Symbol 1 of 3, F12 for next',
          'Symbol 3 of 3, F12 for next',
        ]);
      },
    );
  });

  group('revealNext (editor.gotoNextSymbolFromResult handler)', () {
    test('advances through every reference and wraps modulo the count, '
        're-showing the status after each step', () async {
      // `_currentIdx += 1; _currentIdx %= references.length;`
      final ReferencesModel model = _model(<(String, int)>[
        ('file:///a.dart', 1),
        ('file:///a.dart', 2),
        ('file:///b.dart', 1),
      ]);
      addTearDown(model.dispose);
      final List<OneReference> opened = <OneReference>[];
      final List<String?> statusEvents = <String?>[];
      final SymbolNavigationService service = SymbolNavigationService(
        openReference: (OneReference reference) async {
          opened.add(reference);
        },
        onStatusMessageChanged: statusEvents.add,
        keybindingLabel: (String commandId) => 'F12',
      );
      service.put(model.references[0]);
      expect(service.currentIndex, 0);

      await service.revealNext();
      expect(opened, <OneReference>[model.references[1]]);
      expect(service.currentIndex, 1);
      expect(service.currentReference, same(model.references[1]));
      expect(service.statusMessage, 'Symbol 2 of 3, F12 for next');

      await service.revealNext();
      expect(opened, <OneReference>[model.references[1], model.references[2]]);
      expect(service.currentIndex, 2);
      expect(service.statusMessage, 'Symbol 3 of 3, F12 for next');

      // Wraps back to index 0 (`3 % 3 == 0`).
      await service.revealNext();
      expect(opened.last, same(model.references[0]));
      expect(service.currentIndex, 0);
      expect(service.currentReference, same(model.references[0]));
      expect(service.statusMessage, 'Symbol 1 of 3, F12 for next');

      expect(statusEvents, <String?>[
        'Symbol 1 of 3, F12 for next',
        'Symbol 2 of 3, F12 for next',
        'Symbol 3 of 3, F12 for next',
        'Symbol 1 of 3, F12 for next',
      ]);
    });

    test('without an active model revealNext completes immediately and calls '
        'nothing', () async {
      final List<OneReference> opened = <OneReference>[];
      final List<String?> statusEvents = <String?>[];
      final SymbolNavigationService service = SymbolNavigationService(
        openReference: (OneReference reference) async {
          opened.add(reference);
        },
        onStatusMessageChanged: statusEvents.add,
      );
      await service.revealNext();
      expect(opened, isEmpty);
      expect(statusEvents, isEmpty);
      expect(service.hasSymbols, isFalse);
      expect(service.currentIndex, -1);
    });

    test('reset and cancel clear the walk, close the message, and are '
        'idempotent', () async {
      // `reset()`: `_ctxHasSymbols.reset(); ... _currentMessage?.close();
      // _currentModel = undefined; _currentIdx = -1;`.
      final ReferencesModel model = _model(<(String, int)>[
        ('file:///a.dart', 1),
        ('file:///a.dart', 2),
      ]);
      addTearDown(model.dispose);
      final List<Map<String, Object?>> contextEvents = <Map<String, Object?>>[];
      final List<String?> statusEvents = <String?>[];
      int opens = 0;
      final SymbolNavigationService service = SymbolNavigationService(
        openReference: (OneReference reference) async {
          opens++;
        },
        onContextKeysChanged: contextEvents.add,
        onStatusMessageChanged: statusEvents.add,
        keybindingLabel: (String commandId) => 'F12',
      );
      service.put(model.references.first);
      await service.revealNext();
      expect(service.currentIndex, 1);

      service.reset();
      expect(service.hasSymbols, isFalse);
      expect(service.currentModel, isNull);
      expect(service.currentIndex, -1);
      expect(service.currentReference, isNull);
      expect(service.locations, isEmpty);
      expect(service.statusMessage, isNull);
      expect(contextEvents, <Map<String, Object?>>[
        <String, Object?>{'hasSymbols': true},
        <String, Object?>{'hasSymbols': false},
      ]);
      expect(statusEvents, <String?>[
        'Symbol 1 of 2, F12 for next',
        'Symbol 2 of 2, F12 for next',
        null,
      ]);

      // A second reset is a no-op: no extra context or status callbacks.
      service.reset();
      expect(contextEvents, hasLength(2));
      expect(statusEvents, hasLength(3));

      // `editor.gotoNextSymbolFromResult.cancel` handler calls `reset()`.
      service.put(model.references.first);
      service.cancel();
      expect(service.hasSymbols, isFalse);
      expect(service.statusMessage, isNull);
      expect(opens, 1); // revealNext before reset; cancel never opens
    });

    test('a failing open still releases _ignoreEditorChange and leaves the '
        'walk active until the editor moves', () async {
      // `return this._editorService.openCodeEditor(...).finally(() =>
      // { this._ignoreEditorChange = false; });`
      final ReferencesModel model = _model(<(String, int)>[
        ('file:///a.dart', 1),
        ('file:///a.dart', 2),
      ]);
      addTearDown(model.dispose);
      final SymbolNavigationService service = SymbolNavigationService(
        openReference: (OneReference reference) async {
          throw StateError('open failed');
        },
        keybindingLabel: (String commandId) => 'F12',
      );
      service.put(model.references.first);
      await expectLater(service.revealNext(), throwsA(isA<StateError>()));
      expect(service.ignoreEditorChange, isFalse);
      // Upstream keeps the model after a failed open; only an editor change
      // outside the references (or reset) clears it.
      expect(service.hasSymbols, isTrue);
      expect(service.currentIndex, 1);
      expect(service.statusMessage, 'Symbol 2 of 2, F12 for next');
      expect(
        service.handleEditorChange(
          uri: 'file:///other.dart',
          position: _pos(1, 1),
        ),
        isFalse,
      );
      expect(service.hasSymbols, isFalse);
    });
  });

  group('editor state listener (EditorState + put onDidChange)', () {
    test('keeps the walk while the active cursor is inside a reference of the '
        'same resource, resets once it leaves', () {
      final ReferencesModel model = _model(<(String, int)>[
        ('file:///a.dart', 1),
        ('file:///a.dart', 5),
        ('file:///b.dart', 1),
      ]);
      addTearDown(model.dispose);
      final List<Map<String, Object?>> contextEvents = <Map<String, Object?>>[];
      final List<String?> statusEvents = <String?>[];
      final SymbolNavigationService service = SymbolNavigationService(
        openReference: (OneReference reference) async {},
        onContextKeysChanged: contextEvents.add,
        onStatusMessageChanged: statusEvents.add,
        keybindingLabel: (String commandId) => 'F12',
      );
      service.put(model.references.first);

      // Start, interior and end column of a.dart:1 (range 1,1..1,5) are all
      // `Range.containsPosition` (inclusive ends).
      expect(
        service.handleEditorChange(uri: 'file:///a.dart', position: _pos(1, 1)),
        isTrue,
      );
      expect(
        service.handleEditorChange(uri: 'file:///a.dart', position: _pos(1, 3)),
        isTrue,
      );
      expect(
        service.handleEditorChange(uri: 'file:///a.dart', position: _pos(1, 5)),
        isTrue,
      );
      // a.dart:5 is the second reference of the same file.
      expect(
        service.handleEditorChange(uri: 'file:///a.dart', position: _pos(5, 2)),
        isTrue,
      );
      // b.dart:1 is a reference in the other file.
      expect(
        service.handleEditorChange(uri: 'file:///b.dart', position: _pos(1, 1)),
        isTrue,
      );
      expect(service.hasSymbols, isTrue);
      expect(contextEvents, hasLength(1));

      // A cursor between the two a.dart references is not covered.
      expect(
        service.handleEditorChange(uri: 'file:///a.dart', position: _pos(3, 1)),
        isFalse,
      );
      expect(service.hasSymbols, isFalse);
      expect(service.statusMessage, isNull);
      expect(contextEvents, <Map<String, Object?>>[
        <String, Object?>{'hasSymbols': true},
        <String, Object?>{'hasSymbols': false},
      ]);
      expect(statusEvents.last, isNull);

      // A reference range in another resource: b.dart:1 is covered, b.dart:2
      // is not.
      service.put(model.references.first);
      expect(
        service.handleEditorChange(uri: 'file:///b.dart', position: _pos(2, 1)),
        isFalse,
      );
      expect(service.hasSymbols, isFalse);
    });

    test('an uncovered resource resets; a null uri or position keeps the walk '
        '(upstream returns early)', () {
      final ReferencesModel model = _model(<(String, int)>[
        ('file:///a.dart', 1),
        ('file:///b.dart', 1),
      ]);
      addTearDown(model.dispose);
      final SymbolNavigationService service = SymbolNavigationService(
        openReference: (OneReference reference) async {},
      );
      service.put(model.references.first);
      // `if (!editor) return; const model = editor.getModel();
      // const position = editor.getPosition(); if (!model || !position) return;`
      expect(
        service.handleEditorChange(uri: null, position: _pos(1, 1)),
        isTrue,
      );
      expect(
        service.handleEditorChange(uri: 'file:///a.dart', position: null),
        isTrue,
      );
      expect(service.hasSymbols, isTrue);

      expect(
        service.handleEditorChange(uri: 'file:///c.dart', position: _pos(1, 1)),
        isFalse,
      );
      expect(service.hasSymbols, isFalse);

      // Once reset, further editor changes are no-ops (`_currentState` was
      // disposed) and never call reset again.
      final List<Map<String, Object?>> contextEvents = <Map<String, Object?>>[];
      final SymbolNavigationService fresh = SymbolNavigationService(
        openReference: (OneReference reference) async {},
        onContextKeysChanged: contextEvents.add,
      );
      expect(
        fresh.handleEditorChange(uri: 'file:///a.dart', position: _pos(1, 1)),
        isFalse,
      );
      expect(contextEvents, isEmpty);
    });

    test('revealNext ignores editor changes while the open is in flight, and '
        'stops ignoring once it completes', () async {
      final ReferencesModel model = _model(<(String, int)>[
        ('file:///a.dart', 1),
        ('file:///a.dart', 2),
      ]);
      addTearDown(model.dispose);
      final Completer<void> open = Completer<void>();
      final SymbolNavigationService service = SymbolNavigationService(
        openReference: (OneReference reference) => open.future,
        keybindingLabel: (String commandId) => 'F12',
      );
      service.put(model.references.first);
      final Future<void> pending = service.revealNext();
      expect(service.ignoreEditorChange, isTrue);

      // A cursor change while `openCodeEditor` runs must not reset the walk
      // (`if (this._ignoreEditorChange) return;`).
      expect(
        service.handleEditorChange(
          uri: 'file:///elsewhere.dart',
          position: _pos(7, 1),
        ),
        isTrue,
      );
      expect(service.hasSymbols, isTrue);
      expect(service.currentIndex, 1);

      open.complete();
      await pending;
      expect(service.ignoreEditorChange, isFalse);
      // After `.finally(() => this._ignoreEditorChange = false)` the same
      // uncovered cursor change resets.
      expect(
        service.handleEditorChange(
          uri: 'file:///elsewhere.dart',
          position: _pos(7, 1),
        ),
        isFalse,
      );
      expect(service.hasSymbols, isFalse);
    });
  });
}
