// Hover verbosity actions (MON-F-27, upstream `contrib/hover`).
//
// Expectations in this file are derived from upstream, not from the port:
// - `src/vs/editor/common/languages.ts`:
//   `HoverContext { verbosityRequest? }`,
//   `HoverVerbosityRequest { verbosityDelta; previousHover }`,
//   `Hover { canIncreaseVerbosity?; canDecreaseVerbosity? }`,
//   `HoverProvider.provideHover(model, position, token, context?)`.
// - `src/vs/editor/contrib/hover/browser/markdownHoverParticipant.ts`:
//   `HoverSource.supportsVerbosityAction` gates the action on the hover flags,
//   `_fetchHover` starts at `+1`/`-1`, cancels the ongoing operation for the
//   same provider and adds its delta, and passes
//   `{ verbosityDelta, previousHover }` where `previousHover` is the provider's
//   own previous result; `updateMarkdownHoverPartVerbosityLevel` replaces only
//   the targeted part (keeping its range/ordinal) and `_updateRenderedHoverPart`
//   re-renders it. A failing provider yields `undefined`; a `null` result is
//   ignored.
// - `src/vs/editor/contrib/hover/browser/hoverActions.ts`:
//   `editor.action.showHover` / `editor.action.showDefinitionPreviewHover`
//   only show the hover at the cursor; they do not carry a verbosity delta.
import 'dart:async' show Completer;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

typedef _VerbosityResult = Future<MonacoHover?> Function(
  MonacoHoverContext context,
);

class _VerboseProvider implements HoverVerbosityProvider {
  _VerboseProvider({
    this.range,
    this.canIncrease = true,
    this.canDecrease = true,
    this.onVerbosity,
  });

  final Range? range;
  final bool canIncrease;
  final bool canDecrease;
  final _VerbosityResult? onVerbosity;

  final List<MonacoHoverContext> requests = <MonacoHoverContext>[];
  int baseCalls = 0;
  MonacoHover? baseResult;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    baseCalls++;
    return baseResult = MonacoHover(
      contents: 'short',
      range: range,
      canIncreaseVerbosity: canIncrease,
      canDecreaseVerbosity: canDecrease,
    );
  }

  @override
  Future<MonacoHover?> provideHoverWithVerbosity(
    Document model,
    Position position,
    CancellationToken token,
    MonacoHoverContext context,
  ) async {
    requests.add(context);
    final _VerbosityResult? handler = onVerbosity;
    if (handler != null) return handler(context);
    final int delta = context.verbosityRequest!.verbosityDelta;
    return MonacoHover(
      contents: delta > 0 ? 'detailed' : 'concise',
      // A different range on purpose: upstream keeps the rendered part's
      // original range (`initialHoverPart.range`), not the new result's.
      range: Range(2, 1, 2, 2),
      canIncreaseVerbosity: canIncrease,
      canDecreaseVerbosity: canDecrease,
    );
  }
}

class _PlainProvider implements HoverProvider {
  _PlainProvider(this.contents);

  final String contents;
  int calls = 0;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    return MonacoHover(contents: contents);
  }
}

({HoverService service, MonacoEditorController controller}) _createEditor({
  required List<HoverProvider> providers,
}) {
  final HoverService service = HoverService();
  for (int i = 0; i < providers.length; i++) {
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      // Later registrations get a lower priority so the first list entry
      // stays first, like the provider order the widget renders.
      provider: providers[i],
      priority: providers.length - i,
    );
  }
  final MonacoEditorController controller = MonacoEditorController(
    text: 'abc',
    languageId: 'dart',
  );
  addTearDown(controller.dispose);
  return (service: service, controller: controller);
}

Future<MonacoHover?> _initialHover(
  HoverService service,
  MonacoEditorController controller,
) => service.provideHover(
  controller: controller,
  position: const Position(1, 2),
);

void main() {
  group('hover verbosity contract', () {
    test('a provider result exposes its verbosity capabilities', () async {
      final _VerboseProvider provider = _VerboseProvider();
      final ({HoverService service, MonacoEditorController controller}) editor =
          _createEditor(providers: <HoverProvider>[provider]);
      final MonacoHover? hover = await _initialHover(
        editor.service,
        editor.controller,
      );
      expect(hover, isNotNull);
      expect(hover!.canIncreaseVerbosity, isTrue);
      expect(hover.canDecreaseVerbosity, isTrue);
      expect(hover.parts.single.canIncreaseVerbosity, isTrue);
      expect(hover.parts.single.canDecreaseVerbosity, isTrue);
      expect(hover.parts.single.provider, same(provider));
      expect(
        hover.parts.single.supportsVerbosityAction(
          MonacoHoverVerbosityAction.increase,
        ),
        isTrue,
      );
    });

    test('merged hover ORs capabilities across providers', () async {
      final _VerboseProvider verbose = _VerboseProvider(canDecrease: false);
      final _PlainProvider plain = _PlainProvider('other');
      final ({HoverService service, MonacoEditorController controller}) editor =
          _createEditor(providers: <HoverProvider>[verbose, plain]);
      final MonacoHover? hover = await _initialHover(
        editor.service,
        editor.controller,
      );
      expect(hover!.contents, 'short\n\n---\n\nother');
      expect(hover.canIncreaseVerbosity, isTrue);
      expect(hover.canDecreaseVerbosity, isFalse);
      expect(hover.parts[1].canIncreaseVerbosity, isFalse);
      expect(
        editor.service.supportsVerbosityAction(
          hover,
          MonacoHoverVerbosityAction.decrease,
          partIndex: 0,
        ),
        isFalse,
      );
      expect(
        editor.service.supportsVerbosityAction(
          hover,
          MonacoHoverVerbosityAction.increase,
          partIndex: 1,
        ),
        isFalse,
      );
    });
  });

  group('HoverService.updateHoverVerbosityLevel', () {
    test(
      'an increase request carries delta +1 and the previous provider hover',
      () async {
        final _VerboseProvider provider = _VerboseProvider();
        final ({HoverService service, MonacoEditorController controller})
        editor = _createEditor(providers: <HoverProvider>[provider]);
        final MonacoHover hover = (await _initialHover(
          editor.service,
          editor.controller,
        ))!;

        final MonacoHover? next = await editor.service
            .updateHoverVerbosityLevel(
              controller: editor.controller,
              position: const Position(1, 2),
              hover: hover,
              action: MonacoHoverVerbosityAction.increase,
            );

        final MonacoHoverVerbosityRequest request =
            provider.requests.single.verbosityRequest!;
        expect(request.verbosityDelta, 1);
        // `HoverSource.hover`: the provider's own result, not the merged hover.
        expect(request.previousHover.contents, 'short');
        // `HoverSource.hover` is the provider's own result object.
        expect(request.previousHover, same(provider.baseResult));
        expect(request.previousHover.parts, isEmpty);
        expect(request.previousHover.canIncreaseVerbosity, isTrue);
        expect(
          provider.baseCalls,
          1,
          reason: 'the base hover is not re-requested',
        );

        expect(next, isNotNull);
        expect(next!.contents, 'detailed');
        expect(next.parts.single.contents, 'detailed');
        expect(next.parts.single.ordinal, hover.parts.single.ordinal);
        expect(next.parts.single.range, hover.parts.single.range);
        expect(next.parts.single.provider, same(provider));
      },
    );

    test('a decrease request carries delta -1', () async {
      final _VerboseProvider provider = _VerboseProvider();
      final ({HoverService service, MonacoEditorController controller}) editor =
          _createEditor(providers: <HoverProvider>[provider]);
      final MonacoHover hover = (await _initialHover(
        editor.service,
        editor.controller,
      ))!;

      final MonacoHover? next = await editor.service.updateHoverVerbosityLevel(
        controller: editor.controller,
        position: const Position(1, 2),
        hover: hover,
        action: MonacoHoverVerbosityAction.decrease,
      );
      expect(provider.requests.single.verbosityRequest!.verbosityDelta, -1);
      expect(next!.contents, 'concise');
    });

    test('the replacement keeps the original part range', () async {
      final _VerboseProvider provider = _VerboseProvider(
        range: Range(1, 3, 1, 6),
      );
      final ({HoverService service, MonacoEditorController controller}) editor =
          _createEditor(providers: <HoverProvider>[provider]);
      final MonacoHover hover = (await _initialHover(
        editor.service,
        editor.controller,
      ))!;
      expect(hover.parts.single.range, Range(1, 3, 1, 6));
      expect(hover.highlightRange, Range(1, 3, 1, 6));

      final MonacoHover? next = await editor.service.updateHoverVerbosityLevel(
        controller: editor.controller,
        position: const Position(1, 2),
        hover: hover,
        action: MonacoHoverVerbosityAction.increase,
      );
      final MonacoHoverVerbosityRequest request =
          provider.requests.single.verbosityRequest!;
      expect(request.previousHover.range, Range(1, 3, 1, 6));
      expect(next, isNotNull);
      // `initialHoverPart.range` wins over `newHover.range`.
      expect(next!.parts.single.range, Range(1, 3, 1, 6));
      expect(next.highlightRange, Range(1, 3, 1, 6));
    });

    test(
      'only the targeted part is replaced; the other parts are merged back',
      () async {
        final _VerboseProvider verbose = _VerboseProvider();
        final _PlainProvider plain = _PlainProvider('other');
        final ({HoverService service, MonacoEditorController controller})
        editor = _createEditor(providers: <HoverProvider>[verbose, plain]);
        final MonacoHover hover = (await _initialHover(
          editor.service,
          editor.controller,
        ))!;
        expect(hover.parts, hasLength(2));

        final MonacoHover? next = await editor.service
            .updateHoverVerbosityLevel(
              controller: editor.controller,
              position: const Position(1, 2),
              hover: hover,
              action: MonacoHoverVerbosityAction.increase,
              partIndex: 0,
            );
        expect(next!.contents, 'detailed\n\n---\n\nother');
        expect(next.parts, hasLength(2));
        expect(next.parts[0].ordinal, 0);
        expect(next.parts[1].contents, 'other');
        expect(next.parts[1].ordinal, 1);
        expect(
          identical(next.parts[1], hover.parts[1]),
          isTrue,
          reason: 'untouched parts keep their identity',
        );
      },
    );

    test(
      'the part provider receives the previous hover of that part only',
      () async {
        final _PlainProvider plain = _PlainProvider('first');
        final _VerboseProvider verbose = _VerboseProvider();
        final ({HoverService service, MonacoEditorController controller})
        editor = _createEditor(providers: <HoverProvider>[plain, verbose]);
        final MonacoHover hover = (await _initialHover(
          editor.service,
          editor.controller,
        ))!;

        await editor.service.updateHoverVerbosityLevel(
          controller: editor.controller,
          position: const Position(1, 2),
          hover: hover,
          action: MonacoHoverVerbosityAction.increase,
          partIndex: 1,
        );
        final MonacoHoverVerbosityRequest request =
            verbose.requests.single.verbosityRequest!;
        expect(request.verbosityDelta, 1);
        expect(request.previousHover.contents, 'short');
        // `HoverSource.hover` is the provider's own result object.
        expect(request.previousHover, same(verbose.baseResult));
        expect(request.previousHover.parts, isEmpty);
        expect(verbose.baseCalls, 1);
        expect(plain.calls, 1);
      },
    );

    test('a plain HoverProvider never sees a delta', () async {
      final _PlainProvider plain = _PlainProvider('plain');
      final ({HoverService service, MonacoEditorController controller}) editor =
          _createEditor(providers: <HoverProvider>[plain]);
      final MonacoHover hover = (await _initialHover(
        editor.service,
        editor.controller,
      ))!;
      expect(hover.canIncreaseVerbosity, isFalse);

      final MonacoHover? next = await editor.service.updateHoverVerbosityLevel(
        controller: editor.controller,
        position: const Position(1, 2),
        hover: hover,
        action: MonacoHoverVerbosityAction.increase,
      );
      expect(next, isNull);
      expect(plain.calls, 1, reason: 'only the initial request ran');
    });

    test(
      'the capability flag gates the action before any provider call',
      () async {
        final _VerboseProvider provider = _VerboseProvider(canIncrease: false);
        final ({HoverService service, MonacoEditorController controller})
        editor = _createEditor(providers: <HoverProvider>[provider]);
        final MonacoHover hover = (await _initialHover(
          editor.service,
          editor.controller,
        ))!;
        expect(hover.canIncreaseVerbosity, isFalse);
        expect(hover.canDecreaseVerbosity, isTrue);

        final MonacoHover? next = await editor.service
            .updateHoverVerbosityLevel(
              controller: editor.controller,
              position: const Position(1, 2),
              hover: hover,
              action: MonacoHoverVerbosityAction.increase,
            );
        expect(next, isNull);
        expect(provider.requests, isEmpty);
      },
    );

    test(
      'a failing or invalid verbosity result leaves the hover untouched',
      () async {
        final _VerboseProvider provider = _VerboseProvider(
          onVerbosity: (MonacoHoverContext context) async {
            throw StateError('verbosity failed');
          },
        );
        final ({HoverService service, MonacoEditorController controller})
        editor = _createEditor(providers: <HoverProvider>[provider]);
        final MonacoHover hover = (await _initialHover(
          editor.service,
          editor.controller,
        ))!;

        final MonacoHover? failed = await editor.service
            .updateHoverVerbosityLevel(
              controller: editor.controller,
              position: const Position(1, 2),
              hover: hover,
              action: MonacoHoverVerbosityAction.increase,
            );
        expect(failed, isNull);

        final _VerboseProvider empty = _VerboseProvider(
          onVerbosity: (MonacoHoverContext context) async =>
              const MonacoHover(contents: ''),
        );
        final ({HoverService service, MonacoEditorController controller})
        second = _createEditor(providers: <HoverProvider>[empty]);
        final MonacoHover secondHover = (await _initialHover(
          second.service,
          second.controller,
        ))!;
        final MonacoHover? emptyResult = await second.service
            .updateHoverVerbosityLevel(
              controller: second.controller,
              position: const Position(1, 2),
              hover: secondHover,
              action: MonacoHoverVerbosityAction.increase,
            );
        expect(emptyResult, isNull);
      },
    );

    test('a null verbosity result is ignored', () async {
      final _VerboseProvider provider = _VerboseProvider(
        onVerbosity: (MonacoHoverContext context) async => null,
      );
      final ({HoverService service, MonacoEditorController controller}) editor =
          _createEditor(providers: <HoverProvider>[provider]);
      final MonacoHover hover = (await _initialHover(
        editor.service,
        editor.controller,
      ))!;

      final MonacoHover? next = await editor.service.updateHoverVerbosityLevel(
        controller: editor.controller,
        position: const Position(1, 2),
        hover: hover,
        action: MonacoHoverVerbosityAction.increase,
      );
      expect(next, isNull);
    });

    test(
      'an out-of-range part index or a part-less hover is ignored',
      () async {
        final _VerboseProvider provider = _VerboseProvider();
        final ({HoverService service, MonacoEditorController controller})
        editor = _createEditor(providers: <HoverProvider>[provider]);
        final MonacoHover hover = (await _initialHover(
          editor.service,
          editor.controller,
        ))!;

        expect(
          await editor.service.updateHoverVerbosityLevel(
            controller: editor.controller,
            position: const Position(1, 2),
            hover: hover,
            action: MonacoHoverVerbosityAction.increase,
            partIndex: 4,
          ),
          isNull,
        );
        expect(provider.requests, isEmpty);

        const MonacoHover hostHover = MonacoHover(
          contents: 'host',
          canIncreaseVerbosity: true,
        );
        expect(
          await editor.service.updateHoverVerbosityLevel(
            controller: editor.controller,
            position: const Position(1, 2),
            hover: hostHover,
            action: MonacoHoverVerbosityAction.increase,
          ),
          isNull,
        );
      },
    );

    test('a superseded request cancels the old operation and accumulates deltas', () async {
      final Completer<MonacoHover?> first = Completer<MonacoHover?>();
      final Completer<MonacoHover?> second = Completer<MonacoHover?>();
      int hovers = 0;
      final _VerboseProvider provider = _VerboseProvider(
        onVerbosity: (MonacoHoverContext context) {
          // `_fetchHover` stores one ongoing operation per provider; the first
          // pending call is cancelled by the second.
          return (hovers++ == 0 ? first : second).future;
        },
      );
      final ({HoverService service, MonacoEditorController controller}) editor =
          _createEditor(providers: <HoverProvider>[provider]);
      final MonacoHover hover = (await _initialHover(
        editor.service,
        editor.controller,
      ))!;

      final Future<MonacoHover?> firstResult = editor.service
          .updateHoverVerbosityLevel(
            controller: editor.controller,
            position: const Position(1, 2),
            hover: hover,
            action: MonacoHoverVerbosityAction.increase,
          );
      expect(
        provider.requests.single.verbosityRequest!.verbosityDelta,
        1,
        reason: 'the first request starts at +1',
      );
      final Future<MonacoHover?> secondResult = editor.service
          .updateHoverVerbosityLevel(
            controller: editor.controller,
            position: const Position(1, 2),
            hover: hover,
            action: MonacoHoverVerbosityAction.increase,
          );
      expect(
        provider.requests.map(
          (MonacoHoverContext context) =>
              context.verbosityRequest!.verbosityDelta,
        ),
        <int>[1, 2],
        reason: 'the superseded operation delta is added',
      );

      first.complete(const MonacoHover(contents: 'first'));
      second.complete(const MonacoHover(contents: 'second'));
      // The first operation was cancelled, so its result is dropped even
      // though the provider resolved it.
      expect(await firstResult, isNull);
      final MonacoHover? winner = await secondResult;
      expect(winner!.contents, 'second');
      expect(winner.parts.single.contents, 'second');
    });

    test(
      'a completed operation is not accumulated by the next request',
      () async {
        final _VerboseProvider provider = _VerboseProvider();
        final ({HoverService service, MonacoEditorController controller})
        editor = _createEditor(providers: <HoverProvider>[provider]);
        final MonacoHover hover = (await _initialHover(
          editor.service,
          editor.controller,
        ))!;

        final MonacoHover? first = await editor.service
            .updateHoverVerbosityLevel(
              controller: editor.controller,
              position: const Position(1, 2),
              hover: hover,
              action: MonacoHoverVerbosityAction.increase,
            );
        final MonacoHover? second = await editor.service
            .updateHoverVerbosityLevel(
              controller: editor.controller,
              position: const Position(1, 2),
              hover: first!,
              action: MonacoHoverVerbosityAction.increase,
            );
        expect(
          provider.requests.map(
            (MonacoHoverContext context) =>
                context.verbosityRequest!.verbosityDelta,
          ),
          <int>[1, 1],
        );
        expect(second!.contents, 'detailed');
      },
    );
  });
}
