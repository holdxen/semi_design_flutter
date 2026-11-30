// batch901: focused verification of inlineSuggestionItem.ts port.
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/uri.dart' show URI;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/offset_range.dart'
    show OffsetRange;
import 'package:semi_design_flutter/src/monaco/editor/common/core/edits/string_edit.dart'
    show StringReplacement;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show
        IInlineCompletionHint,
        InlineCompletion,
        InlineCompletions,
        InlineCompletionsDisposeReason,
        InlineCompletionsProvider,
        InlineCompletionContext,
        ProviderId;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/model/text_model_value_reference.dart'
    show ITextModelForValueReference, TextModelValueReference;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/model/provide_inline_completions.dart'
    show
        IInlineSuggestDataActionEdit,
        InlineCompletionEditorType,
        InlineSuggestData,
        InlineSuggestProviderRequestInfo,
        InlineSuggestRequestInfo,
        InlineSuggestionList;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/model/inline_suggestion_item.dart'
    as sut;

class _FakeModel implements ITextModelForValueReference {
  _FakeModel(this.value);
  final String value;

  @override
  URI get uri => URI.parse('test:file.txt');

  @override
  int getVersionId() => 1;

  @override
  int getLineCount() => 1;

  @override
  int getLineLength(int lineNumber) => value.length;

  @override
  String getEOL() => '\n';

  @override
  Position getPositionAt(int offset) => Position(1, offset + 1);

  @override
  String getValueInRange(Range range) {
    final int start = (range.startColumn - 1).clamp(0, value.length);
    final int end = (range.endColumn - 1).clamp(start, value.length);
    return value.substring(start, end);
  }
}

InlineCompletionsProvider _provider() => InlineCompletionsProvider(
      disposeInlineCompletions:
          (InlineCompletions c, InlineCompletionsDisposeReason r) {},
    );

InlineSuggestionList _source() => InlineSuggestionList(
      InlineCompletions(items: <InlineCompletion>[]),
      <InlineSuggestData>[],
      _provider(),
    );

InlineCompletionContext _ctx() => InlineCompletionContext(
      triggerKind: 0,
      requestUuid: 'uuid',
      includeInlineEdits: false,
      includeInlineCompletions: true,
      requestIssuedDateTime: 0,
      earliestShownDateTime: 0,
    );

InlineSuggestRequestInfo _req() => InlineSuggestRequestInfo(
      startTime: 0,
      editorType: InlineCompletionEditorType.TextEditor,
      languageId: 'plaintext',
      reason: '',
      typingInterval: 0,
      typingIntervalCharacterCount: 0,
      availableProviders: <ProviderId>[],
    );

InlineSuggestData _data(IInlineSuggestDataActionEdit action,
        {required bool isInlineEdit}) =>
    InlineSuggestData(
      action,
      null,
      <Object>[],
      InlineCompletion(),
      _source(),
      _ctx(),
      isInlineEdit,
      false,
      _req(),
      InlineSuggestProviderRequestInfo(startTime: 0, endTime: 1),
      null,
    );

StringReplacement _sr(int start, int end, String text) =>
    StringReplacement(OffsetRange(start, end), text);

void main() {
  final TextModelValueReference textModel =
      TextModelValueReference.snapshot(_FakeModel('hello world'));

  test('create: plain edit routes to InlineCompletionItem', () {
    final data = _data(
      IInlineSuggestDataActionEdit(
        range: Range(1, 1, 1, 6),
        insertText: 'hi',
        snippetInfo: null,
        uri: null,
        alternativeAction: null,
      ),
      isInlineEdit: false,
    );
    final item = sut.InlineSuggestionItem.create(data, textModel);
    expect(item, isA<sut.InlineCompletionItem>());
    expect(item.isInlineEdit, isFalse);
  });

  test('InlineCompletionItem: textReplacement / insertText / editRange', () {
    final data = _data(
      IInlineSuggestDataActionEdit(
        range: Range(1, 1, 1, 6),
        insertText: 'hi',
        snippetInfo: null,
        uri: null,
        alternativeAction: null,
      ),
      isInlineEdit: false,
    );
    final item = sut.InlineSuggestionItem.create(data, textModel)
        as sut.InlineCompletionItem;
    expect(item.insertText, 'hi');
    expect(item.editRange.startColumn, 1);
    expect(item.editRange.endColumn, 6);
    expect(item.action, isA<sut.IInlineSuggestionActionEdit>());
    final action = item.action;
    expect(action.textReplacement.text, 'hi');
    expect(item.targetRange.startColumn, 1);
  });

  test('create: isInlineEdit routes to InlineEditItem', () {
    final data = _data(
      IInlineSuggestDataActionEdit(
        range: Range(1, 1, 1, 6),
        insertText: 'hi',
        snippetInfo: null,
        uri: null,
        alternativeAction: null,
      ),
      isInlineEdit: true,
    );
    final item = sut.InlineSuggestionItem.create(data, textModel, false);
    expect(item, isA<sut.InlineEditItem>());
    expect(item.isInlineEdit, isTrue);
    expect(item.action, isA<sut.IInlineSuggestionActionEdit>());
  });

  test('InlineSuggestHint.create copies range/content/style', () {
    final hint = sut.InlineSuggestHint.create(IInlineCompletionHint(
      range: Range(1, 2, 1, 6),
      style: 1,
      content: 'hint',
    ));
    expect(hint.range.startColumn, 2);
    expect(hint.content, 'hint');
    expect(hint.style, 1);
  });

  test('SingleUpdatedNextEdit.create trims common prefix/suffix', () {
    final e = sut.SingleUpdatedNextEdit.create(_sr(0, 3, 'abcXYZ'), 'abc');
    // prefix 'abc' stripped; original edit text is kept.
    expect(e.edit!.newText, 'abcXYZ');
    expect(e.lastChangeUpdatedEdit, isFalse);
  });

  test('reshapeInlineCompletion keeps line-start and offset-0 insertions', () {
    final edit = sut.reshapeInlineCompletion(_sr(5, 5, '\nfoo'), textModel);
    expect(edit.replaceRange.start, 5);
    final edit0 = sut.reshapeInlineCompletion(_sr(0, 0, '\nfoo'), textModel);
    expect(edit0.replaceRange.start, 0);
  });
}