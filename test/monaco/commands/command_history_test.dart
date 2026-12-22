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

  test('push persists immediately and reloads across instances', () {
    final _FakeStorage storage = _FakeStorage();
    final CommandsHistory history = CommandsHistory(storage: storage);
    expect(storage.stringWrites, 0);
    expect(storage.numberWrites, 0);

    // Upstream marks the cache dirty in `push` and only serializes on
    // shutdown; the port writes through storage at the mutation instead.
    history.push('undo');
    expect(storage.stringWrites, 1);
    expect(storage.numberWrites, 1);
    expect(
      storage.readString(CommandsHistory.prefKeyCache),
      contains('"key":"undo"'),
    );
    expect(storage.readNumber(CommandsHistory.prefKeyCounter), 2);
    expect(history.hasChanges, isFalse);

    // A new instance created from the same storage loads the persisted MRU
    // state and continues the counter.
    final CommandsHistory restored = CommandsHistory(storage: storage);
    expect(restored.recentIds, <String>['undo']);
    expect(restored.peek('undo'), history.peek('undo'));
    restored.push('redo');
    expect(storage.stringWrites, 2);
    expect(restored.recentIds, <String>['redo', 'undo']);

    final CommandsHistory third = CommandsHistory(storage: storage);
    expect(third.recentIds, <String>['redo', 'undo']);
    expect(third.peek('redo')! > third.peek('undo')!, isTrue);
  });

  test('remove/clear persist immediately; save adds no duplicate writes', () {
    final _FakeStorage storage = _FakeStorage();
    final CommandsHistory history = CommandsHistory(storage: storage);
    history.push('a');
    history.push('b');
    expect(storage.stringWrites, 2);
    expect(storage.numberWrites, 2);

    history.remove('missing');
    expect(storage.stringWrites, 2);
    history.remove('a');
    expect(storage.stringWrites, 3);
    expect(storage.numberWrites, 3);
    final CommandsHistory afterRemove = CommandsHistory(storage: storage);
    expect(afterRemove.recentIds, <String>['b']);

    // The explicit save (what the widget does on dispose/swap) is a no-op
    // after the mutation already persisted.
    afterRemove.save();
    expect(storage.stringWrites, 3);
    expect(storage.numberWrites, 3);

    afterRemove.remove('b');
    expect(storage.stringWrites, 4);
    expect(storage.numberWrites, 4);
    afterRemove.clear();
    expect(storage.stringWrites, 5);
    expect(storage.numberWrites, 5);
    expect(
      storage.readString(CommandsHistory.prefKeyCache),
      contains('"entries":[]'),
    );
    // Clearing resets the counter to upstream's `1` (next push uses 1, then
    // persists 2 as the next value).
    expect(storage.readNumber(CommandsHistory.prefKeyCounter), 1);
    final CommandsHistory afterClear = CommandsHistory(storage: storage);
    expect(afterClear.size, 0);
    afterClear.push('new');
    expect(afterClear.peek('new'), 1);
    expect(storage.readNumber(CommandsHistory.prefKeyCounter), 2);
  });

  test(
    'corrupt JSON storage is tolerated and overwritten by the next push',
    () {
      final _FakeStorage storage = _FakeStorage();
      storage.values[CommandsHistory.prefKeyCache] = '{not json';
      storage.values[CommandsHistory.prefKeyCounter] = 5;

      final CommandsHistory history = CommandsHistory(storage: storage);
      expect(history.size, 0);
      expect(history.hasChanges, isFalse);
      expect(storage.stringWrites, 0);

      // The saved counter is still used; the first push writes a clean cache
      // that a later instance can load.
      history.push('undo');
      expect(history.peek('undo'), 5);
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
    expect(CommandsHistory(storage: storage).recentIds, <String>[
      'paste',
      'undo',
    ]);
  });
}
