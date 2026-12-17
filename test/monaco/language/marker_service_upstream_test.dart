// Upstream-derived tests for `MarkerService` (MON-CORE-16).
//
// Expectations come from VS Code HEAD (`bfbf12b35b9`):
//   * `src/vs/platform/markers/test/common/markerService.test.ts` — ported
//     test-for-test below (query, override, clears, pruning, changeAll
//     integrity/merge/event, invalid data, code '0', modelVersionId);
//   * `src/vs/platform/markers/common/markers.ts` — MarkerSeverity numeric
//     values (`Hint=1, Info=2, Warning=4, Error=8`), `compare(a, b) = b - a`,
//     MarkerTag (`Unnecessary=1, Deprecated=2`), IMarkerData fields;
//   * `src/vs/platform/markers/common/markerService.ts` — `_toMarker`
//     sanitisation (empty message dropped, range clamped) and `read(filter)`
//     ordering/filters;
//   * the real upstream runtime (`markerService.js` loaded from VS Code HEAD
//     with tsx): the 20 upstream tests above pass and the runtime probe
//     confirms the marker shapes/sanitisation used here.
//
// API mapping: upstream resources are URIs; Dart keys the service by any
// resource object, so these tests use `Uri` keys (value equality) and map
// `changeOne` -> `setMarkers`, `changeAll` -> `changeAll`, `read` -> `read`.
// `severities` is a numeric bitmask upstream and a `Set<MarkerSeverity>` here.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

MarkerData markerData({
  MarkerSeverity severity = MarkerSeverity.error,
  String message = 'marker',
  int startLine = 1,
  int startColumn = 1,
  int endLine = 1,
  int endColumn = 1,
  String? source,
  Object? code,
  Set<MarkerTag> tags = const <MarkerTag>{},
  List<MarkerRelatedInformation> relatedInformation =
      const <MarkerRelatedInformation>[],
  int? modelVersionId,
  String? origin,
}) => MarkerData(
  range: Range(startLine, startColumn, endLine, endColumn),
  severity: severity,
  message: message,
  source: source,
  code: code,
  tags: tags,
  relatedInformation: relatedInformation,
  modelVersionId: modelVersionId,
  origin: origin,
);

void main() {
  group('MarkerSeverity / MarkerTag (markers.ts)', () {
    test('numeric values match upstream MarkerSeverity and MarkerTag', () {
      expect(MarkerSeverity.hint.value, 1);
      expect(MarkerSeverity.info.value, 2);
      expect(MarkerSeverity.warning.value, 4);
      expect(MarkerSeverity.error.value, 8);
      expect(MarkerTag.unnecessary.value, 1);
      expect(MarkerTag.deprecated.value, 2);
    });

    test('MarkerSeverity.compare is b - a (error sorts first)', () {
      expect(
        MarkerSeverity.compare(MarkerSeverity.error, MarkerSeverity.warning),
        -4,
      );
      expect(
        MarkerSeverity.compare(MarkerSeverity.warning, MarkerSeverity.error),
        4,
      );
      expect(
        MarkerSeverity.compare(MarkerSeverity.error, MarkerSeverity.hint),
        -7,
      );
      expect(
        MarkerSeverity.compare(MarkerSeverity.info, MarkerSeverity.info),
        0,
      );

      final List<MarkerSeverity> severities = <MarkerSeverity>[
        MarkerSeverity.hint,
        MarkerSeverity.info,
        MarkerSeverity.warning,
        MarkerSeverity.error,
      ]..sort(MarkerSeverity.compare);
      expect(severities, <MarkerSeverity>[
        MarkerSeverity.error,
        MarkerSeverity.warning,
        MarkerSeverity.info,
        MarkerSeverity.hint,
      ]);
    });
  });

  group('MarkerService — ported from markerService.test.ts', () {
    test('query', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri file = Uri.parse('file:///c/test/file.cs');

      service.changeAll('far', <Object, List<MarkerData>>{
        file: <MarkerData>[markerData(severity: MarkerSeverity.error)],
      });

      expect(service.read(), hasLength(1));
      expect(service.read(owner: 'far'), hasLength(1));
      expect(service.read(resource: file), hasLength(1));
      expect(service.read(owner: 'far', resource: file), hasLength(1));

      service.changeAll('boo', <Object, List<MarkerData>>{
        file: <MarkerData>[markerData(severity: MarkerSeverity.warning)],
      });

      expect(service.read(), hasLength(2));
      expect(service.read(owner: 'far'), hasLength(1));
      expect(service.read(owner: 'boo'), hasLength(1));

      expect(
        service.read(severities: <MarkerSeverity>{MarkerSeverity.error}),
        hasLength(1),
      );
      expect(
        service.read(severities: <MarkerSeverity>{MarkerSeverity.warning}),
        hasLength(1),
      );
      expect(
        service.read(severities: <MarkerSeverity>{MarkerSeverity.hint}),
        isEmpty,
      );
      expect(
        service.read(
          severities: <MarkerSeverity>{
            MarkerSeverity.error,
            MarkerSeverity.warning,
          },
        ),
        hasLength(2),
      );
    });

    test('changeOne override', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri only = Uri.parse('file:///path/only.cs');

      service.setMarkers(only, 'far', <MarkerData>[markerData()]);
      expect(service.read(), hasLength(1));
      expect(service.read(owner: 'far'), hasLength(1));

      service.setMarkers(only, 'boo', <MarkerData>[markerData()]);
      expect(service.read(), hasLength(2));
      expect(service.read(owner: 'far'), hasLength(1));
      expect(service.read(owner: 'boo'), hasLength(1));

      service.setMarkers(only, 'far', <MarkerData>[
        markerData(message: 'a'),
        markerData(message: 'b'),
      ]);
      expect(service.read(owner: 'far'), hasLength(2));
      expect(service.read(owner: 'boo'), hasLength(1));
      expect(service.read(resource: only), hasLength(3));
    });

    test('changeOne/All clears', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri only = Uri.parse('file:///path/only.cs');

      service.setMarkers(only, 'far', <MarkerData>[markerData()]);
      service.setMarkers(only, 'boo', <MarkerData>[markerData()]);
      expect(service.read(owner: 'far'), hasLength(1));
      expect(service.read(owner: 'boo'), hasLength(1));
      expect(service.read(), hasLength(2));

      service.setMarkers(only, 'far', const <MarkerData>[]);
      expect(service.read(owner: 'far'), isEmpty);
      expect(service.read(owner: 'boo'), hasLength(1));
      expect(service.read(), hasLength(1));

      service.changeAll('boo', const <Object, List<MarkerData>>{});
      expect(service.read(owner: 'far'), isEmpty);
      expect(service.read(owner: 'boo'), isEmpty);
      expect(service.read(), isEmpty);
    });

    for (final String method in <String>['changeOne', 'changeAll']) {
      test('$method prunes empty indexes and preserves remaining associations', () {
        final MarkerService service = MarkerService();
        addTearDown(service.dispose);
        final Uri shared = Uri.parse('file:///path/shared.cs');
        final Uri other = Uri.parse('file:///path/other.cs');
        service.setMarkers(shared, 'first', <MarkerData>[
          markerData(message: 'first@shared'),
        ]);
        service.setMarkers(other, 'first', <MarkerData>[
          markerData(message: 'first@other'),
        ]);
        service.setMarkers(shared, 'second', <MarkerData>[
          markerData(message: 'second@shared'),
        ]);

        void clear(String owner, Uri resource) {
          if (method == 'changeOne') {
            service.setMarkers(resource, owner, const <MarkerData>[]);
          } else {
            service.changeAll(owner, const <Object, List<MarkerData>>{});
          }
        }

        String snapshot() => <String>[
          'sharedOwners=${service.ownersFor(shared).join(',')}',
          'otherOwners=${service.ownersFor(other).join(',')}',
          'markers=${(service.read().map((MarkerData m) => m.message).toList()..sort()).join(',')}',
        ].join(' ');

        clear('first', other);
        final String afterFirstClear = snapshot();
        clear('first', shared);
        final String afterOwnerClear = snapshot();
        clear('second', shared);

        // Upstream snapshot (resource/owner index sizes translate to the
        // observable owners+markers below):
        //   changeOne: afterFirstClear {resources: 1, owners: 2,
        //              markers: ['first@shared', 'second@shared']}
        //   changeAll: afterFirstClear {resources: 1, owners: 1,
        //              markers: ['second@shared']} (owner 'first' is cleared
        //              on every resource)
        expect(
          <String, String>{
            'afterFirstClear': afterFirstClear,
            'afterOwnerClear': afterOwnerClear,
            'afterFinalClear': snapshot(),
          },
          <String, String>{
            'afterFirstClear': method == 'changeOne'
                ? 'sharedOwners=first,second otherOwners= markers=first@shared,second@shared'
                : 'sharedOwners=second otherOwners= markers=second@shared',
            'afterOwnerClear':
                'sharedOwners=second otherOwners= markers=second@shared',
            'afterFinalClear': 'sharedOwners= otherOwners= markers=',
          },
        );
      });
    }

    test('changeAll sends event for cleared', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri path = Uri.parse('file:///d/path');

      service.changeAll('far', <Object, List<MarkerData>>{
        path: <MarkerData>[markerData(message: 'a'), markerData(message: 'b')],
      });
      expect(service.read(owner: 'far'), hasLength(2));

      final List<MarkerChange> changes = <MarkerChange>[];
      service.addChangeListener(changes.add);

      service.changeAll('far', const <Object, List<MarkerData>>{});

      // Upstream: the cleared resource is reported and markers are gone by the
      // time the listener runs.
      expect(changes, hasLength(1));
      expect(changes.single.resources.toList(), <Object>[path]);
      expect(service.read(owner: 'far'), isEmpty);
    });

    test('changeAll merges', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri file = Uri.parse('file:///c/test/file.cs');

      service.changeAll('far', <Object, List<MarkerData>>{
        file: <MarkerData>[markerData(message: 'a'), markerData(message: 'b')],
      });

      expect(service.read(owner: 'far'), hasLength(2));
      expect(service.read(resource: file), hasLength(2));
    });

    test('changeAll must not break integrity, issue #12635', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri path1 = Uri.parse('scheme:path1');
      final Uri path2 = Uri.parse('scheme:path2');

      service.changeAll('far', <Object, List<MarkerData>>{
        path1: <MarkerData>[markerData()],
        path2: <MarkerData>[markerData()],
      });
      service.changeAll('boo', <Object, List<MarkerData>>{
        path1: <MarkerData>[markerData()],
      });
      service.changeAll('far', <Object, List<MarkerData>>{
        path1: <MarkerData>[markerData()],
        path2: <MarkerData>[markerData()],
      });

      expect(service.read(owner: 'far'), hasLength(2));
      expect(service.read(resource: path1), hasLength(2));
    });

    test('invalid marker data', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri uri = Uri.parse('some:uri/path');

      // Upstream `if (!message) return undefined`: empty messages are dropped.
      service.setMarkers(uri, 'far', <MarkerData>[markerData(message: '')]);
      expect(service.read(owner: 'far'), isEmpty);
      expect(service.read(resource: uri), isEmpty);

      // The string 'null' is a message, not an empty message.
      service.setMarkers(uri, 'far', <MarkerData>[markerData(message: 'null')]);
      expect(service.read(owner: 'far'), hasLength(1));
      expect(service.read(owner: 'far').single.message, 'null');
    });

    test('MapMap#remove returns bad values, #13548', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri first = Uri.parse('some:uri/1');
      final Uri second = Uri.parse('some:uri/2');

      service.setMarkers(first, 'o', <MarkerData>[markerData()]);
      // Removing an owner/resource pair that does not exist must not throw or
      // disturb the other resource.
      service.setMarkers(second, 'o', const <MarkerData>[]);

      expect(service.read(resource: first), hasLength(1));
      expect(service.read(resource: second), isEmpty);
      expect(service.read(owner: 'o'), hasLength(1));
    });

    test('Error code of zero in markers get removed, #31275', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri thing = Uri.parse('some:thing');

      service.setMarkers(thing, 'far', <MarkerData>[
        markerData(
          code: '0',
          startLine: 1,
          startColumn: 2,
          endLine: 1,
          endColumn: 5,
          message: 'test',
          source: 'me',
        ),
      ]);
      final List<MarkerData> markers = service.read(resource: thing);
      expect(markers, hasLength(1));
      expect(markers.single.code, '0');
      expect(markers.single.source, 'me');
      expect(markers.single.range, Range(1, 2, 1, 5));
    });

    test('modelVersionId is preserved on markers when present', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri resource = Uri.parse('file:///path/file.ts');

      service.setMarkers(resource, 'owner', <MarkerData>[
        markerData(modelVersionId: 42),
      ]);
      expect(service.read(resource: resource).single.modelVersionId, 42);

      service.setMarkers(resource, 'owner', <MarkerData>[markerData()]);
      expect(service.read(resource: resource).single.modelVersionId, isNull);
    });

    test('tags, relatedInformation, code and origin are preserved', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri resource = Uri.parse('file:///path/file.ts');
      final MarkerRelatedInformation related = MarkerRelatedInformation(
        resource: Uri.parse('file:///path/other.ts'),
        message: 'declared here',
        range: Range(1, 1, 1, 4),
      );

      service.setMarkers(resource, 'analyzer', <MarkerData>[
        markerData(
          severity: MarkerSeverity.warning,
          message: 'unused',
          source: 'analyzer',
          code: 'E001',
          tags: <MarkerTag>{MarkerTag.unnecessary, MarkerTag.deprecated},
          relatedInformation: <MarkerRelatedInformation>[related],
          modelVersionId: 7,
          origin: 'lint',
        ),
      ]);

      final MarkerData marker = service.read(resource: resource).single;
      expect(marker.tags, <MarkerTag>{
        MarkerTag.unnecessary,
        MarkerTag.deprecated,
      });
      expect(marker.relatedInformation, hasLength(1));
      expect(marker.relatedInformation.single.resource, related.resource);
      expect(marker.relatedInformation.single.message, 'declared here');
      expect(marker.relatedInformation.single.range, Range(1, 1, 1, 4));
      expect(marker.code, 'E001');
      expect(marker.origin, 'lint');
    });

    test('read supports take and filters (IMarkerReadOptions)', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri resource = Uri.parse('file:///path/file.ts');
      final Uri other = Uri.parse('file:///path/other.ts');

      service.setMarkers(resource, 'owner1', <MarkerData>[
        markerData(message: 'error', severity: MarkerSeverity.error),
        markerData(message: 'warning', severity: MarkerSeverity.warning),
      ]);
      service.setMarkers(resource, 'owner2', <MarkerData>[
        markerData(message: 'hint', severity: MarkerSeverity.hint),
      ]);
      service.setMarkers(other, 'owner1', <MarkerData>[
        markerData(message: 'other-error', severity: MarkerSeverity.error),
      ]);

      // Upstream: `if (!take || take < 0) take = -1`; positive take caps the
      // result after owner/resource/severity filtering.
      expect(
        service
            .read(resource: resource, take: 1)
            .map((MarkerData m) => m.message),
        <String>['error'],
      );
      expect(
        service
            .read(
              resource: resource,
              severities: <MarkerSeverity>{MarkerSeverity.warning},
              take: 1,
            )
            .map((MarkerData m) => m.message),
        <String>['warning'],
      );
      expect(service.read(take: 0), hasLength(4));
      expect(service.read(take: -1), hasLength(4));
      expect(service.read(owner: 'owner1', take: 10), hasLength(3));
    });
  });

  group('MarkerService — _toMarker sanitisation (markerService.ts)', () {
    test(
      'drops markers without a message but still notifies for non-empty input',
      () {
        final MarkerService service = MarkerService();
        addTearDown(service.dispose);
        final Uri resource = Uri.parse('file:///sanitize');
        int notifications = 0;
        service.addListener(() => notifications++);

        service.setMarkers(resource, 'owner', <MarkerData>[
          markerData(message: ''),
        ]);
        expect(service.read(), isEmpty);
        expect(notifications, 1);
      },
    );

    test('clamps start line/column to 1 and end to start', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri resource = Uri.parse('file:///sanitize');

      service.setMarkers(resource, 'owner', <MarkerData>[
        markerData(startLine: 0, startColumn: 0, endLine: 0, endColumn: 0),
        markerData(startLine: 2, startColumn: 5, endLine: 2, endColumn: 0),
        markerData(startLine: 0, startColumn: 0, endLine: 3, endColumn: 2),
      ]);

      final List<MarkerData> markers = service.read(resource: resource);
      expect(markers, hasLength(3));
      // Upstream `_toMarker`: startLine>0? :1, startColumn>0? :1,
      // endLine>=startLine? :startLine, endColumn>0? :startColumn.
      expect(markers[0].range, Range(1, 1, 1, 1));
      // Range(2, 5, 2, 0) is normalised by `Range` to (2, 0, 2, 5); the
      // sanitised startColumn is 1 and endColumn stays 5.
      expect(markers[1].range, Range(2, 1, 2, 5));
      expect(markers[2].range, Range(1, 1, 3, 2));
    });

    test(
      'sanitisation keeps marker fields and preserves valid marker identity',
      () {
        final MarkerService service = MarkerService();
        addTearDown(service.dispose);
        final Uri resource = Uri.parse('file:///sanitize');

        final MarkerData valid = markerData(
          message: 'valid',
          tags: <MarkerTag>{MarkerTag.deprecated},
        );
        service.setMarkers(resource, 'owner', <MarkerData>[valid]);
        expect(
          identical(service.read(resource: resource).single, valid),
          isTrue,
        );

        service.setMarkers(resource, 'owner', <MarkerData>[
          markerData(
            message: 'clamped',
            startLine: 0,
            startColumn: 0,
            endLine: 0,
            endColumn: 0,
            tags: <MarkerTag>{MarkerTag.unnecessary},
            modelVersionId: 9,
            origin: 'o',
          ),
        ]);
        final MarkerData clamped = service.read(resource: resource).single;
        expect(clamped.message, 'clamped');
        expect(clamped.range, Range(1, 1, 1, 1));
        expect(clamped.tags, <MarkerTag>{MarkerTag.unnecessary});
        expect(clamped.modelVersionId, 9);
        expect(clamped.origin, 'o');
      },
    );
  });

  group('MarkerService — marker identity', () {
    test('replacing another owner keeps existing marker instances', () {
      // Upstream MarkerDecorations diffs markers by reference: marker objects
      // are not recreated when different owners update.
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri resource = Uri.parse('file:///path/identity');

      final MarkerData first = markerData(message: 'first');
      service.setMarkers(resource, 'owner1', <MarkerData>[first]);
      final MarkerData second = markerData(message: 'second');
      service.setMarkers(resource, 'owner2', <MarkerData>[second]);

      expect(
        identical(
          service.read(resource: resource, owner: 'owner1').single,
          first,
        ),
        isTrue,
      );
      expect(
        identical(
          service.read(resource: resource, owner: 'owner2').single,
          second,
        ),
        isTrue,
      );

      // Replacing owner1's list replaces only owner1's instances.
      service.setMarkers(resource, 'owner1', <MarkerData>[
        markerData(message: 'first-replaced'),
      ]);
      expect(
        service.read(resource: resource, owner: 'owner1').single.message,
        'first-replaced',
      );
      expect(
        identical(
          service.read(resource: resource, owner: 'owner2').single,
          second,
        ),
        isTrue,
      );
    });
  });
}
