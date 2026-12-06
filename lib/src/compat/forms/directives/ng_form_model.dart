// Ported from ngforms 5.0.0-dev.3 `lib/src/directives/ng_form_model.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in the parent directory.
import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../model.dart' show AbstractControlGroup;
import '../validators.dart';
import 'abstract_form.dart' show AbstractForm;
import 'control_container.dart' show ControlContainer;
import 'ng_control.dart' show NgControl;
import 'ng_control_group.dart';
import 'shared.dart' show setUpControl, setUpControlGroup, composeValidators;
import 'validators.dart' show ValidatorFn;

/// Binds an existing control group to a DOM element.
///
/// ### Example
///
/// In this example, we bind the control group to the form element, and we bind
/// the login and password controls to the login and password elements.
///
/// ```dart
/// @Component(
///   selector: 'my-app',
///   template: '''
///     <div>
///       <h2>NgFormModel Example</h2>
///       <form [ngFormModel]='loginForm">
///         <p>Login: <input type="text" ngControl="login"></p>
///         <p>Password: <input type="password" ngControl="password"></p>
///       </form>
///       <p>Value:</p>
///       <pre>{{value}}</pre>
///     </div>
///   ''',
///   directives: const [formDirectives]
/// })
/// class App {
///   ControlGroup loginForm;
///
///   App() {
///     loginForm = new ControlGroup({
///       login: new Control(""),
///       password: new Control("")
///     });
///   }
///
///   String get value {
///     return JSON.encode(loginForm.value);
///   }
/// }
/// ```
///
/// We can also use ngModel to bind a domain model to the form.
///
/// ```dart
/// @Component(
///      selector: "login-comp",
///      directives: const [formDirectives],
///      template: '''
///        <form [ngFormModel]='loginForm'>
///          Login <input type='text' ngControl='login' [(ngModel)]='credentials.login'>
///          Password <input type='password' ngControl='password'
///                          [(ngModel)]='credentials.password'>
///          <button (click)="onLogin()">Login</button>
///        </form>'''
///      )
/// class LoginComp {
///  credentials: {login: string, password: string};
///  ControlGroup loginForm;
///
///  LoginComp() {
///    loginForm = new ControlGroup({
///      login: new Control(""),
///      password: new Control("")
///    });
///  }
///
///  void onLogin() {
///    // credentials.login === 'some login'
///    // credentials.password === 'some password'
///  }
/// }
/// ```
@Directive(
  selector: '[ngFormModel]',
  providers: [
    ExistingProvider(ControlContainer, NgFormModel),
  ],
  exportAs: 'ngForm',
  // Inherited from AbstractForm in ngforms (see its TODO(compat)).
  host: {'(submit)': r'onSubmit($event)', '(reset)': r'onReset($event)'},
)
class NgFormModel extends AbstractForm<AbstractControlGroup<dynamic>> implements OnChanges {
  final ValidatorFn? _validator;

  bool _formChanged = false;
  AbstractControlGroup<dynamic>? _form;

  @override
  AbstractControlGroup<dynamic>? get form => _form;

  @Input('ngFormModel')
  set form(AbstractControlGroup<dynamic>? value) {
    _form = value!;
    _formChanged = true;
  }

  List<NgControl> directives = [];

  NgFormModel(
    @Optional() @Self() @Inject(ngValidators) List<Object?>? validators,
  ) : _validator = composeValidators(validators);

  @override
  @Output()
  Stream<AbstractControlGroup<dynamic>> get ngSubmit => super.ngSubmit;

  @override
  @Output()
  Stream<AbstractControlGroup<dynamic>> get ngBeforeSubmit => super.ngBeforeSubmit;

  /// AngularDart's `AfterChanges` hook, run by [ngOnChanges].
  // TODO(compat): implement ngdart's `AfterChanges` instead once the compat
  // core supports it (same timing: after the inputs of a check changed).
  @override
  void ngOnChanges(Map<String, SimpleChange> changes) => ngAfterChanges();

  void ngAfterChanges() {
    if (_formChanged) {
      _formChanged = false;
      _form!.validator = Validators.compose([_form!.validator, _validator]);
      _form!.updateValueAndValidity(onlySelf: true, emitEvent: false);
    }
    _updateDomValue();
  }

  @override
  void addControl(NgControl dir) {
    var ctrl = getControl(dir)!;
    setUpControl(ctrl, dir);
    ctrl.updateValueAndValidity(emitEvent: false);
    directives.add(dir);
  }

  @override
  void removeControl(NgControl dir) {
    directives.remove(dir);
  }

  @override
  void addControlGroup(NgControlGroup dir) {
    var ctrl = form!.findPath(dir.path);
    setUpControlGroup(ctrl as AbstractControlGroup<dynamic>, dir);
    ctrl.updateValueAndValidity(emitEvent: false);
  }

  @override
  void removeControlGroup(NgControlGroup dir) {}

  void _updateDomValue() {
    for (var dir in directives) {
      var ctrl = form!.findPath(dir.path);
      dir.valueAccessor!.writeValue(ctrl!.value);
    }
  }
}
