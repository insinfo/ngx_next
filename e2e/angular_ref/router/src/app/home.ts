import { Component, inject, signal } from '@angular/core';
import { Router, RouterLink } from '@angular/router';
import { Hero, HeroService } from './heroes';

@Component({
  selector: 'app-home',
  imports: [RouterLink],
  template: `
<h1>Heroes</h1>
<p><input id="search" placeholder="Search" #q (keyup.enter)="search(q.value)"></p>
@if (heroes(); as list) {
  <ul class="heroes">
    @for (h of list; track h.id) {
      <li><a class="hero-link" [routerLink]="['/heroes', h.id]">{{ h.id }} · {{ h.name }}</a></li>
    }
  </ul>
} @else {
  <p class="muted">Loading heroes...</p>
}
`,
})
export class Home {
  private readonly router = inject(Router);
  readonly heroes = signal<Hero[] | null>(null);

  constructor() {
    inject(HeroService).list().subscribe((l) => this.heroes.set(l));
  }

  search(q: string) {
    this.router.navigate(['/search'], { queryParams: { q } });
  }
}
