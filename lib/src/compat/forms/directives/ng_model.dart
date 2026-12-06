// Ported from ngforms 5.0.0-dev.3 `lib/src/directives/ng_model.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in the parent directory.
import 'dart:async';

import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../model.dart' show Control;
import '../validators.dart' show ngValidators;
import 'control_value_accessor.dart' show ngValueAccessor;
import 'ng_control.dart' show NgControl;
import 'shared.dart' show setUpControl;

/// Creates a form [NgControl] instance from a domain model and binds it to a
/// form control element. The form [NgControl] instance tracks the value,
/// user interaction, and validation status of the control and keeps the view
/// synced with the model.
///
/// This directive is intended to be used as a stand-alone value. If you would
/// like to use it as part of a larger form, then it must be assigned a
/// name using `ngControl="name". See `NgControlName` directive
/// for more details.
///
/// All you need is the `ngModel` selector to activate it. For a
/// two-way binding, use the `[(ngModel)]` syntax to ensure the model
/// updates in both directions.
///
/// ### Examples
///
/// ```html
/// <input [(ngModel)]="currentHero.name">
/// ```
///
/// This is equivalent to having separate bindings:
///
/// ```html
/// <input
///   [ngModel]="currentHero.name"
///   (ngModelChange)="currentHero.name=$event">
/// ```
@Directive(
  selector: '[ngModel]:not([ngControl]):not([ngFormControl])',
  providers: [
    ExistingProvider(NgControl, NgModel),
  ],
  exportAs: 'ngForm',
)
class NgModel extends NgControl implements OnChanges, OnInit {
  late Control<dynamic> _control;
  late StreamController<dynamic> _update;
  dynamic _model;
  bool _modelChanged = false;

  @Input('ngModel')
  set model(dynamic value) {
    /// Make sure input actually changed so we don't override
    /// viewModel passed to us using viewToModelUpdate from proxies.
    if (identical(_model, value)) return;
    _model = value;
    if (identical(value, viewModel)) return;

    /// Mark as changed so we can commit to viewModel in ngAfterChanges
    /// lifecycle.
    _modelChanged = true;
  }

  dynamic viewModel;

  NgModel(
    @Optional() @Self() @Inject(ngValidators) List<Object?>? validators,
    @Optional() @Self() @Inject(ngValueAccessor) List<Object?>? valueAccessors,
  ) : super(valueAccessors, validators) {
    _init(valueAccessors);
  }

  @override
  bool get disabled => super.disabled!;

  @Input('ngDisabled')
  set disabled(bool isDisabled) {
    toggleDisabled(isDisabled);
  }

  // ngforms marks this `@dart2js.noInline` (package:meta) to keep the
  // constructor small, NgModel being constructed for most form components.
  void _init(List<Object?>? valueAccessors) {
    _control = Control<dynamic>();
    _update = StreamController.broadcast(sync: true);
    // ! Please don't remove, the multiple return paths prevent inlining.
  }

  @override
  @Output('ngModelChange')
  Stream<dynamic> get update => _update.stream;

  /// AngularDart's `AfterChanges` hook, run by [ngOnChanges].
  // TODO(compat): implement ngdart's `AfterChanges` instead once the compat
  // core supports it (same timing: after the inputs of a check changed).
  @override
  void ngOnChanges(Map<String, SimpleChange> changes) => ngAfterChanges();

  void ngAfterChanges() {
    if (_modelChanged) {
      _control.updateValue(_model);
      viewModel = _model;
      _modelChanged = false;
    }
  }

  @override
  void ngOnInit() {
    setUpControl(_control, this);
    _control.updateValueAndValidity(emitEvent: false);
  }

  @override
  Control<dynamic> get control => _control;

  @override
  List<String> get path => [];

  @override
  void viewToModelUpdate(dynamic newValue) {
    viewModel = newValue;
    _update.add(newValue);
  }
}
