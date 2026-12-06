import { Component, effect, inject, input, signal, untracked } from '@angular/core';
import { RouterLink } from '@angular/router';
import { Hero, HeroService } from './heroes';

@Component({
  selector: 'app-search',
  imports: [RouterLink],
  template: `
<h1>Search "{{ q() }}"</h1>
<p id="result-count">{{ results().length }} result(s)</p>
<ul class="heroes">
  @for (h of results(); track h.id) {
    <li><a class="hero-link" [routerLink]="['/heroes', h.id]">{{ h.name }}</a></li>
  }
</ul>
`,
})
export class Search {
  private readonly heroes = inject(HeroService);
  readonly q = input<string>('');
  readonly results = signal<Hero[]>([]);

  constructor() {
    effect(() => {
      const query = this.q();
      untracked(() => this.heroes.list(query).subscribe((l) => this.results.set(l)));
    });
  }
}
