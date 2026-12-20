// Port of angular/packages/core/test/acceptance/
// change_detection_transplanted_view_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/view/view.dart' show View, requiresRefreshOrTraversal;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

String text(ComponentFixture<Object?> fixture) =>
    textContentOf(fixture.nativeElement).replaceAll(RegExp(r'\s+'), ' ').trim();

/// The log of the checks, emptied.
List<String?> takeLog() {
  final log = List.of(viewExecutionLog);
  viewExecutionLog.clear();
  return log;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('when declaration appears before insertion', () {
    late ComponentFixture<ForwardApp> fixture;
    late ForwardApp app;

    void init(String declare) {
      fixture = TestBed.createComponent(ForwardAppNgDef);
      app = fixture.componentInstance..declare = declare;
      fixture.detectChanges(false);
      app.template = switch (declare) {
        'eager' => app.eager()!.tmpl(),
        'onpush' => app.onPush()!.tmpl(),
        _ => app.signals()!.tmpl(),
      };
      app.showInsert = true;
      fixture.detectChanges(false);
      viewExecutionLog.clear();
    }

    group('and the declaration component is OnPush with signals', () {
      setUp(() => init('signal'));

      test('is checked at insertion and declaration', () {
        expect(text(fixture), 'SignalDeclareComp(world) OnPushInsertComp(Hello) Hello templateName!');
        app.signals()!.title.set('Angular');
        fixture.detectChanges(false);
        expect(takeLog(), ['Insert']);
        expect(text(fixture), 'SignalDeclareComp(Angular) OnPushInsertComp(Hello) Hello templateName!');

        // The insertion component is OnPush.
        app.insert()!.greeting = 'Hi';
        fixture.detectChanges(false);
        expect(takeLog(), isEmpty);
        expect(text(fixture), 'SignalDeclareComp(Angular) OnPushInsertComp(Hello) Hello templateName!');

        app.insert()!.cdr.markForCheck();
        fixture.detectChanges(false);
        expect(takeLog(), ['Insert']);
        expect(text(fixture), 'SignalDeclareComp(Angular) OnPushInsertComp(Hi) Hi templateName!');

        app.showInsert = false;
        fixture.detectChanges(false);
        expect(takeLog(), isEmpty);
        expect(text(fixture), 'SignalDeclareComp(Angular)');
      });

      test('only the template is refreshed when a signal it reads changes', () {
        app.signals()!.templateName.set('changed');
        fixture.detectChanges(false);
        expect(takeLog(), hasLength(1));
        expect(text(fixture), 'SignalDeclareComp(world) OnPushInsertComp(Hello) Hello changed!');
      });
    });

    group('and the declaration component is eager', () {
      setUp(() => init('eager'));

      test('is checked at the insertion point only', () {
        expect(text(fixture), 'DeclareComp(world) OnPushInsertComp(Hello) Hello world!');
        app.eager()!.name = 'Angular';
        fixture.detectChanges(false);
        expect(takeLog(), ['Insert']);
        expect(text(fixture), 'DeclareComp(Angular) OnPushInsertComp(Hello) Hello Angular!');

        app.insert()!.greeting = 'Hi';
        fixture.detectChanges(false);
        expect(takeLog(), ['Insert']);
        expect(text(fixture), 'DeclareComp(Angular) OnPushInsertComp(Hello) Hello Angular!');

        app.insert()!.cdr.markForCheck();
        fixture.detectChanges(false);
        expect(takeLog(), ['Insert']);
        expect(text(fixture), 'DeclareComp(Angular) OnPushInsertComp(Hi) Hi Angular!');

        app.showInsert = false;
        fixture.detectChanges(false);
        expect(takeLog(), isEmpty);
        expect(text(fixture), 'DeclareComp(Angular)');
      });

      test('is not checked if detectChanges is called in the declaration component', () {
        app.eager()!.name = 'Angular';
        app.eager()!.cdr.detectChanges();
        expect(takeLog(), isEmpty);
        expect(text(fixture), 'DeclareComp(Angular) OnPushInsertComp(Hello) Hello world!');
      });
    });

    group('and the declaration component is OnPush', () {
      setUp(() => init('onpush'));

      test('is not checked when no views are dirty', () {
        expect(text(fixture), 'OnPushDeclareComp(world) OnPushInsertComp(Hello) Hello world!');
        fixture.detectChanges(false);
        expect(takeLog(), isEmpty);
      });

      test('is checked at the insertion point only', () {
        app.onPush()!.name = 'Angular';
        app.insert()!.greeting = 'Hi';
        app.onPush()!.cdr.markForCheck();
        fixture.detectChanges(false);
        expect(takeLog(), ['Insert']);
        expect(text(fixture), 'OnPushDeclareComp(Angular) OnPushInsertComp(Hello) Hello Angular!');

        app.insert()!.cdr.markForCheck();
        fixture.detectChanges(false);
        expect(takeLog(), ['Insert']);
        expect(text(fixture), 'OnPushDeclareComp(Angular) OnPushInsertComp(Hi) Hi Angular!');

        app.insert()!.cdr.markForCheck();
        app.onPush()!.cdr.markForCheck();
        fixture.detectChanges(false);
        expect(takeLog(), ['Insert']);
      });

      test('a dirty view destroyed before its refresh does not cause an infinite change detection', () {
        app.onPush()!.cdr.markForCheck();
        // Detached: the transplanted view is marked, and not refreshed.
        app.insert()!.cdr.detach();
        fixture.detectChanges(false);
        app.insert()!.cdr.reattach();
        app.showInsert = false;
        fixture.detectChanges(false);
        expect(takeLog(), isEmpty);
      });
    });
  });

  group('backwards references', () {
    late ComponentFixture<BackwardApp> fixture;
    late Declaration declaration;
    late Insertion insertion;

    setUp(() {
      fixture = TestBed.createComponent(BackwardAppNgDef)..detectChanges(false);
      final app = fixture.componentInstance;
      declaration = app.declaration();
      app
        ..template = declaration.tmpl()
        ..showInsertion = true;
      fixture.detectChanges(false);
      insertion = app.insertion()!;
      declaration.refreshCount = 0;
    });

    (String, int) state() => (text(fixture).replaceAll(' ', ''), declaration.refreshCount);
    String content(String insertion, String template, String context, String declaration) =>
        'Insertion($insertion)TemplateDeclaration($template)TemplateContext($context)Declaration($declaration)'
            .replaceAll(' ', '');

    test('a change in the declaration is rendered when the insertion is dirty', () {
      expect(state(), (content('initial', 'initial', 'initial', 'initial'), 0));
      declaration.name = 'new';
      insertion.cdr.markForCheck();
      fixture.detectChanges(false);
      // The declaration component is not dirty.
      expect(state(), (content('initial', 'new', 'initial', 'initial'), 1));
    });

    test('a change in the declaration is rendered when the declaration is dirty', () {
      declaration.name = 'new';
      declaration.cdr.markForCheck();
      fixture.detectChanges(false);
      expect(state(), (content('initial', 'new', 'initial', 'new'), 1));
    });

    test('a change in the insertion is not rendered when only the declaration is dirty', () {
      insertion.name = 'new';
      declaration.cdr.markForCheck();
      fixture.detectChanges(false);
      expect(state(), (content('initial', 'initial', 'initial', 'initial'), 1));
    });

    test('a change in the insertion is rendered when the insertion is dirty', () {
      insertion.name = 'new';
      insertion.cdr.markForCheck();
      fixture.detectChanges(false);
      expect(state(), (content('new', 'initial', 'new', 'initial'), 1));
    });

    test('the template is not refreshed when nothing is dirty', () {
      fixture.detectChanges(false);
      expect(declaration.refreshCount, 0);
    });

    test('the template is refreshed twice when both are dirty', () {
      declaration.cdr.markForCheck();
      insertion.cdr.markForCheck();
      fixture.detectChanges(false);
      expect(declaration.refreshCount, 2);
    });
  });

  group('shielded by OnPush', () {
    test('can recover from errors thrown during change detection', () {
      final fixture = TestBed.createComponent(ShieldedOnPushNgDef)..detectChanges();
      final app = fixture.componentInstance
        ..value = 'new'
        ..throwErrorInView = true;
      app.cdr.markForCheck();
      expect(fixture.detectChanges, throwsStateError);
      app.throwErrorInView = false;
      fixture.detectChanges();
      expect(text(fixture), 'new');
    });

    test('is refreshed when it is declared in an eager component', () {
      final fixture = TestBed.createComponent(ShieldedEagerNgDef)..detectChanges();
      fixture.componentInstance.value = 'new';
      fixture.detectChanges();
      expect(text(fixture), 'new');
    });

    test('is refreshed when it is declared in an OnPush component', () {
      final fixture = TestBed.createComponent(ShieldedOnPushNgDef)..detectChanges();
      fixture.componentInstance
        ..value = 'new'
        ..cdr.markForCheck();
      fixture.detectChanges();
      expect(text(fixture), 'new');
    });

    test('is not refreshed when the insertion is detached', () {
      final fixture = TestBed.createComponent(ShieldedEagerNgDef)..detectChanges();
      fixture.componentInstance.host().cdr.detach();
      fixture.componentInstance.value = 'new';
      fixture.detectChanges();
      expect(text(fixture), 'initial');
    });

    test('is refreshed when it is the template of an ngFor', () {
      final fixture = TestBed.createComponent(TripleAppNgDef)..detectChanges();
      expect(text(fixture), 'PennyPennyPenny');
      fixture.componentInstance.name = 'Sheldon';
      fixture.detectChanges();
      expect(text(fixture), 'SheldonSheldonSheldon');
    });
  });

  group('ViewRef and ViewContainerRef operations', () {
    late ComponentFixture<RootVcr> fixture;
    late RootVcr component;
    late EmbeddedViewRef<Object?> viewRef;

    // In each test: the scheduler would check the view between a setUp and the
    // test.
    void init() {
      fixture = TestBed.createComponent(RootVcrNgDef)..detectChanges();
      component = fixture.componentInstance;
      viewRef = component.tmpl().createEmbeddedView(null);
      component.vcr.insert(viewRef);
    }

    test('a detached view can be checked', () {
      init();
      // The view is inserted above the component.
      component.cdr.detectChanges();
      expect(component.checks, 0);
      component.vcr.detach();
      viewRef.detectChanges();
      expect(component.checks, 1);
    });

    test('a detached view already marked for refresh can be checked', () {
      init();
      viewRef.detach();
      component.cdr.detectChanges();
      viewRef.detectChanges();
      expect(component.checks, 1);
    });

    test('a view marked for refresh can be inserted again', () {
      init();
      viewRef.detach();
      component.cdr.detectChanges();
      viewRef.reattach();
      component.vcr.detach();
      component.vcr.insert(viewRef);
      fixture.detectChanges(false);
      // Inserted "backwards".
      expect(component.checks, 2);
    });

    test('a view marked for refresh can be detached or destroyed', () {
      init();
      viewRef.detach();
      component.cdr.detectChanges();
      viewRef
        ..reattach()
        ..detach();
      fixture.detectChanges();
      viewRef
        ..reattach()
        ..destroy();
      fixture.detectChanges();
      expect(text(fixture), '');
    });

    test('a view attached to the application is refreshed with its declaration', () {
      init();
      component.vcr.detach();
      final appRef = TestBed.inject<ApplicationRef>(ApplicationRef);
      appRef.attachView(viewRef);
      fixture.detectChanges(false);
      appRef.tick();
      component.checks = 0;
      component.cdr.detectChanges();
      // Marked, and refreshed by the next targeted check.
      expect(requiresRefreshOrTraversal(viewRef as View), isTrue);
      appRef.detachView(viewRef);
      viewRef.detectChanges();
      component.checks = 0;
      component.cdr.detectChanges();
      expect(requiresRefreshOrTraversal(viewRef as View), isFalse);
    });
  });

  group('when detached', () {
    for (final eager in [false, true]) {
      test('is only checked while attached (${eager ? 'eager' : 'OnPush'} insertion)', () {
        final fixture = TestBed.createComponent(DetachAppNgDef)..detectChanges();
        final app = fixture.componentInstance;
        final TemplateHost host = eager ? app.eager() : app.onPush();

        final viewRef = host.createTemplate()..detach();
        fixture.detectChanges(false);
        expect(app.refreshCount, 0);
        viewRef.reattach();
        fixture.detectChanges(false);
        expect(app.refreshCount, 1);

        viewRef.detach();
        host.createTemplate();
        fixture.detectChanges(false);
        expect(app.refreshCount, 2);
        viewRef.reattach();
        fixture.detectChanges(false);
        expect(app.refreshCount, 4);
      });
    }
  });

  group('ChangeDetectorRef.detectChanges', () {
    test('refreshes an OnPush component that is not dirty', () {
      final fixture = TestBed.createComponent(CounterNgDef)..detectChanges();
      fixture.componentInstance.count = 1;
      fixture.detectChanges();
      expect(text(fixture), '0');
      fixture.componentInstance.cdr.detectChanges();
      expect(text(fixture), '1');
    });

    test('refreshes a detached component', () {
      final fixture = TestBed.createComponent(CounterNgDef)..detectChanges();
      final counter = fixture.componentInstance..cdr.detach();
      counter.count = 1;
      counter.cdr.markForCheck();
      fixture.detectChanges();
      expect(text(fixture), '0');
      counter.cdr.detectChanges();
      expect(text(fixture), '1');
    });
  });
}
