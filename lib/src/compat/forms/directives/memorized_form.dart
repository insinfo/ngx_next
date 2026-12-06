// Ported from ngforms 5.0.0-dev.3 `lib/src/directives/memorized_form.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in the parent directory.
import 'dart:async';

import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../../../core/view/view.dart' show ChangeDetectorRef;
import '../model.dart' show AbstractControlGroup, Control, ControlGroup;
import '../validators.dart' show ngValidators;
import 'control_container.dart' show ControlContainer;
import 'ng_control.dart' show NgControl;
import 'ng_control_group.dart' show NgControlGroup;
import 'ng_form.dart' show NgForm;
import 'shared.dart' show setUpControl, setUpControlGroup;

/// A form that will not remove controls if the control is taken out of the
/// view for example with a `NgIf`.
@Directive(
  selector: '[memorizedForm]',
  providers: [
    ExistingProvider(ControlContainer, MemorizedForm),
    ExistingProvider(NgForm, MemorizedForm),
  ],
  exportAs: 'ngForm',
  // Inherited from NgForm in ngforms (see the TODO(compat) of AbstractForm).
  inputs: ['disabled: ngDisabled'],
  host: {'(submit)': r'onSubmit($event)', '(reset)': r'onReset($event)'},
)
class MemorizedForm extends NgForm {
  MemorizedForm(
    @Optional() @Self() @Inject(ngValidators) List<Object?>? validators,
    ChangeDetectorRef changeDetectorRef,
  ) : super(validators, changeDetectorRef);

  @override
  @Output()
  Stream<ControlGroup> get ngSubmit => super.ngSubmit;

  @override
  @Output()
  Stream<ControlGroup> get ngBeforeSubmit => super.ngBeforeSubmit;

  /// Add a control if it isn't already found in the container.
  @override
  void addControl(NgControl dir) {
    var container = findContainer(dir.path!)!;
    var ctrl = container.find(dir.name);
    if (ctrl == null) {
      ctrl = Control<dynamic>();
      container.addControl(dir.name, ctrl);
    }

    // Binding values may change of of directive due to adding control value.
    // Perform the update in the next event loop.
    scheduleMicrotask(() {
      setUpControl(ctrl as Control<dynamic>, dir);
      ctrl.updateValueAndValidity(emitEvent: false);
      changeDetectorRef.markForCheck();
    });
  }

  /// Add a control group if it isn't already found in the container.
  @override
  void addControlGroup(NgControlGroup dir) {
    var container = findContainer(dir.path)!;
    var group = container.find(dir.name);
    if (group == null) {
      group = ControlGroup({});
      container.addControl(dir.name, group);
    }

    // Binding values may change of of directive due to adding control value.
    // Perform the update in the next event loop.
    scheduleMicrotask(() {
      setUpControlGroup(group as AbstractControlGroup<dynamic>, dir);
      group.updateValueAndValidity(emitEvent: false);
      changeDetectorRef.markForCheck();
    });
  }

  @override
  void removeControl(NgControl? dir) {
    // We will not remove the control if it is dropped, but we need to cleanup
    // any validators that may have been added.
    dir?.control?.validator = null;
  }

  @override
  void removeControlGroup(NgControlGroup? dir) {
    // We will not remove the control group if it is dropped, but we need to cleanup
    // any validators that may have been added.
    dir?.control?.validator = null;
  }
}
