import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';

import 'heroes.dart';

@Component(
  selector: 'app-home',
  imports: [RouterLink],
  template: '''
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
''',
)
class Home {
  final Router _router = inject<Router>(Router);
  final heroes = signal<List<Hero>?>(null);

  Home() {
    inject<HeroService>(HeroService).list().listen(heroes.set);
  }

  void search(String q) => _router.navigate(['/search'], NavigationExtras(queryParams: {'q': q}));
}
