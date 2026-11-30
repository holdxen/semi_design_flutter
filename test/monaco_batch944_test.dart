// batch944 — replay of tool/ts2dart/_batch944_truth.json, recorded from the
// real `treeSitterTokenizationImpl.ts` (`getTokens`, `_rangeTokensAsUpdates`,
// `_endOffsetTokensToUint32Array`, `hasTokens`, `_emptyToken*`,
// `captureAtRangeWithInjections`, `_createTokensFromCaptures`).
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/observable_internal/observables/observable_value.dart'
    show observableValue;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/model/tokens/tree_sitter/token_store.dart'
    show TokenQuality, TokenStore, TokenUpdate;
import 'package:semi_design_flutter/src/monaco/editor/common/model/tokens/tree_sitter/tree_sitter_tokenization_impl.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/model/tokens/tree_sitter/tree_sitter_tree.dart'
    show TreeSitterTreeModel;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch944_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

/// Minimal token store standing in for the real one in `getTokens`.
class _FakeTokenStore implements TokenStore {
  _FakeTokenStore(this.tokens);

  final List<TokenUpdate> tokens;

  @override
  List<TokenUpdate> getTokensInRange(int startOffsetInclusive,
          int endOffsetExclusive) =>
      tokens;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Fake text model matching the truth harness's `modelForGetTokens`.
class _FakeTextModel implements TextModelForTreeSitterTokenization {
  _FakeTextModel({
    required this.lineStart,
    required this.lineLength,
  });

  final int lineStart;
  final int lineLength;

  @override
  int getOffsetAt(Position position) =>
      position.column == 1 ? lineStart : lineStart + lineLength;

  @override
  int getLineLength(int lineNumber) => lineLength;

  @override
  int getLineMaxColumn(int lineNumber) =>
      lineNumber == 1 ? lineLength + 1 : 1;

  @override
  int getLineCount() => 3;

  @override
  int getValueLength() => 100;

  @override
  int getVersionId() => 1;

  @override
  bool isDisposed() => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Drives only the members under test; the constructor's autoruns are skipped
/// by using the replay constructor.
class _Harness extends TreeSitterTokenizationImpl {
  _Harness() : super.forReplay();

  static _Harness createBare() => _Harness();

  void installTestModel(_FakeTextModel model) => installTextModel(model);

  void replaceTokenStore(TokenStore store) => installTokenStore(store);
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch944 treeSitterTokenizationImpl (truth replay)', () {
    test('getTokens flattens the token store into (endOffset, metadata) pairs',
        () {
      final Map<String, ({int lineStart, int lineLength, List<TokenUpdate> tokens})>
          cases = <String, ({int lineStart, int lineLength, List<TokenUpdate> tokens})>{
        'single-token-full-line': (
          lineStart: 10,
          lineLength: 5,
          tokens: <TokenUpdate>[TokenUpdate(10, 5, 100)],
        ),
        'two-tokens': (
          lineStart: 0,
          lineLength: 6,
          tokens: <TokenUpdate>[TokenUpdate(0, 2, 7), TokenUpdate(2, 4, 9)],
        ),
        'offset-mid-document': (
          lineStart: 40,
          lineLength: 3,
          tokens: <TokenUpdate>[TokenUpdate(41, 2, 55)],
        ),
        'empty': (lineStart: 0, lineLength: 0, tokens: <TokenUpdate>[]),
      };

      for (final Object? raw in truth['getTokens']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final ({int lineStart, int lineLength, List<TokenUpdate> tokens}) e =
            cases[name]!;

        final _Harness h = buildHarness();
        h.installTestModel(_FakeTextModel(
            lineStart: e.lineStart, lineLength: e.lineLength));
        h.replaceTokenStore(_FakeTokenStore(e.tokens));

        expect(h.getTokens(1), (c['result']! as List<Object?>).cast<int>(),
            reason: name);
      }
    });

    test('rangeTokensAsUpdates skips non-increasing and clips to the start', () {
      final Map<String, ({int rangeOffset, List<EndOffsetToken> tokens, int? starting})>
          cases = <String, ({int rangeOffset, List<EndOffsetToken> tokens, int? starting})>{
        'plain': (
          rangeOffset: 0,
          tokens: <EndOffsetToken>[
            EndOffsetToken(2, 5),
            EndOffsetToken(5, 6),
          ],
          starting: null,
        ),
        'skip-non-increasing': (
          rangeOffset: 10,
          tokens: <EndOffsetToken>[
            EndOffsetToken(3, 1),
            EndOffsetToken(3, 2),
            EndOffsetToken(8, 3),
          ],
          starting: null,
        ),
        'starting-offset-clips-leading': (
          rangeOffset: 100,
          tokens: <EndOffsetToken>[
            EndOffsetToken(1, 1),
            EndOffsetToken(4, 2),
          ],
          starting: 2,
        ),
        'starting-offset-first-token-past': (
          rangeOffset: 100,
          tokens: <EndOffsetToken>[EndOffsetToken(5, 1)],
          starting: 2,
        ),
      };

      final _Harness h = buildHarness();
      for (final Object? raw in truth['rangeTokensAsUpdates']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final ({int rangeOffset, List<EndOffsetToken> tokens, int? starting}) e =
            cases[name]!;

        final List<TokenUpdate> actual = h.rangeTokensAsUpdates(
            e.rangeOffset, e.tokens, e.starting);
        expect(
          actual
              .map((TokenUpdate u) => <String, Object?>{
                    'startOffsetInclusive': u.startOffsetInclusive,
                    'length': u.length,
                    'token': u.token,
                  })
              .toList(),
          (c['updates']! as List<Object?>),
          reason: name,
        );
      }
    });

    test('endOffsetTokensToUint32Array interleaves offsets and metadata', () {
      final Map<String, List<EndOffsetToken>> cases = <String, List<EndOffsetToken>>{
        'two': <EndOffsetToken>[EndOffsetToken(4, 7), EndOffsetToken(9, 8)],
        'empty': <EndOffsetToken>[],
        'one': <EndOffsetToken>[EndOffsetToken(0, 0)],
      };
      final _Harness h = buildHarness();
      for (final Object? raw in truth['endOffsetsToU32']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        expect(h.endOffsetTokensToUint32Array(cases[name]!),
            (c['result']! as List<Object?>).cast<int>(),
            reason: name);
      }
    });

    test('hasTokens short-circuits on version equality and refresh state', () {
      final Map<String, ({int guess, int accurate, bool needsRefresh, Range? range})>
          cases = <String, ({int guess, int accurate, bool needsRefresh, Range? range})>{
        'no-range': (guess: 1, accurate: 2, needsRefresh: false, range: null),
        'versions-equal': (
          guess: 3,
          accurate: 3,
          needsRefresh: true,
          range: Range(1, 1, 1, 5),
        ),
        'needs-refresh': (
          guess: 1,
          accurate: 2,
          needsRefresh: true,
          range: Range(1, 1, 1, 5),
        ),
        'no-refresh': (
          guess: 1,
          accurate: 2,
          needsRefresh: false,
          range: Range(2, 1, 2, 5),
        ),
      };

      for (final Object? raw in truth['hasTokens']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final ({int guess, int accurate, bool needsRefresh, Range? range}) e =
            cases[name]!;

        final _Harness h = buildHarness();
        h.installTestModel(_FakeTextModel(lineStart: 0, lineLength: 4));
        h.installVersions(e.guess, e.accurate);
        h.replaceTokenStore(_RangeNeedsRefreshStore(e.needsRefresh));
        expect(h.hasTokens(e.range), c['result'], reason: name);
      }
    });

    test('emptyToken / emptyTokensForOffsetAndLength match truth', () {
      final Map<String, Object?> empty = truth['emptyToken']! as Map<String, Object?>;
      final _Harness h = buildHarness();
      h.installThemeMetadata(777);
      expect(h.emptyToken(), empty['metadata']);

      for (final Object? raw in empty['cases']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final Map<String, Object?> update = c['update']! as Map<String, Object?>;
        final TokenUpdate actual = h.emptyTokensForOffsetAndLength(
            0, update['length']! as int, update['token']! as int);
        expect(
          <String, Object?>{
            'startOffsetInclusive': actual.startOffsetInclusive,
            'length': actual.length,
            'token': actual.token,
          },
          update,
          reason: c['name']! as String,
        );
      }
    });

    test('captureAtRangeWithInjections preserves capture order and clamping',
        () {
      final Map<String, ({Range range, List<QueryCapture> captures})> cases =
          <String, ({Range range, List<QueryCapture> captures})>{
        'all-inside': (
          range: Range(1, 1, 3, 10),
          captures: <QueryCapture>[
            _capture('a', 1, 2, 1, 5),
            _capture('b', 2, 1, 2, 4),
          ],
        ),
        'clamp-to-range-start': (
          range: Range(2, 5, 4, 8),
          captures: <QueryCapture>[
            _capture('a', 2, 1, 2, 9),
            _capture('b', 3, 2, 3, 4),
          ],
        ),
        'clamp-to-range-end': (
          range: Range(1, 1, 2, 4),
          captures: <QueryCapture>[_capture('a', 2, 2, 5, 9)],
        ),
        'no-captures': (range: Range(1, 1, 1, 1), captures: <QueryCapture>[]),
      };

      for (final Object? raw
          in truth['captureAtRangeWithInjections']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final ({Range range, List<QueryCapture> captures}) e = cases[name]!;

        final _Harness h = buildHarness();
        h.installCaptures(e.captures);
        final List<QueryCapture> out = h.captureAtRangeWithInjections(e.range);
        expect(out.length, c['count'], reason: '$name.count');
        expect(out.map((QueryCapture q) => q.name).toList(), c['names'],
            reason: '$name.names');
      }
    });

    test('createTokensFromCaptures assembles scopes, brackets and gaps', () {
      final _Harness h = buildHarness();
      for (final Object? raw
          in truth['createTokensFromCaptures']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;

        final List<QueryCapture> captures =
            ((_ctCases[name]!.$1) as List<QueryCapture>);
        final int start = _ctCases[name]!.$2;
        final int end = _ctCases[name]!.$3;

        h.installTestModel(_FakeTextModel(lineStart: 0, lineLength: 0));
        h.installEncodedLanguageId(9);
        h.installTreeForCreateTokens(hasTree: name != 'empty-captures-no-tree');

        final ({List<EndOffsetAndScopes> endOffsets, int captureTime})? result =
            h.createTokensFromCaptures(captures, start, end);
        final Object? expected = c['result'];
        if (expected == null) {
          expect(result, isNull, reason: name);
          continue;
        }
        expect(result, isNotNull, reason: name);
        expect(
          result!.endOffsets
              .map((EndOffsetAndScopes t) => <String, Object?>{
                    'endOffset': t.endOffset,
                    'scopes': t.scopes,
                    'bracket': t.bracket,
                    'encodedLanguageId': t.encodedLanguageId,
                  })
              .toList(),
          expected,
          reason: name,
        );
      }
    });

    test('base scopes table and bracket regex match the source', () {
      expect(TREESITTER_BASE_SCOPES, <String, String>{
        'css': 'source.css',
        'typescript': 'source.ts',
        'ini': 'source.ini',
        'regex': 'source.regex',
      });
      expect(BRACKETS.allMatches('a(b)[c]{d}<e>').length, 8);
      expect(BRACKETS.allMatches('abc').length, 0);
    });
  });
}

QueryCapture _capture(String name, int sl, int sc, int el, int ec) =>
    QueryCapture(
      name: name,
      text: name,
      node: CapturedSyntaxNode(
        startIndex: 0,
        endIndex: 1,
        text: name,
        startPosition: Position(sl, sc),
        endPosition: Position(el, ec),
      ),
      encodedLanguageId: 1,
    );

void _nothing() {}

final Map<String, (List<QueryCapture>, int, int)> _ctCases =
    <String, (List<QueryCapture>, int, int)>{
  'single-capture': (
    <QueryCapture>[_indexedCapture('keyword', 0, 3, 'int')],
    0,
    3,
  ),
  'gap-between-captures': (
    <QueryCapture>[
      _indexedCapture('type', 0, 3, 'int'),
      _indexedCapture('variable', 5, 8, 'abc'),
    ],
    0,
    8,
  ),
  'nested-overlapping': (
    <QueryCapture>[
      _indexedCapture('function', 0, 10, 'foo(a,b)'),
      _indexedCapture('identifier', 0, 3, 'foo'),
      _indexedCapture('parameter', 4, 5, 'a'),
    ],
    0,
    10,
  ),
  'bracket-punctuation': (
    <QueryCapture>[
      _indexedCapture('punctuation.bracket', 2, 3, '('),
      _indexedCapture('punctuation.bracket', 4, 5, ')'),
    ],
    0,
    6,
  ),
  'tail-uncaptured': (
    <QueryCapture>[_indexedCapture('keyword', 0, 3, 'int')],
    0,
    7,
  ),
  'clamped-to-range': (
    <QueryCapture>[_indexedCapture('string', 1, 9, 'x')],
    2,
    6,
  ),
  'empty-captures-with-tree': (<QueryCapture>[], 0, 4),
  'empty-captures-no-tree': (<QueryCapture>[], 0, 4),
};

QueryCapture _indexedCapture(String name, int startIndex, int endIndex,
        String text) =>
    QueryCapture(
      name: name,
      text: text,
      node: CapturedSyntaxNode(
        startIndex: startIndex,
        endIndex: endIndex,
        text: text,
        startPosition: Position(1, startIndex + 1),
        endPosition: Position(1, endIndex + 1),
      ),
      encodedLanguageId: 1,
    );

class _RangeNeedsRefreshStore implements TokenStore {
  _RangeNeedsRefreshStore(this.needsRefresh);

  final bool needsRefresh;

  @override
  bool rangeNeedsRefresh(int startOffsetInclusive, int endOffsetExclusive) =>
      needsRefresh;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Builds a harness without running the constructor's autoruns/observables.
_Harness buildHarness() => _Harness.createBare();
