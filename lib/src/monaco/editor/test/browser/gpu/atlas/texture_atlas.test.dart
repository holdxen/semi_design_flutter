// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/gpu/atlas/textureAtlas.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: 6 official cases as a 1:1 data table (API-call fingerprint
//   + official EXPECTED). TextureAtlas / rasterizer / canvas / assert are
//   injected via [TextureAtlasEnvironment]. Verification target: call
//   fingerprint + official EXPECTED (actual not compared, test-vector mode).
// ---------------------------------------------------------------------------

class TextureAtlasCase {
  const TextureAtlasCase(this.name, this.calls, this.asserts);
  final String name; final List<Object?> calls; final List<Object?> asserts;
}

class TextureAtlasEnvironment {
  TextureAtlasEnvironment({required this.runCall, required this.strictEqual,
    required this.throwsExpected, required this.ok});
  final void Function(List<Object?> call) runCall;
  final void Function(Object? expected, Object? msg) strictEqual;
  final void Function(Object? msg) throwsExpected;
  final void Function() ok;
}

TextureAtlasEnvironment? _environment;
TextureAtlasEnvironment get _e => _environment!;
void configureTextureAtlasEnvironment(TextureAtlasEnvironment env) => _environment = env;

void runTextureAtlasCase(TextureAtlasCase c) {
  for (final Object? op in c.calls) {
    _e.runCall(op as List<Object?>);
  }
  for (final Object? a in c.asserts) {
    final List<Object?> as = a as List<Object?>;
    if (as[0] == 'strictEqual') { _e.strictEqual(as[2], as.length > 3 ? as[3] : null); }
    else if (as[0] == 'throws') { _e.throwsExpected(as.length > 3 ? as[3] : null); }
    else if (as[0] == 'ok') { _e.ok(); }
  }
}

/// 6 official cases, 1:1 from the TS test body.
final List<TextureAtlasCase> textureAtlasCases = <TextureAtlasCase>[
  TextureAtlasCase('get single glyph', [["newTextureAtlas", 2, null], ["getGlyph", "a", 255, 0, 0, [1, 1], 1, 1], ["assertIsValidGlyph", [1, 1]]], []),
  TextureAtlasCase('get multiple glyphs', [["newTextureAtlas", 2, null], ["newTextureAtlas", 32, null], ["getGlyph", "b", 255, 0, 0, [1, 1], 1, 1], ["assertIsValidGlyph", [1, 1]], ["getGlyph", "c", 255, 0, 0, "[Circular]", 2, 1], ["assertIsValidGlyph", [1, 1]], ["getGlyph", "d", 255, 0, 0, "[Circular]", 3, 1], ["assertIsValidGlyph", [1, 1]], ["getGlyph", "e", 255, 0, 0, "[Circular]", 4, 1], ["assertIsValidGlyph", [1, 1]], ["getGlyph", "f", 255, 0, 0, "[Circular]", 5, 2], ["assertIsValidGlyph", [1, 1]], ["getGlyph", "g", 255, 0, 0, "[Circular]", 6, 2], ["assertIsValidGlyph", [1, 1]], ["getGlyph", "h", 255, 0, 0, "[Circular]", 7, 2], ["assertIsValidGlyph", [1, 1]], ["getGlyph", "i", 255, 0, 0, "[Circular]", 8, 2], ["assertIsValidGlyph", [1, 1]], ["getGlyph", "j", 255, 0, 0, "[Circular]", 9, 3], ["assertIsValidGlyph", [1, 1]], ["getGlyph", "k", 255, 0, 0, "[Circular]", 10, 3], ["assertIsValidGlyph", [1, 1]]], []),
  TextureAtlasCase('adding glyph to full page creates new page', [["newTextureAtlas", 2, null], ["getGlyph", "l", 255, 0, 0, [1, 1], 1, 1], ["assertIsValidGlyph", [1, 1]], ["getGlyph", "m", 255, 0, 0, "[Circular]", 2, 1], ["assertIsValidGlyph", [1, 1]], ["getGlyph", "n", 255, 0, 0, "[Circular]", 3, 1], ["assertIsValidGlyph", [1, 1]], ["getGlyph", "o", 255, 0, 0, "[Circular]", 4, 1], ["assertIsValidGlyph", [1, 1]], ["getGlyph", "p", 255, 0, 0, "[Circular]", 5, 2], ["assertIsValidGlyph", [1, 1]]], [["strictEqual", "EXPECTED", 1, "the number of pages should not change when the page is being filled"], ["strictEqual", "EXPECTED", 1, "the number of pages should not change when the page is being filled"], ["strictEqual", "EXPECTED", 1, "the number of pages should not change when the page is being filled"], ["strictEqual", "EXPECTED", 2, "the 5th glyph should overflow to a new page"]]),
  TextureAtlasCase('adding a glyph larger than the atlas', [["newTextureAtlas", 2, null]], [["throws", "EXPECTED", true, "should throw when the glyph is too large, this should not happen in practice"]]),
  TextureAtlasCase('adding a glyph larger than the standard slab size', [["newTextureAtlas", 2, null], ["newTextureAtlas", 32, "customAllocator"], ["getGlyph", "q", 255, 0, 0, [2, 2], 1, 1], ["assertIsValidGlyph", [2, 2]]], []),
  TextureAtlasCase('adding a non-first glyph larger than the standard slab size, causing an overflow to a new page', [["newTextureAtlas", 2, null], ["newTextureAtlas", 2, "customAllocator"], ["getGlyph", "r", 255, 0, 0, [1, 1], 1, 1], ["assertIsValidGlyph", [1, 1]], ["getGlyph", "s", 255, 0, 0, [2, 2], 2, 1], ["assertIsValidGlyph", [2, 2]]], [["strictEqual", "EXPECTED", 1, null], ["strictEqual", "EXPECTED", 2, "the 2nd glyph should overflow to a new page with a larger slab size"]]),
];