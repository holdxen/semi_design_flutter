// batch932 — replay of tool/ts2dart/_batch932_truth.json, recorded from the
// real `rename.ts` `RenameSkeleton.resolveRenameLocation` and
// `_provideRenameEdits`.
//
// The Dart side drives the **real port** and compares every field.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/cancellation.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart' show URI;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/language_feature_registry.dart'
    show ILanguageFeatureModel, LanguageFeatureRegistry;
import 'package:semi_design_flutter/src/monaco/editor/contrib/rename/browser/rename.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch932_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _FakeModel implements ILanguageFeatureModel {
  _FakeModel({this.word});

  final Map<String, Object?>? word;

  @override
  URI get uri => URI.parse('file:///a.ts');

  @override
  String getLanguageId() => 'plaintext';

  @override
  bool isTooLargeForSyncing() => false;

  @override
  bool get isForSimpleWidget => false;

  Object? getWordAtPosition(Position position) => word;
}

/// Builds a registry whose `ordered` returns [providers] directly.
class _FakeRegistry extends Fake
    implements LanguageFeatureRegistry<IRenameProvider> {
  _FakeRegistry(this.providers);

  final List<IRenameProvider> providers;

  @override
  List<IRenameProvider> ordered(ILanguageFeatureModel model,
          [bool recursive = false]) =>
      providers;
}

class _FakeProvider implements IRenameProvider {
  _FakeProvider({
    this.location,
    this.hasResolve = true,
    this.edits,
    this.editsReject,
    this.editsNull = false,
  });

  final RenameLocation? location;
  final bool hasResolve;
  final List<Object?>? edits;
  final String? editsReject;
  final bool editsNull;

  @override
  Future<RenameLocation?> Function(
          Object, Position, CancellationTokenLike)?
      get resolveRenameLocation =>
          hasResolve
              ? (Object model, Position position, CancellationTokenLike token) async =>
                  location
              : null;

  @override
  Future<WorkspaceEditResult?> provideRenameEdits(Object model,
      Position position, String newName, CancellationTokenLike token) async {
    if (editsNull) {
      return null;
    }
    return WorkspaceEditResult(
        edits: edits ?? <Object?>[], rejectReason: editsReject);
  }
}

typedef CancellationTokenLike = CancellationToken;

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch932 rename (truth replay)', () {
    test('resolveRenameLocation matches truth', () async {
      final Map<String, (List<IRenameProvider>, _FakeModel)> cases =
          <String, (List<IRenameProvider>, _FakeModel)>{
        'first-provider-accepts': (
          <IRenameProvider>[
            _FakeProvider(location: RenameLocation(range: Range(2, 3, 2, 9), text: 'foo')),
          ],
          _FakeModel(),
        ),
        'skip-no-result-then-accept': (
          <IRenameProvider>[
            _FakeProvider(location: null),
            _FakeProvider(location: RenameLocation(range: Range(2, 3, 2, 9), text: 'bar')),
          ],
          _FakeModel(),
        ),
        'rejects-accumulate-word-fallback': (
          <IRenameProvider>[
            _FakeProvider(
                location: RenameLocation(
                    range: Range(2, 3, 2, 9), text: 'x', rejectReason: 'bad1')),
            _FakeProvider(
                location: RenameLocation(
                    range: Range(2, 3, 2, 9), text: 'y', rejectReason: 'bad2')),
          ],
          _FakeModel(word: <String, Object?>{
            'word': 'identifier',
            'startColumn': 3,
            'endColumn': 13,
          }),
        ),
        'no-word-empty-range': (
          <IRenameProvider>[
            _FakeProvider(
                location: RenameLocation(
                    range: Range(2, 3, 2, 9), text: 'x', rejectReason: 'nope')),
          ],
          _FakeModel(),
        ),
        'no-resolve-location-breaks-loop': (
          <IRenameProvider>[_FakeProvider(hasResolve: false)],
          _FakeModel(word: <String, Object?>{'word': 'w', 'startColumn': 1, 'endColumn': 2}),
        ),
      };

      for (final Object? raw in truth['resolved']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final (List<IRenameProvider>, _FakeModel) entry = cases[name]!;
        final RenameSkeleton skeleton = RenameSkeleton(
          entry.$2,
          Position(2, 5),
          _FakeRegistry(entry.$1),
        );
        final RenameLocation? actual =
            await skeleton.resolveRenameLocation(_token());

        final Map<String, Object?> expected =
            c['result']! as Map<String, Object?>;
        expect(actual, isNotNull, reason: name);
        final List<Object?> expectedRange =
            expected['range']! as List<Object?>;
        expect(
          <int>[
            actual!.range.startLineNumber,
            actual.range.startColumn,
            actual.range.endLineNumber,
            actual.range.endColumn,
          ],
          expectedRange.cast<int>(),
          reason: '$name.range',
        );
        expect(actual.text, expected['text'], reason: '$name.text');
        expect(actual.rejectReason, expected['rejectReason'],
            reason: '$name.rejectReason');
      }
    });

    test('provideRenameEdits matches truth', () async {
      final Map<String, List<IRenameProvider>> cases =
          <String, List<IRenameProvider>>{
        'first-provider-edits': <IRenameProvider>[
          _FakeProvider(edits: <Object?>['e1']),
        ],
        'fallback-on-null': <IRenameProvider>[
          _FakeProvider(editsNull: true),
          _FakeProvider(edits: <Object?>['e2']),
        ],
        'fallback-on-reject': <IRenameProvider>[
          _FakeProvider(edits: <Object?>[], editsReject: 'cannot'),
          _FakeProvider(edits: <Object?>['e3']),
        ],
        'all-providers-fail': <IRenameProvider>[
          _FakeProvider(editsNull: true),
          _FakeProvider(edits: <Object?>[], editsReject: 'nope'),
        ],
      };

      for (final Object? raw in truth['edits']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final RenameSkeleton skeleton =
            RenameSkeleton(_FakeModel(), Position(2, 5), _FakeRegistry(cases[name]!));
        // Resolve first so `_providerRenameIdx` matches the source flow.
        await skeleton.resolveRenameLocation(_token());
        final WorkspaceEditResult actual =
            await skeleton.provideRenameEdits('newName', _token());

        final Map<String, Object?> expected =
            c['result']! as Map<String, Object?>;
        expect(actual.edits, expected['edits'], reason: '$name.edits');
        expect(actual.rejectReason, expected['rejectReason'],
            reason: '$name.rejectReason');
      }
    });
  });
}

CancellationToken _token() => CancellationToken.none;
