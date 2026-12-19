import 'package:ngx_next/core.dart';

import 'directives.dart';

@Component(
  selector: 'child-cmp',
  template: '{{count}}',
  hostDirectives: [HostDirective(HostUpper, inputs: ['name'])],
)
class ChildCmp implements OnChanges {
  @Input(null, false, Parsers.parse)
  int count = 0;

  @Input()
  set writeOnly(String value) {}

  final label = input<String>('label');

  final List<String> changes = [];
  final List<bool> firstChanges = [];

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    firstChanges.addAll([for (final c in changes.values) c.isFirstChange()]);
    changes.forEach((k, c) => this.changes.add('$k: ${c.previousValue} -> ${c.currentValue}'));
  }
}

@Component(
  template: '<p [upper]="text()" disabled [size]="size()"></p><child-cmp count="3" [name]="text()" />',
  imports: [UpperDir, ChildCmp],
)
class AppCmp {
  final text = signal('a');
  final size = signal<Object>('1');
  final dir = viewChild<UpperDir>(UpperDir);
  final child = viewChild<ChildCmp>(ChildCmp);
  final host = viewChild<HostUpper>(HostUpper);
}
