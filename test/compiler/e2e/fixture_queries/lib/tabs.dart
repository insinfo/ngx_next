import 'package:ngx_next/core.dart';

@Directive(selector: '[item]', exportAs: 'item')
class Item {
  final name = input('', alias: 'item');
}

/// Content queries: signal and decorator, direct children and descendants.
@Component(
  selector: 'x-tabs',
  template: '<ng-content></ng-content><p class="count">{{ tabs().length }}/{{ deep().length }}</p>',
)
class Tabs implements AfterContentInit {
  final tabs = contentChildren<Item>(Item);
  final deep = contentChildren<Item>(Item, descendants: true);
  final firstTab = contentChild<Item>(Item);
  final marker = contentChild<ElementRef<Object>>('marker');

  @ContentChildren(Item, descendants: true)
  QueryList<Item>? all;

  @ContentChild(Item)
  Item? firstItem;

  String atContentInit = '';

  @override
  void ngAfterContentInit() {
    atContentInit = all!.map((i) => i.name()).join(',');
  }
}
