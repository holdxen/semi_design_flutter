// Port of `StateStackImpl` and `StateStackFrame` from vscode-textmate
// `src/grammar/grammar.ts` @faa1ee7b (v9.4.0).
//
// The tokenizer's state between lines: an immutable linked list of "which rule is
// open". Tokenizing a line returns a new stack, and passing it back continues from
// the same place — that is how a `/* ... */` comment spanning fifty lines keeps its
// scope without re-reading the first forty-nine.
//
// Two fields are deliberately NOT part of the persistent state:
//
//   * `_enterPos`  — where on the *current* line this level was pushed;
//   * `_anchorPos` — the `\G` anchor captured when it was pushed.
//
// Both are meaningless across lines (`reset()` clears them), and both are mutable
// even though the rest of the node is final. They exist to detect a grammar that
// pushes and pops without advancing, which would otherwise loop forever.
//
// Equality has two forms, and the difference matters:
//
//   * `equals`            — structural *and* scopes (used to compare end states);
//   * `_structuralEquals` — ignores scopes (used by the state-stack diffing that
//                           lets a renderer reuse a stack from another line).

import 'attributed_scope_stack.dart';
import 'rule.dart';

/// 1:1: `StateStackFrame` — the serialisable form, used by `diffStateStacks`.
class StateStackFrame {
  const StateStackFrame({
    required this.ruleId,
    this.enterPos,
    this.anchorPos,
    required this.beginRuleCapturedEOL,
    required this.endRule,
    required this.nameScopesList,
    required this.contentNameScopesList,
  });

  final int ruleId;
  final int? enterPos;
  final int? anchorPos;
  final bool beginRuleCapturedEOL;
  final String? endRule;
  final List<AttributedScopeStackFrame> nameScopesList;

  /// On top of [nameScopesList].
  final List<AttributedScopeStackFrame> contentNameScopesList;
}

/// 1:1: `StateStackImpl`.
class StateStackImpl {
  StateStackImpl({
    required this.parent,
    required int ruleId,
    required int enterPos,
    required int anchorPos,
    required this.beginRuleCapturedEOL,
    required this.endRule,
    required this.nameScopesList,
    required this.contentNameScopesList,
  })  : _ruleId = ruleId,
        _enterPos = enterPos,
        _anchorPos = anchorPos,
        depth = parent != null ? parent.depth + 1 : 1;

  /// 1:1: `StateStackImpl.NULL` — the "no previous state" sentinel.
  ///
  /// `_totalize` compares against it by identity, so it is a single shared instance.
  static final StateStackImpl nullState = StateStackImpl(
    parent: null,
    ruleId: 0,
    enterPos: 0,
    anchorPos: 0,
    beginRuleCapturedEOL: false,
    endRule: null,
    nameScopesList: null,
    contentNameScopesList: null,
  );

  final StateStackImpl? parent;

  /// 1:1: `ruleId`. Private in TS with `getRule` as the accessor; kept private here
  /// for the same reason — callers should resolve through the grammar.
  final int _ruleId;

  int _enterPos;
  int _anchorPos;

  /// Whether the rule that opened this level captured a newline, meaning the next
  /// line starts at `\G` position 0.
  final bool beginRuleCapturedEOL;

  /// The `end` pattern with back-references already substituted, when the rule's
  /// end pattern contains `\1`-style references.
  final String? endRule;

  final AttributedScopeStack? nameScopesList;
  final AttributedScopeStack? contentNameScopesList;

  /// 1:1: `depth` — number of levels, root included.
  final int depth;

  /// 1:1: `equals` — full comparison including scopes.
  bool equals(StateStackImpl? other) {
    if (other == null) return false;
    return _equals(this, other);
  }

  static bool _equals(StateStackImpl a, StateStackImpl b) {
    if (identical(a, b)) return true;
    if (!_structuralEquals(a, b)) return false;
    return AttributedScopeStack.equalsStack(
        a.contentNameScopesList, b.contentNameScopesList);
  }

  /// 1:1: `_structuralEquals` — ignores scope names and metadata.
  static bool _structuralEquals(StateStackImpl? a, StateStackImpl? b) {
    while (true) {
      if (identical(a, b)) return true;
      if (a == null && b == null) return true;
      if (a == null || b == null) return false;

      if (a.depth != b.depth ||
          a._ruleId != b._ruleId ||
          a.endRule != b.endRule) {
        return false;
      }

      a = a.parent;
      b = b.parent;
    }
  }

  /// 1:1: `clone` — returns `this`; the node is immutable once pushed.
  StateStackImpl clone() => this;

  /// 1:1: `_reset` — clears the per-line positions, walking down the whole stack.
  static void _reset(StateStackImpl? el) {
    while (el != null) {
      el._enterPos = -1;
      el._anchorPos = -1;
      el = el.parent;
    }
  }

  /// 1:1: `reset`.
  void reset() => _reset(this);

  /// 1:1: `pop`.
  StateStackImpl? pop() => parent;

  /// 1:1: `safePop` — `pop` that cannot return null.
  StateStackImpl safePop() => parent ?? this;

  /// 1:1: `push`.
  StateStackImpl push({
    required int ruleId,
    required int enterPos,
    required int anchorPos,
    required bool beginRuleCapturedEOL,
    required String? endRule,
    required AttributedScopeStack? nameScopesList,
    required AttributedScopeStack? contentNameScopesList,
  }) =>
      StateStackImpl(
        parent: this,
        ruleId: ruleId,
        enterPos: enterPos,
        anchorPos: anchorPos,
        beginRuleCapturedEOL: beginRuleCapturedEOL,
        endRule: endRule,
        nameScopesList: nameScopesList,
        contentNameScopesList: contentNameScopesList,
      );

  int getEnterPos() => _enterPos;

  int getAnchorPos() => _anchorPos;

  /// 1:1: `getRule`.
  Rule getRule(IRuleRegistry grammar) => grammar.getRule(_ruleId);

  @override
  String toString() {
    final List<String> r = <String>[];
    _writeString(r);
    return '[${r.join(',')}]';
  }

  void _writeString(List<String> res) {
    parent?._writeString(res);
    res.add('($_ruleId, $nameScopesList, $contentNameScopesList)');
  }

  /// 1:1: `withContentNameScopesList` — replaces the content scopes, keeping
  /// identity when nothing changed so downstream `identical` checks still hit.
  StateStackImpl withContentNameScopesList(
    AttributedScopeStack contentNameScopeStack,
  ) {
    if (identical(contentNameScopesList, contentNameScopeStack)) return this;
    return parent!.push(
      ruleId: _ruleId,
      enterPos: _enterPos,
      anchorPos: _anchorPos,
      beginRuleCapturedEOL: beginRuleCapturedEOL,
      endRule: endRule,
      nameScopesList: nameScopesList,
      contentNameScopesList: contentNameScopeStack,
    );
  }

  /// 1:1: `withEndRule`.
  StateStackImpl withEndRule(String endRule) {
    if (this.endRule == endRule) return this;
    return StateStackImpl(
      parent: parent,
      ruleId: _ruleId,
      enterPos: _enterPos,
      anchorPos: _anchorPos,
      beginRuleCapturedEOL: beginRuleCapturedEOL,
      endRule: endRule,
      nameScopesList: nameScopesList,
      contentNameScopesList: contentNameScopesList,
    );
  }

  /// 1:1: `hasSameRuleAs` — endless-loop detection.
  ///
  /// Walks up only while the enter positions agree, so it compares levels pushed at
  /// the same offset on this line.
  bool hasSameRuleAs(StateStackImpl other) {
    StateStackImpl? el = this;
    while (el != null && el._enterPos == other._enterPos) {
      if (el._ruleId == other._ruleId) return true;
      el = el.parent;
    }
    return false;
  }

  /// 1:1: `toStateStackFrame`.
  StateStackFrame toStateStackFrame() => StateStackFrame(
        ruleId: _ruleId,
        beginRuleCapturedEOL: beginRuleCapturedEOL,
        endRule: endRule,
        nameScopesList: nameScopesList
                ?.getExtensionIfDefined(parent?.nameScopesList) ??
            const <AttributedScopeStackFrame>[],
        contentNameScopesList:
            contentNameScopesList?.getExtensionIfDefined(nameScopesList) ??
                const <AttributedScopeStackFrame>[],
      );

  /// 1:1: `StateStackImpl.pushFrame`.
  static StateStackImpl pushFrame(
    StateStackImpl? self,
    StateStackFrame frame,
  ) {
    final AttributedScopeStack? namesScopeList =
        AttributedScopeStack.fromExtension(
            self?.nameScopesList, frame.nameScopesList);
    return StateStackImpl(
      parent: self,
      ruleId: frame.ruleId,
      enterPos: frame.enterPos ?? -1,
      anchorPos: frame.anchorPos ?? -1,
      beginRuleCapturedEOL: frame.beginRuleCapturedEOL,
      endRule: frame.endRule,
      nameScopesList: namesScopeList,
      contentNameScopesList: AttributedScopeStack.fromExtension(
          namesScopeList, frame.contentNameScopesList),
    );
  }
}
