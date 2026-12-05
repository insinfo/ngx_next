/// Browser HTTP backends of `package:ngx_next/http.dart`: `fetch`
/// ([FetchBackend], the default), XMLHttpRequest ([HttpXhrBackend], with
/// `withXhr()`) and JSONP ([BrowserJsonpClientBackend], with
/// `withJsonpSupport()`), plus the bridge between [HttpBlob] and the DOM
/// `Blob`.
///
/// `provideHttpClient()` already selects these backends in browser builds;
/// import this library to customize them (e.g. a [FetchFactory] or an
/// [XhrFactory]) or to convert blobs.
library;

export 'src/common/http/browser/blob.dart' show JsHttpBlob, HttpBlobToJS;
export 'src/common/http/browser/fetch.dart' show FetchBackend, FetchFactory;
export 'src/common/http/browser/jsonp_backend.dart' show JsonpCallbackContext, BrowserJsonpClientBackend;
export 'src/common/http/browser/xhr.dart' show HttpXhrBackend, XhrFactory, BrowserXhr;
