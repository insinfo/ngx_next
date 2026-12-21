/// The server engine of `package:ngx_next/ssr.dart` for `dart:io` servers
/// (`@angular/ssr/node`): [AngularIoAppEngine] handles an `HttpRequest`, and
/// [writeResponseToHttpResponse] writes the response.
library;

export 'src/ssr/io.dart' show AngularIoAppEngine, createRequestUrl, createWebRequestFromHttpRequest, writeResponseToHttpResponse;
