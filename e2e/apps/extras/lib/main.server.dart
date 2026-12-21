// The server application of the localized server output
// (`dart2js-serverI18n`: `ngx build -c production,server-i18n`, Angular's
// `main.server.ts` and `app.routes.server.ts`): every page is rendered on
// request, by the application of its locale.
import 'package:ngx_next/server.dart';

import 'app.ngx.dart';
import 'config.dart';

const List<ServerRoute> serverRoutes = [
  ServerRoute(path: '**', renderMode: RenderMode.server),
];

final serverApplication = ServerApplication(AppNgDef, providers: [
  ...appProviders,
  provideClientHydration([withEventReplay()]),
  provideServerRendering(features: [withRoutes(serverRoutes)]),
]);
