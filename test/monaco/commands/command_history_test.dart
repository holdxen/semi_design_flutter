// Command palette MRU history, MON-F-45.
//
// Derived from `CommandsHistory` in
// `src/vs/platform/quickinput/browser/commandsQuickAccess.ts`: bounded LRU
// cache (default 50), monotonic counter, remove/clear, and the serialized
// profile cache `{usesLRU, entries:[{key,value}]}` + counter.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_history.dart';

class _FakeStorage implements CommandsHistoryStorage {
  final Map<String, Object?> values = <String, Object?>{};
  int stringWrites = 0;
  int numberWrites = 0;

  @override
  String? readString(String key) {
    final Object? value = values[key];
    return value is String ? value : null;
  }

  @override
  void writeString(String key, String value) {
    stringWrites++;
    values[key] = value;
  }

  @override
  int? readNumber(String key) {
    final Object? value = values[key];
    return value is int ? value : null;
  }

  @override
  void writeNumber(String key, int value) {
    numberWrites++;
    values[key] = value;
  }
}

void main() {
  test('defaults to upstream history length 50', () {
    final CommandsHistory history = CommandsHistory();
    expect(CommandsHistory.defaultCommandsHistoryLength, 50);
    expect(history.length, 50);
    for (int i = 0; i < 60; i++) {
      history.push('command.$i');
    }
    expect(history.size, 50);
    expect(history.peek('command.0'), isNull);
    expect(history.peek('command.9'), isNull);
    expect(history.peek('command.10'), isNotNull);
    expect(history.peek('command.59'), isNotNull);
  });

  test('push/peek/remove behave like the upstream LRU cache', () {
    final CommandsHistory history = CommandsHistory(length: 3);
    history.push('a');
    history.push('b');
    // A repeated push moves the command to the front (new counter value).
    history.push('a');
    expect(history.recentIds, <String>['a', 'b']);
    expect(history.peek('a')! > history.peek('b')!, isTrue);
    history.push('c');
    history.push('d');
    // `a` was the least recently used entry after `d` pushed `b` out.
    expect(history.size, 3);
    expect(history.peek('b'), isNull);
    expect(history.recentIds.first, 'd');

    history.remove('d');
    expect(history.peek('d'), isNull);
    expect(history.recentIds, <String>['c', 'a']);

    history.clear();
    expect(history.size, 0);
    expect(history.recentIds, isEmpty);
  });

  test('save/load round-trips the serialized cache and counter', () {
    final _FakeStorage storage = _FakeStorage();
    final CommandsHistory history = CommandsHistory(storage: storage);
    history.push('undo');
    history.push('redo');
    history.save();
    expect(history.hasChanges, isFalse);

    final String serialized = storage.readString(CommandsHistory.prefKeyCache)!;
    expect(serialized, contains('"usesLRU":true'));
    expect(serialized, contains('"key":"undo"'));
    expect(serialized, contains('"key":"redo"'));

    // A second history loaded from the same storage sees the same MRU order
    // and continues counting above the persisted counter.
    final CommandsHistory restored = CommandsHistory(storage: storage);
    expect(restored.recentIds, <String>['redo', 'undo']);
    restored.push('paste');
    expect(restored.recentIds, <String>['paste', 'redo', 'undo']);
    expect(restored.peek('paste')! > restored.peek('redo')!, isTrue);
  });

  test('save is a no-op without storage or changes', () {
    final CommandsHistory history = CommandsHistory();
    expect(history.hasChanges, isFalse);
    history.save(); // no storage, no changes: must not throw.
    history.push('a');
    expect(history.hasChanges, isTrue);
    history.save(); // no storage: still keeps the in-memory entry.
    expect(history.peek('a'), isNotNull);
  });

  test('legacy caches without usesLRU are ordered by counter', () {
    final CommandsHistory history = CommandsHistory(length: 3);
    history.fromJson(<String, Object?>{
      'entries': <Map<String, Object?>>[
        <String, Object?>{'key': 'newer', 'value': 9},
        <String, Object?>{'key': 'older', 'value': 2},
      ],
    });
    expect(history.recentIds, <String>['newer', 'older']);
    expect(history.peek('newer'), 9);
  });

  test('malformed serialized entries are skipped', () {
    final CommandsHistory history = CommandsHistory(length: 3);
    history.fromJson(<String, Object?>{
      'entries': <Object?>[
        <String, Object?>{'key': 'valid', 'value': 1},
        <String, Object?>{'key': 42, 'value': 2},
        'not-a-map',
      ],
    });
    expect(history.recentIds, <String>['valid']);
  });

  test('push batches in memory until shutdown, then reloads across instances', () {
    final _FakeStorage storage = _FakeStorage();
    final CommandsHistory history = CommandsHistory(storage: storage);
    expect(storage.stringWrites, 0);
    expect(storage.numberWrites, 0);

    // Upstream marks the cache dirty in `push` and only serializes on
    // shutdown; the port batches the cache in memory the same way.
    history.push('undo');
    expect(storage.stringWrites, 0);
    expect(storage.numberWrites, 0);
    expect(history.hasChanges, isTrue);
    expect(storage.readString(CommandsHistory.prefKeyCache), isNull);

    // `WillSaveStateReason.NONE` is not a shutdown: the batch stays in memory.
    history.onWillSaveState(CommandsHistorySaveStateReason.none);
    expect(storage.stringWrites, 0);
    expect(storage.numberWrites, 0);
    expect(history.hasChanges, isTrue);

    // `WillSaveStateReason.SHUTDOWN` flushes cache + next counter once.
    history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
    expect(storage.stringWrites, 1);
    expect(storage.numberWrites, 1);
    expect(
      storage.readString(CommandsHistory.prefKeyCache),
      contains('"key":"undo"'),
    );
    expect(storage.readNumber(CommandsHistory.prefKeyCounter), 2);
    expect(history.hasChanges, isFalse);

    // A repeated shutdown with no new mutation writes nothing.
    history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
    expect(storage.stringWrites, 1);
    expect(storage.numberWrites, 1);

    // A new instance created from the same storage loads the persisted MRU
    // state and continues the counter. Its own push is batched too: a reload
    // before the next shutdown still sees the persisted state only.
    final CommandsHistory restored = CommandsHistory(storage: storage);
    expect(restored.recentIds, <String>['undo']);
    expect(restored.peek('undo'), history.peek('undo'));
    restored.push('redo');
    expect(storage.stringWrites, 1);
    expect(restored.recentIds, <String>['redo', 'undo']);
    expect(CommandsHistory(storage: storage).recentIds, <String>['undo']);
    restored.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
    expect(storage.stringWrites, 2);
    expect(storage.numberWrites, 2);

    final CommandsHistory third = CommandsHistory(storage: storage);
    expect(third.recentIds, <String>['redo', 'undo']);
    expect(third.peek('redo')! > third.peek('undo')!, isTrue);
  });

  test('multiple mutations coalesce into one shutdown write, save adds no duplicate', () {
    final _FakeStorage storage = _FakeStorage();
    final CommandsHistory history = CommandsHistory(storage: storage);
    history.push('a');
    history.push('b');
    history.push('c');
    expect(storage.stringWrites, 0);
    expect(storage.numberWrites, 0);

    history.remove('missing');
    expect(storage.stringWrites, 0);
    history.remove('a');
    // A limit change is batched as well (`updateConfiguration` only sets
    // `hasChanges = true`); the counter is unaffected by the trim.
    history.length = 2;
    expect(storage.stringWrites, 0);
    expect(storage.numberWrites, 0);
    expect(history.hasChanges, isTrue);
    expect(history.recentIds, <String>['c', 'b']);

    // The explicit `save()` is the low-level upstream `saveState`: it writes
    // the whole pending batch once.
    history.save();
    expect(storage.stringWrites, 1);
    expect(storage.numberWrites, 1);
    expect(storage.readNumber(CommandsHistory.prefKeyCounter), 4);
    expect(history.hasChanges, isFalse);
    final CommandsHistory afterSave = CommandsHistory(storage: storage);
    expect(afterSave.recentIds, <String>['c', 'b']);

    // Loading is clean; an explicit save right after a flush is a no-op.
    afterSave.save();
    expect(storage.stringWrites, 1);
    expect(storage.numberWrites, 1);

    // `remove` and `clear` only mark dirty; the shutdown flush persists the
    // cleared cache and reset counter.
    afterSave.remove('b');
    expect(storage.stringWrites, 1);
    afterSave.clear();
    expect(storage.stringWrites, 1);
    expect(storage.numberWrites, 1);
    expect(afterSave.hasChanges, isTrue);
    afterSave.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
    expect(storage.stringWrites, 2);
    expect(storage.numberWrites, 2);
    expect(
      storage.readString(CommandsHistory.prefKeyCache),
      contains('"entries":[]'),
    );
    // Clearing resets the counter to upstream's `1` (next push uses 1, then
    // the shutdown flush persists 2 as the next value).
    expect(storage.readNumber(CommandsHistory.prefKeyCounter), 1);
    final CommandsHistory afterClear = CommandsHistory(storage: storage);
    expect(afterClear.size, 0);
    afterClear.push('new');
    expect(afterClear.peek('new'), 1);
    expect(afterClear.hasChanges, isTrue);
    expect(storage.stringWrites, 2);
    afterClear.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
    expect(storage.readNumber(CommandsHistory.prefKeyCounter), 2);
    expect(storage.stringWrites, 3);
  });

  test(
    'shutdown on a clean history writes nothing; a new batch flushes again',
    () {
      final _FakeStorage storage = _FakeStorage();
      final CommandsHistory history = CommandsHistory(storage: storage);
      history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      expect(storage.stringWrites, 0);
      expect(storage.numberWrites, 0);

      history.push('undo');
      history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      expect(storage.stringWrites, 1);
      expect(storage.numberWrites, 1);

      // Loading the flushed state is clean: no shutdown write unless something
      // changes again.
      history.load();
      expect(history.hasChanges, isFalse);
      history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      expect(storage.stringWrites, 1);

      // A pending batch is not flushed by the non-shutdown reason.
      history.push('redo');
      history.onWillSaveState(CommandsHistorySaveStateReason.none);
      expect(storage.stringWrites, 1);
      expect(history.hasChanges, isTrue);
      history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      expect(storage.stringWrites, 2);
      expect(history.hasChanges, isFalse);
    },
  );

  test(
    'corrupt JSON storage is tolerated and overwritten by the next shutdown',
    () {
      final _FakeStorage storage = _FakeStorage();
      storage.values[CommandsHistory.prefKeyCache] = '{not json';
      storage.values[CommandsHistory.prefKeyCounter] = 5;

      final CommandsHistory history = CommandsHistory(storage: storage);
      expect(history.size, 0);
      expect(history.hasChanges, isFalse);
      expect(storage.stringWrites, 0);

      // The saved counter is still used; the first push writes a clean cache
      // on shutdown that a later instance can load.
      history.push('undo');
      expect(history.peek('undo'), 5);
      expect(storage.stringWrites, 0);
      history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      expect(storage.stringWrites, 1);
      final CommandsHistory restored = CommandsHistory(storage: storage);
      expect(restored.recentIds, <String>['undo']);
      expect(restored.peek('undo'), 5);
    },
  );

  test('valid JSON with a corrupt shape loads empty and recovers', () {
    for (final String corrupt in <String>[
      '[]',
      '"text"',
      'null',
      '{"usesLRU":true,"entries":"oops"}',
      '{"entries":[{"key":42,"value":2},{"key":"bad","value":"x"}]}',
    ]) {
      final _FakeStorage storage = _FakeStorage();
      storage.values[CommandsHistory.prefKeyCache] = corrupt;
      final CommandsHistory history = CommandsHistory(storage: storage);
      expect(history.size, 0, reason: corrupt);
      expect(history.hasChanges, isFalse, reason: corrupt);
      history.push('recovered');
      expect(storage.stringWrites, 0, reason: corrupt);
      history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      expect(CommandsHistory(storage: storage).recentIds, <String>[
        'recovered',
      ], reason: corrupt);
    }
  });

  test('a stale stored counter is clamped above restored entries', () {
    final _FakeStorage storage = _FakeStorage();
    storage.values[CommandsHistory.prefKeyCache] =
        '{"usesLRU":true,"entries":[{"key":"undo","value":10}]}';
    // Counter smaller than an existing entry (corrupt/partial storage).
    storage.values[CommandsHistory.prefKeyCounter] = 4;

    final CommandsHistory history = CommandsHistory(storage: storage);
    expect(history.peek('undo'), 10);
    history.push('paste');
    // The new push is still the most recent entry.
    expect(history.peek('paste')! > history.peek('undo')!, isTrue);
    expect(history.recentIds, <String>['paste', 'undo']);
    history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
    expect(CommandsHistory(storage: storage).recentIds, <String>[
      'paste',
      'undo',
    ]);
  });

  // `workbench.commandPalette.history` (`workbench/browser/workbench.
  // contribution.ts`: number, default 50, minimum 0) is read by
  // `CommandsHistory.getConfiguredCommandHistoryLength` and assigned as the
  // `LRUCache` limit by `updateConfiguration`. The port supplies the workbench
  // value through `MonacoEditorOptions.extraOptions`; the reader returns null
  // when no numeric key is present so an injected history keeps its length.
  test('configuredLength reads the workbench key and clamps like the schema', () {
    expect(CommandsHistory.configuredLength(const <String, Object?>{}), isNull);
    expect(
      CommandsHistory.configuredLength(<String, Object?>{
        'workbench.commandPalette.history': 7,
      }),
      7,
    );
    // The short port alias is accepted too.
    expect(
      CommandsHistory.configuredLength(<String, Object?>{
        'commandPalette.history': 3,
      }),
      3,
    );
    expect(
      CommandsHistory.configuredLength(<String, Object?>{
        'workbench.commandPalette.history': 0,
      }),
      0,
    );
    // `minimum: 0`: negative values disable history instead of producing a
    // negative LRU capacity.
    expect(
      CommandsHistory.configuredLength(<String, Object?>{
        'workbench.commandPalette.history': -3,
      }),
      0,
    );
    // Upstream stores the number as the LRU limit: the cache trims when
    // `size > limit` down to `Math.round(limit)`, so a fractional limit keeps
    // `round(limit)` entries. The port rounds to the same effective capacity.
    expect(
      CommandsHistory.configuredLength(<String, Object?>{
        'workbench.commandPalette.history': 2.4,
      }),
      2,
    );
    expect(
      CommandsHistory.configuredLength(<String, Object?>{
        'workbench.commandPalette.history': 2.6,
      }),
      3,
    );
    // Non-numeric values are ignored (upstream falls back to the default 50
    // via `typeof === 'number'`); a non-numeric short key falls through to the
    // full upstream key.
    expect(
      CommandsHistory.configuredLength(<String, Object?>{
        'workbench.commandPalette.history': '5',
      }),
      isNull,
    );
    expect(
      CommandsHistory.configuredLength(<String, Object?>{
        'workbench.commandPalette.history': true,
      }),
      isNull,
    );
    expect(
      CommandsHistory.configuredLength(<String, Object?>{
        'commandPalette.history': 'bad',
        'workbench.commandPalette.history': 4,
      }),
      4,
    );
  });

  test('a history length below 0 is clamped to 0; 0 disables history', () {
    final CommandsHistory negative = CommandsHistory(length: -4);
    expect(negative.length, 0);
    negative.push('a');
    expect(negative.size, 0);
    expect(negative.peek('a'), isNull);
    negative.length = -1;
    expect(negative.length, 0);

    // Limit 0 mirrors `LRUCache(0)`: the push still advances the counter and
    // marks the state dirty, but the entry is trimmed right away; the shutdown
    // flush persists the counter with an empty cache.
    final _FakeStorage storage = _FakeStorage();
    final CommandsHistory history = CommandsHistory(
      length: 0,
      storage: storage,
    );
    history.push('a');
    history.push('b');
    expect(history.size, 0);
    expect(history.peek('a'), isNull);
    expect(storage.stringWrites, 0);
    expect(storage.numberWrites, 0);
    history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
    expect(storage.readNumber(CommandsHistory.prefKeyCounter), 3);
    expect(
      storage.readString(CommandsHistory.prefKeyCache),
      contains('"entries":[]'),
    );
    expect(CommandsHistory(storage: storage).size, 0);
  });

  test(
    'setting length trims the LRU entries, batches the trim, and keeps the counter',
    () {
      final _FakeStorage storage = _FakeStorage();
      final CommandsHistory history = CommandsHistory(storage: storage);
      history.push('a');
      history.push('b');
      history.push('c');
      expect(history.recentIds, <String>['c', 'b', 'a']);
      // Nothing persists yet: push only batches the cache in memory.
      expect(storage.stringWrites, 0);
      expect(storage.numberWrites, 0);

      // `updateConfiguration`: `cache.limit = configured` trims the least
      // recently used entries and marks the state dirty. Like push/remove/clear
      // the trim is batched; storage is written on the shutdown flush.
      history.length = 2;
      expect(history.size, 2);
      expect(history.recentIds, <String>['c', 'b']);
      expect(history.peek('a'), isNull);
      expect(storage.stringWrites, 0);
      expect(history.hasChanges, isTrue);
      history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      expect(storage.stringWrites, 1);
      expect(storage.numberWrites, 1);
      final String serialized = storage.readString(
        CommandsHistory.prefKeyCache,
      )!;
      expect(serialized, contains('"key":"c"'));
      expect(serialized, contains('"key":"b"'));
      expect(serialized, isNot(contains('"key":"a"')));
      // Trimming does not reset the counter (only `clearHistory` does).
      expect(storage.readNumber(CommandsHistory.prefKeyCounter), 4);

      // Reloading sees the trimmed persisted cache.
      final CommandsHistory reloaded = CommandsHistory(storage: storage);
      expect(reloaded.recentIds, <String>['c', 'b']);
      reloaded.push('d');
      expect(reloaded.peek('d'), 4);
      expect(storage.stringWrites, 1);
      reloaded.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      expect(storage.stringWrites, 2);
      expect(storage.readNumber(CommandsHistory.prefKeyCounter), 5);

      // Growing the limit evicts nothing but still marks/saves when it differs
      // (upstream `cache.limit !== configured` -> `hasChanges = true`).
      reloaded.length = 10;
      expect(reloaded.hasChanges, isTrue);
      expect(storage.stringWrites, 2);
      reloaded.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      expect(storage.stringWrites, 3);
      expect(reloaded.recentIds, <String>['d', 'c', 'b']);
      // Setting the same length again is a no-op (no extra write).
      expect(reloaded.hasChanges, isFalse);
      reloaded.length = 10;
      expect(reloaded.hasChanges, isFalse);
      reloaded.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      expect(storage.stringWrites, 3);

      // Shrinking to 0 drops every entry but keeps the next counter value.
      reloaded.length = 0;
      expect(reloaded.size, 0);
      expect(reloaded.recentIds, isEmpty);
      // With a 0 limit a push is trimmed immediately, like `LRUCache(0)`; the
      // counter still advances and is persisted by the next shutdown flush.
      reloaded.push('e');
      expect(reloaded.size, 0);
      expect(reloaded.peek('e'), isNull);
      expect(storage.stringWrites, 3);
      reloaded.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      expect(storage.readNumber(CommandsHistory.prefKeyCounter), 6);
      expect(storage.stringWrites, 4);
      // Raising the limit again keeps the same counter for the next push.
      reloaded.length = 2;
      reloaded.push('f');
      expect(reloaded.peek('f'), 6);
      reloaded.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      final CommandsHistory afterShrink = CommandsHistory(storage: storage);
      expect(afterShrink.recentIds, <String>['f']);
      expect(afterShrink.peek('f'), 6);
    },
  );

  test('a configured length trims entries loaded from storage', () {
    final _FakeStorage storage = _FakeStorage();
    storage.values[CommandsHistory.prefKeyCache] =
        '{"usesLRU":true,"entries":['
        '{"key":"newest","value":3},'
        '{"key":"middle","value":2},'
        '{"key":"oldest","value":1}]}';
    storage.values[CommandsHistory.prefKeyCounter] = 4;

    final CommandsHistory history = CommandsHistory(
      length: 2,
      storage: storage,
    );
    expect(history.size, 2);
    expect(history.recentIds, <String>['newest', 'middle']);
    expect(history.peek('oldest'), isNull);
    // Loading itself does not mark the cache dirty; the first mutation
    // persists the trimmed state.
    expect(history.hasChanges, isFalse);
    expect(storage.stringWrites, 0);
    history.push('pushed');
    expect(history.peek('pushed'), 4);
    expect(history.recentIds, <String>['pushed', 'newest']);
    expect(storage.stringWrites, 0);
    history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
    expect(CommandsHistory(storage: storage).recentIds, <String>[
      'pushed',
      'newest',
    ]);
  });
}
