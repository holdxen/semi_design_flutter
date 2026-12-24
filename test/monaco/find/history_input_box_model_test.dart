// Upstream-derived tests for the standalone find/replace history model.
//
// Ported from VS Code `bfbf12b35b9` (1.148.0):
//   * `src/vs/base/test/common/history.test.ts` — HistoryNavigator suite
//   * `src/vs/base/common/history.ts` / `base/common/navigator.ts`
//   * `src/vs/base/browser/ui/inputbox/inputBox.ts:688-868` — HistoryInputBox
//     (`addToHistory`, `prependHistory`, `showPreviousValue`, `showNextValue`,
//     `isAtFirstInHistory`, `isAtLastInHistory`, `isNowhereInHistory`, the
//     hard-coded limit of 100 and the placeholder hint suffixes)
//   * `src/vs/editor/contrib/find/browser/findWidget.ts:444-455,893-930,1004-1013`
//     — history update, key handling and the regex validation closure
//   * `src/vs/editor/contrib/find/browser/findWidgetSearchHistory.ts` /
//     `replaceWidgetHistory.ts` — workspace JSON-array persistence, storage
//     keys, load/save/forEach/has semantics.
//
// The prompt's `platform/quickinput/browser/historyInputBox.ts` does not exist
// at the pinned upstream revision (see the model file header); these tests
// therefore pin the real upstream `HistoryInputBox` / `HistoryNavigator`
// behaviour plus the clearly-marked port-only dropdown helpers
// (`recentFirstHistory`, `selectHistoryEntry`, `positionAt`).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/find/history_input_box_model.dart';

/// `toArray` helper of upstream `history.test.ts`.
List<String> _toArray(HistoryNavigator navigator) {
  final List<String> result = <String>[];
  navigator.first();
  if (navigator.current() != null) {
    do {
      result.add(navigator.current()!);
    } while (navigator.next() != null);
  }
  return result;
}

HistoryInputBoxModel _model({
  List<String> history = const <String>[],
  int maxEntries = historyInputDefaultMaxEntries,
  String initialValue = '',
  String? Function(String value)? validator,
}) {
  final HistoryInputBoxModel model = HistoryInputBoxModel(
    history: SetStringHistory(history),
    maxHistoryEntries: maxEntries,
    initialValue: initialValue,
    validator: validator,
  );
  addTearDown(model.dispose);
  return model;
}

void main() {
  group('HistoryNavigator (base/common/history.ts; history.test.ts)', () {
    test('create reduces the input to limit', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3', '4']),
        limit: 2,
      );
      addTearDown(navigator.dispose);

      expect(navigator.getHistory(), <String>['3', '4']);
    });

    test('create sets the position after last', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3', '4']),
        limit: 100,
      );
      addTearDown(navigator.dispose);

      expect(navigator.current(), isNull);
      expect(navigator.isNowhere(), isTrue);
      expect(navigator.isFirst(), isFalse);
      expect(navigator.isLast(), isFalse);
      expect(navigator.next(), isNull);
      expect(navigator.previous(), '4');
      expect(navigator.isNowhere(), isFalse);
      expect(navigator.isFirst(), isFalse);
      expect(navigator.isLast(), isTrue);
    });

    test('last returns last element', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3', '4']),
        limit: 100,
      );
      addTearDown(navigator.dispose);

      expect(navigator.first(), '1');
      expect(navigator.last(), '4');
      expect(navigator.isFirst(), isFalse);
      expect(navigator.isLast(), isTrue);
    });

    test('first returns first element after limit reduction', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3', '4']),
        limit: 3,
      );
      addTearDown(navigator.dispose);

      expect(navigator.first(), '2');
      expect(navigator.isFirst(), isTrue);
      expect(navigator.isLast(), isFalse);
    });

    test('next returns next element', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3', '4']),
        limit: 3,
      );
      addTearDown(navigator.dispose);

      navigator.first();
      expect(navigator.next(), '3');
      expect(navigator.next(), '4');
      expect(navigator.next(), isNull);
    });

    test('previous returns previous element', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3', '4']),
        limit: 3,
      );
      addTearDown(navigator.dispose);

      expect(navigator.previous(), '4');
      expect(navigator.previous(), '3');
      expect(navigator.previous(), '2');
      expect(navigator.previous(), isNull);
    });

    test('next on last element returns null and remains on last', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3', '4']),
        limit: 3,
      );
      addTearDown(navigator.dispose);

      navigator.first();
      navigator.last();
      expect(navigator.isLast(), isTrue);
      expect(navigator.current(), '4');
      expect(navigator.next(), isNull);
      // Stepping past the last element is no longer "last" (current == null).
      expect(navigator.isLast(), isFalse);
    });

    test('previous on first element returns null and remains on first', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3', '4']),
        limit: 3,
      );
      addTearDown(navigator.dispose);

      navigator.first();
      expect(navigator.isFirst(), isTrue);
      expect(navigator.current(), '2');
      expect(navigator.previous(), isNull);
      expect(navigator.isFirst(), isTrue);
    });

    test('add reduces the input to limit', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3', '4']),
        limit: 2,
      );
      addTearDown(navigator.dispose);

      navigator.add('5');
      expect(_toArray(navigator), <String>['4', '5']);
      expect(navigator.getHistory(), <String>['4', '5']);
    });

    test('adding existing element changes the position', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3', '4']),
        limit: 5,
      );
      addTearDown(navigator.dispose);

      navigator.add('2');
      expect(navigator.getHistory(), <String>['1', '3', '4', '2']);
    });

    test('add resets the navigator to last', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3', '4']),
        limit: 3,
      );
      addTearDown(navigator.dispose);

      navigator.first();
      navigator.add('5');
      expect(navigator.previous(), '5');
      expect(navigator.isLast(), isTrue);
      expect(navigator.next(), isNull);
      expect(navigator.isLast(), isFalse);
    });

    test('adding an existing item changes the order (default limit 10)', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3']),
      );
      addTearDown(navigator.dispose);

      navigator.add('1');
      expect(_toArray(navigator), <String>['2', '3', '1']);
    });

    test('previous returns null if the current position is the first one', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3']),
      );
      addTearDown(navigator.dispose);

      navigator.first();
      expect(navigator.previous(), isNull);
      expect(navigator.isFirst(), isTrue);
    });

    test('next returns null if the current position is the last one', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3']),
      );
      addTearDown(navigator.dispose);

      navigator.last();
      expect(navigator.isLast(), isTrue);
      expect(navigator.next(), isNull);
      expect(navigator.isLast(), isFalse);
    });

    test('next returns object if the current position is not the last one', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['1', '2', '3']),
      );
      addTearDown(navigator.dispose);

      navigator.last();
      navigator.previous();
      expect(navigator.next(), '3');
    });

    test('clear', () {
      final HistoryNavigator navigator = HistoryNavigator(
        history: SetStringHistory(<String>['a', 'b', 'c']),
      );
      addTearDown(navigator.dispose);

      expect(navigator.previous(), 'c');
      navigator.clear();
      expect(navigator.current(), isNull);
      expect(navigator.isNowhere(), isTrue);
      expect(navigator.getHistory(), isEmpty);
    });

    test('empty history: isNowhere true and the upstream isLast quirk', () {
      final HistoryNavigator navigator = HistoryNavigator();
      addTearDown(navigator.dispose);

      expect(navigator.getHistory(), isEmpty);
      expect(navigator.current(), isNull);
      expect(navigator.isNowhere(), isTrue);
      expect(navigator.isFirst(), isFalse);
      // Upstream `_currentPosition()` returns -1 for null and `isLast()` is
      // `-1 >= elements.length - 1`, i.e. `-1 >= -1`.
      expect(navigator.isLast(), isTrue);
      expect(navigator.previous(), isNull);
      expect(navigator.next(), isNull);
    });

    test('defaults match upstream: HistoryNavigator limit 10', () {
      expect(historyNavigatorDefaultLimit, 10);
      final HistoryNavigator navigator = HistoryNavigator();
      addTearDown(navigator.dispose);
      for (int i = 0; i < 12; i++) {
        navigator.add('v$i');
      }
      expect(navigator.getHistory().length, 10);
      expect(navigator.getHistory().first, 'v2');
      expect(navigator.getHistory().last, 'v11');
    });

    test(
      'positionAt parks the navigator on an entry (port-only dropdown helper)',
      () {
        final HistoryNavigator navigator = HistoryNavigator(
          history: SetStringHistory(<String>['a', 'b', 'c']),
        );
        addTearDown(navigator.dispose);

        navigator.positionAt('b');
        expect(navigator.current(), 'b');
        expect(navigator.previous(), 'a');
        expect(navigator.next(), 'b');
        expect(navigator.next(), 'c');
        expect(navigator.next(), isNull);
        // Unknown values leave the position untouched.
        navigator.positionAt('missing');
        expect(navigator.current(), isNull);
      },
    );
  });

  group('HistoryInputBoxModel (HistoryInputBox: add/prepend/navigation)', () {
    test('addToHistory skips empty values and adds non-empty ones', () {
      final HistoryInputBoxModel model = _model();

      model.addToHistory();
      expect(model.getHistory(), isEmpty);

      model.value = 'alpha';
      model.addToHistory();
      expect(model.getHistory(), <String>['alpha']);
    });

    test(
      'addToHistory skips the value equal to the current entry unless always',
      () {
        final HistoryInputBoxModel model = _model(
          history: <String>['a', 'b', 'c'],
        );

        // `getCurrentValue()` returns the newest entry when the navigator is
        // "nowhere"; the same value is not re-added.
        model.value = 'c';
        model.addToHistory();
        expect(model.getHistory(), <String>['a', 'b', 'c']);

        // Any other value is appended / moved to the end.
        model.value = 'a';
        model.addToHistory();
        expect(model.getHistory(), <String>['b', 'c', 'a']);
      },
    );

    test('addToHistory(always: true) moves the current entry to the end', () {
      final HistoryInputBoxModel model = _model(
        history: <String>['a', 'b', 'c'],
      );

      model.showPreviousValue();
      expect(model.value, 'c');
      model.showPreviousValue();
      expect(model.value, 'b');

      // `b` is the current entry -> default add is skipped.
      model.addToHistory();
      expect(model.getHistory(), <String>['a', 'b', 'c']);

      // `always` bypasses the "same as current" check.
      model.addToHistory(always: true);
      expect(model.getHistory(), <String>['a', 'c', 'b']);
    });

    test(
      'HistoryInputBox caps at 100 entries (HistoryNavigator(history, 100))',
      () {
        expect(historyInputDefaultMaxEntries, 100);
        final HistoryInputBoxModel model = _model();

        for (int i = 0; i < 100; i++) {
          model.value = 'entry-$i';
          model.addToHistory();
        }
        expect(model.getHistory().length, 100);
        expect(model.getHistory().first, 'entry-0');
        expect(model.getHistory().last, 'entry-99');

        model.value = 'entry-100';
        model.addToHistory();
        expect(model.getHistory().length, 100);
        expect(model.getHistory().first, 'entry-1');
        expect(model.getHistory().last, 'entry-100');
      },
    );

    test('maxHistoryEntries can be configured', () {
      final HistoryInputBoxModel model = _model(maxEntries: 3);

      for (final String value in <String>['a', 'b', 'c', 'd']) {
        model.value = value;
        model.addToHistory();
      }
      expect(model.getHistory(), <String>['b', 'c', 'd']);
    });

    test(
      'prependHistory restores entries before the current ones and dedupes',
      () {
        final HistoryInputBoxModel model = _model(history: <String>['x', 'y']);

        // clear; add y, z; add x, y -> y's second add moves it to the end.
        model.prependHistory(<String>['y', 'z']);
        expect(model.getHistory(), <String>['z', 'x', 'y']);
      },
    );

    test('prependHistory keeps unique restored entries in order', () {
      final HistoryInputBoxModel model = _model(history: <String>['b', 'c']);

      model.prependHistory(<String>['a', 'a']);
      expect(model.getHistory(), <String>['a', 'b', 'c']);
    });

    test('prependHistory reduces to the max entries limit', () {
      final HistoryInputBoxModel model = _model(
        history: <String>['b', 'c'],
        maxEntries: 3,
      );

      // clear; x, y; b -> [x,y,b]; c -> [x,y,b,c] -> trimmed to [y,b,c].
      model.prependHistory(<String>['x', 'y']);
      expect(model.getHistory(), <String>['y', 'b', 'c']);
    });

    test('showPreviousValue walks back and stops at the oldest entry', () {
      final HistoryInputBoxModel model = _model(
        history: <String>['1', '2', '3', '4'],
      );

      expect(model.isNowhereInHistory(), isTrue);
      expect(model.isAtFirstInHistory(), isFalse);
      expect(model.isAtLastInHistory(), isFalse);

      model.showPreviousValue();
      expect(model.value, '4');
      expect(model.isAtLastInHistory(), isTrue);
      expect(model.isAtFirstInHistory(), isFalse);

      model.showPreviousValue();
      expect(model.value, '3');
      model.showPreviousValue();
      expect(model.value, '2');
      model.showPreviousValue();
      expect(model.value, '1');
      expect(model.isAtFirstInHistory(), isTrue);
      expect(model.isAtLastInHistory(), isFalse);
      expect(model.isNowhereInHistory(), isFalse);

      // previous() || first(): remains on the first entry.
      model.showPreviousValue();
      expect(model.value, '1');
      expect(model.isNowhereInHistory(), isFalse);
    });

    test('showPreviousValue saves typed text before navigating', () {
      final HistoryInputBoxModel model = _model(
        history: <String>['alpha', 'beta'],
      );

      model.value = 'typed';
      model.showPreviousValue();
      expect(model.getHistory(), <String>['alpha', 'beta', 'typed']);
      expect(model.value, 'beta');

      // next walks forward to the saved typed value, then clears.
      model.showNextValue();
      expect(model.value, 'typed');
      model.showNextValue();
      expect(model.value, '');
      expect(model.getHistory(), <String>['alpha', 'beta', 'typed']);
    });

    test(
      'showNextValue clears the input when stepping past the newest entry',
      () {
        final HistoryInputBoxModel model = _model(
          history: <String>['1', '2', '3', '4'],
          initialValue: '4',
        );

        model.showNextValue();
        expect(model.value, '');
        // Empty is never added to history.
        expect(model.getHistory(), <String>['1', '2', '3', '4']);

        model.showPreviousValue();
        expect(model.value, '4');
      },
    );

    test(
      'selectHistoryEntry keeps order and Up/Down continue from it (port-only)',
      () {
        final HistoryInputBoxModel model = _model(
          history: <String>['a', 'b', 'c'],
        );

        model.selectHistoryEntry('b');
        expect(model.value, 'b');
        expect(model.getHistory(), <String>['a', 'b', 'c']);

        model.showPreviousValue();
        expect(model.value, 'a');
        model.showNextValue();
        expect(model.value, 'b');
        model.showNextValue();
        expect(model.value, 'c');
        model.showNextValue();
        expect(model.value, '');
        expect(model.getHistory(), <String>['a', 'b', 'c']);
      },
    );

    test('recentFirstHistory is the reverse of getHistory (port-only display order)', () {
      final HistoryInputBoxModel model = _model(
        history: <String>['old', 'newer', 'newest'],
      );

      expect(model.getHistory(), <String>['old', 'newer', 'newest']);
      expect(model.recentFirstHistory, <String>['newest', 'newer', 'old']);
    });
  });

  group('HistoryInputBox validation + placeholder hint', () {
    test('validateFindRegex mirrors the find widget validation closure', () {
      // `if (value.length === 0 || !regex) return null;`
      expect(validateFindRegex('', isRegex: true), isNull);
      expect(validateFindRegex('[', isRegex: false), isNull);
      expect(validateFindRegex('a(b', isRegex: false), isNull);

      // `new RegExp(value, 'gu')` -> catch -> { content: e.message }
      expect(validateFindRegex('[', isRegex: true), isNotNull);
      expect(validateFindRegex('a(b', isRegex: true), isNotNull);
      expect(validateFindRegex('a(b)', isRegex: true), isNull);
      expect(validateFindRegex(r'^foo.*$', isRegex: true), isNull);
    });

    test('findRegexValidator reads the regex toggle at validation time', () {
      bool isRegex = false;
      final String? Function(String) validator = findRegexValidator(
        () => isRegex,
      );

      expect(validator('a(b'), isNull);
      isRegex = true;
      expect(validator('a(b'), isNotNull);
      expect(validator('a(b)'), isNull);
    });

    test('HistoryInputBoxModel exposes validation state', () {
      final HistoryInputBoxModel model = HistoryInputBoxModel();
      addTearDown(model.dispose);

      // `isInputValid()` is `!!this.validation && !this.validation(value)`.
      expect(model.isInputValid, isFalse);
      expect(model.validate(), isNull);

      model.validator = (String value) =>
          validateFindRegex(value, isRegex: true);
      expect(model.isInputValid, isTrue);
      expect(model.validationMessage, isNull);

      model.value = 'a(b';
      expect(model.isInputValid, isFalse);
      expect(model.validationMessage, isNotNull);
      expect(model.validate(), model.validationMessage);

      model.value = 'a(b)';
      expect(model.isInputValid, isTrue);
      expect(model.validationMessage, isNull);
    });

    test('placeholder hint suffixes are the upstream English strings', () {
      expect(historyHintSuffixNoParens, ' or \u21C5 for history');
      expect(historyHintSuffixInParens, ' (\u21C5 for history)');

      // Placeholder not ending in ')' -> " (⇅ for history)".
      expect(
        historyPlaceholderWithHint('Find', showHistoryHint: true),
        'Find$historyHintSuffixInParens',
      );
      // Placeholder ending in ')' -> " or ⇅ for history".
      expect(
        historyPlaceholderWithHint('Find (e.g. text)', showHistoryHint: true),
        'Find (e.g. text)$historyHintSuffixNoParens',
      );
      // Hint disabled (no focus / empty history / option off) -> unchanged.
      expect(
        historyPlaceholderWithHint('Find', showHistoryHint: false),
        'Find',
      );
      // Suffix is never doubled (`!placeholder.endsWith(...)`).
      expect(
        historyPlaceholderWithHint(
          'Find$historyHintSuffixInParens',
          showHistoryHint: true,
        ),
        'Find$historyHintSuffixInParens',
      );
      expect(
        historyPlaceholderWithHint(
          'Find (e.g. text)$historyHintSuffixNoParens',
          showHistoryHint: true,
        ),
        'Find (e.g. text)$historyHintSuffixNoParens',
      );
    });
  });

  group('FindWidgetSearchHistory / ReplaceWidgetHistory (workspace storage)', () {
    test('storage keys match upstream FIND_HISTORY_KEY constants', () {
      expect(FindWidgetSearchHistory.findHistoryKey, 'workbench.find.history');
      expect(ReplaceWidgetHistory.findHistoryKey, 'workbench.replace.history');
      final InMemoryHistoryStorage storage = InMemoryHistoryStorage();
      expect(
        FindWidgetSearchHistory(storage).historyKey,
        'workbench.find.history',
      );
      expect(
        ReplaceWidgetHistory(storage).historyKey,
        'workbench.replace.history',
      );
    });

    test(
      'add/delete/clear/replace persist a JSON string array and fire changes',
      () {
        final InMemoryHistoryStorage storage = InMemoryHistoryStorage();
        final FindWidgetSearchHistory history = FindWidgetSearchHistory(
          storage,
        );
        final List<List<String>> events = <List<String>>[];
        history.addListener(events.add);

        expect(history.toList(), isEmpty);

        history.add('alpha');
        expect(storage.get('workbench.find.history'), '["alpha"]');
        expect(jsonDecode(storage.get('workbench.find.history')!), <dynamic>[
          'alpha',
        ]);

        history.add('beta');
        expect(jsonDecode(storage.get('workbench.find.history')!), <dynamic>[
          'alpha',
          'beta',
        ]);
        expect(history.has('alpha'), isTrue);
        expect(history.has('gamma'), isFalse);

        // delete saves even when the value is missing (`save()` is unconditional).
        expect(history.delete('alpha'), isTrue);
        expect(jsonDecode(storage.get('workbench.find.history')!), <dynamic>[
          'beta',
        ]);
        expect(history.delete('missing'), isFalse);
        expect(jsonDecode(storage.get('workbench.find.history')!), <dynamic>[
          'beta',
        ]);

        history.replace(<String>['x', 'y']);
        expect(jsonDecode(storage.get('workbench.find.history')!), <dynamic>[
          'x',
          'y',
        ]);

        history.clear();
        expect(storage.get('workbench.find.history'), '[]');
        expect(history.toList(), isEmpty);

        expect(events, <List<String>>[
          <String>['alpha'],
          <String>['alpha', 'beta'],
          <String>['beta'],
          <String>['beta'],
          <String>['x', 'y'],
          <String>[],
        ]);
      },
    );

    test('load reads existing JSON and ignores malformed payloads', () {
      final InMemoryHistoryStorage storage = InMemoryHistoryStorage();
      storage.store('workbench.find.history', '["one","two"]');
      expect(FindWidgetSearchHistory(storage).toList(), <String>['one', 'two']);

      storage.store('workbench.find.history', 'not json');
      expect(FindWidgetSearchHistory(storage).toList(), isEmpty);

      // Upstream `catch` only covers JSON.parse; the port also treats non-list
      // payloads as empty and drops non-string elements (documented deviation).
      storage.store('workbench.find.history', '{"a":1}');
      expect(FindWidgetSearchHistory(storage).toList(), isEmpty);
      storage.store('workbench.find.history', '["ok",7,null]');
      expect(FindWidgetSearchHistory(storage).toList(), <String>['ok']);
    });

    test('replace keeps Set insertion order and removes duplicates', () {
      final FindWidgetSearchHistory history = FindWidgetSearchHistory(
        InMemoryHistoryStorage(),
      );
      history.replace(<String>['b', 'a', 'b']);
      expect(history.toList(), <String>['b', 'a']);
    });

    test(
      'forEach reloads latest storage; has only reads the in-memory set',
      () {
        final InMemoryHistoryStorage storage = InMemoryHistoryStorage();
        final FindWidgetSearchHistory first = FindWidgetSearchHistory(storage);
        first.add('one');
        final FindWidgetSearchHistory second = FindWidgetSearchHistory(storage);
        expect(second.toList(), <String>['one']);

        // Another editor writes the shared workspace history.
        storage.store('workbench.find.history', '["one","external"]');
        expect(second.has('external'), isFalse);
        final List<String> seen = <String>[];
        second.forEach(seen.add);
        expect(seen, <String>['one', 'external']);
        expect(second.has('external'), isTrue);
      },
    );

    test(
      'getOrCreate returns one shared instance per class and separates keys',
      () {
        FindWidgetSearchHistory.resetInstanceForTesting();
        ReplaceWidgetHistory.resetInstanceForTesting();
        addTearDown(FindWidgetSearchHistory.resetInstanceForTesting);
        addTearDown(ReplaceWidgetHistory.resetInstanceForTesting);

        final InMemoryHistoryStorage storage = InMemoryHistoryStorage();
        final FindWidgetSearchHistory first =
            FindWidgetSearchHistory.getOrCreate(storage);
        final FindWidgetSearchHistory second =
            FindWidgetSearchHistory.getOrCreate(InMemoryHistoryStorage());
        expect(identical(first, second), isTrue);

        final ReplaceWidgetHistory replace = ReplaceWidgetHistory.getOrCreate(
          storage,
        );
        expect(identical(first, replace), isFalse);
        replace.add('replacement');
        expect(storage.get('workbench.replace.history'), '["replacement"]');
        expect(storage.get('workbench.find.history'), isNull);
      },
    );

    test(
      'workspace history + model: dedupe and the 100-entry cap are persisted',
      () {
        final InMemoryHistoryStorage storage = InMemoryHistoryStorage();
        final FindWidgetSearchHistory history = FindWidgetSearchHistory(
          storage,
        );
        final HistoryInputBoxModel model = HistoryInputBoxModel(
          history: history,
        );
        addTearDown(model.dispose);

        model.value = 'a';
        model.addToHistory();
        model.value = 'b';
        model.addToHistory();
        model.value = 'a';
        model.addToHistory();
        expect(jsonDecode(storage.get('workbench.find.history')!), <dynamic>[
          'b',
          'a',
        ]);

        for (int i = 0; i < 101; i++) {
          model.value = 'q$i';
          model.addToHistory();
        }
        final List<String> persisted = (jsonDecode(
          storage.get('workbench.find.history')!,
        ) as List<dynamic>).cast<String>();
        expect(persisted.length, 100);
        expect(persisted.last, 'q100');
        expect(persisted.contains('q0'), isFalse);

        // A fresh store/box reads the shared workspace history.
        final HistoryInputBoxModel reopened = HistoryInputBoxModel(
          history: FindWidgetSearchHistory(storage),
        );
        addTearDown(reopened.dispose);
        expect(reopened.getHistory(), persisted);
      },
    );

    test('workspace history + model: prependHistory is persisted', () {
      final InMemoryHistoryStorage storage = InMemoryHistoryStorage();
      storage.store('workbench.replace.history', '["b","c"]');
      final ReplaceWidgetHistory history = ReplaceWidgetHistory(storage);
      final HistoryInputBoxModel model = HistoryInputBoxModel(
        history: history,
        maxHistoryEntries: 5,
      );
      addTearDown(model.dispose);

      expect(model.getHistory(), <String>['b', 'c']);
      model.prependHistory(<String>['a']);
      expect(model.getHistory(), <String>['a', 'b', 'c']);
      expect(jsonDecode(storage.get('workbench.replace.history')!), <dynamic>[
        'a',
        'b',
        'c',
      ]);
    });
  });
}
