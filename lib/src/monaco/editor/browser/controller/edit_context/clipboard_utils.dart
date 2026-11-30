// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/controller/edit_context/clipboardUtils.ts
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

import '../../../../base/common/data_transfer.dart' show VSDataTransfer;
import '../../../../base/common/mime.dart' show Mimes;
import '../../../../base/common/platform.dart' show isWindows;
import '../../../../base/common/uuid.dart' show generateUuid;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../data_transfer.dart' show toExternalVSDataTransfer;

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
    required bool Function() isHandled,
  }) : _isHandled = isHandled;

  final IReadableClipboardData clipboardData;
  final ClipboardStoredMetadata? metadata;
  final String text;
  final Object? browserEvent;
  final VSDataTransfer? Function() toExternalVSDataTransfer;
  final void Function() setHandled;
  final bool Function() _isHandled;

  /// Source's `get isHandled()` closes over `handled`.
  bool get isHandled => _isHandled();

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
    isHandled: () => handled,
  );
  return result;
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

/// 1:1: `interface ClipboardDataToCopy`
class ClipboardDataToCopy {
  ClipboardDataToCopy({
    required this.isFromEmptySelection,
    required this.isBlock,
    required this.sourceRanges,
    required this.multicursorText,
    required this.text,
    required this.html,
    required this.mode,
  });

  final bool isFromEmptySelection;
  final bool isBlock;
  final List<Object?> sourceRanges;
  final List<String>? multicursorText;
  final String text;
  final String? html;
  final String? mode;
}

/// 1:1: `interface IClipboardCopyEvent`
abstract class IClipboardCopyEvent {
  bool get isCut;
  IWritableClipboardData get clipboardData;
  ClipboardDataToCopy get dataToCopy;
  void ensureClipboardGetsEditorData();
  void setHandled();
  bool get isHandled;
}

/// 1:1: `storeMetadataInMemory` (module-private in source).
void storeMetadataInMemory(
    String textToCopy, ClipboardStoredMetadata metadata, bool isFirefox) {
  InMemoryClipboardMetadataManager.INSTANCE.set(
    // Firefox pastes "LINE\n" for written "LINE\r\n".
    isFirefox ? textToCopy.replaceAll('\r\n', '\n') : textToCopy,
    metadata,
  );
}

/// 1:1: `generateDataToCopy` (module-private in source).
({ClipboardDataToCopy dataToCopy, ClipboardStoredMetadata metadata})
    generateDataToCopy(Object viewModel) {
  final dynamic vm = viewModel;
  final bool emptySelectionClipboard =
      vm.getEditorOption(EditorOption.emptySelectionClipboard) as bool;
  final bool copyWithSyntaxHighlighting =
      vm.getEditorOption(EditorOption.copyWithSyntaxHighlighting) as bool;
  final List<Object?> selections = (vm.getCursorStates() as List)
      .map((dynamic s) => s.modelState.selection as Object?)
      .toList();
  final bool isBlock = (vm.getCursorColumnSelectData() as dynamic).isReal as bool;
  final Map<dynamic, dynamic> plain = (vm.getPlainTextToCopy(
          selections, emptySelectionClipboard, isWindows) as Map)
      .cast<dynamic, dynamic>();
  final List<dynamic> sourceRanges = (plain['sourceRanges'] as List?) ?? <dynamic>[];
  final Object? sourceText = plain['sourceText'];
  final String newLineCharacter = (vm.model as dynamic).getEOL() as String;
  final bool isFromEmptySelection = emptySelectionClipboard &&
      selections.length == 1 &&
      (selections[0] as dynamic).isEmpty() as bool;
  final List<String>? multicursorText =
      sourceText is List ? sourceText.cast<String>() : null;
  final String text = sourceText is List
      ? (sourceText as List).join(newLineCharacter)
      : (sourceText as String?) ?? '';

  String? html;
  String? mode;
  if (CopyOptions.forceCopyWithSyntaxHighlighting ||
      (copyWithSyntaxHighlighting && text.length < 65536)) {
    final Object? richText = vm.getRichTextToCopy(
        selections, emptySelectionClipboard) as Object?;
    if (richText != null) {
      html = (richText as dynamic).html as String?;
      mode = (richText as dynamic).mode as String?;
    }
  }

  final ClipboardDataToCopy dataToCopy = ClipboardDataToCopy(
    isFromEmptySelection: isFromEmptySelection,
    isBlock: isBlock,
    sourceRanges: sourceRanges.cast<Object?>(),
    multicursorText: multicursorText,
    text: text,
    html: html,
    mode: mode,
  );
  final ClipboardStoredMetadata metadata = ClipboardStoredMetadata(
    version: 1,
    id: generateUuid(),
    isFromEmptySelection: dataToCopy.isFromEmptySelection,
    isBlock: dataToCopy.isBlock,
    multicursorText: dataToCopy.multicursorText,
    mode: dataToCopy.mode,
  );
  return (dataToCopy: dataToCopy, metadata: metadata);
}

/// 1:1: `export function createClipboardCopyEvent`
IClipboardCopyEvent createClipboardCopyEvent(
  Object e,
  bool isCut,
  Object context,
  Object logService,
  bool isFirefox,
) {
  final Object viewModel = (context as dynamic).viewModel as Object;
  final ({ClipboardDataToCopy dataToCopy, ClipboardStoredMetadata metadata}) gen =
      generateDataToCopy(viewModel);
  final ClipboardDataToCopy dataToCopy = gen.dataToCopy;
  final ClipboardStoredMetadata metadata = gen.metadata;
  bool handled = false;
  final _ClipboardCopyEvent result = _ClipboardCopyEvent(
    isCut: isCut,
    clipboardData: _WritableFromEvent(e),
    dataToCopy: dataToCopy,
    ensureClipboardGetsEditorData: () {
      (e as dynamic).preventDefault();
      final Object? dt = (e as dynamic).clipboardData;
      if (dt != null) {
        setClipboardTextData(dt as IWritableClipboardData, dataToCopy.text,
            dataToCopy.html, metadata);
      }
      storeMetadataInMemory(dataToCopy.text, metadata, isFirefox);
      (logService as dynamic).trace(
          'ensureClipboardGetsEditorSelection with id : ',
          metadata.id,
          ' with text.length: ',
          dataToCopy.text.length);
    },
    setHandled: () {
      handled = true;
      (e as dynamic).preventDefault();
      (e as dynamic).stopImmediatePropagation();
    },
    isHandled: () => handled,
  );
  return result;
}

class _WritableFromEvent implements IWritableClipboardData {
  _WritableFromEvent(this._event);
  final Object _event;

  @override
  void setData(String type, String value) {
    final Object? dt = (_event as dynamic).clipboardData;
    if (dt != null) (dt as dynamic).setData(type, value);
  }
}

class _ClipboardCopyEvent implements IClipboardCopyEvent {
  _ClipboardCopyEvent({
    required this.isCut,
    required this.clipboardData,
    required this.dataToCopy,
    required void Function() ensureClipboardGetsEditorData,
    required void Function() setHandled,
    required bool Function() isHandled,
  })  : _isHandled = isHandled,
        _ensureClipboardGetsEditorData = ensureClipboardGetsEditorData,
        _setHandled = setHandled;

  @override
  final bool isCut;
  @override
  final IWritableClipboardData clipboardData;
  @override
  final ClipboardDataToCopy dataToCopy;
  final void Function() _ensureClipboardGetsEditorData;
  final void Function() _setHandled;
  final bool Function() _isHandled;

  @override
  void ensureClipboardGetsEditorData() => _ensureClipboardGetsEditorData();

  @override
  void setHandled() => _setHandled();

  @override
  bool get isHandled => _isHandled();
}
