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
//  * `workbench.commandPalette.history` (`workbench/browser/workbench.
//    contribution.ts`: number, default 50, minimum 0) is the LRU capacity:
//    `CommandsHistory.getConfiguredCommandHistoryLength` reads it, and
//    `updateConfiguration` assigns `cache.limit = configured` (the `Cache`
//    limit setter trims the least recently used entries) and marks
//    `hasChanges = true` when it differs. Only `clearHistory` resets the
//    counter; trimming never does. The port resolves the setting from
//    `MonacoEditorOptions.extraOptions` via [CommandsHistory.configuredLength],
//    and applies it through the [CommandsHistory.length] setter.
//
// Shutdown-only batching (`registerListeners`): upstream mirrors this state in
// a static cache, loads it on construction and only writes it on
// `storageService.onWillSaveState` with `WillSaveStateReason.SHUTDOWN`
// ("Commands history is very dynamic and so we limit impact on storage to only
// save on shutdown"). `push`, `remove`, `clearHistory` and a changed LRU limit
// only mutate the in-memory cache and set `hasChanges = true`; nothing is
// written before shutdown. The port mirrors that contract:
//  * [CommandsHistory.push], [CommandsHistory.remove], [CommandsHistory.clear]
//    and the [CommandsHistory.length] setter only update the in-memory state
//    and mark the history dirty (`hasChanges = true`); they never touch
//    [CommandsHistory.storage];
//  * [CommandsHistory.onWillSaveState] is upstream's `onWillSaveState`
//    listener: only [CommandsHistorySaveStateReason.shutdown] flushes the
//    batched cache + counter through storage, while
//    [CommandsHistorySaveStateReason.none] (any non-shutdown reason) is a
//    no-op and keeps the batch in memory;
//  * [CommandsHistory.save] is the low-level upstream `saveState` the shutdown
//    path calls; it stays idempotent through `hasChanges` and remains
//    available for a host that flushes explicitly at a lifecycle boundary.
// The Flutter widget cannot observe a workbench shutdown event, so its dispose
// is the port's shutdown point and calls [CommandsHistory.save]. The
// constructor still loads state on creation; without storage the history lives
// in memory, exactly like upstream's LRU cache before the first state save.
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

/// Upstream `WillSaveStateReason` (`platform/storage/common/storage.ts`), the
/// reason carried by `IStorageService.onWillSaveState`.
///
/// [none] requests a save without a shutdown hint; [shutdown] is the only
/// reason for which upstream `CommandsHistory.registerListeners` calls
/// `saveState()` ("Commands history is very dynamic and so we limit impact on
/// storage to only save on shutdown").
enum CommandsHistorySaveStateReason { none, shutdown }

/// Recently used command ids with LRU eviction and serialization.
class CommandsHistory {
  CommandsHistory({int length = defaultCommandsHistoryLength, this.storage})
    : _length = _clampLength(length) {
    _load();
  }

  /// Upstream `CommandsHistory.DEFAULT_COMMANDS_HISTORY_LENGTH`.
  static const int defaultCommandsHistoryLength = 50;

  /// Upstream `PREF_KEY_CACHE` / `PREF_KEY_COUNTER`.
  static const String prefKeyCache = 'commandPalette.mru.cache';
  static const String prefKeyCounter = 'commandPalette.mru.counter';

  /// Upstream `workbench.commandPalette.history` setting key
  /// (`workbench/browser/workbench.contribution.ts`: type number, default 50,
  /// minimum 0).
  static const String historyConfigKey = 'workbench.commandPalette.history';

  /// Short port alias accepted alongside [historyConfigKey], mirroring the
  /// `experimental.suggestCommands` / full upstream key pair the quick command
  /// option seam already accepts.
  static const String shortHistoryConfigKey = 'commandPalette.history';

  /// Resolves `CommandsHistory.getConfiguredCommandHistoryLength`
  /// (`platform/quickinput/browser/commandsQuickAccess.ts`) from the workbench
  /// configuration values carried in `MonacoEditorOptions.extraOptions`.
  ///
  /// Upstream reads `workbench.commandPalette.history` and returns it when it
  /// is a number, otherwise the default 50. The port has no configuration
  /// service, so the host supplies the key through `extraOptions`; the short
  /// `commandPalette.history` alias is also accepted. Returns null when no
  /// numeric key is configured, so the caller can keep an injected history's
  /// own length.
  ///
  /// A fractional value behaves like upstream's `LRUCache` limit: the cache
  /// only trims while `size > limit`, down to `Math.round(limit)`, so the
  /// effective capacity is `limit.round()`; the port rounds to that same
  /// capacity. Negative values violate the setting's `minimum: 0` (upstream
  /// trusts the configuration service, and any negative limit evicts every
  /// entry), so the port clamps them to 0, matching the schema minimum.
  static int? configuredLength(Map<String, Object?> extraOptions) {
    for (final String key in const <String>[
      shortHistoryConfigKey,
      historyConfigKey,
    ]) {
      final Object? value = extraOptions[key];
      if (value is num) {
        if (value is double && !value.isFinite) continue;
        return _clampLength(value.round());
      }
    }
    return null;
  }

  static int _clampLength(int value) => value < 0 ? 0 : value;

  int _length;

  /// Maximum number of remembered commands (upstream `workbench.commandPalette.
  /// history`); changing it evicts the least recently used entries.
  ///
  /// Mirrors upstream `updateConfiguration`'s `cache.limit = configured` +
  /// `hasChanges = true` (the `Cache.limit` setter calls `checkTrim`). The
  /// counter is unaffected (only [clear] resets it to 1). Like [push]/[remove]/
  /// [clear] the setter only marks the history dirty; the trimmed cache is
  /// written on the next shutdown ([onWillSaveState]) or explicit [save].
  /// Values below 0 are clamped to the setting's schema minimum 0; 0 disables
  /// command history.
  int get length => _length;

  set length(int value) {
    final int next = _clampLength(value);
    if (next == _length) return;
    _length = next;
    _evictLeastRecentlyUsed();
    _hasChanges = true;
  }

  /// Applies the configured capacity without marking the cache dirty.
  ///
  /// Mirrors upstream's construction/load path: `CommandsHistory.load` builds
  /// `new LRUCache(configuredCommandsHistoryLength)` before inserting the
  /// serialized entries, so entries over capacity are trimmed in memory while
  /// `hasChanges` stays false (the first shutdown flush / explicit save
  /// persists the trimmed cache). The port constructs/loads an injected
  /// history at its default capacity and then applies
  /// `workbench.commandPalette.history`; this method
  /// gives that initial configuration the same non-dirtying semantics. Live
  /// configuration changes use the [length] setter instead (upstream
  /// `updateConfiguration` marks `hasChanges` when `cache.limit` changes).
  void configureLength(int value) {
    _length = _clampLength(value);
    _evictLeastRecentlyUsed();
  }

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
  /// Upstream sets the cache entry and marks the held state dirty; the batch is
  /// only written on shutdown ([onWillSaveState]) or an explicit [save].
  void push(String commandId) {
    _cache[commandId] = _counter++;
    _hasChanges = true;
    _evictLeastRecentlyUsed();
  }

  /// Removes [commandId] (upstream's "Remove from Recently Used" button).
  ///
  /// Marks the history dirty when the entry existed; like [push], the write is
  /// deferred to the shutdown flush ([onWillSaveState]) or an explicit [save].
  void remove(String commandId) {
    if (_cache.remove(commandId) == null) return;
    _hasChanges = true;
  }

  /// Forgets every command, keeping the counter behaviour of upstream
  /// `CommandsHistory.clearHistory` (counter reset to 1).
  ///
  /// Upstream's static `clearHistory` only replaces the cache and sets
  /// `hasChanges = true`; the empty cache and reset counter are persisted by
  /// the next shutdown flush.
  void clear() {
    _cache.clear();
    _counter = 1;
    _hasChanges = true;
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
    // push is always the most recent entry. `clear` resets the counter to 1
    // and the next shutdown flush persists `1`, so a cleared history reloads
    // with the same next counter as before the reload.
    _counter = counter ?? (maxCounter + 1);
    if (_counter <= maxCounter) _counter = maxCounter + 1;
    if (_counter < 1) _counter = 1;
    _hasChanges = false;
  }

  /// Persists the batched cache and counter through [storage], if any.
  ///
  /// Mirrors upstream `saveState`, including the `hasChanges` guard. In
  /// upstream this is private and only reached from the `onWillSaveState`
  /// shutdown handler; the port keeps it public as the low-level flush the
  /// widget's dispose performs (its shutdown point) and as an explicit host
  /// flush. Because [save] clears [hasChanges], repeated calls after a flush
  /// do not write again.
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

  /// Upstream `registerListeners`' `storageService.onWillSaveState` handler.
  ///
  /// Only [CommandsHistorySaveStateReason.shutdown] flushes the batched cache
  /// and counter; `WillSaveStateReason.NONE` (or any other non-shutdown
  /// reason) leaves the dirty batch in memory. A shutdown call on a clean
  /// history — or a repeated shutdown after a flush — writes nothing (the
  /// [hasChanges] guard in [save]).
  void onWillSaveState(CommandsHistorySaveStateReason reason) {
    if (reason != CommandsHistorySaveStateReason.shutdown) return;
    save();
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
