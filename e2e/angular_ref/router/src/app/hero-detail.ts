import { Location, UpperCasePipe } from '@angular/common';
import { HttpErrorResponse } from '@angular/common/http';
import { Component, inject, input, linkedSignal, signal } from '@angular/core';
import { ResolveFn } from '@angular/router';
import { catchError, map, of } from 'rxjs';
import { Hero, HeroService } from './heroes';

/** The hero of a `heroes/:id` route, or why it could not be loaded. */
export interface HeroLookup {
  hero?: Hero;
  error?: string;
}

/**
 * Loads the hero before the route activates, so the first render (also the
 * hydrating one) already has it: the server-rendered DOM is reused.
 */
export const heroResolver: ResolveFn<HeroLookup> = (route) => {
  const id = route.paramMap.get('id') ?? '';
  return inject(HeroService)
    .get(id)
    .pipe(
      map((hero): HeroLookup => ({ hero })),
      catchError((e: unknown) =>
        of({ error: e instanceof HttpErrorResponse ? `Hero ${id} not found (${e.status})` : `Error: ${e}` }),
      ),
    );
};

@Component({
  selector: 'app-hero-detail',
  imports: [UpperCasePipe],
  template: `
@if (hero().error; as e) {
  <h1>Hero</h1>
  <p class="error" id="hero-error">{{ e }}</p>
} @else if (current(); as h) {
  <h1 id="hero-name">{{ h.name | uppercase }}</h1>
  <p id="hero-power">Power: {{ h.power }}</p>
  <p><input id="hero-edit" [value]="h.name" #name> <button id="hero-save" (click)="save(h, name.value)">Save</button></p>
  @if (saved()) { <p id="hero-saved">Saved.</p> }
}
<button id="back" (click)="back()">Back</button>
`,
})
export class HeroDetail {
  private readonly heroes = inject(HeroService);
  private readonly location = inject(Location);
  readonly hero = input.required<HeroLookup>();
  /** The resolved hero, replaced by the saved one. */
  readonly current = linkedSignal(() => this.hero().hero);
  readonly saved = signal(false);

  save(h: Hero, name: string) {
    this.heroes.rename(h.id, name).subscribe((updated) => {
      this.current.set(updated);
      this.saved.set(true);
    });
  }

  back() {
    this.location.back();
  }
}
