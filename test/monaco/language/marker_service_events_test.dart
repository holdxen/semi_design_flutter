// Upstream-derived behavior tests for `MarkerService` change notifications,
// scoping and resource identity (MON-CORE-16).
//
// Upstream sources:
//   * `src/vs/platform/markers/common/markerService.ts`:
//       - `changeOne` only fires for a real change on empty input, and always
//         fires for non-empty input (even if every marker is rejected);
//       - `changeAll` reports all touched resources, old resources first, and
//         only fires when something changed;
//       - `remove(owner, resources)` clears one owner on the listed resources;
//       - `onMarkerChanged` carries the changed resources (merged per
//         operation);
//       - read ordering follows `_byResource` / `_byOwner` insertion order and
//         `take <= 0` means unlimited.
//   * real upstream runtime probe (`markerService.js` from VS Code HEAD,
//     headless Monaco 0.57 for the event payload shapes): markers for a
//     resource are partitioned by owner; removing one owner leaves the other
//     owners' markers; an empty set/remove emits nothing.
//
// Dart-specific shape (accepted by MON-CORE-16 D1): listeners fire
// synchronously, `addListener` is the legacy no-arg callback and
// `addChangeListener` receives `MarkerChange {resources, owner}`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

MarkerData marker(
  String message, {
  MarkerSeverity severity = MarkerSeverity.error,
}) => MarkerData(
  range: Range(1, 1, 1, 2),
  severity: severity,
  message: message,
);

void main() {
  group('MarkerService change notifications', () {
    test('legacy listeners fire once per actual change and not for no-ops', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri resource = Uri.parse('file:///path/file.cs');
      int notifications = 0;
      service.addListener(() => notifications++);

      // Non-empty set always notifies (upstream changeOne).
      service.setMarkers(resource, 'owner', <MarkerData>[marker('a')]);
      expect(notifications, 1);
      service.setMarkers(resource, 'owner', <MarkerData>[marker('b')]);
      expect(notifications, 2);

      // Clearing an owner that has markers notifies once; repeating it does
      // not.
      service.setMarkers(resource, 'owner', const <MarkerData>[]);
      expect(notifications, 3);
      service.setMarkers(resource, 'owner', const <MarkerData>[]);
      expect(notifications, 3);

      // Non-empty input whose markers are all rejected still notifies
      // (upstream changeOne sets an empty marker list and fires).
      service.setMarkers(resource, 'owner', <MarkerData>[marker('')]);
      expect(notifications, 4);
      expect(service.read(resource: resource), isEmpty);

      // No-op removals do not notify.
      service.removeAll(resource);
      expect(notifications, 4);
      service.removeAll(resource, owner: 'missing');
      expect(notifications, 4);

      service.setMarkers(resource, 'owner', <MarkerData>[marker('c')]);
      expect(notifications, 5);
      service.removeAll(resource, owner: 'other');
      expect(notifications, 5);
      service.removeAll(resource, owner: 'owner');
      expect(notifications, 6);
    });

    test('detailed change listener reports resources and owner', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri a = Uri.parse('file:///a.cs');
      final Uri b = Uri.parse('file:///b.cs');
      final List<MarkerChange> changes = <MarkerChange>[];
      service.addChangeListener(changes.add);

      service.setMarkers(a, 'owner', <MarkerData>[marker('a')]);
      expect(changes, hasLength(1));
      expect(changes.last.resources.toList(), <Object>[a]);
      expect(changes.last.owner, 'owner');

      service.setMarkers(b, 'owner', <MarkerData>[marker('b')]);
      expect(changes, hasLength(2));
      expect(changes.last.resources.toList(), <Object>[b]);

      // One merged event for a cross-resource owner clear, in owner resource
      // insertion order (a then b).
      service.removeOwner('owner');
      expect(changes, hasLength(3));
      expect(changes.last.resources.toList(), <Object>[a, b]);
      expect(changes.last.owner, 'owner');

      // remove(owner, resources) reports the resources in the order passed.
      service.setMarkers(a, 'x', <MarkerData>[marker('a')]);
      service.setMarkers(b, 'x', <MarkerData>[marker('b')]);
      changes.clear();
      service.remove('x', <Object>[b, a]);
      expect(changes, hasLength(1));
      expect(changes.last.resources.toList(), <Object>[b, a]);
      expect(changes.last.owner, 'x');
    });

    test('removeAll(model, owner:) and removeAll(model) scope correctly', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri a = Uri.parse('file:///a.cs');
      final Uri b = Uri.parse('file:///b.cs');
      service.setMarkers(a, 'o1', <MarkerData>[marker('a1')]);
      service.setMarkers(a, 'o2', <MarkerData>[marker('a2')]);
      service.setMarkers(b, 'o1', <MarkerData>[marker('b1')]);
      service.setMarkers(b, 'o2', <MarkerData>[marker('b2')]);

      final List<MarkerChange> changes = <MarkerChange>[];
      service.addChangeListener(changes.add);

      service.removeAll(a, owner: 'o1');
      expect(service.read(resource: a, owner: 'o1'), isEmpty);
      expect(service.read(resource: a, owner: 'o2'), hasLength(1));
      expect(service.read(resource: b, owner: 'o1'), hasLength(1));
      expect(changes.single.resources.toList(), <Object>[a]);
      expect(changes.single.owner, 'o1');

      // Clearing a resource clears every owner of that resource only.
      service.removeAll(a);
      expect(service.read(resource: a), isEmpty);
      expect(service.read(resource: b), hasLength(2));
      expect(changes.last.resources.toList(), <Object>[a]);
      expect(changes.last.owner, isNull);
    });

    test('clear removes every marker across resources and emits once', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri a = Uri.parse('file:///a.cs');
      final Uri b = Uri.parse('file:///b.cs');
      service.setMarkers(a, 'o1', <MarkerData>[marker('a1')]);
      service.setMarkers(b, 'o2', <MarkerData>[marker('b1')]);
      final List<MarkerChange> changes = <MarkerChange>[];
      service.addChangeListener(changes.add);
      int notifications = 0;
      service.addListener(() => notifications++);

      final Set<Object> changed = service.clear();
      expect(changed.toList(), <Object>[a, b]);
      expect(service.read(), isEmpty);
      expect(service.ownersFor(a), isEmpty);
      expect(changes, hasLength(1));
      expect(changes.single.resources.toList(), <Object>[a, b]);
      expect(changes.single.owner, isNull);
      expect(notifications, 1);

      // A second clear is a no-op.
      expect(service.clear(), isEmpty);
      expect(changes, hasLength(1));
      expect(notifications, 1);
    });

    test('listeners can be removed and dispose stops notifications', () {
      final MarkerService service = MarkerService();
      final Uri resource = Uri.parse('file:///path/file.cs');
      int legacy = 0;
      int detailed = 0;
      void legacyListener() => legacy++;
      void changeListener(MarkerChange change) => detailed++;
      service.addListener(legacyListener);
      service.addChangeListener(changeListener);

      service.setMarkers(resource, 'o', <MarkerData>[marker('a')]);
      expect(legacy, 1);
      expect(detailed, 1);

      service.removeListener(legacyListener);
      service.removeChangeListener(changeListener);
      service.setMarkers(resource, 'o', <MarkerData>[marker('b')]);
      expect(legacy, 1);
      expect(detailed, 1);

      service.addListener(legacyListener);
      service.addChangeListener(changeListener);
      service.dispose();
      service.setMarkers(resource, 'o', <MarkerData>[marker('c')]);
      expect(legacy, 1);
      expect(detailed, 1);
    });
  });

  group('MarkerService read ordering and filters', () {
    test('global read groups by owner insertion order, then resources', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri r1 = Uri.parse('file:///r1');
      final Uri r2 = Uri.parse('file:///r2');

      // Owner 'b' gets r1 first, owner 'a' starts on r2 and later adds r1.
      // Upstream `_byOwner` order is b -> [r1], a -> [r2, r1].
      service.setMarkers(r1, 'b', <MarkerData>[marker('b1')]);
      service.setMarkers(r2, 'a', <MarkerData>[marker('a2')]);
      service.setMarkers(r1, 'a', <MarkerData>[marker('a1')]);

      expect(
        service.read().map((MarkerData m) => m.message).toList(),
        <String>['b1', 'a2', 'a1'],
      );
      // Owner-only read uses that owner's resource insertion order.
      expect(
        service.read(owner: 'a').map((MarkerData m) => m.message).toList(),
        <String>['a2', 'a1'],
      );
      // Resource-only read groups by owner insertion order for that resource.
      expect(
        service.read(resource: r1).map((MarkerData m) => m.message).toList(),
        <String>['b1', 'a1'],
      );
      expect(
        service.read(owner: 'a', resource: r1).map((MarkerData m) => m.message),
        <String>['a1'],
      );
    });

    test('severities filter combines with owner/resource and take', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri r1 = Uri.parse('file:///r1');
      final Uri r2 = Uri.parse('file:///r2');

      service.setMarkers(r1, 'o1', <MarkerData>[
        marker('e', severity: MarkerSeverity.error),
        marker('w', severity: MarkerSeverity.warning),
      ]);
      service.setMarkers(r1, 'o2', <MarkerData>[
        marker('e2', severity: MarkerSeverity.error),
      ]);
      service.setMarkers(r2, 'o1', <MarkerData>[
        marker('h', severity: MarkerSeverity.hint),
      ]);

      expect(
        service
            .read(
              owner: 'o1',
              severities: <MarkerSeverity>{MarkerSeverity.error},
            )
            .map((MarkerData m) => m.message),
        <String>['e'],
      );
      expect(
        service
            .read(
              resource: r1,
              severities: <MarkerSeverity>{
                MarkerSeverity.error,
                MarkerSeverity.warning,
              },
            )
            .map((MarkerData m) => m.message),
        <String>['e', 'w', 'e2'],
      );
      expect(
        service
            .read(
              resource: r1,
              owner: 'o2',
              severities: <MarkerSeverity>{MarkerSeverity.error},
            )
            .map((MarkerData m) => m.message),
        <String>['e2'],
      );
      expect(
        service
            .read(severities: <MarkerSeverity>{MarkerSeverity.hint})
            .map((MarkerData m) => m.message),
        <String>['h'],
      );
      expect(
        service
            .read(
              severities: <MarkerSeverity>{MarkerSeverity.error},
              take: 2,
            )
            .map((MarkerData m) => m.message),
        <String>['e', 'e2'],
      );
    });
  });

  group('MarkerService resource identity', () {
    test('equal Uri keys address the same resource; distinct URIs do not', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Uri first = Uri.parse('file:///same.dart');
      final Uri equalCopy = Uri.parse('file:///same.dart');
      final Uri other = Uri.parse('file:///other.dart');

      service.setMarkers(first, 'o1', <MarkerData>[marker('same')]);
      service.setMarkers(other, 'o1', <MarkerData>[marker('other')]);

      expect(service.read(resource: equalCopy), hasLength(1));
      expect(identical(first, equalCopy), isFalse);
      expect(
        service.read(resource: other).map((MarkerData m) => m.message),
        <String>['other'],
      );
      expect(service.ownersFor(equalCopy), <String>['o1']);
      expect(
        service
            .read(owner: 'o1')
            .map((MarkerData m) => m.message)
            .toList(),
        <String>['same', 'other'],
      );

      service.removeAll(equalCopy, owner: 'o1');
      expect(service.read(resource: first), isEmpty);
      expect(service.read(resource: other), hasLength(1));
    });

    test('distinct Document objects are independent resources', () {
      final MarkerService service = MarkerService();
      addTearDown(service.dispose);
      final Document a = Document.create('same text');
      final Document b = Document.create('same text');

      service.setMarkers(a, 'o1', <MarkerData>[marker('a')]);
      service.setMarkers(b, 'o1', <MarkerData>[marker('b')]);

      expect(
        service.read(resource: a).map((MarkerData m) => m.message),
        <String>['a'],
      );
      expect(
        service.read(resource: b).map((MarkerData m) => m.message),
        <String>['b'],
      );
      expect(
        service.read(owner: 'o1').map((MarkerData m) => m.message).toList(),
        <String>['a', 'b'],
      );

      service.removeAll(a);
      expect(service.read(resource: a), isEmpty);
      expect(service.read(resource: b), hasLength(1));
    });
  });
}
