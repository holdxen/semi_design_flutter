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
// The color body ports upstream `colorPickerParts`:
//  * `colorPickerSaturationBox.ts` — 2D saturation/value box with a circle
//    selection that follows pointer drags;
//  * `colorPickerStrip.ts` — hue and opacity strips with a draggable slider;
//  * `colorPickerBody.ts` — maps those inputs onto `HSVA` components of the
//    model (`Color`/`HSVA` conversions live in `language/color.dart`).
//
// Command registration (`editor.action.showOrFocusStandaloneColorPicker` /
// `hideColorPicker` / `insertColorWithStandaloneColorPicker`) lives in
// `MonacoViewCommands` + `SemiCodeEditor`.
//
// Provider-supplied `provideColorPresentations` and the upstream `flushColor`
// live-edit model live in `color_picker_session.dart` (`ColorPickerSession`,
// ported from `colorPickerModel.ts` + `colorPickerParticipantUtils.ts`); this
// widget only renders the picker's color body and its built-in hex/rgb/hsl
// rows.
import 'package:flutter/material.dart';

import '../codicon/codicon_widget.dart';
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
  String? _providerPresentationLabel;
  bool _userSelectedFormat = false;
  bool _syncingInput = false;

  /// Fired whenever the picked color changes (`ColorPickerModel.onDidChangeColor`).
  ///
  /// `SemiCodeEditor` forwards it to the open `ColorPickerSession`
  /// (`updateColorPresentations`: the labels follow the new color).
  void Function(MonacoColor color)? onColorChanged;

  /// Fired when a drag on the color body ends (`ColorPickerModel.onColorFlushed`).
  ///
  /// Upstream flushes on pointer up only (`colorPickerSaturationBox.ts` /
  /// `colorPickerStrip.ts`: `POINTER_UP` -> `_onColorFlushed.fire()`), so the
  /// hover picker writes the document once per gesture instead of per pixel.
  void Function(MonacoColor color)? onColorFlushed;

  /// Original document text covered by [range]; used to guess the format.
  String get originalText => _originalText;

  ColorPickerFormat get format => _format;

  /// Label of the presentation the document color provider selected for the
  /// current color, or null before the editor wiring supplies one.
  ///
  /// Upstream renders the picked color's presentation label in the header
  /// (`colorPickerHeader.ts`: `_pickedColorPresentation.textContent =
  /// model.presentation.label`). The hex/rgb/hsl rows below are a port
  /// addition (upstream's picker has no presentation list), so the provider's
  /// own label wins in the header when `SemiCodeEditor` knows it.
  String? get providerPresentationLabel => _providerPresentationLabel;

  /// Header text: the provider's selected presentation when known, otherwise
  /// the canonical label of the locally selected [format].
  ///
  /// Clicking one of the port's presentation rows is an explicit choice of the
  /// local [format], so from then on the header follows that row (upstream's
  /// picker has no rows: its header click cycles the provider's presentations).
  String get headerLabel => _userSelectedFormat
      ? presentationLabel(_format)
      : (_providerPresentationLabel ?? presentationLabel(_format));

  /// Updates the provider-supplied header label.
  ///
  /// Called by `SemiCodeEditor` from the open `ColorPickerSession` whenever
  /// the presentations refresh (`updateColorPresentations`), so the header
  /// follows the provider's selected presentation like upstream.
  void setProviderPresentationLabel(String? label) {
    if (label == _providerPresentationLabel) return;
    _providerPresentationLabel = label;
    notifyListeners();
  }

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
    _userSelectedFormat = true;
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
    onColorChanged?.call(_color);
    notifyListeners();
  }

  /// Sets [color] programmatically and refreshes the input.
  void setColor(MonacoColor color) {
    if (color == _color) return;
    _color = color;
    _setInputText(presentationLabel(_format));
    onColorChanged?.call(_color);
    notifyListeners();
  }

  /// `ColorPickerModel.flushColor`: announce the current color so the owner can
  /// write it into the document (upstream fires `onColorFlushed` on pointer up).
  void flushColor() {
    onColorFlushed?.call(_color);
  }

  /// Current color as upstream `HSVA` components (used by the color body).
  MonacoHsva get hsva => _color.hsva;

  /// Applies a saturation/value pair from the saturation box.
  ///
  /// Mirrors `ColorPickerBody.onDidSaturationValueChange`: only `s`/`v` change,
  /// hue and alpha are kept.
  void setSaturationValue(double saturation, double value) {
    final MonacoHsva hsva = this.hsva;
    setColor(MonacoColor.fromHsva(hsva.h, saturation, value, hsva.a));
  }

  /// Applies a hue from the hue strip (`0 <= hue <= 360`).
  ///
  /// Mirrors `ColorPickerBody.onDidHueChange` (`h === 360 ? 0 : h`).
  void setHue(double hue) {
    final MonacoHsva hsva = this.hsva;
    final double clamped = hue.clamp(0, 360);
    setColor(
      MonacoColor.fromHsva(clamped == 360 ? 0 : clamped, hsva.s, hsva.v, hsva.a),
    );
  }

  /// Applies an opacity from the opacity strip (`0 <= alpha <= 1`).
  ///
  /// Mirrors `ColorPickerBody.onDidOpacityChange`.
  void setOpacity(double alpha) {
    final MonacoHsva hsva = this.hsva;
    setColor(MonacoColor.fromHsva(hsva.h, hsva.s, hsva.v, alpha.clamp(0, 1)));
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
    onColorChanged?.call(_color);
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
/// Mirrors the entry point of upstream's
/// `editor.action.showOrFocusStandaloneColorPicker` without requiring the
/// command registry: [openAt] looks up the color decoration containing a
/// position (via `DocumentColorService` results) and [openRange] opens a picker
/// for an explicit range/color.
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
            _buildColorBody(fg),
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
          // `colorPickerHeader.ts` appends `span.codicon.codicon-color-mode`
          // inside the picked-color node (`codiconsLibrary.ts`:
          // `colorMode: register('color-mode', 0xeac6)`), drawn on top of the
          // picked color; the CSS keeps it at 14px and flips it to black when
          // the picked color is light (`.picked-color.light`). The port's
          // preview swatch is the picked-color node.
          child: Center(
            child: CodiconIcon.byName(
              'color-mode',
              key: const ValueKey<String>('monaco-color-picker-codicon'),
              size: 14,
              color: _pickedColorCodiconColor(),
            ),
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
                model.headerLabel,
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
            // `colorPickerHeader.ts`: `model.color = model.originalColor;
            // model.flushColor()` — the original color is written immediately.
            onTap: () {
              model.resetToOriginal();
              model.flushColor();
            },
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

  /// Colour of the picked-color codicon.
  ///
  /// `colorPickerHeader.ts` toggles `.picked-color.light` with
  /// `model.color.rgba.a < 0.5 ? backgroundColor.isLighter() : color.isLighter()`
  /// and the CSS keeps `.picked-color { color: white }` /
  /// `.picked-color.light { color: black }` — the codicon inherits that colour
  /// (`color: inherit`).
  Color _pickedColorCodiconColor() {
    final bool light = model.color.alphaFraction < 0.5
        ? _isLighter(style.background)
        : _isLighter(Color(model.color.argb));
    return light ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
  }

  /// Upstream `Color.isLighter` (`base/common/color.ts`): YIQ >= 128.
  static bool _isLighter(Color color) {
    final int argb = color.toARGB32();
    final int r = (argb >> 16) & 0xFF;
    final int g = (argb >> 8) & 0xFF;
    final int b = argb & 0xFF;
    return (r * 299 + g * 587 + b * 114) / 1000 >= 128;
  }

  /// Saturation box + hue strip + opacity strip, ported from upstream
  /// `colorPickerBody.ts` (heights match `colorPicker.css`: 150 px body,
  /// 25 px strips with an 8 px gap).
  Widget _buildColorBody(Color fg) {
    return SizedBox(
      height: 150,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: _SaturationBox(
              key: const ValueKey<String>('monaco-color-saturation'),
              model: model,
              borderColor: style.border,
            ),
          ),
          const SizedBox(width: 8),
          _ColorStrip(
            key: const ValueKey<String>('monaco-color-hue'),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: const <Color>[
                Color(0xFFFF0000),
                Color(0xFFFFFF00),
                Color(0xFF00FF00),
                Color(0xFF00FFFF),
                Color(0xFF0000FF),
                Color(0xFFFF00FF),
                Color(0xFFFF0000),
              ],
              stops: const <double>[0, 0.17, 0.33, 0.5, 0.67, 0.83, 1],
            ),
            borderColor: style.border,
            value: 1 - model.hsva.h / 360,
            onChange: (double position) => model.setHue(position * 360),
            onFlush: model.flushColor,
          ),
          const SizedBox(width: 8),
          _ColorStrip(
            key: const ValueKey<String>('monaco-color-opacity'),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Color(model.color.argb).withValues(alpha: 1),
                Color(model.color.argb).withValues(alpha: 0),
              ],
            ),
            borderColor: style.border,
            value: model.hsva.a,
            onChange: model.setOpacity,
            onFlush: model.flushColor,
          ),
        ],
      ),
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

/// Two dimensional saturation/value box (`colorPickerSaturationBox.ts`).
///
/// The canvas is a hue-only base color with a white horizontal gradient and a
/// black vertical gradient on top; pointer presses/drags map `x` to saturation
/// and `y` to value, exactly like upstream
/// (`onDidChangePosition(left, top)`).
class _SaturationBox extends StatelessWidget {
  const _SaturationBox({
    super.key,
    required this.model,
    required this.borderColor,
  });

  final ColorPickerModel model;
  final Color borderColor;

  void _handle(Offset local, Size size) {
    final double s = (local.dx / size.width).clamp(0.0, 1.0);
    final double v = 1 - (local.dy / size.height).clamp(0.0, 1.0);
    model.setSaturationValue(s, v);
  }

  @override
  Widget build(BuildContext context) {
    final MonacoHsva hsva = model.hsva;
    final Color hueColor = MonacoColor.fromHsva(hsva.h, 1, 1, 1).argb
        .let(Color.new);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size size = Size(
          constraints.maxWidth,
          constraints.maxHeight,
        );
        return GestureDetector(
          key: const ValueKey<String>('monaco-color-saturation-box'),
          behavior: HitTestBehavior.opaque,
          onTapDown: (TapDownDetails details) =>
              _handle(details.localPosition, size),
          onPanStart: (DragStartDetails details) =>
              _handle(details.localPosition, size),
          onPanUpdate: (DragUpdateDetails details) =>
              _handle(details.localPosition, size),
          // Upstream flushes on pointer up only (`colorPickerSaturationBox.ts`:
          // the `POINTER_UP` listener fires `_onColorFlushed`), so the hover
          // picker writes the document once per gesture.
          onTapUp: (TapUpDetails details) => model.flushColor(),
          onPanEnd: (DragEndDetails details) => model.flushColor(),
          child: ClipRect(
            child: Stack(
              children: <Widget>[
                Positioned.fill(child: ColoredBox(color: hueColor)),
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: <Color>[Color(0xFFFFFFFF), Color(0x00FFFFFF)],
                      ),
                    ),
                  ),
                ),
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[Color(0x00000000), Color(0xFF000000)],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: hsva.s * size.width - 5,
                  top: (1 - hsva.v) * size.height - 5,
                  child: Container(
                    key: const ValueKey<String>(
                      'monaco-color-saturation-selection',
                    ),
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFFFFFFF)),
                      borderRadius: BorderRadius.circular(5),
                      boxShadow: const <BoxShadow>[
                        BoxShadow(
                          color: Color(0xCC000000),
                          blurRadius: 2,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

extension on int {
  T let<T>(T Function(int value) convert) => convert(this);
}

/// Vertical hue/opacity strip (`colorPickerStrip.ts`).
///
/// `value == 1` is the top of the strip; dragging maps `1 - y/height` to the
/// strip value (hue: `h = (1 - value) * 360`, opacity: `a = value`).
class _ColorStrip extends StatelessWidget {
  const _ColorStrip({
    super.key,
    required this.gradient,
    required this.borderColor,
    required this.value,
    required this.onChange,
    required this.onFlush,
  });

  final Gradient gradient;
  final Color borderColor;

  /// Strip position in `[0, 1]`; 1 is the top.
  final double value;

  /// Receives the new strip position in `[0, 1]` (1 = top).
  final void Function(double value) onChange;

  /// `colorPickerStrip.ts` `onColorFlushed`: fired on pointer up.
  final VoidCallback onFlush;

  void _handle(Offset local, Size size) {
    final double position = 1 - (local.dy / size.height).clamp(0.0, 1.0);
    onChange(position);
  }

  @override
  Widget build(BuildContext context) {
    final double clamped = value.clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size size = Size(
          constraints.maxWidth,
          constraints.maxHeight,
        );
        final double sliderHeight = 6;
        final String baseKey = key is ValueKey<String>
            ? (key! as ValueKey<String>).value
            : 'monaco-color-strip';
        return GestureDetector(
          key: ValueKey<String>('$baseKey-strip'),
          behavior: HitTestBehavior.opaque,
          onTapDown: (TapDownDetails details) =>
              _handle(details.localPosition, size),
          onPanStart: (DragStartDetails details) =>
              _handle(details.localPosition, size),
          onPanUpdate: (DragUpdateDetails details) =>
              _handle(details.localPosition, size),
          // `colorPickerStrip.ts` fires `_onColorFlushed` on `POINTER_UP`.
          onTapUp: (TapUpDetails details) => onFlush(),
          onPanEnd: (DragEndDetails details) => onFlush(),
          child: Container(
            width: 25,
            decoration: BoxDecoration(
              gradient: gradient,
              border: Border.all(color: borderColor),
            ),
            child: Stack(
              children: <Widget>[
                Positioned(
                  left: 0,
                  right: 0,
                  top: (1 - clamped) * (size.height - sliderHeight),
                  child: Container(
                    key: ValueKey<String>('$baseKey-selection'),
                    height: sliderHeight,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFFFF),
                      border: Border.all(color: const Color(0x66000000)),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
