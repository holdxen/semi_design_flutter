// 1:1 replay of editor/common/model/tokens/tree_sitter/treeSitterSyntaxTokenBackend.ts
// (197 lines) against truth produced by tool/ts2dart/_batch763_truth.cjs
// (real TS + fake model / tokens / treeSitter / service / observable modules).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec, LineTokens;
import 'package:semi_design_flutter/src/monaco/editor/common/model/tokens/tree_sitter/tree_sitter_syntax_token_backend.dart'
    as target;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch763_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// Recursive normalization: every JSON number becomes a double so integer and
/// floating-point decodings of the same value compare equal. Named carriers
/// collapse to their replay label; `LineTokens` collapse to the empty-token
/// pair used by the truth harness.
Object? _norm(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is LineTokens) {
    return <Object?>['empty', value.getLineContent()];
  }
  if (value is _ContentChangeEvent) {
    return <String, Object?>{
      'changes': _norm(value.changes),
      'isFlush': value.isFlush,
    };
  }
  if (value is _TokenChangeEvent) {
    return <String, Object?>{'changes': _norm(value.changes)};
  }
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) =>
          MapEntry<String, Object?>(key.toString(), _norm(v)),
    );
  }
  final String? label = _label(value);
  if (label != null) return label;
  return value;
}

String? _label(Object? value) {
  if (value == null) return null;
  try {
    final Object? name = (value as dynamic).name;
    return name is String ? name : null;
  } catch (_) {
    return null;
  }
}

String _storeId(dynamic reader) =>
    reader is target.ReplayReader ? reader.store.id : 'none';

// ---------------------------------------------------------------------------
// Recorded fakes.
// ---------------------------------------------------------------------------

class _Named {
  _Named(this.name);

  final String name;
}

class _ContentChangeEvent {
  _ContentChangeEvent(this.isFlush, this.changes);

  final bool isFlush;
  final List<Object?> changes;
}

class _TokenChangeEvent {
  _TokenChangeEvent(this.changes);

  final List<Object?> changes;
}

class _Codec implements ILanguageIdCodec {
  final String name = 'codec';

  @override
  int encodeLanguageId(String languageId) => 0;

  @override
  String decodeLanguageId(int languageId) => '';
}

class _ReplayDisposable implements IDisposable {
  _ReplayDisposable(this.s, this.name, this.action);

  final _State s;
  final String name;
  final void Function()? action;
  bool _disposed = false;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    action?.call();
  }
}

class _Parser {
  _Parser(this.s) {
    s.parserCreates++;
    s.parserCounter++;
    name = 'parser${s.parserCounter}';
  }

  final _State s;
  late final String name;

  void setLanguage(Object? language) =>
      s.parserSetLanguages.add(_norm(language));

  void delete() => s.parserDeletes++;
}

class _ParserClass {
  _ParserClass(this.s);

  final _State s;
  final String name = 'ParserClass';

  _Parser call() => _Parser(s);
}

class _Tree implements IDisposable {
  _Tree(this.s, this.languageId) {
    s.treeCounter++;
    name = 'tree${s.treeCounter}';
  }

  final _State s;
  final Object? languageId;
  late final String name;

  void handleContentChange(Object? e) =>
      s.treeCalls.add(<Object?>[name, 'handleContentChange', _norm(e)]);

  @override
  void dispose() => s.disposals.add(name);
}

class _Tok implements IDisposable {
  _Tok(this.s) {
    s.tokCounter++;
    name = 'tok${s.tokCounter}';
  }

  final _State s;
  late final String name;

  Object onDidChangeTokens(void Function(dynamic e) listener) {
    s.tokenEventListeners['$name:tokens'] = listener;
    return _ReplayDisposable(s, 'listener:$name:tokens', null);
  }

  Object onDidChangeBackgroundTokenization(void Function(dynamic e) listener) {
    s.tokenEventListeners['$name:bg'] = listener;
    return _ReplayDisposable(s, 'listener:$name:bg', null);
  }

  LineTokens getLineTokens(int line) {
    s.tokCalls.add(<Object?>[name, 'getLineTokens', line]);
    return LineTokens.createEmpty('lineTokens:$name:$line', s.codec);
  }

  void handleContentChanged(Object? e) =>
      s.tokCalls.add(<Object?>[name, 'handleContentChanged', _norm(e)]);

  bool hasAccurateTokensForLine(int line) {
    s.tokCalls.add(<Object?>[name, 'hasAccurateTokensForLine', line]);
    return s.accurateLines.contains(line);
  }

  void tokenizeEncoded(int line) =>
      s.tokCalls.add(<Object?>[name, 'tokenizeEncoded', line]);

  List<LineTokens>? tokenizeLinesAt(int line, List<String> lines) {
    s.tokCalls.add(<Object?>[name, 'tokenizeLinesAt', line, _norm(lines)]);
    return s.tokenizeLinesAtResult;
  }

  bool hasTokens() {
    s.tokCalls.add(<Object?>[name, 'hasTokens']);
    return s.hasTokens;
  }

  @override
  void dispose() => s.disposals.add(name);
}

class _InstantiationService {
  _InstantiationService(this.s);

  final _State s;

  Object createInstance(Object ctor, Object? a1,
      [Object? a2, Object? a3, Object? a4, Object? a5]) {
    final String ctorName = ctor == target.TreeSitterTree
        ? 'TreeSitterTree'
        : ctor == target.TreeSitterTokenizationImpl
            ? 'TreeSitterTokenizationImpl'
            : ctor.toString();
    final List<Object?> args = <Object?>[ctorName, _norm(a1), _norm(a2),
      _norm(a3), _norm(a4)];
    if (ctor == target.TreeSitterTree) args.add(_norm(a5));
    s.creates.add(args);
    if (ctor == target.TreeSitterTree) return _Tree(s, a1);
    if (ctor == target.TreeSitterTokenizationImpl) return _Tok(s);
    return _Named('$ctorName:instance');
  }
}

class _LibraryService {
  _LibraryService(this.s);

  final _State s;

  Future<Object> getParserClass() {
    s.serviceCalls.add(<Object?>['getParserClass']);
    return Future<Object>.value(s.parserClass);
  }

  Object? getLanguage(Object? language, bool failOnError, dynamic reader) {
    s.serviceCalls.add(<Object?>[
      'getLanguage',
      _norm(language),
      failOnError,
      _storeId(reader),
    ]);
    return s.languages[language];
  }

  Object? getInjectionQueries(Object? language, dynamic reader) {
    s.serviceCalls.add(<Object?>[
      'getInjectionQueries',
      _norm(language),
      _storeId(reader),
    ]);
    return s.injectionQueries[language];
  }

  Object? getHighlightingQueries(Object? language, dynamic reader) {
    s.serviceCalls.add(<Object?>[
      'getHighlightingQueries',
      _norm(language),
      _storeId(reader),
    ]);
    return s.highlightingQueries[language];
  }
}

class _TextModel {
  _TextModel(this.s);

  final _State s;
  final String name = 'textModel';

  String getLineContent(int line) => s.lineContents[line] ?? 'line$line';

  int getLineCount() => s.lineCount;
}

class _State {
  final List<Object?> registers = <Object?>[];
  final List<Object?> serviceCalls = <Object?>[];
  final List<Object?> creates = <Object?>[];
  final List<Object?> storeAdds = <Object?>[];
  final List<Object?> disposals = <Object?>[];
  final List<Object?> autoruns = <Object?>[];
  final List<Object?> reads = <Object?>[];
  final List<Object?> emitterFires = <Object?>[];
  final List<Object?> emitterDisposals = <Object?>[];
  final List<Object?> eventRegistrations = <Object?>[];
  final List<Object?> obsSets = <Object?>[];
  int parserCreates = 0;
  int parserDeletes = 0;
  final List<Object?> parserSetLanguages = <Object?>[];
  final List<Object?> treeCalls = <Object?>[];
  final List<Object?> tokCalls = <Object?>[];
  final Map<String, void Function(dynamic)> tokenEventListeners =
      <String, void Function(dynamic)>{};
  final List<Object?> backendTokenEvents = <Object?>[];
  final List<Object?> backendBgEvents = <Object?>[];

  final Map<Object?, Object?> languages = <Object?, Object?>{};
  final Map<Object?, Object?> injectionQueries = <Object?, Object?>{};
  final Map<Object?, Object?> highlightingQueries = <Object?, Object?>{};
  final Map<int, String> lineContents = <int, String>{};
  int lineCount = 42;
  bool hasTokens = true;
  final Set<int> accurateLines = <int>{};
  List<LineTokens>? tokenizeLinesAtResult;

  target.ObservablePromise<dynamic>? promise;
  late _ParserClass parserClass;
  late _Codec codec;
  int disposableCounter = 0;
  int parserCounter = 0;
  int treeCounter = 0;
  int tokCounter = 0;
}

void _installHooks(_State s) {
  target.resetReplayState();
  s.codec = _Codec();
  s.parserClass = _ParserClass(s);
  target.storeAddHook = (String id, Object? disposable) =>
      s.storeAdds.add(<Object?>[id, _norm(disposable)]);
  target.readHook = (String id, String name) =>
      s.reads.add(<Object?>[id, name]);
  target.setHook = (String name, Object? value, Object? tx) =>
      s.obsSets.add(<Object?>[
        name,
        _norm(value),
        tx == null ? null : _norm(tx),
      ]);
  target.autorunRunHook = (String id) => s.autoruns.add(id);
  target.registerHook = (String label) => s.registers.add(label);
  target.toDisposableHook = (void Function() fn) =>
      _ReplayDisposable(s, 'toDisposable${++s.disposableCounter}', fn);
  target.observablePromiseFactory = (Object promise) {
    final target.ObservablePromise<dynamic> value =
        target.ObservablePromise<dynamic>(promise);
    s.promise = value;
    return value;
  };
}

class _Bundle {
  _Bundle(this.backend, this.languageIdObs);

  final target.TreeSitterSyntaxTokenBackend backend;
  final target.ObservableValue<String> languageIdObs;
}

_Bundle _makeBackend(_State s, String language) {
  final target.ObservableValue<String> languageIdObs =
      target.ObservableValue<String>('languageIdObs', language);
  final target.ObservableValue<List<Object?>> visibleLineRanges =
      target.ObservableValue<List<Object?>>(
    'visibleLineRanges',
    <Object?>[],
  );
  final target.TreeSitterSyntaxTokenBackend backend =
      target.TreeSitterSyntaxTokenBackend(
    languageIdObs,
    s.codec,
    _TextModel(s),
    visibleLineRanges,
    _LibraryService(s),
    _InstantiationService(s),
  );
  backend.onDidChangeTokens((Object? e) {
    s.emitterFires.add(<Object?>['onDidChangeTokens', _norm(e)]);
    s.backendTokenEvents.add(_norm(e));
  });
  backend.onDidChangeBackgroundTokenizationState((Object? e) {
    s.emitterFires.add(<Object?>['emitter1', _norm(e)]);
  });
  return _Bundle(backend, languageIdObs);
}

void _fullSetup(_State s, [String language = 'ts', String langId = 'lang:ts']) {
  s.languages[language] = langId;
  s.injectionQueries[language] = 'inj:$language';
  s.highlightingQueries[language] = 'hi:$langId';
}

void _resolveParserClass(_State s) {
  final target.ObservablePromise<dynamic> promise = s.promise!;
  promise.resolveForReplay(s.parserClass);
}

Map<String, Object?> _snapshot(
  target.TreeSitterSyntaxTokenBackend backend,
  _State s, [
  Map<String, Object?> extra = const <String, Object?>{},
]) {
  final Map<String, Object?> state = <String, Object?>{
    'tree': _norm(backend.tree.get()),
    'tokenizationImpl': _norm(backend.tokenizationImpl.get()),
    'backgroundTokenizationState': backend.backgroundTokenizationState,
    'lineTokens4': _norm(backend.getLineTokens(4)),
    'hasTokens': backend.hasTokens,
    ...extra,
  };
  return <String, Object?>{
    'env': <String, Object?>{
      'registers': s.registers,
      'serviceCalls': s.serviceCalls,
      'creates': s.creates,
      'storeAdds': s.storeAdds,
      'disposals': s.disposals,
      'autoruns': s.autoruns,
      'reads': s.reads,
      'emitterFires': s.emitterFires,
      'emitterDisposals': s.emitterDisposals,
      'eventRegistrations': s.eventRegistrations,
      'obsSets': s.obsSets,
      'parserCreates': s.parserCreates,
      'parserDeletes': s.parserDeletes,
      'parserSetLanguages': s.parserSetLanguages,
      'treeCalls': s.treeCalls,
      'tokCalls': s.tokCalls,
      'backendTokenEvents': s.backendTokenEvents,
      'backendBgEvents': s.backendBgEvents,
    },
    'state': state,
  };
}

Map<String, Object?> _runCase(String name, _State s) {
  switch (name) {
    case 'constructBeforeResolve':
      final _Bundle bundle = _makeBackend(s, 'ts');
      final target.TreeSitterSyntaxTokenBackend b = bundle.backend;
      return _snapshot(b, s, <String, Object?>{
        'getLineTokens3': _norm(b.getLineTokens(3)),
        'accurate5': b.hasAccurateTokensForLine(5),
        'cheap': b.isCheapToTokenize(7),
        'insertType': b.getTokenTypeIfInsertingCharacter(1, 1, 'x'),
        'linesAt': _norm(b.tokenizeLinesAt(2, <String>['a', 'b'])),
      });

    case 'resolveCreatesTreeAndTokenizer':
      _fullSetup(s);
      s.hasTokens = true;
      s.accurateLines.add(4);
      final target.TreeSitterSyntaxTokenBackend b = _makeBackend(s, 'ts').backend;
      _resolveParserClass(s);
      return _snapshot(b, s, <String, Object?>{
        'getLineTokens9': _norm(b.getLineTokens(9)),
        'accurate4': b.hasAccurateTokensForLine(4),
        'accurate5': b.hasAccurateTokensForLine(5),
        'cheap': b.isCheapToTokenize(10),
        'insertType': b.getTokenTypeIfInsertingCharacter(2, 3, 'y'),
      });

    case 'missingLanguage':
      final target.TreeSitterSyntaxTokenBackend b = _makeBackend(s, 'zz').backend;
      _resolveParserClass(s);
      return _snapshot(b, s, <String, Object?>{
        'linesAt': _norm(b.tokenizeLinesAt(1, <String>['a'])),
      });

    case 'missingInjectionQueries':
      s.languages['ts'] = 'lang:ts';
      final target.TreeSitterSyntaxTokenBackend b = _makeBackend(s, 'ts').backend;
      _resolveParserClass(s);
      return _snapshot(b, s);

    case 'missingHighlightingQueries':
      s.languages['ts'] = 'lang:ts';
      s.injectionQueries['ts'] = 'inj:ts';
      final target.TreeSitterSyntaxTokenBackend b = _makeBackend(s, 'ts').backend;
      _resolveParserClass(s);
      return _snapshot(b, s, <String, Object?>{
        'linesAt': _norm(b.tokenizeLinesAt(1, <String>['a'])),
      });

    case 'languageSwitch':
      _fullSetup(s);
      final _Bundle bundle = _makeBackend(s, 'ts');
      final target.TreeSitterSyntaxTokenBackend b = bundle.backend;
      _resolveParserClass(s);
      final Map<String, Object?> before = _snapshot(b, s);
      _fullSetup(s, 'py', 'lang:py');
      bundle.languageIdObs.set('py', null);
      return <String, Object?>{
        'before': before,
        'after': _snapshot(b, s),
      };

    case 'resetTokenizationFires':
      _fullSetup(s);
      final target.TreeSitterSyntaxTokenBackend b = _makeBackend(s, 'ts').backend;
      _resolveParserClass(s);
      b.todoResetTokenization();
      return _snapshot(b, s);

    case 'resetTokenizationNoFire':
      _fullSetup(s);
      final target.TreeSitterSyntaxTokenBackend b = _makeBackend(s, 'ts').backend;
      _resolveParserClass(s);
      b.todoResetTokenization(false);
      return _snapshot(b, s);

    case 'contentChangedFlush':
      _fullSetup(s);
      final target.TreeSitterSyntaxTokenBackend b = _makeBackend(s, 'ts').backend;
      _resolveParserClass(s);
      b.handleDidChangeContent(
        _ContentChangeEvent(true, <Object?>[]),
      );
      return _snapshot(b, s);

    case 'contentChangedNonFlush':
      _fullSetup(s);
      final target.TreeSitterSyntaxTokenBackend b = _makeBackend(s, 'ts').backend;
      _resolveParserClass(s);
      b.handleDidChangeContent(
        _ContentChangeEvent(false, <Object?>['e1']),
      );
      b.forceTokenization(8);
      return _snapshot(b, s);

    case 'forceTokenizationAccurate':
      _fullSetup(s);
      s.accurateLines.add(9);
      final target.TreeSitterSyntaxTokenBackend b = _makeBackend(s, 'ts').backend;
      _resolveParserClass(s);
      b.forceTokenization(9);
      return _snapshot(b, s);

    case 'forceTokenizationInaccurate':
      _fullSetup(s);
      final target.TreeSitterSyntaxTokenBackend b = _makeBackend(s, 'ts').backend;
      _resolveParserClass(s);
      b.forceTokenization(9);
      return _snapshot(b, s);

    case 'tokenizeLinesAtWithoutModel':
      final target.TreeSitterSyntaxTokenBackend b = _makeBackend(s, 'ts').backend;
      return _snapshot(b, s, <String, Object?>{
        'linesAt': _norm(b.tokenizeLinesAt(3, <String>['x', 'y'])),
      });

    case 'tokenizeLinesAtWithModel':
      _fullSetup(s);
      s.tokenizeLinesAtResult = <LineTokens>[
        LineTokens.createEmpty('tl1', s.codec),
        LineTokens.createEmpty('tl2', s.codec),
      ];
      final target.TreeSitterSyntaxTokenBackend b = _makeBackend(s, 'ts').backend;
      _resolveParserClass(s);
      return _snapshot(b, s, <String, Object?>{
        'linesAt': _norm(b.tokenizeLinesAt(3, <String>['x', 'y'])),
      });

    case 'backgroundTokenizationEvent':
      _fullSetup(s);
      final target.TreeSitterSyntaxTokenBackend b = _makeBackend(s, 'ts').backend;
      _resolveParserClass(s);
      final String key = s.tokenEventListeners.keys
          .firstWhere((String k) => k.endsWith(':tokens'));
      final String bgKey = s.tokenEventListeners.keys
          .firstWhere((String k) => k.endsWith(':bg'));
      s.tokenEventListeners[key]!(
        _TokenChangeEvent(<Object?>['c1', 'c2']),
      );
      s.tokenEventListeners[bgKey]!(null);
      return _snapshot(b, s);

    case 'gettersIdentity':
      _fullSetup(s);
      final target.TreeSitterSyntaxTokenBackend b = _makeBackend(s, 'ts').backend;
      _resolveParserClass(s);
      return _snapshot(b, s, <String, Object?>{
        'treeGetter': _norm(b.tree.get()),
        'implGetter': _norm(b.tokenizationImpl.get()),
      });

    case 'languageObsSetWithoutParser':
      final _Bundle bundle = _makeBackend(s, 'ts');
      final target.TreeSitterSyntaxTokenBackend b = bundle.backend;
      bundle.languageIdObs.set('py', null);
      return _snapshot(b, s);

    default:
      throw StateError('unknown truth case: $name');
  }
}

void main() {
  final List<Object?> cases = _truth['cases']! as List<Object?>;
  for (final Object? raw in cases) {
    final List<Object?> entry = raw as List<Object?>;
    final String name = entry[0] as String;
    final Object? expected = _norm(jsonDecode(
      (((entry[1] as Map<String, Object?>)['asserts'] as List<Object?>)[0]
              as List<Object?>)[1] as String,
    ));

    test('case: $name', () {
      final _State state = _State();
      _installHooks(state);
      final Object? actual = _norm(_runCase(name, state));
      expect(actual, equals(expected), reason: name);
    });
  }
}
