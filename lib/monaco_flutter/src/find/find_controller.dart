import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../controller/monaco_editor_controller.dart';
import 'search_match.dart';
import 'search_model.dart';

/// Drives a find session: query/options → matches → current match, and mirrors
/// highlights + selection into the editor controller.
class FindController extends ChangeNotifier {
  FindController({required this.controller});

  final MonacoEditorController controller;

  String _query = '';
  bool _matchCase = false;
  bool _wholeWord = false;
  bool _regex = false;
  List<SearchMatch> _matches = const <SearchMatch>[];
  int _current = -1;

  String get query => _query;
  bool get matchCase => _matchCase;
  bool get wholeWord => _wholeWord;
  bool get regex => _regex;
  List<SearchMatch> get matches => _matches;
  int get currentIndex => _current;
  int get matchCount => _matches.length;

  String get statusLabel {
    if (_query.isEmpty) return '';
    if (_matches.isEmpty) return 'No results';
    return '${_current + 1}/${_matches.length}';
  }

  void setQuery(String query) {
    if (query == _query) return;
    _query = query;
    _recompute();
  }

  void setMatchCase(bool value) {
    if (value == _matchCase) return;
    _matchCase = value;
    _recompute();
  }

  void setWholeWord(bool value) {
    if (value == _wholeWord) return;
    _wholeWord = value;
    _recompute();
  }

  void setRegex(bool value) {
    if (value == _regex) return;
    _regex = value;
    _recompute();
  }

  void _recompute() {
    _matches = SearchModel.find(
      controller,
      query: _query,
      matchCase: _matchCase,
      wholeWord: _wholeWord,
      regex: _regex,
    );
    if (_matches.isEmpty) {
      _current = -1;
    } else {
      _current = _current < 0 ? 0 : _current.clamp(0, _matches.length - 1);
    }
    _pushHighlights();
    notifyListeners();
  }

  void next() {
    if (_matches.isEmpty) return;
    _current = (_current + 1) % _matches.length;
    _pushHighlights();
    _selectCurrent();
    notifyListeners();
  }

  void previous() {
    if (_matches.isEmpty) return;
    _current = (_current - 1 + _matches.length) % _matches.length;
    _pushHighlights();
    _selectCurrent();
    notifyListeners();
  }

  void _pushHighlights() {
    controller.setSearchHighlights(_matches, current: _current);
  }

  void _selectCurrent() {
    if (_current < 0 || _current >= _matches.length) return;
    final SearchMatch m = _matches[_current];
    controller.setSelection(MonacoSelection(
      MonacoPosition(m.startLine, m.startColumn),
      MonacoPosition(m.endLine, m.endColumn),
    ));
  }

  void clear() {
    _query = '';
    _matches = const <SearchMatch>[];
    _current = -1;
    controller.clearSearchHighlights();
    notifyListeners();
  }

  @override
  void dispose() {
    controller.clearSearchHighlights();
    super.dispose();
  }
}
