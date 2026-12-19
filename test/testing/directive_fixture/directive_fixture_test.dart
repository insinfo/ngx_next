// TestBed.createDirective and DirectiveFixture.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);
  setUp(log.clear);

  String tagOf(AbstractFixture<Object?> fixture) => (fixture.nativeElement as SElement).nodeName.toLowerCase();

  test('creates a directive on an element named after its selector', () {
    final fixture = TestBed.createDirective(ElementDirNgDef);
    expect(tagOf(fixture), 'my-dir');
    expect(fixture.directiveInstance.on(), isFalse);
    expect(log, isEmpty);
    fixture.detectChanges();
    expect(log, ['init false']);
  });

  test('binds inputs and outputs, and runs host bindings', () {
    final on = signal(true);
    final events = <Object?>[];
    final fixture = TestBed.createDirective(ElementDirNgDef, bindings: [
      inputBinding('on', on.call),
      outputBinding<String>('clicked', events.add),
    ]);
    fixture.detectChanges();
    final element = fixture.nativeElement as SElement;
    expect(log, ['init true']);
    expect(element.getAttribute('class'), 'on');
    on.set(false);
    fixture.detectChanges();
    expect(element.getAttribute('class') ?? '', '');
    fixture.debugElement.triggerEventHandler('click');
    expect(events, ['x']);
  });

  test('destroys the directive with the fixture', () {
    var destroyed = false;
    final fixture = TestBed.createDirective(ElementDirNgDef)..onDestroy(() => destroyed = true);
    fixture.detectChanges();
    fixture.destroy();
    expect(destroyed, isTrue);
    expect(log, ['init false', 'destroy']);
  });

  test('takes the tag name when the selector has none or several', () {
    expect(() => TestBed.createDirective(AttrDirNgDef), throwsA(isA<StateError>()));
    expect(() => TestBed.createDirective(MultiDirNgDef), throwsA(isA<StateError>()));
    expect(tagOf(TestBed.createDirective(AttrDirNgDef, tagName: 'button')), 'button');
    expect(tagOf(TestBed.createDirective(MultiDirNgDef, tagName: 'a')), 'a');
    expect(tagOf(TestBed.createDirective(SameDirNgDef)), 'a');
  });

  test('injects the element of the fixture', () {
    final fixture = TestBed.createDirective(AttrDirNgDef, tagName: 'p');
    expect(fixture.directiveInstance.tag.nativeElement, same(fixture.nativeElement));
  });

  test('is not the last component fixture', () {
    TestBed.createDirective(ElementDirNgDef);
    expect(TestBed.getLastFixture, throwsStateError);
  });
}
