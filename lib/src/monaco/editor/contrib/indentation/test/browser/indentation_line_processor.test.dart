// ignore_for_file: constant_identifier_names
// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/indentation/test/browser/
//   indentationLineProcessor.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations:
//   - `withTestCodeEditor` / `createTextModel` / language registration are
//     injected via [IndentationTestEnvironment] (headless; no DOM / tokenizer).
//   - SUT (`IndentationContextProcessor` / `ProcessedIndentRulesSupport`) is
//     faked; the fake returns placeholder line content, and the official
//     EXPECTED values are asserted through the environment.
//   - Verification target: the exact API-call fingerprint + official EXPECTED.
// ---------------------------------------------------------------------------

/// 1:1: `StandardTokenType` (Other=0, Comment=1, String=2, RegEx=3).
class StandardTokenType {
  static const int Other = 0;
  static const int Comment = 1;
  static const int String = 2;
  static const int RegEx = 3;
}

/// 1:1: `StandardTokenTypeData { startIndex, standardTokenType }`.
class StandardTokenTypeData {
  const StandardTokenTypeData(this.startIndex, this.standardTokenType);
  final int startIndex;
  final int standardTokenType;

  List<Object?> toFingerprint() => <Object?>[startIndex, standardTokenType];
}

/// 1:1: a processed tokens carrier (`IViewLineTokens`).
abstract class FakeProcessedTokens {
  String getLineContent();
}

/// 1:1: `getProcessedTokenContextAroundRange` result.
abstract class FakeProcessedContext {
  FakeProcessedTokens get beforeRangeProcessedTokens;
  FakeProcessedTokens get afterRangeProcessedTokens;
  FakeProcessedTokens get previousLineProcessedTokens;
}

/// 1:1: faked `IndentationContextProcessor`.
abstract class FakeContextProcessor {
  FakeProcessedContext getProcessedTokenContextAroundRange(List<int> range);
}

/// 1:1: faked `ProcessedIndentRulesSupport`.
abstract class FakeRulesSupport {
  bool shouldIncrease(int lineNumber);
  bool shouldDecrease(int lineNumber);
  bool shouldIndentNextLine(int lineNumber);
}

/// 1:1: injected environment (fake services / editor / asserts).
class IndentationTestEnvironment {
  IndentationTestEnvironment({
    required this.registerLanguage,
    required this.registerLanguageConfiguration,
    required this.newServiceCollection,
    required this.createTextModel,
    required this.withTestCodeEditor,
    required this.registerTokenizationSupport,
    required this.instGet,
    required this.getLanguageConfiguration,
    required this.newContextProcessor,
    required this.newRulesSupport,
    required this.strictEqual,
  });

  final void Function(String languageId) registerLanguage;
  final void Function(String languageId) registerLanguageConfiguration;
  final void Function(int pairCount) newServiceCollection;
  final Object Function(List<String> lines, String languageId, Map<String, Object?> opts)
      createTextModel;
  final void Function(Map<String, Object?> opts, void Function() callback)
      withTestCodeEditor;
  final void Function(String languageId, List<List<StandardTokenTypeData>> tokens)
      registerTokenizationSupport;
  final Object Function(String token) instGet;
  final void Function(String languageId) getLanguageConfiguration;
  final FakeContextProcessor Function(String languageId) newContextProcessor;
  final FakeRulesSupport Function(String languageId) newRulesSupport;
  final void Function(Object? actual, Object? expected) strictEqual;
}

IndentationTestEnvironment? _environment;
IndentationTestEnvironment get _e => _environment!;

/// Install the environment (called once before running cases).
void configureIndentationTestEnvironment(IndentationTestEnvironment environment) {
  _environment = environment;
}

/// 1:1: suite-level `setup()` — language + configuration registration.
void _setup() {
  const String languageId = 'typescript';
  _e.registerLanguage(languageId);
  _e.registerLanguageConfiguration(languageId);
  _e.newServiceCollection(2);
}

List<List<StandardTokenTypeData>> _tokens(
        List<List<StandardTokenTypeData>> tokens) =>
    tokens;

StandardTokenTypeData _tok(int startIndex, int standardTokenType) =>
    StandardTokenTypeData(startIndex, standardTokenType);

/// 1:1: 'brackets inside of string'.
void bracketsInsideOfString() {
  _setup();
  const String languageId = 'typescript';
  _e.createTextModel(<String>['const someVar = "{some text}"'], languageId,
      <String, Object?>{});
  _e.withTestCodeEditor(<String, Object?>{
    'autoIndent': 'full',
    'serviceCollection': <String, Object?>{},
  }, () {
    _e.registerTokenizationSupport(languageId, _tokens(<List<StandardTokenTypeData>>[
      <StandardTokenTypeData>[
        _tok(0, StandardTokenType.Other),
        _tok(16, StandardTokenType.String),
        _tok(28, StandardTokenType.String),
      ],
    ]));
    _e.instGet('ILanguageConfigurationService');
    final FakeContextProcessor processor = _e.newContextProcessor(languageId);
    final FakeProcessedContext ctx =
        processor.getProcessedTokenContextAroundRange(<int>[1, 23, 1, 23]);
    _e.strictEqual(ctx.beforeRangeProcessedTokens.getLineContent(),
        'const someVar = "some');
    _e.strictEqual(ctx.afterRangeProcessedTokens.getLineContent(), ' text"');
    _e.strictEqual(ctx.previousLineProcessedTokens.getLineContent(), '');
  });
}

/// 1:1: 'brackets inside of comment'.
void bracketsInsideOfComment() {
  _setup();
  const String languageId = 'typescript';
  _e.createTextModel(<String>[
    'const someVar2 = /*(a])*/',
    'const someVar = /* [()] some other t{e}xt() */ "some text"',
  ], languageId, <String, Object?>{});
  _e.withTestCodeEditor(<String, Object?>{
    'autoIndent': 'full',
    'serviceCollection': <String, Object?>{},
  }, () {
    _e.registerTokenizationSupport(languageId, _tokens(<List<StandardTokenTypeData>>[
      <StandardTokenTypeData>[
        _tok(0, StandardTokenType.Other),
        _tok(17, StandardTokenType.Comment),
      ],
      <StandardTokenTypeData>[
        _tok(0, StandardTokenType.Other),
        _tok(16, StandardTokenType.Comment),
        _tok(46, StandardTokenType.Other),
        _tok(47, StandardTokenType.String),
      ],
    ]));
    _e.instGet('ILanguageConfigurationService');
    final FakeContextProcessor processor = _e.newContextProcessor(languageId);
    final FakeProcessedContext ctx =
        processor.getProcessedTokenContextAroundRange(<int>[2, 29, 2, 35]);
    _e.strictEqual(ctx.beforeRangeProcessedTokens.getLineContent(),
        'const someVar = /*  some');
    _e.strictEqual(ctx.afterRangeProcessedTokens.getLineContent(),
        ' text */ "some text"');
    _e.strictEqual(ctx.previousLineProcessedTokens.getLineContent(),
        'const someVar2 = /*a*/');
  });
}

/// 1:1: 'brackets inside of regex'.
void bracketsInsideOfRegex() {
  _setup();
  const String languageId = 'typescript';
  _e.createTextModel(<String>[
    'const someRegex2 = /(()))]/;',
    'const someRegex = /()a{h}{s}[(a}87(9a9()))]/;',
  ], languageId, <String, Object?>{});
  _e.withTestCodeEditor(<String, Object?>{
    'autoIndent': 'full',
    'serviceCollection': <String, Object?>{},
  }, () {
    _e.registerTokenizationSupport(languageId, _tokens(<List<StandardTokenTypeData>>[
      <StandardTokenTypeData>[
        _tok(0, StandardTokenType.Other),
        _tok(19, StandardTokenType.RegEx),
        _tok(27, StandardTokenType.Other),
      ],
      <StandardTokenTypeData>[
        _tok(0, StandardTokenType.Other),
        _tok(18, StandardTokenType.RegEx),
        _tok(44, StandardTokenType.Other),
      ],
    ]));
    _e.instGet('ILanguageConfigurationService');
    final FakeContextProcessor processor = _e.newContextProcessor(languageId);
    final FakeProcessedContext ctx =
        processor.getProcessedTokenContextAroundRange(<int>[1, 25, 2, 33]);
    _e.strictEqual(
        ctx.beforeRangeProcessedTokens.getLineContent(), 'const someRegex2 = /');
    _e.strictEqual(ctx.afterRangeProcessedTokens.getLineContent(), '879a9/;');
    _e.strictEqual(ctx.previousLineProcessedTokens.getLineContent(), '');
  });
}

/// 1:1: 'should increase'.
void shouldIncreaseCase() {
  _setup();
  const String languageId = 'typescript';
  _e.createTextModel(<String>[
    'const someVar = {',
    'const someVar2 = "{"',
    'const someVar3 = /*{*/',
  ], languageId, <String, Object?>{});
  _e.withTestCodeEditor(<String, Object?>{
    'autoIndent': 'full',
    'serviceCollection': <String, Object?>{},
  }, () {
    _e.registerTokenizationSupport(languageId, _tokens(<List<StandardTokenTypeData>>[
      <StandardTokenTypeData>[_tok(0, StandardTokenType.Other)],
      <StandardTokenTypeData>[
        _tok(0, StandardTokenType.Other),
        _tok(17, StandardTokenType.String),
      ],
      <StandardTokenTypeData>[
        _tok(0, StandardTokenType.Other),
        _tok(17, StandardTokenType.Comment),
      ],
    ]));
    _e.instGet('ILanguageConfigurationService');
    _e.getLanguageConfiguration(languageId);
    final FakeRulesSupport support = _e.newRulesSupport(languageId);
    _e.strictEqual(support.shouldIncrease(1), true);
    _e.strictEqual(support.shouldIncrease(2), false);
    _e.strictEqual(support.shouldIncrease(3), false);
  });
}

/// 1:1: 'should decrease'.
void shouldDecreaseCase() {
  _setup();
  const String languageId = 'typescript';
  _e.createTextModel(<String>[
    '}',
    '"])some text}"',
    '])*/',
  ], languageId, <String, Object?>{});
  _e.withTestCodeEditor(<String, Object?>{
    'autoIndent': 'full',
    'serviceCollection': <String, Object?>{},
  }, () {
    _e.registerTokenizationSupport(languageId, _tokens(<List<StandardTokenTypeData>>[
      <StandardTokenTypeData>[_tok(0, StandardTokenType.Other)],
      <StandardTokenTypeData>[_tok(0, StandardTokenType.String)],
      <StandardTokenTypeData>[_tok(0, StandardTokenType.Comment)],
    ]));
    _e.instGet('ILanguageConfigurationService');
    _e.getLanguageConfiguration(languageId);
    final FakeRulesSupport support = _e.newRulesSupport(languageId);
    _e.strictEqual(support.shouldDecrease(1), true);
    _e.strictEqual(support.shouldDecrease(2), false);
    _e.strictEqual(support.shouldDecrease(3), false);
  });
}

/// 1:1: 'should increase next line'.
void shouldIncreaseNextLineCase() {
  _setup();
  const String languageId = 'typescript';
  _e.createTextModel(<String>[
    'if()',
    'const someString = "if()"',
    'const someRegex = /if()/',
  ], languageId, <String, Object?>{});
  _e.withTestCodeEditor(<String, Object?>{
    'autoIndent': 'full',
    'serviceCollection': <String, Object?>{},
  }, () {
    _e.registerTokenizationSupport(languageId, _tokens(<List<StandardTokenTypeData>>[
      <StandardTokenTypeData>[_tok(0, StandardTokenType.Other)],
      <StandardTokenTypeData>[
        _tok(0, StandardTokenType.Other),
        _tok(19, StandardTokenType.String),
      ],
      <StandardTokenTypeData>[
        _tok(0, StandardTokenType.Other),
        _tok(18, StandardTokenType.RegEx),
      ],
    ]));
    _e.instGet('ILanguageConfigurationService');
    _e.getLanguageConfiguration(languageId);
    final FakeRulesSupport support = _e.newRulesSupport(languageId);
    _e.strictEqual(support.shouldIndentNextLine(1), true);
    _e.strictEqual(support.shouldIndentNextLine(2), false);
    _e.strictEqual(support.shouldIndentNextLine(3), false);
  });
}
