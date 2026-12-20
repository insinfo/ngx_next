import 'package:ngx_next/core.dart';

@Component(selector: 'dme-child', changeDetection: ChangeDetectionStrategy.eager, template: '{{ items.length }}')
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
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<dme-child id="list" [items]="items"></dme-child><dme-child id="object" [options]="options"></dme-child>',
)
class DmeApp {
  List<int> get items => [1, 2, 3];
  Options get options => Options(1);
}

/// A binding returning a list whose items change on every evaluation.
@Component(
  selector: 'dme-changing',
  imports: [DmeChild],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<dme-child [items]="items"></dme-child>',
)
class DmeChanging {
  int _n = 0;
  List<int> get items => [++_n];
}
