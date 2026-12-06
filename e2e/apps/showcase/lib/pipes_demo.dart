import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

/// Built-in pipes, with a fixed date and the UTC time zone so the output
/// does not depend on the machine.
@Component(
  selector: 'app-pipes',
  imports: [DatePipe, DecimalPipe, CurrencyPipe, PercentPipe, UpperCasePipe, LowerCasePipe, TitleCasePipe, SlicePipe, JsonPipe, KeyValuePipe],
  template: '''
<h2>Pipes</h2>
<dl>
  <dt>date</dt><dd id="p-date">{{ when | date: 'fullDate' : 'UTC' }} · {{ when | date: 'HH:mm:ss' : 'UTC' }} · {{ when | date: 'medium' : 'UTC' }}</dd>
  <dt>number</dt><dd id="p-number">{{ pi | number }} · {{ pi | number: '1.3-3' }} · {{ big | number: '1.0-0' }}</dd>
  <dt>currency</dt><dd id="p-currency">{{ price | currency }} · {{ price | currency: 'EUR' }} · {{ price | currency: 'BRL' : 'code' }}</dd>
  <dt>percent</dt><dd id="p-percent">{{ ratio | percent }} · {{ ratio | percent: '1.1-1' }}</dd>
  <dt>case</dt><dd id="p-case">{{ phrase | uppercase }} · {{ phrase | lowercase }} · {{ phrase | titlecase }}</dd>
  <dt>slice</dt><dd id="p-slice">{{ letters | slice: 1 : 4 }} · {{ phrase | slice: 0 : 5 }}</dd>
  <dt>json</dt><dd><pre id="p-json">{{ data | json }}</pre></dd>
  <dt>keyvalue</dt><dd id="p-keyvalue">@for (e of data | keyvalue; track e.key) {<span>{{ e.key }}={{ e.value }};</span>}</dd>
</dl>
''',
  styles: ['dl { display: grid; grid-template-columns: 90px 1fr; gap: 2px 8px; margin: 0; } dt { color: #6b7280; } dd { margin: 0; } pre { margin: 0; font: 12px Menlo, monospace; }'],
)
class PipesDemo {
  final when = DateTime.utc(2024, 3, 15, 13, 45, 30);
  final pi = 3.14159265;
  final big = 1234567.891;
  final price = 1234.5;
  final ratio = 0.4567;
  final phrase = 'hello ngx WORLD';
  final letters = ['a', 'b', 'c', 'd', 'e'];
  final data = <String, Object?>{'b': 2, 'a': 'one', 'c': true};
}
