import 'package:ngx_next/core.dart';

import 'heroes.dart';

/// Loaded lazily (routes.dart imports its generated library `deferred as`):
/// dart2js puts it into its own part file.
@Component(
  selector: 'app-admin',
  template: '''
<h1>Admin</h1>
<p id="admin-info">Admin area: {{ count() }} heroes managed.</p>
''',
)
class Admin {
  final count = signal(0);

  Admin() {
    inject<HeroService>(HeroService).list().listen((l) => count.set(l.length));
  }
}
