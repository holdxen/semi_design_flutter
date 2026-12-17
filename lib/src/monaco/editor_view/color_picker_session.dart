// Color picker editing session: the presentation/flush half of upstream
// `contrib/colorPicker/browser/`.
//
// Ported behavior:
//  * `colorPickerModel.ts` — `originalColor`/`color`, `colorPresentations`,
//    `presentationIndex`/`presentation`, `selectNextColorPresentation`,
//    `guessColorPresentation` and `flushColor` (the `onColorFlushed` event);
//  * `colorPickerParticipantUtils.ts` — `createColorHover` (ask the provider
//    that reported the color for presentations, then guess the presentation
//    from the original document text), `updateColorPresentations` (refresh the
//    labels when the color changes) and `updateEditorModel` (apply the selected
//    presentation's `textEdit`/`additionalTextEdits` over the tracked range);
//  * `hoverColorPickerParticipant.ts` — the hover picker edits the model live
//    on every flush (`onColorFlushed` → `updateEditorModel`); the standalone
//    picker only records the color on flush and edits once through
//    `insertColor` (`StandaloneColorPickerRenderedParts` /
//    `StandaloneColorPickerParticipant.updateEditorModel`).
//
// The UI surface in `color_picker.dart` closes "without editing" on Cancel,
// Escape or an outside click, so [ColorPickerSession.cancel] restores the
// original text when live edits already reached the document (read-only
// editors refuse edits entirely: `editor.action.applyTextEdits` throws nothing
// but does not apply on a read-only model, so the session refuses up front to
// keep the document untouched).
import 'package:flutter/foundation.dart';

import '../controller/monaco_editor_controller.dart';
import '../language/color.dart';
import '../language/formatting.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';

/// One open color picker editing session.
///
/// [live] selects the upstream picker type: `true` is the hover picker (every
/// [flushColor] writes the selected presentation into the document), `false`
/// is the standalone picker (flushes only update [color]; [apply] performs the
/// single document edit).
class ColorPickerSession extends ChangeNotifier {
  ColorPickerSession({
    required this.controller,
    required Range range,
    required this.originalColor,
    required this.originalText,
    this.provider,
    this.documentColorService,
    this.live = true,
  }) : // The public parameter is `range`; the field is tracked mutable state.
       // ignore: prefer_initializing_formals
       _range = range,
       _color = originalColor;

  /// Editor the picked color belongs to.
  final MonacoEditorController controller;

  /// Color reported by the color provider before editing.
  final MonacoColor originalColor;

  /// Provider that reported the color (`IColorData.provider`).
  ///
  /// Horizontal picker creation passes it to
  /// `getColorPresentations(model, colorInfo, provider, ...)`.
  final DocumentColorProvider? provider;

  /// Optional registry used to resolve presentations through
  /// [DocumentColorService.provideColorPresentations].
  final DocumentColorService? documentColorService;

  /// Whether flushes edit the document immediately (upstream hover picker).
  final bool live;

  /// Original document text covered by the decoration range.
  final String originalText;

  Range _range;
  MonacoColor _color;
  List<MonacoColorPresentation> _presentations =
      const <MonacoColorPresentation>[];
  int _presentationIndex = 0;
  bool _liveEdited = false;
  bool _disposed = false;

  /// Fired after a successful flush, mirroring `ColorPickerModel.onColorFlushed`.
  void Function(MonacoColor color)? onColorFlushed;

  /// Range of the color decoration; tracked across live edits
  /// (`updateEditorModel` returns the new tracked range).
  Range get range => _range;

  /// Current preview color.
  MonacoColor get color => _color;

  /// Presentations currently offered for [color].
  List<MonacoColorPresentation> get presentations => _presentations;

  /// Index of the selected presentation.
  int get presentationIndex => _presentationIndex;

  /// The selected presentation, or null when the provider returned none.
  MonacoColorPresentation? get presentation {
    if (_presentationIndex < 0 || _presentationIndex >= _presentations.length) {
      return null;
    }
    return _presentations[_presentationIndex];
  }

  /// Whether the editor refuses document edits.
  bool get readOnly => controller.readOnly;

  /// Whether a flush/apply can write to the document.
  bool get canEdit => !readOnly;

  /// Whether live edits already reached the document.
  bool get hasLiveEdits => _liveEdited;

  /// `createColorHover`: fetch the presentations for [originalColor] and pick
  /// the one matching the original document text.
  Future<void> open() async {
    await _refreshPresentations();
    _guessColorPresentation(originalColor, originalText);
    _notify();
  }

  /// `onDidChangeColor`: replace the color and refresh the presentation labels.
  ///
  /// The upstream setter ignores equal colors (`Color.equals`).
  Future<void> setColor(MonacoColor color) async {
    if (_color == color) return;
    _color = color;
    await _refreshPresentations();
    _notify();
  }

  /// `selectNextColorPresentation`: cycle, flush the color and announce the
  /// new presentation.
  Future<bool> selectNextPresentation() async {
    if (_presentations.isEmpty) return false;
    _presentationIndex = (_presentationIndex + 1) % _presentations.length;
    final bool edited = await flushColor();
    _notify();
    return edited;
  }

  /// Selects [presentationIndex] and flushes (clicking a presentation row).
  Future<bool> selectPresentation(int presentationIndex) async {
    if (_presentations.isEmpty) return false;
    if (presentationIndex < 0 || presentationIndex >= _presentations.length) {
      return false;
    }
    _presentationIndex = presentationIndex;
    final bool edited = await flushColor();
    _notify();
    return edited;
  }

  /// Header original-color click: `model.color = originalColor;
  /// model.flushColor()`.
  Future<bool> resetToOriginal() async {
    _color = originalColor;
    await _refreshPresentations();
    return flushColor();
  }

  /// `onColorFlushed`.
  ///
  /// The hover picker writes the selected presentation into the document
  /// (`updateEditorModel`); the standalone picker only records the color here
  /// and edits later through [apply]. Read-only editors refuse the edit.
  Future<bool> flushColor() async {
    if (!live) {
      _notify();
      return false;
    }
    // Upstream's `onColorFlushed` handler first calls
    // `updateColorPresentations(editorModel, model, color, range, colorHover)`
    // with the tracked range, so the `textEdit` about to be applied covers the
    // range as it currently is (it shifted with earlier live edits), then
    // `updateEditorModel` applies it.
    await _refreshPresentations();
    return _writePresentationText();
  }

  /// `updateEditorModel` invoked once for the standalone picker
  /// (`editor.action.insertColorWithStandaloneColorPicker`).
  ///
  /// Upstream `StandaloneColorPickerParticipant.updateEditorModel` first
  /// refreshes the presentations for the current color, then applies the
  /// selected `textEdit`.
  Future<bool> apply() async {
    await _refreshPresentations();
    return _writePresentationText();
  }

  /// Closes without editing.
  ///
  /// The overlay promises "cancel and Escape close without editing", so
  /// already applied live edits are written back as [originalText] and the
  /// model color returns to [originalColor]. The standalone picker made no
  /// document edits, so it only restores the model state. Read-only editors
  /// never held any edits.
  Future<void> cancel() async {
    if (_liveEdited && !readOnly) {
      final int start = controller.model.getOffsetAt(
        _range.startLineNumber,
        _range.startColumn,
      );
      controller.executeCommand(
        'editor.action.applyTextEdits',
        <MonacoTextEdit>[MonacoTextEdit(range: _range, newText: originalText)],
      );
      final Position end = controller.model.getPositionAt(
        start + originalText.length,
      );
      _range = Range(
        _range.startLineNumber,
        _range.startColumn,
        end.lineNumber,
        end.column,
      );
      _liveEdited = false;
    }
    _color = originalColor;
    await _refreshPresentations();
    _guessColorPresentation(originalColor, originalText);
    _notify();
  }

  /// Upstream `guessColorPresentation`: prefer an exact label match, then the
  /// first label sharing the original text's prefix (text before `(`).
  void _guessColorPresentation(MonacoColor color, String originalText) {
    int index = -1;
    final String lowerOriginalText = originalText.toLowerCase();
    for (int i = 0; i < _presentations.length; i++) {
      if (lowerOriginalText == _presentations[i].label) {
        index = i;
        break;
      }
    }
    if (index == -1) {
      final String originalTextPrefix = originalText
          .split('(')
          .first
          .toLowerCase();
      for (int i = 0; i < _presentations.length; i++) {
        if (_presentations[i].label.toLowerCase().startsWith(
          originalTextPrefix,
        )) {
          index = i;
          break;
        }
      }
    }
    if (index != -1 && index != _presentationIndex) {
      _presentationIndex = index;
    }
  }

  /// `getColorPresentations` for the current color and tracked range.
  Future<List<MonacoColorPresentation>> _fetchPresentations() async {
    final MonacoColorInformation colorInfo = MonacoColorInformation(
      range: _range,
      color: _color,
      provider: provider,
    );
    final DocumentColorService? service = documentColorService;
    if (service == null) {
      // No registry: the default presenter is what upstream's standalone
      // picker falls back to (`defaultColorProvider`).
      return const DefaultDocumentColorProvider().provideColorPresentationsSync(
        colorInfo,
      );
    }
    return service.provideColorPresentations(
      controller: controller,
      colorInfo: colorInfo,
      provider: provider,
    );
  }

  /// `updateColorPresentations`: refresh labels for the current color.
  ///
  /// The upstream setter keeps the index unless it fell out of the returned
  /// list (`presentationIndex > colorPresentations.length - 1 → 0`).
  Future<void> _refreshPresentations() async {
    final List<MonacoColorPresentation> fetched = await _fetchPresentations();
    _presentations = fetched;
    if (_presentationIndex > fetched.length - 1) {
      _presentationIndex = 0;
    }
  }

  /// `updateEditorModel`: apply the selected presentation (and its additional
  /// edits) over the tracked range and keep the range tracked.
  Future<bool> _writePresentationText() async {
    if (readOnly) return false;
    final MonacoColorPresentation? selected = presentation;
    if (selected == null) return false;
    final MonacoTextEdit mainEdit =
        selected.textEdit ??
        MonacoTextEdit(range: _range, newText: selected.label);
    final List<MonacoTextEdit> additionalTextEdits =
        selected.additionalTextEdits ?? const <MonacoTextEdit>[];
    final List<MonacoTextEdit> edits = <MonacoTextEdit>[
      ...additionalTextEdits,
      mainEdit,
    ];
    final ({int start, int end}) tracked = _trackedOffsets(edits, mainEdit);
    controller.executeCommand('editor.action.applyTextEdits', edits);
    final Position start = controller.model.getPositionAt(tracked.start);
    final Position end = controller.model.getPositionAt(tracked.end);
    _range = Range(start.lineNumber, start.column, end.lineNumber, end.column);
    _liveEdited = true;
    onColorFlushed?.call(_color);
    _notify();
    return true;
  }

  /// New range of [mainEdit] after all [edits] apply, in post-edit offsets.
  ///
  /// Upstream tracks the replace range (`_setTrackedRange(..., GrowOnlyWhenTypingAfter)`)
  /// and later re-reads it; the replacement text sets the new length while
  /// additional edits before the range shift it by their length delta.
  ({int start, int end}) _trackedOffsets(
    List<MonacoTextEdit> edits,
    MonacoTextEdit mainEdit,
  ) {
    final Document model = controller.model;
    final int mainStart = model.getOffsetAt(
      mainEdit.range.startLineNumber,
      mainEdit.range.startColumn,
    );
    int shift = 0;
    for (final MonacoTextEdit edit in edits) {
      if (identical(edit, mainEdit)) continue;
      final int start = model.getOffsetAt(
        edit.range.startLineNumber,
        edit.range.startColumn,
      );
      final int end = model.getOffsetAt(
        edit.range.endLineNumber,
        edit.range.endColumn,
      );
      if (end <= mainStart) shift += edit.newText.length - (end - start);
    }
    final int start = mainStart + shift;
    return (start: start, end: start + mainEdit.newText.length);
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    onColorFlushed = null;
    super.dispose();
  }
}
