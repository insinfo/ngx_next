// What ngdart 8.0.0-dev.4 does differently from Angular under the same names.
import 'dart:async';

import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'ngdart_parity_test.ngx.dart';
import 'ngdart_parity_test.template.dart' as ng;

// ----- providers -----

const word = OpaqueToken<String>('word');

const wordModule = Module(provide: [ValueProvider.forToken(word, 'module')]);

@Directive(selector: '[list-order]', providers: [ValueProvider.forToken(word, 'own'), wordModule])
class ListOrder {
  ListOrder(@Inject(word) this.value);

  final String value;
}

@Component(selector: 'list-order-comp', template: '<i list-order></i>', directives: [ListOrder])
class ListOrderComp {
  @ViewChild(ListOrder)
  ListOrder? dir;
}

@GenerateInjector([
  ValueProvider.forToken(word, 'own'),
  [ValueProvider.forToken(word, 'list')],
  wordModule,
])
const InjectorFactory modulesFirst = ng.modulesFirst$Injector;

// ----- NgSwitch -----

class Point {
  const Point(this.x);

  final int x;

  @override
  bool operator ==(Object other) => other is Point && other.x == x;

  @override
  int get hashCode => x;
}

@Component(
  selector: 'equal-switch',
  template: '''
<p [ngSwitch]="value"><i *ngSwitchCase="one">one</i><i *ngSwitchDefault>default</i></p>
''',
  directives: [coreDirectives],
)
class EqualSwitch {
  Point one = Point(1);
  Point? value;
}

// ----- pipes -----

@Component(selector: 'stream-errors', template: r'{{ $pipe.async(stream) }}', pipes: [commonPipes])
class StreamErrors {
  final controller = StreamController<int>();
  late final stream = controller.stream;
}

const _pipes = (DatePipe(), DecimalPipe(), PercentPipe(), CurrencyPipe());

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('the last provider of a token wins', () {
    test('in the order of the list for directives', () {
      final f = TestBed.createComponent(ListOrderCompNgDef)..detectChanges();
      expect(f.componentInstance.dir!.value, 'module');
    });

    test('after the modules and the lists for @GenerateInjector', () {
      expect(modulesFirst(const Injector.empty()).get(word), 'own');
    });
  });

  test('InjectionError is not every Error', () {
    expect(StateError('x'), isNot(isA<InjectionError>()));
    expect(() => const Injector.empty().get(word), throwsA(isA<InjectionError>()));
  });

  test('NgSwitch finds the case of an equal object', () {
    final f = TestBed.createComponent(EqualSwitchNgDef)..detectChanges();
    expect(textContentOf(f.nativeElement).trim(), 'default');
    f.componentInstance.value = Point(1);
    f.detectChanges();
    expect(textContentOf(f.nativeElement).trim(), 'one');
  });

  test('the async pipe listens to the stream after an error', () async {
    final errors = <Object>[];
    late ComponentFixture<StreamErrors> f;
    runZonedGuarded(() {
      f = TestBed.createComponent(StreamErrorsNgDef)..detectChanges();
      f.componentInstance.controller
        ..add(1)
        ..addError('failed')
        ..add(2);
    }, (e, _) => errors.add(e));
    await Future<void>.delayed(Duration.zero);
    f.detectChanges();
    expect([textContentOf(f.nativeElement), errors], ['2', ['failed']]);
  });

  group('formatting pipes', () {
    test('are constants that work where nothing is injected', () {
      final (date, number, percent, currency) = _pipes;
      expect(date.transform(DateTime(2015, 6, 15)), 'Jun 15, 2015');
      expect(number.transform(1234.5), '1,234.5');
      expect(percent.transform(0.5), '50%');
      expect(currency.transform(5), 'USD5');
      expect((date.supports(DateTime(2015)), date.supports('2015')), (true, false));
    });

    test('throw a FormatException for other values', () {
      expect(() => const DatePipe().transform('2015-06-15'), throwsFormatException);
      expect(() => const DecimalPipe().transform('1'), throwsFormatException);
    });
  });
}
