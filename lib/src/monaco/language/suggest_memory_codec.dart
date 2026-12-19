// JSON codec for the port's accepted-suggestion memory, mirroring the shape
// upstream `SuggestMemoryService` persists (`suggestMemory.ts:301-310`:
// `JSON.stringify(this._strategy)` under `${SuggestMemoryService._storagePrefix}/${mode}`).
//
// Upstream serialises a *strategy* (a scores map). The port keeps the memory
// as `language/label -> (touch, kind, insertText)` records, so the stored JSON
// is that map's serialisation — the *observable* behaviour (memory survives a
// restart, `shareSuggestSelections` picks the scope) is what the codec
// preserves, not the byte-identical strategy shape.
import 'dart:convert' show jsonEncode;

import 'package:semi_design_flutter/src/monaco/language/completion.dart';

/// One accepted-suggestion record: how recently it was accepted, its kind and
/// the text it inserts (upstream's `scores` entry shape, flattened).
({int touch, CompletionItemKind kind, String insertText}) decodeSuggestMemoryEntry(
  Map<String, dynamic> map,
) {
  final int kindIndex = (map['kind'] as num?)?.toInt() ?? 0;
  return (
    touch: (map['touch'] as num?)?.toInt() ?? 0,
    kind: CompletionItemKind.values[
        kindIndex.clamp(0, CompletionItemKind.values.length - 1)],
    insertText: (map['insertText'] as String?) ?? '',
  );
}

/// Encodes [entries] as the JSON the host stores for one
/// `editor.suggestSelection` mode.
String encodeSuggestMemory(
  Map<String, ({int touch, CompletionItemKind kind, String insertText})> entries,
) {
  return jsonEncode(<Map<String, Object?>>[
    for (final MapEntry<String, ({int touch, CompletionItemKind kind, String insertText})> entry in entries.entries)
      <String, Object?>{
        'key': entry.key,
        'touch': entry.value.touch,
        'kind': entry.value.kind.index,
        'insertText': entry.value.insertText,
      },
  ]);
}
