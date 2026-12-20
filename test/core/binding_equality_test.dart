// Dart values that are another object on every read, although they are the
// same for the language: the stream of a controller and the tear-off of a
// method. JS code reads the same reference.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'binding_equality_test.ngx.dart';

@Component(selector: 'eq-child', template: '{{ read() }}')
class EqChild {
  EqChild() {
    effect((onCleanup) {
      source();
      callback();
      runs++;
    });
  }

  final source = input<Stream<int>?>(null);
  final callback = input<int Function(int)?>(null);
  int runs = 0;
  int checks = 0;
  int sets = 0;

  @Input()
  set plain(Stream<int>? value) => sets++;

  String read() {
    checks++;
    return '';
  }
}

@Component(
  selector: 'eq-parent',
  template: '<eq-child [source]="controller.stream" [callback]="helper.twice" [plain]="controller.stream" />',
  imports: [EqChild],
  changeDetection: ChangeDetectionStrategy.eager,
)
class EqParent {
  var controller = StreamController<int>.broadcast();
  var helper = Helper();
}

class Helper {
  int twice(int x) => x * 2;
}

void main() {
  test('an equal stream or tear-off does not set the inputs again', () {
    final fixture = TestBed.createComponent(EqParentNgDef)..detectChanges();
    final child = fixture.debugElement.query(By.directive(EqChild))!.componentInstance as EqChild;
    expect((child.runs, child.sets), (1, 1));
    fixture.detectChanges();
    fixture.detectChanges();
    expect((child.runs, child.sets), (1, 1));

    fixture.componentInstance.controller = StreamController<int>.broadcast();
    fixture.detectChanges();
    expect((child.runs, child.sets), (2, 2));
    fixture.componentInstance.helper = Helper();
    fixture.detectChanges();
    expect((child.runs, child.sets), (3, 2));
  });

  test('a signal does not change for an equal stream, tear-off or record', () {
    final controller = StreamController<int>();
    final helper = Helper();
    for (final read in <Object Function()>[() => controller.stream, () => helper.twice, () => (1, 'a')]) {
      var runs = 0;
      final source = signal<Object>(read());
      final derived = computed(() {
        runs++;
        return source();
      });
      derived();
      source.set(read());
      derived();
      expect(runs, 1);
      source.set(Object());
      derived();
      expect(runs, 2);
    }
  });
}
