// Upstream-derived tests for rename-suggestion candidate filtering.
//
// Reference: VS Code `src/vs/editor/contrib/rename/browser/renameWidget.ts`
// (commit bfbf12b35b9): `RenameWidget._updateRenameCandidates` —
// `arrays.distinct(newNames, v => v.newSymbolName)` followed by
//
// ```
// validDistinctNames = distinctNames.filter(({ newSymbolName }) =>
//     newSymbolName.trim().length > 0
//     && newSymbolName !== this._inputWithButton.input.value
//     && newSymbolName !== currentName
//     && !this._candidates.has(newSymbolName));
// ```
//
// plus the batch state in `RenameWidget._candidates`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/new_symbol_name.dart';

NewSymbolName name(String newSymbolName, {bool ai = false}) => NewSymbolName(
  newSymbolName: newSymbolName,
  tags: ai
      ? const <NewSymbolNameTag>[NewSymbolNameTag.aiGenerated]
      : const <NewSymbolNameTag>[],
);

void main() {
  group('distinctNewSymbolNames (arrays.distinct)', () {
    test('keeps the first occurrence and its tags', () {
      final List<NewSymbolName> result = distinctNewSymbolNames(<NewSymbolName>[
        name('alpha'),
        name('beta', ai: true),
        name('beta'),
        name('alpha', ai: true),
      ]);
      expect(result.map((NewSymbolName value) => value.newSymbolName), <String>[
        'alpha',
        'beta',
      ]);
      expect(result[0].tags, isEmpty);
      expect(result[1].tags, <NewSymbolNameTag>[NewSymbolNameTag.aiGenerated]);
    });

    test('is case-sensitive (upstream compares strings exactly)', () {
      expect(
        distinctNewSymbolNames(<NewSymbolName>[name('Foo'), name('foo')]),
        hasLength(2),
      );
    });
  });

  group('validNewSymbolNameCandidates (RenameWidget filter)', () {
    test('drops blank names and keeps everything else in order', () {
      final List<NewSymbolName> result = validNewSymbolNameCandidates(
        names: <NewSymbolName>[
          name('   '),
          name('alpha'),
          name('\t\n'),
          name('beta'),
        ],
        currentName: 'old',
      );
      expect(result.map((NewSymbolName value) => value.newSymbolName), <String>[
        'alpha',
        'beta',
      ]);
    });

    test('drops the current input value and the current name', () {
      final List<NewSymbolName> result = validNewSymbolNameCandidates(
        names: <NewSymbolName>[name('typed'), name('original'), name('fresh')],
        currentName: 'original',
        currentInput: 'typed',
      );
      expect(result.map((NewSymbolName value) => value.newSymbolName), <String>[
        'fresh',
      ]);
    });

    test('drops names already offered in an earlier batch', () {
      final List<NewSymbolName> result = validNewSymbolNameCandidates(
        names: <NewSymbolName>[name('seenBefore'), name('newOne')],
        currentName: 'old',
        alreadyOffered: <String>{'seenBefore'},
      );
      expect(result.map((NewSymbolName value) => value.newSymbolName), <String>[
        'newOne',
      ]);
    });

    test('returns nothing when every candidate is filtered out', () {
      expect(
        validNewSymbolNameCandidates(
          names: <NewSymbolName>[name('  '), name('original')],
          currentName: 'original',
        ),
        isEmpty,
      );
    });

    test('deduplicates before filtering', () {
      // `distinct` runs first, so a duplicate that the input value filters out
      // does not let the second occurrence through.
      expect(
        validNewSymbolNameCandidates(
          names: <NewSymbolName>[name('typed'), name('typed')],
          currentName: 'old',
          currentInput: 'typed',
        ),
        isEmpty,
      );
    });
  });

  group('NewSymbolNameCandidateList (RenameWidget._candidates)', () {
    test('offers valid candidates and remembers them', () {
      final NewSymbolNameCandidateList list = NewSymbolNameCandidateList(
        currentName: 'original',
      );
      final List<NewSymbolName> first = list.update(
        providerResults: <NewSymbolName>[
          name('alpha'),
          name('original'),
          name('   '),
        ],
        currentInput: 'original',
      );
      expect(first.map((NewSymbolName value) => value.newSymbolName), <String>[
        'alpha',
      ]);
      expect(list.offered, <String>{'alpha'});
    });

    test('a later batch never re-offers a name', () {
      final NewSymbolNameCandidateList list = NewSymbolNameCandidateList(
        currentName: 'original',
      );
      list.update(
        providerResults: <NewSymbolName>[name('alpha')],
        currentInput: 'original',
      );
      final List<NewSymbolName> second = list.update(
        providerResults: <NewSymbolName>[name('alpha'), name('beta')],
        currentInput: 'alpha',
      );
      expect(second.map((NewSymbolName value) => value.newSymbolName), <String>[
        'beta',
      ]);
      expect(list.offered, <String>{'alpha', 'beta'});
    });

    test('an empty batch leaves the offered set unchanged', () {
      final NewSymbolNameCandidateList list = NewSymbolNameCandidateList();
      expect(
        list.update(providerResults: const <NewSymbolName>[], currentInput: ''),
        isEmpty,
      );
      expect(list.offered, isEmpty);
    });
  });
}
