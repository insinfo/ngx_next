import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';

import 'heroes.dart';

/// `q` is bound from the query parameter (withComponentInputBinding).
@Component(
  selector: 'app-search',
  imports: [RouterLink],
  template: '''
<h1>Search "{{ q() }}"</h1>
<p id="result-count">{{ results().length }} result(s)</p>
<ul class="heroes">
  @for (h of results(); track h.id) {
    <li><a class="hero-link" [routerLink]="['/heroes', h.id]">{{ h.name }}</a></li>
  }
</ul>
''',
)
class Search {
  final HeroService _heroes = inject<HeroService>(HeroService);
  final q = input<String>('');
  final results = signal<List<Hero>>(const []);

  Search() {
    effect((_) {
      final query = q();
      untracked(() => _heroes.list(query).listen(results.set));
    });
  }
}
