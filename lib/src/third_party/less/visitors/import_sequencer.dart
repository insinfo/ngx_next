// Port of less.js `lib/less/visitors/import-sequencer.js`. Apache License 2.0, see LICENSE.

/// Runs the callbacks of the imports in the order of the imports, whatever the
/// order in which their files are loaded, and the imports whose path has
/// variables after the others.
class ImportSequencer {
  ImportSequencer(this._onSequencerEmpty);

  final void Function() _onSequencerEmpty;
  final List<_ImportItem> _imports = [];
  final List<void Function()> _variableImports = [];
  int _currentDepth = 0;

  /// Returns what to call, with the callback of the import, once it is loaded.
  void Function(void Function() callback) addImport() {
    final item = _ImportItem();
    _imports.add(item);
    return (callback) {
      item.callback = callback;
      tryRun();
    };
  }

  void addVariableImport(void Function() callback) => _variableImports.add(callback);

  void tryRun() {
    _currentDepth++;
    try {
      while (true) {
        while (_imports.isNotEmpty) {
          final callback = _imports.first.callback;
          if (callback == null) return;
          _imports.removeAt(0);
          callback();
        }
        if (_variableImports.isEmpty) break;
        _variableImports.removeAt(0)();
      }
    } finally {
      _currentDepth--;
    }
    if (_currentDepth == 0) _onSequencerEmpty();
  }
}

class _ImportItem {
  /// Null until the import is ready.
  void Function()? callback;
}
