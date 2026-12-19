// Directives of the TestBed.createDirective specs.
import 'package:ngx_next/core.dart';

final List<String> log = [];

@Directive(selector: 'my-dir', host: {'[class.on]': 'on()', '(click)': 'clicked.emit("x")'})
class ElementDir implements OnInit, OnDestroy {
  final on = input(false);
  final clicked = output<String>();

  @override
  void ngOnInit() => log.add('init ${on()}');

  @override
  void ngOnDestroy() => log.add('destroy');
}

@Directive(selector: '[attrDir]')
class AttrDir {
  final tag = inject<ElementRef<Object>>(ElementRef);
}

@Directive(selector: 'a[multi], button[multi]')
class MultiDir {}

@Directive(selector: 'a[same], a.other')
class SameDir {}
