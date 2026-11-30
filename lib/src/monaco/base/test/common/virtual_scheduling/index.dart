// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/test/common/virtualScheduling/index.ts
// Greenfield virtual scheduling primitives barrel.
//
// The TS source is a pure re-export barrel. Dart expresses the same
// `export { ... }` semantics with `export` directives; `export type { ... }`
// (type-only re-exports) are already public symbols in the Dart ports and so
// need no separate directive — exporting the library covers them.
// ---------------------------------------------------------------------------

export '../virtualScheduling/time_api.dart';
export '../virtualScheduling/virtual_clock.dart';
export './trace.dart';
export './embedding.dart';
export './processor.dart';
export '../virtualScheduling/global_time_api.dart';
export '../virtualScheduling/virtual_time_api.dart';
export '../virtualScheduling/logging_time_api.dart';
export '../virtualScheduling/recording_time_api.dart';
export '../virtualScheduling/trace_logger.dart';
export '../virtualScheduling/run_with_faked_timers.dart';
