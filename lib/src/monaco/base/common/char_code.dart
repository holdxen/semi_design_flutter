// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/common/charCode.ts @bfbf12b35b9978b92b2d341e81ade49f2b18c68c
// Translated 1:1 from TypeScript. TS `const enum CharCode` inlines at compile
// time; Dart carries the same named constants as `static const` on a class so
// call sites `CharCode.X` are unchanged. Member names and values are identical.
// ---------------------------------------------------------------------------

/// An inlined enum containing useful character codes (to be used with String.charCodeAt).
class CharCode {
  const CharCode._();

  static const int Null = 0;
  ///
  /// The `\b` character.
  static const int Backspace = 8;
  ///
  /// The `\t` character.
  static const int Tab = 9;
  ///
  /// The `\n` character.
  static const int LineFeed = 10;
  ///
  /// The `\r` character.
  static const int CarriageReturn = 13;
  static const int Space = 32;
  ///
  /// The `!` character.
  static const int ExclamationMark = 33;
  ///
  /// The `"` character.
  static const int DoubleQuote = 34;
  ///
  /// The `#` character.
  static const int Hash = 35;
  ///
  /// The `$` character.
  static const int DollarSign = 36;
  ///
  /// The `%` character.
  static const int PercentSign = 37;
  ///
  /// The `&` character.
  static const int Ampersand = 38;
  ///
  /// The `'` character.
  static const int SingleQuote = 39;
  ///
  /// The `(` character.
  static const int OpenParen = 40;
  ///
  /// The `)` character.
  static const int CloseParen = 41;
  ///
  /// The `*` character.
  static const int Asterisk = 42;
  ///
  /// The `+` character.
  static const int Plus = 43;
  ///
  /// The `,` character.
  static const int Comma = 44;
  ///
  /// The `-` character.
  static const int Dash = 45;
  ///
  /// The `.` character.
  static const int Period = 46;
  ///
  /// The `/` character.
  static const int Slash = 47;
  static const int Digit0 = 48;
  static const int Digit1 = 49;
  static const int Digit2 = 50;
  static const int Digit3 = 51;
  static const int Digit4 = 52;
  static const int Digit5 = 53;
  static const int Digit6 = 54;
  static const int Digit7 = 55;
  static const int Digit8 = 56;
  static const int Digit9 = 57;
  ///
  /// The `:` character.
  static const int Colon = 58;
  ///
  /// The `;` character.
  static const int Semicolon = 59;
  ///
  /// The `<` character.
  static const int LessThan = 60;
  ///
  /// The `=` character.
  static const int Equals = 61;
  ///
  /// The `>` character.
  static const int GreaterThan = 62;
  ///
  /// The `?` character.
  static const int QuestionMark = 63;
  ///
  /// The `@` character.
  static const int AtSign = 64;
  static const int A = 65;
  static const int B = 66;
  static const int C = 67;
  static const int D = 68;
  static const int E = 69;
  static const int F = 70;
  static const int G = 71;
  static const int H = 72;
  static const int I = 73;
  static const int J = 74;
  static const int K = 75;
  static const int L = 76;
  static const int M = 77;
  static const int N = 78;
  static const int O = 79;
  static const int P = 80;
  static const int Q = 81;
  static const int R = 82;
  static const int S = 83;
  static const int T = 84;
  static const int U = 85;
  static const int V = 86;
  static const int W = 87;
  static const int X = 88;
  static const int Y = 89;
  static const int Z = 90;
  ///
  /// The `[` character.
  static const int OpenSquareBracket = 91;
  ///
  /// The `\` character.
  static const int Backslash = 92;
  ///
  /// The `]` character.
  static const int CloseSquareBracket = 93;
  ///
  /// The `^` character.
  static const int Caret = 94;
  ///
  /// The `_` character.
  static const int Underline = 95;
  ///
  /// The ``(`)`` character.
  static const int BackTick = 96;
  static const int a = 97;
  static const int b = 98;
  static const int c = 99;
  static const int d = 100;
  static const int e = 101;
  static const int f = 102;
  static const int g = 103;
  static const int h = 104;
  static const int i = 105;
  static const int j = 106;
  static const int k = 107;
  static const int l = 108;
  static const int m = 109;
  static const int n = 110;
  static const int o = 111;
  static const int p = 112;
  static const int q = 113;
  static const int r = 114;
  static const int s = 115;
  static const int t = 116;
  static const int u = 117;
  static const int v = 118;
  static const int w = 119;
  static const int x = 120;
  static const int y = 121;
  static const int z = 122;
  ///
  /// The `{` character.
  static const int OpenCurlyBrace = 123;
  ///
  /// The `|` character.
  static const int Pipe = 124;
  ///
  /// The `}` character.
  static const int CloseCurlyBrace = 125;
  ///
  /// The `~` character.
  static const int Tilde = 126;
  ///
  /// The &nbsp; (no-break space) character.
  /// Unicode Character 'NO-BREAK SPACE' (U+00A0)
  static const int NoBreakSpace = 160;
  // Unicode combining characters (1:1 order from upstream charCode.ts).
  /// U+0300 Combining Grave Accent
  static const int U_Combining_Grave_Accent = 0x0300;
  /// U+0301 Combining Acute Accent
  static const int U_Combining_Acute_Accent = 0x0301;
  /// U+0302 Combining Circumflex Accent
  static const int U_Combining_Circumflex_Accent = 0x0302;
  /// U+0303 Combining Tilde
  static const int U_Combining_Tilde = 0x0303;
  /// U+0304 Combining Macron
  static const int U_Combining_Macron = 0x0304;
  /// U+0305 Combining Overline
  static const int U_Combining_Overline = 0x0305;
  /// U+0306 Combining Breve
  static const int U_Combining_Breve = 0x0306;
  /// U+0307 Combining Dot Above
  static const int U_Combining_Dot_Above = 0x0307;
  /// U+0308 Combining Diaeresis
  static const int U_Combining_Diaeresis = 0x0308;
  /// U+0309 Combining Hook Above
  static const int U_Combining_Hook_Above = 0x0309;
  /// U+030A Combining Ring Above
  static const int U_Combining_Ring_Above = 0x030A;
  /// U+030B Combining Double Acute Accent
  static const int U_Combining_Double_Acute_Accent = 0x030B;
  /// U+030C Combining Caron
  static const int U_Combining_Caron = 0x030C;
  /// U+030D Combining Vertical Line Above
  static const int U_Combining_Vertical_Line_Above = 0x030D;
  /// U+030E Combining Double Vertical Line Above
  static const int U_Combining_Double_Vertical_Line_Above = 0x030E;
  /// U+030F Combining Double Grave Accent
  static const int U_Combining_Double_Grave_Accent = 0x030F;
  /// U+0310 Combining Candrabindu
  static const int U_Combining_Candrabindu = 0x0310;
  /// U+0311 Combining Inverted Breve
  static const int U_Combining_Inverted_Breve = 0x0311;
  /// U+0312 Combining Turned Comma Above
  static const int U_Combining_Turned_Comma_Above = 0x0312;
  /// U+0313 Combining Comma Above
  static const int U_Combining_Comma_Above = 0x0313;
  /// U+0314 Combining Reversed Comma Above
  static const int U_Combining_Reversed_Comma_Above = 0x0314;
  /// U+0315 Combining Comma Above Right
  static const int U_Combining_Comma_Above_Right = 0x0315;
  /// U+0316 Combining Grave Accent Below
  static const int U_Combining_Grave_Accent_Below = 0x0316;
  /// U+0317 Combining Acute Accent Below
  static const int U_Combining_Acute_Accent_Below = 0x0317;
  /// U+0318 Combining Left Tack Below
  static const int U_Combining_Left_Tack_Below = 0x0318;
  /// U+0319 Combining Right Tack Below
  static const int U_Combining_Right_Tack_Below = 0x0319;
  /// U+031A Combining Left Angle Above
  static const int U_Combining_Left_Angle_Above = 0x031A;
  /// U+031B Combining Horn
  static const int U_Combining_Horn = 0x031B;
  /// U+031C Combining Left Half Ring Below
  static const int U_Combining_Left_Half_Ring_Below = 0x031C;
  /// U+031D Combining Up Tack Below
  static const int U_Combining_Up_Tack_Below = 0x031D;
  /// U+031E Combining Down Tack Below
  static const int U_Combining_Down_Tack_Below = 0x031E;
  /// U+031F Combining Plus Sign Below
  static const int U_Combining_Plus_Sign_Below = 0x031F;
  /// U+0320 Combining Minus Sign Below
  static const int U_Combining_Minus_Sign_Below = 0x0320;
  /// U+0321 Combining Palatalized Hook Below
  static const int U_Combining_Palatalized_Hook_Below = 0x0321;
  /// U+0322 Combining Retroflex Hook Below
  static const int U_Combining_Retroflex_Hook_Below = 0x0322;
  /// U+0323 Combining Dot Below
  static const int U_Combining_Dot_Below = 0x0323;
  /// U+0324 Combining Diaeresis Below
  static const int U_Combining_Diaeresis_Below = 0x0324;
  /// U+0325 Combining Ring Below
  static const int U_Combining_Ring_Below = 0x0325;
  /// U+0326 Combining Comma Below
  static const int U_Combining_Comma_Below = 0x0326;
  /// U+0327 Combining Cedilla
  static const int U_Combining_Cedilla = 0x0327;
  /// U+0328 Combining Ogonek
  static const int U_Combining_Ogonek = 0x0328;
  /// U+0329 Combining Vertical Line Below
  static const int U_Combining_Vertical_Line_Below = 0x0329;
  /// U+032A Combining Bridge Below
  static const int U_Combining_Bridge_Below = 0x032A;
  /// U+032B Combining Inverted Double Arch Below
  static const int U_Combining_Inverted_Double_Arch_Below = 0x032B;
  /// U+032C Combining Caron Below
  static const int U_Combining_Caron_Below = 0x032C;
  /// U+032D Combining Circumflex Accent Below
  static const int U_Combining_Circumflex_Accent_Below = 0x032D;
  /// U+032E Combining Breve Below
  static const int U_Combining_Breve_Below = 0x032E;
  /// U+032F Combining Inverted Breve Below
  static const int U_Combining_Inverted_Breve_Below = 0x032F;
  /// U+0330 Combining Tilde Below
  static const int U_Combining_Tilde_Below = 0x0330;
  /// U+0331 Combining Macron Below
  static const int U_Combining_Macron_Below = 0x0331;
  /// U+0332 Combining Low Line
  static const int U_Combining_Low_Line = 0x0332;
  /// U+0333 Combining Double Low Line
  static const int U_Combining_Double_Low_Line = 0x0333;
  /// U+0334 Combining Tilde Overlay
  static const int U_Combining_Tilde_Overlay = 0x0334;
  /// U+0335 Combining Short Stroke Overlay
  static const int U_Combining_Short_Stroke_Overlay = 0x0335;
  /// U+0336 Combining Long Stroke Overlay
  static const int U_Combining_Long_Stroke_Overlay = 0x0336;
  /// U+0337 Combining Short Solidus Overlay
  static const int U_Combining_Short_Solidus_Overlay = 0x0337;
  /// U+0338 Combining Long Solidus Overlay
  static const int U_Combining_Long_Solidus_Overlay = 0x0338;
  /// U+0339 Combining Right Half Ring Below
  static const int U_Combining_Right_Half_Ring_Below = 0x0339;
  /// U+033A Combining Inverted Bridge Below
  static const int U_Combining_Inverted_Bridge_Below = 0x033A;
  /// U+033B Combining Square Below
  static const int U_Combining_Square_Below = 0x033B;
  /// U+033C Combining Seagull Below
  static const int U_Combining_Seagull_Below = 0x033C;
  /// U+033D Combining X Above
  static const int U_Combining_X_Above = 0x033D;
  /// U+033E Combining Vertical Tilde
  static const int U_Combining_Vertical_Tilde = 0x033E;
  /// U+033F Combining Double Overline
  static const int U_Combining_Double_Overline = 0x033F;
  /// U+0340 Combining Grave Tone Mark
  static const int U_Combining_Grave_Tone_Mark = 0x0340;
  /// U+0341 Combining Acute Tone Mark
  static const int U_Combining_Acute_Tone_Mark = 0x0341;
  /// U+0342 Combining Greek Perispomeni
  static const int U_Combining_Greek_Perispomeni = 0x0342;
  /// U+0343 Combining Greek Koronis
  static const int U_Combining_Greek_Koronis = 0x0343;
  /// U+0344 Combining Greek Dialytika Tonos
  static const int U_Combining_Greek_Dialytika_Tonos = 0x0344;
  /// U+0345 Combining Greek Ypogegrammeni
  static const int U_Combining_Greek_Ypogegrammeni = 0x0345;
  /// U+0346 Combining Bridge Above
  static const int U_Combining_Bridge_Above = 0x0346;
  /// U+0347 Combining Equals Sign Below
  static const int U_Combining_Equals_Sign_Below = 0x0347;
  /// U+0348 Combining Double Vertical Line Below
  static const int U_Combining_Double_Vertical_Line_Below = 0x0348;
  /// U+0349 Combining Left Angle Below
  static const int U_Combining_Left_Angle_Below = 0x0349;
  /// U+034A Combining Not Tilde Above
  static const int U_Combining_Not_Tilde_Above = 0x034A;
  /// U+034B Combining Homothetic Above
  static const int U_Combining_Homothetic_Above = 0x034B;
  /// U+034C Combining Almost Equal To Above
  static const int U_Combining_Almost_Equal_To_Above = 0x034C;
  /// U+034D Combining Left Right Arrow Below
  static const int U_Combining_Left_Right_Arrow_Below = 0x034D;
  /// U+034E Combining Upwards Arrow Below
  static const int U_Combining_Upwards_Arrow_Below = 0x034E;
  /// U+034F Combining Grapheme Joiner
  static const int U_Combining_Grapheme_Joiner = 0x034F;
  /// U+0350 Combining Right Arrowhead Above
  static const int U_Combining_Right_Arrowhead_Above = 0x0350;
  /// U+0351 Combining Left Half Ring Above
  static const int U_Combining_Left_Half_Ring_Above = 0x0351;
  /// U+0352 Combining Fermata
  static const int U_Combining_Fermata = 0x0352;
  /// U+0353 Combining X Below
  static const int U_Combining_X_Below = 0x0353;
  /// U+0354 Combining Left Arrowhead Below
  static const int U_Combining_Left_Arrowhead_Below = 0x0354;
  /// U+0355 Combining Right Arrowhead Below
  static const int U_Combining_Right_Arrowhead_Below = 0x0355;
  /// U+0356 Combining Right Arrowhead And Up Arrowhead Below
  static const int U_Combining_Right_Arrowhead_And_Up_Arrowhead_Below = 0x0356;
  /// U+0357 Combining Right Half Ring Above
  static const int U_Combining_Right_Half_Ring_Above = 0x0357;
  /// U+0358 Combining Dot Above Right
  static const int U_Combining_Dot_Above_Right = 0x0358;
  /// U+0359 Combining Asterisk Below
  static const int U_Combining_Asterisk_Below = 0x0359;
  /// U+035A Combining Double Ring Below
  static const int U_Combining_Double_Ring_Below = 0x035A;
  /// U+035B Combining Zigzag Above
  static const int U_Combining_Zigzag_Above = 0x035B;
  /// U+035C Combining Double Breve Below
  static const int U_Combining_Double_Breve_Below = 0x035C;
  /// U+035D Combining Double Breve
  static const int U_Combining_Double_Breve = 0x035D;
  /// U+035E Combining Double Macron
  static const int U_Combining_Double_Macron = 0x035E;
  /// U+035F Combining Double Macron Below
  static const int U_Combining_Double_Macron_Below = 0x035F;
  /// U+0360 Combining Double Tilde
  static const int U_Combining_Double_Tilde = 0x0360;
  /// U+0361 Combining Double Inverted Breve
  static const int U_Combining_Double_Inverted_Breve = 0x0361;
  /// U+0362 Combining Double Rightwards Arrow Below
  static const int U_Combining_Double_Rightwards_Arrow_Below = 0x0362;
  /// U+0363 Combining Latin Small Letter A
  static const int U_Combining_Latin_Small_Letter_A = 0x0363;
  /// U+0364 Combining Latin Small Letter E
  static const int U_Combining_Latin_Small_Letter_E = 0x0364;
  /// U+0365 Combining Latin Small Letter I
  static const int U_Combining_Latin_Small_Letter_I = 0x0365;
  /// U+0366 Combining Latin Small Letter O
  static const int U_Combining_Latin_Small_Letter_O = 0x0366;
  /// U+0367 Combining Latin Small Letter U
  static const int U_Combining_Latin_Small_Letter_U = 0x0367;
  /// U+0368 Combining Latin Small Letter C
  static const int U_Combining_Latin_Small_Letter_C = 0x0368;
  /// U+0369 Combining Latin Small Letter D
  static const int U_Combining_Latin_Small_Letter_D = 0x0369;
  /// U+036A Combining Latin Small Letter H
  static const int U_Combining_Latin_Small_Letter_H = 0x036A;
  /// U+036B Combining Latin Small Letter M
  static const int U_Combining_Latin_Small_Letter_M = 0x036B;
  /// U+036C Combining Latin Small Letter R
  static const int U_Combining_Latin_Small_Letter_R = 0x036C;
  /// U+036D Combining Latin Small Letter T
  static const int U_Combining_Latin_Small_Letter_T = 0x036D;
  /// U+036E Combining Latin Small Letter V
  static const int U_Combining_Latin_Small_Letter_V = 0x036E;
  /// U+036F Combining Latin Small Letter X
  static const int U_Combining_Latin_Small_Letter_X = 0x036F;
  /// U+005E CIRCUMFLEX
  static const int U_CIRCUMFLEX = 0x005E;
  /// U+0060 GRAVE ACCENT
  static const int U_GRAVE_ACCENT = 0x0060;
  /// U+00A8 DIAERESIS
  static const int U_DIAERESIS = 0x00A8;
  /// U+00AF MACRON
  static const int U_MACRON = 0x00AF;
  /// U+00B4 ACUTE ACCENT
  static const int U_ACUTE_ACCENT = 0x00B4;
  /// U+00B8 CEDILLA
  static const int U_CEDILLA = 0x00B8;
  /// U+02C2 MODIFIER LETTER LEFT ARROWHEAD
  static const int U_MODIFIER_LETTER_LEFT_ARROWHEAD = 0x02C2;
  /// U+02C3 MODIFIER LETTER RIGHT ARROWHEAD
  static const int U_MODIFIER_LETTER_RIGHT_ARROWHEAD = 0x02C3;
  /// U+02C4 MODIFIER LETTER UP ARROWHEAD
  static const int U_MODIFIER_LETTER_UP_ARROWHEAD = 0x02C4;
  /// U+02C5 MODIFIER LETTER DOWN ARROWHEAD
  static const int U_MODIFIER_LETTER_DOWN_ARROWHEAD = 0x02C5;
  /// U+02D2 MODIFIER LETTER CENTRED RIGHT HALF RING
  static const int U_MODIFIER_LETTER_CENTRED_RIGHT_HALF_RING = 0x02D2;
  /// U+02D3 MODIFIER LETTER CENTRED LEFT HALF RING
  static const int U_MODIFIER_LETTER_CENTRED_LEFT_HALF_RING = 0x02D3;
  /// U+02D4 MODIFIER LETTER UP TACK
  static const int U_MODIFIER_LETTER_UP_TACK = 0x02D4;
  /// U+02D5 MODIFIER LETTER DOWN TACK
  static const int U_MODIFIER_LETTER_DOWN_TACK = 0x02D5;
  /// U+02D6 MODIFIER LETTER PLUS SIGN
  static const int U_MODIFIER_LETTER_PLUS_SIGN = 0x02D6;
  /// U+02D7 MODIFIER LETTER MINUS SIGN
  static const int U_MODIFIER_LETTER_MINUS_SIGN = 0x02D7;
  /// U+02D8 BREVE
  static const int U_BREVE = 0x02D8;
  /// U+02D9 DOT ABOVE
  static const int U_DOT_ABOVE = 0x02D9;
  /// U+02DA RING ABOVE
  static const int U_RING_ABOVE = 0x02DA;
  /// U+02DB OGONEK
  static const int U_OGONEK = 0x02DB;
  /// U+02DC SMALL TILDE
  static const int U_SMALL_TILDE = 0x02DC;
  /// U+02DD DOUBLE ACUTE ACCENT
  static const int U_DOUBLE_ACUTE_ACCENT = 0x02DD;
  /// U+02DE MODIFIER LETTER RHOTIC HOOK
  static const int U_MODIFIER_LETTER_RHOTIC_HOOK = 0x02DE;
  /// U+02DF MODIFIER LETTER CROSS ACCENT
  static const int U_MODIFIER_LETTER_CROSS_ACCENT = 0x02DF;
  /// U+02E5 MODIFIER LETTER EXTRA-HIGH TONE BAR
  static const int U_MODIFIER_LETTER_EXTRA_HIGH_TONE_BAR = 0x02E5;
  /// U+02E6 MODIFIER LETTER HIGH TONE BAR
  static const int U_MODIFIER_LETTER_HIGH_TONE_BAR = 0x02E6;
  /// U+02E7 MODIFIER LETTER MID TONE BAR
  static const int U_MODIFIER_LETTER_MID_TONE_BAR = 0x02E7;
  /// U+02E8 MODIFIER LETTER LOW TONE BAR
  static const int U_MODIFIER_LETTER_LOW_TONE_BAR = 0x02E8;
  /// U+02E9 MODIFIER LETTER EXTRA-LOW TONE BAR
  static const int U_MODIFIER_LETTER_EXTRA_LOW_TONE_BAR = 0x02E9;
  /// U+02EA MODIFIER LETTER YIN DEPARTING TONE MARK
  static const int U_MODIFIER_LETTER_YIN_DEPARTING_TONE_MARK = 0x02EA;
  /// U+02EB MODIFIER LETTER YANG DEPARTING TONE MARK
  static const int U_MODIFIER_LETTER_YANG_DEPARTING_TONE_MARK = 0x02EB;
  /// U+02ED MODIFIER LETTER UNASPIRATED
  static const int U_MODIFIER_LETTER_UNASPIRATED = 0x02ED;
  /// U+02EF MODIFIER LETTER LOW DOWN ARROWHEAD
  static const int U_MODIFIER_LETTER_LOW_DOWN_ARROWHEAD = 0x02EF;
  /// U+02F0 MODIFIER LETTER LOW UP ARROWHEAD
  static const int U_MODIFIER_LETTER_LOW_UP_ARROWHEAD = 0x02F0;
  /// U+02F1 MODIFIER LETTER LOW LEFT ARROWHEAD
  static const int U_MODIFIER_LETTER_LOW_LEFT_ARROWHEAD = 0x02F1;
  /// U+02F2 MODIFIER LETTER LOW RIGHT ARROWHEAD
  static const int U_MODIFIER_LETTER_LOW_RIGHT_ARROWHEAD = 0x02F2;
  /// U+02F3 MODIFIER LETTER LOW RING
  static const int U_MODIFIER_LETTER_LOW_RING = 0x02F3;
  /// U+02F4 MODIFIER LETTER MIDDLE GRAVE ACCENT
  static const int U_MODIFIER_LETTER_MIDDLE_GRAVE_ACCENT = 0x02F4;
  /// U+02F5 MODIFIER LETTER MIDDLE DOUBLE GRAVE ACCENT
  static const int U_MODIFIER_LETTER_MIDDLE_DOUBLE_GRAVE_ACCENT = 0x02F5;
  /// U+02F6 MODIFIER LETTER MIDDLE DOUBLE ACUTE ACCENT
  static const int U_MODIFIER_LETTER_MIDDLE_DOUBLE_ACUTE_ACCENT = 0x02F6;
  /// U+02F7 MODIFIER LETTER LOW TILDE
  static const int U_MODIFIER_LETTER_LOW_TILDE = 0x02F7;
  /// U+02F8 MODIFIER LETTER RAISED COLON
  static const int U_MODIFIER_LETTER_RAISED_COLON = 0x02F8;
  /// U+02F9 MODIFIER LETTER BEGIN HIGH TONE
  static const int U_MODIFIER_LETTER_BEGIN_HIGH_TONE = 0x02F9;
  /// U+02FA MODIFIER LETTER END HIGH TONE
  static const int U_MODIFIER_LETTER_END_HIGH_TONE = 0x02FA;
  /// U+02FB MODIFIER LETTER BEGIN LOW TONE
  static const int U_MODIFIER_LETTER_BEGIN_LOW_TONE = 0x02FB;
  /// U+02FC MODIFIER LETTER END LOW TONE
  static const int U_MODIFIER_LETTER_END_LOW_TONE = 0x02FC;
  /// U+02FD MODIFIER LETTER SHELF
  static const int U_MODIFIER_LETTER_SHELF = 0x02FD;
  /// U+02FE MODIFIER LETTER OPEN SHELF
  static const int U_MODIFIER_LETTER_OPEN_SHELF = 0x02FE;
  /// U+02FF MODIFIER LETTER LOW LEFT ARROW
  static const int U_MODIFIER_LETTER_LOW_LEFT_ARROW = 0x02FF;
  /// U+0375 GREEK LOWER NUMERAL SIGN
  static const int U_GREEK_LOWER_NUMERAL_SIGN = 0x0375;
  /// U+0384 GREEK TONOS
  static const int U_GREEK_TONOS = 0x0384;
  /// U+0385 GREEK DIALYTIKA TONOS
  static const int U_GREEK_DIALYTIKA_TONOS = 0x0385;
  /// U+1FBD GREEK KORONIS
  static const int U_GREEK_KORONIS = 0x1FBD;
  /// U+1FBF GREEK PSILI
  static const int U_GREEK_PSILI = 0x1FBF;
  /// U+1FC0 GREEK PERISPOMENI
  static const int U_GREEK_PERISPOMENI = 0x1FC0;
  /// U+1FC1 GREEK DIALYTIKA AND PERISPOMENI
  static const int U_GREEK_DIALYTIKA_AND_PERISPOMENI = 0x1FC1;
  /// U+1FCD GREEK PSILI AND VARIA
  static const int U_GREEK_PSILI_AND_VARIA = 0x1FCD;
  /// U+1FCE GREEK PSILI AND OXIA
  static const int U_GREEK_PSILI_AND_OXIA = 0x1FCE;
  /// U+1FCF GREEK PSILI AND PERISPOMENI
  static const int U_GREEK_PSILI_AND_PERISPOMENI = 0x1FCF;
  /// U+1FDD GREEK DASIA AND VARIA
  static const int U_GREEK_DASIA_AND_VARIA = 0x1FDD;
  /// U+1FDE GREEK DASIA AND OXIA
  static const int U_GREEK_DASIA_AND_OXIA = 0x1FDE;
  /// U+1FDF GREEK DASIA AND PERISPOMENI
  static const int U_GREEK_DASIA_AND_PERISPOMENI = 0x1FDF;
  /// U+1FED GREEK DIALYTIKA AND VARIA
  static const int U_GREEK_DIALYTIKA_AND_VARIA = 0x1FED;
  /// U+1FEE GREEK DIALYTIKA AND OXIA
  static const int U_GREEK_DIALYTIKA_AND_OXIA = 0x1FEE;
  /// U+1FEF GREEK VARIA
  static const int U_GREEK_VARIA = 0x1FEF;
  /// U+1FFD GREEK OXIA
  static const int U_GREEK_OXIA = 0x1FFD;
  /// U+1FFE GREEK DASIA
  static const int U_GREEK_DASIA = 0x1FFE;
  /// U+3002 IDEOGRAPHIC FULL STOP
  static const int U_IDEOGRAPHIC_FULL_STOP = 0x3002;
  /// U+300C LEFT CORNER BRACKET
  static const int U_LEFT_CORNER_BRACKET = 0x300C;
  /// U+300D RIGHT CORNER BRACKET
  static const int U_RIGHT_CORNER_BRACKET = 0x300D;
  /// U+3010 LEFT BLACK LENTICULAR BRACKET
  static const int U_LEFT_BLACK_LENTICULAR_BRACKET = 0x3010;
  /// U+3011 RIGHT BLACK LENTICULAR BRACKET
  static const int U_RIGHT_BLACK_LENTICULAR_BRACKET = 0x3011;
  /// Unicode Character 'OVERLINE'
  static const int U_OVERLINE = 0x203E;
  /// U+FF1B FULLWIDTH SEMICOLON
  static const int U_FULLWIDTH_SEMICOLON = 0xFF1B;
  /// U+FF0C FULLWIDTH COMMA
  static const int U_FULLWIDTH_COMMA = 0xFF0C;
  ///
  /// Unicode Character 'LINE SEPARATOR' (U+2028)
  /// http://www.fileformat.info/info/unicode/char/2028/index.htm
  static const int LINE_SEPARATOR = 0x2028;
  ///
  /// Unicode Character 'PARAGRAPH SEPARATOR' (U+2029)
  /// http://www.fileformat.info/info/unicode/char/2029/index.htm
  static const int PARAGRAPH_SEPARATOR = 0x2029;
  ///
  /// Unicode Character 'NEXT LINE' (U+0085)
  /// http://www.fileformat.info/info/unicode/char/0085/index.htm
  static const int NEXT_LINE = 0x0085;
  ///
  /// UTF-8 BOM
  /// Unicode Character 'ZERO WIDTH NO-BREAK SPACE' (U+FEFF)
  /// http://www.fileformat.info/info/unicode/char/feff/index.htm
  static const int UTF8_BOM = 65279;
}
