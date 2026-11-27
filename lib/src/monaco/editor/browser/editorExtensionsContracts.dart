// ---------------------------------------------------------------------------
// Platform adaptation carrier for `editor/browser/editorExtensions.ts`
// (still pending as a full 1:1 port). Provides the erased `EditorAction`
// base shape and no-op registration functions so contrib action files can be
// ported 1:1 without importing an untranslated module.
//
// This is infrastructure for translation only — no editor behaviour is
// invented: `registerEditorAction`/`registerEditorContribution` are no-ops on
// the Flutter side (registration is handled by the Flutter editor widget).
// ---------------------------------------------------------------------------

import '../../base/common/lifecycle.dart' show IDisposable;

/// 1:1: `IEditorActionOptions` (source: editorExtensions.ts)
class IEditorActionOptions {
  IEditorActionOptions({
    required this.id,
    required this.label,
    this.precondition,
    this.kbOpts,
    this.metadata,
    this.menu,
  });

  final String id;
  final Object label;
  final Object? precondition;
  final Map<String, Object?>? kbOpts;
  final Map<String, Object?>? metadata;
  final Object? menu;
}

/// 1:1: `abstract class EditorAction` (minimal erased carrier).
abstract class EditorAction {
  String get id;
  Object get label;
  Object? get precondition;

  /// 1:1: `run(accessor, editor, args)`
  void run(Object accessor, Object editor, [Object? args]);

  /// 1:1: `runEditorCommand(accessor, editor, args)` (default: delegates to run)
  Object? runEditorCommand(Object accessor, Object editor, Object args) {
    run(accessor, editor, args);
    return null;
  }

  /// 1:1: `reportTelemetry` (hook, no-op in port)
  void reportTelemetry(Object accessor, Object editor) {}
}

/// 1:1: `registerEditorAction(ctor)` — no-op on the Flutter side.
void registerEditorAction(Object ctorOrInstance) {}

/// 1:1: `registerEditorContribution(id, ctor, instantiation)` — no-op.
void registerEditorContribution(String id, Object ctor, [Object? instantiation]) {}

/// 1:1: `abstract class EditorCommand` (minimal erased carrier).
abstract class EditorCommand {
  EditorCommand(this.options);

  final Map<String, Object?> options;

  String get id => options['id'] as String;

  void runEditorCommand(Object accessor, Object editor, [Object? args]);
}

/// 1:1: `ICommandOptions` carrier.
typedef ICommandOptions = Map<String, Object?>;

/// 1:1: `registerEditorCommand(instance)` — no-op on the Flutter side.
void registerEditorCommand(Object command) {}

/// 1:1: `registerCommandAlias(alias, id)` — no-op.
void registerCommandAlias(String alias, String id) {}

/// 1:1: `registerInstantiatedEditorAction(instance)` — no-op.
void registerInstantiatedEditorAction(Object instance) {}

/// 1:1: `EditorContributionInstantiation` const enum.
class EditorContributionInstantiation {
  static const int Eager = 4;
  static const int Lazy = 1;
  static const int AfterRender = 2;
  static const int Idle = 3;
  static const int BeforeRender = 5;
  static const int Blocking = 0;
  static const int BeforeFirstInteraction = 6;
}

/// 1:1: `ServicesAccessor` minimal carrier.
abstract class ServicesAccessor {
  T get<T>(Object serviceId);
}

/// 1:1: `IDisposable` alias kept for action files that return disposables.
typedef ActionDisposable = IDisposable;
