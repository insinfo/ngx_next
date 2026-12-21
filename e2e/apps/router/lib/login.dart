import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';

import 'heroes.dart';

@Component(
  selector: 'app-login',
  template: '''
<h1>Login</h1>
<p class="muted">You need to log in to see {{ returnUrl() ?? '/' }}.</p>
<button id="login" (click)="login()">Log in</button>
''',
)
class Login {
  final Router _router = inject<Router>(Router);
  final AuthService _auth = inject<AuthService>(AuthService);
  // Without the query parameter, the router binds null (Angular binds
  // `undefined`): opened directly, or prerendered.
  final returnUrl = input<String?>(null);

  void login() {
    _auth.loggedIn.set(true);
    _router.navigateByUrl(returnUrl() ?? '/');
  }
}
