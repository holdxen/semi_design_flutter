// Port of VSCode `bfbf12b35b9`
// `src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/concat23Trees.ts`
// (`concat23Trees`, `concat23TreesOfSameHeight` + the private `heightDiff`/
// `concat`/`append`/`prepend` helpers) — member-for-member.
//
// This is the (2,3)-tree concatenation used by the bracket-pair colorizer;
// it needs only the list-tree core of `ast.ts`, which is ported in
// `lib/src/monaco/textbuffer/ast.dart`.
//
// Dart differences (documented, none behavioural):
//  * Upstream "This mutates the items of the input array!" — the port keeps
//    that contract, so callers must pass a growable `List<AstNode>`
//    (`concat23TreesOfSameHeight` writes `items[i]` in place).
//  * Upstream `let nodeToAppendOfCorrectHeight: AstNode | undefined` uses
//    "undefined" as the "nothing left to insert" marker; Dart uses a nullable
//    local, and the loop body aliases it into a `final` local so type
//    promotion is not invalidated by the branch's own assignment.
//  * Upstream `curNode.makeLastElementMutable()!` is reached only after the
//    `curNode.kind !== AstNodeKind.List` guard; Dart needs the explicit
//    `as ListAstNode` cast that TypeScript performs implicitly (same reason
//    as the casts in `ast.dart`).
//  * `throw new Error('unexpected')` → `StateError('unexpected')` (same
//    impossible-state role).
import 'ast.dart';

/// 1:1: `export function concat23Trees(items: AstNode[]): AstNode | null`.
///
/// Concatenates a list of (2,3) AstNode's into a single (2,3) AstNode.
/// This mutates the items of the input array!
/// If all items have the same height, this method has runtime O(items.length).
/// Otherwise, it has runtime O(items.length * max(log(items.length),
/// items.max(i => i.height))).
AstNode? concat23Trees(List<AstNode> items) {
  if (items.isEmpty) {
    return null;
  }
  if (items.length == 1) {
    return items[0];
  }

  int i = 0;

  /// 1:1: `readNode()`.
  ///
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
        false,
      );
    } else {
      return items[start];
    }
  }

  // The items might not have the same height.
  // We merge all items by using a binary concat operator.
  AstNode first = readNode()!; // There must be a first item
  AstNode? secondOrNull = readNode();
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

  return concat(first, second);
}

/// 1:1: `export function concat23TreesOfSameHeight(items, createImmutableLists
/// = false)`.
AstNode? concat23TreesOfSameHeight(
  List<AstNode> items, [
  bool createImmutableLists = false,
]) {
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
      items[i] = ListAstNode.create23(
        items[j],
        items[j + 1],
        j + 3 == length ? items[j + 2] : null,
        createImmutableLists,
      );
    }
    length = newLength;
  }
  return ListAstNode.create23(
    items[0],
    items[1],
    length >= 3 ? items[2] : null,
    createImmutableLists,
  );
}

/// 1:1: `function heightDiff(node1, node2): number`.
int heightDiff(AstNode node1, AstNode node2) =>
    (node1.listHeight - node2.listHeight).abs();

/// 1:1: `function concat(node1, node2): AstNode`.
AstNode concat(AstNode node1, AstNode node2) {
  if (node1.listHeight == node2.listHeight) {
    return ListAstNode.create23(node1, node2, null, false);
  } else if (node1.listHeight > node2.listHeight) {
    // node1 is the tree we want to insert into
    return append(node1 as ListAstNode, node2);
  } else {
    return prepend(node2 as ListAstNode, node1);
  }
}

/// 1:1: `function append(list, nodeToAppend): AstNode`.
///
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
    if (curNode.kind != AstNodeKind.list) {
      throw StateError('unexpected');
    }
    parents.add(curNode as ListAstNode);
    // assert 2 <= curNode.childrenLength <= 3
    curNode = curNode.makeLastElementMutable()!;
  }
  // assert nodeToAppendOfCorrectHeight!.listHeight == curNode.listHeight
  for (int i = parents.length - 1; i >= 0; i--) {
    final ListAstNode parent = parents[i];
    if (nodeToAppendOfCorrectHeight != null) {
      final AstNode node = nodeToAppendOfCorrectHeight;
      // Can we take the element?
      if (parent.childrenLength >= 3) {
        // assert parent.childrenLength === 3 && parent.listHeight ===
        //   nodeToAppendOfCorrectHeight.listHeight + 1

        // we need to split to maintain (2,3)-tree property.
        // Send the third element + the new element to the parent.
        nodeToAppendOfCorrectHeight = ListAstNode.create23(
          parent.unappendChild()!,
          node,
          null,
          false,
        );
      } else {
        parent.appendChildOfSameHeight(node);
        nodeToAppendOfCorrectHeight = null;
      }
    } else {
      parent.handleChildrenChanged();
    }
  }
  if (nodeToAppendOfCorrectHeight != null) {
    return ListAstNode.create23(list, nodeToAppendOfCorrectHeight, null, false);
  }
  return list;
}

/// 1:1: `function prepend(list, nodeToAppend): AstNode`.
///
/// Prepends the given node to the end of this (2,3) tree.
/// Returns the new root.
AstNode prepend(ListAstNode list, AstNode nodeToAppend) {
  list = list.toMutable();
  AstNode curNode = list;
  final List<ListAstNode> parents = <ListAstNode>[];
  // assert nodeToInsert.listHeight <= curNode.listHeight
  while (nodeToAppend.listHeight != curNode.listHeight) {
    // assert 0 <= nodeToInsert.listHeight < curNode.listHeight
    if (curNode.kind != AstNodeKind.list) {
      throw StateError('unexpected');
    }
    parents.add(curNode as ListAstNode);
    // assert 2 <= curNode.childrenFast.length <= 3
    curNode = curNode.makeFirstElementMutable()!;
  }
  AstNode? nodeToPrependOfCorrectHeight = nodeToAppend;
  // assert nodeToAppendOfCorrectHeight!.listHeight == curNode.listHeight
  for (int i = parents.length - 1; i >= 0; i--) {
    final ListAstNode parent = parents[i];
    if (nodeToPrependOfCorrectHeight != null) {
      final AstNode node = nodeToPrependOfCorrectHeight;
      // Can we take the element?
      if (parent.childrenLength >= 3) {
        // assert parent.childrenLength === 3 && parent.listHeight ===
        //   nodeToAppendOfCorrectHeight.listHeight + 1

        // we need to split to maintain (2,3)-tree property.
        // Send the third element + the new element to the parent.
        nodeToPrependOfCorrectHeight = ListAstNode.create23(
          node,
          parent.unprependChild()!,
          null,
          false,
        );
      } else {
        parent.prependChildOfSameHeight(node);
        nodeToPrependOfCorrectHeight = null;
      }
    } else {
      parent.handleChildrenChanged();
    }
  }
  if (nodeToPrependOfCorrectHeight != null) {
    return ListAstNode.create23(
      nodeToPrependOfCorrectHeight,
      list,
      null,
      false,
    );
  }
  return list;
}
