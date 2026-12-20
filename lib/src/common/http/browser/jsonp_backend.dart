// Port of `JsonpClientBackend` (angular/packages/common/http/src/jsonp.ts),
// browser only.
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../../core/application_ref.dart' show CSP_NONCE;
import '../../../core/di/injector.dart';
import '../../util/js_values.dart';
import '../jsonp.dart';
import '../request.dart';
import '../response.dart';
import '../util.dart';

/// Where JSONP callbacks are stored: the `window` object in the browser.
///
/// Deprecated in Angular 22.1: JSONP can cause XSS vulnerabilities.
class JsonpCallbackContext {
  JsonpCallbackContext(this.target);

  /// Callbacks stored on `window` (Angular's `jsonpCallbackContext()`).
  JsonpCallbackContext.window() : target = globalContext;

  final JSObject target;
}

// Every JSONP request needs a callback name that is unique across the whole
// page, shared among all applications on the page.
int _nextRequestId = 0;

/// When a pending `<script>` is cancelled it is moved to this document, so
/// it won't be executed.
web.Document? _foreignDocument;

final RegExp _callbackPlaceholder = RegExp(r'=JSONP_CALLBACK(&|$)');

/// Processes [HttpRequest]s with the JSONP method by injecting a `<script>`
/// tag. Provided by `withJsonpSupport()`.
class BrowserJsonpClientBackend extends JsonpClientBackend {
  BrowserJsonpClientBackend()
      : _callbackMap = inject<JsonpCallbackContext>(JsonpCallbackContext),
        _nonce = inject<String?>(CSP_NONCE, optional: true),
        _document = web.document {
    if (ngDevModeEnabled) {
      consoleWarn('JSONP support is deprecated as it can cause XSS vulnerabilities, and will be removed '
          'in a future version of Angular. Please use standard HTTP requests instead.');
    }
  }

  final JsonpCallbackContext _callbackMap;
  final String? _nonce;
  final web.Document _document;

  String _nextCallback() => 'ng_jsonp_callback_${_nextRequestId++}';

  @override
  Stream<HttpEvent<Object?>> handle(HttpRequest<Object?> req) {
    // The request must be improperly routed here otherwise.
    JsonpClientBackend.validateRequest(req);

    return Stream<HttpEvent<Object?>>.multi((controller) {
      // Generate the callback name and put it in the URL, keeping a trailing
      // `&` in place.
      final callback = _nextCallback();
      final url = req.urlWithParams.replaceFirstMapped(_callbackPlaceholder, (m) => '=$callback${m[1]}');

      final node = _document.createElement('script') as web.HTMLScriptElement;
      node.src = url;
      // Set the nonce for Content Security Policy compatibility. Without
      // it, JSONP requests are blocked by strict-dynamic CSP policies.
      final nonce = _nonce;
      if (nonce != null && nonce.isNotEmpty) node.setAttribute('nonce', nonce);

      Object? body;
      var finished = false;
      final target = _callbackMap.target;

      // The script calls back into this function.
      target.setProperty(
          callback.toJS,
          ((JSAny? data) {
            target.delete(callback.toJS);
            body = dartOf(data);
            finished = true;
          }).toJS);

      late final JSFunction onLoad;
      late final JSFunction onError;

      void cleanup() {
        node.removeEventListener('load', onLoad);
        node.removeEventListener('error', onError);
        node.remove();
        target.delete(callback.toJS);
      }

      onLoad = ((web.Event _) {
        // An extra microtask ensures the endpoint's own microtasks ran.
        scheduleMicrotask(() {
          cleanup();
          if (!finished) {
            // All JSONP errors have status 0.
            controller
              ..addErrorSync(HttpErrorResponse(
                url: url,
                status: 0,
                statusText: 'JSONP Error',
                error: StateError(JSONP_ERR_NO_CALLBACK),
              ))
              ..closeSync();
            return;
          }
          controller
            ..addSync(HttpResponse<Object?>(body: body, status: HttpStatusCode.ok, statusText: 'OK', url: url))
            ..closeSync();
        });
      }).toJS;

      onError = ((web.Event error) {
        cleanup();
        controller
          ..addErrorSync(HttpErrorResponse(error: error, status: 0, statusText: 'JSONP Error', url: url))
          ..closeSync();
      }).toJS;

      node.addEventListener('load', onLoad);
      node.addEventListener('error', onError);
      _document.body!.appendChild(node);

      // The request has now been sent.
      controller.addSync(const HttpSentEvent());

      controller.onCancel = () {
        if (!finished) _removeListeners(node);
        cleanup();
      };
    });
  }

  void _removeListeners(web.HTMLScriptElement script) {
    // Changing the script's ownerDocument prevents its execution.
    _foreignDocument ??= _document.implementation.createHTMLDocument();
    _foreignDocument!.adoptNode(script);
  }
}
