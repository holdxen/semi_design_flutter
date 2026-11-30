// batch904: focused verification of inlineCompletionsSource.ts pure logic.
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/cancellation.dart'
    show CancellationTokenSource;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show
        InlineCompletionContextWithoutUuid,
        InlineCompletionsDisposeReason,
        InlineCompletionsProvider,
        InlineCompletionTriggerKind,
        ProviderId;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/model/provide_inline_completions.dart'
    show InlineSuggestRequestInfo;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/model/inline_completions_source.dart'
    as sut;

InlineCompletionContextWithoutUuid _ctx(int triggerKind) =>
    InlineCompletionContextWithoutUuid(
      triggerKind: triggerKind,
      includeInlineEdits: true,
      includeInlineCompletions: true,
      requestIssuedDateTime: 0,
      earliestShownDateTime: 0,
    );

InlineCompletionsProvider _provider() => InlineCompletionsProvider(
      disposeInlineCompletions:
          (Object c, InlineCompletionsDisposeReason r) {},
    );

void main() {
  final Position p1 = Position(1, 1);
  final Position p2 = Position(1, 2);
  final InlineCompletionsProvider a = _provider();
  final InlineCompletionsProvider b = _provider();

  test('UpdateRequest.satisfies: subset of providers + trigger rule', () {
    final r1 = sut.UpdateRequest(
        p1, _ctx(InlineCompletionTriggerKind.Explicit), 5, <InlineCompletionsProvider>{a, b});
    final r2 = sut.UpdateRequest(
        p1, _ctx(InlineCompletionTriggerKind.Automatic), 5, <InlineCompletionsProvider>{a});
    // other is Automatic (or this Explicit) and providers are a subset.
    expect(r1.satisfies(r2), isTrue);
    // other is Explicit, this is Automatic -> trigger rule fails.
    expect(r2.satisfies(r1), isFalse);
    expect(r1.isExplicitRequest, isTrue);
    expect(r2.isExplicitRequest, isFalse);
  });

  test('UpdateRequest.satisfies: position and version must match', () {
    final base = sut.UpdateRequest(
        p1, _ctx(InlineCompletionTriggerKind.Automatic), 5, <InlineCompletionsProvider>{a});
    final otherPosition = sut.UpdateRequest(
        p2, _ctx(InlineCompletionTriggerKind.Automatic), 5, <InlineCompletionsProvider>{a});
    final otherVersion = sut.UpdateRequest(
        p1, _ctx(InlineCompletionTriggerKind.Automatic), 6, <InlineCompletionsProvider>{a});
    expect(base.satisfies(otherPosition), isFalse);
    expect(base.satisfies(otherVersion), isFalse);
  });

  test('UpdateRequest.satisfies: superset providers is not a subset', () {
    final small = sut.UpdateRequest(
        p1, _ctx(InlineCompletionTriggerKind.Explicit), 5, <InlineCompletionsProvider>{a});
    final big = sut.UpdateRequest(
        p1, _ctx(InlineCompletionTriggerKind.Automatic), 5, <InlineCompletionsProvider>{a, b});
    // isSubset(other.providers={a,b}, this.providers={a}) -> false
    expect(small.satisfies(big), isFalse);
  });

  test('InlineCompletionsState.createEmpty / clone', () {
    final empty = sut.InlineCompletionsState.createEmpty();
    expect(empty.inlineCompletions, isEmpty);
    expect(empty.request, isNull);
    final cloned = empty.clone();
    expect(cloned.inlineCompletions, isEmpty);
    empty.dispose();
    cloned.dispose();
  });

  test('isSubset / distinctByKey / moveToFront', () {
    expect(sut.isSubset<int>(<int>{1, 2}, <int>{1, 2, 3}), isTrue);
    expect(sut.isSubset<int>(<int>{1, 4}, <int>{1, 2}), isFalse);
    expect(sut.distinctByKey<int>(<int>[1, 2, 2, 3], (int x) => x),
        <int>[1, 2, 3]);
    expect(sut.moveToFront<int>(2, <int>[1, 2, 3]), <int>[2, 1, 3]);
  });

  test('RequestResponseData setters', () {
    final data = sut.RequestResponseData(
      _ctx(InlineCompletionTriggerKind.Automatic),
      // request info is not read by setters; reuse a minimal instance.
      _req(),
      <InlineCompletionsProvider>[a],
    );
    expect(data.requestUuid, isNull);
    data.setRequestUuid('uuid');
    expect(data.requestUuid, 'uuid');
    data.setNoSuggestionReasonIfNotSet('first');
    data.setNoSuggestionReasonIfNotSet('second');
    expect(data.noSuggestionReason, 'first');
    expect(data.hasProducedSuggestion, isFalse);
    data.setHasProducedSuggestion();
    expect(data.hasProducedSuggestion, isTrue);
  });

  test('UpdateOperation.dispose cancels the token source', () {
    final source = CancellationTokenSource();
    final op = sut.UpdateOperation(
        sut.UpdateRequest(p1, _ctx(InlineCompletionTriggerKind.Automatic), 1,
            <InlineCompletionsProvider>{a}),
        source,
        Future<bool>.value(true));
    expect(source.token.isCancellationRequested, isFalse);
    op.dispose();
    expect(source.token.isCancellationRequested, isTrue);
    source.dispose();
  });
}

InlineSuggestRequestInfo _req() => InlineSuggestRequestInfo(
      startTime: 0,
      editorType: 'textEditor',
      languageId: 'plaintext',
      reason: '',
      typingInterval: 0,
      typingIntervalCharacterCount: 0,
      availableProviders: <ProviderId>[],
    );