// Port of vscode-textmate `src/encodedTokenAttributes.ts` @faa1ee7b (v9.4.0).
//
// A token's style is packed into a single 32-bit int to keep the per-token cost
// near zero. The bit layout is the contract between the tokenizer, the theme
// matcher and the renderer, so it is reproduced exactly:
//
//     3322 2222 2222 1111 1111 1100 0000 0000
//     1098 7654 3210 9876 5432 1098 7654 3210
//     bbbb bbbb ffff ffff fFFF FBTT LLLL LLLL
//
//   L = language id            (8 bits)
//   T = standard token type    (2 bits)
//   B = balanced bracket       (1 bit)
//   F = font style             (4 bits)
//   f = foreground color id    (9 bits)
//   b = background color id    (9 bits)
//
// Dart note: JS's `>>>` is needed because `<<` produces a signed int32; Dart ints
// are 64-bit and unsigned-shifting a negative is meaningless, so the masks below
// use 32-bit literals and the reads use plain `>>` on a non-negative value. The
// write path masks with `& 0xFFFFFFFF` to reproduce the `>>> 0` wraparound.

/// 1:1: `FontStyle` — a const enum.
class FontStyle {
  const FontStyle._();

  static const int notSet = -1;
  static const int none = 0;
  static const int italic = 1;
  static const int bold = 2;
  static const int underline = 4;
  static const int strikethrough = 8;
}

/// 1:1: `StyleAttributes` — the font fields a theme can override.
class StyleAttributes {
  const StyleAttributes({
    this.fontFamily,
    this.fontSize,
    this.lineHeight,
  });

  final String? fontFamily;
  final int? fontSize;
  final int? lineHeight;

  @override
  bool operator ==(Object other) =>
      other is StyleAttributes &&
      other.fontFamily == fontFamily &&
      other.fontSize == fontSize &&
      other.lineHeight == lineHeight;

  @override
  int get hashCode => Object.hash(fontFamily, fontSize, lineHeight);
}

/// 1:1: `FontAttribute` — an interned (fontFamily, fontSize, lineHeight) triple.
///
/// Interning matters because the renderer compares these by identity: two tokens
/// that resolve to the same font share one instance.
class FontAttribute {
  FontAttribute._(this.fontFamily, this.fontSize, this.lineHeight);

  static final Map<String, FontAttribute> _map = <String, FontAttribute>{};

  static String _getKey(
    String? fontFamily,
    int? fontSize,
    int? lineHeight,
  ) =>
      '$fontFamily|$fontSize|$lineHeight';

  static FontAttribute _get(
    String? fontFamily,
    int? fontSize,
    int? lineHeight,
  ) {
    final String key = _getKey(fontFamily, fontSize, lineHeight);
    return _map.putIfAbsent(
      key,
      () => FontAttribute._(fontFamily, fontSize, lineHeight),
    );
  }

  /// 1:1: `FontAttribute.from`.
  ///
  /// Note the TS source allocates a fresh instance here rather than interning; the
  /// asymmetry is upstream's, and preserving it keeps identity comparisons in the
  /// rest of the port behaving identically.
  static FontAttribute from(
    String? fontFamily,
    int? fontSize,
    int? lineHeight,
  ) =>
      FontAttribute._(fontFamily, fontSize, lineHeight);

  final String? fontFamily;
  final int? fontSize;
  final int? lineHeight;

  /// 1:1: `FontAttribute.with` — overrides only the fields [styleAttributes] sets.
  ///
  /// TS's `StyleAttributes` here is the *three-field* one from this module. In
  /// practice the argument is always the theme's six-field
  /// `ThemeStyleAttributes`, so this takes those three values directly rather than
  /// forcing a conversion object that would exist only to satisfy a type.
  FontAttribute with_(StyleAttributes? styleAttributes) {
    if (styleAttributes == null) return this;
    final String? family = styleAttributes.fontFamily;
    final int? size = styleAttributes.fontSize;
    final int? height = styleAttributes.lineHeight;
    return FontAttribute._get(
      (family == null || family.isEmpty) ? fontFamily : family,
      (size == null || size == 0) ? fontSize : size,
      (height == null || height == 0) ? lineHeight : height,
    );
  }

  /// Applies a theme rule's font fields.
  ///
  /// Separate from [with_] because the theme type carries colour ids this class does
  /// not model; naming the three fields explicitly keeps the ignored ones visible.
  FontAttribute withStyleAttributes(
    String? fontFamily,
    int? fontSize,
    int? lineHeight,
  ) =>
      _get(
        (fontFamily == null || fontFamily.isEmpty) ? this.fontFamily : fontFamily,
        (fontSize == null || fontSize == 0) ? this.fontSize : fontSize,
        (lineHeight == null || lineHeight == 0) ? this.lineHeight : lineHeight,
      );

  @override
  String toString() =>
      'FontAttribute($fontFamily, $fontSize, $lineHeight)';
}

/// 1:1: `EncodedTokenAttributes` — the packed-int accessors.
class EncodedTokenAttributes {
  const EncodedTokenAttributes._();

  // 1:1: `EncodedTokenDataConsts`.
  static const int languageIdMask = 0x000000FF;
  static const int tokenTypeMask = 0x00000300;
  static const int balancedBracketsMask = 0x00000400;
  static const int fontStyleMask = 0x00007800;
  static const int foregroundMask = 0x00FF8000;
  static const int backgroundMask = 0xFF000000;

  static const int languageIdOffset = 0;
  static const int tokenTypeOffset = 8;
  static const int balancedBracketsOffset = 10;
  static const int fontStyleOffset = 11;
  static const int foregroundOffset = 15;
  static const int backgroundOffset = 24;

  /// 1:1: `toBinaryStr` — 32 zero-padded bits, for tests and debugging.
  static String toBinaryStr(int encodedTokenAttributes) =>
      encodedTokenAttributes.toRadixString(2).padLeft(32, '0');

  static int getLanguageId(int encoded) =>
      (encoded & languageIdMask) >> languageIdOffset;

  static int getTokenType(int encoded) =>
      (encoded & tokenTypeMask) >> tokenTypeOffset;

  static bool containsBalancedBrackets(int encoded) =>
      (encoded & balancedBracketsMask) != 0;

  static int getFontStyle(int encoded) =>
      (encoded & fontStyleMask) >> fontStyleOffset;

  static int getForeground(int encoded) =>
      (encoded & foregroundMask) >> foregroundOffset;

  static int getBackground(int encoded) =>
      (encoded & backgroundMask) >> backgroundOffset;

  /// 1:1: `EncodedTokenAttributes.set`.
  ///
  /// A value of `0`, [OptionalStandardTokenType.notSet] or `null` leaves that
  /// field unchanged — which is how a theme applies only the properties it sets.
  static int set(
    int encoded, {
    int languageId = 0,
    int tokenType = OptionalStandardTokenType.notSet,
    bool? containsBalancedBrackets_,
    int fontStyle = FontStyle.notSet,
    int foreground = 0,
    int background = 0,
  }) {
    int languageIdValue = getLanguageId(encoded);
    int tokenTypeValue = getTokenType(encoded);
    int containsBalancedBracketsBit =
        containsBalancedBrackets(encoded) ? 1 : 0;
    int fontStyleValue = getFontStyle(encoded);
    int foregroundValue = getForeground(encoded);
    int backgroundValue = getBackground(encoded);

    if (languageId != 0) languageIdValue = languageId;
    if (tokenType != OptionalStandardTokenType.notSet) {
      tokenTypeValue = _fromOptionalTokenType(tokenType);
    }
    if (containsBalancedBrackets_ != null) {
      containsBalancedBracketsBit = containsBalancedBrackets_ ? 1 : 0;
    }
    if (fontStyle != FontStyle.notSet) fontStyleValue = fontStyle;
    if (foreground != 0) foregroundValue = foreground;
    if (background != 0) backgroundValue = background;

    final int packed = (languageIdValue << languageIdOffset) |
        (tokenTypeValue << tokenTypeOffset) |
        (containsBalancedBracketsBit << balancedBracketsOffset) |
        (fontStyleValue << fontStyleOffset) |
        (foregroundValue << foregroundOffset) |
        (backgroundValue << backgroundOffset);
    // JS ends with `>>> 0`; mask so a negative font-style sign bit cannot escape.
    return packed & 0xFFFFFFFF;
  }
}

/// 1:1: `StandardTokenType` — a const enum.
class StandardTokenType {
  const StandardTokenType._();

  static const int other = 0;
  static const int comment = 1;
  static const int string = 2;
  static const int regEx = 3;
}

/// 1:1: `OptionalStandardTokenType` — same values plus "not set".
///
/// Must have the same values as [StandardTokenType] for the non-sentinel cases.
class OptionalStandardTokenType {
  const OptionalStandardTokenType._();

  static const int other = 0;
  static const int comment = 1;
  static const int string = 2;
  static const int regEx = 3;

  /// Indicates that no token type is set.
  static const int notSet = 8;
}

/// 1:1: `toOptionalTokenType` — an identity cast in TS.
int toOptionalTokenType(int standardType) => standardType;

/// 1:1: `fromOptionalTokenType` — the inverse cast. The TS signature forbids
/// [OptionalStandardTokenType.notSet] at the type level; the runtime behaviour is
/// a plain pass-through.
int _fromOptionalTokenType(int standardType) => standardType;
