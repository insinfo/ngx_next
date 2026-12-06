import { inject } from '@angular/core';
import { CanActivateFn, Router, Routes } from '@angular/router';
import { AuthService } from './heroes';
import { HeroDetail, heroResolver } from './hero-detail';
import { Home } from './home';
import { Login } from './login';
import { NotFound } from './not-found';
import { Search } from './search';

export const authGuard: CanActivateFn = (route, state) =>
  inject(AuthService).loggedIn() ? true : inject(Router).createUrlTree(['/login'], { queryParams: { returnUrl: state.url } });

export const routes: Routes = [
  { path: '', component: Home, title: 'Heroes' },
  { path: 'search', component: Search, title: 'Search' },
  { path: 'heroes/:id', component: HeroDetail, title: 'Hero', resolve: { hero: heroResolver } },
  { path: 'login', component: Login, title: 'Login' },
  { path: 'admin', canActivate: [authGuard], title: 'Admin', loadComponent: () => import('./admin').then((m) => m.Admin) },
  { path: '**', component: NotFound, title: 'Not found' },
];
