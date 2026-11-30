// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/languages/languageConfigurationRegistry.ts
// @bfbf12b
// Translated 1:1 from TypeScript. Do not refactor.
//
// Platform adaptations:
//   - `ITextModel`/`ILanguageService`/`IConfigurationService` are erased
//     interfaces -> minimal local contracts / Object carriers.
//   - `createDecorator` service identifier kept as a symbol carrier; the
//     `registerSingleton(...)` top-level call becomes [registerLanguageConfigurationService].
//   - `__electricCharacterSupport` field -> `electricCharacterSupport`
//     (Dart named parameters cannot start with `_`).
//   - `markAsSingleton(toDisposable(...))` -> [SingletonDisposable] wrapper.
// ---------------------------------------------------------------------------

import '../../../base/common/event.dart' show Emitter, EmitterOptions, Event;
import '../../../base/common/lifecycle.dart'
    show Disposable, IDisposable, markAsSingleton, toDisposable;
import '../../../base/common/strings.dart' as strings;
import '../../../platform/instantiation/common/extensions.dart'
    show InstantiationType, registerSingleton;
import '../core/word_helper.dart'
    show DEFAULT_WORD_REGEXP, WordDefinition, ensureValidWordDefinition;
import '../config/editor_options.dart' show EditorAutoIndentStrategy;

import './language_configuration.dart'
    show
        AutoClosingPairs,
        CharacterPair,
        CommentRule,
        ExplicitLanguageConfiguration,
        FoldingRules,
        IAutoClosingPair,
        IAutoClosingPairConditional,
        StandardAutoClosingPairConditional,
        IndentationRule,
        LanguageConfiguration,
        OnEnterRule;
import './supports/character_pair.dart' show CharacterPairSupport;
import './supports/character_pair.dart' as cp
    show
        IAutoClosingPair,
        IAutoClosingPairConditional,
        LanguageConfiguration,
        StandardAutoClosingPairConditional;
import './supports/electric_character.dart' show BracketElectricCharacterSupport;
import './supports/indent_rules.dart' show IndentRulesSupport;
import './supports/language_brackets_configuration.dart'
    show LanguageBracketsConfiguration;
import './supports/on_enter.dart' show OnEnterSupport;
import './supports/on_enter.dart' as oe show IOnEnterSupportOptions, OnEnterRule;
import './supports/rich_edit_brackets.dart' show RichEditBrackets;

/// Minimal `ITextModel` surface used by getIndentationAtPosition.
abstract class ITextModelForIndentation {
  String getLineContent(int lineNumber);
}

/// Minimal `ILanguageService` surface used here.
abstract class LanguageServiceForConfig {
  bool isRegisteredLanguageId(String languageId);
}

/// 1:1: `interface ICommentsConfiguration`
class ICommentsConfiguration {
  ICommentsConfiguration({
    this.lineCommentToken,
    this.lineCommentNoIndent,
    this.blockCommentStartToken,
    this.blockCommentEndToken,
  });

  String? lineCommentToken;
  bool? lineCommentNoIndent;
  String? blockCommentStartToken;
  String? blockCommentEndToken;
}

/// 1:1: `interface ILanguageConfigurationService` (local contract).
abstract class ILanguageConfigurationServiceForRegistry {
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange;
  IDisposable registerConfiguration(String languageId, LanguageConfiguration configuration,
      [int? priority]);
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId);
}

/// 1:1: `class LanguageConfigurationServiceChangeEvent`
class LanguageConfigurationServiceChangeEvent {
  LanguageConfigurationServiceChangeEvent(this.languageId);

  final String? languageId;

  bool affects(String languageId) =>
      this.languageId == null || this.languageId == languageId;
}

/// Service identifier carrier (source: `createDecorator<ILanguageConfigurationService>`).
const String ILanguageConfigurationService = 'languageConfigurationService';

/// 1:1: `class LanguageConfigurationService extends Disposable`
class LanguageConfigurationService extends Disposable
    implements ILanguageConfigurationServiceForRegistry {
  LanguageConfigurationService(
    this.configurationService,
    this.languageService,
  ) {
    // 1:1: register onDidChangeConfiguration listener
    register(configurationService.onDidChangeConfiguration((Object e) {
      final Object change = (e as dynamic).change;
      final List<Object> keys =
          (change as dynamic).keys as List<Object>? ?? <Object>[];
      final bool globalConfigChanged = keys.any((Object k) =>
          customizedLanguageConfigKeys.values.contains(k));

      final List<Object> overrides =
          (change as dynamic).overrides as List<Object>? ?? <Object>[];
      final List<String> localConfigChanged = <String>[];
      for (final Object ov in overrides) {
        final List<Object> ovKeys = (ov as List)[1] as List<Object>;
        if (ovKeys.any((Object k) =>
            customizedLanguageConfigKeys.values.contains(k))) {
          localConfigChanged.add((ov as List)[0] as String);
        }
      }

      if (globalConfigChanged) {
        configurations.clear();
        onDidChangeEmitter
            .fire(LanguageConfigurationServiceChangeEvent(null));
      } else {
        for (final String languageId in localConfigChanged) {
          if (languageService.isRegisteredLanguageId(languageId)) {
            configurations.remove(languageId);
            onDidChangeEmitter
                .fire(LanguageConfigurationServiceChangeEvent(languageId));
          }
        }
      }
    }));
    register((_registry.onDidChange as Event<LanguageConfigurationChangeEvent>)(
        (LanguageConfigurationChangeEvent e) {
      configurations.remove(e.languageId);
      onDidChangeEmitter
          .fire(LanguageConfigurationServiceChangeEvent(e.languageId));
    }));
  }

  final dynamic configurationService;
  final LanguageServiceForConfig languageService;

  final LanguageConfigurationRegistry _registry = LanguageConfigurationRegistry();

  final Emitter<LanguageConfigurationServiceChangeEvent> onDidChangeEmitter =
      Emitter<LanguageConfigurationServiceChangeEvent>(
          EmitterOptions(leakWarningThreshold: 500,
              leakWarningName: 'LanguageConfigurationService.onDidChange'));

  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange =>
      onDidChangeEmitter.event;

  final Map<String, ResolvedLanguageConfiguration> configurations =
      <String, ResolvedLanguageConfiguration>{};

  @override
  IDisposable registerConfiguration(String languageId, LanguageConfiguration configuration,
      [int? priority]) {
    return _registry.registerConfiguration(languageId, configuration, priority ?? 0);
  }

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) {
    ResolvedLanguageConfiguration? result = configurations[languageId];
    if (result == null) {
      result = computeConfig(
          languageId, _registry, configurationService, languageService);
      configurations[languageId] = result;
    }
    return result;
  }
}

/// 1:1: `computeConfig`
ResolvedLanguageConfiguration computeConfig(
  String languageId,
  LanguageConfigurationRegistry registry,
  dynamic configurationService,
  LanguageServiceForConfig languageService,
) {
  ResolvedLanguageConfiguration? languageConfig =
      registry.getLanguageConfiguration(languageId);
  if (languageConfig == null) {
    if (!languageService.isRegisteredLanguageId(languageId)) {
      // null language from monarch: return default config, no throw
      return ResolvedLanguageConfiguration(languageId, LanguageConfiguration());
    }
    languageConfig =
        ResolvedLanguageConfiguration(languageId, LanguageConfiguration());
  }

  final LanguageConfiguration customizedConfig =
      getCustomizedLanguageConfig(languageConfig.languageId, configurationService);
  final LanguageConfiguration data = combineLanguageConfigurations(<
      LanguageConfiguration>[
    languageConfig.underlyingConfig,
    customizedConfig,
  ]);
  return ResolvedLanguageConfiguration(languageConfig.languageId, data);
}

/// 1:1: `customizedLanguageConfigKeys`
const Map<String, String> customizedLanguageConfigKeys = <String, String>{
  'brackets': 'editor.language.brackets',
  'colorizedBracketPairs': 'editor.language.colorizedBracketPairs',
};

/// 1:1: `getCustomizedLanguageConfig`
LanguageConfiguration getCustomizedLanguageConfig(
    String languageId, dynamic configurationService) {
  final Object? brackets = configurationService.getValue(
      customizedLanguageConfigKeys['brackets']!,
      <String, Object?>{'overrideIdentifier': languageId});
  final Object? colorizedBracketPairs = configurationService.getValue(
      customizedLanguageConfigKeys['colorizedBracketPairs']!,
      <String, Object?>{'overrideIdentifier': languageId});
  return LanguageConfiguration(
    brackets: validateBracketPairs(brackets),
    colorizedBracketPairs: validateBracketPairs(colorizedBracketPairs),
  );
}

/// 1:1: `validateBracketPairs`
List<List<String>>? validateBracketPairs(Object? data) {
  if (data is! List) return null;
  return data.map((Object? pair) {
    if (pair is! List || pair.length != 2) return null;
    return <String>[pair[0] as String, pair[1] as String];
  }).where((List<String>? p) => p != null).cast<List<String>>().toList();
}

/// 1:1: `getIndentationAtPosition`
String getIndentationAtPosition(
    ITextModelForIndentation model, int lineNumber, int column) {
  final String lineText = model.getLineContent(lineNumber);
  String indentation = strings.getLeadingWhitespace(lineText);
  if (indentation.length > column - 1) {
    indentation = indentation.substring(0, column - 1);
  }
  return indentation;
}

/// 1:1: `class ComposedLanguageConfiguration`
class ComposedLanguageConfiguration {
  ComposedLanguageConfiguration(this.languageId);

  final String languageId;
  final List<LanguageConfigurationContribution> _entries =
      <LanguageConfigurationContribution>[];
  int _order = 0;
  ResolvedLanguageConfiguration? _resolved;

  IDisposable register(LanguageConfiguration configuration, int priority) {
    final LanguageConfigurationContribution entry =
        LanguageConfigurationContribution(configuration, priority, ++_order);
    _entries.add(entry);
    _resolved = null;
    return markAsSingleton(toDisposable(() {
      for (int i = 0; i < _entries.length; i++) {
        if (identical(_entries[i], entry)) {
          _entries.removeAt(i);
          _resolved = null;
          break;
        }
      }
    }));
  }

  ResolvedLanguageConfiguration? getResolvedConfiguration() {
    if (_resolved == null) {
      final LanguageConfiguration? config = _resolve();
      if (config != null) {
        _resolved = ResolvedLanguageConfiguration(languageId, config);
      }
    }
    return _resolved;
  }

  LanguageConfiguration? _resolve() {
    if (_entries.isEmpty) return null;
    _entries.sort(LanguageConfigurationContribution.cmp);
    return combineLanguageConfigurations(
        _entries.map((LanguageConfigurationContribution e) => e.configuration).toList());
  }
}

/// 1:1: `combineLanguageConfigurations`
LanguageConfiguration combineLanguageConfigurations(
    List<LanguageConfiguration> configs) {
  ExplicitLanguageConfiguration result = ExplicitLanguageConfiguration(
    comments: null,
    brackets: null,
    wordPattern: null,
    indentationRules: null,
    onEnterRules: null,
    autoClosingPairs: null,
    surroundingPairs: null,
    colorizedBracketPairs: null,
    autoCloseBefore: null,
    folding: null,
    electricCharacterSupport: null,
  );
  for (final LanguageConfiguration entry in configs) {
    result = ExplicitLanguageConfiguration(
      comments: entry.comments ?? result.comments,
      brackets: entry.brackets ?? result.brackets,
      wordPattern: entry.wordPattern ?? result.wordPattern,
      indentationRules: entry.indentationRules ?? result.indentationRules,
      onEnterRules: entry.onEnterRules ?? result.onEnterRules,
      autoClosingPairs: entry.autoClosingPairs ?? result.autoClosingPairs,
      surroundingPairs: entry.surroundingPairs ?? result.surroundingPairs,
      colorizedBracketPairs:
          entry.colorizedBracketPairs ?? result.colorizedBracketPairs,
      autoCloseBefore: entry.autoCloseBefore ?? result.autoCloseBefore,
      folding: entry.folding ?? result.folding,
      electricCharacterSupport:
          entry.electricCharacterSupport ?? result.electricCharacterSupport,
    );
  }
  return LanguageConfiguration(
    comments: result.comments,
    brackets: result.brackets,
    wordPattern: result.wordPattern,
    indentationRules: result.indentationRules,
    onEnterRules: result.onEnterRules,
    autoClosingPairs: result.autoClosingPairs,
    surroundingPairs: result.surroundingPairs,
    colorizedBracketPairs: result.colorizedBracketPairs,
    autoCloseBefore: result.autoCloseBefore,
    folding: result.folding,
    electricCharacterSupport: result.electricCharacterSupport,
  );
}

/// 1:1: `class LanguageConfigurationContribution`
class LanguageConfigurationContribution {
  LanguageConfigurationContribution(this.configuration, this.priority, this.order);

  final LanguageConfiguration configuration;
  final int priority;
  final int order;

  static int cmp(LanguageConfigurationContribution a,
      LanguageConfigurationContribution b) {
    if (a.priority == b.priority) return a.order - b.order;
    return a.priority - b.priority;
  }
}

/// 1:1: `class LanguageConfigurationChangeEvent`
class LanguageConfigurationChangeEvent {
  LanguageConfigurationChangeEvent(this.languageId);
  final String languageId;
}

/// 1:1: `class LanguageConfigurationRegistry extends Disposable`
class LanguageConfigurationRegistry extends Disposable {
  LanguageConfigurationRegistry() {
    // plaintext default configuration
    registerConfiguration(
      'plaintext',
      LanguageConfiguration(
        brackets: <List<String>>[
          <String>['(', ')'],
          <String>['[', ']'],
          <String>['{', '}'],
        ],
        surroundingPairs: <IAutoClosingPair>[],
        colorizedBracketPairs: <List<String>>[],
        folding: FoldingRules(offSide: true),
      ),
      0,
    );
  }

  final Map<String, ComposedLanguageConfiguration> _entries =
      <String, ComposedLanguageConfiguration>{};

  final Emitter<LanguageConfigurationChangeEvent> _onDidChange =
      Emitter<LanguageConfigurationChangeEvent>();
  Event<LanguageConfigurationChangeEvent> get onDidChange => _onDidChange.event;

  /// 1:1: `register(languageId, configuration, priority = 0)`
  IDisposable registerConfiguration(String languageId, LanguageConfiguration configuration,
      [int priority = 0]) {
    ComposedLanguageConfiguration entries =
        _entries.putIfAbsent(languageId, () => ComposedLanguageConfiguration(languageId));
    final IDisposable disposable = entries.register(configuration, priority);
    _onDidChange.fire(LanguageConfigurationChangeEvent(languageId));
    return markAsSingleton(toDisposable(() {
      disposable.dispose();
      _onDidChange.fire(LanguageConfigurationChangeEvent(languageId));
    }));
  }

  ResolvedLanguageConfiguration? getLanguageConfiguration(String languageId) =>
      _entries[languageId]?.getResolvedConfiguration();
}

/// 1:1: `class ResolvedLanguageConfiguration` (immutable)
class ResolvedLanguageConfiguration {
  ResolvedLanguageConfiguration(this.languageId, this.underlyingConfig) {
    _onEnterSupport =
        underlyingConfig.brackets != null ||
                underlyingConfig.indentationRules != null ||
                underlyingConfig.onEnterRules != null
            ? OnEnterSupport(_OnEnterOptions(
                    underlyingConfig.brackets,
                    underlyingConfig.onEnterRules as List<oe.OnEnterRule>?,
                  ))
            : null;
    comments = _handleComments(underlyingConfig);
    characterPair = CharacterPairSupport(cp.LanguageConfiguration(
    autoClosingPairs: underlyingConfig.autoClosingPairs
        ?.map((IAutoClosingPair p) => cp.IAutoClosingPairConditional(
              open: p.open,
              close: p.close,
              notIn: p is IAutoClosingPairConditional ? p.notIn : null,
              beforeText:
                  p is IAutoClosingPairConditional ? p.beforeText : null,
            ))
        .toList(),
    brackets: underlyingConfig.brackets,
    autoCloseBefore: underlyingConfig.autoCloseBefore,
    surroundingPairs: underlyingConfig.surroundingPairs
        ?.map((IAutoClosingPair p) => cp.IAutoClosingPair(p.open, p.close))
        .toList(),
  ));
    final Object wordPattern =
        underlyingConfig.wordPattern ?? DEFAULT_WORD_REGEXP;
    wordDefinition = wordPattern is WordDefinition
        ? wordPattern
        : WordDefinition(wordPattern as RegExp);
    indentationRules = underlyingConfig.indentationRules;
    indentRulesSupport = underlyingConfig.indentationRules != null
        ? IndentRulesSupport(underlyingConfig.indentationRules!)
        : null;
    foldingRules = underlyingConfig.folding ?? FoldingRules();
    bracketsNew = LanguageBracketsConfiguration(languageId, underlyingConfig);
  }

  final String languageId;
  final LanguageConfiguration underlyingConfig;

  RichEditBrackets? _brackets;
  BracketElectricCharacterSupport? _electricCharacter;
  late final OnEnterSupport? _onEnterSupport;

  late final ICommentsConfiguration? comments;
  late final CharacterPairSupport characterPair;
  late final WordDefinition wordDefinition;
  late final IndentRulesSupport? indentRulesSupport;
  late final IndentationRule? indentationRules;
  late final FoldingRules foldingRules;
  late final LanguageBracketsConfiguration bracketsNew;

  WordDefinition getWordDefinition() => ensureValidWordDefinition(wordDefinition);

  RichEditBrackets? get brackets {
    if (_brackets == null && underlyingConfig.brackets != null) {
      _brackets = RichEditBrackets(languageId, underlyingConfig.brackets!);
    }
    return _brackets;
  }

  BracketElectricCharacterSupport get electricCharacter {
    _electricCharacter ??= BracketElectricCharacterSupport(brackets);
    return _electricCharacter!;
  }

  /// 1:1: `onEnter(autoIndent, previousLineText, beforeEnterText, afterEnterText)`
  Object? onEnter(int autoIndent, String previousLineText,
      String beforeEnterText, String afterEnterText) {
    final OnEnterSupport? support = _onEnterSupport;
    if (support == null) return null;
    return support.onEnter(
        autoIndent, previousLineText, beforeEnterText, afterEnterText);
  }

  AutoClosingPairs getAutoClosingPairs() => AutoClosingPairs(
      characterPair
          .getAutoClosingPairs()
          .map((cp.StandardAutoClosingPairConditional p) =>
              StandardAutoClosingPairConditional(IAutoClosingPairConditional(
                open: p.open,
                close: p.close,
                notIn: p.notIn,
                beforeText: p.beforeText as RegExp?,
              )))
          .toList());

  String getAutoCloseBeforeSet(bool forQuotes) =>
      characterPair.getAutoCloseBeforeSet(forQuotes);

  List<IAutoClosingPair> getSurroundingPairs() =>
      characterPair.getSurroundingPairs().cast<IAutoClosingPair>();

  static ICommentsConfiguration? _handleComments(LanguageConfiguration conf) {
    final CommentRule? commentRule = conf.comments;
    if (commentRule == null) return null;

    final ICommentsConfiguration comments = ICommentsConfiguration();
    if (commentRule.lineComment != null) {
      comments.lineCommentToken = commentRule.lineComment is String
          ? commentRule.lineComment as String
          : (commentRule.lineComment as dynamic).comment as String;
      if (commentRule.lineComment is! String) {
        comments.lineCommentNoIndent =
            (commentRule.lineComment as dynamic).noIndent as bool?;
      }
    }
    if (commentRule.blockComment != null) {
      final List<dynamic> block = commentRule.blockComment as List<dynamic>;
      comments.blockCommentStartToken = block[0] as String;
      comments.blockCommentEndToken = block[1] as String;
    }
    return comments;
  }
}

/// 1:1: `registerSingleton(ILanguageConfigurationService as dynamic, LanguageConfigurationService, Delayed)`
void registerLanguageConfigurationService() =>
    registerSingleton(ILanguageConfigurationService as dynamic, LanguageConfigurationService,
        InstantiationType.Delayed);


/// Bridge carrier: languages/languageConfiguration.dart's fields -> the
/// `IOnEnterSupportOptions` contract in supports/onEnter.dart.
class _OnEnterOptions implements oe.IOnEnterSupportOptions {
  _OnEnterOptions(this.brackets, this.onEnterRules);
  @override
  final List<List<String>>? brackets;
  @override
  final List<oe.OnEnterRule>? onEnterRules;
}

/// Import OnEnterRule for the bridge.
