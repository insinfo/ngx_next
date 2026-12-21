/// The server engine of `package:ngx_next/ssr.dart` for `dart:io` servers
/// (`@angular/ssr/node`): [AngularIoAppEngine] handles an `HttpRequest`,
/// [writeResponseToHttpResponse] writes the response, [AngularServerSocket]
/// follows the connections (a request is aborted when its client goes away)
/// and [StaticFiles] serves the browser output (Express's `express.static`).
library;

export 'src/ssr/io.dart' show AngularIoAppEngine, createRequestUrl, createWebRequestFromHttpRequest, writeResponseToHttpResponse;
export 'src/ssr/io_connections.dart' show AngularServerSocket;
export 'src/ssr/io_static.dart' show StaticFiles;
