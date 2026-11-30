// Monaco for Flutter — M0 public API barrel.
//
// This package is the Flutter-facing layer that will drive the ported Monaco
// engine (`lib/src/monaco/**`). M0 establishes the contracts, controller,
// theme/options and a minimal renderable editor skeleton.

export 'src/host/i_monaco_host.dart';
export 'src/host/viewport_coordinates.dart';
export 'src/engine/engine_binding.dart';
export 'src/controller/monaco_editor_options.dart';
export 'src/controller/monaco_theme.dart';
export 'src/controller/monaco_editor_controller.dart';
export 'src/widget/monaco_editor.dart';
export 'src/render/monaco_editor_painter.dart';
