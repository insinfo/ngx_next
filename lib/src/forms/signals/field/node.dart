// Port of angular/packages/forms/signals/src/field/node.ts.
import 'dart:async';

import '../../../core/signals/signals.dart';
import '../api/rules/metadata.dart';
import '../api/rules/validation/validation_errors.dart';
import '../api/types.dart';
import '../schema/logic.dart';
import '../schema/logic_node.dart';
import '../schema/path_node.dart';
import '../util/abort.dart';
import '../util/resource.dart';
import 'context.dart';
import 'field_adapter.dart';
import 'manager.dart';
import 'metadata.dart';
import 'state.dart';
import 'structure.dart';
import 'submit.dart';
import 'validation.dart';

/// The control value of a field: written by bound controls and synchronized
/// into the model (immediately or after the field's debouncer).
class ControlValueSignal implements WritableSignal<Object?> {
  ControlValueSignal._(this._node, this._linked);

  final FieldNode _node;
  final WritableSignal<Object?> _linked;

  @override
  @pragma('vm:prefer-inline')
  Object? call() => _linked();

  /// Sets the value without marking dirty or syncing.
  void rawSet(Object? value) => _linked.set(value);

  @override
  void set(Object? newValue) {
    _linked.set(newValue);
    _node.markAsDirty();
    _node._debounceSync();
  }

  @override
  void update(Object? Function(Object? value) updateFn) => set(updateFn(untracked(_linked.call)));

  @override
  Signal<Object?> asReadonly() => _linked.asReadonly();
}

/// [FieldNode.value], notifying [FormFieldManager.valueWriteListener] after
/// writes.
final class _NotifyingValueSignal implements WritableSignal<Object?> {
  _NotifyingValueSignal(this._node);

  final FieldNode _node;

  @override
  @pragma('vm:prefer-inline')
  Object? call() => _node.value();

  @override
  void set(Object? newValue) {
    _node.value.set(newValue);
    _node.structure.fieldManager.valueWriteListener?.call();
  }

  @override
  void update(Object? Function(Object? value) updateFn) {
    _node.value.update(updateFn);
    _node.structure.fieldManager.valueWriteListener?.call();
  }

  @override
  Signal<Object?> asReadonly() => _node.value.asReadonly();
}

/// Orders bindings by document position (installed by the browser
/// platform). When null, the first registered binding wins.
// TODO(forms): install from the browser platform
// (`Node.compareDocumentPosition`); needs a Renderer API to compare nodes.
int Function(Object a, Object b)? elementPositionComparator;

/// A field of a signal form (Angular's `FieldNode`). Exposed to users through
/// the [FieldTree]/[FieldState] extension types.
class FieldNode {
  FieldNode(FieldNodeOptions options)
      : _pathNode = options.pathNode,
        fieldAdapter = options.fieldAdapter {
    structure = fieldAdapter.createStructure(this, options);
    validationState = fieldAdapter.createValidationState(this, options);
    nodeState = fieldAdapter.createNodeState(this, options);
    metadataState = FieldMetadataState(this);
    submitState = FieldSubmitState(this);
    controlValue = ControlValueSignal._(this, linkedSignal<Object?>(() => value()));
    metadataState.runMetadataCreateLifecycle();
  }

  late final FieldNodeStructure structure;
  late final ValidationState validationState;
  late final FieldMetadataState metadataState;
  late final FieldNodeState nodeState;
  late final FieldSubmitState submitState;
  final FieldAdapter fieldAdapter;
  late final ControlValueSignal controlValue;
  final FieldPathNode _pathNode;
  FieldNodeContext? _context;

  FieldNodeContext get context => _context ??= FieldNodeContext(this);

  /// The pending debounced synchronization, aborted when the value changes.
  late final WritableSignal<FormAbortController?> _pendingSync = linkedSignalFrom<Object?, FormAbortController?>(
    source: () => value(),
    computation: (_, previous) {
      previous?.value?.abort();
      return null;
    },
  );

  FieldTree<Object?> get fieldTree => this as FieldTree<Object?>;

  /// The value signal exposed by `FieldState.value`: [value], or (when the
  /// form has a [FormFieldManager.valueWriteListener]) a wrapper notifying
  /// the listener after each write.
  WritableSignal<Object?> get stateValue {
    if (structure.fieldManager.valueWriteListener == null) return value;
    return _stateValue ??= _NotifyingValueSignal(this);
  }

  _NotifyingValueSignal? _stateValue;
  LogicNode get logicNode => structure.logic;
  WritableSignal<Object?> get value => structure.value;
  Signal<String> get keyInParent => structure.keyInParent;
  Signal<List<ValidationError>> get errors => validationState.errors;
  Signal<List<ValidationError>> get parseErrors => validationState.parseErrors;
  Signal<List<ValidationError>> get errorSummary => validationState.errorSummary;
  Signal<bool> get pending => validationState.pending;
  Signal<bool> get valid => validationState.valid;
  Signal<bool> get invalid => validationState.invalid;
  Signal<bool> get dirty => nodeState.dirty;
  Signal<bool> get touched => nodeState.touched;
  Signal<bool> get disabled => nodeState.disabled;
  Signal<List<DisabledReason>> get disabledReasons => nodeState.disabledReasons;
  Signal<bool> get hidden => nodeState.hidden;
  Signal<bool> get readonly => nodeState.readonly;
  Signal<List<FormFieldBinding>> get formFieldBindings => nodeState.formFieldBindings;
  Signal<bool> get submitting => submitState.submitting;
  Signal<String> get name => nodeState.name;

  String get debugPath => untracked(() => structure.pathKeys().map((k) => '.$k').join());

  Signal<Object?>? get max {
    final maxKey = metadata(MAX)?.call();
    return maxKey != null ? metadata(maxKey) : null;
  }

  Signal<int?>? get maxLength => metadata(MAX_LENGTH);

  Signal<Object?>? get min {
    final minKey = metadata(MIN)?.call();
    return minKey != null ? metadata(minKey) : null;
  }

  Signal<int?>? get minLength => metadata(MIN_LENGTH);
  Signal<List<RegExp>> get pattern => metadata(PATTERN) ?? _empty;
  Signal<bool> get required => metadata(REQUIRED) ?? _false;

  R? metadata<R>(MetadataKey<R, Object?, Object?> key) => metadataState.get<R>(key);
  bool hasMetadata(MetadataKey<Object?, Object?, Object?> key) => metadataState.has(key);

  ValidationError? getError(String kind) {
    for (final e in errors()) {
      if (e.kind == kind) return e;
    }
    return null;
  }

  void focusBoundControl([FieldFocusOptions? options]) => _getBindingForFocus()?.focus(options);

  FormFieldBinding? _getBindingForFocus() {
    FormFieldBinding? own;
    for (final b in formFieldBindings()) {
      if (b.canFocus) own = _firstInDom(own, b);
    }
    if (own != null) return own;
    FormFieldBinding? result;
    for (final child in structure.children()) {
      result = _firstInDom(result, child._getBindingForFocus());
    }
    return result;
  }

  void markAsTouched({bool skipDescendants = false}) {
    if (structure.isOrphaned()) return;
    untracked(() => markAsTouchedInternal(skipDescendants: skipDescendants));
  }

  void markAsTouchedInternal({bool skipDescendants = false}) {
    if (structure.isOrphaned()) return;
    final skipValidation = validationState.shouldSkipValidation();
    if (!skipValidation) nodeState.markAsTouched();
    flushSync();
    if (skipDescendants) return;
    final children = skipValidation ? structure.materializedChildren() : structure.children();
    for (final child in children) {
      child.markAsTouchedInternal();
    }
  }

  void markAsDirty() => nodeState.markAsDirty();
  void markAsPristine() => nodeState.markAsPristine();
  void markAsUntouched() => nodeState.markAsUntouched();

  /// Resets touched/dirty state; sets [value] first unless it is [noValue].
  void reset([Object? value = noValue]) => untracked(() => _reset(value));

  void _reset(Object? newValue) {
    _pendingSync()?.abort();
    if (!identical(newValue, noValue)) value.set(newValue);
    controlValue.rawSet(value());
    nodeState.markAsUntouched();
    nodeState.markAsPristine();
    for (final binding in formFieldBindings()) {
      binding.reset();
    }
    for (final child in structure.materializedChildren()) {
      child._reset(noValue);
    }
  }

  /// Reloads the async validators of this field and its descendants.
  void reloadValidation() => untracked(_reloadValidation);

  void _reloadValidation() {
    for (final key in logicNode.logic.getMetadataKeys().toList()) {
      if (key.isAsyncValidationResource) {
        final resource = metadata<Object?>(key);
        if (resource is WritableResource<Object?>) resource.reload();
      }
    }
    for (final child in structure.children()) {
      child._reloadValidation();
    }
  }

  void _sync() => value.set(controlValue());

  /// Synchronizes a pending debounced control value immediately.
  void flushSync() {
    final pending = _pendingSync();
    if (pending != null && !pending.signal.aborted) {
      pending.abort();
      _sync();
    }
  }

  Future<void> _debounceSync() async {
    final debouncer = untracked(() {
      _pendingSync()?.abort();
      return nodeState.debouncer();
    });
    if (debouncer != null) {
      final controller = FormAbortController();
      final result = debouncer(controller.signal);
      if (result is Future<void>) {
        _pendingSync.set(controller);
        await result;
        if (controller.signal.aborted) return;
      }
    }
    if (structure.isOrphaned()) return;
    _sync();
  }

  static FieldNode newRoot(
          FormFieldManager fieldManager, WritableSignal<Object?> value, FieldPathNode pathNode, FieldAdapter adapter) =>
      adapter.newRoot(fieldManager, value, pathNode, adapter);

  FieldNodeStructure createStructure(FieldNodeOptions options) {
    if (options is RootFieldNodeOptions) {
      return RootFieldNodeStructure(this, options.logic, options.fieldManager, options.value, _newChild);
    }
    final o = options as ChildFieldNodeOptions;
    return ChildFieldNodeStructure(this, o.logic, o.parent, o.identityInParent, o.initialKeyInParent, _newChild);
  }

  FieldNode _newChild(String key, TrackingKey? trackingId, bool isArray) {
    final FieldPathNode childPath;
    final LogicNode childLogic;
    if (isArray) {
      childPath = _pathNode.getChild(dynamicKey);
      childLogic = structure.logic.getChild(dynamicKey);
    } else {
      childPath = _pathNode.getChild(key);
      childLogic = structure.logic.getChild(key);
    }
    return fieldAdapter.newChild(ChildFieldNodeOptions(
      parent: this,
      pathNode: childPath,
      logic: childLogic,
      initialKeyInParent: key,
      identityInParent: trackingId,
      fieldAdapter: fieldAdapter,
    ));
  }

  @override
  String toString() => 'FieldNode(<root>$debugPath)';
}

final Signal<List<RegExp>> _empty = computed<List<RegExp>>(() => const []);
final Signal<bool> _false = computed<bool>(() => false);

FormFieldBinding? _firstInDom(FormFieldBinding? a, FormFieldBinding? b) {
  if (a == null) return b;
  if (b == null) return a;
  final compare = elementPositionComparator;
  if (compare == null) return a;
  return compare(a.element, b.element) > 0 ? b : a;
}
