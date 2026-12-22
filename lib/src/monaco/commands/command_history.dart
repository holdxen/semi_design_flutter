// Command palette MRU history (recently used commands).
//
// Port of `CommandsHistory` in
// `src/vs/platform/quickinput/browser/commandsQuickAccess.ts`:
//  * a bounded LRU cache of command ids keyed by a monotonically increasing
//    counter, default length 50 (upstream
//    `CommandsHistory.DEFAULT_COMMANDS_HISTORY_LENGTH`);
//  * `push`/`peek`/`remove`/`clear` and `peek` returning the counter so the
//    palette can sort "more recently used" first;
//  * the serialized cache shape `{usesLRU: true, entries: [{key, value}]}`
//    plus a persisted counter.
//
// Upstream mirrors this state in a static cache, loads it on construction and
// only writes it on `onWillSaveState` with `WillSaveStateReason.SHUTDOWN`
// (`registerListeners`: "Commands history is very dynamic and so we limit
// impact on storage to only save on shutdown"). The Flutter port cannot hook
// workbench shutdown, so [push], [remove] and [clear] persist through
// [CommandsHistory.storage] as the state changes (the caller-facing counterpart
// of that shutdown save) and the constructor loads state on creation; [save]
// stays available for explicit saves and is idempotent via [hasChanges].
// Without storage the history lives in memory, exactly like upstream's LRU
// cache before the first state save.
//
// Pure Dart: no Flutter dependency.

import 'dart:convert';

/// Persistence hooks for [CommandsHistory].
///
/// Mirrors the slice of upstream `IStorageService` the command history uses
/// (`get`/`store` for a profile-scoped string and number).
abstract interface class CommandsHistoryStorage {
  String? readString(String key);
  void writeString(String key, String value);
  int? readNumber(String key);
  void writeNumber(String key, int value);
}

/// In-memory [CommandsHistoryStorage] used when the host does not persist.
class InMemoryCommandsHistoryStorage implements CommandsHistoryStorage {
  final Map<String, Object?> _values = <String, Object?>{};

  @override
  String? readString(String key) {
    final Object? value = _values[key];
    return value is String ? value : null;
  }

  @override
  void writeString(String key, String value) => _values[key] = value;

  @override
  int? readNumber(String key) {
    final Object? value = _values[key];
    return value is int ? value : null;
  }

  @override
  void writeNumber(String key, int value) => _values[key] = value;
}

/// One serialized MRU entry.
class CommandsHistoryEntry {
  const CommandsHistoryEntry(this.key, this.value);

  final String key;
  final int value;
}

/// Recently used command ids with LRU eviction and serialization.
class CommandsHistory {
  CommandsHistory({this.length = defaultCommandsHistoryLength, this.storage}) {
    _load();
  }

  /// Upstream `CommandsHistory.DEFAULT_COMMANDS_HISTORY_LENGTH`.
  static const int defaultCommandsHistoryLength = 50;

  /// Upstream `PREF_KEY_CACHE` / `PREF_KEY_COUNTER`.
  static const String prefKeyCache = 'commandPalette.mru.cache';
  static const String prefKeyCounter = 'commandPalette.mru.counter';

  /// Maximum number of remembered commands (upstream `workbench.commandPalette.
  /// history`); changing it evicts the least recently used entries.
  int length;

  /// Storage used by [load]/[save]; null keeps the history in memory.
  final CommandsHistoryStorage? storage;

  final Map<String, int> _cache = <String, int>{};
  int _counter = 1;
  bool _hasChanges = false;

  /// Whether [save] would write anything (upstream `hasChanges`).
  bool get hasChanges => _hasChanges;

  /// Number of remembered commands.
  int get size => _cache.length;

  /// Counter value for [commandId], or null when it was never used.
  ///
  /// Larger values are more recent (upstream `peek`).
  int? peek(String commandId) => _cache[commandId];

  /// Marks [commandId] as the most recently used command.
  ///
  /// Upstream sets the cache entry and marks the held state dirty; the port
  /// additionally persists through [storage] right away because it has no
  /// shutdown hook (see the file header).
  void push(String commandId) {
    _cache[commandId] = _counter++;
    _hasChanges = true;
    _evictLeastRecentlyUsed();
    save();
  }

  /// Removes [commandId] (upstream's "Remove from Recently Used" button).
  void remove(String commandId) {
    if (_cache.remove(commandId) == null) return;
    _hasChanges = true;
    save();
  }

  /// Forgets every command, keeping the counter behaviour of upstream
  /// `CommandsHistory.clearHistory` (counter reset to 1).
  void clear() {
    _cache.clear();
    _counter = 1;
    _hasChanges = true;
    save();
  }

  /// Recently used ids, most recent first.
  List<String> get recentIds {
    final List<MapEntry<String, int>> entries = _cache.entries.toList();
    entries.sort((MapEntry<String, int> a, MapEntry<String, int> b) {
      final int byCounter = b.value.compareTo(a.value);
      if (byCounter != 0) return byCounter;
      return a.key.compareTo(b.key);
    });
    return <String>[
      for (final MapEntry<String, int> entry in entries) entry.key,
    ];
  }

  /// Serialized cache in upstream's `ISerializedCommandHistory` shape.
  Map<String, Object?> toJson() => <String, Object?>{
    'usesLRU': true,
    'entries': <Map<String, Object?>>[
      for (final MapEntry<String, int> entry in _cache.entries)
        <String, Object?>{'key': entry.key, 'value': entry.value},
    ],
  };

  /// Restores entries written by [toJson]; malformed entries are skipped.
  ///
  /// Ordering follows upstream's load path: `usesLRU` entries keep their
  /// stored order; legacy caches without `usesLRU` are sorted by counter.
  void fromJson(Map<String, Object?> json, {int? counter}) {
    _cache.clear();
    final Object? entries = json['entries'];
    final List<CommandsHistoryEntry> parsed = <CommandsHistoryEntry>[];
    if (entries is List) {
      for (final Object? raw in entries) {
        if (raw is! Map) continue;
        final Object? key = raw['key'];
        final Object? value = raw['value'];
        if (key is String && value is num) {
          parsed.add(CommandsHistoryEntry(key, value.toInt()));
        }
      }
    }
    if (json['usesLRU'] == true) {
      for (final CommandsHistoryEntry entry in parsed.reversed) {
        _cache[entry.key] = entry.value;
      }
    } else {
      parsed.sort(
        (CommandsHistoryEntry a, CommandsHistoryEntry b) =>
            a.value.compareTo(b.value),
      );
      for (final CommandsHistoryEntry entry in parsed) {
        _cache[entry.key] = entry.value;
      }
    }
    _evictLeastRecentlyUsed();
    final int maxCounter = _cache.values.fold<int>(
      0,
      (int max, int value) => value > max ? value : max,
    );
    // The stored counter is the next value to hand out (`counter++` after
    // every push), so it must stay above every restored entry. Upstream trusts
    // the stored number; the port also clamps corrupt/stale values so a new
    // push is always the most recent entry. `clear` persists `1`, so a cleared
    // history reloads with the same next counter as before the reload.
    _counter = counter ?? (maxCounter + 1);
    if (_counter <= maxCounter) _counter = maxCounter + 1;
    if (_counter < 1) _counter = 1;
    _hasChanges = false;
  }

  /// Persists the cache and counter through [storage], if any.
  ///
  /// Mirrors upstream `saveState`, including the `hasChanges` guard. It is
  /// called by [push]/[remove]/[clear] after each mutation; because [save]
  /// clears [hasChanges], an explicit call (or the widget's dispose) after a
  /// mutation that already persisted does not write again.
  void save() {
    final CommandsHistoryStorage? storage = this.storage;
    if (storage == null || !_hasChanges) return;
    final List<Map<String, Object?>> entries = <Map<String, Object?>>[];
    _cache.forEach((String key, int value) {
      entries.add(<String, Object?>{'key': key, 'value': value});
    });
    storage.writeString(prefKeyCache, _serializedCache(entries));
    storage.writeNumber(prefKeyCounter, _counter);
    _hasChanges = false;
  }

  /// Loads the cache and counter from [storage], if any.
  void load() {
    _load();
  }

  void _load() {
    final CommandsHistoryStorage? storage = this.storage;
    if (storage == null) return;
    final String? raw = storage.readString(prefKeyCache);
    if (raw != null) {
      final Map<String, Object?>? parsed = _parseJson(raw);
      if (parsed != null) {
        fromJson(parsed, counter: storage.readNumber(prefKeyCounter));
        return;
      }
    }
    final int? counter = storage.readNumber(prefKeyCounter);
    if (counter != null && counter > _counter) _counter = counter;
  }

  void _evictLeastRecentlyUsed() {
    while (_cache.length > length) {
      String? oldestKey;
      int oldestValue = 1 << 62;
      _cache.forEach((String key, int value) {
        if (value < oldestValue) {
          oldestValue = value;
          oldestKey = key;
        }
      });
      if (oldestKey == null) return;
      _cache.remove(oldestKey);
    }
  }

  static String _serializedCache(List<Map<String, Object?>> entries) {
    // Same JSON shape as upstream `ISerializedCommandHistory`.
    return jsonEncode(<String, Object?>{'usesLRU': true, 'entries': entries});
  }

  static Map<String, Object?>? _parseJson(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) return decoded;
      if (decoded is Map) return decoded.cast<String, Object?>();
    } on FormatException {
      return null;
    }
    return null;
  }
}
