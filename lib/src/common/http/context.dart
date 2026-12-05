// Port of angular/packages/common/http/src/context.ts.

/// A token used to manipulate and access values stored in [HttpContext].
///
/// Tokens are compared by identity, so declare them once (e.g. as a
/// top-level `final`).
class HttpContextToken<T> {
  HttpContextToken(this.defaultValue);

  /// Produces the value used when the token is not set.
  final T Function() defaultValue;
}

/// Stores arbitrary user defined values with type safety. Keys never clash
/// because they are compared by identity.
///
/// The context is mutable and is shared between cloned requests unless
/// explicitly specified.
class HttpContext {
  final Map<HttpContextToken<Object?>, Object?> _map = <HttpContextToken<Object?>, Object?>{};

  /// Stores [value] for [token], overwriting any previous value. Returns
  /// this context for chaining.
  HttpContext set<T>(HttpContextToken<T> token, T value) {
    _map[token] = value;
    return this;
  }

  /// Retrieves the value for [token], storing and returning its default
  /// value when absent.
  T get<T>(HttpContextToken<T> token) {
    if (!_map.containsKey(token)) {
      _map[token] = token.defaultValue();
    }
    return _map[token] as T;
  }

  /// Deletes the value associated with [token].
  HttpContext delete(HttpContextToken<Object?> token) {
    _map.remove(token);
    return this;
  }

  /// Whether a value is stored for [token].
  bool has(HttpContextToken<Object?> token) => _map.containsKey(token);

  /// The tokens currently stored in the context.
  Iterable<HttpContextToken<Object?>> keys() => _map.keys;
}
