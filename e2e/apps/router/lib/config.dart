import 'package:ngx_next/http.dart';
import 'package:ngx_next/router.dart';

import 'routes.dart';

/// Providers shared by the browser (web/main.dart) and the server
/// (bin/server.dart) entry points.
final List<Object> appProviders = [
  provideRouter(routes, [withComponentInputBinding()]),
  provideHttpClient(),
];
