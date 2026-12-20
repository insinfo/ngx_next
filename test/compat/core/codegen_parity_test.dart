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

  final firsts = <String?>[];

  @ContentChild(Item)
  set firstItem(Item? value) => firsts.add(value?.item);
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

// ----- matching and projection -----

final created = <String>[];

@Directive(selector: '[pre^=ab]')
class PrefixDirective {
  PrefixDirective() {
    created.add('prefix');
  }
}

@Directive(selector: '[list~=b]:not([end\$=z])')
class ListDirective {
  ListDirective() {
    created.add('list');
  }
}

@Directive(selector: '[first]')
class FirstDirective implements OnInit {
  FirstDirective() {
    created.add('first');
  }

  @override
  void ngOnInit() => created.add('first init');
}

@Component(
  selector: 'slots-comp',
  template: '<header><ng-content select="[h]"></ng-content></header><ng-content></ng-content>',
)
class SlotsComp implements OnInit {
  SlotsComp() {
    created.add('component');
  }

  @override
  void ngOnInit() => created.add('component init');
}

@Directive(selector: '[last]')
class LastDirective implements OnInit {
  LastDirective() {
    created.add('last');
  }

  @override
  void ngOnInit() => created.add('last init');
}

@Component(
  selector: 'matching-comp',
  template: '''
<i pre="abc"></i><i pre="b"></i><i list="a b"></i><i list="b" end="xyz"></i><i list="ab"></i>
<slots-comp last first>a<ng-container><b h>h</b><ng-container><i>i</i><u h>u</u></ng-container></ng-container></slots-comp>
''',
  directives: [PrefixDirective, ListDirective, FirstDirective, SlotsComp, LastDirective],
)
class MatchingComp {}

@Component(
  selector: 'null-urls',
  template: '<iframe [src]="url"></iframe><a [href]="url"></a><img [src]="url"><b [innerHTML]="url"></b>',
)
class NullUrls {
  String? url;
}

// ----- pipes -----

@Pipe('shared')
class SharedPipe {
  SharedPipe() {
    count++;
  }

  static int count = 0;

  Object? transform(Object? value, [Object? other]) => '$value$other';
}

@Component(
  selector: 'shared-pipes',
  template: r'{{ $pipe.shared(1) }}{{ $pipe.shared(1, 2) }}<i *ngIf="show">{{ $pipe.shared(3) }}</i>',
  directives: [NgIf],
  pipes: [SharedPipe],
)
class SharedPipes {
  bool show = true;
}

// ----- providers -----

const letters = MultiToken<String>('letters');
const letter = OpaqueToken<String>('letter');
const viewOnly = OpaqueToken<String>('viewOnly');

@Directive(selector: '[reads-providers]')
class ReadsProviders {
  ReadsProviders(@Optional() @letter String? one, @Optional() @letters List<String>? all,
      @Optional() @viewOnly String? private, @Optional() @Host() @letter String? host, @Optional() BothProvidersHost? parent)
      : seen = '$one $all $private $host ${parent != null}';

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

@Directive(selector: '[unmatched]')
class UnmatchedQuery {
  @ContentChild(Item)
  Item? item = Item();

  @ContentChildren(Item)
  List<Item>? items;
}

@Component(
  selector: 'unmatched-queries',
  template: '<div unmatched></div><div unmatched><i *ngIf="show" item="1"></i></div>',
  directives: [NgIf, Item, UnmatchedQuery],
)
class UnmatchedQueries {
  bool show = false;

  @ViewChildren(UnmatchedQuery)
  List<UnmatchedQuery>? queries;

  @ViewChild('none')
  Object? none = 'initial';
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
    // Its first result is never in a template: it is set once, before the
    // inputs.
    expect(queries.firsts, [null]);
  });

  test('a single query that no node can match keeps the initial value', () {
    final f = TestBed.createComponent(UnmatchedQueriesNgDef)..detectChanges();
    final c = f.componentInstance;
    expect(c.none, 'initial');
    expect([for (final q in c.queries!) q.item != null], [true, false]);
    expect([for (final q in c.queries!) q.items], [isEmpty, isEmpty]);
  });

  test('a view provider replaces the provider of the same token, and is public', () {
    final host = (TestBed.createComponent(BothProvidersHostNgDef)..detectChanges()).componentInstance;
    expect(host.component!.view!.seen, 'b [a, b] v b false');
    expect(host.content!.seen, 'b [a, b] null b false');
  });

  test('directives are matched with the attribute operators, and created in the order of the list', () {
    created.clear();
    final html = outerHtmlOf((TestBed.createComponent(MatchingCompNgDef)..detectChanges()).nativeElement);
    expect(created,
        ['prefix', 'list', 'first', 'component', 'last', 'first init', 'component init', 'last init']);
    expect(html, contains('<header><b h="">h</b><u h="">u</u></header>a<i>i</i>'.replaceAll('"', '"')));
  });

  test('URLs and HTML that start as null are not written', () {
    final f = TestBed.createComponent(NullUrlsNgDef)..detectChanges();
    expect(outerHtmlOf(f.nativeElement), allOf(isNot(contains('src')), isNot(contains('href'))));
    f.componentInstance.url = 'javascript:1';
    expect(f.detectChanges, throwsA(anything));
  });

  test('the expressions of a component share its pure pipes', () {
    SharedPipe.count = 0;
    final f = TestBed.createComponent(SharedPipesNgDef)..detectChanges();
    expect(textContentOf(f.nativeElement), '1null123null');
    expect(SharedPipe.count, 1);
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
