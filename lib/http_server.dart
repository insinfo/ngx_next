/// Server (`dart:io`) HTTP backend of `package:ngx_next/http.dart` and the
/// HTTP providers of server-side rendering.
///
/// ```dart
/// final html = await renderApplication(App, document: doc, url: '/page', providers: [
///   provideHttpClient(),
///   withHttpTransferCache(),
/// ]);
/// ```
///
/// Relative request URLs resolve against `url` (the server platform includes
/// [serverHttpProviders]).
library;

export 'src/common/http/server/io_backend.dart' show IoHttpBackend, IO_HTTP_CLIENT, closeSharedIoHttpClient;
export 'src/common/http/server/server_http.dart'
    show serverHttpProviders, resolveUrl, relativeUrlsTransformerInterceptorFn;
