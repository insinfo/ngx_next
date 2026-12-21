// Port of angular-cli/packages/angular/ssr/test/routes/router_spec.ts
// (22.3.0): the matching of the requests with the routes (ServerRouter).
library;

import 'package:ngx_next/src/router/router_library.dart';
import 'package:ngx_next/src/ssr/app.dart';
import 'package:ngx_next/src/ssr/engine_support.dart';
import 'package:ngx_next/src/ssr/route_config.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';
import 'testing_utils.dart';

Map<String, Object?>? _match(ServerRouter router, String url) => router.match(Uri.parse(url))?.toJson();

final _home = {'route': '/home', 'renderMode': RenderMode.server.index};
final _redirect = {
  'redirectTo': '/home',
  'relativeRedirect': true,
  'route': '/redirect',
  'status': 301,
  'renderMode': RenderMode.server.index,
};
final _user = {'route': '/user/*', 'renderMode': RenderMode.server.index};

void main() {
  late ServerRouter router;
  late AngularAppManifest manifest;

  setUpAll(() {
    setAngularAppTestingManifest(
      [
        Route(path: 'home', component: HomeComponentNgDef),
        Route(path: 'redirect', redirectTo: 'home'),
        Route(path: 'encoding url', component: HomeComponentNgDef),
        Route(path: 'user/:id', component: HomeComponentNgDef),
      ],
      [
        ServerRoute(path: 'redirect', renderMode: RenderMode.server, status: 301),
        ServerRoute(path: '**', renderMode: RenderMode.server),
      ],
    );
    manifest = getAngularAppManifest();
  });

  group('from', () {
    test('should build the route tree', () async {
      router = await ServerRouter.from(manifest, Uri.parse('http://localhost'));
      expect(_match(router, 'http://localhost/home'), _home);
      expect(_match(router, 'http://localhost/redirect'), _redirect);
      expect(_match(router, 'http://localhost/user/123'), _user);
    });

    test('should return the existing promise if a build from is already in progress', () async {
      final future1 = ServerRouter.from(manifest, Uri.parse('http://localhost'));
      final future2 = ServerRouter.from(manifest, Uri.parse('http://localhost'));
      // The same extraction.
      expect(identical(future1, future2), isTrue);
      await future1;
    });
  });

  group('match', () {
    setUpAll(() async {
      router = await ServerRouter.from(manifest, Uri.parse('http://localhost'));
    });

    test('should match a URL to the route tree metadata', () {
      expect(_match(router, 'http://localhost/home'), _home);
      expect(_match(router, 'http://localhost/redirect'), _redirect);
      expect(_match(router, 'http://localhost/user/123'), _user);
    });

    test('should correctly match URLs ending with /index.html', () {
      expect(_match(router, 'http://localhost/home/index.html'), _home);
      expect(_match(router, 'http://localhost/user/123/index.html'), _user);
      expect(_match(router, 'http://localhost/redirect/index.html'), _redirect);
    });

    test('should handle encoded URLs', () {
      expect(_match(router, 'http://localhost/encoding%20url'),
          {'route': '/encoding url', 'renderMode': RenderMode.server.index});
    });

    test('should handle encoded params', () {
      expect(_match(router, 'http://localhost/user/Bob%20%2F%20Roberts'), _user);
    });
  });
}
