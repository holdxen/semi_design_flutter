// batch859 replay template (record-replay, no hand-written expectations).
// Rendered into test/monaco_batch859_test.dart by tool/ts2dart/_gen_batch859.py.
//
// Real-port replay of the official
//   editor/test/browser/widget/virtualizedItemManager.test.ts (6 cases).
// It drives the ported VirtualizedItemManager / VirtualizedItemTemplate /
// VirtualizedItemBinding against the REAL base/common/observable.dart
// (observableValue / constObservable / autorun for the fixture-level
// observations) and replays the official TestItem / TestTemplate /
// createContext() doubles. Every observed value is recomputed here; it is
// compared against the recorded `actual` value / per-operation snapshot from
// tool/ts2dart/batch859_truth.json (never against its `expected` value).
//
// The official suite's last case calls `this.skip()` when
// `typeof globalThis.gc !== 'function'`. The truth recorder runs WITHOUT
// --expose-gc, so that case is recorded as `skipped` and is replayed with an
// explicit `skip:` marker (no GC assertion is fabricated).
//
// Adaptations, all recorded in the batch report:
//   - the shipped Dart port is self-contained: observable / lifecycle /
//     event / compressed-scroll-view are replayable carriers injected into
//     the manager (virtualizedItemManager.dart has no imports). The replay
//     therefore uses the port's carriers for the manager internals, while the
//     fixture-level observables the official test constructs are real
//     base/common/observable.dart values adapted to the port's
//     `IObservableLike` surface;
//   - due to that carrier, the manager's autorun reruns all registered
//     autoruns on each observable write (the TS runtime only reruns affected
//     ones). This affects autorun *run counts* only, never the observable
//     state; the recorded `autorunRuns` is informational and is not compared;
//   - TS `undefined` is carried by `_undefined` for the three official
//     assertions that read an unbound `currentBinding` / `binding`;
//   - the TS `Error` thrown by `BugIndicatingError` and by the fixture's
//     `Error('Failed to bind a')` is normalized to `{name: 'Error', message}`
//     so the Dart port's exception classes compare faithfully.
// ---------------------------------------------------------------------------

// ignore_for_file: avoid_print, non_constant_identifier_names

import 'dart:convert' show base64, jsonDecode, jsonEncode, utf8;

import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/observable.dart' as obs;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/multi_diff_editor/compressed_virtualized_scroll_view.dart'
    show CsvObs, ICompressedVirtualizedScrollViewContext;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/multi_diff_editor/virtualized_item_manager.dart'
    as target;
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/offset_range.dart'
    show OffsetRange;

const String _truthB64 = 'eyJzb3VyY2UiOiJ2aXJ0dWFsaXplZEl0ZW1NYW5hZ2VyLnRlc3QudHMiLCJjYXNlcyI6W3sibmFtZSI6InN0cmljdGx5IHRyYW5zZmVycyBhIHBvb2xlZCB0ZW1wbGF0ZSBiZXR3ZWVuIHR5cGVkIGJpbmRpbmdzIiwic3RhdHVzIjoicGFzc2VkIiwic2tpcFJlYXNvbiI6bnVsbCwiZml4dHVyZSI6eyJpdGVtcyI6W3siaWQiOiJhIiwic2l6ZSI6MTAwLCJ0ZW1wbGF0ZUlkIjoidGVzdCJ9LHsiaWQiOiJiIiwic2l6ZSI6MjAwLCJ0ZW1wbGF0ZUlkIjoidGVzdCJ9XSwiY29udGV4dCI6eyJoYXNDb250ZW50RG9tTm9kZSI6dHJ1ZSwiaGFzT3ZlcmZsb3dXaWRnZXRzRG9tTm9kZSI6dHJ1ZSwic2Nyb2xsTGVmdCI6MH19LCJvcHMiOlt7ImluZGV4IjowLCJraW5kIjoiY29uc3RydWN0IiwiYXJncyI6eyJpdGVtcyI6W3siaWQiOiJhIiwic2l6ZSI6MTAwLCJ0ZW1wbGF0ZUlkIjoidGVzdCJ9LHsiaWQiOiJiIiwic2l6ZSI6MjAwLCJ0ZW1wbGF0ZUlkIjoidGVzdCJ9XSwiY29udGV4dCI6eyJoYXNDb250ZW50RG9tTm9kZSI6dHJ1ZSwiaGFzT3ZlcmZsb3dXaWRnZXRzRG9tTm9kZSI6dHJ1ZSwic2Nyb2xsTGVmdCI6MH19LCJvdXRjb21lIjp7ImtpbmQiOiJyZXR1cm5lZCJ9LCJzbmFwc2hvdCI6eyJpdGVtcyI6W3siaWQiOiJhIiwidGVtcGxhdGUiOm51bGwsImJpbmRpbmciOm51bGwsInNpemUiOjEwMCwibWF4U2Nyb2xsIjowfSx7ImlkIjoiYiIsInRlbXBsYXRlIjpudWxsLCJiaW5kaW5nIjpudWxsLCJzaXplIjoyMDAsIm1heFNjcm9sbCI6MH1dLCJwb29scyI6W10sInRlbXBsYXRlcyI6W10sImJpbmRpbmdzIjpbXX19LHsiaW5kZXgiOjEsImtpbmQiOiJyZW5kZXIiLCJhcmdzIjp7Iml0ZW0iOiJhIiwicmVuZGVyZWRSYW5nZSI6WzAsMTAwXSwic2Nyb2xsT2Zmc2V0IjowLCJ3aWR0aCI6ODAwLCJyZW5kZXJlZFZpZXdwb3J0IjpbMCwxMDBdfSwib3V0Y29tZSI6eyJraW5kIjoicmV0dXJuZWQifSwic25hcHNob3QiOnsiaXRlbXMiOlt7ImlkIjoiYSIsInRlbXBsYXRlIjoidGVtcGxhdGUwIiwiYmluZGluZyI6ImJpbmRpbmcwIiwic2l6ZSI6MTAwLCJtYXhTY3JvbGwiOjB9LHsiaWQiOiJiIiwidGVtcGxhdGUiOm51bGwsImJpbmRpbmciOm51bGwsInNpemUiOjIwMCwibWF4U2Nyb2xsIjowfV0sInBvb2xzIjpbeyJrZXkiOiJ0ZXN0IiwidW51c2VkIjowLCJ1c2VkIjoxLCJ1bnVzZWRUZW1wbGF0ZXMiOltdLCJ1c2VkVGVtcGxhdGVzIjpbInRlbXBsYXRlMCJdfV0sInRlbXBsYXRlcyI6W3sibGFiZWwiOiJ0ZW1wbGF0ZTAiLCJjdXJyZW50QmluZGluZyI6ImJpbmRpbmcwIiwiZGlzcG9zZWQiOmZhbHNlfV0sImJpbmRpbmdzIjpbeyJsYWJlbCI6ImJpbmRpbmcwIiwiaXRlbSI6ImEiLCJkaXNwb3NlZCI6ZmFsc2V9XX19LHsiaW5kZXgiOjIsImtpbmQiOiJiaW5kIiwiYXJncyI6eyJ0ZW1wbGF0ZSI6InRlbXBsYXRlMCIsIml0ZW0iOiJiIiwiaW5pdGlhbFNpemUiOjIwMH0sIm91dGNvbWUiOnsia2luZCI6InRocmV3IiwiZXJyb3IiOnsiJGVycm9yIjp7Im5hbWUiOiJFcnJvciIsIm1lc3NhZ2UiOiJDYW5ub3QgcmViaW5kIGEgdmlydHVhbGl6ZWQgdGVtcGxhdGUgYmVmb3JlIGRpc3Bvc2luZyBpdHMgY3VycmVudCBiaW5kaW5nIn19fSwic25hcHNob3QiOnsiaXRlbXMiOlt7ImlkIjoiYSIsInRlbXBsYXRlIjoidGVtcGxhdGUwIiwiYmluZGluZyI6ImJpbmRpbmcwIiwic2l6ZSI6MTAwLCJtYXhTY3JvbGwiOjB9LHsiaWQiOiJiIiwidGVtcGxhdGUiOm51bGwsImJpbmRpbmciOm51bGwsInNpemUiOjIwMCwibWF4U2Nyb2xsIjowfV0sInBvb2xzIjpbeyJrZXkiOiJ0ZXN0IiwidW51c2VkIjowLCJ1c2VkIjoxLCJ1bnVzZWRUZW1wbGF0ZXMiOltdLCJ1c2VkVGVtcGxhdGVzIjpbInRlbXBsYXRlMCJdfV0sInRlbXBsYXRlcyI6W3sibGFiZWwiOiJ0ZW1wbGF0ZTAiLCJjdXJyZW50QmluZGluZyI6ImJpbmRpbmcwIiwiZGlzcG9zZWQiOmZhbHNlfV0sImJpbmRpbmdzIjpbeyJsYWJlbCI6ImJpbmRpbmcwIiwiaXRlbSI6ImEiLCJkaXNwb3NlZCI6ZmFsc2V9XX19LHsiaW5kZXgiOjMsImtpbmQiOiJoaWRlIiwiYXJncyI6eyJpdGVtIjoiYSJ9LCJvdXRjb21lIjp7ImtpbmQiOiJyZXR1cm5lZCJ9LCJzbmFwc2hvdCI6eyJpdGVtcyI6W3siaWQiOiJhIiwidGVtcGxhdGUiOm51bGwsImJpbmRpbmciOm51bGwsInNpemUiOjEwMCwibWF4U2Nyb2xsIjowfSx7ImlkIjoiYiIsInRlbXBsYXRlIjpudWxsLCJiaW5kaW5nIjpudWxsLCJzaXplIjoyMDAsIm1heFNjcm9sbCI6MH1dLCJwb29scyI6W3sia2V5IjoidGVzdCIsInVudXNlZCI6MSwidXNlZCI6MCwidW51c2VkVGVtcGxhdGVzIjpbInRlbXBsYXRlMCJdLCJ1c2VkVGVtcGxhdGVzIjpbXX1dLCJ0ZW1wbGF0ZXMiOlt7ImxhYmVsIjoidGVtcGxhdGUwIiwiY3VycmVudEJpbmRpbmciOm51bGwsImRpc3Bvc2VkIjpmYWxzZX1dLCJiaW5kaW5ncyI6W3sibGFiZWwiOiJiaW5kaW5nMCIsIml0ZW0iOiJhIiwiZGlzcG9zZWQiOnRydWV9XX19LHsiaW5kZXgiOjQsImtpbmQiOiJyZW5kZXIiLCJhcmdzIjp7Iml0ZW0iOiJiIiwicmVuZGVyZWRSYW5nZSI6WzAsMTAwXSwic2Nyb2xsT2Zmc2V0IjowLCJ3aWR0aCI6ODAwLCJyZW5kZXJlZFZpZXdwb3J0IjpbMCwxMDBdfSwib3V0Y29tZSI6eyJraW5kIjoicmV0dXJuZWQifSwic25hcHNob3QiOnsiaXRlbXMiOlt7ImlkIjoiYSIsInRlbXBsYXRlIjpudWxsLCJiaW5kaW5nIjpudWxsLCJzaXplIjoxMDAsIm1heFNjcm9sbCI6MH0seyJpZCI6ImIiLCJ0ZW1wbGF0ZSI6InRlbXBsYXRlMCIsImJpbmRpbmciOiJiaW5kaW5nMSIsInNpemUiOjIwMCwibWF4U2Nyb2xsIjowfV0sInBvb2xzIjpbeyJrZXkiOiJ0ZXN0IiwidW51c2VkIjowLCJ1c2VkIjoxLCJ1bnVzZWRUZW1wbGF0ZXMiOltdLCJ1c2VkVGVtcGxhdGVzIjpbInRlbXBsYXRlMCJdfV0sInRlbXBsYXRlcyI6W3sibGFiZWwiOiJ0ZW1wbGF0ZTAiLCJjdXJyZW50QmluZGluZyI6ImJpbmRpbmcxIiwiZGlzcG9zZWQiOmZhbHNlfV0sImJpbmRpbmdzIjpbeyJsYWJlbCI6ImJpbmRpbmcwIiwiaXRlbSI6ImEiLCJkaXNwb3NlZCI6dHJ1ZX0seyJsYWJlbCI6ImJpbmRpbmcxIiwiaXRlbSI6ImIiLCJkaXNwb3NlZCI6ZmFsc2V9XX19XSwiYXNzZXJ0aW9ucyI6W3sidHlwZSI6InRocm93cyIsImFjdHVhbCI6eyJraW5kIjoidGhyZXciLCJlcnJvciI6eyIkZXJyb3IiOnsibmFtZSI6IkVycm9yIiwibWVzc2FnZSI6IkNhbm5vdCByZWJpbmQgYSB2aXJ0dWFsaXplZCB0ZW1wbGF0ZSBiZWZvcmUgZGlzcG9zaW5nIGl0cyBjdXJyZW50IGJpbmRpbmcifX19LCJleHBlY3RlZCI6eyJ0aHJvd3MiOnRydWV9LCJtZXNzYWdlIjpudWxsfSx7InR5cGUiOiJkZWVwU3RyaWN0RXF1YWwiLCJhY3R1YWwiOnsidGVtcGxhdGVDb3VudCI6MSwiZmlyc3RCaW5kaW5nSXRlbSI6ImEiLCJmaXJzdEJpbmRpbmdEaXNwb3NlZCI6dHJ1ZSwiY3VycmVudEJpbmRpbmdJdGVtIjoiYiIsInNlY29uZEJpbmRpbmdJdGVtIjoiYiIsInZpcnR1YWxBU2l6ZSI6MTAwLCJ2aXJ0dWFsQlNpemUiOjIwMH0sImV4cGVjdGVkIjp7InRlbXBsYXRlQ291bnQiOjEsImZpcnN0QmluZGluZ0l0ZW0iOiJhIiwiZmlyc3RCaW5kaW5nRGlzcG9zZWQiOnRydWUsImN1cnJlbnRCaW5kaW5nSXRlbSI6ImIiLCJzZWNvbmRCaW5kaW5nSXRlbSI6ImIiLCJ2aXJ0dWFsQVNpemUiOjEwMCwidmlydHVhbEJTaXplIjoyMDB9LCJtZXNzYWdlIjpudWxsfV0sIm9ic2VydmFibGVzIjpbeyJuYW1lIjoiaXRlbXMiLCJpbml0aWFsIjpbeyJpZCI6ImEiLCJzaXplIjoxMDAsInRlbXBsYXRlSWQiOiJ0ZXN0In0seyJpZCI6ImIiLCJzaXplIjoyMDAsInRlbXBsYXRlSWQiOiJ0ZXN0In1dfV0sImF1dG9ydW5SdW5zIjo2fSx7Im5hbWUiOiJ1c2VzIHNlcGFyYXRlIHBvb2xzIGZvciBkaWZmZXJlbnQgdGVtcGxhdGUgSURzIiwic3RhdHVzIjoicGFzc2VkIiwic2tpcFJlYXNvbiI6bnVsbCwiZml4dHVyZSI6eyJpdGVtcyI6W3siaWQiOiJhIiwic2l6ZSI6MTAwLCJ0ZW1wbGF0ZUlkIjoidGV4dCJ9LHsiaWQiOiJiIiwic2l6ZSI6MjAwLCJ0ZW1wbGF0ZUlkIjoiaW1hZ2UifV0sImNvbnRleHQiOnsiaGFzQ29udGVudERvbU5vZGUiOnRydWUsImhhc092ZXJmbG93V2lkZ2V0c0RvbU5vZGUiOnRydWUsInNjcm9sbExlZnQiOjB9fSwib3BzIjpbeyJpbmRleCI6MCwia2luZCI6ImNvbnN0cnVjdCIsImFyZ3MiOnsiaXRlbXMiOlt7ImlkIjoiYSIsInNpemUiOjEwMCwidGVtcGxhdGVJZCI6InRleHQifSx7ImlkIjoiYiIsInNpemUiOjIwMCwidGVtcGxhdGVJZCI6ImltYWdlIn1dLCJjb250ZXh0Ijp7Imhhc0NvbnRlbnREb21Ob2RlIjp0cnVlLCJoYXNPdmVyZmxvd1dpZGdldHNEb21Ob2RlIjp0cnVlLCJzY3JvbGxMZWZ0IjowfX0sIm91dGNvbWUiOnsia2luZCI6InJldHVybmVkIn0sInNuYXBzaG90Ijp7Iml0ZW1zIjpbeyJpZCI6ImEiLCJ0ZW1wbGF0ZSI6bnVsbCwiYmluZGluZyI6bnVsbCwic2l6ZSI6MTAwLCJtYXhTY3JvbGwiOjB9LHsiaWQiOiJiIiwidGVtcGxhdGUiOm51bGwsImJpbmRpbmciOm51bGwsInNpemUiOjIwMCwibWF4U2Nyb2xsIjowfV0sInBvb2xzIjpbXSwidGVtcGxhdGVzIjpbXSwiYmluZGluZ3MiOltdfX0seyJpbmRleCI6MSwia2luZCI6InJlbmRlciIsImFyZ3MiOnsiaXRlbSI6ImEiLCJyZW5kZXJlZFJhbmdlIjpbMCwxMDBdLCJzY3JvbGxPZmZzZXQiOjAsIndpZHRoIjo4MDAsInJlbmRlcmVkVmlld3BvcnQiOlswLDEwMF19LCJvdXRjb21lIjp7ImtpbmQiOiJyZXR1cm5lZCJ9LCJzbmFwc2hvdCI6eyJpdGVtcyI6W3siaWQiOiJhIiwidGVtcGxhdGUiOiJ0ZW1wbGF0ZTAiLCJiaW5kaW5nIjoiYmluZGluZzAiLCJzaXplIjoxMDAsIm1heFNjcm9sbCI6MH0seyJpZCI6ImIiLCJ0ZW1wbGF0ZSI6bnVsbCwiYmluZGluZyI6bnVsbCwic2l6ZSI6MjAwLCJtYXhTY3JvbGwiOjB9XSwicG9vbHMiOlt7ImtleSI6InRleHQiLCJ1bnVzZWQiOjAsInVzZWQiOjEsInVudXNlZFRlbXBsYXRlcyI6W10sInVzZWRUZW1wbGF0ZXMiOlsidGVtcGxhdGUwIl19XSwidGVtcGxhdGVzIjpbeyJsYWJlbCI6InRlbXBsYXRlMCIsImN1cnJlbnRCaW5kaW5nIjoiYmluZGluZzAiLCJkaXNwb3NlZCI6ZmFsc2V9XSwiYmluZGluZ3MiOlt7ImxhYmVsIjoiYmluZGluZzAiLCJpdGVtIjoiYSIsImRpc3Bvc2VkIjpmYWxzZX1dfX0seyJpbmRleCI6Miwia2luZCI6InJlbmRlciIsImFyZ3MiOnsiaXRlbSI6ImIiLCJyZW5kZXJlZFJhbmdlIjpbMCwxMDBdLCJzY3JvbGxPZmZzZXQiOjAsIndpZHRoIjo4MDAsInJlbmRlcmVkVmlld3BvcnQiOlswLDEwMF19LCJvdXRjb21lIjp7ImtpbmQiOiJyZXR1cm5lZCJ9LCJzbmFwc2hvdCI6eyJpdGVtcyI6W3siaWQiOiJhIiwidGVtcGxhdGUiOiJ0ZW1wbGF0ZTAiLCJiaW5kaW5nIjoiYmluZGluZzAiLCJzaXplIjoxMDAsIm1heFNjcm9sbCI6MH0seyJpZCI6ImIiLCJ0ZW1wbGF0ZSI6InRlbXBsYXRlMSIsImJpbmRpbmciOiJiaW5kaW5nMSIsInNpemUiOjIwMCwibWF4U2Nyb2xsIjowfV0sInBvb2xzIjpbeyJrZXkiOiJ0ZXh0IiwidW51c2VkIjowLCJ1c2VkIjoxLCJ1bnVzZWRUZW1wbGF0ZXMiOltdLCJ1c2VkVGVtcGxhdGVzIjpbInRlbXBsYXRlMCJdfSx7ImtleSI6ImltYWdlIiwidW51c2VkIjowLCJ1c2VkIjoxLCJ1bnVzZWRUZW1wbGF0ZXMiOltdLCJ1c2VkVGVtcGxhdGVzIjpbInRlbXBsYXRlMSJdfV0sInRlbXBsYXRlcyI6W3sibGFiZWwiOiJ0ZW1wbGF0ZTAiLCJjdXJyZW50QmluZGluZyI6ImJpbmRpbmcwIiwiZGlzcG9zZWQiOmZhbHNlfSx7ImxhYmVsIjoidGVtcGxhdGUxIiwiY3VycmVudEJpbmRpbmciOiJiaW5kaW5nMSIsImRpc3Bvc2VkIjpmYWxzZX1dLCJiaW5kaW5ncyI6W3sibGFiZWwiOiJiaW5kaW5nMCIsIml0ZW0iOiJhIiwiZGlzcG9zZWQiOmZhbHNlfSx7ImxhYmVsIjoiYmluZGluZzEiLCJpdGVtIjoiYiIsImRpc3Bvc2VkIjpmYWxzZX1dfX1dLCJhc3NlcnRpb25zIjpbeyJ0eXBlIjoiZGVlcFN0cmljdEVxdWFsIiwiYWN0dWFsIjpbInRleHQiLCJpbWFnZSJdLCJleHBlY3RlZCI6WyJ0ZXh0IiwiaW1hZ2UiXSwibWVzc2FnZSI6bnVsbH1dLCJvYnNlcnZhYmxlcyI6W10sImF1dG9ydW5SdW5zIjo0fSx7Im5hbWUiOiJwcmVzZXJ2ZXMgYSBuZXcgYmluZGluZyB3aGVuIHVuYmluZGluZyB0cmlnZ2VycyBzeW5jaHJvbm91cyB0ZW1wbGF0ZSByZXVzZSIsInN0YXR1cyI6InBhc3NlZCIsInNraXBSZWFzb24iOm51bGwsImZpeHR1cmUiOm51bGwsIm9wcyI6W3siaW5kZXgiOjAsImtpbmQiOiJiaW5kIiwiYXJncyI6eyJ0ZW1wbGF0ZSI6InRlbXBsYXRlMCIsIml0ZW0iOiJhIiwiaW5pdGlhbFNpemUiOjEwMH0sIm91dGNvbWUiOnsia2luZCI6InJldHVybmVkIiwidmFsdWUiOnsiYmluZGluZyI6ImJpbmRpbmcwIn19LCJzbmFwc2hvdCI6eyJpdGVtcyI6W10sInBvb2xzIjpbXSwidGVtcGxhdGVzIjpbeyJsYWJlbCI6InRlbXBsYXRlMCIsImN1cnJlbnRCaW5kaW5nIjoiYmluZGluZzAiLCJkaXNwb3NlZCI6ZmFsc2V9XSwiYmluZGluZ3MiOlt7ImxhYmVsIjoiYmluZGluZzAiLCJpdGVtIjoiYSIsImRpc3Bvc2VkIjpmYWxzZX1dfX0seyJpbmRleCI6MSwia2luZCI6ImJpbmRpbmdEaXNwb3NlIiwiYXJncyI6eyJiaW5kaW5nIjoiYmluZGluZzAiLCJpdGVtIjoiYSJ9LCJvdXRjb21lIjp7ImtpbmQiOiJyZXR1cm5lZCJ9LCJzbmFwc2hvdCI6eyJpdGVtcyI6W10sInBvb2xzIjpbXSwidGVtcGxhdGVzIjpbeyJsYWJlbCI6InRlbXBsYXRlMCIsImN1cnJlbnRCaW5kaW5nIjoiYmluZGluZzEiLCJkaXNwb3NlZCI6ZmFsc2V9XSwiYmluZGluZ3MiOlt7ImxhYmVsIjoiYmluZGluZzAiLCJpdGVtIjoiYSIsImRpc3Bvc2VkIjp0cnVlfSx7ImxhYmVsIjoiYmluZGluZzEiLCJpdGVtIjoiYiIsImRpc3Bvc2VkIjpmYWxzZX1dfX0seyJpbmRleCI6Miwia2luZCI6ImJpbmRpbmdEaXNwb3NlIiwiYXJncyI6eyJiaW5kaW5nIjoiYmluZGluZzEiLCJpdGVtIjoiYiJ9LCJvdXRjb21lIjp7ImtpbmQiOiJyZXR1cm5lZCJ9LCJzbmFwc2hvdCI6eyJpdGVtcyI6W10sInBvb2xzIjpbXSwidGVtcGxhdGVzIjpbeyJsYWJlbCI6InRlbXBsYXRlMCIsImN1cnJlbnRCaW5kaW5nIjpudWxsLCJkaXNwb3NlZCI6ZmFsc2V9XSwiYmluZGluZ3MiOlt7ImxhYmVsIjoiYmluZGluZzAiLCJpdGVtIjoiYSIsImRpc3Bvc2VkIjp0cnVlfSx7ImxhYmVsIjoiYmluZGluZzEiLCJpdGVtIjoiYiIsImRpc3Bvc2VkIjp0cnVlfV19fV0sImFzc2VydGlvbnMiOlt7InR5cGUiOiJkZWVwU3RyaWN0RXF1YWwiLCJhY3R1YWwiOnsiY3VycmVudEl0ZW0iOiJiIiwiZmlyc3REaXNwb3NlZCI6dHJ1ZSwic2Vjb25kRGlzcG9zZWQiOnRydWUsImN1cnJlbnRCaW5kaW5nIjp7IiR1bmRlZmluZWQiOnRydWV9fSwiZXhwZWN0ZWQiOnsiY3VycmVudEl0ZW0iOiJiIiwiZmlyc3REaXNwb3NlZCI6dHJ1ZSwic2Vjb25kRGlzcG9zZWQiOnRydWUsImN1cnJlbnRCaW5kaW5nIjp7IiR1bmRlZmluZWQiOnRydWV9fSwibWVzc2FnZSI6bnVsbH1dLCJvYnNlcnZhYmxlcyI6W10sImF1dG9ydW5SdW5zIjo0fSx7Im5hbWUiOiJtYW5hZ2VyIGRpc3Bvc2FsIHJlbGVhc2VzIGJvdGggYWN0aXZlIGFuZCBpZGxlIHRlbXBsYXRlcyIsInN0YXR1cyI6InBhc3NlZCIsInNraXBSZWFzb24iOm51bGwsImZpeHR1cmUiOnsiaXRlbXMiOlt7ImlkIjoiYSIsInNpemUiOjEwMCwidGVtcGxhdGVJZCI6InRlc3QifSx7ImlkIjoiYiIsInNpemUiOjEwMCwidGVtcGxhdGVJZCI6InRlc3QifV0sImNvbnRleHQiOnsiaGFzQ29udGVudERvbU5vZGUiOnRydWUsImhhc092ZXJmbG93V2lkZ2V0c0RvbU5vZGUiOnRydWUsInNjcm9sbExlZnQiOjB9fSwib3BzIjpbeyJpbmRleCI6MCwia2luZCI6ImNvbnN0cnVjdCIsImFyZ3MiOnsiaXRlbXMiOlt7ImlkIjoiYSIsInNpemUiOjEwMCwidGVtcGxhdGVJZCI6InRlc3QifSx7ImlkIjoiYiIsInNpemUiOjEwMCwidGVtcGxhdGVJZCI6InRlc3QifV0sImNvbnRleHQiOnsiaGFzQ29udGVudERvbU5vZGUiOnRydWUsImhhc092ZXJmbG93V2lkZ2V0c0RvbU5vZGUiOnRydWUsInNjcm9sbExlZnQiOjB9fSwib3V0Y29tZSI6eyJraW5kIjoicmV0dXJuZWQifSwic25hcHNob3QiOnsiaXRlbXMiOlt7ImlkIjoiYSIsInRlbXBsYXRlIjpudWxsLCJiaW5kaW5nIjpudWxsLCJzaXplIjoxMDAsIm1heFNjcm9sbCI6MH0seyJpZCI6ImIiLCJ0ZW1wbGF0ZSI6bnVsbCwiYmluZGluZyI6bnVsbCwic2l6ZSI6MTAwLCJtYXhTY3JvbGwiOjB9XSwicG9vbHMiOltdLCJ0ZW1wbGF0ZXMiOltdLCJiaW5kaW5ncyI6W119fSx7ImluZGV4IjoxLCJraW5kIjoicmVuZGVyIiwiYXJncyI6eyJpdGVtIjoiYSIsInJlbmRlcmVkUmFuZ2UiOlswLDEwMF0sInNjcm9sbE9mZnNldCI6MCwid2lkdGgiOjgwMCwicmVuZGVyZWRWaWV3cG9ydCI6WzAsMTAwXX0sIm91dGNvbWUiOnsia2luZCI6InJldHVybmVkIn0sInNuYXBzaG90Ijp7Iml0ZW1zIjpbeyJpZCI6ImEiLCJ0ZW1wbGF0ZSI6InRlbXBsYXRlMCIsImJpbmRpbmciOiJiaW5kaW5nMCIsInNpemUiOjEwMCwibWF4U2Nyb2xsIjowfSx7ImlkIjoiYiIsInRlbXBsYXRlIjpudWxsLCJiaW5kaW5nIjpudWxsLCJzaXplIjoxMDAsIm1heFNjcm9sbCI6MH1dLCJwb29scyI6W3sia2V5IjoidGVzdCIsInVudXNlZCI6MCwidXNlZCI6MSwidW51c2VkVGVtcGxhdGVzIjpbXSwidXNlZFRlbXBsYXRlcyI6WyJ0ZW1wbGF0ZTAiXX1dLCJ0ZW1wbGF0ZXMiOlt7ImxhYmVsIjoidGVtcGxhdGUwIiwiY3VycmVudEJpbmRpbmciOiJiaW5kaW5nMCIsImRpc3Bvc2VkIjpmYWxzZX1dLCJiaW5kaW5ncyI6W3sibGFiZWwiOiJiaW5kaW5nMCIsIml0ZW0iOiJhIiwiZGlzcG9zZWQiOmZhbHNlfV19fSx7ImluZGV4IjoyLCJraW5kIjoicmVuZGVyIiwiYXJncyI6eyJpdGVtIjoiYiIsInJlbmRlcmVkUmFuZ2UiOlswLDEwMF0sInNjcm9sbE9mZnNldCI6MCwid2lkdGgiOjgwMCwicmVuZGVyZWRWaWV3cG9ydCI6WzAsMTAwXX0sIm91dGNvbWUiOnsia2luZCI6InJldHVybmVkIn0sInNuYXBzaG90Ijp7Iml0ZW1zIjpbeyJpZCI6ImEiLCJ0ZW1wbGF0ZSI6InRlbXBsYXRlMCIsImJpbmRpbmciOiJiaW5kaW5nMCIsInNpemUiOjEwMCwibWF4U2Nyb2xsIjowfSx7ImlkIjoiYiIsInRlbXBsYXRlIjoidGVtcGxhdGUxIiwiYmluZGluZyI6ImJpbmRpbmcxIiwic2l6ZSI6MTAwLCJtYXhTY3JvbGwiOjB9XSwicG9vbHMiOlt7ImtleSI6InRlc3QiLCJ1bnVzZWQiOjAsInVzZWQiOjIsInVudXNlZFRlbXBsYXRlcyI6W10sInVzZWRUZW1wbGF0ZXMiOlsidGVtcGxhdGUwIiwidGVtcGxhdGUxIl19XSwidGVtcGxhdGVzIjpbeyJsYWJlbCI6InRlbXBsYXRlMCIsImN1cnJlbnRCaW5kaW5nIjoiYmluZGluZzAiLCJkaXNwb3NlZCI6ZmFsc2V9LHsibGFiZWwiOiJ0ZW1wbGF0ZTEiLCJjdXJyZW50QmluZGluZyI6ImJpbmRpbmcxIiwiZGlzcG9zZWQiOmZhbHNlfV0sImJpbmRpbmdzIjpbeyJsYWJlbCI6ImJpbmRpbmcwIiwiaXRlbSI6ImEiLCJkaXNwb3NlZCI6ZmFsc2V9LHsibGFiZWwiOiJiaW5kaW5nMSIsIml0ZW0iOiJiIiwiZGlzcG9zZWQiOmZhbHNlfV19fSx7ImluZGV4IjozLCJraW5kIjoiaGlkZSIsImFyZ3MiOnsiaXRlbSI6ImEifSwib3V0Y29tZSI6eyJraW5kIjoicmV0dXJuZWQifSwic25hcHNob3QiOnsiaXRlbXMiOlt7ImlkIjoiYSIsInRlbXBsYXRlIjpudWxsLCJiaW5kaW5nIjpudWxsLCJzaXplIjoxMDAsIm1heFNjcm9sbCI6MH0seyJpZCI6ImIiLCJ0ZW1wbGF0ZSI6InRlbXBsYXRlMSIsImJpbmRpbmciOiJiaW5kaW5nMSIsInNpemUiOjEwMCwibWF4U2Nyb2xsIjowfV0sInBvb2xzIjpbeyJrZXkiOiJ0ZXN0IiwidW51c2VkIjoxLCJ1c2VkIjoxLCJ1bnVzZWRUZW1wbGF0ZXMiOlsidGVtcGxhdGUwIl0sInVzZWRUZW1wbGF0ZXMiOlsidGVtcGxhdGUxIl19XSwidGVtcGxhdGVzIjpbeyJsYWJlbCI6InRlbXBsYXRlMCIsImN1cnJlbnRCaW5kaW5nIjpudWxsLCJkaXNwb3NlZCI6ZmFsc2V9LHsibGFiZWwiOiJ0ZW1wbGF0ZTEiLCJjdXJyZW50QmluZGluZyI6ImJpbmRpbmcxIiwiZGlzcG9zZWQiOmZhbHNlfV0sImJpbmRpbmdzIjpbeyJsYWJlbCI6ImJpbmRpbmcwIiwiaXRlbSI6ImEiLCJkaXNwb3NlZCI6dHJ1ZX0seyJsYWJlbCI6ImJpbmRpbmcxIiwiaXRlbSI6ImIiLCJkaXNwb3NlZCI6ZmFsc2V9XX19LHsiaW5kZXgiOjQsImtpbmQiOiJtYW5hZ2VyRGlzcG9zZSIsImFyZ3MiOnt9LCJvdXRjb21lIjp7ImtpbmQiOiJyZXR1cm5lZCJ9LCJzbmFwc2hvdCI6eyJpdGVtcyI6W3siaWQiOiJhIiwidGVtcGxhdGUiOm51bGwsImJpbmRpbmciOm51bGwsInNpemUiOjEwMCwibWF4U2Nyb2xsIjowfSx7ImlkIjoiYiIsInRlbXBsYXRlIjpudWxsLCJiaW5kaW5nIjpudWxsLCJzaXplIjoxMDAsIm1heFNjcm9sbCI6MH1dLCJwb29scyI6W10sInRlbXBsYXRlcyI6W3sibGFiZWwiOiJ0ZW1wbGF0ZTAiLCJjdXJyZW50QmluZGluZyI6bnVsbCwiZGlzcG9zZWQiOnRydWV9LHsibGFiZWwiOiJ0ZW1wbGF0ZTEiLCJjdXJyZW50QmluZGluZyI6bnVsbCwiZGlzcG9zZWQiOnRydWV9XSwiYmluZGluZ3MiOlt7ImxhYmVsIjoiYmluZGluZzAiLCJpdGVtIjoiYSIsImRpc3Bvc2VkIjp0cnVlfSx7ImxhYmVsIjoiYmluZGluZzEiLCJpdGVtIjoiYiIsImRpc3Bvc2VkIjp0cnVlfV19fSx7ImluZGV4Ijo1LCJraW5kIjoibWFuYWdlckRpc3Bvc2UiLCJhcmdzIjp7fSwib3V0Y29tZSI6eyJraW5kIjoicmV0dXJuZWQifSwic25hcHNob3QiOnsiaXRlbXMiOlt7ImlkIjoiYSIsInRlbXBsYXRlIjpudWxsLCJiaW5kaW5nIjpudWxsLCJzaXplIjoxMDAsIm1heFNjcm9sbCI6MH0seyJpZCI6ImIiLCJ0ZW1wbGF0ZSI6bnVsbCwiYmluZGluZyI6bnVsbCwic2l6ZSI6MTAwLCJtYXhTY3JvbGwiOjB9XSwicG9vbHMiOltdLCJ0ZW1wbGF0ZXMiOlt7ImxhYmVsIjoidGVtcGxhdGUwIiwiY3VycmVudEJpbmRpbmciOm51bGwsImRpc3Bvc2VkIjp0cnVlfSx7ImxhYmVsIjoidGVtcGxhdGUxIiwiY3VycmVudEJpbmRpbmciOm51bGwsImRpc3Bvc2VkIjp0cnVlfV0sImJpbmRpbmdzIjpbeyJsYWJlbCI6ImJpbmRpbmcwIiwiaXRlbSI6ImEiLCJkaXNwb3NlZCI6dHJ1ZX0seyJsYWJlbCI6ImJpbmRpbmcxIiwiaXRlbSI6ImIiLCJkaXNwb3NlZCI6dHJ1ZX1dfX1dLCJhc3NlcnRpb25zIjpbeyJ0eXBlIjoiZGVlcFN0cmljdEVxdWFsIiwiYWN0dWFsIjp7ImJpbmRpbmdzRGlzcG9zZWQiOlt0cnVlLHRydWVdLCJ0ZW1wbGF0ZXMiOlt7ImRpc3Bvc2VkIjp0cnVlLCJjdXJyZW50QmluZGluZyI6eyIkdW5kZWZpbmVkIjp0cnVlfX0seyJkaXNwb3NlZCI6dHJ1ZSwiY3VycmVudEJpbmRpbmciOnsiJHVuZGVmaW5lZCI6dHJ1ZX19XX0sImV4cGVjdGVkIjp7ImJpbmRpbmdzRGlzcG9zZWQiOlt0cnVlLHRydWVdLCJ0ZW1wbGF0ZXMiOlt7ImRpc3Bvc2VkIjp0cnVlLCJjdXJyZW50QmluZGluZyI6eyIkdW5kZWZpbmVkIjp0cnVlfX0seyJkaXNwb3NlZCI6dHJ1ZSwiY3VycmVudEJpbmRpbmciOnsiJHVuZGVmaW5lZCI6dHJ1ZX19XX0sIm1lc3NhZ2UiOm51bGx9XSwib2JzZXJ2YWJsZXMiOltdLCJhdXRvcnVuUnVucyI6N30seyJuYW1lIjoiaWRsZSB0ZW1wbGF0ZXMgYWxsb3cgcHJldmlvdXMgYmluZGluZ3MgYW5kIGl0ZW1zIHRvIGJlIGNvbGxlY3RlZCBhZnRlciByZXBlYXRlZCByZXVzZSIsInN0YXR1cyI6InNraXBwZWQiLCJza2lwUmVhc29uIjoidHlwZW9mIGdsb2JhbFRoaXMuZ2MgIT09ICdmdW5jdGlvbicgKHJlY29yZGVyIHJ1bnMgd2l0aG91dCAtLWV4cG9zZS1nYykiLCJmaXh0dXJlIjpudWxsLCJvcHMiOltdLCJhc3NlcnRpb25zIjpbXSwib2JzZXJ2YWJsZXMiOltdLCJhdXRvcnVuUnVucyI6MH0seyJuYW1lIjoiaXNvbGF0ZXMgYSBmYWlsZWQgYmluZGluZyB3aXRob3V0IGNoYW5naW5nIGNhY2hlZCBsYXlvdXQgc3RhdGUiLCJzdGF0dXMiOiJwYXNzZWQiLCJza2lwUmVhc29uIjpudWxsLCJmaXh0dXJlIjp7Iml0ZW1zIjpbeyJpZCI6ImEiLCJzaXplIjoxMDAsInRlbXBsYXRlSWQiOiJ0ZXN0In0seyJpZCI6ImIiLCJzaXplIjoyMDAsInRlbXBsYXRlSWQiOiJ0ZXN0In1dLCJjb250ZXh0Ijp7Imhhc0NvbnRlbnREb21Ob2RlIjp0cnVlLCJoYXNPdmVyZmxvd1dpZGdldHNEb21Ob2RlIjp0cnVlLCJzY3JvbGxMZWZ0IjowfX0sIm9wcyI6W3siaW5kZXgiOjAsImtpbmQiOiJjb25zdHJ1Y3QiLCJhcmdzIjp7Iml0ZW1zIjpbeyJpZCI6ImEiLCJzaXplIjoxMDAsInRlbXBsYXRlSWQiOiJ0ZXN0In0seyJpZCI6ImIiLCJzaXplIjoyMDAsInRlbXBsYXRlSWQiOiJ0ZXN0In1dLCJjb250ZXh0Ijp7Imhhc0NvbnRlbnREb21Ob2RlIjp0cnVlLCJoYXNPdmVyZmxvd1dpZGdldHNEb21Ob2RlIjp0cnVlLCJzY3JvbGxMZWZ0IjowfX0sIm91dGNvbWUiOnsia2luZCI6InJldHVybmVkIn0sInNuYXBzaG90Ijp7Iml0ZW1zIjpbeyJpZCI6ImEiLCJ0ZW1wbGF0ZSI6bnVsbCwiYmluZGluZyI6bnVsbCwic2l6ZSI6MTAwLCJtYXhTY3JvbGwiOjB9LHsiaWQiOiJiIiwidGVtcGxhdGUiOm51bGwsImJpbmRpbmciOm51bGwsInNpemUiOjIwMCwibWF4U2Nyb2xsIjowfV0sInBvb2xzIjpbXSwidGVtcGxhdGVzIjpbXSwiYmluZGluZ3MiOltdfX0seyJpbmRleCI6MSwia2luZCI6InJlbmRlciIsImFyZ3MiOnsiaXRlbSI6ImEiLCJyZW5kZXJlZFJhbmdlIjpbMCwxMDBdLCJzY3JvbGxPZmZzZXQiOjAsIndpZHRoIjo4MDAsInJlbmRlcmVkVmlld3BvcnQiOlswLDEwMF19LCJvdXRjb21lIjp7ImtpbmQiOiJyZXR1cm5lZCJ9LCJzbmFwc2hvdCI6eyJpdGVtcyI6W3siaWQiOiJhIiwidGVtcGxhdGUiOm51bGwsImJpbmRpbmciOm51bGwsInNpemUiOjEwMCwibWF4U2Nyb2xsIjowfSx7ImlkIjoiYiIsInRlbXBsYXRlIjpudWxsLCJiaW5kaW5nIjpudWxsLCJzaXplIjoyMDAsIm1heFNjcm9sbCI6MH1dLCJwb29scyI6W3sia2V5IjoidGVzdCIsInVudXNlZCI6MSwidXNlZCI6MCwidW51c2VkVGVtcGxhdGVzIjpbInRlbXBsYXRlMCJdLCJ1c2VkVGVtcGxhdGVzIjpbXX1dLCJ0ZW1wbGF0ZXMiOlt7ImxhYmVsIjoidGVtcGxhdGUwIiwiY3VycmVudEJpbmRpbmciOm51bGwsImRpc3Bvc2VkIjpmYWxzZX1dLCJiaW5kaW5ncyI6W119fSx7ImluZGV4IjoyLCJraW5kIjoicmVuZGVyIiwiYXJncyI6eyJpdGVtIjoiYSIsInJlbmRlcmVkUmFuZ2UiOlswLDEwMF0sInNjcm9sbE9mZnNldCI6MCwid2lkdGgiOjgwMCwicmVuZGVyZWRWaWV3cG9ydCI6WzAsMTAwXX0sIm91dGNvbWUiOnsia2luZCI6InJldHVybmVkIn0sInNuYXBzaG90Ijp7Iml0ZW1zIjpbeyJpZCI6ImEiLCJ0ZW1wbGF0ZSI6bnVsbCwiYmluZGluZyI6bnVsbCwic2l6ZSI6MTAwLCJtYXhTY3JvbGwiOjB9LHsiaWQiOiJiIiwidGVtcGxhdGUiOm51bGwsImJpbmRpbmciOm51bGwsInNpemUiOjIwMCwibWF4U2Nyb2xsIjowfV0sInBvb2xzIjpbeyJrZXkiOiJ0ZXN0IiwidW51c2VkIjoxLCJ1c2VkIjowLCJ1bnVzZWRUZW1wbGF0ZXMiOlsidGVtcGxhdGUwIl0sInVzZWRUZW1wbGF0ZXMiOltdfV0sInRlbXBsYXRlcyI6W3sibGFiZWwiOiJ0ZW1wbGF0ZTAiLCJjdXJyZW50QmluZGluZyI6bnVsbCwiZGlzcG9zZWQiOmZhbHNlfV0sImJpbmRpbmdzIjpbXX19LHsiaW5kZXgiOjMsImtpbmQiOiJyZW5kZXIiLCJhcmdzIjp7Iml0ZW0iOiJiIiwicmVuZGVyZWRSYW5nZSI6WzAsMTAwXSwic2Nyb2xsT2Zmc2V0IjowLCJ3aWR0aCI6ODAwLCJyZW5kZXJlZFZpZXdwb3J0IjpbMCwxMDBdfSwib3V0Y29tZSI6eyJraW5kIjoicmV0dXJuZWQifSwic25hcHNob3QiOnsiaXRlbXMiOlt7ImlkIjoiYSIsInRlbXBsYXRlIjpudWxsLCJiaW5kaW5nIjpudWxsLCJzaXplIjoxMDAsIm1heFNjcm9sbCI6MH0seyJpZCI6ImIiLCJ0ZW1wbGF0ZSI6InRlbXBsYXRlMCIsImJpbmRpbmciOiJiaW5kaW5nMCIsInNpemUiOjIwMCwibWF4U2Nyb2xsIjowfV0sInBvb2xzIjpbeyJrZXkiOiJ0ZXN0IiwidW51c2VkIjowLCJ1c2VkIjoxLCJ1bnVzZWRUZW1wbGF0ZXMiOltdLCJ1c2VkVGVtcGxhdGVzIjpbInRlbXBsYXRlMCJdfV0sInRlbXBsYXRlcyI6W3sibGFiZWwiOiJ0ZW1wbGF0ZTAiLCJjdXJyZW50QmluZGluZyI6ImJpbmRpbmcwIiwiZGlzcG9zZWQiOmZhbHNlfV0sImJpbmRpbmdzIjpbeyJsYWJlbCI6ImJpbmRpbmcwIiwiaXRlbSI6ImIiLCJkaXNwb3NlZCI6ZmFsc2V9XX19XSwiYXNzZXJ0aW9ucyI6W3sidHlwZSI6ImRlZXBTdHJpY3RFcXVhbCIsImFjdHVhbCI6eyJiaW5kaW5nQXR0ZW1wdHMiOlsiYSIsImIiXSwiZXJyb3JzIjpbIkZhaWxlZCB0byBiaW5kIGEiXSwidmlydHVhbEFCaW5kaW5nIjp7IiR1bmRlZmluZWQiOnRydWV9LCJ2aXJ0dWFsQVNpemUiOjEwMCwidmlydHVhbEJCaW5kaW5nSXRlbSI6ImIifSwiZXhwZWN0ZWQiOnsiYmluZGluZ0F0dGVtcHRzIjpbImEiLCJiIl0sImVycm9ycyI6WyJGYWlsZWQgdG8gYmluZCBhIl0sInZpcnR1YWxBQmluZGluZyI6eyIkdW5kZWZpbmVkIjp0cnVlfSwidmlydHVhbEFTaXplIjoxMDAsInZpcnR1YWxCQmluZGluZ0l0ZW0iOiJiIn0sIm1lc3NhZ2UiOm51bGx9XSwib2JzZXJ2YWJsZXMiOltdLCJhdXRvcnVuUnVucyI6M31dfQ==';
const String _truthMd5 = '504489555e3349649da392750d541afb';

void main() {
  final Map<String, dynamic> truth =
      jsonDecode(utf8.decode(base64.decode(_truthB64))) as Map<String, dynamic>;
  final List<dynamic> cases = truth['cases'] as List<dynamic>;
  group('batch859 virtualizedItemManager (real port replay)', () {
    for (final dynamic raw in cases) {
      final Map<String, dynamic> c = raw as Map<String, dynamic>;
      final bool skipped = c['status'] == 'skipped';
      test(
        c['name'] as String,
        () => _CaseReplay(c).run(),
        skip: skipped
            ? (c['skipReason'] as String?) ?? 'official this.skip()'
            : false,
      );
    }
  });
}

// ===========================================================================
// Recorded replay.
// ===========================================================================
class _CaseReplay {
  _CaseReplay(this.c)
      : name = c['name'] as String,
        ops = (c['ops'] as List<dynamic>),
        assertions = (c['assertions'] as List<dynamic>);

  final Map<String, dynamic> c;
  final String name;
  final List<dynamic> ops;
  final List<dynamic> assertions;

  int opCursor = 0;
  int assertCursor = 0;

  final List<_TestBinding> bindings = <_TestBinding>[];
  final List<_TestTemplate> templates = <_TestTemplate>[];
  final List<dynamic> managedItems = <dynamic>[];

  int templateCounter = 0;
  int bindingCounter = 0;

  final List<String> failures = <String>[];

  void run() {
    try {
      switch (name) {
        case 'strictly transfers a pooled template between typed bindings':
          _caseStrictTransfer();
          break;
        case 'uses separate pools for different template IDs':
          _caseSeparatePools();
          break;
        case 'preserves a new binding when unbinding triggers synchronous '
            'template reuse':
          _casePreserveNewBinding();
          break;
        case 'manager disposal releases both active and idle templates':
          _caseManagerDisposal();
          break;
        case 'idle templates allow previous bindings and items to be '
            'collected after repeated reuse':
          // Recorded as skipped; flutter_test never executes this body.
          break;
        case 'isolates a failed binding without changing cached layout state':
          _caseFailedBinding();
          break;
        default:
          fail('[$name] unknown case');
      }
      if (opCursor != ops.length) {
        failures.add('only $opCursor/${ops.length} operations replayed; '
            'next recorded op: ${_jsonEncode(_safe(ops[opCursor]))}');
      }
      if (assertCursor != assertions.length) {
        failures.add('only $assertCursor/${assertions.length} assertions '
            'replayed; next recorded: '
            '${_jsonEncode(_safe(assertions[assertCursor]))}');
      }
      if (failures.isNotEmpty) {
        fail('[$name] (truth md5 $_truthMd5)\n${failures.join('\n')}');
      }
    } finally {
      target.resetReplayState();
    }
  }

  // -------------------------------------------------------------------------
  // Cases
  // -------------------------------------------------------------------------
  void _caseStrictTransfer() {
    target.resetReplayState();
    final List<_TestItem> items = _fixtureItems();
    final _TestItem itemB = items[1];
    final _RealItemsObservable itemsObs = _RealItemsObservable(items);
    final List<_TestTemplate> created = <_TestTemplate>[];
    final ICompressedVirtualizedScrollViewContext context =
        _createContext();
    late final target.VirtualizedItemManager<_TestItem, _TestBinding,
        _TestTemplate> manager;

    _event('construct', _constructArgs(items, context), () {
      manager = target.VirtualizedItemManager<_TestItem, _TestBinding,
          _TestTemplate>(
        itemsObs,
        context,
        _TestDelegate(
          this,
          templateIdOf: (_TestItem _) => 'test',
          createTemplateFor: (String templateId) {
            final _TestTemplate template = _TestTemplate(this);
            template.key = templateId;
            created.add(template);
            return template;
          },
        ),
      );
      managedItems.addAll((manager.virtualizedItems.get() as List<dynamic>));
    });

    final dynamic virtualA = managedItems[0];
    final dynamic virtualB = managedItems[1];
    final OffsetRange range = OffsetRange(0, 100);

    _event('render', _renderArgs('a', range), () {
      virtualA.render(range, 0, 800, range);
    });
    final _TestBinding bindingA = virtualA.binding.get() as _TestBinding;

    final _SimpleContext bindContext =
        _SimpleContext(itemB.size.get() as int);
    final Object? thrown = _event(
      'bind',
      <String, Object?>{
        'template': created[0].name,
        'item': 'b',
        'initialSize': bindContext.initialSize,
      },
      () => created[0].bind(itemB, bindContext),
    );
    _assertThrows(thrown);

    _event('hide', <String, Object?>{'item': 'a'}, () => virtualA.hide());
    _event('render', _renderArgs('b', range), () {
      virtualB.render(range, 0, 800, range);
    });
    final _TestBinding bindingB = virtualB.binding.get() as _TestBinding;

    _assertValue(<String, Object?>{
      'templateCount': created.length,
      'firstBindingItem': bindingA.item.id,
      'firstBindingDisposed': bindingA.didDispose,
      'currentBindingItem':
          (created[0].currentBinding.get() as dynamic)?.item.id,
      'secondBindingItem': bindingB.item.id,
      'virtualASize': virtualA.size.get(),
      'virtualBSize': virtualB.size.get(),
    });
  }

  void _caseSeparatePools() {
    target.resetReplayState();
    final List<_TestItem> items = _fixtureItems();
    final List<String> createdTemplateIds = <String>[];
    final ICompressedVirtualizedScrollViewContext context =
        _createContext();
    late final target.VirtualizedItemManager<_TestItem, _TestBinding,
        _TestTemplate> manager;

    _event('construct', _constructArgs(items, context), () {
      manager = target.VirtualizedItemManager<_TestItem, _TestBinding,
          _TestTemplate>(
        _ConstItemsObservable(items),
        context,
        _TestDelegate(
          this,
          templateIdOf: (item) => item.templateId,
          createTemplateFor: (String templateId) {
            createdTemplateIds.add(templateId);
            final _TestTemplate template = _TestTemplate(this);
            template.key = templateId;
            return template;
          },
        ),
      );
      managedItems.addAll((manager.virtualizedItems.get() as List<dynamic>));
    });

    final OffsetRange range = OffsetRange(0, 100);
    _event('render', _renderArgs('a', range), () {
      managedItems[0].render(range, 0, 800, range);
    });
    _event('render', _renderArgs('b', range), () {
      managedItems[1].render(range, 0, 800, range);
    });

    _assertValue(createdTemplateIds);
  }

  void _casePreserveNewBinding() {
    target.resetReplayState();
    final _TestTemplate template = _TestTemplate(this);
    final _SimpleContext context = _SimpleContext(100);
    final _TestItem itemA = _TestItem('a', 100);

    final Object? bindError = _event(
      'bind',
      <String, Object?>{
        'template': template.name,
        'item': 'a',
        'initialSize': context.initialSize,
      },
      () {
        // The official test keeps the returned binding; the fake records it.
        template.bind(itemA, context);
      },
    );
    if (bindError != null) {
      failures.add('first bind unexpectedly threw: $bindError');
    }
    final _TestBinding bindingA = bindings[0];

    _TestBinding? bindingB;
    final dynamic autorunHandle = target.autorun((dynamic reader) {
      if (template.currentBinding.read(reader) == null && bindingB == null) {
        bindingB = template.bind(_TestItem('b', 100), context);
      }
    });

    _event(
      'bindingDispose',
      <String, Object?>{'binding': bindingA.name, 'item': bindingA.item.id},
      () => bindingA.dispose(),
    );
    final dynamic currentItem =
        (template.currentBinding.get() as dynamic)?.item.id;
    bindingA.dispose();
    final _TestBinding second = bindingB!;
    _event(
      'bindingDispose',
      <String, Object?>{'binding': second.name, 'item': second.item.id},
      () => second.dispose(),
    );

    _assertValue(<String, Object?>{
      'currentItem': currentItem,
      'firstDisposed': bindingA.didDispose,
      'secondDisposed': second.didDispose,
      'currentBinding':
          template.currentBinding.get() ?? _undefined,
    });
    (autorunHandle as dynamic).dispose();
  }

  void _caseManagerDisposal() {
    target.resetReplayState();
    final List<_TestItem> items = _fixtureItems();
    final List<_TestTemplate> created = <_TestTemplate>[];
    final ICompressedVirtualizedScrollViewContext context =
        _createContext();
    late final target.VirtualizedItemManager<_TestItem, _TestBinding,
        _TestTemplate> manager;

    _event('construct', _constructArgs(items, context), () {
      manager = target.VirtualizedItemManager<_TestItem, _TestBinding,
          _TestTemplate>(
        _ConstItemsObservable(items),
        context,
        _TestDelegate(
          this,
          templateIdOf: (_TestItem _) => 'test',
          createTemplateFor: (String templateId) {
            final _TestTemplate template = _TestTemplate(this);
            template.key = templateId;
            created.add(template);
            return template;
          },
        ),
      );
      managedItems.addAll((manager.virtualizedItems.get() as List<dynamic>));
    });

    final dynamic itemA = managedItems[0];
    final dynamic itemB = managedItems[1];
    final OffsetRange range = OffsetRange(0, 100);
    _event('render', _renderArgs('a', range), () {
      itemA.render(range, 0, 800, range);
    });
    _event('render', _renderArgs('b', range), () {
      itemB.render(range, 0, 800, range);
    });
    final List<_TestBinding> captured = <_TestBinding>[
      itemA.binding.get() as _TestBinding,
      itemB.binding.get() as _TestBinding,
    ];
    _event('hide', <String, Object?>{'item': 'a'}, () => itemA.hide());
    _event('managerDispose', const <String, Object?>{}, () => manager.dispose());
    _event('managerDispose', const <String, Object?>{}, () => manager.dispose());

    _assertValue(<String, Object?>{
      'bindingsDisposed':
          captured.map((_TestBinding b) => b.didDispose).toList(),
      'templates': created
          .map((_TestTemplate t) => <String, Object?>{
                'disposed': t.isDisposed,
                'currentBinding': t.currentBinding.get() ?? _undefined,
              })
          .toList(),
    });
  }

  void _caseFailedBinding() {
    target.resetReplayState();
    final List<_TestItem> items = _fixtureItems();
    final List<String> bindingAttempts = <String>[];
    final List<String> errors = <String>[];
    final ICompressedVirtualizedScrollViewContext context =
        _createContext();
    final target.ErrorHook previousErrorHook = target.errorHook;
    target.errorHook = (String kind, Object? error) {
      if (kind == 'unexpected') errors.add(_errorMessage(error));
    };
    try {
      late final target.VirtualizedItemManager<_TestItem, _TestBinding,
          _TestTemplate> manager;
      _event('construct', _constructArgs(items, context), () {
        manager = target.VirtualizedItemManager<_TestItem, _TestBinding,
            _TestTemplate>(
          _ConstItemsObservable(items),
          context,
          _TestDelegate(
            this,
            templateIdOf: (_TestItem _) => 'test',
            createTemplateFor: (String templateId) {
              final _TestTemplate template =
                  _TestTemplate(this, bindingAttempts, 'a');
              template.key = templateId;
              return template;
            },
          ),
        );
        managedItems.addAll((manager.virtualizedItems.get() as List<dynamic>));
      });

      final dynamic virtualA = managedItems[0];
      final dynamic virtualB = managedItems[1];
      final OffsetRange range = OffsetRange(0, 100);
      _event('render', _renderArgs('a', range), () {
        virtualA.render(range, 0, 800, range);
      });
      _event('render', _renderArgs('a', range), () {
        virtualA.render(range, 0, 800, range);
      });
      _event('render', _renderArgs('b', range), () {
        virtualB.render(range, 0, 800, range);
      });

      _assertValue(<String, Object?>{
        'bindingAttempts': bindingAttempts,
        'errors': errors,
        'virtualABinding': virtualA.binding.get() ?? _undefined,
        'virtualASize': virtualA.size.get(),
        'virtualBBindingItem':
            (virtualB.binding.get() as dynamic)?.item.id,
      });
    } finally {
      target.errorHook = previousErrorHook;
    }
  }

  // -------------------------------------------------------------------------
  // Event / assertion plumbing
  // -------------------------------------------------------------------------
  Object? _event(String kind, Object? args, void Function() body) {
    final int index = opCursor;
    final Map<String, dynamic> entry = ops[index] as Map<String, dynamic>;
    final String recordedKind = entry['kind'] as String;
    if (recordedKind != kind) {
      failures.add('op $index: recorded kind "$recordedKind", replay "$kind"');
    }
    _checkRecorded(entry['args'], _normalize(args), 'op $index ($kind) args');
    Object? error;
    try {
      body();
    } catch (e) {
      error = e;
    }
    final Map<String, dynamic> outcome =
        entry['outcome'] as Map<String, dynamic>;
    if (outcome['kind'] == 'threw') {
      if (error == null) {
        failures.add('op $index ($kind): expected a throw, body returned');
      } else {
        _checkRecorded(
            outcome['error'], _errorNorm(error), 'op $index ($kind) error');
      }
    } else if (error != null) {
      failures.add('op $index ($kind): unexpected throw '
          '${_jsonEncode(_errorNorm(error))}');
    }
    _checkRecorded(
        entry['snapshot'], _normalize(_snapshot()), 'op $index ($kind) snapshot');
    opCursor++;
    return error;
  }

  void _assertValue(Object? observed) {
    final int index = assertCursor;
    final Map<String, dynamic> entry = assertions[index] as Map<String, dynamic>;
    if (entry['type'] != 'deepStrictEqual') {
      failures.add('assertion $index: recorded type "${entry['type']}", '
          'expected deepStrictEqual');
    }
    _checkRecorded(entry['actual'], _normalize(observed), 'assertion $index');
    assertCursor++;
  }

  void _assertThrows(Object? error) {
    final int index = assertCursor;
    final Map<String, dynamic> entry = assertions[index] as Map<String, dynamic>;
    if (entry['type'] != 'throws') {
      failures.add(
          'assertion $index: recorded type "${entry['type']}", expected throws');
    }
    final Object observed = error == null
        ? <String, Object?>{'kind': 'didNotThrow'}
        : <String, Object?>{
            'kind': 'threw',
            'error': _errorNorm(error),
          };
    _checkRecorded(entry['actual'], _normalize(observed), 'assertion $index');
    assertCursor++;
  }

  void _checkRecorded(Object? recorded, Object? observed, String what) {
    if (!_jsonEquals(_normalize(recorded), observed)) {
      failures.add('$what mismatch\n'
          '  observed: ${_jsonEncode(observed)}\n'
          '  recorded: ${_jsonEncode(_normalize(recorded))}');
    }
  }

  // -------------------------------------------------------------------------
  // Snapshot (mirrors tool/ts2dart/_batch859_truth.cjs `snapshotState`).
  // -------------------------------------------------------------------------
  Map<String, Object?> _snapshot() {
    final List<Object?> items = <Object?>[];
    for (final dynamic managed in managedItems) {
      final dynamic binding = managed.binding.get();
      String? templateLabel;
      if (binding != null) {
        for (final _TestTemplate candidate in templates) {
          if (identical(candidate.currentBinding.get(), binding)) {
            templateLabel = candidate.name;
            break;
          }
        }
      }
      final dynamic maxScroll = managed.maxScroll.get();
      items.add(<String, Object?>{
        'id': (managed.item as _TestItem).id,
        'template': templateLabel,
        'binding': (binding as dynamic)?.name,
        'size': managed.size.get(),
        'maxScroll': maxScroll is Map ? maxScroll['maxScroll'] : maxScroll,
      });
    }
    final Map<String, List<_TestTemplate>> groups =
        <String, List<_TestTemplate>>{};
    for (final _TestTemplate template in templates) {
      final String? key = template.key;
      if (key == null || template.isDisposed) {
        continue;
      }
      groups.putIfAbsent(key, () => <_TestTemplate>[]).add(template);
    }
    final List<Object?> pools = groups.entries.map((entry) {
      final List<String> used = entry.value
          .where((_TestTemplate t) => t.currentBinding.get() != null)
          .map((_TestTemplate t) => t.name)
          .toList();
      final List<String> unused = entry.value
          .where((_TestTemplate t) => t.currentBinding.get() == null)
          .map((_TestTemplate t) => t.name)
          .toList();
      return <String, Object?>{
        'key': entry.key,
        'unused': unused.length,
        'used': used.length,
        'unusedTemplates': unused,
        'usedTemplates': used,
      };
    }).toList();
    final List<Object?> templateTable = templates
        .map((_TestTemplate t) => <String, Object?>{
              'label': t.name,
              'currentBinding': (t.currentBinding.get() as dynamic)?.name,
              'disposed': t.isDisposed,
            })
        .toList();
    final List<Object?> bindingTable = bindings
        .map((_TestBinding b) => <String, Object?>{
              'label': b.name,
              'item': b.item.id,
              'disposed': b.didDispose,
            })
        .toList();
    return <String, Object?>{
      'items': items,
      'pools': pools,
      'templates': templateTable,
      'bindings': bindingTable,
    };
  }

  // -------------------------------------------------------------------------
  // Fixture helpers
  // -------------------------------------------------------------------------
  List<_TestItem> _fixtureItems() {
    final Map<String, dynamic> fixture = c['fixture'] as Map<String, dynamic>;
    final List<dynamic> raw = fixture['items'] as List<dynamic>;
    return raw.map((dynamic value) {
      final Map<String, dynamic> item = value as Map<String, dynamic>;
      return _TestItem(
        item['id'] as String,
        (item['size'] as num).toInt(),
        (item['templateId'] as String?) ?? 'test',
      );
    }).toList();
  }

  Map<String, Object?> _constructArgs(
    List<_TestItem> items,
    ICompressedVirtualizedScrollViewContext context,
  ) =>
      <String, Object?>{
        'items': items
            .map((_TestItem item) => <String, Object?>{
                  'id': item.id,
                  'size': item.size.get(),
                  'templateId': item.templateId,
                })
            .toList(),
        'context': <String, Object?>{
          'hasContentDomNode': (context.contentDomNode as dynamic) != null,
          'hasOverflowWidgetsDomNode': (context.overflowWidgetsDomNode as dynamic) != null,
          'scrollLeft': context.scrollLeft.get(),
        },
      };

  Map<String, Object?> _renderArgs(String itemId, OffsetRange range) =>
      <String, Object?>{
        'item': itemId,
        'renderedRange': <int>[range.start, range.endExclusive],
        'scrollOffset': 0,
        'width': 800,
        'renderedViewport': <int>[range.start, range.endExclusive],
      };

  ICompressedVirtualizedScrollViewContext _createContext() =>
      ICompressedVirtualizedScrollViewContext(
        contentDomNode: Object(),
        overflowWidgetsDomNode: Object(),
        scrollLeft: CsvObs<num>('scrollLeft', 0),
      );
}

// ===========================================================================
// Official test doubles (TestItem / TestBinding / TestTemplate / delegate).
// ===========================================================================
class _TestItem {
  _TestItem(this.id, int size, [this.templateId = 'test'])
      : size = _RealObservable<int>(
          obs.observableValue<int, Object?>('$id.size', size));

  final String id;
  final target.IObservableLike size;
  final String templateId;
}

class _TestBinding extends target.VirtualizedItemBinding<_TestItem> {
  _TestBinding(this.h, _TestItem item, this._template)
      : size = item.size,
        maxScroll = _ConstObservable<Map<String, int>>(
            const <String, int>{'maxScroll': 0}),
        shouldKeepAlive = _ConstObservable<bool>(false),
        super(item) {
    name = 'binding${h.bindingCounter++}';
  }

  final _CaseReplay h;
  final _TestTemplate _template;

  @override
  final target.IObservableLike size;
  @override
  final target.IObservableLike maxScroll;
  @override
  final target.IObservableLike shouldKeepAlive;

  bool didDispose = false;

  @override
  void render(dynamic renderedRange, num scrollOffset, num width,
      dynamic renderedViewport) {}

  @override
  void hide() {}

  @override
  void dispose() {
    if (didDispose) {
      return;
    }
    didDispose = true;
    _template.unbind(this);
    super.dispose();
  }
}

class _TestTemplate
    extends target.VirtualizedItemTemplate<_TestItem, _TestBinding> {
  _TestTemplate(this.h, [this._bindingAttempts, this._itemToFail]) : super() {
    name = 'template${h.templateCounter++}';
    h.templates.add(this);
  }

  final _CaseReplay h;
  final List<String>? _bindingAttempts;
  final String? _itemToFail;
  String? key;

  bool get isDisposed => store.isDisposed;

  @override
  _TestBinding createBinding(
      _TestItem item, target.IVirtualizedItemBindingContext context) {
    _bindingAttempts?.add(item.id);
    if (_itemToFail != null && item.id == _itemToFail) {
      throw _TestError('Failed to bind ${item.id}');
    }
    final _TestBinding binding = _TestBinding(h, item, this);
    h.bindings.add(binding);
    return binding;
  }

  void unbind(_TestBinding binding) {
    if (!identical(currentBinding.get(), binding)) {
      throw _TestError('Binding does not own this template');
    }
  }
}

class _TestDelegate
    extends target.IVirtualizedItemDelegate<_TestItem, _TestBinding,
        _TestTemplate> {
  _TestDelegate(
    this.h, {
    required this.templateIdOf,
    required this.createTemplateFor,
  });

  final _CaseReplay h;
  final String Function(_TestItem item) templateIdOf;
  final _TestTemplate Function(String templateId) createTemplateFor;

  @override
  Object? getId(_TestItem item) => item.id;

  @override
  String getTemplateId(_TestItem item) => templateIdOf(item);

  @override
  target.IObservableLike getUnboundSize(_TestItem item) => item.size;

  @override
  _TestTemplate createTemplate(String templateId, dynamic context) =>
      createTemplateFor(templateId);
}

class _SimpleContext implements target.IVirtualizedItemBindingContext {
  _SimpleContext(this.initialSize);

  @override
  final num initialSize;

  @override
  void runWithScrollAnchor(
    num Function() getItemOffset,
    void Function(dynamic tx) update,
  ) {}
}

class _TestError implements Exception {
  _TestError(this.message);
  final String message;
  @override
  String toString() => message;
}

// ===========================================================================
// Fixture observables: real base/common/observable.dart, adapted to the port's
// IObservableLike surface.
// ===========================================================================
class _RealObservable<T> implements target.IObservableLike {
  _RealObservable(this.impl);

  final obs.IObservable<T> impl;
  dynamic _subscription;

  @override
  dynamic get() => impl.get();

  @override
  dynamic read(dynamic reader) => impl.get();

  void listen(void Function() fn) {
    bool first = true;
    final dynamic previous = _subscription;
    if (previous != null) {
      previous.dispose();
    }
    _subscription = obs.autorun((obs.IReaderWithStore reader) {
      impl.read(reader);
      if (first) {
        first = false;
        return;
      }
      fn();
    });
  }
}

class _RealItemsObservable implements target.IObservableLike {
  _RealItemsObservable(List<_TestItem> items)
      : impl = obs.observableValue<List<dynamic>, Object?>(
            'items', <dynamic>[...items]);

  final obs.ISettableObservable<List<dynamic>, Object?> impl;
  dynamic _subscription;

  @override
  dynamic get() => impl.get();

  @override
  dynamic read(dynamic reader) => impl.get();

  void listen(void Function() fn) {
    bool first = true;
    final dynamic previous = _subscription;
    if (previous != null) {
      previous.dispose();
    }
    _subscription = obs.autorun((obs.IReaderWithStore reader) {
      impl.read(reader);
      if (first) {
        first = false;
        return;
      }
      fn();
    });
  }

  void set(List<dynamic> value) => impl.set(value, null, null);
}

class _ConstItemsObservable implements target.IObservableLike {
  _ConstItemsObservable(this.items);

  final List<_TestItem> items;

  @override
  dynamic get() => items;

  @override
  dynamic read(dynamic reader) => items;

  void listen(void Function() fn) {}
}

class _ConstObservable<T> implements target.IObservableLike {
  _ConstObservable(T value) : impl = obs.constObservable<T>(value);

  final obs.IObservable<T> impl;

  @override
  dynamic get() => impl.get();

  @override
  dynamic read(dynamic reader) => impl.get();
}

// ===========================================================================
// Value normalization (mirrors tool/ts2dart/_batch859_truth.cjs `norm`).
// ===========================================================================
class _Undefined {
  const _Undefined();
}

const Object _undefined = _Undefined();

Object? _normalize(Object? value) {
  if (identical(value, _undefined)) {
    return <String, Object?>{r'$undefined': true};
  }
  if (value == null) {
    return null;
  }
  if (value is num || value is String || value is bool) {
    return value;
  }
  if (value is List) {
    return value.map<Object?>(_normalize).toList();
  }
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<dynamic, dynamic> entry in value.entries)
        entry.key.toString(): _normalize(entry.value),
    };
  }
  return value;
}

Object? _errorNorm(Object error) {
  if (error is target.BugIndicatingError) {
    return <String, Object?>{
      r'$error': <String, Object?>{'name': 'Error', 'message': error.message},
    };
  }
  if (error is _TestError) {
    return <String, Object?>{
      r'$error': <String, Object?>{'name': 'Error', 'message': error.message},
    };
  }
  return <String, Object?>{
    r'$error': <String, Object?>{'name': 'Error', 'message': error.toString()},
  };
}

String _errorMessage(Object? error) {
  if (error is _TestError) {
    return error.message;
  }
  if (error is target.BugIndicatingError) {
    return error.message;
  }
  return error.toString();
}

Object? _safe(Object? value) {
  try {
    return value;
  } catch (_) {
    return null;
  }
}

bool _jsonEquals(Object? a, Object? b) {
  a = _normalize(a);
  b = _normalize(b);
  if (a is List && b is List) {
    if (a.length != b.length) {
      return false;
    }
    for (int i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) {
        return false;
      }
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) {
      return false;
    }
    for (final Object? key in a.keys) {
      if (!b.containsKey(key)) {
        return false;
      }
      if (!_jsonEquals(a[key], b[key])) {
        return false;
      }
    }
    return true;
  }
  return a == b;
}

String _jsonEncode(Object? value) {
  try {
    return jsonEncode(_normalize(value),
        toEncodable: (Object? object) => object.toString());
  } catch (_) {
    return value.toString();
  }
}
