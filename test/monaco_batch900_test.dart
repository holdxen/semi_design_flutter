// batch900: focused verification of provideInlineCompletions.ts port.
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/cancellation.dart'
    as cancel;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show
        IInlineCompletionHint,
        InlineCompletion,
        InlineCompletions,
        InlineCompletionsDisposeReason,
        InlineCompletionsProvider,
        InlineCompletionContext,
        ProviderId;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/utils.dart'
    show ErrorResult;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/model/provide_inline_completions.dart'
    as sut;

class _FakeWord {
  final int startColumn = 4;
}

class _FakeModel {
  int getLineMaxColumn(int lineNumber) => 20;
  Object? getWordAtPosition(Position p) => _FakeWord();
}

InlineCompletionContext _ctx() => InlineCompletionContext(
      triggerKind: 0,
      requestUuid: 'uuid',
      includeInlineEdits: false,
      includeInlineCompletions: true,
      requestIssuedDateTime: 0,
      earliestShownDateTime: 0,
    );

sut.InlineSuggestRequestInfo _req() => sut.InlineSuggestRequestInfo(
      startTime: 0,
      editorType: sut.InlineCompletionEditorType.TextEditor,
      languageId: 'plaintext',
      reason: '',
      typingInterval: 0,
      typingIntervalCharacterCount: 0,
      availableProviders: <ProviderId>[],
    );

sut.InlineSuggestionList _source(
    [InlineCompletionsProvider? provider]) {
  return sut.InlineSuggestionList(
    InlineCompletions(items: <InlineCompletion>[]),
    <sut.InlineSuggestData>[],
    provider ??
        InlineCompletionsProvider(
            disposeInlineCompletions:
                (InlineCompletions c, InlineCompletionsDisposeReason r) {}),
  );
}

sut.InlineSuggestProviderRequestInfo _pri() =>
    sut.InlineSuggestProviderRequestInfo(startTime: 0, endTime: 1);

void main() {
  test('runWhenCancelled: cancelled token runs callback immediately', () {
    int calls = 0;
    final d = sut.runWhenCancelled(cancel.CancellationToken.cancelled, () {
      calls++;
    });
    expect(calls, 1);
    d.dispose();
  });

  test('runWhenCancelled: disposed listener suppresses callback', () {
    int calls = 0;
    final source = cancel.CancellationTokenSource();
    final d = sut.runWhenCancelled(source.token, () {
      calls++;
    });
    d.dispose();
    source.cancel();
    expect(calls, 0);
    source.dispose();
  });

  test('InlineSuggestionList ref counting disposes once at zero', () {
    InlineCompletionsDisposeReason? disposedWith;
    final provider = InlineCompletionsProvider(
      disposeInlineCompletions: (InlineCompletions c, InlineCompletionsDisposeReason r) {
        disposedWith = r;
      },
    );
    final list = _source(provider);
    list.addRef();
    list.addRef();
    list.removeRef();
    expect(disposedWith, isNull);
    list.removeRef();
    expect(disposedWith, isNotNull);
    expect(disposedWith!.kind, InlineCompletionsDisposeReason.other);
  });

  test('getDefaultRange uses word start column and line max column', () {
    final range = sut.getDefaultRange(Position(1, 5), _FakeModel());
    expect(range.startLineNumber, 1);
    expect(range.startColumn, 4);
    expect(range.endLineNumber, 1);
    expect(range.endColumn, 20);
  });

  test('toInlineSuggestData: string insertText -> edit action', () {
    final data = sut.toInlineSuggestData(
      InlineCompletion(insertText: 'abc', range: Range(1, 1, 1, 1)),
      _source(),
      Range(1, 1, 1, 3),
      _FakeModel(),
      null,
      _ctx(),
      _req(),
      _pri(),
    ) as sut.InlineSuggestData;
    expect(data.action, isA<sut.IInlineSuggestDataActionEdit>());
    final edit = data.action! as sut.IInlineSuggestDataActionEdit;
    expect(edit.insertText, 'abc');
    expect(edit.range.startColumn, 1);
  });

  test('toInlineSuggestData: jumpToPosition -> jumpTo action', () {
    final data = sut.toInlineSuggestData(
      InlineCompletion(jumpToPosition: Position(2, 2)),
      _source(),
      Range(1, 1, 1, 3),
      _FakeModel(),
      null,
      _ctx(),
      _req(),
      _pri(),
    ) as sut.InlineSuggestData;
    expect(data.action, isA<sut.IInlineSuggestDataActionJumpTo>());
    final jump = data.action! as sut.IInlineSuggestDataActionJumpTo;
    expect(jump.position.lineNumber, 2);
    expect(jump.position.column, 2);
  });

  test('toInlineSuggestData: hint only keeps null action', () {
    final data = sut.toInlineSuggestData(
      InlineCompletion(
        hint: IInlineCompletionHint(
            range: Range(1, 1, 1, 1), style: 1, content: 'hint'),
      ),
      _source(),
      Range(1, 1, 1, 3),
      _FakeModel(),
      null,
      _ctx(),
      _req(),
      _pri(),
    ) as sut.InlineSuggestData;
    expect(data.action, isNull);
  });

  test('toInlineSuggestData: no insert/jump/hint -> ErrorResult', () {
    final r = sut.toInlineSuggestData(
      InlineCompletion(),
      _source(),
      Range(1, 1, 1, 3),
      _FakeModel(),
      null,
      _ctx(),
      _req(),
      _pri(),
    );
    expect(r, isA<ErrorResult<Object?>>());
  });
}