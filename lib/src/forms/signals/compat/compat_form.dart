// Port of angular/packages/forms/signals/compat/src/api/compat_form.ts.
import '../../../core/signals/signals.dart';
import '../api/structure.dart';
import '../api/types.dart';
import 'compat_field_adapter.dart';

/// Creates a compatibility form wrapped around the given model data.
///
/// `compatForm` is a version of [form] designed for backwards compatibility
/// with reactive forms: the model may hold classic controls
/// ([AbstractControl]s), whose fields proxy the control value and state.
///
/// ```dart
/// final lastName = FormControl<String>('lastName');
/// final nameModel = signal<Map<String, Object?>>({'first': '', 'last': lastName});
/// final nameForm = compatForm(nameModel, (name) {
///   required(name['first']);
/// });
/// nameForm['last']().value(); // 'lastName', not the FormControl
/// ```
///
/// [model] is a writable signal holding the model data: the field
/// structure matches the shape of the model, and changes to the form data are
/// written to the model. [schema] specifies the logic of the form
/// (validation, disabled fields, ...); [options] are the form options.
///
/// Angular types the field of a control as a field of the control's value
/// (`FieldTree<FormControl<V>>` has a `V` value); Dart cannot compute such
/// types, so the returned tree is untyped: type the fields with
/// `child<V>()`.
FieldTree<Object?> compatForm<TModel>(WritableSignal<TModel> model,
    [SchemaFn<TModel>? schema, FormOptions<TModel>? options]) {
  return createForm<TModel>(model, schema, options, const CompatFieldAdapter()) as FieldTree<Object?>;
}
