// Port of VSCode `bfbf12b35b9`
// `src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/ast.ts`
// — the (2,3) list-tree core (`AstNode`/`BaseAstNode`, `AstNodeKind`,
// `TextAstNode`, `ListAstNode` + all four list implementations).
//
// Scope of this file (minimum needed by `concat23Trees.ts` and its upstream
// test `concat23Trees.test.ts`): only the node kinds that participate in the
// (2,3) list tree are present. The bracket-aware node kinds of the upstream
// file are intentionally deferred to the batch that ports the parser /
// tokenizer, because they need `BracketKind`, `ITextModel` and
// `CursorColumns` (none of which are relevant to list concatenation):
//  * `PairAstNode`, `BracketAstNode`, `InvalidBracketAstNode` — not ported.
//  * `BaseAstNode.computeMinIndentation(offset, textModel)` — not ported
//    (needs `ITextModel` + `CursorColumns.visibleColumnFromColumn` and the
//    `cachedMinIndentation` field it fills).
//  * The kinds of the deferred nodes are nevertheless declared in
//    [AstNodeKind] so that the upstream test's `node.kind === AstNodeKind.Pair`
//    comparison can be transcribed verbatim.
//
// Dart differences (documented, none behavioural for the ported subset):
//  * Upstream `BaseAstNode` is abstract and `AstNode` is the union of the five
//    node classes. Dart has one class hierarchy, so the base class is named
//    [AstNode] (that is the upstream *type* name every call site uses).
//  * `AstNodeKind` is a numeric `const enum` upstream (Text=0, Bracket=1,
//    Pair=2, UnexpectedClosingBracket=3, List=4); Dart uses an [enum] with the
//    same five members in the same declaration order.
//  * `SmallImmutableSet<OpeningBracketId>` becomes `SmallImmutableSet<int>`
//    (`OpeningBracketId` is a branded number upstream).
//  * Upstream throws `BugIndicatingError` / `new Error(...)`; the port throws
//    [StateError] with the same message text (same "impossible state" role).
//  * Upstream `ListAstNode.create(items)` keeps the caller's array by
//    reference; the port keeps the caller's `List` by reference as well
//    (`concat23TreesOfSameHeight` relies on that in-place mutation).
//  * Upstream `readonly AstNode[] children` is a plain array; Dart returns a
//    `List<AstNode>` (fresh for the (2,3) nodes, the backing list for the
//    array nodes), matching the upstream accessor behaviour.
//  * Upstream `getChild` casts with `as ListAstNode` (compile-time only, no
//    runtime check); the port uses `as ListAstNode` instead of Dart's checked
//    cast, which is why `canBeReused`'s descent re-narrows explicitly.
import 'length.dart';
import 'small_immutable_set.dart';

/// 1:1: `export const enum AstNodeKind { Text = 0, Bracket = 1, Pair = 2,
/// UnexpectedClosingBracket = 3, List = 4 }`.
enum AstNodeKind { text, bracket, pair, unexpectedClosingBracket, list }

/// 1:1: `abstract class BaseAstNode`.
abstract class AstNode {
  /// 1:1: `abstract readonly kind: AstNodeKind`.
  AstNodeKind get kind;

  /// 1:1: `abstract readonly childrenLength: number`.
  int get childrenLength;

  /// 1:1: `abstract getChild(idx: number): AstNode | null`.
  ///
  /// Might return null even if [idx] is smaller than [childrenLength].
  AstNode? getChild(int idx);

  /// 1:1: `abstract readonly children: readonly AstNode[]`.
  ///
  /// Try to avoid using this property, as implementations might need to
  /// allocate the resulting array.
  List<AstNode> get children;

  /// 1:1: `abstract readonly missingOpeningBracketIds`:
  /// `SmallImmutableSet<OpeningBracketId>`.
  ///
  /// Represents the set of all (potentially) missing opening bracket ids in
  /// this node. E.g. in `{ ] ) }` that set is {`[`, `(` }.
  SmallImmutableSet<int> get missingOpeningBracketIds;

  /// 1:1: `abstract readonly listHeight: number`.
  ///
  /// In case of a list, determines the height of the (2,3) tree.
  int get listHeight;

  /// 1:1: `protected _length: Length`.
  Length _length;

  /// 1:1: `public get length(): Length`.
  ///
  /// The length of the entire node, which should equal the sum of lengths of
  /// all children.
  Length get length => _length;

  AstNode(Length length) : _length = length;

  /// 1:1: `abstract canBeReused(openBracketIds)`.
  ///
  /// [openBracketIds] is the set of all opening brackets that have not yet
  /// been closed.
  bool canBeReused(SmallImmutableSet<int> openBracketIds);

  /// 1:1: `abstract flattenLists(): AstNode`.
  ///
  /// Flattens all lists in this AST. Only for debugging.
  AstNode flattenLists();

  /// 1:1: `abstract deepClone(): AstNode`.
  AstNode deepClone();
}

/// 1:1: `export abstract class ListAstNode extends BaseAstNode`.
abstract class ListAstNode extends AstNode {
  /// 1:1: `static create23(item1, item2, item3, immutable = false)`.
  ///
  /// This method uses more memory-efficient list nodes that can only store 2
  /// or 3 children.
  static ListAstNode create23(
    AstNode item1,
    AstNode item2,
    AstNode? item3, [
    bool immutable = false,
  ]) {
    Length length = item1.length;
    SmallImmutableSet<int> missingBracketIds = item1.missingOpeningBracketIds;

    if (item1.listHeight != item2.listHeight) {
      throw StateError('Invalid list heights');
    }

    length = lengthAdd(length, item2.length);
    missingBracketIds = missingBracketIds.merge(item2.missingOpeningBracketIds);

    if (item3 != null) {
      if (item1.listHeight != item3.listHeight) {
        throw StateError('Invalid list heights');
      }
      length = lengthAdd(length, item3.length);
      missingBracketIds = missingBracketIds.merge(
        item3.missingOpeningBracketIds,
      );
    }
    return immutable
        ? Immutable23ListAstNode(
            length,
            item1.listHeight + 1,
            item1,
            item2,
            item3,
            missingBracketIds,
          )
        : TwoThreeListAstNode(
            length,
            item1.listHeight + 1,
            item1,
            item2,
            item3,
            missingBracketIds,
          );
  }

  /// 1:1: `static create(items: AstNode[], immutable = false)`.
  static ListAstNode create(List<AstNode> items, [bool immutable = false]) {
    if (items.isEmpty) {
      return getEmpty();
    }
    Length length = items[0].length;
    SmallImmutableSet<int> unopenedBrackets = items[0].missingOpeningBracketIds;
    for (int i = 1; i < items.length; i++) {
      length = lengthAdd(length, items[i].length);
      unopenedBrackets = unopenedBrackets.merge(
        items[i].missingOpeningBracketIds,
      );
    }
    return immutable
        ? ImmutableArrayListAstNode(
            length,
            items[0].listHeight + 1,
            items,
            unopenedBrackets,
          )
        : ArrayListAstNode(
            length,
            items[0].listHeight + 1,
            items,
            unopenedBrackets,
          );
  }

  /// 1:1: `static getEmpty()`.
  static ListAstNode getEmpty() => ImmutableArrayListAstNode(
    lengthZero,
    0,
    const <AstNode>[],
    SmallImmutableSet.getEmpty<int>(),
  );

  ListAstNode(
    super.length,
    this.listHeight,
    SmallImmutableSet<int> missingOpeningBracketIds,
  ) : _missingOpeningBracketIds = missingOpeningBracketIds;

  SmallImmutableSet<int> _missingOpeningBracketIds;

  /// 1:1: `public get kind(): AstNodeKind.List`.
  @override
  AstNodeKind get kind => AstNodeKind.list;

  /// 1:1: `public get missingOpeningBracketIds()`.
  @override
  SmallImmutableSet<int> get missingOpeningBracketIds =>
      _missingOpeningBracketIds;

  /// 1:1: `public readonly listHeight`.
  @override
  final int listHeight;

  /// 1:1: `protected throwIfImmutable(): void` (NOOP in the mutable base).
  void throwIfImmutable() {
    // NOOP
  }

  /// 1:1: `protected abstract setChild(idx: number, child: AstNode): void`.
  void setChild(int idx, AstNode child);

  /// 1:1: `makeLastElementMutable(): AstNode | undefined`.
  AstNode? makeLastElementMutable() {
    throwIfImmutable();
    final int childCount = childrenLength;
    if (childCount == 0) {
      return null;
    }
    final AstNode lastChild = getChild(childCount - 1)!;
    final AstNode mutable = lastChild.kind == AstNodeKind.list
        ? (lastChild as ListAstNode).toMutable()
        : lastChild;
    if (!identical(lastChild, mutable)) {
      setChild(childCount - 1, mutable);
    }
    return mutable;
  }

  /// 1:1: `makeFirstElementMutable(): AstNode | undefined`.
  AstNode? makeFirstElementMutable() {
    throwIfImmutable();
    final int childCount = childrenLength;
    if (childCount == 0) {
      return null;
    }
    final AstNode firstChild = getChild(0)!;
    final AstNode mutable = firstChild.kind == AstNodeKind.list
        ? (firstChild as ListAstNode).toMutable()
        : firstChild;
    if (!identical(firstChild, mutable)) {
      setChild(0, mutable);
    }
    return mutable;
  }

  /// 1:1: `canBeReused(openBracketIds): boolean`.
  @override
  bool canBeReused(SmallImmutableSet<int> openBracketIds) {
    if (openBracketIds.intersects(missingOpeningBracketIds)) {
      return false;
    }

    if (childrenLength == 0) {
      // Don't reuse empty lists.
      return false;
    }

    AstNode lastChild = this;
    while (lastChild.kind == AstNodeKind.list) {
      final ListAstNode listChild = lastChild as ListAstNode;
      final int lastLength = listChild.childrenLength;
      if (lastLength == 0) {
        // Empty lists should never be contained in other lists.
        throw StateError(
          'Empty lists should never be contained in other lists',
        );
      }
      lastChild = listChild.getChild(lastLength - 1)!;
    }

    return lastChild.canBeReused(openBracketIds);
  }

  /// 1:1: `handleChildrenChanged(): void`.
  void handleChildrenChanged() {
    throwIfImmutable();

    final int count = childrenLength;

    Length length = getChild(0)!.length;
    SmallImmutableSet<int> unopenedBrackets = getChild(0)!
        .missingOpeningBracketIds;

    for (int i = 1; i < count; i++) {
      final AstNode child = getChild(i)!;
      length = lengthAdd(length, child.length);
      unopenedBrackets = unopenedBrackets.merge(child.missingOpeningBracketIds);
    }

    _length = length;
    _missingOpeningBracketIds = unopenedBrackets;
  }

  /// 1:1: `flattenLists(): ListAstNode`.
  @override
  ListAstNode flattenLists() {
    final List<AstNode> items = <AstNode>[];
    for (final AstNode c in children) {
      final AstNode normalized = c.flattenLists();
      if (normalized.kind == AstNodeKind.list) {
        items.addAll(normalized.children);
      } else {
        items.add(normalized);
      }
    }
    return ListAstNode.create(items);
  }

  /// 1:1: `abstract toMutable(): ListAstNode`.
  ///
  /// Creates a shallow clone that is mutable, or itself if it is already
  /// mutable.
  ListAstNode toMutable();

  /// 1:1: `abstract appendChildOfSameHeight(node)`.
  void appendChildOfSameHeight(AstNode node);

  /// 1:1: `abstract unappendChild(): AstNode | undefined`.
  AstNode? unappendChild();

  /// 1:1: `abstract prependChildOfSameHeight(node)`.
  void prependChildOfSameHeight(AstNode node);

  /// 1:1: `abstract unprependChild(): AstNode | undefined`.
  AstNode? unprependChild();
}

/// 1:1: `class TwoThreeListAstNode extends ListAstNode`.
class TwoThreeListAstNode extends ListAstNode {
  TwoThreeListAstNode(
    Length length,
    int listHeight,
    this._item1,
    this._item2,
    this._item3,
    SmallImmutableSet<int> missingOpeningBracketIds,
  ) : super(length, listHeight, missingOpeningBracketIds);

  AstNode _item1;
  AstNode _item2;
  AstNode? _item3;

  @override
  int get childrenLength => _item3 != null ? 3 : 2;

  @override
  AstNode? getChild(int idx) {
    switch (idx) {
      case 0:
        return _item1;
      case 1:
        return _item2;
      case 2:
        return _item3;
    }
    throw StateError('Invalid child index');
  }

  @override
  void setChild(int idx, AstNode node) {
    switch (idx) {
      case 0:
        _item1 = node;
        return;
      case 1:
        _item2 = node;
        return;
      case 2:
        _item3 = node;
        return;
    }
    throw StateError('Invalid child index');
  }

  @override
  List<AstNode> get children => _item3 != null
      ? <AstNode>[_item1, _item2, _item3!]
      : <AstNode>[_item1, _item2];

  AstNode get item1 => _item1;

  AstNode get item2 => _item2;

  AstNode? get item3 => _item3;

  @override
  ListAstNode deepClone() => TwoThreeListAstNode(
    length,
    listHeight,
    _item1.deepClone(),
    _item2.deepClone(),
    _item3?.deepClone(),
    missingOpeningBracketIds,
  );

  @override
  void appendChildOfSameHeight(AstNode node) {
    if (_item3 != null) {
      throw StateError('Cannot append to a full (2,3) tree node');
    }
    throwIfImmutable();
    _item3 = node;
    handleChildrenChanged();
  }

  @override
  AstNode? unappendChild() {
    if (_item3 == null) {
      throw StateError('Cannot remove from a non-full (2,3) tree node');
    }
    throwIfImmutable();
    final AstNode result = _item3!;
    _item3 = null;
    handleChildrenChanged();
    return result;
  }

  @override
  void prependChildOfSameHeight(AstNode node) {
    if (_item3 != null) {
      throw StateError('Cannot prepend to a full (2,3) tree node');
    }
    throwIfImmutable();
    _item3 = _item2;
    _item2 = _item1;
    _item1 = node;
    handleChildrenChanged();
  }

  @override
  AstNode? unprependChild() {
    if (_item3 == null) {
      throw StateError('Cannot remove from a non-full (2,3) tree node');
    }
    throwIfImmutable();
    final AstNode result = _item1;
    _item1 = _item2;
    _item2 = _item3!;
    _item3 = null;

    handleChildrenChanged();
    return result;
  }

  @override
  ListAstNode toMutable() => this;
}

/// 1:1: `class Immutable23ListAstNode extends TwoThreeListAstNode`
/// ("Immutable, if all children are immutable").
class Immutable23ListAstNode extends TwoThreeListAstNode {
  Immutable23ListAstNode(
    super.length,
    super.listHeight,
    super.item1,
    super.item2,
    super.item3,
    super.missingOpeningBracketIds,
  );

  @override
  ListAstNode toMutable() => TwoThreeListAstNode(
    length,
    listHeight,
    item1,
    item2,
    item3,
    missingOpeningBracketIds,
  );

  @override
  void throwIfImmutable() {
    throw StateError('this instance is immutable');
  }
}

/// 1:1: `class ArrayListAstNode extends ListAstNode` ("For debugging").
class ArrayListAstNode extends ListAstNode {
  ArrayListAstNode(
    Length length,
    int listHeight,
    this._children,
    SmallImmutableSet<int> missingOpeningBracketIds,
  ) : super(length, listHeight, missingOpeningBracketIds);

  final List<AstNode> _children;

  @override
  int get childrenLength => _children.length;

  @override
  AstNode? getChild(int idx) => _children[idx];

  @override
  void setChild(int idx, AstNode child) {
    _children[idx] = child;
  }

  @override
  List<AstNode> get children => _children;

  @override
  ListAstNode deepClone() {
    final List<AstNode> children = <AstNode>[];
    for (int i = 0; i < _children.length; i++) {
      children.add(_children[i].deepClone());
    }
    return ArrayListAstNode(
      length,
      listHeight,
      children,
      missingOpeningBracketIds,
    );
  }

  @override
  void appendChildOfSameHeight(AstNode node) {
    throwIfImmutable();
    _children.add(node);
    handleChildrenChanged();
  }

  @override
  AstNode? unappendChild() {
    throwIfImmutable();
    final AstNode? item = _children.isEmpty ? null : _children.removeLast();
    handleChildrenChanged();
    return item;
  }

  @override
  void prependChildOfSameHeight(AstNode node) {
    throwIfImmutable();
    _children.insert(0, node);
    handleChildrenChanged();
  }

  @override
  AstNode? unprependChild() {
    throwIfImmutable();
    final AstNode? item = _children.isEmpty ? null : _children.removeAt(0);
    handleChildrenChanged();
    return item;
  }

  @override
  ListAstNode toMutable() => this;
}

/// 1:1: `class ImmutableArrayListAstNode extends ArrayListAstNode`
/// ("Immutable, if all children are immutable").
class ImmutableArrayListAstNode extends ArrayListAstNode {
  ImmutableArrayListAstNode(
    super.length,
    super.listHeight,
    super.children,
    super.missingOpeningBracketIds,
  );

  @override
  ListAstNode toMutable() => ArrayListAstNode(length, listHeight, <AstNode>[
    ...children,
  ], missingOpeningBracketIds);

  @override
  void throwIfImmutable() {
    throw StateError('this instance is immutable');
  }
}

/// 1:1: `const emptyArray: readonly AstNode[] = []`.
const List<AstNode> _emptyArray = <AstNode>[];

/// 1:1: `abstract class ImmutableLeafAstNode extends BaseAstNode`.
abstract class ImmutableLeafAstNode extends AstNode {
  ImmutableLeafAstNode(super.length);

  @override
  int get listHeight => 0;

  @override
  int get childrenLength => 0;

  @override
  AstNode? getChild(int idx) => null;

  @override
  List<AstNode> get children => _emptyArray;

  @override
  AstNode flattenLists() => this;

  @override
  AstNode deepClone() => this;
}

/// 1:1: `export class TextAstNode extends ImmutableLeafAstNode`.
class TextAstNode extends ImmutableLeafAstNode {
  TextAstNode(super.length);

  @override
  AstNodeKind get kind => AstNodeKind.text;

  @override
  SmallImmutableSet<int> get missingOpeningBracketIds =>
      SmallImmutableSet.getEmpty<int>();

  @override
  bool canBeReused(SmallImmutableSet<int> openedBracketIds) => true;
}
