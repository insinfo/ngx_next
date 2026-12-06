// Only used by a prefetched `@defer` block of app.dart: loaded by its
// prefetch trigger, rendered by its main trigger.
import 'package:ngx_next/core.dart';

@Component(selector: 'lazy-gauge', template: '<u>lazy-gauge-marker</u>')
class LazyGauge {}
