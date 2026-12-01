// 现代 diff 子系统用到的小工具移植：arrays / arraysFind / map / assert / charCode。
//
// 只保留 diff 实际用到的部分，语义 1:1 对齐 VSCode `src/vs/base/common/*`。
// `BugIndicatingError` 用 StateError 表达（Dart 无同名类型）。

class BugIndicatingError extends StateError {
  BugIndicatingError([String message = 'Bug']) : super(message);
}

/// VSCode `CharCode` 里 diff 用到的常量。
abstract final class CharCode {
  static const int tab = 9;
  static const int lineFeed = 10;
  static const int carriageReturn = 13;
  static const int space = 32;
  static const int comma = 44;
  static const int digit0 = 48;
  static const int digit9 = 57;
  static const int semicolon = 59;
  static const int upperA = 65;
  static const int upperZ = 90;
  static const int lowerA = 97;
  static const int lowerZ = 122;
}

bool isSpace(int charCode) =>
    charCode == CharCode.space || charCode == CharCode.tab;

// ---------------------------------------------------------------------------
// arrays.ts
// ---------------------------------------------------------------------------

typedef Comparator<T> = int Function(T a, T b);

int numberComparator(num a, num b) => a.compareTo(b);

Comparator<T> compareBy<T, C>(C Function(T item) selector, Comparator<C> cmp) =>
    (T a, T b) => cmp(selector(a), selector(b));

Comparator<T> reverseOrder<T>(Comparator<T> cmp) => (T a, T b) => -cmp(a, b);

bool equalsList<T>(List<T>? one, List<T>? other,
    [bool Function(T a, T b)? itemEquals]) {
  if (identical(one, other)) return true;
  if (one == null || other == null) return false;
  if (one.length != other.length) return false;
  final bool Function(T, T) eq = itemEquals ?? ((T a, T b) => a == b);
  for (int i = 0; i < one.length; i++) {
    if (!eq(one[i], other[i])) return false;
  }
  return true;
}

void forEachAdjacent<T>(List<T> arr, void Function(T? a, T? b) f) {
  for (int i = 0; i <= arr.length; i++) {
    f(i == 0 ? null : arr[i - 1], i == arr.length ? null : arr[i]);
  }
}

void forEachWithNeighbors<T>(
    List<T> arr, void Function(T? before, T element, T? after) f) {
  for (int i = 0; i < arr.length; i++) {
    f(i == 0 ? null : arr[i - 1], arr[i],
        i + 1 == arr.length ? null : arr[i + 1]);
  }
}

List<List<T>> groupAdjacentBy<T>(List<T> items, bool Function(T a, T b) same) {
  final List<List<T>> result = <List<T>>[];
  if (items.isEmpty) return result;
  List<T> group = <T>[items[0]];
  for (int i = 1; i < items.length; i++) {
    if (same(items[i - 1], items[i])) {
      group.add(items[i]);
    } else {
      result.add(group);
      group = <T>[items[i]];
    }
  }
  result.add(group);
  return result;
}

void pushMany<T>(List<T> arr, Iterable<T> items) => arr.addAll(items);

// ---------------------------------------------------------------------------
// arraysFind.ts
// ---------------------------------------------------------------------------

int findLastIdxMonotonous<T>(List<T> array, bool Function(T item) predicate,
    [int startIdx = 0, int? endIdxEx]) {
  int i = startIdx;
  int j = endIdxEx ?? array.length;
  while (i < j) {
    final int k = (i + j) >> 1;
    if (predicate(array[k])) {
      i = k + 1;
    } else {
      j = k;
    }
  }
  return i - 1;
}

int findFirstIdxMonotonousOrArrLen<T>(
    List<T> array, bool Function(T item) predicate,
    [int startIdx = 0, int? endIdxEx]) {
  int i = startIdx;
  int j = endIdxEx ?? array.length;
  while (i < j) {
    final int k = (i + j) >> 1;
    if (predicate(array[k])) {
      j = k;
    } else {
      i = k + 1;
    }
  }
  return i;
}

T? findLastMonotonous<T>(List<T> array, bool Function(T item) predicate) {
  final int idx = findLastIdxMonotonous(array, predicate);
  return idx == -1 ? null : array[idx];
}

T? findFirstMonotonous<T>(List<T> array, bool Function(T item) predicate) {
  final int idx = findFirstIdxMonotonousOrArrLen(array, predicate);
  return idx == array.length ? null : array[idx];
}

/// 缓存上一次结果的单调查找（对应 VSCode `MonotonousArray`）。
class MonotonousArray<T> {
  MonotonousArray(this._array);

  final List<T> _array;
  int _findLastMonotonousLastIdx = 0;

  T? findLastMonotonous(bool Function(T item) predicate) {
    final int idx =
        findLastIdxMonotonous(_array, predicate, _findLastMonotonousLastIdx);
    _findLastMonotonousLastIdx = idx + 1;
    return idx == -1 ? null : _array[idx];
  }
}

// ---------------------------------------------------------------------------
// assert.ts（只保留不吞错的版本）
// ---------------------------------------------------------------------------

void assertFn(bool Function() condition) {
  if (!condition()) {
    throw BugIndicatingError('Assertion Failed');
  }
}

bool checkAdjacentItems<T>(List<T> items, bool Function(T a, T b) predicate) {
  int i = 0;
  while (i < items.length - 1) {
    if (!predicate(items[i], items[i + 1])) return false;
    i++;
  }
  return true;
}

// ---------------------------------------------------------------------------
// utils.ts 的 Array2D
// ---------------------------------------------------------------------------

class Array2D<T> {
  Array2D(this.width, this.height)
      : _array = List<T?>.filled(width * height, null);

  final int width;
  final int height;
  final List<T?> _array;

  T get(int x, int y) => _array[x + y * width] as T;

  void set(int x, int y, T value) {
    _array[x + y * width] = value;
  }
}

// ---------------------------------------------------------------------------
// map.ts 的 SetMap
// ---------------------------------------------------------------------------

class SetMap<K, V> {
  final Map<K, Set<V>> _map = <K, Set<V>>{};

  void add(K key, V value) {
    (_map[key] ??= <V>{}).add(value);
  }

  void delete(K key, V value) {
    final Set<V>? values = _map[key];
    if (values == null) return;
    values.remove(value);
    if (values.isEmpty) _map.remove(key);
  }

  void forEach(K key, void Function(V value) fn) {
    _map[key]?.forEach(fn);
  }

  Set<V> get(K key) => _map[key] ?? <V>{};
}
