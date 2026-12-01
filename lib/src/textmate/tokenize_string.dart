// Port of vscode-textmate `src/grammar/tokenizeString.ts` @faa1ee7b (v9.4.0).
//
// The tokenizer loop. Everything else in this library exists to support this file.
//
// The algorithm, in one paragraph: a stack of open rules is walked left to right
// over the line. At each position, *one scanner* is consulted — either the current
// rule's own compiled pattern list (its `patterns` plus its `end`), or, when
// injections apply to the current scope path, the best of those too. The match
// either (a) closes the current rule (`endRuleId`), (b) opens a new one, or
// (c) is a one-shot `match` rule. Captures inside the match emit nested tokens.
// Then the position advances to the match's end and the loop repeats until no
// pattern matches, at which point the rest of the line takes the current scopes.
//
// Three "endless loop" guards exist because real grammars contain mistakes that
// would otherwise hang the editor:
//
//   [1] a rule pushed and popped without advancing
//   [2] the same rule pushed without advancing
//   [3] a match rule that matched zero-width
//
// Each one stops the line and emits the remainder with the current scopes. They are
// reproduced exactly, including which stack state they leave behind — the golden
// tests include fixtures (`infinite-loop.json`, issue #12) whose *expected output*
// is "stopped at this point", so the recovery path is observable behaviour.

import 'attributed_scope_stack.dart';
import 'debug.dart';
import 'grammar.dart';
import 'line_tokens.dart';
import 'onig_lib.dart';
import 'rule.dart';
import 'state_stack.dart';

/// 1:1: `TokenizeStringResult`.
class TokenizeStringResult {
  const TokenizeStringResult(this.stack, this.stoppedEarly);

  final StateStackImpl stack;
  final bool stoppedEarly;
}

/// 1:1: `_tokenizeString`.
///
/// [timeLimit] of 0 means "no limit". A non-zero value is a millisecond budget; the
/// loop returns [TokenizeStringResult.stoppedEarly] when it is exceeded.
TokenizeStringResult tokenizeString(
  Grammar grammar,
  OnigString lineText,
  bool isFirstLine,
  int linePos,
  StateStackImpl stack,
  ITokenHandler tokenHandler,
  bool checkWhileConditions,
  int timeLimit,
) {
  bool stop = false;
  int anchorPosition = -1;

  if (checkWhileConditions) {
    final IWhileCheckResult whileCheckResult = _checkWhileConditions(
      grammar,
      lineText,
      isFirstLine,
      linePos,
      stack,
      tokenHandler,
    );
    stack = whileCheckResult.stack;
    linePos = whileCheckResult.linePos;
    isFirstLine = whileCheckResult.isFirstLine;
    anchorPosition = whileCheckResult.anchorPosition;
  }

  final int startTime = DateTime.now().millisecondsSinceEpoch;

  while (!stop) {
    if (timeLimit != 0) {
      final int elapsedTime = DateTime.now().millisecondsSinceEpoch - startTime;
      if (elapsedTime > timeLimit) {
        return TokenizeStringResult(stack, true);
      }
    }
    // `scanNext` mutates `linePos`, `anchorPosition` and `stack` by closing over
    // them; the Dart version returns a small record instead so the loop variables
    // stay local. The control flow is identical.
    final _ScanResult r = _scanNext(
      grammar: grammar,
      lineText: lineText,
      isFirstLine: isFirstLine,
      linePos: linePos,
      stack: stack,
      tokenHandler: tokenHandler,
      anchorPosition: anchorPosition,
    );
    stack = r.stack;
    linePos = r.linePos;
    isFirstLine = r.isFirstLine;
    anchorPosition = r.anchorPosition;
    stop = r.stop;
  }

  return TokenizeStringResult(stack, false);
}

/// The mutable state one `scanNext()` iteration reads and writes.
class _ScanResult {
  const _ScanResult({
    required this.stack,
    required this.linePos,
    required this.isFirstLine,
    required this.anchorPosition,
    required this.stop,
  });

  final StateStackImpl stack;
  final int linePos;
  final bool isFirstLine;
  final int anchorPosition;
  final bool stop;
}

/// 1:1: the body of `scanNext()`.
///
/// TS mutates the enclosing `let` variables. Dart closures can mutate locals too,
/// but making the state explicit keeps the fourteen early returns readable.
_ScanResult _scanNext({
  required Grammar grammar,
  required OnigString lineText,
  required bool isFirstLine,
  required int linePos,
  required StateStackImpl stack,
  required ITokenHandler tokenHandler,
  required int anchorPosition,
}) {
  final int lineLength = lineText.content.length;

  final _MatchResult? r = _matchRuleOrInjections(
    grammar,
    lineText,
    isFirstLine,
    linePos,
    stack,
    anchorPosition,
  );

  if (r == null) {
    // No match: the rest of the line takes the current scopes.
    tokenHandler.handle(stack.contentNameScopesList, lineLength);
    return _ScanResult(
      stack: stack,
      linePos: linePos,
      isFirstLine: isFirstLine,
      anchorPosition: anchorPosition,
      stop: true,
    );
  }

  final List<IOnigCaptureIndex> captureIndices = r.captureIndices;
  final int matchedRuleId = r.matchedRuleId;

  final bool hasAdvanced =
      captureIndices.isNotEmpty && captureIndices[0].end > linePos;

  if (matchedRuleId == endRuleId) {
    // The current rule's `end` matched: close it.
    final BeginEndRule poppedRule = stack.getRule(grammar) as BeginEndRule;

    tokenHandler.handle(
        stack.contentNameScopesList, captureIndices[0].start);
    stack = stack.withContentNameScopesList(stack.nameScopesList!);
    _handleCaptures(
      grammar,
      lineText,
      isFirstLine,
      stack,
      tokenHandler,
      poppedRule.endCaptures,
      captureIndices,
    );
    tokenHandler.handle(stack.contentNameScopesList, captureIndices[0].end);

    final StateStackImpl popped = stack;
    stack = stack.parent!;
    anchorPosition = popped.getAnchorPos();

    if (!hasAdvanced && popped.getEnterPos() == linePos) {
      // [1] Pushed and popped without advancing. Assume the grammar author meant to
      // continue in this state (vscode-textmate#12).
      stack = popped;
      tokenHandler.handle(stack.contentNameScopesList, lineLength);
      return _ScanResult(
        stack: stack,
        linePos: linePos,
        isFirstLine: isFirstLine,
        anchorPosition: anchorPosition,
        stop: true,
      );
    }
  } else {
    // A rule matched: open it.
    final Rule rule = grammar.getRule(matchedRuleId);

    tokenHandler.handle(
        stack.contentNameScopesList, captureIndices[0].start);

    final StateStackImpl beforePush = stack;
    final String? scopeName = rule.getName(lineText.content, captureIndices);
    final AttributedScopeStack nameScopesList =
        stack.contentNameScopesList!.pushAttributed(scopeName, grammar);
    stack = stack.push(
      ruleId: matchedRuleId,
      enterPos: linePos,
      anchorPos: anchorPosition,
      beginRuleCapturedEOL: captureIndices[0].end == lineLength,
      endRule: null,
      nameScopesList: nameScopesList,
      contentNameScopesList: nameScopesList,
    );

    if (rule is BeginEndRule) {
      _handleCaptures(
        grammar,
        lineText,
        isFirstLine,
        stack,
        tokenHandler,
        rule.beginCaptures,
        captureIndices,
      );
      tokenHandler.handle(
          stack.contentNameScopesList, captureIndices[0].end);
      anchorPosition = captureIndices[0].end;

      final String? contentName =
          rule.getContentName(lineText.content, captureIndices);
      final AttributedScopeStack contentNameScopesList =
          nameScopesList.pushAttributed(contentName, grammar);
      stack = stack.withContentNameScopesList(contentNameScopesList);

      if (rule.endHasBackReferences) {
        stack = stack.withEndRule(rule.getEndWithResolvedBackReferences(
          lineText.content,
          captureIndices,
        ));
      }

      if (!hasAdvanced && beforePush.hasSameRuleAs(stack)) {
        // [2] Same rule pushed without advancing.
        stack = stack.pop()!;
        tokenHandler.handle(stack.contentNameScopesList, lineLength);
        return _ScanResult(
          stack: stack,
          linePos: linePos,
          isFirstLine: isFirstLine,
          anchorPosition: anchorPosition,
          stop: true,
        );
      }
    } else if (rule is BeginWhileRule) {
      _handleCaptures(
        grammar,
        lineText,
        isFirstLine,
        stack,
        tokenHandler,
        rule.beginCaptures,
        captureIndices,
      );
      tokenHandler.handle(
          stack.contentNameScopesList, captureIndices[0].end);
      anchorPosition = captureIndices[0].end;
      final String? contentName =
          rule.getContentName(lineText.content, captureIndices);
      final AttributedScopeStack contentNameScopesList =
          nameScopesList.pushAttributed(contentName, grammar);
      stack = stack.withContentNameScopesList(contentNameScopesList);

      if (rule.whileHasBackReferences) {
        stack = stack.withEndRule(rule.getWhileWithResolvedBackReferences(
          lineText.content,
          captureIndices,
        ));
      }

      if (!hasAdvanced && beforePush.hasSameRuleAs(stack)) {
        // [3] Same rule pushed without advancing.
        stack = stack.pop()!;
        tokenHandler.handle(stack.contentNameScopesList, lineLength);
        return _ScanResult(
          stack: stack,
          linePos: linePos,
          isFirstLine: isFirstLine,
          anchorPosition: anchorPosition,
          stop: true,
        );
      }
    } else {
      final MatchRule matchingRule = rule as MatchRule;

      _handleCaptures(
        grammar,
        lineText,
        isFirstLine,
        stack,
        tokenHandler,
        matchingRule.captures,
        captureIndices,
      );
      tokenHandler.handle(
          stack.contentNameScopesList, captureIndices[0].end);
      // A match rule is popped immediately: it never spans past its match.
      stack = stack.pop()!;

      if (!hasAdvanced) {
        // [4] A match rule matched zero-width.
        stack = stack.safePop();
        tokenHandler.handle(stack.contentNameScopesList, lineLength);
        return _ScanResult(
          stack: stack,
          linePos: linePos,
          isFirstLine: isFirstLine,
          anchorPosition: anchorPosition,
          stop: true,
        );
      }
    }
  }

  if (captureIndices[0].end > linePos) {
    // Advance the stream.
    linePos = captureIndices[0].end;
    isFirstLine = false;
  }

  return _ScanResult(
    stack: stack,
    linePos: linePos,
    isFirstLine: isFirstLine,
    anchorPosition: anchorPosition,
    stop: false,
  );
}

/// 1:1: `IWhileCheckResult`.
class IWhileCheckResult {
  const IWhileCheckResult({
    required this.stack,
    required this.linePos,
    required this.anchorPosition,
    required this.isFirstLine,
  });

  final StateStackImpl stack;
  final int linePos;
  final int anchorPosition;
  final bool isFirstLine;
}

/// 1:1: `_checkWhileConditions`.
///
/// Walks the stack bottom-to-top and tests each `while` condition in that order.
/// The first failure cuts off everything above it — a `while` region that no longer
/// matches implicitly closes all regions it contained.
///
/// Bottom-to-top matters: the outermost region is tested first, so a failed outer
/// condition pops inner regions that may themselves still be valid.
IWhileCheckResult _checkWhileConditions(
  Grammar grammar,
  OnigString lineText,
  bool isFirstLine,
  int linePos,
  StateStackImpl stack,
  ITokenHandler tokenHandler,
) {
  int anchorPosition = stack.beginRuleCapturedEOL ? 0 : -1;

  final List<_WhileStack> whileRules = <_WhileStack>[];
  for (StateStackImpl? node = stack; node != null; node = node.pop()) {
    final Rule nodeRule = node.getRule(grammar);
    if (nodeRule is BeginWhileRule) {
      whileRules.add(_WhileStack(stack: node, rule: nodeRule));
    }
  }

  while (whileRules.isNotEmpty) {
    final _WhileStack whileRule = whileRules.removeLast();
    final _PreparedRuleSearch prepared = _prepareRuleWhileSearch(
      whileRule.rule,
      grammar,
      whileRule.stack.endRule,
      isFirstLine,
      linePos == anchorPosition,
    );
    final IFindNextMatchResult<int>? r = prepared.ruleScanner.findNextMatchSync(
      lineText,
      linePos,
      prepared.findOptions,
    );

    if (r != null) {
      final int matchedRuleId = r.ruleId;
      if (matchedRuleId != whileRuleId) {
        // Should not happen: the while scanner contains exactly one pattern.
        stack = whileRule.stack.pop()!;
        break;
      }
      if (r.captureIndices.isNotEmpty) {
        tokenHandler.handle(
            whileRule.stack.contentNameScopesList, r.captureIndices[0].start);
        _handleCaptures(
          grammar,
          lineText,
          isFirstLine,
          whileRule.stack,
          tokenHandler,
          whileRule.rule.whileCaptures,
          r.captureIndices,
        );
        tokenHandler.handle(
            whileRule.stack.contentNameScopesList, r.captureIndices[0].end);
        anchorPosition = r.captureIndices[0].end;
        if (r.captureIndices[0].end > linePos) {
          linePos = r.captureIndices[0].end;
          isFirstLine = false;
        }
      }
    } else {
      stack = whileRule.stack.pop()!;
      break;
    }
  }

  return IWhileCheckResult(
    stack: stack,
    linePos: linePos,
    anchorPosition: anchorPosition,
    isFirstLine: isFirstLine,
  );
}

/// 1:1: the `{rule, stack}` pair from `_checkWhileConditions`.
class _WhileStack {
  const _WhileStack({required this.stack, required this.rule});

  final StateStackImpl stack;
  final BeginWhileRule rule;
}

/// 1:1: `IMatchResult`.
class _MatchResult {
  const _MatchResult({
    required this.captureIndices,
    required this.matchedRuleId,
  });

  final List<IOnigCaptureIndex> captureIndices;
  final int matchedRuleId;
}

/// 1:1: `IMatchInjectionsResult`.
class _MatchInjectionsResult {
  const _MatchInjectionsResult({
    required this.priorityMatch,
    required this.captureIndices,
    required this.matchedRuleId,
  });

  /// True when the injection's selector carried `L:`, meaning it wins a tie.
  final bool priorityMatch;
  final List<IOnigCaptureIndex> captureIndices;
  final int matchedRuleId;
}

/// 1:1: `matchRuleOrInjections`.
///
/// An injection wins only if it matches strictly earlier, or ties *and* was declared
/// with `L:` priority. Otherwise the grammar's own rule keeps the position.
_MatchResult? _matchRuleOrInjections(
  Grammar grammar,
  OnigString lineText,
  bool isFirstLine,
  int linePos,
  StateStackImpl stack,
  int anchorPosition,
) {
  final _MatchResult? matchResult =
      _matchRule(grammar, lineText, isFirstLine, linePos, stack, anchorPosition);

  final List<Injection> injections = grammar.getInjections();
  if (injections.isEmpty) return matchResult;

  final _MatchInjectionsResult? injectionResult = _matchInjections(
      injections, grammar, lineText, isFirstLine, linePos, stack, anchorPosition);
  if (injectionResult == null) return matchResult;
  if (matchResult == null) {
    return _MatchResult(
      captureIndices: injectionResult.captureIndices,
      matchedRuleId: injectionResult.matchedRuleId,
    );
  }

  final int matchResultScore = matchResult.captureIndices[0].start;
  final int injectionResultScore = injectionResult.captureIndices[0].start;

  if (injectionResultScore < matchResultScore ||
      (injectionResult.priorityMatch && injectionResultScore == matchResultScore)) {
    return _MatchResult(
      captureIndices: injectionResult.captureIndices,
      matchedRuleId: injectionResult.matchedRuleId,
    );
  }
  return matchResult;
}

/// 1:1: `matchRule`.
_MatchResult? _matchRule(
  Grammar grammar,
  OnigString lineText,
  bool isFirstLine,
  int linePos,
  StateStackImpl stack,
  int anchorPosition,
) {
  final Rule rule = stack.getRule(grammar);
  final _PreparedRuleSearch prepared = _prepareRuleSearch(
    rule,
    grammar,
    stack.endRule,
    isFirstLine,
    linePos == anchorPosition,
  );

  final IFindNextMatchResult<int>? r = prepared.ruleScanner
      .findNextMatchSync(lineText, linePos, prepared.findOptions);

  if (r != null) {
    return _MatchResult(
      captureIndices: r.captureIndices,
      matchedRuleId: r.ruleId,
    );
  }
  return null;
}

/// 1:1: `matchInjections`.
///
/// Injections are pre-sorted by priority, so the first one that starts at the
/// earliest offset wins; the loop can stop as soon as it reaches `linePos`.
_MatchInjectionsResult? _matchInjections(
  List<Injection> injections,
  Grammar grammar,
  OnigString lineText,
  bool isFirstLine,
  int linePos,
  StateStackImpl stack,
  int anchorPosition,
) {
  // The lower the better.
  int bestMatchRating = 0x7FFFFFFF;
  List<IOnigCaptureIndex>? bestMatchCaptureIndices;
  int bestMatchRuleId = 0;
  int bestMatchResultPriority = 0;

  final List<String> scopes = stack.contentNameScopesList!.getScopeNames();

  for (final Injection injection in injections) {
    if (!injection.matcher(scopes)) {
      // The injection selector does not match this stack.
      continue;
    }
    final Rule rule = grammar.getRule(injection.ruleId);
    final _PreparedRuleSearch prepared = _prepareRuleSearch(
      rule,
      grammar,
      null,
      isFirstLine,
      linePos == anchorPosition,
    );
    final IFindNextMatchResult<int>? matchResult = prepared.ruleScanner
        .findNextMatchSync(lineText, linePos, prepared.findOptions);
    if (matchResult == null) continue;

    final int matchRating = matchResult.captureIndices[0].start;
    if (matchRating >= bestMatchRating) {
      // Injections are sorted by priority, so a later one cannot beat this.
      continue;
    }

    bestMatchRating = matchRating;
    bestMatchCaptureIndices = matchResult.captureIndices;
    bestMatchRuleId = matchResult.ruleId;
    bestMatchResultPriority = injection.priority;

    if (bestMatchRating == linePos) {
      // Cannot be beaten.
      break;
    }
  }

  final List<IOnigCaptureIndex>? captureIndices = bestMatchCaptureIndices;
  if (captureIndices != null) {
    return _MatchInjectionsResult(
      priorityMatch: bestMatchResultPriority == -1,
      captureIndices: captureIndices,
      matchedRuleId: bestMatchRuleId,
    );
  }

  return null;
}

/// The two things a prepared search yields.
class _PreparedRuleSearch {
  const _PreparedRuleSearch(this.ruleScanner, this.findOptions);

  final CompiledRule<int> ruleScanner;
  final int findOptions;
}

/// 1:1: `prepareRuleSearch`.
///
/// Two ways to express "this anchor may not match here": recompile the pattern with
/// `\A`/`\G` disabled ([DebugFlags.useOnigurumaFindOptions] false, the default), or
/// pass a `FindOption` bitmask to the scanner. The default path is the second one
/// only in the TS code when the flag is on; here the flag is a compile-time const and
/// the default is anchor rewriting.
_PreparedRuleSearch _prepareRuleSearch(
  Rule rule,
  Grammar grammar,
  String? endRegexSource,
  bool allowA,
  bool allowG,
) {
  if (DebugFlags.useOnigurumaFindOptions) {
    final CompiledRule<int> ruleScanner =
        rule.compile(grammar, endRegexSource) as CompiledRule<int>;
    return _PreparedRuleSearch(ruleScanner, _getFindOptions(allowA, allowG));
  }
  final CompiledRule<int> ruleScanner =
      rule.compileAG(grammar, endRegexSource, allowA, allowG) as CompiledRule<int>;
  return _PreparedRuleSearch(ruleScanner, FindOption.none);
}

/// 1:1: `prepareRuleWhileSearch`.
_PreparedRuleSearch _prepareRuleWhileSearch(
  BeginWhileRule rule,
  Grammar grammar,
  String? endRegexSource,
  bool allowA,
  bool allowG,
) {
  if (DebugFlags.useOnigurumaFindOptions) {
    return _PreparedRuleSearch(
      rule.compileWhile(grammar, endRegexSource),
      _getFindOptions(allowA, allowG),
    );
  }
  return _PreparedRuleSearch(
    rule.compileWhileAG(grammar, endRegexSource, allowA, allowG),
    FindOption.none,
  );
}

/// 1:1: `getFindOptions`.
int _getFindOptions(bool allowA, bool allowG) {
  int options = FindOption.none;
  if (!allowA) options |= FindOption.notBeginString;
  if (!allowG) options |= FindOption.notBeginPosition;
  return options;
}

/// 1:1: `LocalStackElement`.
class LocalStackElement {
  const LocalStackElement(this.scopes, this.endPos);

  final AttributedScopeStack scopes;
  final int endPos;
}

/// 1:1: `handleCaptures`.
///
/// Capture groups nest, and the scanner reports them in a flat array. This walks that
/// array in order, maintaining a local stack of open captures so a group nested inside
/// another emits its inner tokens before the outer ones close.
///
/// A capture whose rule has its own `patterns` is re-tokenized: the captured text is
/// tokenized again as if it were a fresh line, which is how e.g. an interpolated
/// expression inside a string gets its own grammar applied.
void _handleCaptures(
  Grammar grammar,
  OnigString lineText,
  bool isFirstLine,
  StateStackImpl stack,
  ITokenHandler tokenHandler,
  List<CaptureRule?> captures,
  List<IOnigCaptureIndex> captureIndices,
) {
  if (captures.isEmpty) return;

  final String lineTextContent = lineText.content;

  final int len = captures.length < captureIndices.length
      ? captures.length
      : captureIndices.length;
  final List<LocalStackElement> localStack = <LocalStackElement>[];
  final int maxEnd = captureIndices[0].end;

  for (int i = 0; i < len; i++) {
    final CaptureRule? captureRule = captures[i];
    if (captureRule == null) continue; // Not interested.

    final IOnigCaptureIndex captureIndex = captureIndices[i];

    if (captureIndex.length == 0) continue; // Nothing really captured.

    if (captureIndex.start > maxEnd) break; // Beyond the consumed text.

    // Close every capture that ended at or before this one starts.
    while (localStack.isNotEmpty &&
        localStack[localStack.length - 1].endPos <= captureIndex.start) {
      tokenHandler.handle(
          localStack[localStack.length - 1].scopes,
          localStack[localStack.length - 1].endPos);
      localStack.removeLast();
    }

    if (localStack.isNotEmpty) {
      tokenHandler.handle(
          localStack[localStack.length - 1].scopes, captureIndex.start);
    } else {
      tokenHandler.handle(stack.contentNameScopesList, captureIndex.start);
    }

    if (captureRule.retokenizeCapturedWithRuleId != 0) {
      // Re-tokenize the captured slice with the capture's own patterns.
      final String? scopeName =
          captureRule.getName(lineTextContent, captureIndices);
      final AttributedScopeStack nameScopesList =
          stack.contentNameScopesList!.pushAttributed(scopeName, grammar);
      final String? contentName =
          captureRule.getContentName(lineTextContent, captureIndices);
      final AttributedScopeStack contentNameScopesList =
          nameScopesList.pushAttributed(contentName, grammar);

      final StateStackImpl stackClone = stack.push(
        ruleId: captureRule.retokenizeCapturedWithRuleId,
        enterPos: captureIndex.start,
        anchorPos: -1,
        beginRuleCapturedEOL: false,
        endRule: null,
        nameScopesList: nameScopesList,
        contentNameScopesList: contentNameScopesList,
      );
      final OnigString onigSubStr = grammar
          .createOnigString(lineTextContent.substring(0, captureIndex.end));
      tokenizeString(
        grammar,
        onigSubStr,
        isFirstLine && captureIndex.start == 0,
        captureIndex.start,
        stackClone,
        tokenHandler,
        false,
        // No time limit.
        0,
      );
      disposeOnigString(onigSubStr);
      continue;
    }

    final String? captureRuleScopeName =
        captureRule.getName(lineTextContent, captureIndices);
    if (captureRuleScopeName != null) {
      final AttributedScopeStack base = localStack.isNotEmpty
          ? localStack[localStack.length - 1].scopes
          : stack.contentNameScopesList!;
      final AttributedScopeStack captureRuleScopesList =
          base.pushAttributed(captureRuleScopeName, grammar);
      localStack.add(LocalStackElement(
        captureRuleScopesList,
        captureIndex.end,
      ));
    }
  }

  while (localStack.isNotEmpty) {
    tokenHandler.handle(
        localStack[localStack.length - 1].scopes,
        localStack[localStack.length - 1].endPos);
    localStack.removeLast();
  }
}
