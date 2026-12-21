import 'dart:io';

import '../app_spec.dart';
import '../build.dart';
import '../server.dart';
import '../ui.dart';

/// The heroes backend: GET /heroes[?q=], GET /heroes/<id>, PUT /heroes/<id>.
ApiHandler heroesApi() {
  final heroes = [
    {'id': 1, 'name': 'Windstorm', 'power': 'wind'},
    {'id': 2, 'name': 'Bombasto', 'power': 'bombs'},
    {'id': 3, 'name': 'Magneta', 'power': 'magnets'},
    {'id': 4, 'name': 'Tornado', 'power': 'weather'},
  ];
  return (HttpRequest request, String path) async {
    if (path == '/heroes' && request.method == 'GET') {
      final q = (request.uri.queryParameters['q'] ?? '').toLowerCase();
      await sendJson(request, [
        for (final h in heroes)
          if ((h['name']! as String).toLowerCase().contains(q)) h,
      ]);
      return true;
    }
    final m = RegExp(r'^/heroes/(\d+)$').firstMatch(path);
    if (m == null) return false;
    final hero = heroes.where((h) => h['id'] == int.parse(m[1]!)).firstOrNull;
    if (hero == null) {
      await sendJson(request, {'error': 'no hero ${m[1]}'}, status: HttpStatus.notFound);
      return true;
    }
    if (request.method == 'PUT') {
      final body = await readJson(request) as Map<String, Object?>;
      hero['name'] = body['name']! as String;
    }
    await sendJson(request, hero);
    return true;
  };
}

final router = AppSpec(
  'router',
  angularRef: true,
  ssg: true,
  server: true,
  api: heroesApi,
  // Chrome logs the 404 of the missing hero (the app shows the error).
  expectedConsole: [RegExp(r'Failed to load resource: the server responded with a status of 404')],
  flows: [
    Flow('navigation', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      await ui.expectCount('a.hero-link', 4);
      await ui.expectTitle('Heroes');
      await ui.expectCount('#nav-home.active', 1);
      if (c.variant?.mode == Mode.ssr || c.variant?.mode == Mode.server) {
        // HTTP transfer cache: the client reused the server's response.
        final api = c.requests().where((p) => p.startsWith('/api/')).toList();
        if (api.isNotEmpty) throw FlowFailure('the hydrated client requested $api again (no HTTP transfer cache)');
      }
      await ui.snap('home');
      // A routerLink click navigates in the app: no page load.
      await ui.eval('() => { window.__e2eNoReload = true; }');
      await ui.click('a.hero-link >> nth=1');
      await ui.expectPath('/heroes/2');
      await ui.expectText('#hero-name', 'BOMBASTO');
      await ui.expectText('#hero-power', 'Power: bombs');
      await ui.expectTitle('Hero');
      await ui.expectCount('nav a.active', 0);
      if (await ui.eval('() => window.__e2eNoReload === true') != true) {
        throw FlowFailure('the routerLink click reloaded the page');
      }
      await ui.snap('detail');
      await ui.back();
      await ui.expectPath('/');
      await ui.expectCount('a.hero-link', 4);
      await ui.forward();
      await ui.expectPath('/heroes/2');
      await ui.expectText('#hero-name', 'BOMBASTO');
      await ui.click('#back');
      await ui.expectPath('/');
      await ui.click('#nav-missing');
      await ui.expectText('#not-found', 'Nothing at this address.');
      await ui.expectTitle('Not found');
      await ui.expectCount('#nav-missing.active', 1);
      await ui.snap('not-found');
    }),
    Flow('search', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      await ui.fill('#search', 'o');
      await ui.press('#search', 'Enter');
      await ui.expectPath('/search');
      await ui.expectText('h1', 'Search "o"');
      await ui.expectText('#result-count', '3 result(s)');
      await ui.snap('results');
      await ui.click('#nav-search');
      await ui.expectText('#result-count', '1 result(s)');
      await ui.expectCount('#nav-search.active', 1);
      await ui.back();
      await ui.expectText('#result-count', '3 result(s)');
    }),
    Flow('guard', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      final lazy = !c.isAngular && c.variant!.compiler == Compiler.dart2js;
      if (lazy && c.requests().any(isDeferredPartFile)) {
        throw FlowFailure('the lazy route was loaded before navigating to it');
      }
      await ui.click('#nav-admin');
      await ui.expectPath('/login');
      await ui.expectText('.muted', 'You need to log in to see /admin.');
      await ui.snap('login');
      await ui.click('#login');
      await ui.expectPath('/admin');
      await ui.expectText('#admin-info', 'Admin area: 4 heroes managed.');
      await ui.expectTitle('Admin');
      if (lazy && !c.requests().any(isDeferredPartFile)) {
        throw FlowFailure('the lazy route did not load its part file');
      }
      await ui.snap('admin');
      await ui.click('#logout');
      await ui.click('#nav-home');
      await ui.click('#nav-admin');
      await ui.expectPath('/login');
    }),
    // A route opened directly: in the SSG variant, the page prerendered by
    // `ngx build` (login/index.html), hydrated without re-creating it.
    Flow('direct-login', prerendered: true, angular: false, (c) async {
      final ui = c.ui;
      await ui.goto('/login');
      await ui.expectTitle('Login');
      await ui.expectText('.muted', 'You need to log in to see /.');
      await ui.snap('login');
      await ui.click('#login');
      await ui.expectPath('/');
      await ui.expectCount('a.hero-link', 4);
    }),
    // A route whose guard redirects: in the SSG variant, the redirect page
    // of `ngx build` (admin/index.html, a meta refresh to /login).
    Flow('direct-admin', angular: false, (c) async {
      final ui = c.ui;
      await ui.gotoAndFollow('/admin', '/login');
      await ui.expectText('.muted', 'You need to log in to see /admin.');
      await ui.expectTitle('Login');
    }),
    Flow('http', (c) async {
      final ui = c.ui;
      await ui.goto('/heroes/3');
      await ui.expectText('#hero-name', 'MAGNETA');
      await ui.fill('#hero-edit', 'Magnetic');
      await ui.click('#hero-save');
      await ui.expectText('#hero-saved', 'Saved.');
      await ui.expectText('#hero-name', 'MAGNETIC');
      await ui.snap('saved');
      await ui.goto('/');
      await ui.expectText('a.hero-link >> nth=2', '3 · Magnetic');
      await ui.goto('/heroes/999');
      await ui.expectText('#hero-error', 'Hero 999 not found (404)');
      await ui.snap('error');
    }),
  ],
);
