// Upstream-derived tests for the inlay-hint provider contract.
//
// Reference: `src/vs/editor/common/languages.ts` (`InlayHintKind`,
// `InlayHintLabelPart`, `InlayHint`, `InlayHintList`, `InlayHintsProvider`) and
// `src/vs/editor/contrib/inlayHints/browser/inlayHints.ts`
// (`InlayHintItem.resolve` / `_doResolve`, `InlayHintsFragments.create`,
// `InlayHintAnchor`, `asCommandLink`). VS Code has no
// `contrib/inlayHints/test` directory in the checked-out source, so the
// expectations below are derived from the upstream implementation.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart'
    show MonacoCommand;
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart'
    show ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// A provider that returns the given hints, optionally with a resolve result
/// and a change stream.
class _Provider implements InlayHintProvider, InlayHintResolveProvider {
  _Provider({
    this.hints = const <MonacoInlayHint>[],
    this.resolved,
    this.resolveThrows = false,

  });

  final List<MonacoInlayHint> hints;

  /// The hint `resolveInlayHint` answers with.
  final MonacoInlayHint? resolved;

  /// Whether `resolveInlayHint` throws (upstream keeps the item unresolved).
  final bool resolveThrows;

  int provideCalls = 0;
  int resolveCalls = 0;

  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    provideCalls++;
    return hints.isEmpty ? <MonacoInlayHint>[] : hints;
  }

  @override
  Future<MonacoInlayHint?> resolveInlayHint(
    MonacoInlayHint hint,
    CancellationToken token,
  ) async {
    resolveCalls++;
    if (resolveThrows) throw StateError('resolve failed');
    return resolved;
  }
}

class _ListProvider implements InlayHintProvider, InlayHintListProvider {
  _ListProvider(this.list);

  final InlayHintList list;
  int provideCalls = 0;

  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => list.hints;

  @override
  Future<InlayHintList?> provideInlayHintList(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    provideCalls++;
    return list;
  }
}

class _ChangeProvider implements InlayHintProvider, InlayHintChangeProvider {
  _ChangeProvider(this.hints);

  final List<MonacoInlayHint> hints;
  final StreamController<void> controller = StreamController<void>.broadcast();

  @override
  Stream<void> get onDidChangeInlayHints => controller.stream;

  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => hints;
}

class _Failing implements InlayHintProvider {
  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => throw StateError('provide failed');
}

MonacoInlayHint _hint(
  Position position, {
  String label = ': int',
  List<InlayHintLabelPart>? parts,
  InlayHintKind kind = InlayHintKind.other,
}) =>
    MonacoInlayHint(
      position: position,
      label: label,
      labelParts: parts,
      kind: kind,
    );

void main() {
  group('InlayHint model', () {
    test('a string label is normalised to a single part', () {
      final MonacoInlayHint hint = _hint(const Position(1, 4), label: ': int');
      expect(hint.label, ': int');
      expect(hint.parts, hasLength(1));
      expect(hint.parts.single.label, ': int');
      expect(hint.parts.single.tooltip, isNull);
      expect(hint.parts.single.command, isNull);
      expect(hint.hasTextEdits, isFalse);
    });

    test('label parts keep tooltip / command / location and the label joins', () {
      final MonacoInlayHint hint = _hint(
        const Position(1, 4),
        label: 'value-of: int',
        parts: <InlayHintLabelPart>[
          const InlayHintLabelPart(
            label: 'value-of',
            command: MonacoCommand(id: 'editor.action.showHover', title: 'Show'),
          ),
          const InlayHintLabelPart(label: ': int', tooltip: 'Type hint'),
        ],
      );
      expect(hint.label, 'value-of: int');
      expect(hint.parts, hasLength(2));
      expect(hint.parts.first.isLink, isTrue);
      expect(hint.parts.last.tooltip, 'Type hint');
      expect(hint.parts.last.isLink, isFalse);
      // `label` is the concatenation of the part labels, exactly what upstream
      // renders from `InlayHintLabelPart[]`.
      expect(hint.parts.map((InlayHintLabelPart p) => p.label).join(),
          hint.label);
    });

    test('kind and padding survive; the port default is padding on both sides', () {
      final MonacoInlayHint hint = _hint(
        const Position(1, 4),
        kind: InlayHintKind.parameter,
      );
      expect(hint.kind, InlayHintKind.parameter);
      expect(hint.paddingLeft, isTrue);
      expect(hint.paddingRight, isTrue);
      final MonacoInlayHint bare = MonacoInlayHint(
        position: const Position(1, 1),
        label: 'x',
        paddingLeft: false,
        paddingRight: false,
      );
      expect(bare.paddingLeft, isFalse);
      expect(bare.paddingRight, isFalse);
    });

    test('resolvedWith overlays tooltip/label/textEdits only', () {
      final MonacoInlayHint original = MonacoInlayHint(
        position: const Position(1, 4),
        label: ': int',
        kind: InlayHintKind.type,
        paddingLeft: false,
        paddingRight: false,
        tooltip: 'old tooltip',
      );
      final MonacoInlayHint resolved = original.resolvedWith(
        MonacoInlayHint(
          position: const Position(9, 9),
          label: ': string',
          tooltip: 'new tooltip',
          textEdits: <MonacoTextEdit>[
            MonacoTextEdit(range: Range(1, 4, 1, 4), newText: ': string'),
          ],
        ),
      );
      // 1:1 `_doResolve`: `label = newHint?.label ?? hint.label` (so the label
      // is replaced even by an equal-looking value), while position, kind and
      // padding are not part of the overlay.
      expect(resolved.label, ': string');
      expect(resolved.tooltip, 'new tooltip');
      expect(resolved.hasTextEdits, isTrue);
      expect(resolved.position, original.position);
      expect(resolved.kind, InlayHintKind.type);
      expect(resolved.paddingLeft, isFalse);
      expect(resolved.paddingRight, isFalse);
    });
  });

  group('InlayHintList', () {
    test('dispose runs its callback once', () {
      int disposals = 0;
      final InlayHintList list = InlayHintList(
        hints: <MonacoInlayHint>[_hint(const Position(1, 4))],
        onDispose: () => disposals++,
      );
      expect(list.isDisposed, isFalse);
      list.dispose();
      list.dispose();
      expect(list.isDisposed, isTrue);
      expect(disposals, 1);
    });
  });

  group('InlayHintItem.resolve', () {
    test('a provider without resolveInlayHint resolves nothing', () async {
      final InlayHintItem item = InlayHintItem(
        _hint(const Position(1, 4)),
        InlayHintAnchor(Range(1, 1, 1, 4), InlayHintAnchorDirection.after),
        _ListProvider(InlayHintList()),
      );
      final CancellationToken token = (CancellationTokenSource()..token).token;
      await item.resolve(token);
      expect(item.isResolved, isFalse);
      expect(item.hint.tooltip, isNull);
    });

    test('resolve fills tooltip/label/textEdits and marks the item resolved', () async {
      final _Provider provider = _Provider(
        resolved: const MonacoInlayHint(
          position: Position(1, 4),
          label: 'resolved',
          tooltip: 'from resolve',
        ),
      );
      final InlayHintItem item = InlayHintItem(
        _hint(const Position(1, 4)),
        InlayHintAnchor(
            Range(1, 1, 1, 4), InlayHintAnchorDirection.after),
        provider,
      );
      await item.resolve((CancellationTokenSource()..token).token);
      expect(provider.resolveCalls, 1);
      expect(item.isResolved, isTrue);
      expect(item.hint.label, 'resolved');
      expect(item.hint.tooltip, 'from resolve');

      // A resolved item is not resolved again (`if (!this._isResolved)`).
      await item.resolve((CancellationTokenSource()..token).token);
      expect(provider.resolveCalls, 1);
    });

    test('only the provider that produced the hint resolves it', () async {
      final _Provider resolver = _Provider(
        resolved: MonacoInlayHint(
            position: const Position(1, 4), label: 'one', tooltip: 'one'),
      );
      final _Provider other = _Provider(
        resolved: MonacoInlayHint(
            position: const Position(1, 4), label: 'two', tooltip: 'two'),
      );
      final InlayHintItem item = InlayHintItem(
        _hint(const Position(1, 4)),
        InlayHintAnchor(
            Range(1, 1, 1, 4), InlayHintAnchorDirection.after),
        resolver,
      );
      await item.resolve((CancellationTokenSource()..token).token);
      expect(resolver.resolveCalls, 1);
      expect(other.resolveCalls, 0);
      expect(item.hint.label, 'one');
    });

    test('a throwing resolve keeps the hint and leaves the item unresolved', () async {
      final _Provider provider = _Provider(resolveThrows: true);
      final InlayHintItem item = InlayHintItem(
        _hint(const Position(1, 4), label: 'original'),
        InlayHintAnchor(
            Range(1, 1, 1, 4), InlayHintAnchorDirection.after),
        provider,
      );
      await item.resolve((CancellationTokenSource()..token).token);
      expect(item.isResolved, isFalse);
      expect(item.hint.label, 'original');
      // `_isResolved = false` lets a later attempt try again.
      await item.resolve((CancellationTokenSource()..token).token);
      expect(provider.resolveCalls, 2);
    });

    test('concurrent resolves wait for the active one and re-check', () async {
      final Completer<MonacoInlayHint?> completer =
          Completer<MonacoInlayHint?>();
      final _SlowProvider provider = _SlowProvider(completer);
      final InlayHintItem item = InlayHintItem(
        _hint(const Position(1, 4)),
        InlayHintAnchor(
            Range(1, 1, 1, 4), InlayHintAnchorDirection.after),
        provider,
      );
      final CancellationToken token = (CancellationTokenSource()..token).token;
      final Future<void> first = item.resolve(token);
      final Future<void> second = item.resolve(token);
      completer.complete(
        const MonacoInlayHint(position: Position(1, 4), label: 'slow'),
      );
      await Future.wait(<Future<void>>[first, second]);
      // Upstream awaits `_currentResolve` and then retries; the retry sees
      // `_isResolved` and returns, so the provider is only asked once.
      expect(provider.resolveCalls, 1);
      expect(item.hint.label, 'slow');
    });
  });

  group('InlayHintsFragments', () {
    late MonacoEditorController controller;
    late CancellationToken token;

    setUp(() {
      controller = MonacoEditorController(text: 'var x', languageId: 'dart');
      token = (CancellationTokenSource()..token).token;
    });

    tearDown(() => controller.dispose());

    test('anchors to the word and picks the direction like upstream', () async {
      final _Provider provider = _Provider(hints: <MonacoInlayHint>[
        // Inside the word -> attached after the word start.
        _hint(const Position(1, 2), label: 'a'),
        // At the word start -> attached before the word.
        _hint(const Position(1, 1), label: 'b'),
      ]);
      final InlayHintsFragments fragments = await InlayHintsFragments.create(
        providers: <InlayHintProvider>[provider],
        model: controller.model,
        ranges: <Range>[Range(1, 1, 1, 6)],
        token: token,
      );
      addTearDown(fragments.dispose);
      expect(fragments.items, hasLength(2));
      final InlayHintItem first = fragments.items.first;
      expect(first.hint.label, 'b'); // sorted by position: column 1
      expect(first.anchor.direction, InlayHintAnchorDirection.before);
      expect(first.anchor.range.startLineNumber, 1);
      expect(first.anchor.range.startColumn, 1);
      expect(first.anchor.range.endColumn, 4); // word end of `var`
      final InlayHintItem second = fragments.items.last;
      expect(second.hint.label, 'a');
      expect(second.anchor.direction, InlayHintAnchorDirection.after);
      expect(second.anchor.range.startColumn, 1);
      expect(second.anchor.range.endColumn, 2); // the hint position
    });

    test('falls back to the token range, optionally supplied by the caller', () async {
      final MonacoEditorController spaced =
          MonacoEditorController(text: 'x +', languageId: 'dart');
      addTearDown(spaced.dispose);
      // `+` is a separator run, so there is no word at column 3; with no
      // tokenizer the whole line is one token (upstream `nullTokenize`).
      final _Provider provider =
          _Provider(hints: <MonacoInlayHint>[_hint(const Position(1, 3))]);
      final InlayHintsFragments wholeLine = await InlayHintsFragments.create(
        providers: <InlayHintProvider>[provider],
        model: spaced.model,
        ranges: <Range>[Range(1, 1, 1, 4)],
        token: token,
      );
      addTearDown(wholeLine.dispose);
      expect(wholeLine.items.single.anchor.direction,
          InlayHintAnchorDirection.after);
      expect(wholeLine.items.single.anchor.range.startColumn, 1);
      expect(wholeLine.items.single.anchor.range.endColumn, 3);

      // A one-character token whose start sits on the offset is widened to its
      // *leading* neighbour (upstream `if (start === offset && idx > 1)`), so
      // the anchor starts at column 2 instead of 3.
      final InlayHintsFragments tokenised = await InlayHintsFragments.create(
        providers: <InlayHintProvider>[provider],
        model: spaced.model,
        ranges: <Range>[Range(1, 1, 1, 4)],
        token: token,
        lineTokens: (int line) => const <TokenSpan>[
          TokenSpan(0, 1),
          TokenSpan(1, 2),
          TokenSpan(2, 3),
        ],
      );
      addTearDown(tokenised.dispose);
      expect(tokenised.items.single.anchor.range.startColumn, 2);
      expect(tokenised.items.single.anchor.range.endColumn, 3);
    });

    test('orders providers lowest priority first at equal positions', () async {
      // Upstream drains `registry.ordered(model).reverse()`, so the lowest
      // priority provider's hint comes first when positions are equal and the
      // stable position sort keeps that order.
      final _Provider high =
          _Provider(hints: <MonacoInlayHint>[_hint(const Position(1, 4), label: 'high')]);
      final _Provider low =
          _Provider(hints: <MonacoInlayHint>[_hint(const Position(1, 4), label: 'low')]);
      final InlayHintsFragments fragments = await InlayHintsFragments.create(
        providers: <InlayHintProvider>[high, low],
        model: controller.model,
        ranges: <Range>[Range(1, 1, 1, 6)],
        token: token,
      );
      addTearDown(fragments.dispose);
      expect(fragments.items.map((InlayHintItem i) => i.hint.label).toList(),
          <String>['low', 'high']);
    });

    test('keeps a list with no hints when the provider can change; disposes lists', () async {
      int disposes = 0;
      final InlayHintList emptyList =
          InlayHintList(onDispose: () => disposes++);
      final _ChangeProvider change = _ChangeProvider(<MonacoInlayHint>[]);
      final _ListProvider listProvider = _ListProvider(emptyList);
      final InlayHintsFragments fragments = await InlayHintsFragments.create(
        providers: <InlayHintProvider>[change, listProvider],
        model: controller.model,
        ranges: <Range>[Range(1, 1, 1, 6)],
        token: token,
      );
      // `if (result?.hints.length || provider.onDidChangeInlayHints)` — the
      // change-capable provider stays in the set even with an empty list.
      expect(fragments.provider, contains(change));
      expect(fragments.provider, isNot(contains(listProvider)));
      expect(disposes, 1); // the hint-less, change-less list was disposed early
      fragments.dispose();
      expect(disposes, 1); // already disposed; dispose() is idempotent
      await change.controller.close();
    });

    test('isolates a throwing provider', () async {
      final _Failing failing = _Failing();
      final _Provider ok =
          _Provider(hints: <MonacoInlayHint>[_hint(const Position(1, 4), label: 'ok')]);
      final InlayHintsFragments fragments = await InlayHintsFragments.create(
        providers: <InlayHintProvider>[failing, ok],
        model: controller.model,
        ranges: <Range>[Range(1, 1, 1, 6)],
        token: token,
      );
      addTearDown(fragments.dispose);
      expect(fragments.items.single.hint.label, 'ok');
    });

    test('a cancelled token cancels the create pass', () async {
      final CancellationToken cancelled = (CancellationTokenSource()..cancel())
          .token;
      expect(
        () => InlayHintsFragments.create(
          providers: <InlayHintProvider>[_Provider()],
          model: controller.model,
          ranges: <Range>[Range(1, 1, 1, 6)],
          token: cancelled,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('anchors use the validated position', () async {
      final _Provider provider = _Provider(hints: <MonacoInlayHint>[
        _hint(const Position(999, 999), label: 'clamped'),
      ]);
      final InlayHintsFragments fragments = await InlayHintsFragments.create(
        providers: <InlayHintProvider>[provider],
        model: controller.model,
        ranges: <Range>[Range(1, 1, 1, 6)],
        token: token,
      );
      addTearDown(fragments.dispose);
      // `const position = model.validatePosition(hint.position)` only feeds the
      // anchor; the hint keeps its original position (upstream neither clamps
      // nor writes back `hint.position`).
      expect(fragments.items.single.hint.position.lineNumber, 999);
      expect(fragments.items.single.anchor.range.startLineNumber, 1);
      expect(fragments.items.single.anchor.range.endColumn, 6);
    });
  });

  group('service refresh and legacy merge', () {
    test('listenForChanges forwards provider events and cancels', () async {
      final InlayHintService service = InlayHintService();
      final _ChangeProvider provider = _ChangeProvider(<MonacoInlayHint>[]);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      int notifications = 0;
      final MonacoDisposable disposable = service.listenForChanges(
        languageId: 'dart',
        listener: () => notifications++,
      );
      provider.controller.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(notifications, 1);
      disposable();
      provider.controller.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(notifications, 1);
      await provider.controller.close();
    });

    test('provideHints keeps the priority-first merge order', () async {
      final InlayHintService service = InlayHintService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(
            hints: <MonacoInlayHint>[_hint(const Position(1, 4), label: 'low')]),
        priority: 1,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(
            hints: <MonacoInlayHint>[_hint(const Position(1, 4), label: 'high')]),
        priority: 5,
      );
      final MonacoEditorController controller =
          MonacoEditorController(text: 'var x', languageId: 'dart');
      addTearDown(controller.dispose);
      final List<MonacoInlayHint> hints = await service.provideHints(
        controller: controller,
        range: Range(1, 1, 1, 6),
      );
      expect(hints.map((MonacoInlayHint h) => h.label), <String>['high', 'low']);
    });

    test('provideFragments reads the registry in priority order', () async {
      final InlayHintService service = InlayHintService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _ChangeProvider(
            <MonacoInlayHint>[_hint(const Position(1, 4), label: 'low')]),
        priority: 1,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _ChangeProvider(
            <MonacoInlayHint>[_hint(const Position(1, 4), label: 'high')]),
        priority: 5,
      );
      final MonacoEditorController controller =
          MonacoEditorController(text: 'var x', languageId: 'dart');
      addTearDown(controller.dispose);
      final InlayHintsFragments fragments = await service.provideFragments(
        controller: controller,
        ranges: <Range>[Range(1, 1, 1, 6)],
      );
      addTearDown(fragments.dispose);
      // `registry.ordered(model).reverse()` -> the lower priority provider is
      // drained first, so its hint leads at the same position.
      expect(fragments.items.map((InlayHintItem i) => i.hint.label).toList(),
          <String>['low', 'high']);
      for (final InlayHintProvider provider in fragments.provider) {
        if (provider is InlayHintChangeProvider) {
          await ((provider as _ChangeProvider).controller.close());
        }
      }
    });
  });

  group('accepting a hint', () {
    test('textEdits become EditOperation.replace operations', () {
      final MonacoInlayHint hint = MonacoInlayHint(
        position: const Position(1, 4),
        label: ': string',
        textEdits: <MonacoTextEdit>[
          MonacoTextEdit(range: Range(1, 4, 1, 4), newText: ': string'),
        ],
      );
      final List<ValidAnnotatedEditOperation> operations =
          inlayHintTextEditOperations(hint);
      expect(operations, hasLength(1));
      final ValidAnnotatedEditOperation operation = operations.single;
      expect(operation.range.startColumn, 4);
      expect(operation.range.endColumn, 4);
      expect(operation.text, ': string');
      expect(operation.forceMoveMarkers, isFalse);
      expect(operation.isAutoWhitespaceEdit, isFalse);
      expect(operation.isTracked, isFalse);
    });

    test('applying the operations mutates the model as one batch', () {
      final Document document = Document.create('var x');
      addTearDown(document.dispose);
      final List<ValidAnnotatedEditOperation> operations =
          inlayHintTextEditOperations(MonacoInlayHint(
        position: const Position(1, 4),
        label: ': string',
        textEdits: <MonacoTextEdit>[
          MonacoTextEdit(range: Range(1, 4, 1, 4), newText: ': string'),
        ],
      ));
      document.applyEdits(operations);
      expect(document.getLineContent(1), 'var: string x');
    });
  });

  group('asCommandLink', () {
    test('emits the command uri shape', () {
      expect(
        asCommandLink(const MonacoCommand(id: 'a.b', title: 'AB')),
        'command:a.b',
      );
      // `URI.from({scheme: 'command', path: id, query: encodeURIComponent(...)})`
      // stringifies as `command:<id>?<encoded JSON array>`.
      expect(
        asCommandLink(const MonacoCommand(
          id: 'a.b',
          title: 'AB',
          arguments: <Object?>['x', 1, true],
        )),
        'command:a.b?${Uri.encodeComponent('["x",1,true]')}',
      );
    });
  });
}

class _SlowProvider implements InlayHintProvider, InlayHintResolveProvider {
  _SlowProvider(this.completer);

  final Completer<MonacoInlayHint?> completer;
  int resolveCalls = 0;

  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => <MonacoInlayHint>[];

  @override
  Future<MonacoInlayHint?> resolveInlayHint(
    MonacoInlayHint hint,
    CancellationToken token,
  ) {
    resolveCalls++;
    return completer.future;
  }
}
