import 'package:ngx_next/core.dart';

/// Only used inside @defer blocks of app.dart: the deferred-loading code
/// splitting puts it into its own dart2js part file.
@Component(
  selector: 'app-heavy',
  template: '<div class="heavy">Heavy component loaded ({{ rows.length }} rows) @for (r of rows; track r) {<span class="cell">{{ r }}</span>}</div>',
  styles: ['.heavy { display: flex; flex-wrap: wrap; gap: 4px; } .cell { padding: 0 4px; background: #e0e7ff; border-radius: 3px; }'],
)
class Heavy {
  final rows = [for (var i = 1; i <= 12; i++) 'r$i'];
}
