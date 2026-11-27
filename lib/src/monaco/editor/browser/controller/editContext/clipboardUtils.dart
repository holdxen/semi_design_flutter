// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/controller/editContext/clipboardUtils.ts
// Translated 1:1 from TypeScript. Structure, members and semantics preserved.
//
// Carriers:
//   - `ClipboardStoredMetadata` / `ClipboardDataToCopy` are interfaces ->
//     concrete carriers.
//   - `IReadableClipboardData` / `IWritableClipboardData` are interfaces.
//   - DOM `DataTransfer` / `File` -> narrow abstract carriers so the
//     readable/writable factories can be replayed without a browser.
// ---------------------------------------------------------------------------

import 'dart:convert' show jsonDecode, jsonEncode;

import '../../../../base/common/dataTransfer.dart' show VSDataTransfer;
import '../../../../base/common/mime.dart' show Mimes;
import '../../dataTransfer.dart' show toExternalVSDataTransfer;

/// 1:1: `ClipboardStoredMetadata`.
class ClipboardStoredMetadata {
  ClipboardStoredMetadata({
    required this.version,
    required this.id,
    required this.isFromEmptySelection,
    required this.isBlock,
    required this.multicursorText,
    required this.mode,
  });

  final int version;
  final String? id;
  final bool? isFromEmptySelection;
  final bool? isBlock;
  final List<String>? multicursorText;
  final String? mode;

  Map<String, Object?> toJson() => <String, Object?>{
        'version': version,
        'id': id,
        'isFromEmptySelection': isFromEmptySelection,
        'isBlock': isBlock,
        'multicursorText': multicursorText,
        'mode': mode,
      };

  static ClipboardStoredMetadata? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final int? version = raw['version'] is num
        ? (raw['version'] as num).toInt()
        : null;
    if (version != 1) return null;
    return ClipboardStoredMetadata(
      version: version!,
      id: raw['id'] as String?,
      isFromEmptySelection: raw['isFromEmptySelection'] as bool?,
      isBlock: raw['isBlock'] as bool?,
      multicursorText: (raw['multicursorText'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList(),
      mode: raw['mode'] as String?,
    );
  }
}

/// 1:1: `InMemoryClipboardMetadata` (internal).
class _InMemoryClipboardMetadata {
  _InMemoryClipboardMetadata(this.lastCopiedValue, this.data);
  final String lastCopiedValue;
  final ClipboardStoredMetadata data;
}

/// 1:1: `InMemoryClipboardMetadataManager`.
class InMemoryClipboardMetadataManager {
  static final InMemoryClipboardMetadataManager INSTANCE =
      InMemoryClipboardMetadataManager();

  _InMemoryClipboardMetadata? _lastState;

  void set(String lastCopiedValue, ClipboardStoredMetadata data) {
    _lastState = _InMemoryClipboardMetadata(lastCopiedValue, data);
  }

  ClipboardStoredMetadata? get(String pastedText) {
    if (_lastState != null && _lastState!.lastCopiedValue == pastedText) {
      return _lastState!.data;
    }
    _lastState = null;
    return null;
  }
}

/// 1:1: `CopyOptions`.
class CopyOptions {
  static bool forceCopyWithSyntaxHighlighting = false;
  static bool electronBugWorkaroundCopyEventHasFired = false;
}

/// 1:1: `IReadableClipboardData`.
abstract class IReadableClipboardData {
  List<String> get types;
  List<Object> get files;
  String getData(String type);
}

/// 1:1: `IWritableClipboardData`.
abstract class IWritableClipboardData {
  void setData(String type, String value);
}

/// 1:1: minimal `File` carrier (name + optional path).
abstract class IClipboardFile {
  String get name;
  String? get path;
}

/// 1:1: minimal `DataTransfer` carrier.
abstract class IClipboardDataTransfer {
  List<String> get types;
  List<Object> get files;
  String getData(String type);
  void setData(String type, String value);
}

/// 1:1: `ClipboardEventUtils.getTextData` — returns `[text, metadata]`.
List<Object?> getClipboardTextData(
  IClipboardDataTransfer clipboardData,
  String? Function(Object file) getFilePath,
) {
  final String text = clipboardData.getData(Mimes.text);
  ClipboardStoredMetadata? metadata;
  final String rawmetadata = clipboardData.getData('vscode-editor-data');
  if (rawmetadata.isNotEmpty) {
    try {
      metadata = ClipboardStoredMetadata.fromJson(jsonDecode(rawmetadata));
    } catch (_) {
      // no problem!
    }
  }
  if (text.isEmpty && metadata == null && clipboardData.files.isNotEmpty) {
    final List<Object> files = clipboardData.files.toList();
    return <Object?>[
      files.map((file) => getFilePath(file) ?? (file as IClipboardFile).name).join('\n'),
      null,
    ];
  }
  return <Object?>[text, metadata];
}

/// 1:1: `ClipboardEventUtils.setTextData`.
void setClipboardTextData(
  IWritableClipboardData clipboardData,
  String text,
  String? html,
  ClipboardStoredMetadata metadata,
) {
  clipboardData.setData(Mimes.text, text);
  if (html is String) {
    clipboardData.setData('text/html', html);
  }
  clipboardData.setData('vscode-editor-data', jsonEncode(metadata.toJson()));
}

/// 1:1: `createReadableClipboardData`.
IReadableClipboardData createReadableClipboardData(
  IClipboardDataTransfer? dataTransfer,
) =>
    _ReadableClipboardData(dataTransfer);

class _ReadableClipboardData implements IReadableClipboardData {
  _ReadableClipboardData(this._dataTransfer);
  final IClipboardDataTransfer? _dataTransfer;

  @override
  List<String> get types => _dataTransfer?.types.toList() ?? <String>[];

  @override
  List<Object> get files => _dataTransfer?.files.toList() ?? <Object>[];

  @override
  String getData(String type) => _dataTransfer?.getData(type) ?? '';
}

/// 1:1: `createWritableClipboardData`.
IWritableClipboardData createWritableClipboardData(
  IClipboardDataTransfer? dataTransfer,
) =>
    _WritableClipboardData(dataTransfer);

class _WritableClipboardData implements IWritableClipboardData {
  _WritableClipboardData(this._dataTransfer);
  final IClipboardDataTransfer? _dataTransfer;

  @override
  void setData(String type, String value) => _dataTransfer?.setData(type, value);
}

/// 1:1: `interface IClipboardPasteEvent`
class IClipboardPasteEvent {
  IClipboardPasteEvent({
    required this.clipboardData,
    required this.metadata,
    required this.text,
    required this.browserEvent,
    required this.toExternalVSDataTransfer,
    required this.setHandled,
  });

  final IReadableClipboardData clipboardData;
  final ClipboardStoredMetadata? metadata;
  final String text;
  final Object? browserEvent;
  final VSDataTransfer? Function() toExternalVSDataTransfer;
  final void Function() setHandled;

}

/// Minimal browser-event surface used by [createClipboardPasteEvent].
abstract class IClipboardBrowserEvent {
  Object? get clipboardData;
  void preventDefault();
  void stopImmediatePropagation();
}

/// 1:1: `export function createClipboardPasteEvent`
IClipboardPasteEvent createClipboardPasteEvent(
  IClipboardBrowserEvent e, [
  String? Function(Object file)? getFilePath,
]) {
  bool handled = false;
  final IClipboardDataTransfer? data = e.clipboardData as IClipboardDataTransfer?;
  final List<Object?> textAndMetadata = data != null
      ? getClipboardTextData(
          data, getFilePath ?? ((Object file) => null))
      : <Object?>[
          '',
          null,
        ];
  String text = textAndMetadata[0] as String;
  ClipboardStoredMetadata? metadata =
      textAndMetadata[1] as ClipboardStoredMetadata?;
  metadata = metadata ?? InMemoryClipboardMetadataManager.INSTANCE.get(text);
  final IClipboardPasteEvent result = IClipboardPasteEvent(
    clipboardData: createReadableClipboardData(data),
    metadata: metadata,
    text: text,
    browserEvent: e,
    toExternalVSDataTransfer: () => data == null
        ? null
        : toExternalVSDataTransfer(data as dynamic),
    setHandled: () {
      handled = true;
      e.preventDefault();
      e.stopImmediatePropagation();
    },
  );
  // Mirror the source's `get isHandled()` which closes over `handled`.
  return _DelegatePasteEvent(result, () => handled);
}

/// Delegating wrapper so [IClipboardPasteEvent.isHandled] reflects the closure
/// variable updated by `setHandled` (Dart fields cannot be getter-only here).
class _DelegatePasteEvent implements IClipboardPasteEvent {
  _DelegatePasteEvent(this._inner, this._isHandled);

  final IClipboardPasteEvent _inner;
  final bool Function() _isHandled;

  @override
  IReadableClipboardData get clipboardData => _inner.clipboardData;
  @override
  ClipboardStoredMetadata? get metadata => _inner.metadata;
  @override
  String get text => _inner.text;
  @override
  Object? get browserEvent => _inner.browserEvent;
  @override
  VSDataTransfer? Function() get toExternalVSDataTransfer =>
      _inner.toExternalVSDataTransfer;
  @override
  void Function() get setHandled => _inner.setHandled;
  @override
  bool get isHandled => _isHandled();
}
