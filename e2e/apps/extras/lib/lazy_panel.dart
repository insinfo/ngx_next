import 'package:ngx_next/core.dart';

/// Only used in a @defer block: split into a part file.
@Component(selector: 'app-lazy-panel', template: '<p class="lazy">lazy panel ({{ items.length }} items)</p>')
class LazyPanel {
  final items = const ['a', 'b', 'c'];
}
