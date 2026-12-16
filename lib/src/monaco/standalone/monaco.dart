// Small standalone facade over the editor pieces (M11 WP11.3).
//
// It owns global model/command/keybinding registration and creates controllers
// that inherit the registered commands. Widgets still take an explicit
// controller, so the facade is optional and not a singleton requirement.
import 'dart:ui' show Color;

import '../commands/keybinding.dart';
import '../controller/clipboard.dart';
import '../controller/editor_options.dart';
import '../controller/monaco_editor_controller.dart';
import '../editor_view/monaco_builtin_themes.dart'
    show MonacoTheme, MonacoThemes;
import '../language/formatting.dart';
import '../language/language_configuration.dart';
import '../textbuffer/document.dart';
import '../textmate/textmate.dart' show RawTheme;

class MonacoModel {
  MonacoModel({
    required this.id,
    required this.document,
    required this.languageId,
  });

  final String id;
  final Document document;
  String languageId;
}

class MonacoModelService {
  final Map<String, MonacoModel> _models = <String, MonacoModel>{};

  MonacoModel createModel({
    required String id,
    String text = '',
    String languageId = 'plaintext',
    Document? document,
  }) {
    final MonacoModel model = MonacoModel(
      id: id,
      document: document ?? Document.create(text),
      languageId: languageId,
    );
    _models[id] = model;
    return model;
  }

  MonacoModel? getModel(String id) => _models[id];
  void removeModel(String id) => _models.remove(id);
  Iterable<MonacoModel> get models => _models.values;
  void dispose() {
    _models.clear();
  }
}

class Monaco {
  Monaco();

  /// Convenience global instance; callers may also construct their own.
  static final Monaco instance = Monaco();

  final MonacoModelService models = MonacoModelService();
  final Map<String, ({MonacoEditorCommandHandler handler, bool allowReadOnly})>
  _commands =
      <String, ({MonacoEditorCommandHandler handler, bool allowReadOnly})>{};
  final List<KeybindingRule> _keybindingRules = <KeybindingRule>[];

  /// Equivalent of `monaco.editor.defineTheme`.
  MonacoTheme defineTheme({
    required String id,
    required String base,
    Map<String, Color> colors = const <String, Color>{},
    Map<String, Color> semanticTokenColors = const <String, Color>{},
    RawTheme? tokenTheme,
  }) => MonacoThemes.defineTheme(
    id: id,
    base: base,
    colors: colors,
    semanticTokenColors: semanticTokenColors,
    tokenTheme: tokenTheme,
  );

  /// Equivalent of `monaco.editor.setTheme`.
  void setTheme(String id) => MonacoThemes.setTheme(id);

  List<KeybindingRule> get keybindingRules =>
      List<KeybindingRule>.unmodifiable(_keybindingRules);

  void registerCommand(
    String id,
    MonacoEditorCommandHandler handler, {
    bool allowReadOnly = false,
  }) {
    _commands[id] = (handler: handler, allowReadOnly: allowReadOnly);
  }

  /// Registers a command and optionally its keybindings in one call.
  void addEditorAction({
    required String id,
    required MonacoEditorCommandHandler handler,
    bool allowReadOnly = false,
    Iterable<KeybindingRule>? keybindings,
  }) {
    registerCommand(id, handler, allowReadOnly: allowReadOnly);
    if (keybindings != null) addKeybindingRules(keybindings);
  }

  void addKeybindingRule(KeybindingRule rule) {
    _keybindingRules.add(rule);
  }

  void addKeybindingRules(Iterable<KeybindingRule> rules) {
    _keybindingRules.addAll(rules);
  }

  MonacoModel createModel({
    required String id,
    String text = '',
    String languageId = 'plaintext',
    Document? document,
  }) => models.createModel(
    id: id,
    text: text,
    languageId: languageId,
    document: document,
  );

  MonacoEditorController createEditor({
    String? text,
    String languageId = 'plaintext',
    MonacoEditorOptions? options,
    Document? model,
    MonacoClipboard? clipboard,
    LanguageConfigurationRegistry? languageConfigurations,
    DocumentFormattingService? formattingService,
    DocumentRangeFormattingService? rangeFormattingService,
  }) {
    final MonacoEditorController controller = MonacoEditorController(
      text: text,
      languageId: languageId,
      options: options ?? MonacoEditorOptions.defaults,
      model: model,
      clipboard: clipboard,
      languageConfigurations: languageConfigurations,
      formattingService: formattingService,
      rangeFormattingService: rangeFormattingService,
    );
    for (final MapEntry<
          String,
          ({MonacoEditorCommandHandler handler, bool allowReadOnly})
        >
        entry
        in _commands.entries) {
      controller.registerCommand(
        entry.key,
        entry.value.handler,
        allowReadOnly: entry.value.allowReadOnly,
      );
    }
    return controller;
  }
}
