// The core directives of AngularDart in templates (ngdart's
// test/common/directives/ng_switch_test.dart and ng_template_outlet_test.dart).
import 'dart:async';

import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'directives_test.ngx.dart';

@Component(
  selector: 'switch-comp',
  template: '''
<ul [ngSwitch]="value">
  <li *ngSwitchCase="'a'">case a</li>
  <li *ngSwitchWhen="'b'">when b</li>
  <template ngSwitchCase="c"><li>attribute c</li></template>
  <template [ngSwitchWhen]="own"><li>own</li></template>
  <li *ngSwitchDefault>default</li>
</ul>
''',
  directives: [coreDirectives],
)
class SwitchComp {
  Object? value;
  Object? own = 'd';
}

@Component(
  selector: 'outlet-comp',
  template: '''
<template #tpl let-value let-name="name">{{ value }}/{{ name }}</template>
<p><template [ngTemplateOutlet]="tpl" [ngTemplateOutletContext]="context"></template></p>
<b><template [ngTemplateOutlet]="tpl" [ngTemplateOutletValue]="value"></template></b>
''',
  directives: [coreDirectives],
)
class OutletComp {
  Map<String, Object?> context = {r'$implicit': 1, 'name': 'n'};
  Object? value = 'v';
}

@Component(
  selector: 'for-comp',
  template: '''
<template #tpl let-item let-i="index">{{ i }}{{ item }},</template>
<template ngFor [ngForOf]="items" [ngForTemplate]="tpl"></template>
''',
  directives: [coreDirectives],
)
class ForComp {
  List<String> items = ['a', 'b'];
}

@Component(
  selector: 'stream-comp',
  template: r'<i>{{ $pipe.async(controller.stream) }}</i>',
  pipes: [commonPipes],
)
class StreamComp {
  final controller = StreamController<int>();
}

void main() {
  test('NgSwitch takes ngSwitchWhen and ngSwitchCase', () {
    final fixture = TestBed.createComponent(SwitchCompNgDef);
    String shown(Object? value) {
      fixture.componentInstance.value = value;
      fixture.detectChanges();
      return textContentOf(querySelector(fixture.nativeElement, 'ul')!).trim();
    }

    expect(shown(null), 'default');
    expect(shown('a'), 'case a');
    expect(shown('b'), 'when b');
    expect(shown('c'), 'attribute c');
    expect(shown('d'), 'own');
    fixture.componentInstance.own = 'e';
    expect(shown('d'), 'default');
    expect(shown('e'), 'own');
  });

  test('NgTemplateOutlet takes a context or a value', () {
    final fixture = TestBed.createComponent(OutletCompNgDef)..detectChanges();
    String text(String tag) => textContentOf(querySelector(fixture.nativeElement, tag)!);
    expect((text('p'), text('b')), ('1/n', 'v/'));
    // The same map: its values are read on every check.
    fixture.componentInstance
      ..context['name'] = 'm'
      ..value = 'w';
    fixture.detectChanges();
    expect((text('p'), text('b')), ('1/m', 'w/'));
  });

  test('NgFor takes a template', () {
    final fixture = TestBed.createComponent(ForCompNgDef)..detectChanges();
    expect(textContentOf(fixture.nativeElement).trim(), '0a,1b,');
  });

  test('the async pipe takes the stream of a controller', () async {
    final fixture = TestBed.createComponent(StreamCompNgDef)..detectChanges();
    fixture.componentInstance.controller.add(5);
    await Future<void>.delayed(Duration.zero);
    fixture.detectChanges();
    expect(textContentOf(fixture.nativeElement), '5');
  });
}
