// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/browser/suggestMemory.ts
// (310 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased storage/configuration/model interfaces are called via
// `dynamic`; TS module-load singleton registration becomes
// [registerSuggestMemoryService].
// ---------------------------------------------------------------------------

import '../../../../base/common/async.dart' show RunOnceScheduler;
import '../../../../base/common/lifecycle.dart' show DisposableStore;
import '../../../../base/common/map.dart' show LRUCache;
import '../../../../base/common/ternary_search_tree.dart'
    show TernarySearchTree;
import '../../../../platform/instantiation/common/extensions.dart'
    show InstantiationType, registerSingleton;
import '../../../../platform/instantiation/common/instantiation.dart'
    show createDecorator;
import '../../../../platform/storage/common/storage.dart'
    show
        StorageScope,
        StorageTarget,
        WillSaveStateReason;
import '../../../common/languages.dart' show CompletionItemKinds;
import './suggest.dart' show CompletionItem;

/// 1:1: `type MemMode = 'first' | 'recentlyUsed' | 'recentlyUsedByPrefix'`.
typedef MemMode = String;

/// 1:1: `interface MemItem`.
class MemItem {
  MemItem({required this.type, required this.insertText, required this.touch});

  Object type;
  String insertText;
  int touch;
}

/// 1:1: `abstract class Memory`.
abstract class Memory {
  Memory(this.name);

  final MemMode name;

  /// 1:1: `select(model, pos, items)`.
  int select(dynamic model, dynamic pos, List<CompletionItem> items) {
    if (items.isEmpty) {
      return 0;
    }
    final int topScore = items[0].score[0];
    for (int i = 0; i < items.length; i++) {
      final CompletionItem item = items[i];
      if (item.score[0] != topScore) {
        // Stop when leaving the group of top matches.
        break;
      }
      if (item.completion.preselect as bool? ?? false) {
        // Stop when seeing an auto-select-item.
        return i;
      }
    }
    return 0;
  }

  void memorize(dynamic model, dynamic pos, CompletionItem item);
  Object? toJSON();
  void fromJSON(List<dynamic> data);
}

/// 1:1: `class NoMemory extends Memory`.
class NoMemory extends Memory {
  NoMemory() : super('first');

  @override
  void memorize(dynamic model, dynamic pos, CompletionItem item) {
    // no-op
  }

  @override
  Object? toJSON() => null;

  @override
  void fromJSON(List<dynamic> data) {
    //
  }
}

/// 1:1: `class LRUMemory extends Memory`.
class LRUMemory extends Memory {
  LRUMemory() : super('recentlyUsed');

  final LRUCache<String, MemItem> _cache = LRUCache<String, MemItem>(300, 0.66);
  int _seq = 0;

  @override
  void memorize(dynamic model, dynamic pos, CompletionItem item) {
    final String key = '${model.getLanguageId()}/${item.textLabel}';
    _cache.set(key, MemItem(
          type: item.completion.kind as Object,
          insertText: item.completion.insertText as String,
          touch: _seq++,
        ));
  }

  @override
  int select(dynamic model, dynamic pos, List<CompletionItem> items) {
    if (items.isEmpty) {
      return 0;
    }

    final String line = model.getLineContent(pos.lineNumber) as String;
    // 1:1: JS `String.prototype.substr(start, length)` — a negative start
    // counts back from the end of the string rather than clamping to zero.
    int start = (pos.column as int) - 10;
    if (start < 0) start = line.length + start;
    if (start < 0) start = 0;
    final int length = (pos.column as int) - 1;
    int end = start + length;
    if (end > line.length) end = line.length;
    if (end < start) end = start;
    final String lineSuffix = line.substring(start, end);
    if (RegExp(r'\s$').hasMatch(lineSuffix)) {
      return super.select(model, pos, items);
    }

    final int topScore = items[0].score[0];
    int indexPreselect = -1;
    int indexRecency = -1;
    int seq = -1;
    for (int i = 0; i < items.length; i++) {
      if (items[i].score[0] != topScore) {
        // Consider only top items.
        break;
      }
      final String key = '${model.getLanguageId()}/${items[i].textLabel}';
      final MemItem? item = _cache.peek(key);
      if (item != null &&
          item.touch > seq &&
          item.type == items[i].completion.kind &&
          item.insertText == items[i].completion.insertText) {
        seq = item.touch;
        indexRecency = i;
      }
      if (items[i].completion.preselect as bool? ?? false) {
        if (indexPreselect == -1) {
          return indexPreselect = i;
        }
      }
    }
    if (indexRecency != -1) {
      return indexRecency;
    } else if (indexPreselect != -1) {
      return indexPreselect;
    } else {
      return 0;
    }
  }

  @override
  Object toJSON() => _cache.toJSON();

  @override
  void fromJSON(List<dynamic> data) {
    _cache.clear();
    int seq = 0;
    for (final dynamic raw in data) {
      final String key = raw[0] as String;
      final Map<String, Object?> value = (raw[1] as Map<String, Object?>);
      final Object type = value['type'] as Object;
      final MemItem item = MemItem(
        type: type is String ? CompletionItemKinds.fromString(type) : type,
        insertText: value['insertText'] as String,
        touch: seq,
      );
      _cache.set(key, item);
    }
    _seq = _cache.size;
  }
}

/// 1:1: `class PrefixMemory extends Memory`.
class PrefixMemory extends Memory {
  PrefixMemory() : super('recentlyUsedByPrefix');

  final TernarySearchTree<String, MemItem> _trie =
      TernarySearchTree.forStrings<MemItem>();
  int _seq = 0;

  @override
  void memorize(dynamic model, dynamic pos, CompletionItem item) {
    final String word = (model.getWordUntilPosition(pos) as dynamic).word as String;
    final String key = '${model.getLanguageId()}/$word';
    _trie.set(key, MemItem(
          type: item.completion.kind as Object,
          insertText: item.completion.insertText as String,
          touch: _seq++,
        ));
  }

  @override
  int select(dynamic model, dynamic pos, List<CompletionItem> items) {
    final String word = (model.getWordUntilPosition(pos) as dynamic).word as String;
    if (word.isEmpty) {
      return super.select(model, pos, items);
    }
    final String key = '${model.getLanguageId()}/$word';
    MemItem? item = _trie.get(key);
    item ??= _trie.findSubstr(key);
    if (item != null) {
      for (int i = 0; i < items.length; i++) {
        final Object kind = items[i].completion.kind as Object;
        final Object? insertText = items[i].completion.insertText;
        if (kind == item.type && insertText == item.insertText) {
          return i;
        }
      }
    }
    return super.select(model, pos, items);
  }

  @override
  Object toJSON() {
    final List<List<Object?>> entries = <List<Object?>>[];
    _trie.forEach((MemItem value, String key) {
      entries.add(<Object?>[key, value]);
    });
    entries.sort((List<Object?> a, List<Object?> b) =>
        -((a[1] as MemItem).touch - (b[1] as MemItem).touch));
    for (int i = 0; i < entries.length; i++) {
      (entries[i][1] as MemItem).touch = i;
    }
    return entries.sublist(0, entries.length > 200 ? 200 : entries.length);
  }

  @override
  void fromJSON(List<dynamic> data) {
    _trie.clear();
    if (data.isNotEmpty) {
      _seq = ((data[0][1] as Map<String, Object?>)['touch'] as int) + 1;
      for (final dynamic raw in data) {
        final Map<String, Object?> value = (raw[1] as Map<String, Object?>);
        final Object type = value['type'] as Object;
        _trie.set(raw[0] as String, MemItem(
              type: type is String ? CompletionItemKinds.fromString(type) : type,
              insertText: value['insertText'] as String,
              touch: value['touch'] as int,
            ));
      }
    }
  }
}

/// 1:1: `class SuggestMemoryService implements ISuggestMemoryService`.
class SuggestMemoryService {
  SuggestMemoryService(this._storageService, this._configService) {
    _persistSoon = RunOnceScheduler(() => _saveState(), 500);
    _disposables.add(_storageService.onWillSaveState((dynamic e) {
      if (e.reason == WillSaveStateReason.SHUTDOWN) {
        _saveState();
      }
    }));
  }

  static final Map<MemMode, Memory Function()> _strategyCtors =
      <MemMode, Memory Function()>{
    'recentlyUsedByPrefix': () => PrefixMemory(),
    'recentlyUsed': () => LRUMemory(),
    'first': () => NoMemory(),
  };

  /// 1:1: `static readonly _storagePrefix`.
  static const String _storagePrefix = 'suggest/memories';

  final dynamic _storageService;
  final dynamic _configService;
  late final RunOnceScheduler _persistSoon;
  final DisposableStore _disposables = DisposableStore();
  Memory? _strategy;

  void dispose() {
    _disposables.dispose();
    _persistSoon.dispose();
  }

  /// 1:1: `memorize(model, pos, item)`.
  void memorize(dynamic model, dynamic pos, CompletionItem item) {
    _withStrategy(model, pos).memorize(model, pos, item);
    _persistSoon.schedule();
  }

  /// 1:1: `select(model, pos, items)`.
  int select(dynamic model, dynamic pos, List<CompletionItem> items) =>
      _withStrategy(model, pos).select(model, pos, items);

  /// 1:1: `_withStrategy(model, pos)`.
  Memory _withStrategy(dynamic model, dynamic pos) {
    final MemMode mode = _configService.getValue('editor.suggestSelection',
            <String, Object?>{
          'overrideIdentifier':
              model.getLanguageIdAtPosition(pos.lineNumber, pos.column),
          'resource': model.uri,
        }) as MemMode;

    if (_strategy?.name != mode) {
      _saveState();
      final Memory Function() ctor =
          _strategyCtors[mode] ?? (() => NoMemory());
      _strategy = ctor();

      try {
        final bool share = _configService.getValue(
              'editor.suggest.shareSuggestSelections',
            ) as bool;
        final int scope = share ? StorageScope.PROFILE : StorageScope.WORKSPACE;
        final Object? raw = _storageService
            .get('$_storagePrefix/$mode', scope);
        if (raw != null) {
          _strategy!.fromJSON(_decode(raw) as List<dynamic>);
        }
      } catch (e) {
        // Things can go wrong with JSON.
      }
    }

    return _strategy!;
  }

  /// JSON decode helper for the erased storage service.
  static Object? _decode(Object? raw) => raw;

  /// 1:1: `_saveState()`.
  void _saveState() {
    if (_strategy != null) {
      final bool share = _configService.getValue(
            'editor.suggest.shareSuggestSelections',
          ) as bool;
      final int scope = share ? StorageScope.PROFILE : StorageScope.WORKSPACE;
      final Object raw = _strategy!.toJSON() as Object;
      _storageService.store('$_storagePrefix/${_strategy!.name}', raw, scope,
          StorageTarget.MACHINE);
    }
  }
}

/// 1:1: `export const ISuggestMemoryService = createDecorator(...)`.
final ISuggestMemoryService = createDecorator('ISuggestMemories');

/// 1:1: module-load singleton registration.
void registerSuggestMemoryService() {
  registerSingleton(
      ISuggestMemoryService, SuggestMemoryService, InstantiationType.Delayed);
}
