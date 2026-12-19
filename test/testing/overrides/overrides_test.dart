// Port of the override specs of angular/packages/core/test/test_bed_spec.ts
// that apply to templates compiled ahead of time.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';
import 'package:ngx_next/router_testing.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  String text(Object element) => (element as SElement).textContent;

  test('without overrides', () {
    final fixture = TestBed.createComponent(UsersPageNgDef)..detectChanges();
    expect(text(fixture.nativeElement), 'hello Ann[B|text]Ann/cardAnn!');
  });

  group('overrideComponent', () {
    test('replaces the component in templates', () {
      TestBed.overrideComponent(UserCardNgDef, UserCardStubNgDef);
      final fixture = TestBed.createComponent(UsersPageNgDef)..detectChanges();
      // The stub has one slot; its item injects it as a UserCard.
      expect(text(fixture.nativeElement), 'stub fake Ann(text)Ann/stubAnn!');
      final page = fixture.componentInstance;
      expect(page.card(), isA<UserCardStub>());
      page.card().picked.emit('x');
      expect(page.last, 'x');
      page.name = 'Bob';
      fixture.changeDetectorRef.markForCheck();
      fixture.detectChanges();
      expect(text(fixture.nativeElement), 'stub fake Bob(text)Bob/stubBob!');
    });

    test('replaces the component of createComponent', () {
      TestBed.overrideComponent(UserCardNgDef, UserCardStubNgDef);
      final fixture = TestBed.createComponent(UserCardNgDef);
      fixture.componentRef.setInput('name', 'Zoe');
      fixture.detectChanges();
      expect(fixture.componentInstance, isA<UserCardStub>());
      expect(text(fixture.nativeElement), 'stub fake Zoe()Zoe/stub');
    });

    test('replaces routed components', () async {
      TestBed.configureTestingModule(providers: [
        provideRouter([Route(path: 'card/:name', component: UserCardNgDef)], [withComponentInputBinding()]),
      ]);
      TestBed.overrideComponent(UserCardNgDef, UserCardStubNgDef);
      final harness = await RouterTestingHarness.create();
      expect(await harness.navigateByUrl<UserCard>('/card/Kim'), isA<UserCardStub>());
      await harness.fixture.whenStable();
      expect(text(harness.routeNativeElement!), 'stub fake Kim()Kim/stub');
    });

    test('works with overrideProvider', () {
      TestBed.overrideComponent(UserCardNgDef, UserCardStubNgDef);
      TestBed.overrideProvider(Greeter, useValue: Greeter());
      final fixture = TestBed.createComponent(UsersPageNgDef)..detectChanges();
      expect(text(fixture.nativeElement), startsWith('stub hello Ann'));
    });

    test('is dropped when the test module is reset', () {
      TestBed.overrideComponent(UserCardNgDef, UserCardStubNgDef);
      TestBed.resetTestingModule();
      final fixture = TestBed.createComponent(UsersPageNgDef)..detectChanges();
      expect(fixture.componentInstance.card(), isNot(isA<UserCardStub>()));
    });

    test('needs a subtype, and a test module that is not instantiated', () {
      expect(() => TestBed.overrideComponent(UserCardNgDef, UsersPageNgDef),
          throwsA(isA<ArgumentError>().having((e) => '$e', 'message', contains('must extend or implement'))));
      TestBed.inject<Injector>(Injector);
      expect(() => TestBed.overrideComponent(UserCardNgDef, UserCardStubNgDef), throwsStateError);
    });
  });

  group('overrideDirective', () {
    test('replaces the directive and its host bindings', () {
      TestBed.overrideDirective(MarkDirNgDef, MarkDirStubNgDef);
      final fixture = TestBed.createComponent(UsersPageNgDef)..detectChanges();
      final host = fixture.debugElement.query(By.css('user-card'))!;
      expect(fixture.componentInstance.mark().label, 'stub');
      expect((host.nativeElement as SElement).getAttribute('class'), contains('stub'));
      expect(host.injector.get<MarkDir>(MarkDir), isA<MarkDirStub>());
    });

    test('does not support providers', () {
      expect(() => TestBed.overrideDirective(MarkDirNgDef, MarkDirWithProvidersNgDef), throwsArgumentError);
    });
  });

  group('overridePipe', () {
    test('replaces the pipe', () {
      TestBed.overridePipe(ShoutPipeNgPipe, QuietPipeNgPipe);
      final fixture = TestBed.createComponent(UsersPageNgDef)..detectChanges();
      expect(text(fixture.nativeElement), endsWith('(Ann)'));
    });

    test('needs the same purity', () {
      expect(() => TestBed.overridePipe(ShoutPipeNgPipe, ImpureShoutPipeNgPipe), throwsArgumentError);
    });
  });
}
