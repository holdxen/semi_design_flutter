// Upstream-derived tests for the label-part `location` hover data
// (the `(3)` branch of `InlayHintsHover.computeAsync`).
//
// Reference (`bfbf12b35b9`):
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsHover.ts` —
//    `_resolveInlayHintLabelPartHover`: early return without `part.location`,
//    model reference for `location.uri`, early return when
//    `hoverProvider.has(model)` is false, then
//    `getHoverProviderResultsAsAsyncIterable(hoverProvider, model,
//    new Position(range.startLineNumber, range.startColumn), token)`; a result
//    is emitted when `!isEmptyMarkdownString(item.hover.contents)` as
//    `new MarkdownHover(this, part.item.anchor.range, item.hover.contents,
//    false, 2 + item.ordinal)`;
//  * `computeAsync` awaits `part.item.resolve(token)` before emitting and
//    stops when the token was cancelled.
import 'dart:async' show Completer;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart'
    show MonacoMultiCursorModifier;
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart'
    show MonacoCommand;
import 'package:semi_design_flutter/src/monaco/language/hover.dart'
    show MonacoHoverPart;
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint_hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken, CancellationTokenSource;
import 'package:semi_design_flutter/src/monaco/language/navigation.dart'
    show MonacoLocation;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _NullProvider implements InlayHintProvider {
  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => const <MonacoInlayHint>[];
}

/// Resolves every hint by returning [resolved] (upstream `resolveInlayHint`).
class _ResolvingProvider
    implements InlayHintProvider, InlayHintResolveProvider {
  _ResolvingProvider(this.resolved);

  final MonacoInlayHint? resolved;
  int calls = 0;

  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => const <MonacoInlayHint>[];

  @override
  Future<MonacoInlayHint?> resolveInlayHint(
    MonacoInlayHint hint,
    CancellationToken token,
  ) async {
    calls++;
    return resolved;
  }
}

final Range _anchorRange = Range(1, 1, 1, 4);

MonacoLocation _location() =>
    MonacoLocation(range: Range(1, 1, 1, 2), uri: 'file:///target.dart');

InlayHintItem _item({
  String label = ': int',
  List<InlayHintLabelPart>? labelParts,
  String? tooltip,
  InlayHintProvider? provider,
}) => InlayHintItem(
  MonacoInlayHint(
    position: const Position(1, 4),
    label: label,
    labelParts: labelParts,
    tooltip: tooltip,
  ),
  InlayHintAnchor(_anchorRange, InlayHintAnchorDirection.after),
  provider ?? _NullProvider(),
);

InlayHintItem _locationItem({InlayHintProvider? provider}) => _item(
  label: 'go: int',
  labelParts: <InlayHintLabelPart>[
    InlayHintLabelPart(
      label: 'go',
      location: _location(),
      command: const MonacoCommand(id: 'a.b', title: 'AB'),
    ),
    const InlayHintLabelPart(label: ': int'),
  ],
  provider: provider,
);

/// The location-hover rows: ordinals `2 + item.ordinal`, below the link hint's
/// fixed `10000` (and above the item/part tooltip ordinals 0 and 1).
List<MonacoHoverPart> _hoverParts(List<MonacoHoverPart> parts) => parts
    .where((MonacoHoverPart p) => p.ordinal >= 2 && p.ordinal < 10000)
    .toList();

void main() {
  group('computeParts label location hover results', () {
    test('emits `2 + result.ordinal` for each non-empty result', () {
      final InlayHintItem item = _locationItem();
      final List<MonacoHoverPart> parts = InlayHintsHover.computeParts(
        part: RenderedInlayHintLabelPart(item, 0),
        multiCursorModifier: MonacoMultiCursorModifier.altKey,
        isMacintosh: true,
        labelLocationHoverResults: const <InlayHintLocationHover>[
          InlayHintLocationHover(contents: 'doc one', ordinal: 0),
          InlayHintLocationHover(contents: 'doc two', ordinal: 5),
          InlayHintLocationHover(contents: '', ordinal: 7),
          InlayHintLocationHover(contents: 'doc three', ordinal: 2),
        ],
      );
      // The link hint is still emitted first (`10000`).
      expect(parts, hasLength(4));
      expect(
        parts[0].contents,
        'Go to Definition (cmd + click), '
        'right click for more',
      );
      expect(parts[0].ordinal, InlayHintsHover.linkHintOrdinal);
      final List<MonacoHoverPart> locationParts = _hoverParts(parts);
      expect(
        locationParts.map((MonacoHoverPart p) => p.contents).toList(),
        <String>['doc one', 'doc two', 'doc three'],
      );
      // `2 + item.ordinal`, not `2 + list index`.
      expect(
        locationParts.map((MonacoHoverPart p) => p.ordinal).toList(),
        <int>[2, 7, 4],
      );
      for (final MonacoHoverPart part in locationParts) {
        expect(part.range, _anchorRange);
      }
    });

    test(
      'legacy string contents keep `2 + index` and combine with results',
      () {
        final InlayHintItem item = _locationItem();
        final List<MonacoHoverPart> parts = InlayHintsHover.computeParts(
          part: RenderedInlayHintLabelPart(item, 0),
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: true,
          labelLocationHovers: const <String>['legacy one', 'legacy two'],
          labelLocationHoverResults: const <InlayHintLocationHover>[
            InlayHintLocationHover(contents: 'provider result', ordinal: 5),
          ],
        );
        final List<MonacoHoverPart> locationParts = _hoverParts(parts);
        expect(
          locationParts.map((MonacoHoverPart p) => p.contents).toList(),
          <String>['legacy one', 'legacy two', 'provider result'],
        );
        expect(
          locationParts.map((MonacoHoverPart p) => p.ordinal).toList(),
          <int>[2, 3, 7],
        );
      },
    );

    test('labelLocationHoverParts mirrors the `(3)` branch', () {
      final InlayHintItem item = _locationItem();
      final RenderedInlayHintLabelPart part = RenderedInlayHintLabelPart(
        item,
        0,
      );
      final List<MonacoHoverPart> parts =
          InlayHintsHover.labelLocationHoverParts(
            part: part,
            results: const <InlayHintLocationHover>[
              InlayHintLocationHover(contents: 'doc', ordinal: 4),
              InlayHintLocationHover(contents: '', ordinal: 9),
            ],
          );
      expect(parts, hasLength(1));
      expect(parts.single.contents, 'doc');
      expect(parts.single.ordinal, 6);
      expect(parts.single.range, item.anchor.range);
    });
  });

  group('resolveLabelPartLocationHovers', () {
    test('a part without a location never calls the resolver', () async {
      int calls = 0;
      final InlayHintItem item = _item();
      final List<InlayHintLocationHover> result =
          await InlayHintsHover.resolveLabelPartLocationHovers(
            part: RenderedInlayHintLabelPart(item, 0),
            resolver: (MonacoLocation location, CancellationToken token) async {
              calls++;
              return const <InlayHintLocationHover>[];
            },
          );
      expect(calls, 0);
      expect(result, isEmpty);
    });

    test(
      'queries the location exactly as upstream and filters empties',
      () async {
        final InlayHintItem item = _locationItem();
        MonacoLocation? seenLocation;
        CancellationToken? seenToken;
        final CancellationTokenSource cts = CancellationTokenSource();
        addTearDown(cts.dispose);
        final List<InlayHintLocationHover> result =
            await InlayHintsHover.resolveLabelPartLocationHovers(
              part: RenderedInlayHintLabelPart(item, 0),
              resolver:
                  (MonacoLocation location, CancellationToken token) async {
                    seenLocation = location;
                    seenToken = token;
                    return const <InlayHintLocationHover>[
                      InlayHintLocationHover(contents: 'doc', ordinal: 0),
                      InlayHintLocationHover(contents: '', ordinal: 1),
                      InlayHintLocationHover(contents: 'more', ordinal: 3),
                    ];
                  },
              token: cts.token,
            );
        expect(seenLocation, isNotNull);
        expect(seenLocation!.uri, 'file:///target.dart');
        expect(seenLocation!.range, Range(1, 1, 1, 2));
        expect(seenToken, same(cts.token));
        expect(
          result.map((InlayHintLocationHover h) => h.contents).toList(),
          <String>['doc', 'more'],
        );
      },
    );

    test(
      'no hover provider (empty result) yields no location hovers',
      () async {
        final InlayHintItem item = _locationItem();
        final List<InlayHintLocationHover> result =
            await InlayHintsHover.resolveLabelPartLocationHovers(
              part: RenderedInlayHintLabelPart(item, 0),
              resolver: (
                MonacoLocation location,
                CancellationToken token,
              ) async => const <InlayHintLocationHover>[],
            );
        expect(result, isEmpty);
      },
    );

    test('a throwing resolver loses only the location hovers', () async {
      final InlayHintItem item = _locationItem();
      final List<InlayHintLocationHover> result =
          await InlayHintsHover.resolveLabelPartLocationHovers(
            part: RenderedInlayHintLabelPart(item, 0),
            resolver: (
              MonacoLocation location,
              CancellationToken token,
            ) async => throw StateError('resolver failed'),
          );
      expect(result, isEmpty);
    });

    test('a cancelled token does not call the resolver', () async {
      int calls = 0;
      final InlayHintItem item = _locationItem();
      final CancellationTokenSource cts = CancellationTokenSource()..cancel();
      addTearDown(cts.dispose);
      final List<InlayHintLocationHover> result =
          await InlayHintsHover.resolveLabelPartLocationHovers(
            part: RenderedInlayHintLabelPart(item, 0),
            resolver: (MonacoLocation location, CancellationToken token) async {
              calls++;
              return const <InlayHintLocationHover>[
                InlayHintLocationHover(contents: 'doc', ordinal: 0),
              ];
            },
            token: cts.token,
          );
      expect(calls, 0);
      expect(result, isEmpty);
    });
  });

  group('computePartsAsync', () {
    test(
      'resolves the item first, then emits location hovers as 2 + ordinal',
      () async {
        final InlayHintItem item = _locationItem();
        final List<MonacoHoverPart> parts =
            await InlayHintsHover.computePartsAsync(
              part: RenderedInlayHintLabelPart(item, 0),
              multiCursorModifier: MonacoMultiCursorModifier.altKey,
              isMacintosh: true,
              resolveLabelLocationHovers:
                  (MonacoLocation location, CancellationToken token) async =>
                      const <InlayHintLocationHover>[
                        InlayHintLocationHover(contents: 'doc one', ordinal: 0),
                        InlayHintLocationHover(contents: 'doc two', ordinal: 4),
                      ],
            );
        final List<MonacoHoverPart> locationParts = _hoverParts(parts);
        expect(
          locationParts.map((MonacoHoverPart p) => p.contents).toList(),
          <String>['doc one', 'doc two'],
        );
        expect(
          locationParts.map((MonacoHoverPart p) => p.ordinal).toList(),
          <int>[2, 6],
        );
        expect(
          parts.map((MonacoHoverPart p) => p.ordinal).toList(),
          containsAll(<int>[InlayHintsHover.linkHintOrdinal, 2, 6]),
        );
      },
    );

    test('awaits part.item.resolve before building the hover parts', () async {
      final InlayHintItem item = _item(
        provider: _ResolvingProvider(
          const MonacoInlayHint(
            position: Position(1, 4),
            label: ': int',
            tooltip: 'resolved tip',
          ),
        ),
      );
      // Not resolved yet: the synchronous parts only carry the old tooltip.
      expect(item.isResolved, isFalse);
      final List<MonacoHoverPart> parts =
          await InlayHintsHover.computePartsAsync(
            part: RenderedInlayHintLabelPart(item, 0),
            multiCursorModifier: MonacoMultiCursorModifier.altKey,
            isMacintosh: true,
          );
      expect(item.isResolved, isTrue);
      expect(parts.single.contents, 'resolved tip');
      expect(parts.single.ordinal, InlayHintsHover.itemTooltipOrdinal);
    });

    test('without a resolver only the synchronous parts are emitted', () async {
      final InlayHintItem item = _locationItem();
      final List<MonacoHoverPart> parts =
          await InlayHintsHover.computePartsAsync(
            part: RenderedInlayHintLabelPart(item, 0),
            multiCursorModifier: MonacoMultiCursorModifier.altKey,
            isMacintosh: true,
          );
      expect(parts.map((MonacoHoverPart p) => p.ordinal).toList(), <int>[
        InlayHintsHover.linkHintOrdinal,
      ]);
    });

    test('a part without a location never calls the resolver', () async {
      int calls = 0;
      final InlayHintItem item = _item(tooltip: 'hint tip');
      final List<MonacoHoverPart> parts =
          await InlayHintsHover.computePartsAsync(
            part: RenderedInlayHintLabelPart(item, 0),
            multiCursorModifier: MonacoMultiCursorModifier.altKey,
            isMacintosh: true,
            resolveLabelLocationHovers:
                (MonacoLocation location, CancellationToken token) async {
                  calls++;
                  return const <InlayHintLocationHover>[];
                },
          );
      expect(calls, 0);
      expect(parts.single.contents, 'hint tip');
    });

    test('a throwing resolver keeps the synchronous hover rows', () async {
      final InlayHintItem item = _locationItem();
      final List<MonacoHoverPart> parts =
          await InlayHintsHover.computePartsAsync(
            part: RenderedInlayHintLabelPart(item, 0),
            multiCursorModifier: MonacoMultiCursorModifier.altKey,
            isMacintosh: true,
            resolveLabelLocationHovers: (
              MonacoLocation location,
              CancellationToken token,
            ) async => throw StateError('resolver failed'),
          );
      expect(parts.map((MonacoHoverPart p) => p.contents).toList(), <String>[
        'Go to Definition (cmd + click), right click for more',
      ]);
      expect(parts.single.ordinal, InlayHintsHover.linkHintOrdinal);
    });

    test(
      'a pre-cancelled token yields no parts and skips the resolver',
      () async {
        int calls = 0;
        final InlayHintItem item = _locationItem();
        final CancellationTokenSource cts = CancellationTokenSource()..cancel();
        addTearDown(cts.dispose);
        final List<MonacoHoverPart> parts =
            await InlayHintsHover.computePartsAsync(
              part: RenderedInlayHintLabelPart(item, 0),
              multiCursorModifier: MonacoMultiCursorModifier.altKey,
              isMacintosh: true,
              resolveLabelLocationHovers:
                  (MonacoLocation location, CancellationToken token) async {
                    calls++;
                    return const <InlayHintLocationHover>[
                      InlayHintLocationHover(contents: 'doc', ordinal: 0),
                    ];
                  },
              token: cts.token,
            );
        expect(parts, isEmpty);
        expect(calls, 0);
      },
    );

    test('cancellation while resolving drops the whole hover', () async {
      final InlayHintItem item = _locationItem();
      final CancellationTokenSource cts = CancellationTokenSource();
      addTearDown(cts.dispose);
      final Completer<List<InlayHintLocationHover>> pending =
          Completer<List<InlayHintLocationHover>>();
      final Future<List<MonacoHoverPart>> future =
          InlayHintsHover.computePartsAsync(
            part: RenderedInlayHintLabelPart(item, 0),
            multiCursorModifier: MonacoMultiCursorModifier.altKey,
            isMacintosh: true,
            resolveLabelLocationHovers: (
              MonacoLocation location,
              CancellationToken token,
            ) => pending.future,
            token: cts.token,
          );
      // Let the resolver get called, then cancel before it completes.
      await Future<void>.delayed(Duration.zero);
      cts.cancel();
      pending.complete(const <InlayHintLocationHover>[
        InlayHintLocationHover(contents: 'doc', ordinal: 0),
      ]);
      expect(await future, isEmpty);
    });

    test('passes the caller token to the resolver', () async {
      final InlayHintItem item = _locationItem();
      final CancellationTokenSource cts = CancellationTokenSource();
      addTearDown(cts.dispose);
      CancellationToken? seen;
      await InlayHintsHover.computePartsAsync(
        part: RenderedInlayHintLabelPart(item, 0),
        multiCursorModifier: MonacoMultiCursorModifier.altKey,
        isMacintosh: true,
        resolveLabelLocationHovers:
            (MonacoLocation location, CancellationToken token) async {
              seen = token;
              return const <InlayHintLocationHover>[];
            },
        token: cts.token,
      );
      expect(seen, same(cts.token));
    });
  });
}
