// ---------------------------------------------------------------------------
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
import '../../../../common/languages/language_configuration.dart'
    show CommentRule, LanguageConfiguration, LineCommentConfig;
import '../../../../common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;
import '../../browser/line_comment_command.dart'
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
    final List<String> replacement = newText.split('\n');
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

void test_00() {
  currentCase = "Editor Contrib - Line Comment Command :: comment single line";
  _run(
    <String>["some text", "\tsome more text"],
    <int>[1, 1, 1, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"!@# some text\",\"\\tsome more text\"]",
    "[[1,1,1,1,\"!@# \"]]",
  );
}

void test_01() {
  currentCase = "Editor Contrib - Line Comment Command :: case insensitive";
  _run(
    <String>["REM some text"],
    <int>[1, 1, 1, 1],
    0,
    true,
    true,
    "rem",
    false,
    null,
    "[\"some text\"]",
    "[[1,1,1,5,null]]",
  );
}

void test_02() {
  currentCase = "Editor Contrib - Line Comment Command :: comment with token column fixed";
  _run(
    <String>["some text", "\tsome more text"],
    <int>[2, 1, 2, 1],
    0,
    true,
    true,
    "!@#",
    true,
    <String>["<!@#", "#@!>"],
    "[\"some text\",\"!@# \\tsome more text\"]",
    "[[2,1,2,1,\"!@# \"]]",
  );
}

void test_03() {
  currentCase = "Editor Contrib - Line Comment Command :: detects indentation";
  _run(
    <String>["\tsome text", "\tsome more text"],
    <int>[2, 2, 1, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t!@# some text\",\"\\t!@# some more text\"]",
    "[[1,2,1,2,\"!@# \"],[2,2,2,2,\"!@# \"]]",
  );
}

void test_04() {
  currentCase = "Editor Contrib - Line Comment Command :: detects mixed indentation";
  _run(
    <String>["\tsome text", "    some more text"],
    <int>[2, 2, 1, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t!@# some text\",\"    !@# some more text\"]",
    "[[1,2,1,2,\"!@# \"],[2,5,2,5,\"!@# \"]]",
  );
}

void test_05() {
  currentCase = "Editor Contrib - Line Comment Command :: ignores whitespace lines";
  _run(
    <String>["\tsome text", "\t   ", "", "\tsome more text"],
    <int>[4, 2, 1, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t!@# some text\",\"\\t   \",\"\",\"\\t!@# some more text\"]",
    "[[1,2,1,2,\"!@# \"],[4,2,4,2,\"!@# \"]]",
  );
}

void test_06() {
  currentCase = "Editor Contrib - Line Comment Command :: removes its own";
  _run(
    <String>["\t!@# some text", "\t   ", "\t\t!@# some more text"],
    <int>[3, 2, 1, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\tsome text\",\"\\t   \",\"\\t\\tsome more text\"]",
    "[[1,2,1,6,null],[3,3,3,7,null]]",
  );
}

void test_07() {
  currentCase = "Editor Contrib - Line Comment Command :: works in only whitespace";
  _run(
    <String>["\t    ", "\t", "\t\tsome more text"],
    <int>[3, 1, 1, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t!@#     \",\"\\t!@# \",\"\\t\\tsome more text\"]",
    "[[1,2,1,2,\"!@# \"],[2,2,2,2,\"!@# \"]]",
  );
}

void test_08() {
  currentCase = "Editor Contrib - Line Comment Command :: bug 9697 - whitespace before comment token";
  _run(
    <String>["\t !@#first", "\tsecond line"],
    <int>[1, 1, 1, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t first\",\"\\tsecond line\"]",
    "[[1,3,1,6,null]]",
  );
}

void test_09() {
  currentCase = "Editor Contrib - Line Comment Command :: bug 10162 - line comment before caret";
  _run(
    <String>["first!@#", "\tsecond line"],
    <int>[1, 1, 1, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"!@# first!@#\",\"\\tsecond line\"]",
    "[[1,1,1,1,\"!@# \"]]",
  );
}

void test_10() {
  currentCase = "Editor Contrib - Line Comment Command :: comment single line - leading whitespace";
  _run(
    <String>["first!@#", "\tsecond line"],
    <int>[2, 3, 2, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"first!@#\",\"\\t!@# second line\"]",
    "[[2,2,2,2,\"!@# \"]]",
  );
}

void test_11() {
  currentCase = "Editor Contrib - Line Comment Command :: ignores invisible selection";
  _run(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    <int>[2, 1, 1, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"!@# first\",\"\\tsecond line\",\"third line\",\"fourth line\",\"fifth\"]",
    "[[1,1,1,1,\"!@# \"]]",
  );
}

void test_12() {
  currentCase = "Editor Contrib - Line Comment Command :: multiple lines";
  _run(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    <int>[2, 4, 1, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"!@# first\",\"!@# \\tsecond line\",\"third line\",\"fourth line\",\"fifth\"]",
    "[[1,1,1,1,\"!@# \"],[2,1,2,1,\"!@# \"]]",
  );
}

void test_13() {
  currentCase = "Editor Contrib - Line Comment Command :: multiple modes on multiple lines";
  _run(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    <int>[4, 4, 3, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"first\",\"\\tsecond line\",\"!@# third line\",\"!@# fourth line\",\"fifth\"]",
    "[[3,1,3,1,\"!@# \"],[4,1,4,1,\"!@# \"]]",
  );
}

void test_14() {
  currentCase = "Editor Contrib - Line Comment Command :: toggle single line";
  _run(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    <int>[1, 1, 1, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"!@# first\",\"\\tsecond line\",\"third line\",\"fourth line\",\"fifth\"]",
    "[[1,1,1,1,\"!@# \"]]",
  );
  _run(
    <String>["!@# first", "\tsecond line", "third line", "fourth line", "fifth"],
    <int>[1, 4, 1, 4],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"first\",\"\\tsecond line\",\"third line\",\"fourth line\",\"fifth\"]",
    "[[1,1,1,5,null]]",
  );
}

void test_15() {
  currentCase = "Editor Contrib - Line Comment Command :: toggle multiple lines";
  _run(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    <int>[2, 4, 1, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"!@# first\",\"!@# \\tsecond line\",\"third line\",\"fourth line\",\"fifth\"]",
    "[[1,1,1,1,\"!@# \"],[2,1,2,1,\"!@# \"]]",
  );
  _run(
    <String>["!@# first", "!@# \tsecond line", "third line", "fourth line", "fifth"],
    <int>[2, 7, 1, 4],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"first\",\"\\tsecond line\",\"third line\",\"fourth line\",\"fifth\"]",
    "[[1,1,1,5,null],[2,1,2,5,null]]",
  );
}

void test_16() {
  currentCase = "Editor Contrib - Line Comment Command :: issue #5964: Ctrl+/ to create comment when cursor is at the beginning of the line puts the cursor in a strange position";
  _run(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    <int>[1, 1, 1, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"!@# first\",\"\\tsecond line\",\"third line\",\"fourth line\",\"fifth\"]",
    "[[1,1,1,1,\"!@# \"]]",
  );
}

void test_17() {
  currentCase = "Editor Contrib - Line Comment Command :: issue #35673: Comment hotkeys throws the cursor before the comment";
  _run(
    <String>["first", "", "\tsecond line", "third line", "fourth line", "fifth"],
    <int>[2, 1, 2, 1],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"first\",\"!@# \",\"\\tsecond line\",\"third line\",\"fourth line\",\"fifth\"]",
    "[[2,1,2,1,\"!@# \"]]",
  );
  _run(
    <String>["first", "\t", "\tsecond line", "third line", "fourth line", "fifth"],
    <int>[2, 2, 2, 2],
    0,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"first\",\"\\t!@# \",\"\\tsecond line\",\"third line\",\"fourth line\",\"fifth\"]",
    "[[2,2,2,2,\"!@# \"]]",
  );
}

void test_18() {
  currentCase = "Editor Contrib - Line Comment Command :: issue #2837 \"Add Line Comment\" fault when blank lines involved";
  _run(
    <String>["    if displayName == \"\":", "        displayName = groupName", "    description = getAttr(attributes, \"description\")", "    mailAddress = getAttr(attributes, \"mail\")", "", "    print \"||Group name|%s|\" % displayName", "    print \"||Description|%s|\" % description", "    print \"||Email address|[mailto:%s]|\" % mailAddress`"],
    <int>[1, 1, 8, 56],
    1,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"    !@# if displayName == \\\"\\\":\",\"    !@#     displayName = groupName\",\"    !@# description = getAttr(attributes, \\\"description\\\")\",\"    !@# mailAddress = getAttr(attributes, \\\"mail\\\")\",\"\",\"    !@# print \\\"||Group name|%s|\\\" % displayName\",\"    !@# print \\\"||Description|%s|\\\" % description\",\"    !@# print \\\"||Email address|[mailto:%s]|\\\" % mailAddress`\"]",
    "[[1,5,1,5,\"!@# \"],[2,5,2,5,\"!@# \"],[3,5,3,5,\"!@# \"],[4,5,4,5,\"!@# \"],[6,5,6,5,\"!@# \"],[7,5,7,5,\"!@# \"],[8,5,8,5,\"!@# \"]]",
  );
}

void test_19() {
  currentCase = "Editor Contrib - Line Comment Command :: issue #47004: Toggle comments shouldn't move cursor";
  _run(
    <String>["    A line", "    Another line"],
    <int>[2, 7, 1, 1],
    1,
    true,
    true,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"    !@# A line\",\"    !@# Another line\"]",
    "[[1,5,1,5,\"!@# \"],[2,5,2,5,\"!@# \"]]",
  );
}

void test_20() {
  currentCase = "Editor Contrib - Line Comment Command :: insertSpace false";
  _run(
    <String>["some text"],
    <int>[1, 1, 1, 1],
    0,
    false,
    true,
    "!@#",
    false,
    null,
    "[\"!@#some text\"]",
    "[[1,1,1,1,\"!@#\"]]",
  );
}

void test_21() {
  currentCase = "Editor Contrib - Line Comment Command :: insertSpace false does not remove space";
  _run(
    <String>["!@#    some text"],
    <int>[1, 1, 1, 1],
    0,
    false,
    true,
    "!@#",
    false,
    null,
    "[\"    some text\"]",
    "[[1,1,1,4,null]]",
  );
}

void test_22() {
  currentCase = "ignoreEmptyLines false :: does not ignore whitespace lines";
  _run(
    <String>["\tsome text", "\t   ", "", "\tsome more text"],
    <int>[4, 2, 1, 1],
    0,
    true,
    false,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"!@# \\tsome text\",\"!@# \\t   \",\"!@# \",\"!@# \\tsome more text\"]",
    "[[1,1,1,1,\"!@# \"],[2,1,2,1,\"!@# \"],[3,1,3,1,\"!@# \"],[4,1,4,1,\"!@# \"]]",
  );
}

void test_23() {
  currentCase = "ignoreEmptyLines false :: removes its own";
  _run(
    <String>["\t!@# some text", "\t   ", "\t\t!@# some more text"],
    <int>[3, 2, 1, 1],
    0,
    true,
    false,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\tsome text\",\"\\t   \",\"\\t\\tsome more text\"]",
    "[[1,2,1,6,null],[2,5,2,8,null],[3,3,3,7,null]]",
  );
}

void test_24() {
  currentCase = "ignoreEmptyLines false :: works in only whitespace";
  _run(
    <String>["\t    ", "\t", "\t\tsome more text"],
    <int>[3, 1, 1, 1],
    0,
    true,
    false,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t!@#     \",\"\\t!@# \",\"\\t\\tsome more text\"]",
    "[[1,2,1,2,\"!@# \"],[2,2,2,2,\"!@# \"]]",
  );
}

void test_25() {
  currentCase = "ignoreEmptyLines false :: comments single line";
  _run(
    <String>["some text", "\tsome more text"],
    <int>[1, 1, 1, 1],
    0,
    true,
    false,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"!@# some text\",\"\\tsome more text\"]",
    "[[1,1,1,1,\"!@# \"]]",
  );
}

void test_26() {
  currentCase = "ignoreEmptyLines false :: detects indentation";
  _run(
    <String>["\tsome text", "\tsome more text"],
    <int>[2, 2, 1, 1],
    0,
    true,
    false,
    "!@#",
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t!@# some text\",\"\\t!@# some more text\"]",
    "[[1,2,1,2,\"!@# \"],[2,2,2,2,\"!@# \"]]",
  );
}

void test_27() {
  currentCase = "Editor Contrib - Line Comment As Block Comment :: fall back to block comment command";
  _run(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    <int>[1, 1, 1, 1],
    0,
    true,
    true,
    "",
    false,
    <String>["(", ")"],
    "[\"( first )\",\"\\tsecond line\",\"third line\",\"fourth line\",\"fifth\"]",
    "[[1,1,1,1,\"( \"],[1,6,1,6,\" )\"]]",
  );
}

void test_28() {
  currentCase = "Editor Contrib - Line Comment As Block Comment :: fall back to block comment command - toggle";
  _run(
    <String>["(first)", "\tsecond line", "third line", "fourth line", "fifth"],
    <int>[1, 7, 1, 2],
    0,
    true,
    true,
    "",
    false,
    <String>["(", ")"],
    "[\"first\",\"\\tsecond line\",\"third line\",\"fourth line\",\"fifth\"]",
    "[[1,1,1,2,null],[1,7,1,8,null]]",
  );
}

void test_29() {
  currentCase = "Editor Contrib - Line Comment As Block Comment :: bug 9513 - expand single line to uncomment auto block";
  _run(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    <int>[1, 1, 1, 1],
    0,
    true,
    true,
    "",
    false,
    <String>["(", ")"],
    "[\"( first )\",\"\\tsecond line\",\"third line\",\"fourth line\",\"fifth\"]",
    "[[1,1,1,1,\"( \"],[1,6,1,6,\" )\"]]",
  );
}

void test_30() {
  currentCase = "Editor Contrib - Line Comment As Block Comment :: bug 9691 - always expand selection to line boundaries";
  _run(
    <String>["first", "\tsecond line", "third line", "fourth line", "fifth"],
    <int>[3, 2, 1, 3],
    0,
    true,
    true,
    "",
    false,
    <String>["(", ")"],
    "[\"( first\",\"\\tsecond line\",\"third line )\",\"fourth line\",\"fifth\"]",
    "[[1,1,1,1,\"( \"],[3,11,3,11,\" )\"]]",
  );
  _run(
    <String>["(first", "\tsecond line", "third line)", "fourth line", "fifth"],
    <int>[3, 11, 1, 2],
    0,
    true,
    true,
    "",
    false,
    <String>["(", ")"],
    "[\"first\",\"\\tsecond line\",\"third line\",\"fourth line\",\"fifth\"]",
    "[[1,1,1,2,null],[3,11,3,12,null]]",
  );
}

void test_31() {
  currentCase = "Editor Contrib - Line Comment As Block Comment 2 :: no selection => uses indentation";
  _run(
    <String>["\t\tfirst\t    ", "\t\tsecond line", "\tthird line", "fourth line", "\t\t<!@#fifth#@!>\t\t"],
    <int>[1, 1, 1, 1],
    0,
    true,
    true,
    null,
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t\\t<!@# first\\t     #@!>\",\"\\t\\tsecond line\",\"\\tthird line\",\"fourth line\",\"\\t\\t<!@#fifth#@!>\\t\\t\"]",
    "[[1,3,1,3,\"<!@# \"],[1,13,1,13,\" #@!>\"]]",
  );
  _run(
    <String>["\t\t<!@#first\t    #@!>", "\t\tsecond line", "\tthird line", "fourth line", "\t\t<!@#fifth#@!>\t\t"],
    <int>[1, 1, 1, 1],
    0,
    true,
    true,
    null,
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t\\tfirst\\t   \",\"\\t\\tsecond line\",\"\\tthird line\",\"fourth line\",\"\\t\\t<!@#fifth#@!>\\t\\t\"]",
    "[[1,3,1,7,null],[1,16,1,21,null]]",
  );
}

void test_32() {
  currentCase = "Editor Contrib - Line Comment As Block Comment 2 :: can remove";
  _run(
    <String>["\t\tfirst\t    ", "\t\tsecond line", "\tthird line", "fourth line", "\t\t<!@#fifth#@!>\t\t"],
    <int>[5, 1, 5, 1],
    0,
    true,
    true,
    null,
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t\\tfirst\\t    \",\"\\t\\tsecond line\",\"\\tthird line\",\"fourth line\",\"\\t\\tfifth\\t\\t\"]",
    "[[5,3,5,7,null],[5,12,5,16,null]]",
  );
  _run(
    <String>["\t\tfirst\t    ", "\t\tsecond line", "\tthird line", "fourth line", "\t\t<!@#fifth#@!>\t\t"],
    <int>[5, 3, 5, 3],
    0,
    true,
    true,
    null,
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t\\tfirst\\t    \",\"\\t\\tsecond line\",\"\\tthird line\",\"fourth line\",\"\\t\\tfifth\\t\\t\"]",
    "[[5,3,5,7,null],[5,12,5,16,null]]",
  );
  _run(
    <String>["\t\tfirst\t    ", "\t\tsecond line", "\tthird line", "fourth line", "\t\t<!@#fifth#@!>\t\t"],
    <int>[5, 4, 5, 4],
    0,
    true,
    true,
    null,
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t\\tfirst\\t    \",\"\\t\\tsecond line\",\"\\tthird line\",\"fourth line\",\"\\t\\tfifth\\t\\t\"]",
    "[[5,3,5,7,null],[5,12,5,16,null]]",
  );
  _run(
    <String>["\t\tfirst\t    ", "\t\tsecond line", "\tthird line", "fourth line", "\t\t<!@#fifth#@!>\t\t"],
    <int>[5, 16, 5, 3],
    0,
    true,
    true,
    null,
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t\\tfirst\\t    \",\"\\t\\tsecond line\",\"\\tthird line\",\"fourth line\",\"\\t\\tfifth\\t\\t\"]",
    "[[5,3,5,7,null],[5,12,5,16,null]]",
  );
  _run(
    <String>["\t\tfirst\t    ", "\t\tsecond line", "\tthird line", "fourth line", "\t\t<!@#fifth#@!>\t\t"],
    <int>[5, 12, 5, 7],
    0,
    true,
    true,
    null,
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t\\tfirst\\t    \",\"\\t\\tsecond line\",\"\\tthird line\",\"fourth line\",\"\\t\\tfifth\\t\\t\"]",
    "[[5,3,5,7,null],[5,12,5,16,null]]",
  );
  _run(
    <String>["\t\tfirst\t    ", "\t\tsecond line", "\tthird line", "fourth line", "\t\t<!@#fifth#@!>\t\t"],
    <int>[5, 18, 5, 18],
    0,
    true,
    true,
    null,
    false,
    <String>["<!@#", "#@!>"],
    "[\"\\t\\tfirst\\t    \",\"\\t\\tsecond line\",\"\\tthird line\",\"fourth line\",\"\\t\\tfifth\\t\\t\"]",
    "[[5,3,5,7,null],[5,12,5,16,null]]",
  );
}

void test_33() {
  currentCase = "Editor Contrib - Line Comment As Block Comment 2 :: issue #993: Remove comment does not work consistently in HTML";
  _run(
    <String>["     asd qwe", "     asd qwe", ""],
    <int>[1, 1, 3, 1],
    0,
    true,
    true,
    null,
    false,
    <String>["<!@#", "#@!>"],
    "[\"     <!@# asd qwe\",\"     asd qwe #@!>\",\"\"]",
    "[[1,6,1,6,\"<!@# \"],[2,13,2,13,\" #@!>\"]]",
  );
  _run(
    <String>["     <!@#asd qwe", "     asd qwe#@!>", ""],
    <int>[1, 1, 3, 1],
    0,
    true,
    true,
    null,
    false,
    <String>["<!@#", "#@!>"],
    "[\"     asd qwe\",\"     asd qwe\",\"\"]",
    "[[1,6,1,10,null],[2,13,2,17,null]]",
  );
}

void runAll() {
  test_00();
  test_01();
  test_02();
  test_03();
  test_04();
  test_05();
  test_06();
  test_07();
  test_08();
  test_09();
  test_10();
  test_11();
  test_12();
  test_13();
  test_14();
  test_15();
  test_16();
  test_17();
  test_18();
  test_19();
  test_20();
  test_21();
  test_22();
  test_23();
  test_24();
  test_25();
  test_26();
  test_27();
  test_28();
  test_29();
  test_30();
  test_31();
  test_32();
  test_33();
}
