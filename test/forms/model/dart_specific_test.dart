// Model behaviour that the upstream specs only exercise implicitly, kept
// from the former model smoke test.
@TestOn('vm')
library;

import 'package:ngx_next/forms.dart';
import 'package:test/test.dart';

void main() {
  group('Dart port specifics', () {
    test('valueChanges is re-entrant (RxJS Subject semantics)', () {
      final c = FormControl<int>(0);
      final log = <Object?>[];
      c.valueChanges.listen((v) {
        log.add(v);
        if (v < 3) c.setValue(v + 1);
      });
      c.setValue(1);
      expect(log, [1, 2, 3]);
    });

    test('a non-nullable type argument behaves like nonNullable: true', () {
      final nn = FormControl('x');
      nn.setValue('y');
      nn.reset();
      expect(nn.value, 'x');

      final nullable = FormControl<String?>('x');
      nullable.reset();
      expect(nullable.value, isNull);
    });

    test('FormBuilder builds controls from configs', () {
      final fb = FormBuilder();
      final g = fb.group({
        'n': ['', Validators.required],
        'm': fb.array([1, 2]),
      });
      expect(g.invalid, isTrue);
      expect(g.value, {
        'n': '',
        'm': [1, 2],
      });
      final nn = fb.nonNullable.control<String>('v');
      nn.setValue('w');
      nn.reset();
      expect(nn.value, 'v');
    });
  });
}
