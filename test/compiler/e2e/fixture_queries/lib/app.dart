import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart';

import 'tabs.dart';

@Component(
  selector: 'app-root',
  imports: [Item, Tabs],
  template: '''
<input #first value="a"><input #second value="b">
<span item="s1" #it="item"></span>
@if (show()) {<span item="s2"></span>}
@for (n of names(); track n) {<span [item]="n"></span>}
<x-tabs>
  <span item="t1"></span>
  <ng-container><span item="t2"></span></ng-container>
  <div #marker><span item="nested"></span></div>
  @if (show()) {<span item="t3"></span>}
</x-tabs>
<ng-template #tpl let-v><b>{{ v }}</b></ng-template>
<div #host></div>
''',
)
class App implements OnInit, AfterViewInit {
  final show = signal(true);
  final names = signal(<String>['x', 'y']);

  final inputs = viewChildren<ElementRef<Object>>('first, second');
  final firstInput = viewChild<ElementRef<Object>>('first');
  final items = viewChildren<Item>(Item);
  final tabs = viewChild.required<Tabs>(Tabs);
  final named = viewChild<Item>('it');
  final missing = viewChild<Item>('nope');

  @ViewChildren(Item)
  QueryList<Item>? itemList;

  @ViewChild('tpl')
  TemplateRef<Object?>? tpl;

  @ViewChild('host', read: ViewContainerRef)
  ViewContainerRef? vcr;

  @ViewChild('it', static: true)
  Item? staticItem;

  @ViewChild('it', read: ElementRef)
  ElementRef<SElement>? itEl;

  String atInit = '';
  String atViewInit = '';
  int changes = 0;

  @override
  void ngOnInit() {
    atInit = 'static=${staticItem?.name()} dynamic=${itemList == null}';
  }

  @override
  void ngAfterViewInit() {
    atViewInit = 'items=${itemList!.length}';
    itemList!.changes.listen((_) => changes++);
  }

  String report() {
    String names(Iterable<Item> l) => l.map((i) => i.name()).join(',');
    String value(ElementRef<Object> e) => (e.nativeElement as SElement).getAttribute('value') ?? '?';
    final t = tabs();
    return [
      'inputs: ${inputs().map(value).join(',')}',
      'first: ${firstInput() == null ? '-' : value(firstInput()!)}',
      'items: ${names(items())}',
      'itemList: ${names(itemList!)}',
      'named: ${named()?.name()}',
      'missing: ${missing()}',
      'tabs: ${names(t.tabs())}',
      'deep: ${names(t.deep())}',
      'firstTab: ${t.firstTab()?.name()}',
      'marker: ${(t.marker()?.nativeElement as SElement?)?.tagName}',
      'all: ${names(t.all!)}',
      'firstItem: ${t.firstItem?.name()}',
      'contentInit: ${t.atContentInit}',
      'init: $atInit',
      'viewInit: $atViewInit',
      'itEl: ${itEl?.nativeElement.getAttribute('item')}',
      'tpl: ${tpl != null} vcr: ${vcr != null}',
      'changes: $changes',
    ].join('\n');
  }
}
