// Components of the Angular Elements specs.
import 'package:ngx_next/core.dart';
import 'package:web/web.dart' as web;

bool truthy(Object? value) => value != null && value != false && value != '' && value != 0;

@Directive(selector: '[cdTracker]')
class CdTrackerDir implements DoCheck {
  final parent = inject<StrategyCmp>(StrategyCmp);

  @override
  void ngDoCheck() => parent.cdCalls++;
}

@Component(
  template: '''
    <ng-container cdTracker></ng-container>
    <ng-content select="content-1"></ng-content>
    <ng-content select="content-2"></ng-content>
  ''',
  changeDetection: ChangeDetectionStrategy.eager,
  imports: [CdTrackerDir],
)
class StrategyCmp implements OnChanges {
  @Output('templateOutput1')
  final EventEmitter<Object?> output1 = EventEmitter<Object?>();
  final output3 = output<Object?>(alias: 'templateOutput3');

  @Input()
  Object? fooFoo;
  @Input('my-bar-bar')
  Object? barBar;
  @Input()
  Object? falsyNull;
  @Input()
  Object? falsyEmpty;
  @Input()
  Object? falsyFalse;
  @Input()
  Object? falsyZero;

  final List<Map<String, SimpleChange>> simpleChanges = [];
  int cdCalls = 0;

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) => simpleChanges.add(changes);
}

void Function() onDriverChecked = () {};

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '')
class DriverCmp implements AfterViewChecked {
  @override
  void ngAfterViewChecked() => onDriverChecked();
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: 'TestComponent|foo({{ fooFoo }})|bar({{ barBar }})')
class TestCmp {
  @Input()
  String? fooFoo = 'foo';
  @Input('barbar')
  String? barBar;
  @Input(null, false, truthy)
  bool fooTransformed = false;
  final fooSignal = input<String?>(null);
  final bazBaz = output<bool>();
  final quxQux = output<Object>(alias: 'quxqux');
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: 'signal({{ fooSignal() }})')
class SignalCmp {
  @Input()
  WritableSignal<String?> fooFoo = signal<String?>(null);
  final fooSignal = input<String?>(null);
  final count = model(0);
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: 'Hello, standalone element!')
class HelloCmp {}

@Component(
  selector: 'default-slot-el',
  template: '<div class="slotparent"><slot></slot></div>',
  changeDetection: ChangeDetectionStrategy.eager,
  encapsulation: ViewEncapsulation.shadowDom,
)
class DefaultSlotCmp {}

@Component(
  selector: 'named-slots-el',
  template: '<div class="slotparent"><slot name="header"></slot><slot name="body"></slot></div>',
  changeDetection: ChangeDetectionStrategy.eager,
  encapsulation: ViewEncapsulation.shadowDom,
)
class NamedSlotsCmp {}

@Component(
  selector: 'slot-events-el',
  template: r'<slot (slotchange)="onSlotChange($event)"></slot>',
  changeDetection: ChangeDetectionStrategy.eager,
  encapsulation: ViewEncapsulation.shadowDom,
)
class SlotEventsCmp {
  @Input()
  List<Object?> slotEvents = [];
  final slotEventsChange = output<Object?>();

  void onSlotChange(Object? event) {
    slotEvents.add('event');
    slotEventsChange.emit(event);
  }
}

@Component(
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<b><ng-content select="[first]" /></b><i><ng-content /></i>',
)
class ProjectingCmp {
  final host = inject<ElementRef<Object>>(ElementRef);
  web.HTMLElement get element => host.nativeElement as web.HTMLElement;
}
