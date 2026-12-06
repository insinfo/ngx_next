import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/http.dart';
import 'package:ngx_next/router.dart';

import 'heroes.dart';

/// The hero of a `heroes/:id` route, or why it could not be loaded.
class HeroLookup {
  const HeroLookup({this.hero, this.error});
  final Hero? hero;
  final String? error;
}

/// Loads the hero before the route activates, so the first render (also the
/// hydrating one) already has it: the server-rendered DOM is reused.
Future<HeroLookup> heroResolver(ActivatedRouteSnapshot route, RouterStateSnapshot state) {
  final id = route.paramMap.get('id') ?? '';
  return inject<HeroService>(HeroService).get(id).first.then((h) => HeroLookup(hero: h),
      onError: (Object e) =>
          HeroLookup(error: e is HttpErrorResponse ? 'Hero $id not found (${e.status})' : 'Error: $e'));
}

/// `hero` is bound from the route's resolved data (withComponentInputBinding).
@Component(
  selector: 'app-hero-detail',
  imports: [UpperCasePipe],
  template: '''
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
''',
)
class HeroDetail {
  final HeroService _heroes = inject<HeroService>(HeroService);
  final Location _location = inject<Location>(Location);
  final hero = input.required<HeroLookup>();

  /// The resolved hero, replaced by the saved one.
  late final current = linkedSignal(() => hero().hero);
  final saved = signal(false);

  void save(Hero h, String name) => _heroes.rename(h.id, name).listen((updated) {
        current.set(updated);
        saved.set(true);
      });

  void back() => _location.back();
}
