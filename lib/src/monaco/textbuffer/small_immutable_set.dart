// Port of VSCode `bfbf12b35b9`
// `src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/smallImmutableSet.ts`
// (`SmallImmutableSet`, `IDenseKeyProvider`, `identityKeyProvider`,
// `DenseKeyProvider`) — 1:1 member-for-member.
//
// Dart differences (all documented, none behavioural):
//  * JS bitwise operators coerce to 32-bit signed integers; Dart integers are
//    64-bit, so every packed word is masked with [_wordMask] after being built.
//    Values are therefore non-negative and `&`/`|`/`!= 0` see the same bits as
//    the JS implementation (which only relies on "some bit is set").
//  * The upstream static cache is typed `SmallImmutableSet<any>`; Dart generics
//    are reified, so the cache holds `SmallImmutableSet<Never>` instances (the
//    class stores no `T` payload at all — only dense keys — so every cached
//    instance is type-agnostic) and `Never` upcasts to every `SmallImmutableSet<T>`.
//  * `reverseLookup` uses a null-returning loop instead of `[...items].find(...)`.
/// `(1 << 32) - 1`: the 32-bit word width of the upstream JS bit fields.
const int _wordMask = 0xFFFFFFFF;

final List<int> _emptyArr = <int>[];

/// 1:1: `interface IDenseKeyProvider<T> { getKey(value: T): number }`.
abstract class IDenseKeyProvider<T> {
  int getKey(T value);
}

/// 1:1: `export const identityKeyProvider: IDenseKeyProvider<number>`.
const _IdentityKeyProvider identityKeyProvider = _IdentityKeyProvider();

class _IdentityKeyProvider implements IDenseKeyProvider<int> {
  const _IdentityKeyProvider();

  @override
  int getKey(int value) => value;
}

/// The cached payload of one packed bit set (see [SmallImmutableSet._create]).
class _CacheEntry {
  const _CacheEntry(this.items, this.additionalItems);

  final int items;
  final List<int> additionalItems;
}

/// 1:1: `class SmallImmutableSet<T>` — an immutable bitset that works best for
/// a small number of elements (fewer than 32).
class SmallImmutableSet<T> {
  /// 1:1: `private static cache = new Array<SmallImmutableSet<any>>(129)`.
  ///
  /// We create a cache of 128 = 2^7 elements to cover all sets with up to 7
  /// (dense) elements.
  ///
  /// Deviation: upstream caches the *instances* in a `SmallImmutableSet<any>`
  /// array, which is safe because TypeScript generics are erased. Dart reifies
  /// them, so a cached `SmallImmutableSet<Never>` cannot run `add`/`has` for a
  /// `SmallImmutableSet<String>` call site (the `T` parameter check fails at
  /// runtime). The port therefore caches the payload — the packed words, which
  /// are what the cache exists to avoid recomputing — and allocates the typed
  /// view. Instance identity is not observable through the public API (`equals`
  /// compares words, `merge` returns `this`/`other` based on the words), so the
  /// only loss is the allocation the upstream cache avoided.
  static final List<_CacheEntry?> _cache = List<_CacheEntry?>.filled(129, null);

  static SmallImmutableSet<T> _create<T>(
    int items,
    List<int> additionalItems,
  ) {
    if (items <= 128 && additionalItems.isEmpty) {
      _CacheEntry? cached = _cache[items];
      if (cached == null) {
        cached = _CacheEntry(items, additionalItems);
        _cache[items] = cached;
      }
      return SmallImmutableSet<T>._(cached.items, cached.additionalItems);
    }

    return SmallImmutableSet<T>._(items, additionalItems);
  }

  /// 1:1: `SmallImmutableSet.getEmpty<T>()`.
  static SmallImmutableSet<T> getEmpty<T>() => _create<T>(0, _emptyArr);

  SmallImmutableSet._(this._items, this._additionalItems);

  final int _items;
  final List<int> _additionalItems;

  /// 1:1: `add(value, keyProvider)`.
  SmallImmutableSet<T> add(T value, IDenseKeyProvider<T> keyProvider) {
    final int key = keyProvider.getKey(value);
    int idx = key >> 5; // divided by 32
    if (idx == 0) {
      // fast path
      final int newItem = ((1 << key) | _items) & _wordMask;
      if (newItem == _items) {
        return this;
      }
      return SmallImmutableSet._create(newItem, _additionalItems);
    }
    idx--;

    final List<int> newItems = _additionalItems.toList();
    // JS array assignment auto-extends the array; Dart lists do not, so grow to
    // `idx + 1` explicitly (this is the same class of fix as the
    // `ConstantTimePrefixSumComputer` list growth in the CORE-21 batch).
    while (newItems.length <= idx) {
      newItems.add(0);
    }
    newItems[idx] = (newItems[idx] | (1 << (key & 31))) & _wordMask;

    return SmallImmutableSet._create(_items, newItems);
  }

  /// 1:1: `has(value, keyProvider)`.
  bool has(T value, IDenseKeyProvider<T> keyProvider) {
    final int key = keyProvider.getKey(value);
    int idx = key >> 5; // divided by 32
    if (idx == 0) {
      // fast path
      return (_items & (1 << key)) != 0;
    }
    idx--;

    final int word = idx < _additionalItems.length ? _additionalItems[idx] : 0;
    return (word & (1 << (key & 31))) != 0;
  }

  /// 1:1: `merge(other)`.
  SmallImmutableSet<T> merge(SmallImmutableSet<T> other) {
    final int merged = (_items | other._items) & _wordMask;

    if (identical(_additionalItems, _emptyArr) &&
        identical(other._additionalItems, _emptyArr)) {
      // fast path
      if (merged == _items) {
        return this;
      }
      if (merged == other._items) {
        return other;
      }
      return SmallImmutableSet._create(merged, _emptyArr);
    }

    // This can be optimized, but it's not a common case
    final List<int> newItems = <int>[];
    final int count = _additionalItems.length > other._additionalItems.length
        ? _additionalItems.length
        : other._additionalItems.length;
    for (int i = 0; i < count; i++) {
      final int item1 = i < _additionalItems.length ? _additionalItems[i] : 0;
      final int item2 = i < other._additionalItems.length
          ? other._additionalItems[i]
          : 0;
      newItems.add((item1 | item2) & _wordMask);
    }

    return SmallImmutableSet._create(merged, newItems);
  }

  /// 1:1: `intersects(other)`.
  bool intersects(SmallImmutableSet<T> other) {
    if ((_items & other._items) != 0) {
      return true;
    }

    final int count = _additionalItems.length < other._additionalItems.length
        ? _additionalItems.length
        : other._additionalItems.length;
    for (int i = 0; i < count; i++) {
      if ((_additionalItems[i] & other._additionalItems[i]) != 0) {
        return true;
      }
    }

    return false;
  }

  /// 1:1: `equals(other)`.
  bool equals(SmallImmutableSet<T> other) {
    if (_items != other._items) {
      return false;
    }

    if (_additionalItems.length != other._additionalItems.length) {
      return false;
    }

    for (int i = 0; i < _additionalItems.length; i++) {
      if (_additionalItems[i] != other._additionalItems[i]) {
        return false;
      }
    }

    return true;
  }
}

/// 1:1: `class DenseKeyProvider<T>` — assigns values a unique incrementing key.
class DenseKeyProvider<T> implements IDenseKeyProvider<T> {
  final Map<T, int> _items = <T, int>{};

  @override
  int getKey(T value) {
    int? existing = _items[value];
    if (existing == null) {
      existing = _items.length;
      _items[value] = existing;
    }
    return existing;
  }

  /// 1:1: `reverseLookup(value)`.
  T? reverseLookup(int value) {
    for (final MapEntry<T, int> entry in _items.entries) {
      if (entry.value == value) return entry.key;
    }
    return null;
  }

  /// 1:1: `reverseLookupSet(set)`.
  List<T> reverseLookupSet(SmallImmutableSet<T> set) {
    final List<T> result = <T>[];
    for (final T key in _items.keys) {
      if (set.has(key, this)) {
        result.add(key);
      }
    }
    return result;
  }

  /// 1:1: `keys()`.
  Iterable<T> keys() => _items.keys;
}
