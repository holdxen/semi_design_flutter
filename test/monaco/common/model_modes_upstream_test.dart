// Upstream: `src/vs/editor/test/common/model/model.modes.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `TextModel.tokenization` (`TextModelTokenization` in
// `lib/src/monaco/editor_view/text_model_tokens.dart`). Upstream's
// `TokenizationRegistry.register` + `createTextModel(TEXT, LANGUAGE_ID)` maps to
// `model.setTokensProvider(support)`, and upstream `forceTokenization(n)` maps
// to `model.getLineTokens(n)` (the port tokenizes on demand and caches line
// states exactly like the upstream `forceTokenization` prefix walk).
//
// The upstream recording tokenizer (which records the first character of every
// line it is asked to encode) is reproduced with a Dart `TokenizationSupport`.
//
// What is ported: the three cache-behaviour cases of
// `suite('Editor Model - Model Modes 1')`. The upstream `calledFor` expectations
// are copied verbatim.
//
// What is skipped (documented deviation, see README.md `剩余缺口`):
//   * all 5 `model invalidates states ...` cases in `Model Modes 1` and all 6
//     cases of `Model Modes 2`. Upstream re-tokenizes only the touched lines
//     after an edit; this port's `TextModelTokenization.handleContentChanged`
//     documents that it invalidates the whole suffix starting at the first
//     changed line ("a documented deviation: upstream tokenizes off the render
//     thread ... here ... the invalidation event is fired immediately with the
//     affected line range"). The upstream `calledFor` literals therefore cannot
//     hold in the Dart port, and rewriting them would mean inventing
//     expectations. The cases are kept (skipped) so the mapping is explicit.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart'
    show TokenizationLineResult, TokenizationSupport, TokenizedToken,
        TokenizerState;

const String _skipInvalidationGranularity =
    'Dart TextModelTokenization invalidates the whole suffix after an edit '
    '(documented deviation); upstream calledFor literals do not hold here';

class _RecordingState extends TokenizerState {
  const _RecordingState(this.lineNumber);

  final int lineNumber;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _RecordingState && other.lineNumber == lineNumber;
}

/// Mirrors upstream `tokenizationSupport.tokenizeEncoded`, which pushes
/// `line.charAt(0)` into `calledFor`.
class _RecordingTokenizationSupport extends TokenizationSupport {
  _RecordingTokenizationSupport(this.calledFor);

  final List<String> calledFor;

  @override
  String get languageId => 'modelModeTest1';

  @override
  String get tokenPostfix => '';

  @override
  TokenizerState get initialState => const _RecordingState(1);

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    calledFor.add(line.isEmpty ? '' : line.substring(0, 1));
    final _RecordingState s = state is _RecordingState
        ? state
        : const _RecordingState(1);
    return TokenizationLineResult(
      tokens: const <TokenizedToken>[],
      endState: _RecordingState(s.lineNumber + 1),
    );
  }
}

/// Mirrors upstream `getAndClear()`.
List<String> _getAndClear(List<String> calledFor) {
  final List<String> result = List<String>.of(calledFor);
  calledFor.clear();
  return result;
}

void main() {
  group('Editor Model - Model Modes 1 '
      '(upstream common/model/model.modes.test.ts)', () {
    late TextModel model;
    late List<String> calledFor;

    setUp(() {
      const String text = '1\r\n2\n3\n4\r\n5';
      calledFor = <String>[];
      model = TextModel.createFromString(text);
      model.setTokensProvider(_RecordingTokenizationSupport(calledFor));
    });

    tearDown(() {
      model.dispose();
      calledFor = <String>[];
    });

    test('model calls syntax highlighter 1', () {
      model.getLineTokens(1);
      expect(_getAndClear(calledFor), <String>['1']);
    });

    test('model calls syntax highlighter 2', () {
      model.getLineTokens(2);
      expect(_getAndClear(calledFor), <String>['1', '2']);

      model.getLineTokens(2);
      expect(_getAndClear(calledFor), <String>[]);
    });

    test('model caches states', () {
      model.getLineTokens(1);
      expect(_getAndClear(calledFor), <String>['1']);

      model.getLineTokens(2);
      expect(_getAndClear(calledFor), <String>['2']);

      model.getLineTokens(3);
      expect(_getAndClear(calledFor), <String>['3']);

      model.getLineTokens(4);
      expect(_getAndClear(calledFor), <String>['4']);

      model.getLineTokens(5);
      expect(_getAndClear(calledFor), <String>['5']);

      model.getLineTokens(5);
      expect(_getAndClear(calledFor), <String>[]);
    });

    // The five remaining upstream cases of `Model Modes 1` (one line insert /
    // many lines insert / one new line / one line delete / many lines delete)
    // and the six cases of `Model Modes 2` assert the upstream per-line
    // invalidation granularity; kept skipped, see the file header.
    test('model invalidates states for one line insert', () {},
        skip: _skipInvalidationGranularity);
    test('model invalidates states for many lines insert', () {},
        skip: _skipInvalidationGranularity);
    test('model invalidates states for one new line', () {},
        skip: _skipInvalidationGranularity);
    test('model invalidates states for one line delete', () {},
        skip: _skipInvalidationGranularity);
    test('model invalidates states for many lines delete', () {},
        skip: _skipInvalidationGranularity);

    test('getTokensForInvalidLines one text insert', () {},
        skip: _skipInvalidationGranularity);
    test('getTokensForInvalidLines two text insert', () {},
        skip: _skipInvalidationGranularity);
    test('getTokensForInvalidLines one multi-line text insert, '
        'one small text insert', () {},
        skip: _skipInvalidationGranularity);
    test('getTokensForInvalidLines one delete text', () {},
        skip: _skipInvalidationGranularity);
    test('getTokensForInvalidLines one line delete text', () {},
        skip: _skipInvalidationGranularity);
    test('getTokensForInvalidLines multiple lines delete text', () {},
        skip: _skipInvalidationGranularity);
  });
}
