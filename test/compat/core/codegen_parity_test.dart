// The code generated for AngularDart components, next to the one of ngcompiler
// 3.0.0-dev.3, where it differs from the one of Angular.
import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'codegen_parity_test.ngx.dart';

// ----- events -----

@Directive(selector: '[cancels]')
class Cancels {
  @HostListener('click')
  bool onClick() => false;
}

@Component(
  selector: 'events-comp',
  template: r'''
<a id="call" (click)="refuse($event)"></a>
<a id="tear-off" (click)="refuse"></a>
<a id="host" cancels (click)="last = $event"></a>
''',
  directives: [Cancels],
)
class EventsComp {
  dynamic last;

  bool refuse(Object? event) {
    last = event;
    return false;
  }
}

// ----- styles -----

@Component(
  selector: 'keyframes-comp',
  template: '<i class="a"></i>',
  styles: ['@keyframes spin { to { opacity: 0 } } .a { animation: spin 1s }'],
)
class KeyframesComp {}

// ----- inputs -----

@Directive(selector: '[defaults]')
class Defaults {
  @Input('defaults')
  String? label = 'initial';

  final writes = <Object?>[];

  @Input()
  set value(Object? v) => writes.add(v);
}

@Component(
  selector: 'defaults-comp',
  template: '<i [defaults]="label" [value]="value" [title]="title"></i><b [defaults]="null"></b>',
  directives: [Defaults],
)
class DefaultsComp {
  String? label;
  Object? value;
  dynamic title;

  @ViewChildren(Defaults)
  List<Defaults>? all;
}

final _log = <String>[];

@Directive(selector: '[logs]')
class Logs implements OnInit {
  Logs() {
    _log.add('create');
  }

  @Input()
  set logs(String value) => _log.add('logs $value');

  @Input()
  set other(String value) => _log.add('other $value');

  @override
  void ngOnInit() => _log.add('init');
}

@Component(
  selector: 'attributes-comp',
  template: '''<i other="o" logs="a"></i><i logs="b"></i>''',
  directives: [Logs],
)
class AttributesComp {}

// ----- classes -----

@Directive(selector: '[host-class]')
class HostClass {
  @HostBinding('class')
  String classes = 'h';
}

@Component(
  selector: 'whole-class',
  template: '<i class="s" [class]="classes"></i><b class="s" host-class></b><u class="s" [class]="none"></u>',
  directives: [HostClass],
)
class WholeClass {
  Object? classes = 'a b';
  String? none;
}

// ----- attributes -----

@Directive(selector: '[host-attributes]')
class HostAttributes {
  @HostBinding('attr.data-kind')
  static const kind = 'static';

  @HostBinding('attr.hidden.if')
  bool hidden = false;
}

@Component(
  selector: 'conditional-attributes',
  template: '<i host-attributes [attr.disabled.if]="on" [attr.readonly.if]="!on" [attr.title]="text"></i>',
  directives: [HostAttributes],
)
class ConditionalAttributes {
  bool on = true;
  String text = 'a';

  @ViewChild(HostAttributes)
  HostAttributes? host;
}

// ----- content queries -----

@Directive(selector: '[item]')
class Item {
  @Input()
  String? item;

  @override
  String toString() => '$item';
}

@Directive(selector: '[queries]', exportAs: 'queries')
class Queries {
  @ContentChildren(Item)
  List<Item>? all;

  @ContentChildren(Item, descendants: false)
  List<Item>? direct;

  @ContentChild(Item)
  Item? first;

  @ContentChildren('ref')
  List<Object>? refs;
}

@Component(
  selector: 'own-queries',
  template: '''
<div queries item="own" #ref>
  <b item="1"><i item="1.1"></i></b>
  <span><b item="2"></b></span>
  <b *ngIf="show" item="3"></b>
</div>
<template queries #template="queries" [ngIf]="show"><b item="4"></b></template>
''',
  directives: [NgIf, Item, Queries],
)
class OwnQueries {
  bool show = true;

  @ViewChild(Queries)
  Queries? queries;

  @ViewChild('template')
  Queries? ofTemplate;
}

// ----- providers -----

const letters = MultiToken<String>('letters');
const letter = OpaqueToken<String>('letter');
const viewOnly = OpaqueToken<String>('viewOnly');

@Directive(selector: '[reads-providers]')
class ReadsProviders {
  ReadsProviders(@Optional() @letter String? one, @Optional() @letters List<String>? all,
      @Optional() @viewOnly String? private)
      : seen = '$one $all $private';

  final String seen;
}

@Component(
  selector: 'both-providers',
  template: '<i reads-providers></i><ng-content></ng-content>',
  directives: [ReadsProviders],
  providers: [ValueProvider.forToken(letter, 'a'), ValueProvider.forToken(letters, 'a')],
  viewProviders: [
    ValueProvider.forToken(letter, 'b'),
    ValueProvider.forToken(letters, 'b'),
    ValueProvider.forToken(viewOnly, 'v'),
  ],
)
class BothProviders {
  @ViewChild(ReadsProviders)
  ReadsProviders? view;
}

@Component(
  selector: 'both-providers-host',
  template: '<both-providers><b reads-providers></b></both-providers>',
  directives: [BothProviders, ReadsProviders],
)
class BothProvidersHost {
  @ViewChild(BothProviders)
  BothProviders? component;

  @ViewChild(ReadsProviders)
  ReadsProviders? content;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('handlers that return false', () {
    for (final id in ['call', 'tear-off', 'host']) {
      test('do not cancel the event: $id', () {
        final f = TestBed.createComponent(EventsCompNgDef)..detectChanges();
        final notPrevented = dispatchEvent(querySelector(f.nativeElement, '#$id')!, 'click');
        expect((f.componentInstance.last != null, notPrevented), (true, true));
      });
    }
  });

  test('[class] replaces the classes of the element', () {
    final f = TestBed.createComponent(WholeClassNgDef)..detectChanges();
    String html(String tag) => outerHtmlOf(querySelector(f.nativeElement, tag)!);
    expect([html('i'), html('b'), html('u')],
        [contains('class="a b"'), contains('class="h"'), contains('class="s"')]);
    f.componentInstance.classes = ['c'];
    f.detectChanges();
    expect(html('i'), contains('class="c"'));
  });

  test('[attr.name.if] adds an empty attribute, and static members are host bindings', () {
    final f = TestBed.createComponent(ConditionalAttributesNgDef)..detectChanges();
    String html() => outerHtmlOf(querySelector(f.nativeElement, 'i')!);
    expect(html(), allOf(contains('disabled=""'), contains('title="a"'), contains('data-kind="static"')));
    expect(html(), allOf(isNot(contains('readonly')), isNot(contains('hidden')), isNot(contains('.if'))));
    f.componentInstance
      ..on = false
      ..host!.hidden = true;
    f.detectChanges();
    expect(html(), allOf(contains('readonly=""'), contains('hidden=""'), isNot(contains('disabled'))));
  });

  test('content queries select the own element, and only count the nodes with directives', () {
    final f = TestBed.createComponent(OwnQueriesNgDef)..detectChanges();
    final queries = f.componentInstance.queries!;
    expect('${queries.all}', '[own, 1, 1.1, 2, 3]');
    expect('${queries.direct}', '[own, 1, 2, 3]');
    expect('${queries.first}', 'own');
    expect(queries.refs, hasLength(1));
    expect(f.componentInstance.ofTemplate!.all, isEmpty);
    f.componentInstance.show = false;
    f.detectChanges();
    expect('${queries.all}', '[own, 1, 1.1, 2]');
  });

  test('a view provider replaces the provider of the same token, and is public', () {
    final host = (TestBed.createComponent(BothProvidersHostNgDef)..detectChanges()).componentInstance;
    expect(host.component!.view!.seen, 'b [a, b] v');
    expect(host.content!.seen, 'b [a, b] null');
  });

  test('the names of keyframes are global', () {
    final css = KeyframesCompNgDef.styles.join();
    expect(css, contains('@keyframes spin '));
    expect(css, contains('animation: spin 1s'));
  });

  group('inputs', () {
    test('a binding that starts as null is not written', () {
      final f = TestBed.createComponent(DefaultsCompNgDef)..detectChanges();
      final c = f.componentInstance;
      final [first, second] = c.all!;
      expect([first.label, second.label, first.writes], ['initial', 'initial', isEmpty]);
      c
        ..label = 'a'
        ..value = 1;
      f.detectChanges();
      c
        ..label = null
        ..value = null;
      f.detectChanges();
      expect([first.label, first.writes], [null, [1, null]]);
    });

    test('attributes are written by the first change detection, in the order of the class', () {
      _log.clear();
      final f = TestBed.createComponent(AttributesCompNgDef);
      expect(_log, ['create', 'create']);
      f.detectChanges();
      expect(_log.skip(2), ['logs a', 'other o', 'init', 'logs b', 'init']);
      f.detectChanges();
      expect(_log, hasLength(7));
    });
  });
}
