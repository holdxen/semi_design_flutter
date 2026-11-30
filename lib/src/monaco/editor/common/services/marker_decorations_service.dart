// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/services/markerDecorationsService.ts
// (343 lines). Translated 1:1. Do not refactor.
//
// Adaptations: ITextModel / IModelDecoration / IMarkerService / IModelService
// are erased interfaces, so they are called through `dynamic`; the marker
// data shapes are mirrors of the interfaces in markerDecorations.dart.
// ---------------------------------------------------------------------------

import '../../../base/common/collections.dart' show diffSets;
import '../../../base/common/event.dart' show Emitter;
import '../../../base/common/iterator.dart' show IterableX;
import '../../../base/common/lifecycle.dart' show Disposable, toDisposable;
import '../../../base/common/map.dart'
    show BidirectionalMap, ResourceMap;
import '../../../base/common/network.dart' show Schemas;
import '../../../base/common/uri.dart' show URI;
import '../../../platform/markers/common/markers.dart'
    show IMarker, MarkerSeverity, MarkerTag;
import '../../../platform/theme/common/color_registry.dart'
    show minimapError, minimapInfo, minimapWarning;
import '../../../platform/theme/common/theme_service.dart'
    show themeColorFromId;
import '../core/editor_color_registry.dart'
    show overviewRulerError, overviewRulerInfo, overviewRulerWarning;
import '../core/range.dart' show IRange, Range;
import '../model/interval_tree.dart' show ClassName;
import './marker_decorations.dart' show IMarkerLimit;

/// 1:1: `export class MarkerDecorationsService extends Disposable`.
class MarkerDecorationsService extends Disposable {
  final Emitter<dynamic> _onDidChangeMarker = Emitter<dynamic>();
  final Emitter<dynamic> _onDidChangeMarkerLimit = Emitter<dynamic>();

  final ResourceMap<Set<Range>> _suppressedRanges =
      ResourceMap<Set<Range>>();
  final ResourceMap<MarkerDecorations> _markerDecorations =
      ResourceMap<MarkerDecorations>();

  MarkerDecorationsService(dynamic modelService, dynamic markerService) {
    _markerService = markerService;
    (modelService.getModels() as List<dynamic>)
        .forEach((dynamic model) => _onModelAdded(model));
    register(modelService.onModelAdded((dynamic model) => _onModelAdded(model)));
    register(
        modelService.onModelRemoved((dynamic model) => _onModelRemoved(model)));
    register(markerService.onMarkerChanged((dynamic resources) =>
        _handleMarkerChange(resources as List<dynamic>)));
  }

  late final dynamic _markerService;

  @override
  void dispose() {
    super.dispose();
    _markerDecorations.forEach((MarkerDecorations value, URI key,
        ResourceMap<MarkerDecorations> map) {
      value.dispose();
    });
    _markerDecorations.clear();
  }

  /// 1:1: `readonly onDidChangeMarker: Event<ITextModel>`.
  dynamic get onDidChangeMarker => _onDidChangeMarker.event;

  /// 1:1: `readonly onDidChangeMarkerLimit: Event<ITextModel>`.
  dynamic get onDidChangeMarkerLimit => _onDidChangeMarkerLimit.event;

  /// 1:1: `getMarker(uri, decoration)`.
  IMarker? getMarker(URI uri, dynamic decoration) {
    final MarkerDecorations? markerDecorations = _markerDecorations.get(uri);
    final Object? id = decoration.id;
    return markerDecorations != null ? markerDecorations.getMarkerById(id) : null;
  }

  /// 1:1: `getLiveMarkers(uri)`.
  List<(Range, IMarker)> getLiveMarkers(URI uri) {
    final MarkerDecorations? markerDecorations = _markerDecorations.get(uri);
    return markerDecorations != null ? markerDecorations.getMarkers() : <(Range, IMarker)>[];
  }

  /// 1:1: `getMarkerLimits(uri)`.
  IMarkerLimit? getMarkerLimits(URI uri) =>
      _markerDecorations.get(uri)?.markerLimit;

  /// 1:1: `addMarkerSuppression(uri, range)`.
  Object addMarkerSuppression(URI uri, Range range) {
    Set<Range>? suppressedRanges = _suppressedRanges.get(uri);
    if (suppressedRanges == null) {
      suppressedRanges = <Range>{};
      _suppressedRanges.set(uri, suppressedRanges);
    }
    suppressedRanges.add(range);
    _handleMarkerChange(<dynamic>[uri]);

    return toDisposable(() {
      final Set<Range>? suppressedRanges = _suppressedRanges.get(uri);
      if (suppressedRanges != null) {
        suppressedRanges.remove(range);
        if (suppressedRanges.isEmpty) {
          _suppressedRanges.delete(uri);
        }
        _handleMarkerChange(<dynamic>[uri]);
      }
    });
  }

  /// 1:1: `_handleMarkerChange(changedResources)`.
  void _handleMarkerChange(List<dynamic> changedResources) {
    for (final dynamic resource in changedResources) {
      final MarkerDecorations? markerDecorations =
          _markerDecorations.get(resource as URI);
      if (markerDecorations != null) {
        _updateDecorations(markerDecorations);
      }
    }
  }

  /// 1:1: `_onModelAdded(model)`.
  void _onModelAdded(dynamic model) {
    final MarkerDecorations markerDecorations = MarkerDecorations(model);
    _markerDecorations.set(model.uri as URI, markerDecorations);
    _updateDecorations(markerDecorations);
  }

  /// 1:1: `_onModelRemoved(model)`.
  void _onModelRemoved(dynamic model) {
    final URI uri = model.uri as URI;
    final MarkerDecorations? markerDecorations = _markerDecorations.get(uri);
    if (markerDecorations != null) {
      markerDecorations.dispose();
      _markerDecorations.delete(uri);
    }

    // Clean up markers for internal, transient models.
    if (uri.scheme == Schemas.inMemory ||
        uri.scheme == Schemas.internal ||
        uri.scheme == Schemas.vscode) {
      final List<dynamic> markers =
          (_markerService.read(<String, Object?>{'resource': uri})
                  as List<dynamic>?) ??
              <dynamic>[];
      final Set<String> owners = <String>{
        for (final IMarker marker in markers.cast<IMarker>()) marker.owner,
      };
      for (final String owner in owners) {
        _markerService.remove(owner, <dynamic>[uri]);
      }
    }
  }

  /// 1:1: `_updateDecorations(markerDecorations)`.
  void _updateDecorations(MarkerDecorations markerDecorations) {
    List<dynamic> markers = (_markerService.read(<String, Object?>{
          'resource': markerDecorations.model.uri,
          'take': MarkerDecorations.MAX_MARKER_DECORATIONS_LIMIT + 1,
        }) as List<dynamic>)
        .toList();
    final bool isMarkerLimitExceeded =
        markers.length > MarkerDecorations.MAX_MARKER_DECORATIONS_LIMIT;
    if (isMarkerLimitExceeded) {
      markers = markers
          .sublist(0, MarkerDecorations.MAX_MARKER_DECORATIONS_LIMIT)
          .toList();
    }

    // Filter markers from suppressed ranges.
    final Set<Range>? suppressedRanges =
        _suppressedRanges.get(markerDecorations.model.uri as URI);
    if (suppressedRanges != null) {
      markers = markers.where((dynamic marker) {
        return !IterableX.some(
          suppressedRanges,
          (Range candidate, int index) => Range.areIntersectingOrTouching(
              candidate, marker as IRange),
        );
      }).toList();
    }

    if (markerDecorations.update(markers)) {
      _onDidChangeMarker.fire(markerDecorations.model);
    }
    final bool isMarkersSourceTruncated = _markerService
        .isSourceTruncated(markerDecorations.model.uri) as bool;
    if (markerDecorations.updateMarkerLimit(
        isMarkersSourceTruncated, isMarkerLimitExceeded)) {
      _onDidChangeMarkerLimit.fire(markerDecorations.model);
    }
  }
}

/// 1:1: `class MarkerDecorations extends Disposable`.
class MarkerDecorations extends Disposable {
  /// 1:1: `static readonly MAX_MARKER_DECORATIONS_LIMIT`.
  static const int MAX_MARKER_DECORATIONS_LIMIT = 5000;

  final BidirectionalMap<dynamic, String> _map =
      BidirectionalMap<dynamic, String>();

  bool _isMarkerLimitExceeded = false;
  bool _isMarkersSourceTruncated = false;

  MarkerDecorations(this.model) {
    register(toDisposable(() {
      model.deltaDecorations(_map.values().toList(), <Object?>[]);
      _map.clear();
    }));
  }

  final dynamic model;

  /// 1:1: `get markerLimit(): IMarkerLimit`.
  IMarkerLimit get markerLimit => _MarkerLimit(
        isMarkersSourceTruncated: _isMarkersSourceTruncated,
        isMarkersTruncated: _isMarkerLimitExceeded
            ? MarkerDecorations.MAX_MARKER_DECORATIONS_LIMIT
            : null,
      );

  /// 1:1: `update(markers): boolean`.
  bool update(List<dynamic> markers) {
    // We use the fact that marker instances are not recreated when different
    // owners update. So we can compare references to find out what changed.
    final ({List<dynamic> added, List<dynamic> removed}) changes = diffSets(
        Set<dynamic>.from(_map.keys()), Set<dynamic>.from(markers));
    final List<dynamic> added = changes.added;
    final List<dynamic> removed = changes.removed;

    if (added.isEmpty && removed.isEmpty) {
      return false;
    }

    final List<String> oldIds = removed
        .map((dynamic marker) => _map.get(marker) as String)
        .toList();
    final List<Object?> newDecorations = added.map((dynamic marker) {
      return <String, Object?>{
        'range': _createDecorationRange(model, marker as IMarker),
        'options': _createDecorationOption(marker),
      };
    }).toList();

    final List<String> ids = (model.deltaDecorations(oldIds, newDecorations)
            as List<dynamic>)
        .cast<String>()
        .toList();
    for (final dynamic removedMarker in removed) {
      _map.delete(removedMarker);
    }
    for (int index = 0; index < ids.length; index++) {
      _map.set(added[index], ids[index]);
    }
    return true;
  }

  /// 1:1: `updateMarkerLimit(...): boolean`.
  bool updateMarkerLimit(
      bool isMarkersSourceTruncated, bool isMarkerLimitExceeded) {
    if (_isMarkersSourceTruncated == isMarkersSourceTruncated &&
        _isMarkerLimitExceeded == isMarkerLimitExceeded) {
      return false;
    }
    _isMarkersSourceTruncated = isMarkersSourceTruncated;
    _isMarkerLimitExceeded = isMarkerLimitExceeded;
    return true;
  }

  /// 1:1: `getMarker(decoration): IMarker | undefined`.
  IMarker? getMarkerById(Object? id) => _map.getKey(id as String) as IMarker?;

  /// 1:1: `getMarkers(): [Range, IMarker][]`.
  List<(Range, IMarker)> getMarkers() {
    final List<(Range, IMarker)> res = <(Range, IMarker)>[];
    _map.forEach((String id, dynamic marker, BidirectionalMap<dynamic, String> map) {
      final Range? range = model.getDecorationRange(id) as Range?;
      if (range != null) {
        res.add((range, marker as IMarker));
      }
    });
    return res;
  }

  /// 1:1: `_createDecorationRange(model, rawMarker)`.
  Range _createDecorationRange(dynamic model, IMarker rawMarker) {
    final IRange rawRange = (rawMarker as dynamic) as IRange;
    Range ret = Range.lift(rawRange) ?? Range(0, 0, 0, 0);

    if (rawMarker.severity == MarkerSeverity.Hint &&
        !_hasMarkerTag(rawMarker, MarkerTag.Unnecessary) &&
        !_hasMarkerTag(rawMarker, MarkerTag.Deprecated)) {
      // Never render hints on multiple lines; make enough space for 3 dots.
      ret = ret.setEndPosition(ret.startLineNumber, ret.startColumn + 2);
    }

    ret = model.validateRange(ret) as Range;

    if (ret.isEmpty()) {
      final int maxColumn = (model.getLineLastNonWhitespaceColumn(
                    ret.startLineNumber) as int) ==
                0
            ? (model.getLineMaxColumn(ret.startLineNumber) as int)
            : (model.getLineLastNonWhitespaceColumn(ret.startLineNumber) as int);

      if (maxColumn == 1 || ret.endColumn >= maxColumn) {
        // Empty line or behind EOL: keep the range as is, it renders 1ch wide.
        return ret;
      }

      final Object? word = model.getWordAtPosition(ret.getStartPosition());
      if (word != null) {
        ret = Range(ret.startLineNumber, (word as dynamic).startColumn as int,
            ret.endLineNumber, (word as dynamic).endColumn as int);
      }
    } else if ((rawMarker as dynamic).endColumn == double.maxFinite.toInt() &&
        rawMarker.startColumn == 1 &&
        ret.startLineNumber == ret.endLineNumber) {
      final int minColumn =
          model.getLineFirstNonWhitespaceColumn(rawMarker.startLineNumber) as int;
      if (minColumn < ret.endColumn) {
        ret = Range(ret.startLineNumber, minColumn, ret.endLineNumber,
            ret.endColumn);
        (rawMarker as dynamic).startColumn = minColumn;
      }
    }
    return ret;
  }

  /// 1:1: `_createDecorationOption(marker)`.
  Map<String, Object?> _createDecorationOption(IMarker marker) {
    String? className;
    Object? color;
    int zIndex = 0;
    String? inlineClassName;
    Map<String, Object?>? minimap;

    switch (marker.severity) {
      case MarkerSeverity.Hint:
        if (_hasMarkerTag(marker, MarkerTag.Deprecated)) {
          className = null;
        } else if (_hasMarkerTag(marker, MarkerTag.Unnecessary)) {
          className = ClassName.EditorUnnecessaryDecoration;
        } else {
          className = ClassName.EditorHintDecoration;
        }
        zIndex = 0;
        break;
      case MarkerSeverity.Info:
        className = ClassName.EditorInfoDecoration;
        color = themeColorFromId(overviewRulerInfo);
        zIndex = 10;
        minimap = <String, Object?>{
          'color': themeColorFromId(minimapInfo),
          'position': 1,
        };
        break;
      case MarkerSeverity.Warning:
        className = ClassName.EditorWarningDecoration;
        color = themeColorFromId(overviewRulerWarning);
        zIndex = 20;
        minimap = <String, Object?>{
          'color': themeColorFromId(minimapWarning),
          'position': 1,
        };
        break;
      case MarkerSeverity.Error:
      default:
        className = ClassName.EditorErrorDecoration;
        color = themeColorFromId(overviewRulerError);
        zIndex = 30;
        minimap = <String, Object?>{
          'color': themeColorFromId(minimapError),
          'position': 1,
        };
        break;
    }

    if (marker.tags != null) {
      if (marker.tags!.contains(MarkerTag.Unnecessary)) {
        inlineClassName = ClassName.EditorUnnecessaryInlineDecoration;
      }
      if (marker.tags!.contains(MarkerTag.Deprecated)) {
        inlineClassName = ClassName.EditorDeprecatedInlineDecoration;
      }
    }

    return <String, Object?>{
      'description': 'marker-decoration',
      'stickiness': 1,
      'className': className,
      'showIfCollapsed': true,
      'overviewRuler': <String, Object?>{
        'color': color,
        'position': 4,
      },
      'minimap': minimap,
      'zIndex': zIndex,
      'inlineClassName': inlineClassName,
    };
  }

  /// 1:1: `_hasMarkerTag(marker, tag)`.
  bool _hasMarkerTag(IMarker marker, int tag) =>
      marker.tags != null && marker.tags!.contains(tag);
}

/// 1:1: the `IMarkerLimit` object literal.
class _MarkerLimit implements IMarkerLimit {
  const _MarkerLimit({
    required this.isMarkersSourceTruncated,
    required this.isMarkersTruncated,
  });

  @override
  final bool isMarkersSourceTruncated;

  @override
  final num? isMarkersTruncated;
}
