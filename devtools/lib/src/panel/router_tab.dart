// Router tab (port of ng-devtools' router-tree, read-only list layout).
import 'package:ngx_next/core.dart';
import 'package:ngx_next/devtools_protocol.dart';

import 'devtools_client.dart';

@Component(
  selector: 'ngx-router-tab',
  template: '''
<div class="toolbar">
  <button (click)="client.loadRoutes()">Load routes</button>
  <span class="muted">Click a route path to navigate to it.</span>
</div>
@for (r of client.routeRows(); track \$index) {
  <div class="route" [class.active]="r.route.isActive" [style.padding-left.px]="8 + r.depth * 16">
    <a class="path" (click)="navigate(r.route)">{{ r.route.path }}</a>
    <span class="component">{{ r.route.component }}</span>
    @if (r.route.isLazy) {<span class="badge">lazy</span>}
    @if (r.route.isAux) {<span class="badge">aux</span>}
    @if (r.route.redirectTo != null) {<span class="muted">→ {{ r.route.redirectTo }}</span>}
    @if (guards(r.route).isNotEmpty) {<span class="muted">guards: {{ guards(r.route) }}</span>}
    @if (r.route.title != null) {<span class="muted">title: {{ r.route.title }}</span>}
  </div>
} @empty {
  <p class="empty">No routes. The application may not use the ngx router.</p>
}
''',
)
class RouterTab {
  final DevToolsClient client = inject<DevToolsClient>(DevToolsClient);

  void navigate(Route r) {
    if (r.path == 'App Root' || r.path.contains(':') || r.path.contains('[')) return;
    client.navigate(r.path);
  }

  String guards(Route r) => [
        ...?r.canActivateGuards,
        ...?r.canActivateChildGuards,
        ...?r.canMatchGuards,
        ...?r.canDeactivateGuards,
      ].join(', ');
}
