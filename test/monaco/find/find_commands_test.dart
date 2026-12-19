// Upstream-derived tests for `contrib/find/browser/findController.ts`'s command
// argument surfaces (upstream commit `bfbf12b35b9`):
//
//   * `StartFindWithArgsAction.run`'s `IFindStartArguments` — the optional
//     fields of `editor.actions.findWithArgs`. Every field is optional and an
//     absent field keeps the current find state, which
//     `FindWithArgsArguments.fromCommandArgument` mirrors for the different
//     shapes a command argument can arrive in.
//   * `MoveToMatchFindAction`'s `toFindMatchIndex(value)` — the quick-input
//     parsing for `editor.action.goToMatchFindAction`: 1-based positive
//     numbers map to a zero-based index, negative numbers count from the end,
//     and anything outside "between 1 and matchesCount" is invalid.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/find/find_commands.dart';

void main() {
  group('FindWithArgsArguments (IFindStartArguments)', () {
    test('an absent argument keeps every field unset', () {
      final FindWithArgsArguments args =
          FindWithArgsArguments.fromCommandArgument(null);
      expect(args, FindWithArgsArguments.none);
      expect(args.searchString, isNull);
      expect(args.replaceString, isNull);
      expect(args.isRegex, isNull);
      expect(args.matchWholeWord, isNull);
      expect(args.isCaseSensitive, isNull);
      expect(args.preserveCase, isNull);
      expect(args.findInSelection, isNull);
    });

    test('reads the upstream field names from a command argument map', () {
      final FindWithArgsArguments args =
          FindWithArgsArguments.fromCommandArgument(<String, Object?>{
            'searchString': 'foo',
            'replaceString': 'bar',
            'isRegex': true,
            'matchWholeWord': true,
            'isCaseSensitive': true,
            'preserveCase': false,
            'findInSelection': true,
          });
      expect(args.searchString, 'foo');
      expect(args.replaceString, 'bar');
      expect(args.isRegex, isTrue);
      expect(args.matchWholeWord, isTrue);
      expect(args.isCaseSensitive, isTrue);
      expect(args.preserveCase, isFalse);
      expect(args.findInSelection, isTrue);
    });

    test('ignores unknown and mistyped fields like upstream optional args', () {
      final FindWithArgsArguments args =
          FindWithArgsArguments.fromCommandArgument(<String, Object?>{
            'searchString': 42,
            'isRegex': 'true',
            'unknown': 'value',
          });
      expect(args, FindWithArgsArguments.none);
    });

    test('a typed argument object is passed through', () {
      const FindWithArgsArguments args = FindWithArgsArguments(
        searchString: 'x',
        findInSelection: true,
      );
      expect(
        FindWithArgsArguments.fromCommandArgument(args),
        same(args),
      );
    });
  });

  group('findMatchIndexOfTerm (toFindMatchIndex)', () {
    test('1-based positive numbers map to zero-based indices', () {
      expect(findMatchIndexOfTerm(1, 5), 0);
      expect(findMatchIndexOfTerm(5, 5), 4);
      expect(findMatchIndexOfTerm('3', 5), 2);
    });

    test('negative numbers count from the end', () {
      expect(findMatchIndexOfTerm(-1, 5), 4);
      expect(findMatchIndexOfTerm(-5, 5), 0);
      expect(findMatchIndexOfTerm('-2', 5), 3);
    });

    test('out of range, zero, NaN and null are invalid', () {
      expect(findMatchIndexOfTerm(0, 5), isNull);
      expect(findMatchIndexOfTerm(6, 5), isNull);
      expect(findMatchIndexOfTerm(-6, 5), isNull);
      expect(findMatchIndexOfTerm('nope', 5), isNull);
      expect(findMatchIndexOfTerm(null, 5), isNull);
      expect(findMatchIndexOfTerm(1, 0), isNull);
    });
  });
}
