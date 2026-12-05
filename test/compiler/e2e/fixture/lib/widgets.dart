import 'package:ngx_next/core.dart';

@Pipe('shout')
class ShoutPipe {
  int calls = 0;
  String transform(String value, [String suffix = '!']) {
    calls++;
    return '${value.toUpperCase()}$suffix';
  }
}

@Directive(selector: '[highlight]', host: {'[class.hl]': 'on()', 'role': 'note', '(click)': 'clicked()'})
class Highlight {
  final on = input(true, alias: 'highlight');
  int clicks = 0;
  void clicked() => clicks++;
}

@Component(
  selector: 'x-card',
  template: '<header><ng-content select="[card-title]"></ng-content></header>'
      '<section><ng-content></ng-content></section>'
      '<footer><ng-content select="footer">no footer</ng-content></footer>',
)
class Card {}

@Component(
  selector: 'x-counter',
  template: '<button (click)="inc()">{{ label() }}: {{ count() }}</button>',
)
class Counter implements OnInit, OnChanges {
  final label = input.required<String>();
  final count = model(0);
  final changed = output<int>();
  @Input()
  String? note;
  final log = <String>[];

  void inc() {
    count.update((c) => c + 1);
    changed.emit(count());
  }

  @override
  void ngOnInit() => log.add('init');

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) => log.add('changes:${(changes.keys.toList()..sort()).join(',')}');
}

@Directive(selector: '[xUnless]')
class Unless {
  final TemplateRef<Object?> _tpl = inject<TemplateRef<Object?>>(TemplateRef);
  final ViewContainerRef _vcr = inject<ViewContainerRef>(ViewContainerRef);
  bool _has = false;

  @Input()
  set xUnless(bool hide) {
    if (!hide && !_has) {
      _vcr.createEmbeddedView(_tpl, {r'$implicit': 'ctx-value'});
      _has = true;
    } else if (hide && _has) {
      _vcr.clear();
      _has = false;
    }
  }
}

const greeting = InjectionToken<String>('greeting');

/// Renders its template with an embedded-view injector providing [greeting].
@Directive(selector: '[withGreeting]')
class WithGreeting {
  WithGreeting() {
    final vcr = inject<ViewContainerRef>(ViewContainerRef);
    final tpl = inject<TemplateRef<Object?>>(TemplateRef);
    vcr.createEmbeddedView(tpl, null,
        injector: Injector.create(providers: [ValueProvider(greeting, 'hi from embedded')]));
  }
}

@Component(selector: 'x-greet', template: '{{ text }}|{{ injectorKind }}')
class Greet {
  final String text = inject<String>(greeting);
  final String injectorKind = inject<Injector>(Injector).runtimeType.toString();
}
