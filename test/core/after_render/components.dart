// Components of the after-render specs (ported from angular/packages/core/
// test/acceptance/after_render_hook_spec.ts and
// after_render_effect_spec.ts). Compiled by `dart run bin/ngx.dart build`.
import 'package:ngx_next/core.dart';

/// What the hooks of the components below recorded.
final List<String> log = [];

/// Run by the constructor of [HookCmp] and [DynamicCmp].
void Function() onConstruct = () {};

/// Run by the `ngOnInit` of [InitCmp].
void Function(InitCmp cmp) onInit = (_) {};

@Component(selector: 'dynamic-cmp', template: '')
class DynamicCmp {
  int count = 0;
  final bool once = inject<bool>(onceToken);

  DynamicCmp() {
    once ? afterNextRender(() => count++) : afterEveryRender(() => count++);
  }
}

/// Whether [DynamicCmp] and [ContainerCmp] register one-shot hooks.
const onceToken = InjectionToken<bool>('once');

@Component(selector: 'container-cmp', template: '')
class ContainerCmp {
  int count = 0;
  final bool once = inject<bool>(onceToken);
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  final ViewContainerRef vcr = inject<ViewContainerRef>(ViewContainerRef);

  ContainerCmp() {
    once ? afterNextRender(() => count++) : afterEveryRender(() => count++);
  }
}

@Component(selector: 'hook-cmp', template: '')
class HookCmp {
  HookCmp() {
    onConstruct();
  }
}

@Component(selector: 'child-cmp', template: '')
class ChildCmp {
  ChildCmp() {
    if (inject<bool>(onceToken)) {
      afterNextRender(() => log.add('child-comp'));
    } else {
      afterEveryRender(() => log.add('child-comp'));
    }
  }
}

@Component(selector: 'parent-cmp', imports: [ChildCmp], template: '<child-cmp></child-cmp>')
class ParentCmp implements OnInit {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);

  ParentCmp() {
    if (inject<bool>(onceToken)) {
      afterNextRender(() => log.add('parent-comp'));
    } else {
      afterEveryRender(() => log.add('parent-comp'));
    }
  }

  @override
  void ngOnInit() {
    log.add('pre-cd');
    cdr.detectChanges();
    log.add('post-cd');
  }
}

@Component(selector: 'comp-a', template: '')
class CompA {
  CompA() {
    for (final (phase, name) in _phases) {
      _register(phase, () => log.add('$name-1'));
    }
  }
}

@Component(selector: 'comp-b', template: '')
class CompB {
  CompB() {
    for (final (phase, name) in _phases.reversed) {
      _register(phase, () => log.add('$name-2'));
    }
  }
}

const _phases = [
  (AfterRenderPhase.earlyRead, 'early-read'),
  (AfterRenderPhase.write, 'write'),
  (AfterRenderPhase.mixedReadWrite, 'mixed-read-write'),
  (AfterRenderPhase.read, 'read'),
];

void _register(AfterRenderPhase phase, void Function() fn) {
  inject<bool>(onceToken) ? afterNextRender(fn, phase: phase) : afterEveryRender(fn, phase: phase);
}

@Component(selector: 'phases-root', imports: [CompA, CompB], template: '<comp-a></comp-a><comp-b></comp-b>')
class PhasesRoot {}

@Component(selector: 'manual-cmp', template: '')
class ManualCmp {
  static AfterRenderRef? ref;
  static int count = 0;
  ManualCmp() {
    ref = afterEveryRender(() => count++, manualCleanup: true);
  }
}

@Component(selector: 'manual-app', imports: [ManualCmp], template: '@if (shouldShow) { <manual-cmp /> }')
class ManualApp {
  bool shouldShow = true;
}

final counter = signal(0);

@Component(selector: 'reader-cmp', template: '{{ value() }}')
class ReaderCmp {
  final value = counter;
}

@Component(selector: 'writer-cmp', template: '')
class WriterCmp implements AfterViewInit {
  @override
  void ngAfterViewInit() => counter.set(1);
}

// OnPush (Angular's default): checkNoChanges does not see `inner` changing.
@Component(
  selector: 'nested-hook-cmp',
  template: '{{ outer() }}:{{ inner }}',
  changeDetection: ChangeDetectionStrategy.onPush,
)
class NestedHookCmp {
  final Injector injector = inject<Injector>(Injector);
  final outer = signal(0);
  int inner = 0;

  NestedHookCmp() {
    afterNextRender(() {
      outer.update((v) => v + 1);
      afterNextRender(() => inner++, injector: injector);
    });
  }
}

@Component(selector: 'inner-cmp', template: '')
class InnerCmp {
  InnerCmp() {
    afterNextRender(() => log.add('comp hook'));
  }
}

@Component(selector: 'outer-cmp', imports: [InnerCmp], template: '<inner-cmp></inner-cmp>')
class OuterCmp {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
}

@Component(selector: 'init-cmp', template: '{{ count() }}|{{ plain }}')
class InitCmp implements OnInit {
  final count = signal(0);
  int plain = 0;
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  final EnvironmentInjector injector = inject<EnvironmentInjector>(EnvironmentInjector);

  @override
  void ngOnInit() => onInit(this);
}

@Component(selector: 'template-hook-cmp', template: '{{ someFn() }}')
class TemplateHookCmp {
  final Injector injector = inject<Injector>(Injector);
  String someFn() {
    afterEveryRender(() {}, injector: injector);
    return '';
  }
}

@Component(selector: 'inner-effect-cmp', template: '')
class InnerEffectCmp {
  InnerEffectCmp() {
    afterRenderEffectPhases(RenderEffectPhases.earlyRead((_) {
      log.add('inner earlyRead');
      return 'from earlyRead';
    }).write((value, _) => log.add('inner write: ${value()}')));
  }
}

// ----- tracing_spec.ts -----

@Component(template: '<button (click)="noop()"></button> <span (mousedown)="noop()"></span>')
class TracedListenersCmp {
  void noop() {}
}

@Component(selector: 'traced-grandchild', template: 'hello')
class TracedGrandChild {}

@Component(selector: 'traced-extra', template: 'extra')
class TracedExtra {}

@Component(selector: 'traced-child', template: '<traced-grandchild/>', imports: [TracedGrandChild])
class TracedChild {}

@Component(
  template: '''
<traced-child />
<traced-child />
@if (showExtra()) {
  <traced-extra />
}''',
  imports: [TracedChild, TracedExtra],
)
class TracedApp {
  final showExtra = signal(false);
}
