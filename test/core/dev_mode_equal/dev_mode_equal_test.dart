// The dev-mode check of a binding (checkNoChanges) compares with Angular's
// `devModeEqual`: list-like values are equal when their items are, and two
// non-list objects are always equal. Only a different primitive (or list
// items) is an ExpressionChangedAfterItHasBeenCheckedError (Angular's
// `bindingUpdated`, render3/bindings.ts). Found by the e2e pilot of an
// AngularDart application (a whole page failed in dev mode).
library;

import 'package:ngx_next/runtime.dart' as ngx;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  tearDown(TestBed.resetTestingModule);

  test('a new but equal list or object is not a dev-mode change', () {
    final fixture = TestBed.createComponent(DmeAppNgDef);
    expect(fixture.detectChanges, returnsNormally);
    expect(textContentOf(fixture.nativeElement), '30');
  });

  test('a list with different items is a dev-mode change', () {
    final fixture = TestBed.createComponent(DmeChangingNgDef)..detectChanges(false);
    expect(
        fixture.checkNoChanges,
        throwsA(isA<ngx.ExpressionChangedAfterItHasBeenCheckedError>()
            .having((e) => e.toString(), 'message', contains("Previous value for 'items': '[1]'. Current value: '[2]'"))));
  });

  group('devModeEqual', () {
    test('compares iterables by their items, recursively', () {
      expect(ngx.devModeEqual([1, 2], [1, 2]), isTrue);
      expect(ngx.devModeEqual([1, 2], {1, 2}), isTrue);
      expect(ngx.devModeEqual([1, 2], [1, 3]), isFalse);
      expect(ngx.devModeEqual([1, 2], [1]), isFalse);
      expect(ngx.devModeEqual([1], [1, 2]), isFalse);
      expect(ngx.devModeEqual(<Object>[], <Object>[]), isTrue);
      expect(ngx.devModeEqual([
        [1],
        ['a']
      ], [
        [1],
        ['a']
      ]), isTrue);
      expect(ngx.devModeEqual([
        [1]
      ], [
        [2]
      ]), isFalse);
      // Objects in lists are equal.
      expect(ngx.devModeEqual([Object()], [Object()]), isTrue);
    });

    test('two non-iterable objects are equal', () {
      expect(ngx.devModeEqual(Object(), Object()), isTrue);
      expect(ngx.devModeEqual({'a': 1}, {'a': 2}), isTrue);
      expect(ngx.devModeEqual(() {}, Object()), isTrue);
    });

    test('an iterable and another object are not equal', () {
      expect(ngx.devModeEqual([1], Object()), isFalse);
      expect(ngx.devModeEqual(Object(), [1]), isFalse);
      expect(ngx.devModeEqual({'a': 1}, [1]), isFalse);
    });

    test('compares primitives by value', () {
      expect(ngx.devModeEqual('a', 'a'), isTrue);
      expect(ngx.devModeEqual('a', 'b'), isFalse);
      expect(ngx.devModeEqual(1, 1.0), isTrue);
      expect(ngx.devModeEqual(double.nan, double.nan), isTrue);
      expect(ngx.devModeEqual(true, false), isFalse);
      expect(ngx.devModeEqual(null, null), isTrue);
      expect(ngx.devModeEqual(null, Object()), isFalse);
      expect(ngx.devModeEqual('a', Object()), isFalse);
      expect(ngx.devModeEqual(1, [1]), isFalse);
    });
  });
}
