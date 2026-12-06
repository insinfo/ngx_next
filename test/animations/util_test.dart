// Port of angular/packages/animations/test/util_spec.ts.
import 'dart:async';

import 'package:test/test.dart';

void main() {
  group('util', () {
    test('should schedule a microtask and not call an async timeout', () {
      final done = Completer<void>();
      var count = 0;
      scheduleMicrotask(() => count++);

      expect(count, 0);
      scheduleMicrotask(() {
        expect(count, 1);
        done.complete();
      });
      expect(count, 0);
      return done.future;
    });
  });
}
