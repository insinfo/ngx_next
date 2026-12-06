// Components of the `@boundary` specs (ported from
// angular/packages/core/test/render3/error_boundary_spec.ts). Compiled by
// `dart run bin/ngx.dart build` into components.ngx.dart.
import 'package:ngx_next/core.dart';

/// An error whose text is its message (templates print `{{ err }}`).
class TestError implements Exception {
  TestError(this.message);
  final String message;
  @override
  String toString() => message;
}

class ChartError extends TestError {
  ChartError(super.message);
}

// --- Error Boundary Runtime Interception -------------------------------------

@Component(template: '{{ throwError() }}')
class ThrowingComponent {
  String throwError() => throw TestError('Component Error');
}

@Component(selector: 'throwing-string', template: '{{ throwError() }}')
class ThrowingStringComponent {
  // ignore: only_throw_errors
  String throwError() => throw 'This is a string error';
}

@Component(selector: 'throwing-init', template: '...')
class ThrowingInitComponent implements OnInit {
  @override
  void ngOnInit() => throw TestError('Init Error');
}

@Component(selector: 'throwing-constructor', template: '...')
class ThrowingConstructorComponent {
  ThrowingConstructorComponent() {
    throw TestError('Constructor Error');
  }
}

@Component(template: '<ng-container #vc></ng-container>')
class VcHost {
  @ViewChild('vc', read: ViewContainerRef, static: true)
  late ViewContainerRef vc;
}

@Component(template: '<ng-template #tpl>{{ throwError() }}</ng-template><ng-container #vc></ng-container>')
class TemplateVcHost {
  @ViewChild('tpl', static: true)
  late TemplateRef<Object?> tpl;

  @ViewChild('vc', read: ViewContainerRef, static: true)
  late ViewContainerRef vc;

  String throwError() => throw TestError('Template Error');
}

@Component(selector: 'throw-child', template: '...')
class ThrowChild implements OnInit {
  @override
  void ngOnInit() => throw TestError('Initial Error');
}

final parentEffectThrows = signal(false);
final healthyChildText = signal('initial');

@Component(selector: 'healthy-child', template: '{{ text() }}')
class HealthyChild {
  final text = healthyChildText;
}

@Component(imports: [HealthyChild], template: '<healthy-child />')
class ParentWithEffect {
  ParentWithEffect() {
    effect((_) {
      if (parentEffectThrows()) throw TestError('Parent Effect Error');
    });
  }
}

@Component(selector: 'throws-error', template: '<div>Throws</div>')
class ThrowsError implements OnInit {
  @override
  void ngOnInit() => throw TestError('Projected Error');
}

@Component(selector: 'wrapper', template: '@boundary { <ng-content></ng-content> } @error { <div id="fallback">Fallback</div> }')
class BoundaryWrapper {}

@Component(
  selector: 'projected-app',
  imports: [BoundaryWrapper, ThrowsError],
  template: '<wrapper><throws-error></throws-error></wrapper>',
)
class ProjectedApp {}

@Component(selector: 'plain-wrapper', template: '<ng-content />')
class PlainWrapper {}

@Component(
  imports: [PlainWrapper, ThrowsError],
  template: '@boundary { <plain-wrapper><throws-error /></plain-wrapper> } @error { <p>Fallback: {{ \$error }}</p> }',
)
class WrapsReceivingApp {}

@Component(selector: 'nested-throwing-cmp', template: '{{ throwError() }}')
class NestedThrowingComponent {
  String throwError() => throw TestError('Test Error');
}

@Component(
  imports: [NestedThrowingComponent],
  template: '''
    @boundary {
      @boundary {
        @if (show()) {
          <nested-throwing-cmp />
        }
      } @error {
        Inner Fallback
        {{ maybeThrow() }}
      }
    } @error {
      Outer Fallback
    }
  ''',
)
class NestedHost {
  final show = signal(false);
  final shouldInnerThrow = signal(false);
  String maybeThrow() {
    if (shouldInnerThrow()) throw TestError('Inner Fallback Error');
    return '';
  }
}

@Component(selector: 'dynamic-throw', template: '{{ throwError() }}')
class DynamicThrowComponent {
  String throwError() => throw TestError('Dynamic Error');
}

@Component(template: '@boundary { <ng-container #vcr></ng-container> } @error { Fallback }')
class VcrBoundaryHost {
  @ViewChild('vcr', read: ViewContainerRef)
  ViewContainerRef? vcr;
}

@Component(
  template: '''
    @boundary {
      <ul>
        @for (item of items(); track trackFn(item)) {
          <li>{{ item }}</li>
        }
      </ul>
    } @error {
      Fallback
    }
  ''',
)
class ForHost {
  final items = signal(<int>[1]);
  int trackFn(int item) {
    if (item == 2) throw TestError('Track Error');
    return item;
  }
}

// --- @boundary runtime instructions -----------------------------------------

@Component(selector: 'throwing-ctor', template: '')
class ThrowingCtor {
  ThrowingCtor() {
    throw TestError('Ctor Error');
  }
}

@Component(selector: 'throwing-hook', template: '')
class ThrowingHook implements OnChanges {
  @Input()
  bool shouldThrow = false;

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    if (shouldThrow) throw TestError('Hook Error');
  }
}

@Component(
  imports: [ThrowingCtor],
  template: '@boundary { <throwing-ctor></throwing-ctor> Main Content } @error (let err) { Error: {{ err }} }',
)
class CtorHost {}

@Component(
  imports: [ThrowingHook],
  template: '''
    @boundary {
      <throwing-hook [shouldThrow]="triggerError()"></throwing-hook>
      Main Content
    } @error (let err) {
      Error: {{ err }}
    }
  ''',
)
class HookHost {
  final triggerError = signal(false);
}

@Component(template: '@boundary { {{ throwInBinding() }} Main Content } @error (let err) { Error: {{ err }} }')
class BindingHost {
  final doThrow = signal(false);
  String throwInBinding() {
    if (doThrow()) throw TestError('Binding Error');
    return '';
  }
}

@Component(
  imports: [ThrowingCtor],
  template: '''
    @boundary {
      @if (showChild()) {
        <throwing-ctor></throwing-ctor>
      }
      Main Content
    } @error (let err) {
      Error: {{ err }}
    }
  ''',
)
class ChildViewHost {
  final showChild = signal(false);
}

@Component(template: '@boundary { {{ throwInBinding() }} } @error (let err) { {{ throwInErrorBlock() }} }')
class ErrorBlockThrowsHost {
  final doThrow = signal(false);
  String throwInBinding() {
    if (doThrow()) throw TestError('Primary Error');
    return '';
  }

  String throwInErrorBlock() => throw TestError('Secondary Error');
}

void Function()? capturedReset;

@Component(
  template: '''
    @boundary {
      @if (doThrow()) {
        {{ throwError() }}
      } @else {
        Main Content
      }
    } @error (let err, r = \$reset) {
      Error Content
      {{ captureReset(r) }}
    }
  ''',
)
class ResetHost {
  final doThrow = signal(true);
  String throwError() => throw TestError('Original Error');
  String captureReset(void Function() r) {
    capturedReset = r;
    return '';
  }
}

@Component(
  template: '''
    @boundary {
      @if (doThrow()) {
        {{ throwError() }}
      } @else {
        Main Content
      }
    } @error (let err, r = \$reset) {
      Error: {{ err }}
      <button (click)="r()">Reset</button>
    }
  ''',
)
class AliasResetHost {
  final doThrow = signal(true);
  String throwError() => throw TestError('Binding Error');
}

@Component(
  template: '''
    @boundary {
      {{ throwError() }}
    } @error (let err) {
      Error: {{ err }}
      <button (click)="\$reset()">Reset</button>
    }
  ''',
)
class ImplicitResetHost {
  final doThrow = signal(true);
  String throwError() {
    if (doThrow()) throw TestError('Binding Error');
    return 'Main Content';
  }
}

@Component(
  template: '''
    @boundary {
      @if (doThrow()) {
        {{ throwError() }}
      } @else {
        Main Content
      }
    } @error {
      Error: {{ \$error }}
    }
  ''',
)
class DirectErrorHost {
  final doThrow = signal(true);
  String throwError() => throw TestError('Binding Error');
}

@Component(
  template: '''
    @boundary {
      @if (doThrow()) {
        {{ throwError() }}
      } @else {
        Main Content
      }
    } @error (let err; r = \$reset; when isChartError(err)) {
      Chart Error: {{ err }}
      <button id="reset-chart" (click)="r()">Reset</button>
    } @error (let error; r = \$reset) {
      Generic Error: {{ error }}
      <button id="reset-generic" (click)="r()">Reset</button>
    }
  ''',
)
class MultipleErrorHost {
  final doThrow = signal(true);
  Object errorToThrow = ChartError('Chart Failed');
  String throwError() => throw errorToThrow;
  bool isChartError(Object e) => e is ChartError;
}

@Component(
  template: '''
    @boundary {
      @if (doThrow()) {
        {{ throwError() }}
      }
    } @error (let err; when isChartError(err)) {
      Chart Error: {{ err }}
    }
  ''',
)
class FallThroughHost {
  final doThrow = signal(true);
  Object errorToThrow = TestError('Generic Failed');
  String throwError() => throw errorToThrow;
  bool isChartError(Object e) => e is ChartError;
}

@Component(selector: 'throwing-effect', template: '')
class ThrowingEffect {
  ThrowingEffect() {
    effect((_) => throw TestError('Effect Error'));
  }
}

@Component(
  imports: [ThrowingEffect],
  template: '@boundary { <throwing-effect /> Main Content } @error (let err) { Error: {{ err }} }',
)
class EffectHost {}

final targetedEffectThrows = signal(false);

@Component(selector: 'targeted-throwing-effect', template: '')
class TargetedThrowingEffect {
  TargetedThrowingEffect() {
    effect((_) {
      if (targetedEffectThrows()) throw TestError('Targeted Effect Error');
    });
  }
}

@Component(
  imports: [TargetedThrowingEffect],
  template: '@boundary { <targeted-throwing-effect /> Main Content } @error (let err) { Error: {{ err }} }',
)
class TargetedEffectHost {}

@Component(selector: 'throwing-cmp', template: '{{ throwError() }}')
class Throwing {
  String throwError() => throw TestError('Test Error');
}

@Component(imports: [Throwing], template: '@boundary { <throwing-cmp /> } @error { <p>Fallback</p> }')
class OnViewErrorHost {}

@Component(selector: 'app-throws', template: '{{ boom() }}')
class Throws {
  String boom() => throw TestError('original');
}

@Component(
  imports: [Throws],
  template: '''
    @boundary {
      @if (visible) {
        <app-throws />
      }
    } @error {
      <p>{{ \$error }}</p>
    }
    <div #anchor></div>
  ''',
)
class SignalWritingApp {
  bool visible = true;
  final anchor = viewChild<ElementRef<Object>>('anchor');
}

// --- @defer ------------------------------------------------------------------

bool widgetShouldThrow = true;

@Component(selector: 'app-widget', template: '<p class="ready">Widget ready</p>')
class Widget {
  Widget() {
    if (widgetShouldThrow) throw TestError('Widget initialization failed');
  }
}

@Component(
  imports: [Widget],
  template: '''
    <section id="region">
      @boundary {
        @defer (on immediate) {
          <app-widget />
        } @placeholder {
          <p class="placeholder">Widget placeholder</p>
        }
      } @error {
        <p class="fallback">Widget unavailable: {{ \$error }}</p>
        <button id="retry" (click)="\$reset()">Retry</button>
      }
    </section>
  ''',
)
class OuterImmediate {}

@Component(selector: 'app-deferred-widget', template: '<p>Widget ready</p>')
class DeferredWidget {
  DeferredWidget() {
    throw TestError('Deferred widget failed');
  }
}

@Component(
  imports: [DeferredWidget],
  template: '''
    @boundary {
      @defer (when show()) {
        <app-deferred-widget />
      } @placeholder {
        <p>Placeholder</p>
      }
    } @error {
      <p>Fallback: {{ \$error }}</p>
    }
  ''',
)
class DeferWhenHost {
  final show = signal(false);
}

@Component(selector: 'app-throwing-placeholder', template: '<p>Placeholder</p>')
class ThrowingPlaceholder {
  ThrowingPlaceholder() {
    throw TestError('Placeholder failed');
  }
}

bool siblingCreated = false;

@Component(selector: 'app-sibling', template: '<p>Sibling</p>')
class Sibling {
  Sibling() {
    siblingCreated = true;
  }
}

@Component(
  imports: [ThrowingPlaceholder, Sibling],
  template: '''
    @boundary {
      @defer (on idle) {
        <p>Loaded</p>
      } @placeholder {
        <app-throwing-placeholder />
      }
      <app-sibling />
    } @error {
      <p>Fallback: {{ \$error }}</p>
    }
  ''',
)
class PlaceholderThrowsHost {}

@Component(selector: 'app-throwing-when-placeholder', template: '<p>Placeholder</p>')
class ThrowingWhenPlaceholder {
  ThrowingWhenPlaceholder() {
    throw TestError('When placeholder failed');
  }
}

bool updateSiblingInitialized = false;

@Component(selector: 'app-update-sibling', template: '<p>Sibling</p>')
class UpdateSibling implements OnInit {
  @override
  void ngOnInit() => updateSiblingInitialized = true;
}

@Component(
  imports: [ThrowingWhenPlaceholder, UpdateSibling],
  template: '''
    @boundary {
      @defer (when show()) {
        <p>Loaded</p>
      } @placeholder {
        <app-throwing-when-placeholder />
      }
      <app-update-sibling />
    } @error {
      <p>Fallback: {{ \$error }}</p>
    }
  ''',
)
class WhenPlaceholderThrowsHost {
  final show = signal(false);
}

@Component(selector: 'app-failing-deferred', template: '<p>Ready</p>')
class FailingDeferred {
  FailingDeferred() {
    throw TestError('Deferred ctor error');
  }
}

@Component(
  imports: [FailingDeferred],
  template: '''
    @boundary {
      @defer (on immediate) {
        <app-failing-deferred />
      }
    } @error {
      <p>Fallback: {{ \$error }}</p>
    }
  ''',
)
class DeferOnViewErrorHost {}

@Component(selector: 'app-nested-failing-widget', template: '<p>Ready</p>')
class NestedFailingWidget {
  NestedFailingWidget() {
    throw TestError('Nested defer failure');
  }
}

@Component(
  imports: [NestedFailingWidget],
  template: '''
    @boundary {
      @boundary {
        @defer (on immediate) {
          <app-nested-failing-widget />
        }
      } @error {
        <p>Inner fallback: {{ \$error }}</p>
      }
    } @error {
      <p>Outer fallback: {{ \$error }}</p>
    }
  ''',
)
class NestedDeferHost {}

@Component(selector: 'app-manual-failing-widget', template: '<p>Ready</p>')
class ManualFailingWidget {
  ManualFailingWidget() {
    throw TestError('Manual defer failure');
  }
}

@Component(
  imports: [ManualFailingWidget],
  template: '''
    @boundary {
      @defer (on immediate) {
        <app-manual-failing-widget />
      } @placeholder {
        <p>Placeholder</p>
      }
    } @error {
      <p>Fallback: {{ \$error }}</p>
    }
  ''',
)
class ManualDeferHost {}

@Component(selector: 'child-cmp-defer', template: '<div>Child</div>')
class ChildCmpDefer implements OnInit {
  @override
  void ngOnInit() => throw TestError('Child Error');
}

@Component(
  imports: [ChildCmpDefer],
  template: '''
    @defer (when isVisible()) {
      @boundary {
        <child-cmp-defer></child-cmp-defer>
      } @error (let err) {
        <div id="fallback">Fallback: {{ err }}</div>
      }
    } @loading {
      <div id="loading">Loading...</div>
    }
  ''',
)
class AppDeferTest {
  final isVisible = signal(false);
}

@Component(selector: 'app-programmatic-failing-widget', template: '<p>Ready</p>')
class ProgrammaticFailingWidget {
  ProgrammaticFailingWidget() {
    throw TestError('Programmatic defer failure');
  }
}

@Component(imports: [ProgrammaticFailingWidget], template: '@defer (on immediate) { <app-programmatic-failing-widget /> }')
class DeferHost {}

// --- ngx specs ---------------------------------------------------------------

/// Listener errors are not rendering errors: the boundary keeps its main
/// content and the application's error handler gets them (Angular's
/// `handleUncaughtError` in `executeListenerWithErrorHandling`).
@Component(
  template: '''
    @boundary {
      <button id="boom" (click)="boom()">Boom</button> Main Content
    } @error {
      Fallback
    }
  ''',
)
class ListenerHost {
  void boom() => throw TestError('Listener Error');
}

/// `@boundary` inside an `@for`: each instance has its own state.
@Component(
  template: '''
    @for (item of items(); track item) {
      <span class="item">
        @boundary { ok {{ check(item) }} } @error { failed {{ item }} }
      </span>
    }
  ''',
)
class BoundaryInForHost {
  final items = signal(<int>[1, 2, 3]);
  final failing = signal(<int>{2});
  String check(int item) {
    if (failing().contains(item)) throw TestError('Item $item');
    return '$item';
  }
}

/// `@let` and template references inside the blocks, and an `@error`
/// view with nested control flow reading its context.
@Component(
  template: '''
    @boundary {
      @let value = compute();
      <b #main>{{ value }}</b>
    } @error (let e, retry = \$reset) {
      @if (show()) { <i (click)="retry()">{{ e }}</i> }
    }
  ''',
)
class ScopedHost {
  final fail = signal(false);
  final show = signal(true);
  String compute() {
    if (fail()) throw TestError('scoped');
    return 'v';
  }
}
