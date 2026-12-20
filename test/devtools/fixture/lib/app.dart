import 'package:ngx_next/core.dart';

@Injectable()
class Logger {
  final lines = <String>[];
  void log(String line) => lines.add(line);
}

@Directive(selector: '[tip]')
class Tip {
  final tip = input('', alias: 'tip');
  int shown = 0;
}

@Component(selector: 'x-item', changeDetection: ChangeDetectionStrategy.eager, template: '<span>{{ label() }}</span>')
class Item implements OnInit {
  final label = input.required<String>();
  final picked = output<String>();
  final logger = inject<Logger>(Logger);
  int inits = 0;

  @override
  void ngOnInit() {
    inits++;
    logger.log('init ${label()}');
  }

  void pick() => picked.emit(label());
}

@Component(selector: 'x-panel', changeDetection: ChangeDetectionStrategy.eager, template: '<section><ng-content></ng-content></section>')
class Panel {
  String heading = 'Panel';
}

@Component(
  selector: 'app-root',
  imports: [Item, Panel, Tip],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<h1 [tip]="'hello'">{{ title }}</h1>
<x-panel><x-item label="projected" (picked)="onPicked(\$event)"></x-item></x-panel>
@if (show()) {<x-item [label]="'cond'"></x-item>}
<button (click)="inc()">{{ count() }}</button>
@for (tag of tags; track tag) {<i [tip]="tag"></i>}
@defer (when false) {<b></b>} @placeholder {<em>later</em>}
''',
)
class AppRoot {
  String title = 'Devtools';
  final count = signal(0);
  final show = signal(true);
  final tags = <String>['a', 'b'];
  final meta = <String, Object?>{
    'k': 1,
    'nested': {'deep': true},
  };
  final picked = <String>[];
  late final doubled = computed(() => count() * 2);
  final int _secret = 1;

  int get twice => count() * 2 + _secret - 1;

  void inc() => count.update((c) => c + 1);

  void onPicked(String s) => picked.add(s);
}
