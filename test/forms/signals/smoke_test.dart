import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/forms/signals/signals.dart';
import 'package:test/test.dart';

void main() {
  test('smoke', () {
    final inj = Injector.create(providers: []);
    final model = signal<Map<String, Object?>>({
      'name': 'x',
      'age': 3,
      'items': [
        {'a': 1},
        {'a': 2}
      ]
    });
    final f = form(model, (p) {
      required(p['name']);
      min(p.child<int>('age'), 5);
      applyEach<Map<String, Object?>>(p['items'], (i) {
        validate(i['a'], (ctx) => ctx.value() == 2 ? ValidationError('two') : null);
      });
    }, FormOptions(injector: inj));
    expect(f().valid(), isFalse);
    expect(f['age']().errors().single.kind, 'min');
    f.child<int>('age')().value.set(10);
    expect(model()['age'], 10);
    expect(f['age']().valid(), isTrue);
    expect(f['items'][1]['a']().errors().single.kind, 'two');
    f['name']().value.set('');
    expect(f['name']().errors().single.kind, 'required');
    expect(f['name']().required(), isTrue);
    expect(f().errorSummary().map((e) => e.kind), ['required', 'two']);
    final item0 = f['items'][0];
    model.update((m) => {
          ...m,
          'items': [(m['items'] as List)[1], (m['items'] as List)[0]]
        });
    expect(identical(f['items'][1], item0), isTrue);
    expect(item0().keyInParent(), '1');
  });
}
