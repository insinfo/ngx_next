// Port of angular/packages/common/http/testing/src/backend.ts.
import '../backend.dart';
import '../request.dart';
import '../response.dart';
import 'api.dart';
import 'request.dart';

/// An [HttpBackend] which records requests instead of sending them, and
/// lets tests answer them through the [HttpTestingController] interface.
class HttpClientTestingBackend implements HttpBackend, HttpTestingController {
  /// List of pending requests which have not yet been expected.
  final List<TestRequest> _open = [];

  @override
  Stream<HttpEvent<Object?>> handle(HttpRequest<Object?> req) {
    return Stream<HttpEvent<Object?>>.multi((controller) {
      final testReq = TestRequest(req, controller);
      _open.add(testReq);
      controller
        ..addSync(const HttpSentEvent())
        ..onCancel = testReq.markCancelled;
    });
  }

  List<TestRequest> _match(Object match) {
    if (match is String) {
      return [
        for (final r in _open)
          if (r.request.urlWithParams == match) r
      ];
    } else if (match is HttpRequestPredicate) {
      return [
        for (final r in _open)
          if (match(r.request)) r
      ];
    } else if (match is RequestMatch) {
      final method = match.method;
      final url = match.url;
      return [
        for (final r in _open)
          if ((method == null || method.isEmpty || r.request.method == method.toUpperCase()) &&
              (url == null || url.isEmpty || r.request.urlWithParams == url))
            r,
      ];
    }
    throw ArgumentError.value(
        match, 'match', 'must be a String, a RequestMatch or a bool Function(HttpRequest<Object?>)');
  }

  @override
  List<TestRequest> match(Object match) {
    final results = _match(match);
    for (final result in results) {
      _open.remove(result);
    }
    return results;
  }

  @override
  TestRequest expectOne(Object match, [String? description]) {
    final desc = description == null || description.isEmpty ? _descriptionFromMatcher(match) : description;
    final matches = this.match(match);
    if (matches.length > 1) {
      throw StateError('Expected one matching request for criteria "$desc", found ${matches.length} requests.');
    }
    if (matches.isEmpty) {
      var message = 'Expected one matching request for criteria "$desc", found none.';
      if (_open.isNotEmpty) {
        message += ' Requests received are: ${_open.map(_describeRequest).join(', ')}.';
      }
      throw StateError(message);
    }
    return matches.first;
  }

  @override
  void expectNone(Object match, [String? description]) {
    final desc = description == null || description.isEmpty ? _descriptionFromMatcher(match) : description;
    final matches = this.match(match);
    if (matches.isNotEmpty) {
      throw StateError('Expected zero matching requests for criteria "$desc", found ${matches.length}.');
    }
  }

  @override
  void verify({bool ignoreCancelled = false}) {
    final open = ignoreCancelled ? _open.where((r) => !r.cancelled).toList() : _open;
    if (open.isNotEmpty) {
      throw StateError('Expected no open requests, found ${open.length}: ${open.map(_describeRequest).join(', ')}');
    }
  }

  String _descriptionFromMatcher(Object matcher) {
    if (matcher is String) return 'Match URL: $matcher';
    if (matcher is RequestMatch) {
      final method = matcher.method;
      final url = matcher.url;
      return 'Match method: ${method == null || method.isEmpty ? '(any)' : method}, '
          'URL: ${url == null || url.isEmpty ? '(any)' : url}';
    }
    return 'Match by function: $matcher';
  }
}

String _describeRequest(TestRequest testRequest) =>
    '${testRequest.request.method} ${testRequest.request.urlWithParams}';
