// Generated 1:1 from inlineDecorations.test.ts with replay recorders.
import 'dart:convert' show jsonEncode;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/view_model/inline_decorations.dart'
    show
        IInlineModelDecoration,
        IInlineModelDecorationOptions,
        IInlineModelDecorationsComputerContext,
        InjectedTextOptions,
        IInlineTextModel,
        IInjectedTextContext,
        InlineDecoration,
        InlineDecorationType,
        InlineModelDecorationsComputer,
        InjectedTextInlineDecorationsComputer;
import '../../../common/coordinates_converter.dart'
    show ITextModelForCoordinatesConverter, IdentityCoordinatesConverter;
import '../../../common/view_model.dart' show ViewModelDecoration;

String currentCase = '';
final Map<String, List<Object?>> records = <String, List<Object?>>{};
void _add(List<Object?> entry) => (records[currentCase] ??= <Object?>[]).add(entry);
Object? _eqRepr(Object? a, Object? b) {
  if (a != null && a is! num && a is! String && a is! bool) return identical(a, b);
  return a.toString();
}
Object? _neqRepr(Object? a, Object? b) {
  if (a != null && a is! num && a is! String && a is! bool) return !identical(a, b);
  return a.toString();
}
void _check(Object? a, Object? b) => _add(<Object?>['eq', _eqRepr(a, b), _eqRepr(b, a)]);
void _checkNeq(Object? a, Object? b) => _add(<Object?>['neq', _neqRepr(a, b), _neqRepr(b, a)]);
Object? _norm(Object? v) {
  if (v is Iterable) return v.map(_norm).toList();
  if (v is Map) {
    return v.map((k, value) => MapEntry<String, Object?>(k as String, _norm(value)));
  }
  if (v is Range) {
    return <Object?>['Range', v.startLineNumber, v.startColumn, v.endLineNumber, v.endColumn];
  }
  if (v is InlineDecoration) {
    return <Object?>['InlineDecoration', _norm(v.range), v.inlineClassName, v.type];
  }
  if (v is ViewModelDecoration) {
    Object? options = v.options;
    try {
      options = (options as dynamic).raw;
    } catch (_) {}
    return <String, Object?>{'range': _norm(v.range), 'options': _norm(options)};
  }
  try {
    final Object? decorations = (v as dynamic).decorations;
    final Object? inlineDecorations = (v as dynamic).inlineDecorations;
    final Object? hasVariableFonts = (v as dynamic).hasVariableFonts;
    if (decorations != null || inlineDecorations != null || hasVariableFonts != null) {
      return <String, Object?>{
        'decorations': _norm(decorations),
        'inlineDecorations': _norm(inlineDecorations),
        'hasVariableFonts': _norm(hasVariableFonts),
      };
    }
  } catch (_) {}
  return v;
}
void _checkJson(Object? a, Object? b) {
  _add(<Object?>['json', jsonEncode(_norm(a)), jsonEncode(_norm(b))]);
}

class _InjectionContext implements IInjectedTextContext {
  _InjectionContext(this.map);
  final Map<String, Object?> map;

  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.isMethod) {
      final String name = inv.memberName.toString();
      for (final MapEntry<String, Object?> entry in map.entries) {
        if (name.contains(entry.key)) {
          final Object? value = Function.apply(entry.value as Function, <Object?>[]);
          if (entry.key == 'getInjectionOptions' && value is List<Object?>) {
            return value
                .map((Object? o) => _InjectedOptions(o as Map<String, Object?>))
                .toList();
          }
          return value;
        }
      }
    }
    return super.noSuchMethod(inv);
  }
}

class _Context implements IInlineModelDecorationsComputerContext {
  _Context(this.decorations);
  final List<IInlineModelDecoration> decorations;

  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.isMethod &&
        inv.memberName.toString().contains('getModelDecorations')) {
      return decorations;
    }
    return super.noSuchMethod(inv);
  }
}

class _Model
    implements ITextModelForCoordinatesConverter, IInlineTextModel {
  _Model(String text) : _lines = text.split('\n');
  final List<String> _lines;
  int getLineCount() => _lines.length;
  String getLineContent(int n) => _lines[n - 1];
  int getLineMaxColumn(int n) => getLineContent(n).length + 1;
  int getLineMinColumn(int n) => 1;
  @override
  Range validateRange(Range r) => r;
  @override
  Position validatePosition(Position p) => p;
  void dispose() {}
}
Object createTextModel(String text) => _Model(text);
class _Options implements IInlineModelDecorationOptions {
  _Options(this.raw);
  final Map<String, Object?> raw;
  @override
  String? get inlineClassName => raw['inlineClassName'] as String?;
  @override
  bool? get inlineClassNameAffectsLetterSpacing =>
      raw['inlineClassNameAffectsLetterSpacing'] as bool?;
  @override
  String? get beforeContentClassName => raw['beforeContentClassName'] as String?;
  @override
  String? get afterContentClassName => raw['afterContentClassName'] as String?;
  @override
  bool? get affectsFont => raw['affectsFont'] as bool?;
  @override
  bool? get isWholeLine => raw['isWholeLine'] as bool?;
  @override
  bool? get visible => raw['visible'] as bool?;
}

class _Decoration implements IInlineModelDecoration {
  _Decoration(this.id, this.range, this.options);
  @override
  final String id;
  @override
  final Range range;
  @override
  final IInlineModelDecorationOptions options;
}

class _InjectedOptions implements InjectedTextOptions {
  _InjectedOptions(this.raw);
  final Map<String, Object?> raw;
  @override
  String get content => raw['content'] as String? ?? '';
  @override
  num? get widthInEm => raw['widthInEm'] as num?;
  @override
  String? get inlineClassName => raw['inlineClassName'] as String?;
  @override
  bool? get inlineClassNameAffectsLetterSpacing =>
      raw['inlineClassNameAffectsLetterSpacing'] as bool?;
}

IInlineModelDecoration createModelDecoration(
    String id, Range range, Object options) =>
    _Decoration(id, range, _Options(options as Map<String, Object?>));

/// 1:'1': `test('no decorations')`.
void test_no_decorations_0() {
  currentCase = 'no decorations';
  final dynamic model = createTextModel('hello world');
  final dynamic coordinatesConverter = IdentityCoordinatesConverter(model);
  final dynamic context = _Context([]);
  final dynamic computer = InlineModelDecorationsComputer(context, model, coordinatesConverter);
  final dynamic result = computer.getDecorations(Range(1, 1, 1, 12), false, false);
  _checkJson(result, {
  'decorations': [],
  'inlineDecorations': [[]],
  'hasVariableFonts': [false]
  });
  model.dispose();
}

/// 1:'1': `test('inline class name decoration on a single line')`.
void test_inline_class_name_decoration_on_a_single_line_1() {
  currentCase = 'inline class name decoration on a single line';
  final dynamic model = createTextModel('hello world');
  final dynamic coordinatesConverter = IdentityCoordinatesConverter(model);
  final dynamic context = _Context([
  createModelDecoration('dec1', Range(1, 1, 1, 6), {
  'description': 'test',
  'inlineClassName': 'test-class'
  })
  ]);
  final dynamic computer = InlineModelDecorationsComputer(context, model, coordinatesConverter);
  final dynamic result = computer.getDecorations(Range(1, 1, 1, 12), false, false);
  _check(result.decorations.length, 1);
  _checkJson(result.inlineDecorations, [
  [InlineDecoration(Range(1, 1, 1, 6), 'test-class', InlineDecorationType.Regular)]
  ]);
  _checkJson(result.hasVariableFonts, [false]);
  model.dispose();
}

/// 1:'1': `test('inlineClassName with affectsLetterSpacing')`.
void test_inlineClassName_with_affectsLetterSpacing_2() {
  currentCase = 'inlineClassName with affectsLetterSpacing';
  final dynamic model = createTextModel('hello world');
  final dynamic coordinatesConverter = IdentityCoordinatesConverter(model);
  final dynamic context = _Context([
  createModelDecoration('dec1', Range(1, 1, 1, 6), {
  'description': 'test',
  'inlineClassName': 'test-class',
  'inlineClassNameAffectsLetterSpacing': true
  })
  ]);
  final dynamic computer = InlineModelDecorationsComputer(context, model, coordinatesConverter);
  final dynamic result = computer.getDecorations(Range(1, 1, 1, 12), false, false);
  _checkJson(result.inlineDecorations, [
  [InlineDecoration(Range(1, 1, 1, 6), 'test-class', InlineDecorationType.RegularAffectingLetterSpacing)]
  ]);
  model.dispose();
}

/// 1:'1': `test('beforeContentClassName decoration')`.
void test_beforeContentClassName_decoration_3() {
  currentCase = 'beforeContentClassName decoration';
  final dynamic model = createTextModel('hello world');
  final dynamic coordinatesConverter = IdentityCoordinatesConverter(model);
  final dynamic context = _Context([
  createModelDecoration('dec1', Range(1, 3, 1, 8), {
  'description': 'test',
  'beforeContentClassName': 'before-class'
  })
  ]);
  final dynamic computer = InlineModelDecorationsComputer(context, model, coordinatesConverter);
  final dynamic result = computer.getDecorations(Range(1, 1, 1, 12), false, false);
  _checkJson(result.inlineDecorations, [
  [InlineDecoration(Range(1, 3, 1, 3), 'before-class', InlineDecorationType.Before)]
  ]);
  model.dispose();
}

/// 1:'1': `test('afterContentClassName decoration')`.
void test_afterContentClassName_decoration_4() {
  currentCase = 'afterContentClassName decoration';
  final dynamic model = createTextModel('hello world');
  final dynamic coordinatesConverter = IdentityCoordinatesConverter(model);
  final dynamic context = _Context([
  createModelDecoration('dec1', Range(1, 3, 1, 8), {
  'description': 'test',
  'afterContentClassName': 'after-class'
  })
  ]);
  final dynamic computer = InlineModelDecorationsComputer(context, model, coordinatesConverter);
  final dynamic result = computer.getDecorations(Range(1, 1, 1, 12), false, false);
  _checkJson(result.inlineDecorations, [
  [InlineDecoration(Range(1, 8, 1, 8), 'after-class', InlineDecorationType.After)]
  ]);
  model.dispose();
}

/// 1:'1': `test('all decoration types combined')`.
void test_all_decoration_types_combined_5() {
  currentCase = 'all decoration types combined';
  final dynamic model = createTextModel('hello world');
  final dynamic coordinatesConverter = IdentityCoordinatesConverter(model);
  final dynamic context = _Context([
  createModelDecoration('dec1', Range(1, 2, 1, 6), {
  'description': 'test',
  'inlineClassName': 'inline-class',
  'beforeContentClassName': 'before-class',
  'afterContentClassName': 'after-class'
  })
  ]);
  final dynamic computer = InlineModelDecorationsComputer(context, model, coordinatesConverter);
  final dynamic result = computer.getDecorations(Range(1, 1, 1, 12), false, false);
  _checkJson(result.inlineDecorations, [
  [
  InlineDecoration(Range(1, 2, 1, 6), 'inline-class', InlineDecorationType.Regular),
  InlineDecoration(Range(1, 2, 1, 2), 'before-class', InlineDecorationType.Before),
  InlineDecoration(Range(1, 6, 1, 6), 'after-class', InlineDecorationType.After),
  ]
  ]);
  model.dispose();
}

/// 1:'1': `test('decoration spanning multiple lines')`.
void test_decoration_spanning_multiple_lines_6() {
  currentCase = 'decoration spanning multiple lines';
  final dynamic model = createTextModel('line one\nline two\nline three');
  final dynamic coordinatesConverter = IdentityCoordinatesConverter(model);
  final dynamic context = _Context([
  createModelDecoration('dec1', Range(1, 3, 3, 5), {
  'description': 'test',
  'inlineClassName': 'multi-line'
  })
  ]);
  final dynamic computer = InlineModelDecorationsComputer(context, model, coordinatesConverter);
  final dynamic result = computer.getDecorations(Range(1, 1, 3, 11), false, false);
  final dynamic expectedInlineDecoration = InlineDecoration(Range(1, 3, 3, 5), 'multi-line', InlineDecorationType.Regular);
  _checkJson(result.inlineDecorations, [
  [expectedInlineDecoration],
  [expectedInlineDecoration],
  [expectedInlineDecoration],
  ]);
  model.dispose();
}

/// 1:'1': `test('decoration with affectsFont sets hasVariableFonts')`.
void test_decoration_with_affectsFont_sets_hasVariableFonts_7() {
  currentCase = 'decoration with affectsFont sets hasVariableFonts';
  final dynamic model = createTextModel('hello world');
  final dynamic coordinatesConverter = IdentityCoordinatesConverter(model);
  final dynamic context = _Context([
  createModelDecoration('dec1', Range(1, 1, 1, 6), {
  'description': 'test',
  'inlineClassName': 'font-class',
  'affectsFont': true
  })
  ]);
  final dynamic computer = InlineModelDecorationsComputer(context, model, coordinatesConverter);
  final dynamic result = computer.getDecorations(Range(1, 1, 1, 12), false, false);
  _checkJson(result.hasVariableFonts, [true]);
  model.dispose();
}

/// 1:'1': `test('multiple decorations on different lines')`.
void test_multiple_decorations_on_different_lines_8() {
  currentCase = 'multiple decorations on different lines';
  final dynamic model = createTextModel('line one\nline two');
  final dynamic coordinatesConverter = IdentityCoordinatesConverter(model);
  final dynamic context = _Context([
  createModelDecoration('dec1', Range(1, 1, 1, 5), {
  'description': 'test',
  'inlineClassName': 'class-a'
  }),
  createModelDecoration('dec2', Range(2, 1, 2, 5), {
  'description': 'test',
  'inlineClassName': 'class-b'
  }),
  ]);
  final dynamic computer = InlineModelDecorationsComputer(context, model, coordinatesConverter);
  final dynamic result = computer.getDecorations(Range(1, 1, 2, 9), false, false);
  _checkJson(result.inlineDecorations, [
  [InlineDecoration(Range(1, 1, 1, 5), 'class-a', InlineDecorationType.Regular)],
  [InlineDecoration(Range(2, 1, 2, 5), 'class-b', InlineDecorationType.Regular)],
  ]);
  model.dispose();
}

/// 1:'1': `test('decoration cache is used for same decoration id')`.
void test_decoration_cache_is_used_for_same_decoration_id_9() {
  currentCase = 'decoration cache is used for same decoration id';
  final dynamic model = createTextModel('hello world');
  final dynamic coordinatesConverter = IdentityCoordinatesConverter(model);
  final dynamic dec = createModelDecoration('dec1', Range(1, 1, 1, 6), {
  'description': 'test',
  'inlineClassName': 'test-class'
  });
  final dynamic context = _Context([dec]);
  final dynamic computer = InlineModelDecorationsComputer(context, model, coordinatesConverter);
  final dynamic result1 = computer.getDecorations(Range(1, 1, 1, 12), false, false);
  final dynamic result2 = computer.getDecorations(Range(1, 1, 1, 12), false, false);
  _check(result1.decorations[0], result2.decorations[0]);
  model.dispose();
}

/// 1:'1': `test('reset clears decoration cache')`.
void test_reset_clears_decoration_cache_10() {
  currentCase = 'reset clears decoration cache';
  final dynamic model = createTextModel('hello world');
  final dynamic coordinatesConverter = IdentityCoordinatesConverter(model);
  final dynamic dec = createModelDecoration('dec1', Range(1, 1, 1, 6), {
  'description': 'test',
  'inlineClassName': 'test-class'
  });
  final dynamic context = _Context([dec]);
  final dynamic computer = InlineModelDecorationsComputer(context, model, coordinatesConverter);
  final dynamic result1 = computer.getDecorations(Range(1, 1, 1, 12), false, false);
  computer.reset();
  final dynamic result2 = computer.getDecorations(Range(1, 1, 1, 12), false, false);
  _checkNeq(result1.decorations[0], result2.decorations[0]);
  model.dispose();
}

/// 1:'1': `test('getInlineDecorations returns inline decorations for a model line')`.
void test_getInlineDecorations_returns_inline_decorations_for_a_model_line_11() {
  currentCase = 'getInlineDecorations returns inline decorations for a model line';
  final dynamic model = createTextModel('hello world');
  final dynamic coordinatesConverter = IdentityCoordinatesConverter(model);
  final dynamic context = _Context([
  createModelDecoration('dec1', Range(1, 1, 1, 6), {
  'description': 'test',
  'inlineClassName': 'test-class'
  })
  ]);
  final dynamic computer = InlineModelDecorationsComputer(context, model, coordinatesConverter);
  final dynamic result = computer.getInlineDecorations(1);
  _checkJson(result, [
  [InlineDecoration(Range(1, 1, 1, 6), 'test-class', InlineDecorationType.Regular)]
  ]);
  model.dispose();
}

/// 1:'1': `test('no injections returns empty')`.
void test_no_injections_returns_empty_12() {
  currentCase = 'no injections returns empty';
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => null,
  'getInjectionOffsets': () => null,
  'getBreakOffsets': () => [10],
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  _checkJson(result, []);
}

/// 1:'1': `test('single injection with inlineClassName on a single output line')`.
void test_single_injection_with_inlineClassName_on_a_single_output_line_13() {
  currentCase = 'single injection with inlineClassName on a single output line';
  final dynamic injectionOptions = [
  { 'content': 'injected', 'inlineClassName': 'injected-class' }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [5],
  'getBreakOffsets': () => [18], // 10 (original) + 8 (injected)
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  _checkJson(result, [
  [InlineDecoration(Range(1, 6, 1, 14), 'injected-class', InlineDecorationType.Regular)]
  ]);
}

/// 1:'1': `test('injection without inlineClassName produces no inline decorations')`.
void test_injection_without_inlineClassName_produces_no_inline_decorations_14() {
  currentCase = 'injection without inlineClassName produces no inline decorations';
  final dynamic injectionOptions = [
  { 'content': 'injected' }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [5],
  'getBreakOffsets': () => [18],
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  _checkJson(result, [
  [] // empty - no inlineClassName
  ]);
}

/// 1:'1': `test('fixed width injection uses its regular inline decoration')`.
void test_fixed_width_injection_uses_its_regular_inline_decoration_15() {
  currentCase = 'fixed width injection uses its regular inline decoration';
  final dynamic injectionOptions = [
  { 'content': '\xa0', 'inlineClassName': 'fixed-width', 'widthInEm': 3 }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [5],
  'getBreakOffsets': () => [11],
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  _checkJson(result, [
  [InlineDecoration(Range(1, 6, 1, 7), 'fixed-width', InlineDecorationType.Regular)]
  ]);
}

/// 1:'1': `test('injection with inlineClassNameAffectsLetterSpacing')`.
void test_injection_with_inlineClassNameAffectsLetterSpacing_16() {
  currentCase = 'injection with inlineClassNameAffectsLetterSpacing';
  final dynamic injectionOptions = [
  { 'content': 'abc', 'inlineClassName': 'ls-class', 'inlineClassNameAffectsLetterSpacing': true }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [0],
  'getBreakOffsets': () => [13], // 10 + 3
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  _checkJson(result, [
  [InlineDecoration(Range(1, 1, 1, 4), 'ls-class', InlineDecorationType.RegularAffectingLetterSpacing)]
  ]);
}

/// 1:'1': `test('multiple injections on a single output line')`.
void test_multiple_injections_on_a_single_output_line_17() {
  currentCase = 'multiple injections on a single output line';
  final dynamic injectionOptions = [
  { 'content': 'AA', 'inlineClassName': 'class-a' },
  { 'content': 'BBB', 'inlineClassName': 'class-b' }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [2, 5],
  'getBreakOffsets': () => [15], // 10 + 2 + 3
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  _checkJson(result, [
  [
  InlineDecoration(Range(1, 3, 1, 5), 'class-a', InlineDecorationType.Regular),
  InlineDecoration(Range(1, 8, 1, 11), 'class-b', InlineDecorationType.Regular),
  ]
  ]);
}

/// 1:'1': `test('injection spanning across wrapped lines')`.
void test_injection_spanning_across_wrapped_lines_18() {
  currentCase = 'injection spanning across wrapped lines';
  // Original text is 20 chars, injection of 10 chars at offset 8
  // Break offsets split at 15 and 30 (two wrapped lines)
  final dynamic injectionOptions = [
  { 'content': '1234567890', 'inlineClassName': 'injected' }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [8],
  'getBreakOffsets': () => [15, 30],
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 5,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  // Injected text starts at offset 8 in the input with injections
  // Line '0': [0, 15), injected text occupies [8, 18) -> clipped to [8, 15)
  // Line '1': [15, 30), injected text occupies [8, 18) -> clipped to [15, 18) -> 'relative': [0, 3)
  _checkJson(result, [
  [InlineDecoration(Range(5, 9, 5, 16), 'injected', InlineDecorationType.Regular)],
  [InlineDecoration(Range(6, 1, 6, 4), 'injected', InlineDecorationType.Regular)],
  ]);
}

/// 1:'1': `test('injection with wrappedTextIndentLength on wrapped lines')`.
void test_injection_with_wrappedTextIndentLength_on_wrapped_lines_19() {
  currentCase = 'injection with wrappedTextIndentLength on wrapped lines';
  final dynamic injectionOptions = [
  { 'content': '12345678901234567890', 'inlineClassName': 'injected' }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [0],
  'getBreakOffsets': () => [15, 30],
  'getWrappedTextIndentLength': () => 4,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  // Line 0 (outputLineIndex 0): no offset, start=0, end=15 -> columns 1 to 16
  // Line 1 (outputLineIndex 1): wrappedTextIndentLength=4, start=4+0=4, end=4+5=9 -> columns 5 to 10
  _checkJson(result, [
  [InlineDecoration(Range(1, 1, 1, 16), 'injected', InlineDecorationType.Regular)],
  [InlineDecoration(Range(2, 5, 2, 10), 'injected', InlineDecorationType.Regular)],
  ]);
}

/// 1:'1': `test('injection starting in later wrapped line')`.
void test_injection_starting_in_later_wrapped_line_20() {
  currentCase = 'injection starting in later wrapped line';
  // Injection at offset 20 which is past the first line break
  final dynamic injectionOptions = [
  { 'content': 'ab', 'inlineClassName': 'late-class' }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [20],
  'getBreakOffsets': () => [15, 32], // 30 + 2
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  // Line '0': [0, 15) -> injection at offset 20 is past this line -> empty
  // Line '1': [15, 32) -> injection at offset 20 -> start=20-15=5, end=22-15=7 -> columns 6 to 8
  _checkJson(result, [
  [],
  [InlineDecoration(Range(2, 6, 2, 8), 'late-class', InlineDecorationType.Regular)],
  ]);
}

/// 1:'1': `test('base view line number offsets correctly')`.
void test_base_view_line_number_offsets_correctly_21() {
  currentCase = 'base view line number offsets correctly';
  final dynamic injectionOptions = [
  { 'content': 'test', 'inlineClassName': 'test-class' }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [0],
  'getBreakOffsets': () => [14],
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 10,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  _checkJson(result, [
  [InlineDecoration(Range(10, 1, 10, 5), 'test-class', InlineDecorationType.Regular)]
  ]);
}

/// 1:'1': `test('range uses view line number, not model line number')`.
void test_range_uses_view_line_number_not_model_line_number_22() {
  currentCase = 'range uses view line number, not model line number';
  // Model line 3 maps to view line 7 (e.g. due to previous lines wrapping).
  // The range in the resulting InlineDecoration must use the view line number (7),
  // not the model line number (3) that is passed to getInlineDecorations().
  final dynamic modelLineNumber = 3;
  final dynamic baseViewLineNumber = 7;
  final dynamic injectionOptions = [
  { 'content': 'ghost', 'inlineClassName': 'ghost-class' }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [0],
  'getBreakOffsets': () => [15], // 10 (original) + 5 (injected)
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => baseViewLineNumber,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(modelLineNumber);
  // The range must reference view line 7, not model line 3
  _checkJson(result, [
  [InlineDecoration(Range(7, 1, 7, 6), 'ghost-class', InlineDecorationType.Regular)]
  ]);
}

/// 1:'1': `test('range uses view line number on wrapped lines, not model line number')`.
void test_range_uses_view_line_number_on_wrapped_lines_not_model_line_number_23() {
  currentCase = 'range uses view line number on wrapped lines, not model line number';
  // Model line 2 wraps into view lines 5 and 6.
  // Both output lines must use view line numbers, not model line 2.
  final dynamic modelLineNumber = 2;
  final dynamic baseViewLineNumber = 5;
  final dynamic injectionOptions = [
  { 'content': '1234567890', 'inlineClassName': 'wrap-class' }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [0],
  'getBreakOffsets': () => [8, 20],
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => baseViewLineNumber,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(modelLineNumber);
  // First wrapped line uses view line 5, second uses view line 6
  _checkJson(result, [
  [InlineDecoration(Range(5, 1, 5, 9), 'wrap-class', InlineDecorationType.Regular)],
  [InlineDecoration(Range(6, 1, 6, 3), 'wrap-class', InlineDecorationType.Regular)],
  ]);
}

/// 1:'1': `test('spacing-only injection in the middle of a line')`.
void test_spacing_only_injection_in_the_middle_of_a_line_24() {
  currentCase = 'spacing-only injection in the middle of a line';
  final dynamic injectionOptions = [
  { 'content': '', 'inlineClassName': 'spacer', 'widthInEm': 1 }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [5],
  'getBreakOffsets': () => [10],
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  _checkJson(result, [
  [InlineDecoration(Range(1, 6, 1, 6), 'spacer', InlineDecorationType.WidthOnly)]
  ]);
}

/// 1:'1': `test('spacing-only injection at the beginning of a line')`.
void test_spacing_only_injection_at_the_beginning_of_a_line_25() {
  currentCase = 'spacing-only injection at the beginning of a line';
  final dynamic injectionOptions = [
  { 'content': '', 'inlineClassName': 'spacer', 'widthInEm': 1 }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [0],
  'getBreakOffsets': () => [10],
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  _checkJson(result, [
  [InlineDecoration(Range(1, 1, 1, 1), 'spacer', InlineDecorationType.WidthOnly)]
  ]);
}

/// 1:'1': `test('spacing-only injection on an empty line')`.
void test_spacing_only_injection_on_an_empty_line_26() {
  currentCase = 'spacing-only injection on an empty line';
  final dynamic injectionOptions = [
  { 'content': '', 'inlineClassName': 'spacer', 'widthInEm': 1 }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [0],
  'getBreakOffsets': () => [0],
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  _checkJson(result, [
  [InlineDecoration(Range(1, 1, 1, 1), 'spacer', InlineDecorationType.WidthOnly)]
  ]);
}

/// 1:'1': `test('spacing-only injection at a wrap boundary belongs to the following line')`.
void test_spacing_only_injection_at_a_wrap_boundary_belongs_to_the_following_line_27() {
  currentCase = 'spacing-only injection at a wrap boundary belongs to the following line';
  final dynamic injectionOptions = [
  { 'content': '', 'inlineClassName': 'spacer', 'widthInEm': 1 }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [5],
  'getBreakOffsets': () => [5, 10],
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  _checkJson(result, [
  [],
  [InlineDecoration(Range(2, 1, 2, 1), 'spacer', InlineDecorationType.WidthOnly)]
  ]);
}

/// 1:'1': `test('spacing-only injection at the end of a line')`.
void test_spacing_only_injection_at_the_end_of_a_line_28() {
  currentCase = 'spacing-only injection at the end of a line';
  final dynamic injectionOptions = [
  { 'content': '', 'inlineClassName': 'spacer', 'widthInEm': 1 }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [10],
  'getBreakOffsets': () => [10],
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  // There is no following output line to move it to, so it stays at the end of this one.
  _checkJson(result, [
  [InlineDecoration(Range(1, 11, 1, 11), 'spacer', InlineDecorationType.WidthOnly)]
  ]);
}

/// 1:'1': `test('spacing-only injection next to an injection with content')`.
void test_spacing_only_injection_next_to_an_injection_with_content_29() {
  currentCase = 'spacing-only injection next to an injection with content';
  final dynamic injectionOptions = [
  { 'content': '', 'inlineClassName': 'spacer', 'widthInEm': 1 },
  { 'content': 'AB', 'inlineClassName': 'text-class' }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [2, 5],
  'getBreakOffsets': () => [12], // 10 (original) + 0 + 2
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  // The spacing-only injection must not shift the offsets of the injections that follow it.
  _checkJson(result, [
  [
  InlineDecoration(Range(1, 3, 1, 3), 'spacer', InlineDecorationType.WidthOnly),
  InlineDecoration(Range(1, 6, 1, 8), 'text-class', InlineDecorationType.Regular),
  ]
  ]);
}

/// 1:'1': `test('spacing-only injection without inlineClassName produces no inline decorations')`.
void test_spacing_only_injection_without_inlineClassName_produces_no_inline_decorations_30() {
  currentCase = 'spacing-only injection without inlineClassName produces no inline decorations';
  final dynamic injectionOptions = [
  { 'content': '', 'widthInEm': 1 }
  ];
  final dynamic context = _InjectionContext(<String, Object?>{
  'getInjectionOptions': () => injectionOptions,
  'getInjectionOffsets': () => [5],
  'getBreakOffsets': () => [10],
  'getWrappedTextIndentLength': () => 0,
  'getBaseViewLineNumber': () => 1,
  });
  final dynamic computer = InjectedTextInlineDecorationsComputer(context);
  final dynamic result = computer.getInlineDecorations(1);
  _checkJson(result, [
  []
  ]);
}

void runAll() {
  test_no_decorations_0();
  test_inline_class_name_decoration_on_a_single_line_1();
  test_inlineClassName_with_affectsLetterSpacing_2();
  test_beforeContentClassName_decoration_3();
  test_afterContentClassName_decoration_4();
  test_all_decoration_types_combined_5();
  test_decoration_spanning_multiple_lines_6();
  test_decoration_with_affectsFont_sets_hasVariableFonts_7();
  test_multiple_decorations_on_different_lines_8();
  test_decoration_cache_is_used_for_same_decoration_id_9();
  test_reset_clears_decoration_cache_10();
  test_getInlineDecorations_returns_inline_decorations_for_a_model_line_11();
  test_no_injections_returns_empty_12();
  test_single_injection_with_inlineClassName_on_a_single_output_line_13();
  test_injection_without_inlineClassName_produces_no_inline_decorations_14();
  test_fixed_width_injection_uses_its_regular_inline_decoration_15();
  test_injection_with_inlineClassNameAffectsLetterSpacing_16();
  test_multiple_injections_on_a_single_output_line_17();
  test_injection_spanning_across_wrapped_lines_18();
  test_injection_with_wrappedTextIndentLength_on_wrapped_lines_19();
  test_injection_starting_in_later_wrapped_line_20();
  test_base_view_line_number_offsets_correctly_21();
  test_range_uses_view_line_number_not_model_line_number_22();
  test_range_uses_view_line_number_on_wrapped_lines_not_model_line_number_23();
  test_spacing_only_injection_in_the_middle_of_a_line_24();
  test_spacing_only_injection_at_the_beginning_of_a_line_25();
  test_spacing_only_injection_on_an_empty_line_26();
  test_spacing_only_injection_at_a_wrap_boundary_belongs_to_the_following_line_27();
  test_spacing_only_injection_at_the_end_of_a_line_28();
  test_spacing_only_injection_next_to_an_injection_with_content_29();
  test_spacing_only_injection_without_inlineClassName_produces_no_inline_decorations_30();
}
