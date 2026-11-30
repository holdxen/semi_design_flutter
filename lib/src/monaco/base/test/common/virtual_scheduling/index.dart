// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/test/common/virtual_scheduling/index.ts
// Greenfield virtual scheduling primitives barrel.
//
// The TS source is a pure re-export barrel. Dart expresses the same
// `export { ... }` semantics with `export` directives; `export type { ... }`
// (type-only re-exports) are already public symbols in the Dart ports and so
// need no separate directive — exporting the library covers them.
// ---------------------------------------------------------------------------

export 'time_api.dart';
export 'virtual_clock.dart';
export './trace.dart';
export './embedding.dart';
export './processor.dart';
export 'global_time_api.dart';
export 'virtual_time_api.dart';
export 'logging_time_api.dart';
export 'recording_time_api.dart';
export 'trace_logger.dart';
export 'run_with_faked_timers.dart';
