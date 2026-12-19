// Components of the router error boundary specs.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';

/// What the components do, set by each test.
class Spec {
  static Object Function()? onCreate;
  static Object Function()? onInit;
  static int created = 0;
  static RouterOutlet? outlet;
  static Object? errorComponent;

  static void reset() {
    onCreate = null;
    onInit = null;
    created = 0;
    outlet = null;
    errorComponent = null;
  }
}

/// Throws the values given by [Spec], if any.
@Component(template: 'Primary Content')
class FlakyCmp implements OnInit {
  FlakyCmp() {
    Spec.created++;
    final error = Spec.onCreate?.call();
    // ignore: only_throw_errors
    if (error != null) throw error;
  }

  @override
  void ngOnInit() {
    final error = Spec.onInit?.call();
    // ignore: only_throw_errors
    if (error != null) throw error;
  }
}

@Component(template: 'Error caught: {{ error }}')
class ErrorCmp {
  @Input()
  Object? error;
}

@Component(template: 'Typed error: {{ error?.message }}')
class TypedErrorCmp {
  @Input()
  FormatException? error;
}

@Component(template: 'Static Fallback')
class StaticErrorCmp {}

@Component(template: '')
class BuggyErrorCmp {
  BuggyErrorCmp() {
    throw Exception('ErrorComponent Crash');
  }
}

@Component(template: 'Failed: {{ error }}')
class OutletErrorCmp {
  OutletErrorCmp() {
    Spec.outlet = inject<RouterOutlet>(RouterOutlet);
    Spec.errorComponent = this;
  }

  @Input()
  Object? error;
}

@Component(template: '{{ error }}|{{ id }}|{{ title }}')
class CollidingErrorCmp {
  @Input()
  Object? error;
  @Input()
  String? id;
  @Input()
  String? title;
}

@Component(template: 'Destination Reached')
class DestinationCmp {}

@Component(template: '<h1>Parent Layout</h1><router-outlet />', imports: [RouterOutlet])
class ParentCmp {}

@Component(
  template: '<router-outlet (activate)="activated.add(\$event)" (deactivate)="deactivated.add(\$event)" />',
  imports: [RouterOutlet],
)
class EventsCmp {
  final List<Object?> activated = [];
  final List<Object?> deactivated = [];
}

@Component(template: '''
<h1>Boundary Layout</h1>
@if (true) {
  @boundary {
    <router-outlet />
  } @error {
    <p>Caught by template boundary: {{ \$error }}</p>
  }
}
''', imports: [RouterOutlet])
class BoundaryCmp {}

@Component(selector: 'crashing-widget', template: '')
class CrashingWidget implements OnInit {
  @override
  void ngOnInit() => throw Exception('Widget Crash');
}

@Component(template: '''
<h2>Child Content</h2>
@boundary {
  <crashing-widget />
} @error {
  <p>Caught locally: {{ \$error }}</p>
}
''', imports: [CrashingWidget])
class ChildWithBoundaryCmp {}
