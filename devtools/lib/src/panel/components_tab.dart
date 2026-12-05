// Components tab: directive forest + property explorer (port of
// ng-devtools' directive-explorer, directive-forest and property-view).
import 'package:ngx_next/core.dart';
import 'package:ngx_next/devtools_protocol.dart';

import 'devtools_client.dart';

@Component(
  selector: 'ngx-components-tab',
  template: '''
<div class="split">
  <section class="pane tree">
    <div class="toolbar">
      <button [class.active]="client.inspecting()" (click)="toggleInspector()" title="Select an element in the page">Inspect</button>
      <button (click)="client.refreshComponentTree()">Refresh</button>
      <input class="filter" placeholder="Filter" [value]="filter()" (input)="setFilter(\$event)">
    </div>
    @for (row of client.treeRows(); track row.key) {
      @if (matches(row)) {
        <div class="row"
             [class.selected]="isSelected(row)"
             [class.hovered]="isHovered(row)"
             [class.static]="row.node.isStatic"
             [style.padding-left.px]="8 + row.depth * 14"
             (click)="client.selectNode(row.position)"
             (mouseenter)="client.highlight(row.position)"
             (mouseleave)="client.removeHighlight()">
          <span class="twisty" (click)="toggle(row, \$event)">{{ row.hasChildren ? (row.expanded ? '▾' : '▸') : ' ' }}</span>
          <span [class.component]="row.node.component != null" class="name">{{ row.label }}</span>
          @for (d of row.directiveNames; track \$index) {<span class="directive">[{{ d }}]</span>}
          @if (row.node.changeDetection == 'ng-on-push') {<span class="badge">OnPush</span>}
        </div>
      }
    } @empty {
      <p class="empty">No components found. Is this an ngx_next app running in dev mode?</p>
    }
  </section>
  <section class="pane props">
    @if (client.selectedNode() != null) {
      <div class="toolbar">
        <strong>{{ selectedLabel() }}</strong>
        <button (click)="client.logValue(null, null)" title="Log the instance to the console">Log</button>
        <button (click)="client.loadSignalGraph()">Signals</button>
      </div>
      @for (row of client.propertyRows(); track row.key) {
        @if (row.depth == 0 && isFirstOf(row)) {
          <div class="directive-header">{{ row.directive }}</div>
        }
        <div class="prop" [style.padding-left.px]="8 + row.depth * 14">
          <span class="twisty" (click)="client.toggleProperty(row)">{{ row.descriptor.expandable ? (row.expanded ? '▾' : '▸') : ' ' }}</span>
          <span class="key">{{ row.name }}</span>:
          @if (row.descriptor.editable) {
            <input class="edit" [value]="editText(row)" (keydown.enter)="commit(row, \$event)" (blur)="commit(row, \$event)">
          } @else {
            <span class="value" [class.signal]="row.descriptor.containerType != null">{{ row.descriptor.preview }}</span>
          }
        </div>
      } @empty {
        <p class="empty">No properties.</p>
      }
      @if (client.signalGraph() != null) {
        <h4>Signal graph</h4>
        @for (n of client.signalGraph()!.nodes; track n.id) {
          <div class="signal-node">{{ n.kind }} <b>{{ n.label ?? n.id }}</b> = {{ n.preview.preview }}</div>
        }
      }
    } @else {
      <p class="empty">Select a component or directive.</p>
    }
  </section>
</div>
''',
)
class ComponentsTab {
  final DevToolsClient client = inject<DevToolsClient>(DevToolsClient);
  final filter = signal('');

  void toggleInspector() => client.setInspecting(!client.inspecting());

  void setFilter(DomEvent e) => filter.set(e.target?.value ?? '');

  bool matches(TreeRow row) {
    final f = filter().trim().toLowerCase();
    if (f.isEmpty) return true;
    return row.label.toLowerCase().contains(f) || row.directiveNames.any((d) => d.toLowerCase().contains(f));
  }

  bool isSelected(TreeRow row) {
    final p = client.selectedPosition();
    return p != null && p.join('.') == row.key;
  }

  bool isHovered(TreeRow row) {
    final id = client.hoveredComponentId();
    return id != null && row.node.component?.id == id;
  }

  void toggle(TreeRow row, DomEvent e) {
    e.stopPropagation();
    client.toggleCollapsed(row);
  }

  String selectedLabel() {
    final pos = client.selectedPosition();
    if (pos == null) return '';
    for (final r in client.treeRows()) {
      if (r.key == pos.join('.')) return r.label;
    }
    return '';
  }

  bool isFirstOf(PropertyRow row) {
    for (final r in client.propertyRows()) {
      if (r.directive == row.directive) return identical(r, row);
    }
    return false;
  }

  String editText(PropertyRow row) {
    final d = row.descriptor;
    if (d.type == PropType.string) return '${d.value ?? ''}';
    return d.preview;
  }

  void commit(PropertyRow row, DomEvent e) {
    final text = e.target?.value ?? '';
    if (text == editText(row)) return;
    client.updateProperty(row, parseEditedValue(text, row.descriptor.type));
  }
}
