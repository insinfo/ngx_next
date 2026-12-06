import 'package:ngx_next/core.dart';

import 'charts.dart';
import 'gauge.dart';
import 'shared.dart';

@Component(selector: 'heavy-cmp', template: 'heavy {{ label }}')
class Heavy {
  @Input()
  String label = '';
}

@Component(
  selector: 'app-root',
  imports: [Heavy, LazyChart, ShoutPipe, SharedBadge, OtherWidget, LazyGauge],
  template: '''
<section id="idle">@defer { <heavy-cmp label="idle"></heavy-cmp> } @placeholder { <i>p-idle</i> }</section>
<section id="imm">@defer (on immediate) { <heavy-cmp label="imm"></heavy-cmp> } @placeholder { <i>p-imm</i> }</section>
<section id="when">@defer (when ready()) { <heavy-cmp label="when"></heavy-cmp> } @placeholder { <i>p-when</i> } @loading { <i>l-when</i> }</section>
<section id="hover">@defer (on hover(btn); prefetch on idle) { <heavy-cmp label="hover"></heavy-cmp> } @placeholder { <i>p-hover</i> }</section>
<button #btn>b</button>
<section id="inter">@defer (on interaction) { <heavy-cmp label="inter"></heavy-cmp> } @placeholder { <b>p-inter</b> }</section>
<section id="timer">@defer (on timer(20ms)) { done } @placeholder (minimum 10ms) { <i>p-timer</i> } @loading (after 200ms; minimum 50ms) { <i>l-timer</i> }</section>
<section id="for">@for (x of items; track x) { @defer (on immediate) { <heavy-cmp [label]="x"></heavy-cmp> } }</section>
@if (show()) { <section id="nested">@defer (on viewport(outer)) { nested } @placeholder { <i>p-nested</i> }</section> }
<p #outer>outer</p>
<section id="chart">@defer (when ready()) { <lazy-chart></lazy-chart> {{ 'pipe' | shout }} <shared-badge></shared-badge> <other-widget></other-widget> } @placeholder { <i>p-chart</i> }</section>
<shared-badge></shared-badge>
<section id="gauge">@defer (on hover(gaugeBtn); prefetch on immediate) { <lazy-gauge></lazy-gauge> } @placeholder { <i>p-gauge</i> }</section>
<button #gaugeBtn>g</button>
''',
)
class App {
  final ready = signal(false);
  final show = signal(true);
  final items = <String>['a', 'b'];
  final version = sharedVersion;
}
