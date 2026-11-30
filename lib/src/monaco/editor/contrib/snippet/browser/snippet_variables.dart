// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/snippet/browser/snippetVariables.ts (393 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations: erased interfaces (ITextModel, ILabelService,
// ILanguageConfigurationService, IWorkspaceContextService,
// OvertypingCapturer) become file-local narrow carriers so the resolvers can
// be replayed headlessly. `nls.localize` default (English) strings are inlined.
// ---------------------------------------------------------------------------

import 'dart:math' as math;

import '../../../../base/common/labels.dart' show normalizeDriveLetter;
import '../../../../base/common/path.dart' as path;
import '../../../../base/common/resources.dart' show dirname;
import '../../../../base/common/strings.dart'
    show
        commonPrefixLength,
        getLeadingWhitespace,
        isFalsyOrWhitespace,
        splitLines;
import '../../../../base/common/uuid.dart' show generateUuid;
import '../../../../base/common/uri.dart' show URI;
import '../../../common/languages/language_configuration_registry.dart'
    show ICommentsConfiguration;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/core/range.dart' show IRange;
import './snippet_parser.dart' show Text, Variable, VariableResolver;
import '../../../../platform/workspace/common/workspace.dart'
    show
        WORKSPACE_EXTENSION,
        isEmptyWorkspaceIdentifier,
        isSingleFolderWorkspaceIdentifier,
        toWorkspaceIdentifier;

// ---------------------------------------------------------------------------
// Erased-interface carriers (interfaces do not exist in the translated tree).
// ---------------------------------------------------------------------------

/// 1:1: subset of `ITextModel` read by the resolvers.
abstract class ITextModel {
  String? getValueInRange(IRange range);
  String getLineContent(int lineNumber);
  ({String word})? getWordAtPosition(int lineNumber, int column);
  String getLanguageIdAtPosition(int lineNumber, int column);
  URI get uri;
}

/// 1:1: subset of `ILabelService`.
abstract class ILabelService {
  String getUriLabel(URI resource, [Map<String, Object?>? options]);
}

/// 1:1: subset of `ILanguageConfigurationService`.
abstract class ILanguageConfigurationService {
  Object getLanguageConfiguration(String languageId);
}

/// 1:1: `getLastOvertypedInfo` result carrier.
typedef OvertypedInfo = ({String value, bool multiline});

/// 1:1: subset of `OvertypingCapturer`.
abstract class OvertypingCapturer {
  OvertypedInfo? getLastOvertypedInfo(int idx);
}

/// 1:1: `export const KnownSnippetVariableNames`.
const Map<String, bool> KnownSnippetVariableNames = <String, bool>{
  'CURRENT_YEAR': true,
  'CURRENT_YEAR_SHORT': true,
  'CURRENT_MONTH': true,
  'CURRENT_DATE': true,
  'CURRENT_HOUR': true,
  'CURRENT_MINUTE': true,
  'CURRENT_SECOND': true,
  'CURRENT_MILLISECOND': true,
  'CURRENT_DAY_NAME': true,
  'CURRENT_DAY_NAME_SHORT': true,
  'CURRENT_MONTH_NAME': true,
  'CURRENT_MONTH_NAME_SHORT': true,
  'CURRENT_SECONDS_UNIX': true,
  'CURRENT_MILLISECONDS_UNIX': true,
  'CURRENT_TIMEZONE_OFFSET': true,
  'CURRENT_TIMEZONE_NAME': true,
  'SELECTION': true,
  'CLIPBOARD': true,
  'TM_SELECTED_TEXT': true,
  'TM_CURRENT_LINE': true,
  'TM_CURRENT_WORD': true,
  'TM_LINE_INDEX': true,
  'TM_LINE_NUMBER': true,
  'TM_FILENAME': true,
  'TM_FILENAME_BASE': true,
  'TM_DIRECTORY': true,
  'TM_DIRECTORY_BASE': true,
  'TM_FILEPATH': true,
  'CURSOR_INDEX': true,
  'CURSOR_NUMBER': true,
  'RELATIVE_FILEPATH': true,
  'BLOCK_COMMENT_START': true,
  'BLOCK_COMMENT_END': true,
  'LINE_COMMENT': true,
  'WORKSPACE_NAME': true,
  'WORKSPACE_FOLDER': true,
  'RANDOM': true,
  'RANDOM_HEX': true,
  'UUID': true,
};

/// 1:1: `export class CompositeSnippetVariableResolver`.
class CompositeSnippetVariableResolver implements VariableResolver {
  final List<VariableResolver> _delegates;

  CompositeSnippetVariableResolver(this._delegates);

  @override
  String? resolve(Variable variable) {
    for (final VariableResolver delegate in _delegates) {
      final String? value = delegate.resolve(variable);
      if (value != null) {
        return value;
      }
    }
    return null;
  }
}

/// 1:1: `export class SelectionBasedVariableResolver`.
class SelectionBasedVariableResolver implements VariableResolver {
  final ITextModel _model;
  final Selection _selection;
  final int _selectionIdx;
  final OvertypingCapturer? _overtypingCapturer;

  SelectionBasedVariableResolver(
    this._model,
    this._selection,
    this._selectionIdx,
    this._overtypingCapturer,
  );

  @override
  String? resolve(Variable variable) {
    final String name = variable.name;

    if (name == 'SELECTION' || name == 'TM_SELECTED_TEXT') {
      String? value = _model.getValueInRange(_selection);
      if (value != null && value.isEmpty) {
        value = null;
      }
      bool isMultiline =
          _selection.startLineNumber != _selection.endLineNumber;

      if (value == null && _overtypingCapturer != null) {
        final info = _overtypingCapturer.getLastOvertypedInfo(_selectionIdx);
        if (info != null) {
          value = info.value;
          isMultiline = info.multiline;
        }
      }

      if (value != null && isMultiline && variable.snippet != null) {
        final String line = _model.getLineContent(_selection.startLineNumber);
        String lineLeadingWhitespace =
            getLeadingWhitespace(line, 0, _selection.startColumn - 1);

        String varLeadingWhitespace = lineLeadingWhitespace;
        variable.snippet!.walkMine((Object marker) {
          if (identical(marker, variable)) {
            return false;
          }
          if (marker is Text) {
            final List<String> parts = splitLines(marker.value);
            varLeadingWhitespace = getLeadingWhitespace(parts.last);
          }
          return true;
        });
        final int whitespaceCommonLength =
            commonPrefixLength(varLeadingWhitespace, lineLeadingWhitespace);

        value = value.replaceAllMapped(RegExp(r'(\r\n|\r|\n)(.*)'), (Match m) {
          final String newline = m.group(1)!;
          final String rest = m.group(2)!;
          return '$newline${varLeadingWhitespace.substring(whitespaceCommonLength)}$rest';
        });
      }
      return value;

    } else if (name == 'TM_CURRENT_LINE') {
      return _model.getLineContent(_selection.positionLineNumber);

    } else if (name == 'TM_CURRENT_WORD') {
      final info = _model.getWordAtPosition(_selection.positionLineNumber,
          _selection.positionColumn);
      return (info != null && info.word.isNotEmpty) ? info.word : null;

    } else if (name == 'TM_LINE_INDEX') {
      return (_selection.positionLineNumber - 1).toString();

    } else if (name == 'TM_LINE_NUMBER') {
      return (_selection.positionLineNumber).toString();

    } else if (name == 'CURSOR_INDEX') {
      return (_selectionIdx).toString();

    } else if (name == 'CURSOR_NUMBER') {
      return (_selectionIdx + 1).toString();
    }
    return null;
  }
}

/// 1:1: `export class ModelBasedVariableResolver`.
class ModelBasedVariableResolver implements VariableResolver {
  final ILabelService _labelService;
  final ITextModel _model;

  ModelBasedVariableResolver(this._labelService, this._model);

  @override
  String? resolve(Variable variable) {
    final String name = variable.name;
    final String fsPath = _model.uri.fsPath;

    if (name == 'TM_FILENAME') {
      return path.basename(fsPath);

    } else if (name == 'TM_FILENAME_BASE') {
      final String name = path.basename(fsPath);
      final int idx = name.lastIndexOf('.');
      if (idx <= 0) {
        return name;
      } else {
        return name.substring(0, idx);
      }

    } else if (name == 'TM_DIRECTORY') {
      if (path.dirname(fsPath) == '.') {
        return '';
      }
      return _labelService.getUriLabel(dirname(_model.uri));

    } else if (name == 'TM_DIRECTORY_BASE') {
      if (path.dirname(fsPath) == '.') {
        return '';
      }
      return path.basename(path.dirname(fsPath));

    } else if (name == 'TM_FILEPATH') {
      return _labelService.getUriLabel(_model.uri);
    } else if (name == 'RELATIVE_FILEPATH') {
      return _labelService.getUriLabel(_model.uri, <String, Object?>{
        'relative': true,
        'noPrefix': true,
      });
    }

    return null;
  }
}

/// 1:1: `export interface IReadClipboardText`.
typedef IReadClipboardText = String? Function();

/// 1:1: `export class ClipboardBasedVariableResolver`.
class ClipboardBasedVariableResolver implements VariableResolver {
  final IReadClipboardText _readClipboardText;
  final int _selectionIdx;
  final int _selectionCount;
  final bool _spread;

  ClipboardBasedVariableResolver(
    this._readClipboardText,
    this._selectionIdx,
    this._selectionCount,
    this._spread,
  );

  @override
  String? resolve(Variable variable) {
    if (variable.name != 'CLIPBOARD') {
      return null;
    }

    final String? clipboardText = _readClipboardText();
    if (clipboardText == null || clipboardText.isEmpty) {
      return null;
    }

    if (_spread) {
      final List<String> lines = clipboardText
          .split(RegExp(r'\r\n|\n|\r'))
          .where((String s) => !isFalsyOrWhitespace(s))
          .toList();
      if (lines.length == _selectionCount) {
        return lines[_selectionIdx];
      }
    }
    return clipboardText;
  }
}

/// 1:1: `export class CommentBasedVariableResolver`.
class CommentBasedVariableResolver implements VariableResolver {
  final ITextModel _model;
  final Selection _selection;
  final ILanguageConfigurationService _languageConfigurationService;

  CommentBasedVariableResolver(
    this._model,
    this._selection,
    this._languageConfigurationService,
  );

  @override
  String? resolve(Variable variable) {
    final String name = variable.name;
    final String langId = _model.getLanguageIdAtPosition(
        _selection.selectionStartLineNumber, _selection.selectionStartColumn);
    final config = (_languageConfigurationService
        .getLanguageConfiguration(langId) as dynamic).comments as ICommentsConfiguration?;
    if (config == null) {
      return null;
    }
    if (name == 'LINE_COMMENT') {
      final String? token = config.lineCommentToken;
      return (token != null && token.isNotEmpty) ? token : null;
    } else if (name == 'BLOCK_COMMENT_START') {
      final String? token = config.blockCommentStartToken;
      return (token != null && token.isNotEmpty) ? token : null;
    } else if (name == 'BLOCK_COMMENT_END') {
      final String? token = config.blockCommentEndToken;
      return (token != null && token.isNotEmpty) ? token : null;
    }
    return null;
  }
}

/// 1:1: `export class TimeBasedVariableResolver`.
class TimeBasedVariableResolver implements VariableResolver {
  static const List<String> dayNames = <String>[
    'Sunday',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];
  static const List<String> dayNamesShort = <String>[
    'Sun',
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
  ];
  static const List<String> monthNames = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  static const List<String> monthNamesShort = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  late final DateTime _date;
  String? _timezoneName;

  TimeBasedVariableResolver({DateTime? date})
      : _date = date ?? DateTime.now();

  @override
  String? resolve(Variable variable) {
    final String name = variable.name;

    switch (name) {
      case 'CURRENT_YEAR':
        return _date.year.toString();
      case 'CURRENT_YEAR_SHORT':
        return _date.year.toString().substring(_date.year.toString().length - 2);
      case 'CURRENT_MONTH':
        return _date.month.toString().padLeft(2, '0');
      case 'CURRENT_DATE':
        return _date.day.toString().padLeft(2, '0');
      case 'CURRENT_HOUR':
        return _date.hour.toString().padLeft(2, '0');
      case 'CURRENT_MINUTE':
        return _date.minute.toString().padLeft(2, '0');
      case 'CURRENT_SECOND':
        return _date.second.toString().padLeft(2, '0');
      case 'CURRENT_MILLISECOND':
        return _date.millisecond.toString().padLeft(3, '0');
      case 'CURRENT_DAY_NAME':
        return dayNames[_date.weekday % 7];
      case 'CURRENT_DAY_NAME_SHORT':
        return dayNamesShort[_date.weekday % 7];
      case 'CURRENT_MONTH_NAME':
        return monthNames[_date.month - 1];
      case 'CURRENT_MONTH_NAME_SHORT':
        return monthNamesShort[_date.month - 1];
      case 'CURRENT_SECONDS_UNIX':
        return '${(_date.millisecondsSinceEpoch / 1000).floor()}';
      case 'CURRENT_MILLISECONDS_UNIX':
        return '${_date.millisecondsSinceEpoch}';
      case 'CURRENT_TIMEZONE_OFFSET':
        final int rawTimeOffset = -_date.timeZoneOffset.inMinutes;
        final String sign = rawTimeOffset > 0 ? '-' : '+';
        final int hours = (rawTimeOffset.abs() / 60).truncate();
        final String hoursString = hours < 10 ? '0$hours' : '$hours';
        final int minutes = rawTimeOffset.abs() - hours * 60;
        final String minutesString = minutes < 10 ? '0$minutes' : '$minutes';
        return '$sign$hoursString:$minutesString';
      case 'CURRENT_TIMEZONE_NAME':
        return _timezoneName ??= _date.timeZoneName;
    }

    return null;
  }
}

/// 1:1: `export class WorkspaceBasedVariableResolver`.
class WorkspaceBasedVariableResolver implements VariableResolver {
  final Object? _workspaceService;

  WorkspaceBasedVariableResolver(this._workspaceService);

  @override
  String? resolve(Variable variable) {
    if (_workspaceService == null) {
      return null;
    }

    final Map<String, Object?> workspaceIdentifier = toWorkspaceIdentifier(_workspaceService);
    if (isEmptyWorkspaceIdentifier(workspaceIdentifier)) {
      return null;
    }

    if (variable.name == 'WORKSPACE_NAME') {
      return _resolveWorkspaceName(workspaceIdentifier);
    } else if (variable.name == 'WORKSPACE_FOLDER') {
      return _resoveWorkspacePath(workspaceIdentifier);
    }

    return null;
  }

  String? _resolveWorkspaceName(Map<String, Object?> workspaceIdentifier) {
    if (isSingleFolderWorkspaceIdentifier(workspaceIdentifier)) {
      final dynamic uri = workspaceIdentifier['uri'];
      return path.basename(uri.path as String);
    }

    final dynamic configPath = workspaceIdentifier['configPath'];
    String filename = path.basename(configPath.path as String);
    if (filename.endsWith(WORKSPACE_EXTENSION)) {
      filename = filename.substring(
          0, filename.length - WORKSPACE_EXTENSION.length - 1);
    }
    return filename;
  }

  String? _resoveWorkspacePath(Map<String, Object?> workspaceIdentifier) {
    if (isSingleFolderWorkspaceIdentifier(workspaceIdentifier)) {
      final dynamic uri = workspaceIdentifier['uri'];
      return normalizeDriveLetter(uri.fsPath as String);
    }

    final dynamic configPath = workspaceIdentifier['configPath'];
    final String filename = path.basename(configPath.path as String);
    String folderpath = configPath.fsPath as String;
    if (folderpath.endsWith(filename)) {
      folderpath = folderpath.substring(0, folderpath.length - filename.length - 1);
    }
    return (folderpath.isNotEmpty ? normalizeDriveLetter(folderpath) : '/');
  }
}

/// 1:1: `export class RandomBasedVariableResolver`.
class RandomBasedVariableResolver implements VariableResolver {
  final math.Random Function() _random;

  RandomBasedVariableResolver([math.Random Function()? random])
      : _random = random ?? math.Random.new;

  @override
  String? resolve(Variable variable) {
    final String name = variable.name;

    if (name == 'RANDOM') {
      return _random().nextDouble().toString().substring(2).padLeft(6, '0').substring(0, 6);
    } else if (name == 'RANDOM_HEX') {
      final String hex = _random().nextInt(0x1000000).toRadixString(16);
      return hex.padLeft(6, '0').substring(hex.padLeft(6, '0').length - 6);
    } else if (name == 'UUID') {
      return generateUuid();
    }

    return null;
  }
}
