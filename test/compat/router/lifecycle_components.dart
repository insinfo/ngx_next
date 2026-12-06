// Port of ngrouter 4.0.0-dev.3 `test/lifecycle_test.dart` (components).
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE. Compiled by `dart run bin/ngx.dart build`.
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/compat/core/component_factory.dart';

import 'lifecycle_components.ngx.dart' as ng;

const instanceIdsToken = InjectionToken<Map<String, int>>('instanceIds');
const lifecycleLogToken = InjectionToken<List<String>>('lifecycleLog');

/// Records all lifecycle method invocations.
abstract class RouterLifecycleLogger
    implements
        CanActivate,
        CanDeactivate,
        CanNavigate,
        CanReuse,
        OnActivate,
        OnDeactivate,
        OnDestroy,
        OnInit {
  /// An identifier used to indicate which instance received a lifecycle call.
  late final String _identifier;

  /// An ordered list in which lifecycle invocations are recorded.
  final List<String> lifecycleLog;

  RouterLifecycleLogger(
    String name,
    Map<String, int> instanceIds,
    this.lifecycleLog,
  ) {
    final id = instanceIds.containsKey(name) ? instanceIds[name]! + 1 : 0;
    instanceIds[name] = id;
    _identifier = '$name[$id]';
  }

  @override
  Future<bool> canActivate(_, __) async {
    lifecycleLog.add('$_identifier.canActivate');
    return true;
  }

  @override
  Future<bool> canDeactivate(_, __) async {
    lifecycleLog.add('$_identifier.canDeactivate');
    return true;
  }

  @override
  Future<bool> canNavigate() async {
    lifecycleLog.add('$_identifier.canNavigate');
    return true;
  }

  @override
  Future<bool> canReuse(_, __) async {
    lifecycleLog.add('$_identifier.canReuse');
    return false;
  }

  @override
  void onActivate(_, __) {
    lifecycleLog.add('$_identifier.onActivate');
  }

  @override
  void onDeactivate(_, __) {
    lifecycleLog.add('$_identifier.onDeactivate');
  }

  @override
  void ngOnDestroy() {
    lifecycleLog.add('$_identifier.ngOnDestroy');
  }

  @override
  void ngOnInit() {
    lifecycleLog.add('$_identifier.ngOnInit');
  }
}

@Component(
  selector: 'first-child',
  template: '',
)
class FirstChildComponent extends RouterLifecycleLogger {
  static final RouteDefinition routeDefinition = RouteDefinition(
    path: 'first-child',
    component: const ComponentFactory<FirstChildComponent>(ng.FirstChildComponentNgDef),
    useAsDefault: true,
  );

  FirstChildComponent(
    @Inject(instanceIdsToken) Map<String, int> instanceIds,
    @Inject(lifecycleLogToken) List<String> lifecycleLog,
  ) : super('$FirstChildComponent', instanceIds, lifecycleLog);
}

@Component(
  selector: 'second-child',
  template: '',
)
class SecondChildComponent extends RouterLifecycleLogger {
  static final RouteDefinition routeDefinition = RouteDefinition(
    path: 'second-child',
    component: const ComponentFactory<SecondChildComponent>(ng.SecondChildComponentNgDef),
  );

  SecondChildComponent(
    @Inject(instanceIdsToken) Map<String, int> instanceIds,
    @Inject(lifecycleLogToken) List<String> lifecycleLog,
  ) : super('$SecondChildComponent', instanceIds, lifecycleLog);
}

@Component(
  selector: 'first-child',
  template: '',
)
class FirstReusableChildComponent extends RouterLifecycleLogger {
  static final RouteDefinition routeDefinition = RouteDefinition(
    path: 'first-reusable-child',
    component: const ComponentFactory<FirstReusableChildComponent>(ng.FirstReusableChildComponentNgDef),
    useAsDefault: true,
  );

  FirstReusableChildComponent(
    @Inject(instanceIdsToken) Map<String, int> instanceIds,
    @Inject(lifecycleLogToken) List<String> lifecycleLog,
  ) : super('$FirstReusableChildComponent', instanceIds, lifecycleLog);

  @override
  Future<bool> canReuse(_, __) async {
    await super.canReuse(_, __);
    return true;
  }
}

@Component(
  selector: 'cant-navigate-child',
  template: '',
)
class CantNavigateChildComponent extends RouterLifecycleLogger {
  static final RouteDefinition routeDefinition = RouteDefinition(
    path: 'cant-navigate-child',
    component: const ComponentFactory<CantNavigateChildComponent>(ng.CantNavigateChildComponentNgDef),
    useAsDefault: true,
  );

  CantNavigateChildComponent(
    @Inject(instanceIdsToken) Map<String, int> instanceIds,
    @Inject(lifecycleLogToken) List<String> lifecycleLog,
  ) : super('$CantNavigateChildComponent', instanceIds, lifecycleLog);

  @override
  Future<bool> canNavigate() async {
    await super.canNavigate();
    return false;
  }
}

@Component(
  selector: 'parent',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class ParentComponent extends RouterLifecycleLogger {
  static final RouteDefinition routeDefinition = RouteDefinition(
    path: 'parent',
    component: const ComponentFactory<ParentComponent>(ng.ParentComponentNgDef),
    useAsDefault: true,
  );

  final List<RouteDefinition> routes = [
    FirstChildComponent.routeDefinition,
    SecondChildComponent.routeDefinition,
  ];

  ParentComponent(
    @Inject(instanceIdsToken) Map<String, int> instanceIds,
    @Inject(lifecycleLogToken) List<String> lifecycleLog,
  ) : super('$ParentComponent', instanceIds, lifecycleLog);
}

@Component(
  selector: 'reusable-parent',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class ReusableParentComponent extends RouterLifecycleLogger {
  static final RouteDefinition routeDefinition = RouteDefinition(
    path: 'reusable-parent',
    component: const ComponentFactory<ReusableParentComponent>(ng.ReusableParentComponentNgDef),
    useAsDefault: true,
  );

  final List<RouteDefinition> routes = [
    FirstChildComponent.routeDefinition,
    SecondChildComponent.routeDefinition,
  ];

  ReusableParentComponent(
    @Inject(instanceIdsToken) Map<String, int> instanceIds,
    @Inject(lifecycleLogToken) List<String> lifecycleLog,
  ) : super('$ReusableParentComponent', instanceIds, lifecycleLog);

  @override
  Future<bool> canReuse(_, __) async {
    await super.canReuse(_, __);
    return true;
  }
}

@Component(
  selector: 'first-parent',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class FirstParentComponent extends RouterLifecycleLogger {
  static final RouteDefinition routeDefinition = RouteDefinition(
    path: 'first-parent',
    component: const ComponentFactory<FirstParentComponent>(ng.FirstParentComponentNgDef),
    useAsDefault: true,
  );

  final List<RouteDefinition> routes = [
    FirstChildComponent.routeDefinition,
  ];

  FirstParentComponent(
    @Inject(instanceIdsToken) Map<String, int> instanceIds,
    @Inject(lifecycleLogToken) List<String> lifecycleLog,
  ) : super('$FirstParentComponent', instanceIds, lifecycleLog);
}

@Component(
  selector: 'second-parent',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class SecondParentComponent extends RouterLifecycleLogger {
  static final RouteDefinition routeDefinition = RouteDefinition(
    path: 'second-parent',
    component: const ComponentFactory<SecondParentComponent>(ng.SecondParentComponentNgDef),
  );

  final List<RouteDefinition> routes = [
    SecondChildComponent.routeDefinition,
  ];

  SecondParentComponent(
    @Inject(instanceIdsToken) Map<String, int> instanceIds,
    @Inject(lifecycleLogToken) List<String> lifecycleLog,
  ) : super('$SecondParentComponent', instanceIds, lifecycleLog);
}

@Component(
  selector: 'first-reusable-parent',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class FirstReusableParentComponent extends RouterLifecycleLogger {
  static final RouteDefinition routeDefinition = RouteDefinition(
    path: 'first-reusable-parent',
    component: const ComponentFactory<FirstReusableParentComponent>(ng.FirstReusableParentComponentNgDef),
    useAsDefault: true,
  );

  final List<RouteDefinition> routes = [
    FirstChildComponent.routeDefinition,
  ];

  FirstReusableParentComponent(
    @Inject(instanceIdsToken) Map<String, int> instanceIds,
    @Inject(lifecycleLogToken) List<String> lifecycleLog,
  ) : super('$FirstReusableParentComponent', instanceIds, lifecycleLog);

  @override
  Future<bool> canReuse(_, __) async {
    await super.canReuse(_, __);
    return true;
  }
}

@Component(
  selector: 'test-navigate-to-sibling',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class TestNavigateToSibling {
  final List<String> lifecycleLog;
  final Router router;
  final List<RouteDefinition> routes = [
    FirstChildComponent.routeDefinition,
    SecondChildComponent.routeDefinition,
  ];

  TestNavigateToSibling(@Inject(lifecycleLogToken) this.lifecycleLog, this.router);
}

@Component(
  selector: 'test-navigate-to-sibling-from-reusable-child',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class TestNavigateToSiblingFromReusableChild {
  final List<String> lifecycleLog;
  final Router router;
  final List<RouteDefinition> routes = [
    FirstReusableChildComponent.routeDefinition,
    SecondChildComponent.routeDefinition,
  ];

  TestNavigateToSiblingFromReusableChild(
      @Inject(lifecycleLogToken) this.lifecycleLog, this.router);
}

@Component(
  selector: 'test-navigate-to-nested-sibling',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class TestNavigateToNestedSibling {
  final List<String> lifecycleLog;
  final Router router;
  final List<RouteDefinition> routes = [
    ParentComponent.routeDefinition,
  ];

  TestNavigateToNestedSibling(
      @Inject(lifecycleLogToken) this.lifecycleLog, this.router);
}

@Component(
  selector: 'test-navigate-to-nested-sibling-with-shared-parent',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class TestNavigateToNestedSiblingWithSharedParent {
  final List<String> lifecycleLog;
  final Router router;
  final List<RouteDefinition> routes = [
    ReusableParentComponent.routeDefinition,
  ];

  TestNavigateToNestedSiblingWithSharedParent(
      @Inject(lifecycleLogToken) this.lifecycleLog, this.router);
}

@Component(
  selector: 'test-navigate-between-nested-routes',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class TestNavigateBetweenNestedRoutes {
  final List<String> lifecycleLog;
  final Router router;
  final List<RouteDefinition> routes = [
    FirstParentComponent.routeDefinition,
    SecondParentComponent.routeDefinition,
  ];

  TestNavigateBetweenNestedRoutes(
      @Inject(lifecycleLogToken) this.lifecycleLog, this.router);
}

@Component(
  selector: 'test-navigate-between-nested-routes-with-reusable-parent',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class TestNavigateBetweenNestedRoutesWithReusableParent {
  final List<String> lifecycleLog;
  final Router router;
  final List<RouteDefinition> routes = [
    FirstReusableParentComponent.routeDefinition,
    SecondParentComponent.routeDefinition,
  ];

  TestNavigateBetweenNestedRoutesWithReusableParent(
      @Inject(lifecycleLogToken) this.lifecycleLog, this.router);
}

@Component(
  selector: 'test-navigate-between-nested-routes-with-same-reusable-parent',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class TestNavigateBetweenNestedRoutesWithSameReusableParent {
  final List<String> lifecycleLog;
  final Router router;
  final List<RouteDefinition> routes = [
    RouteDefinition(
      path: 'first-reusable-parent',
      component: const ComponentFactory<ReusableParentComponent>(ng.ReusableParentComponentNgDef),
      useAsDefault: true,
    ),
    RouteDefinition(
      path: 'second-reusable-parent',
      component: const ComponentFactory<ReusableParentComponent>(ng.ReusableParentComponentNgDef),
    ),
  ];

  TestNavigateBetweenNestedRoutesWithSameReusableParent(
      @Inject(lifecycleLogToken) this.lifecycleLog, this.router);
}

@Component(
  selector: 'test-prevent-navigation',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class TestPreventNavigation {
  final List<String> lifecycleLog;
  final Router router;
  final List<RouteDefinition> routes = [
    CantNavigateChildComponent.routeDefinition,
    SecondChildComponent.routeDefinition,
  ];

  TestPreventNavigation(@Inject(lifecycleLogToken) this.lifecycleLog, this.router);
}

@Component(
  selector: 'test-redirect-to-sibiling',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class TestRedirectToSibling {
  final List<String> lifecycleLog;
  final Router router;
  final List<RouteDefinition> routes = [
    FirstChildComponent.routeDefinition,
    SecondChildComponent.routeDefinition,
    RouteDefinition.redirect(
      path: '.+',
      redirectTo: SecondChildComponent.routeDefinition.path,
    ),
  ];

  TestRedirectToSibling(@Inject(lifecycleLogToken) this.lifecycleLog, this.router);
}
