// 1:1 port of vs/editor/test/common/testTextModel.ts @bfbf12b (114 lines).
// A test-model factory. All service classes / TextModel construction are
// injected through [TestTextModelEnvironment] so the option-resolution and
// factory call sequence can be replayed headlessly.
// ignore_for_file: file_names, constant_identifier_names

/// 1:1: `DefaultEndOfLine` (int carrier).
class DefaultEndOfLine {
  static const int LF = 1;
  static const int CRLF = 2;
}

/// 1:1: `BracketPairColorizationOptions` carrier.
class BracketPairColorizationOptions {
  BracketPairColorizationOptions({this.enabled, this.independentColorPoolPerBracketType});
  final bool? enabled;
  final bool? independentColorPoolPerBracketType;
}

/// 1:1: `IRelaxedTextModelCreationOptions`.
class IRelaxedTextModelCreationOptions {
  IRelaxedTextModelCreationOptions({
    this.tabSize,
    this.indentSize,
    this.insertSpaces,
    this.detectIndentation,
    this.trimAutoWhitespace,
    this.defaultEOL,
    this.isForSimpleWidget,
    this.largeFileOptimizations,
    this.bracketColorizationOptions,
  });

  final int? tabSize;
  final Object? indentSize; // int | 'tabSize'
  final bool? insertSpaces;
  final bool? detectIndentation;
  final bool? trimAutoWhitespace;
  final int? defaultEOL;
  final bool? isForSimpleWidget;
  final bool? largeFileOptimizations;
  final BracketPairColorizationOptions? bracketColorizationOptions;
}

/// 1:1: `ITextModelCreationOptions` — resolved (all fields non-null).
class ITextModelCreationOptions {
  ITextModelCreationOptions({
    required this.tabSize,
    required this.indentSize,
    required this.insertSpaces,
    required this.detectIndentation,
    required this.trimAutoWhitespace,
    required this.defaultEOL,
    required this.isForSimpleWidget,
    required this.largeFileOptimizations,
    required this.bracketPairColorizationOptions,
  });

  final int tabSize;
  final Object indentSize;
  final bool insertSpaces;
  final bool detectIndentation;
  final bool trimAutoWhitespace;
  final int defaultEOL;
  final bool isForSimpleWidget;
  final bool largeFileOptimizations;
  final BracketPairColorizationOptions? bracketPairColorizationOptions;

  Map<String, Object?> toJson() => <String, Object?>{
        'tabSize': tabSize,
        'indentSize': indentSize,
        'insertSpaces': insertSpaces,
        'detectIndentation': detectIndentation,
        'trimAutoWhitespace': trimAutoWhitespace,
        'defaultEOL': defaultEOL,
        'isForSimpleWidget': isForSimpleWidget,
        'largeFileOptimizations': largeFileOptimizations,
        'bracketPairColorizationOptions': bracketPairColorizationOptions == null
            ? null
            : <String, Object?>{
                'enabled': bracketPairColorizationOptions!.enabled,
                'independentColorPoolPerBracketType':
                    bracketPairColorizationOptions!.independentColorPoolPerBracketType,
              },
      };
}

/// 1:1: environment seam for service classes and TextModel construction.
typedef TtmNewDisposableStore = Object Function();
typedef TtmRegisterDisposable = void Function(Object model, Object disposable);
typedef TtmDispose = void Function(Object obj);
typedef TtmCreateServices = Object Function(Object disposables, List<Object> services);
typedef TtmCreateInstance = Object Function(Object instaService, Object type,
    Object text, String languageId, Object options, Object? uri);
typedef TtmGetDefaultOptions = ITextModelCreationOptions Function();

class TestTextModelEnvironment {
  TestTextModelEnvironment({
    required this.newDisposableStore,
    required this.registerDisposable,
    required this.dispose,
    required this.createServices,
    required this.createInstance,
    required this.defaultOptions,
    required this.plaintextLanguageId,
    required this.servicePairs,
  });

  final TtmNewDisposableStore newDisposableStore;
  final TtmRegisterDisposable registerDisposable;
  final TtmDispose dispose;
  final TtmCreateServices createServices;
  final TtmCreateInstance createInstance;
  final TtmGetDefaultOptions defaultOptions;
  final String plaintextLanguageId;

  /// 1:1: the service id/ctor pairs passed to `createServices` in
  /// `createModelServices`, in source order (after the user-supplied ones).
  final List<Object> servicePairs;
}

TestTextModelEnvironment testTextModelEnvironment = _defaultEnvironment();

TestTextModelEnvironment _defaultEnvironment() {
  throw UnsupportedError('testTextModelEnvironment must be supplied');
}

/// 1:1: `resolveOptions(_options)` — merges relaxed options with defaults.
ITextModelCreationOptions resolveOptions(IRelaxedTextModelCreationOptions options) {
  final TestTextModelEnvironment env = testTextModelEnvironment;
  final ITextModelCreationOptions d = env.defaultOptions();
  return ITextModelCreationOptions(
    tabSize: options.tabSize ?? d.tabSize,
    indentSize: options.indentSize ?? d.indentSize,
    insertSpaces: options.insertSpaces ?? d.insertSpaces,
    detectIndentation: options.detectIndentation ?? d.detectIndentation,
    trimAutoWhitespace: options.trimAutoWhitespace ?? d.trimAutoWhitespace,
    defaultEOL: options.defaultEOL ?? d.defaultEOL,
    isForSimpleWidget: options.isForSimpleWidget ?? d.isForSimpleWidget,
    largeFileOptimizations:
        options.largeFileOptimizations ?? d.largeFileOptimizations,
    bracketPairColorizationOptions:
        options.bracketColorizationOptions ?? d.bracketPairColorizationOptions,
  );
}

/// 1:1: `withEditorModel(text, callback)`.
void withEditorModel(
  List<String> text,
  void Function(Object model) callback,
) {
  final Object model = createTextModel(text.join('\n'));
  callback(model);
  testTextModelEnvironment.dispose(model);
}

/// 1:1: `createTextModel(text, languageId?, options?, uri?)`.
Object createTextModel(
  Object text, [
  String? languageId,
  IRelaxedTextModelCreationOptions? options,
  Object? uri,
]) {
  final TestTextModelEnvironment env = testTextModelEnvironment;
  final Object disposables = env.newDisposableStore();
  final Object instantiationService = createModelServices(disposables);
  final Object model = instantiateTextModel(
      instantiationService, text, languageId, options, uri);
  env.registerDisposable(model, disposables);
  return model;
}

/// 1:1: `instantiateTextModel(instantiationService, text, languageId?, _options?, uri?)`.
Object instantiateTextModel(
  Object instantiationService,
  Object text, [
  String? languageId,
  // ignore: no_leading_underscores_for_local_identifiers
  IRelaxedTextModelCreationOptions? _options,
  Object? uri,
]) {
  final TestTextModelEnvironment env = testTextModelEnvironment;
  final ITextModelCreationOptions options =
      resolveOptions(_options ?? IRelaxedTextModelCreationOptions());
  return env.createInstance(
    instantiationService,
    Object(), // TestTextModel type carrier
    text,
    languageId ?? env.plaintextLanguageId,
    options,
    uri,
  );
}

/// 1:1: `createModelServices(disposables, services?)`.
Object createModelServices(Object disposables, [List<Object>? services]) {
  final TestTextModelEnvironment env = testTextModelEnvironment;
  return env.createServices(
    disposables,
    <Object>[...(services ?? <Object>[]), ...env.servicePairs],
  );
}
