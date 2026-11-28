// Generated 1:1 from suggestMemory.test.ts with replay recorders.
import '../../../../../editor/common/core/position.dart'
    show IPosition, Position;
import '../../../../../editor/common/core/range.dart' show Range;
import '../../browser/suggest.dart' show CompletionItem;
import '../../browser/suggestMemory.dart'
    show LRUMemory, Memory, NoMemory, PrefixMemory;

String currentCase = '';
final Map<String, List<Object?>> records = <String, List<Object?>>{};
void _add(List<Object?> entry) =>
    (records[currentCase] ??= <Object?>[]).add(entry);
void _val(Object? v) => _add(<Object?>['val', v.toString()]);

class _Completion {
  _Completion(this.label, this.kind, IPosition position)
      : range = Range(position.lineNumber, position.column,
            position.lineNumber, position.column);
  final String label;
  final int kind;
  final Range range;
  bool preselect = false;
  String get insertText => label;
  String? get sortText => null;
  String? get filterText => null;
  Object? get extensionId => null;
  Object? get resolveCompletionItem => null;
}

CompletionItem _createSuggestItem(String label,
    [int kind = 10, IPosition? position]) {
  final IPosition pos = position ?? Position(1, 1);
  return CompletionItem(
    pos,
    _Completion(label, kind, pos),
    <String, Object?>{},
    <String, Object?>{},
  );
}

CompletionItem _item(String label, [bool preselect = false, List<int>? score]) {
  final CompletionItem item = _createSuggestItem(label);
  (item.completion as _Completion).preselect = preselect;
  if (score != null) item.score = score;
  return item;
}

class _Word {
  _Word(this.word);
  final String word;
}

class _FakeModel {
  _FakeModel(String text) : _lines = text.split('\n');
  List<String> _lines;
  String getLineContent(int lineNumber) => _lines[lineNumber - 1];
  String getLanguageId() => 'plaintext';
  void setValue(String value) => _lines = value.split('\n');
  _Word getWordUntilPosition(IPosition position) {
    final String line = _lines[position.lineNumber - 1];
    final String prefix = line.substring(0, position.column - 1);
    final RegExpMatch? match = RegExp(r'[A-Za-z0-9_$]*$').firstMatch(prefix);
    return _Word(match?.group(0) ?? '');
  }
}

class _AbstractMemory extends Memory {
  _AbstractMemory() : super('first');
  @override
  void memorize(dynamic model, dynamic pos, CompletionItem item) =>
      throw StateError('not implemented');
  @override
  Object? toJSON() => throw StateError('not implemented');
  @override
  void fromJSON(List<dynamic> data) => throw StateError('not implemented');
}

/// 1:'1': `test('AbstractMemory, select')`.
void test_abstract_memory_select_0() {
  currentCase = 'AbstractMemory select';
  final _FakeModel buffer = _FakeModel('x');
  final Memory mem = _AbstractMemory();
  final List<CompletionItem> items = <CompletionItem>[
    _item('fazz'),
    _item('bazz', true),
    _item('bazz', true),
    _item('bazz'),
  ];
  _val(mem.select(buffer, Position(1, 1), items));
}

/// 1:'1': `test('[No|Prefix|LRU]Memory honor selection boost')`.
void test_memories_honor_selection_boost_1() {
  currentCase = 'memories honor selection boost';
  final _FakeModel buffer = _FakeModel('x');
  final List<CompletionItem> items = <CompletionItem>[
    _item('fazz'),
    _item('bazz', true),
    _item('bazz', true),
    _item('bazz'),
  ];
  _val(NoMemory().select(buffer, Position(1, 1), items));
  _val(LRUMemory().select(buffer, Position(1, 1), items));
  _val(PrefixMemory().select(buffer, Position(1, 1), items));
}

/// 1:'1': `test('NoMemory')`.
void test_no_memory_2() {
  currentCase = 'NoMemory';
  final _FakeModel buffer = _FakeModel('x');
  final List<CompletionItem> items = <CompletionItem>[
    _item('foo'),
    _item('bar'),
  ];
  final NoMemory mem = NoMemory();
  _val(mem.select(buffer, Position(1, 1), items));
  _val(mem.select(buffer, Position(1, 1), <CompletionItem>[]));
  mem.memorize(buffer, Position(1, 1), items[0]);
  mem.memorize(buffer, Position(1, 1), items[0]);
}

/// 1:'1': `test('LRUMemory')`.
void test_lru_memory_3() {
  currentCase = 'LRUMemory';
  final _FakeModel buffer =
      _FakeModel('This is some text.\nthis.\nfoo: ,');
  final List<CompletionItem> items = <CompletionItem>[
    _item('foo'),
    _item('bar'),
  ];
  final Position pos = Position(2, 6);
  final LRUMemory mem = LRUMemory();
  mem.memorize(buffer, pos, items[1]);
  _val(mem.select(buffer, pos, items));
  _val(mem.select(buffer, Position(1, 3), items));
  mem.memorize(buffer, pos, items[0]);
  _val(mem.select(buffer, pos, items));
  _val(mem.select(buffer, pos, <CompletionItem>[
    _item('new'),
    _item('bar'),
  ]));
  _val(mem.select(buffer, pos, <CompletionItem>[
    _item('new1'),
    _item('new2'),
  ]));
}

/// 1:'1': `test('recently used stickiness')`.
void test_recently_used_stickiness_4() {
  currentCase = 'recently used stickiness';
  final _FakeModel buffer =
      _FakeModel('This is some text.\nthis.\nfoo: ,');
  final List<CompletionItem> items = <CompletionItem>[
    _item('gamma'),
    _item('game'),
  ];
  final LRUMemory mem = LRUMemory();
  buffer.setValue('    foo.');
  mem.memorize(buffer, Position(1, 1), items[1]);
  _val(mem.select(buffer, Position(1, 2), items));
  mem.memorize(buffer, Position(1, 9), items[1]);
  _val(mem.select(buffer, Position(1, 9), items));
  buffer.setValue('    foo.g');
  _val(mem.select(buffer, Position(1, 10), items));
  items[0].score = <int>[10, 0, 0];
  _val(mem.select(buffer, Position(1, 10), items));
}

/// 1:'1': `test('no memorize for whitespace prefixes')`.
void test_no_memorize_for_whitespace_prefixes_5() {
  currentCase = 'no memorize for whitespace prefixes';
  final _FakeModel buffer =
      _FakeModel('This is some text.\nthis.\nfoo: ,');
  final List<CompletionItem> items = <CompletionItem>[
    _item('foo'),
    _item('bar'),
  ];
  final Position pos = Position(2, 6);
  final LRUMemory mem = LRUMemory();
  mem.memorize(buffer, pos, items[1]);
  _val(mem.select(buffer, pos, items));
  _val(mem.select(buffer, Position(3, 5), items));
  _val(mem.select(buffer, Position(3, 6), items));
}

/// 1:'1': `test('PrefixMemory')`.
void test_prefix_memory_6() {
  currentCase = 'PrefixMemory';
  final _FakeModel buffer =
      _FakeModel('This is some text.\nthis.\nfoo: ,');
  buffer.setValue('constructor');
  final List<CompletionItem> items = <CompletionItem>[
    _item('console'),
    _item('const'),
    _item('constructor'),
    _item('constant'),
  ];
  final PrefixMemory mem = PrefixMemory();
  mem.memorize(buffer, Position(1, 2), items[1]);
  mem.memorize(buffer, Position(1, 3), items[0]);
  mem.memorize(buffer, Position(1, 4), items[2]);
  _val(mem.select(buffer, Position(1, 1), items));
  _val(mem.select(buffer, Position(1, 2), items));
  _val(mem.select(buffer, Position(1, 3), items));
  _val(mem.select(buffer, Position(1, 4), items));
  _val(mem.select(buffer, Position(1, 7), items));
}

void runAll() {
  test_abstract_memory_select_0();
  test_memories_honor_selection_boost_1();
  test_no_memory_2();
  test_lru_memory_3();
  test_recently_used_stickiness_4();
  test_no_memorize_for_whitespace_prefixes_5();
  test_prefix_memory_6();
}
