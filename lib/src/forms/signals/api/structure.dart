// Port of angular/packages/forms/signals/src/api/structure.ts.
import '../../../core/di/injector.dart';
import '../../../core/signals/signals.dart';
import '../errors.dart';
import '../field/field_adapter.dart';
import '../field/manager.dart';
import '../field/node.dart';
import '../field/resolution.dart';
import '../field/validation.dart';
import '../schema/logic.dart';
import '../schema/path_node.dart';
import '../schema/schema.dart';
import '../webmcp/tokens.dart';
import 'rules/validation/validation_errors.dart';
import 'types.dart';

/// Options of `experimentalWebMcpTool`.
class WebMcpToolOptions {
  const WebMcpToolOptions({required this.name, required this.description, this.consequentialHint});
  final String name;
  final String description;
  final bool? consequentialHint;
}

/// Options of [form] (Angular's `FormOptions`).
class FormOptions<TModel> {
  const FormOptions({this.injector, this.name, this.submission, this.experimentalWebMcpTool});

  /// Injector of the form (default: the current injection context).
  final Injector? injector;

  /// Name of the root field (default: `<APP_ID>.form<N>`).
  final String? name;

  /// Default submit options used by `submit(form)` and `<form [formRoot]>`.
  final FormSubmitOptions<TModel>? submission;

  /// Registers the form as a WebMCP tool (experimental).
  final WebMcpToolOptions? experimentalWebMcpTool;
}

/// Creates a form wrapping [model], with the rules of [schema].
///
/// ```dart
/// final f = form(signal<Map<String, Object?>>({'name': ''}), (p) {
///   required(p['name']);
/// });
/// ```
FieldTree<TModel> form<TModel>(WritableSignal<TModel> model,
        [SchemaFn<TModel>? schema, FormOptions<TModel>? options]) =>
    createForm<TModel>(model, schema, options, const BasicFieldAdapter());

/// Internal: [form] with a custom [FieldAdapter] (used by `compatForm`).
FieldTree<TModel> createForm<TModel>(
    WritableSignal<TModel> model, SchemaFn<TModel>? schema, FormOptions<TModel>? options, FieldAdapter adapter) {
  final injector = options?.injector ?? inject<Injector>(Injector);
  final pathNode = runInInjectionContext(injector, () => SchemaImpl.rootCompile(schema));
  final fieldManager = FormFieldManager(injector, options?.name, options?.submission as FormSubmitOptions<Object?>?);
  final fieldRoot = FieldNode.newRoot(fieldManager, model, pathNode, adapter);
  fieldManager.createFieldManagementEffect(fieldRoot.structure);
  final tool = options?.experimentalWebMcpTool;
  if (tool != null) {
    final register =
        runInInjectionContext(injector, () => inject<RegisterWebMcpForm?>(REGISTER_WEBMCP_FORM, optional: true));
    if (register != null) {
      runInInjectionContext(injector, () => register(fieldRoot.fieldTree, tool));
    } else {
      throw StateError('Cannot register form "${tool.name}" as a WebMCP tool. Make sure to use '
          '`provideExperimentalWebMcpForms()` in your application bootstrap configuration.');
    }
  }
  return fieldRoot as FieldTree<TModel>;
}

/// Applies [schema] to each element of the array at [path].
void applyEach<TItem>(SchemaPath<Object?> path, SchemaFn<TItem> schema) {
  assertPathIsCurrent(path);
  final elementPath = FieldPathNode.unwrapFieldPath(path).getChild(dynamicKey).fieldPathProxy;
  apply<Object?>(elementPath, schema as SchemaFn<Object?>);
}

/// Applies [schema] to [path].
void apply<TValue>(SchemaPath<TValue> path, SchemaFn<TValue> schema) {
  assertPathIsCurrent(path);
  FieldPathNode.unwrapFieldPath(path).mergeIn(SchemaImpl.create(schema));
}

/// Applies [schema] to [path] while [logic] returns true.
void applyWhen<TValue>(SchemaPath<TValue> path, LogicFn<TValue, bool> logic, SchemaFn<TValue> schema) {
  assertPathIsCurrent(path);
  FieldPathNode.unwrapFieldPath(path).mergeIn(SchemaImpl.create(schema), Predicate(logic as RawLogicFn, path));
}

/// Applies [schema] to [path] while [predicate] holds for its value.
///
/// Angular's type-guard overload (`(value) => value is TNarrowed`) has no
/// Dart equivalent that keeps closure parameters inferable, so [schema] is
/// typed with the path's value type (e.g. a `Schema<Tree?>` for a
/// `SchemaPath<Tree?>` guarded by `(v) => v != null`).
void applyWhenValue<TValue>(SchemaPath<TValue> path, bool Function(TValue value) predicate, SchemaFn<TValue> schema) {
  applyWhen<TValue>(path, (ctx) => predicate(ctx.value()), schema);
}

/// Creates a reusable schema.
Schema<TValue> schema<TValue>(SchemaFn<TValue> fn) {
  SchemaImpl.create(fn);
  return fn;
}

/// Submits [form]: marks it touched and, unless it is invalid, runs the
/// submit action, applying the errors it returns. Completes with whether the
/// submission succeeded.
///
/// [optionsOrAction] is a [FormSubmitOptions] or an action function
/// `Future<TreeValidationResult> Function(FieldTree<T>, SubmitDetail)`;
/// defaults to the form's `submission` option.
Future<bool> submit<TModel>(FieldTree<TModel> form, [Object? optionsOrAction]) async {
  final node = form as FieldNode;
  if (untracked(node.submitState.submitting.call)) return false;
  final field = optionsOrAction == null ? node.structure.root.fieldTree : form as FieldTree<Object?>;
  final detail = SubmitDetail(node.structure.root.fieldTree, form as FieldTree<Object?>);
  final FormSubmitOptions<Object?>? options;
  if (optionsOrAction is Function) {
    options = FormSubmitOptions<Object?>(
        action: optionsOrAction as Future<TreeValidationResult> Function(FieldTree<Object?>, SubmitDetail));
  } else {
    options = (optionsOrAction as FormSubmitOptions<Object?>?) ?? node.structure.fieldManager.submitOptions;
  }
  final action = options?.action;
  if (action == null) {
    throw SignalFormsError(
      SignalFormsErrorCode.missingSubmitAction,
      'Cannot submit form with no submit action. Specify the action when creating the form, or as an '
      'additional argument to `submit()`.',
    );
  }
  node.markAsTouched();
  final onInvalid = options!.onInvalid;
  final shouldRun = _shouldRunAction(node, options.ignoreValidators);
  try {
    if (shouldRun) {
      node.submitState.selfSubmitting.set(true);
      final errors = await untracked(() => action(field, detail));
      if (errors != null) _setSubmissionErrors(node, errors);
      return errors == null || (errors is Iterable && errors.isEmpty);
    } else {
      untracked(() => onInvalid?.call(field, detail));
    }
    return false;
  } finally {
    node.submitState.selfSubmitting.set(false);
  }
}

bool _shouldRunAction(FieldNode node, IgnoreValidators ignoreValidators) {
  switch (ignoreValidators) {
    case IgnoreValidators.all:
      return true;
    case IgnoreValidators.none:
      return untracked(node.valid.call);
    case IgnoreValidators.pending:
      return !untracked(node.invalid.call);
  }
}

void _setSubmissionErrors(FieldNode submittedField, Object errors) {
  final list = errors is Iterable ? errors : [errors];
  final errorsByField = <FieldNode, List<ValidationError>>{};
  for (final error in list) {
    if (error == null) continue;
    addDefaultField(error, submittedField.fieldTree);
    final e = error as ValidationError;
    final field = e.fieldTree! as FieldNode;
    (errorsByField[field] ??= []).add(e);
  }
  errorsByField.forEach((field, fieldErrors) => field.submitState.submissionErrors.set(fieldErrors));
}
