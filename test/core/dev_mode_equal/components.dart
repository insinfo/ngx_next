import 'package:ngx_next/core.dart';

@Component(selector: 'dme-child', template: '{{ items.length }}')
class DmeChild {
  @Input()
  List<int> items = const [];

  @Input()
  Object? options;
}

class Options {
  Options(this.size);
  final int size;
}

/// Bindings whose expressions return a new, but equal, list or object on
/// every evaluation.
@Component(
  selector: 'dme-app',
  imports: [DmeChild],
  template: '<dme-child id="list" [items]="items"></dme-child><dme-child id="object" [options]="options"></dme-child>',
)
class DmeApp {
  List<int> get items => [1, 2, 3];
  Options get options => Options(1);
}
