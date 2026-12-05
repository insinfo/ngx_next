// Port of angular/packages/forms/signals/src/api/types.ts.
//
// ## Field trees in Dart
//
// Angular's `FieldTree<T>` is a JS `Proxy`: `form.name.first()` reads the
// state of the `first` sub-field. Dart has no proxies, and model values are
// JSON-like (`Map<String, Object?>` objects, `List` arrays, any other value
// is a leaf). Field trees are therefore **zero-cost extension types** over
// the internal field node:
//
// ```dart
// final f = form(signal<Map<String, Object?>>({'name': {'first': ''}, 'age': 0}));
// f['name']['first']().value.set('Ana');   // untyped child access
// f.child<int>('age')().value();            // typed: FieldState<int>
// f['items'][0]                             // array element (int or String key)
// ```
//
// Being extension types, `FieldTree<A>`/`FieldTree<B>` views of the same
// field are the same object (`==`/`identical` hold), they cost nothing at
// runtime and `child<T>()` only changes the static type. The same applies to
// [FieldState], [FieldContext] and [SchemaPath].
//
// TypeScript's `PathKind` (root/child/item) and `SchemaPathRules`
// (supported/unsupported for compat paths) are not tracked statically:
// `FieldContext.key`/`index` throw at runtime when not applicable.
import 'dart:async';

import '../../../core/di/injector.dart';
import '../../../core/signals/signals.dart';
import '../errors.dart';
import '../field/context.dart';
import '../field/node.dart';
import '../schema/path_node.dart';
import '../util/abort.dart';
import 'rules/metadata.dart';
import 'rules/validation/validation_errors.dart';

/// Logic function evaluated against a field (Angular's `LogicFn`).
typedef LogicFn<TValue, TReturn> = TReturn Function(FieldContext<TValue> ctx);

/// Validation result: `null` (valid), a [ValidationError] or an
/// `Iterable<ValidationError>` (Angular's `ValidationResult`/`OneOrMany`).
typedef ValidationResult = Object?;

/// Like [ValidationResult]; errors may target other fields through
/// [ValidationError.fieldTree] (Angular's `TreeValidationResult`).
typedef TreeValidationResult = Object?;

/// Validates one field (Angular's `FieldValidator`/`Validator`).
typedef FieldValidator<TValue> = ValidationResult Function(FieldContext<TValue> ctx);

/// Validates a field and may report errors on descendants.
typedef TreeValidator<TValue> = TreeValidationResult Function(FieldContext<TValue> ctx);

/// Delays synchronizing a control value into the model until the returned
/// future completes (Angular's `Debouncer`).
typedef Debouncer<TValue> = FutureOr<void> Function(FieldContext<TValue> ctx, FormAbortSignal abortSignal);

/// A schema function: declares rules on the paths of a model.
typedef SchemaFn<TModel> = void Function(SchemaPath<TModel> path);

/// A reusable schema (created with `schema()`); it is a [SchemaFn].
typedef Schema<TModel> = SchemaFn<TModel>;

/// Why a field is disabled.
class DisabledReason {
  const DisabledReason(this.fieldTree, [this.message]);
  final FieldTree<Object?> fieldTree;
  final String? message;

  @override
  bool operator ==(Object other) =>
      other is DisabledReason && identical(other.fieldTree, fieldTree) && other.message == message;

  @override
  int get hashCode => Object.hash(identityHashCode(fieldTree), message);

  @override
  String toString() => 'DisabledReason(${message ?? ''})';
}

/// Which validators must pass for `submit()` to run the action.
enum IgnoreValidators {
  /// Run unless invalid; pending async validators are ignored (default).
  pending,

  /// Run only when valid.
  none,

  /// Always run.
  all,
}

/// The fields passed to submit callbacks.
class SubmitDetail {
  const SubmitDetail(this.root, this.submitted);
  final FieldTree<Object?> root;
  final FieldTree<Object?> submitted;
}

/// Options of `submit()` (Angular's `FormSubmitOptions`).
class FormSubmitOptions<TModel> {
  const FormSubmitOptions({required this.action, this.onInvalid, this.ignoreValidators = IgnoreValidators.pending});

  /// Submits the form; returns the server-side errors ([TreeValidationResult]).
  final Future<TreeValidationResult> Function(FieldTree<TModel> field, SubmitDetail detail) action;

  /// Called instead of [action] when the form is invalid.
  final void Function(FieldTree<TModel> field, SubmitDetail detail)? onInvalid;
  final IgnoreValidators ignoreValidators;
}

/// Focus options for [ReadonlyFieldState.focusBoundControl] (the DOM
/// `FocusOptions`, named to avoid clashing with `package:web`).
class FieldFocusOptions {
  const FieldFocusOptions({this.preventScroll = false, this.focusVisible});
  final bool preventScroll;
  final bool? focusVisible;
}

/// A control bound to a field through the `[formField]` directive (Angular's
/// `FormFieldBinding`).
abstract class FormFieldBinding {
  /// The host element.
  Object get element;
  Injector get injector;
  Signal<ReadonlyFieldState<Object?>> get state;

  /// Whether the bound control can be focused.
  bool get canFocus;
  void focus([FieldFocusOptions? options]);

  /// Internal: resets the control (clears parse errors).
  void reset();

  /// Internal: errors from parsing the control value.
  Signal<List<ValidationError>> get parseErrors;
}

/// A signal of a field value typed as [T] (the runtime signal is untyped).
extension type ValueSignal<T>._(Signal<Object?> _signal) implements Signal<Object?> {
  /// Wraps [signal] (zero cost).
  ValueSignal(Signal<Object?> signal) : _signal = signal;

  @pragma('vm:prefer-inline')
  T call() => _signal() as T;
}

/// A writable signal of a field value typed as [T].
extension type FieldValueSignal<T>._(WritableSignal<Object?> _signal) implements WritableSignal<Object?> {
  FieldValueSignal(WritableSignal<Object?> signal) : _signal = signal;

  @pragma('vm:prefer-inline')
  T call() => _signal() as T;
  void set(T value) => _signal.set(value);
  void update(T Function(T value) updateFn) => _signal.set(updateFn(untracked(_signal.call) as T));
  ValueSignal<T> asReadonly() => ValueSignal<T>._(_signal);
}

/// A field of a form: call it to get its [FieldState]; index it to get
/// sub-fields (Angular's `FieldTree`).
extension type FieldTree<T>._(FieldNode _node) implements Object {
  /// The state of this field.
  @pragma('vm:prefer-inline')
  FieldState<T> call() => _node as FieldState<T>;

  /// The sub-field [key] (a `String` property or an `int` array index).
  /// Throws if the field has no such child (e.g. the value is a leaf).
  FieldTree<Object?> operator [](Object key) => child<Object?>(key);

  /// The sub-field [key], statically typed as [C].
  FieldTree<C> child<C>(Object key) {
    final c = _node.structure.getChild(key);
    if (c == null) {
      throw SignalFormsError(
          SignalFormsErrorCode.pathResolutionFailed, 'Field <root>${_node.debugPath} has no child "$key".');
    }
    return c as FieldTree<C>;
  }

  /// The sub-field [key], or null when there is none (Angular returns
  /// `undefined` for a missing property).
  FieldTree<C>? childOrNull<C>(Object key) => _node.structure.getChild(key) as FieldTree<C>?;

  /// Number of elements of an array field (tracks the value).
  int get length {
    final v = _node.value();
    if (v is List) return v.length;
    if (v is Map) return v.length;
    return 0;
  }

  /// The element fields of an array field (tracks the value, like iterating
  /// an Angular array field tree).
  Iterable<FieldTree<Object?>> get items sync* {
    final v = _node.value();
    if (v is! List) return;
    for (var i = 0; i < v.length; i++) {
      final c = _node.structure.getChild(i);
      if (c != null) yield c as FieldTree<Object?>;
    }
  }

  /// `[key, field]` entries of an object field (Angular's object iterator).
  Iterable<MapEntry<String, FieldTree<Object?>>> get entries sync* {
    final v = untracked(_node.value.call);
    if (v is! Map) return;
    for (final key in v.keys) {
      final c = _node.structure.getChild(key as Object);
      if (c != null) yield MapEntry<String, FieldTree<Object?>>(key.toString(), c as FieldTree<Object?>);
    }
  }
}

/// Read-only view of a field tree (Angular's `ReadonlyFieldTree`).
typedef ReadonlyFieldTree<T> = FieldTree<T>;

/// Whether [value] is a field tree (Angular's `isFieldTree`).
bool isFieldTree(Object? value) => value is FieldNode;

/// Read-only state of a field (Angular's `ReadonlyFieldState`).
extension type ReadonlyFieldState<T>._(FieldNode _node) implements Object {
  FieldTree<T> get fieldTree => _node as FieldTree<T>;
  ValueSignal<T> get value => ValueSignal<T>._(_node.value);
  ValueSignal<T> get controlValue => ValueSignal<T>._(_node.controlValue);
  Signal<bool> get disabled => _node.disabled;
  Signal<Object?>? get max => _node.max;
  Signal<int?>? get maxLength => _node.maxLength;
  Signal<Object?>? get min => _node.min;
  Signal<int?>? get minLength => _node.minLength;
  Signal<String> get name => _node.name;
  Signal<List<RegExp>> get pattern => _node.pattern;
  Signal<bool> get readonly => _node.readonly;
  Signal<bool> get required => _node.required;
  Signal<bool> get touched => _node.touched;
  Signal<bool> get dirty => _node.dirty;
  Signal<bool> get hidden => _node.hidden;
  Signal<List<DisabledReason>> get disabledReasons => _node.disabledReasons;
  Signal<List<ValidationError>> get errors => _node.errors;
  Signal<List<ValidationError>> get errorSummary => _node.errorSummary;
  Signal<bool> get valid => _node.valid;
  Signal<bool> get invalid => _node.invalid;
  Signal<bool> get pending => _node.pending;
  Signal<bool> get submitting => _node.submitting;
  Signal<String> get keyInParent => _node.keyInParent;
  Signal<List<FormFieldBinding>> get formFieldBindings => _node.formFieldBindings;
  R? metadata<R>(MetadataKey<R, Object?, Object?> key) => _node.metadata<R>(key);
  bool hasMetadata(MetadataKey<Object?, Object?, Object?> key) => _node.hasMetadata(key);
  void focusBoundControl([FieldFocusOptions? options]) => _node.focusBoundControl(options);
}

/// State of a field (Angular's `FieldState`).
extension type FieldState<T>._(FieldNode _node) implements ReadonlyFieldState<T> {
  FieldValueSignal<T> get value => FieldValueSignal<T>._(_node.stateValue);
  FieldValueSignal<T> get controlValue => FieldValueSignal<T>._(_node.controlValue);
  void markAsDirty() => _node.markAsDirty();
  void markAsTouched({bool skipDescendants = false}) => _node.markAsTouched(skipDescendants: skipDescendants);
  ValidationError? getError(String kind) => _node.getError(kind);

  /// Resets touched/dirty state; when [value] is given, sets the value first.
  void reset([Object? value = noValue]) => _node.reset(value);
  void reloadValidation() => _node.reloadValidation();
}

/// Sentinel for "no value given" (JavaScript `undefined`).
const Object noValue = _NoValue();

class _NoValue {
  const _NoValue();
  @override
  String toString() => 'undefined';
}

/// Context passed to logic functions (Angular's `FieldContext`, merged with
/// `ChildFieldContext`/`ItemFieldContext`).
extension type FieldContext<T>._(FieldNodeContext _ctx) implements Object {
  /// The value of the field.
  ValueSignal<T> get value => ValueSignal<T>._(_ctx.value);

  /// The state of the field.
  ReadonlyFieldState<T> get state => _ctx.node as ReadonlyFieldState<T>;

  /// The field.
  FieldTree<T> get fieldTree => _ctx.node as FieldTree<T>;

  /// Reads the value of the field at [path] (relative to this field).
  P valueOf<P>(SchemaPath<P> path) => _ctx.valueOf(path) as P;

  /// The state of the field at [path].
  ReadonlyFieldState<P> stateOf<P>(SchemaPath<P> path) => _ctx.stateOfNode(path) as ReadonlyFieldState<P>;

  /// The field at [path].
  FieldTree<P> fieldTreeOf<P>(SchemaPath<P> path) => _ctx.resolve(path) as FieldTree<P>;

  /// Keys from the root to this field.
  Signal<List<String>> get pathKeys => _ctx.pathKeys;

  /// Key of this field in its parent (child fields only).
  Signal<String> get key => _ctx.key;

  /// Index of this field in its parent array (array items only).
  Signal<int> get index => _ctx.index;
}

/// A path of a schema: the target of schema rules (Angular's `SchemaPath`
/// and `SchemaPathTree`).
extension type SchemaPath<T>._(FieldPathNode _node) implements Object {
  /// The sub-path [key].
  SchemaPath<Object?> operator [](String key) => _node.getChild(key) as SchemaPath<Object?>;

  /// The sub-path [key], statically typed as [C].
  SchemaPath<C> child<C>(String key) => _node.getChild(key) as SchemaPath<C>;
}
