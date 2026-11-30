// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/bracket_pairs_text_model_part/
// bracketPairsTree/concat23Trees.ts (196 lines). Translated 1:1. Do not
// refactor. `AstNode` is the ast.dart typedef alias of `BaseAstNode`.
// ---------------------------------------------------------------------------

import './ast.dart' show AstNode, AstNodeKind, ListAstNode;

/// Concatenates a list of (2,3) AstNode's into a single (2,3) AstNode.
/// This mutates the items of the input array!
/// If all items have the same height, this method has runtime O(items.length).
/// Otherwise, it has runtime
/// O(items.length * max(log(items.length), items.max(i => i.height))).
/// 1:1: `export function concat23Trees`.
AstNode? concat23Trees(List<AstNode> items) {
  if (items.isEmpty) {
    return null;
  }
  if (items.length == 1) {
    return items[0];
  }

  int i = 0;

  /// Reads nodes of same height and concatenates them to a single node.
  AstNode? readNode() {
    if (i >= items.length) {
      return null;
    }
    final int start = i;
    final int height = items[start].listHeight;

    i++;
    while (i < items.length && items[i].listHeight == height) {
      i++;
    }

    if (i - start >= 2) {
      return concat23TreesOfSameHeight(
          start == 0 && i == items.length ? items : items.sublist(start, i),
          false);
    } else {
      return items[start];
    }
  }

  // The items might not have the same height.
  // We merge all items by using a binary concat operator.
  AstNode first = readNode()!; // There must be a first item
  final AstNode? secondOrNull = readNode();
  if (secondOrNull == null) {
    return first;
  }
  AstNode second = secondOrNull;

  for (AstNode? item = readNode(); item != null; item = readNode()) {
    // Prefer concatenating smaller trees, as the runtime of concat depends on
    // the tree height.
    if (heightDiff(first, second) <= heightDiff(second, item)) {
      first = concat(first, second);
      second = item;
    } else {
      second = concat(second, item);
    }
  }

  final AstNode result = concat(first, second);
  return result;
}

/// 1:1: `export function concat23TreesOfSameHeight`.
AstNode? concat23TreesOfSameHeight(List<AstNode> items,
    [bool createImmutableLists = false]) {
  if (items.isEmpty) {
    return null;
  }
  if (items.length == 1) {
    return items[0];
  }

  int length = items.length;
  // All trees have same height, just create parent nodes.
  while (length > 3) {
    final int newLength = length >> 1;
    for (int i = 0; i < newLength; i++) {
      final int j = i << 1;
      items[i] = ListAstNode.create23(items[j], items[j + 1],
          j + 3 == length ? items[j + 2] : null,
          immutable: createImmutableLists);
    }
    length = newLength;
  }
  return ListAstNode.create23(
      items[0], items[1], length >= 3 ? items[2] : null,
      immutable: createImmutableLists);
}

int heightDiff(AstNode node1, AstNode node2) {
  return (node1.listHeight - node2.listHeight).abs();
}

AstNode concat(AstNode node1, AstNode node2) {
  if (node1.listHeight == node2.listHeight) {
    return ListAstNode.create23(node1, node2, null, immutable: false);
  } else if (node1.listHeight > node2.listHeight) {
    // node1 is the tree we want to insert into
    // (listHeight > 0 implies a list-kind node).
    return append(node1 as ListAstNode, node2);
  } else {
    return prepend(node2 as ListAstNode, node1);
  }
}

/// Appends the given node to the end of this (2,3) tree.
/// Returns the new root.
AstNode append(ListAstNode list, AstNode nodeToAppend) {
  list = list.toMutable();
  AstNode curNode = list;
  final List<ListAstNode> parents = <ListAstNode>[];
  AstNode? nodeToAppendOfCorrectHeight;
  while (true) {
    // assert nodeToInsert.listHeight <= curNode.listHeight
    if (nodeToAppend.listHeight == curNode.listHeight) {
      nodeToAppendOfCorrectHeight = nodeToAppend;
      break;
    }
    // assert 0 <= nodeToInsert.listHeight < curNode.listHeight
    if (curNode.kind != AstNodeKind.List) {
      throw StateError('unexpected');
    }
    // TS narrows `curNode` to a list via the literal-typed `kind` check;
    // Dart needs an explicit cast (safe after the guard).
    final ListAstNode listNode = curNode as ListAstNode;
    parents.add(listNode);
    // assert 2 <= curNode.childrenLength <= 3
    curNode = listNode.makeLastElementMutable()!;
  }
  // assert nodeToAppendOfCorrectHeight!.listHeight ===
  // curNode.listHeight
  for (int i = parents.length - 1; i >= 0; i--) {
    final ListAstNode parent = parents[i];
    if (nodeToAppendOfCorrectHeight != null) {
      // Can we take the element?
      if (parent.childrenLength >= 3) {
        // assert parent.childrenLength === 3 && parent.listHeight ===
        // nodeToAppendOfCorrectHeight.listHeight + 1

        // we need to split to maintain (2,3)-tree property.
        // Send the third element + the new element to the parent.
        nodeToAppendOfCorrectHeight = ListAstNode.create23(
            parent.unappendChild()!, nodeToAppendOfCorrectHeight, null,
            immutable: false);
      } else {
        parent.appendChildOfSameHeight(nodeToAppendOfCorrectHeight);
        nodeToAppendOfCorrectHeight = null;
      }
    } else {
      parent.handleChildrenChanged();
    }
  }
  if (nodeToAppendOfCorrectHeight != null) {
    return ListAstNode.create23(
        list, nodeToAppendOfCorrectHeight, null, immutable: false);
  } else {
    return list;
  }
}

/// Prepends the given node to the end of this (2,3) tree.
/// Returns the new root.
AstNode prepend(ListAstNode list, AstNode nodeToAppend) {
  list = list.toMutable();
  AstNode curNode = list;
  final List<ListAstNode> parents = <ListAstNode>[];
  // assert nodeToInsert.listHeight <= curNode.listHeight
  while (nodeToAppend.listHeight != curNode.listHeight) {
    // assert 0 <= nodeToInsert.listHeight < curNode.listHeight
    if (curNode.kind != AstNodeKind.List) {
      throw StateError('unexpected');
    }
    // TS narrows `curNode` to a list via the literal-typed `kind` check;
    // Dart needs an explicit cast (safe after the guard).
    final ListAstNode listNode = curNode as ListAstNode;
    parents.add(listNode);
    // assert 2 <= curNode.childrenFast.length <= 3
    curNode = listNode.makeFirstElementMutable()!;
  }
  AstNode? nodeToPrependOfCorrectHeight = nodeToAppend;
  // assert nodeToAppendOfCorrectHeight!.listHeight === curNode.listHeight
  for (int i = parents.length - 1; i >= 0; i--) {
    final ListAstNode parent = parents[i];
    if (nodeToPrependOfCorrectHeight != null) {
      // Can we take the element?
      if (parent.childrenLength >= 3) {
        // assert parent.childrenLength === 3 && parent.listHeight ===
        // nodeToAppendOfCorrectHeight.listHeight + 1

        // we need to split to maintain (2,3)-tree property.
        // Send the third element + the new element to the parent.
        nodeToPrependOfCorrectHeight = ListAstNode.create23(
            nodeToPrependOfCorrectHeight, parent.unprependChild()!, null,
            immutable: false);
      } else {
        parent.prependChildOfSameHeight(nodeToPrependOfCorrectHeight);
        nodeToPrependOfCorrectHeight = null;
      }
    } else {
      parent.handleChildrenChanged();
    }
  }
  if (nodeToPrependOfCorrectHeight != null) {
    return ListAstNode.create23(
        nodeToPrependOfCorrectHeight, list, null, immutable: false);
  } else {
    return list;
  }
}
