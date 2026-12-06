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
<button id="tpl-call-false" (click)="no()"></button>
<button id="tpl-literal-false" (click)="false"></button>
<button id="tpl-assign-false" (click)="flag = false"></button>
<button id="tpl-member-false" (click)="flag"></button>
<button id="tpl-call-true" (click)="yes()"></button>
<button id="tpl-call-void" (click)="count()"></button>
<button id="tpl-chain" (click)="count(); no()"></button>
''',
)
class HostListenerApp {
  int submits = 0;
  bool flag = true;
  int clicks = 0;
  bool no() => false;
  bool yes() => true;
  void count() => clicks++;
  final group = FormGroup({});
}
