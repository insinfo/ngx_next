// The server application of the prerendered build (`dart2js-ssg`):
// `ngx build --server lib/main.server.dart --output-mode static` prerenders
// the routes of [serverRoutes] (Angular's `main.server.ts` and
// `app.routes.server.ts`). The pages that read the API (which the build does
// not have) are rendered in the browser.
import 'package:ngx_next/server.dart';

import 'app.ngx.dart';
import 'config.dart';

const List<ServerRoute> serverRoutes = [
  ServerRoute(path: '', renderMode: RenderMode.client),
  ServerRoute(path: 'search', renderMode: RenderMode.client),
  ServerRoute(path: 'heroes/:id', renderMode: RenderMode.client),
  ServerRoute(path: 'login', renderMode: RenderMode.prerender),
  // Its guard redirects to /login: a redirect page.
  ServerRoute(path: 'admin', renderMode: RenderMode.prerender),
  ServerRoute(path: '**', renderMode: RenderMode.client),
];

final serverApplication = ServerApplication(AppNgDef, providers: [
  ...appProviders,
  provideClientHydration([withEventReplay()]),
  provideServerRendering(features: [withRoutes(serverRoutes)]),
]);
