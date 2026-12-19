// The `transform` of `@Input` annotations: port of cases of
// angular/packages/core/test/acceptance/directive_spec.ts ("input
// transforms").
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';
import 'directives.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  test('transforms static attributes and bindings', () {
    final fixture = TestBed.createComponent(AppCmpNgDef)..detectChanges();
    final dir = fixture.componentInstance.dir()!;
    expect((dir.value, dir.disabled, dir.size), ('A', true, 1));
    expect(fixture.componentInstance.child()!.count, 3);
    fixture.componentInstance.text.set('b');
    fixture.componentInstance.size.set(2);
    fixture.detectChanges();
    expect((dir.value, dir.size), ('B', 2));
  });

  test('records the transformed values for ngOnChanges', () {
    final fixture = TestBed.createComponent(AppCmpNgDef)..detectChanges();
    final dir = fixture.componentInstance.dir()!;
    expect(dir.changes, unorderedEquals(['disabled: null -> true', 'value: null -> A', 'size: null -> 1']));
    dir.changes.clear();
    fixture.componentInstance.text.set('b');
    fixture.detectChanges();
    expect(dir.changes, ['value: A -> B']);
  });

  test('transforms the inputs of host directives', () {
    final fixture = TestBed.createComponent(AppCmpNgDef)..detectChanges();
    expect(fixture.componentInstance.host()!.name, 'A');
  });

  test('transforms the values of setInput', () {
    final fixture = TestBed.createComponent(ChildCmpNgDef);
    fixture.componentRef.setInput('count', '4');
    fixture.componentRef.setInput('name', 'x');
    fixture.detectChanges();
    final child = fixture.componentInstance;
    expect(child.count, 4);
    expect(fixture.injector.get<HostUpper>(HostUpper).name, 'X');
    fixture.componentRef.setInput('count', '5');
    fixture.detectChanges();
    expect(child.changes, ['count: null -> 4', 'count: 4 -> 5']);
  });

  test('the first call of ngOnChanges has the first changes', () {
    final fixture = TestBed.createComponent(ChildCmpNgDef)..detectChanges();
    final child = fixture.componentInstance;
    expect(child.changes, isEmpty);
    fixture.componentRef.setInput('count', '4');
    fixture.detectChanges();
    fixture.componentRef.setInput('label', 'l');
    fixture.detectChanges();
    expect(child.firstChanges, [true, false]);
  });

  test('transforms the values of inputBinding', () {
    final fixture = TestBed.createComponent(ChildCmpNgDef, bindings: [inputBinding('count', () => '6')])
      ..detectChanges();
    expect(fixture.componentInstance.count, 6);
  });

  test('inputs are read by public name', () {
    final ref = TestBed.createComponent(ChildCmpNgDef).componentRef;
    ref.setInput('count', '7');
    ref.setInput('label', 'l');
    expect(ref.readInput('count'), 7);
    expect(ref.readInput('label'), 'l');
    expect(ref.readInput('writeOnly'), isNull);
    expect(ref.readInput('unknown'), isNull);
  });

  test('reflectComponentType gives the transforms', () {
    final inputs = {for (final i in reflectComponentType(ChildCmpNgDef).inputs) i.templateName: i};
    expect(inputs['count']!.transform!('8'), 8);
    expect(inputs['label']!.transform, isNull);
  });
}
