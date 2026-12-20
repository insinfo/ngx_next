// The key events of AngularDart templates and host listeners: ngdart
// 8.0.0-dev.4 (lib/src/runtime/dom_events.dart) finds the key by its code.
@TestOn('vm')
library;

import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/src/testing/debug_element.dart' show activeTestRenderer;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'key_events_test.ngx.dart';

@Directive(selector: '[key-dir]')
class KeyDir {
  final log = <String>[];

  @HostListener('keyup.esc')
  void onEscape() => log.add('escape');
}

@Component(
  selector: 'key-comp',
  template: '''
<input key-dir (keydown.alt.a)="log.add('alt a')" (keydown.a)="log.add('a')" (keydown.dot)="log.add('dot')"
    (keydown.enter)="log.add('enter')" (keydown.1)="log.add('1')"
    (keydown.ctrl.shift.tab)="log.add('shift tab')">
''',
  directives: [KeyDir],
)
class KeyComp {
  final log = <String>[];

  @ViewChild(KeyDir)
  KeyDir? dir;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  late ComponentFixture<KeyComp> f;
  late Object input;
  setUp(() {
    f = TestBed.createComponent(KeyCompNgDef)..detectChanges();
    input = querySelector(f.nativeElement, 'input')!;
  });

  List<String> press(String key, int keyCode, {bool alt = false, bool shift = false, String type = 'keydown'}) {
    f.componentInstance.log.clear();
    activeTestRenderer.dispatchEvent(input, TestDomEvent(type, key: key, keyCode: keyCode, altKey: alt, shiftKey: shift));
    return f.componentInstance.log;
  }

  test('do not depend on the layout nor on the modifiers', () {
    expect(press('å', 65, alt: true), ['alt a']);
    expect(press('ф', 65), ['a']);
    expect(press('Enter', 13), ['enter']);
    expect(press(',', 110), ['dot']);
    expect(press('1', 97), ['1']);
    expect(press('b', 66), isEmpty);
  });

  test('take the key of the events without a code', () {
    expect(press('a', 0), ['a']);
    // ngdart only names the digits of the numeric keypad, and its dot.
    expect(press('1', 49), isEmpty);
    expect(press('.', 190), isEmpty);
  });

  test('ignore the modifiers that ngdart does not know', () {
    expect(press('Tab', 9, shift: true), ['shift tab']);
    expect(press('Tab', 9), isEmpty);
  });

  test('of host listeners and triggerEventHandler', () {
    press('Esc', 27, type: 'keyup');
    expect(f.componentInstance.dir!.log, ['escape']);
    f.debugElement.query(By.css('input'))!.triggerEventHandler('keydown.enter');
    expect(f.componentInstance.log, ['enter']);
  });
}
