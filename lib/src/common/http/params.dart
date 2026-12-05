// Port of angular/packages/common/http/src/params.ts.
import 'errors.dart';
import 'util.dart';

/// A codec for encoding and decoding parameters in URLs. Used by
/// [HttpParams].
abstract interface class HttpParameterCodec {
  String encodeKey(String key);
  String encodeValue(String value);
  String decodeKey(String key);
  String decodeValue(String value);
}

/// Provides encoding and decoding of URL parameter and query-string values.
///
/// Uses `encodeURI` semantics, additionally escaping `&`, `+` and `#`
/// (Angular's `standardEncoding`), and `decodeURIComponent` for decoding.
class HttpUrlEncodingCodec implements HttpParameterCodec {
  const HttpUrlEncodingCodec();

  @override
  String encodeKey(String key) => standardEncoding(key);

  @override
  String encodeValue(String value) => standardEncoding(value);

  @override
  String decodeKey(String key) => decodeUriComponent(key);

  @override
  String decodeValue(String value) => decodeUriComponent(value);
}

Map<String, List<String>> _paramParser(String rawParams, HttpParameterCodec codec) {
  final map = <String, List<String>>{};
  if (rawParams.isNotEmpty) {
    // `window.location.search` may start with `?`.
    final params = (rawParams.startsWith('?') ? rawParams.substring(1) : rawParams).split('&');
    for (final param in params) {
      final eqIdx = param.indexOf('=');
      final String key;
      final String val;
      if (eqIdx == -1) {
        key = codec.decodeKey(param);
        val = '';
      } else {
        key = codec.decodeKey(param.substring(0, eqIdx));
        val = codec.decodeValue(param.substring(eqIdx + 1));
      }
      (map[key] ??= <String>[]).add(val);
    }
  }
  return map;
}

enum _Op { append, delete, set }

final class _Update {
  const _Update(this.param, this.value, this.op);
  final String param;

  /// `String`, `num` or `bool`; null for "delete all values".
  final Object? value;
  final _Op op;
}

/// An HTTP request/response body that represents serialized parameters, per
/// the MIME type `application/x-www-form-urlencoded`.
///
/// This class is immutable; all mutation operations return a new instance.
/// Values may be `String`, `num` or `bool` (converted with JavaScript's
/// `${value}` semantics).
class HttpParams {
  /// Creates parameters either from a query string ([fromString], which may
  /// start with `?`) or from a map ([fromObject]) whose values are a
  /// `String`, `num`, `bool` or a `List` of those. Both are mutually
  /// exclusive.
  HttpParams({String? fromString, Map<String, Object>? fromObject, HttpParameterCodec? encoder})
      : _encoder = encoder ?? const HttpUrlEncodingCodec() {
    if (fromString != null && fromString.isNotEmpty) {
      if (fromObject != null) {
        throw RuntimeError(HttpErrorCode.cannotSpecifyBothFromStringAndFromObject,
            ngDevModeEnabled ? 'Cannot specify both fromString and fromObject.' : null);
      }
      _map = _paramParser(fromString, _encoder);
    } else if (fromObject != null) {
      final map = _map = <String, List<String>>{};
      fromObject.forEach((key, value) {
        final values = value is List ? [for (final v in value) jsToString(v as Object)] : <String>[jsToString(value)];
        if (values.isNotEmpty) map[key] = values;
      });
    }
  }

  HttpParams._clone(this._encoder, this._cloneFrom, this._updates);

  Map<String, List<String>>? _map;
  final HttpParameterCodec _encoder;
  List<_Update>? _updates;
  HttpParams? _cloneFrom;

  /// The codec used to parse and serialize the parameters.
  HttpParameterCodec get encoder => _encoder;

  /// Reports whether the body includes one or more values for [param].
  bool has(String param) {
    _init();
    return _map!.containsKey(param);
  }

  /// Retrieves the first value for [param], or null.
  String? get(String param) {
    _init();
    final res = _map![param];
    return res != null ? res[0] : null;
  }

  /// Retrieves all values for [param], or null.
  List<String>? getAll(String param) {
    _init();
    return _map![param];
  }

  /// Retrieves all the parameter names.
  List<String> keys() {
    _init();
    return _map!.keys.toList();
  }

  /// Appends a new value to existing values for [param].
  HttpParams append(String param, Object value) => _clone([_Update(param, _check(value), _Op.append)]);

  /// Appends all the given values (a `String`, `num`, `bool` or a `List`
  /// of those per parameter).
  HttpParams appendAll(Map<String, Object> params) {
    final updates = <_Update>[];
    params.forEach((param, value) {
      if (value is List) {
        for (final v in value) {
          updates.add(_Update(param, _check(v as Object), _Op.append));
        }
      } else {
        updates.add(_Update(param, _check(value), _Op.append));
      }
    });
    return _clone(updates);
  }

  /// Replaces the value for [param].
  HttpParams set(String param, Object value) => _clone([_Update(param, _check(value), _Op.set)]);

  /// Removes [value] from [param], or all values when [value] is omitted.
  HttpParams delete(String param, [Object? value]) =>
      _clone([_Update(param, value == null ? null : _check(value), _Op.delete)]);

  static Object _check(Object value) {
    if (value is String || value is num || value is bool) return value;
    throw ArgumentError.value(value, 'value', 'must be a String, num or bool');
  }

  /// Serializes the body to an encoded string, where key-value pairs
  /// (separated by `=`) are separated by `&`s.
  @override
  String toString() {
    _init();
    final out = StringBuffer();
    var first = true;
    _map!.forEach((key, values) {
      if (values.isEmpty) return;
      final eKey = _encoder.encodeKey(key);
      for (final value in values) {
        if (!first) out.write('&');
        first = false;
        out
          ..write(eKey)
          ..write('=')
          ..write(_encoder.encodeValue(value));
      }
    });
    return out.toString();
  }

  HttpParams _clone(List<_Update> update) => HttpParams._clone(_encoder, _cloneFrom ?? this, [...?_updates, ...update]);

  void _init() {
    final map = _map ??= <String, List<String>>{};
    final cloneFrom = _cloneFrom;
    if (cloneFrom == null) return;
    cloneFrom._init();
    map.addAll(cloneFrom._map!);
    for (final update in _updates!) {
      switch (update.op) {
        case _Op.append:
        case _Op.set:
          final base = update.op == _Op.append ? [...?map[update.param]] : <String>[];
          base.add(jsToString(update.value));
          map[update.param] = base;
        case _Op.delete:
          if (update.value != null) {
            final base = [...?map[update.param]];
            base.remove(jsToString(update.value));
            if (base.isNotEmpty) {
              map[update.param] = base;
            } else {
              map.remove(update.param);
            }
          } else {
            map.remove(update.param);
          }
      }
    }
    _cloneFrom = null;
    _updates = null;
  }
}
