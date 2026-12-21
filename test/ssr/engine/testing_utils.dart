// Port of angular-cli/packages/angular/ssr/test/testing-utils.ts (22.3.0):
// the manifest of a test server application.
import 'package:ngx_next/src/core/view/view.dart' show ComponentDef;
import 'package:ngx_next/src/platform/server/render.dart' show provideServerRendering;
import 'package:ngx_next/src/router/router_library.dart';
import 'package:ngx_next/src/ssr/app.dart';
import 'package:ngx_next/src/ssr/engine_support.dart';
import 'package:ngx_next/src/ssr/route_config.dart';
import 'package:ngx_next/src/ssr/server_application.dart';

import 'components.ngx.dart';

/// Sets the manifest of a server application with [routes] and
/// [serverRoutes].
void setAngularAppTestingManifest(
  List<Route> routes,
  List<ServerRoute> serverRoutes, {
  String baseHref = '/',
  Map<String, ServerAsset> additionalServerAssets = const {},
  String? locale,
  ComponentDef<Object?>? rootComponent,
  List<Object> extraProviders = const [],
  Map<String, String>? inlineCriticalCss,
  String? nonce,
  Map<String, List<String>>? entryPointToBrowserMapping,
}) {
  destroyAngularServerApp();
  setAngularAppManifest(AngularAppManifest(
    criticalCssStylesheets: inlineCriticalCss,
    nonce: nonce,
    entryPointToBrowserMapping: entryPointToBrowserMapping,
    baseHref: baseHref,
    locale: locale,
    assets: {
      'index.server.html': ServerAsset(
        size: 25,
        hash: 'f799132d0a09e0fef93c68a12e443527700eb59e6f67fcb7854c3a60ff082fde',
        text: () async => '''<html>
          <head>
            <title>SSR page</title>
            <base href="$baseHref" />
          </head>
          <body>
            <app-root></app-root>
          </body>
        </html>
      ''',
      ),
      'index.csr.html': ServerAsset(
        size: 25,
        hash: 'f799132d0a09e0fef93c68a12e443527700eb59e6f67fcb7854c3a60ff082fde',
        text: () async => '''<html>
          <head>
            <title>CSR page</title>
            <base href="$baseHref" />
          </head>
          <body>
            <app-root></app-root>
          </body>
        </html>
      ''',
      ),
      ...additionalServerAssets,
    },
    bootstrap: () async => ServerApplication(rootComponent ?? AppComponentNgDef, providers: [
      provideRouter(routes),
      provideServerRendering(features: [withRoutes(serverRoutes)]),
      ...extraProviders,
    ]),
  ));
}
