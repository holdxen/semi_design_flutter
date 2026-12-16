// Color picker overlay and editing model for editor color decorations.
//
// This is the first usable slice of upstream `contrib/colorPicker`:
//  * clicking a color decoration's swatch opens a picker for its range;
//  * the picker shows the picked color in the hex, rgb and hsl presentations
//    (upstream `DefaultDocumentColorProvider` offers rgb/hsl/hex labels and
//    the header cycles presentations);
//  * the original color can be restored from the header;
//  * applying writes the selected presentation or typed color text back over
//    the decorated range (upstream `updateEditorModel`), while cancel,
//    Escape, clicking outside or losing focus closes without editing
//    (upstream hides the hover picker when the editor changes or hover ends).
//
// Command registration, provider-supplied `provideColorPresentations` and
// drag-based saturation/hue/opacity editing are not part of this slice.
import 'package:flutter/material.dart';

import '../language/color.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';

/// The color presentations the picker offers, mirroring the three labels
/// produced by upstream `DefaultDocumentColorProvider.provideColorPresentations`.
enum ColorPickerFormat {
  hex,
  rgb,
  hsl;

  /// Short row label shown in the picker.
  String get label {
    switch (this) {
      case ColorPickerFormat.hex:
        return 'HEX';
      case ColorPickerFormat.rgb:
        return 'RGB';
      case ColorPickerFormat.hsl:
        return 'HSL';
    }
  }
}

/// One selectable presentation label for the current color.
class ColorPickerPresentation {
  const ColorPickerPresentation({required this.format, required this.label});

  final ColorPickerFormat format;
  final String label;
}

/// Editable state of one open color picker.
///
/// Owns the current color, the selected presentation and the text field
/// contents. Validation is live: a valid input updates [color] and the
/// presentation labels; an invalid input sets [errorText] and makes
/// [applyValue] null so the Apply action can be disabled.
class ColorPickerModel extends ChangeNotifier {
  ColorPickerModel({
    required MonacoColor color,
    required this.range,
    String originalText = '',
  }) : originalColor = color,
       _color = color,
       _originalText = originalText,
       _format = _guessFormat(originalText),
       inputController = TextEditingController(
         text: _labelFor(color, _guessFormat(originalText)),
       ) {
    inputController.addListener(_onInputChanged);
  }

  /// Range of the color decoration being edited.
  final Range range;

  /// Color reported by the document color provider before editing.
  final MonacoColor originalColor;

  final String _originalText;

  /// Text field contents.
  final TextEditingController inputController;

  ColorPickerFormat _format;
  MonacoColor _color;
  String? _errorText;
  bool _syncingInput = false;

  /// Original document text covered by [range]; used to guess the format.
  String get originalText => _originalText;

  ColorPickerFormat get format => _format;

  /// Current preview color (updated live from valid input).
  MonacoColor get color => _color;

  /// Current validation message, or null when the input is valid.
  String? get errorText => _errorText;

  /// Trimmed text currently in the input field.
  String get inputText => inputController.text.trim();

  /// What Apply would write, or null when the input is empty/invalid.
  ///
  /// The typed text is written verbatim so `#0f0` or `rgb(0, 255, 0)` keep
  /// the user's format; clicking a presentation row supplies its canonical
  /// label instead.
  ({MonacoColor color, String text})? get applyValue {
    final String text = inputText;
    if (text.isEmpty) return null;
    final MonacoColor? parsed = MonacoColorFormat.parse(text);
    if (parsed == null) return null;
    return (color: parsed, text: text);
  }

  /// The three presentations for the current color, in hex/rgb/hsl order.
  List<ColorPickerPresentation> get presentations => <ColorPickerPresentation>[
    for (final ColorPickerFormat format in ColorPickerFormat.values)
      ColorPickerPresentation(format: format, label: presentationLabel(format)),
  ];

  /// Canonical label for [format] at the current [color].
  String presentationLabel(ColorPickerFormat format) {
    return _labelFor(_color, format);
  }

  static String _labelFor(MonacoColor color, ColorPickerFormat format) {
    switch (format) {
      case ColorPickerFormat.hex:
        return MonacoColorFormat.hex(color, compact: true);
      case ColorPickerFormat.rgb:
        return MonacoColorFormat.rgb(color);
      case ColorPickerFormat.hsl:
        return MonacoColorFormat.hsl(color);
    }
  }

  /// Selects [format] and resets the input to its canonical label.
  ///
  /// Like clicking a presentation in upstream's picker, this also discards
  /// any pending invalid text.
  void selectFormat(ColorPickerFormat format) {
    _format = format;
    _setInputText(presentationLabel(format));
    notifyListeners();
  }

  /// Cycles hex -> rgb -> hsl -> hex, matching upstream's picked-color click.
  void selectNextFormat() {
    final int index = ColorPickerFormat.values.indexOf(_format);
    selectFormat(
      ColorPickerFormat.values[(index + 1) % ColorPickerFormat.values.length],
    );
  }

  /// Restores the original color and refreshes the input to its label.
  ///
  /// Does not write to the document; Apply is still required.
  void resetToOriginal() {
    _color = originalColor;
    _setInputText(presentationLabel(_format));
    notifyListeners();
  }

  /// Sets [color] programmatically and refreshes the input.
  void setColor(MonacoColor color) {
    if (color == _color) return;
    _color = color;
    _setInputText(presentationLabel(_format));
    notifyListeners();
  }

  void _setInputText(String text) {
    _syncingInput = true;
    inputController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _syncingInput = false;
    _errorText = null;
  }

  void _onInputChanged() {
    if (_syncingInput) return;
    final String text = inputText;
    if (text.isEmpty) {
      _errorText = '请输入颜色值';
      notifyListeners();
      return;
    }
    final MonacoColor? parsed = MonacoColorFormat.parse(text);
    if (parsed == null) {
      _errorText = '无效的颜色值';
      notifyListeners();
      return;
    }
    _errorText = null;
    _color = parsed;
    notifyListeners();
  }

  static ColorPickerFormat _guessFormat(String originalText) {
    final String text = originalText.trim().toLowerCase();
    if (text.startsWith('rgb')) return ColorPickerFormat.rgb;
    if (text.startsWith('hsl')) return ColorPickerFormat.hsl;
    return ColorPickerFormat.hex;
  }

  @override
  void dispose() {
    inputController.removeListener(_onInputChanged);
    inputController.dispose();
    super.dispose();
  }
}

/// Host-owned handle for opening an editor's color picker.
///
/// Mirrors the entry point of upstream's `editor.action.showColorPicker`
/// without requiring the command registry: [openAt] looks up the color
/// decoration containing a position (via `DocumentColorService` results) and
/// [openRange] opens a picker for an explicit range/color.
class ColorPickerHost {
  bool Function(Position position)? _openAt;
  bool Function(Range range, MonacoColor color)? _openRange;

  bool get isAttached => _openAt != null && _openRange != null;

  /// Opens the picker for the color decoration containing [position].
  ///
  /// Returns false when no decoration covers the position or no editor is
  /// attached.
  bool openAt(Position position) => _openAt?.call(position) ?? false;

  /// Opens the picker for [range] with an initial [color].
  ///
  /// Returns false when no editor is attached or the range is outside the
  /// document.
  bool openRange(Range range, MonacoColor color) =>
      _openRange?.call(range, color) ?? false;

  /// Wires the host to an editor. Called by `SemiCodeEditor`.
  void attach({
    required bool Function(Position position) openAt,
    required bool Function(Range range, MonacoColor color) openRange,
  }) {
    _openAt = openAt;
    _openRange = openRange;
  }

  /// Clears the wiring. Called when the owning editor is disposed.
  void detach() {
    _openAt = null;
    _openRange = null;
  }
}

/// Colors used by [ColorPickerOverlay]; `SemiCodeEditor` maps its theme here.
class ColorPickerStyle {
  const ColorPickerStyle({
    this.background = const Color(0xFF252526),
    this.foreground = const Color(0xFFCCCCCC),
    this.border = const Color(0xFF454545),
    this.selectedBackground = const Color(0xFF094771),
    this.accent = const Color(0xFF007ACC),
    this.error = const Color(0xFFF48771),
  });

  final Color background;
  final Color foreground;
  final Color border;
  final Color selectedBackground;
  final Color accent;
  final Color error;
}

/// The color picker widget: preview, hex/rgb/hsl presentation rows, editable
/// color text and Apply/Cancel actions.
class ColorPickerOverlay extends StatelessWidget {
  const ColorPickerOverlay({
    super.key,
    required this.model,
    required this.onApply,
    required this.onCancel,
    this.focusNode,
    this.readOnly = false,
    this.style = const ColorPickerStyle(),
  });

  final ColorPickerModel model;
  final VoidCallback onApply;
  final VoidCallback onCancel;
  final FocusNode? focusNode;
  final bool readOnly;
  final ColorPickerStyle style;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (BuildContext context, Widget? child) => _buildPanel(context),
    );
  }

  Widget _buildPanel(BuildContext context) {
    final Color fg = style.foreground;
    final bool canApply = !readOnly && model.applyValue != null;
    final String? message = readOnly ? '只读编辑器无法修改颜色' : model.errorText;
    return Material(
      color: style.background,
      elevation: 4,
      child: Container(
        key: const ValueKey<String>('monaco-color-picker'),
        width: 302,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          border: Border.all(color: style.border),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _buildHeader(fg),
            const SizedBox(height: 6),
            for (final ColorPickerPresentation presentation
                in model.presentations)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: _buildPresentationRow(presentation, fg),
              ),
            const SizedBox(height: 6),
            TextField(
              key: const ValueKey<String>('monaco-color-input'),
              controller: model.inputController,
              focusNode: focusNode,
              // Keep focus while interacting with the picker's own buttons;
              // clicks outside the panel hit the editor barrier instead. Focus
              // lost to another widget/app still closes the picker.
              onTapOutside: (_) {},
              style: TextStyle(color: fg, fontSize: 12),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                enabledBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: fg.withValues(alpha: 0.2)),
                ),
                focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: style.accent, width: 1.5),
                ),
                hintText: '#rrggbb / rgb(r, g, b) / hsl(h, s%, l%)',
                hintStyle: TextStyle(
                  color: fg.withValues(alpha: 0.4),
                  fontSize: 12,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 6,
                ),
              ),
              onSubmitted: (_) => onApply(),
            ),
            if (message != null)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  message,
                  key: const ValueKey<String>('monaco-color-error'),
                  style: TextStyle(color: style.error, fontSize: 11),
                ),
              ),
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                Expanded(
                  child: model.originalText.isEmpty
                      ? const SizedBox.shrink()
                      : Text(
                          '原始 ${model.originalText}',
                          key: const ValueKey<String>(
                            'monaco-color-original-text',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: fg.withValues(alpha: 0.55),
                            fontSize: 11,
                          ),
                        ),
                ),
                _buildButton(
                  key: const ValueKey<String>('monaco-color-cancel'),
                  label: '取消',
                  onTap: onCancel,
                  fg: fg,
                ),
                const SizedBox(width: 6),
                _buildButton(
                  key: const ValueKey<String>('monaco-color-apply'),
                  label: '应用',
                  onTap: canApply ? onApply : null,
                  fg: fg,
                  primary: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(Color fg) {
    return Row(
      children: <Widget>[
        Container(
          key: const ValueKey<String>('monaco-color-picker-preview'),
          width: 34,
          height: 22,
          decoration: BoxDecoration(
            color: Color(model.color.argb),
            border: Border.all(color: style.border),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '颜色',
                style: TextStyle(
                  color: fg.withValues(alpha: 0.65),
                  fontSize: 11,
                ),
              ),
              Text(
                model.presentationLabel(model.format),
                key: const ValueKey<String>('monaco-color-picker-label'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: fg, fontSize: 12),
              ),
            ],
          ),
        ),
        Semantics(
          button: true,
          label:
              '还原原始颜色 ${MonacoColorFormat.hex(model.originalColor, compact: true)}',
          child: GestureDetector(
            key: const ValueKey<String>('monaco-color-original'),
            behavior: HitTestBehavior.opaque,
            onTap: model.resetToOriginal,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Container(
                width: 22,
                height: 16,
                decoration: BoxDecoration(
                  color: Color(model.originalColor.argb),
                  border: Border.all(color: fg.withValues(alpha: 0.5)),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPresentationRow(ColorPickerPresentation presentation, Color fg) {
    final bool selected = presentation.format == model.format;
    return Semantics(
      button: true,
      selected: selected,
      label: '${presentation.format.label} ${presentation.label}',
      child: GestureDetector(
        key: ValueKey<String>(
          'monaco-color-format-${presentation.format.name}',
        ),
        behavior: HitTestBehavior.opaque,
        onTap: () => model.selectFormat(presentation.format),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? style.selectedBackground : null,
            border: Border.all(
              color: selected
                  ? style.accent
                  : style.border.withValues(alpha: 0.6),
            ),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 32,
                child: Text(
                  presentation.format.label,
                  style: TextStyle(
                    color: selected ? fg : fg.withValues(alpha: 0.6),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  presentation.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: fg, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildButton({
    required Key key,
    required String label,
    required VoidCallback? onTap,
    required Color fg,
    bool primary = false,
  }) {
    final bool enabled = onTap != null;
    final Color background = primary
        ? style.accent.withValues(alpha: enabled ? 1 : 0.35)
        : const Color(0x00000000);
    final Color foreground = primary
        ? const Color(0xFFFFFFFF).withValues(alpha: enabled ? 1 : 0.6)
        : fg.withValues(alpha: enabled ? 1 : 0.4);
    return Semantics(
      button: true,
      enabled: enabled,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: background,
            border: primary
                ? null
                : Border.all(color: style.border.withValues(alpha: 0.8)),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Text(label, style: TextStyle(color: foreground, fontSize: 12)),
        ),
      ),
    );
  }
}
