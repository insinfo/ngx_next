// Port of angular/packages/common/http/testing/src/api.ts.
import '../request.dart';
import 'request.dart';

/// Defines a matcher for requests based on URL and/or method. A `null`
/// field matches any value.
final class RequestMatch {
  const RequestMatch({this.method, this.url});

  final String? method;

  /// Compared with the request's `urlWithParams`.
  final String? url;
}

/// Controller to be injected into tests, that allows for mocking and
/// flushing of requests (provided by `provideHttpClientTesting()`).
///
/// Every matching method accepts a `match` that is one of:
/// * a `String`: the request's `urlWithParams` must equal it;
/// * a [RequestMatch];
/// * a `bool Function(HttpRequest<Object?> req)` predicate.
abstract class HttpTestingController {
  /// Searches for requests that match [match], removes them from the list of
  /// open requests and returns them.
  List<TestRequest> match(Object match);

  /// Expects that a single request has been made which matches [match], and
  /// returns it. Throws a [StateError] if there are zero or several such
  /// requests.
  ///
  /// [description] describes the matcher in the error message.
  TestRequest expectOne(Object match, [String? description]);

  /// Expects that no requests have been made which match [match].
  void expectNone(Object match, [String? description]);

  /// Verifies that no unmatched requests are outstanding. With
  /// [ignoreCancelled], cancelled requests are ignored.
  void verify({bool ignoreCancelled = false});
}

/// The predicate form of a request matcher.
typedef HttpRequestPredicate = bool Function(HttpRequest<Object?> req);
