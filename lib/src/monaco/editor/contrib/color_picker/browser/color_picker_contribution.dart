// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/color_picker/browser/colorPickerContribution.ts
// (57 lines). Translated 1:1. Do not refactor.
//
// Adaptations: registries and color helpers are injected as narrow callbacks
// so the registration sequence and command handlers can be replayed.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../base/common/uri.dart' show URI;
import '../../../../platform/actions/common/actions.dart'
    show Action2, registerAction2;
import '../../../../platform/commands/common/commands.dart'
    show CommandsRegistry;
import '../../../browser/editor_extensions.dart'
    show
        EditorAction,
        EditorContributionInstantiation,
        IActionOptions,
        registerEditorAction,
        registerEditorContribution;
import '../../../common/editor_features.dart' show registerEditorFeature;
import '../../../common/core/range.dart' show Range;
import '../../hover/browser/hover_types.dart' show HoverParticipantRegistry;

/// 1:1: registration and color-command seam.
class ColorPickerContributionEnvironment {
  ColorPickerContributionEnvironment({
    required this.registerAction,
    required this.registerAction2,
    required this.registerContribution,
    required this.registerFeature,
    required this.registerParticipant,
    required this.registerCommand,
    required this.setupColorCommand,
    required this.findColorData,
  });

  final void Function(String name) registerAction;
  final void Function(String name) registerAction2;
  final void Function(String id, int instantiation) registerContribution;
  final void Function(String name) registerFeature;
  final void Function(String name) registerParticipant;
  final IDisposable Function(String id, Object handler) registerCommand;
  final Map<String, Object?> Function(Object accessor, Object uri)
      setupColorCommand;
  final Object? Function(String collector, Object providerRegistry, Object model,
      Object token, bool enablement) findColorData;
}

/// 1:1: side-effect registrations.
void registerColorPickerContribution(ColorPickerContributionEnvironment env) {
  env.registerAction('hide');
  env.registerAction('insert');
  env.registerAction2('show');

  env.registerContribution('hoverColorPicker',
      EditorContributionInstantiation.BeforeFirstInteraction);
  env.registerContribution(
      'standaloneColorPicker', EditorContributionInstantiation.AfterFirstRender);
  env.registerContribution(
      'colorDetector', EditorContributionInstantiation.AfterFirstRender);
  env.registerFeature('DefaultDocumentColorProviderFeature');

  env.registerParticipant('HoverColorPickerParticipant');

  env.registerCommand('_executeDocumentColorProvider', (Object accessor,
      List<Object?> args) {
    final Object? resource = args.isNotEmpty ? args[0] : null;
    if (!URI.isUri(resource)) {
      throw ArgumentError('illegalArgument');
    }
    final Map<String, Object?> setup =
        env.setupColorCommand(accessor, resource!);
    return env.findColorData(
      'ext',
      setup['colorProviderRegistry']!,
      setup['model']!,
      'none',
      setup['defaultColorDecoratorsEnablement'] as bool,
    );
  });

  env.registerCommand('_executeColorPresentationProvider', (Object accessor,
      List<Object?> args) {
    final Object? color = args.isNotEmpty ? args[0] : null;
    final Object? context = args.length > 1 ? args[1] : null;
    if (context == null) return null;
    final dynamic ctx = context;
    final Object? uri = ctx.uri;
    final Object? range = ctx.range;
    if (!URI.isUri(uri) ||
        color is! List ||
        color.length != 4 ||
        !Range.isIRange(range)) {
      throw ArgumentError('illegalArgument');
    }
    final Map<String, Object?> setup = env.setupColorCommand(accessor, uri!);
    return env.findColorData(
      'presentations',
      setup['colorProviderRegistry']!,
      setup['model']!,
      'none',
      setup['defaultColorDecoratorsEnablement'] as bool,
    );
  });
}

/// Default registries (used by the editor host).
final ColorPickerContributionEnvironment colorPickerContributionEnvironment =
    ColorPickerContributionEnvironment(
  registerAction: (String name) =>
      registerEditorAction(() => _PlaceholderAction(name)),
  registerAction2: (String name) =>
      registerAction2(() => _PlaceholderAction2(name)),
  registerContribution: (String id, int instantiation) =>
      registerEditorContribution(id, () => Object(), instantiation),
  registerFeature: (String name) =>
      registerEditorFeature(() => Object() as dynamic),
  registerParticipant: (String name) =>
      HoverParticipantRegistry().register(Object() as dynamic),
  registerCommand: (String id, Object handler) =>
      CommandsRegistry.registerCommand(id, handler),
  setupColorCommand: (Object accessor, Object uri) => <String, Object?>{},
  findColorData: (String collector, Object providerRegistry, Object model,
          Object token, bool enablement) =>
      null,
);

class _PlaceholderAction extends EditorAction {
  _PlaceholderAction(String name)
      : super(IActionOptions(id: name, label: name, precondition: null));

  @override
  Object? run(Object accessor, Object editor, Object? args) => null;
}

class _PlaceholderAction2 extends Action2 {
  _PlaceholderAction2(String name)
      : super(<String, Object?>{'id': name, 'title': name});

  @override
  Object? run(Object accessor, [List<Object?> args = const <Object?>[]]) => null;
}
