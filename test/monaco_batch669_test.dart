// 1:1 replay of model/tokens/tokenizerSyntaxTokenBackend.ts: no-support
// defaults, force/heuristic tokenization + token-change events, line-token
// lookup, insert token type, tokenizeLinesAt, content-change (normal / EOL /
// flush), and background tokenizer completion with token + font events.
// Truth: tool/ts2dart/_batch669_truth.cjs -> batch669_truth.json.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show IPosition, Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange, Range;
import 'package:semi_design_flutter/src/monaco/editor/common/model/tokens/abstract_syntax_token_backend.dart'
    show AttachedViews;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show EncodedTokenizationResult, TokenizationRegistry;
import 'package:semi_design_flutter/src/monaco/editor/common/model/mirror_text_model.dart'
    show IModelContentChange;
import 'package:semi_design_flutter/src/monaco/editor/common/model/tokens/tokenizer_syntax_token_backend.dart'
    show
        FontTokensUpdate,
        IBackgroundTokenizerForSyntaxTokenBackend,
        IModelContentChangedEventForSyntaxTokenBackend,
        TokenizationSupportForSyntaxTokenBackend,
        TokenizerSyntaxTextModel,
        TokenizerSyntaxTokenBackend;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model_tokens.dart'
    show
        IBackgroundTokenizationStoreForTokenModel,
        IStateForTokenization,
        ITextModelForTokenModel;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/contiguous_multiline_tokens.dart'
    show ContiguousMultilineTokens;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch669_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = _loadTruth();

Map<String, Object?> _loadTruth() {
  final Map<String, Object?> t = <String, Object?>{};
  final Object? casesRaw = _truth['cases'];
  if (casesRaw is List<Object?>) {
    for (final Object? raw in casesRaw) {
      final List<Object?> entry = raw as List<Object?>;
      t[entry[0] as String] = entry[1];
    }
  }
  return t;
}

class _FakeState implements IStateForTokenization {
  _FakeState(this.value);
  final int value;
  @override
  IStateForTokenization clone() => _FakeState(value);
  @override
  bool equals(Object other) => other is _FakeState && other.value == value;
}

class _FakeBackgroundTokenizer
    implements IBackgroundTokenizerForSyntaxTokenBackend {
  @override
  void requestTokens(int startLineNumber, int stopLineNumber) {}
  @override
  void reportMismatchingTokens(int lineNumber) {}
  void dispose() {}
}

class _FakeSupport implements TokenizationSupportForSyntaxTokenBackend {
  _FakeSupport({this.withBackground = false});
  final bool withBackground;
  Object? capturedStore;

  @override
  IStateForTokenization getInitialState() => _FakeState(0);

  @override
  EncodedTokenizationResult tokenizeEncoded(
      String text, bool hasEOL, IStateForTokenization state) {
    final Uint32List tokens = Uint32List(2);
    tokens[0] = text.length;
    tokens[1] = (1 << 8) | 1; // StandardTokenType.comment, languageId 1
    return EncodedTokenizationResult(tokens, <Object?>[], state);
  }

  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens => false;

  @override
  IBackgroundTokenizerForSyntaxTokenBackend?
      createBackgroundTokenizer(
          ITextModelForTokenModel textModel,
          IBackgroundTokenizationStoreForTokenModel store) {
    if (!withBackground) return null;
    capturedStore = store;
    return _FakeBackgroundTokenizer();
  }
}

class _FakeTextModel implements TokenizerSyntaxTextModel {
  _FakeTextModel(String value) : lines = value.split('\n');
  List<String> lines;
  final String languageId = 'ts';

  @override
  int getLineCount() => lines.length;

  @override
  String getLanguageId() => languageId;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];

  @override
  int getLineLength(int lineNumber) => lines[lineNumber - 1].length;

  @override
  bool isTooLargeForTokenization() => false;

  @override
  Position validatePosition(IPosition position) =>
      Position(position.lineNumber, position.column);

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) => 1;

  @override
  bool isAttachedToEditor() => false;
}

class _ContentChangedEvent
    implements IModelContentChangedEventForSyntaxTokenBackend {
  _ContentChangedEvent({
    required this.isFlush,
    required this.isEolChange,
    required this.changes,
  });
  @override
  final bool isFlush;
  @override
  final bool isEolChange;
  @override
  final List<IModelContentChange> changes;
}

class _Change implements IModelContentChange {
  _Change(this.range);
  @override
  final IRange range;
  @override
  int get rangeOffset => 0;
  @override
  int get rangeLength => 0;
  @override
  String get text => 'a';
}

class _Harness {
  _Harness(String value, {String languageId = 'ts'}) {
    events = <String, int>{'tokens': 0, 'fonts': 0, 'bg': 0};
    model = _FakeTextModel(value);
    backend = TokenizerSyntaxTokenBackend(
        _codec as dynamic, model, () => languageId, AttachedViews());
    backend.didChangeTokensEmitter.event((dynamic _) {
      events['tokens'] = events['tokens']! + 1;
    });
    backend.didChangeFontTokensEmitter.event((dynamic _) {
      events['fonts'] = events['fonts']! + 1;
    });
    backend.didChangeBackgroundTokenizationStateEmitter.event((dynamic _) {
      events['bg'] = events['bg']! + 1;
    });
  }

  late final _FakeTextModel model;
  late final TokenizerSyntaxTokenBackend backend;
  late final Map<String, int> events;
}

class _Codec implements ILanguageIdCodec {
  @override
  int encodeLanguageId(String languageId) => 1;
  @override
  String decodeLanguageId(int languageId) => 'ts';
}

final _Codec _codec = _Codec();

void main() {
  test('no tokenization support: defaults', () {
    final _Harness h = _Harness('a\nb', languageId: 'ts669-none');
    h.backend.todoResetTokenization();
    expect(h.backend.hasTokens, equals(_t['nosupport:hasTokens']));
    expect(h.backend.getLineTokens(1).getCount(),
        equals(_t['nosupport:lineTokensCount']));
    expect(h.backend.hasAccurateTokensForLine(1),
        equals(_t['nosupport:accurate']));
    expect(h.backend.isCheapToTokenize(1), equals(_t['nosupport:cheap']));
    expect(h.backend.getTokenTypeIfInsertingCharacter(1, 1, 'x'),
        equals(_t['nosupport:insertType']));
    expect(h.backend.tokenizeLinesAt(1, <String>['a']),
        equals(_t['nosupport:tokenizeLinesAt']));
    expect(h.backend.backgroundTokenizationState, equals(_t['nosupport:state']));
    expect(h.events['tokens'], equals(_t['nosupport:tokenEvents']));
  });

  test('support: force tokenization, line tokens, edits', () {
    const String id = 'ts669-support';
    final IDisposable reg =
        TokenizationRegistry.register(id, _FakeSupport());
    addTearDown(reg.dispose);

    final _Harness h = _Harness('a\nbb', languageId: id);
    expect(h.backend.hasTokens, equals(_t['support:hasTokensInitial']));
    h.backend.forceTokenization(2);
    expect(h.backend.hasTokens, equals(_t['support:hasTokensAfterForce']));
    expect(h.events['tokens'], equals(_t['support:tokenEventsAfterForce']));
    expect(h.backend.getLineTokens(1).getCount(),
        equals(_t['support:line1TokenCount']));
    expect(h.backend.getLineTokens(1).getEndOffset(0),
        equals(_t['support:line1EndOffset']));
    expect(h.backend.getTokenTypeIfInsertingCharacter(1, 1, 'x'),
        equals(_t['support:insertType']));
    expect(h.backend.tokenizeLinesAt(1, <String>['a', 'bb'])!.length,
        equals(_t['support:tokenizeLinesAtCount']));

    h.backend.handleDidChangeContent(_ContentChangedEvent(
      isFlush: false,
      isEolChange: false,
      changes: <IModelContentChange>[
        _Change(Range(1, 1, 1, 2)),
      ],
    ));
    final int beforeEol = h.events['tokens']!;
    h.backend.handleDidChangeContent(_ContentChangedEvent(
      isFlush: false,
      isEolChange: true,
      changes: <IModelContentChange>[],
    ));
    expect(h.events['tokens']! - beforeEol, equals(_t['support:eolNoFire']));
    final int beforeFlush = h.events['tokens']!;
    h.backend.handleDidChangeContent(_ContentChangedEvent(
      isFlush: true,
      isEolChange: false,
      changes: <IModelContentChange>[],
    ));
    expect(h.events['tokens']! - beforeFlush, equals(_t['support:flushNoFire']));
    expect(h.backend.hasTokens, equals(_t['support:hasTokensAfterFlush']));
  });

  test('background tokenizer completion + token/font events', () {
    const String id = 'ts669-bg';
    final _FakeSupport support = _FakeSupport(withBackground: true);
    final IDisposable reg = TokenizationRegistry.register(id, support);
    addTearDown(reg.dispose);

    final _Harness h = _Harness('x', languageId: id);
    expect(h.backend.backgroundTokenizationState,
        equals(_t['bg:stateInitial']));
    final dynamic store = support.capturedStore;
    final Uint32List tokens = Uint32List(2);
    tokens[0] = 1;
    tokens[1] = (1 << 8) | 1;
    store.setTokens(<ContiguousMultilineTokens>[
      ContiguousMultilineTokens(1, <Uint32List>[tokens])
    ]);
    expect(h.backend.hasTokens, equals(_t['bg:hasTokensAfterSet']));
    expect(h.events['tokens'], equals(_t['bg:tokenEvents']));
    store.setFontInfo(FontTokensUpdate(<Object?>[1]));
    expect(h.events['fonts'], equals(_t['bg:fontEvents']));
    store.backgroundTokenizationFinished();
    store.backgroundTokenizationFinished();
    expect(h.backend.backgroundTokenizationState,
        equals(_t['bg:stateCompleted']));
    expect(h.events['bg'], equals(_t['bg:bgEvents']));
  });
}