// Transfer state tab (port of ng-devtools' transfer-state view).
import 'dart:convert';

import 'package:ngx_next/core.dart';

import 'devtools_client.dart';

@Component(
  selector: 'ngx-transfer-state-tab',
  template: '''
<div class="toolbar"><button (click)="client.loadTransferState()">Load transfer state</button></div>
@if (client.transferStateLoaded()) {
  @if (client.transferState() == null) {
    <p class="empty">No transfer state found.</p>
  } @else {
    <table class="providers">
      <tr><th>Key</th><th>Value</th></tr>
      @for (k of keys(); track k) {
        <tr><td>{{ k }}</td><td><pre>{{ valueOf(k) }}</pre></td></tr>
      }
    </table>
  }
}
''',
)
class TransferStateTab {
  final DevToolsClient client = inject<DevToolsClient>(DevToolsClient);

  List<String> keys() => (client.transferState()?.keys.toList() ?? <String>[])..sort();

  String valueOf(String key) {
    final v = client.transferState()?[key];
    try {
      return const JsonEncoder.withIndent('  ').convert(v);
    } on Object {
      return '$v';
    }
  }
}
