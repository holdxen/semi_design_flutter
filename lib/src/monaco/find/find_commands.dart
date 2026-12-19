// Command-side contracts of the find contribution that are not part of the
// find model — a 1:1 port of two argument surfaces in
// `src/vs/editor/contrib/find/browser/findController.ts`:
//
//   * `IFindStartArguments` — the argument object of
//     `editor.actions.findWithArgs` (`StartFindWithArgsAction.run`);
//   * `toFindMatchIndex(value)` — the quick-input parsing of
//     `MoveToMatchFindAction` (`editor.action.goToMatchFindAction`).
//
// The command ids themselves live in `commands/command_catalog.dart`; the
// find model stays in `find_controller.dart`.

/// 1:1: `IFindStartArguments` in `findController.ts`:
///
/// ```
/// export interface IFindStartArguments {
///   searchString?: string;
///   replaceString?: string;
///   isRegex?: boolean;
///   matchWholeWord?: boolean;
///   isCaseSensitive?: boolean;
///   preserveCase?: boolean;
///   findInSelection?: boolean;
/// }
/// ```
///
/// Every field is optional: an absent field keeps the current find state
/// (`StartFindWithArgsAction.run` builds `INewFindReplaceState` from the
/// provided fields only).
class FindWithArgsArguments {
  const FindWithArgsArguments({
    this.searchString,
    this.replaceString,
    this.isRegex,
    this.matchWholeWord,
    this.isCaseSensitive,
    this.preserveCase,
    this.findInSelection,
  });

  final String? searchString;
  final String? replaceString;
  final bool? isRegex;
  final bool? matchWholeWord;
  final bool? isCaseSensitive;
  final bool? preserveCase;
  final bool? findInSelection;

  /// `args` omitted (`editor.actions.findWithArgs` without arguments).
  static const FindWithArgsArguments none = FindWithArgsArguments();

  /// Reads the command argument the way the command line / `executeCommand`
  /// passes it: a [FindWithArgsArguments], a map with the upstream field names,
  /// or nothing.
  factory FindWithArgsArguments.fromCommandArgument(Object? argument) {
    if (argument is FindWithArgsArguments) return argument;
    if (argument is Map) {
      String? stringField(String key) {
        final Object? value = argument[key];
        return value is String ? value : null;
      }

      bool? boolField(String key) {
        final Object? value = argument[key];
        return value is bool ? value : null;
      }

      return FindWithArgsArguments(
        searchString: stringField('searchString'),
        replaceString: stringField('replaceString'),
        isRegex: boolField('isRegex'),
        matchWholeWord: boolField('matchWholeWord'),
        isCaseSensitive: boolField('isCaseSensitive'),
        preserveCase: boolField('preserveCase'),
        findInSelection: boolField('findInSelection'),
      );
    }
    return none;
  }

  @override
  bool operator ==(Object other) =>
      other is FindWithArgsArguments &&
      other.searchString == searchString &&
      other.replaceString == replaceString &&
      other.isRegex == isRegex &&
      other.matchWholeWord == matchWholeWord &&
      other.isCaseSensitive == isCaseSensitive &&
      other.preserveCase == preserveCase &&
      other.findInSelection == findInSelection;

  @override
  int get hashCode => Object.hash(
    searchString,
    replaceString,
    isRegex,
    matchWholeWord,
    isCaseSensitive,
    preserveCase,
    findInSelection,
  );
}

/// 1:1: `MoveToMatchFindAction`'s `toFindMatchIndex(value)`:
///
/// ```
/// const index = parseInt(value);
/// if (isNaN(index)) return undefined;
/// const matchCount = controller.getState().matchesCount;
/// if (index > 0 && index <= matchCount) return index - 1;      // zero based
/// else if (index < 0 && index >= -matchCount) return matchCount + index;
/// return undefined;
/// ```
///
/// [matchCount] is `matchesCount`; the returned index is zero based, while
/// [value] is the 1-based / negative-from-the-end number the user typed.
int? findMatchIndexOfTerm(Object? value, int matchCount) {
  final int? index = switch (value) {
    final int value => value,
    final String value => int.tryParse(value.trim()),
    _ => null,
  };
  if (index == null) return null;
  if (index > 0 && index <= matchCount) return index - 1;
  if (index < 0 && index >= -matchCount) return matchCount + index;
  return null;
}
