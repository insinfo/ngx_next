import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';

import 'heroes.dart';

@Component(
  selector: 'app-login',
  template: '''
<h1>Login</h1>
<p class="muted">You need to log in to see {{ returnUrl() }}.</p>
<button id="login" (click)="login()">Log in</button>
''',
)
class Login {
  final Router _router = inject<Router>(Router);
  final AuthService _auth = inject<AuthService>(AuthService);
  final returnUrl = input<String>('/');

  void login() {
    _auth.loggedIn.set(true);
    _router.navigateByUrl(returnUrl());
  }
}
