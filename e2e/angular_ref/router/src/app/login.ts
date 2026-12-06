import { Component, inject, input } from '@angular/core';
import { Router } from '@angular/router';
import { AuthService } from './heroes';

@Component({
  selector: 'app-login',
  template: `
<h1>Login</h1>
<p class="muted">You need to log in to see {{ returnUrl() }}.</p>
<button id="login" (click)="login()">Log in</button>
`,
})
export class Login {
  private readonly router = inject(Router);
  private readonly auth = inject(AuthService);
  readonly returnUrl = input<string>('/');

  login() {
    this.auth.loggedIn.set(true);
    this.router.navigateByUrl(this.returnUrl());
  }
}
