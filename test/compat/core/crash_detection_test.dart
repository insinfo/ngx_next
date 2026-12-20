// ngdart's handling of errors during change detection (its
// `ChangeDetectionHost`): a tick stops checking the view that threw, for good.
import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'crash_detection_test.ngx.dart';

@Component(selector: 'child-cmp', template: '{{ value }}')
class ChildCmp {
  ChildCmp(this.changeDetector);
  final ChangeDetectorRef changeDetector;
  bool fails = false;
  int count = 0;
  int reads = 0;
  String get value {
    reads++;
    if (fails) throw StateError('child');
    return 'child $count';
  }
}

@Component(selector: 'parent-cmp', template: '<child-cmp></child-cmp><p>{{ count }}</p>', directives: [ChildCmp])
class ParentCmp {
  @ViewChild(ChildCmp)
  ChildCmp? child;
  int count = 0;
}

void main() {
  late ComponentFixture<ParentCmp> fixture;
  late ParentCmp parent;
  late ChildCmp child;

  /// The errors reported by a tick of the application.
  List<Object> tick() {
    try {
      TestBed.tick();
      return const [];
    } catch (error) {
      return [error];
    }
  }

  setUp(() {
    fixture = TestBed.createComponent(ParentCmpNgDef)
      ..autoDetectChanges()
      ..detectChanges();
    parent = fixture.componentInstance;
    child = parent.child!;
  });

  String text() => textContentOf(fixture.nativeElement);

  test('a tick disables the view that threw, not the ones around it', () {
    expect(text(), 'child 00');
    child.fails = true;
    expect(tick(), [isA<StateError>()]);
    child
      ..fails = false
      ..count = 1;
    parent.count = 1;
    expect(tick(), isEmpty);
    expect(text(), 'child 01');
  });

  test('the view stays disabled when it is reattached or checked', () {
    child.fails = true;
    tick();
    final reads = child.reads;
    child.changeDetector.reattach();
    expect(tick(), isEmpty);
    child.changeDetector.detectChanges();
    child.changeDetector.markForCheck();
    expect(tick(), isEmpty);
    expect(child.reads, reads);
  });

  test('detectChanges() outside of a tick only throws', () {
    child.fails = true;
    expect(() => child.changeDetector.detectChanges(), throwsStateError);
    expect(() => child.changeDetector.detectChanges(), throwsStateError);
    child
      ..fails = false
      ..count = 2;
    expect(tick(), isEmpty);
    expect(text(), 'child 20');
  });
}
