import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';

import 'heroes.dart';

@Component(
  selector: 'app-root',
  imports: [RouterOutlet, RouterLink, RouterLinkActive],
  template: '''
<nav>
  <a id="nav-home" routerLink="/" routerLinkActive="active" [routerLinkActiveOptions]="{exact: true}">Heroes</a>
  <a id="nav-search" routerLink="/search" [queryParams]="{q: 'ma'}" routerLinkActive="active">Search "ma"</a>
  <a id="nav-admin" routerLink="/admin" routerLinkActive="active">Admin</a>
  <a id="nav-missing" routerLink="/missing" routerLinkActive="active">Missing</a>
  <span class="auth">
    @if (auth.loggedIn()) { logged in <button id="logout" (click)="auth.loggedIn.set(false)">Log out</button> } @else { guest }
  </span>
</nav>
<main><router-outlet></router-outlet></main>
''',
)
class App {
  final AuthService auth = inject<AuthService>(AuthService);
}
