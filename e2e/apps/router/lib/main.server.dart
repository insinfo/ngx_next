// The server application (Angular's `main.server.ts` and
// `app.routes.server.ts`) of the prerendered build (`dart2js-ssg`: `ngx build
// --server lib/main.server.dart --output-mode static`) and of the server
// output (`dart2js-server`: `ngx build -c production,server`, built with
// `-De2e.server=true`). Both prerender `/login` and `/admin`; the pages that
// read the API (which the build does not have) are rendered in the browser
// by the first and on request by the server of the second.
import 'package:ngx_next/server.dart';

import 'app.ngx.dart';
import 'config.dart';

/// Set by the e2e harness for the server output.
const bool _server = bool.fromEnvironment('e2e.server');

/// Where the routes that read the API are rendered.
const RenderMode _api = _server ? RenderMode.server : RenderMode.client;

const List<ServerRoute> serverRoutes = [
  ServerRoute(path: '', renderMode: _api),
  ServerRoute(path: 'search', renderMode: _api),
  ServerRoute(path: 'heroes/:id', renderMode: _api),
  ServerRoute(path: 'login', renderMode: RenderMode.prerender),
  // Its guard redirects to /login: a redirect page.
  ServerRoute(path: 'admin', renderMode: RenderMode.prerender),
  ServerRoute(path: '**', renderMode: _api),
];

final serverApplication = ServerApplication(AppNgDef, providers: [
  ...appProviders,
  provideClientHydration([withEventReplay()]),
  provideServerRendering(features: [withRoutes(serverRoutes)]),
]);
