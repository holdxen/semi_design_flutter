// 1:1 replay of editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/nodeReader.ts.
// Truth: tool/ts2dart/_batch617_truth.cjs -> batch617_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart'
    show Length, toLength;
import '../lib/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/node_reader.dart'
    show IReaderAstNode, NodeReader;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch617_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Node implements IReaderAstNode {
  _Node(this.name, this.length, this.children);
  final String name;
  @override
  final Length length;
  final List<_Node?> children;
  @override
  int get childrenLength => children.length;
  @override
  IReaderAstNode? getChild(int idx) => children[idx];
}

_Node leaf(String name, Length len) => _Node(name, len, const <_Node?>[]);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('NodeReader matches real TS truth', () {
    final _Node tree = _Node('root', toLength(0, 10), <_Node?>[
      leaf('a', toLength(0, 3)),
      _Node('b', toLength(0, 4), <_Node?>[
        leaf('b1', toLength(0, 2)),
        leaf('b2', toLength(0, 2)),
      ]),
      leaf('c', toLength(0, 3)),
    ]);
    final NodeReader reader = NodeReader(tree);
    for (final int offset in const <int>[0, 1, 3, 4, 5, 8, 10, 11]) {
      final IReaderAstNode? result =
          reader.readLongestNodeAt(toLength(0, offset), (IReaderAstNode n) =>
              (n as _Node).name != 'b1');
      expect((result as _Node?)?.name, expected['read:$offset'],
          reason: 'offset $offset');
    }
    bool threw = false;
    try {
      reader.readLongestNodeAt(toLength(0, 1), (_) => true);
    } catch (_) {
      threw = true;
    }
    expect(threw, expected['backwards']);
  });
}
