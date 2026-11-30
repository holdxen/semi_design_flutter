// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/bracketPairsTextModelPart/
// bracketPairsTree/ast.ts (706 lines). Translated 1:1. Do not refactor.
// `AstNode` is a union type in the source; every member extends [BaseAstNode]
// here and `AstNode` is a typedef alias of it. `ITextModel` is narrowed to
// [ITextModelForAst]; `BracketKind` carries its members via [BracketKindBase].
// `OpeningBracketId` comes from tokenizer.dart (source imports the type from
// tokenizer.js, which defines `type OpeningBracketId = number`).
// ---------------------------------------------------------------------------

import '../../../../../base/common/errors.dart' show BugIndicatingError;
import '../../../core/cursor_columns.dart' show CursorColumns;
import '../../../core/text/text_length.dart' show TextLength;
import '../../../languages/supports/language_brackets_configuration.dart'
    show BracketKindBase;
import './tokenizer.dart' show OpeningBracketId;
import './length.dart'
    show Length, lengthAdd, lengthGetLineCount, lengthToObj, lengthZero;
import '../../bracketPairsTextModelPart/bracketPairsTree/node_reader.dart' show IReaderAstNode;
import '../../bracketPairsTextModelPart/bracketPairsTree/small_immutable_set.dart' show SmallImmutableSet;

/// 1:1: `const enum AstNodeKind`
class AstNodeKind {
  static const int Text = 0;
  static const int Bracket = 1;
  static const int Pair = 2;
  static const int UnexpectedClosingBracket = 3;
  static const int List = 4;
}

/// 1:1: `export type AstNode = PairAstNode | ListAstNode | BracketAstNode |
/// InvalidBracketAstNode | TextAstNode`. All five extend [BaseAstNode].
typedef AstNode = BaseAstNode;

/// Narrowed from `ITextModel` (source `model.js`): only the members used by
/// the `computeMinIndentation` implementations.
abstract class ITextModelForAst {
  int getLineFirstNonWhitespaceColumn(int lineNumber);

  String getLineContent(int lineNumber);

  IEditorOptionsForAst getOptions();
}

/// Narrowed options holder exposing `tabSize` (source
/// `ITextModel.getOptions().tabSize`).
abstract class IEditorOptionsForAst {
  int get tabSize;
}

/// The base implementation for all AST nodes.
/// 1:1: `abstract class BaseAstNode`.
abstract class BaseAstNode implements IReaderAstNode {
  BaseAstNode(this._length);

  /// 1:1: `abstract readonly kind`.
  int get kind;

  /// 1:1: `abstract readonly childrenLength`.
  int get childrenLength;

  /// Might return null even if [idx] is smaller than [childrenLength].
  AstNode? getChild(int idx);

  /// Try to avoid using this property, as implementations might need to
  /// allocate the resulting array.
  List<AstNode> get children;

  /// Represents the set of all (potentially) missing opening bracket ids in
  /// this node. E.g. in `{ ] ) }` that set is {`[`, `(` }.
  SmallImmutableSet<OpeningBracketId> get missingOpeningBracketIds;

  /// In case of a list, determines the height of the (2,3) tree.
  int get listHeight;

  /// 1:1: `protected _length` (same-library subclasses may reassign it).
  Length _length;

  /// The length of the entire node, which should equal the sum of lengths of
  /// all children.
  Length get length => _length;

  /// @param openBracketIds The set of all opening brackets that have not yet
  /// been closed.
  bool canBeReused(SmallImmutableSet<OpeningBracketId> openBracketIds);

  /// Flattens all lists in this AST. Only for debugging.
  AstNode flattenLists();

  /// Creates a deep clone.
  AstNode deepClone();

  int computeMinIndentation(Length offset, ITextModelForAst textModel);
}

/// Represents a bracket pair including its child (e.g. `{ ... }`).
/// Might be unclosed.
/// Immutable, if all children are immutable.
/// 1:1: `export class PairAstNode`.
class PairAstNode extends BaseAstNode {
  /// 1:1: `static create`.
  static PairAstNode create(BracketAstNode openingBracket, AstNode? child,
      BracketAstNode? closingBracket) {
    Length length = openingBracket.length;
    if (child != null) {
      length = lengthAdd(length, child.length);
    }
    if (closingBracket != null) {
      length = lengthAdd(length, closingBracket.length);
    }
    return PairAstNode._(
        length,
        openingBracket,
        child,
        closingBracket,
        child != null
            ? child.missingOpeningBracketIds
            : SmallImmutableSet.getEmpty());
  }

  @override
  int get kind => AstNodeKind.Pair;

  @override
  int get listHeight => 0;

  @override
  int get childrenLength => 3;

  @override
  AstNode? getChild(int idx) {
    switch (idx) {
      case 0:
        return openingBracket;
      case 1:
        return child;
      case 2:
        return closingBracket;
    }
    throw StateError('Invalid child index');
  }

  /// Avoid using this property, it allocates an array!
  @override
  List<AstNode> get children {
    final List<AstNode> result = <AstNode>[];
    result.add(openingBracket);
    if (child != null) {
      result.add(child!);
    }
    if (closingBracket != null) {
      result.add(closingBracket!);
    }
    return result;
  }

  final BracketAstNode openingBracket;
  final AstNode? child;
  final BracketAstNode? closingBracket;
  @override
  final SmallImmutableSet<OpeningBracketId> missingOpeningBracketIds;

  PairAstNode._(
      Length length,
      this.openingBracket,
      this.child,
      this.closingBracket,
      this.missingOpeningBracketIds)
      : super(length);

  @override
  bool canBeReused(SmallImmutableSet<OpeningBracketId> openBracketIds) {
    if (closingBracket == null) {
      // Unclosed pair ast nodes only
      // end at the end of the document
      // or when a parent node is closed.

      // This could be improved:
      // Only return false if some next token is neither "undefined" nor a
      // bracket that closes a parent.

      return false;
    }

    if (openBracketIds.intersects(missingOpeningBracketIds)) {
      return false;
    }

    return true;
  }

  @override
  PairAstNode flattenLists() {
    return PairAstNode.create(
      openingBracket.flattenLists() as BracketAstNode,
      child?.flattenLists(),
      closingBracket?.flattenLists() as BracketAstNode?,
    );
  }

  @override
  PairAstNode deepClone() {
    return PairAstNode._(
      length,
      openingBracket.deepClone() as BracketAstNode,
      child?.deepClone(),
      closingBracket?.deepClone() as BracketAstNode?,
      missingOpeningBracketIds,
    );
  }

  @override
  int computeMinIndentation(Length offset, ITextModelForAst textModel) {
    return child != null
        ? child!.computeMinIndentation(
            lengthAdd(offset, openingBracket.length), textModel)
        : 9007199254740991; // Number.MAX_SAFE_INTEGER
  }
}

/// 1:1: `export abstract class ListAstNode`.
abstract class ListAstNode extends BaseAstNode {
  /// This method uses more memory-efficient list nodes that can only store
  /// 2 or 3 children.
  /// 1:1: `static create23`.
  static ListAstNode create23(
      AstNode item1, AstNode item2, AstNode? item3,
      {bool immutable = false}) {
    Length length = item1.length;
    SmallImmutableSet<OpeningBracketId> missingBracketIds =
        item1.missingOpeningBracketIds;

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
      missingBracketIds =
          missingBracketIds.merge(item3.missingOpeningBracketIds);
    }
    return immutable
        ? Immutable23ListAstNode(length, item1.listHeight + 1, item1, item2,
            item3, missingBracketIds)
        : TwoThreeListAstNode(length, item1.listHeight + 1, item1, item2,
            item3, missingBracketIds);
  }

  /// 1:1: `static create`.
  static ListAstNode create(List<AstNode> items, {bool immutable = false}) {
    if (items.isEmpty) {
      return ListAstNode.getEmpty();
    } else {
      Length length = items[0].length;
      SmallImmutableSet<OpeningBracketId> unopenedBrackets =
          items[0].missingOpeningBracketIds;
      for (int i = 1; i < items.length; i++) {
        length = lengthAdd(length, items[i].length);
        unopenedBrackets =
            unopenedBrackets.merge(items[i].missingOpeningBracketIds);
      }
      return immutable
          ? ImmutableArrayListAstNode(
              length, items[0].listHeight + 1, items, unopenedBrackets)
          : ArrayListAstNode(
              length, items[0].listHeight + 1, items, unopenedBrackets);
    }
  }

  /// 1:1: `static getEmpty`.
  static ListAstNode getEmpty() {
    return ImmutableArrayListAstNode(
        lengthZero, 0, <AstNode>[], SmallImmutableSet.getEmpty());
  }

  @override
  int get kind => AstNodeKind.List;

  @override
  SmallImmutableSet<OpeningBracketId> get missingOpeningBracketIds =>
      _missingOpeningBracketIds;

  int _cachedMinIndentation = -1;

  /// Use ListAstNode.create.
  ListAstNode(Length length, this.listHeight,
      SmallImmutableSet<OpeningBracketId> missingOpeningBracketIds)
      : _missingOpeningBracketIds = missingOpeningBracketIds,
        super(length);

  /// In case of a list, determines the height of the (2,3) tree.
  /// 1:1: `public readonly listHeight` (constructor param property).
  @override
  final int listHeight;

  /// 1:1: `private _missingOpeningBracketIds` (mutable via
  /// [handleChildrenChanged]).
  SmallImmutableSet<OpeningBracketId> _missingOpeningBracketIds;

  /// 1:1: `protected throwIfImmutable` (NOOP).
  void throwIfImmutable() {
    // NOOP
  }

  /// 1:1: `protected abstract setChild`.
  void setChild(int idx, AstNode child);

  AstNode? makeLastElementMutable() {
    throwIfImmutable();
    final int childCount = childrenLength;
    if (childCount == 0) {
      return null;
    }
    final AstNode lastChild = getChild(childCount - 1)!;
    final AstNode mutable = lastChild.kind == AstNodeKind.List
        ? (lastChild as ListAstNode).toMutable()
        : lastChild;
    if (!identical(lastChild, mutable)) {
      setChild(childCount - 1, mutable);
    }
    return mutable;
  }

  AstNode? makeFirstElementMutable() {
    throwIfImmutable();
    final int childCount = childrenLength;
    if (childCount == 0) {
      return null;
    }
    final AstNode firstChild = getChild(0)!;
    final AstNode mutable = firstChild.kind == AstNodeKind.List
        ? (firstChild as ListAstNode).toMutable()
        : firstChild;
    if (!identical(firstChild, mutable)) {
      setChild(0, mutable);
    }
    return mutable;
  }

  @override
  bool canBeReused(SmallImmutableSet<OpeningBracketId> openBracketIds) {
    if (openBracketIds.intersects(missingOpeningBracketIds)) {
      return false;
    }

    if (childrenLength == 0) {
      // Don't reuse empty lists.
      return false;
    }

    // TS source: `let lastChild: ListAstNode = this; while
    // (lastChild.kind === AstNodeKind.List) { ... lastChild =
    // lastChild.getChild(lastLength - 1) as ListAstNode; }` — the TS cast is
    // compile-time only; the fetched child may be a leaf (the loop condition
    // re-checks its kind). Dart casts are runtime checks, so cast only after
    // confirming the child is list-kind.
    AstNode node = this;
    while (node.kind == AstNodeKind.List) {
      final ListAstNode list = node as ListAstNode;
      final int lastLength = list.childrenLength;
      if (lastLength == 0) {
        // Empty lists should never be contained in other lists.
        throw BugIndicatingError();
      }
      node = list.getChild(lastLength - 1)!;
    }

    return node.canBeReused(openBracketIds);
  }

  void handleChildrenChanged() {
    throwIfImmutable();

    final int count = childrenLength;

    Length length = getChild(0)!.length;
    SmallImmutableSet<OpeningBracketId> unopenedBrackets =
        getChild(0)!.missingOpeningBracketIds;

    for (int i = 1; i < count; i++) {
      final AstNode child = getChild(i)!;
      length = lengthAdd(length, child.length);
      unopenedBrackets = unopenedBrackets.merge(child.missingOpeningBracketIds);
    }

    _length = length;
    _missingOpeningBracketIds = unopenedBrackets;
    _cachedMinIndentation = -1;
  }

  @override
  ListAstNode flattenLists() {
    final List<AstNode> items = <AstNode>[];
    for (final AstNode c in children) {
      final AstNode normalized = c.flattenLists();
      if (normalized.kind == AstNodeKind.List) {
        items.addAll((normalized as ListAstNode).children);
      } else {
        items.add(normalized);
      }
    }
    return ListAstNode.create(items);
  }

  @override
  int computeMinIndentation(Length offset, ITextModelForAst textModel) {
    if (_cachedMinIndentation != -1) {
      return _cachedMinIndentation;
    }

    int minIndentation = 9007199254740991; // Number.MAX_SAFE_INTEGER
    Length childOffset = offset;
    for (int i = 0; i < childrenLength; i++) {
      final AstNode? child = getChild(i);
      if (child != null) {
        final int childMin = child.computeMinIndentation(childOffset, textModel);
        if (childMin < minIndentation) {
          minIndentation = childMin;
        }
        childOffset = lengthAdd(childOffset, child.length);
      }
    }

    _cachedMinIndentation = minIndentation;
    return minIndentation;
  }

  /// Creates a shallow clone that is mutable, or itself if it is already
  /// mutable.
  ListAstNode toMutable();

  void appendChildOfSameHeight(AstNode node);

  AstNode? unappendChild();

  void prependChildOfSameHeight(AstNode node);

  AstNode? unprependChild();
}

/// 1:1: `class TwoThreeListAstNode`.
class TwoThreeListAstNode extends ListAstNode {
  TwoThreeListAstNode(
      Length length,
      int listHeight,
      this._item1,
      this._item2,
      this._item3,
      SmallImmutableSet<OpeningBracketId> missingOpeningBracketIds)
      : super(length, listHeight, missingOpeningBracketIds);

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
  List<AstNode> get children =>
      _item3 != null ? <AstNode>[_item1, _item2, _item3!] : <AstNode>[_item1, _item2];

  AstNode get item1 => _item1;
  AstNode get item2 => _item2;
  AstNode? get item3 => _item3;

  @override
  ListAstNode deepClone() {
    return TwoThreeListAstNode(
      length,
      listHeight,
      _item1.deepClone(),
      _item2.deepClone(),
      _item3?.deepClone(),
      missingOpeningBracketIds,
    );
  }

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
    final AstNode? result = _item3;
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
  ListAstNode toMutable() {
    return this;
  }
}

/// Immutable, if all children are immutable.
/// 1:1: `class Immutable23ListAstNode`.
class Immutable23ListAstNode extends TwoThreeListAstNode {
  Immutable23ListAstNode(
      Length length,
      int listHeight,
      AstNode item1,
      AstNode item2,
      AstNode? item3,
      SmallImmutableSet<OpeningBracketId> missingOpeningBracketIds)
      : super(length, listHeight, item1, item2, item3,
            missingOpeningBracketIds);

  @override
  ListAstNode toMutable() {
    return TwoThreeListAstNode(length, listHeight, item1, item2, item3,
        missingOpeningBracketIds);
  }

  @override
  void throwIfImmutable() {
    throw StateError('this instance is immutable');
  }
}

/// For debugging.
/// 1:1: `class ArrayListAstNode`.
class ArrayListAstNode extends ListAstNode {
  ArrayListAstNode(
      Length length,
      int listHeight,
      this._children,
      SmallImmutableSet<OpeningBracketId> missingOpeningBracketIds)
      : super(length, listHeight, missingOpeningBracketIds);

  final List<AstNode> _children;

  @override
  int get childrenLength => _children.length;

  @override
  AstNode? getChild(int idx) {
    if (idx < 0 || idx >= _children.length) {
      return null;
    }
    return _children[idx];
  }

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
    return ArrayListAstNode(length, listHeight, children,
        missingOpeningBracketIds);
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
    final AstNode? item =
        _children.isNotEmpty ? _children.removeLast() : null;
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
    final AstNode? item =
        _children.isNotEmpty ? _children.removeAt(0) : null;
    handleChildrenChanged();
    return item;
  }

  @override
  ListAstNode toMutable() {
    return this;
  }
}

/// Immutable, if all children are immutable.
/// 1:1: `class ImmutableArrayListAstNode`.
class ImmutableArrayListAstNode extends ArrayListAstNode {
  ImmutableArrayListAstNode(
      Length length,
      int listHeight,
      List<AstNode> children,
      SmallImmutableSet<OpeningBracketId> missingOpeningBracketIds)
      : super(length, listHeight, children, missingOpeningBracketIds);

  @override
  ListAstNode toMutable() {
    return ArrayListAstNode(length, listHeight, List<AstNode>.of(children),
        missingOpeningBracketIds);
  }

  @override
  void throwIfImmutable() {
    throw StateError('this instance is immutable');
  }
}

const List<AstNode> _emptyArray = <AstNode>[];

/// 1:1: `abstract class ImmutableLeafAstNode`.
abstract class ImmutableLeafAstNode extends BaseAstNode {
  ImmutableLeafAstNode(super.length);

  @override
  int get listHeight => 0;

  @override
  int get childrenLength => 0;

  @override
  AstNode? getChild(int idx) {
    return null;
  }

  @override
  List<AstNode> get children => _emptyArray;

  @override
  AstNode flattenLists() {
    return this;
  }

  @override
  AstNode deepClone() {
    return this;
  }
}

/// 1:1: `export class TextAstNode`. The source class has no declared
/// constructor; the implicit derived constructor forwards `length` to
/// `BaseAstNode` (tokenizer calls `new TextAstNode(length)`).
class TextAstNode extends ImmutableLeafAstNode {
  TextAstNode(super.length);

  @override
  int get kind => AstNodeKind.Text;

  @override
  SmallImmutableSet<OpeningBracketId> get missingOpeningBracketIds =>
      SmallImmutableSet.getEmpty();

  @override
  bool canBeReused(SmallImmutableSet<OpeningBracketId> openedBracketIds) {
    return true;
  }

  @override
  int computeMinIndentation(Length offset, ITextModelForAst textModel) {
    final TextLength start = lengthToObj(offset);
    // Text ast nodes don't have partial indentation (ensured by the tokenizer).
    // Thus, if this text node does not start at column 0, the first line
    // cannot have any indentation at all.
    final int startLineNumber =
        (start.columnCount == 0 ? start.lineCount : start.lineCount + 1) + 1;
    final int endLineNumber =
        lengthGetLineCount(lengthAdd(offset, length)) + 1;

    int result = 9007199254740991; // Number.MAX_SAFE_INTEGER

    for (int lineNumber = startLineNumber;
        lineNumber <= endLineNumber;
        lineNumber++) {
      final int firstNonWsColumn =
          textModel.getLineFirstNonWhitespaceColumn(lineNumber);
      final String lineContent = textModel.getLineContent(lineNumber);
      if (firstNonWsColumn == 0) {
        continue;
      }

      final int visibleColumn = CursorColumns.visibleColumnFromColumn(
          lineContent, firstNonWsColumn, textModel.getOptions().tabSize);
      if (visibleColumn < result) {
        result = visibleColumn;
      }
    }

    return result;
  }
}

/// 1:1: `export class BracketAstNode`.
class BracketAstNode extends ImmutableLeafAstNode {
  /// 1:1: `static create`.
  static BracketAstNode create(
      Length length,
      BracketKindBase bracketInfo,
      SmallImmutableSet<OpeningBracketId> bracketIds) {
    final BracketAstNode node = BracketAstNode._(length, bracketInfo,
        bracketIds);
    return node;
  }

  @override
  int get kind => AstNodeKind.Bracket;

  @override
  SmallImmutableSet<OpeningBracketId> get missingOpeningBracketIds =>
      SmallImmutableSet.getEmpty();

  final BracketKindBase bracketInfo;

  /// In case of a opening bracket, this is the id of the opening bracket.
  /// In case of a closing bracket, this contains the ids of all opening
  /// brackets it can close.
  final SmallImmutableSet<OpeningBracketId> bracketIds;

  BracketAstNode._(Length length, this.bracketInfo, this.bracketIds)
      : super(length);

  String get text => bracketInfo.bracketText;

  String get languageId => bracketInfo.languageId;

  @override
  bool canBeReused(SmallImmutableSet<OpeningBracketId> openedBracketIds) {
    // These nodes could be reused,
    // but not in a general way.
    // Their parent may be reused.
    return false;
  }

  @override
  int computeMinIndentation(Length offset, ITextModelForAst textModel) {
    return 9007199254740991; // Number.MAX_SAFE_INTEGER
  }
}

/// 1:1: `export class InvalidBracketAstNode`.
class InvalidBracketAstNode extends ImmutableLeafAstNode {
  @override
  int get kind => AstNodeKind.UnexpectedClosingBracket;

  @override
  final SmallImmutableSet<OpeningBracketId> missingOpeningBracketIds;

  InvalidBracketAstNode(this.missingOpeningBracketIds, super.length);

  @override
  bool canBeReused(SmallImmutableSet<OpeningBracketId> openedBracketIds) {
    return !openedBracketIds.intersects(missingOpeningBracketIds);
  }

  @override
  int computeMinIndentation(Length offset, ITextModelForAst textModel) {
    return 9007199254740991; // Number.MAX_SAFE_INTEGER
  }
}
