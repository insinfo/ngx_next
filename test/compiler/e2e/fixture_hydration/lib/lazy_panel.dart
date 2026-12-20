// Only used by a `@defer (hydrate ...)` block of app.dart, so its generated
// library is imported `deferred as`: the server loads it before rendering
// the block, the client before hydrating it.
import 'package:ngx_next/core.dart';

@Component(selector: 'lazy-panel', changeDetection: ChangeDetectionStrategy.eager, template: '<span class="lazy-panel">panel {{ n }}</span>')
class LazyPanel {
  @Input()
  int n = 0;
}
