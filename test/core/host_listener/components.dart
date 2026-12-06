import 'package:ngx_next/core.dart';
import 'package:ngx_next/forms.dart';

/// `host` listener returning false.
@Directive(selector: '[hostFalse]', host: {'(click)': 'onClick()'})
class HostFalse {
  bool onClick() => false;
}

/// `@HostListener` returning false.
@Directive(selector: '[listenerFalse]')
class ListenerFalse {
  @HostListener('click', [r'$event'])
  bool onClick(Object? event) => false;
}

/// Host listeners returning true or nothing keep the default action.
@Directive(selector: '[hostTrue]', host: {'(click)': 'onClick()', '(keydown)': 'onKey()'})
class HostTrue {
  int keys = 0;
  bool onClick() => true;
  void onKey() => keys++;
}

@Component(
  selector: 'host-listener-app',
  imports: [HostFalse, ListenerFalse, HostTrue, FormsModule, ReactiveFormsModule],
  template: '''
<button id="host-false" hostFalse></button>
<button id="listener-false" listenerFalse></button>
<button id="host-true" hostTrue></button>
<form id="ng-form" (ngSubmit)="submits = submits + 1"></form>
<form id="group-form" [formGroup]="group" (ngSubmit)="submits = submits + 1"></form>
''',
)
class HostListenerApp {
  int submits = 0;
  final group = FormGroup({});
}
