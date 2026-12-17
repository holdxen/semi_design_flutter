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

  @override
  String? readString(String key) {
    final Object? value = values[key];
    return value is String ? value : null;
  }

  @override
  void writeString(String key, String value) => values[key] = value;

  @override
  int? readNumber(String key) {
    final Object? value = values[key];
    return value is int ? value : null;
  }

  @override
  void writeNumber(String key, int value) => values[key] = value;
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

    final String serialized = storage.readString(
      CommandsHistory.prefKeyCache,
    )!;
    expect(serialized, contains('"usesLRU":true'));
    expect(serialized, contains('"key":"undo"'));
    expect(serialized, contains('"key":"redo"'));

    // A second history loaded from the same storage sees the same MRU order
    // and continues counting above the persisted counter.
    final CommandsHistory restored = CommandsHistory(storage: storage);
    expect(restored.recentIds, <String>['redo', 'undo']);
    restored.push('paste');
    expect(restored.recentIds, <String>['paste', 'redo', 'undo']);
    expect(
      restored.peek('paste')! > restored.peek('redo')!,
      isTrue,
    );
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
}
