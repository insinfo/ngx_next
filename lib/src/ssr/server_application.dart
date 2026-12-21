// The server application of the prerendering of `ngx build` (the `server`
// option): what Angular's `main.server.ts` exports, its bootstrap function.
//
// A Dart application has its root component and the providers of its server
// configuration (`app.config.server.ts`), in the library of the `server`
// option, as a top-level `serverApplication`:
//
//   // lib/main.server.dart
//   import 'package:ngx_next/server.dart';
//
//   final serverApplication = ServerApplication(AppNgDef, providers: [
//     ...appProviders,
//     provideClientHydration([withEventReplay()]),
//     provideServerRendering(features: [withRoutes(serverRoutes)]),
//   ]);
import '../core/view/view.dart' show ComponentDef;
import '../platform/server/render.dart' show renderApplication;

/// The root component of an application and the providers of its server
/// rendering.
class ServerApplication {
  const ServerApplication(this.root, {this.providers = const []});

  final ComponentDef<Object?> root;
  final List<Object> providers;

  /// The page of [url], rendered into [document] (see `renderApplication`).
  Future<String> render(
          {required String document,
          String url = '/',
          List<Object> providers = const [],
          List<String>? allowedHosts,
          String serverContext = 'ssr',
          List<Object> platformProviders = const []}) =>
      renderApplication(root,
          document: document,
          url: url,
          providers: [...this.providers, ...providers],
          allowedHosts: allowedHosts,
          serverContext: serverContext,
          platformProviders: platformProviders);
}
