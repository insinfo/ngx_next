import 'package:ngx_next/core.dart';
import 'package:ngx_next/http.dart';

class Hero {
  Hero(this.id, this.name, this.power);
  factory Hero.fromJson(Object? json) {
    final m = json! as Map<String, Object?>;
    return Hero(m['id']! as int, m['name']! as String, m['power']! as String);
  }
  final int id;
  final String name;
  final String power;
}

/// The heroes API (served by the e2e harness at /api/heroes).
@Injectable()
class HeroService {
  final HttpClient _http = inject<HttpClient>(HttpClient);

  Stream<List<Hero>> list([String query = '']) => _http
      .get<Object?>(query.isEmpty ? '/api/heroes' : '/api/heroes?q=${Uri.encodeQueryComponent(query)}')
      .map((json) => [for (final h in json! as List<Object?>) Hero.fromJson(h)]);

  Stream<Hero> get(String id) => _http.get<Object?>('/api/heroes/$id').map(Hero.fromJson);

  Stream<Hero> rename(int id, String name) => _http.put<Object?>('/api/heroes/$id', {'name': name}).map(Hero.fromJson);
}

/// Whether the user is logged in (the admin route's guard reads it).
@Injectable()
class AuthService {
  final loggedIn = signal(false);
}
