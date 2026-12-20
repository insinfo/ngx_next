// AngularDart's `directiveTypes:` (ngdart's `Typed`, and the lookup of
// ngcompiler's `CompileView.lookupTypeArgumentsOf`).
//
// `Typed<Foo>.of([...])` names the raw type.
// ignore_for_file: strict_raw_type
import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/compat/ngdart/angular.dart' as ng;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'directive_types_test.ngx.dart';

/// No input gives its type argument.
@Component(selector: 'generic', template: '{{ type }}')
class Generic<T> {
  Type get type => T;
}

@Component(selector: 'pair', template: '<ng-content></ng-content>')
class Pair<A, B extends Object> {
  @Input()
  A? value;
  (Type, Type) get types => (A, B);
}

@Directive(selector: '[mark]', exportAs: 'mark')
class Mark<T extends num> {
  Type get type => T;
}

@Component(
  selector: 'flow',
  template: '''
<generic #plain></generic>
<generic *ngIf="true" #nested></generic>
<generic #named></generic>
''',
  directives: [Generic, NgIf],
  directiveTypes: [
    Typed<Generic>.of([#T]),
    Typed<Generic>.of([
      Typed<Map>.of([
        String,
        Typed<List>.of([#T]),
      ]),
    ], on: 'named'),
  ],
)
class Flow<T> {
  @ViewChild('plain')
  Generic<Object?>? plain;
  @ViewChild('nested')
  Generic<Object?>? nested;
  @ViewChild('named')
  Generic<Object?>? named;
}

@Component(
  selector: 'typed-host',
  template: '''
<generic #first></generic>
<generic #indexed></generic>
<pair #pair [value]="1"></pair>
<p mark #mark="mark"></p>
<flow #flow></flow>
''',
  directives: [Generic, Pair, Mark, Flow],
  directiveTypes: [
    Typed<Generic<String>>(),
    Typed<Generic<bool>>(),
    Typed<Generic<int>>(on: 'indexed'),
    // Not what its input would give.
    ng.Typed<Pair<num, List<int>>>(),
    Typed<Mark<double>>(),
    Typed<Flow<DateTime>>(),
  ],
)
class TypedHost {
  @ViewChild('first')
  Generic<Object?>? first;
  @ViewChild('indexed')
  Generic<Object?>? indexed;
  @ViewChild('pair')
  Pair<Object?, Object>? pair;
  @ViewChild('mark')
  Mark<num>? mark;
  @ViewChild('flow')
  Flow<Object?>? flow;
}

@Component(
  selector: 'untyped-host',
  template: '<generic #first></generic><pair #pair [value]="1"></pair>',
  directives: [Generic, Pair],
)
class UntypedHost {
  @ViewChild('first')
  Generic<Object?>? first;
  @ViewChild('pair')
  Pair<Object?, Object>? pair;
}

void main() {
  test('give the type arguments of generic directives', () {
    final host = (TestBed.createComponent(TypedHostNgDef)..detectChanges()).componentInstance;
    expect(host.first!.type, String);
    expect(host.pair!.types, (num, List<int>));
    expect(host.pair!.value, 1);
    expect(host.mark!.type, double);
  });

  test('an entry naming the reference of the element comes first', () {
    final host = (TestBed.createComponent(TypedHostNgDef)..detectChanges()).componentInstance;
    expect(host.indexed!.type, int);
  });

  test('flow the type parameters of the component', () {
    final flow = (TestBed.createComponent(TypedHostNgDef)..detectChanges()).componentInstance.flow!;
    expect(flow.plain!.type, DateTime);
    expect(flow.nested!.type, DateTime);
    expect(flow.named!.type, Map<String, List<DateTime>>);
  });

  test('without them the inputs, then the bounds, give the type arguments', () {
    final host = (TestBed.createComponent(UntypedHostNgDef)..detectChanges()).componentInstance;
    expect(host.first!.type, dynamic);
    expect(host.pair!.types, (int, Object));
  });
}
