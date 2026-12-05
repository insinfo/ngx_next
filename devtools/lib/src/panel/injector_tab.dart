// Injector tab: resolution path of the selected element and the providers
// of each injector (port of ng-devtools' injector-tree, list layout).
import 'package:ngx_next/core.dart';
import 'package:ngx_next/devtools_protocol.dart';

import 'devtools_client.dart';

@Component(
  selector: 'ngx-injector-tab',
  template: '''
@if (client.selectedNode() == null) {
  <p class="empty">Select an element in the Components tab to see its injector resolution path.</p>
} @else {
  <div class="split">
    <section class="pane">
      <h4>Resolution path</h4>
      @for (inj of path(); track inj.id) {
        <div class="injector" [class.selected]="client.selectedInjector()?.id == inj.id"
             [class.element]="inj.type == 'element'" (click)="client.selectInjector(inj)">
          <span class="name">{{ inj.name }}</span>
          <span class="muted">{{ inj.type }}{{ inj.providers != null ? ' · ' + inj.providers.toString() + ' providers' : '' }}</span>
        </div>
      } @empty {
        <p class="empty">No dependency injection data (the backend reports dependencyInjection unsupported).</p>
      }
    </section>
    <section class="pane">
      @if (client.selectedInjector() != null) {
        <h4>Providers of {{ client.selectedInjector()!.name }}</h4>
        <table class="providers">
          <tr><th>Token</th><th>Type</th><th></th></tr>
          @for (p of client.providers(); track \$index) {
            <tr>
              <td>{{ p.token }}@if (p.isViewProvider) {<span class="badge">view</span>}</td>
              <td>{{ p.type }}{{ p.multi ? ' (multi)' : '' }}</td>
              <td><button (click)="client.logProvider(p)">Log</button></td>
            </tr>
          }
        </table>
      }
    </section>
  </div>
}
''',
)
class InjectorTab {
  final DevToolsClient client = inject<DevToolsClient>(DevToolsClient);

  List<SerializedInjector> path() => client.selectedNode()?.resolutionPath ?? const [];
}
