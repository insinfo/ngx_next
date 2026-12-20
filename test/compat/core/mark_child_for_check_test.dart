// ngdart's `ChangeDetectorRef.markChildForCheck`, with the children of the
// four kinds of queries.
import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'mark_child_for_check_test.ngx.dart';
import 'v22_components.dart';

abstract class HasText {
  String text = 'old';
}

@Component(selector: 'push-child', template: '{{ text }},', changeDetection: ChangeDetectionStrategy.onPush)
class PushChild extends HasText {}

@Component(selector: 'default-child', template: '{{ text }},')
class DefaultChild extends HasText {}

@Directive(selector: '[mark]')
class MarkDirective {}

@Component(selector: 'host-comp', template: '<ng-content></ng-content>', changeDetection: ChangeDetectionStrategy.onPush)
class HostComp {
  HostComp(this.ref);
  final ChangeDetectorRef ref;

  @ContentChild(PushChild)
  PushChild? first;
  @ContentChildren(PushChild)
  List<PushChild>? all;
}

@Component(
  selector: 'mark-comp',
  template: '''
<p><push-child #one></push-child><push-child></push-child></p>
<b><host-comp><push-child></push-child><push-child *ngIf="true"></push-child></host-comp></b>
<i><default-child></default-child></i>
<u mark></u>
<s><v22-push></v22-push></s>
''',
  directives: [PushChild, DefaultChild, HostComp, MarkDirective, NgIf, V22Push],
)
class MarkComp {
  MarkComp(this.ref);
  final ChangeDetectorRef ref;

  @ViewChild('one')
  PushChild? one;
  @ViewChildren(PushChild)
  List<PushChild>? children;
  @ViewChild(DefaultChild)
  DefaultChild? eager;
  @ViewChild(HostComp)
  HostComp? host;
  @ViewChild(MarkDirective)
  MarkDirective? directive;
  @ViewChild(V22Push)
  V22Push? v22;
}

void main() {
  late ComponentFixture<MarkComp> fixture;
  late MarkComp comp;
  setUp(() {
    fixture = TestBed.createComponent(MarkCompNgDef)..detectChanges();
    comp = fixture.componentInstance;
  });
  String text(String tag) {
    fixture.detectChanges();
    return textContentOf(querySelector(fixture.nativeElement, tag)!).replaceAll(RegExp(r'\s'), '');
  }

  test('the children of a view', () {
    comp.one!.text = 'new';
    expect(text('p'), 'old,old,', reason: 'OnPush, not marked');
    comp.ref.markChildForCheck(comp.one!);
    expect(text('p'), 'new,old,');
    for (final child in comp.children!) {
      child.text = 'all';
      comp.ref.markChildForCheck(child);
    }
    expect(text('p'), 'all,all,');
  });

  test('the content of an OnPush component, in embedded views too', () {
    final host = comp.host!;
    expect(host.all, hasLength(2));
    host.first!.text = 'first';
    expect(text('b'), 'old,old,');
    host.ref.markChildForCheck(host.first!);
    expect(text('b'), 'first,old,');
    host.all!.last.text = 'last';
    host.ref.markChildForCheck(host.all!.last);
    expect(text('b'), 'first,last,');
  });

  test('a component of the Angular dialect', () {
    comp.v22!.text = 'new';
    expect(text('s'), 'old,');
    comp.ref.markChildForCheck(comp.v22!);
    expect(text('s'), 'new,');
  });

  test('does nothing for other objects', () {
    for (final other in <Object>[comp.eager!, comp.directive!, comp, Object(), 'text', 1, true, (1, 2)]) {
      expect(() => comp.ref.markChildForCheck(other), returnsNormally);
    }
    comp.eager!.text = 'new';
    expect(text('i'), 'new,');
  });
}
