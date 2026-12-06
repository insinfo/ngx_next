// Ported from ngforms 5.0.0-dev.3 `lib/src/directives/abstract_form.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in the parent directory.
import 'dart:async';

import '../../../core/render/renderer.dart' show DomEvent;
import '../model.dart';
import 'control_container.dart';
import 'form_interface.dart';
import 'ng_control.dart' show NgControl;
import 'ng_control_group.dart' show NgControlGroup;

/// A base implementation of [Form].
///
/// Only used internally in the forms package.
///
/// In ngforms the `ngSubmit`/`ngBeforeSubmit` outputs and the `submit`/`reset`
/// host listeners are declared here (`@Output()`, `@HostListener`).
// TODO(compat): the ngx compiler only reads the metadata of the directive
// class itself, so every concrete form directive (`NgForm`, `NgFormModel`,
// `MemorizedForm`) redeclares the outputs (overriding getters annotated with
// `@Output()`) and the listeners (`host: {'(submit)': ..., '(reset)': ...}`);
// subclasses written by applications must do the same until the compiler
// merges inherited member metadata as AngularDart does.
abstract class AbstractForm<T extends AbstractControlGroup<dynamic>> extends ControlContainer<T> implements Form {
  final _ngSubmit = StreamController<T>.broadcast(sync: true);
  final _ngBeforeSubmit = StreamController<T>.broadcast(sync: true);

  T? get form;

  /// An event fired with the user has triggered a form submission.
  Stream<T> get ngSubmit => _ngSubmit.stream;

  /// An event that is fired before the main form submission event.
  ///
  /// This is intended to be used to set form values or perform validation on
  /// submit instead of when a value changes.
  Stream<T> get ngBeforeSubmit => _ngBeforeSubmit.stream;

  /// Handles the `submit` event of the host element.
  void onSubmit(DomEvent? event) {
    _ngBeforeSubmit.add(form!);
    _ngSubmit.add(form!);
    event?.preventDefault();
  }

  /// Handles the `reset` event of the host element.
  void onReset(DomEvent? event) {
    reset();
    event?.preventDefault();
  }

  @override
  Form get formDirective => this;

  @override
  T? get control => form;

  @override
  List<String> get path => [];

  @override
  Control<dynamic>? getControl(NgControl dir) => form?.findPath(dir.path) as Control<dynamic>?;

  @override
  AbstractControlGroup<dynamic>? getControlGroup(NgControlGroup dir) =>
      form?.findPath(dir.path) as AbstractControlGroup<dynamic>?;

  @override
  void updateModel(NgControl dir, dynamic value) {
    var ctrl = getControl(dir);
    ctrl?.updateValue(value);
  }
}
