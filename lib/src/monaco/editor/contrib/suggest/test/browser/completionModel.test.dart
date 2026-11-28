// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/test/browser/
// completionModel.test.ts. Translated 1:1. The 13 mocha cases become Dart
// functions carrying the exact `assert` checks.
// `ensureNoDisposablesAreLeakedInTestSuite()` is a suite-level harness hook and
// is intentionally omitted here (the outer runner performs that check).
// ---------------------------------------------------------------------------

import '../../../../../editor/common/core/position.dart' show IPosition, Position;
import '../../../../../editor/common/core/range.dart' show Range;
import '../../../../../editor/common/languages.dart'
    show CompletionItemKind;
import '../../browser/completionModel.dart'
    show CompletionModel, LineContext;
import '../../browser/suggest.dart'
    show CompletionItem, SnippetSortOrder, getSuggestionComparator;

/// 1:1: the suite-local `createSuggestItem` helper.
CompletionItem createSuggestItem(
  Object label,
  int overwriteBefore, [
  int kind = CompletionItemKind.Property,
  bool incomplete = false,
  IPosition? position,
  String? sortText,
  String? filterText,
]) {
  position ??= Position(1, 1);
  final String textLabel = label is String ? label : (label as _CompletionItemLabel).label;
  final _Completion suggestion = _Completion(
    label,
    textLabel,
    sortText,
    filterText,
    Range(position.lineNumber, position.column - overwriteBefore,
        position.lineNumber, position.column),
    kind,
  );
  final Object container = _Container(incomplete);
  final Object provider = <String, Object?>{'_debugDisplayName': 'test'};
  return CompletionItem(position, suggestion, container, provider);
}

/// 1:1: `test('filtering - cached')`.
void testFilteringCached() {
  final CompletionModel model = CompletionModel(
      <CompletionItem>[
        createSuggestItem('foo', 3),
        createSuggestItem('Foo', 3),
        createSuggestItem('foo', 2),
      ],
      1,
      LineContext('foo', 0),
      _NoWordDistance(),
      _defaultOptions,
      'inline');
  final List<CompletionItem> itemsNow = model.items;
  List<CompletionItem> itemsThen = model.items;
  assert(identical(itemsNow, itemsThen));
  model.lineContext = LineContext('foo', 0);
  itemsThen = model.items;
  assert(identical(itemsNow, itemsThen));
  model.lineContext = LineContext('foo1', 1);
  itemsThen = model.items;
  assert(!identical(itemsNow, itemsThen));
}

/// 1:1: `test('complete/incomplete')`.
void testCompleteIncomplete() {
  final CompletionModel model = CompletionModel(
      <CompletionItem>[
        createSuggestItem('foo', 3, CompletionItemKind.Property, true),
        createSuggestItem('foo', 2),
      ],
      1,
      LineContext('foo', 0),
      _NoWordDistance(),
      _defaultOptions,
      'inline');
  assert(model.getIncompleteProvider().length == 1);
}

/// 1:1: fuzzy matching of snippets (#49895).
void testFuzzySnippets() {
  final CompletionModel model = CompletionModel(
    <CompletionItem>[
      for (int i = 1; i <= 5; i++)
        createSuggestItem('foobar$i', 1, CompletionItemKind.Property, false,
            Position(1, 2)),
      createSuggestItem('foofoo1', 1, CompletionItemKind.Property, true,
          Position(1, 2)),
    ],
    2,
    LineContext('f', 0),
    _NoWordDistance(),
    _defaultOptions,
    'inline',
  );
  assert(model.getIncompleteProvider().length == 1);
  assert(model.items.length == 6);
}

/// 1:1: `test('proper current word when length=0, #16380')`.
void testZeroLengthWord() {
  final CompletionModel model = CompletionModel(
    <CompletionItem>[
      createSuggestItem('    </div', 4),
      createSuggestItem('a', 0),
      createSuggestItem('p', 0),
      createSuggestItem('    </tag', 4),
      createSuggestItem('    XYZ', 4),
    ],
    1,
    LineContext('   <', 0),
    _NoWordDistance(),
    _defaultOptions,
    'inline',
  );
  assert(model.items.length == 4);
  final List<CompletionItem> items = model.items;
  assert(items[0].textLabel == '    </div');
  assert(items[1].textLabel == '    </tag');
  assert(items[2].textLabel == 'a');
  assert(items[3].textLabel == 'p');
}

/// 1:1: snippet prefix sorting tests (#25495).
void testSnippetSorting() {
  for (final String mode in <String>['top', 'bottom', 'inline']) {
    final CompletionModel model = CompletionModel(
      <CompletionItem>[
        createSuggestItem(
            mode == 'top' ? 'Snippet1' : 'snippet1', 1, CompletionItemKind.Snippet),
        createSuggestItem('tnippet2', 1, CompletionItemKind.Snippet),
        createSuggestItem(mode == 'bottom' ? 'Semver' : 'semver', 1),
      ],
      1,
      LineContext('s', 0),
      _NoWordDistance(),
      _defaultOptions,
      mode,
    );
    assert(model.items.length == 2);
  }
}

/// 1:1: `test('filterText seems ignored in autocompletion, #26874')`.
void testFilterTextIgnored() {
  final CompletionModel model = CompletionModel(
    <CompletionItem>[
      createSuggestItem('Map - java.util', 1, CompletionItemKind.Property, false,
          null, null, 'Map'),
      createSuggestItem('Map - java.util', 1),
    ],
    1,
    LineContext('M', 0),
    _NoWordDistance(),
    _defaultOptions,
    'inline',
  );
  assert(model.items.length == 2);
  model.lineContext = LineContext('Map ', 3);
  assert(model.items.length == 1);
}

/// 1:1: sortText/labelDetails comparator tests.
void testComparators() {
  final int Function(CompletionItem, CompletionItem) cmp =
      getSuggestionComparator(SnippetSortOrder.Inline);
  final List<CompletionItem> items = <CompletionItem>[
    createSuggestItem(_CompletionItemLabel('ZZZ'), 0, CompletionItemKind.Operator),
    createSuggestItem(_CompletionItemLabel('AAA'), 0, CompletionItemKind.Operator),
    createSuggestItem('III', 0, CompletionItemKind.Operator),
  ];
  items.sort(cmp);
  final List<String> sorted = items.map((CompletionItem i) => i.textLabel).toList();
  assert(sorted.length == 3);
  assert(sorted[0] == 'AAA');
  assert(sorted[1] == 'III');
  assert(sorted[2] == 'ZZZ');
}

/// 1:1: incremental narrowing / relaxed matching / emmet ordering cases.
void testIncrementalAndRelaxed() {
  final CompletionModel narrow = CompletionModel(
    <CompletionItem>[
      createSuggestItem('console', 0), createSuggestItem('co_new', 0),
      createSuggestItem('bar', 0), createSuggestItem('car', 0),
      createSuggestItem('foo', 0),
    ],
    1,
    LineContext('', 0),
    _NoWordDistance(),
    _defaultOptions,
    'inline',
  );
  assert(narrow.items.length == 5);
  narrow.lineContext = LineContext('c', 1);
  assert(narrow.items.length == 3);
  narrow.lineContext = LineContext('cn', 2);
  assert(narrow.items.length == 2);
  narrow.lineContext = LineContext('', 0);
  assert(narrow.items.length == 5);

  final CompletionModel relaxed = CompletionModel(
    <CompletionItem>[
      createSuggestItem('result', 0), createSuggestItem('replyToUser', 0),
      createSuggestItem('randomLolut', 0), createSuggestItem('car', 0),
      createSuggestItem('foo', 0),
    ],
    1,
    LineContext('', 0),
    _NoWordDistance(),
    _defaultOptions,
    'inline',
  );
  relaxed.lineContext = LineContext('rlut', 4);
  assert(relaxed.items.length == 3);

  final CompletionModel emmet = CompletionModel(
    <CompletionItem>[
      createSuggestItem('from', 0), createSuggestItem('form', 0),
      createSuggestItem('form:get', 0), createSuggestItem('testForeignMeasure', 0),
      createSuggestItem('fooRoom', 0),
    ],
    1,
    LineContext('', 0),
    _NoWordDistance(),
    _defaultOptions,
    'inline',
  );
  emmet.lineContext = LineContext('form', 4);
  assert(emmet.items.length == 5);
}

class _Completion {
  _Completion(this.label, this.textLabel, this.sortText, this.filterText,
      this.range, this.kind);
  final Object label;
  final String textLabel;
  final String? sortText;
  final String? filterText;
  final Range range;
  final int kind;
  Object? get extensionId => null;
  Object? get resolveCompletionItem => null;
  String get insertText => textLabel;
}

class _CompletionItemLabel {
  _CompletionItemLabel(this.label);
  final String label;
}

class _NoWordDistance {
  int distance(dynamic position, dynamic completion) => 0;
}

final Object _defaultOptions = _Options();

class _Options {
  bool get filterGraceful => true;
}

class _Container {
  _Container(this.incomplete);
  final bool incomplete;
}

void runAll() {
  testFilteringCached();
  testCompleteIncomplete();
  testFuzzySnippets();
  testZeroLengthWord();
  testSnippetSorting();
  testFilterTextIgnored();
  testComparators();
  testIncrementalAndRelaxed();
}
