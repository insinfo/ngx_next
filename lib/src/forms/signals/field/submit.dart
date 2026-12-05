// Port of angular/packages/forms/signals/src/field/submit.ts.
import '../../../core/signals/signals.dart';
import '../api/rules/validation/validation_errors.dart';
import 'node.dart';

/// Submission state of a field.
class FieldSubmitState {
  FieldSubmitState(this._node) {
    submissionErrors = linkedSignalFrom<Object?, List<ValidationError>>(
      source: _node.structure.value.call,
      computation: (_, __) => const <ValidationError>[],
    );
    submitting = computed<bool>(() => selfSubmitting() || (_node.structure.parent?.submitting.call() ?? false));
  }

  final FieldNode _node;

  /// Whether this field itself is being submitted.
  final WritableSignal<bool> selfSubmitting = signal<bool>(false);

  /// Errors returned by the submit action; cleared when the value changes.
  late final WritableSignal<List<ValidationError>> submissionErrors;

  /// Whether this field or an ancestor is being submitted.
  late final Signal<bool> submitting;
}
