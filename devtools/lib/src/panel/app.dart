// Root of the DevTools panel (port of ng-devtools' devtools.component +
// devtools-tabs).
import 'package:ngx_next/core.dart';

import 'components_tab.dart';
import 'devtools_client.dart';
import 'injector_tab.dart';
import 'profiler_tab.dart';
import 'router_tab.dart';
import 'transfer_state_tab.dart';

@Component(
  selector: 'ngx-devtools',
  imports: [ComponentsTab, ProfilerTab, RouterTab, InjectorTab, TransferStateTab],
  template: '''
<nav class="tabs">
  @for (t of tabs; track t) {
    <button [class.active]="tab() == t" (click)="tab.set(t)">{{ t }}</button>
  }
  <span class="spacer"></span>
  @if (client.frames().length > 1) {
    <select (change)="selectFrame(\$event)">
      @for (f of frames(); track f.id) {
        <option [value]="f.id.toString()" [selected]="client.selectedFrameId() == f.id">{{ f.name }} ({{ f.url }})</option>
      }
    </select>
  }
  <span class="muted">{{ status() }}</span>
</nav>
@if (client.availability() == null) {
  <p class="empty">Waiting for an ngx_next application in dev mode…</p>
} @else if (!client.availability()!.devMode) {
  <p class="empty">The application runs in production mode; DevTools needs a dev build.</p>
} @else {
  @switch (tab()) {
    @case ('Components') {<ngx-components-tab></ngx-components-tab>}
    @case ('Profiler') {<ngx-profiler-tab></ngx-profiler-tab>}
    @case ('Router') {<ngx-router-tab></ngx-router-tab>}
    @case ('Injectors') {<ngx-injector-tab></ngx-injector-tab>}
    @case ('Transfer state') {<ngx-transfer-state-tab></ngx-transfer-state-tab>}
  }
}
''',
)
class DevToolsApp {
  final DevToolsClient client = inject<DevToolsClient>(DevToolsClient);
  final tabs = const ['Components', 'Profiler', 'Router', 'Injectors', 'Transfer state'];
  final tab = signal('Components');

  List<Frame> frames() => client.frames().values.toList();

  void selectFrame(DomEvent e) {
    final id = int.tryParse(e.target?.value ?? '');
    if (id != null) client.inspectFrame(id);
  }

  String status() {
    final a = client.availability();
    if (a == null) return 'not connected';
    return 'ngx ${a.version ?? '?'}';
  }
}
