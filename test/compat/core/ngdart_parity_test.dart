// What ngdart 8.0.0-dev.4 does differently from Angular under the same names.
import 'dart:async';

import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/compat/ngdart/security.dart';
import 'package:ngx_next/compat/ngtest/angular_test.dart';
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

// ----- components without a view -----

@Component(selector: 'detached-comp', template: '{{ text }}')
class DetachedComp {
  DetachedComp(@Optional() @Inject(word) String? word) : text = word ?? 'none';

  final String text;
}

@Component(selector: 'loader-comp', template: '')
class LoaderComp {
  LoaderComp(this.loader);

  final ComponentLoader loader;
}

@Component(
  selector: 'class-map',
  template: '<i class="s t" [ngClass]="classes"></i>',
  directives: [NgClass],
)
class ClassMap {
  Map<String, bool> classes = {'s': false, 'm': true, 'n': false};
}

void main() {
  tearDown(disposeAnyRunningTest);
  registerTestBedHooks(setUp, tearDown);

  group('components are created with an injector that has no parent', () {
    test('by the loader of a directive', () {
      final f = TestBed.createComponent(LoaderCompNgDef)..detectChanges();
      final ref = f.componentInstance.loader.loadDetached(ng.DetachedCompNgFactory);
      ref.changeDetectorRef.detectChanges();
      expect(textContentOf(ref.location as Object), 'none');
    });

    test('by the loader of the application and by the factory', () async {
      await NgTestBed<LoaderComp>(ng.LoaderCompNgFactory).create();
      String text(ComponentRef<DetachedComp> ref) {
        ref.changeDetectorRef.detectChanges();
        return textContentOf(ref.location as Object);
      }

      expect(text(const ComponentLoader().loadDetached(ng.DetachedCompNgFactory)), 'none');
      expect(text(ng.DetachedCompNgFactory.create(Injector.map({word: 'mapped'}))), 'mapped');
    });
  });

  group('NgZone', () {
    late NgZone zone;
    setUp(() => zone = NgZone());

    test('a periodic timer is not a pending macrotask', () {
      final testability = Testability(zone);
      final periodic = zone.run(() => Timer.periodic(const Duration(hours: 1), (_) {}));
      addTearDown(periodic.cancel);
      expect((zone.hasPendingMacrotasks, testability.isStable), (false, true));
      final timer = zone.run(() => Timer(const Duration(hours: 1), () {}));
      expect((zone.hasPendingMacrotasks, testability.isStable), (true, false));
      timer.cancel();
      expect(zone.hasPendingMacrotasks, isFalse);
    });

    test('is not running during change detection', () async {
      final log = <String>[];
      zone.onMicrotaskEmpty.listen((_) {
        log.add('empty ${zone.isRunning}');
        if (log.length < 3) zone.runAfterChangesObserved(() => log.add('observed ${zone.isRunning}'));
      });
      zone.run(() => log.add('turn ${zone.isRunning}'));
      await Future<void>.delayed(Duration.zero);
      expect(log.take(2), ['turn true', 'empty false']);
      expect(log.where((l) => l.startsWith('observed')), hasLength(1));
    });
  });

  group('trusted values', () {
    test('print their value, and null is empty', () {
      final sanitizer = DomSanitizationService();
      expect('${sanitizer.bypassSecurityTrustUrl('blob:a')}', 'blob:a');
      expect('${sanitizer.bypassSecurityTrustHtml(null)}', '');
      expect(sanitizer.bypassSecurityTrustStyle('a').changingThisWillBypassSecurityTrust, 'a');
    });

    test('are created by their constructors', () {
      final sanitizer = DomSanitizationService();
      final Object? html = SafeHtml('<b onclick="a()"></b>');
      expect(html, isA<SafeValue>());
      expect(html, isNot(isA<SafeUrl>()));
      expect(sanitizer.sanitizeHtml(html), '<b onclick="a()"></b>');
      expect(sanitizer.sanitizeResourceUrl(SafeResourceUrl('a.js')), 'a.js');
      expect(() => sanitizer.sanitizeUrl(html), throwsA(isA<Error>()));
    });
  });

  group('the last provider of a token wins', () {
    test('in the order of the list for directives', () {
      final f = TestBed.createComponent(ListOrderCompNgDef)..detectChanges();
      expect(f.componentInstance.dir!.value, 'module');
    });

    test('after the modules and the lists for @GenerateInjector', () {
      expect(modulesFirst(const Injector.empty()).get(word), 'own');
    });
  });

  test('appId is an OpaqueToken', () {
    expect(Injector.map({appId: 'abc'}).provideToken(appId), 'abc');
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

  test('NgClass does not restore a class of the element that its map removed', () {
    final f = TestBed.createComponent(ClassMapNgDef)..detectChanges();
    expect(outerHtmlOf(f.nativeElement), contains('class="t m"'));
    f.componentInstance.classes
      ..remove('s')
      ..['n'] = true;
    f.detectChanges();
    expect(outerHtmlOf(f.nativeElement), contains('class="t m n"'));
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
