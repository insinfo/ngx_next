// Dependencies only `@defer` blocks of app.dart use: loaded with them.
import 'package:ngx_next/core.dart';

@Injectable()
class ChartData {
  String get title => 'data';
}

@Pipe('shout')
class ShoutPipe {
  String transform(String value) => '${value.toUpperCase()}!';
}

@Component(
  selector: 'lazy-chart',
  imports: [ShoutPipe],
  template: '<b class="chart">lazy-chart-marker {{ data.title | shout }}</b>',
)
class LazyChart {
  final data = inject<ChartData>(ChartData);
}
