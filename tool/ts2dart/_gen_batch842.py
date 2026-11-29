#!/usr/bin/env python3
"""Generate lineCommentCommand.test.dart from batch842_truth.json (data-driven 1:1)."""
import json, os

ROOT = os.path.dirname(os.path.abspath(__file__))
TRUTH = os.path.join(ROOT, 'batch842_truth.json')
OUT = os.path.join(ROOT, '..', '..',
                   'lib/src/monaco/editor/contrib/comment/test/browser/lineCommentCommand.test.dart')


def dart_str(s):
    if s is None:
        return 'null'
    out = '"'
    for ch in s:
        if ch == '\\':
            out += '\\\\'
        elif ch == '"':
            out += '\\"'
        elif ch == '$':
            out += '\\$'
        elif ch == '\t':
            out += '\\t'
        elif ch == '\n':
            out += '\\n'
        elif ch == '\r':
            out += '\\r'
        else:
            out += ch
    out += '"'
    return out


def dart_list_str(xs):
    if xs is None:
        return 'null'
    return '<String>[' + ', '.join(dart_str(x) for x in xs) + ']'


def dart_list_int(xs):
    return '<int>[' + ', '.join(str(x) for x in xs) + ']'


def dart_opt_bool(b):
    return 'true' if b else 'false'


def compact(xs):
    return json.dumps(xs, separators=(',', ':'))


def main():
    truth = json.load(open(TRUTH))
    cases = truth['cases']

    header = '''// ---------------------------------------------------------------------------
// Generated 1:1 from vscode/src/vs/editor/contrib/comment/test/browser/
//   lineCommentCommand.test.ts @bfbf12b (official suite, batch842).
// Do not edit by hand — regenerate with tool/ts2dart/_gen_batch842.py.
//
// The 34 command-level cases run the REAL ported LineCommentCommand against a
// fake text model and record (1) the resulting document lines and (2) the exact
// edit-operation fingerprint (range + text per op). Both are compared 1:1 with
// the truth produced by executing the official TypeScript suite.
//
// Skipped (see batch842 truth `skipped`): the two private-static tests
//   `_analyzeLines` / `_normalizeInsertionPoint` (library-private in Dart) and
//   the three JSX embedded-tokenization tests (need the real tokenizer).
// ---------------------------------------------------------------------------

import 'dart:convert' show jsonEncode;

import '../../../../../base/common/event.dart' show Event;
import '../../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../common/core/range.dart' show IRange;
import '../../../../common/core/selection.dart' show Selection;
import '../../../../common/languages/languageConfiguration.dart'
    show CommentRule, LanguageConfiguration, LineCommentConfig;
import '../../../../common/languages/languageConfigurationRegistry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;
import '../../browser/lineCommentCommand.dart'
    show
        IEditOperationBuilderForLineComment,
        ITextModelForLineComment,
        LineCommentCommand;

String currentCase = '';
final Map<String, List<Object?>> records = <String, List<Object?>>{};
void _add(List<Object?> entry) => (records[currentCase] ??= <Object?>[]).add(entry);

class _Noop implements IDisposable {
  const _Noop();
  @override
  void dispose() {}
}

class _Tokenization {
  void tokenizeIfCheap(int lineNumber) {}
  void forceTokenization([int? lineCount]) {}
}

class _Model implements ITextModelForLineComment {
  _Model(this.lines);
  final List<String> lines;

  @override
  final Object tokenization = _Tokenization();

  @override
  int getLineCount() => lines.length;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];

  @override
  int getLineMaxColumn(int lineNumber) => lines[lineNumber - 1].length + 1;

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) {
    final String line = lines[lineNumber - 1];
    int i = 0;
    while (i < line.length &&
        (line.codeUnitAt(i) == 0x20 || line.codeUnitAt(i) == 0x09)) {
      i++;
    }
    return i == line.length ? 0 : i + 1;
  }

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) => 'commentMode';
}

class _Service implements ILanguageConfigurationServiceForRegistry {
  _Service(this.lineComment, this.noIndent, this.blockComment);
  final String? lineComment;
  final bool noIndent;
  final List<String>? blockComment;

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      ResolvedLanguageConfiguration(
        languageId,
        LanguageConfiguration(
          comments: CommentRule(
            lineComment: lineComment == null
                ? null
                : (noIndent
                    ? LineCommentConfig(lineComment!, noIndent: true)
                    : lineComment),
            blockComment: blockComment,
          ),
        ),
      );

  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
          const _Noop();

  @override
  IDisposable registerConfiguration(String languageId, Object configuration,
          [int? priority]) =>
      const _Noop();
}

class _Op {
  _Op(this.range, this.text);
  final IRange range;
  final String? text;
}

class _Builder implements IEditOperationBuilderForLineComment {
  final List<_Op> ops = <_Op>[];

  @override
  void addEditOperation(IRange range, String? text) => ops.add(_Op(range, text));

  @override
  String trackSelection(Selection selection) => '0';
}

/// Apply edit operations to [lines] in place (descending-sorted, as the editor
/// applies them). Mirrors the real model edit application.
void _applyEdits(List<String> lines, List<_Op> ops) {
  final List<_Op> sorted = ops.toList()
    ..sort((_Op a, _Op b) {
      if (a.range.startLineNumber != b.range.startLineNumber) {
        return b.range.startLineNumber - a.range.startLineNumber;
      }
      return b.range.startColumn - a.range.startColumn;
    });
  for (final _Op op in sorted) {
    final IRange r = op.range;
    final int sl = r.startLineNumber - 1;
    final int el = r.endLineNumber - 1;
    // JS String.prototype.slice clamps out-of-range indices; Dart substring does
    // not, so clamp to the line length to preserve the JS edit semantics.
    final int sc = r.startColumn - 1 <= lines[sl].length ? r.startColumn - 1 : lines[sl].length;
    final int ec = r.endColumn - 1 <= lines[el].length ? r.endColumn - 1 : lines[el].length;
    final String before = lines[sl].substring(0, sc);
    final String after = lines[el].substring(ec);
    final String newText = op.text ?? '';
    final List<String> replacement = newText.split('\\n');
    replacement[replacement.length - 1] += after;
    lines.removeRange(sl, el + 1);
    lines.insertAll(sl, <String>[before + replacement[0], ...replacement.skip(1)]);
  }
}

void _run(
  List<String> lines,
  List<int> sel,
  int type,
  bool insertSpace,
  bool ignoreEmptyLines,
  String? lineComment,
  bool noIndent,
  List<String>? blockComment,
  String expectedLinesJson,
  String expectedOpsJson,
) {
  final List<String> work = List<String>.from(lines);
  final _Model model = _Model(work);
  final LineCommentCommand command = LineCommentCommand(
    _Service(lineComment, noIndent, blockComment),
    Selection(sel[0], sel[1], sel[2], sel[3]),
    4,
    type,
    insertSpace,
    ignoreEmptyLines,
  );
  final _Builder builder = _Builder();
  command.getEditOperations(model, builder);
  final List<Object?> dartOps = <Object?>[
    for (final _Op o in builder.ops)
      <Object?>[
        o.range.startLineNumber,
        o.range.startColumn,
        o.range.endLineNumber,
        o.range.endColumn,
        o.text,
      ],
  ];
  _applyEdits(work, builder.ops);
  _add(<Object?>['json', jsonEncode(work), expectedLinesJson]);
  _add(<Object?>['ops', jsonEncode(dartOps), expectedOpsJson]);
}

'''

    body = []
    call_names = []
    for i, (name, case) in enumerate(cases):
        fn = 'test_%02d' % i
        call_names.append(fn)
        body.append('void %s() {\n  currentCase = %s;\n' % (fn, dart_str(name)))
        asserts = case['asserts']
        for k, inv in enumerate(case['invocations']):
            lines_json = asserts[2 * k][1]
            ops_json = asserts[2 * k + 1][1]
            body.append('  _run(\n')
            body.append('    %s,\n' % dart_list_str(inv['lines']))
            body.append('    %s,\n' % dart_list_int(inv['selection']))
            body.append('    %d,\n' % inv['type'])
            body.append('    %s,\n' % dart_opt_bool(inv['insertSpace']))
            body.append('    %s,\n' % dart_opt_bool(inv['ignoreEmptyLines']))
            body.append('    %s,\n' % dart_str(inv['lineComment']))
            body.append('    %s,\n' % dart_opt_bool(inv['lineCommentNoIndent']))
            body.append('    %s,\n' % dart_list_str(inv['blockComment']))
            body.append('    %s,\n' % dart_str(lines_json))
            body.append('    %s,\n' % dart_str(ops_json))
            body.append('  );\n')
        body.append('}\n\n')

    trailer = 'void runAll() {\n'
    for fn in call_names:
        trailer += '  %s();\n' % fn
    trailer += '}\n'

    with open(OUT, 'w') as f:
        f.write(header + ''.join(body) + trailer)
    print('wrote', OUT, '| cases:', len(cases),
          '| invocations:', sum(len(c['invocations']) for _, c in cases))


if __name__ == '__main__':
    main()
