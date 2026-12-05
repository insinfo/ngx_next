// Port of angular/packages/common/http/src/headers.ts.
import 'util.dart';

enum _Op { append, set, delete }

final class _Update {
  const _Update(this.name, this.value, this.op);
  final String name;

  /// `String`, `List<String>` or null (delete all values).
  final Object? value;
  final _Op op;
}

/// Represents the header configuration options for an HTTP request.
///
/// Instances are immutable: modifying methods return a cloned instance with
/// the change. The original object is never changed. Header names are
/// case-insensitive; [keys] reports each name in the form first seen.
///
/// Parsing and cloning are lazy: a chain of `set`/`append`/`delete` calls
/// queues updates which are materialized on the first read.
class HttpHeaders {
  /// Creates headers from a map of names to values. Values may be a
  /// `String`, a `num` or a `List` of those (Angular's
  /// `{[name: string]: string | number | (string | number)[]}`).
  HttpHeaders([Map<String, Object>? headers]) {
    if (headers == null || headers.isEmpty) {
      _headers = <String, List<String>>{};
    } else {
      _lazyInit = () {
        if (ngDevModeEnabled) _assertValidHeaders(headers);
        _headers = <String, List<String>>{};
        headers.forEach(_setHeaderEntries);
      };
    }
  }

  /// Parses raw headers in the `name: value` per line format returned by
  /// `XMLHttpRequest.getAllResponseHeaders()` (Angular's string constructor).
  HttpHeaders.fromRawString(String headers) {
    _lazyInit = () {
      _headers = <String, List<String>>{};
      for (final line in headers.split('\n')) {
        final index = line.indexOf(':');
        if (index > 0) {
          _addHeaderEntry(line.substring(0, index), line.substring(index + 1).trim());
        }
      }
    };
  }

  /// Creates headers from `(name, value)` entries, appending repeated names
  /// (Angular's `Headers` constructor branch, used by the backends).
  HttpHeaders.fromEntries(Iterable<MapEntry<String, String>> entries) {
    _headers = <String, List<String>>{};
    for (final e in entries) {
      _addHeaderEntry(e.key, e.value);
    }
  }

  HttpHeaders._clone(this._lazyInit, this._lazyUpdate);

  /// Lowercase header names to values.
  late Map<String, List<String>> _headers;

  /// Lowercase header names to the normalized form of the name (the form
  /// seen first).
  final Map<String, String> _normalizedNames = <String, String>{};

  /// Either an [HttpHeaders] to copy from, a `void Function()` initializer,
  /// or null once initialized.
  Object? _lazyInit;

  /// Queued updates to be materialized on the next initialization.
  List<_Update>? _lazyUpdate;

  /// Checks for existence of a given header.
  bool has(String name) {
    _init();
    return _headers.containsKey(name.toLowerCase());
  }

  /// Retrieves the first value of a given header, or null.
  String? get(String name) {
    _init();
    final values = _headers[name.toLowerCase()];
    return values != null && values.isNotEmpty ? values[0] : null;
  }

  /// Retrieves the names of the headers.
  List<String> keys() {
    _init();
    return _normalizedNames.values.toList();
  }

  /// Retrieves the list of values for a given header, or null.
  List<String>? getAll(String name) {
    _init();
    return _headers[name.toLowerCase()];
  }

  /// Appends a new value (a `String` or `List<String>`) to the existing set
  /// of values for a header and returns them in a clone.
  HttpHeaders append(String name, Object value) => _clone(_Update(name, _checkValue(value), _Op.append));

  /// Sets or modifies a value (a `String` or `List<String>`) for a given
  /// header in a clone of the original instance.
  HttpHeaders set(String name, Object value) => _clone(_Update(name, _checkValue(value), _Op.set));

  /// Deletes values for a given header in a clone. When [value] (a `String`
  /// or `List<String>`) is given only those values are removed.
  HttpHeaders delete(String name, [Object? value]) =>
      _clone(_Update(name, value == null ? null : _checkValue(value), _Op.delete));

  /// Iterates over the headers with their normalized names.
  void forEach(void Function(String name, List<String> values) fn) {
    _init();
    for (final key in _normalizedNames.keys.toList()) {
      fn(_normalizedNames[key]!, _headers[key]!);
    }
  }

  static Object _checkValue(Object value) {
    if (value is String || value is List<String>) return value;
    if (value is List) return [for (final v in value) jsToString(v)];
    throw ArgumentError.value(value, 'value', 'must be a String or a List<String>');
  }

  void _maybeSetNormalizedName(String name, String lcName) {
    _normalizedNames.putIfAbsent(lcName, () => name);
  }

  void _init() {
    final lazyInit = _lazyInit;
    if (lazyInit == null) return;
    if (lazyInit is HttpHeaders) {
      _headers = <String, List<String>>{};
      _copyFrom(lazyInit);
    } else {
      (lazyInit as void Function())();
    }
    _lazyInit = null;
    final updates = _lazyUpdate;
    if (updates != null) {
      for (final u in updates) {
        _applyUpdate(u);
      }
      _lazyUpdate = null;
    }
  }

  void _copyFrom(HttpHeaders other) {
    other._init();
    other._headers.forEach((key, values) {
      _headers[key] = values;
      _normalizedNames[key] = other._normalizedNames[key]!;
    });
  }

  HttpHeaders _clone(_Update update) {
    final lazyInit = _lazyInit;
    return HttpHeaders._clone(
      lazyInit is HttpHeaders ? lazyInit : this,
      [...?_lazyUpdate, update],
    );
  }

  void _applyUpdate(_Update update) {
    final key = update.name.toLowerCase();
    switch (update.op) {
      case _Op.append:
      case _Op.set:
        final raw = update.value!;
        final value = raw is String ? <String>[raw] : raw as List<String>;
        if (value.isEmpty) return;
        _maybeSetNormalizedName(update.name, key);
        final base = update.op == _Op.append ? [...?_headers[key]] : <String>[];
        base.addAll(value);
        _headers[key] = base;
      case _Op.delete:
        final toDelete = update.value;
        if (toDelete == null) {
          _headers.remove(key);
          _normalizedNames.remove(key);
        } else {
          final valuesToDelete = toDelete is String ? <String>[toDelete] : toDelete as List<String>;
          final existing = _headers[key];
          if (existing == null) return;
          final remaining = [
            for (final v in existing)
              if (!valuesToDelete.contains(v)) v
          ];
          if (remaining.isEmpty) {
            _headers.remove(key);
            _normalizedNames.remove(key);
          } else {
            _headers[key] = remaining;
          }
        }
    }
  }

  void _addHeaderEntry(String name, String value) {
    final key = name.toLowerCase();
    _maybeSetNormalizedName(name, key);
    final existing = _headers[key];
    if (existing != null) {
      existing.add(value);
    } else {
      _headers[key] = <String>[value];
    }
  }

  void _setHeaderEntries(String name, Object values) {
    final headerValues = values is List ? [for (final v in values) jsToString(v)] : <String>[jsToString(values)];
    final key = name.toLowerCase();
    _headers[key] = headerValues;
    _maybeSetNormalizedName(name, key);
  }

  @override
  String toString() {
    final parts = <String>[];
    forEach((name, values) => parts.add('$name: ${values.join(', ')}'));
    return 'HttpHeaders(${parts.join('; ')})';
  }
}

/// Verifies that the header values are strings, numbers or lists of those.
void _assertValidHeaders(Map<String, Object> headers) {
  headers.forEach((key, value) {
    if (!(value is String || value is num) && value is! List) {
      throw ArgumentError('Unexpected value of the `$key` header provided. '
          'Expecting either a string, a number or an array, but got: `$value`.');
    }
  });
}
