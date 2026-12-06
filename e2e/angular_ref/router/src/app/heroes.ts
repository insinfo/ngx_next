import { HttpClient } from '@angular/common/http';
import { Injectable, inject, signal } from '@angular/core';
import { Observable } from 'rxjs';

export interface Hero {
  id: number;
  name: string;
  power: string;
}

@Injectable({ providedIn: 'root' })
export class HeroService {
  private readonly http = inject(HttpClient);

  list(query = ''): Observable<Hero[]> {
    return this.http.get<Hero[]>(query ? `/api/heroes?q=${encodeURIComponent(query)}` : '/api/heroes');
  }

  get(id: string): Observable<Hero> {
    return this.http.get<Hero>(`/api/heroes/${id}`);
  }

  rename(id: number, name: string): Observable<Hero> {
    return this.http.put<Hero>(`/api/heroes/${id}`, { name });
  }
}

@Injectable({ providedIn: 'root' })
export class AuthService {
  readonly loggedIn = signal(false);
}
