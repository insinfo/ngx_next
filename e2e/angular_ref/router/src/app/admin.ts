import { Component, inject, signal } from '@angular/core';
import { HeroService } from './heroes';

@Component({
  selector: 'app-admin',
  template: `
<h1>Admin</h1>
<p id="admin-info">Admin area: {{ count() }} heroes managed.</p>
`,
})
export class Admin {
  readonly count = signal(0);

  constructor() {
    inject(HeroService).list().subscribe((l) => this.count.set(l.length));
  }
}
