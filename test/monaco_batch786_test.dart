// Replay test for batch786: compressedObjectTreeModel.ts.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/tree/compressed_object_tree_model.dart'
    as sut;

// ---- Env -------------------------------------------------------------------

class _Env {
  _Env();
  final List<Object?> journal = <Object?>[];

  sut.CompressedObjectTreeModelEnvironment build() =>
      sut.CompressedObjectTreeModelEnvironment(
        newModel: (Object user, Object options) => _FakeModel(this),
        wrapIdentityProvider: (Object base) => base,
        equalsElements: (List<Object?> a, List<Object?> b, Object? comparator) {
          if (a.length != b.length) return false;
          for (int i = 0; i < a.length; i++) {
            final bool eq = comparator == null
                ? a[i] == b[i]
                : (comparator as bool Function(Object, Object))(a[i]!, b[i]!);
            if (!eq) return false;
          }
          return true;
        },
      );
}

class _FakeNode {
  _FakeNode(this.element, this.children);
  final Object? element;
  final List<Object> children;
  int get depth => 1;
  int get visibleChildrenCount => 0;
  int get visibleChildIndex => 0;
  int get collapsible => 1;
  bool get collapsed => false;
}

class _FakeModel {
  _FakeModel(this.env);
  final _Env env;
  final Map<String, Object> nodes = <String, Object>{};
  final List<Object> rootChildren = <Object>[];

  Object getNode([Object? ref]) {
    if (ref == null) {
      return _FakeNode(null, rootChildren);
    }
    env.journal.add(<Object?>['getNode', ref]);
    final String key = _key(ref);
    return nodes[key] ?? <String, Object>{
      'element': ref,
      'children': <Object>[],
      'depth': 1,
      'visible': true,
      'collapsed': false,
    };
  }

  String _key(Object ref) {
    final dynamic d = ref;
    if (d is sut.CompressedTreeNode) {
      return d.elements.map((Object? e) => e.toString()).join(',');
    }
    return ref.toString();
  }

  Object? getParentNodeLocation(Object? ref) => null;

  void setChildren(Object? nodeRef, Object children, Object options) {
    env.journal.add(<Object?>[
      'setChildren',
      nodeRef == null ? 'root' : _normCompressed(nodeRef),
      _normCompressed(children),
    ]);
    final List<Object> list = children is List
        ? children.cast<Object>()
        : children is Iterable
            ? children.cast<Object>().toList()
            : <Object>[];
    final Map<String, Object?> opts = options as Map<String, Object?>;
    if (nodeRef == null) {
      rootChildren
        ..clear()
        ..addAll(list);
    }
    for (final Object child in list) {
      final dynamic d = child;
      final Object? element = d.element;
      if (element is sut.CompressedTreeNode) {
        nodes[_key(element)] = <String, Object>{
          'element': element,
          'children': (d.children as Iterable?)?.toList() ?? <Object>[],
          'depth': 1,
          'visible': true,
          'collapsed': d.collapsed ?? false,
        };
        final Object? Function(Object)? onCreate =
            opts['onDidCreateNode'] as Object? Function(Object)?;
        if (onCreate != null) {
          onCreate(_FakeNode(
            element,
            (d.children as Iterable?)?.cast<Object>().toList() ?? <Object>[],
          ));
        }
      }
    }
  }

  int getListIndex(Object? ref) => -1;
  int getListRenderCount(Object? ref) => 0;
  bool isCollapsible(Object? ref) => true;
  bool setCollapsible(Object? ref, [bool? c]) => true;
  bool isCollapsed(Object? ref) => false;
  bool setCollapsed(Object? ref, [bool? c, bool? r]) => true;
  void expandTo(Object? ref) {}
  void rerender(Object? ref) {}
  void refilter() {}
  void resort([Object? ref, bool recursive = true]) {}
}

// ---- Serialization matching norm() in the truth harness --------------------

Object? _normCompressed(Object? v, [Set<Object>? seen]) {
  seen ??= <Object>{};
  if (v == null) return null;
  if (v is String || v is num || v is bool) return v;
  if (seen.contains(v)) return '[Circular]';
  seen.add(v);
  if (v is sut.CompressedTreeNode) {
    return <String, Object?>{
      'elements': v.elements.map((Object? e) => _normCompressed(e, seen)).toList(),
      'incompressible': v.incompressible,
    };
  }
  if (v is sut.CompressedTreeElement) {
    return <String, Object?>{
      'element': _normCompressed(v.element, seen),
      'children': (v.children?.map((Object e) => _normCompressed(e, seen)).toList()) ?? <Object?>[],
      'collapsible': v.collapsible,
      'collapsed': v.collapsed,
    };
  }
  if (v is Iterable) {
    return v.map((Object? e) => _normCompressed(e, seen)).toList();
  }
  if (v is Map) {
    final Map<String, Object?> out = <String, Object?>{};
    v.forEach((Object? k, Object? value) {
      out[k.toString()] = _normCompressed(value, seen);
    });
    return out;
  }
  return v.toString();
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch786_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Map<String, Object?>> expected =
      <String, Map<String, Object?>>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    expected[pair[0] as String] = pair[1] as Map<String, Object?>;
  }

  (sut.CompressedObjectTreeModel<Object?, Object?>, _Env) makeModel(
      [Map<String, Object?>? options]) {
    final _Env e = _Env();
    sut.compressedObjectTreeModelEnvironment = e.build();
    return (
      sut.CompressedObjectTreeModel<Object?, Object?>('test', options),
      e
    );
  }

  Map<String, Object?> payload(Object? result, [List<Object?>? journal]) =>
      <String, Object?>{
        'journal': journal ?? <Object?>[],
        'result': _normCompressed(result),
      };

  sut.CompressedTreeElement<Object?> el(Object? element,
          [List<sut.CompressedTreeElement<Object?>>? children,
          bool? incompressible]) =>
      sut.CompressedTreeElement<Object?>(element,
          children: children, incompressible: incompressible);

  group('batch786 replay', () {
    test('compress_small', () {
      final Object result = sut.compress<Object?>(el(1, <sut.CompressedTreeElement<Object?>>[
        el(2), el(3),
      ]));
      expect(payload(result), expected['compress_small']);
    });

    test('compress_no_compression', () {
      final Object result = sut.compress<Object?>(el(1, <sut.CompressedTreeElement<Object?>>[
        el(2, <sut.CompressedTreeElement<Object?>>[el(4)]), el(3),
      ]));
      expect(payload(result), expected['compress_no_compression']);
    });

    test('compress_deep', () {
      final Object result = sut.compress<Object?>(el(1, <sut.CompressedTreeElement<Object?>>[
        el(2, <sut.CompressedTreeElement<Object?>>[
          el(3, <sut.CompressedTreeElement<Object?>>[el(4)]),
        ]),
      ]));
      expect(payload(result), expected['compress_deep']);
    });

    test('compress_incompressible', () {
      final Object result = sut.compress<Object?>(el(1, <sut.CompressedTreeElement<Object?>>[
        el(2, <sut.CompressedTreeElement<Object?>>[el(3)], true),
      ]));
      expect(payload(result), expected['compress_incompressible']);
    });

    test('decompress_deep', () {
      final sut.CompressedTreeElement<sut.CompressedTreeNode<Object?>> compressed =
          sut.compress<Object?>(el(1, <sut.CompressedTreeElement<Object?>>[
        el(2, <sut.CompressedTreeElement<Object?>>[
          el(3, <sut.CompressedTreeElement<Object?>>[el(4)]),
        ]),
      ]));
      final Object result = sut.decompress<Object?>(compressed);
      expect(payload(result), expected['decompress_deep']);
    });

    test('model_ctor', () {
      final (sut.CompressedObjectTreeModel<Object?, Object?> m, _Env e) = makeModel();
      final Object result = <String, Object?>{
        'size': m.nodes.length,
        'enabled': m.isCompressionEnabled(),
      };
      expect(payload(result, e.journal), expected['model_ctor']);
    });

    test('model_flat', () {
      final (sut.CompressedObjectTreeModel<Object?, Object?> m, _Env e) = makeModel();
      m.setChildren(null, <sut.CompressedTreeElement<Object?>>[el(1), el(2)], <String, Object?>{});
      final Object result = <String, Object?>{
        'has1': m.has(1),
        'has2': m.has(2),
        'has3': m.has(3),
        'size': m.nodes.length,
      };
      expect(payload(result, e.journal), expected['model_flat']);
    });

    test('model_nested', () {
      final (sut.CompressedObjectTreeModel<Object?, Object?> m, _Env e) = makeModel();
      m.setChildren(null, <sut.CompressedTreeElement<Object?>>[
        el(1, <sut.CompressedTreeElement<Object?>>[el(11), el(12)]),
      ], <String, Object?>{});
      final Object result = <String, Object?>{
        'has1': m.has(1),
        'has11': m.has(11),
        'has12': m.has(12),
        'size': m.nodes.length,
      };
      expect(payload(result, e.journal), expected['model_nested']);
    });

    test('model_disable_compression', () {
      final (sut.CompressedObjectTreeModel<Object?, Object?> m, _Env e) = makeModel();
      m.setChildren(null, <sut.CompressedTreeElement<Object?>>[
        el(1, <sut.CompressedTreeElement<Object?>>[el(2)]),
      ], <String, Object?>{});
      m.setCompressionEnabled(false);
      final Object result = <String, Object?>{
        'enabled': m.isCompressionEnabled(),
        'size': m.nodes.length,
        'has2': m.has(2),
      };
      expect(payload(result, e.journal), expected['model_disable_compression']);
    });
    test('compressible_basic', () {
      final _Env e = _Env();
      sut.compressedObjectTreeModelEnvironment = e.build();
      final sut.CompressibleObjectTreeModel<Object?, Object?> m =
          sut.CompressibleObjectTreeModel<Object?, Object?>('test');
      m.setChildren(null, <sut.CompressedTreeElement<Object?>>[
        el(1, <sut.CompressedTreeElement<Object?>>[el(2)]),
      ], <String, Object?>{});
      final Object result = <String, Object?>{
        'has1': m.has(1),
        'has2': m.has(2),
        'enabled': m.isCompressionEnabled(),
      };
      expect(payload(result, e.journal), expected['compressible_basic']);
    });

    test('compressible_custom_mapper', () {
      final _Env e = _Env();
      sut.compressedObjectTreeModelEnvironment = e.build();
      final sut.CompressibleObjectTreeModel<Object?, Object?> m =
          sut.CompressibleObjectTreeModel<Object?, Object?>('test',
              sut.CompressibleObjectTreeModelOptions<Object?, Object?>(
                elementMapper: (List<Object?> elements) => elements.first as Object,
              ));
      m.setChildren(null, <sut.CompressedTreeElement<Object?>>[
        el('a', <sut.CompressedTreeElement<Object?>>[el('b')]),
      ], <String, Object?>{});
      final Object result = <String, Object?>{
        'hasA': m.has('a'),
        'hasB': m.has('b'),
      };
      expect(payload(result, e.journal), expected['compressible_custom_mapper']);
    });

  });
}
