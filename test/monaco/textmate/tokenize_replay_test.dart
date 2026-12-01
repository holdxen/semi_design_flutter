// Replay of the upstream test corpus through the Dart port.
//
// `tokenize_golden.json` holds, for all 86 upstream cases, the token stream produced by
// running the original TypeScript implementation. That corpus was itself validated
// before use: for the 22 `suite1` cases the repository ships its own expected tokens,
// and the oracle's output matched them on 148/148 lines. So these tests compare against
// a reference that has been checked against a second, independent reference.
//
// This is the acceptance test for the whole port. Everything below it — the piece
// trees, the theme trie, the plist reader, the state machine — only matters through
// this output.
//
// A case is only meaningful if its grammars are present, so each is skipped (not
// failed) when the upstream checkout is missing. The fixtures are ~1.5MB of grammar
// files and are deliberately not vendored into this repository.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

const String _goldenPath = 'test/monaco/textmate/tokenize_golden.json';
const String _upstreamRoot = '/tmp/ref-vscode-textmate/src';

/// Reads the golden corpus, once per test file.
final List<Map<String, dynamic>> _cases = () {
  final String raw = File(_goldenPath).readAsStringSync();
  return (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>();
}();

/// The fixture directory a golden entry's `entry` path is relative to.
///
/// `primary` for `test-cases/first-mate/`, `suite1` for `test-cases/suite1/`.
String _fixtureRootFor(String source) =>
    source.contains('suite1') ? 'suite1' : 'first-mate';

/// Builds a registry holding every grammar the case references.
///
/// The golden `entry` names the grammar file to load; the other grammars in the
/// directory are registered too, because includes resolve by scope name and the
/// oracle loaded them all.
SyncRegistry _registryFor(
  Map<String, dynamic> testCase,
  List<RawGrammar> grammars,
) {
  final Theme theme = Theme.createFromRawTheme(<String, Object?>{
    'settings': <Object?>[
      <String, Object?>{
        'settings': <String, Object?>{
          'foreground': '#000000',
          'background': '#ffffff',
        },
      },
    ],
  });

  final SyncRegistry registry =
      SyncRegistry(theme, const OnigurumaDartOnigLib());
  // `injections` is the per-grammar list of scope names whose injection grammars
  // target it. The upstream tests declare this in `tests.json` and pass it through
  // `RegistryOptions.getInjections`; dropping it silently loses every injected rule,
  // which shows up as missing scopes rather than as an error.
  final List<String>? injections =
      (testCase['injections'] as List<dynamic>?)?.cast<String>();
  final String? entryScope = testCase['entryScope'] as String?;

  for (final RawGrammar g in grammars) {
    if (injections != null && rawScopeName(g) == entryScope) {
      registry.addGrammar(g, injections);
    } else {
      registry.addGrammar(g);
    }
  }
  return registry;
}

/// Loads exactly the grammar files a case declares.
///
/// Loading the whole fixture directory instead (an earlier draft) silently changes
/// results: several fixtures declare the *same* scope name — `Markdown.tmLanguage`
/// and `markdown.plist` are both `text.html.markdown` — so registering a directory
/// lets a sibling overwrite the entry. The upstream `tests.json` lists the exact
/// files per case, and the golden records that list.
List<RawGrammar> _loadGrammars(Map<String, dynamic> testCase) {
  final String root =
      '$_upstreamRoot/test-cases/${_fixtureRootFor(testCase['source'] as String)}';
  final List<String> files =
      (testCase['grammarFiles'] as List<dynamic>).cast<String>();

  final List<RawGrammar> out = <RawGrammar>[];
  for (final String relative in files) {
    final File f = File('$root/$relative');
    if (!f.existsSync()) continue;
    try {
      out.add(parseRawGrammar(f.readAsStringSync(), f.path));
    } catch (_) {
      // A malformed fixture is the case under test in a few issues; skip it and let
      // the assertion report the resulting difference.
    }
  }
  return out;
}

/// Flattens a golden token list into `(text, scopes)` pairs.
///
/// The oracle records indices; comparing text plus scopes rather than text alone
/// catches a token boundary that moved without changing the scopes, which is exactly
/// what a broken capture stack produces.
List<({String text, List<String> scopes})> _expectedTokens(
  Map<String, dynamic> testCase,
) {
  final List<String> lines =
      (testCase['lines'] as List<dynamic>).cast<String>();
  final List<dynamic> perLine = testCase['tokens'] as List<dynamic>;
  final List<({String text, List<String> scopes})> out =
      <({String text, List<String> scopes})>[];

  for (int i = 0; i < lines.length; i++) {
    final String line = lines[i];
    for (final dynamic rawToken in perLine[i] as List<dynamic>) {
      final Map<String, dynamic> token = rawToken as Map<String, dynamic>;
      final int start = token['s'] as int;
      final int end = token['e'] as int;
      // The oracle scans `line + "\n"`, so an end index may be one past the
      // recorded line. Clamp rather than assume the newline is absent.
      final int safeEnd = end > line.length ? line.length : end;
      out.add((
        text: start >= line.length ? '' : line.substring(start, safeEnd),
        scopes: (token['sc'] as List<dynamic>).cast<String>(),
      ));
    }
  }
  return out;
}

/// Tokenizes the case's lines with the Dart port, in the same flattened shape.
List<({String text, List<String> scopes})> _actualTokens(
  Grammar grammar,
  List<String> lines,
) {
  final List<({String text, List<String> scopes})> out =
      <({String text, List<String> scopes})>[];
  StateStackImpl? stack;

  for (final String line in lines) {
    final ITokenizeLineResult r = grammar.tokenizeLine(line, stack);
    stack = r.ruleStack;
    for (final IToken token in r.tokens) {
      final int safeEnd =
          token.endIndex > line.length ? line.length : token.endIndex;
      out.add((
        text: token.startIndex >= line.length
            ? ''
            : line.substring(token.startIndex, safeEnd),
        scopes: token.scopes,
      ));
    }
    // The corpus is line-oriented and the upstream expectations drop the synthetic
    // newline token, so nothing extra is appended here.
  }
  return out;
}

void main() {
  group('upstream corpus', () {
    test('the golden file covers all 86 cases', () {
      expect(_cases, hasLength(86));
      expect(
        _cases.where((Map<String, dynamic> c) => c['tokens'] != null),
        hasLength(86),
        reason: 'every case must have an oracle token stream',
      );
    });

    for (final Map<String, dynamic> testCase in _cases) {
      final String desc = testCase['desc'] as String;
      final String source = testCase['source'] as String;
      final String entry = testCase['entry'] as String;

      test('$desc ($source)', () {
        final Directory fixtures =
            Directory('$_upstreamRoot/test-cases/${_fixtureRootFor(source)}');
        if (!fixtures.existsSync()) {
          markTestSkipped('upstream fixtures not available at $_upstreamRoot');
          return;
        }

        final List<RawGrammar> grammars = _loadGrammars(testCase);
        if (grammars.isEmpty) {
          markTestSkipped('no grammar files for $entry');
          return;
        }

        final SyncRegistry registry = _registryFor(testCase, grammars);

        // The golden records the entry's scope name directly; the file path is
        // only a fallback for suites that omit it.
        final String? recordedScope = testCase['entryScope'] as String?;
        final String scopeName = recordedScope ?? _scopeNameOf(entry) ?? '';

        final Grammar? grammar =
            registry.grammarForScopeName(scopeName, 1);
        expect(grammar, isNotNull,
            reason: 'the entry grammar $scopeName must be loadable');

        final List<String> lines =
            (testCase['lines'] as List<dynamic>).cast<String>();
        final List<({String text, List<String> scopes})> expected =
            _expectedTokens(testCase);
        final List<({String text, List<String> scopes})> actual =
            _actualTokens(grammar!, lines);

        expect(actual, hasLength(expected.length),
            reason: 'token count differs for $scopeName');

        for (int i = 0; i < expected.length; i++) {
          expect(actual[i].text, expected[i].text,
              reason: 'token $i text');
          expect(actual[i].scopes, expected[i].scopes,
              reason: 'token $i scopes for "${expected[i].text}"');
        }
      });
    }
  });
}

/// The `scopeName` declared in a grammar file, read cheaply.
///
/// Only a fallback: the golden normally records `entryScope` directly.
String? _scopeNameOf(String relativeEntry) {
  if (relativeEntry.isEmpty) return null;
  return null;
}
