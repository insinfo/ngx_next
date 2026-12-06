import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';

import 'admin.ngx.dart' deferred as admin;
import 'hero_detail.dart' show heroResolver;
import 'hero_detail.ngx.dart';
import 'heroes.dart';
import 'home.ngx.dart';
import 'login.ngx.dart';
import 'not_found.ngx.dart';
import 'search.ngx.dart';

/// Redirects to /login (with the requested URL) unless logged in.
Object authGuard(ActivatedRouteSnapshot route, RouterStateSnapshot state) => inject<AuthService>(AuthService).loggedIn()
    ? true
    : inject<Router>(Router).createUrlTree(['/login'], UrlCreationOptions(queryParams: {'returnUrl': state.url}));

final List<Route> routes = [
  Route(path: '', component: HomeNgDef, title: 'Heroes'),
  Route(path: 'search', component: SearchNgDef, title: 'Search'),
  Route(path: 'heroes/:id', component: HeroDetailNgDef, title: 'Hero', resolve: {'hero': heroResolver}),
  Route(path: 'login', component: LoginNgDef, title: 'Login'),
  Route(
      path: 'admin',
      canActivate: [authGuard],
      title: 'Admin',
      loadComponent: () async {
        await admin.loadLibrary();
        return admin.AdminNgDef;
      }),
  Route(path: '**', component: NotFoundNgDef, title: 'Not found'),
];
