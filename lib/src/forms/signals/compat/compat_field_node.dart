// Port of angular/packages/forms/signals/compat/src/compat_field_node.ts.
//
// Angular converts the classic control observables to signals with RxJS
// (`toSignal(control.valueChanges.pipe(map(...), takeUntil(destroy$)))`).
// Here [controlStreamSignal] does the same with the (synchronous) classic
// forms streams, and [ControlTeardown] stands for the `destroy$` subject.
import '../../../core/di/injector.dart';
import '../../../core/signals/signals.dart';
import '../../model/model.dart' show AbstractControl;
import '../../validators.dart' show Validators;
import '../field/node.dart';
import '../field/util.dart';
import 'compat_structure.dart';

/// A field node proxying a classic [AbstractControl].
///
/// Compat nodes have no children.
class CompatFieldNode extends FieldNode {
  CompatFieldNode(this.options)
      : control = options.control,
        super(options.nodeOptions) {
    _requiredSignal = getControlStatusSignal<bool>(options, (c) => c.hasValidator(Validators.required));
  }

  final CompatFieldNodeOptions options;

  /// The classic control proxied by this node.
  final Signal<AbstractControl<Object?>> control;

  late final Signal<bool> _requiredSignal;

  @override
  Signal<bool> get required => _requiredSignal;
}

/// The teardown of the subscriptions made for one control (Angular's
/// `destroy$` subject, used with `takeUntil`).
final class ControlTeardown {
  final List<void Function()> _fns = [];
  bool _done = false;

  /// Registers [fn] to run when the control is replaced (immediately if it
  /// already was).
  void add(void Function() fn) {
    if (_done) {
      fn();
    } else {
      _fns.add(fn);
    }
  }

  void _run() {
    if (_done) return;
    _done = true;
    for (final fn in _fns) {
      fn();
    }
    _fns.clear();
  }
}

/// Makes a function which creates a new teardown (and runs the previous
/// one).
///
/// This automatically unsubscribes from the previous control when the
/// node's control is replaced.
ControlTeardown Function() _makeCreateDestroySubject() {
  var destroy = ControlTeardown();
  return () {
    destroy._run();
    return destroy = ControlTeardown();
  };
}

/// A signal holding `read()`, re-read whenever [stream] emits (Angular's
/// `toSignal(stream.pipe(map(read), takeUntil(destroy$)), {initialValue:
/// read()})`).
///
/// Must run in an injection context: the subscription is also cancelled when
/// the injector's [DestroyRef] is destroyed.
Signal<R> controlStreamSignal<R>(Stream<Object?> stream, R Function() read, ControlTeardown destroy) {
  final state = signal<R>(read());
  final subscription = stream.listen((_) => state.set(read()));
  final unregister = inject<DestroyRef?>(DestroyRef, optional: true)?.onDestroy(subscription.cancel);
  destroy.add(() {
    subscription.cancel();
    unregister?.call();
  });
  return state.asReadonly();
}

/// Derives a signal from the classic control of [options] with
/// [makeSignal], following control replacements.
///
/// [makeSignal] runs untracked, in the injection context of the form; its
/// subscriptions must be registered on the given [ControlTeardown], which
/// runs when the control is replaced.
Signal<R> extractControlPropToSignal<R>(
  CompatFieldNodeOptions options,
  Signal<R> Function(AbstractControl<Object?> control, ControlTeardown destroy) makeSignal,
) {
  final injector = getInjectorFromOptions(options.nodeOptions);
  final createDestroySubject = _makeCreateDestroySubject();

  final signalOfControlSignal = linkedSignalFrom<AbstractControl<Object?>, Signal<R>>(
    source: options.control.call,
    computation: (control, previous) => untracked(
      () => runInInjectionContext(injector, () => makeSignal(control, createDestroySubject())),
    ),
  );

  // A computed reacting to both the linked signal (control replacement) and
  // the inner signal.
  return computed<R>(() => signalOfControlSignal()());
}

/// A signal of `getValue(control)`, updated when the control status changes
/// (used for errors and statuses such as valid or pending).
Signal<T> getControlStatusSignal<T>(CompatFieldNodeOptions options, T Function(AbstractControl<Object?> c) getValue) {
  return extractControlPropToSignal<T>(
    options,
    (c, destroy) => controlStreamSignal<T>(c.statusChanges, () => getValue(c), destroy),
  );
}

/// A signal of `getValue(control)`, updated on every control event (used for
/// dirty and touched).
Signal<T> getControlEventsSignal<T>(CompatFieldNodeOptions options, T Function(AbstractControl<Object?> c) getValue) {
  return extractControlPropToSignal<T>(
    options,
    (c, destroy) => controlStreamSignal<T>(c.events, () => getValue(c), destroy),
  );
}
