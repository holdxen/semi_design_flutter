// Public surface of the ported vscode-textbuffer.
//
// Layered bottom-up; each layer only talks to the one below it.
//
//   position / range / selection / char_code / eol_counter / strings
//     ↓
//   text_change            — one replacement + its compression
//   rb_tree_base           — the tree PieceTree is built on
//   piece_tree_types       — Piece, BufferCursor, snapshots
//   piece_tree_base        — the piece table
//   piece_tree_text_buffer — ITextBuffer: EOL, BOM, applyEdits
//   piece_tree_text_buffer_builder — chunked ingestion
//     ↓
//   interval_tree          — decorations as tracked intervals
//   decorations            — deltaDecorations + id management
//     ↓
//   text_model_search      — find / findNext / findPrevious
//   edit_stack             — undo elements + the per-document stack
//     ↓
//   document               — the assembled, mutable document
//
// `model_types.dart` holds the carriers these layers exchange (edit operations,
// the `strings` subset the search needs).

export 'char_code.dart';
export 'decorations.dart';
export 'document.dart';
export 'edit_stack.dart';
export 'eol_counter.dart';
export 'folding_model.dart';
export 'indentation.dart';
export 'indentation_guesser.dart';
export 'interval_tree.dart';
export 'model_types.dart';
export 'model_options.dart';
export 'piece_tree_base.dart' show LineStarts, createLineStarts, createLineStartsFast;
export 'piece_tree_text_buffer.dart';
export 'piece_tree_text_buffer_builder.dart';
export 'piece_tree_types.dart';
export 'position.dart';
export 'range.dart';
export 'selection.dart';
export 'strings.dart';
export 'text_change.dart';
export 'text_model_search.dart';
