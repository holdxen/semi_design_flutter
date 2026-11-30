// 1:1 replay of guidesTextModelPart.ts: indent guides, active indent guide,
// bracket guide class names. Truth: tool/ts2dart/_batch661_truth.cjs ->
// batch661_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/arrays.dart'
    show CallbackIterable;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart' show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart' show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange, Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show FoldingRules, LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show ResolvedLanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/model/guides_text_model_part.dart'
    show
        BracketPairGuidesClassNames,
        GuidesTextModelCarrier,
        GuidesTextModelPart,
        LanguageConfigServiceForGuides;
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_bracket_pairs.dart'
    show
        BracketInfo,
        BracketPairInfo,
        BracketPairWithMinIndentationInfo,
        IFoundBracket,
        IBracketPairsTextModelPart;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch661_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

const List<String> _content = <String>[
  'class A {',
  '  void method() {',
  '    if (true) {',
  '      doSomething();',
  '    }',
  '  }',
  '}',
  '',
  'class B {',
  '  int x = 1;',
  '}',
];

/// 1:1: `GuidesTextModelCarrier` implementation mirroring the TS harness model.
class _FakeModel implements GuidesTextModelCarrier {
  @override
  String getLineContent(int lineNumber) =>
      (lineNumber >= 1 && lineNumber <= _content.length)
          ? _content[lineNumber - 1]
          : '';

  @override
  int getLineCount() => _content.length;

  @override
  int getLineMaxColumn(int lineNumber) => getLineContent(lineNumber).length + 1;

  @override
  String getLanguageId() => 'test';

  @override
  int get tabSize => 4;

  @override
  int get indentSize => 4;

  @override
  bool get bracketPairIndependentColorPoolPerBracketType => false;

  @override
  IBracketPairsTextModelPart get bracketPairs => _FakeBracketPairs();
}

/// 1:1: minimal bracket-pairs part — guides' indent-guide paths here don't
/// read bracket ranges (the bracketGuides path is covered by batch659's
/// intervalTree tests).
class _FakeBracketPairs implements IBracketPairsTextModelPart {
  @override
  CallbackIterable<BracketPairInfo> getBracketPairsInRange(IRange range) =>
      CallbackIterable<BracketPairInfo>((callback) {});

  @override
  CallbackIterable<BracketPairWithMinIndentationInfo>
      getBracketPairsInRangeWithMinIndentation(IRange range) =>
          CallbackIterable<BracketPairWithMinIndentationInfo>((callback) {});

  @override
  CallbackIterable<BracketInfo> getBracketsInRange(IRange range,
          [bool? onlyColorizedBrackets]) =>
      CallbackIterable<BracketInfo>((callback) {});

  @override
  bool hasUnmatchedClosingBracketAfter(dynamic position, String openingBracket) => false;

  @override
  Range? findMatchingBracketUp(String bracket, dynamic position,
          [int? maxDuration]) =>
      null;

  @override
  IFoundBracket? findPrevBracket(dynamic position) => null;
  @override
  IFoundBracket? findNextBracket(dynamic position) => null;
  @override
  List<Range>? findEnclosingBrackets(dynamic position, [int? maxDuration]) => null;
  @override
  List<Range>? matchBracket(dynamic position, [int? maxDuration]) => null;
  @override
  Event<void> get onDidChange => (dynamic listener, [dynamic thisArgs, dynamic disposables]) {
        return DisposableStub();
      };
}

/// 1:1: language configuration stub returning foldingRules.offSide = false.
class _StubLangConfig implements LanguageConfigServiceForGuides {
  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) {
    return ResolvedLanguageConfiguration(
        languageId,
        LanguageConfiguration(
            folding: FoldingRules(offSide: false)));
  }
}

void main() {
  group('guidesTextModelPart.ts (1:1 truth replay)', () {
    late GuidesTextModelPart part;

    setUp(() {
      part = GuidesTextModelPart(_FakeModel(), _StubLangConfig());
    });

    test('getLinesIndentGuides all/partial/blank', () {
      expect(jsonEncode(part.getLinesIndentGuides(1, _content.length)),
          _t['guides:all']);
      expect(jsonEncode(part.getLinesIndentGuides(2, 6)), _t['guides:partial']);
      expect(jsonEncode(part.getLinesIndentGuides(8, 8)), _t['guides:blank']);
    });

    test('getActiveIndentGuide', () {
      final ag3 = part.getActiveIndentGuide(3, 1, _content.length);
      expect(jsonEncode(<int>[
        ag3.startLineNumber, ag3.endLineNumber, ag3.indent,
      ]), _t['active:line3']);
      final ag5 = part.getActiveIndentGuide(5, 1, _content.length);
      expect(jsonEncode(<int>[
        ag5.startLineNumber, ag5.endLineNumber, ag5.indent,
      ]), _t['active:line5']);
      final ag7 = part.getActiveIndentGuide(7, 1, _content.length);
      expect(jsonEncode(<int>[
        ag7.startLineNumber, ag7.endLineNumber, ag7.indent,
      ]), _t['active:line7']);
    });

    test('BracketPairGuidesClassNames', () {
      final BracketPairGuidesClassNames classNames = BracketPairGuidesClassNames();
      expect(classNames.activeClassName, _t['names:active']);
      expect(classNames.getInlineClassNameOfLevel(0), _t['names:level0']);
      expect(classNames.getInlineClassNameOfLevel(7), _t['names:level7']);
      expect(classNames.getInlineClassName(3, 1, true), _t['names:equalType']);
      expect(classNames.getInlineClassName(3, 1, false), _t['names:plain']);
    });
  });
}


class DisposableStub implements IDisposable {
  @override
  void dispose() {}
}
